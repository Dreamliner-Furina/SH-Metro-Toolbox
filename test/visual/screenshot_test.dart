// 视觉自检（手动运行）：SCREENSHOTS=1 flutter test test/visual --update-goldens
// 在 393×852 逻辑像素（iPhone 15 / 常见安卓机）下，渲染四个主页面的浅色与深色截图。
import 'dart:io';

import 'package:sh_metro_toolbox/widgets/page.dart';
import 'package:sh_metro_toolbox/features/policy/policy_page.dart';
import 'package:sh_metro_toolbox/features/ride_log/ride_log_page.dart';
import 'package:sh_metro_toolbox/features/planner/planner_page.dart';
import 'package:sh_metro_toolbox/features/archive/archive_page.dart';
import 'package:sh_metro_toolbox/features/settings/settings_page.dart';
import 'package:sh_metro_toolbox/features/settings/auto_record_page.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';
import 'package:sh_metro_toolbox/design/tokens.dart';

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  final enabled = Platform.environment['SCREENSHOTS'] == '1';
  final cjk = Platform.environment['CJK_FONT'] ?? '/workspace/tools/fonts/NotoSansSC.ttf';

  testWidgets('screens', (tester) async {
    await _font(AppFonts.fallback.first, [cjk]);
    await _font('DIN', ['assets/fonts/d_din_tabular.ttf', 'assets/fonts/d_din_tabular_bold.ttf']);
    await _font('Panel12', ['assets/fonts/Panel12RelayIndustrialR8-Regular.ttf']);
    await _font('DINOriginal', ['assets/fonts/D-DIN.ttf', 'assets/fonts/D-DIN-Bold.ttf']);
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);

    for (final dark in [false, true]) {
      final ctl = ToolboxController.inMemory(
        File('assets/data/shmetro_compact.json').readAsStringSync(),
        File('assets/data/shmetro_full_map.json').readAsStringSync(),
        atlasJson: File('assets/data/sh_stations.json').readAsStringSync(),
      );
      ctl.setColorScheme(dark ? AppColorSchemeMode.dark : AppColorSchemeMode.light);
      await tester.pumpWidget(ToolboxApp(controller: ctl));
      final welcomeImgs = tester.widgetList<Image>(find.byType(Image)).toList();
      final welcomeCtx = tester.element(find.byType(ToolboxApp));
      await tester.runAsync(() => Future.wait(welcomeImgs.map((img) => precacheImage(img.image, welcomeCtx))));
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/welcome_${dark ? 'dark' : 'light'}.png'));
      ctl.updatePurchasedPass(
        totalRides: 45,
        price: 210,
        activationDateMillis: DateTime.now().subtract(const Duration(days: 9)).millisecondsSinceEpoch,
      );
      ctl.addRideRecord(
        originName: '嘉定北',
        destName: '南京东路',
        singleFare: 7,
        hasBusBefore: true,
        hasBusAfter: false,
        busFare: 2,
        actualLineNames: ['2号线', '11号线'],
        roundTrip: true,
      );
      for (var i = 0; i < 9; i++) {
        ctl.addRideRecord(originName: '人民广场', destName: '张江高科', singleFare: 5, hasBusBefore: false, hasBusAfter: false, busFare: 2);
      }
      ctl.checkInTrain('0201', '02A01', '2号线');
      ctl.checkInTrain('0205', '02A01', '2号线');
      ctl.checkInTrain('1152', '11A01', '11号线');

      await tester.pumpWidget(ToolboxApp(controller: ctl));
      for (var k = 0; k < 25; k++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(tester.takeException(), isNull);
      final names = ['home', 'fare', 'map', 'fleet'];
      final labels = ['首页', '票价', '线路', '车辆'];
      for (var i = 0; i < 4; i++) {
        if (i > 0) {
          await tester.tap(find.text(labels[i]).last);
          for (var k = 0; k < 25; k++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
        }
        if (i == 2) {
          await tester.ensureVisible(find.text('路网图'));
          await tester.tap(find.text('路网图'));
          for (var k = 0; k < 20; k++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
          await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/network_${dark ? 'dark' : 'light'}.png'));
          await tester.tap(find.text('市中心'));
          for (var k = 0; k < 12; k++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
          await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/center_${dark ? 'dark' : 'light'}.png'));
          await tester.tap(find.text('线路打卡'));
          for (var k = 0; k < 18; k++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
        }
        if (i == 3) {
          final images = tester.widgetList<Image>(find.byType(Image)).toList();
          final context = tester.element(find.byType(ToolboxApp));
          await tester.runAsync(() => Future.wait(images.map((img) => precacheImage(img.image, context))));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }
        if (enabled) {
          await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/${names[i]}_${dark ? 'dark' : 'light'}.png'));
        }
      }
      ctl.setReduceMotion(true);
      await tester.pumpAndSettle();
      for (final (name, page) in const <(String, Widget)>[
        ('settings', SettingsPage()),
        ('planner', PlannerPage()),
        ('archive', ArchivePage()),
        ('ride', RideLogPage()),
        ('backup', BackupPage()),
        ('policy', PolicyPage()),
        ('auto', AutoRecordPage()),
      ]) {
        pushPage<void>(tester.element(find.text('车辆').last), (_) => page);
        await tester.pumpAndSettle();
        expect(find.byType(page.runtimeType), findsOneWidget);
        if (name == 'archive') {
          final images = tester.widgetList<Image>(find.byType(Image)).toList();
          final ctx = tester.element(find.byType(page.runtimeType));
          await tester.runAsync(() => Future.wait(images.map((img) => precacheImage(img.image, ctx))));
        }
        await tester.pump(const Duration(milliseconds: 450));
        await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/${name}_${dark ? 'dark' : 'light'}.png'));
        if (name == 'settings') {
          final dialog = confirmRemoval(
            tester.element(find.byType(SettingsPage)),
            '清除全部本机数据',
            message: '将清空所有城市的次卡、行程、留存卡、路网与车辆打卡。外观偏好会保留。建议先导出备份。',
          );
          await tester.pumpAndSettle();
          await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/confirm_${dark ? 'dark' : 'light'}.png'));
          await tester.tap(find.text('取消'));
          await tester.pumpAndSettle();
          expect(await dialog, isFalse);
        }
        Navigator.of(tester.element(find.byType(page.runtimeType))).pop();
        await tester.pumpAndSettle();
      }
      expect(ctl.multiCity, isFalse);
      expect(ctl.cityAtlas.cities.single.id, 'SH');
      expect(await tester.runAsync(() => ctl.setMultiCity(true)), isTrue);
      await tester.pumpAndSettle();
      expect(ctl.cityAtlas.cities.length, greaterThan(1));
      await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/cities_${dark ? 'dark' : 'light'}.png'));
      expect(await ctl.setMultiCity(false), isTrue);
      await tester.pumpAndSettle();
      expect(ctl.cityAtlas.cities.single.id, 'SH');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
  }, skip: Platform.environment['SCREENSHOTS'] != '1');
}
