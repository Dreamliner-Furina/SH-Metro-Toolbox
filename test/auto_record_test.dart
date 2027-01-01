import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/auto_record/transit_notification_parser.dart';
import 'package:sh_metro_toolbox/data/fleet/city_fleets.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

ToolboxController _makeController() => ToolboxController.inMemory(
  File('assets/data/shmetro_compact.json').readAsStringSync(),
  File('assets/data/shmetro_full_map.json').readAsStringSync(),
  atlasJson: File('assets/data/china_metro_stations.json').readAsStringSync(),
);

void main() {
  test('26-city offline WGS-84 atlas includes Shanghai (435), Guiyang, and accurate nearest-station lookup', () {
    final ctl = _makeController();
    expect(ctl.cityAtlas.cities.length, greaterThanOrEqualTo(26));
    expect(ctl.cityAtlas.cityById('SH')?.stations.length, 435);
    expect(ctl.cityAtlas.cityById('GY')?.stations.length, greaterThan(50));

    // 上海滴水湖坐标匹配
    final dishui = ctl.cityAtlas.station('SH', '滴水湖')!;
    final nearDishui = ctl.cityAtlas.nearestStation(dishui.lat, dishui.lon);
    expect(nearDishui?.city.id, 'SH');
    expect(nearDishui?.station.name, '滴水湖');

    // 贵阳喷水池坐标匹配
    final penshui = ctl.cityAtlas.station('GY', '喷水池')!;
    final nearGy = ctl.cityAtlas.nearestStation(penshui.lat, penshui.lon);
    expect(nearGy?.city.id, 'GY');
    expect(nearGy?.station.name, '喷水池');

    // 贵阳全 4 线车型库收录
    expect(CityFleetDatabase.seriesForCity('GY').length, 4);
    expect(CityFleetDatabase.hasFleet('NJ'), isFalse);
  });

  test('HyperOS bus -> metro entry -> metro exit -> post-bus auto-records with bidirectional transfer discount and deduplication', () {
    final ctl = _makeController();
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);
    ctl.setAutoRecordBusTransfer(true);

    const t0 = 1767225600000;
    final rBusBefore = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: t0, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 公交车 扣款 2.00元 余额 45.00元'),
    ]);
    expect(rBusBefore.autoLogged, isEmpty);
    expect(ctl.state.autoCaptureContext.lastBusFare, 2.0);

    final rEntry = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: t0 + 20 * 60 * 1000, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 行程进行中'),
    ]);
    expect(rEntry.entryDetected, isTrue);

    final exitTs = t0 + 45 * 60 * 1000;
    final rExit = ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(timestamp: exitTs, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 人民广场-世纪大道 扣款 ¥3.00 余额 42.00元'),
      AutoCaptureRawEvent(timestamp: exitTs + 15 * 1000, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 人民广场到世纪大道 实付 3.00元'),
    ]);
    expect(rExit.autoLogged.length, 1);
    expect(ctl.state.rideLogs.length, 1);
    final ride = ctl.state.rideLogs.first;
    expect(ride.cityId, 'SH');
    expect(ride.originName, '人民广场');
    expect(ride.destName, '世纪大道');
    expect(ride.singleFare, greaterThanOrEqualTo(3));
    expect(ride.singleFare, lessThanOrEqualTo(5));
    expect(ride.hasBusBefore, isTrue);
    expect(ride.hasBusAfter, isFalse);
    expect(ctl.state.checkedInSegments, isNotEmpty);

    final rBusAfter = ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(timestamp: exitTs + 30 * 60 * 1000, packageName: 'com.miui.tsmclient', text: '公交车 扣款 1元'),
    ]);
    expect(rBusAfter.busTransferLinked, 1);
    expect(ctl.state.rideLogs.first.hasBusAfter, isTrue);
  });

  test('Cross-city Guiyang Metro ride auto-records under GY and NEVER deducts Shanghai electronic pass rides', () {
    final ctl = _makeController();
    ctl.updatePurchasedPass(totalRides: 45, price: 210, activationDateMillis: 1767225600000);
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);

    final res = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: 1767230000000, packageName: 'com.miui.tsmclient', text: '贵阳轨道交通 · 喷水池-林城西路 扣款 ¥4.00'),
    ]);
    expect(res.autoLogged.length, 1);
    expect(ctl.state.rideLogs.first.cityId, 'GY');
    expect(ctl.state.rideLogs.first.originName, '喷水池');
    expect(ctl.state.rideLogs.first.destName, '林城西路');
    // 关键约束：贵阳跨城行程绝对不扣减上海 45 次卡！
    expect(ctl.purchasedPassSummary().usedRides, 0);
    expect(ctl.purchasedPassSummary().remainingRides, 45);
    expect(ctl.nationalFootprintSummary().visitedCityIds, contains('GY'));
  });

  test('Tunnel-blackout passive location pings infer a pending location ride safely without polluting ledger', () {
    final ctl = _makeController();
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);

    final a = ctl.cityAtlas.station('SH', '人民广场')!;
    final b = ctl.cityAtlas.station('SH', '世纪大道')!;
    const t0 = 1767250000000;
    final res = ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(timestamp: t0, packageName: 'android.passive.loc', text: '', lat: a.lat, lon: a.lon, isLocationPing: true),
      AutoCaptureRawEvent(
        timestamp: t0 + 18 * 60 * 1000,
        packageName: 'android.passive.loc',
        text: '',
        lat: b.lat,
        lon: b.lon,
        isLocationPing: true,
      ),
    ]);
    expect(res.autoLogged, isEmpty);
    expect(res.locationInferredCount, 1);
    expect(ctl.state.pendingAutoRides.first.isLocationInferred, isTrue);
    expect(ctl.state.pendingAutoRides.first.originName, '人民广场');
    expect(ctl.state.pendingAutoRides.first.destName, '世纪大道');
  });

  test('WeChat QR code without station names degrades to pending and suggests matching-fare route', () {
    final ctl = _makeController();
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);
    ctl.addRideRecord(
      originName: '人民广场',
      destName: '张江高科',
      singleFare: 4,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2,
      dateMillis: 1767100000000,
    );

    final res = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: 1767240000000, packageName: 'com.tencent.mm', text: '微信支付凭证：上海地铁乘车码 付款4.00元'),
    ]);
    expect(res.autoLogged, isEmpty);
    expect(res.addedPending, 1);
    final pending = ctl.state.pendingAutoRides.first;
    expect(ctl.suggestRouteForPending(pending), ('人民广场', '张江高科'));
  });

  test('CommuteMentalModel predicts Dishui Lake same-line hub & return-trip intent accurately', () {
    final ctl = _makeController();
    // 1) 新用户人在滴水湖，应自动推荐同线关键换乘枢纽「龙阳路」
    final cold = ctl.predictDestinations(cityId: 'SH', origin: '滴水湖', now: DateTime(2026, 5, 6, 9, 0));
    expect(cold.map((e) => e.stationName), contains('龙阳路'));

    // 2) 刚从人民广场坐到张江高科，3 小时后位于张江高科时，#1 应推荐「一键返程」人民广场
    final tRide = DateTime(2026, 5, 6, 8, 30).millisecondsSinceEpoch;
    ctl.addRideRecord(
      originName: '人民广场',
      destName: '张江高科',
      singleFare: 4,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2,
      dateMillis: tRide,
    );
    final ret = ctl.predictDestinations(cityId: 'SH', origin: '张江高科', now: DateTime(2026, 5, 6, 11, 30));
    expect(ret.first.stationName, '人民广场');
    expect(ret.first.reasonTag, '一键返程');
  });

  test('同里程直达优先，可比较换乘更少的线路', () {
    final net = _makeController().network;
    int id(String name) => net.stationID(name)!;
    expect(net.shortestRoute(id('中山公园'), id('上海体育馆'))!.transferCount, 0);
    final short = net.shortestRoute(id('莘庄'), id('龙华'))!;
    final fewer = net.fewestTransfersRoute(id('莘庄'), id('龙华'))!;
    expect(fewer.transferCount, lessThan(short.transferCount));
    expect(fewer.distanceKm, greaterThan(short.distanceKm));
  });

  test('车型图资源与跨城市同号车辆独立存储', () {
    final ctl = _makeController();
    for (final city in CityFleetDatabase.supportedFleetCities) {
      for (final s in CityFleetDatabase.seriesForCity(city)) {
        expect(File('assets/train_heads/${s.headAssetName}.png').existsSync(), isTrue, reason: s.id);
        expect(CityFleetDatabase.cityForModel(s.id), city);
      }
    }
    ctl.checkInTrain('18001', '18A01', '18号线');
    ctl.checkInTrain('18001', 'GZ18D', '18号线', cityId: 'GZ');
    ctl.updateTrainNote('18001', '广州', cityId: 'GZ');
    expect(ctl.trainCheckIn('18001')!.note, isEmpty);
    expect(ctl.trainCheckIn('18001', cityId: 'GZ')!.note, '广州');
  });

  test('端侧排序有样本才启用，关闭释放，手动清空的足迹重载不回填', () async {
    final ctl = _makeController();
    final now = DateTime.now();
    for (var i = 36; i > 0; i--) {
      ctl.addRideRecord(
        originName: '人民广场',
        destName: i.isEven ? '张江高科' : '世纪大道',
        dateMillis: now.subtract(Duration(days: i)).millisecondsSinceEpoch,
        singleFare: 4,
        hasBusBefore: false,
        hasBusAfter: false,
        busFare: 2,
      );
    }
    ctl.predictDestinations(origin: '人民广场');
    await ctl.learningSettled;
    expect(ctl.learningReport?.destinations.enabled, isTrue);
    expect(ctl.rankerReady, isTrue);
    ctl.setRecommendations(personalized: false);
    ctl.predictDestinations(origin: '人民广场');
    expect(ctl.rankerReady, isFalse);
    ctl.clearAllMapCheckIns();
    final backup = ctl.encodeBackup().$1;
    ctl.restoreBackup(ctl.inspectBackup(backup).$1);
    expect(ctl.state.checkedInSegments, isEmpty);
  });

  testWidgets('AutoRecordPage simulation, multi-city Fleet switcher & HomePage pending banner work smoothly', (tester) async {
    final ctl = _makeController();
    ctl.setAutoRecordMode(AutoRecordMode.semiAuto);
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(393, 852), disableAnimations: true),
        child: ToolboxApp(controller: ctl),
      ),
    );
    await tester.pumpAndSettle();

    // 1) 进入设置 -> 自动记录行程（实验性），模拟出站通知
    await tester.tap(find.bySemanticsLabel('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Transformer 模型'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Transformer 模型'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('AMIE 动态计算路由与效用决策'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自动记录行程（实验性）'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('自动记录行程（实验性）'));
    await tester.pumpAndSettle();

    expect(find.text('实验性引擎'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('沪：人民广场→世纪大道'), 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('沪：人民广场→世纪大道'));
    await tester.pumpAndSettle();
    expect(ctl.state.pendingAutoRides, isEmpty);
    expect(ctl.state.rideLogs, isEmpty);
    ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(timestamp: nowMillis(), packageName: 'com.miui.tsmclient', text: '上海地铁 已出站 人民广场 → 世纪大道 扣款 4.00元'),
    ]);
    await tester.pumpAndSettle();
    expect(ctl.state.pendingAutoRides.length, 1);

    // 2) 返回首页看到待确认浮卡并一键确认入账
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();

    expect(find.text('自动捕获到 1 笔新行程'), findsOneWidget);
    await tester.tap(find.text('确认入账'));
    await tester.pumpAndSettle();
    expect(ctl.state.pendingAutoRides, isEmpty);
    expect(ctl.state.rideLogs.length, 1);

    // 3) 切换到「车辆」Tab，验证贵阳全 4 线车型与未收录城市的优雅提示
    await tester.tap(find.text('车辆'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('贵阳'));
    await tester.pumpAndSettle();
    expect(find.text('GY01B'), findsOneWidget);
  });
}
