// 登记乘车：起止站、实际乘坐线路（自动按拓扑排序）、换乘站、公交接驳、往返；下方为已登记记录（可编辑 / 删除）。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../common/station_picker.dart';

class RideLogPage extends StatelessWidget {
  const RideLogPage({super.key, this.initialOrigin, this.initialDest, this.fareOffset = 0});
  final int fareOffset;
  final String? initialOrigin;
  final String? initialDest;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final d = ctl.state;
    final c = context.c;
    final perRide = ctl.purchasedPassSummary().perRideNormalMetro;
    final hasPass = d.purchasedPass.isRegistered;
    return AppPage(
      title: '登记乘车',
      subtitle: hasPass ? '自动同步次卡扣次、回本进度与全路网' : '自动同步乘车里程碑与全路网足迹',
      showBack: true,
      children: [
        RideForm(
          initialOrigin: initialOrigin ?? ctl.nearestShanghaiStation ?? (d.rideLogs.isNotEmpty ? d.rideLogs.first.originName : d.calcOriginName),
          initialDest: initialDest ?? (d.rideLogs.isNotEmpty ? d.rideLogs.first.destName : d.calcDestName),
          initialOffset: fareOffset,
          submitLabel: '确认登记',
          onSubmit: (r, roundTrip) async {
            ctl.addRideRecord(
              originName: r.originName,
              destName: r.destName,
              singleFare: r.singleFare,
              hasBusBefore: r.hasBusBefore,
              hasBusAfter: r.hasBusAfter,
              busFare: r.busFare,
              dateMillis: r.date,
              roundTrip: roundTrip,
              actualLineNames: r.actualLineNames,
              viaStationNames: r.viaStationNames,
            );
            context.toast(roundTrip ? '已登记往返两程，并同步全路网' : '已登记 ${r.originName} → ${r.destName}，并同步全路网');
            if (d.preferences.autoPopAfterRideLog) {
              if (!context.reduceMotion) {
                await Future<void>.delayed(const Duration(milliseconds: 360));
              }
              if (context.mounted) Navigator.of(context).maybePop();
            }
          },
        ),
        SectionLabel(
          '已登记 ${d.rideLogs.length} 次',
          trailing: d.rideLogs.isEmpty
              ? null
              : Pressable(
                  onTap: () async {
                    if (!await confirmRemoval(
                          context,
                          '清空 ${d.rideLogs.length} 条乘车记录',
                          message: '将清空本张次卡下的所有乘车日志，已点亮的全路网足迹仍会保留。',
                        ) ||
                        !context.mounted) {
                      return;
                    }
                    ctl.clearRideLogs();
                    context.toast('已清空乘车记录', kind: ToastKind.info);
                  },
                  child: SizedBox(
                    height: Gap.hit,
                    child: Center(
                      child: Text('清空', style: AppText.subhead.copyWith(color: c.danger)),
                    ),
                  ),
                ),
        ),
        if (d.rideLogs.isEmpty)
          const AppCard(
            child: EmptyHint(glyph: G.route, title: '还没有乘车记录', message: '选好起止站后点「确认登记」'),
          )
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
            child: Column(
              children: [
                for (var i = 0; i < d.rideLogs.length; i++) ...[
                  if (i > 0) Container(height: 0.5, color: c.separator),
                  RideRow(ride: d.rideLogs[i], normalFare: perRide[d.rideLogs[i].id]),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class RideRow extends StatelessWidget {
  const RideRow({super.key, required this.ride, this.normalFare, this.onEdit, this.readOnly = false});
  final PassRideRecord ride;
  final double? normalFare;
  final VoidCallback? onEdit;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final dt = DateTime.fromMillisecondsSinceEpoch(ride.date);
    String two(int v) => v.toString().padLeft(2, '0');
    void deleteWithUndo() {
      ctl.deleteRideRecord(ride.id);
      context.toast(
        '已删除 ${ride.originName} → ${ride.destName}',
        kind: ToastKind.info,
        action: ToastAction(label: '撤销', onTap: () => ctl.restoreRideRecord(ride)),
      );
    }

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.x2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (ride.cityId != 'SH') ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(5) as OutlinedBorder),
                        child: Text(ctl.cityAtlas.cityShort(ride.cityId), style: AppText.caption.copyWith(color: c.accentText, fontSize: 10)),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text('${ride.originName} → ${ride.destName}', style: AppText.bodyStrong.copyWith(color: c.label)),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${two(dt.month)}.${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}',
                      style: AppText.num(12, weight: FontWeight.w400).copyWith(color: c.label2),
                    ),
                    for (final n in ride.actualLineNames)
                      if (ctl.fullMap.lineID(n) case final int id)
                        LineBadge(
                          label: ctl.fullMap.line(id)!.shortName,
                          color: Color(ctl.fullMap.line(id)!.colorArgb),
                          size: LineBadgeSize.small,
                        ),
                    if (ride.busTransferBadge != null) Text(ride.busTransferBadge!, style: AppText.caption.copyWith(color: c.label2)),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('¥${ride.singleFare}', style: AppText.num(17).copyWith(color: c.label)),
              if (normalFare != null)
                Text(
                  '实付 ¥${formatYuan(normalFare!)}',
                  style: AppText.caption.copyWith(color: c.label3, fontWeight: FontWeight.w400),
                ),
            ],
          ),
          if (!readOnly) ...[
            Pressable(
              onTap: onEdit ?? () => openSheet<void>(context, (_) => _EditRideSheet(ride: ride)),
              semanticLabel: '编辑',
              child: SizedBox.square(
                dimension: Gap.hit,
                child: Center(child: GlyphIcon(G.edit, size: 18, color: c.label2)),
              ),
            ),
            Pressable(
              onTap: deleteWithUndo,
              semanticLabel: '删除',
              child: SizedBox(
                width: Gap.hit,
                height: Gap.hit,
                child: Center(child: GlyphIcon(G.trash, size: 18, color: c.danger)),
              ),
            ),
          ],
        ],
      ),
    );
    return SwipeDeleteRow(enabled: !readOnly, onDelete: deleteWithUndo, child: row);
  }
}

class _EditRideSheet extends StatelessWidget {
  const _EditRideSheet({required this.ride});
  final PassRideRecord ride;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    return SheetBody(
      title: '编辑乘车记录',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x6),
        child: RideForm(
          initial: ride,
          initialOrigin: ride.originName,
          initialDest: ride.destName,
          submitLabel: '保存修改',
          allowRoundTrip: false,
          onSubmit: (r, _) async {
            ctl.updateRideRecord(r);
            Navigator.of(context).pop();
            context.toast('已更新记录');
          },
        ),
      ),
    );
  }
}

/// 乘车表单（新增与编辑共用）。
class RideForm extends StatefulWidget {
  const RideForm({
    super.key,
    this.initial,
    this.initialOffset = 0,
    required this.initialOrigin,
    required this.initialDest,
    required this.submitLabel,
    required this.onSubmit,
    this.allowRoundTrip = true,
  });
  final PassRideRecord? initial;
  final int initialOffset;
  final String initialOrigin;
  final String initialDest;
  final String submitLabel;
  final bool allowRoundTrip;
  final Future<void> Function(PassRideRecord ride, bool roundTrip) onSubmit;

  @override
  State<RideForm> createState() => _RideFormState();
}

class _RideFormState extends State<RideForm> {
  late String _o = widget.initialOrigin;
  late String _t = widget.initialDest;
  late int _offset = widget.initialOffset;
  late final Set<String> _lines = {...?widget.initial?.actualLineNames};
  late List<String> _via = [...?widget.initial?.viaStationNames];
  late bool _busBefore = widget.initial?.hasBusBefore ?? false;
  late bool _busAfter = widget.initial?.hasBusAfter ?? false;
  bool _roundTrip = false;
  late bool _moreOpen =
      widget.initial != null &&
      (widget.initial!.hasBusBefore || widget.initial!.hasBusAfter || widget.initial!.viaStationNames.isNotEmpty);
  late DateTime _date = widget.initial == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(widget.initial!.date);

  int _baseFare(ToolboxController ctl) {
    final o = ctl.network.stationID(_o), t = ctl.network.stationID(_t);
    if (o == null || t == null) return widget.initial?.singleFare ?? 6;
    return ctl.network.shortestRoute(o, t)?.fare2026 ?? 6;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      final ctl = ToolboxScope.read(context);
      _offset = widget.initial!.singleFare - _baseFare(ctl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final fm = ctl.fullMap;
    final route = (ctl.network.stationID(_o), ctl.network.stationID(_t));
    final r = (route.$1 != null && route.$2 != null) ? ctl.network.shortestRoute(route.$1!, route.$2!) : null;
    final fare = ((r?.fare2026 ?? widget.initial?.singleFare ?? 6) + _offset).clamp(3, 30);
    final ordered = fm.orderLinesForTrip(_lines.toList(), _o, _t, _via);

    List<(String, Color)> linesOf(String stationName) {
      final sid = fm.stationID(stationName);
      final st = sid == null ? null : fm.station(sid);
      if (st == null) return const [];
      return [
        for (final lid in st.lineIDs)
          if (fm.line(lid) case final l?) (l.shortName, Color(l.colorArgb)),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StationPair(
          origin: _o,
          dest: _t,
          originLines: linesOf(_o),
          destLines: linesOf(_t),
          onPickOrigin: () async {
            final s = await pickStation(context, title: '选择出发站', current: _o);
            if (s != null && mounted) {
              setState(() {
                _o = s;
                _offset = 0;
              });
            }
          },
          onPickDest: () async {
            final s = await pickStation(context, title: '选择到达站', current: _t);
            if (s != null && mounted) {
              setState(() {
                _t = s;
                _offset = 0;
              });
            }
          },
          onSwap: () => setState(() {
            final x = _o;
            _o = _t;
            _t = x;
            _via = _via.reversed.toList();
          }),
        ),
        const SizedBox(height: Gap.x3),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('单程票价', style: AppText.caption.copyWith(color: c.label2)),
                          const SizedBox(height: 4),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Money(fare.toDouble(), size: 34),
                              if (r != null)
                                Text(
                                  '   ${r.distanceKm.toStringAsFixed(1)} km · ${r.stops} 站',
                                  style: AppText.footnote.copyWith(color: c.label2),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  Stepper(onChanged: (d) => setState(() => _offset += d), canDec: fare > 3, canInc: fare < 30),
                ],
              ),
              const SizedBox(height: Gap.x3),
              Text('实际线路 · 可多选', style: AppText.caption.copyWith(color: c.label2)),
            ],
          ),
        ),
        LineChipBar(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          items: [for (final l in fm.lines) LineChipItem(id: l.id, label: l.shortName, color: Color(l.colorArgb))],
          selected: {for (final n in _lines) ?fm.lineID(n)},
          multi: true,
          onTap: (id) => setState(() {
            final n = fm.line(id)!.name;
            _lines.contains(n) ? _lines.remove(n) : _lines.add(n);
          }),
        ),
        AnimatedSize(
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          curve: Motion.emphasized,
          child: ordered.length < 2
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: Gap.x1, left: Gap.x1),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      Text('换乘顺序', style: AppText.caption.copyWith(color: c.label2)),
                      for (var i = 0; i < ordered.length; i++) ...[
                        if (i > 0) GlyphIcon(G.chevron, size: 12, color: c.label3),
                        if (fm.lineID(ordered[i]) case final int id)
                          LineBadge(label: fm.line(id)!.shortName, color: Color(fm.line(id)!.colorArgb), size: LineBadgeSize.small),
                      ],
                    ],
                  ),
                ),
        ),
        const SizedBox(height: Gap.x2),
        () {
          final dur = context.reduceMotion ? Duration.zero : Motion.slow;
          final tags = <String>[
            if (_via.isNotEmpty) '经 ${_via.length} 站',
            if (_busBefore || _busAfter) '含公交',
            if (_roundTrip) '往返',
            '${_date.month}月${_date.day}日',
          ];
          return AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
            child: Column(
              children: [
                Semantics(
                  expanded: _moreOpen,
                  button: true,
                  child: Pressable(
                    onTap: () => setState(() => _moreOpen = !_moreOpen),
                    scale: 0.99,
                    child: SizedBox(
                      height: 50,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('更多行程选项', style: AppText.bodyStrong.copyWith(color: c.label)),
                          ),
                          Text(tags.join(' · '), style: AppText.footnote.copyWith(color: c.label2)),
                          const SizedBox(width: 6),
                          AnimatedRotation(
                            turns: _moreOpen ? 0.5 : 0.0,
                            duration: dur,
                            curve: Motion.standard,
                            child: GlyphIcon(G.chevronDown, size: 16, color: c.label2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: dur,
                  curve: Motion.emphasized,
                  alignment: Alignment.topCenter,
                  child: !_moreOpen
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          children: [
                            Container(height: 0.5, color: c.separator),
                            for (final v in _via)
                              Row(
                                children: [
                                  GlyphIcon(G.flag, size: 16, color: c.label2),
                                  const SizedBox(width: Gap.x2),
                                  Expanded(
                                    child: Text('经 $v', style: AppText.body.copyWith(color: c.label)),
                                  ),
                                  Pressable(
                                    onTap: () => setState(() => _via.remove(v)),
                                    child: SizedBox.square(
                                      dimension: Gap.hit,
                                      child: Center(child: GlyphIcon(G.close, size: 14, color: c.label3)),
                                    ),
                                  ),
                                ],
                              ),
                            Pressable(
                              onTap: () async {
                                final s = await pickStation(context, title: '添加换乘 / 途经站');
                                if (s != null && mounted && !_via.contains(s) && s != _o && s != _t) {
                                  setState(() => _via.add(s));
                                }
                              },
                              child: SizedBox(
                                height: Gap.hit,
                                child: Row(
                                  children: [
                                    GlyphIcon(G.plus, size: 16, color: c.accentText),
                                    const SizedBox(width: Gap.x2),
                                    Text('添加换乘站', style: AppText.subhead.copyWith(color: c.accentText)),
                                  ],
                                ),
                              ),
                            ),
                            Container(height: 0.5, color: c.separator),
                            CheckRow(label: '进站前公交 · −¥1', value: _busBefore, onChanged: (v) => setState(() => _busBefore = v)),
                            CheckRow(label: '出站后公交 · −¥1', value: _busAfter, onChanged: (v) => setState(() => _busAfter = v)),
                            if (widget.allowRoundTrip)
                              CheckRow(label: '同时记返程（$_t → $_o）', value: _roundTrip, onChanged: (v) => setState(() => _roundTrip = v)),
                            Container(height: 0.5, color: c.separator),
                            Row(
                              children: [
                                Expanded(
                                  child: Text('乘车日期', style: AppText.body.copyWith(color: c.label2)),
                                ),
                                Text(
                                  '${_date.month}月${_date.day}日',
                                  style: AppText.num(16, weight: FontWeight.w600).copyWith(color: c.label),
                                ),
                                Stepper(
                                  onChanged: (d) => setState(() => _date = _date.add(Duration(days: d))),
                                  canDec: true,
                                  canInc: _date.isBefore(localDate(nowMillis())),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: Gap.x2),
                              child: Row(
                                children: [
                                  for (final (i, item) in [
                                    ('今天', DateTime.now()),
                                    ('昨天', DateTime.now().subtract(const Duration(days: 1))),
                                    ('前天', DateTime.now().subtract(const Duration(days: 2))),
                                  ].indexed) ...[
                                    if (i > 0) const SizedBox(width: 6),
                                    Expanded(
                                      child: Pressable(
                                        onTap: () => setState(() => _date = item.$2),
                                        child: Container(
                                          height: 32,
                                          alignment: Alignment.center,
                                          decoration: ShapeDecoration(
                                            color: localDate(_date.millisecondsSinceEpoch) == localDate(item.$2.millisecondsSinceEpoch)
                                                ? c.accentSoft
                                                : c.elev2,
                                            shape: squircle(12) as OutlinedBorder,
                                          ),
                                          child: Text(
                                            item.$1,
                                            style: AppText.caption.copyWith(
                                              color:
                                                  localDate(_date.millisecondsSinceEpoch) == localDate(item.$2.millisecondsSinceEpoch)
                                                      ? c.accentText
                                                      : c.label2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          );
        }(),
        const SizedBox(height: Gap.x3),
        MorphButton(
          label: '${widget.submitLabel}（+${_roundTrip ? 2 : 1} 次）',
          glyph: G.check,
          successLabel: '已登记',
          onPressed: () async {
            if (_o == _t) {
              context.toast('起止站不能相同', kind: ToastKind.error);
              return false;
            }
            final base = widget.initial;
            final ride = base == null
                ? PassRideRecord(
                    date: _date.millisecondsSinceEpoch,
                    originName: _o,
                    destName: _t,
                    singleFare: fare,
                    hasBusBefore: _busBefore,
                    hasBusAfter: _busAfter,
                    busFare: ctl.state.busFare,
                    actualLineNames: ordered,
                    viaStationNames: _via,
                  )
                : base.copyWith(
                    date: _date.millisecondsSinceEpoch,
                    originName: _o,
                    destName: _t,
                    singleFare: fare,
                    hasBusBefore: _busBefore,
                    hasBusAfter: _busAfter,
                    actualLineNames: ordered,
                    viaStationNames: _via,
                  );
            await widget.onSubmit(ride, _roundTrip);
            return true;
          },
        ),
      ],
    );
  }
}
