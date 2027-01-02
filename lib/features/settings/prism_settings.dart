// Shared Prism surfaces for preferences, backup and local capture.
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../widgets/core.dart';

class SettingsSurface extends StatelessWidget {
  const SettingsSurface({super.key, required this.child, this.padding = const EdgeInsets.all(Gap.x4)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) =>
      prism.Card(inert: true, radius: Radii.card, padding: padding, fill: context.c.elev1, child: child);
}

class PreferenceGroup extends StatelessWidget {
  const PreferenceGroup(this.title, this.rows, {super.key, this.first = false});
  final String title;
  final List<Preference> rows;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final edge = const Radius.circular(Radii.card);
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prism.ListHeader(title: title, padding: EdgeInsets.fromLTRB(Gap.x1, first ? 0 : Gap.x5, Gap.x1, Gap.x2)),
        for (final (i, r) in rows.indexed) ...[
          prism.Card(
            key: ValueKey(r.title),
            fill: c.elev1,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? edge : Radius.zero,
                bottom: i == rows.length - 1 ? edge : Radius.zero,
              ),
            ),
            onPressed: r.busy
                ? null
                : () {
                    Haptic.tap();
                    r.activate();
                  },
            child: prism.ListRow(
              minHeight: 56,
              minVerticalPadding: 11,
              horizontalTitleGap: 8,
              leading: prism.GlyphBadge(glyph: r.glyph, tone: r.tone),
              title: Text(r.title, style: AppText.body.copyWith(color: r.danger ? c.danger : c.label)),
              subtitle: r.subtitle == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(r.subtitle!, style: AppText.footnote.copyWith(color: c.label2, height: 1.35)),
                    ),
              trailing: r.value == null
                  ? (r.trailing ?? GlyphIcon(G.chevron, size: 16, color: c.label3))
                  : prism.Switch(
                      value: r.value!,
                      semanticLabel: r.title,
                      onChanged: r.busy
                          ? null
                          : (value) {
                              if (value != r.value) {
                                Haptic.tap();
                                r.activate();
                              }
                            },
                    ),
            ),
          ),
          if (i + 1 < rows.length)
            ColoredBox(
              color: c.elev1,
              child: Padding(
                padding: const EdgeInsets.only(left: Gap.x4 + prism.listBadgeSize + prism.listBadgeTitleGap),
                child: SizedBox(
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  child: ColoredBox(color: c.separator),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class Preference {
  const Preference(
    this.glyph,
    this.title,
    this.activate, {
    this.subtitle,
    this.tone = prism.GlyphTone.settings,
    this.value,
    this.danger = false,
    this.busy = false,
    this.trailing,
  });
  final Glyph glyph;
  final String title;
  final VoidCallback activate;
  final String? subtitle;
  final prism.GlyphTone tone;
  final bool? value;
  final bool danger, busy;
  final Widget? trailing;
}
