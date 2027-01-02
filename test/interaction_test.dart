import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/features/common/station_picker.dart';
import 'package:sh_metro_toolbox/widgets/controls.dart' show SlideToConfirm;
import 'package:sh_metro_toolbox/widgets/page.dart' show confirmRemoval;
import 'package:sh_metro_toolbox/design/tokens.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

ToolboxController controller() => ToolboxController.inMemory(
  File('assets/data/shmetro_compact.json').readAsStringSync(),
  File('assets/data/shmetro_full_map.json').readAsStringSync(),
);

Future<void> frames(WidgetTester tester, [int count = 12]) async {
  await tester.pump();
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> start(WidgetTester tester, ToolboxController ctl, {double width = 393, double scale = 1, bool reduce = false}) async {
  tester.view.physicalSize = Size(width, 852);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reduce);
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
    ctl.dispose();
  });
  await tester.pumpWidget(ToolboxApp(controller: ctl));
  await frames(tester);
}

Future<void> tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await frames(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in [AppFonts.din, AppFonts.fallback.first]) {
      final font = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/d_din_tabular.ttf').readAsBytesSync())));
      await font.load();
    }
  });
  test('六种强调色和 24 条线路在深浅色模式都保留可读对比度', () {
    final ctl = controller();
    for (final palette in RelayAccentPalette.values) {
      final seed = Color(palette.seed);
      for (final c in [AppColors.light(seed), AppColors.dark(seed)]) {
        expect(contrastRatio(c.onAccent, c.accent), greaterThanOrEqualTo(4.5), reason: palette.title);
        expect(contrastRatio(c.elev1, c.accentText), greaterThanOrEqualTo(4.5), reason: palette.title);
        for (final line in ctl.fullMap.lines) {
          final color = Color(line.colorArgb);
          expect(contrastRatio(onLineColor(color), color), greaterThanOrEqualTo(4.5), reason: line.name);
          expect(contrastRatio(lineTextTone(color, c), c.elev1), greaterThanOrEqualTo(4.5), reason: line.name);
        }
      }
    }
  });

  test('路径覆盖每个实际停靠站，换乘处相接，支持反向查询与同站', () {
    final c = controller();
    for (final pair in [('嘉定北', '南京东路'), ('南京东路', '嘉定北'), ('人民广场', '人民广场')]) {
      c.setCalcRoute(pair.$1, pair.$2);
      final route = c.calcRoute()!;
      expect(route.stationIDs.length, route.stops + 1);
      var offset = 0;
      for (final leg in route.segments) {
        expect(route.stationIDs[offset], leg.fromStationID);
        offset += leg.stops;
        expect(route.stationIDs[offset], leg.toStationID);
      }
      expect(offset, route.stops);
      expect(c.network.station(route.stationIDs.first)!.name, pair.$1);
      expect(c.network.station(route.stationIDs.last)!.name, pair.$2);
    }
    expect(c.state.recentQueries.length, 2);
  });

  testWidgets('票价展开站序、保留微调、提交自动返回、无卡转里程碑和取消清空', (tester) async {
    final ctl = controller();
    await start(tester, ctl);
    await tap(tester, '票价');
    await tap(tester, '人民广场 → 张江高科');
    expect(find.text('陆家嘴'), findsOneWidget);
    await tap(tester, '人民广场 → 张江高科');
    ctl.adjustCalcFareOffset(1);
    await frames(tester);
    expect(ctl.state.recentQueries.first.fareOffset, 1);
    await tap(tester, '登记此程');
    final submit = find.text('确认登记（+1 次）');
    await Scrollable.ensureVisible(tester.element(submit), alignment: .5);
    await frames(tester);
    await tester.tap(submit);
    await tester.tap(submit);
    await frames(tester, 12);
    expect(ctl.state.rideLogs, hasLength(1));
    expect(ctl.state.rideLogs.single.singleFare, ctl.calcEffectiveFare());
    // 无次卡时登记乘车不伪造次卡，且提交后自动返回上一页
    expect(ctl.state.purchasedPass.isRegistered, isFalse);
    expect(find.text('单程票价'), findsOneWidget);
    // 回到首页应自动切换为「乘车里程碑」并提供紧凑「添加次卡」入口
    await tap(tester, '首页');
    expect(find.text('乘车里程碑'), findsOneWidget);
    expect(find.text('添加次卡'), findsOneWidget);
    // 再次进入登记页可查看记录并取消清空
    await tap(tester, '登记乘车');
    await tester.ensureVisible(find.text('清空'));
    await frames(tester);
    await tap(tester, '清空');
    await tap(tester, '取消');
    expect(ctl.state.rideLogs, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('线路搜索定位到站，车辆搜索可以打卡并查看档案', (tester) async {
    final ctl = controller();
    await start(tester, ctl);
    await tap(tester, '线路');
    await tester.enterText(find.byType(EditableText), 'rmgc');
    await frames(tester);
    await tester.tap(find.text('人民广场').first);
    await frames(tester);
    expect(find.text('人民广场').hitTestable(), findsOneWidget);
    await tap(tester, '人民广场');
    await tap(tester, '南京东路');
    expect(ctl.state.checkedInSegments, hasLength(1));
    await tap(tester, '车辆');
    await tap(tester, '01A02');
    expect(find.text('1号线'), findsWidgets);
    await tester.binding.handlePopRoute();
    await frames(tester);
    await tap(tester, '1152');
    await tap(tester, '打卡这列车');
    expect(ctl.trainCheckIn('1152'), isNotNull);
    await frames(tester, 30);
    await tap(tester, '已打卡 · 查看档案');
    expect(find.text('列车档案 · 1152'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('小屏、放大字号与减弱动态效果下各标签可切换', (tester) async {
    final ctl = controller();
    ctl.updatePurchasedPass(totalRides: 90, price: 400, activationDateMillis: DateTime.now().millisecondsSinceEpoch);
    await start(tester, ctl, width: 320, scale: 1.25, reduce: true);
    for (final label in ['票价', '线路', '车辆', '首页']) {
      await tap(tester, label);
      expect(tester.takeException(), isNull);
    }
    await tap(tester, '次卡精算');
    expect(find.text('每月最省方案'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('2D 路网图、平板左侧导航轨与列车再遇计数正常工作', (tester) async {
    final ctl = controller();
    ctl.checkInTrain('0141', '01A05', '1号线');
    ctl.incrementTrainRideCount('0141');
    expect(ctl.trainCheckIn('0141')!.rideCount, 2);
    await start(tester, ctl, width: 1024);
    for (final label in ['票价', '线路', '车辆', '首页']) {
      await tap(tester, label);
      expect(tester.takeException(), isNull);
    }
    await tap(tester, '线路');
    await tap(tester, '路网图');
    expect(find.text('仅已点亮'), findsOneWidget);
    expect(tester.takeException(), isNull);
    ctl.clearAllData();
    expect(ctl.state.trainCheckIns, isEmpty);
    expect(ctl.state.checkedInSegments, isEmpty);
    expect(ctl.state.rideLogs, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('首页隐藏常去地，设置分组按需展开', (tester) async {
    final ctl = controller();
    ctl.setSavedPlace(kind: SavedPlaceKind.home, stationName: '莘庄');
    await start(tester, ctl);
    expect(find.textContaining('家 · 莘庄'), findsNothing);
    expect(find.text('管理常去地'), findsNothing);
    await tester.tap(find.bySemanticsLabel('设置'));
    await frames(tester);
    expect(find.text('常去地点'), findsOneWidget);
    expect(find.text('强调色'), findsNothing);
    expect(find.text('清除全部数据'), findsNothing);
    await tap(tester, '外观与交互');
    expect(find.text('强调色'), findsOneWidget);
    await tap(tester, '外观与交互');
    expect(find.text('强调色'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('短滑不确认，减弱动画下仍需滑到底', (tester) async {
    final ctl = controller();
    await start(tester, ctl, reduce: true, width: 320, scale: 1.2);
    final approval = confirmRemoval(tester.element(find.text('登记乘车').first), '清空乘车记录', message: '无法恢复');
    await frames(tester);
    final track = find.byType(SlideToConfirm);
    final from = tester.getTopLeft(track) + const Offset(24, 26);
    await tester.dragFrom(from, const Offset(65, 0));
    await frames(tester);
    expect(find.text('取消'), findsOneWidget);
    await tester.dragFrom(from, Offset(tester.getSize(track).width, 0));
    await frames(tester);
    expect(track, findsNothing);
    expect(await approval, isTrue);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });

  testWidgets('目的筛选可撤销，不把试选写成乘车', (tester) async {
    final ctl = controller();
    await start(tester, ctl);
    final result = pickStation(tester.element(find.text('登记乘车').first), title: '到哪里', origin: '莘庄');
    await frames(tester);
    await tap(tester, '赶车');
    expect(find.text('赶车 ×'), findsOneWidget);
    expect(find.text('虹桥火车站'), findsOneWidget);
    await tap(tester, '赶车 ×');
    expect(find.text('赶车'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await frames(tester);
    expect(await result, isNull);
    expect(ctl.state.rideLogs, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
  });
}
