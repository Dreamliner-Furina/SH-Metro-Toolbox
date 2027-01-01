// 模块 3（实时遥测矩阵）与 模块 4（真实学习曲线可视化）。
// 所有数字与曲线均来自真实的端侧推理、LoRA 适应与漂移检测状态；未采样字段明确标记「未采样」。

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_hybrid_ranker.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../data/engine/trip_transformer_v3_ranker.dart';
import '../../../design/tokens.dart';
import '../../../widgets/controls.dart';
import '../../../widgets/core.dart';

class TelemetryMatrixCard extends StatelessWidget {
  const TelemetryMatrixCard({
    super.key,
    required this.telemetry,
    this.amie,
    required this.ranker,
    required this.tripCount,
  });

  final NeuralTelemetryBus telemetry;
  final AmieHybridRanker? amie;
  final TripTransformerV3Ranker? ranker;
  final int tripCount;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ad = ranker?.adapter;
    final lastUs = telemetry.lastInferenceMicros;
    final avgUs = telemetry.avgInferenceMicros;
    final trainUs = telemetry.lastTrainMicros > 0 ? telemetry.lastTrainMicros : (amie?.lastAdaptMicros ?? ranker?.lastTrainMicros ?? 0);

    final cells = amie != null
        ? [
            (
              '推理延迟 (末次/均)',
              lastUs == null ? '未采样' : '$lastUs / ${avgUs!.toStringAsFixed(0)} µs',
              const Color(0xFF0EA5E9),
            ),
            (
              '端侧适应耗时 (0梯度)',
              trainUs > 0 ? '${(trainUs / 1000.0).toStringAsFixed(2)} ms' : '未采样',
              const Color(0xFF818CF8),
            ),
            (
              '快速路径早退率',
              amie!.totalPredictions > 0 ? '${(amie!.fastExitRate * 100).toStringAsFixed(1)}%' : '未采样',
              const Color(0xFF10B981),
            ),
            (
              '主动弃权率 / 净效用',
              amie!.totalPredictions > 0
                  ? '${(amie!.abstainRate * 100).toStringAsFixed(0)}% · ${amie!.cumulativeUtility >= 0 ? '+${amie!.cumulativeUtility.toStringAsFixed(1)}' : amie!.cumulativeUtility.toStringAsFixed(1)}'
                  : '未采样',
              const Color(0xFFF59E0B),
            ),
            (
              '贝叶斯更新 / 历史窗',
              '${amie!.bayes.bayesUpdates} 次 · $tripCount/96',
              const Color(0xFF10B981),
            ),
            (
              '贝叶斯 EMA NLL',
              amie!.bayes.bayesUpdates > 0 ? amie!.bayes.emaNll.toStringAsFixed(3) : '未采样',
              const Color(0xFF06B6D4),
            ),
            (
              '个人潜状态 z_user (L2)',
              amie!.lastZUserNorm > 0 ? amie!.lastZUserNorm.toStringAsFixed(3) : '0.000',
              const Color(0xFF818CF8),
            ),
            (
              '行为漂移事件',
              '${amie!.bayes.driftEvents} 次',
              amie!.bayes.driftEvents > 0 ? const Color(0xFFEF4444) : c.label,
            ),
          ]
        : [
            (
              '推理延迟 (末次/均)',
              lastUs == null ? '未采样' : '$lastUs / ${avgUs!.toStringAsFixed(0)} µs',
              const Color(0xFF0EA5E9),
            ),
            (
              '训练/适应耗时',
              trainUs > 0 ? '${(trainUs / 1000.0).toStringAsFixed(2)} ms' : '未采样',
              const Color(0xFF818CF8),
            ),
            (
              '学习率 (AdamW)',
              ad != null ? ad.learningRate.toStringAsFixed(4) : '未加载',
              c.label,
            ),
            (
              '适应步数 / 样本',
              ad != null ? '${ad.steps} 步 · $tripCount/96' : '$tripCount/96',
              const Color(0xFF10B981),
            ),
            (
              'NLL Loss (末次/EMA)',
              (ad != null && ad.steps > 0) ? '${ad.lastLoss.toStringAsFixed(3)} / ${ad.emaLoss.toStringAsFixed(3)}' : '未采样',
              const Color(0xFFF59E0B),
            ),
            (
              '梯度范数 ||∇||',
              (ad != null && ad.steps > 0) ? ad.lastGradNorm.toStringAsFixed(4) : '未采样',
              const Color(0xFFEC4899),
            ),
            (
              '个人偏移 ||Δθ||',
              ad != null ? ad.personalDeltaNorm.toStringAsFixed(3) : '未采样',
              const Color(0xFF06B6D4),
            ),
            (
              '行为漂移事件',
              ad != null ? '${ad.driftEvents} 次' : '0 次',
              (ad != null && ad.driftEvents > 0) ? const Color(0xFFEF4444) : c.label,
            ),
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
              for (final (k, v, tint) in cells)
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
                          color: tint,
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

// MARK: - 4. 学习曲线与性能演进图表

class LearningCurvesCard extends StatefulWidget {
  const LearningCurvesCard({
    super.key,
    required this.curve,
    required this.latencyMicros,
  });

  final List<LearningCurvePoint> curve;
  final List<int> latencyMicros;

  @override
  State<LearningCurvesCard> createState() => _LearningCurvesCardState();
}

class _LearningCurvesCardState extends State<LearningCurvesCard> {
  int _tab = 0; // 0: Loss & Drift, 1: Hit Rate & Gain, 2: Latency & Copy-Gate

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final pts = widget.curve;

    return AppCard(
      padding: const EdgeInsets.all(Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented<int>(
            segments: const [
              (0, 'Loss & 漂移'),
              (1, '命中率 & 收益'),
              (2, '延迟 & 门控'),
            ],
            value: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: Gap.x3),
          if (_tab != 2 && pts.length < 2)
            _EmptyCurvePlaceholder(
              message: pts.isEmpty
                  ? '暂无端侧适应样本。记录至少 2 笔上海行程后将实时绘制真实 NLL Loss、命中率与漂移轨迹。'
                  : '已记录 1 步适应（Loss=${pts.first.loss.toStringAsFixed(3)}），再记录 1 笔行程即可连线绘制曲线。',
            )
          else if (_tab == 2 && pts.isEmpty && widget.latencyMicros.isEmpty)
            const _EmptyCurvePlaceholder(message: '暂无推理延迟样本。点击下方「测试推理」或在首页/票价页触发选站后自动采样。')
          else ...[
            SizedBox(
              height: 156,
              child: CustomPaint(
                painter: _CurvePlotPainter(
                  tab: _tab,
                  points: pts,
                  latencySamples: widget.latencyMicros,
                  isDark: c.isDark,
                  labelColor: c.label2,
                  gridColor: c.separator,
                ),
              ),
            ),
            const SizedBox(height: Gap.x2),
            _CurveLegend(tab: _tab, points: pts, latencySamples: widget.latencyMicros),
          ],
        ],
      ),
    );
  }
}

class _EmptyCurvePlaceholder extends StatelessWidget {
  const _EmptyCurvePlaceholder({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      height: 112,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(Gap.x3),
      decoration: BoxDecoration(
        color: c.elev2,
        borderRadius: BorderRadius.circular(Radii.chip),
        border: Border.all(color: c.separator, width: 0.6),
      ),
      child: Text(
        message,
        style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _CurveLegend extends StatelessWidget {
  const _CurveLegend({required this.tab, required this.points, required this.latencySamples});
  final int tab;
  final List<LearningCurvePoint> points;
  final List<int> latencySamples;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (tab == 0) {
      final drifts = points.where((p) => p.isDrift).length;
      final last = points.last;
      final zeroGrad = points.every((p) => p.gradNorm == 0.0);
      return Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _LegendDot(color: const Color(0xFF0EA5E9), text: 'NLL Loss (${last.loss.toStringAsFixed(2)})'),
          _LegendDot(
            color: zeroGrad ? const Color(0xFF10B981) : const Color(0xFFEC4899),
            text: zeroGrad ? '0梯度适应 (无反传)' : '||∇|| (${last.gradNorm.toStringAsFixed(2)})',
          ),
          _LegendDot(color: const Color(0xFFEF4444), text: '漂移标记 ($drifts)'),
        ],
      );
    }
    if (tab == 1) {
      final v3Hits = points.where((p) => p.v3Hit).length;
      final rHits = points.where((p) => p.ruleHit).length;
      final gain = v3Hits - rHits;
      return Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          _LegendDot(color: const Color(0xFF10B981), text: 'AMIE 命中 ${(v3Hits * 100 / points.length).toStringAsFixed(1)}%'),
          _LegendDot(color: const Color(0xFF94A3B8), text: '规则命中 ${(rHits * 100 / points.length).toStringAsFixed(1)}%'),
          Text(
            '净收益 ${gain >= 0 ? '+$gain' : '$gain'} 笔',
            style: AppText.caption.copyWith(
              fontFamily: AppFonts.din,
              color: gain >= 0 ? const Color(0xFF10B981) : c.warning,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    final avgUs = latencySamples.isEmpty
        ? (points.isEmpty ? 0.0 : points.map((e) => e.latencyMicros).reduce((a, b) => a + b) / points.length)
        : latencySamples.reduce((a, b) => a + b) / latencySamples.length;
    final lastGate = points.isEmpty ? null : points.last.copyGate;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        _LegendDot(color: const Color(0xFF38BDF8), text: '推理均值 ${avgUs.toStringAsFixed(0)} µs'),
        if (lastGate != null) _LegendDot(color: const Color(0xFF34D399), text: 'Repeat Gate ${(lastGate * 100).toStringAsFixed(0)}%'),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(text, style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: context.c.label2)),
      ],
    );
  }
}

class _CurvePlotPainter extends CustomPainter {
  _CurvePlotPainter({
    required this.tab,
    required this.points,
    required this.latencySamples,
    required this.isDark,
    required this.labelColor,
    required this.gridColor,
  });

  final int tab;
  final List<LearningCurvePoint> points;
  final List<int> latencySamples;
  final bool isDark;
  final Color labelColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 34.0;
    const padR = 8.0;
    const padT = 10.0;
    const padB = 20.0;
    final plotW = size.width - padL - padR;
    final plotH = size.height - padT - padB;
    if (plotW <= 10 || plotH <= 10) return;

    // Horizontal grid lines
    final gPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.6;
    for (var i = 0; i <= 3; i++) {
      final y = padT + plotH * (i / 3.0);
      canvas.drawLine(Offset(padL, y), Offset(padL + plotW, y), gPaint);
    }

    void drawYLabel(String text, double y) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: AppFonts.din, fontSize: 9.5, color: labelColor)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(padL - tp.width - 5, y - tp.height / 2));
    }

    void drawSeries(List<double> ys, double minY, double maxY, Color color, {double stroke = 1.9, bool fill = false}) {
      if (ys.length < 2) return;
      final span = math.max(1e-5, maxY - minY);
      final path = Path();
      for (var i = 0; i < ys.length; i++) {
        final x = padL + plotW * (i / (ys.length - 1));
        final ny = ((ys[i] - minY) / span).clamp(0.0, 1.0);
        final y = padT + plotH * (1.0 - ny);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      if (fill) {
        final fillPath = Path.from(path)
          ..lineTo(padL + plotW, padT + plotH)
          ..lineTo(padL, padT + plotH)
          ..close();
        canvas.drawPath(fillPath, Paint()..color = color.withValues(alpha: isDark ? 0.14 : 0.10));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = stroke
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    if (tab == 0) {
      final losses = [for (final p in points) p.loss];
      final grads = [for (final p in points) p.gradNorm];
      final maxL = math.max(2.0, losses.reduce(math.max));
      final maxG = math.max(0.5, grads.reduce(math.max));
      drawYLabel(maxL.toStringAsFixed(1), padT);
      drawYLabel((maxL / 2).toStringAsFixed(1), padT + plotH * 0.5);
      drawYLabel('0.0', padT + plotH);

      // Drift vertical pins
      for (var i = 0; i < points.length; i++) {
        if (!points[i].isDrift) continue;
        final x = padL + plotW * (i / math.max(1, points.length - 1));
        canvas.drawLine(
          Offset(x, padT),
          Offset(x, padT + plotH),
          Paint()
            ..color = const Color(0xAAEF4444)
            ..strokeWidth = 1.2,
        );
        canvas.drawCircle(Offset(x, padT + 4), 3.0, Paint()..color = const Color(0xFFEF4444));
      }
      drawSeries(grads, 0.0, maxG, const Color(0xFFEC4899), stroke: 1.3);
      drawSeries(losses, 0.0, maxL, const Color(0xFF0EA5E9), stroke: 2.0, fill: true);
    } else if (tab == 1) {
      // Cumulative V3 vs Rule hit rate (%)
      final v3Rate = <double>[];
      final rRate = <double>[];
      var vh = 0, rh = 0;
      for (var i = 0; i < points.length; i++) {
        if (points[i].v3Hit) vh++;
        if (points[i].ruleHit) rh++;
        v3Rate.add(vh * 100.0 / (i + 1));
        rRate.add(rh * 100.0 / (i + 1));
      }
      drawYLabel('100%', padT);
      drawYLabel('50%', padT + plotH * 0.5);
      drawYLabel('0%', padT + plotH);
      drawSeries(rRate, 0.0, 100.0, const Color(0xFF94A3B8), stroke: 1.5);
      drawSeries(v3Rate, 0.0, 100.0, const Color(0xFF10B981), stroke: 2.2, fill: true);
    } else {
      final lats = latencySamples.isNotEmpty
          ? [for (final u in latencySamples) u.toDouble()]
          : [for (final p in points) p.latencyMicros.toDouble()];
      final maxLat = lats.isEmpty ? 500.0 : math.max(100.0, lats.reduce(math.max) * 1.15);
      drawYLabel('${maxLat.toStringAsFixed(0)}µs', padT);
      drawYLabel((maxLat / 2).toStringAsFixed(0), padT + plotH * 0.5);
      drawYLabel('0', padT + plotH);
      if (lats.length >= 2) {
        drawSeries(lats, 0.0, maxLat, const Color(0xFF38BDF8), stroke: 2.0, fill: true);
      }
      if (points.length >= 2) {
        final gates = [for (final p in points) p.copyGate * maxLat];
        drawSeries(gates, 0.0, maxLat, const Color(0xFF34D399), stroke: 1.5);
      }
    }

    // X-axis endpoints
    final xLabel = tab == 2 && latencySamples.isNotEmpty
        ? '最近 ${latencySamples.length} 次推理'
        : '步数 1 → ${points.length}';
    final tp = TextPainter(
      text: TextSpan(text: xLabel, style: TextStyle(fontFamily: AppFonts.din, fontSize: 9.5, color: labelColor)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(padL + plotW - tp.width, padT + plotH + 5));
  }

  @override
  bool shouldRepaint(covariant _CurvePlotPainter old) =>
      old.tab != tab || old.points.length != points.length || old.latencySamples.length != latencySamples.length;
}
