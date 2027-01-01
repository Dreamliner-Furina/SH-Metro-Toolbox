import 'package:flutter/widgets.dart';

import '../../data/engine/local_destination_ranker.dart';
import '../../data/engine/trip_transformer.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

class LearningPage extends StatelessWidget {
  const LearningPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final report = ctl.learningReport;
    final count = ctl.trainingTrips.length;
    final status = !ctl.learningEnabled
        ? '已关闭'
        : ctl.trainingFailed
        ? '训练未完成，使用规则'
        : ctl.training
        ? '正在本机学习…'
        : count < 8
        ? '再记录 ${8 - count} 笔行程开始学习'
        : ctl.rankerReady
        ? '模型已参与选站建议'
        : '规则排序 · 继续观察';
    final trips = ctl.navigation;
    return AppPage(
      title: '本机学习',
      showBack: true,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GlyphIcon(G.sparkle, size: 20, color: c.accentText),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: context.reduceMotion ? Duration.zero : Motion.base,
                      child: Text(
                        status,
                        key: ValueKey(status),
                        style: AppText.headline.copyWith(color: c.label),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  RollingNumber('$count', style: AppText.num(42)),
                  Expanded(
                    child: Text(' / ${LocalDestinationRanker.maxHistory} 笔可用行程', style: AppText.footnote.copyWith(color: c.label2)),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x2),
              ProgressTrack(value: count / LocalDestinationRanker.maxHistory, color: c.accent),
              const SizedBox(height: Gap.x3),
              Text('只取上海计价网内的起止站和时间。模拟通知、自动补出的返程、未来行程都不参与。', style: AppText.footnote.copyWith(color: c.label2, height: 1.45)),
            ],
          ),
        ),
        const SectionLabel('历史回放'),
        Text(
          '先按之前的记录猜出发站，再给出实际出发站猜目的地，最后学习这一程。下方只比较历史行程排序，不含定位、固定路线和查询加分。',
          style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
        ),
        const SizedBox(height: Gap.x3),
        _Comparison('出发站', report?.origins),
        const SizedBox(height: Gap.x3),
        _Comparison('目的地', report?.destinations),
        const SizedBox(height: Gap.x2),
        Text(
          '从第 9 笔开始比较，同时登记的同一时刻不计分。至少比较 12 次、有效学习 4 次，模型首选多命中至少 2 次，且前三名不退步，才允许调整顺序。最近 8 次首选输给规则就暂停。回放成绩不代表未来命中率。',
          style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
        ),
        const SectionLabel('运行与隐私'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('双头 Transformer', style: AppText.bodyStrong.copyWith(color: c.label)),
              KeyValue('可训练参数', '${TripTransformer.parameters}'),
              KeyValue('当前权重', '${report?.bytes ?? 0} B'),
              KeyValue('最多关注的近期行程', '${LocalDestinationRanker.window}'),
              const SizedBox(height: Gap.x2),
              Text('模型在后台计算，权重只驻留本机内存。可在上一级关闭，不影响手动查票或记账。', style: AppText.footnote.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x4),
              Text('下一页预加载', style: AppText.bodyStrong.copyWith(color: c.label)),
              KeyValue('本次命中 / 已预测', '${trips.hits} / ${trips.trials}'),
              Text('单独根据最近的标签切换预测下一页。只提前准备路线或最多两张车头图，不自动跳转。应用进入后台时清除这段记忆。', style: AppText.footnote.copyWith(color: c.label2)),
            ],
          ),
        ),
        const SizedBox(height: Gap.x3),
        PillButton(
          label: '从现在重新学习',
          onTap: () async {
            if (!await confirmRemoval(
                  context,
                  '重新学习选站偏好',
                  confirmLabel: '滑动重新学习',
                  message: '以前的行程不再用于选站和训练。账本、固定路线、查询记录和次卡不变。此时间分界会写入备份。',
                ) ||
                !context.mounted) {
              return;
            }
            ctl.restartLearning();
            context.toast('已清除模型，保留所有乘车记录');
          },
        ),
      ],
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison(this.title, this.score);
  final String title;
  final ReplayScore? score;
  @override
  Widget build(BuildContext context) {
    final s = score;
    final n = s?.samples ?? 0;
    final c = context.c;
    final enabled = s?.enabled ?? false;
    Widget row(String label, int first, int three, Color tone) => Padding(
      padding: const EdgeInsets.only(top: Gap.x3),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: AppText.subhead.copyWith(color: c.label)),
              ),
              Text('首选 $first · 前三 $three', style: AppText.footnote.copyWith(color: tone)),
            ],
          ),
          const SizedBox(height: 6),
          ProgressTrack(value: n == 0 ? 0 : first / n, color: tone),
        ],
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: AppText.station.copyWith(color: c.label)),
              ),
              Text(enabled ? '允许微调' : '沿用规则', style: AppText.subhead.copyWith(color: enabled ? c.success : c.label2)),
            ],
          ),
          const SizedBox(height: Gap.x1),
          Text(n == 0 ? '尚无可比较的行程' : '共 $n 次 · 横条为首选命中比例', style: AppText.footnote.copyWith(color: c.label2)),
          if (s != null && n > 0) ...[
            row('原有规则', s.ruleFirst, s.ruleThree, c.label2),
            row('加入模型', s.learnedFirst, s.learnedThree, c.accentText),
            const SizedBox(height: Gap.x3),
            Text(
              n < ReplayScore.minimum
                  ? '还需 ${ReplayScore.minimum - n} 次回放才能判断。'
                  : s.recentDecline
                  ? '最近 8 次首选少命中 ${-s.recentGain} 次，暂时沿用规则。'
                  : s.updates < 4
                  ? '目前可学习的不同选项较少。'
                  : s.learnedThree < s.ruleThree
                  ? '前三名命中减少，继续沿用规则。'
                  : s.learnedFirst < s.ruleFirst + 2
                  ? '首选还没有稳定优势。'
                  : '首选多命中 ${s.learnedFirst - s.ruleFirst} 次。',
              style: AppText.footnote.copyWith(color: c.label2),
            ),
          ],
        ],
      ),
    );
  }
}
