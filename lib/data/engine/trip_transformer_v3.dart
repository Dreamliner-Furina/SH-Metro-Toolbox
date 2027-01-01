// Trip Transformer V3 — 纯 Dart AOT 端侧推理与持续学习引擎。
//
// 架构：通用上海轨交出行基座（415 站图结构嵌入 + 权重共享 Looped Cross-Attention +
// Dual-Path Pointer-Generator 全路网/个人指针融合头）+ 端侧低秩 LoRA & 稀疏个人偏置适应。
//
// 数值契约：与 `ml/model_v3.py` & `ml/export_v3.py` 保持逐层浮点等价，
// 通过 `test/fixtures/trip_transformer_v3_parity.json` 进行自动化数值一致性校验。

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;
import 'neural_telemetry.dart';

/// Decode IEEE-754 binary16 (half-precision float) to IEEE-754 float64/float32.
double decodeFloat16(int bits) {
  final sign = (bits & 0x8000) != 0 ? -1.0 : 1.0;
  final exp = (bits >> 10) & 0x1F;
  final frac = bits & 0x03FF;
  if (exp == 0) {
    if (frac == 0) return sign * 0.0;
    return sign * math.pow(2.0, -14) * (frac / 1024.0);
  }
  if (exp == 31) {
    return frac == 0 ? sign * double.infinity : double.nan;
  }
  return sign * math.pow(2.0, exp - 15) * (1.0 + frac / 1024.0);
}

class TripTransformerV3Weights {
  TripTransformerV3Weights._({
    required this.modelName,
    required this.version,
    required this.dtype,
    required this.nStations,
    required this.dModel,
    required this.nHeads,
    required this.ffDim,
    required this.nLoops,
    required this.loraRank,
    required this.totalParams,
    required this.weightBytes,
    required this.blobSha256,
    required this.stationTable,
    required this.qFeatW,
    required this.qFeatB,
    required this.qOriginW,
    required this.qLastW,
    required this.mFeatW,
    required this.mFeatB,
    required this.mLabelW,
    required this.mOtherW,
    required this.normQW,
    required this.normFfW,
    required this.wq,
    required this.wk,
    required this.wv,
    required this.wo,
    required this.wUp,
    required this.wDown,
    required this.stepEmb,
    required this.loopInputAlpha,
    required this.loopResGain,
    required this.relBias,
    required this.normOutW,
    required this.wGlobal,
    required this.stationBias,
    required this.sameLineScale,
    required this.wPtr,
    required this.ptrLogTemp,
    required this.gateHW,
    required this.gateHB,
    required this.gateStatsW,
  }) : headDim = dModel ~/ nHeads;

  static const int noneStation = 415;
  static const int queryFeatDim = 20;
  static const int memFeatDim = 18;
  static const int relBiasDim = 6;
  static const int maxMemWindow = 32;

  final String modelName;
  final int version;
  final String dtype;
  final int nStations;
  final int dModel;
  final int nHeads;
  final int headDim;
  final int ffDim;
  final int nLoops;
  final int loraRank;
  final int totalParams;
  final int weightBytes;
  final String blobSha256;

  final Float32List stationTable; // (416, d)
  final Float32List qFeatW; // (d, 20)
  final Float32List qFeatB; // (d,)
  final Float32List qOriginW; // (d, d)
  final Float32List qLastW; // (d, d)
  final Float32List mFeatW; // (d, 18)
  final Float32List mFeatB; // (d,)
  final Float32List mLabelW; // (d, d)
  final Float32List mOtherW; // (d, d)
  final Float32List normQW; // (d,)
  final Float32List normFfW; // (d,)
  final Float32List wq; // (d, d)
  final Float32List wk; // (d, d)
  final Float32List wv; // (d, d)
  final Float32List wo; // (d, d)
  final Float32List wUp; // (ff, d)
  final Float32List wDown; // (d, ff)
  final Float32List stepEmb; // (T, d)
  final Float32List loopInputAlpha; // (T,)
  final Float32List loopResGain; // (T,)
  final Float32List relBias; // (H, 6)
  final Float32List normOutW; // (d,)
  final Float32List wGlobal; // (d, d)
  final Float32List stationBias; // (415,)
  final double sameLineScale;
  final Float32List wPtr; // (d, d)
  final double ptrLogTemp;
  final Float32List gateHW; // (d,)
  final double gateHB;
  final Float32List gateStatsW; // (4,)

  static TripTransformerV3Weights fromBytes(Uint8List bytes) {
    if (bytes.length < 16 ||
        bytes[0] != 0x54 ||
        bytes[1] != 0x54 ||
        bytes[2] != 0x56 ||
        bytes[3] != 0x33) {
      throw const FormatException('Invalid TTV3 weight header magic');
    }
    final bd = ByteData.sublistView(bytes);
    final version = bd.getUint32(4, Endian.little);
    final flags = bd.getUint32(8, Endian.little);
    final headerLen = bd.getUint32(12, Endian.little);
    if (version != 1 || 16 + headerLen > bytes.length) {
      throw FormatException('Unsupported TTV3 version=$version or truncated header');
    }
    final isFp16 = (flags & 1) != 0;
    final headerJson = jsonDecode(utf8.decode(bytes.sublist(16, 16 + headerLen))) as Map<String, dynamic>;
    final blobStart = 16 + headerLen;
    final tensors = <String, Float32List>{};

    for (final item in (headerJson['tensors'] as List).cast<Map<String, dynamic>>()) {
      final name = item['name'] as String;
      final numel = item['numel'] as int;
      final offset = blobStart + (item['offset'] as int);
      final out = Float32List(numel);
      if (isFp16) {
        for (var i = 0; i < numel; i++) {
          out[i] = decodeFloat16(bd.getUint16(offset + i * 2, Endian.little));
        }
      } else {
        for (var i = 0; i < numel; i++) {
          out[i] = bd.getFloat32(offset + i * 4, Endian.little);
        }
      }
      tensors[name] = out;
    }

    Float32List req(String name) => tensors[name] ?? (throw FormatException('Missing TTV3 tensor: $name'));

    return TripTransformerV3Weights._(
      modelName: headerJson['model_name'] as String? ?? 'v3_final',
      version: version,
      dtype: headerJson['dtype'] as String? ?? (isFp16 ? 'fp16' : 'fp32'),
      nStations: headerJson['n_stations'] as int,
      dModel: headerJson['d_model'] as int,
      nHeads: headerJson['n_heads'] as int,
      ffDim: headerJson['ff_dim'] as int,
      nLoops: headerJson['n_loops'] as int,
      loraRank: headerJson['lora_rank'] as int? ?? 4,
      totalParams: headerJson['total_params'] as int,
      weightBytes: bytes.length,
      blobSha256: headerJson['blob_sha256'] as String? ?? '',
      stationTable: req('station_table'),
      qFeatW: req('q_feat_proj.weight'),
      qFeatB: req('q_feat_proj.bias'),
      qOriginW: req('q_origin_proj.weight'),
      qLastW: req('q_last_proj.weight'),
      mFeatW: req('m_feat_proj.weight'),
      mFeatB: req('m_feat_proj.bias'),
      mLabelW: req('m_label_proj.weight'),
      mOtherW: req('m_other_proj.weight'),
      normQW: req('norm_q.weight'),
      normFfW: req('norm_ff.weight'),
      wq: req('wq.weight'),
      wk: req('wk.weight'),
      wv: req('wv.weight'),
      wo: req('wo.weight'),
      wUp: req('w_up.weight'),
      wDown: req('w_down.weight'),
      stepEmb: req('step_emb'),
      loopInputAlpha: req('loop_input_alpha'),
      loopResGain: req('loop_res_gain'),
      relBias: req('rel_bias'),
      normOutW: req('norm_out.weight'),
      wGlobal: req('w_global.weight'),
      stationBias: req('station_bias'),
      sameLineScale: req('same_line_scale')[0],
      wPtr: req('w_ptr.weight'),
      ptrLogTemp: req('ptr_log_temp')[0],
      gateHW: req('gate_h.weight'),
      gateHB: req('gate_h.bias')[0],
      gateStatsW: req('gate_stats.weight'),
    );
  }

  static double _l2(Float32List x) {
    var s = 0.0;
    for (var i = 0; i < x.length; i++) {
      s += x[i] * x[i];
    }
    return math.sqrt(s);
  }

  List<LayerParamSpec> frozenLayerSpecs() => [
        LayerParamSpec(
          name: 'Station Graph Embedding',
          shapeLabel: '${nStations + 1}×$dModel',
          params: stationTable.length,
          trainable: false,
          l2Norm: _l2(stationTable),
        ),
        LayerParamSpec(
          name: 'Query & Memory Encoders',
          shapeLabel: '${dModel}d × (20+18+4×$dModel)',
          params: qFeatW.length + qFeatB.length + qOriginW.length + qLastW.length + mFeatW.length + mFeatB.length + mLabelW.length + mOtherW.length,
          trainable: false,
          l2Norm: math.sqrt(_l2(qFeatW) * _l2(qFeatW) + _l2(mFeatW) * _l2(mFeatW) + _l2(qOriginW) * _l2(qOriginW)),
        ),
        LayerParamSpec(
          name: 'Looped Attention Q/K/V/O (T=$nLoops)',
          shapeLabel: '4×$dModel×$dModel + ${nHeads}×6',
          params: wq.length + wk.length + wv.length + wo.length + relBias.length + stepEmb.length + loopInputAlpha.length + loopResGain.length,
          trainable: false,
          l2Norm: math.sqrt(_l2(wq) * _l2(wq) + _l2(wk) * _l2(wk) + _l2(wv) * _l2(wv) + _l2(wo) * _l2(wo)),
        ),
        LayerParamSpec(
          name: 'SiLU FFN Block',
          shapeLabel: '$dModel→$ffDim→$dModel',
          params: wUp.length + wDown.length + normQW.length + normFfW.length + normOutW.length,
          trainable: false,
          l2Norm: math.sqrt(_l2(wUp) * _l2(wUp) + _l2(wDown) * _l2(wDown)),
        ),
        LayerParamSpec(
          name: 'Dual Pointer-Generator Heads',
          shapeLabel: 'Global $nStations + Ptr $dModel×$dModel + Gate',
          params: wGlobal.length + stationBias.length + wPtr.length + gateHW.length + gateStatsW.length + 3,
          trainable: false,
          l2Norm: math.sqrt(_l2(wGlobal) * _l2(wGlobal) + _l2(wPtr) * _l2(wPtr)),
        ),
      ];
}

class V3InferenceResult {
  const V3InferenceResult({
    required this.probs,
    required this.pGlobal,
    required this.pPtr,
    required this.copyGate,
    required this.attentions,
    required this.memoryStationIds,
    required this.memoryAgesDays,
    required this.latencyMicros,
  });

  final Float32List probs;
  final Float32List pGlobal;
  final Float32List pPtr;
  final double copyGate;
  final List<List<Float32List>> attentions; // [loop][head][memIdx]
  final Int32List memoryStationIds;
  final Float32List memoryAgesDays;
  final int latencyMicros;
}

/// Lightweight on-device personal adapter for a frozen V3 foundation model.
/// All B matrices & bias deltas initialize to exact 0.0 so Step 0 is bit-identical
/// to the pretrained foundation prior.
class V3PersonalAdapter {
  V3PersonalAdapter({
    required this.dModel,
    required this.nHeads,
    required this.nStations,
    this.rank = 4,
    this.learningRate = 0.015,
    this.beta2 = 0.98,
    this.weightDecay = 0.004,
  })  : loraQA = Float32List(rank * dModel),
        loraQB = Float32List(dModel * rank),
        loraOA = Float32List(rank * dModel),
        loraOB = Float32List(dModel * rank),
        loraPtrA = Float32List(rank * dModel),
        loraPtrB = Float32List(dModel * rank),
        dRelBias = Float32List(nHeads * TripTransformerV3Weights.relBiasDim) {
    _initA();
    _initOpt();
  }

  final int dModel;
  final int nHeads;
  final int nStations;
  final int rank;
  final double learningRate;
  final double beta2;
  final double weightDecay;

  final Float32List loraQA; // (r, d)
  final Float32List loraQB; // (d, r)
  final Float32List loraOA; // (r, d)
  final Float32List loraOB; // (d, r)
  final Float32List loraPtrA; // (r, d)
  final Float32List loraPtrB; // (d, r)
  final Float32List dRelBias; // (H, 6)
  double dGateBias = 0.0;

  // Sparse personal station & (origin -> dest) transition bias for 1-20 trip rapid learning
  final Map<int, double> staBias = {};
  final Map<int, double> pairBias = {}; // key = originId * 512 + destId

  // Continual AdamW state for dense personal adapter parameters
  late List<Float32List> _denseParams;
  late List<Float32List> _m;
  late List<Float32List> _v;
  late List<Float32List> _g;
  double _mGate = 0.0, _vGate = 0.0, _gGate = 0.0;

  int steps = 0;
  double emaLoss = 0.0;
  double lastLoss = 0.0;
  double lastGradNorm = 0.0;
  int driftEvents = 0;
  final List<LearningCurvePoint> curve = [];

  int get denseParamCount =>
      loraQA.length + loraQB.length + loraOA.length + loraOB.length + loraPtrA.length + loraPtrB.length + dRelBias.length + 1;

  int get trainableParamCount => denseParamCount + staBias.length + pairBias.length;

  double get personalDeltaNorm {
    var ss = dGateBias * dGateBias;
    for (final arr in [loraQB, loraOB, loraPtrB, dRelBias]) {
      for (var i = 0; i < arr.length; i++) {
        ss += arr[i] * arr[i];
      }
    }
    for (final v in staBias.values) {
      ss += v * v;
    }
    for (final v in pairBias.values) {
      ss += v * v;
    }
    return math.sqrt(ss);
  }

  void _initA() {
    final rng = math.Random(2027);
    final scale = 0.08 / math.sqrt(math.max(1, rank));
    for (final arr in [loraQA, loraOA, loraPtrA]) {
      for (var i = 0; i < arr.length; i++) {
        // Box-Muller approximate Gaussian
        final u1 = math.max(1e-7, rng.nextDouble());
        final u2 = rng.nextDouble();
        arr[i] = math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2) * scale;
      }
    }
  }

  void _initOpt() {
    _denseParams = [loraQA, loraQB, loraOA, loraOB, loraPtrA, loraPtrB, dRelBias];
    _m = [for (final p in _denseParams) Float32List(p.length)];
    _v = [for (final p in _denseParams) Float32List(p.length)];
    _g = [for (final p in _denseParams) Float32List(p.length)];
  }

  void reset() {
    loraQB.fillRange(0, loraQB.length, 0.0);
    loraOB.fillRange(0, loraOB.length, 0.0);
    loraPtrB.fillRange(0, loraPtrB.length, 0.0);
    dRelBias.fillRange(0, dRelBias.length, 0.0);
    dGateBias = 0.0;
    _initA();
    for (var k = 0; k < _denseParams.length; k++) {
      _m[k].fillRange(0, _m[k].length, 0.0);
      _v[k].fillRange(0, _v[k].length, 0.0);
      _g[k].fillRange(0, _g[k].length, 0.0);
    }
    _mGate = _vGate = _gGate = 0.0;
    staBias.clear();
    pairBias.clear();
    steps = 0;
    emaLoss = 0.0;
    lastLoss = 0.0;
    lastGradNorm = 0.0;
    driftEvents = 0;
    curve.clear();
  }

  List<LayerParamSpec> trainableLayerSpecs() {
    double norm(Float32List x) {
      var s = 0.0;
      for (var i = 0; i < x.length; i++) {
        s += x[i] * x[i];
      }
      return math.sqrt(s);
    }

    var sparseSS = 0.0;
    for (final v in staBias.values) {
      sparseSS += v * v;
    }
    for (final v in pairBias.values) {
      sparseSS += v * v;
    }

    return [
      LayerParamSpec(
        name: 'LoRA Adapter (Wq / Wo / Wptr)',
        shapeLabel: '3×2×$rank×$dModel',
        params: loraQA.length + loraQB.length + loraOA.length + loraOB.length + loraPtrA.length + loraPtrB.length,
        trainable: true,
        l2Norm: math.sqrt(norm(loraQB) * norm(loraQB) + norm(loraOB) * norm(loraOB) + norm(loraPtrB) * norm(loraPtrB)),
      ),
      LayerParamSpec(
        name: 'Personal Rel-Bias & Copy-Gate Δ',
        shapeLabel: '${nHeads}×6 + 1',
        params: dRelBias.length + 1,
        trainable: true,
        l2Norm: math.sqrt(norm(dRelBias) * norm(dRelBias) + dGateBias * dGateBias),
      ),
      LayerParamSpec(
        name: 'Sparse Personal Corridor Bias',
        shapeLabel: '${staBias.length} sta + ${pairBias.length} pairs',
        params: staBias.length + pairBias.length,
        trainable: true,
        l2Norm: math.sqrt(sparseSS),
      ),
    ];
  }
}

class TripTransformerV3Engine {
  TripTransformerV3Engine({
    required this.weights,
    required this.stationNames,
    required this.lineMasks,
  }) : nameToId = {for (var i = 0; i < stationNames.length; i++) stationNames[i]: i};

  final TripTransformerV3Weights weights;
  final List<String> stationNames;
  final Int64List lineMasks;
  final Map<String, int> nameToId;

  static void _matVec(Float32List w, Float32List x, Float32List out, int rows, int cols, {bool accumulate = false}) {
    for (var r = 0; r < rows; r++) {
      var s = accumulate ? out[r].toDouble() : 0.0;
      final base = r * cols;
      for (var c = 0; c < cols; c++) {
        s += w[base + c] * x[c];
      }
      out[r] = s;
    }
  }

  static void _matVecSlice(Float32List w, Float32List table, int rowOffset, Float32List out, int rows, int cols) {
    for (var r = 0; r < rows; r++) {
      var s = out[r].toDouble();
      final base = r * cols;
      for (var c = 0; c < cols; c++) {
        s += w[base + c] * table[rowOffset + c];
      }
      out[r] = s;
    }
  }

  static void _applyLora(Float32List a, Float32List b, Float32List x, Float32List out, int d, int r) {
    final hidden = Float32List(r);
    for (var i = 0; i < r; i++) {
      var s = 0.0;
      final base = i * d;
      for (var j = 0; j < d; j++) {
        s += a[base + j] * x[j];
      }
      hidden[i] = s;
    }
    for (var i = 0; i < d; i++) {
      var s = out[i].toDouble();
      final base = i * r;
      for (var j = 0; j < r; j++) {
        s += b[base + j] * hidden[j];
      }
      out[i] = s;
    }
  }

  static double _rmsNorm(Float32List x, Float32List w, Float32List out) {
    var ss = 0.0;
    for (var i = 0; i < x.length; i++) {
      ss += x[i] * x[i];
    }
    final inv = 1.0 / math.sqrt(ss / x.length + 1e-5);
    for (var i = 0; i < x.length; i++) {
      out[i] = x[i] * inv * w[i];
    }
    return inv;
  }

  static void _softmaxInPlace(Float32List x, int len) {
    if (len == 0) return;
    var mx = x[0];
    for (var i = 1; i < len; i++) {
      if (x[i] > mx) mx = x[i];
    }
    var sum = 0.0;
    for (var i = 0; i < len; i++) {
      final v = math.exp((x[i] - mx).clamp(-60.0, 0.0));
      x[i] = v;
      sum += v;
    }
    final inv = sum > 0 ? 1.0 / sum : 0.0;
    for (var i = 0; i < len; i++) {
      x[i] *= inv;
    }
  }

  ({
    Float32List qFeat,
    int qOriginId,
    int qLastToId,
    List<Float32List> memFeats,
    Int32List memLabelIds,
    Int32List memOtherIds,
    List<Float32List> relFeats,
    Float32List memAgesDays,
    int anchorMask,
    int originMaskId,
  }) _extractFeatures(List<Trip> pastNewestFirst, String? originName, int nowMs) {
    final current = shanghaiClock(nowMs);
    final minute = current.hour * 60 + current.minute;
    final originId = originName == null ? null : nameToId[originName];
    final start = originId == null;
    final curWd5 = current.weekday <= 5;
    final curWork = workingDay(current);
    final holidayOverride = curWork != curWd5 ? 1.0 : 0.0;

    final lastTrip = pastNewestFirst.isEmpty ? null : pastNewestFirst.first;
    final prevTrip = pastNewestFirst.length > 1 ? pastNewestFirst[1] : null;
    final lastFromId = lastTrip == null ? null : nameToId[lastTrip.from];
    final lastToId = lastTrip == null ? null : nameToId[lastTrip.to];
    final prevFromId = prevTrip == null ? null : nameToId[prevTrip.from];

    final qOriginIdx = originId ?? TripTransformerV3Weights.noneStation;
    final qLastToIdx = lastToId ?? TripTransformerV3Weights.noneStation;
    final anchorSta = originId ?? lastToId;
    final anchorMask = (anchorSta != null && anchorSta >= 0 && anchorSta < lineMasks.length) ? lineMasks[anchorSta] : 0;
    final isTransferHub = (anchorMask & (anchorMask - 1)) != 0 ? 1.0 : 0.0;

    final lastTime = lastTrip == null ? current : shanghaiClock(lastTrip.time);
    final angleLast = (minute - lastTime.hour * 60 - lastTime.minute) * math.pi / 720.0;
    final dtLastExp = lastTrip == null ? 0.0 : math.exp(-math.max(0.0, (nowMs - lastTrip.time) / 36000000.0));

    final nHist = pastNewestFirst.length;
    final qFeat = Float32List.fromList([
      1.0,
      start ? 1.0 : -1.0,
      math.sin(minute * math.pi / 720.0),
      math.cos(minute * math.pi / 720.0),
      math.sin(minute * math.pi / 360.0),
      math.cos(minute * math.pi / 360.0),
      math.sin(current.weekday * 2.0 * math.pi / 7.0),
      math.cos(current.weekday * 2.0 * math.pi / 7.0),
      curWd5 ? 1.0 : -1.0,
      curWork ? 1.0 : -1.0,
      holidayOverride,
      math.log(1.0 + nHist) / 4.6,
      (lastToId != null && originId == lastToId) ? 1.0 : 0.0,
      (originId != null && lastFromId != null && originId == lastFromId) ? 1.0 : 0.0,
      dtLastExp,
      math.sin(angleLast),
      math.cos(angleLast),
      (lastTrip != null && workingDay(lastTime) == curWork) ? 1.0 : 0.0,
      isTransferHub,
      (prevFromId != null && lastToId != null && prevFromId == lastToId) ? 1.0 : 0.0,
    ]);

    final memFeats = <Float32List>[];
    final relFeats = <Float32List>[];
    final memLabels = <int>[];
    final memOthers = <int>[];
    final memAges = <double>[];

    final lim = math.min(nHist, TripTransformerV3Weights.maxMemWindow);
    for (var i = 0; i < lim; i++) {
      final r = pastNewestFirst[i];
      if (r.time >= nowMs) continue;
      final fId = nameToId[r.from];
      final tId = nameToId[r.to];
      if (fId == null || tId == null) continue;
      final direct = !start && fId == originId;
      final reverse = !start && tId == originId;
      final label = (start || reverse) ? fId : tId;
      final other = (start || reverse) ? tId : fId;
      if (!start && label == originId) continue;

      final dt = shanghaiClock(r.time);
      final angle = (minute - dt.hour * 60 - dt.minute) * math.pi / 720.0;
      final ageDays = math.max(0.0, (nowMs - r.time) / 86400000.0);
      final diffMin = ((current.hour - dt.hour) * 60 + current.minute - dt.minute).abs();
      final circMin = math.min(diffMin, 1440 - diffMin);
      final clockSim = math.exp(-circMin / 80.0);
      final rWd5 = dt.weekday <= 5;
      final rWork = workingDay(dt);

      final prev = i + 1 < nHist ? pastNewestFirst[i + 1] : null;
      final prev2 = i + 2 < nHist ? pastNewestFirst[i + 2] : null;
      final prevExact = (prev != null && lastTrip != null && prev.from == lastTrip.from && prev.to == lastTrip.to) ? 1.0 : 0.0;
      final prev2Exact = (prev2 != null && prevTrip != null && prev2.from == prevTrip.from && prev2.to == prevTrip.to) ? 1.0 : 0.0;
      final sameLine = (lineMasks[label] & anchorMask) != 0 ? 1.0 : 0.0;
      final labelMatchesLast = (lastTrip != null && ((start && label == lastToId) || (!start && label == lastFromId))) ? 1.0 : 0.0;

      memFeats.add(Float32List.fromList([
        1.0,
        start ? 1.0 : -1.0,
        math.sin(angle),
        math.cos(angle),
        current.weekday == dt.weekday ? 1.0 : 0.0,
        (curWd5 == rWd5) ? 1.0 : -1.0,
        (curWork == rWork) ? 1.0 : -1.0,
        math.exp(-ageDays / 3.0),
        math.exp(-ageDays / 21.0),
        clockSim,
        direct ? 1.0 : 0.0,
        reverse ? 1.0 : 0.0,
        sameLine,
        i == 0 ? 1.0 : 0.0,
        1.0 / (1.0 + i),
        labelMatchesLast,
        prevExact,
        prev2Exact,
      ]));
      relFeats.add(Float32List.fromList([
        math.log(1.0 + ageDays),
        circMin / 720.0,
        math.log(1.0 + i),
        (curWork == rWork) ? 1.0 : -1.0,
        prevExact,
        direct ? 1.0 : (reverse ? 0.5 : 0.0),
      ]));
      memLabels.add(label);
      memOthers.add(other);
      memAges.add(ageDays);
    }

    return (
      qFeat: qFeat,
      qOriginId: qOriginIdx,
      qLastToId: qLastToIdx,
      memFeats: memFeats,
      memLabelIds: Int32List.fromList(memLabels),
      memOtherIds: Int32List.fromList(memOthers),
      relFeats: relFeats,
      memAgesDays: Float32List.fromList(memAges),
      anchorMask: anchorMask,
      originMaskId: originId ?? -1,
    );
  }

  /// Exact forward pass (pure inference or inference + on-device continual adapter update).
  V3InferenceResult infer(
    List<Trip> pastNewestFirst,
    String? originName,
    int nowMs, {
    V3PersonalAdapter? adapter,
    String? trainTargetName,
    String? ruleTopName,
    bool captureAttention = true,
  }) {
    final watch = Stopwatch()..start();
    final w = weights;
    final d = w.dModel;
    final H = w.nHeads;
    final D = w.headDim;
    final nSta = w.nStations;
    final invSqrtD = 1.0 / math.sqrt(D);
    final invSqrtW = 1.0 / math.sqrt(d);

    final f = _extractFeatures(pastNewestFirst, originName, nowMs);
    final M = f.memLabelIds.length;
    final hasMem = M > 0;

    // 1. Build query embedding q0
    final q0 = Float32List(d);
    _matVec(w.qFeatW, f.qFeat, q0, d, TripTransformerV3Weights.queryFeatDim);
    for (var i = 0; i < d; i++) {
      q0[i] += w.qFeatB[i];
    }
    _matVecSlice(w.qOriginW, w.stationTable, f.qOriginId * d, q0, d, d);
    _matVecSlice(w.qLastW, w.stationTable, f.qLastToId * d, q0, d, d);

    // 2. Build memory embeddings & amortized K, V ONCE across all T loops
    final memEmb = List<Float32List>.generate(M, (_) => Float32List(d));
    final keys = List<Float32List>.generate(M, (_) => Float32List(d));
    final vals = List<Float32List>.generate(M, (_) => Float32List(d));
    final rbias = List<Float32List>.generate(H, (_) => Float32List(M));

    if (hasMem) {
      for (var i = 0; i < M; i++) {
        final me = memEmb[i];
        _matVec(w.mFeatW, f.memFeats[i], me, d, TripTransformerV3Weights.memFeatDim);
        for (var j = 0; j < d; j++) {
          me[j] += w.mFeatB[j];
        }
        _matVecSlice(w.mLabelW, w.stationTable, f.memLabelIds[i] * d, me, d, d);
        _matVecSlice(w.mOtherW, w.stationTable, f.memOtherIds[i] * d, me, d, d);
        _matVec(w.wk, me, keys[i], d, d);
        _matVec(w.wv, me, vals[i], d, d);

        final rf = f.relFeats[i];
        for (var hi = 0; hi < H; hi++) {
          var s = 0.0;
          final base = hi * TripTransformerV3Weights.relBiasDim;
          for (var r = 0; r < TripTransformerV3Weights.relBiasDim; r++) {
            final rb = w.relBias[base + r] + (adapter != null ? adapter.dRelBias[base + r] : 0.0);
            s += rb * rf[r];
          }
          rbias[hi][i] = s;
        }
      }
    }

    // 3. Weight-tied Looped Cross-Attention Transformer (T loops)
    var hState = Float32List.fromList(q0);
    final attentions = <List<Float32List>>[];
    // Caches needed only if training personal LoRA adapter
    final trainTargetId = (adapter != null && trainTargetName != null) ? nameToId[trainTargetName] : null;
    final doTrain = adapter != null && trainTargetId != null;

    final loopU = <Float32List>[];
    final loopMix = <Float32List>[];
    final loopQVec = <Float32List>[];
    final loopAttns = <List<Float32List>>[];
    final loopR = <Float32List>[];
    final loopFfIn = <Float32List>[];
    final loopFfScale = <double>[];
    final loopUp = <Float32List>[];
    final loopMid = <Float32List>[];

    for (var t = 0; t < w.nLoops; t++) {
      final z = Float32List(d);
      final sOff = t * d;
      final alphaIn = t > 0 ? w.loopInputAlpha[t] : 0.0;
      for (var j = 0; j < d; j++) {
        z[j] = hState[j] + w.stepEmb[sOff + j] + alphaIn * q0[j];
      }
      final u = Float32List(d);
      _rmsNorm(z, w.normQW, u);

      final oProj = Float32List(d);
      final mix = Float32List(d);
      final qVec = Float32List(d);
      final stepAttns = <Float32List>[];

      if (hasMem) {
        _matVec(w.wq, u, qVec, d, d);
        if (adapter != null && adapter.rank > 0) {
          _applyLora(adapter.loraQA, adapter.loraQB, u, qVec, d, adapter.rank);
        }
        for (var hi = 0; hi < H; hi++) {
          final st = hi * D;
          final logits = Float32List(M);
          for (var i = 0; i < M; i++) {
            var dot = 0.0;
            final ki = keys[i];
            for (var j = st; j < st + D; j++) {
              dot += qVec[j] * ki[j];
            }
            logits[i] = dot * invSqrtD + rbias[hi][i];
          }
          _softmaxInPlace(logits, M);
          if (captureAttention || doTrain) stepAttns.add(logits);
          for (var i = 0; i < M; i++) {
            final a = logits[i];
            final vi = vals[i];
            for (var j = st; j < st + D; j++) {
              mix[j] += a * vi[j];
            }
          }
        }
        _matVec(w.wo, mix, oProj, d, d);
        if (adapter != null && adapter.rank > 0) {
          _applyLora(adapter.loraOA, adapter.loraOB, mix, oProj, d, adapter.rank);
        }
        if (captureAttention) attentions.add(stepAttns);
      }

      final gain = w.loopResGain[t];
      final rVec = Float32List(d);
      for (var j = 0; j < d; j++) {
        rVec[j] = hState[j] + gain * oProj[j];
      }

      final ffIn = Float32List(d);
      final ffScale = _rmsNorm(rVec, w.normFfW, ffIn);
      final up = Float32List(w.ffDim);
      _matVec(w.wUp, ffIn, up, w.ffDim, d);
      final mid = Float32List(w.ffDim);
      for (var j = 0; j < w.ffDim; j++) {
        final v = up[j];
        final sig = 1.0 / (1.0 + math.exp((-v).clamp(-20.0, 20.0)));
        mid[j] = v * sig;
      }
      final down = Float32List(d);
      _matVec(w.wDown, mid, down, d, w.ffDim);
      final nextH = Float32List(d);
      for (var j = 0; j < d; j++) {
        nextH[j] = rVec[j] + gain * down[j];
      }

      if (doTrain) {
        loopU.add(u);
        loopMix.add(mix);
        loopQVec.add(qVec);
        loopAttns.add(stepAttns);
        loopR.add(rVec);
        loopFfIn.add(ffIn);
        loopFfScale.add(ffScale);
        loopUp.add(up);
        loopMid.add(mid);
      }
      hState = nextH;
    }

    // 4. Dual Pointer-Generator Heads
    final hNorm = Float32List(d);
    final hNormScale = _rmsNorm(hState, w.normOutW, hNorm);

    // 4a. Global 415-Station Head
    final gVec = Float32List(d);
    _matVec(w.wGlobal, hNorm, gVec, d, d);
    final pGlobal = Float32List(nSta);
    final orgMask = f.originMaskId;
    final hasPersonalBias = adapter != null && (adapter.staBias.isNotEmpty || adapter.pairBias.isNotEmpty);
    for (var s = 0; s < nSta; s++) {
      if (s == orgMask) {
        pGlobal[s] = -1e9;
        continue;
      }
      var dot = 0.0;
      final sOff = s * d;
      for (var j = 0; j < d; j++) {
        dot += gVec[j] * w.stationTable[sOff + j];
      }
      var logit = dot * invSqrtW + w.stationBias[s];
      if (f.anchorMask != 0 && (lineMasks[s] & f.anchorMask) != 0) {
        logit += w.sameLineScale;
      }
      if (hasPersonalBias) {
        logit += adapter.staBias[s] ?? 0.0;
        if (orgMask >= 0) {
          logit += adapter.pairBias[orgMask * 512 + s] ?? 0.0;
        }
      }
      pGlobal[s] = logit;
    }
    _softmaxInPlace(pGlobal, nSta);

    // 4b. Personal Memory Pointer Head + Context-Aware Copy Gate
    final pPtr = Float32List(nSta);
    final pOcc = Float32List(M);
    var copyGate = 0.0;
    final probs = Float32List(nSta);
    final ptrTemp = math.exp(w.ptrLogTemp.clamp(-1.0, 1.6));

    if (!hasMem) {
      probs.setAll(0, pGlobal);
    } else {
      final ptrVec = Float32List(d);
      _matVec(w.wPtr, hNorm, ptrVec, d, d);
      if (adapter != null && adapter.rank > 0) {
        _applyLora(adapter.loraPtrA, adapter.loraPtrB, hNorm, ptrVec, d, adapter.rank);
      }
      final ptrScale = invSqrtW * ptrTemp;
      for (var i = 0; i < M; i++) {
        var dot = 0.0;
        final me = memEmb[i];
        for (var j = 0; j < d; j++) {
          dot += ptrVec[j] * me[j];
        }
        pOcc[i] = dot * ptrScale;
      }
      _softmaxInPlace(pOcc, M);
      for (var i = 0; i < M; i++) {
        pPtr[f.memLabelIds[i]] += pOcc[i];
      }

      var maxPtr = 0.0;
      var ent = 0.0;
      for (var s = 0; s < nSta; s++) {
        final pv = pPtr[s];
        if (pv > maxPtr) maxPtr = pv;
        if (pv > 1e-7) ent -= pv * math.log(pv);
      }
      final negEntNorm = 1.0 - (ent / math.log(32.0)).clamp(0.0, 1.0);
      var directSum = 0.0;
      for (var i = 0; i < M; i++) {
        directSum += f.memFeats[i][10];
      }
      final directRatio = directSum / M;
      final stats0 = math.log(1.0 + M) / 4.0;

      var gateLogit = w.gateHB + (adapter?.dGateBias ?? 0.0);
      for (var j = 0; j < d; j++) {
        gateLogit += w.gateHW[j] * hNorm[j];
      }
      gateLogit += w.gateStatsW[0] * stats0 + w.gateStatsW[1] * maxPtr + w.gateStatsW[2] * negEntNorm + w.gateStatsW[3] * directRatio;
      copyGate = 1.0 / (1.0 + math.exp((-gateLogit).clamp(-20.0, 20.0)));

      for (var s = 0; s < nSta; s++) {
        probs[s] = (1.0 - copyGate) * pGlobal[s] + copyGate * pPtr[s];
      }
    }

    watch.stop();
    final elapsedUs = watch.elapsedMicroseconds;

    // 5. On-Device Personal Adaptation Step (Frozen Foundation + LoRA + RelBias + Gate + Sparse Bias)
    if (doTrain) {
      _updatePersonalAdapter(
        adapter: adapter,
        targetId: trainTargetId,
        originId: f.originMaskId,
        probs: probs,
        pGlobal: pGlobal,
        pPtr: pPtr,
        pOcc: pOcc,
        copyGate: copyGate,
        hasMem: hasMem,
        memEmb: memEmb,
        memLabelIds: f.memLabelIds,
        relFeats: f.relFeats,
        keys: keys,
        vals: vals,
        hNorm: hNorm,
        hState: hState,
        hNormScale: hNormScale,
        loopU: loopU,
        loopMix: loopMix,
        loopQVec: loopQVec,
        loopAttns: loopAttns,
        loopR: loopR,
        loopFfIn: loopFfIn,
        loopFfScale: loopFfScale,
        loopUp: loopUp,
        loopMid: loopMid,
        ptrTemp: ptrTemp,
        ruleTopName: ruleTopName,
        latencyMicros: elapsedUs,
      );
    }

    return V3InferenceResult(
      probs: probs,
      pGlobal: pGlobal,
      pPtr: pPtr,
      copyGate: copyGate,
      attentions: attentions,
      memoryStationIds: f.memLabelIds,
      memoryAgesDays: f.memAgesDays,
      latencyMicros: elapsedUs,
    );
  }

  void _updatePersonalAdapter({
    required V3PersonalAdapter adapter,
    required int targetId,
    required int originId,
    required Float32List probs,
    required Float32List pGlobal,
    required Float32List pPtr,
    required Float32List pOcc,
    required double copyGate,
    required bool hasMem,
    required List<Float32List> memEmb,
    required Int32List memLabelIds,
    required List<Float32List> relFeats,
    required List<Float32List> keys,
    required List<Float32List> vals,
    required Float32List hNorm,
    required Float32List hState,
    required double hNormScale,
    required List<Float32List> loopU,
    required List<Float32List> loopMix,
    required List<Float32List> loopQVec,
    required List<List<Float32List>> loopAttns,
    required List<Float32List> loopR,
    required List<Float32List> loopFfIn,
    required List<double> loopFfScale,
    required List<Float32List> loopUp,
    required List<Float32List> loopMid,
    required double ptrTemp,
    required String? ruleTopName,
    required int latencyMicros,
  }) {
    final w = weights;
    final d = w.dModel;
    final H = w.nHeads;
    final D = w.headDim;
    final r = adapter.rank;
    final M = memLabelIds.length;
    final invSqrtW = 1.0 / math.sqrt(d);
    final invSqrtD = 1.0 / math.sqrt(D);

    final py = math.max(1e-7, probs[targetId].toDouble());
    final loss = -math.log(py);

    // Top-1 check BEFORE parameter update (strictly prequential!)
    var bestIdx = 0;
    var bestP = probs[0];
    for (var s = 1; s < probs.length; s++) {
      if (probs[s] > bestP) {
        bestP = probs[s];
        bestIdx = s;
      }
    }
    final v3Hit = bestIdx == targetId;
    final ruleHit = ruleTopName != null && ruleTopName == stationNames[targetId];

    // Concept-drift detection on prequential loss spike
    final isDrift = adapter.steps >= 10 && adapter.emaLoss > 0.05 && loss > math.max(2.2, 2.1 * adapter.emaLoss);
    if (isDrift) adapter.driftEvents++;
    adapter.emaLoss = adapter.steps == 0 ? loss : (0.88 * adapter.emaLoss + 0.12 * loss);
    adapter.lastLoss = loss;

    // Backprop through Copy-Gate + Pointer Head + Final Loop LoRA (fast, exact!)
    final gPtrA = adapter._g[4];
    final gPtrB = adapter._g[5];
    final gOA = adapter._g[2];
    final gOB = adapter._g[3];
    final gQA = adapter._g[0];
    final gQB = adapter._g[1];
    final gRel = adapter._g[6];

    if (hasMem) {
      // dL / d(gateLogit) = -(pPtr[y] - pGlobal[y]) / py * g * (1 - g)
      adapter._gGate += -((pPtr[targetId] - pGlobal[targetId]) / py) * copyGate * (1.0 - copyGate);

      // dL / d(ptrLogits_i) through pointer softmax
      final dPtrSum = -copyGate / py;
      final dPtrVec = Float32List(d);
      final ptrScale = invSqrtW * ptrTemp;
      final pTargetMass = pPtr[targetId];
      for (var i = 0; i < M; i++) {
        final isT = memLabelIds[i] == targetId;
        final dLogit = dPtrSum * ((isT ? pOcc[i] : 0.0) - pTargetMass * pOcc[i]);
        final sc = dLogit * ptrScale;
        final me = memEmb[i];
        for (var j = 0; j < d; j++) {
          dPtrVec[j] += sc * me[j];
        }
      }

      // Accumulate LoRA ptr gradients: y = (Wptr + B A) hNorm
      final hA = Float32List(r);
      for (var k = 0; k < r; k++) {
        var s = 0.0;
        final base = k * d;
        for (var j = 0; j < d; j++) {
          s += adapter.loraPtrA[base + j] * hNorm[j];
        }
        hA[k] = s;
      }
      final dHA = Float32List(r);
      for (var i = 0; i < d; i++) {
        final dy = dPtrVec[i];
        final base = i * r;
        for (var k = 0; k < r; k++) {
          gPtrB[base + k] += dy * hA[k];
          dHA[k] += adapter.loraPtrB[base + k] * dy;
        }
      }
      for (var k = 0; k < r; k++) {
        final base = k * d;
        final dk = dHA[k];
        for (var j = 0; j < d; j++) {
          gPtrA[base + j] += dk * hNorm[j];
        }
      }

      // Propagate gradient into hNorm -> hState -> final loop LoRA (Wo, Wq, dRelBias)
      final dHNorm = Float32List(d);
      for (var i = 0; i < d; i++) {
        final dy = dPtrVec[i];
        final base = i * d;
        for (var j = 0; j < d; j++) {
          dHNorm[j] += w.wPtr[base + j] * dy;
        }
      }
      // Also include global head gradient into hNorm (helps steer LoRA Q/O even for global predictions!)
      final gWeight = -(1.0 - copyGate) / py;
      final dGVec = Float32List(d);
      final targetOff = targetId * d;
      for (var j = 0; j < d; j++) {
        dGVec[j] += gWeight * invSqrtW * w.stationTable[targetOff + j] * pGlobal[targetId];
      }
      // Expected station embedding under top-8 global probs (fast accurate approximation for global backprop)
      for (var s = 0; s < probs.length; s++) {
        final pg = pGlobal[s];
        if (pg < 0.015) continue;
        final sOff = s * d;
        final coeff = -gWeight * invSqrtW * pGlobal[targetId] * pg;
        for (var j = 0; j < d; j++) {
          dGVec[j] += coeff * w.stationTable[sOff + j];
        }
      }
      for (var i = 0; i < d; i++) {
        final dy = dGVec[i];
        final base = i * d;
        for (var j = 0; j < d; j++) {
          dHNorm[j] += w.wGlobal[base + j] * dy;
        }
      }

      // Backprop through normOut
      var radial = 0.0;
      for (var j = 0; j < d; j++) {
        final scaled = dHNorm[j] * w.normOutW[j];
        radial += scaled * (hState[j] * hNormScale) / d;
      }
      final dH = Float32List(d);
      for (var j = 0; j < d; j++) {
        dH[j] = hNormScale * (dHNorm[j] * w.normOutW[j] - (hState[j] * hNormScale) * radial);
      }

      // Backprop through the final loop's FFN residual -> Attention LoRA Wo, Wq, dRelBias
      final lastT = w.nLoops - 1;
      final gain = w.loopResGain[lastT];
      // Through FFN: hState = r + gain * Wdown(silu(Wup(normFf(r))))
      final dMid = Float32List(w.ffDim);
      for (var i = 0; i < d; i++) {
        final dy = dH[i] * gain;
        final base = i * w.ffDim;
        for (var j = 0; j < w.ffDim; j++) {
          dMid[j] += w.wDown[base + j] * dy;
        }
      }
      final dUp = Float32List(w.ffDim);
      final up = loopUp[lastT];
      for (var j = 0; j < w.ffDim; j++) {
        final v = up[j];
        final sig = 1.0 / (1.0 + math.exp((-v).clamp(-20.0, 20.0)));
        dUp[j] = dMid[j] * (sig * (1.0 + v * (1.0 - sig)));
      }
      final dFfIn = Float32List(d);
      for (var i = 0; i < w.ffDim; i++) {
        final dy = dUp[i];
        final base = i * d;
        for (var j = 0; j < d; j++) {
          dFfIn[j] += w.wUp[base + j] * dy;
        }
      }
      final rVec = loopR[lastT];
      final ffScale = loopFfScale[lastT];
      var rRad = 0.0;
      for (var j = 0; j < d; j++) {
        rRad += dFfIn[j] * w.normFfW[j] * (rVec[j] * ffScale) / d;
      }
      final dOProj = Float32List(d);
      for (var j = 0; j < d; j++) {
        final dR = dH[j] + ffScale * (dFfIn[j] * w.normFfW[j] - (rVec[j] * ffScale) * rRad);
        dOProj[j] = dR * gain;
      }

      // Accumulate LoRA Wo gradients
      final mix = loopMix[lastT];
      final oA = Float32List(r);
      for (var k = 0; k < r; k++) {
        var s = 0.0;
        final base = k * d;
        for (var j = 0; j < d; j++) {
          s += adapter.loraOA[base + j] * mix[j];
        }
        oA[k] = s;
      }
      final dOA = Float32List(r);
      for (var i = 0; i < d; i++) {
        final dy = dOProj[i];
        final base = i * r;
        for (var k = 0; k < r; k++) {
          gOB[base + k] += dy * oA[k];
          dOA[k] += adapter.loraOB[base + k] * dy;
        }
      }
      for (var k = 0; k < r; k++) {
        final base = k * d;
        final dk = dOA[k];
        for (var j = 0; j < d; j++) {
          gOA[base + j] += dk * mix[j];
        }
      }

      // Backprop into MHA -> dRelBias & LoRA Wq
      final dMix = Float32List(d);
      for (var i = 0; i < d; i++) {
        final dy = dOProj[i];
        final base = i * d;
        for (var j = 0; j < d; j++) {
          dMix[j] += w.wo[base + j] * dy;
        }
      }
      final dQVec = Float32List(d);
      final attns = loopAttns[lastT];
      for (var hi = 0; hi < H; hi++) {
        final st = hi * D;
        final a = attns[hi];
        final rBase = hi * TripTransformerV3Weights.relBiasDim;
        for (var i = 0; i < M; i++) {
          var delta = 0.0;
          final vi = vals[i];
          for (var j = st; j < st + D; j++) {
            delta += dMix[j] * (vi[j] - mix[j]);
          }
          final gA = delta * a[i];
          final rf = relFeats[i];
          for (var k = 0; k < TripTransformerV3Weights.relBiasDim; k++) {
            gRel[rBase + k] += gA * rf[k];
          }
          final gSc = gA * invSqrtD;
          final ki = keys[i];
          for (var j = st; j < st + D; j++) {
            dQVec[j] += gSc * ki[j];
          }
        }
      }

      // Accumulate LoRA Wq gradients
      final u = loopU[lastT];
      final qA = Float32List(r);
      for (var k = 0; k < r; k++) {
        var s = 0.0;
        final base = k * d;
        for (var j = 0; j < d; j++) {
          s += adapter.loraQA[base + j] * u[j];
        }
        qA[k] = s;
      }
      final dQA = Float32List(r);
      for (var i = 0; i < d; i++) {
        final dy = dQVec[i];
        final base = i * r;
        for (var k = 0; k < r; k++) {
          gQB[base + k] += dy * qA[k];
          dQA[k] += adapter.loraQB[base + k] * dy;
        }
      }
      for (var k = 0; k < r; k++) {
        final base = k * d;
        final dk = dQA[k];
        for (var j = 0; j < d; j++) {
          gQA[base + j] += dk * u[j];
        }
      }
    }

    // Prior-Anchored Continual AdamW Step
    adapter.steps++;
    var gradNormSq = adapter._gGate * adapter._gGate;
    final b1 = 0.9;
    final b2 = adapter.beta2;
    final rate = adapter.learningRate * math.sqrt(1.0 - math.pow(b2, adapter.steps)) / (1.0 - math.pow(b1, adapter.steps));

    for (var pIdx = 0; pIdx < adapter._denseParams.length; pIdx++) {
      final param = adapter._denseParams[pIdx];
      final m = adapter._m[pIdx];
      final v = adapter._v[pIdx];
      final g = adapter._g[pIdx];
      for (var i = 0; i < param.length; i++) {
        final rawG = g[i];
        gradNormSq += rawG * rawG;
        final gc = rawG.clamp(-1.0, 1.0);
        if (isDrift) v[i] *= 0.5;
        m[i] = b1 * m[i] + (1.0 - b1) * gc;
        v[i] = b2 * v[i] + (1.0 - b2) * gc * gc;
        param[i] *= (1.0 - adapter.learningRate * adapter.weightDecay);
        param[i] -= rate * m[i] / (math.sqrt(v[i]) + 1e-8);
        g[i] = 0.0;
      }
    }
    final gcGate = adapter._gGate.clamp(-1.0, 1.0);
    if (isDrift) adapter._vGate *= 0.5;
    adapter._mGate = b1 * adapter._mGate + (1.0 - b1) * gcGate;
    adapter._vGate = b2 * adapter._vGate + (1.0 - b2) * gcGate * gcGate;
    adapter.dGateBias *= (1.0 - adapter.learningRate * adapter.weightDecay);
    adapter.dGateBias -= rate * adapter._mGate / (math.sqrt(adapter._vGate) + 1e-8);
    adapter._gGate = 0.0;

    adapter.lastGradNorm = math.sqrt(gradNormSq);

    // Sparse personal station & transition bias update (1-20 trip rapid few-shot boost!)
    final decay = isDrift ? 0.92 : 0.985;
    adapter.staBias.updateAll((_, v) => v * decay);
    adapter.pairBias.updateAll((_, v) => v * decay);
    const lrSparse = 0.35;
    final pt = probs[targetId].toDouble();
    adapter.staBias[targetId] = ((adapter.staBias[targetId] ?? 0.0) + lrSparse * 0.5 * (1.0 - pt)).clamp(-2.5, 3.2);
    if (originId >= 0) {
      final key = originId * 512 + targetId;
      adapter.pairBias[key] = ((adapter.pairBias[key] ?? 0.0) + lrSparse * (1.0 - pt)).clamp(-2.5, 3.8);
      if (bestIdx != targetId && probs[bestIdx] > 0.25) {
        final fpKey = originId * 512 + bestIdx;
        if (adapter.pairBias.containsKey(fpKey)) {
          adapter.pairBias[fpKey] = (adapter.pairBias[fpKey]! - lrSparse * 0.6 * probs[bestIdx]).clamp(-2.5, 3.8);
        }
      }
    }

    adapter.curve.add(
      LearningCurvePoint(
        step: adapter.steps,
        loss: loss,
        gradNorm: adapter.lastGradNorm,
        v3Hit: v3Hit,
        ruleHit: ruleHit,
        copyGate: copyGate,
        isDrift: isDrift,
        latencyMicros: latencyMicros,
      ),
    );
    if (adapter.curve.length > 120) adapter.curve.removeAt(0);
  }
}
