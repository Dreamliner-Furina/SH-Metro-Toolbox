import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/data/auto_record/transit_notification_parser.dart';
import 'package:sh_metro_toolbox/data/engine/intent_calibration.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

void main() {
  const start = 1767225600000;
  const minute = Duration.millisecondsPerMinute;
  ToolboxController setup() {
    final ctl = ToolboxController.inMemory(
      File('assets/data/shmetro_compact.json').readAsStringSync(),
      File('assets/data/shmetro_full_map.json').readAsStringSync(),
      atlasJson: File('assets/data/sh_stations.json').readAsStringSync(),
    );
    addTearDown(ctl.dispose);
    ctl.setAutoRecordEnabled(true);
    ctl.setAutoRecordMode(AutoRecordMode.auto);
    return ctl;
  }

  AutoCaptureRawEvent event(int offset, String text, [String pkg = 'ios.appintent']) =>
      AutoCaptureRawEvent(timestamp: start + offset * minute, packageName: pkg, text: text);

  test('AppIntent split entry survives generic wallet refresh and deduplicates receipt', () {
    final ctl = setup();
    ctl.ingestAutoCaptureEvents([event(0, '地铁 · 进站：人民广场')]);
    ctl.ingestAutoCaptureEvents([event(2, '行程进行中', 'com.miui.tsmclient')]);
    expect(ctl.state.autoCaptureContext.activeEntryStation, '人民广场');
    final result = ctl.ingestAutoCaptureEvents([event(25, '地铁 · 出站：世纪大道 · 扣款 ¥4.00'), event(26, '地铁 · 扣款 ¥4.00')]);
    expect(result.autoLogged.single.originName, '人民广场');
    expect(result.autoLogged.single.destName, '世纪大道');
    expect(ctl.state.pendingAutoRides, isEmpty);
    expect(ctl.state.longTermMemory.totalAbsorbedTrips, 1);
    result.undoLogged!();
    expect(ctl.state.rideLogs, isEmpty);
    expect(ctl.state.longTermMemory.odWeights, isEmpty);
  });

  test('amount between explicit entry and exit preserves the pairing across batches', () {
    final ctl = setup();
    ctl.ingestAutoCaptureEvents([event(0, '地铁 · 进站：人民广场'), event(25, '地铁 · 扣款 ¥4.00')]);
    expect(ctl.state.pendingAutoRides.single.originName, '人民广场');
    final r = ctl.ingestAutoCaptureEvents([event(26, '地铁 · 出站：世纪大道')]);
    expect(r.autoLogged.single.destName, '世纪大道');
    expect(ctl.state.pendingAutoRides, isEmpty);
  });

  test('amount first then full route across batches, including semi-auto', () {
    for (final mode in AutoRecordMode.values) {
      final ctl = setup();
      ctl.setAutoRecordMode(mode);
      ctl.ingestAutoCaptureEvents([event(0, '地铁 · 扣款 ¥3.00')]);
      expect(ctl.state.pendingAutoRides.single.isComplete, isFalse);
      final receipt = event(1, '上海地铁 人民广场 → 世纪大道 票价 4元 实付 3元 余额 9元', 'com.miui.tsmclient');
      expect(ctl.transitParser.parse(receipt).deductedAmount, 3);
      ctl.ingestAutoCaptureEvents([receipt, receipt]);
      if (mode == AutoRecordMode.auto) {
        expect(ctl.state.pendingAutoRides, isEmpty);
        expect(ctl.state.rideLogs.single.destName, '世纪大道');
      } else {
        expect(ctl.state.pendingAutoRides.single.isComplete, isTrue);
        expect(ctl.state.rideLogs, isEmpty);
      }
    }
  });

  test('refunds, failure, route suggestions, unreliable fix and URL cannot silently add a ride', () {
    final ctl = setup();
    for (final text in ['支付宝 上海地铁 人民广场到世纪大道', '已退款 世纪大道 地铁支付3元', '地铁 出站失败 世纪大道', '地铁 人民广场至世纪大道 预计扣款4元']) {
      expect(ctl.transitParser.parse(event(0, text)).kind, ParsedTransitKind.ignored, reason: text);
    }
    final st = ctl.cityAtlas.station('SH', '人民广场')!;
    final ev = ctl.transitParser.parse(
      AutoCaptureRawEvent(timestamp: start, packageName: 'test', text: '地铁扣款3元', lat: st.lat, lon: st.lon, accuracy: 1500),
    );
    expect(ev.destName, isNull);
    ctl.ingestAutoCaptureEvents([event(0, '进站：人民广场 · 出站：世纪大道', 'ios.shortcut.url')]);
    expect(ctl.state.rideLogs, isEmpty);
    expect(ctl.state.pendingAutoRides.single.isComplete, isTrue);
  });

  test('novelty updates are bounded, stationary on reads and reversible by restoring a prefix', () {
    final model = IntentCalibration();
    final prefix = IntentCalibration();
    final now = DateTime.utc(2026, 6, 8).millisecondsSinceEpoch;
    IntentEstimate predict(List<Trip> history) => model.estimate(
      prior: Float32List.fromList([0, .80, .10, .10]),
      names: const ['莘庄', '徐家汇', '龙华', '同济大学'],
      masks: Int64List.fromList([1, 1, 2, 4]),
      origin: 0,
      history: history,
      visited: const {'莘庄', '徐家汇', '龙华'},
      now: now,
    );
    final old = [for (var i = 1; i <= 9; i++) (from: '莘庄', to: '徐家汇', time: now - i * 7 * Duration.millisecondsPerDay)];
    final base = predict(old);
    expect(predict(old).probabilities, orderedEquals(base.probabilities));
    prefix.restore(model);
    for (var i = 0; i < 16; i++) {
      model.observe(predict(old), true);
    }
    expect(predict(old).novelMass, greaterThan(base.novelMass));
    expect(model.offsets.last, lessThanOrEqualTo(1.5));
    model.restore(prefix);
    expect(predict(old).probabilities, orderedEquals(base.probabilities));
    for (var i = 0; i < 2; i++) {
      old[i] = (from: '莘庄', to: '龙华', time: old[i].time);
      if (i == 0) expect(predict(old).shifted, isNull);
    }
    final changed = predict(old);
    expect(changed.shifted, '龙华');
    expect(changed.probabilities.first, 0);
    expect(changed.probabilities[2], greaterThan(changed.probabilities[1]));
    expect(changed.probabilities.reduce((a, b) => a + b), closeTo(1, 1e-5));
  });
}
