// AMIE 快速路径：层次共轭贝叶斯（3 级 Dirichlet-Multinomial + 一阶 Markov）
// 与 Flashback/REPLAY 连续时空情景记忆检索。
//
// 特性：0 神经参数、0 反向传播梯度、第 1 笔行程起 O(1) 即时概率更新、
// 支持行为漂移自动遗忘、输出真实后验熵用于动态计算路由（Fast Exit vs Neural Deep Path）
// 及基于期望效用的主动弃权决策（Expected-Utility Selective Prediction）。

import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;

enum AmieComputePath {
  fastExit('FAST_EXIT', '贝叶斯快速通道提前退出'),
  neuralDeep('NEURAL_DEEP', '神经深度通道 + 专家融合'),
  abstain('ABSTAIN', '高不确定性 · 主动弃权'),
  ruleFallback('RULE_FALLBACK', '安全回退传统规则');

  const AmieComputePath(this.code, this.label);
  final String code;
  final String label;
}

class EpisodicHit {
  const EpisodicHit({
    required this.stationName,
    required this.similarity,
    required this.ageDays,
    required this.prevExact,
    required this.directMatch,
  });

  final String stationName;
  final double similarity;
  final double ageDays;
  final bool prevExact;
  final bool directMatch;

  Map<String, Object?> toJson() => {
    'station': stationName,
    'similarity': double.parse(similarity.toStringAsFixed(4)),
    'ageDays': double.parse(ageDays.toStringAsFixed(2)),
    'prevExact': prevExact,
    'directMatch': directMatch,
  };
}

class AmieFastPrediction {
  const AmieFastPrediction({
    required this.pFast,
    required this.pPrior,
    required this.pBayes,
    required this.pEpisodic,
    required this.entropy,
    required this.maxProb,
    required this.epSupport,
    required this.fastExitEligible,
    required this.topEpisodes,
    required this.latencyMicros,
  });

  final Float32List pFast;
  final Float32List pPrior;
  final Float32List pBayes;
  final Float32List pEpisodic;
  final double entropy;
  final double maxProb;
  final double epSupport;
  final bool fastExitEligible;
  final List<EpisodicHit> topEpisodes;
  final int latencyMicros;
}

class AmieUtilityDecision {
  const AmieUtilityDecision({
    required this.expectedUtility,
    required this.calibratedTopProb,
    required this.abstainThreshold,
    required this.abstained,
    required this.reason,
  });

  final double expectedUtility;
  final double calibratedTopProb;
  final double abstainThreshold;
  final bool abstained;
  final String reason;

  Map<String, Object?> toJson() => {
    'expectedUtility': double.parse(expectedUtility.toStringAsFixed(4)),
    'calibratedTopProb': double.parse(calibratedTopProb.toStringAsFixed(4)),
    'abstainThreshold': double.parse(abstainThreshold.toStringAsFixed(3)),
    'abstained': abstained,
    'reason': reason,
  };
}

class AmieBayesEpisodicEngine {
  AmieBayesEpisodicEngine({required this.stationNames, required this.lineMasks, required this.stationPrior})
    : nameToId = {for (var i = 0; i < stationNames.length; i++) stationNames[i]: i};

  final List<String> stationNames;
  final Int64List lineMasks;
  final Float32List stationPrior; // Public structural ridership tier per station (415)
  final Map<String, int> nameToId;

  // 3-tier exponentially-decayed Dirichlet pseudo-counts (zero gradients!)
  final Map<int, Map<int, double>> _n1 = {}; // origin -> {dest: count}
  final Map<int, Map<int, double>> _n2 = {}; // (origin, bucket, work) -> {dest: count}
  final Map<int, Map<int, double>> _nMkv = {}; // (prevFrom, prevTo) -> {dest: count}
  final Map<int, Map<int, double>> _nOrigCtx = {}; // (bucket, work) -> {origin: count}
  final Set<int> visitedIds = {};

  int bayesUpdates = 0;
  int driftEvents = 0;
  int _driftCooldown = 0;
  int get driftCooldown => _driftCooldown;
  double emaNll = 1.5;

  static int _bucket(int hour) => hour < 6 || hour >= 22
      ? 3
      : hour <= 10
      ? 0
      : hour <= 15
      ? 1
      : 2;

  AmieBayesEpisodicEngine snapshot() {
    final out = AmieBayesEpisodicEngine(stationNames: stationNames, lineMasks: lineMasks, stationPrior: stationPrior)
      ..bayesUpdates = bayesUpdates
      ..driftEvents = driftEvents
      .._driftCooldown = _driftCooldown
      ..emaNll = emaNll;
    out.visitedIds.addAll(visitedIds);
    for (final (src, dst) in [(_n1, out._n1), (_n2, out._n2), (_nMkv, out._nMkv), (_nOrigCtx, out._nOrigCtx)]) {
      for (final e in src.entries) {
        dst[e.key] = Map.of(e.value);
      }
    }
    return out;
  }

  void reset() {
    _n1.clear();
    _n2.clear();
    _nMkv.clear();
    _nOrigCtx.clear();
    visitedIds.clear();
    bayesUpdates = 0;
    driftEvents = 0;
    _driftCooldown = 0;
    emaNll = 1.5;
  }

  late final _basePrior = [for (final p in stationPrior) math.pow(p.clamp(0.05, 1.0), 1.6).toDouble()];
  Float32List _computePrior(int? originId) {
    final n = stationNames.length;
    final out = Float32List(n);
    final om = (originId != null && originId >= 0 && originId < lineMasks.length) ? lineMasks[originId] : 0;
    var sum = 0.0;
    for (var s = 0; s < n; s++) {
      if (s == originId) continue;
      final baseP = _basePrior[s];
      final lineMul = (om != 0 && (lineMasks[s] & om) != 0) ? 2.3 : 1.0;
      final v = baseP * lineMul;
      out[s] = v;
      sum += v;
    }
    if (sum > 0) {
      final inv = 1.0 / sum;
      for (var s = 0; s < n; s++) {
        out[s] *= inv;
      }
    }
    return out;
  }

  AmieFastPrediction predict(List<Trip> pastNewestFirst, String? originName, int nowMs, {bool captureEpisodes = true}) {
    final watch = Stopwatch()..start();
    final n = stationNames.length;
    final originId = originName == null ? null : nameToId[originName];
    final dt = shanghaiClock(nowMs);
    final bkt = _bucket(dt.hour);
    final work = workingDay(dt) ? 1 : 0;

    final pPrior = _computePrior(originId);
    final pBayes = Float32List.fromList(pPrior);
    const kappa1 = 2.2;
    const kappa2 = 1.6;

    if (originId == null) {
      final ctxKey = bkt * 2 + work;
      final c = _nOrigCtx[ctxKey];
      if (c != null && c.isNotEmpty) {
        final tot = c.values.fold(0.0, (a, b) => a + b);
        final inv = 1.0 / (tot + kappa2);
        for (var s = 0; s < n; s++) {
          pBayes[s] = (pBayes[s] * kappa2 + (c[s] ?? 0.0)) * inv;
        }
      }
      if (pastNewestFirst.isNotEmpty) {
        final ageH = (nowMs - pastNewestFirst.first.time) / 3600000.0;
        final lastTo = nameToId[pastNewestFirst.first.to];
        if (lastTo != null && ageH >= 0.0 && ageH <= 10.0) {
          for (var s = 0; s < n; s++) {
            pBayes[s] *= 0.45;
          }
          pBayes[lastTo] += 0.55;
        }
      }
    } else {
      // Tier 1: Origin -> Dest
      final c1 = _n1[originId];
      if (c1 != null && c1.isNotEmpty) {
        final t1 = c1.values.fold(0.0, (a, b) => a + b);
        final inv = 1.0 / (t1 + kappa1);
        for (var s = 0; s < n; s++) {
          pBayes[s] = (pBayes[s] * kappa1 + (c1[s] ?? 0.0)) * inv;
        }
      }
      // Tier 2: (Origin, Bucket, Workday) -> Dest
      final key2 = (originId * 8) + bkt * 2 + work;
      final c2 = _n2[key2];
      if (c2 != null && c2.isNotEmpty) {
        final t2 = c2.values.fold(0.0, (a, b) => a + b);
        final inv = 1.0 / (t2 + kappa2);
        for (var s = 0; s < n; s++) {
          pBayes[s] = (pBayes[s] * kappa2 + (c2[s] ?? 0.0)) * inv;
        }
      }
      // Tier 2b: 1st-order Markov transition from last trip
      if (pastNewestFirst.isNotEmpty) {
        final lf = nameToId[pastNewestFirst.first.from];
        final lt = nameToId[pastNewestFirst.first.to];
        if (lf != null && lt != null) {
          final cm = _nMkv[lf * (n + 1) + lt];
          if (cm != null && cm.isNotEmpty) {
            var tm = 0.0;
            for (final e in cm.entries) {
              if (e.key != originId) tm += e.value;
            }
            if (tm >= 1.2) {
              final wM = math.min(0.45, tm / (tm + 3.0));
              final invM = 1.0 / tm;
              for (var s = 0; s < n; s++) {
                final pm = (s == originId) ? 0.0 : (cm[s] ?? 0.0) * invM;
                pBayes[s] = (1.0 - wM) * pBayes[s] + wM * pm;
              }
            }
          }
        }
      }
      pBayes[originId] = 0.0;
      var sb = 0.0;
      for (var s = 0; s < n; s++) {
        sb += pBayes[s];
      }
      if (sb > 0) {
        final inv = 1.0 / sb;
        for (var s = 0; s < n; s++) {
          pBayes[s] *= inv;
        }
      }
    }

    // Flashback / REPLAY Episodic Memory Retrieval (continuous spatiotemporal kernel)
    final pEp = Float32List(n);
    var epTotal = 0.0;
    final hits = <EpisodicHit>[];
    final lastTrip = pastNewestFirst.isEmpty ? null : pastNewestFirst.first;
    final prevTrip = pastNewestFirst.length > 1 ? pastNewestFirst[1] : null;
    final nHist = pastNewestFirst.length;
    final lim = math.min(nHist, 48);

    for (var i = 0; i < lim; i++) {
      final r = pastNewestFirst[i];
      if (r.time >= nowMs) continue;
      final fId = nameToId[r.from];
      final tId = nameToId[r.to];
      if (fId == null || tId == null) continue;
      final direct = originId != null && fId == originId;
      final reverse = originId != null && tId == originId;
      final label = (originId == null || reverse) ? fId : tId;
      if (originId != null && label == originId) continue;

      final then = shanghaiClock(r.time);
      final diffMin = ((dt.hour - then.hour) * 60 + dt.minute - then.minute).abs();
      final circMin = math.min(diffMin, 1440 - diffMin);
      final clockK = math.exp(-circMin / 75.0);
      final ageD = math.max(0.0, (nowMs - r.time) / 86400000.0);
      final recK = math.exp(-ageD / 18.0) * math.exp(-i / 14.0);
      final sameWork = (workingDay(then) ? 1 : 0) == work ? 1.0 : 0.0;
      final sameWd = then.weekday == dt.weekday ? 1.0 : 0.0;

      final prev = i + 1 < nHist ? pastNewestFirst[i + 1] : null;
      final prev2 = i + 2 < nHist ? pastNewestFirst[i + 2] : null;
      final prevExact = prev != null && lastTrip != null && prev.from == lastTrip.from && prev.to == lastTrip.to;
      final prev2Exact = prev2 != null && prevTrip != null && prev2.from == prevTrip.from && prev2.to == prevTrip.to;

      final retBoost = (i == 0 && reverse && ageD <= 10.0 / 24.0) ? 4.5 : 1.0;
      final ctxMul =
          (0.35 + 0.65 * clockK) * (1.0 + 1.4 * sameWork + 0.5 * sameWd) * (1.0 + (prevExact ? 2.2 : 0.0) + (prev2Exact ? 1.2 : 0.0));
      final dirMul = direct ? 2.8 : (reverse ? 1.5 : (originId == null ? 1.0 : 0.25));
      final sim = recK * ctxMul * dirMul * retBoost;

      if (sim > 1e-6) {
        pEp[label] += sim;
        epTotal += sim;
        if (captureEpisodes) {
          hits.add(
            EpisodicHit(stationName: stationNames[label], similarity: sim, ageDays: ageD, prevExact: prevExact, directMatch: direct),
          );
        }
      }
    }

    final pFast = Float32List(n);
    if (epTotal > 0) {
      final invEp = 1.0 / epTotal;
      for (var s = 0; s < n; s++) {
        pEp[s] *= invEp;
      }
      final wEp = math.min(0.62, epTotal / (epTotal + 1.8));
      for (var s = 0; s < n; s++) {
        pFast[s] = (1.0 - wEp) * pBayes[s] + wEp * pEp[s];
      }
    } else {
      pFast.setAll(0, pBayes);
    }

    var entropy = 0.0;
    var maxProb = 0.0;
    for (var s = 0; s < n; s++) {
      final p = pFast[s];
      if (p > maxProb) maxProb = p;
      if (p > 1e-8) entropy -= p * math.log(p);
    }
    hits.sort((a, b) => b.similarity.compareTo(a.similarity));

    final fastExit = nHist >= 6 && maxProb >= 0.86 && entropy <= 0.55 && _driftCooldown == 0;
    watch.stop();

    return AmieFastPrediction(
      pFast: pFast,
      pPrior: pPrior,
      pBayes: pBayes,
      pEpisodic: pEp,
      entropy: entropy,
      maxProb: maxProb,
      epSupport: epTotal,
      fastExitEligible: fastExit,
      topEpisodes: hits.take(5).toList(),
      latencyMicros: watch.elapsedMicroseconds,
    );
  }

  /// Instant O(1) conjugate Bayesian update (zero backprop!) with drift-aware forgetting.
  bool update(Trip trip, Trip? prevTrip, {Float32List? predictedProbs}) {
    final fId = nameToId[trip.from];
    final tId = nameToId[trip.to];
    if (fId == null || tId == null) return false;

    final dt = shanghaiClock(trip.time);
    final bkt = _bucket(dt.hour);
    final work = workingDay(dt) ? 1 : 0;

    var isDrift = false;
    if (predictedProbs != null) {
      final py = math.max(1e-6, predictedProbs[tId].toDouble());
      final nll = -math.log(py);
      if (bayesUpdates >= 10 && nll > math.max(2.4, 2.2 * emaNll)) {
        isDrift = true;
        driftEvents++;
        _driftCooldown = 8;
      } else if (_driftCooldown > 0) {
        _driftCooldown--;
      }
      emaNll = bayesUpdates == 0 ? nll : (0.88 * emaNll + 0.12 * nll);
    }

    final gamma = isDrift ? 0.72 : 0.965;
    void decayTable(Map<int, Map<int, double>> table) {
      for (final m in table.values) {
        m.updateAll((_, v) => v * gamma);
        m.removeWhere((_, v) => v < 1e-3);
      }
    }

    decayTable(_n1);
    decayTable(_n2);
    decayTable(_nMkv);
    decayTable(_nOrigCtx);

    (_n1[fId] ??= {})[tId] = ((_n1[fId]![tId]) ?? 0.0) + 1.0;
    final key2 = (fId * 8) + bkt * 2 + work;
    (_n2[key2] ??= {})[tId] = ((_n2[key2]![tId]) ?? 0.0) + 1.0;
    final ctxKey = bkt * 2 + work;
    (_nOrigCtx[ctxKey] ??= {})[fId] = ((_nOrigCtx[ctxKey]![fId]) ?? 0.0) + 1.0;
    if (prevTrip != null) {
      final pf = nameToId[prevTrip.from];
      final pt = nameToId[prevTrip.to];
      if (pf != null && pt != null) {
        final mk = pf * (stationNames.length + 1) + pt;
        (_nMkv[mk] ??= {})[tId] = ((_nMkv[mk]![tId]) ?? 0.0) + 1.0;
      }
    }
    visitedIds.add(fId);
    visitedIds.add(tId);
    bayesUpdates++;
    return isDrift;
  }

  /// Expected-Utility Selective Prediction decision:
  ///   E[U] = p * B_save - (1 - p) * C_disrupt.
  /// Abstains (preserves default interface) when expected utility <= 0!
  static AmieUtilityDecision evaluateUtility({
    required double calibratedTopProb,
    required bool isColdStart,
    double benefitSave = 1.0,
    double costDisrupt = 1.5,
  }) {
    // In zero/cold start (no personal ranking to disrupt), use softer threshold (0.20) for helpful discovery hints;
    // in mature regime, require E[U] > 0 (tau* = C / (B + C) = 0.60) before promoting/reordering Top-1!
    final threshold = isColdStart ? 0.18 : (costDisrupt / (benefitSave + costDisrupt));
    final eu = calibratedTopProb * benefitSave - (1.0 - calibratedTopProb) * costDisrupt;
    final abstain = calibratedTopProb < threshold;
    final reason = abstain
        ? '校准置信度 ${(calibratedTopProb * 100).toStringAsFixed(1)}% < 效用门槛 ${(threshold * 100).toStringAsFixed(0)}%，主动弃权保持原排序'
        : '期望效用 ${eu >= 0 ? '+${eu.toStringAsFixed(2)}' : eu.toStringAsFixed(2)}（置信度 ${(calibratedTopProb * 100).toStringAsFixed(1)}%），允许排序推荐';
    return AmieUtilityDecision(
      expectedUtility: eu,
      calibratedTopProb: calibratedTopProb,
      abstainThreshold: threshold,
      abstained: abstain,
      reason: reason,
    );
  }
}
