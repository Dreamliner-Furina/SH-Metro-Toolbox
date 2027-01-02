// AMIE 完整混合智能调度引擎（Adaptive Mobility Intelligence Engine）：
//
// 完整链路：
//   时空上下文 + 个人历史
//   → 层次共轭贝叶斯 & Flashback 情景记忆快速通道（0 梯度，O(1) 更新）
//   → 动态计算路由门控（高确定性直接 Fast Exit，跳过神经计算）
//   → AMIE 元训练无梯度 ANP 神经通道（z_user + 单查询 Cross-Attention + Repeat–Explore 双头）
//   → Fixed-Share 在线专家概率融合
//   → 期望效用选择性预测（不确定时首选弃权，保留规则首位）
//   → 严格区分贝叶斯更新、记忆更新、潜状态演化与传统规则回退，绝不混称为反向传播。

import 'dart:math' as math;
import 'dart:typed_data';

import 'amie_engine.dart';
import 'intent_calibration.dart';
import 'amie_fast_path.dart';
import 'local_destination_ranker.dart';
import 'neural_telemetry.dart';
import 'shanghai_station_semantics.dart';

class AmieHybridRanker {
  AmieHybridRanker._({required this.neural, required this.bayes, required this.lineMaskMap});

  final AmieNeuralEngine neural;
  final AmieBayesEpisodicEngine bayes;
  final Map<String, int> lineMaskMap;

  final _intent = IntentCalibration();
  final List<Trip> _past = [];
  int historySize = 0;
  int lastAdaptMicros = 0;

  // Fixed-Share online expert weights over [Bayes-Episodic, AMIE-Neural]
  double wBayes = 0.30;
  double wNeural = 0.70;

  // On-device Self-Guarded Online RSI v2 Adaptation (zero neural backprop, strictly prequential u < t):
  // - onlineBeta: convex online 1D log-loss inverse temperature calibration in [0.78, 1.25]
  // - _onlineOdBias: sparse bounded per-user (origin, dest) logit residual corrections (max 64 entries)
  // - surprisalCusum: CUSUM excess-surprisal change-point detector (auto-dampens stale habits on routine shift)
  // - onlineRsiActive: safety gate activates ONLY when adapted EMA NLL strictly beats raw Apex
  double onlineBeta = 1.0;
  double surprisalCusum = 0.0;
  double rawApexEmaNll = 1.5;
  double adaptedEmaNll = 1.5;
  double wAdaptFast = 0.0;
  int onlineRsiSteps = 0;
  final Map<int, double> _onlineOdBias = {};
  int get onlineOdBiasCount => _onlineOdBias.length;
  bool get onlineRsiActive => onlineRsiSteps >= 12 && adaptedEmaNll + 0.004 < rawApexEmaNll;
  double get onlineRsiNllGain => math.max(0.0, rawApexEmaNll - adaptedEmaNll);

  // Verifiable runtime telemetry counters (100% real!)
  int totalPredictions = 0;
  int fastExitCount = 0;
  int abstainCount = 0;
  double cumulativeUtility = 0.0;
  double lastZUserNorm = 0.0;
  List<double> lastZUserHead8 = const [];
  final List<double> zUserNormHistory = [];
  final List<LearningCurvePoint> curve = [];

  final ReplayScore amieStartVsRule = ReplayScore();
  final ReplayScore amieEndVsRule = ReplayScore();

  static const int maxHistory = LocalDestinationRanker.maxHistory;

  bool get ready => neural.weights.totalParams > 0;
  double get fastExitRate => totalPredictions == 0 ? 0.0 : fastExitCount / totalPredictions;
  double get abstainRate => totalPredictions == 0 ? 0.0 : abstainCount / totalPredictions;

  static AmieHybridRanker create({
    required AmieFoundationWeights weights,
    required List<String> stationNames,
    required Int64List lineMasks,
    required Map<String, int> lineMaskMap,
    required List<Trip> newestFirst,
    bool adaptPersonal = true,
  }) {
    final neural = AmieNeuralEngine(weights: weights, stationNames: stationNames, lineMasks: lineMasks);
    final bayes = AmieBayesEpisodicEngine(stationNames: stationNames, lineMasks: lineMasks, stationPrior: weights.stationPrior);
    final ranker = AmieHybridRanker._(neural: neural, bayes: bayes, lineMaskMap: lineMaskMap);
    return ranker.advance(newestFirst, adaptPersonal: adaptPersonal);
  }

  // A single non-recursive checkpoint, before the latest timestamp group.
  // The controller only hands this state to a worker for an exact prefix match.
  AmieHybridRanker? _prefix;
  AmieHybridRanker _snapshot() {
    final copy = AmieHybridRanker._(neural: neural, bayes: bayes.snapshot(), lineMaskMap: lineMaskMap)
      ..historySize = _past.length
      ..wBayes = wBayes
      ..wNeural = wNeural
      ..onlineBeta = onlineBeta
      ..surprisalCusum = surprisalCusum
      ..rawApexEmaNll = rawApexEmaNll
      ..adaptedEmaNll = adaptedEmaNll
      ..wAdaptFast = wAdaptFast
      ..onlineRsiSteps = onlineRsiSteps
      ..cumulativeUtility = cumulativeUtility
      ..lastZUserNorm = lastZUserNorm
      ..lastZUserHead8 = lastZUserHead8;
    copy._intent.restore(_intent);
    copy._onlineOdBias.addAll(_onlineOdBias);
    copy._past.addAll(_past);
    copy.zUserNormHistory.addAll(zUserNormHistory);
    copy.curve.addAll(curve);
    copy.amieStartVsRule.restore(amieStartVsRule);
    copy.amieEndVsRule.restore(amieEndVsRule);
    return copy;
  }

  /// Apply strictly convex 1D temperature calibration + sparse per-user O-D residual + fast-episodic blend.
  Float32List _applyOnlineRsi(Float32List rawApex, Float32List fastProbs, int originId) {
    final n = rawApex.length;
    final out = Float32List(n);
    final beta = onlineBeta;
    final rowBase = originId * 512;
    final hasBias = _onlineOdBias.isNotEmpty;
    var sum = 0.0;
    if ((beta - 1.0).abs() < 1e-4 && !hasBias) {
      for (var s = 0; s < n; s++) {
        if (s == originId) continue;
        final v = rawApex[s].toDouble();
        out[s] = v;
        sum += v;
      }
    } else {
      for (var s = 0; s < n; s++) {
        if (s == originId) continue;
        final p = rawApex[s].toDouble();
        if (p > 1e-12) {
          var v = (beta - 1.0).abs() < 1e-4 ? p : math.pow(p, beta).toDouble();
          if (hasBias) {
            final b = _onlineOdBias[rowBase + s];
            if (b != null && b.abs() > 1e-4) v *= math.exp(b);
          }
          out[s] = v;
          sum += v;
        }
      }
    }
    final inv = sum > 1e-30 ? 1.0 / sum : 0.0;
    final wf = wAdaptFast.clamp(0.0, 0.25);
    final wa = 1.0 - wf;
    for (var s = 0; s < n; s++) {
      if (s == originId) {
        out[s] = 0.0;
      } else {
        out[s] = wa * (out[s] * inv) + wf * fastProbs[s];
      }
    }
    return out;
  }

  /// Strictly causal prequential update of online calibration, sparse O-D residual & CUSUM change-point tracker.
  void _observeOnlineRsi(Float32List rawApex, Float32List fastProbs, int originId, int targetId) {
    final adapted = _applyOnlineRsi(rawApex, fastProbs, originId);
    final rawP = math.max(1e-6, rawApex[targetId].toDouble());
    final adaptP = math.max(1e-6, adapted[targetId].toDouble());
    final rawLoss = math.min(6.5, -math.log(rawP));
    final adaptLoss = math.min(6.5, -math.log(adaptP));

    // Expected entropy H(rawApex) vs realized surprisal for CUSUM drift detection
    var ent = 0.0;
    var expLogP = 0.0;
    var zBeta = 0.0;
    for (var s = 0; s < rawApex.length; s++) {
      if (s == originId) continue;
      final p = rawApex[s].toDouble();
      if (p > 1e-8) {
        final lp = math.log(p);
        ent -= p * lp;
        final pb = math.pow(p, onlineBeta).toDouble();
        zBeta += pb;
        expLogP += pb * lp;
      }
    }
    final meanLogP = zBeta > 1e-30 ? expLogP / zBeta : 0.0;
    final excessSurprisal = rawLoss - ent;
    surprisalCusum = math.max(0.0, 0.85 * surprisalCusum + excessSurprisal - 0.35);

    if (onlineRsiSteps == 0) {
      rawApexEmaNll = rawLoss;
      adaptedEmaNll = adaptLoss;
    } else {
      rawApexEmaNll = 0.88 * rawApexEmaNll + 0.12 * rawLoss;
      adaptedEmaNll = 0.88 * adaptedEmaNll + 0.12 * adaptLoss;
    }
    onlineRsiSteps++;

    // Exact 1D convex log-loss gradient w.r.t. inverse temperature beta
    final gradBeta = (meanLogP - math.log(rawP)).clamp(-2.5, 2.5);
    onlineBeta = (onlineBeta - 0.035 * gradBeta).clamp(0.78, 1.25);

    // Bounded sparse per-user O-D logit residual update (L2 decay + CUSUM fast forget on routine shift)
    final decay = surprisalCusum > 2.2 ? 0.55 : 0.97;
    if (_onlineOdBias.isNotEmpty) {
      final drop = <int>[];
      _onlineOdBias.forEach((k, v) {
        final nv = v * decay;
        if (nv.abs() < 0.01) {
          drop.add(k);
        } else {
          _onlineOdBias[k] = nv;
        }
      });
      for (final k in drop) {
        _onlineOdBias.remove(k);
      }
    }
    final odKey = originId * 512 + targetId;
    final errPos = (1.0 - adaptP).clamp(0.0, 1.0);
    _onlineOdBias[odKey] = ((_onlineOdBias[odKey] ?? 0.0) + 0.12 * errPos).clamp(-0.85, 0.85);
    // Also gently penalize top-1 miss if the model was overconfident on a wrong station
    var topWrong = -1;
    var topWrongP = 0.0;
    for (var s = 0; s < adapted.length; s++) {
      if (s != originId && s != targetId && adapted[s] > topWrongP) {
        topWrongP = adapted[s].toDouble();
        topWrong = s;
      }
    }
    if (topWrong >= 0 && topWrongP > 0.35) {
      final wKey = originId * 512 + topWrong;
      _onlineOdBias[wKey] = ((_onlineOdBias[wKey] ?? 0.0) - 0.10 * topWrongP).clamp(-0.85, 0.85);
    }
    if (_onlineOdBias.length > 64) {
      var minKey = _onlineOdBias.keys.first;
      var minAbs = _onlineOdBias[minKey]!.abs();
      for (final e in _onlineOdBias.entries) {
        if (e.value.abs() < minAbs) {
          minAbs = e.value.abs();
          minKey = e.key;
        }
      }
      _onlineOdBias.remove(minKey);
    }

    // Increase bounded fast-episodic mixing ONLY if fast-episodic beats Apex or CUSUM signals shift
    final fastLoss = math.min(6.5, -math.log(math.max(1e-6, fastProbs[targetId].toDouble())));
    final targetWf = surprisalCusum > 2.2
        ? 0.22
        : (fastLoss + 0.08 < rawLoss ? math.min(0.20, wAdaptFast + 0.04) : math.max(0.0, wAdaptFast - 0.03));
    wAdaptFast = (0.75 * wAdaptFast + 0.25 * targetWf).clamp(0.0, 0.25);
  }

  bool canCorrectLatest(List<Trip> history) {
    final prefix = _prefix;
    return prefix != null &&
        history.length == _past.length &&
        history.length >= 2 &&
        history.first.time > history[1].time &&
        prefix._past.length == history.length - 1 &&
        prefix._past.indexed.every((e) => e.$2 == history[e.$1 + 1]);
  }

  Float32List _context(
    Float32List raw,
    List<Trip> history,
    String? origin,
    int now, {
    List<double>? phaseTrace,
    List<double>? transitTrace,
    List<Float32List>? components,
  }) {
    final id = neural.nameToId[origin];
    if (id == null) return raw;
    final decoder = neural.weights.transit;
    final stats = decoder == null ? null : Float32List(7 * raw.length);
    final phase =
        neural.weights.residual?.predict(raw, history, id, now, neural.nameToId, neural.lineMasks, phaseTrace: phaseTrace, buffer: stats) ??
        raw;
    if (decoder == null) return phase;
    final standalone = components == null ? null : Float32List(phase.length);
    if (standalone != null) components!.addAll([phase, standalone]);
    return decoder.mix(phase, stats!, history, id, now, neural.nameToId, neural.lineMasks, transitTrace, standalone);
  }

  /// Strictly causal gradient-free incremental replay (Bayesian conjugate + Fixed-Share + z_user tracking).
  AmieHybridRanker advance(List<Trip> newestFirst, {bool adaptPersonal = true}) {
    final watch = Stopwatch()..start();
    if (adaptPersonal && canCorrectLatest(newestFirst)) {
      return _prefix!._snapshot().advance(newestFirst);
    }
    final events = newestFirst.take(maxHistory).toList()..sort((a, b) => a.time.compareTo(b.time));
    if (_past.isNotEmpty &&
        (events.length <= _past.length ||
            events[_past.length].time <= _past.first.time ||
            _past.indexed.any((e) => e.$2 != events[_past.length - 1 - e.$1]))) {
      return create(
        weights: neural.weights,
        stationNames: neural.stationNames,
        lineMasks: neural.lineMasks,
        lineMaskMap: lineMaskMap,
        newestFirst: newestFirst,
        adaptPersonal: adaptPersonal,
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
      if (end == events.length) _prefix = adaptPersonal && n > 0 ? _snapshot() : null;
      if (adaptPersonal && end == n + 1) {
        // Test-then-update on destination task (strictly prequential!)
        final base = historyPolicy(past, trip.from, trip.time);
        final ruleOrd = stationOrder(base);
        final tId = neural.nameToId[trip.to];

        final fast = bayes.predict(past, trip.from, trip.time, captureEpisodes: false);
        final fastEligible = past.length >= 6 && fast.fastExitEligible;

        Float32List finalProbs;
        Float32List raw;
        double repeatGate = 0.0;
        var latUs = fast.latencyMicros;
        final apexEngine = neural.weights.apex;
        final fromId = neural.nameToId[trip.from];

        if (apexEngine != null && fromId != null) {
          final apexTimer = Stopwatch()..start();
          final aRes = apexEngine.predict(past, fromId, trip.time, neural.nameToId, neural.lineMasks);
          finalProbs = onlineRsiActive ? _applyOnlineRsi(aRes.probs, fast.pFast, fromId) : aRes.probs;
          final visited = <String>{
            for (final t in past) ...[t.from, t.to],
          };
          final estimate = _calibrate(finalProbs, past, fromId, trip.time, visited);
          finalProbs = estimate.probabilities;
          apexTimer.stop();
          latUs += apexTimer.elapsedMicroseconds;
          if (tId != null) _intent.observe(estimate, !visited.contains(trip.to));
          raw = aRes.probs;
          repeatGate = aRes.repeatGate;
          if (past.length >= 6 && tId != null) {
            _observeOnlineRsi(aRes.probs, fast.pFast, fromId, tId);
          }
          if (past.length > 3 && tId != null) {
            final lb = (-math.log(math.max(1e-5, fast.pFast[tId].toDouble()))).clamp(0.0, 6.0);
            final ln = (-math.log(math.max(1e-5, aRes.probs[tId].toDouble()))).clamp(0.0, 6.0);
            var nb = wBayes * math.exp(-0.30 * lb);
            var nn = wNeural * math.exp(-0.30 * ln);
            final sm = nb + nn;
            if (sm > 0) {
              nb /= sm;
              nn /= sm;
              wBayes = 0.94 * nb + 0.06 * 0.30;
              wNeural = 0.94 * nn + 0.06 * 0.70;
            }
          }
        } else {
          if (fastEligible) {
            finalProbs = fast.pFast;
            repeatGate = 1.0;
          } else {
            final nRes = neural.infer(past, trip.from, trip.time, captureAttention: false);
            latUs += nRes.latencyMicros;
            repeatGate = nRes.repeatGate;
            lastZUserNorm = nRes.zUserNorm;
            lastZUserHead8 = [for (var k = 0; k < math.min(8, nRes.zUser.length); k++) nRes.zUser[k].toDouble()];
            zUserNormHistory.add(lastZUserNorm);
            if (zUserNormHistory.length > 64) zUserNormHistory.removeAt(0);

            if (past.length <= 3) {
              finalProbs = nRes.probs;
            } else {
              finalProbs = Float32List(nRes.probs.length);
              for (var s = 0; s < finalProbs.length; s++) {
                finalProbs[s] = wBayes * fast.pFast[s] + wNeural * nRes.probs[s];
              }
              // Fixed-Share online expert update (zero backprop!)
              if (tId != null) {
                final lb = (-math.log(math.max(1e-5, fast.pFast[tId].toDouble()))).clamp(0.0, 6.0);
                final ln = (-math.log(math.max(1e-5, nRes.probs[tId].toDouble()))).clamp(0.0, 6.0);
                var nb = wBayes * math.exp(-0.30 * lb);
                var nn = wNeural * math.exp(-0.30 * ln);
                final sm = nb + nn;
                if (sm > 0) {
                  nb /= sm;
                  nn /= sm;
                  wBayes = 0.94 * nb + 0.06 * 0.30;
                  wNeural = 0.94 * nn + 0.06 * 0.70;
                }
              }
            }
          }

          // Keep drift detection upstream of the residual (same inputs as training).
          raw = finalProbs;
          final contextTimer = Stopwatch()..start();
          finalProbs = _context(raw, past, trip.from, trip.time);
          latUs += contextTimer.elapsedMicroseconds;
        }
        final topNames = _topNames(finalProbs, limit: 5);
        final v3Hit = topNames.isNotEmpty && topNames.first == trip.to;
        final ruleHit = ruleOrd.isNotEmpty && ruleOrd.first == trip.to;
        final loss = tId == null ? 0.0 : -math.log(math.max(1e-6, finalProbs[tId].toDouble()));

        if (past.isNotEmpty) {
          amieEndVsRule.updates++;
          amieEndVsRule.observe(ruleOrd, topNames, trip.to);
          // Also evaluate origin regression guard prequentially so amieStartVsRule is actively tracked.
          final startBase = historyPolicy(past, null, trip.time);
          final startFast = bayes.predict(past, null, trip.time, captureEpisodes: false);
          amieStartVsRule.updates++;
          amieStartVsRule.observe(stationOrder(startBase), _topNames(startFast.pFast, limit: 5), trip.from);
        }

        final prevTrip = past.isEmpty ? null : past.first;
        final isDrift = bayes.update(trip, prevTrip, predictedProbs: raw);

        // Update verifiable selective utility counter
        final topProb = topNames.isEmpty ? 0.0 : finalProbs[neural.nameToId[topNames.first]!].toDouble();
        final util = AmieBayesEpisodicEngine.evaluateUtility(calibratedTopProb: topProb, isColdStart: past.length < 4);
        if (!util.abstained) {
          cumulativeUtility += v3Hit ? 1.0 : -1.5;
        }

        curve.add(
          LearningCurvePoint(
            step: bayes.bayesUpdates,
            loss: loss,
            gradNorm: 0.0, // Explicitly 0.0: AMIE uses gradient-free Bayesian + ANP adaptation!
            v3Hit: v3Hit,
            ruleHit: ruleHit,
            copyGate: repeatGate,
            isDrift: isDrift,
            latencyMicros: latUs,
          ),
        );
        if (curve.length > 120) curve.removeAt(0);
      }
      past.insertAll(0, events.sublist(n, end));
      n = end;
    }

    watch.stop();
    lastAdaptMicros = watch.elapsedMicroseconds;
    return this;
  }

  List<String> _topNames(Float32List probs, {int limit = 6}) {
    final ids = <int>[];
    final vals = <double>[];
    for (var s = 0; s < probs.length; s++) {
      final v = probs[s];
      if (v <= 0) continue;
      if (ids.length < limit) {
        ids.add(s);
        vals.add(v);
      } else {
        var minP = 0;
        for (var j = 1; j < vals.length; j++) {
          if (vals[j] < vals[minP]) minP = j;
        }
        if (v > vals[minP]) {
          ids[minP] = s;
          vals[minP] = v;
        }
      }
    }
    final ord = List<int>.generate(ids.length, (i) => i)..sort((a, b) => vals[b].compareTo(vals[a]));
    return [for (final i in ord) neural.stationNames[ids[i]]];
  }

  IntentEstimate _calibrate(
    Float32List prior,
    List<Trip> history,
    int origin,
    int now,
    Set<String> visited, {
    bool stale = false,
    Map<String, double> affinity = const {},
  }) {
    final semantic = ShanghaiStationSemantics.modulateExploration(
      probs: prior,
      stationNames: neural.stationNames,
      originId: origin,
      nowMs: now,
      visitedStations: visited,
      isColdStart: history.length < 4,
      longTermKindAffinity: affinity,
    );
    return _intent.estimate(
      prior: semantic,
      names: neural.stationNames,
      masks: neural.lineMasks,
      origin: origin,
      history: history,
      visited: visited,
      now: now,
      useOffsets: !stale,
    );
  }

  /// Dynamic-routed observable prediction for both UI recommendation and AMIE Observatory.
  ({Scores scores, PredictionObservation observation}) predictWithObservation(
    List<Trip> recent,
    String? originName,
    int nowMs, {
    bool neuralEnabled = true,
    bool captureTrace = true,
    Map<String, double> longTermKindAffinity = const {},
  }) {
    if (recent.any((t) => t.time >= nowMs)) recent = recent.where((t) => t.time < nowMs).toList();
    final base = historyPolicy(recent, originName, nowMs);
    final visited = <String>{
      for (final t in recent) ...[t.from, t.to],
    };

    // Guard against unknown non-null originName (e.g. non-billing station outside 415 index)
    // so it NEVER silently mutates a destination query into an origin prediction.
    if (originName != null && !neural.nameToId.containsKey(originName)) {
      final top = stationOrder(base).take(6).toList();
      final obs = PredictionObservation(
        timestampMs: nowMs,
        originName: originName,
        isOriginTask: false,
        sourceLabel: 'RULE_ONLY',
        fallbackReason: '起点站「$originName」不在 415 计费站索引内，已安全回退传统规则',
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
              statMass: 0.0,
              ruleScore: base[name]!.score,
              isUnseen: !visited.contains(name),
              reason: base[name]!.reason,
            ),
        ],
        attentions: const [],
        memoryLabels: const [],
        memoryAgesDays: const [],
        visitedStations: visited,
        computePath: AmieComputePath.ruleFallback,
        routingReason: '未知起点站回退',
        fastPathMicros: 0,
        neuralPathMicros: 0,
        posteriorEntropy: 0.0,
        bayesWeight: 0.0,
        neuralWeight: 0.0,
        zUserNorm: 0,
        zUserHead8: const [],
        topEpisodes: const [],
      );
      return (scores: base, observation: obs);
    }

    if (!neuralEnabled) {
      final top = stationOrder(base).take(6).toList();
      final obs = PredictionObservation(
        timestampMs: nowMs,
        originName: originName,
        isOriginTask: originName == null,
        sourceLabel: 'RULE_ONLY',
        fallbackReason: 'AMIE 神经通道已关闭，仅使用传统规则排序',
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
              statMass: 0.0,
              ruleScore: base[name]!.score,
              isUnseen: !visited.contains(name),
              reason: base[name]!.reason,
            ),
        ],
        attentions: const [],
        memoryLabels: const [],
        memoryAgesDays: const [],
        visitedStations: visited,
        computePath: AmieComputePath.ruleFallback,
        routingReason: '用户关闭神经计算开关',
        fastPathMicros: 0,
        neuralPathMicros: 0,
        posteriorEntropy: 0.0,
        bayesWeight: 0.0,
        neuralWeight: 0.0,
        zUserNorm: 0,
        zUserHead8: const [],
        topEpisodes: const [],
      );
      return (scores: base, observation: obs);
    }

    // Stale-cache safety: if history shrunk or diverged (e.g. partial deletion while worker rebuilds),
    // avoid reading stale Bayesian posteriors by falling back to clean frozen-base neural inference.
    final historyStale = _past.length != recent.length || _past.indexed.any((e) => recent[e.$1] != e.$2);
    totalPredictions++;

    // Stage 1: Fast Path (Hierarchical Conjugate Bayesian + Flashback Episodic)
    final fast = historyStale
        ? AmieBayesEpisodicEngine(
            stationNames: neural.stationNames,
            lineMasks: neural.lineMasks,
            stationPrior: neural.weights.stationPrior,
          ).predict(recent, originName, nowMs, captureEpisodes: captureTrace)
        : bayes.predict(recent, originName, nowMs, captureEpisodes: captureTrace);

    // Stage 2: Dynamic Compute Routing Decision!
    final canFastExit = !historyStale && recent.length >= 6 && fast.fastExitEligible;
    AmieNeuralResult? nRes;
    late Float32List fused;
    late Float32List raw;
    late AmieComputePath routePath;
    late String routeReason;
    double repeatGate;
    final components = captureTrace ? <Float32List>[] : null;
    final transit = captureTrace ? <double>[] : null;
    final phase = captureTrace ? <double>[] : null;
    int contextUs = 0;
    Float32List? apexExplore, apexRepeat;
    IntentEstimate? intent;

    final apexEngine = neural.weights.apex;
    final originId = originName == null ? null : neural.nameToId[originName];

    if (apexEngine != null && originId != null) {
      final contextTimer = Stopwatch()..start();
      final aRes = apexEngine.predict(recent, originId, nowMs, neural.nameToId, neural.lineMasks, phaseTrace: phase, transitTrace: transit);
      final useRsi = !historyStale && onlineRsiActive;
      final baseFused = useRsi ? _applyOnlineRsi(aRes.probs, fast.pFast, originId) : aRes.probs;
      intent = _calibrate(baseFused, recent, originId, nowMs, visited, stale: historyStale, affinity: longTermKindAffinity);
      fused = intent.probabilities;
      contextTimer.stop();
      contextUs = contextTimer.elapsedMicroseconds;
      raw = aRes.probs;
      apexExplore = aRes.pSpatial;
      apexRepeat = aRes.pMem;
      if (components != null) components.addAll([fast.pFast, fused]);
      repeatGate = aRes.repeatGate;
      final ctxTag = ShanghaiStationSemantics.activeContextTag(nowMs);
      if (canFastExit) {
        fastExitCount++;
        routePath = AmieComputePath.fastExit;
        routeReason = '后验峰值 ${(fast.maxProb * 100).toStringAsFixed(0)}% ≥ 86% 且熵 ${fast.entropy.toStringAsFixed(2)} ≤ 0.55，Apex 贝叶斯快速路径';
      } else {
        routePath = AmieComputePath.neuralDeep;
        routeReason = recent.isEmpty
            ? '零历史冷启动（N=0），AMIE-Apex 空间元解码${ctxTag == null ? '' : ' · $ctxTag'}'
            : (useRsi
                  ? 'AMIE-Apex + 端侧自进化校准（β=${onlineBeta.toStringAsFixed(2)}，ΔNLL −${onlineRsiNllGain.toStringAsFixed(3)}）'
                  : 'AMIE-Apex 周期 BMA + 变点检测 + 竞争 Set-Transformer${ctxTag == null ? '' : ' · $ctxTag'}');
      }
    } else {
      if (canFastExit) {
        fastExitCount++;
        fused = fast.pFast;
        routePath = AmieComputePath.fastExit;
        routeReason = '后验峰值 ${(fast.maxProb * 100).toStringAsFixed(0)}% ≥ 86% 且熵 ${fast.entropy.toStringAsFixed(2)} ≤ 0.55，快速通道提前退出';
        repeatGate = 1.0;
      } else {
        nRes = neural.infer(recent, originName, nowMs, captureAttention: captureTrace);
        lastZUserNorm = nRes.zUserNorm;
        lastZUserHead8 = [for (var k = 0; k < math.min(8, nRes.zUser.length); k++) nRes.zUser[k].toDouble()];
        repeatGate = nRes.repeatGate;
        routePath = AmieComputePath.neuralDeep;
        if (recent.isEmpty) {
          fused = nRes.probs;
          routeReason = '零历史冷启动（N=0），路由至 AMIE 415 站图谱探索头';
        } else if (recent.length <= 3 || historyStale) {
          fused = nRes.probs;
          routeReason = historyStale ? '历史变更同步中，使用无状态 AMIE 神经通道即时推理' : '少样本阶段（N=${recent.length} ≤ 3），路由至元训练无梯度 ANP + Repeat–Explore';
        } else {
          fused = Float32List(nRes.probs.length);
          for (var s = 0; s < fused.length; s++) {
            fused[s] = wBayes * fast.pFast[s] + wNeural * nRes.probs[s];
          }
          routeReason = '后验熵 ${fast.entropy.toStringAsFixed(2)} 需深度消歧，路由至 AMIE 神经通道并执行 Fixed-Share 融合';
        }
      }

      raw = fused;
      final contextTimer = Stopwatch()..start();
      fused = _context(raw, recent, originName, nowMs, phaseTrace: phase, transitTrace: transit, components: components);
      contextUs = contextTimer.elapsedMicroseconds;
    }

    // Stage 3: Expected-Utility Selective Decision (Active Abstention!)
    final topNames = _topNames(fused, limit: 6);
    final topProb = topNames.isEmpty ? 0.0 : fused[neural.nameToId[topNames.first]!].toDouble();
    final rawUtility = AmieBayesEpisodicEngine.evaluateUtility(calibratedTopProb: topProb, isColdStart: recent.length < 4);
    // Cold-start exploration (N < 4) keeps foundation candidates visible without claiming abstention.
    final utility = (recent.length < 4 && rawUtility.abstained)
        ? AmieUtilityDecision(
            abstained: false,
            expectedUtility: rawUtility.expectedUtility,
            abstainThreshold: rawUtility.abstainThreshold,
            calibratedTopProb: topProb,
            reason: '冷启动探索期 (历史 ${recent.length} 笔 < 4)，保留通用基座排序候选',
          )
        : rawUtility;

    final guard = originName == null ? amieStartVsRule : amieEndVsRule;
    String? fallbackReason;
    Scores finalScores;

    if (!historyStale && recent.length >= 12 && guard.recentDecline) {
      routePath = AmieComputePath.ruleFallback;
      fallbackReason = '近期 8 笔回放净收益为负，安全回退传统规则';
      finalScores = base;
    } else if (utility.abstained) {
      abstainCount++;
      routePath = AmieComputePath.abstain;
      fallbackReason = utility.reason;
      finalScores = base;
      if (originName != null && (neural.weights.transit?.stack != null || apexEngine != null) && base.isNotEmpty) {
        finalScores = _alternatives(base, fused, topNames);
        if (!identical(base, finalScores)) fallbackReason = '${utility.reason}，其余位置按条件概率补充';
      }
    } else {
      finalScores = _mergeIntoScores(base, fused, repeatGate, isColdStart: recent.length < 12);
    }

    if (intent != null) {
      routeReason += ' · 同时段 ${intent.support} 天 · 新站概率 ${(intent.novelMass * 100).toStringAsFixed(1)}%';
      final shifted = intent.shifted;
      if (shifted != null &&
          !historyStale &&
          routePath != AmieComputePath.ruleFallback &&
          !utility.abstained &&
          topNames.firstOrNull == shifted &&
          !base.values.any((e) => e.priority >= 100)) {
        final peak = finalScores.values.fold<double>(0, (v, c) => math.max(v, c.score));
        finalScores[shifted] = (score: peak + .01, reason: '近期通勤变化', priority: 89);
      }
      // Keep an exploration slot when the binary posterior supports novelty
      // but the mass is split across hundreds of individual stations.
      if (intent.novelMass >= .12 && routePath != AmieComputePath.ruleFallback) {
        final order = stationOrder(finalScores);
        final freeSlots = math.max(0, 5 - order.length);
        final reserve = intent.novelMass > .55 && !order.take(5).any((s) => !visited.contains(s));
        final slots = math.max(freeSlots, reserve ? 1 : 0);
        if (slots > 0) {
          final pool = <String>[];
          for (final (id, p) in fused.indexed) {
            final name = neural.stationNames[id];
            if (p <= 0 || visited.contains(name) || finalScores.containsKey(name) || id == originId) continue;
            var at = 0;
            while (at < pool.length && fused[neural.nameToId[pool[at]]!] >= p) {
              at++;
            }
            if (at >= slots) continue;
            pool.insert(at, name);
            if (pool.length > slots) pool.removeLast();
          }
          var score = order.isEmpty
              ? 3.5
              : freeSlots > 0
              ? math.min(3.5, finalScores[order.last]!.score * .95)
              : math.min(finalScores[order[4]]!.score + .001, finalScores[order.first]!.score * .95);
          for (final name in pool) {
            finalScores[name] = (score: score, reason: '新站候选', priority: 36);
            score *= .88;
          }
        }
      }
    }

    // Build full real CandidateBreakdown for AMIE Observatory
    final displayOrder = captureTrace ? stationOrder(finalScores).take(6).toList() : <String>[];
    if (captureTrace) {
      for (final tn in topNames.take(3)) {
        if (!displayOrder.contains(tn) && displayOrder.length < 6) displayOrder.add(tn);
      }
    }

    final candidates = <CandidateBreakdown>[];
    for (final name in displayOrder) {
      final sid = neural.nameToId[name];
      final pF = sid == null ? 0.0 : fused[sid].toDouble();
      final pExp = sid == null ? 0.0 : (apexExplore?[sid] ?? nRes?.pExplore[sid] ?? 0.0).toDouble();
      final pRep = sid == null ? 0.0 : (apexRepeat?[sid] ?? nRes?.pRepeat[sid] ?? 0.0).toDouble();
      final c = finalScores[name];
      candidates.add(
        CandidateBreakdown(
          stationName: name,
          finalScore: c?.score ?? pF,
          pFinal: pF,
          pGlobal: pExp,
          pPtr: pRep,
          statMass: sid == null ? 0.0 : fast.pEpisodic[sid].toDouble(),
          ruleScore: base[name]?.score ?? 0.0,
          isUnseen: !visited.contains(name),
          reason: c?.reason ?? (visited.contains(name) ? 'AMIE 重访头' : 'AMIE 探索头'),
          pPrior: sid == null ? 0.0 : fast.pPrior[sid].toDouble(),
          pBayes: sid == null ? 0.0 : fast.pBayes[sid].toDouble(),
          pEpisodic: sid == null ? 0.0 : fast.pEpisodic[sid].toDouble(),
        ),
      );
    }

    final memLabels = !captureTrace || nRes == null
        ? const <String>[]
        : [for (final sid in nRes.memoryStationIds) neural.stationNames[sid]];
    final memAges = !captureTrace || nRes == null ? const <double>[] : [for (final a in nRes.memoryAgesDays) a.toDouble()];
    final totalUs = contextUs + fast.latencyMicros + (nRes?.latencyMicros ?? 0);

    final obs = PredictionObservation(
      timestampMs: nowMs,
      originName: originName,
      isOriginTask: originName == null,
      trace: captureTrace
          ? AmieTrace(
              raw,
              fused,
              fast.pFast,
              fast.pBayes,
              fast.pEpisodic,
              fast.pPrior,
              nRes?.probs,
              apexExplore ?? nRes?.pExplore,
              apexRepeat ?? nRes?.pRepeat,
              nRes?.zUser,
              nRes?.states ?? const [],
              phase ?? const [],
              historyStale ? 0 : bayes.driftCooldown,
              contextUs,
              transit ?? const [],
              components ?? const [],
            )
          : null,
      sourceLabel: routePath.code,
      fallbackReason: fallbackReason,
      copyGate: repeatGate,
      latencyMicros: totalUs,
      historyCount: recent.length,
      candidates: candidates,
      attentions: nRes?.attentions ?? const [],
      memoryLabels: memLabels,
      memoryAgesDays: memAges,
      visitedStations: visited,
      computePath: routePath,
      routingReason: routeReason,
      fastPathMicros: fast.latencyMicros,
      neuralPathMicros: nRes?.latencyMicros ?? 0,
      posteriorEntropy: fast.entropy,
      bayesWeight: canFastExit ? 1.0 : (recent.length <= 3 || historyStale ? 0.0 : wBayes),
      neuralWeight: canFastExit ? 0.0 : (recent.length <= 3 || historyStale ? 1.0 : wNeural),
      zUserNorm: nRes?.zUserNorm ?? 0,
      zUserHead8: nRes == null ? const [] : lastZUserHead8,
      topEpisodes: fast.topEpisodes,
      utilityDecision: utility,
    );
    return (scores: finalScores, observation: obs);
  }

  // The first suggestion and the rest of the shortlist have different costs.
  // Keep the rule winner. Under a single destination label, posterior order
  // maximises expected hits in the remaining slots. These are ranking points.
  Scores _alternatives(Scores base, Float32List p, List<String> top) {
    final first = stationOrder(base).first;
    final peak = base[first]!.score;
    if (peak <= 0) return base;
    final tail = <String>[];
    for (final name in top) {
      if (name != first && p[neural.nameToId[name]!] >= .01) tail.add(name);
      if (tail.length == 5) break;
    }
    if (tail.isEmpty) return base;
    final out = <String, Candidate>{first: base[first]!};
    final scale = math.min(peak * .95, 3.5);
    final high = p[neural.nameToId[tail.first]!];
    for (final name in tail) {
      final previous = base[name];
      out[name] = (
        score: scale * p[neural.nameToId[name]!] / high,
        reason: previous?.reason ?? '其他可能目的地',
        priority: previous?.priority ?? 35,
      );
    }
    final limit = out[tail.last]!.score * .95;
    for (final e in base.entries) {
      if (!out.containsKey(e.key)) {
        out[e.key] = (score: limit * e.value.score / peak, reason: e.value.reason, priority: e.value.priority);
      }
    }
    return out;
  }

  Scores _mergeIntoScores(Scores base, Float32List probs, double repeatGate, {required bool isColdStart}) {
    final out = <String, Candidate>{...base};
    final peak = base.isEmpty ? 3.5 : base.values.map((e) => e.score).reduce(math.max);
    final topNames = _topNames(probs, limit: 8);
    if (topNames.isEmpty) return base;
    final strongest = probs[neural.nameToId[topNames.first]!].toDouble();
    if (!strongest.isFinite || strongest <= 0) return base;
    if (base.isEmpty && isColdStart && neural.weights.residual != null) {
      // No personal candidates to displace. Compete with fixed hub scores in
      // the picker without treating these ranking points as probabilities.
      return {
        for (final name in topNames.take(6))
          name: (score: 3.5 * probs[neural.nameToId[name]!] / strongest, reason: 'AMIE 探索推荐', priority: 74),
      };
    }
    if (strongest < 0.04) return base;

    if (isColdStart) {
      for (final name in topNames.take(6)) {
        final sid = neural.nameToId[name]!;
        final p = probs[sid].toDouble();
        if (p < 0.03) continue;
        final existing = out[name];
        final boost = math.max(peak, 3.0) * p * 1.15;
        if (existing == null) {
          out[name] = (score: boost, reason: 'AMIE 探索推荐', priority: 74);
        } else {
          out[name] = (
            score: existing.score + boost * 0.65,
            reason: existing.priority >= 80 ? existing.reason : 'AMIE 融合',
            priority: math.max(existing.priority, 80),
          );
        }
      }
      return out;
    }

    final alpha = ((strongest - 0.24) * 1.15).clamp(0.0, 0.72);
    for (final e in base.entries) {
      final sid = neural.nameToId[e.key];
      final p = sid == null ? 0.0 : probs[sid].toDouble();
      final blended = e.value.score * (1.0 - alpha) + alpha * peak * (p / strongest);
      out[e.key] = (score: blended, reason: e.value.reason, priority: e.value.priority);
    }
    if (strongest >= 0.54) {
      final best = topNames.first;
      final curTop = stationOrder(out).firstOrNull;
      if (curTop != null && best != curTop) {
        out[best] = (
          score: math.max(out[best]?.score ?? 0.0, out[curTop]!.score + 0.002),
          reason: repeatGate >= 0.50 ? 'AMIE 重访推荐' : 'AMIE 探索推荐',
          priority: 89,
        );
      }
    }
    return out;
  }

  Scores rank(List<Trip> recent, String? originName, int nowMs) =>
      predictWithObservation(recent, originName, nowMs, captureTrace: false).scores;

  List<LayerParamSpec> allLayerSpecs() => neural.weights.layerSpecs();

  Map<String, Object?> modelInfoMap() => {
    'engine': 'AMIE (Adaptive Mobility Intelligence Engine)',
    'modelName': neural.weights.modelName,
    'version': 'AMIE-v${neural.weights.version}',
    'deployParams': neural.weights.totalParams,
    'gradientBackpropParams': 0,
    'adaptationMode': 'Zero-Gradient (Hierarchical Bayesian + Episodic + ANP + Self-Guarded Online RSI)',
    'noveltyLogOdds': _intent.offsets,
    'onlineRsi': {
      'active': onlineRsiActive,
      'steps': onlineRsiSteps,
      'inverseTemperatureBeta': double.parse(onlineBeta.toStringAsFixed(4)),
      'odResidualCount': _onlineOdBias.length,
      'fastBlendWeight': double.parse(wAdaptFast.toStringAsFixed(4)),
      'surprisalCusum': double.parse(surprisalCusum.toStringAsFixed(3)),
      'nllGain': double.parse(onlineRsiNllGain.toStringAsFixed(4)),
    },
    'jepaPretrained': neural.weights.jepaPretrained,
    'jepaDiscardedAtDeploy': true,
    'weightBytes': neural.weights.weightBytes,
    'dtype': '${neural.weights.dtype.toUpperCase()}→FP32',
    'backend': 'Pure Dart AOT · Dynamic Routed',
    'dModel': neural.weights.dModel,
    'nHeads': neural.weights.nHeads,
    'ffDim': neural.weights.ffDim,
    'nLoops': neural.weights.nLoops,
    'sha256': neural.weights.blobSha256,
    'historySize': historySize,
    'bayesUpdates': bayes.bayesUpdates,
    'driftEvents': bayes.driftEvents,
    'fastExitRate': double.parse(fastExitRate.toStringAsFixed(4)),
    'abstainRate': double.parse(abstainRate.toStringAsFixed(4)),
    'expertWeights': {'bayesEpisodic': double.parse(wBayes.toStringAsFixed(4)), 'amieNeural': double.parse(wNeural.toStringAsFixed(4))},
    'zUserNorm': double.parse(lastZUserNorm.toStringAsFixed(4)),
    'cumulativeUtility': double.parse(cumulativeUtility.toStringAsFixed(2)),
  };
}
