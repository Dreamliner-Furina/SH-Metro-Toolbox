// 票价页：起止站 → 2026 新票价（视觉主角）、调价前后对比、换乘路线、月度次卡参考、热门与最近查询。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../data/network/metro_network.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../common/station_picker.dart';
import '../planner/planner_page.dart';
import '../policy/policy_page.dart';
import '../ride_log/ride_log_page.dart';
import '../settings/settings_page.dart';

class FarePage extends StatelessWidget {
  const FarePage({super.key, required this.bottomInset});
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final d = ctl.state;
    final c = context.c;
    final route = ctl.calcRoute();
    final fare = ctl.calcEffectiveFare();
    final delta = route == null ? 0 : route.fare2026 - route.fareOld;
    // 首页参考：按 44 次 / 月，常规刷卡 vs 45 次卡
    final ref = ctl.engine.evaluate(d, rides: 44, fare: fare.toDouble());

    return AppPage(
      title: '票价',
      subtitle: '2026.12.01 起执行的分段里程票价',
      bottomInset: bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      children: [
        StationPair(
          origin: d.calcOriginName,
          dest: d.calcDestName,
          onPickOrigin: () async {
            final s = await pickStation(context, title: '选择出发站', current: d.calcOriginName);
            if (s != null) ctl.setCalcOrigin(s);
          },
          onPickDest: () async {
            final s = await pickStation(context, title: '选择到达站', current: d.calcDestName);
            if (s != null) ctl.setCalcDest(s);
          },
          onSwap: ctl.swapCalcStations,
        ),
        const SizedBox(height: Gap.x3),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('单程票价', style: AppText.subhead.copyWith(color: c.label2)),
              const Spacer(),
              Pressable(
                onTap: () => pushPage(context, (_) => const PolicyPage()),
                child: SizedBox(
                  height: Gap.hit,
                  child: Row(children: [
                    Text('规则', style: AppText.subhead.copyWith(color: c.accentText)),
                    GlyphIcon(G.chevron, size: 14, color: c.accentText),
                  ]),
                ),
              ),
            ]),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Money(fare.toDouble(), size: 64),
              const SizedBox(width: Gap.x3),
              if (delta != 0 && d.calcFareOffset == 0)
                _DeltaChip(delta: delta)
              else if (d.calcFareOffset != 0)
                Pressable(onTap: ctl.resetCalcFareOffset, child: _OffsetChip(offset: d.calcFareOffset)),
              const Spacer(),
              Stepper(
                onChanged: ctl.adjustCalcFareOffset,
                canDec: d.calcFareOffset > -5 && fare > 3,
                canInc: d.calcFareOffset < 5,
              ),
            ]),
            const SizedBox(height: Gap.x3),
            if (route != null) ...[
              Row(children: [
                _Fact(value: route.distanceKm.toStringAsFixed(1), unit: 'km', label: '最短里程'),
                _Fact(value: '${route.stops}', unit: '站', label: '途经'),
                _Fact(value: '${route.transferCount}', unit: '次', label: '换乘'),
                _Fact(value: '¥${route.fareOld}', unit: '', label: '调价前'),
              ]),
              const SizedBox(height: Gap.x3),
              _RouteStrip(route: route, network: ctl.network),
            ],
          ]),
        ),
        const SizedBox(height: Gap.x3),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('按每月 44 次通勤估算', style: AppText.subhead.copyWith(color: c.label2)),
            const SizedBox(height: Gap.x2),
            Row(children: [
              Expanded(child: KeyValue('常规刷卡（含满 90 元 9 折）', '¥${formatYuan(ref.regularPlan.total)}')),
            ]),
            KeyValue('最优：${ref.bestPlan.shortTitle}', '¥${formatYuan(ref.bestPlan.total)}', strong: true),
            if (ref.savingsVsRegular > 0.05) KeyValue('每月可省', '¥${formatYuan(ref.savingsVsRegular)}', vColor: c.success, strong: true),
          ]),
        ),
        const SizedBox(height: Gap.x3),
        Row(children: [
          Expanded(
            flex: 3,
            child: MorphButton(
              label: '带入次卡精算',
              glyph: G.chart,
              onPressed: () async {
                ctl.applyCalcRouteToPassPlanner();
                await pushPage(context, (_) => const PlannerPage());
                return false;
              },
            ),
          ),
          const SizedBox(width: Gap.x2),
          Expanded(
            flex: 2,
            child: MorphButton(
              label: '登记此程',
              tone: ButtonTone.secondary,
              onPressed: () async {
                await pushPage(context, (_) => RideLogPage(initialOrigin: d.calcOriginName, initialDest: d.calcDestName));
                return false;
              },
            ),
          ),
        ]),
        const SectionLabel('热门通勤线路'),
        _RouteChips(
          routes: [for (final r in popularRoutes) (r.$1, r.$2)],
          onTap: (o, t) => ctl.setCalcRoute(o, t),
        ),
        if (d.recentQueries.isNotEmpty) ...[
          SectionLabel('最近查询', trailing: Pressable(onTap: ctl.clearRecentQueries, child: SizedBox(height: Gap.hit, child: Center(child: Text('清除', style: AppText.subhead.copyWith(color: c.accentText)))))),
          _RouteChips(
            routes: [for (final q in d.recentQueries.take(8)) (q.originName, q.destName)],
            onTap: (o, t) => ctl.setCalcRoute(o, t),
          ),
        ],
      ],
    );
  }
}

class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.delta});
  final int delta;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final up = delta > 0;
    final col = up ? c.warning : c.success;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: col.withValues(alpha: 0.14), shape: squircle(8) as OutlinedBorder),
      child: Text('较旧规 ${up ? '+' : '−'}¥${delta.abs()}', style: AppText.caption.copyWith(color: col)),
    );
  }
}

class _OffsetChip extends StatelessWidget {
  const _OffsetChip({required this.offset});
  final int offset;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(8) as OutlinedBorder),
      child: Text('已微调 ${offset > 0 ? '+' : ''}$offset · 复位', style: AppText.caption.copyWith(color: c.accentText)),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.value, required this.unit, required this.label});
  final String value;
  final String unit;
  final String label;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          RollingNumber(value, style: AppText.num(19), color: c.label),
          if (unit.isNotEmpty) Text(' $unit', style: AppText.caption.copyWith(color: c.label2)),
        ]),
        const SizedBox(height: 2),
        Text(label, style: AppText.caption.copyWith(color: c.label3, fontWeight: FontWeight.w400)),
      ]),
    );
  }
}

/// 换乘路线条：每段线路一节彩色胶囊，宽度按站数分配，进入时自左向右生长。
class _RouteStrip extends StatelessWidget {
  const _RouteStrip({required this.route, required this.network});
  final MetroRouteResult route;
  final MetroCompactNetwork network;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (route.segments.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TweenAnimationBuilder<double>(
        key: ValueKey('${route.originID}-${route.destinationID}'),
        tween: Tween(begin: context.reduceMotion ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 700),
        curve: Motion.emphasized,
        builder: (_, t, __) => ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: t,
            child: Row(children: [
              for (final s in route.segments)
                Expanded(
                  flex: s.stops,
                  child: Container(
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(color: Color(network.line(s.lineID)!.colorArgb), borderRadius: BorderRadius.circular(3)),
                  ),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: Gap.x3),
      for (final s in route.segments)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            LineBadge(label: network.line(s.lineID)!.shortName, color: Color(network.line(s.lineID)!.colorArgb), size: LineBadgeSize.small),
            const SizedBox(width: Gap.x2),
            Expanded(
              child: Text('${network.station(s.fromStationID)!.name} → ${network.station(s.toStationID)!.name}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.footnote.copyWith(color: c.label)),
            ),
            Text('${s.stops} 站', style: AppText.num(12, weight: FontWeight.w400).copyWith(color: c.label2)),
          ]),
        ),
    ]);
  }
}

class _RouteChips extends StatelessWidget {
  const _RouteChips({required this.routes, required this.onTap});
  final List<(String, String)> routes;
  final void Function(String, String) onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(spacing: Gap.x2, runSpacing: 0, children: [
      for (final r in routes)
        Pressable(
          onTap: () => onTap(r.$1, r.$2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Gap.hit),
            child: Center(
              widthFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: 9),
                decoration: ShapeDecoration(color: c.elev1, shape: squircle(Radii.chip) as OutlinedBorder),
                child: Text('${r.$1} ↔ ${r.$2}', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w400)),
              ),
            ),
          ),
        ),
    ]);
  }
}
