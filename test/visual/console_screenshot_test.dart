// 视觉渲染验证（手动或 CI 运行）：SCREENSHOTS=1 flutter test test/visual/console_screenshot_test.dart --update-goldens
// 渲染「设置 → 出行智能」观测台：推理、张量、适应、实验和控制，浅色与深色各一套。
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
  final cjk = Platform.environment['CJK_FONT'] ?? '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';

  testWidgets('intelligence_console_screens', (tester) async {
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
      final pairs = [('莘庄', '张江高科'), ('张江高科', '莘庄'), ('莘庄', '人民广场'), ('人民广场', '徐家汇')];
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
      await tester.scrollUntilVisible(find.text('出行智能'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('出行智能'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final mode = dark ? 'dark' : 'light';
      ctl.runTestInference(originName: '莘庄');
      await tester.pumpAndSettle();
      for (final (tab, name) in [('推理', 'graph'), ('张量', 'tensor'), ('适应', 'adapt'), ('实验', 'lab'), ('控制', 'control')]) {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        if (name == 'tensor') {
          // Image decoding runs outside the test binding's fake clock.
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
          await tester.pumpAndSettle();
          expect(find.byType(RawImage), findsWidgets);
        }
        expect(tester.takeException(), isNull);
        await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/console_${name}_$mode.png'));
      }
      await tester.tap(find.text('推理').first);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -564));
      await tester.pumpAndSettle();
      await expectLater(find.byType(ToolboxApp), matchesGoldenFile('goldens/console_detail_$mode.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 200));
    }
  }, skip: Platform.environment['SCREENSHOTS'] != '1');
}
