import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/auto_record/transit_notification_parser.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

ToolboxController _makeController() => ToolboxController.inMemory(
  File('assets/data/shmetro_compact.json').readAsStringSync(),
  File('assets/data/shmetro_full_map.json').readAsStringSync(),
);

void main() {
  test('HyperOS bus -> metro entry -> metro exit -> post-bus auto-records with bidirectional transfer discount and deduplication', () {
    final ctl = _makeController();
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);
    ctl.setAutoRecordBusTransfer(true);

    const t0 = 1767225600000; // 2026-01-01 08:00:00
    // 1) 上车前坐公交（扣款 2 元）
    final rBusBefore = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: t0, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 公交车 扣款 2.00元 余额 45.00元'),
    ]);
    expect(rBusBefore.autoLogged, isEmpty);
    expect(ctl.state.autoCaptureContext.lastBusFare, 2.0);

    // 2) 20 分钟后刷卡进站：澎湃 OS 焦点通知显示「行程进行中」
    final rEntry = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(timestamp: t0 + 20 * 60 * 1000, packageName: 'com.miui.tsmclient', text: '上海公共交通卡 · 行程进行中'),
    ]);
    expect(rEntry.entryDetected, isTrue);
    expect(ctl.state.rideLogs, isEmpty);

    // 3) 45 分钟后出站：显示起讫站、实扣 ¥3.00（已减 1 元公交换乘）及余额 ¥42.00
    final exitTs = t0 + 45 * 60 * 1000;
    final rExit = ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(
        timestamp: exitTs,
        packageName: 'com.miui.tsmclient',
        text: '上海公共交通卡 · 人民广场-世纪大道 扣款 ¥3.00 余额 42.00元',
      ),
      // 15 秒后澎湃 OS 焦点通知刷新一次，应被 3 分钟去重拦截
      AutoCaptureRawEvent(
        timestamp: exitTs + 15 * 1000,
        packageName: 'com.miui.tsmclient',
        text: '上海公共交通卡 · 人民广场到世纪大道 实付 3.00元',
      ),
    ]);
    expect(rExit.autoLogged.length, 1);
    expect(ctl.state.rideLogs.length, 1);
    final ride = ctl.state.rideLogs.first;
    expect(ride.originName, '人民广场');
    expect(ride.destName, '世纪大道');
    // 应使用路网基准单程票价而非把余额 42 当票价，也不重复扣除公交换乘优惠
    expect(ride.singleFare, greaterThanOrEqualTo(3));
    expect(ride.singleFare, lessThanOrEqualTo(5));
    expect(ride.hasBusBefore, isTrue);
    expect(ride.hasBusAfter, isFalse);
    expect(ctl.state.checkedInSegments, isNotEmpty);

    // 4) 出站 30 分钟后再刷一次公交车（1 元）→ 自动回填 hasBusAfter = true
    final rBusAfter = ctl.ingestAutoCaptureEvents([
      AutoCaptureRawEvent(
        timestamp: exitTs + 30 * 60 * 1000,
        packageName: 'com.miui.tsmclient',
        text: '公交车 扣款 1元',
      ),
    ]);
    expect(rBusAfter.busTransferLinked, 1);
    expect(ctl.state.rideLogs.first.hasBusAfter, isTrue);
  });

  test('Semi-auto mode queues pending ride and reversed labels resolve origin/dest accurately', () {
    final ctl = _makeController();
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.semiAuto);

    const t0 = 1767229200000;
    final res = ctl.ingestAutoCaptureEvents(const [
      AutoCaptureRawEvent(
        timestamp: t0,
        packageName: 'com.mipay.wallet',
        text: '上海地铁出站：世纪大道站，进站：人民广场站，消费 4.00元',
      ),
    ]);
    expect(res.autoLogged, isEmpty);
    expect(res.addedPending, 1);
    expect(ctl.state.pendingAutoRides.length, 1);
    final pending = ctl.state.pendingAutoRides.first;
    expect(pending.originName, '人民广场');
    expect(pending.destName, '世纪大道');
    expect(pending.deductedAmount, 4.0);

    final confirmed = ctl.confirmPendingAutoRide(pending.id);
    expect(confirmed, isNotNull);
    expect(ctl.state.pendingAutoRides, isEmpty);
    expect(ctl.state.rideLogs.length, 1);
  });

  test('Partial amount-only Apple Pay / QR notification degrades to pending and suggests matching-fare route', () {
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
      AutoCaptureRawEvent(
        timestamp: 1767240000000,
        packageName: 'ios.appintent',
        text: '上海地铁 · 扣款 ¥4.00',
      ),
    ]);
    expect(res.autoLogged, isEmpty);
    expect(res.addedPending, 1);
    final pending = ctl.state.pendingAutoRides.first;
    expect(pending.isComplete, isFalse);
    expect(ctl.suggestRouteForPending(pending), ('人民广场', '张江高科'));
  });

  testWidgets('AutoRecordPage simulation & HomePage pending banner interaction', (tester) async {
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

    // 进入设置 -> 自动记录行程（实验性）
    await tester.tap(find.bySemanticsLabel('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('自动记录行程（实验性）'), 200);
    await tester.tap(find.text('自动记录行程（实验性）'));
    await tester.pumpAndSettle();

    expect(find.text('实验性 Beta'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('出站：人民广场→世纪大道'), 300);
    await tester.tap(find.text('出站：人民广场→世纪大道'));
    await tester.pumpAndSettle();
    expect(ctl.state.pendingAutoRides.length, 1);

    // 返回首页应看到待确认浮卡并可一键确认入账
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();

    expect(find.text('自动捕获到 1 笔新行程'), findsOneWidget);
    await tester.tap(find.text('确认入账'));
    await tester.pumpAndSettle();
    expect(ctl.state.pendingAutoRides, isEmpty);
    expect(ctl.state.rideLogs.length, 1);
  });
}
