// 选站抽屉：拼音全拼 / 首字母 / 线路名模糊搜索，可按线路筛选。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../data/engine/interaction_session.dart';
import '../../data/engine/shanghai_station_semantics.dart';
import '../../data/network/metro_network.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

Future<String?> pickStation(
  BuildContext context, {
  required String title,
  String? current,
  bool isOrigin = false,
  String? origin,
  DateTime? travelTime,
  PickContext purpose = PickContext.fare,
  Map<String, String>? prepared,
}) => openSheet<String>(
  context,
  (_) => _StationPicker(
    prepared: prepared,
    purpose: purpose,
    title: title,
    current: current,
    isOrigin: isOrigin,
    origin: origin,
    travelTime: travelTime,
  ),
);

class _StationPicker extends StatefulWidget {
  final PickContext purpose;
  final Map<String, String>? prepared;
  const _StationPicker({
    required this.purpose,
    this.prepared,
    required this.title,
    this.current,
    required this.isOrigin,
    this.origin,
    this.travelTime,
  });
  final bool isOrigin;
  final String? origin;
  final DateTime? travelTime;
  final String title;
  final String? current;
  @override
  State<_StationPicker> createState() => _StationPickerState();
}

class _StationPickerState extends State<_StationPicker> {
  String _q = '';
  final _scroll = ScrollController();
  void _change(VoidCallback update) {
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    setState(update);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int? _line;
  StationSemanticKind? _intent;
  static const _purposes = {
    StationSemanticKind.hub: '赶车',
    StationSemanticKind.commercial: '逛街',
    StationSemanticKind.tourism: '游玩',
    StationSemanticKind.medical: '就医',
    StationSemanticKind.university: '去高校',
    StationSemanticKind.exhibition: '看展',
  };

  late final _preferred = _suggestions();
  late final _generation = ToolboxScope.read(context).session.generation;
  PickKey get _key => (widget.purpose, widget.isOrigin, widget.origin);

  bool _submitted = false;
  void _choose(String name) {
    if (_submitted) return;
    _submitted = true;
    final ctl = ToolboxScope.read(context);
    if (ctl.learningEnabled && ctl.session.generation == _generation && widget.purpose != PickContext.via && name != widget.current) {
      ctl.session.select(_key, name, _preferred.keys.toList(), filtered: _q.trim().isNotEmpty || _line != null || _intent != null);
      if (widget.purpose == PickContext.fare) {
        ctl.observe(widget.isOrigin ? Interaction.origin : Interaction.destination);
      }
    }
    Navigator.of(context).pop(name);
  }

  Map<String, String> _suggestions() {
    final ctl = ToolboxScope.read(context);
    final prefs = ctl.state.preferences;
    if (widget.purpose == PickContext.via) return {};
    final query = widget.purpose != PickContext.ledger;
    final now = DateTime.now();
    final time = widget.travelTime;
    final past = time != null;
    final near = past ? null : ctl.nearestShanghaiStation;
    final suggestions = <String, String>{};
    if (widget.isOrigin && near != null) suggestions[near] = '附近车站';
    if (query && ctl.learningEnabled && !past) {
      final station = ctl.session.suggestion(_key);
      if (station != null) suggestions.putIfAbsent(station, () => '本次常查');
    }
    if (widget.isOrigin && prefs.personalized) {
      for (final e in ctl.predictOrigins(travelTime: past ? time : null).entries) {
        suggestions.putIfAbsent(e.key, () => e.value);
      }
    }
    if (!widget.isOrigin && widget.origin != null) {
      final choices =
          widget.prepared ??
          {
            for (final p in ctl.predictDestinations(origin: widget.origin, now: past ? time : null, limit: 5, includeQueries: query))
              p.stationName: p.reasonTag,
          };
      for (final e in choices.entries) {
        suggestions.putIfAbsent(e.key, () => e.value);
      }
    }
    if (prefs.personalized) {
      for (final p in ctl.state.savedPlaces) {
        suggestions.putIfAbsent(p.stationName, () => p.label);
      }
      for (final r in ctl.eligibleRides((past ? time : now).millisecondsSinceEpoch).take(6)) {
        suggestions.putIfAbsent(widget.isOrigin ? r.originName : r.destName, () => '最近乘坐');
      }
      if (query && !past) {
        for (final q
            in ctl.state.recentQueries
                .where((q) => q.suggestible && q.queriedAt > prefs.learnAfter && q.queriedAt < now.millisecondsSinceEpoch)
                .take(4)) {
          suggestions.putIfAbsent(widget.isOrigin ? q.originName : q.destName, () => '最近查过');
        }
      }
    }
    if (!past && widget.origin != null) suggestions.removeWhere((name, _) => ctl.hidden(widget.origin!, name));
    suggestions.remove(widget.current);
    suggestions.remove(widget.origin);
    return suggestions;
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final net = ctl.network;
    final c = context.c;
    // Fixed per opening, including after the worker completes mid-gesture.
    final active = _generation == ctl.session.generation;
    final results = net.searchStations(
      _q,
      lineID: _line,
      preferred: active && _line == null && ctl.learningEnabled ? _preferred.keys.toSet() : const {},
    );
    // 语义检索兜底：支持搜「商业街」「火车站」「机场」「CBD」「医院」「大学」「乐园」直达对应上海车站
    if (_q.trim().length >= 2) {
      final seenIds = {for (final s in results) s.id};
      for (final name in ShanghaiStationSemantics.searchBySemantics(_q)) {
        final sid = net.stationID(name);
        if (sid == null || seenIds.contains(sid)) continue;
        final st = net.station(sid);
        if (st == null) continue;
        if (_line != null && !st.lineIDs.contains(_line)) continue;
        results.add(st);
        seenIds.add(sid);
      }
    }
    if (!widget.isOrigin && widget.origin != null && widget.purpose != PickContext.via) {
      results.removeWhere((s) => s.name == widget.origin);
    }
    final smartTagByName = active && _line == null && _q.trim().isEmpty ? _preferred : const <String, String>{};
    if (smartTagByName.isNotEmpty) {
      final preferred = [
        for (final name in smartTagByName.keys)
          if (net.stationID(name) case final int id) net.station(id)!,
      ];
      results.removeWhere((s) => smartTagByName.containsKey(s.name));
      results.insertAll(0, preferred);
    }
    // Explicit intent stays in this picker only. Filter the complete network,
    // preserving personal ordering inside the matching station set.
    if (_intent case final kind?) {
      results.removeWhere((s) => ShanghaiStationSemantics.of(s.name)?.hasKind(kind) != true);
    }
    return SheetBody(
      title: widget.title,
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * 0.72 - MediaQuery.viewInsetsOf(context).bottom * .55).clamp(185.0, 740.0),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: prism.SearchField(
                hintText: '站名、拼音，或搜「商业街」「火车站」「机场」',
                autocorrect: false,
                onSubmitted: () {
                  if (_q.trim().isNotEmpty && results.isNotEmpty) _choose(results.first.name);
                },
                onChanged: (v) => _change(() => _q = v),
              ),
            ),
            const SizedBox(height: Gap.x2),
            LineChipBar(
              items: [for (final l in net.lines) LineChipItem(id: l.id, label: l.shortName, color: Color(l.colorArgb))],
              selected: {?_line},
              onTap: (id) => _change(() => _line = _line == id ? null : id),
            ),
            if (!widget.isOrigin &&
                widget.origin != null &&
                widget.purpose == PickContext.fare &&
                (_intent != null || (_q.isEmpty && MediaQuery.viewInsetsOf(context).bottom == 0)))
              SizedBox(
                height: Gap.hit,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                  children: [
                    for (final e in _purposes.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.x2),
                        child: Center(
                          child: PillButton(
                            label: _intent == e.key ? '${e.value} ×' : e.value,
                            tone: _intent == e.key ? ButtonTone.primary : ButtonTone.secondary,
                            onTap: () => _change(() => _intent = _intent == e.key ? null : e.key),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('没有匹配的车站', style: AppText.body.copyWith(color: c.label)),
                            if (_intent != null)
                              PillButton(label: '清除出行目的', onTap: () => _change(() => _intent = null))
                            else if (_line != null)
                              PillButton(label: '搜索全部线路', onTap: () => _change(() => _line = null))
                            else
                              Text('试试站名或拼音首字母', style: AppText.footnote.copyWith(color: c.label2)),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
                      itemCount: results.length,
                      itemBuilder: (context, i) {
                        final st = results[i];
                        final selected = st.name == widget.current;
                        return Entrance(
                          index: _q.isEmpty && _line == null ? i : 8,
                          child: Pressable(
                            onTap: () => _choose(st.name),
                            scale: 0.985,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              padding: const EdgeInsets.symmetric(horizontal: Gap.x3),
                              decoration: ShapeDecoration(color: selected ? c.accentSoft : null, shape: squircle(14) as OutlinedBorder),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                st.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppText.body.copyWith(
                                                  color: c.label,
                                                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                                                ),
                                              ),
                                            ),
                                            if (smartTagByName[st.name] case final tag?) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: ShapeDecoration(
                                                  color: tag == '附近车站' ? c.success.withValues(alpha: 0.14) : c.accentSoft,
                                                  shape: squircle(6) as OutlinedBorder,
                                                ),
                                                child: Text(
                                                  tag,
                                                  style: AppText.caption.copyWith(
                                                    color: tag == '附近车站' ? c.success : c.accentText,
                                                    fontSize: 10.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          () {
                                            final sem = ShanghaiStationSemantics.of(st.name);
                                            return sem == null ? st.fullPinyin : '${sem.badgeText} · ${sem.summary}';
                                          }(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.caption.copyWith(color: c.label3, fontWeight: FontWeight.w400),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 4,
                                    children: [
                                      for (final lid in st.lineIDs)
                                        if (net.line(lid) case final MetroLineInfo l)
                                          LineBadge(label: l.shortName, color: Color(l.colorArgb), size: LineBadgeSize.small),
                                    ],
                                  ),
                                ],
                              ),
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

Future<String?> pickCityStation(
  BuildContext context,
  String cityId, {
  required String title,
  String? current,
  bool isOrigin = false,
  String? origin,
  DateTime? travelTime,
}) {
  if (cityId == 'SH') {
    return pickStation(
      context,
      purpose: origin == null && !isOrigin ? PickContext.via : PickContext.ledger,
      title: title,
      current: current,
      isOrigin: isOrigin,
      origin: origin,
      travelTime: travelTime,
    );
  }
  final city = ToolboxScope.read(context).cityAtlas.cityById(cityId);
  final stations = (city?.stations.map((s) => s.name).toSet() ?? <String>{}).toList();
  var query = '';
  return openSheet<String>(
    context,
    (sheet) => StatefulBuilder(
      builder: (context, update) {
        final list = stations.where((s) => s.contains(query.trim())).toList();
        return SheetBody(
          title: '${city?.name ?? cityId} · $title',
          child: SizedBox(
            height: (MediaQuery.sizeOf(context).height * .6 - MediaQuery.viewInsetsOf(context).bottom * .5).clamp(176.0, 640.0),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                  child: prism.SearchField(
                    hintText: '搜索站名',
                    autocorrect: false,
                    onChanged: (s) => update(() => query = s),
                    onSubmitted: () {
                      if (list.length == 1) Navigator.of(sheet).pop(list.single);
                    },
                  ),
                ),
                if (list.isEmpty) Text('没有匹配的站名', style: AppText.body.copyWith(color: context.c.label2)),
                Expanded(
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, index) {
                      final name = list[index];
                      return Pressable(
                        onTap: () => Navigator.of(sheet).pop(name),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Gap.page, vertical: Gap.x3),
                          child: Text(name, style: AppText.body.copyWith(color: name == current ? context.c.accentText : context.c.label)),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
