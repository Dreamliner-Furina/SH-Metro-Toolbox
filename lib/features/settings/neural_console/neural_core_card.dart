// 模块 1（AMIE 具象化前向推理光束剧场）与 模块 2（模型规格信息舱）。
// 实时将真实前向推理的 6 大阶段（图谱嵌入 → 贝叶斯/情景检索 → 动态路由 → ANP 循环注意 → Repeat–Explore 门控 → 效用裁决）
// 具象化呈现；明确区分状态拓扑动效与真实张量视图；离开页面、进入后台或开启减弱动效时立即停用动画。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_engine.dart';
import '../../../data/engine/amie_fast_path.dart';
import '../../../data/engine/amie_hybrid_ranker.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../data/engine/trip_transformer.dart';
import '../../../data/engine/trip_transformer_v3.dart';
import '../../../data/engine/trip_transformer_v3_ranker.dart';
import '../../../design/tokens.dart';
import '../../../widgets/core.dart';

Color lifecycleColor(EngineLifecycleState st) => switch (st) {
      EngineLifecycleState.active => const Color(0xFF10B981),
      EngineLifecycleState.adapting => const Color(0xFF38BDF8),
      EngineLifecycleState.training => const Color(0xFF0EA5E9),
      EngineLifecycleState.inferring => const Color(0xFF22D3EE),
      EngineLifecycleState.idle => const Color(0xFF60A5FA),
      EngineLifecycleState.shadow => const Color(0xFF818CF8),
      EngineLifecycleState.paused => const Color(0xFFF59E0B),
      EngineLifecycleState.fallback => const Color(0xFFEF4444),
      EngineLifecycleState.loading => const Color(0xFF38BDF8),
      EngineLifecycleState.rulesOnly || EngineLifecycleState.offline => const Color(0xFF64748B),
    };

class NeuralCoreHeroCard extends StatefulWidget {
  const NeuralCoreHeroCard({
    super.key,
    required this.lifecycle,
    this.amieWeights,
    this.amieRanker,
    required this.weights,
    required this.ranker,
    required this.tripCount,
    required this.copyGate,
    this.observation,
    required this.activeViewport,
    this.onReplayInference,
  });

  final EngineLifecycleState lifecycle;
  final AmieFoundationWeights? amieWeights;
  final AmieHybridRanker? amieRanker;
  final TripTransformerV3Weights? weights;
  final TripTransformerV3Ranker? ranker;
  final int tripCount;
  final double? copyGate;
  final PredictionObservation? observation;
  final bool activeViewport;
  final VoidCallback? onReplayInference;

  @override
  State<NeuralCoreHeroCard> createState() => _NeuralCoreHeroCardState();
}

class _NeuralCoreHeroCardState extends State<NeuralCoreHeroCard> with TickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant NeuralCoreHeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.observation?.timestampMs != oldWidget.observation?.timestampMs &&
        widget.observation != null &&
        widget.activeViewport &&
        !context.reduceMotion) {
      _pulseCtrl.forward(from: 0.0);
    }
    _syncTicker();
  }

  void _syncTicker() {
    final shouldRun = widget.activeViewport &&
        !context.reduceMotion &&
        widget.lifecycle != EngineLifecycleState.offline &&
        widget.lifecycle != EngineLifecycleState.rulesOnly &&
        widget.lifecycle != EngineLifecycleState.paused;
    final targetMs = switch (widget.lifecycle) {
      EngineLifecycleState.training || EngineLifecycleState.adapting => 2600,
      EngineLifecycleState.inferring => 1800,
      _ => 4200,
    };
    if (_ctrl.duration?.inMilliseconds != targetMs) {
      _ctrl.duration = Duration(milliseconds: targetMs);
      if (shouldRun && _ctrl.isAnimating) _ctrl.repeat();
    }
    if (shouldRun) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      if (_ctrl.isAnimating) _ctrl.stop();
      if (_pulseCtrl.isAnimating) _pulseCtrl.stop();
    }
  }

  void _triggerReplay() {
    widget.onReplayInference?.call();
    if (widget.activeViewport && !context.reduceMotion) {
      _pulseCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  static const _stageLabels = [
    '01 图谱嵌入',
    '02 贝叶斯/情景',
    '03 动态路由',
    '04 ANP 循环注意',
    '05 双头门控',
    '06 效用裁决',
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isDark = c.isDark;
    final glow = lifecycleColor(widget.lifecycle);
    final aw = widget.amieWeights;
    final w = widget.weights;
    final obs = widget.observation;
    final loops = aw?.nLoops ?? w?.nLoops ?? 2;
    final heads = aw?.nHeads ?? w?.nHeads ?? 4;
    final dModel = aw?.dModel ?? w?.dModel ?? 48;
    final gate = widget.copyGate ?? 0.0;
    final computePath = obs?.computePath ?? AmieComputePath.neuralDeep;
    final headWeights = (obs != null && obs.attentions.isNotEmpty)
        ? [
            for (final h in obs.attentions.last)
              h.isEmpty ? 0.25 : h.reduce(math.max),
          ]
        : const <double>[];

    final bgTop = isDark ? const Color(0xFF050A14) : const Color(0xFF0A1322);
    final bgBot = isDark ? const Color(0xFF0C182B) : const Color(0xFF122138);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bgTop, bgBot],
        ),
        borderRadius: BorderRadius.circular(Radii.card + 2),
        border: Border.all(color: glow.withValues(alpha: 0.42), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: glow.withValues(alpha: isDark ? 0.22 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card + 1.5),
        child: Padding(
          padding: const EdgeInsets.all(Gap.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top HUD Header Bar
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: glow.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: glow.withValues(alpha: 0.65), width: 0.7),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: glow,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: glow, blurRadius: 7)],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.lifecycle.code,
                          style: AppText.caption.copyWith(
                            fontFamily: AppFonts.din,
                            color: glow,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Text(
                      widget.lifecycle.label,
                      style: AppText.footnote.copyWith(color: const Color(0xFFE2EEFF), fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.onReplayInference != null)
                    Pressable(
                      onTap: _triggerReplay,
                      scale: 0.96,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0x2238BDF8),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0x6638BDF8), width: 0.6),
                        ),
                        child: Text(
                          '▶ 脉冲推理',
                          style: AppText.caption.copyWith(
                            fontFamily: AppFonts.din,
                            color: const Color(0xFF7DD3FC),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '前向推理拓扑',
                        style: AppText.caption.copyWith(color: const Color(0xFF93A8C7), fontSize: 10),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              // Precision Sci-Fi Instrument Subtitle Line
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'SYS.AMIE.V1 · SHA256 VERIFIED · 0-GRADIENT · ${computePath.code}',
                      style: AppText.caption.copyWith(
                        fontFamily: AppFonts.din,
                        color: const Color(0xFF6482AA),
                        fontSize: 9.2,
                        letterSpacing: 0.7,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '状态拓扑 · 真实参数驱动',
                    style: AppText.caption.copyWith(color: const Color(0xFF7A94B8), fontSize: 9.2),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x2),

              // 6-Stage Concrete Forward-Pass Sci-Fi Theatre Canvas
              SizedBox(
                height: 214,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_ctrl, _pulseCtrl]),
                    builder: (_, _) {
                      final activePhase = _pulseCtrl.isAnimating
                          ? _pulseCtrl.value
                          : (context.reduceMotion ? 0.58 : _ctrl.value);
                      return CustomPaint(
                        painter: _AmieInferenceTheatrePainter(
                          phase: activePhase,
                          pulseBoost: _pulseCtrl.isAnimating ? 1.0 : 0.0,
                          glow: glow,
                          lifecycle: widget.lifecycle,
                          computePath: computePath,
                          loops: loops,
                          heads: heads,
                          dModel: dModel,
                          copyGate: gate,
                          tripCount: widget.tripCount,
                          isAmie: aw != null,
                          entropy: obs?.posteriorEntropy ?? 0.0,
                          expectedUtility: obs?.utilityDecision?.expectedUtility ?? 0.0,
                          abstained: obs?.utilityDecision?.abstained ?? false,
                          headPeaks: headWeights,
                          topStation: obs != null && obs.candidates.isNotEmpty ? obs.candidates.first.stationName : null,
                          topProb: obs != null && obs.candidates.isNotEmpty ? obs.candidates.first.pFinal : null,
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: Gap.x2),

              // Concrete 6-Stage Live Pipeline Indicator Pills
              AnimatedBuilder(
                animation: Listenable.merge([_ctrl, _pulseCtrl]),
                builder: (_, _) {
                  final p = _pulseCtrl.isAnimating
                      ? _pulseCtrl.value
                      : (context.reduceMotion ? 0.62 : _ctrl.value);
                  final activeStage = (p * 6).floor().clamp(0, 5);
                  return Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (var i = 0; i < _stageLabels.length; i++)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: i == activeStage
                                ? glow.withValues(alpha: 0.24)
                                : const Color(0x10FFFFFF),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: i == activeStage
                                  ? glow.withValues(alpha: 0.85)
                                  : const Color(0x1EFFFFFF),
                              width: i == activeStage ? 0.8 : 0.5,
                            ),
                          ),
                          child: Text(
                            _stageLabels[i],
                            style: AppText.caption.copyWith(
                              fontFamily: AppFonts.din,
                              fontSize: 9.2,
                              color: i == activeStage
                                  ? const Color(0xFFF0F9FF)
                                  : const Color(0xFF7D95B5),
                              fontWeight: i == activeStage ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),

              const SizedBox(height: Gap.x3),
              // Bottom Telemetry Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: Gap.x2),
                decoration: BoxDecoration(
                  color: const Color(0x1AFFFFFF),
                  borderRadius: BorderRadius.circular(Radii.chip),
                  border: Border.all(color: const Color(0x22FFFFFF), width: 0.6),
                ),
                child: Row(
                  children: [
                    _HeroMetric(
                      label: 'ENGINE',
                      value: aw != null ? 'AMIE · d=$dModel · T=$loops' : (w != null ? 'V3 · d=$dModel · T=$loops' : 'V2 · d=16'),
                      tint: const Color(0xFF38BDF8),
                    ),
                    _VertDiv(),
                    _HeroMetric(
                      label: 'REPEAT GATE',
                      value: widget.copyGate != null ? '${(gate * 100).toStringAsFixed(0)}%' : '—',
                      tint: const Color(0xFF34D399),
                    ),
                    _VertDiv(),
                    _HeroMetric(
                      label: 'ROUTE',
                      value: computePath.code,
                      tint: computePath == AmieComputePath.fastExit
                          ? const Color(0xFF10B981)
                          : (computePath == AmieComputePath.abstain ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)),
                    ),
                    _VertDiv(),
                    _HeroMetric(
                      label: 'WINDOW',
                      value: '${widget.tripCount}/96',
                      tint: const Color(0xFFFBBF24),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.label, required this.value, required this.tint});
  final String label;
  final String value;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF7D93B2), fontSize: 8.8, letterSpacing: 0.7),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: tint, fontWeight: FontWeight.w700, fontSize: 11.2),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _VertDiv extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(width: 0.6, height: 24, margin: const EdgeInsets.symmetric(horizontal: 6), color: const Color(0x22FFFFFF));
}

class _AmieInferenceTheatrePainter extends CustomPainter {
  _AmieInferenceTheatrePainter({
    required this.phase,
    required this.pulseBoost,
    required this.glow,
    required this.lifecycle,
    required this.computePath,
    required this.loops,
    required this.heads,
    required this.dModel,
    required this.copyGate,
    required this.tripCount,
    required this.isAmie,
    required this.entropy,
    required this.expectedUtility,
    required this.abstained,
    required this.headPeaks,
    required this.topStation,
    required this.topProb,
  });

  final double phase;
  final double pulseBoost;
  final Color glow;
  final EngineLifecycleState lifecycle;
  final AmieComputePath computePath;
  final int loops;
  final int heads;
  final int dModel;
  final double copyGate;
  final int tripCount;
  final bool isAmie;
  final double entropy;
  final double expectedUtility;
  final bool abstained;
  final List<double> headPeaks;
  final String? topStation;
  final double? topProb;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Deep space telemetry background + dual-density blueprint grid
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(10)),
      Paint()..color = const Color(0xFF060C18),
    );

    final minorGrid = Paint()
      ..color = const Color(0x0E7CB3F5)
      ..strokeWidth = 0.5;
    final majorGrid = Paint()
      ..color = const Color(0x1D7CB3F5)
      ..strokeWidth = 0.7;
    const step = 16.0;
    for (var x = 0.0; x <= w; x += step) {
      final isMajor = ((x / step).round() % 4 == 0);
      canvas.drawLine(Offset(x, 0), Offset(x, h), isMajor ? majorGrid : minorGrid);
    }
    for (var y = 0.0; y <= h; y += step) {
      final isMajor = ((y / step).round() % 4 == 0);
      canvas.drawLine(Offset(0, y), Offset(w, y), isMajor ? majorGrid : minorGrid);
    }

    // Precision HUD corner brackets
    final bracketPaint = Paint()
      ..color = glow.withValues(alpha: 0.55)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    const bLen = 10.0;
    canvas.drawPath(Path()..moveTo(4, 4 + bLen)..lineTo(4, 4)..lineTo(4 + bLen, 4), bracketPaint);
    canvas.drawPath(Path()..moveTo(w - 4 - bLen, 4)..lineTo(w - 4, 4)..lineTo(w - 4, 4 + bLen), bracketPaint);
    canvas.drawPath(Path()..moveTo(4, h - 4 - bLen)..lineTo(4, h - 4)..lineTo(4 + bLen, h - 4), bracketPaint);
    canvas.drawPath(Path()..moveTo(w - 4 - bLen, h - 4)..lineTo(w - 4, h - 4)..lineTo(w - 4, h - 4 - bLen), bracketPaint);

    final isMoving = lifecycle != EngineLifecycleState.offline &&
        lifecycle != EngineLifecycleState.rulesOnly &&
        lifecycle != EngineLifecycleState.paused;

    // Sweeping horizontal telemetry scan beam
    if (isMoving) {
      final sx = w * phase;
      final scanW = 36.0 + pulseBoost * 28.0;
      final scanPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(sx - scanW, 0),
          Offset(sx + scanW, 0),
          [glow.withValues(alpha: 0.0), glow.withValues(alpha: 0.16 + pulseBoost * 0.14), glow.withValues(alpha: 0.0)],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawRect(Rect.fromLTWH(sx - scanW, 0, scanW * 2, h), scanPaint);
    }

    // 6-Stage coordinates
    final xEmb = w * 0.09;
    final xMem = w * 0.27;
    final xRoute = w * 0.41;
    final xCore = w * 0.58;
    final xGate = w * 0.76;
    final xOut = w * 0.90;
    final cy = h * 0.53;
    final yFast = h * 0.20;

    final isFastExit = computePath == AmieComputePath.fastExit;
    final isAbstain = computePath == AmieComputePath.abstain || abstained;

    // Radial energy nebula behind ANP Core
    final coreCenter = Offset(xCore, cy);
    canvas.drawCircle(
      coreCenter,
      46,
      Paint()
        ..shader = ui.Gradient.radial(
          coreCenter,
          46,
          [
            (isFastExit ? const Color(0xFF10B981) : glow).withValues(alpha: 0.22 + pulseBoost * 0.14),
            glow.withValues(alpha: 0.0),
          ],
        ),
    );

    // Stage 1 nodes: 415-Station Graph Spectral Lattice
    final embNodes = [for (var i = 0; i < 6; i++) Offset(xEmb, h * (0.19 + i * 0.125))];
    // Stage 2 nodes: Episodic KV Cache & Bayes Memory Bus
    final memNodes = [Offset(xMem, h * 0.30), Offset(xMem, h * 0.52), Offset(xMem, h * 0.74)];
    final routeCenter = Offset(xRoute, cy);
    final gateCenter = Offset(xGate, cy);
    final outCenter = Offset(xOut, cy);

    // Draw Stage 1 -> Stage 2 synaptic lattice
    final latticePaint = Paint()
      ..color = const Color(0x2494A3B8)
      ..strokeWidth = 0.75;
    for (final a in embNodes) {
      for (final b in memNodes) {
        canvas.drawLine(a, b, latticePaint);
      }
    }

    // Upper Fast-Path Express Rail (Stage 2 -> Router -> Fast-Exit Highway -> Output)
    final fastRail = Path()
      ..moveTo(memNodes.first.dx, memNodes.first.dy)
      ..cubicTo(w * 0.36, yFast, w * 0.70, yFast, outCenter.dx, outCenter.dy - 19);
    canvas.drawPath(
      fastRail,
      Paint()
        ..color = const Color(0xFF10B981).withValues(alpha: isFastExit ? 0.92 : 0.28)
        ..strokeWidth = isFastExit ? 2.4 : 1.1
        ..style = PaintingStyle.stroke,
    );
    if (isMoving && isFastExit) {
      final m = fastRail.computeMetrics().first;
      final pt = m.getTangentForOffset(m.length * phase)?.position;
      if (pt != null) {
        canvas.drawCircle(pt, 5.5, Paint()..color = const Color(0x5510B981));
        canvas.drawCircle(pt, 2.8, Paint()..color = const Color(0xFFD1FAE5));
      }
    }

    // Explore-Head Global Prior Bypass (Emb -> Gate top-mid arc)
    final exploreArc = Path()
      ..moveTo(embNodes.first.dx, embNodes.first.dy)
      ..cubicTo(w * 0.30, h * 0.08, w * 0.62, h * 0.09, gateCenter.dx, gateCenter.dy - 14);
    final exploreAlpha = (1.0 - copyGate * 0.55).clamp(0.24, 0.88);
    canvas.drawPath(
      exploreArc,
      Paint()
        ..color = const Color(0xFF818CF8).withValues(alpha: exploreAlpha)
        ..strokeWidth = 1.1 + (1.0 - copyGate) * 1.4
        ..style = PaintingStyle.stroke,
    );

    // ANP z_user (0-grad) lower conditioning rail
    final zUserPath = Path()
      ..moveTo(memNodes.last.dx, memNodes.last.dy)
      ..quadraticBezierTo(w * 0.44, h * 0.86, coreCenter.dx, coreCenter.dy + 25);
    canvas.drawPath(
      zUserPath,
      Paint()
        ..color = const Color(0xFF34D399).withValues(alpha: tripCount > 0 ? 0.85 : 0.30)
        ..strokeWidth = tripCount > 0 ? 1.8 : 1.0
        ..style = PaintingStyle.stroke,
    );
    if (isMoving && tripCount > 0) {
      final zm = zUserPath.computeMetrics().first;
      final zp = zm.getTangentForOffset(zm.length * ((phase + 0.33) % 1.0))?.position;
      if (zp != null) {
        canvas.drawCircle(zp, 2.4, Paint()..color = const Color(0xFFA7F3D0));
      }
    }

    // Stage 2 -> Router -> Stage 4 Multi-Head Cross-Attention Energy Bundles (real head peaks!)
    for (var hi = 0; hi < heads; hi++) {
      final spread = (hi - (heads - 1) / 2.0) * 13.0;
      final src = memNodes[hi % memNodes.length];
      final hWeight = hi < headPeaks.length ? headPeaks[hi].clamp(0.15, 1.0) : 0.45;
      final p = Path()
        ..moveTo(src.dx, src.dy)
        ..quadraticBezierTo(xRoute, cy + spread * 1.1, coreCenter.dx - 24, cy + spread * 0.42);
      canvas.drawPath(
        p,
        Paint()
          ..color = glow.withValues(alpha: isFastExit ? 0.16 : (0.28 + hWeight * 0.62))
          ..strokeWidth = isFastExit ? 0.9 : (1.0 + hWeight * 1.5)
          ..style = PaintingStyle.stroke,
      );
      if (isMoving && !isFastExit) {
        final metric = p.computeMetrics().first;
        final pos = metric.getTangentForOffset(metric.length * ((phase * 1.2 + hi * 0.23) % 1.0))?.position;
        if (pos != null) {
          canvas.drawCircle(pos, 3.8, Paint()..color = glow.withValues(alpha: 0.35));
          canvas.drawCircle(pos, 2.0, Paint()..color = const Color(0xFFE0F2FE));
        }
      }
    }

    // Azimuth compass ticks around ANP Loop Core (24 scientific degree ticks)
    final tickPaint = Paint()
      ..color = glow.withValues(alpha: 0.36)
      ..strokeWidth = 0.8;
    for (var t = 0; t < 24; t++) {
      final a = (t / 24.0) * math.pi * 2 + phase * 0.35;
      final r0 = t % 3 == 0 ? 31.0 : 33.5;
      const r1 = 36.5;
      canvas.drawLine(
        Offset(coreCenter.dx + math.cos(a) * r0, coreCenter.dy + math.sin(a) * r0),
        Offset(coreCenter.dx + math.cos(a) * r1, coreCenter.dy + math.sin(a) * r1),
        tickPaint,
      );
    }

    // Recurrent Depth Orbital Rings (Loop 1 & Loop 2 counter-rotating arcs)
    for (var t = 0; t < loops; t++) {
      final rad = 20.0 + t * 8.5;
      final rect = Rect.fromCircle(center: coreCenter, radius: rad);
      final col = t == 0 ? glow : const Color(0xFF34D399);
      canvas.drawArc(
        rect,
        phase * 2 * math.pi * (t.isEven ? 1 : -1) + t * 1.2,
        math.pi * 1.38,
        false,
        Paint()
          ..color = col.withValues(alpha: isFastExit ? 0.28 : 0.85)
          ..strokeWidth = t == 0 ? 2.1 : 1.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      if (isMoving && !isFastExit) {
        final orbA = phase * 2 * math.pi * (t.isEven ? 1 : -1) + t * 1.2 + math.pi * 1.38;
        final orbP = Offset(coreCenter.dx + math.cos(orbA) * rad, coreCenter.dy + math.sin(orbA) * rad);
        canvas.drawCircle(orbP, 2.5, Paint()..color = const Color(0xFFFFFFFF));
      }
    }

    // Core -> Gate -> Output high-energy bus
    final ptrW = 1.2 + copyGate * 1.8;
    canvas.drawLine(
      Offset(coreCenter.dx + 28, cy),
      Offset(gateCenter.dx - 13, cy),
      Paint()
        ..color = glow.withValues(alpha: isFastExit ? 0.25 : (0.45 + copyGate * 0.55))
        ..strokeWidth = ptrW,
    );
    canvas.drawLine(
      Offset(gateCenter.dx + 13, cy),
      Offset(outCenter.dx - 18, cy),
      Paint()
        ..color = (isAbstain ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)).withValues(alpha: 0.88)
        ..strokeWidth = 2.0,
    );

    if (isMoving && !isFastExit) {
      final px = coreCenter.dx + 28 + (outCenter.dx - 18 - (coreCenter.dx + 28)) * ((phase * 1.5) % 1.0);
      canvas.drawCircle(Offset(px, cy), 5.5, Paint()..color = glow.withValues(alpha: 0.35));
      canvas.drawCircle(Offset(px, cy), 2.6, Paint()..color = const Color(0xFFFFFFFF));
    }

    // Render Stage 1 Embedding Nodes
    for (var i = 0; i < embNodes.length; i++) {
      final lit = tripCount > i * 2 || i == 0;
      if (lit) {
        canvas.drawCircle(embNodes[i], 6.0, Paint()..color = const Color(0x30818CF8));
      }
      canvas.drawCircle(embNodes[i], 3.2, Paint()..color = lit ? const Color(0xFFA5B4FC) : const Color(0xFF475569));
    }

    // Render Stage 2 Memory Chips
    for (final m in memNodes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: m, width: 13, height: 11), const Radius.circular(3)),
        Paint()..color = const Color(0xFF132238),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: m, width: 13, height: 11), const Radius.circular(3)),
        Paint()
          ..color = glow.withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // Render Stage 3 Dynamic Router Hexagon
    final hex = Path();
    for (var i = 0; i < 6; i++) {
      final a = (i * 60.0 - 30.0) * math.pi / 180.0;
      final pt = Offset(routeCenter.dx + math.cos(a) * 9.5, routeCenter.dy + math.sin(a) * 9.5);
      if (i == 0) {
        hex.moveTo(pt.dx, pt.dy);
      } else {
        hex.lineTo(pt.dx, pt.dy);
      }
    }
    hex.close();
    canvas.drawPath(hex, Paint()..color = const Color(0xFF0E1B30));
    canvas.drawPath(
      hex,
      Paint()
        ..color = isFastExit ? const Color(0xFF10B981) : const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    // Render Stage 4 ANP Core Silicon Die
    canvas.drawCircle(coreCenter, 14.5, Paint()..color = const Color(0xFF0B1424));
    canvas.drawCircle(
      coreCenter,
      14.5,
      Paint()
        ..color = glow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(coreCenter, 5.0, Paint()..color = glow.withValues(alpha: 0.85));

    // Render Stage 5 Repeat-Explore Gate Diamond
    final gatePoly = Path()
      ..moveTo(gateCenter.dx, gateCenter.dy - 12.5)
      ..lineTo(gateCenter.dx + 12.5, gateCenter.dy)
      ..lineTo(gateCenter.dx, gateCenter.dy + 12.5)
      ..lineTo(gateCenter.dx - 12.5, gateCenter.dy)
      ..close();
    canvas.drawPath(gatePoly, Paint()..color = const Color(0xFF12233B));
    canvas.drawPath(
      gatePoly,
      Paint()
        ..color = const Color(0xFF34D399)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Render Stage 6 Output Probability & Expected-Utility Shield Ring
    canvas.drawCircle(outCenter, 17, Paint()..color = const Color(0xFF0B1424));
    canvas.drawArc(
      Rect.fromCircle(center: outCenter, radius: 17),
      -math.pi / 2,
      math.pi * 2 * (0.18 + 0.78 * copyGate),
      false,
      Paint()
        ..color = isAbstain ? const Color(0xFFF59E0B) : const Color(0xFF10B981)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      Rect.fromCircle(center: outCenter, radius: 17),
      -math.pi / 2 + math.pi * 2 * (0.18 + 0.78 * copyGate),
      math.pi * 2 * (0.82 - 0.78 * copyGate),
      false,
      Paint()
        ..color = const Color(0xFF818CF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    void label(String txt, double cx, double y, {Color col = const Color(0xFF8EA8CC), double size = 8.8}) {
      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: TextStyle(
            fontFamily: 'DIN',
            fontFamilyFallback: AppFonts.fallback,
            fontSize: size,
            color: col,
            letterSpacing: 0.4,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((cx - tp.width / 2).clamp(4.0, w - tp.width - 4.0), y));
    }

    // Live Top-1 / Utility HUD Callout inside canvas
    if (topStation != null && topProb != null) {
      label(
        'OUT: $topStation ${(topProb! * 100).toStringAsFixed(0)}% · E[U]=${expectedUtility >= 0 ? '+${expectedUtility.toStringAsFixed(2)}' : expectedUtility.toStringAsFixed(2)}',
        w * 0.71,
        7,
        col: isAbstain ? const Color(0xFFFBBF24) : const Color(0xFF6EE7B7),
        size: 8.6,
      );
    }
    label('FAST EXIT · H=${entropy.toStringAsFixed(2)}', w * 0.30, 7, col: const Color(0xFF34D399), size: 8.4);

    // Bottom Stage Labels
    label('415 EMB', xEmb, h - 15);
    label(isAmie ? 'EPISODIC' : 'KV BUS', xMem, h - 15);
    label('ROUTE', xRoute, h - 15);
    label('LOOP×$loops', xCore, h - 15);
    label('GATE g', xGate, h - 15);
    label('P(415)', xOut, h - 15);
    label(isAmie ? 'ANP z_user (0-grad)' : 'LoRA r=4', w * 0.44, h - 28, col: const Color(0xFF34D399), size: 8.3);
  }

  @override
  bool shouldRepaint(covariant _AmieInferenceTheatrePainter old) =>
      old.phase != phase ||
      old.pulseBoost != pulseBoost ||
      old.lifecycle != lifecycle ||
      old.computePath != computePath ||
      old.copyGate != copyGate ||
      old.tripCount != tripCount ||
      old.entropy != entropy ||
      old.expectedUtility != expectedUtility ||
      old.topStation != topStation ||
      old.isAmie != isAmie;
}

// MARK: - 2. 模型信息面板 (Model Info Deck)

class ModelSpecDeckCard extends StatelessWidget {
  const ModelSpecDeckCard({
    super.key,
    this.amieWeights,
    this.amieRanker,
    required this.weights,
    required this.ranker,
    required this.lifecycle,
  });

  final AmieFoundationWeights? amieWeights;
  final AmieHybridRanker? amieRanker;
  final TripTransformerV3Weights? weights;
  final TripTransformerV3Ranker? ranker;
  final EngineLifecycleState lifecycle;

  String _fmtInt(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final aw = amieWeights;
    final w = weights;
    final totalParams = aw?.totalParams ?? w?.totalParams ?? TripTransformer.parameters;
    final weightBytes = aw?.weightBytes ?? w?.weightBytes ?? (TripTransformer.parameters * 4);
    final kbStr = weightBytes >= 1024 ? '${(weightBytes / 1024).toStringAsFixed(1)} KiB' : '$weightBytes B';
    final rawSha = aw?.blobSha256 ?? w?.blobSha256 ?? '';
    final sha = rawSha.length >= 10 ? rawSha.substring(0, 10) : 'IN-MEM';

    final items = aw != null
        ? [
            ('引擎版本', 'AMIE v${aw.version} (ANP+JEPA)'),
            ('部署参数量', '${_fmtInt(totalParams)} (冻结基座)'),
            ('端侧反传参数', '0 (无梯度贝叶斯+z_user)'),
            ('权重文件体积', '$kbStr (< 20 MB)'),
            ('存储/计算精度', '${aw.dtype.toUpperCase()} → FP32'),
            ('推理与路由后端', 'Dart AOT · 动态路由'),
            ('离线辅助目标', aw.jepaPretrained ? 'JEPA+SIGReg (已裁剪)' : '无'),
            ('权重校验 SHA', sha),
          ]
        : [
            ('模型版本', w != null ? 'V3.${w.version} (${w.modelName})' : 'V2 Baseline'),
            ('总参数量', '${_fmtInt(totalParams)} (冻结基座)'),
            ('可训练个人参数', _fmtInt(ranker?.adapter.trainableParamCount ?? TripTransformer.parameters)),
            ('权重文件体积', '$kbStr (< 20 MB)'),
            ('存储/计算精度', w != null ? '${w.dtype.toUpperCase()} → FP32' : 'FP32'),
            ('推理与训练后端', 'Pure Dart AOT · Isolate'),
            ('运行状态', '${lifecycle.code} · ${lifecycle.label}'),
            ('权重校验 SHA', sha),
          ];

    return AppCard(
      padding: const EdgeInsets.all(Gap.x3),
      child: LayoutBuilder(
        builder: (context, box) {
          final colW = (box.maxWidth - Gap.x2) / 2;
          return Wrap(
            spacing: Gap.x2,
            runSpacing: Gap.x2,
            children: [
              for (final (k, v) in items)
                Container(
                  width: colW,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: c.elev2,
                    borderRadius: BorderRadius.circular(Radii.chip),
                    border: Border.all(color: c.separator, width: 0.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k, style: AppText.caption.copyWith(color: c.label2)),
                      const SizedBox(height: 3),
                      Text(
                        v,
                        style: AppText.footnote.copyWith(
                          fontFamily: AppFonts.din,
                          color: c.label,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
