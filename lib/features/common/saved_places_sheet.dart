// 常去地点管理弹窗：支持设定「家」「公司」「学校」及任意自定义常去车站。
// 设定后自动联动首页 1 键直达、选站置顶标签与 AMIE-Apex 冷启动时空预测。

import 'package:flutter/widgets.dart';

import '../../data/engine/shanghai_station_semantics.dart';
import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import 'station_picker.dart';

Future<void> openSavedPlacesSheet(BuildContext context) => openSheet<void>(
  context,
  (_) => const _SavedPlacesSheet(),
);

Glyph glyphForSavedPlace(SavedPlaceKind kind) => switch (kind) {
  SavedPlaceKind.home => G.home,
  SavedPlaceKind.work => G.fare,
  SavedPlaceKind.school => G.sparkle,
  SavedPlaceKind.custom => G.flag,
};

class _SavedPlacesSheet extends StatefulWidget {
  const _SavedPlacesSheet();

  @override
  State<_SavedPlacesSheet> createState() => _SavedPlacesSheetState();
}

class _SavedPlacesSheetState extends State<_SavedPlacesSheet> {
  final _customLabel = TextEditingController();

  @override
  void dispose() {
    _customLabel.dispose();
    super.dispose();
  }

  Future<void> _pickForKind(BuildContext context, SavedPlaceKind kind, {String? existingStation}) async {
    final ctl = ToolboxScope.read(context);
    final chosen = await pickStation(
      context,
      title: '选择「${kind.defaultLabel}」附近地铁站',
      current: existingStation,
    );
    if (chosen == null || !context.mounted) return;
    ctl.setSavedPlace(kind: kind, stationName: chosen);
    context.toast('已将「${kind.defaultLabel}」设为 $chosen');
  }

  Future<void> _addCustom(BuildContext context) async {
    final ctl = ToolboxScope.read(context);
    final chosen = await pickStation(context, title: '选择自定义常去车站');
    if (chosen == null || !context.mounted) return;
    final rawLabel = _customLabel.text.trim();
    final label = rawLabel.isEmpty ? chosen : rawLabel;
    ctl.setSavedPlace(kind: SavedPlaceKind.custom, label: label, stationName: chosen);
    _customLabel.clear();
    if (context.mounted) context.toast('已添加常去地点「$label · $chosen」');
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final places = ctl.state.savedPlaces;
    SavedStationPlace? byKind(SavedPlaceKind k) => places.where((p) => p.kind == k).firstOrNull;
    final customs = places.where((p) => p.kind == SavedPlaceKind.custom).toList();

    return SheetBody(
      title: '常去地点（家 / 公司 / 学校）',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '设定常去地点后，首页可 1 键直达，AMIE 端侧模型也会结合早晚高峰与节假日为您优先预测通勤/回家路线。',
              style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
            ),
            const SizedBox(height: Gap.x3),
            for (final kind in const [SavedPlaceKind.home, SavedPlaceKind.work, SavedPlaceKind.school]) ...[
              () {
                final cur = byKind(kind);
                final sem = cur == null ? null : ShanghaiStationSemantics.of(cur.stationName);
                return Padding(
                  padding: const EdgeInsets.only(bottom: Gap.x2),
                  child: Inset(
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(11) as OutlinedBorder),
                          child: Center(child: GlyphIcon(glyphForSavedPlace(kind), size: 18, color: c.accentText)),
                        ),
                        const SizedBox(width: Gap.x3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(kind.defaultLabel, style: AppText.bodyStrong.copyWith(color: c.label)),
                              const SizedBox(height: 2),
                              Text(
                                cur == null
                                    ? '未设置 · 点右侧选站'
                                    : (sem == null ? cur.stationName : '${cur.stationName} · ${sem.badgeText}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.footnote.copyWith(color: cur == null ? c.label3 : c.accentText),
                              ),
                            ],
                          ),
                        ),
                        if (cur != null) ...[
                          PillButton(
                            label: '清除',
                            tone: ButtonTone.secondary,
                            onTap: () => ctl.removeSavedPlace(cur.id),
                          ),
                          const SizedBox(width: 6),
                        ],
                        PillButton(
                          label: cur == null ? '去设置' : '修改',
                          tone: cur == null ? ButtonTone.primary : ButtonTone.secondary,
                          onTap: () => _pickForKind(context, kind, existingStation: cur?.stationName),
                        ),
                      ],
                    ),
                  ),
                );
              }(),
            ],
            const SectionLabel('自定义常去地点'),
            Inset(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InputBox(controller: _customLabel, hint: '标签名，如「父母家」「健身房」「图书馆」'),
                      ),
                      const SizedBox(width: Gap.x2),
                      PillButton(
                        label: '选站添加',
                        glyph: G.plus,
                        tone: ButtonTone.primary,
                        onTap: () => _addCustom(context),
                      ),
                    ],
                  ),
                  if (customs.isNotEmpty) ...[
                    const SizedBox(height: Gap.x3),
                    Container(height: 0.5, color: c.separator),
                    const SizedBox(height: Gap.x2),
                    for (final item in customs)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            GlyphIcon(G.flag, size: 15, color: c.accentText),
                            const SizedBox(width: Gap.x2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.label, style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                                  Text(
                                    () {
                                      final sem = ShanghaiStationSemantics.of(item.stationName);
                                      return sem == null ? item.stationName : '${item.stationName} · ${sem.fullLabel}';
                                    }(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.caption.copyWith(color: c.label2),
                                  ),
                                ],
                              ),
                            ),
                            PillButton(
                              label: '删除',
                              tone: ButtonTone.secondary,
                              onTap: () => ctl.removeSavedPlace(item.id),
                            ),
                          ],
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
