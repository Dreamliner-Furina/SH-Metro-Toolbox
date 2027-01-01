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
        ? '可按回放结果调整建议'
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
        _Comparison('出发站', report?.startPolicy),
        const SizedBox(height: Gap.x3),
        _Comparison('目的地', report?.endPolicy),
        const SizedBox(height: Gap.x2),
        Text(
          '从第 9 笔开始比较，时间相同的行程不计分。至少比较 12 次、有 4 次可学习样本，首选多命中至少 2 次、前三不退步且最近 8 次首选不落后才启用。神经网络须同时胜过规则和统计。回放按行程时间模拟，不能还原补录先后或预测未来表现。',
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
              KeyValue('优化器与梯度', '${report?.optimizerBytes ?? 0} B'),
              KeyValue('最多关注的近期行程', '${LocalDestinationRanker.window}'),
              const SizedBox(height: Gap.x2),
              Text('模型在后台计算，权重只驻留本机内存。可在上一级关闭，不影响手动查票或记账。', style: AppText.footnote.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x4),
              Text('本次使用', style: AppText.bodyStrong.copyWith(color: c.label)),
              KeyValue('当前情境', ctl.currentActivity),
              KeyValue('下一操作试猜', ctl.session.next?.title ?? '暂不预测'),
              KeyValue('下一操作命中 / 已预测', '${ctl.session.hits} / ${ctl.session.trials}'),
              KeyValue('选站首选 / 前三 / 已选', '${ctl.session.first} / ${ctl.session.three} / ${ctl.session.selections}'),
              Text(
                '仅统计打开选站面板后改选的上海起止站，含搜索后的选择。不保存输入文字。筛选选站的短期统计在后台清除。票价页另存最近查询，可手动清空。查询不训练行程模型。',
                style: AppText.footnote.copyWith(color: c.label2),
              ),
              const SizedBox(height: Gap.x2),
              KeyValue('下一页命中 / 已预测', '${trips.hits} / ${trips.trials}'),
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
                  message: '以前的行程和查询不再用于选站和训练。账本、固定路线、查询记录和次卡不变。此时间分界会写入备份。',
                ) ||
                !context.mounted) {
              return;
            }
            ctl.restartLearning();
            context.toast('已清除模型，保留所有乘车记录');
          },
        ),
        PillButton(
          label: '删除学习数据并关闭',
          tone: ButtonTone.danger,
          onTap: () async {
            if (!await confirmRemoval(
                  context,
                  '删除学习数据并关闭',
                  confirmLabel: '滑动删除',
                  message: '清除本机模型、会话与最近查询，关闭个性化和学习。保留账本、固定路线、当前选站与手动方案，已导出的备份不变。重新开启后仅学习分界之后的行程。',
                ) ||
                !context.mounted) {
              return;
            }
            ctl.deleteLearningData();
            context.toast('已关闭学习，保留乘车账本');
          },
        ),
      ],
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison(this.title, this.score);
  final String title;
  final TaskPolicy? score;
  @override
  Widget build(BuildContext context) {
    final s = score?.served;
    final n = s?.samples ?? 0;
    final c = context.c;
    final enabled = score?.enabled ?? false;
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
            row('按当时策略', s.learnedFirst, s.learnedThree, c.accentText),
            const SizedBox(height: Gap.x3),
            Text('改排 ${score!.switches} 次，多猜对 ${score!.wins} 次，少猜对 ${score!.losses} 次。', style: AppText.footnote.copyWith(color: c.label2)),
            Text(
              n < ReplayScore.minimum
                  ? '再比较 ${ReplayScore.minimum - n} 次才能判断。'
                  : '统计${score!.stats.enabled ? '可用' : '观察中'} · 神经网络${score!.allowNeural ? '可用' : '观察中'}',
              style: AppText.footnote.copyWith(color: c.label2),
            ),
          ],
        ],
      ),
    );
  }
}
