// 首页：当前次卡状态（剩余次数 / 有效天数 / 回本进度）、一键 +1、工具入口、留存卡。

import 'package:flutter/widgets.dart';

import '../../data/engine/commute_mental_model.dart';
import '../../data/models/models.dart';
import '../../data/trivia/metro_trivia.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import 'metro_scene.dart';
import '../common/station_picker.dart';
import '../archive/archive_page.dart';
import '../planner/planner_page.dart';
import '../policy/policy_page.dart';
import '../ride_log/pass_editor.dart';
import '../ride_log/ride_log_page.dart';
import '../settings/permissions_page.dart';
import '../settings/settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.bottomInset, required this.onJumpToMap, required this.onOpenFare});
  final double bottomInset;
  final VoidCallback onJumpToMap;
  final VoidCallback onOpenFare;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  (int, String?, int)? _snapshotKey;
  String? _pendingId;
  SmartDestination? _preview;
  bool _selecting = false;

  Future<void> _route(String? from) async {
    if (_selecting) return;
    _selecting = true;
    try {
      final origin = from ?? await pickStation(context, title: '从哪里出发？', isOrigin: true);
      if (origin == null || !mounted) return;
      final dest = await pickStation(context, title: '从${origin}出发，去哪里？', origin: origin);
      if (dest == null || !mounted) return;
      if (dest == origin) {
        context.toast('起点和终点相同，请重新选站');
        return;
      }
      ToolboxScope.read(context).setCalcRoute(origin, dest);
      widget.onOpenFare();
    } finally {
      _selecting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final d = ctl.state;
    final pass = d.purchasedPass;
    final prefs = d.preferences;
    final useGreenLivery = prefs.trainLivery == TrainLiveryPreference.line2;
    final s = ctl.purchasedPassSummary();
    final ms = ctl.rideMilestoneSummary();
    final fp = ctl.footprintSummary();
    final c = context.c;
    final rides = ctl.visibleRides;
    final pending = ctl.multiCity ? d.pendingAutoRides : d.pendingAutoRides.where((r) => r.cityId == 'SH').toList();
    final selectedPending = pending.indexWhere((r) => r.id == _pendingId);
    final pendingIndex = selectedPending < 0 ? 0 : selectedPending;
    final last = rides.firstOrNull;
    final hasMilestonesOnly = !pass.isRegistered && rides.isNotEmpty;
    final statusColor = switch (pass.statusText()) {
      '生效中' => c.success,
      '已过期' => c.danger,
      _ => c.warning,
    };

    final liveLoc = ctl.liveLocation;
    final nearby = (liveLoc?.distanceMeters ?? 9999) <= 1200 ? ctl.nearestShanghaiStation : null;
    final now = nowMillis();
    final previous = liveLoc == null && last?.cityId == 'SH' ? ctl.eligibleRides(now).firstOrNull : null;
    final nearSh = nearby ?? (previous != null && now - previous.date < 10 * 3600000 ? previous.destName : null);
    final key = (ctl.suggestionRevision, nearSh, now ~/ 900000);
    if (!TickerMode.valuesOf(context).enabled) {
      _snapshotKey = null;
      _preview = null;
    } else if (key != _snapshotKey) {
      _snapshotKey = key;
      _preview = null;
      if (prefs.personalized && nearSh != null) {
        final choices = ctl.predictDestinations(origin: nearSh, limit: 2);
        final best = choices.firstOrNull;
        // Leave close calls in the picker. Never surface a saved place name,
        // a generic hub, or an exploratory guess on the home screen.
        if (best != null &&
            !d.savedPlaces.any((p) => p.stationName == best.stationName) &&
            best.score >= 4 &&
            (choices.length == 1 || best.score > choices[1].score * 1.25)) {
          _preview = best;
        }
      }
    }
    final quickPred = _preview;

    return AppPage(
      title: '申通工具箱',
      bottomInset: widget.bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      children: [
        if (ctl.saveFailed || ctl.loadError != null) ...[
          AppCard(
            accentBar: c.danger,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ctl.loadError ?? '未能保存最新更改。请检查剩余空间并重试，退出前可在设置中导出备份。', style: AppText.body.copyWith(color: c.danger)),
                if (ctl.loadError == null) PillButton(label: '重新保存', onTap: ctl.retrySave),
              ],
            ),
          ),
          const SizedBox(height: Gap.x3),
        ],
        Row(
          children: [
            Expanded(
              child: AppCard(
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: 14),
                onTap: () => _route(nearby),
                child: Row(
                  children: [
                    GlyphIcon(G.search, size: 20, color: c.accentText),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Text(
                        nearby == null ? '选站查路线与票价' : '从 $nearby 出发',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(color: c.label),
                      ),
                    ),
                    GlyphIcon(G.arrowRight, size: 16, color: c.label2),
                  ],
                ),
              ),
            ),
            const SizedBox(width: Gap.x2),
            Pressable(
              semanticLabel: '打开线路图',
              onTap: widget.onJumpToMap,
              child: Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(Radii.card) as OutlinedBorder),
                child: GlyphIcon(G.map, size: 23, color: c.accentText),
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.x3),
        if (pending.isNotEmpty) ...[
          _PendingAutoRidesBanner(
            key: ValueKey(pending[pendingIndex].id),
            pending: pending,
            index: pendingIndex,
            onStep: (delta) => setState(() => _pendingId = pending[(pendingIndex + delta) % pending.length].id),
          ),
          const SizedBox(height: Gap.x3),
        ],
        if (d.pinnedRoutes.isNotEmpty) ...[
          SizedBox(
            height: Gap.hit,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: d.pinnedRoutes.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gap.x2),
              itemBuilder: (_, i) {
                final q = d.pinnedRoutes[i];
                return PillButton(
                  label: '${q.originName} → ${q.destName}',
                  glyph: G.route,
                  onTap: () {
                    ctl.setCalcRoute(q.originName, q.destName, q.fareOffset);
                    widget.onOpenFare();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: Gap.x2),
        ],
        if (nearSh != null &&
            quickPred != null &&
            pending.isEmpty &&
            !d.pinnedRoutes.any((q) => q.originName == nearSh && q.destName == quickPred.stationName)) ...[
          _NearbyQuickCommuteCard(
            origin: nearSh,
            distanceMeters: nearby == null ? null : liveLoc?.distanceMeters,
            dest: quickPred.stationName,
            reasonTag: quickPred.reasonTag,
            fare: quickPred.estimatedFare,
            onPreview: () {
              ctl.setCalcRoute(nearSh, quickPred.stationName);
              widget.onOpenFare();
            },
          ),
          const SizedBox(height: Gap.x3),
        ],
        if (!pass.isRegistered && !hasMilestonesOnly) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(11) as OutlinedBorder),
                      child: Center(child: GlyphIcon(G.fare, size: 20, color: c.accentText)),
                    ),
                    const SizedBox(width: Gap.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('记录第一程', style: AppText.station.copyWith(color: c.label)),
                          Text('有次卡可跟踪余量，无次卡也能记行程。', style: AppText.footnote.copyWith(color: c.label2)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x3),
                MetroScene(initialLivery: useGreenLivery ? 1 : 0),
                const SizedBox(height: Gap.x4),
                MorphButton(
                  label: '登记乘车',
                  glyph: G.route,
                  onPressed: () {
                    pushPage(context, (_) => const RideLogPage());
                    return false;
                  },
                ),
                const SizedBox(height: Gap.x2),
                PillButton(
                  label: '录入次卡',
                  onTap: () async {
                    await openPassEditor(context);
                  },
                ),
              ],
            ),
          ),
          if (!prefs.onboardingHintDismissed && !prefs.autoRecordEnabled && d.rideLogs.isEmpty && pending.isEmpty) ...[
            const SizedBox(height: Gap.x3),
            _FirstUseGuideCard(
              aiEnabled: prefs.personalized && prefs.neuralRanking,
              onOpenPermissions: () => pushPage(context, (_) => const PermissionsPage()),
              onDismiss: ctl.dismissOnboardingHint,
            ),
          ],
        ] else if (hasMilestonesOnly)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(10) as OutlinedBorder),
                      child: Center(child: GlyphIcon(G.route, size: 18, color: c.accentText)),
                    ),
                    const SizedBox(width: Gap.x3),
                    Expanded(
                      child: Text('乘车里程碑', style: AppText.station.copyWith(color: c.label)),
                    ),
                    Text('普通刷卡模式', style: AppText.caption.copyWith(color: c.label2)),
                  ],
                ),
                const SizedBox(height: Gap.x4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('上海记录里程', style: AppText.caption.copyWith(color: c.label2)),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              RollingNumber(ms.totalDistanceKm.toStringAsFixed(1), style: AppText.num(42), color: c.label),
                              Text(' km', style: AppText.footnote.copyWith(color: c.label2)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('已记录乘车', style: AppText.caption.copyWith(color: c.label2)),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            RollingNumber('${ms.totalRides}', style: AppText.num(28), color: c.label),
                            Text(' 次', style: AppText.footnote.copyWith(color: c.label2)),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x3),
                MiniMetroRail(
                  progress: ms.monthDiscountProgress,
                  color: ms.monthDiscountTriggered ? c.success : c.accent,
                  useGreenLivery: useGreenLivery,
                ),
                const SizedBox(height: Gap.x2),
                _ProgressLine(
                  label: '本月满 90 元 9 折',
                  value: ms.monthDiscountProgress,
                  trailing: ms.monthDiscountTriggered ? '已享 9 折' : '¥${formatYuan(ms.currentMonthSpend)} / ¥90',
                  color: ms.monthDiscountTriggered ? c.success : c.accent,
                ),
                const SizedBox(height: Gap.x4),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Metric(
                          label: '上海常规实付',
                          value: formatYuan(s.normalTotalWithBus),
                          unit: '元',
                          caption: (s.beforeTransferSaved + s.afterTransferSaved + s.monthDiscountSaved) > 0.05
                              ? '优惠已省 ¥${formatYuan(s.beforeTransferSaved + s.afterTransferSaved + s.monthDiscountSaved)}'
                              : '含 9 折与公交换乘',
                        ),
                      ),
                      const SizedBox(width: Gap.x2),
                      Expanded(
                        child: Metric(
                          label: '上海足迹',
                          value: '${ms.visitedStationCount}',
                          unit: '站',
                          caption: '乘坐过 ${ms.riddenLineNames.length} 条线路',
                        ),
                      ),
                    ],
                  ),
                ),
                if (ms.riddenLineNames.isNotEmpty) ...[
                  const SizedBox(height: Gap.x3),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final n in ms.riddenLineNames.take(12))
                        if (ctl.fullMap.lineID(n) case final int id)
                          LineBadge(
                            label: ctl.fullMap.line(id)!.shortName,
                            color: Color(ctl.fullMap.line(id)!.colorArgb),
                            size: LineBadgeSize.small,
                          ),
                    ],
                  ),
                ],
                const SizedBox(height: Gap.x3),
                Container(height: 0.5, color: c.separator),
                const SizedBox(height: Gap.x2),
                Row(
                  children: [
                    Expanded(
                      child: Text('已购电子计次票？添加后新记录自动计次', style: AppText.footnote.copyWith(color: c.label2)),
                    ),
                    const SizedBox(width: Gap.x2),
                    PillButton(label: '添加次卡', glyph: G.plus, onTap: () => openPassEditor(context)),
                  ],
                ),
              ],
            ),
          )
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _StatusDot(color: statusColor, pulsing: pass.statusText() == '生效中'),
                    const SizedBox(width: 6),
                    Text(pass.statusText(), style: AppText.subhead.copyWith(color: statusColor)),
                    if (pass.isRegistered) ...[
                      Text('  ·  ', style: AppText.subhead.copyWith(color: c.label3)),
                      Expanded(
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _period(pass),
                            style: AppText.num(13, weight: FontWeight.w400).copyWith(color: c.label2),
                          ),
                        ),
                      ),
                    ],
                    Pressable(
                      semanticLabel: '修改次卡',
                      onTap: () => openPassEditor(context),
                      child: SizedBox.square(
                        dimension: Gap.hit,
                        child: Center(child: GlyphIcon(G.edit, size: 21, color: c.accentText)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x2),
                Text('${pass.totalRides} 次电子计次票', style: AppText.station.copyWith(color: c.label)),
                const SizedBox(height: Gap.x4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('剩余可用', style: AppText.caption.copyWith(color: c.label2)),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              RollingNumber(pass.isRegistered ? '${s.remainingRides}' : '—', style: AppText.num(48), color: c.label),
                              Text(' / ${s.totalRides} 次', style: AppText.footnote.copyWith(color: c.label2)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('有效期剩余', style: AppText.caption.copyWith(color: c.label2)),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            RollingNumber(
                              '${s.remainingDays}',
                              style: AppText.num(28),
                              color: s.remainingDays <= 3 && pass.isRegistered ? c.warning : c.label,
                            ),
                            Text(' 天', style: AppText.footnote.copyWith(color: c.label2)),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x3),
                MiniMetroRail(progress: s.ridesProgress, color: c.accent, useGreenLivery: useGreenLivery),
                const SizedBox(height: Gap.x2),
                _PassBreakdown(
                  summary: s,
                  child: Column(
                    children: [
                      _ProgressLine(
                        label: '次数消耗',
                        value: s.ridesProgress,
                        trailing: '${s.usedRides}/${s.totalRides} 次',
                        color: c.accent,
                        divisions: s.totalRides,
                      ),
                      const SizedBox(height: Gap.x3),
                      _ProgressLine(
                        label: '回本进度',
                        value: s.breakEvenProgress,
                        trailing: '${(s.breakEvenProgress * 100).round()}%',
                        color: s.isBrokenEven ? c.success : c.warning,
                      ),
                      const SizedBox(height: Gap.x4),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Metric(
                                label: '次卡支出',
                                value: formatYuan(s.passTotalWithBus),
                                unit: '元',
                                caption: s.usedRides > 0
                                    ? '已折合 ¥${(s.passPrice / s.usedRides).toStringAsFixed(2)}/次'
                                    : (s.hasBusTransfers ? '含公交 ¥${formatYuan(s.passBusCashCost)}' : '纯地铁次卡成本'),
                              ),
                            ),
                            const SizedBox(width: Gap.x2),
                            Expanded(
                              child: Metric(
                                label: s.isBrokenEven ? '已回本，净省' : '常规刷卡等值',
                                value: formatYuan(s.isBrokenEven ? s.netSavingsVsPass : s.effectivePassRecovered),
                                unit: '元',
                                color: s.isBrokenEven ? c.success : null,
                                caption: s.isBrokenEven
                                    ? '对比常规刷卡'
                                    : '距回本 ¥${formatYuan((s.passPrice - s.effectivePassRecovered).clamp(0, 9999))}',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Gap.x3),
                    ],
                  ),
                ),
                _PassPaceBanner(summary: s, isExpired: pass.isExpired(), onArchive: () => pushPage(context, (_) => const ArchivePage())),
              ],
            ),
          ),
        if (pass.isRegistered || hasMilestonesOnly) ...[
          const SizedBox(height: Gap.x3),
          MorphButton(
            label: '登记乘车',
            tone: ButtonTone.primary,
            glyph: G.plus,
            onPressed: () async {
              await pushPage(context, (_) => const RideLogPage());
              return false;
            },
          ),
        ],
        if (last != null) ...[
          SectionLabel(
            '最近行程',
            trailing: Pressable(
              onTap: () => pushPage(context, (_) => const RideLogPage()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Text('全部 ${rides.length} 笔 ›', style: AppText.footnote.copyWith(color: c.accentText)),
              ),
            ),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (last.cityId != 'SH') ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(6) as OutlinedBorder),
                        child: Text(ctl.cityAtlas.cityShort(last.cityId), style: AppText.caption.copyWith(color: c.accentText)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text('${last.originName} → ${last.destName}', style: AppText.headline.copyWith(color: c.label)),
                    ),
                    Text('¥${last.singleFare}', style: AppText.num(17).copyWith(color: c.label)),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (last.cityId == 'SH')
                      for (final n in last.actualLineNames)
                        if (ctl.fullMap.lineID(n) case final int id)
                          LineBadge(
                            label: ctl.fullMap.line(id)!.shortName,
                            color: Color(ctl.fullMap.line(id)!.colorArgb),
                            size: LineBadgeSize.small,
                          ),
                    if (last.busTransferBadge != null) Text(last.busTransferBadge!, style: AppText.caption.copyWith(color: c.label2)),
                  ],
                ),
                const SizedBox(height: Gap.x2),
                Row(
                  children: [
                    Expanded(
                      child: MorphButton(
                        label: '再记一次',
                        glyph: G.repeat,
                        tone: ButtonTone.secondary,
                        successLabel: '已 +1',
                        onPressed: () {
                          final r = ctl.quickRepeatRide(last, reverse: false);
                          context.toast(
                            '已登记 ${r.originName} → ${r.destName}',
                            action: ToastAction(label: '撤销', onTap: ctl.undoRegistration(d)),
                          );
                          return true;
                        },
                      ),
                    ),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: MorphButton(
                        label: '记返程',
                        glyph: G.swap,
                        tone: ButtonTone.secondary,
                        successLabel: '已 +1',
                        onPressed: () {
                          final r = ctl.quickRepeatRide(last, reverse: true);
                          context.toast(
                            '已登记 ${r.originName} → ${r.destName}',
                            action: ToastAction(label: '撤销', onTap: ctl.undoRegistration(d)),
                          );
                          return true;
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SectionLabel('工具与测算'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(
            children: [
              NavRow(glyph: G.chart, title: '次卡精算', onTap: () => pushPage(context, (_) => const PlannerPage())),
              _Divider(),
              NavRow(
                glyph: G.map,
                tint: c.success,
                title: '线路足迹',
                subtitle: '已点亮 ${fp.checkedSegmentCount}/${fp.totalSegmentCount} 段 · ${fp.checkedDistanceKm.toStringAsFixed(1)} km',
                onTap: widget.onJumpToMap,
              ),
              _Divider(),
              NavRow(
                glyph: G.archive,
                tint: c.warning,
                title: '次卡留存',
                subtitle: d.archivedPasses.isEmpty ? null : '已留存 ${d.archivedPasses.length} 张',
                onTap: () => pushPage(context, (_) => const ArchivePage()),
              ),
              _Divider(),
              NavRow(glyph: G.info, tint: c.label2, title: '票价与次卡规则', onTap: () => pushPage(context, (_) => const PolicyPage())),
            ],
          ),
        ),
        if (prefs.showHomeTrivia) ...[const SectionLabel('轨交小百科'), const _TriviaCard()],
      ],
    );
  }

  static String _period(PurchasedMetroPass p) {
    final a = p.activationLocalDate, e = p.expirationLocalDate;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(a.month)}.${two(a.day)}–${two(e.month)}.${two(e.day)}';
  }
}

/// 首页顶部「自动捕获待确认」浮卡（半自动模式，或全自动模式下缺站名降级的行程）。
class _PendingAutoRidesBanner extends StatelessWidget {
  const _PendingAutoRidesBanner({super.key, required this.pending, required this.index, required this.onStep});
  final int index;
  final ValueChanged<int> onStep;
  final List<PendingAutoRide> pending;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final first = pending[index];
    final suggested = ctl.suggestRouteForPending(first);
    final origin = first.originName ?? suggested?.$1;
    final dest = first.destName ?? suggested?.$2;
    final canQuickConfirm = first.isComplete && ctl.canPriceRide(first.cityId, first.originName!, first.destName!, first.deductedAmount);
    final dt = DateTime.fromMillisecondsSinceEpoch(first.timestamp);
    String two(int v) => v.toString().padLeft(2, '0');

    return AppCard(
      accentBar: c.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(G.sparkle, size: 15, color: c.accentText),
              const SizedBox(width: 6),
              if (first.cityId != 'SH') ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(6) as OutlinedBorder),
                  child: Text(ctl.cityAtlas.cityName(first.cityId), style: AppText.caption.copyWith(color: c.accentText, fontSize: 10.5)),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  first.isLocationInferred
                      ? '定位推测 · 请核对'
                      : first.sourcePackage == 'ios.shortcut.url' || first.sourcePackage == 'shmetro.deeplink'
                      ? '外部链接 · 请核对'
                      : pending.length == 1
                      ? '自动捕获到 1 笔新行程'
                      : '待确认行程',
                  style: AppText.subhead.copyWith(color: c.accentText, fontWeight: FontWeight.w600),
                ),
              ),
              Text('${two(dt.month)}.${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}', style: AppText.caption.copyWith(color: c.label2)),
            ],
          ),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${first.originName ?? "补出发站"} → ${first.destName ?? "补到达站"}',
                  style: AppText.headline.copyWith(color: c.label),
                ),
              ),
              if (first.deductedAmount != null)
                Text('实扣 ¥${formatYuan(first.deductedAmount!)}', style: AppText.num(15).copyWith(color: c.label2)),
            ],
          ),
          if (pending.length > 1)
            Row(
              children: [
                Pressable(
                  semanticLabel: '上一笔待确认',
                  onTap: () => onStep(-1),
                  child: SizedBox.square(
                    dimension: Gap.hit,
                    child: Center(child: GlyphIcon(G.back, size: 16, color: c.accentText)),
                  ),
                ),
                Expanded(
                  child: Text(
                    '第 ${index + 1} 笔  /  共 ${pending.length} 笔',
                    textAlign: TextAlign.center,
                    style: AppText.footnote.copyWith(color: c.label2),
                  ),
                ),
                Pressable(
                  semanticLabel: '下一笔待确认',
                  onTap: () => onStep(1),
                  child: SizedBox.square(
                    dimension: Gap.hit,
                    child: Center(child: GlyphIcon(G.chevron, size: 16, color: c.accentText)),
                  ),
                ),
              ],
            ),
          if (!first.isComplete && suggested != null) ...[
            const SizedBox(height: Gap.x1),
            Text('历史候选  ${suggested.$1} → ${suggested.$2}，请核对后入账', style: AppText.footnote.copyWith(color: c.label2)),
          ],
          if (first.hasBusBefore || first.hasBusAfter) ...[
            const SizedBox(height: 4),
            Text(
              first.hasBusBefore && first.hasBusAfter
                  ? '已自动联动前后 120 分钟公交换乘（−¥2）'
                  : (first.hasBusBefore ? '已自动联动进站前公交换乘（−¥1）' : '已自动联动出站后公交换乘（−¥1）'),
              style: AppText.caption.copyWith(color: c.success),
            ),
          ],
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              if (canQuickConfirm) ...[
                Expanded(
                  child: MorphButton(
                    label: '确认入账',
                    glyph: G.check,
                    onPressed: () {
                      final before = ctl.state;
                      final r = ctl.confirmPendingAutoRide(first.id, originOverride: origin, destOverride: dest);
                      if (r != null) {
                        context.toast(
                          '已入账 ${r.originName} → ${r.destName}',
                          action: ToastAction(
                            label: '撤销',
                            onTap: ctl.undoRegistration(before, restore: first),
                          ),
                        );
                      }
                      return true;
                    },
                  ),
                ),
                const SizedBox(width: Gap.x2),
              ],
              PillButton(
                label: canQuickConfirm ? '修改' : '补全并确认',
                onTap: () async {
                  final draft = PassRideRecord(
                    cityId: first.cityId,
                    date: first.timestamp,
                    originName: origin ?? '',
                    destName: dest ?? '',
                    singleFare: first.deductedAmount?.round() ?? 0,
                    hasBusBefore: first.hasBusBefore,
                    hasBusAfter: first.hasBusAfter,
                    busFare: first.busFare,
                  );
                  final edited = await openSheet<PassRideRecord>(
                    context,
                    (sheet) => SheetBody(
                      title: '核对${ctl.cityAtlas.cityName(first.cityId)}行程',
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!first.isComplete)
                              Padding(
                                padding: const EdgeInsets.only(bottom: Gap.x3),
                                child: Text(
                                  suggested == null ? '通知中缺少车站，请补全后再确认。' : '未识别的车站已按历史行程预填，请核对。',
                                  style: AppText.footnote.copyWith(color: c.warning),
                                ),
                              ),
                            RideForm(
                              initial: draft,
                              pending: true,
                              initialOrigin: draft.originName,
                              initialDest: draft.destName,
                              submitLabel: '确认入账',
                              allowRoundTrip: false,
                              onSubmit: (ride, _) async => Navigator.of(sheet).pop(ride),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  if (edited == null || !context.mounted) return;
                  final before = ctl.state;
                  final r = ctl.confirmPendingAutoRide(first.id, edited: edited);
                  if (r != null) {
                    context.toast(
                      '已入账 ${r.originName} → ${r.destName}',
                      action: ToastAction(
                        label: '撤销',
                        onTap: ctl.undoRegistration(before, restore: first),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(width: 6),
              PillButton(
                label: '忽略',
                tone: ButtonTone.danger,
                onTap: () {
                  final before = ctl.state;
                  ctl.dismissPendingAutoRide(first.id);
                  context.toast(
                    '已忽略本次行程',
                    action: ToastAction(
                      label: '撤销',
                      onTap: ctl.undoRegistration(before, restore: first),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 首页智能出行感知条：GPS 检测到在某地铁站附近时，结合心智模型给出 路线预览，确认登记之前不计入账本。
class _NearbyQuickCommuteCard extends StatelessWidget {
  const _NearbyQuickCommuteCard({
    required this.origin,
    required this.dest,
    required this.reasonTag,
    required this.fare,
    required this.onPreview,
    this.distanceMeters,
  });

  final String origin;
  final String dest;
  final String reasonTag;
  final int? fare;
  final double? distanceMeters;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final distText = distanceMeters == null
        ? '上次到达'
        : (distanceMeters! >= 1000 ? '约 ${(distanceMeters! / 1000).toStringAsFixed(1)} km' : '约 ${distanceMeters!.round()} m');
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x3),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: ShapeDecoration(color: c.success.withValues(alpha: 0.14), shape: squircle(10) as OutlinedBorder),
            child: Center(child: GlyphIcon(G.sparkle, size: 17, color: c.success)),
          ),
          const SizedBox(width: Gap.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$distText · $reasonTag', style: AppText.caption.copyWith(color: c.label2)),
                const SizedBox(height: 2),
                Text(fare == null ? '$origin → $dest' : '$origin → $dest · ¥$fare', style: AppText.bodyStrong.copyWith(color: c.label)),
              ],
            ),
          ),
          const SizedBox(width: Gap.x2),
          PillButton(label: '查路线', tone: ButtonTone.primary, onTap: onPreview),
        ],
      ),
    );
  }
}

/// 首页已购次卡的通勤节奏提醒与满额快捷归档。
class _PassPaceBanner extends StatelessWidget {
  const _PassPaceBanner({required this.summary, required this.isExpired, required this.onArchive});
  final PurchasedPassUsageSummary summary;
  final bool isExpired;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final String text;
    final Color tone;
    final bool showArchive;

    if (summary.remainingRides == 0) {
      text = '本次卡次数已全部用满，可生成留存纪念卡';
      tone = c.success;
      showArchive = true;
    } else if (isExpired) {
      text = '次卡已过有效期，建议归档留存以便开启新卡';
      tone = c.warning;
      showArchive = true;
    } else {
      final days = summary.remainingDays < 1 ? 1 : summary.remainingDays;
      final perDay = summary.remainingRides / days;
      if (perDay > 2.2) {
        text = '节奏偏慢：余 ${summary.remainingRides} 次 / $days 天，需日均 ${perDay.toStringAsFixed(1)} 次';
        tone = c.warning;
      } else {
        text = '节奏从容：未来日均约 ${perDay.toStringAsFixed(1)} 次即可用满';
        tone = c.success;
      }
      showArchive = false;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: Gap.x2),
      decoration: ShapeDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.14 : 0.09),
        shape: squircle(14) as OutlinedBorder,
      ),
      child: Row(
        children: [
          GlyphIcon(showArchive ? G.archive : G.sparkle, size: 15, color: tone),
          const SizedBox(width: Gap.x2),
          Expanded(
            child: Text(
              text,
              style: AppText.footnote.copyWith(color: tone, fontWeight: FontWeight.w500),
            ),
          ),
          if (showArchive) ...[
            const SizedBox(width: Gap.x2),
            Pressable(
              onTap: onArchive,
              child: Text(
                '去留存 ›',
                style: AppText.footnote.copyWith(color: tone, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 首页自然融入的「上海轨交小百科」卡片，按日期默认选一条，轻点可切下一条。
class _TriviaCard extends StatefulWidget {
  const _TriviaCard();
  @override
  State<_TriviaCard> createState() => _TriviaCardState();
}

class _TriviaCardState extends State<_TriviaCard> {
  late int _index = DateTime.now().day % MetroTrivia.items.length;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final item = MetroTrivia.items[_index];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(8) as OutlinedBorder),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlyphIcon(G.sparkle, size: 12, color: c.accentText),
                    const SizedBox(width: 4),
                    Text(item.tag, style: AppText.caption.copyWith(color: c.accentText)),
                  ],
                ),
              ),
              const Spacer(),
              Pressable(
                onTap: () => setState(() => _index = (_index + 1) % MetroTrivia.items.length),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlyphIcon(G.repeat, size: 13, color: c.label2),
                      const SizedBox(width: 4),
                      Text('换一条', style: AppText.footnote.copyWith(color: c.label2)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          AnimatedSwitcher(
            duration: context.reduceMotion ? Duration.zero : Motion.base,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.12), end: Offset.zero).animate(a),
                child: child,
              ),
            ),
            child: Column(
              key: ValueKey(_index),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: AppText.bodyStrong.copyWith(color: c.label)),
                const SizedBox(height: 4),
                Text(item.body, style: AppText.footnote.copyWith(color: c.label2, height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 44),
    child: Container(height: 0.5, color: context.c.separator),
  );
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.label, required this.value, required this.trailing, required this.color, this.divisions = 0});
  final int divisions;
  final String label;
  final double value;
  final String trailing;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: AppText.footnote.copyWith(color: c.label2)),
            ),
            Text(
              trailing,
              style: AppText.num(13, weight: FontWeight.w600).copyWith(color: c.label),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ProgressTrack(value: value, color: color, divisions: divisions, height: divisions > 0 ? 14 : 6),
      ],
    );
  }
}

/// 生效中：绿色信号灯缓慢呼吸。
class _StatusDot extends StatefulWidget {
  const _StatusDot({required this.color, required this.pulsing});
  final Color color;
  final bool pulsing;
  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didUpdateWidget(_StatusDot old) {
    super.didUpdateWidget(old);
    if (widget.pulsing != old.pulsing) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    if (widget.pulsing && !context.reduceMotion) {
      if (!_c.isAnimating) _c.repeat(count: 2);
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: 14,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            if (widget.pulsing)
              Container(
                width: 8 + 6 * _c.value,
                height: 8 + 6 * _c.value,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.35 * (1 - _c.value)),
                  shape: BoxShape.circle,
                ),
              ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PassBreakdown extends StatefulWidget {
  const _PassBreakdown({required this.summary, required this.child});
  final PurchasedPassUsageSummary summary;
  final Widget child;
  @override
  State<_PassBreakdown> createState() => _PassBreakdownState();
}

class _PassBreakdownState extends State<_PassBreakdown> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final duration = context.reduceMotion ? Duration.zero : Motion.base;
    final s = widget.summary;
    return Column(
      children: [
        Semantics(
          expanded: _open,
          child: Pressable(
            onTap: () => setState(() => _open = !_open),
            child: SizedBox(
              height: Gap.hit,
              child: Row(
                children: [
                  Expanded(
                    child: Text(_open ? '收起明细' : '查看扣次与支出', style: AppText.subhead.copyWith(color: context.c.label)),
                  ),
                  Text(
                    s.isBrokenEven ? '已回本' : '回本 ${(s.breakEvenProgress * 100).round()}%',
                    style: AppText.footnote.copyWith(color: context.c.accentText),
                  ),
                  const SizedBox(width: Gap.x2),
                  AnimatedRotation(
                    duration: duration,
                    turns: _open ? 0.5 : 0,
                    child: GlyphIcon(G.chevronDown, size: 14, color: context.c.label2),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Motion.emphasized,
          alignment: Alignment.topCenter,
          child: _open ? widget.child : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// 首次使用轻量引导卡：告知用户端侧 AI 模型已默认开启，同时提示按需自行开启自动记录与定位权限。
class _FirstUseGuideCard extends StatelessWidget {
  const _FirstUseGuideCard({required this.aiEnabled, required this.onOpenPermissions, required this.onDismiss});

  final bool aiEnabled;
  final VoidCallback onOpenPermissions;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppCard(
      accentBar: c.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(G.sparkle, size: 17, color: c.accentText),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: Text('按需开启自动记录', style: AppText.headline.copyWith(color: c.label)),
              ),
              Pressable(
                onTap: onDismiss,
                semanticLabel: '关闭首次引导',
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: GlyphIcon(G.close, size: 14, color: c.label3),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          Text(
            aiEnabled ? '智能选站已在本机开启，无需授权。想自动记账或查找附近车站时，可分别开启相应权限。' : '如需体验「刷码自动记账」或「自动匹配附近站」，请前往权限管理按需自行开启对应系统权限。',
            style: AppText.footnote.copyWith(color: c.label2, height: 1.5),
          ),
          const SizedBox(height: Gap.x3),
          Wrap(
            spacing: Gap.x2,
            runSpacing: Gap.x2,
            children: [
              PillButton(label: '前往权限管理', glyph: G.info, tone: ButtonTone.primary, onTap: onOpenPermissions),
              PillButton(label: '知道了', onTap: onDismiss),
            ],
          ),
        ],
      ),
    );
  }
}
