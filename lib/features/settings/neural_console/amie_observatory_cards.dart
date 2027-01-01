// AMIE 混合智能深度观测模块（科幻双轨相空间仪表盘、48 维 z_user 极坐标神经指纹雷达、
// 贝叶斯先验→后验跃升哑铃图、Flashback 时空相关性频谱、Fixed-Share 专家融合与期望效用弃权）。
// 严格区分贝叶斯共轭更新、情景记忆更新、无梯度潜状态更新与 0 步反向传播。

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_fast_path.dart';
import '../../../data/engine/amie_hybrid_ranker.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../design/tokens.dart';
import '../../../widgets/core.dart';

class AmieRoutingAndMechanicsCard extends StatelessWidget {
  const AmieRoutingAndMechanicsCard({
    super.key,
    required this.amie,
    required this.observation,
  });

  final AmieHybridRanker? amie;
  final PredictionObservation? observation;

  Color _routeColor(AmieComputePath p) => switch (p) {
        AmieComputePath.fastExit => const Color(0xFF10B981),
        AmieComputePath.neuralDeep => const Color(0xFF0EA5E9),
        AmieComputePath.abstain => const Color(0xFFF59E0B),
        AmieComputePath.ruleFallback => const Color(0xFF94A3B8),
      };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final obs = observation;
    final path = obs?.computePath ?? AmieComputePath.neuralDeep;
    final pCol = _routeColor(path);
    final util = obs?.utilityDecision;

    return AppCard(
      padding: const EdgeInsets.all(Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Dynamic Compute Route Status Banner
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: pCol.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: pCol.withValues(alpha: 0.55), width: 0.7),
                ),
                child: Text(
                  path.code,
                  style: AppText.caption.copyWith(
                    fontFamily: AppFonts.din,
                    color: pCol,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: Text(
                  path.label,
                  style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (amie != null)
                Text(
                  '早退 ${(amie!.fastExitRate * 100).toStringAsFixed(0)}%',
                  style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF10B981), fontWeight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            obs != null && obs.routingReason.isNotEmpty
                ? obs.routingReason
                : '尚未执行路由采样。点击「脉冲推理」或在首页/票价页选站后将展示动态计算路由轨迹。',
            style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
          ),

          // 2. Sci-Fi Dual Telemetry Arc Gauge (Posterior Entropy H × Expected Utility E[U])
          if (obs != null) ...[
            const SizedBox(height: Gap.x3),
            Container(
              height: 118,
              decoration: BoxDecoration(
                color: c.isDark ? const Color(0xFF08101E) : const Color(0xFF0D1727),
                borderRadius: BorderRadius.circular(Radii.chip),
                border: Border.all(color: const Color(0x3338BDF8), width: 0.7),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: CustomPaint(
                painter: _SciFiDualGaugePainter(
                  entropy: obs.posteriorEntropy,
                  expectedUtility: util?.expectedUtility ?? 0.0,
                  calibratedProb: util?.calibratedTopProb ?? (obs.candidates.isNotEmpty ? obs.candidates.first.pFinal : 0.0),
                  abstained: util?.abstained ?? false,
                ),
              ),
            ),
            const SizedBox(height: Gap.x2),
            Row(
              children: [
                _MiniPill(label: '快速路径', value: '${obs.fastPathMicros} µs', tint: const Color(0xFF10B981)),
                const SizedBox(width: Gap.x2),
                _MiniPill(
                  label: '神经通道',
                  value: obs.neuralPathMicros > 0 ? '${obs.neuralPathMicros} µs' : '已跳过',
                  tint: const Color(0xFF0EA5E9),
                ),
                const SizedBox(width: Gap.x2),
                _MiniPill(
                  label: '融合占比',
                  value: '${(obs.bayesWeight * 100).toStringAsFixed(0)}/${(obs.neuralWeight * 100).toStringAsFixed(0)}',
                  tint: const Color(0xFF818CF8),
                ),
              ],
            ),
            const SizedBox(height: Gap.x3),
            // Fixed-Share Expert Weight Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Fixed-Share 专家融合 · 贝叶斯 ${(obs.bayesWeight * 100).toStringAsFixed(0)}%',
                  style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF10B981)),
                ),
                Text(
                  'AMIE-ANP ${(obs.neuralWeight * 100).toStringAsFixed(0)}%',
                  style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF0EA5E9)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(
                children: [
                  Expanded(
                    flex: math.max(1, (obs.bayesWeight * 1000).round()),
                    child: Container(height: 6, color: const Color(0xFF10B981)),
                  ),
                  Expanded(
                    flex: math.max(1, (obs.neuralWeight * 1000).round()),
                    child: Container(height: 6, color: const Color(0xFF0EA5E9)),
                  ),
                ],
              ),
            ),
          ],

          // Expected Utility & Active Abstention Banner
          if (util != null) ...[
            const SizedBox(height: Gap.x3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: (util.abstained ? const Color(0xFFF59E0B) : const Color(0xFF10B981)).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(Radii.chip),
                border: Border.all(
                  color: (util.abstained ? const Color(0xFFF59E0B) : const Color(0xFF10B981)).withValues(alpha: 0.35),
                  width: 0.6,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        util.abstained ? '主动弃权 (保持原界面)' : '期望效用决策 · 允许推荐',
                        style: AppText.footnote.copyWith(
                          color: util.abstained ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'E[U]=${util.expectedUtility >= 0 ? '+${util.expectedUtility.toStringAsFixed(2)}' : util.expectedUtility.toStringAsFixed(2)}',
                        style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(util.reason, style: AppText.caption.copyWith(color: c.label2)),
                ],
              ),
            ),
          ],

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // Explicit Adaptation Mechanism Taxonomy (NEVER conflating gradient-free with backprop!)
          Text('适应机制分类（严格区分无梯度更新与反向传播）', style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - Gap.x2) / 2;
              final items = [
                ('贝叶斯共轭更新 (0梯度)', '${amie?.bayes.bayesUpdates ?? 0} 次后验更新', const Color(0xFF10B981)),
                ('情景记忆检索 (0梯度)', '${amie?.historySize ?? 0} 笔时空情景', const Color(0xFF38BDF8)),
                ('个人潜状态 z_user (0梯度)', 'L2=${(amie?.lastZUserNorm ?? 0.0).toStringAsFixed(2)}', const Color(0xFF818CF8)),
                ('端侧神经权重反传', '0 步 (基座永久冻结)', c.label2),
              ];
              return Wrap(
                spacing: Gap.x2,
                runSpacing: Gap.x2,
                children: [
                  for (final (k, v, col) in items)
                    Container(
                      width: w,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                      decoration: BoxDecoration(
                        color: c.elev2,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.separator, width: 0.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(k, style: AppText.caption.copyWith(color: c.label2, fontSize: 10)),
                          const SizedBox(height: 2),
                          Text(v, style: AppText.footnote.copyWith(fontFamily: AppFonts.din, color: col, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SciFiDualGaugePainter extends CustomPainter {
  _SciFiDualGaugePainter({
    required this.entropy,
    required this.expectedUtility,
    required this.calibratedProb,
    required this.abstained,
  });

  final double entropy;
  final double expectedUtility;
  final double calibratedProb;
  final bool abstained;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle divider between the two telemetry gauges
    canvas.drawLine(
      Offset(w * 0.5, 10),
      Offset(w * 0.5, h - 10),
      Paint()
        ..color = const Color(0x2294A3B8)
        ..strokeWidth = 0.7,
    );

    void drawGauge({
      required Offset center,
      required double radius,
      required double frac,
      required double thresholdFrac,
      required Color lowCol,
      required Color midCol,
      required Color highCol,
      required String title,
      required String valueStr,
      required String subStr,
      required Color valueCol,
    }) {
      const startA = math.pi * 0.80;
      const sweepA = math.pi * 1.40;
      final rect = Rect.fromCircle(center: center, radius: radius);

      // Background segmented telemetry track
      canvas.drawArc(
        rect,
        startA,
        sweepA,
        false,
        Paint()
          ..color = const Color(0x2294A3B8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round,
      );

      // Colored zone segments
      canvas.drawArc(
        rect,
        startA,
        sweepA * thresholdFrac,
        false,
        Paint()
          ..color = lowCol.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawArc(
        rect,
        startA + sweepA * thresholdFrac,
        sweepA * (1.0 - thresholdFrac),
        false,
        Paint()
          ..color = highCol.withValues(alpha: 0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round,
      );

      // Active value arc
      final clamped = frac.clamp(0.0, 1.0);
      canvas.drawArc(
        rect,
        startA,
        sweepA * clamped,
        false,
        Paint()
          ..color = valueCol
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round,
      );

      // Precision radial ticks
      for (var i = 0; i <= 10; i++) {
        final a = startA + sweepA * (i / 10.0);
        final inner = radius - 10.0;
        final outer = radius - 5.5;
        canvas.drawLine(
          Offset(center.dx + math.cos(a) * inner, center.dy + math.sin(a) * inner),
          Offset(center.dx + math.cos(a) * outer, center.dy + math.sin(a) * outer),
          Paint()
            ..color = const Color(0x44CBD5E1)
            ..strokeWidth = i % 5 == 0 ? 1.1 : 0.6,
        );
      }

      // Threshold marker notch
      final thA = startA + sweepA * thresholdFrac;
      canvas.drawLine(
        Offset(center.dx + math.cos(thA) * (radius - 11), center.dy + math.sin(thA) * (radius - 11)),
        Offset(center.dx + math.cos(thA) * (radius + 4), center.dy + math.sin(thA) * (radius + 4)),
        Paint()
          ..color = midCol
          ..strokeWidth = 1.6,
      );

      // Luminous needle dot
      final valA = startA + sweepA * clamped;
      final tip = Offset(center.dx + math.cos(valA) * radius, center.dy + math.sin(valA) * radius);
      canvas.drawCircle(tip, 5.5, Paint()..color = valueCol.withValues(alpha: 0.35));
      canvas.drawCircle(tip, 2.7, Paint()..color = const Color(0xFFFFFFFF));

      void paintTxt(String txt, double y, double sz, Color col, {FontWeight fw = FontWeight.w600}) {
        final tp = TextPainter(
          text: TextSpan(
            text: txt,
            style: TextStyle(
              fontFamily: 'DIN',
              fontFamilyFallback: AppFonts.fallback,
              fontSize: sz,
              color: col,
              fontWeight: fw,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(center.dx - tp.width / 2, y));
      }

      paintTxt(title, center.dy - 17, 8.6, const Color(0xFF94A3B8));
      paintTxt(valueStr, center.dy - 4, 15.5, valueCol, fw: FontWeight.w700);
      paintTxt(subStr, center.dy + 22, 8.4, const Color(0xFFCBD5E1));
    }

    final r = math.min(w * 0.19, h * 0.41);
    final cy = h * 0.54;

    // Left Gauge: Posterior Entropy H (0.00..2.50 nats, fast-exit threshold at 0.55)
    final hVal = entropy.isFinite ? entropy : 0.0;
    final hCol = hVal <= 0.55
        ? const Color(0xFF10B981)
        : (hVal <= 1.5 ? const Color(0xFF38BDF8) : const Color(0xFFF59E0B));
    drawGauge(
      center: Offset(w * 0.25, cy),
      radius: r,
      frac: hVal / 2.50,
      thresholdFrac: 0.55 / 2.50,
      lowCol: const Color(0xFF10B981),
      midCol: const Color(0xFF34D399),
      highCol: const Color(0xFF38BDF8),
      title: 'ENTROPY H',
      valueStr: hVal.toStringAsFixed(2),
      subStr: hVal <= 0.55 ? '早退阈值内 ≤0.55' : '深度消歧 >0.55',
      valueCol: hCol,
    );

    // Right Gauge: Expected Utility E[U] (-1.50..+1.00, threshold 0.00 at frac=0.60)
    final uVal = expectedUtility.isFinite ? expectedUtility : 0.0;
    final uCol = abstained ? const Color(0xFFF59E0B) : const Color(0xFF10B981);
    drawGauge(
      center: Offset(w * 0.75, cy),
      radius: r,
      frac: (uVal + 1.50) / 2.50,
      thresholdFrac: 1.50 / 2.50,
      lowCol: const Color(0xFFF59E0B),
      midCol: const Color(0xFFFFFFFF),
      highCol: const Color(0xFF10B981),
      title: 'UTILITY E[U]',
      valueStr: uVal >= 0 ? '+${uVal.toStringAsFixed(2)}' : uVal.toStringAsFixed(2),
      subStr: '置信度 ${(calibratedProb * 100).toStringAsFixed(0)}% · t*=60%',
      valueCol: uCol,
    );
  }

  @override
  bool shouldRepaint(covariant _SciFiDualGaugePainter old) =>
      old.entropy != entropy ||
      old.expectedUtility != expectedUtility ||
      old.calibratedProb != calibratedProb ||
      old.abstained != abstained;
}

class AmieLatentAndEpisodicCard extends StatelessWidget {
  const AmieLatentAndEpisodicCard({
    super.key,
    required this.amie,
    required this.observation,
  });

  final AmieHybridRanker? amie;
  final PredictionObservation? observation;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final obs = observation;
    final zHead = obs?.zUserHead8 ?? amie?.lastZUserHead8 ?? const [];
    final episodes = obs?.topEpisodes ?? const [];
    final topCand = (obs != null && obs.candidates.isNotEmpty) ? obs.candidates.take(4).toList() : const <CandidateBreakdown>[];

    return AppCard(
      padding: const EdgeInsets.all(Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Personal Latent User State z_user: Polar Neuro-Fingerprint + Bipolar Oscilloscope
          Row(
            children: [
              Expanded(
                child: Text('无梯度个人潜状态 z_user（极坐标神经指纹）', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
              ),
              Text(
                'L2=${(obs?.zUserNorm ?? amie?.lastZUserNorm ?? 0.0).toStringAsFixed(2)}',
                style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF818CF8), fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          if (zHead.isEmpty)
            Text('历史行程为 0 时个人潜状态 z_user 为零向量，第 1 笔行程后实时聚合更新。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Container(
              height: 124,
              decoration: BoxDecoration(
                color: c.isDark ? const Color(0xFF08101E) : const Color(0xFF0E1728),
                borderRadius: BorderRadius.circular(Radii.chip),
                border: Border.all(color: const Color(0x33818CF8), width: 0.7),
              ),
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  SizedBox(
                    width: 112,
                    child: CustomPaint(
                      painter: _ZUserPolarRadarPainter(values: zHead),
                      size: const Size(112, 108),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'BIPOLAR SPECTRUM (d0..d7)',
                          style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF8EA4C4), fontSize: 8.8),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < zHead.length; i++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 2),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: Align(
                                            alignment: Alignment.bottomCenter,
                                            child: FractionallySizedBox(
                                              heightFactor: zHead[i].isFinite ? (zHead[i].abs() / 2.2).clamp(0.10, 1.0) : 0.10,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    begin: Alignment.topCenter,
                                                    end: Alignment.bottomCenter,
                                                    colors: zHead[i] >= 0
                                                        ? const [Color(0xFF38BDF8), Color(0xFF0284C7)]
                                                        : const [Color(0xFFA78BFA), Color(0xFF6366F1)],
                                                  ),
                                                  borderRadius: BorderRadius.circular(3),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text('d$i', style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF7D93B2), fontSize: 8.5)),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // 2. Bayesian Prior -> Posterior Dumbbell Lift Chart
          Text('贝叶斯先验 → 后验概率跃升图', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          if (topCand.isEmpty)
            Text('触发推理后展示各候选站的全局先验 P0 与层次 Dirichlet 后验 P_bayes 对比。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Column(
              children: [
                for (final cand in topCand) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: 74,
                        child: Text(
                          cand.stationName,
                          style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        child: SizedBox(
                          height: 18,
                          child: CustomPaint(
                            painter: _BayesDumbbellPainter(
                              prior: cand.pPrior,
                              posterior: cand.pBayes,
                              trackColor: c.elev2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 64,
                        child: Text(
                          '${(cand.pPrior * 100).toStringAsFixed(0)}%→${(cand.pBayes * 100).toStringAsFixed(0)}%',
                          textAlign: TextAlign.right,
                          style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label2, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // 3. Flashback / REPLAY Episodic Memory Retrieval Hits with Signal Strength Meter
          Text('情景记忆检索（Flashback 时空相关性 Top-K）', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          if (episodes.isEmpty)
            Text('暂无历史情景匹配条目。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Builder(
              builder: (_) {
                final maxSim = episodes.map((e) => e.similarity).reduce(math.max).clamp(0.1, 100.0);
                return Column(
                  children: [
                    for (final ep in episodes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${ep.stationName} · ${ep.ageDays < 1 ? '${(ep.ageDays * 24).toStringAsFixed(0)}h前' : '${ep.ageDays.toStringAsFixed(1)}d前'}'
                                    '${ep.prevExact ? ' · 精确衔接' : ''}${ep.directMatch ? ' · 同起点' : ''}',
                                    style: AppText.footnote.copyWith(color: c.label),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  'sim=${ep.similarity.toStringAsFixed(2)}',
                                  style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF38BDF8), fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: Container(
                                height: 3.5,
                                color: c.elev2,
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: (ep.similarity / maxSim).clamp(0.06, 1.0),
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(colors: [Color(0xFF0EA5E9), Color(0xFF34D399)]),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ZUserPolarRadarPainter extends CustomPainter {
  _ZUserPolarRadarPainter({required this.values});
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final maxR = math.min(cx, cy) - 10.0;
    final n = values.length;
    if (n < 3) return;

    final gridPaint = Paint()
      ..color = const Color(0x2894A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;

    // 3 concentric octagonal rings
    for (final ring in [0.33, 0.66, 1.0]) {
      final r = maxR * ring;
      final path = Path();
      for (var i = 0; i < n; i++) {
        final a = -math.pi / 2 + (i * 2 * math.pi / n);
        final pt = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }

    // Radial spokes
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + (i * 2 * math.pi / n);
      canvas.drawLine(Offset(cx, cy), Offset(cx + math.cos(a) * maxR, cy + math.sin(a) * maxR), gridPaint);
    }

    // Real z_user polygon
    final poly = Path();
    final pts = <Offset>[];
    for (var i = 0; i < n; i++) {
      final v = values[i].isFinite ? (values[i].abs() / 2.2).clamp(0.14, 1.0) : 0.14;
      final a = -math.pi / 2 + (i * 2 * math.pi / n);
      final pt = Offset(cx + math.cos(a) * maxR * v, cy + math.sin(a) * maxR * v);
      pts.add(pt);
      if (i == 0) {
        poly.moveTo(pt.dx, pt.dy);
      } else {
        poly.lineTo(pt.dx, pt.dy);
      }
    }
    poly.close();
    canvas.drawPath(poly, Paint()..color = const Color(0x4438BDF8));
    canvas.drawPath(
      poly,
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    for (var i = 0; i < pts.length; i++) {
      final col = values[i] >= 0 ? const Color(0xFF38BDF8) : const Color(0xFFA78BFA);
      canvas.drawCircle(pts[i], 2.6, Paint()..color = col);
    }
  }

  @override
  bool shouldRepaint(covariant _ZUserPolarRadarPainter old) => old.values != values;
}

class _BayesDumbbellPainter extends CustomPainter {
  _BayesDumbbellPainter({
    required this.prior,
    required this.posterior,
    required this.trackColor,
  });

  final double prior;
  final double posterior;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height * 0.5;
    final w = size.width;
    const pad = 5.0;
    final span = math.max(1.0, w - pad * 2);

    canvas.drawLine(
      Offset(pad, cy),
      Offset(w - pad, cy),
      Paint()
        ..color = trackColor
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    final x0 = pad + prior.clamp(0.0, 1.0) * span;
    final x1 = pad + posterior.clamp(0.0, 1.0) * span;
    final isLift = x1 >= x0;
    final beamCol = isLift ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    canvas.drawLine(
      Offset(x0, cy),
      Offset(x1, cy),
      Paint()
        ..color = beamCol
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
    // Prior hollow marker
    canvas.drawCircle(Offset(x0, cy), 3.3, Paint()..color = const Color(0xFF94A3B8));
    // Posterior glowing marker
    canvas.drawCircle(Offset(x1, cy), 5.2, Paint()..color = beamCol.withValues(alpha: 0.28));
    canvas.drawCircle(Offset(x1, cy), 3.4, Paint()..color = beamCol);
  }

  @override
  bool shouldRepaint(covariant _BayesDumbbellPainter old) =>
      old.prior != prior || old.posterior != posterior || old.trackColor != trackColor;
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.label, required this.value, required this.tint});
  final String label;
  final String value;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: c.elev2,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.separator, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.caption.copyWith(color: c.label2, fontSize: 9.5)),
            const SizedBox(height: 2),
            Text(value, style: AppText.footnote.copyWith(fontFamily: AppFonts.din, color: tint, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
