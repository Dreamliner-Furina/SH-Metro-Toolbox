// 模块 1（神经引擎核心拓扑）与 模块 2（模型规格信息舱）。
// 明确区分「状态驱动拓扑动效（装饰性）」与下方真实张量视图；离开页面或减弱动效时立即停用动画。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_engine.dart';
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
    required this.activeViewport,
  });

  final EngineLifecycleState lifecycle;
  final AmieFoundationWeights? amieWeights;
  final AmieHybridRanker? amieRanker;
  final TripTransformerV3Weights? weights;
  final TripTransformerV3Ranker? ranker;
  final int tripCount;
  final double? copyGate;
  final bool activeViewport;

  @override
  State<NeuralCoreHeroCard> createState() => _NeuralCoreHeroCardState();
}

class _NeuralCoreHeroCardState extends State<NeuralCoreHeroCard> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant NeuralCoreHeroCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    final shouldRun = widget.activeViewport &&
        !context.reduceMotion &&
        widget.lifecycle != EngineLifecycleState.offline &&
        widget.lifecycle != EngineLifecycleState.rulesOnly &&
        widget.lifecycle != EngineLifecycleState.paused;
    final targetMs = switch (widget.lifecycle) {
      EngineLifecycleState.training || EngineLifecycleState.adapting => 1400,
      EngineLifecycleState.inferring => 1100,
      _ => 3800,
    };
    if (_ctrl.duration?.inMilliseconds != targetMs) {
      _ctrl.duration = Duration(milliseconds: targetMs);
      if (shouldRun && _ctrl.isAnimating) _ctrl.repeat();
    }
    if (shouldRun) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      if (_ctrl.isAnimating) _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isDark = c.isDark;
    final glow = lifecycleColor(widget.lifecycle);
    final aw = widget.amieWeights;
    final w = widget.weights;
    final loops = aw?.nLoops ?? w?.nLoops ?? 1;
    final heads = aw?.nHeads ?? w?.nHeads ?? 2;
    final dModel = aw?.dModel ?? w?.dModel ?? 16;
    final gate = widget.copyGate ?? 0.0;

    final bgTop = isDark ? const Color(0xFF070D17) : const Color(0xFF0C1524);
    final bgBot = isDark ? const Color(0xFF0D1829) : const Color(0xFF142238);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.card),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [bgTop, bgBot]),
        border: Border.all(color: glow.withValues(alpha: 0.42), width: 0.8),
        boxShadow: [
          BoxShadow(color: glow.withValues(alpha: isDark ? 0.18 : 0.14), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Gap.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top instrument telemetry strip
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: glow.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: glow.withValues(alpha: 0.6), width: 0.7),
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
                            boxShadow: [BoxShadow(color: glow, blurRadius: 6)],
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
                      style: AppText.footnote.copyWith(color: const Color(0xFFDCE7F7), fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '状态拓扑 · 装饰流',
                      style: AppText.caption.copyWith(color: const Color(0xFF93A8C7), fontSize: 10),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              // Futuristic scientific topology canvas
              SizedBox(
                height: 158,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _ctrl,
                    builder: (_, _) => CustomPaint(
                      painter: _V3TopologyPainter(
                        phase: _ctrl.value,
                        glow: glow,
                        lifecycle: widget.lifecycle,
                        loops: loops,
                        heads: heads,
                        dModel: dModel,
                        copyGate: gate,
                        tripCount: widget.tripCount,
                        isAmie: aw != null,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gap.x3),
              // Bottom quick readout strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0x12FFFFFF),
                  borderRadius: BorderRadius.circular(Radii.chip),
                  border: Border.all(color: const Color(0x1EFFFFFF), width: 0.6),
                ),
                child: Row(
                  children: [
                    _QuickStat(
                      label: 'ENGINE',
                      value: aw != null ? 'AMIE · d=$dModel · T=$loops' : (w != null ? 'V3 · T=$loops · d=$dModel' : 'V2 · 1L · d=16'),
                      tint: const Color(0xFF38BDF8),
                    ),
                    _VertDiv(),
                    _QuickStat(
                      label: 'REPEAT GATE',
                      value: widget.copyGate == null ? '—' : '${(gate * 100).toStringAsFixed(0)}%',
                      tint: const Color(0xFF34D399),
                    ),
                    _VertDiv(),
                    _QuickStat(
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

class _QuickStat extends StatelessWidget {
  const _QuickStat({required this.label, required this.value, required this.tint});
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
            style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF7D93B2), fontSize: 9.5, letterSpacing: 0.8),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppText.footnote.copyWith(fontFamily: AppFonts.din, color: tint, fontWeight: FontWeight.w700),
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
  Widget build(BuildContext context) => Container(width: 0.6, height: 24, margin: const EdgeInsets.symmetric(horizontal: 8), color: const Color(0x22FFFFFF));
}

class _V3TopologyPainter extends CustomPainter {
  _V3TopologyPainter({
    required this.phase,
    required this.glow,
    required this.lifecycle,
    required this.loops,
    required this.heads,
    required this.dModel,
    required this.copyGate,
    required this.tripCount,
    this.isAmie = true,
  });

  final double phase;
  final Color glow;
  final EngineLifecycleState lifecycle;
  final int loops;
  final int heads;
  final int dModel;
  final double copyGate;
  final int tripCount;
  final bool isAmie;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1. Precision engineering blueprint grid
    final gridPaint = Paint()
      ..color = const Color(0x1388B4E8)
      ..strokeWidth = 0.6;
    const step = 18.0;
    for (var x = 0.0; x <= w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (var y = 0.0; y <= h; y += step) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // Subtle scan beam during active/training
    final isMoving = lifecycle != EngineLifecycleState.offline &&
        lifecycle != EngineLifecycleState.rulesOnly &&
        lifecycle != EngineLifecycleState.paused;
    if (isMoving) {
      final sx = w * phase;
      final scanPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(sx - 28, 0),
          Offset(sx + 28, 0),
          [glow.withValues(alpha: 0.0), glow.withValues(alpha: 0.14), glow.withValues(alpha: 0.0)],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawRect(Rect.fromLTWH(sx - 28, 0, 56, h), scanPaint);
    }

    // 5-stage neural dispatch topology
    final xEmb = w * 0.10;
    final xKv = w * 0.31;
    final xLoop = w * 0.54;
    final xGate = w * 0.74;
    final xOut = w * 0.90;
    final cy = h * 0.48;

    // Stage 1: 415-Station Graph Embedding column (left)
    final embNodes = [for (var i = 0; i < 5; i++) Offset(xEmb, h * (0.18 + i * 0.15))];
    // Stage 2: Cached KV Bus & Memory Stream
    final kvNodes = [Offset(xKv, h * 0.28), Offset(xKv, h * 0.48), Offset(xKv, h * 0.68)];
    // Stage 3: Looped Cross-Attention + LoRA core
    final loopCenter = Offset(xLoop, cy);
    // Stage 4: Copy-Gate Valve (Global vs Pointer)
    final gateCenter = Offset(xGate, cy);
    // Stage 5: Dual Simplex Output
    final outCenter = Offset(xOut, cy);

    final edgeBase = Paint()
      ..color = const Color(0x2894A3B8)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    // Draw Emb -> KV links
    for (final a in embNodes) {
      for (final b in kvNodes) {
        canvas.drawLine(a, b, edgeBase);
      }
    }

    // Global bypass arc (Emb -> Gate top rail, representing Global 415-station foundation path!)
    final globalPath = Path()
      ..moveTo(embNodes.first.dx, embNodes.first.dy)
      ..cubicTo(w * 0.32, h * 0.04, w * 0.58, h * 0.04, gateCenter.dx, gateCenter.dy - 14);
    final globalAlpha = (1.0 - copyGate * 0.5).clamp(0.25, 0.9);
    canvas.drawPath(
      globalPath,
      Paint()
        ..color = const Color(0xFF818CF8).withValues(alpha: globalAlpha)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke,
    );

    // LoRA Personal Adapter lower rail (KV -> Loop bottom rail, brightens during adapting/training)
    final isAdapting = lifecycle == EngineLifecycleState.training || lifecycle == EngineLifecycleState.adapting;
    final loraPath = Path()
      ..moveTo(kvNodes.last.dx, kvNodes.last.dy)
      ..quadraticBezierTo(w * 0.42, h * 0.88, loopCenter.dx, loopCenter.dy + 22);
    canvas.drawPath(
      loraPath,
      Paint()
        ..color = const Color(0xFF34D399).withValues(alpha: isAdapting ? 0.9 : 0.45)
        ..strokeWidth = isAdapting ? 2.0 : 1.1
        ..style = PaintingStyle.stroke,
    );

    // KV -> Looped Attention multi-head Bezier bundles
    for (var hi = 0; hi < heads; hi++) {
      final spread = (hi - (heads - 1) / 2.0) * 14.0;
      final src = kvNodes[hi % kvNodes.length];
      final p = Path()
        ..moveTo(src.dx, src.dy)
        ..quadraticBezierTo((src.dx + loopCenter.dx) * 0.5, cy + spread * 1.4, loopCenter.dx - 20, cy + spread * 0.45);
      canvas.drawPath(
        p,
        Paint()
          ..color = glow.withValues(alpha: 0.36 + 0.14 * math.sin((phase * 2 * math.pi) + hi))
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke,
      );
      if (isMoving) {
        final metric = p.computeMetrics().first;
        final pos = metric.getTangentForOffset(metric.length * ((phase + hi * 0.25) % 1.0))?.position;
        if (pos != null) {
          canvas.drawCircle(pos, 2.3, Paint()..color = glow);
        }
      }
    }

    // Recurrent Depth Loop rings around loopCenter (T=2 or T=3)
    for (var t = 0; t < loops; t++) {
      final rad = 20.0 + t * 8.0;
      final rect = Rect.fromCircle(center: loopCenter, radius: rad);
      canvas.drawArc(
        rect,
        phase * 2 * math.pi * (t.isEven ? 1 : -1) + t,
        math.pi * 1.45,
        false,
        Paint()
          ..color = (t == 0 ? glow : const Color(0xFF34D399)).withValues(alpha: 0.72)
          ..strokeWidth = t == 0 ? 1.8 : 1.3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // Loop -> Gate -> Out rails
    final ptrAlpha = (0.35 + copyGate * 0.65).clamp(0.35, 1.0);
    canvas.drawLine(
      Offset(loopCenter.dx + 24, cy),
      Offset(gateCenter.dx - 13, cy),
      Paint()
        ..color = glow.withValues(alpha: ptrAlpha)
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      Offset(gateCenter.dx + 13, cy),
      Offset(outCenter.dx - 16, cy),
      Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.8)
        ..strokeWidth = 1.8,
    );

    if (isMoving) {
      final pulseX = loopCenter.dx + 24 + (outCenter.dx - 16 - (loopCenter.dx + 24)) * phase;
      canvas.drawCircle(Offset(pulseX, cy), 3.0, Paint()..color = const Color(0xFFE0F2FE));
    }

    // Draw nodes
    for (var i = 0; i < embNodes.length; i++) {
      final active = tripCount > i * 2;
      canvas.drawCircle(embNodes[i], 3.5, Paint()..color = active ? const Color(0xFF818CF8) : const Color(0xFF475569));
    }
    for (final kv in kvNodes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: kv, width: 12, height: 12), const Radius.circular(3)),
        Paint()..color = const Color(0xFF1E293B),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: kv, width: 12, height: 12), const Radius.circular(3)),
        Paint()
          ..color = glow.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    // Core chip circle
    canvas.drawCircle(loopCenter, 14, Paint()..color = const Color(0xFF0F172A));
    canvas.drawCircle(
      loopCenter,
      14,
      Paint()
        ..color = glow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Copy-Gate diamond
    final gatePoly = Path()
      ..moveTo(gateCenter.dx, gateCenter.dy - 12)
      ..lineTo(gateCenter.dx + 12, gateCenter.dy)
      ..lineTo(gateCenter.dx, gateCenter.dy + 12)
      ..lineTo(gateCenter.dx - 12, gateCenter.dy)
      ..close();
    canvas.drawPath(gatePoly, Paint()..color = const Color(0xFF17253B));
    canvas.drawPath(
      gatePoly,
      Paint()
        ..color = const Color(0xFF34D399)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    // Output simplex ring
    canvas.drawCircle(outCenter, 15, Paint()..color = const Color(0xFF0F172A));
    canvas.drawArc(
      Rect.fromCircle(center: outCenter, radius: 15),
      -math.pi / 2,
      math.pi * 2 * (0.25 + 0.7 * copyGate),
      false,
      Paint()
        ..color = const Color(0xFF34D399)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      Rect.fromCircle(center: outCenter, radius: 15),
      -math.pi / 2 + math.pi * 2 * (0.25 + 0.7 * copyGate),
      math.pi * 2 * (0.75 - 0.7 * copyGate),
      false,
      Paint()
        ..color = const Color(0xFF818CF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Stage captions along bottom
    void label(String txt, double cx, double y) {
      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: const TextStyle(fontFamily: 'DIN', fontSize: 9.0, color: Color(0xFF8EA4C4), letterSpacing: 0.4),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, y));
    }

    label('415 EMB', xEmb, h - 14);
    label(isAmie ? 'EPISODIC KV' : 'KV CACHE', xKv, h - 14);
    label('LOOP×$loops', xLoop, h - 14);
    label('GATE g', xGate, h - 14);
    label('P(415)', xOut, h - 14);
    label(isAmie ? 'EXPLORE HEAD' : 'GLOBAL PRIOR', w * 0.46, 2);
    label(isAmie ? 'ANP z_user (0-grad)' : 'LoRA r=4', w * 0.44, h - 26);
  }

  @override
  bool shouldRepaint(covariant _V3TopologyPainter old) =>
      old.phase != phase ||
      old.lifecycle != lifecycle ||
      old.copyGate != copyGate ||
      old.tripCount != tripCount ||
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
