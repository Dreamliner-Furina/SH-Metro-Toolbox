// AMIE-Apex v3: Exact Non-Parametric Bayesian Temporal-Periodic-Changepoint Core
// + 4-Expert Adaptive Spatial Meta-Decoder (with O(1) Compact Exact Graph Tables)
// + Multi-Round Pre-Norm RMSNorm Competitive Set-Transformer
// + Unified 3-Way EPR-Disjoint Mixture with Bayesian Uncertainty Floors.
//
// Strictly causal (u < t), zero on-device backprop, bit-exact parity with ml/apex_features.py & ml/apex_v3.py.

import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;

class ApexSetLayer {
  ApexSetLayer(this.rn, this.watt, this.wset, this.bset, this.w2a, this.w2d, this.w2z, this.b2, this.w2o)
      : w2Eff = Float32List(w2a.length) {
    // Algebraically fold hn @ w2a + (hn - h_max) @ w2d = hn @ (w2a + w2d) - h_max @ w2d
    for (var i = 0; i < w2a.length; i++) {
      w2Eff[i] = w2a[i] + w2d[i];
    }
  }

  final Float32List rn, watt, wset, bset, w2a, w2d, w2z, b2, w2o;
  final Float32List w2Eff;
}

class ApexEngine {
  ApexEngine({
    required this.nodes,
    required this.refs,
    required this.kmU8,
    required this.hxU8,
    required this.rkU8,
    required this.rdU8,
    required this.gW1,
    required this.gB1,
    required this.gW2,
    required this.gB2,
    required this.gRoleW,
    required this.gRoleB,
    required this.gRadW,
    required this.gRadB,
    required this.gTopoW,
    required this.gTopoB,
    required this.gSpW,
    required this.gSpB,
    this.gTauW,
    this.gTauB,
    required this.mWx1,
    required this.mWq1,
    required this.mB1,
    required this.mOutRn,
    required this.mScore,
    this.mTauW,
    this.mTauB,
    required this.gtW1,
    required this.gtB1,
    required this.gtW2,
    required this.gtB2,
    required List<Map<String, Float32List>> setLayerMaps,
  })  : dMem = mB1.length,
        dGeo1 = gB1.length,
        dGeo2 = gB2.length,
        dGate = gtB1.length,
        isV4 = gRoleB.length == geoFullDimV4,
        nHeads = setLayerMaps.first['watt']!.length ~/ mB1.length,
        headDim = mB1.length ~/ (setLayerMaps.first['watt']!.length ~/ mB1.length),
        setLayers = [
          for (final l in setLayerMaps)
            ApexSetLayer(
              l['rn']!,
              l['watt']!,
              l['wset']!,
              l['bset']!,
              l['w2a']!,
              l['w2d']!,
              l['w2z']!,
              l['b2']!,
              l['w2o']!,
            ),
        ] {
    for (var i = 0; i < 256; i++) {
      final km = i * (76.5 / 255.0);
      _lutGrav9[i] = math.exp(-(km - 9.0).abs() / 14.0);
      _lutKmShort[i] = math.exp(-km / 5.0);
      _lutKmLong[i] = math.exp(-km / 22.0);
      _lutNear40[i] = 1.0 / (1.0 + math.exp(((i - 40.5) / 3.0).clamp(-60.0, 60.0)));
      _lutNear15[i] = 1.0 / (1.0 + math.exp(((i - 15.5) / 2.5).clamp(-60.0, 60.0)));
      _lutLogRank[i] = -math.log(1.0 + i) / 5.5;
      _lutRad[i] = (-12.0 + i * (11.5 / 255.0)) / 6.0 + 1.0;
    }
    for (var i = 0; i < 64; i++) {
      _lutHopDecay[i] = math.exp(-i / 10.0);
    }
  }

  static const int nStations = 415;
  static const int qBehavDim = 46;
  static const int qGeoDim = 76;
  static const int candBehavDim = 44;
  static const int candTotalDim = 47;
  static const int geoFullDim = 28;
  static const int geoRadDim = 23;
  static const int geoTopoDim = 18;
  static const int geoFullDimV4 = 31;
  static const int geoRadDimV4 = 26;
  static const int geoTopoDimV4 = 21;
  static const double unifFloor = 0.004;

  final int dMem, dGeo1, dGeo2, dGate, nHeads, headDim;
  final bool isV4;
  final Float32List nodes, refs;
  final Uint8List kmU8, hxU8, rkU8, rdU8;
  final Float32List gW1, gB1, gW2, gB2;
  final Float32List gRoleW, gRoleB, gRadW, gRadB, gTopoW, gTopoB, gSpW, gSpB;
  final Float32List? gTauW, gTauB, mTauW, mTauB;
  final Float32List mWx1, mWq1, mB1, mOutRn, mScore;
  final Float32List gtW1, gtB1, gtW2, gtB2;
  final List<ApexSetLayer> setLayers;

  final Float32List _lutGrav9 = Float32List(256);
  final Float32List _lutKmShort = Float32List(256);
  final Float32List _lutKmLong = Float32List(256);
  final Float32List _lutNear40 = Float32List(256);
  final Float32List _lutNear15 = Float32List(256);
  final Float32List _lutLogRank = Float32List(256);
  final Float32List _lutRad = Float32List(256);
  final Float32List _lutHopDecay = Float32List(64);

  // Pre-allocated single-isolate scratch workspaces (eliminates per-query heap GC pressure, bit-exact parity).
  late final Float64List _hG1 = Float64List(dGeo1);
  late final Float64List _hG2 = Float64List(dGeo2);
  late final Float64List _cRole = Float64List(gRoleB.length);
  late final Float64List _cRad = Float64List(gRadB.length);
  late final Float64List _cTopo = Float64List(gTopoB.length);
  final Float64List _wSp = Float64List(4);
  final Float64List _tRaw = Float64List(3);
  final Float64List _pRole = Float64List(nStations);
  final Float64List _pRad = Float64List(nStations);
  final Float64List _pTopo = Float64List(nStations);
  final Uint8List _seenMask = Uint8List(nStations);
  late final Float64List _zSetLast = Float64List(dMem);
  late final Float64List _qProj1 = Float64List(dMem);
  final Float64List _cx = Float64List(candTotalDim);
  late final Float64List _cAtt = Float64List(dMem);
  late final Float64List _hMax = Float64List(dMem);
  late final Float64List _hMean = Float64List(dMem);
  late final Float64List _setIn = Float64List(3 * dMem + qBehavDim);
  late final Float64List _zSet = Float64List(dMem);
  late final Float64List _biasSet = Float64List(dMem);
  late final Float64List _u2 = Float64List(dMem);
  late final Float64List _hOut = Float64List(dMem);
  late final Float64List _gateIn = Float64List(dMem + qBehavDim + 9);
  late final Float64List _hGt1 = Float64List(dGate);
  final Float64List _pi = Float64List(3);
  final List<Float64List> _hStatesPool = [];
  final List<Float64List> _hnStatesPool = [];

  List<Float32List> allWeightTensors() => [
        nodes,
        refs,
        gW1,
        gB1,
        gW2,
        gB2,
        gRoleW,
        gRoleB,
        gRadW,
        gRadB,
        gTopoW,
        gTopoB,
        gSpW,
        gSpB,
        if (gTauW != null) gTauW!,
        if (gTauB != null) gTauB!,
        mWx1,
        mWq1,
        mB1,
        for (final l in setLayers) ...[l.rn, l.watt, l.wset, l.bset, l.w2a, l.w2d, l.w2z, l.b2, l.w2o],
        mOutRn,
        mScore,
        if (mTauW != null) mTauW!,
        if (mTauB != null) mTauB!,
        gtW1,
        gtB1,
        gtW2,
        gtB2,
      ];

  static double _silu(double x) {
    final c = x < -30.0 ? -30.0 : (x > 30.0 ? 30.0 : x);
    return x / (1.0 + math.exp(-c));
  }

  static double _sigmoid(double x) {
    final c = x < -30.0 ? -30.0 : (x > 30.0 ? 30.0 : x);
    return 1.0 / (1.0 + math.exp(-c));
  }

  static double _tanh(double x) {
    final c = (-2.0 * x).clamp(-40.0, 40.0);
    return 2.0 / (1.0 + math.exp(c)) - 1.0;
  }

  static double _softcap(double x, double cap) => cap * _tanh(x / cap);

  static void _linBias(Float64List x, Float32List w, Float32List b, Float64List out) {
    final inDim = x.length;
    final outDim = out.length;
    final out4 = outDim & ~3;
    for (var j = 0; j < outDim; j++) {
      out[j] = b[j];
    }
    for (var i = 0; i < inDim; i++) {
      final xi = x[i];
      if (xi == 0.0) continue;
      final off = i * outDim;
      var j = 0;
      for (; j < out4; j += 4) {
        final k = off + j;
        out[j] += xi * w[k];
        out[j + 1] += xi * w[k + 1];
        out[j + 2] += xi * w[k + 2];
        out[j + 3] += xi * w[k + 3];
      }
      for (; j < outDim; j++) {
        out[j] += xi * w[off + j];
      }
    }
  }

  static void _linAdd(Float64List x, Float32List w, Float64List out, {int rowOffset = 0, double scale = 1.0}) {
    final inDim = x.length;
    final outDim = out.length;
    final out4 = outDim & ~3;
    for (var i = 0; i < inDim; i++) {
      final xi = x[i] * scale;
      if (xi == 0.0) continue;
      final off = (i + rowOffset) * outDim;
      var j = 0;
      for (; j < out4; j += 4) {
        final k = off + j;
        out[j] += xi * w[k];
        out[j + 1] += xi * w[k + 1];
        out[j + 2] += xi * w[k + 2];
        out[j + 3] += xi * w[k + 3];
      }
      for (; j < outDim; j++) {
        out[j] += xi * w[off + j];
      }
    }
  }

  static void _rmsNorm(Float64List x, Float32List w, Float64List out) {
    var ss = 0.0;
    final d = x.length;
    final d4 = d & ~3;
    var j = 0;
    for (; j < d4; j += 4) {
      final a = x[j], b = x[j + 1], c = x[j + 2], e = x[j + 3];
      ss += a * a + b * b + c * c + e * e;
    }
    for (; j < d; j++) {
      ss += x[j] * x[j];
    }
    final inv = 1.0 / math.sqrt(ss / d + 1e-5);
    j = 0;
    for (; j < d4; j += 4) {
      out[j] = x[j] * inv * w[j];
      out[j + 1] = x[j + 1] * inv * w[j + 1];
      out[j + 2] = x[j + 2] * inv * w[j + 2];
      out[j + 3] = x[j + 3] * inv * w[j + 3];
    }
    for (; j < d; j++) {
      out[j] = x[j] * inv * w[j];
    }
  }

  static void _softmaxInPlace(Float64List logits, int skipIdx) {
    var mx = double.negativeInfinity;
    final n = logits.length;
    for (var i = 0; i < n; i++) {
      if (i != skipIdx && logits[i] > mx) mx = logits[i];
    }
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      if (i == skipIdx) {
        logits[i] = 0.0;
      } else {
        final d = logits[i] - mx;
        final e = d < -60.0 ? 0.0 : math.exp(d);
        logits[i] = e;
        sum += e;
      }
    }
    final inv = sum > 1e-30 ? 1.0 / sum : 0.0;
    for (var i = 0; i < n; i++) {
      logits[i] *= inv;
    }
  }

  static void _fillStates(Int32List st, int day, int w, int wd5) {
    st[0] = w;
    st[1] = wd5;
    st[2] = day % 7;
    st[3] = day % 2;
    st[4] = day % 3;
    st[5] = day % 4;
    st[6] = day % 5;
    st[7] = day % 6;
    st[8] = (day ~/ 2) & 1;
    st[9] = ((day + 1) ~/ 2) & 1;
  }

  /// Exact 11-hypothesis Online Periodic-BMA (matching ml/apex_features.py `_periodic_bma`).
  static ({Map<int, double> post, Map<int, double> base, Float64List wts, double emaNll}) _periodicBma(
    List<({int day, int w, int wd5, int b})> directChrono,
    int today,
    int curWork,
    int curWd5,
    double gamma,
  ) {
    final wts = Float64List(11);
    final n = directChrono.length;
    if (n == 0) {
      wts[0] = 1.0;
      return (post: const {}, base: const {}, wts: wts, emaNll: 1.5);
    }

    const alpha = 0.40;
    const invU = 1.0 / 414.0;
    final ev = Float64List(11);
    final initPen = -math.log(10.0);
    for (var j = 1; j < 11; j++) {
      ev[j] = initPen;
    }
    final bins = List<Map<int, Map<int, double>>>.generate(10, (_) => <int, Map<int, double>>{});
    final gCnt = <int, double>{};
    var gTot = 0.0;
    var emaNll = 1.5;
    final st = Int32List(10);
    final w0 = Float64List(11);

    for (var idxK = 0; idxK < n; idxK++) {
      final evk = directChrono[idxK];
      final b = evk.b;
      final marg = ((gCnt[b] ?? 0.0) + invU) / (gTot + 1.0);
      _fillStates(st, evk.day, evk.w, evk.wd5);

      if (gamma == 1.0 && idxK > 0) {
        var mx0 = ev[0];
        for (var j = 1; j < 11; j++) {
          if (ev[j] > mx0) mx0 = ev[j];
        }
        var ws0 = 0.0;
        for (var j = 0; j < 11; j++) {
          final d = ev[j] - mx0;
          final e = d < -60.0 ? math.exp(-60.0) : math.exp(d);
          w0[j] = e;
          ws0 += e;
        }
        var pPred = (w0[0] / ws0) * marg;
        for (var j = 0; j < 10; j++) {
          final row = bins[j][st[j]];
          if (row == null) {
            pPred += (w0[j + 1] / ws0) * marg;
          } else {
            pPred += (w0[j + 1] / ws0) * ((row[b] ?? 0.0) + alpha * marg) / (row[-1]! + alpha);
          }
        }
        final stepNll = math.min(6.0, -math.log(math.max(pPred, 1e-6)));
        emaNll = idxK == 1 ? stepNll : (0.82 * emaNll + 0.18 * stepNll);
      }

      for (var j = 0; j < 10; j++) {
        final row = bins[j][st[j]];
        if (row != null) {
          final hits = row[b] ?? 0.0;
          final rtot = row[-1]!;
          final pj = (hits + alpha * marg) / (rtot + alpha);
          ev[j + 1] += math.log(math.max(pj / marg, 1e-12));
        }
      }

      if (gamma < 1.0) {
        for (var j = 0; j < 10; j++) {
          ev[j + 1] *= gamma;
          for (final row in bins[j].values) {
            row.updateAll((_, v) => v * gamma);
          }
        }
        gCnt.updateAll((_, v) => v * gamma);
        gTot *= gamma;
      }

      for (var j = 0; j < 10; j++) {
        final row = bins[j].putIfAbsent(st[j], () => <int, double>{-1: 0.0});
        row[b] = (row[b] ?? 0.0) + 1.0;
        row[-1] = row[-1]! + 1.0;
      }
      gCnt[b] = (gCnt[b] ?? 0.0) + 1.0;
      gTot += 1.0;
    }

    var mx = ev[0];
    for (var j = 1; j < 11; j++) {
      if (ev[j] > mx) mx = ev[j];
    }
    var ws = 0.0;
    for (var j = 0; j < 11; j++) {
      final d = ev[j] - mx;
      final e = d < -60.0 ? math.exp(-60.0) : math.exp(d);
      wts[j] = e;
      ws += e;
    }
    for (var j = 0; j < 11; j++) {
      wts[j] /= ws;
    }

    _fillStates(st, today, curWork, curWd5);
    final post = <int, double>{};
    final baseD = <int, double>{};
    for (final e in gCnt.entries) {
      final b = e.key;
      final base = (e.value + invU) / (gTot + 1.0);
      baseD[b] = base;
      var p = wts[0] * base;
      for (var j = 0; j < 10; j++) {
        final row = bins[j][st[j]];
        if (row == null) {
          p += wts[j + 1] * base;
        } else {
          p += wts[j + 1] * ((row[b] ?? 0.0) + alpha * base) / (row[-1]! + alpha);
        }
      }
      post[b] = p;
    }
    return (post: post, base: baseD, wts: wts, emaNll: emaNll);
  }

  /// Exact Hierarchical Bayesian Online Changepoint Detection (matching ml/apex_features.py `_hbocpd`).
  static ({Map<int, double> probs, double shortMass, double logRun}) _hbocpd(
    List<int> eventsNewestFirst, {
    double hazard = 0.035,
    double alpha = 0.5,
  }) {
    final n = eventsNewestFirst.length;
    if (n == 0) return (probs: const {}, shortMass: 0.0, logRun: 0.0);

    var weights = <double>[];
    final gCnt = <int, int>{};
    var gTot = 0;
    const invU = 1.0 / 414.0;
    final stay = 1.0 - hazard;

    for (var i = n - 1; i >= 0; i--) {
      final b = eventsNewestFirst[i];
      final marg = ((gCnt[b] ?? 0) + invU) / (gTot + 1.0);
      final g0 = 0.5 * marg + 0.5 * invU;
      final post = List<double>.filled(weights.length + 1, 0.0);
      post[0] = hazard * g0;
      var hits = 0;
      var tot = post[0];
      for (var r = 1; r <= weights.length; r++) {
        if (eventsNewestFirst[i + r] == b) hits++;
        final v = stay * weights[r - 1] * (hits + alpha * g0) / (r + alpha);
        post[r] = v;
        tot += v;
      }
      final invTot = tot > 0 ? 1.0 / tot : 1.0;
      for (var k = 0; k < post.length; k++) {
        post[k] *= invTot;
      }
      weights = post;
      gCnt[b] = (gCnt[b] ?? 0) + 1;
      gTot++;
    }

    final result = <int, double>{};
    var g0Mass = hazard;
    var suffix = 0.0;
    var expRun = 0.0;
    var shortMass = 0.0;
    for (var idx = weights.length - 1; idx >= 0; idx--) {
      final r = idx + 1;
      final w = weights[idx];
      expRun += r * w;
      if (r <= 3) shortMass += w;
      final denom = r + alpha;
      g0Mass += stay * w * (alpha / denom);
      suffix += stay * w / denom;
      final b = eventsNewestFirst[idx];
      result[b] = (result[b] ?? 0.0) + suffix;
    }
    for (final e in gCnt.entries) {
      final marg = (e.value + invU) / (gTot + 1.0);
      final g0 = 0.5 * marg + 0.5 * invU;
      result[e.key] = (result[e.key] ?? 0.0) + g0Mass * g0;
    }
    return (probs: result, shortMass: shortMass, logRun: math.log(1.0 + expRun) / 4.6);
  }

  /// Run full causal AMIE-Apex v3 inference for destination task given origin `o` and timestamp `t`.
  ({Float32List probs, Float32List pMem, Float32List pSpatial, double repeatGate}) predict(
    List<Trip> pastNewestFirst,
    int o,
    int t,
    Map<String, int> index,
    Int64List masks, {
    List<double>? phaseTrace,
    List<double>? transitTrace,
  }) {
    // Filter strictly causal valid trips (max 96)
    final validA = <int>[];
    final validB = <int>[];
    final validT = <int>[];
    for (final trip in pastNewestFirst) {
      if (trip.time >= t) continue;
      final a = index[trip.from];
      final b = index[trip.to];
      if (a == null || b == null) continue;
      validA.add(a);
      validB.add(b);
      validT.add(trip.time);
      if (validA.length == 96) break;
    }

    final dt = shanghaiClock(t);
    final curMin = dt.hour * 60 + dt.minute;
    final curWork = workingDay(dt) ? 1 : 0;
    final curWd5 = dt.weekday <= 5 ? 1 : 0;
    final curDow = dt.weekday;
    final today = (t + 28800000) ~/ 86400000;
    final theta = curMin * (2.0 * math.pi / 1440.0);
    final sinT = math.sin(theta);
    final cosT = math.cos(theta);

    final nPast = validA.length;
    final lastA = nPast > 0 ? validA[0] : -1;
    final lastB = nPast > 0 ? validB[0] : -1;
    final lastT = nPast > 0 ? validT[0] : t;
    final gapH = nPast > 0 ? math.max(0.0, (t - lastT) / 3600000.0) : 0.0;
    final gapD = gapH / 24.0;
    final isChained = (nPast > 0 && lastB == o) ? 1.0 : 0.0;
    final logGapH = math.log(1.0 + gapH);

    // Per-station sparse maps / arrays (only touched stations!)
    final origCnt = Int32List(nStations);
    final destCnt = Int32List(nStations);
    final degCnt = Int32List(nStations);
    final dirCnt = Int32List(nStations);
    final revCnt = Int32List(nStations);
    final revW = Float64List(nStations);
    final maxRecAny = Float64List(nStations);
    final maxRecDir = Float64List(nStations);
    final maxRecRev = Float64List(nStations);
    final dirDays = <int, Set<int>>{};
    final allDirDays = <int>{};

    final wClkSharp = Float64List(nStations);
    final wClkBroad = Float64List(nStations);
    final wWorkRec = Float64List(nStations);
    final wDowRec = Float64List(nStations);
    final wWorkClk = Float64List(nStations);
    final wDowClk = Float64List(nStations);
    final wFastRec = Float64List(nStations);
    final wCalRec = Float64List(nStations);
    final wMkv1 = Float64List(nStations);
    final wDwell = Float64List(nStations);

    var sClkSharp = 0.0, sClkBroad = 0.0, sWorkRec = 0.0, sDowRec = 0.0;
    var sWorkClk = 0.0, sDowClk = 0.0, sFastRec = 0.0, sCalRec = 0.0, sMkv1 = 0.0, sDwell = 0.0;

    final directChronoRev = <({int day, int w, int wd5, int b})>[];
    final directIdsNf = <int>[];
    final directWorkIdsNf = <int>[];

    final destToday = Uint8List(nStations);
    var nTodayTrips = 0;
    var firstOrigToday = -1;
    final recent16hA = <int>[];
    final recent16hB = <int>[];
    final firstDayMin = <int, int>{};

    var lastDirDest = -1, secondDirDest = -1, directIdx = 0;

    var lastGapIdx = -1;
    for (var i = 0; i < nPast - 1; i++) {
      if (validT[i] - validT[i + 1] > 14 * 86400000) {
        lastGapIdx = i;
        break;
      }
    }
    final postGapDir = <int, double>{};
    final preGapDir = <int, double>{};
    var sPostGap = 0.0;

    var userLineMask = 0;
    final userSpec = Float64List(4);
    var userSpecW = 0.0;
    final roleSumAll = Float64List(5);
    var roleWAll = 0.0;
    final roleSumSw = Float64List(5);
    var roleWSw = 0.0;

    final uniqOdSeen = <int>{};
    var uSameLine = 0.0, uNear40 = 0.0, uGrav9 = 0.0, uRad = 0.0, uKm = 0.0, uHop = 0.0, uXfer = 0.0;

    final rec8Ep = <int, double>{};
    final oldEp = <int, double>{};

    var decSp = 1.0;
    var decRev = 1.0;
    var p94 = 1.0, p85 = 1.0, p86 = 1.0, p92 = 1.0, p90 = 1.0, p93 = 1.0, p68 = 1.0;
    for (var i = 0; i < nPast; i++) {
      final a = validA[i];
      final b = validB[i];
      final u = validT[i];
      final udt = shanghaiClock(u);
      final uMin = udt.hour * 60 + udt.minute;
      final uWork = workingDay(udt) ? 1 : 0;
      final uWd5 = udt.weekday <= 5 ? 1 : 0;
      final uDow = udt.weekday;
      final uDay = (u + 28800000) ~/ 86400000;

      final recI = 1.0 / (i + 1.0);
      origCnt[a]++;
      destCnt[b]++;
      degCnt[a]++;
      degCnt[b]++;
      if (recI > maxRecAny[a]) maxRecAny[a] = recI;
      if (recI > maxRecAny[b]) maxRecAny[b] = recI;

      firstDayMin[uDay] = uMin;

      if (uDay == today) {
        destToday[b] = 1;
        nTodayTrips++;
        firstOrigToday = a; // newest -> oldest, so last overwritten is earliest today!
      }
      if (t - u <= 16 * 3600000) {
        recent16hA.add(a);
        recent16hB.add(b);
      }

      if (i < 8) {
        rec8Ep[a] = (rec8Ep[a] ?? 0.0) + 1.0;
        rec8Ep[b] = (rec8Ep[b] ?? 0.0) + 1.0;
      } else {
        oldEp[a] = (oldEp[a] ?? 0.0) + 1.0;
        oldEp[b] = (oldEp[b] ?? 0.0) + 1.0;
      }

      userLineMask |= masks[a] | masks[b];
      final aOff = a * 16;
      final bOff = b * 16;
      for (var k = 0; k < 4; k++) {
        userSpec[k] += decSp * (nodes[aOff + 12 + k] + nodes[bOff + 12 + k]);
      }
      userSpecW += 2.0 * decSp;
      for (var k = 0; k < 5; k++) {
        final rv = nodes[bOff + 7 + k];
        roleSumAll[k] += decSp * rv;
        if (uWork == curWork) roleSumSw[k] += decSp * rv;
      }
      roleWAll += decSp;
      if (uWork == curWork) roleWSw += decSp;

      final odKey = a * nStations + b;
      if (uniqOdSeen.add(odKey)) {
        final hx = hxU8[odKey];
        final xf = hx >> 6;
        final hp = hx & 63;
        final kmv = kmU8[odKey];
        final rkv = rkU8[odKey];
        if (xf == 0) uSameLine += 1.0;
        uNear40 += _lutNear40[rkv];
        uGrav9 += _lutGrav9[kmv];
        uRad += _lutRad[rdU8[odKey]];
        uKm += kmv * (76.5 / 255.0);
        uHop += hp;
        uXfer += xf;
      }

      if (b == o) {
        revCnt[a]++;
        revW[a] += decRev;
        if (recI > maxRecRev[a]) maxRecRev[a] = recI;
      }

      if (a == o) {
        if (lastDirDest < 0) {
          lastDirDest = b;
        } else if (secondDirDest < 0 && b != lastDirDest) {
          secondDirDest = b;
        }
        dirCnt[b]++;
        final rDir = 1.0 / (directIdx + 1.0);
        if (rDir > maxRecDir[b]) maxRecDir[b] = rDir;
        (dirDays[b] ??= <int>{}).add(uDay);
        allDirDays.add(uDay);

        directChronoRev.add((day: uDay, w: uWork, wd5: uWd5, b: b));
        directIdsNf.add(b);
        if (uWork == curWork) directWorkIdsNf.add(b);

        if (lastGapIdx >= 0) {
          if (i <= lastGapIdx) {
            postGapDir[b] = (postGapDir[b] ?? 0.0) + 1.0;
            sPostGap += 1.0;
          } else {
            preGapDir[b] = (preGapDir[b] ?? 0.0) + 1.0;
          }
        }

        final uTheta = uMin * (2.0 * math.pi / 1440.0);
        final cdiff = math.cos(theta - uTheta) - 1.0;
        final cSharp = math.exp(10.0 * cdiff);
        final cBroad = math.exp(2.5 * cdiff);
        final wMatch = 0.10 + (uWork == curWork ? 0.90 : 0.0);
        final dMatch = 0.08 + (uDow == curDow ? 0.92 : 0.0);

        final kSharp = cSharp * p94;
        final kBroad = cBroad * p85;
        final kWork = wMatch * p86;
        final kDow = dMatch * p92;
        final kWclk = wMatch * cBroad * p90;
        final kDclk = dMatch * cBroad * p93;
        final kFast = p68;
        final kCal = math.exp(-math.max(0, today - uDay) / 14.0);

        wClkSharp[b] += kSharp;
        sClkSharp += kSharp;
        wClkBroad[b] += kBroad;
        sClkBroad += kBroad;
        wWorkRec[b] += kWork;
        sWorkRec += kWork;
        wDowRec[b] += kDow;
        sDowRec += kDow;
        wWorkClk[b] += kWclk;
        sWorkClk += kWclk;
        wDowClk[b] += kDclk;
        sDowClk += kDclk;
        wFastRec[b] += kFast;
        sFastRec += kFast;
        wCalRec[b] += kCal;
        sCalRec += kCal;

        if (i + 1 < nPast) {
          final pa = validA[i + 1];
          final pb = validB[i + 1];
          final pt = validT[i + 1];
          if (pa == lastA && pb == lastB) {
            wMkv1[b] += p90;
            sMkv1 += p90;
          }
          if (pb == o && isChained > 0.5) {
            final pGapH = math.max(0.0, (u - pt) / 3600000.0);
            var kd = math.exp(-(logGapH - math.log(1.0 + pGapH)).abs() / 0.65) * p90;
            if (pa == lastA) kd *= 1.8;
            wDwell[b] += kd;
            sDwell += kd;
          }
        }
        directIdx++;
        p94 *= 0.94;
        p85 *= 0.85;
        p86 *= 0.86;
        p92 *= 0.92;
        p90 *= 0.90;
        p93 *= 0.93;
        p68 *= 0.68;
      }
      decSp *= 0.96;
      decRev *= 0.85;
    }

    // Second chronological scan for causal user propensities
    final seenRun = Uint8List(nStations);
    final seenOrigRun = Uint8List(nStations);
    final retFromNewOrig = Int32List(nStations);
    var nNovAll = 0, nNovO = 0, nNovRec12 = 0;
    var nChainedAll = 0, nImmRetAll = 0, nChainedO = 0, nImmRetO = 0;
    var totFromNewOrig = 0;
    var prevA = -1, prevB = -1;
    final rec12Start = math.max(0, nPast - 12);
    for (var stepIdx = 0; stepIdx < nPast; stepIdx++) {
      final revIdx = nPast - 1 - stepIdx;
      final a = validA[revIdx];
      final b = validB[revIdx];
      if (seenRun[b] == 0) {
        nNovAll++;
        if (a == o) nNovO++;
        if (stepIdx >= rec12Start) nNovRec12++;
      }
      if (seenOrigRun[a] == 0) {
        retFromNewOrig[b]++;
        totFromNewOrig++;
      }
      if (prevA >= 0 && prevB == a) {
        nChainedAll++;
        final isRet = b == prevA;
        if (isRet) nImmRetAll++;
        if (a == o) {
          nChainedO++;
          if (isRet) nImmRetO++;
        }
      }
      seenRun[a] = 1;
      seenRun[b] = 1;
      seenOrigRun[a] = 1;
      prevA = a;
      prevB = b;
    }

    double relSin = sinT, relCos = cosT;
    if (firstDayMin.isNotEmpty) {
      var cs = 0.0, ss = 0.0;
      for (final mn in firstDayMin.values) {
        final ang = mn * (2.0 * math.pi / 1440.0);
        cs += math.cos(ang);
        ss += math.sin(ang);
      }
      final meanAng = math.atan2(ss, cs);
      relSin = math.sin(theta - meanAng);
      relCos = math.cos(theta - meanAng);
    }

    var homeId = -1, maxDeg = 0;
    final candIds = <int>[];
    for (var s = 0; s < nStations; s++) {
      final dv = degCnt[s];
      if (dv > 0) {
        if (dv > maxDeg || (dv == maxDeg && (homeId < 0 || s < homeId))) {
          maxDeg = dv;
          homeId = s;
        }
        if (s != o) candIds.add(s);
      }
    }
    final nCand = candIds.length;

    var anchorShift = 0.0;
    if (rec8Ep.isNotEmpty && oldEp.isNotEmpty) {
      var dot = 0.0, n1 = 0.0, n2 = 0.0;
      for (final e in rec8Ep.entries) {
        dot += e.value * (oldEp[e.key] ?? 0.0);
        n1 += e.value * e.value;
      }
      for (final v in oldEp.values) {
        n2 += v * v;
      }
      anchorShift = 1.0 - dot / math.max(math.sqrt(n1) * math.sqrt(n2), 1e-8);
    }

    var gapAgree = 0.5;
    if (postGapDir.isNotEmpty && preGapDir.isNotEmpty) {
      var dot = 0.0, n1 = 0.0, n2 = 0.0;
      for (final e in postGapDir.entries) {
        dot += e.value * (preGapDir[e.key] ?? 0.0);
        n1 += e.value * e.value;
      }
      for (final v in preGapDir.values) {
        n2 += v * v;
      }
      gapAgree = dot / math.max(math.sqrt(n1) * math.sqrt(n2), 1e-8);
    }

    var unclosedOrig16h = -1;
    if (recent16hA.isNotEmpty) {
      final returnedSet = Uint8List(nStations);
      for (final b in recent16hB) {
        returnedSet[b] = 1;
      }
      for (var k = recent16hA.length - 1; k >= 0; k--) {
        final a = recent16hA[k];
        if (a != o && returnedSet[a] == 0) {
          unclosedOrig16h = a;
          break;
        }
      }
    }

    final directChrono = directChronoRev.reversed.toList();
    final bmaFull = _periodicBma(directChrono, today, curWork, curWd5, 1.0);
    final bmaDisc = _periodicBma(directChrono, today, curWork, curWd5, 0.86);
    final bocpdAll = _hbocpd(directIdsNf);
    final bocpdWork = _hbocpd(directWorkIdsNf);

    if (phaseTrace != null) {
      // Expose real 7-bin periodic summary to Observatory: [stationary, p2..p7]
      phaseTrace.add(bmaFull.wts[0]);
      phaseTrace.add(bmaFull.wts[4]);
      phaseTrace.add(bmaFull.wts[5]);
      phaseTrace.add(bmaFull.wts[6] + bmaFull.wts[9] + bmaFull.wts[10]);
      phaseTrace.add(bmaFull.wts[7]);
      phaseTrace.add(bmaFull.wts[8]);
      phaseTrace.add(bmaFull.wts[3] + bmaFull.wts[1] + bmaFull.wts[2]);
    }

    final nDir = directIdsNf.length;
    var empEntO = 0.0;
    var uniqDirCnt = 0;
    if (nDir > 0) {
      for (var s = 0; s < nStations; s++) {
        final c = dirCnt[s];
        if (c > 0) {
          uniqDirCnt++;
          final pf = c / nDir;
          empEntO -= pf * math.log(pf);
        }
      }
    }
    final empEntONorm = uniqDirCnt > 1 ? empEntO / math.log(uniqDirCnt) : 0.0;
    final empUniqO = uniqDirCnt / math.max(1.0, nDir.toDouble());

    final dowAng = curDow * (2.0 * math.pi / 7.0);
    var wfShift = 0.0, wdShift = 0.0;
    for (var j = 4; j < 11; j++) {
      wfShift += bmaFull.wts[j];
      wdShift += bmaDisc.wts[j];
    }

    final qBehav = Float64List(qBehavDim)
      ..[0] = 1.0
      ..[1] = curWork.toDouble()
      ..[2] = curWd5.toDouble()
      ..[3] = curWork != curWd5 ? 1.0 : 0.0
      ..[4] = sinT
      ..[5] = cosT
      ..[6] = math.sin(2.0 * theta)
      ..[7] = math.cos(2.0 * theta)
      ..[8] = math.sin(dowAng)
      ..[9] = math.cos(dowAng)
      ..[10] = relSin
      ..[11] = relCos
      ..[12] = math.log(1.0 + nPast) / 4.6
      ..[13] = math.log(1.0 + nDir) / 4.6
      ..[14] = math.log(1.0 + nCand) / 4.0
      ..[15] = logGapH / 5.0
      ..[16] = math.log(1.0 + gapD) / 4.5
      ..[17] = gapD > 14.0 ? 1.0 : 0.0
      ..[18] = isChained
      ..[19] = math.min(nTodayTrips, 8) / 4.0
      ..[20] = (homeId == o && nPast > 0) ? 1.0 : 0.0
      ..[21] = math.log(1.0 + origCnt[o]) / 4.6
      ..[22] = math.log(1.0 + destCnt[o]) / 4.6
      ..[23] = (nNovAll + 1.0) / (nPast + 4.0)
      ..[24] = (nNovO + 0.5) / (nDir + 2.0)
      ..[25] = (nNovRec12 + 0.5) / (math.min(nPast, 12) + 2.0)
      ..[26] = (nImmRetAll + 0.5) / (nChainedAll + 1.5)
      ..[27] = (nImmRetO + 0.5) / (nChainedO + 1.5)
      ..[28] = empEntONorm
      ..[29] = empUniqO
      ..[30] = 1.0 - bmaFull.wts[0]
      ..[31] = 1.0 - bmaDisc.wts[0]
      ..[32] = bocpdAll.shortMass
      ..[33] = bocpdWork.shortMass
      ..[34] = bocpdAll.logRun
      ..[35] = anchorShift
      ..[36] = bmaFull.wts[1]
      ..[37] = bmaFull.wts[2]
      ..[38] = bmaFull.wts[3]
      ..[39] = wfShift
      ..[40] = bmaDisc.wts[1]
      ..[41] = bmaDisc.wts[3]
      ..[42] = wdShift
      ..[43] = gapAgree
      ..[44] = sPostGap > 0 ? 1.0 : 0.0
      ..[45] = math.min(bmaFull.emaNll, 6.0) / 3.0;

    if (userSpecW > 0.0) {
      for (var k = 0; k < 4; k++) {
        userSpec[k] /= userSpecW;
      }
    }
    final qGeo = Float64List(qGeoDim);
    qGeo.setRange(0, qBehavDim, qBehav);
    final nUod = uniqOdSeen.length;
    if (nPast > 0 && nUod > 0) {
      var sumLp = 0.0, nUniqDest = 0;
      for (var s = 0; s < nStations; s++) {
        if (destCnt[s] > 0) {
          sumLp += nodes[s * 16];
          nUniqDest++;
        }
      }
      final meanLp = sumLp / math.max(1, nUniqDest);
      final sqU = math.sqrt(nUniqDest);
      final sqOd = math.sqrt(nUod);
      qGeo[46] = ((meanLp - refs[0]) * sqU / 1.5).clamp(-4.0, 4.0);
      qGeo[47] = ((uSameLine / nUod - refs[1]) * sqOd).clamp(-4.0, 4.0);
      qGeo[48] = ((uNear40 / nUod - refs[2]) * sqOd).clamp(-4.0, 4.0);
      qGeo[49] = ((uGrav9 / nUod - refs[3]) * sqOd).clamp(-4.0, 4.0);
      qGeo[50] = ((uRad / nUod - refs[4]) * sqOd).clamp(-4.0, 4.0);
      qGeo[51] = (uKm / nUod) / 30.0;
      qGeo[52] = (uHop / nUod) / 20.0;
      qGeo[53] = (uXfer / nUod) / 2.0;
      final invRa = 1.0 / math.max(roleWAll, 1e-6);
      for (var k = 0; k < 5; k++) {
        final ra = roleSumAll[k] * invRa;
        qGeo[54 + k] = ra;
        qGeo[59 + k] = roleWSw > 1e-6 ? roleSumSw[k] / roleWSw : ra;
      }
      final cov = Float64List(5);
      for (var s = 0; s < nStations; s++) {
        if (degCnt[s] > 0) {
          final off = s * 16 + 7;
          for (var k = 0; k < 5; k++) {
            cov[k] += nodes[off + k];
          }
        }
      }
      for (var k = 0; k < 5; k++) {
        qGeo[64 + k] = math.log(1.0 + cov[k]) / 2.5;
      }
    } else {
      qGeo[51] = 0.5;
      qGeo[52] = 0.5;
      qGeo[53] = 0.5;
    }
    for (var k = 0; k < 7; k++) {
      qGeo[69 + k] = nodes[o * 16 + k];
    }

    // =========================================================================
    // MODULE B: 4-Expert Specialized Spatial Meta-Decoder (Single Cache-Local Loop!)
    // =========================================================================
    final hG1 = _hG1;
    _linBias(qGeo, gW1, gB1, hG1);
    for (var j = 0; j < dGeo1; j++) {
      hG1[j] = _silu(hG1[j]);
    }
    final hG2 = _hG2;
    _linBias(hG1, gW2, gB2, hG2);
    for (var j = 0; j < dGeo2; j++) {
      hG2[j] = _silu(hG2[j]);
    }

    final cRole = _cRole;
    final cRad = _cRad;
    final cTopo = _cTopo;
    final wSp = _wSp;
    _linBias(hG2, gRoleW, gRoleB, cRole);
    _linBias(hG2, gRadW, gRadB, cRad);
    _linBias(hG2, gTopoW, gTopoB, cTopo);
    _linBias(hG2, gSpW, gSpB, wSp);
    _softmaxInPlace(wSp, -1);
    for (var k = 0; k < 4; k++) {
      wSp[k] *= (1.0 - unifFloor);
    }
    wSp[3] += unifFloor;

    var tauSp0 = 1.0, tauSp1 = 1.0, tauSp2 = 1.0;
    if (gTauW != null && gTauB != null) {
      final tRaw = _tRaw;
      _linBias(hG2, gTauW!, gTauB!, tRaw);
      tauSp0 = 0.50 + 1.25 * _sigmoid(tRaw[0]);
      tauSp1 = 0.50 + 1.25 * _sigmoid(tRaw[1]);
      tauSp2 = 0.50 + 1.25 * _sigmoid(tRaw[2]);
    }

    final pRole = _pRole;
    final pRad = _pRad;
    final pTopo = _pTopo;
    final oRow = o * nStations;
    final hasHome = homeId >= 0;
    final hRow = hasHome ? homeId * nStations : 0;
    final us0 = userSpec[0], us1 = userSpec[1], us2 = userSpec[2], us3 = userSpec[3];

    for (var s = 0; s < nStations; s++) {
      if (s == o) continue;
      final nOff = s * 16;
      final n0 = nodes[nOff], n1 = nodes[nOff + 1], n2 = nodes[nOff + 2];
      final n3 = nodes[nOff + 3], n4 = nodes[nOff + 4], n5 = nodes[nOff + 5], n6 = nodes[nOff + 6];

      final odIdx = oRow + s;
      final hx = hxU8[odIdx];
      final xf = hx >> 6;
      final hpO = hx & 63;
      final kmv = kmU8[odIdx];
      final rkv = rkU8[odIdx];
      final rdv = rdU8[odIdx];

      final d0 = xf == 0 ? 1.0 : 0.0;
      final d1 = xf == 1 ? 1.0 : 0.0;
      final d2 = xf / 3.0;
      final d3 = _lutGrav9[kmv];
      final d4 = _lutKmShort[kmv];
      final d5 = _lutKmLong[kmv];
      final d6 = _lutNear40[rkv];
      final d7 = _lutNear15[rkv];
      final d8 = _lutLogRank[rkv];
      final d9 = _lutRad[rdv];

      double d10 = 0.0, d11 = 0.0, d12 = 0.0, d13 = 0.0, d14 = 0.0, d15 = 0.0, d17 = 0.0;
      if (hasHome) {
        final hIdx = hRow + s;
        final hrk = rkU8[hIdx];
        final hxh = hxU8[hIdx];
        d10 = _lutLogRank[hrk];
        d11 = _lutNear40[hrk];
        d12 = _lutGrav9[kmU8[hIdx]];
        d13 = (hxh >> 6) == 0 ? 1.0 : 0.0;
        d14 = (masks[s] & userLineMask) != 0 ? 1.0 : 0.0;
        d15 = us0 * nodes[nOff + 12] + us1 * nodes[nOff + 13] + us2 * nodes[nOff + 14] + us3 * nodes[nOff + 15];
        if (isV4) d17 = _lutHopDecay[hxh & 63];
      }

      var lRole = cRole[0] * n0 +
          cRole[1] * n1 +
          cRole[2] * n2 +
          cRole[3] * n3 +
          cRole[4] * n4 +
          cRole[5] * n5 +
          cRole[6] * n6 +
          cRole[7] * nodes[nOff + 7] +
          cRole[8] * nodes[nOff + 8] +
          cRole[9] * nodes[nOff + 9] +
          cRole[10] * nodes[nOff + 10] +
          cRole[11] * nodes[nOff + 11] +
          cRole[12] * d0 +
          cRole[13] * d1 +
          cRole[14] * d2 +
          cRole[15] * d3 +
          cRole[16] * d4 +
          cRole[17] * d5 +
          cRole[18] * d6 +
          cRole[19] * d7 +
          cRole[20] * d8 +
          cRole[21] * d9 +
          cRole[22] * d10 +
          cRole[23] * d11 +
          cRole[24] * d12 +
          cRole[25] * d13 +
          cRole[26] * d14 +
          cRole[27] * d15;

      var lRad = cRad[0] * n0 +
          cRad[1] * n1 +
          cRad[2] * n2 +
          cRad[3] * n3 +
          cRad[4] * n4 +
          cRad[5] * n5 +
          cRad[6] * n6 +
          cRad[7] * d0 +
          cRad[8] * d1 +
          cRad[9] * d2 +
          cRad[10] * d3 +
          cRad[11] * d4 +
          cRad[12] * d5 +
          cRad[13] * d6 +
          cRad[14] * d7 +
          cRad[15] * d8 +
          cRad[16] * d9 +
          cRad[17] * d10 +
          cRad[18] * d11 +
          cRad[19] * d12 +
          cRad[20] * d13 +
          cRad[21] * d14 +
          cRad[22] * d15;

      var lTopo = cTopo[0] * n3 +
          cTopo[1] * n4 +
          cTopo[2] * n5 +
          cTopo[3] * d0 +
          cTopo[4] * d1 +
          cTopo[5] * d2 +
          cTopo[6] * d3 +
          cTopo[7] * d4 +
          cTopo[8] * d5 +
          cTopo[9] * d6 +
          cTopo[10] * d7 +
          cTopo[11] * d8 +
          cTopo[12] * d10 +
          cTopo[13] * d11 +
          cTopo[14] * d12 +
          cTopo[15] * d13 +
          cTopo[16] * d14 +
          cTopo[17] * d15;

      if (isV4) {
        final d16 = _lutHopDecay[hpO];
        final d18 = hpO * (1.0 / 30.0);
        lRole += cRole[28] * d16 + cRole[29] * d17 + cRole[30] * d18;
        lRad += cRad[23] * d16 + cRad[24] * d17 + cRad[25] * d18;
        lTopo += cTopo[18] * d16 + cTopo[19] * d17 + cTopo[20] * d18;
      }

      pRole[s] = _softcap(lRole, 10.0) * tauSp0;
      pRad[s] = _softcap(lRad, 10.0) * tauSp1;
      pTopo[s] = _softcap(lTopo, 10.0) * tauSp2;
    }

    _softmaxInPlace(pRole, o);
    _softmaxInPlace(pRad, o);
    _softmaxInPlace(pTopo, o);

    const unifVal = 1.0 / (nStations - 1);
    final pSp = Float32List(nStations);
    final seenMask = _seenMask;
    seenMask.fillRange(0, nStations, 0);
    for (final s in candIds) {
      seenMask[s] = 1;
    }

    var spSeenMass = 0.0, zU = 0.0, spMaxUnseen = 0.0;
    final w0 = wSp[0], w1 = wSp[1], w2 = wSp[2], w3u = wSp[3] * unifVal;
    for (var s = 0; s < nStations; s++) {
      if (s == o) continue;
      final v = w0 * pRole[s] + w1 * pRad[s] + w2 * pTopo[s] + w3u;
      pSp[s] = v;
      if (seenMask[s] == 1) {
        spSeenMass += v;
      } else {
        zU += v;
        if (v > spMaxUnseen) spMaxUnseen = v;
      }
    }
    final invZU = 1.0 / math.max(zU, 1e-12);

    // =========================================================================
    // MODULE A: N-Round Pre-Norm RMSNorm Competitive Set-Transformer
    // =========================================================================
    final pMemFull = Float32List(nStations);
    final zSetLast = _zSetLast;
    zSetLast.fillRange(0, dMem, 0.0);
    var memMaxP = 0.0, memEnt = 0.0, memGap = 0.0;

    if (nCand > 0) {
      // Precompute spatial log-prob mean over M
      final spLp = Float64List(nCand);
      var spLpMean = 0.0;
      for (var ci = 0; ci < nCand; ci++) {
        final lp = math.log(math.max(pSp[candIds[ci]], 1e-8)) + 6.0;
        spLp[ci] = lp;
        spLpMean += lp;
      }
      spLpMean /= nCand;

      // Hoist q_behav @ m_wq1 + m_b1 outside candidate loop!
      final qProj1 = _qProj1;
      _linBias(qBehav, mWq1, mB1, qProj1);

      var sRevW = 0.0;
      for (final s in candIds) {
        sRevW += revW[s];
      }
      final inv2n = 1.0 / math.max(1.0, 2.0 * nPast);
      final invMaxDeg = 1.0 / math.max(1.0, maxDeg.toDouble());
      final invDir = 1.0 / math.max(1.0, nDir.toDouble());
      final invDirDays = 1.0 / math.max(1.0, allDirDays.length.toDouble());
      final invNewOrig = 1.0 / math.max(1.0, totFromNewOrig.toDouble());

      while (_hStatesPool.length < nCand) {
        _hStatesPool.add(Float64List(dMem));
        _hnStatesPool.add(Float64List(dMem));
      }
      final hStates = _hStatesPool;
      final cx = _cx;

      for (var ci = 0; ci < nCand; ci++) {
        final sId = candIds[ci];
        final dc = dirCnt[sId];
        final rc = revCnt[sId];
        final oc = origCnt[sId];
        final tc = destCnt[sId];
        final dg = degCnt[sId];
        final dfrac = dc * invDir;

        final pBf = bmaFull.post[sId] ?? 0.0;
        final bBf = bmaFull.base[sId] ?? 0.0;
        final lrBf = (pBf > 0 && bBf > 0) ? math.log(pBf / bBf).clamp(-4.0, 4.0) : 0.0;

        final pBd = bmaDisc.post[sId] ?? 0.0;
        final bBd = bmaDisc.base[sId] ?? 0.0;
        final lrBd = (pBd > 0 && bBd > 0) ? math.log(pBd / bBd).clamp(-4.0, 4.0) : 0.0;

        final pBa = bocpdAll.probs[sId] ?? 0.0;
        final pBw = bocpdWork.probs[sId] ?? 0.0;
        final lrBa = nDir > 0 ? math.log((pBa + 0.01) / (dfrac + 0.01)).clamp(-3.5, 3.5) : 0.0;

        final pCs = sClkSharp > 1e-12 ? wClkSharp[sId] / sClkSharp : 0.0;
        final pCb = sClkBroad > 1e-12 ? wClkBroad[sId] / sClkBroad : 0.0;
        final pWr = sWorkRec > 1e-12 ? wWorkRec[sId] / sWorkRec : 0.0;
        final pDr = sDowRec > 1e-12 ? wDowRec[sId] / sDowRec : 0.0;
        final pWc = sWorkClk > 1e-12 ? wWorkClk[sId] / sWorkClk : 0.0;
        final pDc = sDowClk > 1e-12 ? wDowClk[sId] / sDowClk : 0.0;
        final pFr = sFastRec > 1e-12 ? wFastRec[sId] / sFastRec : 0.0;
        final pCr = sCalRec > 1e-12 ? wCalRec[sId] / sCalRec : 0.0;
        final pM1 = sMkv1 > 1e-12 ? wMkv1[sId] / sMkv1 : 0.0;
        final pDw = sDwell > 1e-12 ? wDwell[sId] / sDwell : 0.0;
        final pRv = sRevW > 1e-12 ? revW[sId] / sRevW : 0.0;
        final pPg = sPostGap > 1e-12 ? (postGapDir[sId] ?? 0.0) / sPostGap : 0.0;

        final lrCs = sClkSharp > 1e-12 ? math.log((pCs + 0.01) / (dfrac + 0.01)).clamp(-3.5, 3.5) : 0.0;
        final lrDr = sDowRec > 1e-12 ? math.log((pDr + 0.01) / (dfrac + 0.01)).clamp(-3.5, 3.5) : 0.0;

        final immRev = (isChained > 0.5 && lastA == sId) ? 1.0 : 0.0;

        cx[0] = pBf;
        cx[1] = lrBf;
        cx[2] = pBd;
        cx[3] = lrBd;
        cx[4] = pBa;
        cx[5] = pBw;
        cx[6] = lrBa;
        cx[7] = pCs;
        cx[8] = lrCs;
        cx[9] = pCb;
        cx[10] = pWr;
        cx[11] = pDr;
        cx[12] = lrDr;
        cx[13] = pFr;
        cx[14] = pCr;
        cx[15] = pM1;
        cx[16] = sMkv1 > 1e-12 ? 1.0 : 0.0;
        cx[17] = pDw;
        cx[18] = sDwell > 1e-12 ? 1.0 : 0.0;
        cx[19] = pRv;
        cx[20] = dfrac;
        cx[21] = math.log(1.0 + dc) / 4.0;
        cx[22] = math.log(1.0 + rc) / 4.0;
        cx[23] = math.log(1.0 + oc) / 4.0;
        cx[24] = math.log(1.0 + tc) / 4.0;
        cx[25] = dg * inv2n;
        cx[26] = dg * invMaxDeg;
        cx[27] = oc / math.max(1.0, dg.toDouble());
        cx[28] = retFromNewOrig[sId] * invNewOrig;
        cx[29] = maxRecAny[sId];
        cx[30] = maxRecDir[sId];
        cx[31] = maxRecRev[sId];
        cx[32] = (dirDays[sId]?.length ?? 0) * invDirDays;
        cx[33] = sId == lastDirDest ? 1.0 : 0.0;
        cx[34] = sId == secondDirDest ? 1.0 : 0.0;
        cx[35] = immRev;
        cx[36] = immRev * math.exp(-gapH / 12.0);
        cx[37] = immRev * math.exp(-gapH / 28.0);
        cx[38] = destToday[sId].toDouble();
        cx[39] = (sId == firstOrigToday || sId == unclosedOrig16h) ? 1.0 : 0.0;
        cx[40] = pWc;
        cx[41] = pDc;
        cx[42] = pPg;
        cx[43] = sPostGap > 0 ? 1.0 : 0.0;
        cx[44] = pSp[sId];
        cx[45] = spLp[ci];
        cx[46] = spLp[ci] - spLpMean;

        final hi = hStates[ci];
        hi.setAll(0, qProj1);
        _linAdd(cx, mWx1, hi);
        for (var j = 0; j < dMem; j++) {
          hi[j] = _silu(hi[j]);
        }
      }

      // Pre-Norm RMSNorm Competitive Set-Transformer Rounds
      final hnStates = _hnStatesPool;
      final attScores = List<Float64List>.generate(nHeads, (_) => Float64List(nCand));
      final cAtt = _cAtt;
      final hMax = _hMax;
      final hMean = _hMean;
      final setIn = _setIn;
      final zSet = _zSet;
      final biasSet = _biasSet;
      final u2 = _u2;

      for (final layer in setLayers) {
        hMax.fillRange(0, dMem, double.negativeInfinity);
        hMean.fillRange(0, dMem, 0.0);
        for (var ci = 0; ci < nCand; ci++) {
          final hn = hnStates[ci];
          _rmsNorm(hStates[ci], layer.rn, hn);
          for (var j = 0; j < dMem; j++) {
            final v = hn[j];
            if (v > hMax[j]) hMax[j] = v;
            hMean[j] += v;
          }
          for (var h = 0; h < nHeads; h++) {
            var dot = 0.0;
            for (var j = 0; j < dMem; j++) {
              dot += hn[j] * layer.watt[j * nHeads + h];
            }
            attScores[h][ci] = dot;
          }
        }
        for (var j = 0; j < dMem; j++) {
          hMean[j] /= nCand;
        }
        cAtt.fillRange(0, dMem, 0.0);
        for (var h = 0; h < nHeads; h++) {
          final sc = attScores[h];
          _softmaxInPlace(sc, -1);
          final stOff = h * headDim;
          for (var ci = 0; ci < nCand; ci++) {
            final aw = sc[ci];
            final hn = hnStates[ci];
            for (var d = 0; d < headDim; d++) {
              cAtt[stOff + d] += aw * hn[stOff + d];
            }
          }
        }

        setIn.setRange(0, dMem, cAtt);
        setIn.setRange(dMem, 2 * dMem, hMax);
        setIn.setRange(2 * dMem, 3 * dMem, hMean);
        setIn.setRange(3 * dMem, 3 * dMem + qBehavDim, qBehav);
        _linBias(setIn, layer.wset, layer.bset, zSet);
        for (var j = 0; j < dMem; j++) {
          zSet[j] = _silu(zSet[j]);
        }

        // Hoist zSet @ w2z - hMax @ w2d + b2 outside candidate loop!
        _linBias(zSet, layer.w2z, layer.b2, biasSet);
        _linAdd(hMax, layer.w2d, biasSet, scale: -1.0);

        for (var ci = 0; ci < nCand; ci++) {
          u2.setAll(0, biasSet);
          _linAdd(hnStates[ci], layer.w2Eff, u2);
          for (var j = 0; j < dMem; j++) {
            u2[j] = _silu(u2[j]);
          }
          _linAdd(u2, layer.w2o, hStates[ci]);
        }
        zSetLast.setAll(0, zSet);
      }

      // Final Pre-Norm Readout + Softcap + Heteroscedastic tau_mem(q) + Softmax + Bayesian Dirichlet Floor
      var tauMem = 1.0;
      if (mTauW != null && mTauB != null) {
        var rawTm = mTauB![0].toDouble();
        for (var j = 0; j < dMem; j++) {
          rawTm += zSetLast[j] * mTauW![j];
        }
        for (var j = 0; j < qBehavDim; j++) {
          rawTm += qBehav[j] * mTauW![dMem + j];
        }
        tauMem = 0.40 + 1.40 * _sigmoid(rawTm);
      }
      final hOut = _hOut;
      final memLogits = Float64List(nCand);
      for (var ci = 0; ci < nCand; ci++) {
        _rmsNorm(hStates[ci], mOutRn, hOut);
        var sc = 0.0;
        for (var j = 0; j < dMem; j++) {
          sc += hOut[j] * mScore[j];
        }
        memLogits[ci] = _softcap(sc, 10.0) * tauMem;
      }
      _softmaxInPlace(memLogits, -1);
      final epsM = 0.06 / (nDir + 6.0);
      final unifM = epsM / nCand;
      final oneMinusEps = 1.0 - epsM;

      var secondMax = 0.0;
      for (var ci = 0; ci < nCand; ci++) {
        final p = oneMinusEps * memLogits[ci] + unifM;
        pMemFull[candIds[ci]] = p;
        if (p > memMaxP) {
          secondMax = memMaxP;
          memMaxP = p;
        } else if (p > secondMax) {
          secondMax = p;
        }
        if (p > 1e-8) memEnt -= p * math.log(p);
      }
      memEnt /= math.log(math.max(2, nCand));
      memGap = memMaxP - secondMax;
    }

    // =========================================================================
    // MODULE C: 3-Way EPR-Disjoint Gate + Good-Turing Exploration Floor
    // =========================================================================
    final gateIn = _gateIn;
    gateIn.setRange(0, dMem, zSetLast);
    gateIn.setRange(dMem, dMem + qBehavDim, qBehav);
    final gOff = dMem + qBehavDim;
    gateIn[gOff + 0] = memMaxP;
    gateIn[gOff + 1] = memEnt;
    gateIn[gOff + 2] = memGap;
    gateIn[gOff + 3] = spSeenMass;
    gateIn[gOff + 4] = spMaxUnseen;
    gateIn[gOff + 5] = wSp[0];
    gateIn[gOff + 6] = wSp[1];
    gateIn[gOff + 7] = wSp[2];
    gateIn[gOff + 8] = wSp[3];

    final hGt1 = _hGt1;
    _linBias(gateIn, gtW1, gtB1, hGt1);
    for (var j = 0; j < dGate; j++) {
      hGt1[j] = _silu(hGt1[j]);
    }
    final pi = _pi;
    _linBias(hGt1, gtW2, gtB2, pi);
    for (var k = 0; k < 3; k++) {
      pi[k] = _softcap(pi[k], 8.0);
    }
    _softmaxInPlace(pi, nCand == 0 ? 0 : -1);

    final flNov = nCand > 0 ? 0.25 / (nDir + 10.0) : 0.0;
    for (var k = 0; k < 3; k++) {
      pi[k] *= (1.0 - flNov);
    }
    pi[2] += flNov;

    final out = Float32List(nStations);
    final pi0 = pi[0], pi1 = pi[1], pi2u = pi[2] * invZU;
    var pNovelTotal = 0.0;
    for (var s = 0; s < nStations; s++) {
      if (s == o) continue;
      if (seenMask[s] == 1) {
        out[s] = pi0 * pMemFull[s] + pi1 * pSp[s];
      } else {
        final v = (pi1 + pi2u) * pSp[s];
        out[s] = v;
        pNovelTotal += v;
      }
    }

    if (transitTrace != null) {
      // 26-slot Observatory telemetry vector:
      // [0]: pre-floor novel prob, [1..8]: 8 key spatial/gate coefficients,
      // [9..20]: first 12 dims of zSetLast, [21..24]: 4 spatial expert weights, [25]: final novel prob
      transitTrace.add(pNovelTotal);
      transitTrace.addAll([
        wSp[0],
        wSp[1],
        wSp[2],
        wSp[3],
        pi[0],
        pi[1],
        pi[2],
        qGeo[46] / 4.0,
      ]);
      for (var k = 0; k < 12; k++) {
        transitTrace.add(k < zSetLast.length ? zSetLast[k] : 0.0);
      }
      transitTrace.addAll([wSp[0], wSp[1], wSp[2], wSp[3], pNovelTotal]);
    }

    return (probs: out, pMem: pMemFull, pSpatial: pSp, repeatGate: pi[0] + pi[1] * spSeenMass);
  }
}
