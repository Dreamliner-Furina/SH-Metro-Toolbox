// AMIE 混合智能深度观测模块（动态计算路由、贝叶斯先验/后验、情景记忆检索、
// 个人潜状态 z_user 演化、Fixed-Share 专家权重、期望效用与主动弃权）。
// 明确区分贝叶斯共轭更新、情景记忆更新、无梯度潜状态更新与反向传播训练。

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
                  style: AppText.caption2.copyWith(
                    fontFamily: AppText.numFont,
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
                  style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: const Color(0xFF10B981), fontWeight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            obs != null && obs.routingReason.isNotEmpty
                ? obs.routingReason
                : '尚未执行路由采样。点击「测试推理」或在首页/票价页选站后将展示动态计算路由轨迹。',
            style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
          ),

          // Latency split & Expert Fusion Weights
          if (obs != null) ...[
            const SizedBox(height: Gap.x3),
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
                _MiniPill(label: '后验熵 H', value: obs.posteriorEntropy.toStringAsFixed(2), tint: const Color(0xFFF59E0B)),
              ],
            ),
            const SizedBox(height: Gap.x3),
            // Fixed-Share Expert Weight Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Fixed-Share 专家融合 · 贝叶斯 ${(obs.bayesWeight * 100).toStringAsFixed(0)}%',
                  style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: const Color(0xFF10B981)),
                ),
                Text(
                  'AMIE-ANP ${(obs.neuralWeight * 100).toStringAsFixed(0)}%',
                  style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: const Color(0xFF0EA5E9)),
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

          // Expected Utility & Active Abstention Box
          if (util != null) ...[
            const SizedBox(height: Gap.x3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: (util.abstained ? const Color(0xFFF59E0B) : const Color(0xFF10B981)).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(RadiusToken.inner),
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
                        style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: c.label, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(util.reason, style: AppText.caption2.copyWith(color: c.label2)),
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
                ('个人潜状态 z_user (0梯度)', '‖z‖₂=${(amie?.lastZUserNorm ?? 0.0).toStringAsFixed(2)}', const Color(0xFF818CF8)),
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
                        color: c.fill3,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.separator, width: 0.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(k, style: AppText.caption2.copyWith(color: c.label2, fontSize: 10)),
                          const SizedBox(height: 2),
                          Text(v, style: AppText.footnote.copyWith(fontFamily: AppText.numFont, color: col, fontWeight: FontWeight.w700)),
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
          // 1. Personal Latent User State z_user Spectrum
          Row(
            children: [
              Expanded(
                child: Text('无梯度个人潜状态 z_user（前 8 维谱）', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
              ),
              Text(
                '‖z‖₂=${(obs?.zUserNorm ?? amie?.lastZUserNorm ?? 0.0).toStringAsFixed(2)}',
                style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: const Color(0xFF818CF8), fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          if (zHead.isEmpty)
            Text('历史行程为 0 时个人潜状态 z_user 为零向量，第 1 笔行程后实时聚合更新。', style: AppText.footnote.copyWith(color: c.label2))
          else
            SizedBox(
              height: 54,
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
                                  heightFactor: (zHead[i].abs() / 2.2).clamp(0.08, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: zHead[i] >= 0 ? const Color(0xFF38BDF8) : const Color(0xFF818CF8),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text('d$i', style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: c.label3, fontSize: 9)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // 2. Bayesian Prior -> Posterior Update Inspection
          Text('贝叶斯先验 → 后验概率更新', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          if (topCand.isEmpty)
            Text('触发推理后展示各候选站的全局先验 P₀ 与层次 Dirichlet 后验 P_bayes 对比。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Column(
              children: [
                for (final cand in topCand) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: 78,
                        child: Text(
                          cand.stationName,
                          style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            _DualBar(label: 'P₀', value: cand.pPrior, color: const Color(0xFF94A3B8)),
                            const SizedBox(height: 3),
                            _DualBar(label: '后验', value: cand.pBayes, color: const Color(0xFF10B981)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(cand.pPrior * 100).toStringAsFixed(0)}%→${(cand.pBayes * 100).toStringAsFixed(0)}%',
                        style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: c.label2),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                ],
              ],
            ),

          Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: Gap.x3), color: c.separator),

          // 3. Flashback / REPLAY Episodic Memory Retrieval Hits
          Text('情景记忆检索（Flashback 时空相关性 Top-K）', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.x2),
          if (episodes.isEmpty)
            Text('暂无历史情景匹配条目。', style: AppText.footnote.copyWith(color: c.label2))
          else
            Column(
              children: [
                for (final ep in episodes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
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
                          style: AppText.caption2.copyWith(fontFamily: AppText.numFont, color: const Color(0xFF38BDF8), fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DualBar extends StatelessWidget {
  const _DualBar({required this.label, required this.value, required this.color});
  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Container(
        height: 4,
        color: c.fill2,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0.015, 1.0),
          child: Container(color: color),
        ),
      ),
    );
  }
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
          color: c.fill3,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.separator, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.caption2.copyWith(color: c.label2, fontSize: 9.5)),
            const SizedBox(height: 2),
            Text(value, style: AppText.footnote.copyWith(fontFamily: AppText.numFont, color: tint, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
