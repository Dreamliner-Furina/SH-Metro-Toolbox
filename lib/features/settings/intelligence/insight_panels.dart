// 观测台的其余面板：个人模型、运行遥测、学习曲线、路网投影、事件时间线、模型规格。
// 原则：能画就不写；一个面板只有一个主图，读数用 DIN，标签用图标。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_hybrid_ranker.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../data/network/metro_network.dart';
import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import 'inference_theatre.dart' show MapProjection;
import 'model_panels.dart' show ReplayCompare;
import 'neural_theme.dart';

// MARK: - 个人模型：z_user 极坐标雷达 + 专家权重环 + 三项计数

class PersonalModelPanel extends StatelessWidget {
  const PersonalModelPanel({super.key, required this.amie, required this.observation});
  final AmieHybridRanker? amie;
  final PredictionObservation? observation;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final a = amie;
    final z = observation?.zUserHead8.isNotEmpty == true ? observation!.zUserHead8 : (a?.lastZUserHead8 ?? const <double>[]);
    final wb = observation?.bayesWeight ?? a?.wBayes ?? .3;
    final wn = observation?.neuralWeight ?? a?.wNeural ?? .7;
    final share = wb / math.max(1e-6, wb + wn);
    final zNorm = observation?.zUserNorm ?? a?.lastZUserNorm ?? 0;

    return InstrumentPanel(
      accent: p.explore,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.latent,
            title: '个人模型',
            signal: p.explore,
            trailing: ReadoutChip(glyph: NG.lock, text: '0-GRAD', signal: p.bayes, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          SizedBox(
            height: 168,
            child: Row(
              children: [
                Expanded(
                  flex: 11,
                  child: RevealBuilder(
                    builder: (_, t) => CustomPaint(painter: _PolarPainter(p, z, t), size: Size.infinite),
                  ),
                ),
                const SizedBox(width: Gap.x2),
                Expanded(
                  flex: 9,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 104,
                        child: RevealBuilder(
                          builder: (_, t) => CustomPaint(
                            painter: _DonutPainter(p, share * t + .5 * (1 - t)),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(fmtPct(1 - share), style: din(19, p.ink, ls: -.4)),
                                  Text('NEURAL', style: din(8.5, p.neural.line, ls: 1)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _Dot(p.bayes),
                          Text(' ${fmtPct(share)}', style: din(10.5, p.ink2)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              Expanded(child: _Stat(glyph: NG.latent, value: zNorm.toStringAsFixed(3), caption: '‖z‖', signal: p.explore)),
              Expanded(child: _Stat(glyph: G.sync, value: fmtInt(a?.bayes.bayesUpdates ?? 0), caption: '后验更新', signal: p.bayes)),
              Expanded(
                child: _Stat(
                  glyph: NG.drift,
                  value: '${a?.bayes.driftEvents ?? 0}',
                  caption: '漂移',
                  signal: (a?.bayes.driftEvents ?? 0) > 0 ? p.alert : p.neutral,
                ),
              ),
            ],
          ),
          if (a != null) ...[
            const SizedBox(height: Gap.x3),
            Row(
              children: [
                Expanded(
                  child: _Stat(
                    glyph: G.sparkle,
                    value: a.onlineRsiActive ? 'ON' : 'READY',
                    caption: '端侧 RSI',
                    signal: a.onlineRsiActive ? p.bayes : p.neutral,
                  ),
                ),
                Expanded(
                  child: _Stat(
                    glyph: NG.latent,
                    value: a.onlineBeta.toStringAsFixed(2),
                    caption: '校准 β',
                    signal: p.neural,
                  ),
                ),
                Expanded(
                  child: _Stat(
                    glyph: NG.drift,
                    value: a.surprisalCusum.toStringAsFixed(2),
                    caption: 'CUSUM',
                    signal: a.surprisalCusum > 2.2 ? p.alert : p.neutral,
                  ),
                ),
              ],
            ),
          ],
          if ((a?.zUserNormHistory.length ?? 0) > 1) ...[
            const SizedBox(height: Gap.x3),
            Sparkline(values: a!.zUserNormHistory, signal: p.explore, height: 34),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.s);
  final Signal s;
  @override
  Widget build(BuildContext context) => Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(shape: BoxShape.circle, color: context.np.isDark ? s.glow : s.line),
      );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.glyph, required this.value, required this.caption, required this.signal});
  final Glyph glyph;
  final String value, caption;
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          GlyphIcon(glyph, size: 12, color: signal.line),
          const SizedBox(width: 4),
          Flexible(child: Text(caption, style: AppText.caption.copyWith(color: p.ink2), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 3),
        Text(value, style: din(18, p.ink, ls: -.3)),
      ],
    );
  }
}

class _PolarPainter extends CustomPainter {
  _PolarPainter(this.p, this.z, this.t);
  final NeuralPalette p;
  final List<double> z;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 10;
    const n = 8;
    Offset at(int i, double k) {
      final a = -math.pi / 2 + math.pi * 2 * i / n;
      return c + Offset(math.cos(a), math.sin(a)) * (r * k);
    }

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = p.gridStrong;
    for (final k in [.25, .5, .75, 1.0]) {
      final path = Path()..moveTo(at(0, k).dx, at(0, k).dy);
      for (var i = 1; i <= n; i++) {
        path.lineTo(at(i % n, k).dx, at(i % n, k).dy);
      }
      canvas.drawPath(path, ring);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(c, at(i, 1), ring);
      _axisLabel(canvas, 'z${i + 1}', at(i, 1.13));
    }
    if (z.isEmpty) {
      canvas.drawCircle(c, 3, Paint()..color = p.ink3);
      return;
    }
    // 有符号分量 → 以 0.5 为原点的半径（负值向内），保留方向信息。
    final maxAbs = z.fold<double>(1e-6, (m, v) => math.max(m, v.abs()));
    final path = Path();
    final pts = <Offset>[];
    for (var i = 0; i < n; i++) {
      final v = i < z.length ? z[i] / maxAbs : 0.0;
      final k = (.5 + .5 * v).clamp(.05, 1.0) * t;
      final pt = at(i, k);
      pts.add(pt);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()
      ..shader = ui.Gradient.radial(c, r, [p.explore.glow.withValues(alpha: p.isDark ? .10 : .06), p.explore.glow.withValues(alpha: p.isDark ? .34 : .22)]));
    canvas.drawPath(path, p.glowPaint(p.explore.glow, 4, .5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round
      ..color = p.isDark ? p.explore.glow : p.explore.line);
    for (var i = 0; i < pts.length; i++) {
      final neg = i < z.length && z[i] < 0;
      canvas.drawCircle(pts[i], 2.6, Paint()..color = neg ? p.stageTop : (p.isDark ? p.explore.glow : p.explore.line));
      if (neg) {
        canvas.drawCircle(pts[i], 2.6, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = p.isDark ? p.explore.glow : p.explore.line);
      }
    }
  }

  void _axisLabel(Canvas canvas, String s, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: AppText.num(8.5, weight: FontWeight.w500).copyWith(color: p.ink3)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_PolarPainter o) => o.t != t || o.z != z || o.p != p;
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.p, this.bayesShare);
  final NeuralPalette p;
  final double bayesShare;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 7;
    final rect = Rect.fromCircle(center: c, radius: r);
    const gap = .06;
    final b = math.pi * 2 * bayesShare.clamp(0.0, 1.0);
    void arc(double start, double sweep, Signal s) {
      if (sweep <= gap) return;
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, p.glowPaint(s.glow, 4, .5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9);
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..color = p.isDark ? s.glow : s.line);
    }

    arc(-math.pi / 2, b, p.bayes);
    arc(-math.pi / 2 + b, math.pi * 2 - b, p.neural);
    // 内圈刻度
    for (var i = 0; i < 40; i++) {
      final a = math.pi * 2 * i / 40;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (r - 10), c + d * (r - (i % 10 == 0 ? 14 : 12)), Paint()
        ..color = p.gridStrong
        ..strokeWidth = .7);
    }
  }

  @override
  bool shouldRepaint(_DonutPainter o) => o.bayesShare != bayesShare || o.p != p;
}

// MARK: - 运行遥测：延迟走势 + 早退率 / 弃权率量规 + 净效用

class TelemetryPanel extends StatelessWidget {
  const TelemetryPanel({super.key, required this.telemetry, required this.amie, required this.adaptMicros});
  final NeuralTelemetryBus telemetry;
  final AmieHybridRanker? amie;
  final int adaptMicros;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final a = amie;
    final lat = telemetry.inferenceMicros;
    final last = telemetry.lastInferenceMicros;
    final avg = telemetry.avgInferenceMicros;
    final sampled = (a?.totalPredictions ?? 0) > 0;
    final util = a?.cumulativeUtility ?? 0;
    final ms = (last ?? 0) >= 10000;

    return InstrumentPanel(
      accent: p.neural,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.pulse,
            title: '运行遥测',
            signal: p.neural,
            trailing: ReadoutChip(glyph: NG.chip, text: '${fmtInt(telemetry.totalInferences)} 次', signal: p.neutral, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          // 延迟主图
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              GlyphIcon(NG.bolt, size: 16, color: p.neural.line),
              const SizedBox(width: 4),
              TweenNumber(
                value: (last ?? 0) / (ms ? 1000 : 1),
                format: (v) => last == null ? '—' : v.toStringAsFixed(ms ? 2 : 0),
                style: din(30, p.ink, ls: -.8),
              ),
              Padding(padding: const EdgeInsets.only(bottom: 4, left: 3), child: Text(ms ? 'ms' : 'µs', style: din(12, p.ink2))),
              const Spacer(),
              if (avg != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('x̄ ${fmtMicros(avg.round())}', style: din(11.5, p.ink2)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Sparkline(values: [for (final v in lat) v.toDouble()], signal: p.neural, height: 44),
          const SizedBox(height: Gap.x4),
          Row(
            children: [
              _GaugeCell(value: sampled ? a!.fastExitRate : 0, glyph: NG.bolt, caption: '快速早退', signal: p.bayes, empty: !sampled),
              _GaugeCell(value: sampled ? a!.abstainRate : 0, glyph: NG.pause, caption: '主动弃权', signal: p.memory, empty: !sampled),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: 64,
                      child: Center(
                        child: Text(
                          sampled ? '${util >= 0 ? '+' : ''}${util.toStringAsFixed(1)}' : '—',
                          style: din(22, util >= 0 ? p.bayes.line : p.alert.line, ls: -.4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _Caption(glyph: NG.verdict, text: '净效用', signal: p.neural),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x3),
          Container(height: .6, color: p.gridStrong),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              _Caption(glyph: G.sync, text: '端侧适应', signal: p.explore),
              const Spacer(),
              Text(adaptMicros > 0 ? '${(adaptMicros / 1000).toStringAsFixed(2)} ms' : '—', style: din(13, p.ink)),
              const SizedBox(width: Gap.x4),
              _Caption(glyph: NG.curve, text: 'EMA NLL', signal: p.neural),
              const SizedBox(width: 6),
              Text((a != null && a.bayes.bayesUpdates > 0) ? a.bayes.emaNll.toStringAsFixed(3) : '—', style: din(13, p.ink)),
            ],
          ),
        ],
      ),
    );
  }
}

class _GaugeCell extends StatelessWidget {
  const _GaugeCell({required this.value, required this.glyph, required this.caption, required this.signal, required this.empty});
  final double value;
  final Glyph glyph;
  final String caption;
  final Signal signal;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Expanded(
      child: Column(
        children: [
          RingGauge(
            value: value,
            signal: signal,
            size: 64,
            child: Text(empty ? '—' : fmtPct(value), style: din(13, p.ink)),
          ),
          const SizedBox(height: 4),
          _Caption(glyph: glyph, text: caption, signal: signal),
        ],
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.glyph, required this.text, required this.signal});
  final Glyph glyph;
  final String text;
  final Signal signal;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlyphIcon(glyph, size: 11, color: signal.line),
        const SizedBox(width: 3),
        Text(text, style: AppText.caption.copyWith(color: p.ink2)),
      ],
    );
  }
}

// MARK: - 学习曲线：NLL（面积）+ 滚动命中率（线）+ 漂移刻度

class LearningCurvePanel extends StatelessWidget {
  const LearningCurvePanel({super.key, required this.curve, this.amie});
  final List<LearningCurvePoint> curve;
  final AmieHybridRanker? amie;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final pts = curve.length > 90 ? curve.sublist(curve.length - 90) : curve;
    final hit = pts.isEmpty ? 0.0 : pts.where((e) => e.v3Hit).length / pts.length;
    final rule = pts.isEmpty ? 0.0 : pts.where((e) => e.ruleHit).length / pts.length;
    final gain = hit - rule;
    return InstrumentPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.curve,
            title: '学习曲线',
            signal: p.bayes,
            trailing: pts.isEmpty ? null : ReadoutChip(text: '${gain >= 0 ? '+' : ''}${(gain * 100).toStringAsFixed(1)} pt', signal: gain >= 0 ? p.bayes : p.memory, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          SizedBox(
            height: 150,
            child: pts.length < 2
                ? Center(child: GlyphIcon(NG.curve, size: 30, color: p.ink3.withValues(alpha: .5)))
                : RevealBuilder(
                    duration: const Duration(milliseconds: 1300),
                    builder: (_, t) => CustomPaint(painter: _CurvePainter(p, pts, t), size: Size.infinite),
                  ),
          ),
          if (pts.length >= 2) ...[
            const SizedBox(height: Gap.x2),
            Row(
              children: [
                _Legend(s: p.neural, text: 'NLL ${pts.last.loss.toStringAsFixed(2)}'),
                const SizedBox(width: Gap.x3),
                _Legend(s: p.bayes, text: 'AMIE ${fmtPct(hit, 1)}'),
                const SizedBox(width: Gap.x3),
                _Legend(s: p.neutral, text: '规则 ${fmtPct(rule, 1)}', dashed: true),
              ],
            ),
          ],
          if (amie != null) ...[
            const SizedBox(height: Gap.x3),
            Container(height: .6, color: p.gridStrong),
            const SizedBox(height: Gap.x3),
            ReplayCompare(amie: amie!),
          ],
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.s, required this.text, this.dashed = false});
  final Signal s;
  final String text;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 12, height: dashed ? 1.5 : 3, decoration: BoxDecoration(color: p.isDark ? s.glow : s.line, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(text, style: din(10.5, p.ink2)),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.p, this.pts, this.t);
  final NeuralPalette p;
  final List<LearningCurvePoint> pts;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height - 4;
    for (var k = 0; k <= 4; k++) {
      final y = h * k / 4;
      canvas.drawLine(Offset(0, y), Offset(w, y), Paint()
        ..color = p.grid
        ..strokeWidth = .6);
    }
    final n = pts.length;
    double x(int i) => w * i / (n - 1);
    final maxL = pts.fold<double>(1e-6, (m, e) => math.max(m, e.loss));

    // 滚动 12 步命中率
    List<double> rolling(bool Function(LearningCurvePoint) f) {
      final out = <double>[];
      for (var i = 0; i < n; i++) {
        final from = math.max(0, i - 11);
        var c = 0;
        for (var j = from; j <= i; j++) {
          if (f(pts[j])) c++;
        }
        out.add(c / (i - from + 1));
      }
      return out;
    }

    final amie = rolling((e) => e.v3Hit);
    final rule = rolling((e) => e.ruleHit);

    Path smooth(List<double> ys) {
      final path = Path()..moveTo(x(0), ys[0]);
      for (var i = 1; i < n; i++) {
        final mx = (x(i - 1) + x(i)) / 2;
        path.cubicTo(mx, ys[i - 1], mx, ys[i], x(i), ys[i]);
      }
      return path;
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, -6, w * t, size.height + 12));

    // NLL 面积
    final lossY = [for (final e in pts) h - (h - 8) * (e.loss / maxL)];
    final lossPath = smooth(lossY);
    final fill = Path.from(lossPath)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(fill, Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), [p.neural.glow.withValues(alpha: p.isDark ? .26 : .14), p.neural.glow.withValues(alpha: 0)]));
    canvas.drawPath(lossPath, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = (p.isDark ? p.neural.glow : p.neural.line).withValues(alpha: .85));

    // 规则基线（虚线感：细 + 低透明）
    canvas.drawPath(smooth([for (final v in rule) h - (h - 8) * v]), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = p.neutral.line.withValues(alpha: .55));
    // AMIE 命中率
    final amiePath = smooth([for (final v in amie) h - (h - 8) * v]);
    canvas.drawPath(amiePath, p.glowPaint(p.bayes.glow, 4, .6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
    canvas.drawPath(amiePath, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = p.isDark ? p.bayes.glow : p.bayes.line);

    // 漂移刻度
    for (var i = 0; i < n; i++) {
      if (!pts[i].isDrift) continue;
      canvas.drawLine(Offset(x(i), h), Offset(x(i), h - 10), Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = p.alert.line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CurvePainter o) => o.t != t || o.pts != pts || o.p != p;
}

// MARK: - 路网投影：候选站以弧线从起点射出，粗细 = 最终概率；雷达扫描只在前台运行

class NetworkProjectionPanel extends StatefulWidget {
  const NetworkProjectionPanel({super.key, required this.fullMap, required this.observation, required this.visited, required this.active});
  final MetroFullMapNetwork fullMap;
  final PredictionObservation? observation;
  final Set<String> visited;
  final bool active;

  @override
  State<NetworkProjectionPanel> createState() => _NetworkProjectionPanelState();
}

class _NetworkProjectionPanelState extends State<NetworkProjectionPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 5));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant NetworkProjectionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.active && !context.reduceMotion && widget.observation != null;
    if (run && !_sweep.isAnimating) _sweep.repeat();
    if (!run && _sweep.isAnimating) _sweep.stop();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = widget.observation;
    return InstrumentPanel(
      accent: p.neural,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            glyph: NG.network,
            title: '路网投影',
            signal: p.neural,
            trailing: ReadoutChip(glyph: G.dot, text: '${widget.visited.length} 站', signal: p.memory, dense: true),
          ),
          const SizedBox(height: Gap.x3),
          AspectRatio(
            aspectRatio: 1.05,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.well.withValues(alpha: p.isDark ? .7 : .55), border: Border.all(color: p.glassEdge, width: .6), borderRadius: BorderRadius.circular(16)),
                child: RepaintBoundary(
                  child: RevealBuilder(
                    duration: const Duration(milliseconds: 1400),
                    builder: (_, t) => AnimatedBuilder(
                      animation: _sweep,
                      builder: (_, _) => CustomPaint(
                        painter: _ProjectionPainter(p, widget.fullMap, o, widget.visited, t, _sweep.value),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              _Legend(s: p.neural, text: '起点'),
              const SizedBox(width: Gap.x3),
              _Legend(s: p.bayes, text: '常去'),
              const SizedBox(width: Gap.x3),
              _Legend(s: p.explore, text: '新站'),
              const SizedBox(width: Gap.x3),
              _Legend(s: p.memory, text: '足迹'),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProjectionPainter extends CustomPainter {
  _ProjectionPainter(this.p, this.map, this.o, this.visited, this.t, this.sweep);
  final NeuralPalette p;
  final MetroFullMapNetwork map;
  final PredictionObservation? o;
  final Set<String> visited;
  final double t, sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final proj = MapProjection(map, Rect.fromLTWH(14, 14, size.width - 28, size.height - 28));
    final origin = o?.originName == null ? null : proj.stationPoint(o!.originName!);
    paintFadedGrid(canvas, size, p, focus: origin);
    if (!proj.valid) return;

    for (final line in map.lines) {
      canvas.drawPath(proj.linePath(line), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = lineColorOf(line.hexColor).withValues(alpha: (p.isDark ? .42 : .45) * seg(t, 0, .5)));
    }
    final vk = seg(t, .3, .7);
    for (final name in visited) {
      final pt = proj.stationPoint(name);
      if (pt == null) continue;
      canvas.drawCircle(pt, 2.2 * vk, Paint()..color = (p.isDark ? p.memory.glow : p.memory.line).withValues(alpha: .85));
    }
    final obs = o;
    if (obs == null || origin == null) return;

    // 雷达扫描扇面
    const radius = 90.0;
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(sweep * math.pi * 2);
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: radius),
      -.7,
      .7,
      true,
      Paint()
        ..blendMode = p.glowBlend
        ..shader = ui.Gradient.sweep(Offset.zero, [p.neural.glow.withValues(alpha: 0), p.neural.glow.withValues(alpha: p.isDark ? .22 : .14)], const [0, 1], TileMode.clamp, -.7, 0),
    );
    canvas.restore();
    for (final r in [30.0, 60.0, 90.0]) {
      canvas.drawCircle(origin, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6
        ..color = p.neural.glow.withValues(alpha: p.isDark ? .22 : .2));
    }

    // 候选弧
    final cands = obs.candidates.take(5).toList();
    final maxP = cands.isEmpty ? 1.0 : math.max(1e-6, cands.first.pFinal);
    for (var i = cands.length - 1; i >= 0; i--) {
      final c = cands[i];
      final pt = proj.stationPoint(c.stationName);
      if (pt == null) continue;
      final k = seg(t, .45 + i * .06, .9 + i * .02);
      final s = c.isUnseen ? p.explore : p.bayes;
      final wgt = c.pFinal / maxP;
      final mid = Offset.lerp(origin, pt, .5)!;
      final normal = Offset(-(pt.dy - origin.dy), pt.dx - origin.dx);
      final len = math.max(1.0, normal.distance);
      final ctrl = mid + normal / len * math.min(60.0, (pt - origin).distance * .35);
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, pt.dx, pt.dy);
      final m = path.computeMetrics().first;
      final part = m.extractPath(0, m.length * k);
      canvas.drawPath(part, p.glowPaint(s.glow, 3, .5 * wgt)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + 3 * wgt);
      canvas.drawPath(part, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8 + 2.2 * wgt
        ..strokeCap = StrokeCap.round
        ..color = (p.isDark ? s.glow : s.line).withValues(alpha: .45 + .55 * wgt));
      if (k >= 1) {
        canvas.drawCircle(pt, 5 + 5 * wgt, p.glowPaint(s.glow, 5, .6));
        canvas.drawCircle(pt, 3 + 1.5 * wgt, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : s.line);
        if (i < 3) _tag(canvas, '${c.stationName} ${fmtPct(c.pFinal)}', pt, i == 0 ? p.ink : p.ink2, size);
      }
    }
    canvas.drawCircle(origin, 10, p.glowPaint(p.neural.glow, 7, .9));
    canvas.drawCircle(origin, 4.5, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : p.neural.line);
    canvas.drawCircle(origin, 7, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = p.neural.glow);
  }

  void _tag(Canvas canvas, String s, Offset at, Color color, Size size) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color, fontFamily: AppFonts.fallback.first, fontFamilyFallback: AppFonts.fallback)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 130);
    var pos = at + const Offset(8, -7);
    if (pos.dx + tp.width > size.width - 6) pos = at - Offset(tp.width + 8, 7);
    final bg = RRect.fromRectAndRadius(Rect.fromLTWH(pos.dx - 4, pos.dy - 2, tp.width + 8, tp.height + 4), const Radius.circular(6));
    canvas.drawRRect(bg, Paint()..color = p.stageTop.withValues(alpha: p.isDark ? .78 : .86));
    canvas.drawRRect(bg, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .5
      ..color = p.glassEdge);
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(_ProjectionPainter o2) => o2.t != t || o2.sweep != sweep || o2.o != o || o2.p != p || o2.visited.length != visited.length;
}

// MARK: - 事件时间线

class EventTimeline extends StatelessWidget {
  const EventTimeline({super.key, required this.events});
  final List<NeuralEvent> events;

  Signal _signal(NeuralEventKind k, NeuralPalette p) => switch (k) {
        NeuralEventKind.load => p.explore,
        NeuralEventKind.infer => p.neural,
        NeuralEventKind.train || NeuralEventKind.adapt => p.bayes,
        NeuralEventKind.eval => p.neural,
        NeuralEventKind.drift => p.alert,
        NeuralEventKind.fallback => p.memory,
        NeuralEventKind.control => p.neutral,
      };

  Glyph _glyph(NeuralEventKind k) => switch (k) {
        NeuralEventKind.load => NG.chip,
        NeuralEventKind.infer => NG.bolt,
        NeuralEventKind.train || NeuralEventKind.adapt => G.sync,
        NeuralEventKind.eval => NG.curve,
        NeuralEventKind.drift => NG.drift,
        NeuralEventKind.fallback => NG.bypass,
        NeuralEventKind.control => NG.sliders,
      };

  String _clock(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final list = events.take(8).toList();
    return InstrumentPanel(
      padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x4, Gap.x4, Gap.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(glyph: NG.stream, title: '事件', signal: p.neutral, trailing: Text('${events.length}', style: din(12, p.ink3))),
          const SizedBox(height: Gap.x3),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.x4),
              child: Center(child: GlyphIcon(NG.stream, size: 26, color: p.ink3.withValues(alpha: .5))),
            )
          else
            for (var i = 0; i < list.length; i++)
              _EventRow(
                event: list[i],
                signal: _signal(list[i].kind, p),
                glyph: _glyph(list[i].kind),
                clock: _clock(list[i].timestampMs),
                last: i == list.length - 1,
                index: i,
              ),
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.signal, required this.glyph, required this.clock, required this.last, required this.index});
  final NeuralEvent event;
  final Signal signal;
  final Glyph glyph;
  final String clock;
  final bool last;
  final int index;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 26,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(shape: const CircleBorder(), color: signal.soft(p, 1.2)),
                  child: GlyphIcon(glyph, size: 12, color: signal.line),
                ),
                if (!last) Expanded(child: Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 3), color: p.gridStrong)),
              ],
            ),
          ),
          const SizedBox(width: Gap.x2),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : Gap.x3, top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(event.title, style: AppText.footnote.copyWith(color: p.ink, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 1),
                  Text(event.detail, style: din(9.5, p.ink3, weight: FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
          const SizedBox(width: Gap.x2),
          Padding(padding: const EdgeInsets.only(top: 3), child: Text(clock, style: din(10, p.ink3, weight: FontWeight.w500))),
        ],
      ),
    );
  }
}

// MARK: - 模型规格

class SpecGrid extends StatelessWidget {
  const SpecGrid({super.key, required this.items});
  final List<(Glyph, String, String)> items;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - Gap.x2) / 2;
      return Wrap(
        spacing: Gap.x2,
        runSpacing: Gap.x2,
        children: [
          for (final (g, k, v) in items)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: ShapeDecoration(
                shape: squircle(Radii.chip),
                color: p.well.withValues(alpha: p.isDark ? .8 : .7),
              ),
              child: Row(
                children: [
                  GlyphIcon(g, size: 14, color: p.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(k, style: AppText.caption.copyWith(color: p.ink2), maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(v, style: din(13, p.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}
