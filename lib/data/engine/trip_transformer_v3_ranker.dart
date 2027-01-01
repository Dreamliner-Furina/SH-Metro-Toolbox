// Trip Transformer V3 在线竞争排序与端侧持续学习封装。
// 保留传统规则（historyPolicy）与 6 路统计专家（TaskPolicy）作为竞争对照与安全回退，
// 同时提供 0 历史冷启动全路网预测、未见车站召回、1-20 笔少样本快速适应与真实遥测导出。

import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart';
import 'neural_telemetry.dart';
import 'trip_transformer_v3.dart';

class TripTransformerV3Ranker {
  TripTransformerV3Ranker._({
    required this.engine,
    required this.lineMaskMap,
    required this.adapter,
    required this.startPolicy,
    required this.endPolicy,
  });

  final TripTransformerV3Engine engine;
  final Map<String, int> lineMaskMap;
  final V3PersonalAdapter adapter;
  final TaskPolicy startPolicy;
  final TaskPolicy endPolicy;

  final List<Trip> _past = [];
  int historySize = 0;
  int lastTrainMicros = 0;

  final ReplayScore v3StartVsRule = ReplayScore();
  final ReplayScore v3EndVsRule = ReplayScore();
  final ReplayScore v3StartVsStats = ReplayScore();
  final ReplayScore v3EndVsStats = ReplayScore();

  static const int maxHistory = LocalDestinationRanker.maxHistory;

  bool get ready =>
      engine.weights.totalParams > 0 &&
      (historySize < 8 || startPolicy.enabled || endPolicy.enabled || v3StartVsRule.enabled || v3EndVsRule.enabled);

  static TripTransformerV3Ranker create({
    required TripTransformerV3Weights weights,
    required List<String> stationNames,
    required Int64List lineMasks,
    required Map<String, int> lineMaskMap,
    required List<Trip> newestFirst,
    bool trainPersonal = true,
  }) {
    final engine = TripTransformerV3Engine(
      weights: weights,
      stationNames: stationNames,
      lineMasks: lineMasks,
    );
    final adapter = V3PersonalAdapter(
      dModel: weights.dModel,
      nHeads: weights.nHeads,
      nStations: weights.nStations,
      rank: weights.loraRank,
    );
    final ranker = TripTransformerV3Ranker._(
      engine: engine,
      lineMaskMap: lineMaskMap,
      adapter: adapter,
      startPolicy: TaskPolicy(MemoryCue.values.toSet()),
      endPolicy: TaskPolicy(MemoryCue.values.toSet()),
    );
    return ranker.advance(newestFirst, trainPersonal: trainPersonal);
  }

  /// Strict causal test-then-train replay over personal trip history.
  /// Preserves incremental == fresh equivalence on append and full rebuild on edit/eviction.
  TripTransformerV3Ranker advance(List<Trip> newestFirst, {bool trainPersonal = true}) {
    final watch = Stopwatch()..start();
    final events = newestFirst.take(maxHistory).toList()..sort((a, b) => a.time.compareTo(b.time));
    if (_past.isNotEmpty &&
        (events.length <= _past.length ||
            events[_past.length].time <= _past.first.time ||
            _past.indexed.any((e) => e.$2 != events[_past.length - 1 - e.$1]))) {
      return create(
        weights: engine.weights,
        stationNames: engine.stationNames,
        lineMasks: engine.lineMasks,
        lineMaskMap: lineMaskMap,
        newestFirst: newestFirst,
        trainPersonal: trainPersonal,
      );
    }

    historySize = events.length;
    final past = _past;
    for (var n = past.length; n < events.length;) {
      final trip = events[n];
      var end = n + 1;
      while (end < events.length && events[end].time == trip.time) {
        end++;
      }
      // Simultaneous groups enter history without training on each other.
      if (end == n + 1) {
        for (final origin in <String?>[null, trip.from]) {
          final isOrigin = origin == null;
          final actual = isOrigin ? trip.from : trip.to;
          final base = historyPolicy(past, origin, trip.time);
          final ruleOrder = stationOrder(base);
          final ruleTop = ruleOrder.firstOrNull;

          final res = engine.infer(
            past,
            origin,
            trip.time,
            adapter: adapter,
            trainTargetName: trainPersonal ? actual : null,
            ruleTopName: ruleTop,
            captureAttention: false,
          );

          final v3Order = _topStationsFromProbs(res.probs, limit: 5);
          final policy = isOrigin ? startPolicy : endPolicy;
          final mix = _mergeWithHistory(base, res.probs, res.copyGate, includeUnseen: past.length < 16);

          if (past.length >= 1) {
            final v3RuleScore = isOrigin ? v3StartVsRule : v3EndVsRule;
            v3RuleScore.updates++;
            v3RuleScore.observe(ruleOrder, v3Order, actual);
          }
          if (past.length >= 3) {
            policy.observe(past, origin, trip.time, base, mix, actual, true);
          }
        }
      }
      past.insertAll(0, events.sublist(n, end));
      n = end;
    }

    watch.stop();
    lastTrainMicros = watch.elapsedMicroseconds;
    return this;
  }

  List<String> _topStationsFromProbs(Float32List probs, {int limit = 8}) {
    final topIdx = <int>[];
    final topVal = <double>[];
    for (var s = 0; s < probs.length; s++) {
      final v = probs[s];
      if (v <= 0) continue;
      if (topIdx.length < limit) {
        topIdx.add(s);
        topVal.add(v);
      } else {
        var minPos = 0;
        for (var j = 1; j < topVal.length; j++) {
          if (topVal[j] < topVal[minPos]) minPos = j;
        }
        if (v > topVal[minPos]) {
          topIdx[minPos] = s;
          topVal[minPos] = v;
        }
      }
    }
    final order = List<int>.generate(topIdx.length, (i) => i)..sort((a, b) => topVal[b].compareTo(topVal[a]));
    return [for (final i in order) engine.stationNames[topIdx[i]]];
  }

  Scores _mergeWithHistory(Scores base, Float32List probs, double copyGate, {required bool includeUnseen}) {
    final out = <String, Candidate>{...base};
    final peak = base.isEmpty ? 3.5 : base.values.map((e) => e.score).reduce(math.max);
    final topNames = _topStationsFromProbs(probs, limit: 8);
    final strongest = topNames.isEmpty ? 0.0 : probs[engine.nameToId[topNames.first]!].toDouble();
    if (!strongest.isFinite || strongest < 0.04) return base;

    // Cold-start / unseen-station recall: allow Foundation Top-K into candidate pool!
    if (includeUnseen) {
      for (final name in topNames.take(6)) {
        final sid = engine.nameToId[name]!;
        final p = probs[sid].toDouble();
        if (p < 0.03) continue;
        final existing = out[name];
        final foundationBoost = math.max(peak, 3.0) * p * 1.15;
        if (existing == null) {
          out[name] = (score: foundationBoost, reason: 'V3 基座推荐', priority: 72);
        } else {
          out[name] = (
            score: existing.score + foundationBoost * 0.65,
            reason: existing.priority >= 78 ? existing.reason : 'V3 基座融合',
            priority: math.max(existing.priority, 78),
          );
        }
      }
      return out;
    }

    // Mature regime: smooth probability fusion preserving rule/stat stability.
    if (strongest < 0.34) return base;
    final alpha = ((strongest - 0.24) * 1.15).clamp(0.0, 0.72);
    for (final e in base.entries) {
      final sid = engine.nameToId[e.key];
      final p = sid == null ? 0.0 : probs[sid].toDouble();
      final blended = e.value.score * (1.0 - alpha) + alpha * peak * (p / strongest);
      out[e.key] = (score: blended, reason: e.value.reason, priority: e.value.priority);
    }
    // Promote high-confidence V3 top pick cleanly
    if (strongest >= 0.54 && topNames.isNotEmpty) {
      final best = topNames.first;
      final curTop = stationOrder(out).firstOrNull;
      if (curTop != null && best != curTop) {
        final boost = out[curTop]!.score + 0.002;
        out[best] = (
          score: math.max(out[best]?.score ?? 0.0, boost),
          reason: copyGate >= 0.45 ? 'V3 循环推理' : 'V3 基座推荐',
          priority: 89,
        );
      }
    }
    return out;
  }

  /// Run full observable prediction returning both scores for CommuteMentalModel
  /// and a rich real PredictionObservation for the Transformer Console!
  ({Scores scores, PredictionObservation observation}) predictWithObservation(
    List<Trip> recent,
    String? originName,
    int nowMs, {
    bool neuralEnabled = true,
  }) {
    final base = historyPolicy(recent, originName, nowMs);
    final visited = <String>{
      for (final t in recent) ...[t.from, t.to],
    };
    final policy = originName == null ? startPolicy : endPolicy;

    // Statistical 6-cue memory competitor
    final statMass = <String, double>{};
    Scores memScores = base;
    if (recent.isNotEmpty && recent.first.time < nowMs) {
      if (recent.length == _past.length && !recent.indexed.any((e) => e.$2 != _past[e.$1])) {
        // Lightweight stat vote summary for observer breakdown
        final dt = shanghaiClock(nowMs);
        final work = workingDay(dt);
        var tot = 0.0;
        for (final t in recent) {
          if (originName != null && t.from != originName) continue;
          final st = originName == null ? t.from : t.to;
          final then = shanghaiClock(t.time);
          final diff = ((dt.hour - then.hour) * 60 + dt.minute - then.minute).abs();
          final clock = math.exp(-math.min(diff, 1440 - diff) / 80.0);
          final decay = math.exp(-(nowMs - t.time) / (86400000.0 * 35.0));
          final w = clock * decay * (work == workingDay(then) ? 1.4 : 0.7);
          statMass[st] = (statMass[st] ?? 0.0) + w;
          tot += w;
        }
        if (tot > 0) {
          statMass.updateAll((_, v) => v / tot);
        }
      }
      memScores = base;
    }

    if (!neuralEnabled) {
      final top = stationOrder(base).take(6).toList();
      final obs = PredictionObservation(
        timestampMs: nowMs,
        originName: originName,
        isOriginTask: originName == null,
        sourceLabel: 'RULE',
        fallbackReason: '神经推理开关已关闭',
        copyGate: 0.0,
        latencyMicros: 0,
        historyCount: recent.length,
        candidates: [
          for (final name in top)
            CandidateBreakdown(
              stationName: name,
              finalScore: base[name]!.score,
              pFinal: 0.0,
              pGlobal: 0.0,
              pPtr: 0.0,
              statMass: statMass[name] ?? 0.0,
              ruleScore: base[name]!.score,
              isUnseen: !visited.contains(name),
              reason: base[name]!.reason,
            ),
        ],
        attentions: const [],
        memoryLabels: const [],
        memoryAgesDays: const [],
        visitedStations: visited,
      );
      return (scores: base, observation: obs);
    }

    // Run REAL Trip Transformer V3 forward pass (works for N=0..96!)
    final res = engine.infer(
      recent,
      originName,
      nowMs,
      adapter: adapter,
      captureAttention: true,
    );

    final v3Gate = originName == null ? v3StartVsRule : v3EndVsRule;
    final isColdStart = recent.length < 16;
    final canServeV3 = isColdStart || !v3Gate.recentDecline;

    String sourceLabel;
    String? fallbackReason;
    Scores finalScores;

    if (!canServeV3) {
      sourceLabel = 'RULE_FALLBACK';
      fallbackReason = '近期 8 笔回放净收益为负，自动保护回退';
      finalScores = memScores;
    } else if (recent.isEmpty) {
      sourceLabel = 'V3_FOUNDATION';
      finalScores = _mergeWithHistory(base, res.probs, res.copyGate, includeUnseen: true);
    } else if (isColdStart) {
      sourceLabel = 'V3_FEWSHOT';
      finalScores = _mergeWithHistory(base, res.probs, res.copyGate, includeUnseen: true);
    } else {
      sourceLabel = 'V3_HYBRID';
      finalScores = _mergeWithHistory(base, res.probs, res.copyGate, includeUnseen: false);
    }

    // Assemble top-6 real candidate breakdowns for the Console Prediction Observer
    final ordered = stationOrder(finalScores);
    final topList = ordered.take(6).toList();
    // Ensure highest V3 probability station is visible even if unseen in mature mode
    final v3TopNames = _topStationsFromProbs(res.probs, limit: 3);
    for (final vn in v3TopNames) {
      if (!topList.contains(vn) && topList.length < 6) {
        topList.add(vn);
      }
    }

    final candidates = <CandidateBreakdown>[];
    for (final name in topList) {
      final sid = engine.nameToId[name];
      final pFinal = sid == null ? 0.0 : res.probs[sid].toDouble();
      final pGlobal = sid == null ? 0.0 : res.pGlobal[sid].toDouble();
      final pPtr = sid == null ? 0.0 : res.pPtr[sid].toDouble();
      final c = finalScores[name];
      candidates.add(
        CandidateBreakdown(
          stationName: name,
          finalScore: c?.score ?? pFinal,
          pFinal: pFinal,
          pGlobal: pGlobal,
          pPtr: pPtr,
          statMass: statMass[name] ?? 0.0,
          ruleScore: base[name]?.score ?? 0.0,
          isUnseen: !visited.contains(name),
          reason: c?.reason ?? (visited.contains(name) ? 'V3 序列指针' : 'V3 基座召回'),
        ),
      );
    }

    final memLabels = [for (final sid in res.memoryStationIds) engine.stationNames[sid]];
    final memAges = [for (final a in res.memoryAgesDays) a.toDouble()];

    final obs = PredictionObservation(
      timestampMs: nowMs,
      originName: originName,
      isOriginTask: originName == null,
      sourceLabel: sourceLabel,
      fallbackReason: fallbackReason,
      copyGate: res.copyGate,
      latencyMicros: res.latencyMicros,
      historyCount: recent.length,
      candidates: candidates,
      attentions: res.attentions,
      memoryLabels: memLabels,
      memoryAgesDays: memAges,
      visitedStations: visited,
    );
    return (scores: finalScores, observation: obs);
  }

  Scores rank(List<Trip> recent, String? originName, int nowMs) =>
      predictWithObservation(recent, originName, nowMs).scores;

  List<LayerParamSpec> allLayerSpecs() => [
        ...engine.weights.frozenLayerSpecs(),
        ...adapter.trainableLayerSpecs(),
      ];

  Map<String, Object?> modelInfoMap() => {
        'modelName': engine.weights.modelName,
        'version': 'V3.${engine.weights.version}',
        'totalParams': engine.weights.totalParams,
        'trainableParams': adapter.trainableParamCount,
        'frozenParams': engine.weights.totalParams,
        'weightBytes': engine.weights.weightBytes,
        'dtype': '${engine.weights.dtype.toUpperCase()}→FP32',
        'backend': 'Pure Dart AOT · Isolate',
        'dModel': engine.weights.dModel,
        'nHeads': engine.weights.nHeads,
        'ffDim': engine.weights.ffDim,
        'nLoops': engine.weights.nLoops,
        'loraRank': adapter.rank,
        'sha256': engine.weights.blobSha256,
        'historySize': historySize,
        'adaptSteps': adapter.steps,
        'driftEvents': adapter.driftEvents,
        'emaLoss': double.parse(adapter.emaLoss.toStringAsFixed(4)),
        'personalDeltaNorm': double.parse(adapter.personalDeltaNorm.toStringAsFixed(4)),
      };
}
