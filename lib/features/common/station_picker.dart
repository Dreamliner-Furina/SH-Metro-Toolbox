// 选站抽屉：拼音全拼 / 首字母 / 线路名模糊搜索，可按线路筛选。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../data/network/metro_network.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

Future<String?> pickStation(BuildContext context, {required String title, String? current}) =>
    openSheet<String>(context, (_) => _StationPicker(title: title, current: current));

class _StationPicker extends StatefulWidget {
  const _StationPicker({required this.title, this.current});
  final String title;
  final String? current;
  @override
  State<_StationPicker> createState() => _StationPickerState();
}

class _StationPickerState extends State<_StationPicker> {
  String _q = '';
  int? _line;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final net = ctl.network;
    final c = context.c;
    final results = net.searchStations(_q, lineID: _line);
    final nearStation = ctl.nearestShanghaiStation;
    final smartPreds = (_line == null && _q.trim().isEmpty)
        ? ctl.predictDestinations(cityId: 'SH', origin: nearStation ?? ctl.state.calcOriginName, limit: 4)
        : const [];
    final smartTagByName = <String, String>{
      if (nearStation != null) nearStation: '离你最近',
      for (final p in smartPreds) p.stationName: p.reasonTag,
    };
    if (_line == null && _q.trim().isEmpty) {
      final recents = <String>{
        if (nearStation != null) nearStation,
        for (final p in smartPreds) p.stationName,
        for (final query in ctl.state.recentQueries.take(5)) ...[query.originName, query.destName],
        for (final ride in ctl.state.rideLogs.take(3)) ...[ride.originName, ride.destName],
      }..remove(widget.current);
      final preferred = [
        for (final name in recents)
          if (net.stationID(name) case final int id) net.station(id)!,
      ];
      results.removeWhere((s) => recents.contains(s.name));
      results.insertAll(0, preferred);
    }
    return SheetBody(
      title: widget.title,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: prism.SearchField(
                hintText: '站名、拼音或首字母',
                autocorrect: false,
                onSubmitted: () {
                  if (results.isNotEmpty) Navigator.of(context).pop(results.first.name);
                },
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(height: Gap.x2),
            LineChipBar(
              items: [for (final l in net.lines) LineChipItem(id: l.id, label: l.shortName, color: Color(l.colorArgb))],
              selected: {?_line},
              onTap: (id) => setState(() => _line = _line == id ? null : id),
            ),
            Expanded(
              child: results.isEmpty
                  ? const EmptyHint(glyph: G.search, title: '没有找到车站', message: '换个关键词，或取消线路筛选')
                  : ListView.builder(
                      key: ValueKey((_line, _q)),
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
                      itemCount: results.length,
                      itemBuilder: (context, i) {
                        final st = results[i];
                        final selected = st.name == widget.current;
                        return Entrance(
                          index: _q.isEmpty ? i : 8,
                          child: Pressable(
                            onTap: () => Navigator.of(context).pop(st.name),
                            scale: 0.985,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              padding: const EdgeInsets.symmetric(horizontal: Gap.x3),
                              decoration: ShapeDecoration(
                                color: selected ? c.accentSoft : null,
                                shape: squircle(14) as OutlinedBorder,
                              ),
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
                                                  color: tag == '离你最近' ? c.success.withValues(alpha: 0.14) : c.accentSoft,
                                                  shape: squircle(6) as OutlinedBorder,
                                                ),
                                                child: Text(
                                                  tag,
                                                  style: AppText.caption.copyWith(
                                                    color: tag == '离你最近' ? c.success : c.accentText,
                                                    fontSize: 10.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          st.fullPinyin,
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
