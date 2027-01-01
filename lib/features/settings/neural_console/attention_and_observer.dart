// 模块 5（模型结构与真实 Attention Explorer）与 模块 6（预测观察器）。
// Attention 热力图与候选拆解 100% 来自真实前向推理张量；明确声明 Attention 非因果解释。

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/engine/neural_telemetry.dart';
import '../../../design/tokens.dart';
import '../../../widgets/controls.dart';
import '../../../widgets/core.dart';

class AttentionExplorerCard extends StatefulWidget {
  const AttentionExplorerCard({
    super.key,
    required this.layers,
    required this.observation,
  });

  final List<LayerParamSpec> layers;
  final PredictionObservation? observation;

  @override
  State<AttentionExplorerCard> createState() => _AttentionExplorerCardState();
}

class _AttentionExplorerCardState extends State<AttentionExplorerCard> {
  int _selectedLoop = 0;
  int _selectedHead = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final obs = widget.observation;
    final attns = obs?.attentions ?? const [];
    final nLoops = attns.length;
    final loopIdx = nLoops == 0 ? 0 : _selectedLoop.clamp(0, nLoops - 1);
    final heads = nLoops == 0 ? const [] : attns[loopIdx];
    final nHeads = heads.length;
    final headIdx = nHeads == 0 ? 0 : _selectedHead.clamp(0, nHeads - 1);
    final weights = nHeads == 0 ? null : heads[headIdx];

    final totalParams = widget.layers.fold<int>(0, (s, l) => s + l.params);

    return AppCard(
      padding: const EdgeInsets.all(Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Part A: Layer Anatomy & Parameter Distribution
          Text('层级张量与参数分布', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          if (widget.layers.isEmpty)
            Text('V3 基座未加载，暂无层级参数详情。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Column(
              children: [
                for (final layer in widget.layers) ...[
                  _LayerSpecRow(layer: layer, totalParams: math.max(1, totalParams)),
                  const SizedBox(height: 8),
                ],
              ],
            ),

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // Part B: Real Attention Heatmap Explorer
          Row(
            children: [
              Expanded(
                child: Text('真实 Attention 热力图', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0x180EA5E9),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'REAL TENSOR',
                  style: AppText.caption.copyWith(
                    fontFamily: AppFonts.din,
                    color: const Color(0xFF0EA5E9),
                    fontWeight: FontWeight.w700,
                    fontSize: 9.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          if (weights == null || obs == null || obs.memoryLabels.isEmpty)
            Container(
              padding: const EdgeInsets.all(Gap.x3),
              decoration: BoxDecoration(
                color: c.elev2,
                borderRadius: BorderRadius.circular(Radii.chip),
                border: Border.all(color: c.separator, width: 0.5),
              ),
              child: Text(
                obs == null
                    ? '尚未捕获真实推理张量。点击「测试推理」或在首页/票价页选站后可交互查看各循环步与注意力头权重。'
                    : '当前推理历史窗口为 0 笔（零历史冷启动模式），直接由 415 站全局基座头推理，不经过历史记忆 Cross-Attention。',
                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
              ),
            )
          else ...[
            // Loop & Head interactive selectors
            Row(
              children: [
                if (nLoops > 1) ...[
                  Expanded(
                    child: Segmented<int>(
                      segments: [for (var t = 0; t < nLoops; t++) (t, 'Loop ${t + 1}')],
                      value: loopIdx,
                      onChanged: (v) => setState(() => _selectedLoop = v),
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                ],
                Expanded(
                  flex: 2,
                  child: Segmented<int>(
                    segments: [for (var h = 0; h < nHeads; h++) (h, 'H$h')],
                    value: headIdx,
                    onChanged: (v) => setState(() => _selectedHead = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.x3),
            // Sci-Fi Query -> Memory Attention Beam Ray Visualizer (100% real tensor weights!)
            Container(
              height: 98,
              decoration: BoxDecoration(
                color: c.isDark ? const Color(0xFF070E1C) : const Color(0xFF0D1728),
                borderRadius: BorderRadius.circular(Radii.chip),
                border: Border.all(color: const Color(0x330EA5E9), width: 0.7),
              ),
              child: CustomPaint(
                painter: _AttentionRayBeamPainter(
                  weights: weights,
                  labels: obs.memoryLabels,
                  loopLabel: 'LOOP ${loopIdx + 1} · HEAD $headIdx',
                ),
              ),
            ),
            const SizedBox(height: Gap.x2),
            // Heatmap cells over real memory tokens (up to 16 most recent displayed clearly)
            _AttentionHeatmapGrid(
              weights: weights,
              labels: obs.memoryLabels,
              agesDays: obs.memoryAgesDays,
            ),
            const SizedBox(height: Gap.x2),
            Text(
              '注：Attention 权重仅表示当前循环步在历史记忆槽上的加权读取分布，不构成行为因果解释。',
              style: AppText.caption.copyWith(color: c.label3, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

class _LayerSpecRow extends StatelessWidget {
  const _LayerSpecRow({required this.layer, required this.totalParams});
  final LayerParamSpec layer;
  final int totalParams;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final frac = (layer.params / totalParams).clamp(0.01, 1.0);
    final accent = layer.trainable ? const Color(0xFF10B981) : const Color(0xFF38BDF8);

    final isZeroGrad = layer.name.contains('0梯度') || layer.shapeLabel.contains('ANP') || layer.shapeLabel.contains('Dirichlet');
    final isBayes = layer.shapeLabel.contains('Dirichlet');
    final badgeText = !layer.trainable ? '冻结基座' : (isZeroGrad ? '无梯度个人' : 'LoRA/个人');
    final statText = isBayes
        ? '${layer.params} 站 · ${layer.l2Norm.toInt()} 次更新'
        : '${layer.params} · L2=${layer.l2Norm.toStringAsFixed(1)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                badgeText,
                style: AppText.caption.copyWith(color: accent, fontSize: 9.5, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                layer.name,
                style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              statText,
              style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label2),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Container(
                  height: 5,
                  color: c.elev2,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: frac,
                    child: Container(color: accent),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              layer.shapeLabel,
              style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label3, fontSize: 10),
            ),
          ],
        ),
      ],
    );
  }
}

class _AttentionRayBeamPainter extends CustomPainter {
  _AttentionRayBeamPainter({
    required this.weights,
    required this.labels,
    required this.loopLabel,
  });

  final List<double> weights;
  final List<String> labels;
  final String loopLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final count = math.min(weights.length, math.min(labels.length, 8));
    if (count == 0) return;

    // Subtle telemetry grid
    final gPaint = Paint()
      ..color = const Color(0x126495ED)
      ..strokeWidth = 0.5;
    for (var x = 0.0; x < w; x += 22) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gPaint);
    }

    var maxW = 1e-6;
    var entropy = 0.0;
    for (var i = 0; i < weights.length; i++) {
      final p = weights[i];
      if (p > maxW) maxW = p;
      if (p > 1e-8) entropy -= p * math.log(p);
    }

    final qOrigin = Offset(w * 0.5, 22);
    const padX = 24.0;
    final span = math.max(1.0, w - padX * 2);

    // Draw luminous Bezier attention rays from Query emitter to top 8 real memory slots
    for (var i = 0; i < count; i++) {
      final t = count == 1 ? 0.5 : i / (count - 1);
      final target = Offset(padX + t * span, h - 24);
      final p = weights[i];
      final norm = (p / maxW).clamp(0.0, 1.0);

      final path = Path()
        ..moveTo(qOrigin.dx, qOrigin.dy)
        ..cubicTo(qOrigin.dx, h * 0.50, target.dx, h * 0.52, target.dx, target.dy);

      if (norm > 0.45) {
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFF38BDF8).withValues(alpha: norm * 0.28)
            ..strokeWidth = 3.6 + norm * 3.0
            ..style = PaintingStyle.stroke,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(const Color(0xFF334155), const Color(0xFF38BDF8), 0.18 + norm * 0.82)!
              .withValues(alpha: 0.25 + norm * 0.75)
          ..strokeWidth = 0.9 + norm * 2.0
          ..style = PaintingStyle.stroke,
      );

      // Memory slot node
      final nodeCol = Color.lerp(const Color(0xFF475569), const Color(0xFF34D399), norm)!;
      canvas.drawCircle(target, 2.5 + norm * 2.2, Paint()..color = nodeCol);

      // Compact slot label
      final shortName = labels[i].length > 3 ? labels[i].substring(0, 3) : labels[i];
      final tp = TextPainter(
        text: TextSpan(
          text: shortName,
          style: TextStyle(
            fontFamilyFallback: AppFonts.fallback,
            fontSize: 8.2,
            color: norm > 0.5 ? const Color(0xFFE0F2FE) : const Color(0xFF7D93B2),
            fontWeight: norm > 0.5 ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((target.dx - tp.width / 2).clamp(2.0, w - tp.width - 2.0), h - 14));
    }

    // Query emitter node
    canvas.drawCircle(qOrigin, 10, Paint()..color = const Color(0x330EA5E9));
    canvas.drawCircle(qOrigin, 5.2, Paint()..color = const Color(0xFF0EA5E9));
    canvas.drawCircle(qOrigin, 2.2, Paint()..color = const Color(0xFFFFFFFF));

    // HUD top corners
    void hud(String txt, double x, bool right) {
      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: const TextStyle(fontFamily: 'DIN', fontSize: 8.6, color: Color(0xFF7DD3FC), fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(right ? x - tp.width : x, 6));
    }

    hud(loopLabel, 8, false);
    hud('PEAK ${(maxW * 100).toStringAsFixed(0)}% · H=${entropy.toStringAsFixed(2)}', w - 8, true);
  }

  @override
  bool shouldRepaint(covariant _AttentionRayBeamPainter old) =>
      old.weights != weights || old.loopLabel != loopLabel;
}

class _AttentionHeatmapGrid extends StatelessWidget {
  const _AttentionHeatmapGrid({
    required this.weights,
    required this.labels,
    required this.agesDays,
  });

  final List<double> weights;
  final List<String> labels;
  final List<double> agesDays;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final count = math.min(weights.length, math.min(labels.length, 16));
    var maxW = 1e-6;
    for (var i = 0; i < count; i++) {
      if (weights[i] > maxW) maxW = weights[i];
    }

    return LayoutBuilder(
      builder: (context, box) {
        const cols = 4;
        final cellW = (box.maxWidth - Gap.x1 * (cols - 1)) / cols;
        return Wrap(
          spacing: Gap.x1,
          runSpacing: Gap.x1,
          children: [
            for (var i = 0; i < count; i++)
              Builder(
                builder: (_) {
                  final w = weights[i];
                  final intensity = (w / maxW).clamp(0.0, 1.0);
                  final bg = Color.lerp(
                    c.elev2,
                    const Color(0xFF0EA5E9),
                    0.12 + intensity * 0.72,
                  )!;
                  final textCol = intensity > (c.isDark ? 0.50 : 0.62) ? const Color(0xFFFFFFFF) : c.label;
                  final ageStr = i < agesDays.length
                      ? (agesDays[i] < 1.0 ? '${(agesDays[i] * 24).toStringAsFixed(0)}h' : '${agesDays[i].toStringAsFixed(0)}d')
                      : '';
                  return Container(
                    width: cellW,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: intensity > 0.7 ? const Color(0xFF38BDF8) : c.separator,
                        width: intensity > 0.7 ? 0.9 : 0.4,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          labels[i],
                          style: AppText.caption.copyWith(color: textCol, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${(w * 100).toStringAsFixed(0)}%',
                              style: AppText.caption.copyWith(
                                fontFamily: AppFonts.din,
                                color: textCol,
                                fontWeight: FontWeight.w700,
                                fontSize: 10,
                              ),
                            ),
                            Text(
                              ageStr,
                              style: AppText.caption.copyWith(
                                fontFamily: AppFonts.din,
                                color: textCol.withValues(alpha: 0.75),
                                fontSize: 9.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

// MARK: - 6. 预测观察器 (Prediction Observer)

class PredictionObserverCard extends StatelessWidget {
  const PredictionObserverCard({
    super.key,
    required this.observation,
  });

  final PredictionObservation? observation;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final obs = observation;

    if (obs == null) {
      return AppCard(
        padding: const EdgeInsets.all(Gap.x4),
        child: Text(
          '尚无最近一次真实预测观测。点击下方「测试推理」或在首页 / 票价页打开选站后，此处将完整呈现通用基座、个人指针、统计专家与融合门控拆解。',
          style: AppText.footnote.copyWith(color: c.label2, height: 1.5),
        ),
      );
    }

    final gatePct = (obs.copyGate * 100).toStringAsFixed(1);
    final globalPct = ((1.0 - obs.copyGate) * 100).toStringAsFixed(1);

    return AppCard(
      padding: const EdgeInsets.all(Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header context
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      obs.isOriginTask ? '任务：预测出发站' : '任务：${obs.originName ?? '—'} → 下一目的地',
                      style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '策略 ${obs.sourceLabel} · 历史 ${obs.historyCount} 笔 · 延迟 ${obs.latencyMicros} µs',
                      style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label2),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0x1810B981),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'g=$gatePct%',
                  style: AppText.caption.copyWith(
                    fontFamily: AppFonts.din,
                    color: const Color(0xFF10B981),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),

          if (obs.fallbackReason != null) ...[
            const SizedBox(height: Gap.x2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: c.warning.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(Radii.chip),
              ),
              child: Text(
                '回退原因：${obs.fallbackReason}',
                style: AppText.footnote.copyWith(color: c.warning, fontWeight: FontWeight.w600),
              ),
            ),
          ],

          if (obs.sourceLabel != 'RULE_ONLY') ...[
            const SizedBox(height: Gap.x3),
            // Repeat-Explore fusion bar (Explore Head vs Personal Repeat Pointer)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('探索头 $globalPct%', style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF818CF8))),
                Text('重访指针 $gatePct%', style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF10B981))),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(
                children: [
                  Expanded(
                    flex: math.max(1, ((1.0 - obs.copyGate) * 1000).round()),
                    child: Container(height: 6, color: const Color(0xFF818CF8)),
                  ),
                  Expanded(
                    flex: math.max(1, (obs.copyGate * 1000).round()),
                    child: Container(height: 6, color: const Color(0xFF10B981)),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: Gap.x3),
          // Top-K candidate table
          for (var i = 0; i < obs.candidates.length; i++) ...[
            _CandidateRow(rank: i + 1, item: obs.candidates[i]),
            if (i < obs.candidates.length - 1) Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: 8), color: c.separator),
          ],
        ],
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({required this.rank, required this.item});
  final int rank;
  final CandidateBreakdown item;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final barW = item.pFinal.clamp(0.02, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(
                '#$rank',
                style: AppText.footnote.copyWith(
                  fontFamily: AppFonts.din,
                  color: rank == 1 ? const Color(0xFF0EA5E9) : c.label2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      item.stationName,
                      style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (item.isUnseen) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0x1F818CF8),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '未见站',
                        style: AppText.caption.copyWith(color: const Color(0xFF818CF8), fontSize: 9.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Text(
              '${(item.pFinal * 100).toStringAsFixed(1)}%',
              style: AppText.subhead.copyWith(
                fontFamily: AppFonts.din,
                color: rank == 1 ? const Color(0xFF0EA5E9) : c.label,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: Container(
            height: 5,
            color: c.elev2,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: barW,
              child: Container(color: item.isUnseen ? const Color(0xFF818CF8) : const Color(0xFF0EA5E9)),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '基座 ${(item.pGlobal * 100).toStringAsFixed(1)}% · 指针 ${(item.pPtr * 100).toStringAsFixed(1)}% · 统计 ${(item.statMass * 100).toStringAsFixed(0)}% · 规则 ${item.ruleScore.toStringAsFixed(1)} · ${item.reason}',
          style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label2, fontSize: 10),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
