// 全路网 24 线探索打卡。
// 线路打卡采用双层结构：竖向轨道上的「站点节点」 + 两站之间独立的「区间打卡胶囊」（A ↔ B · X.X km），
// 已打卡区间的轨道段填充线路色，站点与区间归属一目了然。点按两个站点节点可批量打卡区间。

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../data/network/metro_network.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../settings/settings_page.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key, required this.bottomInset});
  final double bottomInset;
  @override
  State<MapPage> createState() => _MapPageState();
}

enum _MapMode { line, overview }

class _MapPageState extends State<MapPage> {
  int _line = 1; // 默认 2 号线
  _MapMode _mode = _MapMode.line;
  int? _rangeStart;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final fm = ctl.fullMap;
    final c = context.c;
    final checked = ctl.state.checkedInSegments.toSet();
    final fp = ctl.footprintSummary();
    final line = fm.line(_line)!;
    final pct = fm.explorationPercentage(_line, checked);
    final lineColor = Color(line.colorArgb);

    final searchHits = _q.trim().isEmpty
        ? const <FullMapStation>[]
        : fm.stations
            .where((s) {
              final q = _q.trim().toLowerCase();
              return s.name.contains(q) || s.initials.startsWith(q) || s.fullPinyin.startsWith(q);
            })
            .take(6)
            .toList();

    return AppPage(
      title: '线路',
      subtitle: '全路网 24 线 · 435 站 · 530 个区间',
      bottomInset: widget.bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('轨交足迹', style: AppText.headline.copyWith(color: c.label)),
              const Spacer(),
              PillButton(
                label: '同步次卡',
                glyph: G.sync,
                onTap: () {
                  final n = ctl.syncAllPassRidesToFullMap();
                  context.toast(n > 0 ? '已从乘车记录补点亮 $n 段' : '乘车记录已全部同步', kind: n > 0 ? ToastKind.success : ToastKind.info);
                },
              ),
            ]),
            const SizedBox(height: Gap.x3),
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              RollingNumber('${(fp.segmentProgress * 100).toStringAsFixed(1)}', style: AppText.num(44), color: c.label),
              Text(' %  全网探索度', style: AppText.footnote.copyWith(color: c.label2)),
            ]),
            const SizedBox(height: Gap.x2),
            ProgressTrack(value: fp.segmentProgress, color: c.success),
            const SizedBox(height: Gap.x3),
            Row(children: [
              Expanded(child: Metric(label: '已点亮区段', value: '${fp.checkedSegmentCount}', unit: '/ ${fp.totalSegmentCount}')),
              const SizedBox(width: Gap.x2),
              Expanded(child: Metric(label: '已打卡里程', value: fp.checkedDistanceKm.toStringAsFixed(1), unit: 'km')),
            ]),
            const SizedBox(height: Gap.x2),
            Row(children: [
              Expanded(
                child: Pressable(
                  onTap: () => _showVisited(context, fp.visitedStationIDs),
                  child: Metric(label: '已到达站点 ›', value: '${fp.visitedStationIDs.length}', unit: '/ ${fm.stations.length}'),
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(child: Metric(label: '已乘坐线路', value: '${fp.riddenLineIDs.length}', unit: '/ ${fm.lines.length}', caption: '全线贯通 ${fp.completedLineIDs.length} 条')),
            ]),
          ]),
        ),
        const SizedBox(height: Gap.x3),
        prism.SearchField(hintText: '搜站直达线路（如 人民广场、jsw、rmgc）', onChanged: (v) => setState(() => _q = v)),
        AnimatedSize(
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          curve: Motion.emphasized,
          child: Column(children: [
            for (final s in searchHits)
              Pressable(
                onTap: () => setState(() {
                  _line = s.lineIDs.first;
                  _mode = _MapMode.line;
                  _q = '';
                }),
                child: Container(
                  constraints: const BoxConstraints(minHeight: Gap.hit),
                  padding: const EdgeInsets.symmetric(horizontal: Gap.x3),
                  child: Row(children: [
                    Expanded(child: Text(s.name, style: AppText.body.copyWith(color: c.label))),
                    for (final lid in s.lineIDs)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Pressable(
                          onTap: () => setState(() {
                            _line = lid;
                            _mode = _MapMode.line;
                          }),
                          child: LineBadge(label: fm.line(lid)!.shortName, color: Color(fm.line(lid)!.colorArgb)),
                        ),
                      ),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: Gap.x2),
        Segmented<_MapMode>(
          segments: const [(_MapMode.line, '线路打卡'), (_MapMode.overview, '全网总览')],
          value: _mode,
          onChanged: (m) => setState(() => _mode = m),
        ),
        const SizedBox(height: Gap.x2),
        AnimatedSwitcher(
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          switchInCurve: Motion.emphasized,
          transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
          child: _mode == _MapMode.overview
              ? _Overview(
                  key: const ValueKey('ov'),
                  checked: checked,
                  onPick: (id) => setState(() {
                    _line = id;
                    _mode = _MapMode.line;
                  }),
                )
              : Column(key: const ValueKey('ln'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  LineChipBar(
                    padding: EdgeInsets.zero,
                    items: [
                      for (final l in fm.lines) LineChipItem(id: l.id, label: l.shortName, color: Color(l.colorArgb), progress: fm.explorationPercentage(l.id, checked) / 100),
                    ],
                    selected: {_line},
                    onTap: (id) => setState(() {
                      _line = id;
                      _rangeStart = null;
                    }),
                  ),
                  const SizedBox(height: Gap.x2),
                  AppCard(
                    accentBar: lineColor,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        LineBadge(label: line.shortName, color: lineColor, size: LineBadgeSize.large),
                        const SizedBox(width: Gap.x3),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(line.name, style: AppText.headline.copyWith(color: c.label)),
                            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                              Text('探索度 ', style: AppText.footnote.copyWith(color: c.label2)),
                              RollingNumber('$pct', style: AppText.num(15), color: lineTextTone(lineColor, c)),
                              Text('%', style: AppText.footnote.copyWith(color: c.label2)),
                              if (line.kind.badgeText != null) Text('  ·  ${line.kind.badgeText}', style: AppText.footnote.copyWith(color: c.label2)),
                            ]),
                          ]),
                        ),
                        PillButton(
                          label: pct == 100 ? '清空本线' : '全选本线',
                          tone: pct == 100 ? ButtonTone.danger : ButtonTone.secondary,
                          onTap: () {
                            ctl.setEntireLineCheckIn(_line, pct != 100);
                            context.toast(pct == 100 ? '已清空 ${line.name}' : '${line.name} 全线点亮');
                          },
                        ),
                      ]),
                      const SizedBox(height: Gap.x3),
                      ProgressTrack(value: pct / 100, color: lineColor),
                      const SizedBox(height: Gap.x3),
                      AnimatedSwitcher(
                        duration: Motion.base,
                        child: Text(
                          _rangeStart == null ? '点按两个站点批量打卡区间；点按区间胶囊单段打卡' : '已选起点「${fm.station(_rangeStart!)!.name}」，再点终点完成批量打卡',
                          key: ValueKey(_rangeStart),
                          style: AppText.footnote.copyWith(color: _rangeStart == null ? c.label2 : c.accentText),
                        ),
                      ),
                    ]),
                  ),
                  for (final sec in fm.sections(_line)) ...[
                    if (fm.sections(_line).length > 1) SectionLabel(sec.title),
                    const SizedBox(height: Gap.x2),
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(Gap.x3, Gap.x3, Gap.x3, Gap.x3),
                      child: _StationRail(
                        section: sec,
                        lineColor: lineColor,
                        checked: checked,
                        rangeStart: _rangeStart,
                        onStation: (sid) {
                          if (_rangeStart == null) {
                            Haptic.tap();
                            setState(() => _rangeStart = sid);
                          } else if (_rangeStart == sid) {
                            setState(() => _rangeStart = null);
                          } else {
                            final (on, n) = ctl.toggleLineRangeCheckIn(_line, _rangeStart!, sid);
                            context.toast(on ? '已点亮 $n 个区间' : '已取消 $n 个区间', kind: on ? ToastKind.success : ToastKind.info);
                            setState(() => _rangeStart = null);
                          }
                        },
                        onSegment: (key) => ctl.toggleSegmentCheckIn(key),
                      ),
                    ),
                  ],
                  const SizedBox(height: Gap.x4),
                  MorphButton(
                    label: '清空全部路网打卡',
                    tone: ButtonTone.danger,
                    onPressed: () {
                      ctl.clearAllMapCheckIns();
                      context.toast('已清空全部路网打卡', kind: ToastKind.info);
                      return false;
                    },
                  ),
                ]),
        ),
      ],
    );
  }

  void _showVisited(BuildContext context, Set<int> ids) {
    final fm = ToolboxScope.read(context).fullMap;
    final list = ids.toList()..sort();
    openSheet<void>(
      context,
      (ctx) => SheetBody(
        title: '已到达站点（${list.length} 站）',
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.66,
          child: list.isEmpty
              ? const EmptyHint(glyph: G.flag, title: '还没有到达过的站点', message: '打卡任意区间后，两端站点会出现在这里')
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x6),
                  itemCount: list.length,
                  itemBuilder: (ctx, i) {
                    final s = fm.station(list[i])!;
                    return SizedBox(
                      height: 48,
                      child: Row(children: [
                        Expanded(child: Text(s.name, style: AppText.body.copyWith(color: ctx.c.label))),
                        for (final lid in s.lineIDs)
                          Padding(padding: const EdgeInsets.only(left: 4), child: LineBadge(label: fm.line(lid)!.shortName, color: Color(fm.line(lid)!.colorArgb), size: LineBadgeSize.small)),
                      ]),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({super.key, required this.checked, required this.onPick});
  final Set<String> checked;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) {
    final fm = ToolboxScope.read(context).fullMap;
    final c = context.c;
    return AppCard(
      padding: const EdgeInsets.all(Gap.x3),
      child: Column(children: [
        for (final l in fm.lines)
          Pressable(
            onTap: () => onPick(l.id),
            scale: 0.985,
            child: SizedBox(
              height: 48,
              child: Row(children: [
                SizedBox(width: 60, child: Align(alignment: Alignment.centerLeft, child: LineBadge(label: l.shortName, color: Color(l.colorArgb)))),
                Expanded(child: ProgressTrack(value: fm.explorationPercentage(l.id, checked) / 100, color: Color(l.colorArgb), height: 8)),
                SizedBox(
                  width: 52,
                  child: Text('${fm.explorationPercentage(l.id, checked)}%', textAlign: TextAlign.right, style: AppText.num(14, weight: FontWeight.w600).copyWith(color: c.label)),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// 站点轨道：节点 + 区间胶囊。
class _StationRail extends StatelessWidget {
  const _StationRail({
    required this.section,
    required this.lineColor,
    required this.checked,
    required this.rangeStart,
    required this.onStation,
    required this.onSegment,
  });
  final MetroLineTrackSection section;
  final Color lineColor;
  final Set<String> checked;
  final int? rangeStart;
  final ValueChanged<int> onStation;
  final ValueChanged<String> onSegment;

  @override
  Widget build(BuildContext context) {
    final fm = ToolboxScope.read(context).fullMap;
    final ids = section.stationIDs;
    final rows = <Widget>[];
    for (var i = 0; i < ids.length; i++) {
      final st = fm.station(ids[i])!;
      final prevSeg = i > 0 && i - 1 < section.segments.length ? section.segments[i - 1] : null;
      final nextSeg = i < section.segments.length ? section.segments[i] : null;
      final litAbove = prevSeg != null && checked.contains(prevSeg.key);
      final litBelow = nextSeg != null && checked.contains(nextSeg.key);
      rows.add(_StationNode(
        station: st,
        lineColor: lineColor,
        lit: litAbove || litBelow,
        topRail: i == 0 && !section.isLoop ? null : litAbove,
        bottomRail: nextSeg == null ? null : litBelow,
        selected: rangeStart == st.id,
        otherLines: [for (final lid in st.lineIDs) if (fm.line(lid) case final l? when l.id != nextSeg?.lineID && l.id != prevSeg?.lineID) l],
        onTap: () => onStation(st.id),
      ));
      if (nextSeg != null) {
        final nextName = fm.station(i + 1 < ids.length ? ids[i + 1] : ids.first)!.name;
        rows.add(_SegmentCapsule(
          from: st.name,
          to: nextName,
          km: nextSeg.distanceKm,
          lit: litBelow,
          lineColor: lineColor,
          onTap: () => onSegment(nextSeg.key),
        ));
      }
    }
    return Column(children: rows);
  }
}

const _railX = 22.0;

class _StationNode extends StatelessWidget {
  const _StationNode({
    required this.station,
    required this.lineColor,
    required this.lit,
    required this.topRail,
    required this.bottomRail,
    required this.selected,
    required this.otherLines,
    required this.onTap,
  });
  final FullMapStation station;
  final Color lineColor;
  final bool lit;
  final bool? topRail;
  final bool? bottomRail;
  final bool selected;
  final List<FullMapLineInfo> otherLines;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : const Duration(milliseconds: 360);
    return Pressable(
      onTap: onTap,
      scale: 0.985,
      semanticLabel: '${station.name}${lit ? '，已到达' : ''}',
      child: SizedBox(
        height: 48,
        child: Stack(children: [
          // 上下轨道半段
          if (topRail != null) Positioned(left: _railX - 2, top: 0, height: 24, width: 4, child: _Rail(lit: topRail!, color: lineColor)),
          if (bottomRail != null) Positioned(left: _railX - 2, top: 24, height: 24, width: 4, child: _Rail(lit: bottomRail!, color: lineColor)),
          Positioned(
            left: _railX - 11,
            top: 13,
            child: AnimatedContainer(
              duration: dur,
              curve: Motion.springCurve(Motion.bouncy),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lit ? lineColor : c.elev1,
                border: Border.all(color: selected ? c.accentText : (lit ? lineColor : c.label3), width: selected ? 3 : 2.5),
                boxShadow: selected ? [BoxShadow(color: c.accentText.withValues(alpha: 0.35), blurRadius: 10)] : null,
              ),
              child: station.isTransfer ? Center(child: Container(width: 6, height: 6, decoration: BoxDecoration(color: lit ? onLineColor(lineColor) : c.label3, shape: BoxShape.circle))) : null,
            ),
          ),
          Positioned.fill(
            left: _railX + 22,
            child: Row(children: [
              Expanded(
                child: Text(station.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyStrong.copyWith(color: lit ? c.label : c.label2, fontWeight: lit ? FontWeight.w600 : FontWeight.w500)),
              ),
              for (final l in otherLines.take(4))
                Padding(padding: const EdgeInsets.only(left: 3), child: LineBadge(label: l.shortName, color: Color(l.colorArgb), size: LineBadgeSize.small)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.lit, required this.color});
  final bool lit;
  final Color color;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: lit ? 1 : 0),
        duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 420),
        curve: Motion.emphasized,
        builder: (_, t, __) => DecoratedBox(
          decoration: BoxDecoration(color: Color.lerp(context.c.elev2, color, t), borderRadius: BorderRadius.circular(2)),
        ),
      );
}

/// 区间胶囊：「A ↔ B · 1.6 km」，整行 48dp 热区；点亮时轨道注入线路色、胶囊弹出对勾。
class _SegmentCapsule extends StatefulWidget {
  const _SegmentCapsule({required this.from, required this.to, required this.km, required this.lit, required this.lineColor, required this.onTap});
  final String from;
  final String to;
  final double km;
  final bool lit;
  final Color lineColor;
  final VoidCallback onTap;
  @override
  State<_SegmentCapsule> createState() => _SegmentCapsuleState();
}

class _SegmentCapsuleState extends State<_SegmentCapsule> with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void didUpdateWidget(_SegmentCapsule old) {
    super.didUpdateWidget(old);
    if (!old.lit && widget.lit && !context.reduceMotion) {
      _pop.value = 0.6;
      _pop.animateWith(SpringSimulation(Motion.bouncy, 0.6, 1, 0));
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final lit = widget.lit;
    final tone = lineTextTone(widget.lineColor, c);
    return Pressable(
      onTap: widget.onTap,
      scale: 0.97,
      semanticLabel: '${widget.from} 至 ${widget.to} 区间，${widget.km.toStringAsFixed(1)} 公里，${lit ? '已打卡' : '未打卡'}',
      child: SizedBox(
        height: 48,
        child: Stack(children: [
          Positioned(left: _railX - 2, top: 0, bottom: 0, width: 4, child: _Rail(lit: lit, color: widget.lineColor)),
          Positioned.fill(
            left: _railX + 22,
            child: Align(
              alignment: Alignment.centerLeft,
              child: AnimatedContainer(
                duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
                curve: Motion.standard,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3),
                decoration: ShapeDecoration(
                  color: lit ? widget.lineColor.withValues(alpha: c.isDark ? 0.22 : 0.12) : c.elev2,
                  shape: squircle(17) as OutlinedBorder,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  ScaleTransition(
                    scale: _pop,
                    child: AnimatedSwitcher(
                      duration: Motion.base,
                      child: GlyphIcon(lit ? G.check : G.circle, key: ValueKey(lit), size: 15, color: lit ? tone : c.label3),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text('${widget.from} ↔ ${widget.to}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.footnote.copyWith(color: lit ? tone : c.label2, fontWeight: FontWeight.w500)),
                  ),
                  Text('  ·  ', style: AppText.footnote.copyWith(color: c.label3)),
                  Text('${widget.km.toStringAsFixed(1)} km', style: AppText.num(12.5, weight: FontWeight.w600).copyWith(color: lit ? tone : c.label2)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
