import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_fast_path.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

void main() {
  final compactJson = File('assets/data/shmetro_compact.json').readAsStringSync();
  final fullJson = File('assets/data/shmetro_full_map.json').readAsStringSync();
  final net = MetroCompactNetwork(compactJson);
  final stationNames = [for (final s in net.stations) s.name];
  final lineMaskMap = {for (final s in net.stations) s.name: s.lineIDs.fold<int>(0, (m, id) => m | (1 << id))};
  final lineMaskList = Int64List.fromList([for (final s in net.stations) lineMaskMap[s.name] ?? 0]);

  final binFile = File('assets/models/amie_foundation.bin');
  final parityFile = File('test/fixtures/amie_parity.json');

  test('Exported AMIE binary obeys <20MB cap and matches PyTorch numerical parity (probs, gate, z_user, attentions)', () {
    expect(binFile.existsSync(), isTrue, reason: 'Trained AMIE foundation binary must be exported and bundled');
    expect(parityFile.existsSync(), isTrue, reason: 'PyTorch AMIE parity fixture must be exported');

    final bytes = binFile.readAsBytesSync();
    expect(bytes.length, lessThan(20 * 1000 * 1000));

    final weights = AmieFoundationWeights.fromBytes(bytes);
    expect(weights.nStations, net.stations.length);
    expect(weights.totalParams, greaterThan(40000));
    expect(weights.stationTable.every((x) => x.isFinite), isTrue);

    final engine = AmieNeuralEngine(weights: weights, stationNames: stationNames, lineMasks: lineMaskList);

    final fixture = jsonDecode(parityFile.readAsStringSync()) as Map<String, dynamic>;
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(4));

    for (final c in cases) {
      final past = <Trip>[
        for (final p in (c['past'] as List).cast<Map<String, dynamic>>())
          (from: p['from'] as String, to: p['to'] as String, time: p['time'] as int),
      ];
      final res = engine.infer(past, c['origin_name'] as String?, c['now_ms'] as int, captureAttention: true);

      expect(res.repeatGate, closeTo((c['repeat_gate'] as num).toDouble(), 3e-4), reason: 'repeat_gate mismatch in ${c['case']}');
      expect(res.zUserNorm, closeTo((c['z_user_norm'] as num).toDouble(), 3e-4), reason: 'z_user_norm mismatch in ${c['case']}');

      final zHead = (c['z_user_head8'] as List).cast<num>();
      for (var k = 0; k < zHead.length; k++) {
        expect(res.zUser[k], closeTo(zHead[k].toDouble(), 3e-4), reason: 'z_user[$k] mismatch in ${c['case']}');
      }

      final topIds = (c['top5_ids'] as List).cast<int>();
      final expProbs = (c['top5_probs'] as List).cast<num>();
      final expGlobal = (c['top5_p_global'] as List).cast<num>();
      final expPtr = (c['top5_p_ptr'] as List).cast<num>();
      for (var i = 0; i < topIds.length; i++) {
        final sid = topIds[i];
        expect(res.probs[sid], closeTo(expProbs[i].toDouble(), 3e-4), reason: 'probs[$sid] mismatch in ${c['case']}');
        expect(res.pGlobal[sid], closeTo(expGlobal[i].toDouble(), 3e-4), reason: 'pGlobal[$sid] mismatch in ${c['case']}');
        expect(res.pRepeat[sid], closeTo(expPtr[i].toDouble(), 3e-4), reason: 'pRepeat[$sid] mismatch in ${c['case']}');
      }

      final expAttns = c['attentions'] as List;
      if (expAttns.isNotEmpty) {
        expect(res.attentions.length, expAttns.length);
        for (var l = 0; l < expAttns.length; l++) {
          final expHeads = expAttns[l] as List;
          expect(res.attentions[l].length, expHeads.length);
          for (var h = 0; h < expHeads.length; h++) {
            final expVec = (expHeads[h] as List).cast<num>();
            for (var m = 0; m < expVec.length; m++) {
              expect(res.attentions[l][h][m], closeTo(expVec[m].toDouble(), 3e-4), reason: 'attn[$l][$h][$m] mismatch in ${c['case']}');
            }
          }
        }
      }
    }
  });

  test('Phase posterior, Python residual parity and corrected-prefix equivalence', () {
    final w = AmieFoundationWeights.fromBytes(binFile.readAsBytesSync());
    expect(w.layerSpecs().fold<int>(0, (sum, l) => sum + l.params), w.totalParams);
    final fixtures = jsonDecode(File('test/fixtures/amie_context.json').readAsStringSync()) as List;
    final ids = {for (final (i, n) in stationNames.indexed) n: i};
    for (final row in fixtures) {
      final trips = <Trip>[for (final t in row['past']) (from: stationNames[t[0]], to: stationNames[t[1]], time: t[2] as int)];
      final p = w.residual!.predict(
        Float32List.fromList((row['fused'] as List).cast<double>()),
        trips,
        row['origin'],
        row['now'],
        ids,
        lineMaskList,
      );
      for (var i = 0; i < p.length; i++) {
        expect(p[i], closeTo(row['p'][i], 2e-5));
      }
      if (trips.length != 63) continue;
      AmieHybridRanker make() => AmieHybridRanker.create(
        weights: w,
        stationNames: stationNames,
        lineMasks: lineMaskList,
        lineMaskMap: lineMaskMap,
        newestFirst: trips,
      );
      final r = make();
      expect(r.wBayes, isNot(closeTo(.30, 1e-6)));
      trips[0] = (
        from: trips.first.from,
        to: stationNames.firstWhere((s) => s != trips.first.to && s != trips.first.from),
        time: trips.first.time,
      );
      expect(r.canCorrectLatest(trips), isTrue);
      final edited = r.advance(trips);
      final rebuilt = make();
      expect(edited.wBayes, closeTo(rebuilt.wBayes, 1e-9));
      expect(edited.bayes.emaNll, closeTo(rebuilt.bayes.emaNll, 1e-9));
      final origin = stationNames[row['origin']];
      expect(edited.rank(trips, origin, row['now']), rebuilt.rank(trips, origin, row['now']));
    }
  });

  test(
    'AMIE supports zero-history unseen recall, 1st-trip gradient-free adaptation, fast-exit routing, incremental parity, deletion & abstention',
    () {
      final weights = AmieFoundationWeights.fromBytes(binFile.readAsBytesSync());
      final now = DateTime.utc(2026, 3, 10, 0, 30).millisecondsSinceEpoch; // 08:30 Shanghai

      // 1. Zero-history unseen-station recall from Dishui Lake
      final zeroRanker = AmieHybridRanker.create(
        weights: weights,
        stationNames: stationNames,
        lineMasks: lineMaskList,
        lineMaskMap: lineMaskMap,
        newestFirst: const [],
      );
      final zeroOut = zeroRanker.predictWithObservation(const [], '滴水湖', now);
      expect(zeroOut.observation.copyGate, 0.0);
      expect(zeroOut.observation.computePath, AmieComputePath.neuralDeep);
      expect(zeroOut.observation.candidates.length, greaterThanOrEqualTo(5));
      expect(zeroOut.observation.candidates.every((c) => c.isUnseen), isTrue);
      expect(zeroOut.observation.candidates.any((c) => c.stationName == '滴水湖'), isFalse);

      // 2. 1st-trip instant zero-gradient adaptation + 12-trip fast-exit routing
      final trips = <Trip>[];
      var incRanker = zeroRanker;
      for (var day = 0; day < 12; day++) {
        final tMs = DateTime.utc(2026, 3, 1 + day, 0, 15).millisecondsSinceEpoch;
        trips.insert(0, (from: '莘庄', to: '张江高科', time: tMs));
        incRanker = incRanker.advance(trips);
      }

      final freshRanker = AmieHybridRanker.create(
        weights: weights,
        stationNames: stationNames,
        lineMasks: lineMaskList,
        lineMaskMap: lineMaskMap,
        newestFirst: trips,
      );
      final checkTime = DateTime.utc(2026, 3, 15, 0, 15).millisecondsSinceEpoch;
      final a = incRanker.predictWithObservation(trips, '莘庄', checkTime);
      final b = freshRanker.predictWithObservation(trips, '莘庄', checkTime);

      expect(a.observation.candidates.first.stationName, '张江高科');
      expect(a.observation.candidates.first.stationName, b.observation.candidates.first.stationName);
      expect(a.observation.candidates.first.pFinal, closeTo(b.observation.candidates.first.pFinal, 1e-5));
      expect(
        a.observation.computePath,
        AmieComputePath.fastExit,
        reason: 'Unambiguous 12-trip routine should trigger Fast Path early exit',
      );
      expect(incRanker.bayes.bayesUpdates, 12);

      // 3. History deletion rebuilds cleanly without stale state
      final shortened = trips.take(2).toList();
      final afterDel = incRanker.advance(shortened);
      expect(afterDel.historySize, 2);
      expect(afterDel.bayes.bayesUpdates, 2);

      // 4. Utility abstention check on low confidence
      final ab = AmieBayesEpisodicEngine.evaluateUtility(calibratedTopProb: 0.35, isColdStart: false);
      expect(ab.abstained, isTrue);
      expect(ab.expectedUtility, lessThan(0.0));
    },
  );

  testWidgets('AMIE Observatory renders all modules cleanly and responds to test inference, pause & export', (tester) async {
    final c = ToolboxController.inMemory(compactJson, fullJson, amieWeightsBytes: binFile.readAsBytesSync());
    c.setReduceMotion(true);
    addTearDown(c.dispose);
    await tester.pumpWidget(ToolboxApp(controller: c));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('出行智能'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('出行智能'));
    await tester.pumpAndSettle();

    expect(find.text('图谱嵌入'), findsOneWidget);
    expect(c.telemetry.collecting, isTrue);
    await tester.tap(find.text('重新推理'));
    await tester.pumpAndSettle();
    expect(c.telemetry.frames.length, greaterThanOrEqualTo(2));
    expect(c.telemetry.frames.first.trace?.probabilities.length, 415);
    final before = c.telemetry.totalInferences;
    await tester.tap(find.text('回放'));
    await tester.pumpAndSettle();
    expect(c.telemetry.totalInferences, before);
    await tester.tap(find.text('适应'));
    await tester.pumpAndSettle();
    expect(find.text('学习曲线'), findsOneWidget);
    await tester.tap(find.text('张量'));
    await tester.pumpAndSettle();
    expect(find.text('权重显微镜'), findsOneWidget);

    final obs = c.runTestInference(originName: '滴水湖');
    await tester.pumpAndSettle();
    expect(obs, isNotNull);
    expect(obs!.candidates, isNotEmpty);
    expect(c.telemetry.events, isNotEmpty);

    c.toggleLearningPaused();
    expect(c.learningPaused, isTrue);
    final diag = jsonDecode(c.exportNeuralDiagnosticsJson()) as Map<String, dynamic>;
    expect(diag['engineState'], 'PAUSED');
    expect((diag['modelInfo'] as Map)['gradientBackpropParams'], 0);

    await tester.pumpWidget(const SizedBox());
    expect(c.telemetry.collecting, isFalse);
    expect(c.telemetry.frames, isEmpty);
  });

  test('Red-team safety: SHA-256 tamper rejection, unknown origin fallback, pause preservation, atomic reset & clearAllData', () async {
    // 1. Tampered weight blob MUST be rejected via SHA-256 check
    final raw = Uint8List.fromList(binFile.readAsBytesSync());
    raw[raw.length - 1] ^= 0xFF;
    expect(() => AmieFoundationWeights.fromBytes(raw), throwsFormatException);

    // 2. Unknown non-null originName MUST NOT mutate into origin prediction
    final w = AmieFoundationWeights.fromBytes(binFile.readAsBytesSync());
    final ranker = AmieHybridRanker.create(
      weights: w,
      stationNames: stationNames,
      lineMasks: lineMaskList,
      lineMaskMap: lineMaskMap,
      newestFirst: const [],
    );
    final unknownOut = ranker.predictWithObservation(const [], '不存在的虚拟站', DateTime(2026, 6, 15, 8, 30).millisecondsSinceEpoch);
    expect(unknownOut.observation.isOriginTask, isFalse);
    expect(unknownOut.observation.sourceLabel, 'RULE_ONLY');
    expect(unknownOut.observation.fallbackReason, contains('不存在的虚拟站'));

    // 3. Cold-start (N=0) utility decision MUST NOT contradict active recommendation
    final coldOut = ranker.predictWithObservation(const [], '莘庄', DateTime(2026, 6, 15, 8, 30).millisecondsSinceEpoch);
    expect(coldOut.observation.utilityDecision?.abstained, isFalse);

    // 4. Pause-then-ride MUST preserve existing personal posteriors; reset MUST clear cleanly; clearAllData MUST purge telemetry
    final c = ToolboxController.inMemory(compactJson, fullJson, amieWeightsBytes: binFile.readAsBytesSync());
    final now = DateTime(2026, 6, 15, 18, 0).millisecondsSinceEpoch;
    for (var i = 4; i >= 1; i--) {
      c.addRideRecord(
        originName: '莘庄',
        destName: '张江高科',
        singleFare: 5,
        hasBusBefore: false,
        hasBusAfter: false,
        busFare: 2,
        dateMillis: now - i * 86400000,
      );
    }
    await c.learningSettled;
    expect(c.amieRanker!.bayes.bayesUpdates, 4);

    // Pause learning, add a new ride -> existing 4 Bayesian updates MUST stay intact!
    c.toggleLearningPaused();
    c.addRideRecord(
      originName: '人民广场',
      destName: '徐家汇',
      singleFare: 4,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2,
      dateMillis: now - 3600000,
    );
    expect(c.amieRanker!.bayes.bayesUpdates, 4);

    // Atomic reset clears posteriors & observation and advances learnAfter
    c.resetPersonalV3Weights();
    expect(c.amieRanker!.bayes.bayesUpdates, 0);
    expect(c.telemetry.lastObservation, isNull);
    expect(c.trainingTrips, isEmpty);

    // clearAllData purges telemetry events in RAM
    c.runTestInference(originName: '莘庄');
    expect(c.telemetry.events, isNotEmpty);
    c.clearAllData();
    expect(c.telemetry.events, isEmpty);
    expect(c.telemetry.lastObservation, isNull);
    c.dispose();
  });
}
