// 全路网 24 线探索打卡。
// 线路打卡采用双层结构：竖向轨道上的「站点节点」 + 两站之间独立的「区间打卡胶囊」（A ↔ B · X.X km），
// 已打卡区间的轨道段填充线路色，站点与区间归属一目了然。点按两个站点节点可批量打卡区间。

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../data/network/metro_network.dart';
import '../../data/trivia/metro_trivia.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../data/engine/interaction_session.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../settings/settings_page.dart';
import '../fleet/fleet_page.dart' show LineFleetPreview;
import 'metro_map_canvas.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key, required this.bottomInset, this.onOpenFare});
  final VoidCallback? onOpenFare;
  final double bottomInset;
  @override
  State<MapPage> createState() => _MapPageState();
}

enum _MapMode { line, networkMap, overview }

enum _CheckInMode { segment, station }

class _MapPageState extends State<MapPage> {
  int _line = 1; // 默认 2 号线
  _MapMode _mode = _MapMode.line;
  _CheckInMode _checkMode = _CheckInMode.segment;
  int? _rangeStart;
  String _q = '';
  final _search = TextEditingController();
  GlobalKey? _target;
  int? _located;
  final _mapKey = GlobalKey();
  final _view = MetroMapMemory();

  void _locateOnMap(int stationID) {
    FocusManager.instance.primaryFocus?.unfocus();
    _search.clear();
    setState(() {
      _q = '';
      _view.focusStation = stationID;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _mode != _MapMode.networkMap) return;
      final node = _mapKey.currentContext;
      if (node != null) {
        Scrollable.ensureVisible(
          node,
          alignment: .38,
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          curve: Motion.standard,
        );
      }
    });
  }

  // 只撤销这次实际变动的区间，混合选区中之前已点亮的部分保持原状。
  void _applySegments(List<MetroTrackSegment> segments, {bool? checked}) {
    if (segments.isEmpty) return;
    final ctl = ToolboxScope.read(context);
    final before = ctl.state.checkedInSegments.toSet();
    final keys = segments.map((s) => s.key).toSet();
    final add = checked ?? !keys.every(before.contains);
    final changed = keys.where((k) => before.contains(k) != add).toList();
    if (changed.isEmpty) return;
    ctl.setSegmentCheckIns(changed, add);
    final after = ctl.state.checkedInSegments;
    final message = add ? '新增点亮 ${changed.length} 段' : '取消点亮 ${changed.length} 段';
    context.toast(
      keys.length == changed.length ? message : '选中 ${keys.length} 段，$message',
      kind: add ? ToastKind.success : ToastKind.info,
      action: ToastAction(
        label: '撤销',
        onTap: () {
          // 期间若有新一笔路网编辑或还原备份，避免过期动作改写新状态。
          if (!identical(after, ctl.state.checkedInSegments)) {
            if (mounted) context.toast('路网已有新变化，已保留最新足迹', kind: ToastKind.info);
            return;
          }
          ctl.setSegmentCheckIns(changed, !add);
        },
      ),
    );
  }

  Future<void> _checkRange(int start, int end) async {
    final line = _line;
    final ctl = ToolboxScope.read(context);
    final fm = ctl.fullMap;
    final loop = fm.sections(line).where((s) => s.isLoop).firstOrNull;
    List<MetroTrackSegment>? selected;
    if (loop == null) {
      selected = fm.linePathSegments(line, start, end);
    } else {
      final ids = loop.stationIDs;
      final n = ids.length;
      final from = ids.indexOf(start), to = ids.indexOf(end);
      if (from < 0 || to < 0 || loop.segments.length != n) return;
      final beforeChoice = ctl.state.checkedInSegments;
      final checked = beforeChoice.toSet();
      final arcs = <(String, List<MetroTrackSegment>)>[];
      for (final step in [1, -1]) {
        final path = <MetroTrackSegment>[];
        for (var i = from; i != to; i = (i + step) % n) {
          path.add(loop.segments[step == 1 ? i : (i - 1) % n]);
        }
        final next = fm.station(ids[(from + step) % n])!.name;
        arcs.add((next, path));
      }
      selected = await openSheet<List<MetroTrackSegment>>(
        context,
        (ctx) => SheetBody(
          title: '选择环线方向',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${fm.station(start)!.name} → ${fm.station(end)!.name}', style: AppText.bodyStrong.copyWith(color: ctx.c.label)),
                const SizedBox(height: Gap.x2),
                for (final (next, path) in arcs) ...[
                  Builder(
                    builder: (_) {
                      final count = path.where((s) => !checked.contains(s.key)).length;
                      final km = path.fold<double>(0, (sum, s) => sum + s.distanceKm);
                      return Pressable(
                        onTap: () => Navigator.of(ctx).pop(path),
                        child: Inset(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('下一站 · $next', style: AppText.headline.copyWith(color: ctx.c.label)),
                              const SizedBox(height: 3),
                              Text(
                                '${path.length} 段 · ${km.toStringAsFixed(1)} km · ${count > 0 ? '新增 $count 段' : '取消点亮 ${path.length} 段'}',
                                style: AppText.subhead.copyWith(color: count > 0 ? ctx.c.accentText : ctx.c.danger),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: Gap.x2),
                ],
                PillButton(label: '取消', onTap: () => Navigator.of(ctx).pop()),
              ],
            ),
          ),
        ),
      );
      if (!mounted || selected == null || _line != line || _rangeStart != start) return;
      if (!identical(ctl.state.checkedInSegments, beforeChoice)) {
        context.toast('路网已更新，请重新选择方向', kind: ToastKind.info);
        return;
      }
    }
    setState(() => _rangeStart = null);
    if (selected.isEmpty) {
      context.toast('所选两站之间没有可用区间', kind: ToastKind.info);
      return;
    }
    _applySegments(selected);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _showLine(int id, [int? station]) {
    ToolboxScope.read(context).observe(Interaction.line);
    FocusManager.instance.primaryFocus?.unfocus();
    _search.clear();
    final target = GlobalKey();
    setState(() {
      _mode = _MapMode.line;
      if (_line != id) _rangeStart = null;
      _line = id;
      _q = '';
      _located = station;
      _target = target;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _target != target) return;
      final node = target.currentContext;
      if (node != null) {
        Scrollable.ensureVisible(
          node,
          alignment: station == null ? .15 : .42,
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          curve: Motion.standard,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final fm = ctl.fullMap;
    final c = context.c;
    final checked = ctl.state.checkedInSegments.toSet();
    final checkedStations = ctl.state.checkedInStations.toSet();
    final fp = ctl.footprintSummary();
    final line = fm.line(_line)!;
    final pct = fm.explorationPercentage(_line, checked);
    final lineColor = Color(line.colorArgb);
    final lineStationNames = [
      for (final sid in line.stationIDs)
        if (fm.station(sid) case final st?) st.name,
    ];
    final lineStationsAllChecked = lineStationNames.isNotEmpty && lineStationNames.every(checkedStations.contains);

    void toggleSingleStation(FullMapStation st) {
      final wasChecked = checkedStations.contains(st.name);
      ctl.toggleStationCheckIn(st.name);
      context.toast(
        wasChecked ? '已取消「${st.name}」单站打卡' : '已打卡车站「${st.name}」',
        kind: wasChecked ? ToastKind.info : ToastKind.success,
        action: ToastAction(
          label: '撤销',
          onTap: () => ctl.setStationCheckIns([st.name], wasChecked),
        ),
      );
    }

    final q = _q.trim().toLowerCase().replaceAll(' ', '');
    final searchHits = q.isEmpty
        ? <FullMapStation>[]
        : fm.stations.where((s) => s.name.toLowerCase().contains(q) || s.initials.contains(q) || s.fullPinyin.contains(q)).toList();
    int rank(FullMapStation s) {
      if (s.name == q || s.initials == q || s.fullPinyin == q) return 0;
      if (s.name.startsWith(q) || s.initials.startsWith(q) || s.fullPinyin.startsWith(q)) return 1;
      return 2;
    }

    searchHits.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.id.compareTo(b.id);
    });
    final sections = fm.sections(_line);
    final targetSection = sections.where((s) => s.stationIDs.contains(_located)).firstOrNull;
    void locate(FullMapStation s) {
      if (_mode == _MapMode.networkMap) {
        _locateOnMap(s.id);
      } else {
        _showLine(s.lineIDs.contains(_line) ? _line : s.lineIDs.first, s.id);
      }
    }

    return AppPage(
      title: '线路',
      bottomInset: widget.bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      floatingBottom: _mode == _MapMode.line && _rangeStart != null
          ? Glass(
              radius: 20,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x2, Gap.x2, Gap.x2),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: lineColor, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Text(
                        '起点：${fm.station(_rangeStart!)!.name} · 请再选终点站',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600),
                      ),
                    ),
                    PillButton(
                      label: checkedStations.contains(fm.station(_rangeStart!)!.name) ? '取消单站' : '只打卡此站',
                      tone: ButtonTone.primary,
                      onTap: () {
                        final st = fm.station(_rangeStart!)!;
                        setState(() => _rangeStart = null);
                        toggleSingleStation(st);
                      },
                    ),
                    const SizedBox(width: 6),
                    PillButton(label: '取消', onTap: () => setState(() => _rangeStart = null)),
                  ],
                ),
              ),
            )
          : null,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('轨交足迹', style: AppText.headline.copyWith(color: c.label)),
                  const Spacer(),
                  PillButton(
                    label: '选站打卡',
                    glyph: G.plus,
                    tone: ButtonTone.primary,
                    onTap: () => _openStationPicker(context),
                  ),
                  const SizedBox(width: 6),
                  PillButton(
                    label: '同步次卡',
                    glyph: G.sync,
                    onTap: () {
                      final n = ctl.syncAllPassRidesToFullMap();
                      context.toast(n > 0 ? '已从乘车记录补点亮 $n 段' : '乘车记录已全部同步', kind: n > 0 ? ToastKind.success : ToastKind.info);
                    },
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  RollingNumber((fp.segmentProgress * 100).toStringAsFixed(1), style: AppText.num(44), color: c.label),
                  Text(' %  全网探索度', style: AppText.footnote.copyWith(color: c.label2)),
                ],
              ),
              const SizedBox(height: Gap.x2),
              ProgressTrack(value: fp.segmentProgress, color: c.success),
              const SizedBox(height: Gap.x3),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Metric(label: '已点亮区段', value: '${fp.checkedSegmentCount}', unit: '/ ${fp.totalSegmentCount}'),
                    ),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Metric(label: '已打卡里程', value: fp.checkedDistanceKm.toStringAsFixed(1), unit: 'km'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.x2),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Pressable(
                        onTap: () => _showVisited(context, fp.visitedStationIDs, fp.manualStationIDs),
                        child: Metric(
                          label: '已到达站点 ›',
                          value: '${fp.visitedStationIDs.length}',
                          unit: '/ ${fm.stations.length}',
                          caption: fp.manualStationIDs.isEmpty ? '点按查看或单站打卡' : '含单独打卡 ${fp.manualStationIDs.length} 站',
                        ),
                      ),
                    ),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Metric(
                        label: '已乘坐线路',
                        value: '${fp.riddenLineIDs.length}',
                        unit: '/ ${fm.lines.length}',
                        caption: '全线贯通 ${fp.completedLineIDs.length} 条',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.x3),
        prism.SearchField(
          controller: _search,
          hintText: '定位车站 · 站名或拼音',
          autocorrect: false,
          onChanged: (v) => setState(() => _q = v),
          onSubmitted: () {
            if (searchHits.isNotEmpty) locate(searchHits.first);
          },
        ),
        // 始终占用一个 sliver 子项，输入文字时地图不会因列表索引变化而被销毁。
        if (q.isEmpty)
          const SizedBox.shrink()
        else if (searchHits.isEmpty)
          const EmptyHint(glyph: G.search, title: '没有找到车站')
        else
          Column(
            children: [
              for (final s in searchHits.take(6))
                Row(
                  children: [
                    Expanded(
                      child: Pressable(
                        onTap: () => locate(s),
                        child: Container(
                          alignment: Alignment.centerLeft,
                          constraints: const BoxConstraints(minHeight: Gap.hit),
                          padding: const EdgeInsets.only(left: Gap.x3),
                          child: Text(s.name, style: AppText.body.copyWith(color: c.label)),
                        ),
                      ),
                    ),
                    for (final lid in s.lineIDs.take(3))
                      Pressable(
                        onTap: () => _showLine(lid, s.id),
                        semanticLabel: '${fm.line(lid)!.name} ${s.name}',
                        child: SizedBox(
                          width: 34,
                          height: Gap.hit,
                          child: Center(
                            child: LineBadge(label: fm.line(lid)!.shortName, color: Color(fm.line(lid)!.colorArgb), size: LineBadgeSize.small),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    PillButton(
                      label: checkedStations.contains(s.name) ? '已打卡' : '打卡',
                      glyph: checkedStations.contains(s.name) ? G.check : G.plus,
                      tone: checkedStations.contains(s.name) ? ButtonTone.secondary : ButtonTone.primary,
                      onTap: () => toggleSingleStation(s),
                    ),
                  ],
                ),
            ],
          ),
        const SizedBox(height: Gap.x2),
        Segmented<_MapMode>(
          segments: const [(_MapMode.line, '线路打卡'), (_MapMode.networkMap, '路网图'), (_MapMode.overview, '全网总览')],
          value: _mode,
          onChanged: (m) => setState(() {
            _mode = m;
            _rangeStart = null;
            _located = null;
            _target = null;
          }),
        ),
        const SizedBox(height: Gap.x2),
        if (_mode == _MapMode.networkMap)
          Entrance(
            index: 0,
            child: MetroMapCanvas(
              key: _mapKey,
              checked: checked,
              checkedStations: checkedStations,
              memory: _view,
              onJumpToStation: _showLine,
              onOpenFare: widget.onOpenFare,
            ),
          )
        else if (_mode == _MapMode.overview)
          Entrance(
            index: 0,
            child: _Overview(checked: checked, onPick: _showLine),
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LineChipBar(
                key: targetSection == null ? _target : null,
                padding: EdgeInsets.zero,
                items: [
                  for (final l in fm.lines)
                    LineChipItem(
                      id: l.id,
                      label: l.shortName,
                      color: Color(l.colorArgb),
                      progress: fm.explorationPercentage(l.id, checked) / 100,
                    ),
                ],
                selected: {_line},
                onTap: (id) => setState(() {
                  _line = id;
                  _rangeStart = null;
                  _target = null;
                  _located = null;
                }),
              ),
              const SizedBox(height: Gap.x2),
              AppCard(
                accentBar: lineColor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        LineBadge(label: line.shortName, color: lineColor, size: LineBadgeSize.large),
                        const SizedBox(width: Gap.x3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(line.name, style: AppText.headline.copyWith(color: c.label)),
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text('探索度 ', style: AppText.footnote.copyWith(color: c.label2)),
                                  RollingNumber('$pct', style: AppText.num(15), color: lineTextTone(lineColor, c)),
                                  Text('%', style: AppText.footnote.copyWith(color: c.label2)),
                                  if (line.kind.badgeText != null)
                                    Text('  ·  ${line.kind.badgeText}', style: AppText.footnote.copyWith(color: c.label2)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        PillButton(
                          label: _checkMode == _CheckInMode.station
                              ? (lineStationsAllChecked ? '清本线单站' : '全选本线站')
                              : (pct == 100 ? '清空本线' : '全选本线'),
                          tone: (_checkMode == _CheckInMode.station ? lineStationsAllChecked : pct == 100)
                              ? ButtonTone.danger
                              : ButtonTone.secondary,
                          onTap: () async {
                            if (_checkMode == _CheckInMode.station) {
                              final add = !lineStationsAllChecked;
                              if (!add &&
                                  !await confirmRemoval(context, '清空${line.name}单站打卡', message: '将取消 ${line.name} 全部车站的单独打卡状态，保留已点亮区间。')) {
                                return;
                              }
                              if (!context.mounted || _line != line.id) return;
                              final before = checkedStations;
                              final changed = lineStationNames.where((n) => before.contains(n) != add).toList();
                              if (changed.isEmpty) return;
                              ctl.setStationCheckIns(changed, add);
                              context.toast(
                                add ? '已单站打卡 ${line.name} ${changed.length} 站' : '已取消 ${line.name} ${changed.length} 个单站打卡',
                                kind: add ? ToastKind.success : ToastKind.info,
                                action: ToastAction(label: '撤销', onTap: () => ctl.setStationCheckIns(changed, !add)),
                              );
                              return;
                            }
                            if (pct == 100 &&
                                !await confirmRemoval(context, '清空${line.name}打卡', message: '将取消 ${line.name} 全部区间的点亮状态，不影响已登记的乘车日志。')) {
                              return;
                            }
                            if (!context.mounted || _line != line.id) return;
                            setState(() => _rangeStart = null);
                            _applySegments(fm.segments(_line), checked: pct != 100);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.x3),
                    ProgressTrack(value: pct / 100, color: lineColor),
                    if (MetroTrivia.lineFacts[line.name] case final fact?) ...[
                      const SizedBox(height: Gap.x2),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: GlyphIcon(G.sparkle, size: 13, color: lineTextTone(lineColor, c)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(fact, style: AppText.footnote.copyWith(color: c.label2, height: 1.45)),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: Gap.x3),
                    Row(
                      children: [
                        for (final (i, item) in const [
                          (_CheckInMode.segment, '区间打卡'),
                          (_CheckInMode.station, '单站打卡'),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: Gap.x2),
                          Pressable(
                            onTap: () => setState(() {
                              _checkMode = item.$1;
                              _rangeStart = null;
                            }),
                            child: Container(
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              alignment: Alignment.center,
                              decoration: ShapeDecoration(
                                color: _checkMode == item.$1 ? lineColor : c.elev2,
                                shape: squircle(15) as OutlinedBorder,
                              ),
                              child: Text(
                                item.$2,
                                style: AppText.caption.copyWith(
                                  color: _checkMode == item.$1 ? onLineColor(lineColor) : c.label2,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: Gap.x2),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: context.reduceMotion ? Duration.zero : Motion.base,
                            child: Align(
                              key: ValueKey((_checkMode, _rangeStart)),
                              alignment: Alignment.centerRight,
                              child: Text(
                                _checkMode == _CheckInMode.station
                                    ? '点任意站直接打卡/取消'
                                    : (_rangeStart == null ? '选两站打区间 · 点里程单段' : '${fm.station(_rangeStart!)!.name} → 选终点'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.footnote.copyWith(color: _rangeStart == null ? c.label2 : c.accentText),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              for (final sec in sections) ...[
                if (sections.length > 1) SectionLabel(sec.title),
                const SizedBox(height: Gap.x2),
                AppCard(
                  padding: const EdgeInsets.fromLTRB(Gap.x3, Gap.x3, Gap.x3, Gap.x3),
                  child: _StationRail(
                    key: ValueKey((_line, sec.id)),
                    target: sec == targetSection ? _target : null,
                    located: _located,
                    section: sec,
                    lineColor: lineColor,
                    checked: checked,
                    checkedStations: checkedStations,
                    stationMode: _checkMode == _CheckInMode.station,
                    rangeStart: _rangeStart,
                    onStation: (sid) {
                      if (_checkMode == _CheckInMode.station) {
                        toggleSingleStation(fm.station(sid)!);
                        return;
                      }
                      if (_rangeStart == null) {
                        setState(() => _rangeStart = sid);
                      } else if (_rangeStart == sid) {
                        setState(() => _rangeStart = null);
                      } else {
                        _checkRange(_rangeStart!, sid);
                      }
                    },
                    onToggleSingleStation: (sid) => toggleSingleStation(fm.station(sid)!),
                    onSegment: (key) => ctl.toggleSegmentCheckIn(key),
                  ),
                ),
              ],
              LineFleetPreview(line.name),
              const SizedBox(height: Gap.x4),
              MorphButton(
                label: '清空全部路网打卡',
                tone: ButtonTone.danger,
                onPressed: checked.isEmpty && checkedStations.isEmpty
                    ? null
                    : () async {
                        if (!await confirmRemoval(
                              context,
                              '清空全部路网打卡',
                              message: '将重置全部 24 条线路的 ${checked.length} 个已点亮区间与 ${checkedStations.length} 个单站打卡，已登记的行程不会删除。',
                            ) ||
                            !context.mounted) {
                          return false;
                        }
                        setState(() => _rangeStart = null);
                        ctl.clearAllMapCheckIns();
                        context.toast(
                          '已清空全部路网打卡',
                          kind: ToastKind.info,
                          action: ToastAction(
                            label: '撤销',
                            onTap: () {
                              ctl.setSegmentCheckIns(checked, true);
                              ctl.setStationCheckIns(checkedStations, true);
                            },
                          ),
                        );
                        return false;
                      },
              ),
            ],
          ),
      ],
    );
  }

  void _openStationPicker(BuildContext context) {
    openSheet<void>(
      context,
      (_) => const _SingleStationPickerSheet(),
    );
  }

  void _showVisited(BuildContext context, Set<int> ids, Set<int> manualIds) {
    final ctl = ToolboxScope.read(context);
    final fm = ctl.fullMap;
    final list = ids.toList()..sort();
    openSheet<void>(
      context,
      (ctx) => SheetBody(
        title: '已到达站点（${list.length} 站）',
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.68,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        manualIds.isEmpty ? '由已点亮区段自动汇聚，也可随时单独选站打卡' : '含单独打卡 ${manualIds.length} 站 · 可随时添加或取消',
                        style: AppText.footnote.copyWith(color: ctx.c.label2),
                      ),
                    ),
                    PillButton(
                      label: '选站打卡',
                      glyph: G.plus,
                      tone: ButtonTone.primary,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _openStationPicker(context);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const EmptyHint(glyph: G.flag, title: '还没有到达过的站点', message: '点上方「选站打卡」单独点亮车站，或打卡任意区间')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x6),
                        itemCount: list.length,
                        itemBuilder: (ctx, i) {
                          final s = fm.station(list[i])!;
                          final isManual = manualIds.contains(s.id);
                          return SizedBox(
                            height: 48,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          s.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.body.copyWith(color: ctx.c.label),
                                        ),
                                      ),
                                      if (isManual) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: ShapeDecoration(color: ctx.c.accentSoft, shape: squircle(6) as OutlinedBorder),
                                          child: Text('单站', style: AppText.caption.copyWith(color: ctx.c.accentText)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                for (final lid in s.lineIDs.take(4))
                                  Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: LineBadge(
                                      label: fm.line(lid)!.shortName,
                                      color: Color(fm.line(lid)!.colorArgb),
                                      size: LineBadgeSize.small,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Overview extends StatefulWidget {
  const _Overview({required this.checked, required this.onPick});
  final Set<String> checked;
  final ValueChanged<int> onPick;
  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  bool _byProgress = false;

  @override
  Widget build(BuildContext context) {
    final fm = ToolboxScope.read(context).fullMap;
    final c = context.c;
    final ordered = [...fm.lines];
    if (_byProgress) {
      ordered.sort((a, b) {
        final pb = fm.explorationPercentage(b.id, widget.checked);
        final pa = fm.explorationPercentage(a.id, widget.checked);
        return pb != pa ? pb.compareTo(pa) : a.id.compareTo(b.id);
      });
    }
    return AppCard(
      padding: const EdgeInsets.all(Gap.x3),
      child: Column(
        children: [
          Row(
            children: [
              Text('24 条线路探索进度', style: AppText.subhead.copyWith(color: c.label2)),
              const Spacer(),
              PillButton(label: _byProgress ? '按进度排序' : '按线路排序', onTap: () => setState(() => _byProgress = !_byProgress)),
            ],
          ),
          const SizedBox(height: Gap.x2),
          for (final l in ordered)
            () {
              final p = fm.explorationPercentage(l.id, widget.checked);
              return Pressable(
                onTap: () => widget.onPick(l.id),
                scale: 0.985,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: LineBadge(label: l.shortName, color: Color(l.colorArgb)),
                        ),
                      ),
                      Expanded(
                        child: ProgressTrack(value: p / 100, color: Color(l.colorArgb), height: 8),
                      ),
                      SizedBox(
                        width: 58,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (p == 100) ...[GlyphIcon(G.check, size: 13, color: c.success), const SizedBox(width: 2)],
                            Text(
                              '$p%',
                              textAlign: TextAlign.right,
                              style: AppText.num(14, weight: FontWeight.w600).copyWith(color: p == 100 ? c.success : c.label),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// 站点轨道：节点 + 区间胶囊。
class _StationRail extends StatelessWidget {
  final GlobalKey? target;
  final int? located;
  const _StationRail({
    super.key,
    required this.target,
    required this.located,
    required this.section,
    required this.lineColor,
    required this.checked,
    required this.checkedStations,
    required this.stationMode,
    required this.rangeStart,
    required this.onStation,
    required this.onToggleSingleStation,
    required this.onSegment,
  });
  final MetroLineTrackSection section;
  final Color lineColor;
  final Set<String> checked;
  final Set<String> checkedStations;
  final bool stationMode;
  final int? rangeStart;
  final ValueChanged<int> onStation;
  final ValueChanged<int> onToggleSingleStation;
  final ValueChanged<String> onSegment;

  @override
  Widget build(BuildContext context) {
    final fm = ToolboxScope.read(context).fullMap;
    final ids = section.stationIDs;
    final rows = <Widget>[];
    for (var i = 0; i < ids.length; i++) {
      final st = fm.station(ids[i])!;
      final prevSeg = i == 0 && section.isLoop
          ? section.segments.lastOrNull
          : i > 0 && i - 1 < section.segments.length
          ? section.segments[i - 1]
          : null;
      final nextSeg = i < section.segments.length ? section.segments[i] : null;
      final litAbove = prevSeg != null && checked.contains(prevSeg.key);
      final litBelow = nextSeg != null && checked.contains(nextSeg.key);
      final manualLit = checkedStations.contains(st.name);
      final isTarget = target != null && ids.indexOf(located!) == i;
      final node = _StationNode(
        station: st,
        lineColor: lineColor,
        lit: litAbove || litBelow || manualLit,
        manualLit: manualLit,
        stationMode: stationMode,
        topRail: i == 0 && !section.isLoop ? null : litAbove,
        bottomRail: nextSeg == null ? null : litBelow,
        selected: rangeStart == st.id,
        otherLines: [
          for (final lid in st.lineIDs)
            if (fm.line(lid) case final l? when l.id != nextSeg?.lineID && l.id != prevSeg?.lineID) l,
        ],
        onTap: () => onStation(st.id),
        onStampTap: () => onToggleSingleStation(st.id),
      );
      rows.add(
        !isTarget
            ? node
            : TweenAnimationBuilder<double>(
                key: target,
                duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 950),
                tween: Tween(begin: 1, end: 0),
                curve: const Interval(.35, 1, curve: Curves.easeOut),
                builder: (_, t, child) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: lineColor.withValues(alpha: .08 + .20 * t),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: child,
                ),
                child: node,
              ),
      );
      if (nextSeg != null) {
        final nextName = fm.station(i + 1 < ids.length ? ids[i + 1] : ids.first)!.name;
        rows.add(
          _SegmentCapsule(
            from: st.name,
            to: nextName,
            km: nextSeg.distanceKm,
            lit: litBelow,
            lineColor: lineColor,
            onTap: () => onSegment(nextSeg.key),
          ),
        );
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
    required this.manualLit,
    required this.stationMode,
    required this.topRail,
    required this.bottomRail,
    required this.selected,
    required this.otherLines,
    required this.onTap,
    required this.onStampTap,
  });
  final FullMapStation station;
  final Color lineColor;
  final bool lit;
  final bool manualLit;
  final bool stationMode;
  final bool? topRail;
  final bool? bottomRail;
  final bool selected;
  final List<FullMapLineInfo> otherLines;
  final VoidCallback onTap;
  final VoidCallback onStampTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : const Duration(milliseconds: 360);
    return Pressable(
      onTap: onTap,
      scale: 0.985,
      semanticLabel: '${station.name}${manualLit ? '，已单站打卡' : (lit ? '，已到达' : '')}',
      child: SizedBox(
        height: 48,
        child: Stack(
          children: [
            // 上下轨道半段
            if (topRail != null)
              Positioned(
                left: _railX - 2,
                top: 0,
                height: 24,
                width: 4,
                child: _Rail(lit: topRail!, color: lineColor),
              ),
            if (bottomRail != null)
              Positioned(
                left: _railX - 2,
                top: 24,
                height: 24,
                width: 4,
                child: _Rail(lit: bottomRail!, color: lineColor),
              ),
            Positioned(
              left: _railX - 11,
              top: 13,
              child: AnimatedContainer(
                duration: dur,
                curve: Motion.standard,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: lit ? lineColor : c.elev1,
                  border: Border.all(color: selected ? c.accentText : (lit ? lineColor : c.label3), width: selected ? 3 : 2.5),
                  boxShadow: selected ? [BoxShadow(color: c.accentText.withValues(alpha: 0.35), blurRadius: 10)] : null,
                ),
                child: manualLit
                    ? Center(child: GlyphIcon(G.check, size: 12, color: onLineColor(lineColor)))
                    : (station.isTransfer
                        ? Center(
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: lit ? onLineColor(lineColor) : c.label3, shape: BoxShape.circle),
                            ),
                          )
                        : null),
              ),
            ),
            Positioned.fill(
              left: _railX + 22,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      station.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(
                        color: lit ? c.label : c.label2,
                        fontWeight: lit ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  for (final l in otherLines.take(3))
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: LineBadge(label: l.shortName, color: Color(l.colorArgb), size: LineBadgeSize.small),
                    ),
                  if (stationMode || manualLit) ...[
                    const SizedBox(width: 6),
                    Pressable(
                      onTap: onStampTap,
                      scale: 0.92,
                      semanticLabel: manualLit ? '取消${station.name}单站打卡' : '单独打卡${station.name}',
                      child: Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: manualLit ? lineColor.withValues(alpha: c.isDark ? 0.24 : 0.14) : c.elev2,
                          shape: squircle(13) as OutlinedBorder,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlyphIcon(manualLit ? G.check : G.plus, size: 11, color: manualLit ? lineTextTone(lineColor, c) : c.label2),
                            const SizedBox(width: 3),
                            Text(
                              manualLit ? '已打卡' : '打卡',
                              style: AppText.caption.copyWith(
                                color: manualLit ? lineTextTone(lineColor, c) : c.label2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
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
    builder: (_, t, _) => ColoredBox(
      color: context.c.elev2,
      child: Align(
        alignment: Alignment.topCenter,
        child: FractionallySizedBox(
          heightFactor: t,
          widthFactor: 1,
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}

/// 区间胶囊：视觉上只显示里程与打卡状态，读屏保留完整站名。，整行 48dp 热区；点亮时轨道注入线路色、胶囊弹出对勾。
class _SegmentCapsule extends StatefulWidget {
  const _SegmentCapsule({
    required this.from,
    required this.to,
    required this.km,
    required this.lit,
    required this.lineColor,
    required this.onTap,
  });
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
        child: Stack(
          children: [
            Positioned(
              left: _railX - 2,
              top: 0,
              bottom: 0,
              width: 4,
              child: _Rail(lit: lit, color: widget.lineColor),
            ),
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
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScaleTransition(
                        scale: _pop,
                        child: AnimatedSwitcher(
                          duration: context.reduceMotion ? Duration.zero : Motion.base,
                          child: GlyphIcon(lit ? G.check : G.circle, key: ValueKey(lit), size: 15, color: lit ? tone : c.label3),
                        ),
                      ),
                      const SizedBox(width: 6),

                      Text(
                        '${widget.km.toStringAsFixed(1)} km',
                        style: AppText.num(12.5, weight: FontWeight.w600).copyWith(color: lit ? tone : c.label2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单独选站打卡弹窗：支持按线路筛选、站名/拼音实时搜索、点按即完成单站打卡/取消。
class _SingleStationPickerSheet extends StatefulWidget {
  const _SingleStationPickerSheet();

  @override
  State<_SingleStationPickerSheet> createState() => _SingleStationPickerSheetState();
}

class _SingleStationPickerSheetState extends State<_SingleStationPickerSheet> {
  final _search = TextEditingController();
  String _q = '';
  int? _lineFilter;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final fm = ctl.fullMap;
    final c = context.c;
    final checkedStations = ctl.state.checkedInStations.toSet();
    final fp = ctl.footprintSummary();

    final q = _q.trim().toLowerCase().replaceAll(' ', '');
    final baseList = _lineFilter == null
        ? fm.stations
        : [
            for (final sid in fm.line(_lineFilter!)?.stationIDs ?? const <int>[])
              if (fm.station(sid) case final st?) st,
          ];
    final hits = q.isEmpty
        ? baseList
        : baseList.where((s) => s.name.toLowerCase().contains(q) || s.initials.contains(q) || s.fullPinyin.contains(q)).toList();

    return SheetBody(
      title: '单独选站打卡（已单站 ${checkedStations.length} 站）',
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.76,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: prism.SearchField(
                controller: _search,
                hintText: '搜站名或拼音，点按直接打卡',
                autocorrect: false,
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(height: Gap.x2),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                children: [
                  Pressable(
                    onTap: () => setState(() => _lineFilter = null),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: _lineFilter == null ? c.accent : c.elev2,
                        shape: squircle(16) as OutlinedBorder,
                      ),
                      child: Text(
                        '全部 (${fm.stations.length})',
                        style: AppText.caption.copyWith(
                          color: _lineFilter == null ? c.onAccent : c.label2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  for (final l in fm.lines) ...[
                    const SizedBox(width: 6),
                    Pressable(
                      onTap: () => setState(() => _lineFilter = _lineFilter == l.id ? null : l.id),
                      child: Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: _lineFilter == l.id ? Color(l.colorArgb) : c.elev2,
                          shape: squircle(16) as OutlinedBorder,
                        ),
                        child: Text(
                          l.shortName,
                          style: AppText.caption.copyWith(
                            color: _lineFilter == l.id ? onLineColor(Color(l.colorArgb)) : c.label2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Gap.x2),
            Expanded(
              child: hits.isEmpty
                  ? const EmptyHint(glyph: G.search, title: '没有匹配的车站')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.x6),
                      itemCount: hits.length,
                      itemBuilder: (ctx, i) {
                        final st = hits[i];
                        final isManual = checkedStations.contains(st.name);
                        final isVisited = fp.visitedStationIDs.contains(st.id);
                        return Pressable(
                          onTap: () => ctl.toggleStationCheckIn(st.name),
                          scale: 0.985,
                          child: SizedBox(
                            height: 50,
                            child: Row(
                              children: [
                                AnimatedContainer(
                                  duration: ctx.reduceMotion ? Duration.zero : Motion.base,
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isManual ? c.success : (isVisited ? c.accentSoft : c.elev2),
                                    border: Border.all(
                                      color: isManual ? c.success : (isVisited ? c.accent : c.label3),
                                      width: 1.8,
                                    ),
                                  ),
                                  child: isManual
                                      ? Center(child: GlyphIcon(G.check, size: 13, color: c.onAccent))
                                      : null,
                                ),
                                const SizedBox(width: Gap.x3),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        st.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppText.bodyStrong.copyWith(color: isManual ? c.label : c.label2),
                                      ),
                                      if (!isManual && isVisited)
                                        Text('已由区段点亮', style: AppText.caption.copyWith(color: c.label3)),
                                    ],
                                  ),
                                ),
                                for (final lid in st.lineIDs.take(4))
                                  Padding(
                                    padding: const EdgeInsets.only(left: 4),
                                    child: LineBadge(
                                      label: fm.line(lid)!.shortName,
                                      color: Color(fm.line(lid)!.colorArgb),
                                      size: LineBadgeSize.small,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
