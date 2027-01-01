// 视觉渲染验证（手动或 CI 运行）：SCREENSHOTS=1 flutter test test/visual/console_screenshot_test.dart --update-goldens
// 渲染 Trip Transformer V3 神经引擎控制台（顶部核心+遥测+曲线 & 底部 Attention+观察器+路网雷达+事件流）的浅色与深色真实截图。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/design/tokens.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  final enabled = Platform.environment['SCREENSHOTS'] == '1';
  final cjk = Platform.environment['CJK_FONT'] ?? '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';

  testWidgets('transformer_console_screens', (tester) async {
    if (File(cjk).existsSync()) {
      await _loadFont(AppFonts.fallback.first, [cjk]);
    }
    await _loadFont('DIN', ['assets/fonts/d_din_tabular.ttf', 'assets/fonts/d_din_tabular_bold.ttf']);
    await _loadFont('Panel12', ['assets/fonts/Panel12RelayIndustrialR8-Regular.ttf']);
    await _loadFont('DINOriginal', ['assets/fonts/D-DIN.ttf', 'assets/fonts/D-DIN-Bold.ttf']);
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);

    final compact = File('assets/data/shmetro_compact.json').readAsStringSync();
    final full = File('assets/data/shmetro_full_map.json').readAsStringSync();
    final amieBytes = File('assets/models/amie_foundation.bin').readAsBytesSync();

    for (final dark in [true, false]) {
      final ctl = ToolboxController.inMemory(compact, full, amieWeightsBytes: amieBytes);
      addTearDown(ctl.dispose);
      ctl.setColorScheme(dark ? AppColorSchemeMode.dark : AppColorSchemeMode.light);
      ctl.setReduceMotion(true); // Deterministic frame capture
      final now = DateTime.now().millisecondsSinceEpoch;
      final pairs = [
        ('莘庄', '张江高科'),
        ('张江高科', '莘庄'),
        ('莘庄', '人民广场'),
        ('人民广场', '徐家汇'),
      ];
      await tester.runAsync(() async {
        for (var i = 14; i >= 1; i--) {
          final pair = pairs[i % pairs.length];
          ctl.addRideRecord(
            originName: pair.$1,
            destName: pair.$2,
            singleFare: 5,
            hasBusBefore: false,
            hasBusAfter: false,
            busFare: 2,
            dateMillis: now - i * 86400000,
          );
        }
        await ctl.learningSettled;
      });
      ctl.runTestInference(originName: '莘庄');

      await tester.pumpWidget(ToolboxApp(controller: ctl));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('设置'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Transformer 模型'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Transformer 模型'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      if (enabled) {
        await expectLater(
          find.byType(ToolboxApp),
          matchesGoldenFile('goldens/console_top_${dark ? 'dark' : 'light'}.png'),
        );
      }

      // Scroll to middle: Telemetry, Personal Latent / Bayes / Episodic & Learning Curves
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -1180));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (enabled) {
        await expectLater(
          find.byType(ToolboxApp),
          matchesGoldenFile('goldens/console_mid_${dark ? 'dark' : 'light'}.png'),
        );
      }

      // Scroll to lower section: Attention Explorer & Prediction Observer
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -1380));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (enabled) {
        await expectLater(
          find.byType(ToolboxApp),
          matchesGoldenFile('goldens/console_bot_${dark ? 'dark' : 'light'}.png'),
        );
      }

      // Scroll to bottom: Shanghai Metro Radar, Control Deck & Real Event Stream
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (enabled) {
        await expectLater(
          find.byType(ToolboxApp),
          matchesGoldenFile('goldens/console_radar_${dark ? 'dark' : 'light'}.png'),
        );
      }

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));
    }
  }, skip: Platform.environment['SCREENSHOTS'] != '1');
}
