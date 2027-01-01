// 票价页：起止站 → 2026 新票价（视觉主角）、调价前后对比、换乘路线、月度次卡参考、热门与最近查询。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../data/network/metro_network.dart';
import '../../data/trivia/metro_trivia.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../services/composite_location_service.dart';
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
    // 月度参考联动精算页设置的月乘车次数（默认 44 次）
    final refRides = d.monthlyRides;
    final ref = ctl.engine.evaluate(d, rides: refRides, fare: fare.toDouble());
    final estMinutes = route == null ? 0 : (route.distanceKm / 34.0 * 60 + route.stops * 0.55 + route.transferCount * 4.0).round().clamp(2, 240);

    List<(String, Color)> linesOf(String stationName) {
      final sid = ctl.fullMap.stationID(stationName);
      final st = sid == null ? null : ctl.fullMap.station(sid);
      if (st == null) return const [];
      return [
        for (final lid in st.lineIDs)
          if (ctl.fullMap.line(lid) case final l?) (l.shortName, Color(l.colorArgb)),
      ];
    }

    final liveLoc = ctl.liveLocation;
    final smartDests = ctl.predictDestinations(cityId: 'SH', origin: d.calcOriginName, limit: 6);

    return AppPage(
      title: '票价',
      bottomInset: bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      children: [
        _LocationQuickStrip(
          location: liveLoc,
          locating: ctl.isLocating,
          currentOrigin: d.calcOriginName,
          onRefresh: () async {
            final res = await ctl.refreshCompositeLocation(requestPermissionIfNeeded: true, allowIpFallback: true);
            if (!context.mounted) return;
            if (res == null) {
              context.toast('未能获取定位，请检查系统定位权限', kind: ToastKind.info);
            } else if (res.city.id == 'SH' && res.nearestStation != null && ctl.network.stationID(res.nearestStation!.name) != null) {
              final near = res.nearestStation!.name;
              var dest = d.calcDestName;
              if (dest == near) {
                final pred = ctl.predictDestinations(cityId: 'SH', origin: near, limit: 1);
                if (pred.isNotEmpty) dest = pred.first.stationName;
              }
              ctl.setCalcRoute(near, dest);
              context.toast('已定位到最近车站：$near');
            } else {
              context.toast('当前位于 ${res.shortLabel}', kind: ToastKind.info);
            }
          },
          onUseNearest: liveLoc != null &&
                  liveLoc.city.id == 'SH' &&
                  liveLoc.nearestStation != null &&
                  liveLoc.nearestStation!.name != d.calcOriginName &&
                  ctl.network.stationID(liveLoc.nearestStation!.name) != null
              ? () {
                  final near = liveLoc.nearestStation!.name;
                  var dest = d.calcDestName;
                  if (dest == near) {
                    final pred = ctl.predictDestinations(cityId: 'SH', origin: near, limit: 1);
                    if (pred.isNotEmpty) dest = pred.first.stationName;
                  }
                  ctl.setCalcRoute(near, dest);
                }
              : null,
        ),
        const SizedBox(height: Gap.x2),
        StationPair(
          origin: d.calcOriginName,
          dest: d.calcDestName,
          originLines: linesOf(d.calcOriginName),
          destLines: linesOf(d.calcDestName),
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
        if (route == null || route.stops == 0)
          AppCard(
            child: EmptyHint(glyph: G.route, title: route == null ? '暂无可用路线' : '请选择不同的起止站'),
          )
        else ...[
          AppCard(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('单程票价', style: AppText.plate.copyWith(color: c.label2)),
                    const Spacer(),
                    Transform.translate(
                      offset: const Offset(10, 0),
                      child: Pressable(
                        onTap: () => pushPage(context, (_) => const PolicyPage()),
                        semanticLabel: '票价规则',
                        child: SizedBox.square(
                          dimension: Gap.hit,
                          child: Center(child: GlyphIcon(G.info, size: 20, color: c.accentText)),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Money(fare.toDouble(), size: LayoutToken.fare),
                            const SizedBox(width: Gap.x3),
                            if (delta != 0 && d.calcFareOffset == 0)
                              _DeltaChip(delta: delta)
                            else if (d.calcFareOffset != 0)
                              Pressable(
                                semanticLabel: '恢复原票价',
                                onTap: ctl.resetCalcFareOffset,
                                child: SizedBox(
                                  height: Gap.hit,
                                  child: Center(child: _OffsetChip(offset: d.calcFareOffset)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(4, 0),
                      child: Stepper(
                        onChanged: ctl.adjustCalcFareOffset,
                        canDec: d.calcFareOffset > -5 && fare > 3,
                        canInc: d.calcFareOffset < 5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Fact(value: '~$estMinutes', unit: '分', label: '约在途', align: CrossAxisAlignment.start),
                    _Fact(value: route.distanceKm.toStringAsFixed(1), unit: 'km', label: '最短里程', align: CrossAxisAlignment.center),
                    _Fact(value: '${route.stops}', unit: '站', label: '途经', align: CrossAxisAlignment.center),
                    _Fact(value: '${route.transferCount}', unit: '次', label: '换乘', align: CrossAxisAlignment.center),
                    _Fact(value: '¥${route.fareOld}', unit: '', label: '调价前', align: CrossAxisAlignment.end),
                  ],
                ),
                const TicketFold(),
                _RouteStrip(route: route, network: ctl.network),
                () {
                  final virtualHits = <String>[
                    for (final sid in route.stationIDs)
                      if (ctl.network.station(sid)?.name case final n? when MetroTrivia.virtualTransferStations.contains(n)) n,
                  ];
                  if (virtualHits.isEmpty || route.transferCount == 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: Gap.x1, bottom: Gap.x2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: Gap.x2),
                      decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(12) as OutlinedBorder),
                      child: Row(
                        children: [
                          GlyphIcon(G.sparkle, size: 14, color: c.accentText),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '途经虚拟换乘站（${virtualHits.join(' / ')}）：30 分钟内出站换乘连续计费，计次票仅扣 1 次。',
                              style: AppText.caption.copyWith(color: c.accentText, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
              ],
            ),
          ),
          const SizedBox(height: Gap.x3),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('月度估算 · $refRides 次', style: AppText.subhead.copyWith(color: c.label2)),
                    ),
                    if (ref.savingsVsRegular > .05)
                      Text('省 ¥${formatYuan(ref.savingsVsRegular)}', style: AppText.bodyStrong.copyWith(color: c.success)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: _Cost(label: '常规刷卡', value: ref.regularPlan.total),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 8, right: 8, top: 14),
                      child: GlyphIcon(G.chevron, size: 18, color: c.label3),
                    ),
                    Expanded(
                      child: _Cost(label: ref.bestPlan.shortTitle, value: ref.bestPlan.total, best: true),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: MorphButton(
                  label: '次卡精算',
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
                    await pushPage(
                      context,
                      (_) => RideLogPage(initialOrigin: d.calcOriginName, initialDest: d.calcDestName, fareOffset: d.calcFareOffset),
                    );
                    return false;
                  },
                ),
              ),
            ],
          ),
        ],
        if (smartDests.isNotEmpty) ...[
          const SectionLabel('智能目的地 · 结合位置与节律'),
          Wrap(
            spacing: Gap.x2,
            runSpacing: Gap.x2,
            children: [
              for (final s in smartDests)
                Pressable(
                  onTap: () => ctl.setCalcRoute(d.calcOriginName, s.stationName),
                  scale: 0.95,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: ShapeDecoration(color: c.elev1, shape: squircle(14) as OutlinedBorder),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(s.stationName, style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(6) as OutlinedBorder),
                          child: Text(s.reasonTag, style: AppText.caption.copyWith(color: c.accentText, fontSize: 10.5)),
                        ),
                        if (s.estimatedFare != null) ...[
                          const SizedBox(width: 5),
                          Text('¥${s.estimatedFare}', style: AppText.num(12).copyWith(color: c.label2)),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SectionLabel('热门通勤'),
        _RouteChips(routes: [for (final r in popularRoutes) (r.$1, r.$2)], onTap: (o, t) => ctl.setCalcRoute(o, t)),
        if (d.recentQueries.isNotEmpty) ...[
          SectionLabel(
            '最近查询',
            trailing: Pressable(
              onTap: ctl.clearRecentQueries,
              child: SizedBox(
                height: Gap.hit,
                child: Center(
                  child: Text('清除', style: AppText.subhead.copyWith(color: c.accentText)),
                ),
              ),
            ),
          ),
          _RouteChips(
            routes: [for (final q in d.recentQueries.take(8)) (q.originName, q.destName)],
            onTap: (o, t) =>
                ctl.setCalcRoute(o, t, d.recentQueries.firstWhere((q) => q.originName == o && q.destName == t).fareOffset),
          ),
        ],
      ],
    );
  }
}

class _LocationQuickStrip extends StatelessWidget {
  const _LocationQuickStrip({
    required this.location,
    required this.locating,
    required this.currentOrigin,
    required this.onRefresh,
    this.onUseNearest,
  });

  final CompositeLocationResult? location;
  final bool locating;
  final String currentOrigin;
  final VoidCallback onRefresh;
  final VoidCallback? onUseNearest;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final loc = location;
    final label = locating
        ? '正在定位附近车站…'
        : (loc != null ? loc.shortLabel : '点此开启 GPS / IP 复合定位，默认就近选站');
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: Gap.x2),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: loc == null ? c.label3 : (loc.precision == LocationPrecision.gps ? c.success : c.accent),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: Gap.x2),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.footnote.copyWith(color: loc == null ? c.label2 : c.label, fontWeight: FontWeight.w500),
            ),
          ),
          if (onUseNearest != null) ...[
            const SizedBox(width: Gap.x1),
            Pressable(
              onTap: onUseNearest,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(10) as OutlinedBorder),
                child: Text('设为出发', style: AppText.caption.copyWith(color: c.accentText, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
          const SizedBox(width: 4),
          Pressable(
            onTap: locating ? null : onRefresh,
            semanticLabel: '刷新定位',
            child: SizedBox(
              width: 34,
              height: 34,
              child: Center(child: GlyphIcon(G.sync, size: 15, color: c.accentText)),
            ),
          ),
        ],
      ),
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
      child: Text('微调 ${offset > 0 ? '+' : ''}$offset ↺', style: AppText.caption.copyWith(color: c.accentText)),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.value, required this.unit, required this.label, this.align = CrossAxisAlignment.start});
  final String value;
  final String unit;
  final String label;
  final CrossAxisAlignment align;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fitAlign = switch (align) {
      CrossAxisAlignment.end => Alignment.centerRight,
      CrossAxisAlignment.center => Alignment.center,
      _ => Alignment.centerLeft,
    };
    return Expanded(
      child: Column(
        crossAxisAlignment: align,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: fitAlign,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                RollingNumber(value, style: AppText.num(19), color: c.label),
                if (unit.isNotEmpty) Text(' $unit', style: AppText.caption.copyWith(color: c.label2)),
              ],
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: fitAlign,
            child: Text(
              label,
              maxLines: 1,
              style: AppText.caption.copyWith(color: c.label3, fontWeight: FontWeight.w400),
            ),
          ),
        ],
      ),
    );
  }
}

/// 轨道按区间数等比分配，换乘站共用一个节点。
class _RouteStrip extends StatelessWidget {
  const _RouteStrip({required this.route, required this.network});
  final MetroRouteResult route;
  final MetroCompactNetwork network;

  @override
  Widget build(BuildContext context) {
    var offset = 0;
    final rows = <Widget>[];
    final colors = <Color>[];
    for (final s in route.segments) {
      final line = network.line(s.lineID)!;
      final color = Color(line.colorArgb);
      colors.add(color);
      final stations = route.stationIDs.skip(offset).take(s.stops + 1).map((id) => network.station(id)!).toList();
      rows.add(
        _Leg(
          key: ValueKey((route.originID, route.destinationID, s.id)),
          stations: stations,
          lineID: s.lineID,
          network: network,
          color: color,
          label: line.shortName,
        ),
      );
      offset += s.stops;
    }
    return Column(
      children: [
        RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            key: ValueKey((route.originID, route.destinationID)),
            tween: Tween(begin: 0, end: 1),
            duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 820),
            curve: Curves.easeInOutCubic,
            builder: (_, t, _) =>
                CustomPaint(size: const Size(double.infinity, 20), painter: _JourneyPainter(route, colors, context.c, t)),
          ),
        ),
        ...rows,
      ],
    );
  }
}

class _JourneyPainter extends CustomPainter {
  _JourneyPainter(this.route, this.colors, this.palette, this.t);
  final MetroRouteResult route;
  final List<Color> colors;
  final AppColors palette;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final width = size.width - 16;
    final y = size.height / 2;
    final head = 8 + width * t;
    double x = 8;
    paint
      ..color = palette.elev2
      ..strokeWidth = 5;
    canvas.drawLine(Offset(x, y), Offset(width + 8, y), paint);
    final nodes = <double>[x];
    for (var i = 0; i < route.segments.length; i++) {
      final n = route.segments[i].stops;
      final step = width / route.stops;
      final end = x + n * step;
      if (x < head) {
        canvas.drawLine(Offset(x, y), Offset(head.clamp(x, end), y), paint..color = colors[i]);
        if (step > 8) {
          for (var j = 1; j < n && x + j * step < head; j++) {
            canvas.drawCircle(Offset(x + j * step, y), 1.2, paint..color = palette.elev1);
          }
        }
      }
      nodes.add(end);
      x = end;
    }
    for (final node in nodes) {
      canvas.drawCircle(Offset(node, y), 5, paint..color = node <= head + 0.01 ? palette.label : palette.elev2);
      canvas.drawCircle(Offset(node, y), 2.6, paint..color = palette.elev1);
    }
    if (t < 1) {
      canvas.drawCircle(Offset(head, y), 9, paint..color = palette.accentSoft);
      canvas.drawCircle(Offset(head, y), 5, paint..color = palette.accentText);
    }
  }

  @override
  bool shouldRepaint(_JourneyPainter old) => old.t != t || old.route != route || old.palette != palette;
}

class _Leg extends StatefulWidget {
  const _Leg({
    super.key,
    required this.stations,
    required this.lineID,
    required this.network,
    required this.color,
    required this.label,
  });
  final List<MetroStation> stations;
  final int lineID;
  final MetroCompactNetwork network;
  final Color color;
  final String label;
  @override
  State<_Leg> createState() => _LegState();
}

class _LegState extends State<_Leg> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final stops = widget.stations;
    final duration = context.reduceMotion ? Duration.zero : Motion.slow;
    return Column(
      children: [
        Semantics(
          expanded: _open,
          child: Pressable(
            onTap: () => setState(() => _open = !_open),
            scale: 0.985,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Gap.hit),
              child: Row(
                children: [
                  LineBadge(label: widget.label, color: widget.color),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Text('${stops.first.name} → ${stops.last.name}', style: AppText.subhead.copyWith(color: c.label)),
                  ),
                  Text('${stops.length - 1} 站', style: AppText.footnote.copyWith(color: c.label2)),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: duration,
                    curve: Motion.standard,
                    child: GlyphIcon(G.chevronDown, size: 16, color: c.label2),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          alignment: Alignment.topCenter,
          duration: duration,
          curve: Motion.standard,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Column(
                  children: [
                    for (var i = 0; i < stops.length; i++)
                      Row(
                        children: [
                          SizedBox(
                            width: 26,
                            height: 32,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Positioned(
                                  top: i == 0 ? 16 : 0,
                                  bottom: i == stops.length - 1 ? 16 : 0,
                                  width: 3,
                                  child: ColoredBox(color: widget.color),
                                ),
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.elev1,
                                    border: Border.all(color: widget.color, width: 2.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: Gap.x2),
                          Expanded(
                            child: Text(
                              stops[i].name,
                              style: AppText.subhead.copyWith(color: i == 0 || i == stops.length - 1 ? c.label : c.label2),
                            ),
                          ),
                          for (final lid in stops[i].lineIDs.where((id) => id != widget.lineID).take(3))
                            if (widget.network.line(lid) case final l?)
                              Padding(
                                padding: const EdgeInsets.only(left: 3),
                                child: LineBadge(label: l.shortName, color: Color(l.colorArgb), size: LineBadgeSize.small),
                              ),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _RouteChips extends StatelessWidget {
  const _RouteChips({required this.routes, required this.onTap});
  final List<(String, String)> routes;
  final void Function(String, String) onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(
      spacing: Gap.x2,
      runSpacing: 0,
      children: [
        for (final r in routes)
          Pressable(
            onTap: () {
              final scroll = Scrollable.of(context).position;
              onTap(r.$1, r.$2);
              if (context.reduceMotion) {
                scroll.jumpTo(0);
              } else {
                scroll.animateTo(0, duration: Motion.slow, curve: Motion.standard);
              }
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Gap.hit),
              child: Center(
                widthFactor: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: 9),
                  decoration: ShapeDecoration(color: c.elev1, shape: squircle(Radii.chip) as OutlinedBorder),
                  child: Text(
                    '${r.$1} ↔ ${r.$2}',
                    style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w400),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Cost extends StatelessWidget {
  const _Cost({required this.label, required this.value, this.best = false});
  final String label;
  final double value;
  final bool best;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppText.footnote.copyWith(color: context.c.muted)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Money(value, size: 32, color: best ? context.c.success : context.c.label),
      ),
    ],
  );
}
