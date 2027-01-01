// 2026 次卡精算与方案对比：常规刷卡（满 90 元 9 折 + 公交换乘）vs 35/45/60/90 次卡，
// 超出次数「常规补差 / 续购最优（动态规划）」，调价对冲测算，常用方案与月度快照。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../data/engine/interaction_session.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../common/station_picker.dart';
import '../ride_log/pass_editor.dart';

class PlannerPage extends StatelessWidget {
  const PlannerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final d = ctl.state;
    final c = context.c;
    final route = ctl.passRoute();
    final valid = d.passInputMode == PassInputMode.manual || (route != null && route.stops > 0);
    final ev = ctl.evaluate();
    final hike = ctl.priceHikeComparison();
    final fare = ctl.passEffectiveFare();
    final maxTotal = ev.plans.map((p) => p.total).reduce((a, b) => a > b ? a : b);

    List<(String, Color)> linesOf(String stationName) {
      final sid = ctl.fullMap.stationID(stationName);
      final st = sid == null ? null : ctl.fullMap.station(sid);
      if (st == null) return const [];
      return [
        for (final lid in st.lineIDs)
          if (ctl.fullMap.line(lid) case final l?) (l.shortName, Color(l.colorArgb)),
      ];
    }

    return AppPage(
      title: '次卡精算',
      showBack: true,
      children: [
        if (!valid)
          const AppCard(
            child: EmptyHint(glyph: G.route, title: '暂时不能估算', message: '请更换起止站，或选择手动输入均价'),
          )
        else
          AppCard(
            padding: const EdgeInsets.all(LayoutToken.heroInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('每月最省方案', style: AppText.plate.copyWith(color: c.label2)),
                    ),
                    if (ev.bestPlan.tier case final tier?)
                      PillButton(
                        label: '按此录卡',
                        glyph: G.plus,
                        onTap: () => openPassEditor(context, initialRides: tier.rides),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: context.reduceMotion ? Duration.zero : Motion.slow,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: Text(
                    ev.bestPlan.title,
                    key: ValueKey(ev.bestPlan.id),
                    style: AppText.title.copyWith(color: c.label),
                  ),
                ),
                const SizedBox(height: Gap.x2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Money(ev.bestPlan.total, size: LayoutToken.monthlyCost),
                      ),
                    ),
                    if (ev.savingsVsRegular > 0.05)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('比常规每月省', style: AppText.caption.copyWith(color: c.label2)),
                          Money(ev.savingsVsRegular, size: 24, color: c.success),
                          Text(
                            '一年约 ¥${formatYuan(ev.annualSavingsVsRegular)}',
                            style: AppText.caption.copyWith(color: c.label3, fontWeight: FontWeight.w400),
                          ),
                        ],
                      ),
                  ],
                ),
                const TicketFold(),
                Text(ev.bestPlan.detailNote, style: AppText.footnote.copyWith(color: c.label2)),
              ],
            ),
          ),
        const SectionLabel('通勤参数'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Segmented<PassInputMode>(
                segments: [for (final m in PassInputMode.values) (m, m.label)],
                value: d.passInputMode,
                onChanged: ctl.setPassInputMode,
              ),
              const SizedBox(height: Gap.x3),
              AnimatedSwitcher(
                duration: context.reduceMotion ? Duration.zero : Motion.base,
                child: d.passInputMode == PassInputMode.station
                    ? Column(
                        key: const ValueKey('st'),
                        children: [
                          StationPair(
                            embedded: true,
                            origin: d.passOriginName,
                            dest: d.passDestName,
                            originLines: linesOf(d.passOriginName),
                            destLines: linesOf(d.passDestName),
                            onPickOrigin: () async {
                              final s = await pickStation(
                                context,
                                purpose: PickContext.planner,
                                title: '选择出发站',
                                current: d.passOriginName,
                                isOrigin: true,
                              );
                              if (s != null) ctl.setPassOrigin(s);
                            },
                            onPickDest: () async {
                              final s = await pickStation(
                                context,
                                purpose: PickContext.planner,
                                title: '选择到达站',
                                current: d.passDestName,
                                origin: d.passOriginName,
                              );
                              if (s != null) ctl.setPassDest(s);
                            },
                            onSwap: ctl.swapPassStations,
                          ),
                          const SizedBox(height: Gap.x2),
                          _StepRow(
                            label: '单程票价',
                            value: valid ? '¥${formatYuan(fare)}' : '待选站',
                            onStep: ctl.adjustPassFareOffset,
                            canDec: valid && d.passFareOffset > -5 && fare > 3,
                            canInc: valid && d.passFareOffset < 5,
                          ),
                        ],
                      )
                    : _StepRow(
                        key: const ValueKey('mn'),
                        label: '自定义平均单价',
                        value: '¥${d.manualFare.toStringAsFixed(1)}',
                        onStep: (s) => ctl.setManualFare(d.manualFare + s * 0.5),
                        canDec: d.manualFare > 3,
                        canInc: d.manualFare < 20,
                      ),
              ),
              _StepRow(
                label: '每月乘坐次数',
                value: '${d.monthlyRides} 次',
                onStep: (s) => ctl.setMonthlyRides(d.monthlyRides + s),
                canDec: d.monthlyRides > 1,
                canInc: d.monthlyRides < 150,
              ),
              Row(
                children: [
                  for (final (i, n) in const [22, 30, 44, 60, 90].indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Pressable(
                        onTap: () => ctl.setMonthlyRides(n),
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: d.monthlyRides == n ? c.accent : c.accentSoft,
                            shape: squircle(18) as OutlinedBorder,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                '$n 次',
                                style: AppText.subhead.copyWith(
                                  color: d.monthlyRides == n ? c.onAccent : c.accentText,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: Gap.x3),
              Text('公交接驳', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              Segmented<BusTransferMode>(
                segments: [for (final m in BusTransferMode.values) (m, m.label)],
                value: d.busMode,
                onChanged: ctl.setBusMode,
              ),
              AnimatedSize(
                duration: context.reduceMotion ? Duration.zero : Motion.slow,
                curve: Motion.emphasized,
                child: switch (d.busMode) {
                  BusTransferMode.none => const SizedBox(width: double.infinity),
                  BusTransferMode.perTrip => Padding(
                    padding: const EdgeInsets.only(top: Gap.x2),
                    child: Segmented<double>(
                      segments: const [(0.5, '单程 0.5'), (1.0, '单端 1'), (2.0, '两端 2')],
                      value: [0.5, 1.0, 2.0].contains(d.busPerTrip) ? d.busPerTrip : 1.0,
                      onChanged: ctl.setBusPerTrip,
                    ),
                  ),
                  BusTransferMode.monthly => _StepRow(
                    label: '每月换乘次数',
                    value: '${d.busMonthlyCount} 次',
                    onStep: (s) => ctl.setBusMonthlyCount(d.busMonthlyCount + s),
                    canDec: d.busMonthlyCount > 0,
                    canInc: d.busMonthlyCount < 200,
                  ),
                },
              ),
              if (d.busMode != BusTransferMode.none)
                _StepRow(
                  label: '公交单程票价',
                  value: '¥${formatYuan(d.busFare)}',
                  onStep: (s) => ctl.setBusFare(d.busFare + s),
                  canDec: d.busFare > 1,
                  canInc: d.busFare < 4,
                ),
              const SizedBox(height: Gap.x3),
              Text('超出套餐次数后', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              Segmented<OverflowStrategy>(
                segments: [for (final s in OverflowStrategy.values) (s, s.label)],
                value: d.overflowStrategy,
                onChanged: ctl.setOverflowStrategy,
              ),
            ],
          ),
        ),
        if (valid) ...[
          const SectionLabel('上下浮动 4 次会怎样？'),
          AppCard(
            child: Column(
              children: [
                for (final rides in {(d.monthlyRides - 4).clamp(1, 150), d.monthlyRides, (d.monthlyRides + 4).clamp(1, 150)})
                  Builder(
                    builder: (_) {
                      final best = rides == d.monthlyRides ? ev.bestPlan : ctl.evaluate(rides: rides).bestPlan;
                      return AnimatedContainer(
                        duration: context.reduceMotion ? Duration.zero : Motion.base,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                        decoration: BoxDecoration(
                          color: rides == d.monthlyRides ? c.accentSoft : null,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Text('$rides 次', style: AppText.subhead.copyWith(color: c.label2)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(best.shortTitle, style: AppText.bodyStrong.copyWith(color: c.label)),
                            ),
                            Money(best.total, size: 19),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          const SectionLabel('方案对比'),
          AppCard(
            child: Column(
              children: [for (final p in ev.plans) _PlanRow(plan: p, best: p.id == ev.bestPlan.id, max: maxTotal)],
            ),
          ),
          if (hike != null) ...[
            const SectionLabel('2026 调价对冲'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Metric(label: '调价前每月', value: formatYuan(hike.oldTotal), unit: '元'),
                      ),
                      const SizedBox(width: Gap.x2),
                      Expanded(
                        child: Metric(label: '调价后常规', value: formatYuan(hike.newRegularTotal), unit: '元', color: c.warning),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.x3),
                  Text('换成最优方案后', style: AppText.footnote.copyWith(color: c.label2)),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('对冲涨幅 ', style: AppText.body.copyWith(color: c.label)),
                      RollingNumber('${hike.hedgePercent}', style: AppText.num(28), color: c.success),
                      Text(' %', style: AppText.body.copyWith(color: c.label)),
                      Expanded(
                        child: Text(
                          hike.netDelta <= 0 ? '反而每月省 ¥${formatYuan(-hike.netDelta)}' : '仍多花 ¥${formatYuan(hike.netDelta)}',
                          textAlign: TextAlign.right,
                          style: AppText.subhead.copyWith(color: hike.netDelta <= 0 ? c.success : c.warning),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.x2),
                  ProgressTrack(value: hike.hedgePercent / 100, color: c.success),
                ],
              ),
            ),
          ],
          const SizedBox(height: Gap.x4),
          Row(
            children: [
              Expanded(
                child: MorphButton(
                  label: '保存为常用方案',
                  tone: ButtonTone.secondary,
                  successLabel: '已保存',
                  onPressed: () {
                    ctl.saveCurrentProfile('');
                    return true;
                  },
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: MorphButton(
                  label: '记录本月快照',
                  tone: ButtonTone.secondary,
                  successLabel: '已记录',
                  onPressed: () {
                    ctl.recordCurrentPassSnapshot();
                    return true;
                  },
                ),
              ),
            ],
          ),
        ],
        if (d.savedProfiles.isNotEmpty) ...[
          const SectionLabel('常用方案'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
            child: Column(
              children: [
                for (final p in d.savedProfiles)
                  _ListItem(
                    title: p.name,
                    subtitle: '${p.routeLabel} · ${p.monthlyRides} 次/月 · ${p.busShortLabel}',
                    onTap: () {
                      ctl.applyProfile(p);
                      context.toast('已应用方案「${p.name}」');
                    },
                    onDelete: () {
                      ctl.deleteProfile(p.id);
                      context.toast(
                        '已删除方案「${p.name}」',
                        kind: ToastKind.info,
                        action: ToastAction(label: '撤销', onTap: () => ctl.restoreProfile(p)),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
        if (d.passSnapshots.isNotEmpty) ...[
          const SectionLabel('月度快照'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
            child: Column(
              children: [
                for (final s in d.passSnapshots)
                  _ListItem(
                    title: s.title,
                    subtitle: '${s.routeSummary} · ${s.bestPlanTitle} ¥${formatYuan(s.bestCost)} · 省 ¥${formatYuan(s.savings)}',
                    onDelete: () {
                      ctl.deletePassSnapshot(s.id);
                      context.toast(
                        '已删除快照「${s.title}」',
                        kind: ToastKind.info,
                        action: ToastAction(label: '撤销', onTap: () => ctl.restorePassSnapshot(s)),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.label, required this.value, required this.onStep, required this.canDec, required this.canInc});
  final String label;
  final String value;
  final ValueChanged<int> onStep;
  final bool canDec;
  final bool canInc;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: AppText.body.copyWith(color: c.label2)),
        ),
        RollingNumber(value, style: AppText.num(17), color: c.label),
        const SizedBox(width: Gap.x2),
        Stepper(onChanged: onStep, canDec: canDec, canInc: canInc),
      ],
    );
  }
}

/// 方案行：水平条长度 = 月总价，最优方案高亮并带「最省」标签。
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.plan, required this.best, required this.max});
  final PlanEvaluation plan;
  final bool best;
  final double max;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tint = Color(plan.tint);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: Text(plan.shortTitle, style: AppText.bodyStrong.copyWith(color: c.label)),
              ),
              if (best) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: ShapeDecoration(color: c.success.withValues(alpha: 0.16), shape: squircle(6) as OutlinedBorder),
                  child: Text('最省', style: AppText.caption.copyWith(color: c.success)),
                ),
              ],
              const SizedBox(width: 8),
              RollingNumber(
                '¥${formatYuan(plan.total)}',
                style: AppText.num(17, weight: best ? FontWeight.w700 : FontWeight.w400),
                color: best ? c.label : c.label2,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ProgressTrack(
            value: max <= 0 ? 0 : plan.total / max,
            color: best ? c.success : Color.lerp(c.label3, tint, 0.35)!.withValues(alpha: c.isDark ? 0.55 : 0.45),
            height: best ? 9 : 7,
          ),
          const SizedBox(height: 4),
          Text(
            '${plan.subtitle} · ${plan.detailNote}${plan.breakEvenRides != null ? ' · 第 ${plan.breakEvenRides} 次起回本' : ''}',
            style: AppText.footnote.copyWith(color: c.label2),
          ),
        ],
      ),
    );
  }
}

class _ListItem extends StatelessWidget {
  const _ListItem({required this.title, required this.subtitle, this.onTap, required this.onDelete});
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: AppText.body.copyWith(color: c.label)),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.footnote.copyWith(color: c.label2),
                ),
              ],
            ),
          ),
          Pressable(
            onTap: onDelete,
            semanticLabel: '删除',
            child: SizedBox.square(
              dimension: Gap.hit,
              child: Center(child: GlyphIcon(G.trash, size: 18, color: c.danger)),
            ),
          ),
        ],
      ),
    );
    return SwipeDeleteRow(
      onDelete: onDelete,
      child: onTap == null ? content : Pressable(onTap: onTap, scale: .985, elastic: false, child: content),
    );
  }
}
