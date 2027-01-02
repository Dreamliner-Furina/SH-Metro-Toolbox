// 深入模型内部的四块面板，全部读真实张量与真实配置：
// · 候选分解：每个候选站的最终概率由哪些专家贡献（先验 / 贝叶斯 / 情景 / Repeat / Explore）
// · 情景记忆带：本次推理读到的记忆令牌，按时间排开，柱高 = 末次循环平均注意力
// · 权重显微镜：把冻结基座里的真实矩阵（Wq Wk Wv Wo、FFN、站点嵌入表、Explore 头）烘焙成发散色纹理
// · 网络结构与配置：层级参数账本、结构超参、路由 / 弃权门槛、个人状态开关

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_engine.dart';
import '../../../data/engine/amie_hybrid_ranker.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import '../../../widgets/core.dart';
import 'neural_theme.dart';

// MARK: - 候选分解

class CandidateAnatomyPanel extends StatefulWidget {
  const CandidateAnatomyPanel({super.key, required this.observation});
  final PredictionObservation? observation;

  @override
  State<CandidateAnatomyPanel> createState() => _CandidateAnatomyPanelState();
}

class _CandidateAnatomyPanelState extends State<CandidateAnatomyPanel> {
  int? _open;

  @override
  void didUpdateWidget(covariant CandidateAnatomyPanel old) {
    super.didUpdateWidget(old);
    if (old.observation?.timestampMs != widget.observation?.timestampMs) _open = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = widget.observation;
    final cands = o?.candidates.take(6).toList() ?? const <CandidateBreakdown>[];
    final sources = _sources(p);
    // 预测分布的熵（候选内归一化）：越低越笃定。
    var h = 0.0;
    final tot = cands.fold<double>(0, (a, c) => a + c.pFinal);
    for (final c in cands) {
      final q = c.pFinal / math.max(1e-9, tot);
      if (q > 0) h -= q * math.log(q);
    }

    return InstrumentPanel(
      accent: p.bayes,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.gate,
            title: '重排候选 · 各分布读数',
            signal: p.bayes,
            trailing: cands.isEmpty ? null : ReadoutChip(text: 'H ${h.toStringAsFixed(2)} nat', signal: p.memory, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          // 专家图例
          Wrap(spacing: Gap.x3, runSpacing: 4, children: [for (final s in sources) _Key(s.$2, s.$1)]),
          const SizedBox(height: Gap.x3),
          if (cands.isEmpty)
            SizedBox(
              height: 80,
              child: Center(child: GlyphIcon(NG.gate, size: 28, color: p.ink3.withValues(alpha: .5))),
            )
          else
            for (var i = 0; i < cands.length; i++) ...[
              _AnatomyRow(
                rank: i + 1,
                c: cands[i],
                maxP: cands.map((c) => c.pFinal).reduce(math.max),
                sources: sources,
                open: _open == i,
                onTap: () => setState(() => _open = _open == i ? null : i),
              ),
              if (i < cands.length - 1) const SizedBox(height: 6),
            ],
        ],
      ),
    );
  }

  static List<(String, Signal, double Function(CandidateBreakdown))> _sources(NeuralPalette p) => [
    ('先验', p.neutral, (c) => c.pPrior),
    ('贝叶斯', p.bayes, (c) => c.pBayes),
    ('情景', p.memory, (c) => c.pEpisodic),
    ('Repeat', Signal(p.bayes.line, Color.lerp(p.bayes.glow, p.neural.glow, .45)!), (c) => c.pPtr),
    ('Explore', p.explore, (c) => c.pGlobal),
  ];
}

class _Key extends StatelessWidget {
  const _Key(this.s, this.label);
  final Signal s;
  final String label;
  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: ShapeDecoration(shape: squircle(2.5), color: p.isDark ? s.glow : s.line),
        ),
        const SizedBox(width: 4),
        Text(label, style: AppText.caption.copyWith(color: p.ink2)),
      ],
    );
  }
}

class _AnatomyRow extends StatelessWidget {
  const _AnatomyRow({
    required this.rank,
    required this.c,
    required this.maxP,
    required this.sources,
    required this.open,
    required this.onTap,
  });
  final int rank;
  final CandidateBreakdown c;
  final double maxP;
  final List<(String, Signal, double Function(CandidateBreakdown))> sources;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final raw = [for (final s in sources) math.max(0.0, s.$3(c))];
    final sum = raw.fold<double>(0, (a, b) => a + b);
    final top = rank == 1;
    return Semantics(
      button: true,
      expanded: open,
      label: '${c.stationName} ${fmtPct(c.pFinal, 1)}',
      child: Pressable(
        onTap: onTap,
        scale: .985,
        elastic: false,
        child: AnimatedContainer(
          duration: NMotion.of(context, const Duration(milliseconds: 320)),
          curve: NMotion.settle,
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
          decoration: ShapeDecoration(
            shape: squircle(14),
            color: open ? p.well.withValues(alpha: p.isDark ? .9 : .8) : p.well.withValues(alpha: p.isDark ? .45 : .4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(width: 18, child: Text('$rank', style: din(12, top ? p.bayes.line : p.ink3))),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.stationName,
                            style: AppText.subhead.copyWith(color: p.ink, fontWeight: top ? FontWeight.w700 : FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (c.isUnseen) ...[
                          const SizedBox(width: 5),
                          ReadoutChip(glyph: G.sparkle, text: 'NEW', signal: p.explore, dense: true),
                        ],
                      ],
                    ),
                  ),
                  TweenNumber(
                    value: c.pFinal * 100,
                    format: (v) => '${v.toStringAsFixed(1)}%',
                    style: din(13, top ? p.ink : p.ink2),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              // 概率条（相对第一名）+ 专家贡献构成（行内归一化）
              SizedBox(
                height: 10,
                child: SpringValue(
                  value: 1,
                  from: 0,
                  spring: NSpring.gauge,
                  visibilityGated: true,
                  builder: (_, t, _) => CustomPaint(
                    painter: _StackPainter(p, [
                      for (var k = 0; k < raw.length; k++) (sum <= 0 ? 0.0 : raw[k] / sum, sources[k].$2),
                    ], (c.pFinal / math.max(1e-9, maxP)) * t),
                  ),
                ),
              ),
              _Expand(
                open: open,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var k = 0; k < sources.length; k++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 58,
                                child: Text(sources[k].$1, style: AppText.caption.copyWith(color: p.ink2)),
                              ),
                              Expanded(
                                child: SizedBox(
                                  height: 5,
                                  child: SpringValue(
                                    value: open ? raw[k] / math.max(1e-9, raw.reduce(math.max)) : 0,
                                    spring: NSpring.gauge,
                                    builder: (_, v, _) => CustomPaint(painter: _LinePainter(p, sources[k].$2, v)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 52,
                                child: Text(raw[k].toStringAsFixed(4), textAlign: TextAlign.right, style: din(10.5, p.ink)),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          GlyphIcon(G.info, size: 12, color: p.ink3),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              c.reason,
                              style: AppText.caption.copyWith(color: p.ink2),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text('rule ${c.ruleScore.toStringAsFixed(2)}', style: din(10, p.ink3)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Expand extends StatelessWidget {
  const _Expand({required this.open, required this.child});
  final bool open;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return open ? child : const SizedBox(width: double.infinity);
    return AnimatedSize(
      duration: const Duration(milliseconds: 460),
      curve: Motion.springCurve(Motion.smooth),
      alignment: Alignment.topCenter,
      child: open ? child : const SizedBox(width: double.infinity),
    );
  }
}

class _StackPainter extends CustomPainter {
  _StackPainter(this.p, this.parts, this.len);
  final NeuralPalette p;
  final List<(double, Signal)> parts;
  final double len;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = p.gridStrong.withValues(alpha: p.isDark ? .5 : .45),
    );
    final w = size.width * len.clamp(0.0, 1.04);
    if (w <= 0) return;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r));
    var x = 0.0;
    for (final (f, s) in parts) {
      final seg = w * f;
      if (seg <= 0) continue;
      canvas.drawRect(Rect.fromLTWH(x, 0, seg, size.height), Paint()..color = p.isDark ? s.glow : s.line);
      x += seg;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = p.stageTop
          ..strokeWidth = 1,
      );
    }
    // 顶部高光：让色条有「玻璃管」的体积感
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, size.height / 2),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height / 2), [const Color(0x40FFFFFF), const Color(0x00FFFFFF)]),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StackPainter o) => o.len != len || o.parts != parts || o.p != p;
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.p, this.s, this.v);
  final NeuralPalette p;
  final Signal s;
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = p.gridStrong.withValues(alpha: .5));
    final w = size.width * v.clamp(0.0, 1.05);
    if (w <= 0) return;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r), Paint()..color = p.isDark ? s.glow : s.line);
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.v != v || o.p != p;
}

// MARK: - 情景记忆带

class MemoryTapePanel extends StatelessWidget {
  const MemoryTapePanel({super.key, required this.observation, required this.active});
  final PredictionObservation? observation;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = observation;
    final m = o?.memoryLabels.length ?? 0;
    final att = <double>[];
    if (o != null && o.attentions.isNotEmpty && o.attentions.last.isNotEmpty) {
      final heads = o.attentions.last;
      for (var j = 0; j < m; j++) {
        var s = 0.0;
        for (final h in heads) {
          if (j < h.length) s += h[j];
        }
        att.add(s / heads.length);
      }
    }
    return InstrumentPanel(
      accent: p.memory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.memory,
            title: '情景记忆带',
            signal: p.memory,
            trailing: ReadoutChip(text: '$m TOKENS', signal: p.memory, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          SizedBox(
            height: 150,
            child: m == 0
                ? Center(child: GlyphIcon(NG.memory, size: 28, color: p.ink3.withValues(alpha: .5)))
                : RevealBuilder(
                    spring: NSpring.make(90, .8),
                    builder: (_, t) =>
                        CustomPaint(painter: _TapePainter(p, o!.memoryLabels, o.memoryAgesDays, att, t), size: Size.infinite),
                  ),
          ),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              GlyphIcon(NG.attention, size: 12, color: p.explore.line),
              const SizedBox(width: 4),
              Text('柱高 = 注意力', style: AppText.caption.copyWith(color: p.ink2)),
              const Spacer(),
              GlyphIcon(G.calendar, size: 12, color: p.memory.line),
              const SizedBox(width: 4),
              Text('横轴 = 距今天数 (log)', style: AppText.caption.copyWith(color: p.ink2)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TapePainter extends CustomPainter {
  _TapePainter(this.p, this.labels, this.ages, this.att, this.t);
  final NeuralPalette p;
  final List<String> labels;
  final List<double> ages;
  final List<double> att;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final baseY = h - 30;
    paintFadedGrid(canvas, Size(w, baseY), p, step: 14);
    // 对数时间轴：今天在右，越旧越靠左
    final maxAge = math.max(1.0, ages.fold<double>(1, math.max));
    double xOf(double age) => w - 10 - (w - 20) * (math.log(1 + age) / math.log(1 + maxAge));
    canvas.drawLine(
      Offset(6, baseY),
      Offset(w - 6, baseY),
      Paint()
        ..color = p.gridStrong
        ..strokeWidth = 1,
    );
    for (final d in [0, 1, 7, 30, 90]) {
      if (d > maxAge) continue;
      final x = xOf(d.toDouble());
      canvas.drawLine(
        Offset(x, baseY),
        Offset(x, baseY + 4),
        Paint()
          ..color = p.ink3
          ..strokeWidth = 1,
      );
      _txt(canvas, d == 0 ? '今' : '${d}d', Offset(x, baseY + 12), p.ink3, 8.5, center: true);
    }
    final maxA = att.isEmpty ? 1.0 : math.max(1e-9, att.reduce(math.max));
    final order = List.generate(labels.length, (i) => i)
      ..sort((a, b) => (att.isEmpty ? 0 : att[b]).compareTo(att.isEmpty ? 0 : att[a]));
    final labelled = order.take(3).toSet();
    for (var i = 0; i < labels.length; i++) {
      final age = i < ages.length ? ages[i] : 0.0;
      final x = xOf(age);
      final a = att.isEmpty ? .25 : att[i] / maxA;
      final k = seg(t, i / labels.length * .5, .5 + i / labels.length * .5);
      final top = baseY - (baseY - 18) * a * k;
      final s = labelled.contains(i) ? p.explore : p.memory;
      canvas.drawLine(
        Offset(x, baseY),
        Offset(x, top),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(Offset(x, baseY), Offset(x, top), [
            s.glow.withValues(alpha: .2),
            p.isDark ? s.glow : s.line,
          ]),
      );
      canvas.drawCircle(Offset(x, top), 3 + 3 * a, p.glowPaint(s.glow, 3, .6 * k));
      canvas.drawCircle(Offset(x, top), 2.2, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : s.line);
      canvas.drawCircle(Offset(x, baseY), 2, Paint()..color = p.isDark ? p.memory.glow : p.memory.line);
      if (labelled.contains(i) && k > .8) {
        _txt(canvas, labels[i], Offset(x, top - 14), p.ink, 10, center: true, bold: true);
      }
    }
  }

  void _txt(Canvas canvas, String s, Offset at, Color c, double size, {bool center = false, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: size,
          color: c,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
          fontFamily: AppFonts.fallback.first,
          fontFamilyFallback: AppFonts.fallback,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 90);
    tp.paint(canvas, Offset(center ? at.dx - tp.width / 2 : at.dx, at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_TapePainter o) => o.t != t || o.labels != labels || o.p != p;
}

// MARK: - 权重显微镜

class _Tensor {
  const _Tensor(this.name, this.code, this.data, this.rows, this.cols);
  final String name, code;
  final Float32List data;
  final int rows, cols;
}

class WeightMicroscopePanel extends StatefulWidget {
  const WeightMicroscopePanel({super.key, required this.weights});
  final AmieFoundationWeights? weights;

  @override
  State<WeightMicroscopePanel> createState() => _WeightMicroscopePanelState();
}

class _WeightMicroscopePanelState extends State<WeightMicroscopePanel> {
  int _sel = 0;
  final _cache = <String, ui.Image>{};
  final _pending = <String>{};
  final _stats = <String, WeightStats>{};
  bool? _dark;

  List<_Tensor>? _items;
  List<_Tensor> _tensors(AmieFoundationWeights w) {
    final d = w.dModel;
    _Tensor t(String name, String code, Float32List x, int rows) {
      final r = math.max(1, rows);
      return _Tensor(name, code, x, r, math.max(1, x.length ~/ r));
    }

    return [
      if (w.apex case final ax?) ...[
        t('Apex 集合记忆', 'W_MEM', ax.mWx1, ax.mWx1.length ~/ ax.dMem),
        t('Apex 竞争注意力', 'W_SET', ax.setLayers.first.wset, ax.setLayers.first.wset.length ~/ ax.dMem),
        t('Apex 空间解码', 'W_GEO', ax.gW1, ax.gW1.length ~/ ax.dGeo1),
        t('Apex 角色专家', 'W_ROLE', ax.gRoleW, ax.dGeo2),
        t('Apex EPR 门控', 'W_GATE', ax.gtW1, ax.gtW1.length ~/ ax.dGate),
        t('Apex 路网节点', 'NODES', ax.nodes, 415),
      ],
      if (w.transit case final a?) ...[
        if (a.encoder case final e?) t('集合编码', 'W_SET', e, 45),
        if (a.stack case final g?) t('条件融合', 'W_MIX', g, 16),
        t('端点记忆', 'W_MEM', a.memory, a.memory.length ~/ 48),
        t('地标距离', 'KM', a.landmarks, 415),
        t('路网查询', 'W_GEO', a.query, a.query.length ~/ 16),
        t('路网读出', 'W_KEY', a.key, 16),
      ],
      if (w.residual case final r?) t('残差校准', 'W_CTX', r.inputWeights, r.hidden),
      t('查询投影', 'W_Q', w.wq, d),
      t('键投影', 'W_K', w.wk, d),
      t('值投影', 'W_V', w.wv, d),
      t('输出投影', 'W_O', w.wo, d),
      t('FFN 上投影', 'W_UP', w.wUp, w.ffDim),
      t('站点嵌入表', 'E_STATION', _transpose(w.stationTable, w.nStations + 1, d), d),
      t('Explore 头', 'W_EXP', w.wExplore, d),
      t('个人潜状态投影', 'W_USER', w.userProjW, d),
    ];
  }

  static Float32List _transpose(Float32List x, int rows, int cols) {
    final out = Float32List(rows * cols);
    for (var r = 0; r < rows && r * cols < x.length; r++) {
      for (var c = 0; c < cols && r * cols + c < x.length; c++) {
        out[c * rows + r] = x[r * cols + c];
      }
    }
    return out;
  }

  @override
  void dispose() {
    for (final i in _cache.values) {
      i.dispose();
    }
    super.dispose();
  }

  Future<void> _ensure(_Tensor t, NeuralPalette p) async {
    if (_cache.containsKey(t.code) || !_pending.add(t.code)) return;
    final img = await bakeWeightImage(t.data, t.rows, t.cols, p);
    _pending.remove(t.code);
    if (!mounted || _dark != p.isDark) {
      img.dispose();
      return;
    }
    setState(() => _cache[t.code] = img);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final w = widget.weights;
    if (_dark != p.isDark) {
      for (final i in _cache.values) {
        i.dispose();
      }
      _cache.clear();
      _dark = p.isDark;
    }
    if (w == null) return const SizedBox.shrink();
    final list = _items ??= _tensors(w);
    for (final t in list) {
      _ensure(t, p);
    }
    final cur = list[_sel.clamp(0, list.length - 1)];
    final st = _stats.putIfAbsent(cur.code, () => WeightStats(cur.data));

    return InstrumentPanel(
      accent: p.explore,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: G.search,
            title: '权重显微镜',
            signal: p.explore,
            trailing: ReadoutChip(text: '${w.dtype.toUpperCase()} · FROZEN', signal: p.neutral, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          // 主视图
          AspectRatio(
            aspectRatio: 1.6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.well,
                  border: Border.all(color: p.glassEdge, width: .6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: AnimatedSwitcher(
                  duration: NMotion.of(context, const Duration(milliseconds: 520)),
                  switchInCurve: Motion.springCurve(Motion.gentle),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(scale: Tween(begin: 1.08, end: 1.0).animate(a), child: c),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey('${cur.code}-${_cache[cur.code] != null}'),
                    child: CustomPaint(
                      foregroundPainter: HudFramePainter(
                        p,
                        accent: p.explore,
                        tl: cur.code,
                        tr: '${cur.rows}×${cur.cols}',
                        bl: 'μ ${st.mean.toStringAsExponential(1)}  σ ${st.std.toStringAsFixed(3)}',
                        br: '‖W‖ ${st.l2.toStringAsFixed(2)}',
                      ),
                      child: _cache[cur.code] == null
                          ? const SizedBox.expand()
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(14, 24, 14, 26),
                              child: RawImage(
                                image: _cache[cur.code],
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.none,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.x2),
          // 分布直方图 + 统计
          SizedBox(
            height: 46,
            child: Row(
              children: [
                Expanded(
                  child: SpringValue(
                    key: ValueKey(cur.code),
                    value: 1,
                    from: 0,
                    spring: NSpring.gauge,
                    builder: (_, t, _) => CustomPaint(painter: _HistPainter(p, st.hist, t), size: Size.infinite),
                  ),
                ),
                const SizedBox(width: Gap.x3),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('|w|max ${st.maxAbs.toStringAsFixed(3)}', style: din(10.5, p.ink)),
                    const SizedBox(height: 3),
                    Text('≈0  ${fmtPct(st.sparsity, 1)}', style: din(10.5, p.ink2)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.x3),
          // 缩略图选择
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gap.x2),
              itemBuilder: (_, i) {
                final t = list[i];
                final on = i == _sel;
                return Semantics(
                  button: true,
                  selected: on,
                  label: t.name,
                  child: Pressable(
                    onTap: () => setState(() => _sel = i),
                    scale: .92,
                    child: SpringValue(
                      value: on ? 1 : 0,
                      spring: NSpring.wobble,
                      builder: (_, v, child) => Transform.translate(offset: Offset(0, -3 * v), child: child),
                      child: Container(
                        width: 64,
                        padding: const EdgeInsets.all(4),
                        decoration: ShapeDecoration(
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: on ? p.explore.glow.withValues(alpha: .8) : p.glassEdge, width: on ? 1.2 : .6),
                          ),
                          color: p.well,
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: _cache[t.code] == null
                                    ? const SizedBox.expand()
                                    : RawImage(
                                        image: _cache[t.code],
                                        fit: BoxFit.cover,
                                        filterQuality: FilterQuality.none,
                                        width: double.infinity,
                                      ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              t.code,
                              style: din(8, on ? p.explore.line : p.ink3, ls: .3),
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HistPainter extends CustomPainter {
  _HistPainter(this.p, this.hist, this.t);
  final NeuralPalette p;
  final List<int> hist;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final mx = math.max(1, hist.reduce(math.max));
    final bw = size.width / hist.length;
    for (var i = 0; i < hist.length; i++) {
      final v = hist[i] / mx;
      final k = seg(t, (i - 16).abs() / 16 * .4, .6 + (i - 16).abs() / 16 * .4);
      final bh = (size.height - 2) * math.sqrt(v) * k;
      final s = i < hist.length / 2 ? p.explore : p.neural;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(i * bw + .6, size.height - bh, bw - 1.2, bh), const Radius.circular(1.5)),
        Paint()..color = (p.isDark ? s.glow : s.line).withValues(alpha: .35 + .65 * v),
      );
    }
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      Paint()
        ..color = p.ink3
        ..strokeWidth = .8,
    );
  }

  @override
  bool shouldRepaint(_HistPainter o) => o.t != t || o.hist != hist || o.p != p;
}

// MARK: - 网络结构与配置

class ArchitecturePanel extends StatelessWidget {
  const ArchitecturePanel({super.key, required this.layers, required this.weights, required this.amie, required this.observation});
  final List<LayerParamSpec> layers;
  final AmieFoundationWeights? weights;
  final AmieHybridRanker? amie;
  final PredictionObservation? observation;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final w = weights;
    final total = layers.fold<int>(0, (a, l) => a + l.params);
    final palette = [p.neural, p.explore, p.bayes, p.memory, p.alert, p.neutral, p.bayes, p.explore];
    final tau = observation?.utilityDecision?.abstainThreshold;

    return InstrumentPanel(
      accent: p.neural,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.chip,
            title: '网络结构与配置',
            signal: p.neural,
            trailing: ReadoutChip(text: fmtInt(w?.totalParams ?? total), signal: p.neural, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          // 参数账本条：每层宽度 ∝ 参数量
          if (layers.isNotEmpty)
            SizedBox(
              height: 14,
              child: RevealBuilder(
                spring: NSpring.make(110, .8),
                builder: (_, t) => CustomPaint(
                  painter: _LedgerPainter(p, [
                    for (var i = 0; i < layers.length; i++)
                      (layers[i].params / math.max(1, total), palette[i % palette.length], layers[i].trainable),
                  ], t),
                ),
              ),
            ),
          const SizedBox(height: Gap.x3),
          for (var i = 0; i < layers.length; i++)
            _LayerRow(layer: layers[i], signal: palette[i % palette.length], share: layers[i].params / math.max(1, total)),
          if (w != null) ...[
            const SizedBox(height: Gap.x3),
            Container(height: .6, color: p.gridStrong),
            const SizedBox(height: Gap.x3),
            // 结构超参矩阵
            _Matrix(
              cells: [
                ('d_model', '${w.dModel}', p.neural),
                ('heads', '${w.nHeads}', p.explore),
                ('head_dim', '${w.headDim}', p.explore),
                ('ffn', '${w.ffDim}', p.neural),
                ('loops T', '${w.nLoops}', p.bayes),
                ('stations', '${w.nStations}', p.memory),
                ('same-line', w.sameLineScale.toStringAsFixed(2), p.neutral),
                ('τ_repeat', math.exp(w.repeatLogTemp).toStringAsFixed(2), p.bayes),
                ('gate b', w.gateHB.toStringAsFixed(2), p.bayes),
              ],
            ),
            const SizedBox(height: Gap.x3),
            // 开关位：真实配置旗标
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Flag(on: w.useUserLatent, label: 'z_user', signal: p.explore),
                _Flag(on: w.useRepeatExplore, label: 'REPEAT/EXPLORE', signal: p.bayes),
                _Flag(on: w.jepaPretrained, label: 'JEPA 预训练', signal: p.neural),
                _Flag(on: true, label: 'BACKPROP 0', signal: p.bayes),
                _Flag(on: true, label: 'AOT · DART', signal: p.neutral),
              ],
            ),
          ],
          const SizedBox(height: Gap.x3),
          Container(height: .6, color: p.gridStrong),
          const SizedBox(height: Gap.x3),
          // 决策门槛：来自 amie_fast_path.dart 的真实常数 + 本次弃权阈值
          Row(
            children: [
              Expanded(
                child: _Threshold(glyph: NG.bolt, label: '早退 p̂', value: '≥ 0.86', signal: p.bayes),
              ),
              Expanded(
                child: _Threshold(glyph: NG.curve, label: '早退 H', value: '≤ 0.55', signal: p.bayes),
              ),
              Expanded(
                child: _Threshold(glyph: G.repeat, label: '历史', value: '≥ 6', signal: p.neutral),
              ),
              Expanded(
                child: _Threshold(glyph: NG.pause, label: '弃权 τ', value: tau == null ? '—' : fmtPct(tau), signal: p.memory),
              ),
            ],
          ),
          if (amie != null) ...[
            const SizedBox(height: Gap.x3),
            Row(
              children: [
                Expanded(
                  child: _Threshold(
                    glyph: NG.memory,
                    label: '历史窗',
                    value: '${amie!.historySize}/${AmieHybridRanker.maxHistory}',
                    signal: p.memory,
                  ),
                ),
                Expanded(
                  child: _Threshold(glyph: NG.chip, label: '已推理', value: fmtInt(amie!.totalPredictions), signal: p.neural),
                ),
                Expanded(
                  child: _Threshold(glyph: G.sync, label: '已访站', value: '${amie!.bayes.visitedIds.length}', signal: p.explore),
                ),
                Expanded(
                  child: _Threshold(glyph: NG.latent, label: 'z 历史', value: '${amie!.zUserNormHistory.length}', signal: p.explore),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LedgerPainter extends CustomPainter {
  _LedgerPainter(this.p, this.parts, this.t);
  final NeuralPalette p;
  final List<(double, Signal, bool)> parts;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(5));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRRect(r, Paint()..color = p.gridStrong.withValues(alpha: .5));
    var x = 0.0;
    for (var i = 0; i < parts.length; i++) {
      final (f, s, trainable) = parts[i];
      final k = seg(t, i / parts.length * .5, .5 + i / parts.length * .5);
      final wseg = math.max(f > 0 ? 2.0 : 0.0, size.width * f) * k;
      final rect = Rect.fromLTWH(x, 0, wseg, size.height);
      canvas.drawRect(rect, Paint()..color = (p.isDark ? s.glow : s.line).withValues(alpha: trainable ? 1 : .78));
      if (trainable) {
        // 可适应层：斜线纹
        canvas.save();
        canvas.clipRect(rect);
        for (var dx = -size.height; dx < wseg; dx += 5) {
          canvas.drawLine(
            Offset(x + dx, size.height),
            Offset(x + dx + size.height, 0),
            Paint()
              ..color = const Color(0x55FFFFFF)
              ..strokeWidth = 1.2,
          );
        }
        canvas.restore();
      }
      x += wseg;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = p.stageTop
          ..strokeWidth = 1.2,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LedgerPainter o) => o.t != t || o.parts != parts || o.p != p;
}

class _LayerRow extends StatelessWidget {
  const _LayerRow({required this.layer, required this.signal, required this.share});
  final LayerParamSpec layer;
  final Signal signal;
  final double share;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 30,
            decoration: BoxDecoration(color: p.isDark ? signal.glow : signal.line, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  layer.name,
                  style: AppText.footnote.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  layer.shapeLabel,
                  style: din(9.5, p.ink3, weight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(fmtInt(layer.params), style: din(12, p.ink)),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlyphIcon(layer.trainable ? G.sync : NG.lock, size: 10, color: layer.trainable ? p.bayes.line : p.ink3),
                  const SizedBox(width: 3),
                  Text('‖·‖ ${layer.l2Norm.toStringAsFixed(1)}', style: din(9.5, p.ink3, weight: FontWeight.w500)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Matrix extends StatelessWidget {
  const _Matrix({required this.cells});
  final List<(String, String, Signal)> cells;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return LayoutBuilder(
      builder: (context, box) {
        final cw = (box.maxWidth - 2 * 6) / 3;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (k, v, s) in cells)
              Container(
                width: cw,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                decoration: ShapeDecoration(
                  shape: squircle(10),
                  color: p.well.withValues(alpha: p.isDark ? .8 : .7),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(k, style: din(9, p.ink3, weight: FontWeight.w600, ls: .5)),
                    const SizedBox(height: 3),
                    Text(v, style: din(16, s.line, ls: -.2)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Flag extends StatelessWidget {
  const _Flag({required this.on, required this.label, required this.signal});
  final bool on;
  final String label;
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = on ? signal : p.neutral;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(
        shape: StadiumBorder(
          side: BorderSide(color: s.glow.withValues(alpha: on ? .45 : .2), width: .7),
        ),
        color: on ? s.soft(p) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? (p.isDark ? s.glow : s.line) : null,
              border: on ? null : Border.all(color: p.ink3, width: 1),
            ),
          ),
          const SizedBox(width: 5),
          Text(label, style: din(9.5, on ? s.line : p.ink3, ls: .4)),
        ],
      ),
    );
  }
}

class _Threshold extends StatelessWidget {
  const _Threshold({required this.glyph, required this.label, required this.value, required this.signal});
  final Glyph glyph;
  final String label, value;
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            GlyphIcon(glyph, size: 11, color: signal.line),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                style: AppText.caption.copyWith(color: p.ink2),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(value, style: din(13.5, p.ink)),
      ],
    );
  }
}

// MARK: - 回放评估（学习曲线面板底部）

class ReplayCompare extends StatelessWidget {
  const ReplayCompare({super.key, required this.amie});
  final AmieHybridRanker amie;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final e = amie.amieEndVsRule;
    final s = amie.amieStartVsRule;
    Widget pair(String label, int learned, int rule, int n) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.caption.copyWith(color: p.ink2)),
          const SizedBox(height: 5),
          _PairBar(a: n == 0 ? 0 : learned / n, b: n == 0 ? 0 : rule / n),
          const SizedBox(height: 4),
          Row(
            children: [
              Text('AMIE $learned', style: din(10.5, p.bayes.line)),
              const Spacer(),
              Text('规则 $rule', style: din(10.5, p.ink3)),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GlyphIcon(G.repeat, size: 12, color: p.neural.line),
            const SizedBox(width: 5),
            Text(
              '回放评估',
              style: AppText.footnote.copyWith(color: p.ink, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text('n=${e.samples}', style: din(10.5, p.ink3)),
            const SizedBox(width: 6),
            ReadoutChip(text: e.enabled ? 'ENABLED' : 'WARMUP', signal: e.enabled ? p.bayes : p.memory, dense: true),
          ],
        ),
        const SizedBox(height: Gap.x2),
        Row(
          children: [
            pair('Top-1', e.learnedFirst, e.ruleFirst, e.samples),
            const SizedBox(width: Gap.x4),
            pair('Top-3', e.learnedThree, e.ruleThree, e.samples),
          ],
        ),
        if (s.samples > 0) ...[
          const SizedBox(height: Gap.x2),
          Text(
            '冷启动 Top-1  AMIE ${s.learnedFirst} / 规则 ${s.ruleFirst} · n=${s.samples}',
            style: din(10, p.ink3, weight: FontWeight.w500),
          ),
        ],
      ],
    );
  }
}

class _PairBar extends StatelessWidget {
  const _PairBar({required this.a, required this.b});
  final double a, b;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: 12,
      child: SpringValue(
        value: 1,
        from: 0,
        spring: NSpring.gauge,
        visibilityGated: true,
        builder: (_, t, _) => CustomPaint(painter: _PairPainter(p, a * t, b * t)),
      ),
    );
  }
}

class _PairPainter extends CustomPainter {
  _PairPainter(this.p, this.a, this.b);
  final NeuralPalette p;
  final double a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height / 2 - 1;
    final r = Radius.circular(h / 2);
    for (final (y, v, c) in [(0.0, a, p.isDark ? p.bayes.glow : p.bayes.line), (h + 2, b, p.neutral.line.withValues(alpha: .6))]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, y, size.width, h), r),
        Paint()..color = p.gridStrong.withValues(alpha: .5),
      );
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, y, size.width * v.clamp(0.0, 1.04), h), r), Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(_PairPainter o) => o.a != a || o.b != b || o.p != p;
}
