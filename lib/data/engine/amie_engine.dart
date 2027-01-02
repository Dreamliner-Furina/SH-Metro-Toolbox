// AMIE Neural Deep Path — 元训练无梯度 Attentive Neural Process + Repeat–Explore 双头引擎。
//
// 严格对齐 `ml/amie_models.py` & `ml/export_amie.py`，通过 `test/fixtures/amie_parity.json`
// 进行 PyTorch -> Dart AOT 浮点数值一致性验证（误差 < 2e-4）。
//
// 关键工程特性：
//   - 冻结离线预训练基座（~66K 部署参数，~130 KiB FP16，离线 JEPA 预测头已移除，0 部署开销）
//   - 端侧无梯度个人潜状态 z_user（指数衰减 DeepSets/ANP 聚合，0 反向传播）
//   - 单查询权重共享 Cross-Attention（缓存 K/V，避免重复计算历史序列）
//   - 正交 Repeat–Explore 双预测头（分离个人历史重访与 415 站全路网未见站探索）

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'amie_residual.dart';
import 'apex.dart';
import 'transit.dart';
import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;
import 'neural_telemetry.dart';
import 'trip_transformer_v3.dart' show decodeFloat16;

class AmieFoundationWeights {
  AmieFoundationWeights._({
    required this.modelName,
    required this.residual,
    required this.transit,
    required this.apex,
    required this.version,
    required this.dtype,
    required this.nStations,
    required this.dModel,
    required this.nHeads,
    required this.ffDim,
    required this.nLoops,
    required this.useUserLatent,
    required this.useRepeatExplore,
    required this.jepaPretrained,
    required this.totalParams,
    required this.weightBytes,
    required this.blobSha256,
    required this.stationTable,
    required this.stationPrior,
    required this.qFeatW,
    required this.qFeatB,
    required this.qOriginW,
    required this.qLastW,
    required this.mFeatW,
    required this.mFeatB,
    required this.mLabelW,
    required this.mOtherW,
    required this.userProjW,
    required this.userProjB,
    required this.userNormW,
    required this.userToQW,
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
    required this.wExplore,
    required this.wExploreUser,
    required this.stationBias,
    required this.sameLineScale,
    required this.wRepeat,
    required this.repeatLogTemp,
    required this.gateHW,
    required this.gateHB,
    required this.gateUserW,
    required this.gateStatsW,
  }) : headDim = dModel ~/ nHeads;

  static const int noneStation = 415;
  static const int queryFeatDim = 20;
  static const int memFeatDim = 18;
  static const int relBiasDim = 6;
  static const int maxMemWindow = 32;

  final String modelName;
  final Transit? transit;
  final ApexEngine? apex;
  final AmieResidual? residual;
  final int version;
  final String dtype;
  final int nStations;
  final int dModel;
  final int nHeads;
  final int headDim;
  final int ffDim;
  final int nLoops;
  final bool useUserLatent;
  final bool useRepeatExplore;
  final bool jepaPretrained;
  final int totalParams;
  final int weightBytes;
  final String blobSha256;

  final Float32List stationTable; // (416, d)
  final Float32List stationPrior; // (415,)
  final Float32List qFeatW, qFeatB, qOriginW, qLastW;
  final Float32List mFeatW, mFeatB, mLabelW, mOtherW;
  final Float32List userProjW, userProjB, userNormW, userToQW;
  final Float32List normQW, normFfW, wq, wk, wv, wo, wUp, wDown;
  final Float32List stepEmb, loopInputAlpha, loopResGain, relBias;
  final Float32List normOutW, wExplore, wExploreUser, stationBias;
  final double sameLineScale;
  final Float32List wRepeat;
  final double repeatLogTemp;
  final Float32List gateHW, gateUserW, gateStatsW;
  final double gateHB;

  static AmieFoundationWeights fromBytes(Uint8List bytes) {
    if (bytes.length < 16 || bytes[0] != 0x41 || bytes[1] != 0x4D || bytes[2] != 0x49 || bytes[3] != 0x45) {
      throw const FormatException('Invalid AMIE weight header magic');
    }
    final bd = ByteData.sublistView(bytes);
    final version = bd.getUint32(4, Endian.little);
    final flags = bd.getUint32(8, Endian.little);
    final headerLen = bd.getUint32(12, Endian.little);
    if (version != 1 || 16 + headerLen > bytes.length) {
      throw FormatException('Unsupported AMIE version=$version or truncated header');
    }
    final isFp16 = (flags & 1) != 0;
    final header = jsonDecode(utf8.decode(bytes.sublist(16, 16 + headerLen))) as Map<String, dynamic>;
    final blobStart = 16 + headerLen;
    final expectedSha = (header['blob_sha256'] as String? ?? '').toLowerCase();
    if (expectedSha.length != 64 || bytes.length >= 20000000 || header['blob_bytes'] != bytes.length - blobStart) {
      throw const FormatException('Invalid AMIE manifest');
    }
    {
      final actualSha = _sha256Hex(bytes, blobStart);
      if (actualSha != expectedSha) {
        throw FormatException('AMIE blob SHA-256 mismatch: expected=$expectedSha actual=$actualSha');
      }
    }

    final nStations = header['n_stations'] as int;
    final dModel = header['d_model'] as int;
    final nHeads = header['n_heads'] as int;
    final ffDim = header['ff_dim'] as int;
    final nLoops = header['n_loops'] as int;
    if (nStations != noneStation || dModel <= 0 || nHeads <= 0 || dModel % nHeads != 0 || ffDim <= 0 || nLoops <= 0) {
      throw FormatException('Invalid AMIE architecture dims: S=$nStations d=$dModel H=$nHeads ff=$ffDim L=$nLoops');
    }

    final tensors = <String, Float32List>{};
    final elemBytes = isFp16 ? 2 : 4;
    for (final item in (header['tensors'] as List).cast<Map<String, dynamic>>()) {
      final name = item['name'] as String;
      final numel = item['numel'] as int;
      final offset = blobStart + (item['offset'] as int);
      if (numel < 0 || offset < blobStart || offset + numel * elemBytes > bytes.length) {
        throw FormatException('AMIE tensor $name out of bounds (offset=$offset numel=$numel)');
      }
      final out = Float32List(numel);
      if (isFp16) {
        for (var i = 0; i < numel; i++) {
          final v = decodeFloat16(bd.getUint16(offset + i * 2, Endian.little));
          if (!v.isFinite) throw FormatException('Non-finite FP16 weight in $name[$i]');
          out[i] = v;
        }
      } else {
        for (var i = 0; i < numel; i++) {
          final v = bd.getFloat32(offset + i * 4, Endian.little);
          if (!v.isFinite) throw FormatException('Non-finite FP32 weight in $name[$i]');
          out[i] = v;
        }
      }
      tensors[name] = out;
    }

    Float32List req(String name, [int? expectedLen]) {
      final t = tensors[name] ?? (throw FormatException('Missing AMIE tensor: $name'));
      if (expectedLen != null && t.length != expectedLen) {
        throw FormatException('AMIE tensor $name length=${t.length}, expected=$expectedLen');
      }
      return t;
    }

    final u8Tables = <String, Uint8List>{};
    for (final item in ((header['tables'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      final name = item['name'] as String;
      final numel = item['numel'] as int;
      final offset = blobStart + (item['offset'] as int);
      if (numel < 0 || offset < blobStart || offset + numel > bytes.length) {
        throw FormatException('AMIE u8 table $name out of bounds (offset=$offset numel=$numel)');
      }
      u8Tables[name] = Uint8List.fromList(Uint8List.sublistView(bytes, offset, offset + numel));
    }

    Uint8List reqU8(String name, int expectedLen) {
      final t = u8Tables[name] ?? (throw FormatException('Missing AMIE table: $name'));
      if (t.length != expectedLen) {
        throw FormatException('AMIE table $name length=${t.length}, expected=$expectedLen');
      }
      return t;
    }

    ApexEngine? apexEngine;
    final apexCfg = header['apex_config'] as Map<String, dynamic>?;
    if (apexCfg != null) {
      final axVer = (apexCfg['version'] as int?) ?? 3;
      final isV4 = axVer >= 4;
      final dm = apexCfg['d_mem'] as int;
      final nH = apexCfg['n_heads'] as int;
      final nL = apexCfg['n_set_layers'] as int;
      final dg1 = apexCfg['d_geo1'] as int;
      final dg2 = apexCfg['d_geo2'] as int;
      final dg = apexCfg['d_gate'] as int;
      final gFull = isV4 ? ApexEngine.geoFullDimV4 : ApexEngine.geoFullDim;
      final gRad = isV4 ? ApexEngine.geoRadDimV4 : ApexEngine.geoRadDim;
      final gTopo = isV4 ? ApexEngine.geoTopoDimV4 : ApexEngine.geoTopoDim;
      apexEngine = ApexEngine(
        nodes: req('apex.nodes', nStations * 16),
        refs: req('apex.refs', 5),
        kmU8: reqU8('apex.km_u8', nStations * nStations),
        hxU8: reqU8('apex.hop_xfer_u8', nStations * nStations),
        rkU8: reqU8('apex.rank_u8', nStations * nStations),
        rdU8: reqU8('apex.rad_u8', nStations * nStations),
        gW1: req('apex.g_w1', ApexEngine.qGeoDim * dg1),
        gB1: req('apex.g_b1', dg1),
        gW2: req('apex.g_w2', dg1 * dg2),
        gB2: req('apex.g_b2', dg2),
        gRoleW: req('apex.g_role_w', dg2 * gFull),
        gRoleB: req('apex.g_role_b', gFull),
        gRadW: req('apex.g_rad_w', dg2 * gRad),
        gRadB: req('apex.g_rad_b', gRad),
        gTopoW: req('apex.g_topo_w', dg2 * gTopo),
        gTopoB: req('apex.g_topo_b', gTopo),
        gSpW: req('apex.g_sp_w', dg2 * 4),
        gSpB: req('apex.g_sp_b', 4),
        gTauW: isV4 ? req('apex.g_tau_w', dg2 * 3) : null,
        gTauB: isV4 ? req('apex.g_tau_b', 3) : null,
        mWx1: req('apex.m_wx1', ApexEngine.candTotalDim * dm),
        mWq1: req('apex.m_wq1', ApexEngine.qBehavDim * dm),
        mB1: req('apex.m_b1', dm),
        mOutRn: req('apex.m_out_rn', dm),
        mScore: req('apex.m_score', dm),
        mTauW: isV4 ? req('apex.m_tau_w', dm + ApexEngine.qBehavDim) : null,
        mTauB: isV4 ? req('apex.m_tau_b', 1) : null,
        gtW1: req('apex.gt_w1', (dm + ApexEngine.qBehavDim + 9) * dg),
        gtB1: req('apex.gt_b1', dg),
        gtW2: req('apex.gt_w2', dg * 3),
        gtB2: req('apex.gt_b2', 3),
        setLayerMaps: [
          for (var l = 0; l < nL; l++)
            {
              'rn': req('apex.s${l}_rn', dm),
              'watt': req('apex.s${l}_watt', dm * nH),
              'wset': req('apex.s${l}_wset', (3 * dm + ApexEngine.qBehavDim) * dm),
              'bset': req('apex.s${l}_bset', dm),
              'w2a': req('apex.s${l}_w2a', dm * dm),
              'w2d': req('apex.s${l}_w2d', dm * dm),
              'w2z': req('apex.s${l}_w2z', dm * dm),
              'b2': req('apex.s${l}_b2', dm),
              'w2o': req('apex.s${l}_w2o', dm * dm),
            },
        ],
      );
    }

    final width = header['context_width'] as int? ?? 0;
    if (width < 0 ||
        width > 128 ||
        (width == 0) != !tensors.containsKey('context.weight') ||
        header['total_params'] != tensors.values.fold<int>(0, (total, v) => total + v.length)) {
      throw const FormatException('Invalid AMIE tensor manifest');
    }
    final pooled = tensors.containsKey('transit.encoder');
    if (pooled != tensors.containsKey('transit.stack') || (pooled && !tensors.containsKey('transit.memory'))) {
      throw const FormatException('Incomplete Transit checkpoint');
    }
    return AmieFoundationWeights._(
      apex: apexEngine,
      transit: tensors.containsKey('transit.memory')
          ? Transit(
              req('transit.nodes', 415 * 6),
              req('transit.landmarks', 415 * 8),
              req('transit.query', (pooled ? 29 : 17) * 16),
              req('transit.key', 16 * 8),
              req('transit.memory', (pooled ? 57 : 45) * 48),
              req('transit.score', 48),
              pooled ? req('transit.encoder', 45 * 12) : null,
              pooled ? req('transit.stack', 16 * 4) : null,
            )
          : null,
      residual: width == 0
          ? null
          : AmieResidual(
              req('context.station', nStations * 7),
              req('context.weight', width * AmieResidual.features),
              req('context.bias', width),
              req('context.readout', width),
              header['phase_evidence'] == true,
            ),
      modelName: header['model_name'] as String? ?? 'amie_anp_jepa_final',
      version: version,
      dtype: header['dtype'] as String? ?? (isFp16 ? 'fp16' : 'fp32'),
      nStations: nStations,
      dModel: dModel,
      nHeads: nHeads,
      ffDim: ffDim,
      nLoops: nLoops,
      useUserLatent: header['use_user_latent'] as bool? ?? true,
      useRepeatExplore: header['use_repeat_explore'] as bool? ?? true,
      jepaPretrained: header['jepa_pretrained'] as bool? ?? true,
      totalParams: header['total_params'] as int,
      weightBytes: bytes.length,
      blobSha256: expectedSha,
      stationTable: req('station_table', (nStations + 1) * dModel),
      stationPrior: req('station_prior', nStations),
      qFeatW: req('q_feat_proj.weight', dModel * queryFeatDim),
      qFeatB: req('q_feat_proj.bias', dModel),
      qOriginW: req('q_origin_proj.weight', dModel * dModel),
      qLastW: req('q_last_proj.weight', dModel * dModel),
      mFeatW: req('m_feat_proj.weight', dModel * memFeatDim),
      mFeatB: req('m_feat_proj.bias', dModel),
      mLabelW: req('m_label_proj.weight', dModel * dModel),
      mOtherW: req('m_other_proj.weight', dModel * dModel),
      userProjW: req('user_proj.weight', dModel * dModel),
      userProjB: req('user_proj.bias', dModel),
      userNormW: req('user_norm.weight', dModel),
      userToQW: req('user_to_q.weight', dModel * dModel),
      normQW: req('norm_q.weight', dModel),
      normFfW: req('norm_ff.weight', dModel),
      wq: req('wq.weight', dModel * dModel),
      wk: req('wk.weight', dModel * dModel),
      wv: req('wv.weight', dModel * dModel),
      wo: req('wo.weight', dModel * dModel),
      wUp: req('w_up.weight', ffDim * dModel),
      wDown: req('w_down.weight', dModel * ffDim),
      stepEmb: req('step_emb', nLoops * dModel),
      loopInputAlpha: req('loop_input_alpha', nLoops),
      loopResGain: req('loop_res_gain', nLoops),
      relBias: req('rel_bias', nHeads * relBiasDim),
      normOutW: req('norm_out.weight', dModel),
      wExplore: req('w_explore.weight', dModel * dModel),
      wExploreUser: req('w_explore_user.weight', dModel * dModel),
      stationBias: req('station_bias', nStations),
      sameLineScale: req('same_line_scale', 1)[0],
      wRepeat: req('w_repeat.weight', dModel * dModel),
      repeatLogTemp: req('repeat_log_temp', 1)[0],
      gateHW: req('gate_h.weight', dModel),
      gateHB: req('gate_h.bias', 1)[0],
      gateUserW: req('gate_user.weight', dModel),
      gateStatsW: req('gate_stats.weight', 4),
    );
  }

  /// Pure-Dart FIPS 180-4 SHA-256 over `bytes[start..]` for offline weight integrity verification.
  static String _sha256Hex(Uint8List bytes, int start) {
    const k = <int>[
      0x428a2f98,
      0x71374491,
      0xb5c0fbcf,
      0xe9b5dba5,
      0x3956c25b,
      0x59f111f1,
      0x923f82a4,
      0xab1c5ed5,
      0xd807aa98,
      0x12835b01,
      0x243185be,
      0x550c7dc3,
      0x72be5d74,
      0x80deb1fe,
      0x9bdc06a7,
      0xc19bf174,
      0xe49b69c1,
      0xefbe4786,
      0x0fc19dc6,
      0x240ca1cc,
      0x2de92c6f,
      0x4a7484aa,
      0x5cb0a9dc,
      0x76f988da,
      0x983e5152,
      0xa831c66d,
      0xb00327c8,
      0xbf597fc7,
      0xc6e00bf3,
      0xd5a79147,
      0x06ca6351,
      0x14292967,
      0x27b70a85,
      0x2e1b2138,
      0x4d2c6dfc,
      0x53380d13,
      0x650a7354,
      0x766a0abb,
      0x81c2c92e,
      0x92722c85,
      0xa2bfe8a1,
      0xa81a664b,
      0xc24b8b70,
      0xc76c51a3,
      0xd192e819,
      0xd6990624,
      0xf40e3585,
      0x106aa070,
      0x19a4c116,
      0x1e376c08,
      0x2748774c,
      0x34b0bcb5,
      0x391c0cb3,
      0x4ed8aa4a,
      0x5b9cca4f,
      0x682e6ff3,
      0x748f82ee,
      0x78a5636f,
      0x84c87814,
      0x8cc70208,
      0x90befffa,
      0xa4506ceb,
      0xbef9a3f7,
      0xc67178f2,
    ];
    final len = bytes.length - start;
    final bitLen = len * 8;
    final padLen = ((len + 9 + 63) ~/ 64) * 64;
    final buf = Uint8List(padLen);
    buf.setRange(0, len, bytes, start);
    buf[len] = 0x80;
    final bd = ByteData.sublistView(buf);
    bd.setUint32(padLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.big);
    bd.setUint32(padLen - 4, bitLen & 0xffffffff, Endian.big);

    var h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
    var h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;
    final w = Uint32List(64);
    int ror(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

    for (var off = 0; off < padLen; off += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(off + i * 4, Endian.big);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = ror(e, 6) ^ ror(e, 11) ^ ror(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final t1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = ror(a, 2) ^ ror(a, 13) ^ ror(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final t2 = (s0 + maj) & 0xffffffff;
        h = g;
        g = f;
        f = e;
        e = (d + t1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (t1 + t2) & 0xffffffff;
      }
      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }
    final sb = StringBuffer();
    for (final v in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      sb.write(v.toRadixString(16).padLeft(8, '0'));
    }
    return sb.toString();
  }

  static double _l2(Float32List x) {
    var s = 0.0;
    for (var i = 0; i < x.length; i++) {
      s += x[i] * x[i];
    }
    return math.sqrt(s);
  }

  List<LayerParamSpec> layerSpecs() {
    LayerParamSpec group(String name, String shape, List<Float32List> tensors) => LayerParamSpec(
      name: name,
      shapeLabel: shape,
      params: tensors.fold(0, (n, t) => n + t.length),
      trainable: false,
      l2Norm: math.sqrt(
        tensors.fold<double>(0, (a, t) {
          final v = _l2(t);
          return a + v * v;
        }),
      ),
    );
    final r = residual;
    final t = transit;
    final ax = apex;
    return [
      if (ax != null) ...[
        group('Apex 空间图谱与先验', '415 × 16 + refs', [ax.nodes, ax.refs]),
        group('Apex 四路空间元解码', '76 → ${ax.dGeo1} → ${ax.dGeo2} → 4 Experts', [
          ax.gW1,
          ax.gB1,
          ax.gW2,
          ax.gB2,
          ax.gRoleW,
          ax.gRoleB,
          ax.gRadW,
          ax.gRadB,
          ax.gTopoW,
          ax.gTopoB,
          ax.gSpW,
          ax.gSpB,
          if (ax.gTauW != null) ax.gTauW!,
          if (ax.gTauB != null) ax.gTauB!,
        ]),
        group('Apex 竞争 Set-Transformer', '${ax.setLayers.length}L · ${ax.nHeads}H · d=${ax.dMem}', [
          ax.mWx1,
          ax.mWq1,
          ax.mB1,
          for (final l in ax.setLayers) ...[l.rn, l.watt, l.wset, l.bset, l.w2a, l.w2d, l.w2z, l.b2, l.w2o],
          ax.mOutRn,
          ax.mScore,
          if (ax.mTauW != null) ax.mTauW!,
          if (ax.mTauB != null) ax.mTauB!,
        ]),
        group('Apex 三路 EPR 融合门控', '${ax.dMem + 55} → ${ax.dGate} → 3', [ax.gtW1, ax.gtB1, ax.gtW2, ax.gtB2]),
      ],
      if (t != null) ...[
        group('路网与地标', '415 × (6 + 8)', [t.nodes, t.landmarks]),
        if (t.encoder case final e?) group('集合编码', '45 → 12', [e]),
        if (t.stack case final g?) group('条件融合', '16 → 4', [g]),
        group('新站解码', t.encoder == null ? '17 → 16 → 8' : '29 → 16 → 8', [t.query, t.key]),
        group('端点记忆', t.encoder == null ? '45 → 48 → 1' : '57 → 48 → 1', [t.memory, t.score]),
      ],
      group('站嵌入与先验', '${nStations + 1}×$dModel + $nStations', [stationTable, stationPrior]),
      group('时空事件编码', 'Q(20) + M(18) + 4×$dModel²', [qFeatW, qFeatB, qOriginW, qLastW, mFeatW, mFeatB, mLabelW, mOtherW]),
      group('DeepSets · 个人潜状态', '2×$dModel² + 2×$dModel', [userProjW, userProjB, userNormW, userToQW]),
      group('循环交叉注意力', 'T=$nLoops · H=$nHeads · FFN $ffDim', [
        wq,
        wk,
        wv,
        wo,
        wUp,
        wDown,
        relBias,
        stepEmb,
        normQW,
        normFfW,
        loopInputAlpha,
        loopResGain,
      ]),
      group('重访、探索与门控', 'Explore($nStations) + Repeat(M)', [
        wExplore,
        wExploreUser,
        stationBias,
        wRepeat,
        gateHW,
        gateUserW,
        gateStatsW,
        normOutW,
        Float32List.fromList([gateHB, sameLineScale, repeatLogTemp]),
      ]),
      if (r != null) group('目标站残差校准', '415×7 · 20 → ${r.hidden} → 1', [r.station, r.inputWeights, r.bias, r.outputWeights]),
    ];
  }
}

class AmieNeuralResult {
  const AmieNeuralResult({
    required this.probs,
    this.states = const [],
    required this.pGlobal,
    required this.pExplore,
    required this.pRepeat,
    required this.repeatGate,
    required this.zUser,
    required this.zUserNorm,
    required this.attentions,
    required this.memoryStationIds,
    required this.memoryAgesDays,
    required this.latencyMicros,
  });

  final List<Float32List> states;
  final Float32List probs;
  final Float32List pGlobal;
  final Float32List pExplore;
  final Float32List pRepeat;
  final double repeatGate;
  final Float32List zUser;
  final double zUserNorm;
  final List<List<Float32List>> attentions;
  final Int32List memoryStationIds;
  final Float32List memoryAgesDays;
  final int latencyMicros;
}

class AmieNeuralEngine {
  AmieNeuralEngine({required this.weights, required this.stationNames, required this.lineMasks})
    : nameToId = {for (var i = 0; i < stationNames.length; i++) stationNames[i]: i};

  final AmieFoundationWeights weights;
  final List<String> stationNames;
  final Int64List lineMasks;
  final Map<String, int> nameToId;

  // Factor the four affine memory projections. If m=A f+b+L e+R e',
  // then K=Wk m=(Wk A) f+Wk b+(Wk L)e+(Wk R)e'. Compute the
  // expensive products once, indexed exclusively by public station IDs.
  late final _projections = [weights.userProjW, weights.wk, weights.wv];
  late final _features = _composeFeatures();
  final _labels = <int, Float32List>{}, _others = <int, Float32List>{};

  Float32List _composeFeatures() {
    const f = AmieFoundationWeights.memFeatDim;
    final d = weights.dModel;
    final buffer = Float32List(4 * d * (f + 1));
    for (var r = 0; r < d; r++) {
      buffer.setRange(r * (f + 1), r * (f + 1) + f, weights.mFeatW, r * f);
      buffer[r * (f + 1) + f] = weights.mFeatB[r];
    }
    for (final (block, w) in _projections.indexed) {
      for (var r = 0; r < d; r++) {
        for (var col = 0; col <= f; col++) {
          var sum = 0.0;
          for (var k = 0; k < d; k++) {
            sum += w[r * d + k] * buffer[k * (f + 1) + col];
          }
          buffer[((block + 1) * d + r) * (f + 1) + col] = sum;
        }
      }
    }
    return buffer;
  }

  Float32List _stationProjection(int id, Float32List matrix) {
    final d = weights.dModel;
    final result = Float32List(4 * d);
    _matVecTable(matrix, weights.stationTable, id * d, result, d, d);
    for (final (i, w) in _projections.indexed) {
      _matVec(w, result, Float32List.sublistView(result, (i + 1) * d, (i + 2) * d), d, d);
    }
    return result;
  }

  void _encode(Float32List x, int a, int b, List<Float32List> outputs) {
    final l = _labels.putIfAbsent(a, () => _stationProjection(a, weights.mLabelW));
    final r = _others.putIfAbsent(b, () => _stationProjection(b, weights.mOtherW));
    final w = _features;
    const f = AmieFoundationWeights.memFeatDim;
    var row = 0;
    for (final target in outputs) {
      for (var j = 0; j < target.length; j++, row++) {
        final off = row * (f + 1);
        var v = w[off + f] + l[row] + r[row];
        for (var k = 0; k < f; k++) {
          v += w[off + k] * x[k];
        }
        target[j] = v;
      }
    }
  }

  static void _matVec(Float32List w, Float32List x, Float32List out, int rows, int cols, {bool add = false}) {
    for (var r = 0; r < rows; r++) {
      var s = add ? out[r].toDouble() : 0.0;
      final base = r * cols;
      for (var c = 0; c < cols; c++) {
        s += w[base + c] * x[c];
      }
      out[r] = s;
    }
  }

  static void _matVecTable(Float32List w, Float32List table, int rowOffset, Float32List out, int rows, int cols) {
    for (var r = 0; r < rows; r++) {
      var s = out[r].toDouble();
      final base = r * cols;
      for (var c = 0; c < cols; c++) {
        s += w[base + c] * table[rowOffset + c];
      }
      out[r] = s;
    }
  }

  static void _rmsNorm(Float32List x, Float32List w, Float32List out) {
    var ss = 0.0;
    for (var i = 0; i < x.length; i++) {
      ss += x[i] * x[i];
    }
    final inv = 1.0 / math.sqrt(ss / x.length + 1e-5);
    for (var i = 0; i < x.length; i++) {
      out[i] = x[i] * inv * w[i];
    }
  }

  static void _softmax(Float32List x, int len) {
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

  AmieNeuralResult infer(List<Trip> pastNewestFirst, String? originName, int nowMs, {bool captureAttention = true}) {
    final watch = Stopwatch()..start();
    final w = weights;
    final d = w.dModel;
    final H = w.nHeads;
    final D = w.headDim;
    final nSta = w.nStations;
    final invSqrtD = 1.0 / math.sqrt(D);
    final invSqrtW = 1.0 / math.sqrt(d);

    if (pastNewestFirst.any((t) => t.time >= nowMs)) {
      pastNewestFirst = pastNewestFirst.where((t) => t.time < nowMs).toList();
    }
    final current = shanghaiClock(nowMs);
    final minute = current.hour * 60 + current.minute;
    final originId = originName == null ? null : nameToId[originName];
    final start = originId == null;
    final curWd5 = current.weekday <= 5;
    final curWork = workingDay(current);

    final lastTrip = pastNewestFirst.isEmpty ? null : pastNewestFirst.first;
    final prevTrip = pastNewestFirst.length > 1 ? pastNewestFirst[1] : null;
    final lastFromId = lastTrip == null ? null : nameToId[lastTrip.from];
    final lastToId = lastTrip == null ? null : nameToId[lastTrip.to];
    final prevFromId = prevTrip == null ? null : nameToId[prevTrip.from];

    final qOriginIdx = originId ?? AmieFoundationWeights.noneStation;
    final qLastToIdx = lastToId ?? AmieFoundationWeights.noneStation;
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
      (curWork != curWd5) ? 1.0 : 0.0,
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
    final visitedMask = Uint8List(nSta);

    final lim = math.min(nHist, AmieFoundationWeights.maxMemWindow);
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

      memFeats.add(
        Float32List.fromList([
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
        ]),
      );
      relFeats.add(
        Float32List.fromList([
          math.log(1.0 + ageDays),
          circMin / 720.0,
          math.log(1.0 + i),
          (curWork == rWork) ? 1.0 : -1.0,
          prevExact,
          direct ? 1.0 : (reverse ? 0.5 : 0.0),
        ]),
      );
      memLabels.add(label);
      memOthers.add(other);
      memAges.add(ageDays);
      visitedMask[label] = 1;
    }

    final M = memLabels.length;
    final hasMem = M > 0;

    // 1. Encode episodic memory + compute Gradient-Free Personal Latent User State z_user!
    final memEmb = List<Float32List>.generate(M, (_) => Float32List(d));
    final keys = List<Float32List>.generate(M, (_) => Float32List(d));
    final vals = List<Float32List>.generate(M, (_) => Float32List(d));
    final rbias = List<Float32List>.generate(H, (_) => Float32List(M));
    final zUser = Float32List(d);

    if (hasMem) {
      final pooled = Float32List(d);
      var denom = 0.0;
      final uTmp = Float32List(d);

      for (var i = 0; i < M; i++) {
        _encode(memFeats[i], memLabels[i], memOthers[i], [memEmb[i], uTmp, keys[i], vals[i]]);

        if (w.useUserLatent) {
          final recW = math.max(0.05, memFeats[i][8].toDouble());
          denom += recW;

          for (var j = 0; j < d; j++) {
            final v = uTmp[j] + w.userProjB[j];
            final sig = 1.0 / (1.0 + math.exp((-v).clamp(-20.0, 20.0)));
            pooled[j] += (v * sig) * recW;
          }
        }

        final rf = relFeats[i];
        for (var hi = 0; hi < H; hi++) {
          var s = 0.0;
          final base = hi * AmieFoundationWeights.relBiasDim;
          for (var r = 0; r < AmieFoundationWeights.relBiasDim; r++) {
            s += w.relBias[base + r] * rf[r];
          }
          rbias[hi][i] = s;
        }
      }

      if (w.useUserLatent && denom > 1e-5) {
        final invDen = 1.0 / denom;
        for (var j = 0; j < d; j++) {
          pooled[j] *= invDen;
        }
        _rmsNorm(pooled, w.userNormW, zUser);
      }
    }

    var zNormSq = 0.0;
    for (var j = 0; j < d; j++) {
      zNormSq += zUser[j] * zUser[j];
    }
    final zUserNorm = math.sqrt(zNormSq);

    // 2. Query embedding q0 fused with Personal Latent User State z_user
    final q0 = Float32List(d);
    _matVec(w.qFeatW, qFeat, q0, d, AmieFoundationWeights.queryFeatDim);
    for (var j = 0; j < d; j++) {
      q0[j] += w.qFeatB[j];
    }
    _matVecTable(w.qOriginW, w.stationTable, qOriginIdx * d, q0, d, d);
    _matVecTable(w.qLastW, w.stationTable, qLastToIdx * d, q0, d, d);
    if (hasMem && w.useUserLatent) {
      _matVec(w.userToQW, zUser, q0, d, d, add: true);
    }

    // 3. Single-Query Weight-Tied Looped Cross-Attention (T loops)
    var hState = Float32List.fromList(q0);
    final states = <Float32List>[if (captureAttention) q0];
    final attentions = <List<Float32List>>[];
    final zBuf = Float32List(d);
    final uBuf = Float32List(d);
    final qVec = Float32List(d);
    final mix = Float32List(d);
    final oProj = Float32List(d);
    final rVec = Float32List(d);
    final ffIn = Float32List(d);
    final up = Float32List(w.ffDim);
    final mid = Float32List(w.ffDim);
    final down = Float32List(d);

    for (var t = 0; t < w.nLoops; t++) {
      final sOff = t * d;
      final alphaIn = t > 0 ? w.loopInputAlpha[t] : 0.0;
      for (var j = 0; j < d; j++) {
        zBuf[j] = hState[j] + w.stepEmb[sOff + j] + alphaIn * q0[j];
      }
      _rmsNorm(zBuf, w.normQW, uBuf);
      oProj.fillRange(0, d, 0.0);

      if (hasMem) {
        _matVec(w.wq, uBuf, qVec, d, d);
        mix.fillRange(0, d, 0.0);
        final stepAttns = <Float32List>[];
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
          _softmax(logits, M);
          if (captureAttention) stepAttns.add(logits);
          for (var i = 0; i < M; i++) {
            final a = logits[i];
            final vi = vals[i];
            for (var j = st; j < st + D; j++) {
              mix[j] += a * vi[j];
            }
          }
        }
        _matVec(w.wo, mix, oProj, d, d);
        if (captureAttention) attentions.add(stepAttns);
      }

      final gain = w.loopResGain[t];
      for (var j = 0; j < d; j++) {
        rVec[j] = hState[j] + gain * oProj[j];
      }
      _rmsNorm(rVec, w.normFfW, ffIn);
      _matVec(w.wUp, ffIn, up, w.ffDim, d);
      for (var j = 0; j < w.ffDim; j++) {
        final v = up[j];
        final sig = 1.0 / (1.0 + math.exp((-v).clamp(-20.0, 20.0)));
        mid[j] = v * sig;
      }
      _matVec(w.wDown, mid, down, d, w.ffDim);
      final nextH = Float32List(d);
      for (var j = 0; j < d; j++) {
        nextH[j] = rVec[j] + gain * down[j];
      }
      hState = nextH;
      if (captureAttention) states.add(nextH);
    }

    // 4. Orthogonal Repeat–Explore Dual Prediction Head
    final hNorm = Float32List(d);
    _rmsNorm(hState, w.normOutW, hNorm);

    final expVec = Float32List(d);
    _matVec(w.wExplore, hNorm, expVec, d, d);
    if (hasMem && w.useUserLatent) {
      _matVec(w.wExploreUser, zUser, expVec, d, d, add: true);
    }

    final pGlobal = Float32List(nSta);
    final pExplore = Float32List(nSta);
    final orgMask = originId ?? -1;
    for (var s = 0; s < nSta; s++) {
      if (s == orgMask) {
        pGlobal[s] = -1e9;
        pExplore[s] = -1e9;
        continue;
      }
      var dot = 0.0;
      final sOff = s * d;
      for (var j = 0; j < d; j++) {
        dot += expVec[j] * w.stationTable[sOff + j];
      }
      var logit = dot * invSqrtW + w.stationBias[s];
      if (anchorMask != 0 && (lineMasks[s] & anchorMask) != 0) {
        logit += w.sameLineScale;
      }
      pGlobal[s] = logit;
      pExplore[s] = (w.useRepeatExplore && hasMem && visitedMask[s] == 1) ? -1e9 : logit;
    }
    _softmax(pGlobal, nSta);
    if (w.useRepeatExplore && hasMem) {
      _softmax(pExplore, nSta);
    } else {
      pExplore.setAll(0, pGlobal);
    }

    final pRepeat = Float32List(nSta);
    final probs = Float32List(nSta);
    var repeatGate = 0.0;

    if (!hasMem) {
      probs.setAll(0, pExplore);
    } else {
      final ptrVec = Float32List(d);
      _matVec(w.wRepeat, hNorm, ptrVec, d, d);
      final ptrScale = invSqrtW * math.exp(w.repeatLogTemp.clamp(-1.0, 1.6));
      final pOcc = Float32List(M);
      for (var i = 0; i < M; i++) {
        var dot = 0.0;
        final me = memEmb[i];
        for (var j = 0; j < d; j++) {
          dot += ptrVec[j] * me[j];
        }
        pOcc[i] = dot * ptrScale;
      }
      _softmax(pOcc, M);
      for (var i = 0; i < M; i++) {
        pRepeat[memLabels[i]] += pOcc[i];
      }

      var maxPtr = 0.0;
      var ent = 0.0;
      for (var s = 0; s < nSta; s++) {
        final pv = pRepeat[s];
        if (pv > maxPtr) maxPtr = pv;
        if (pv > 1e-7) ent -= pv * math.log(pv);
      }
      final negEnt = 1.0 - (ent / math.log(32.0)).clamp(0.0, 1.0);
      var directSum = 0.0;
      for (var i = 0; i < M; i++) {
        directSum += memFeats[i][10];
      }
      final directRatio = directSum / M;
      final stats0 = math.log(1.0 + M) / 4.0;

      var rLogit = w.gateHB;
      for (var j = 0; j < d; j++) {
        rLogit += w.gateHW[j] * hNorm[j] + w.gateUserW[j] * zUser[j];
      }
      rLogit += w.gateStatsW[0] * stats0 + w.gateStatsW[1] * maxPtr + w.gateStatsW[2] * negEnt + w.gateStatsW[3] * directRatio;
      repeatGate = 1.0 / (1.0 + math.exp((-rLogit).clamp(-20.0, 20.0)));

      for (var s = 0; s < nSta; s++) {
        probs[s] = repeatGate * pRepeat[s] + (1.0 - repeatGate) * pExplore[s];
      }
    }

    watch.stop();
    return AmieNeuralResult(
      states: states,
      probs: probs,
      pGlobal: pGlobal,
      pExplore: pExplore,
      pRepeat: pRepeat,
      repeatGate: repeatGate,
      zUser: zUser,
      zUserNorm: zUserNorm,
      attentions: attentions,
      memoryStationIds: Int32List.fromList(memLabels),
      memoryAgesDays: Float32List.fromList(memAges),
      latencyMicros: watch.elapsedMicroseconds,
    );
  }
}
