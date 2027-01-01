// 在役车辆打卡：57 种在役车型、1315 列车号库；车头矢量立绘为视觉主角。
// 支持 4/5 位车号与 5/6 位车厢号自动识别、未收录新车自定义打卡、我的车辆足迹。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../data/fleet/city_fleets.dart';
import '../../data/fleet/fleet_database.dart';
import '../../data/trivia/metro_trivia.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../settings/settings_page.dart';

class FleetPage extends StatefulWidget {
  const FleetPage({super.key, required this.bottomInset});
  final double bottomInset;
  @override
  State<FleetPage> createState() => _FleetPageState();
}

enum _FleetMode { catalog, mine }

enum _CatalogFilter { all, uncollected, collected }

class _FleetPageState extends State<FleetPage> {
  _FleetMode _mode = _FleetMode.catalog;
  _CatalogFilter _filter = _CatalogFilter.all;
  String? _cityOverride;
  String _lineFilter = '1号线';
  final _search = TextEditingController();
  String _q = '';
  final _expanded = <String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final activeCityId = _cityOverride ?? ctl.detectedCityId;
    final activeCityName = ctl.cityAtlas.cityName(activeCityId);
    final hasFleet = CityFleetDatabase.hasFleet(activeCityId);
    final citySeries = CityFleetDatabase.seriesForCity(activeCityId);
    final records = ctl.state.trainCheckIns;
    final checkedNums = {for (final r in records) r.trainNumber.toUpperCase()};
    final collectedSeries = citySeries
        .where((s) => s.trainNumbers.any((n) => checkedNums.contains(n.toUpperCase())))
        .length;
    final searching = _q.trim().isNotEmpty;
    void toggle(MetroTrainSeries s) => setState(() {
      if (!_expanded.remove(s.id)) _expanded.add(s.id);
    });
    final lines = CityFleetDatabase.lineNamesForCity(activeCityId);
    final effectiveLine = lines.contains(_lineFilter) ? _lineFilter : (lines.isNotEmpty ? lines.first : '');
    final (hit, matched) = activeCityId == 'SH'
        ? MetroFleetDatabase.search(_q)
        : () {
            final q = _q.trim().toUpperCase().replaceAll(' ', '');
            if (q.isEmpty) return (null, const <MetroTrainSeries>[]);
            final exact = CityFleetDatabase.lookupAnyCity(q, cityId: activeCityId);
            final list = citySeries
                .where(
                  (s) =>
                      s.modelCode.toUpperCase().contains(q) ||
                      s.lineName.toUpperCase().contains(q) ||
                      (s.legacyCode?.toUpperCase().contains(q) ?? false) ||
                      s.manufacturer.toUpperCase().contains(q) ||
                      exact?.series.id == s.id,
                )
                .toList();
            return (exact, list);
          }();

    Color lineColor(String name) {
      if (activeCityId != 'SH') {
        final found = citySeries.where((s) => s.lineName == name).firstOrNull;
        if (found != null) return Color(found.lineColorArgb);
      }
      return Color(MetroFleetDatabase.lineColor(name) ?? ctl.fullMap.line(ctl.fullMap.lineID(name) ?? 0)?.colorArgb ?? 0xFF0A5FD8);
    }

    String shortOf(String name) =>
        activeCityId == 'SH' && ctl.fullMap.lineID(name) != null
            ? ctl.fullMap.line(ctl.fullMap.lineID(name)!)!.shortName
            : name.replaceAll('号线', '');

    // 城市快速切换列表：已收录车型城市优先（上海、贵阳、北京、广州、深圳、杭州），后接全国其余 20 城
    final cityIds = <String>[
      ...CityFleetDatabase.supportedFleetCities,
      for (final city in ctl.cityAtlas.cities)
        if (!CityFleetDatabase.supportedFleetCities.contains(city.id)) city.id,
    ];

    return AppPage(
      title: '车辆',
      bottomInset: widget.bottomInset,
      actions: [SettingsAction(onTap: () => pushPage(context, (_) => const SettingsPage()))],
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cityIds.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final cid = cityIds[idx];
              final selected = cid == activeCityId;
              final supported = CityFleetDatabase.hasFleet(cid);
              return Pressable(
                onTap: () => setState(() {
                  _cityOverride = cid;
                  final nextLines = CityFleetDatabase.lineNamesForCity(cid);
                  if (nextLines.isNotEmpty) _lineFilter = nextLines.first;
                }),
                scale: 0.94,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: selected ? c.accent : c.elev1,
                    shape: squircle(16) as OutlinedBorder,
                  ),
                  child: Text(
                    '${ctl.cityAtlas.cityName(cid)}${supported ? '' : ' · 待收录'}',
                    style: AppText.caption.copyWith(
                      color: selected ? c.onAccent : (supported ? c.label : c.label3),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: Gap.x2),
        if (!hasFleet)
          AppCard(
            child: Column(
              children: [
                EmptyHint(
                  glyph: G.train,
                  title: '$activeCityName暂未收录车型库',
                  message: '当前城市已支持 GPS/IP 定位与自动跨城记账；车型图鉴现已收录上海（57 款）、贵阳（全 4 线）及北/广/深/杭主力车型。',
                ),
                const SizedBox(height: Gap.x2),
                Wrap(
                  spacing: Gap.x2,
                  runSpacing: Gap.x2,
                  alignment: WrapAlignment.center,
                  children: [
                    PillButton(
                      label: '查看上海（57 款）',
                      tone: ButtonTone.primary,
                      onTap: () => setState(() {
                        _cityOverride = 'SH';
                        _lineFilter = '1号线';
                      }),
                    ),
                    PillButton(
                      label: '查看贵阳（全 4 线）',
                      onTap: () => setState(() {
                        _cityOverride = 'GY';
                        _lineFilter = '1号线';
                      }),
                    ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          Row(
            children: [
              GlyphIcon(G.train, size: 18, color: c.accentText),
              const SizedBox(width: 8),
              RollingNumber(
                '${citySeries.fold<int>(0, (sum, s) => sum + s.trainNumbers.where((n) => checkedNums.contains(n.toUpperCase())).length)}',
                style: AppText.num(20),
              ),
              Expanded(
                child: Text(' / ${CityFleetDatabase.totalTrainCount(activeCityId)} 列', style: AppText.subhead.copyWith(color: c.label2)),
              ),
              RollingNumber('$collectedSeries', style: AppText.num(20)),
              Text(' / ${citySeries.length} 车型', style: AppText.subhead.copyWith(color: c.label2)),
            ],
          ),
        const SizedBox(height: Gap.x3),
        prism.SearchField(controller: _search, hintText: '车号、车厢号或车型', autocorrect: false, onChanged: (v) => setState(() => _q = v)),
        if (!searching)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Center(child: GlyphIcon(G.sparkle, size: 17, color: c.accentText)),
                for (final t in const ['1152', '0201', '0952', '14025', 'JC4001', 'T0105'])
                  Pressable(
                    onTap: () {
                      _search.text = t;
                      setState(() => _q = t);
                    },
                    child: Center(
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: ShapeDecoration(color: c.elev1, shape: squircle(8) as OutlinedBorder),
                        child: Text(
                          t,
                          style: AppText.num(13, weight: FontWeight.w600).copyWith(color: c.label),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (searching) ...[
          const SizedBox(height: Gap.x2),
          if (hit != null)
            _LookupCard(key: ValueKey(hit.id), match: hit, checked: checkedNums.contains(hit.trainNumber.toUpperCase()))
          else if (matched.isNotEmpty)
            for (final s in matched)
              _SeriesCard(
                key: ValueKey(s.id),
                series: s,
                checkedNums: checkedNums,
                expanded: _expanded.contains(s.id),
                onToggle: () => toggle(s),
              )
          else if (checkedNums.contains(_q.trim().toUpperCase()))
            AppCard(
              child: NavRow(
                glyph: G.train,
                title: _q.trim().toUpperCase(),
                onTap: () => openTrainDetail(context, _q.trim().toUpperCase()),
              ),
            )
          else
            _CustomCheckIn(number: _q.trim().toUpperCase()),
        ] else ...[
          const SizedBox(height: Gap.x2),
          Segmented<_FleetMode>(
            segments: [(_FleetMode.catalog, '车型总览'), (_FleetMode.mine, '我的足迹（${records.length}）')],
            value: _mode,
            onChanged: (m) => setState(() => _mode = m),
          ),
          const SizedBox(height: Gap.x2),
          if (_mode == _FleetMode.catalog) ...[
            LineChipBar(
              padding: EdgeInsets.zero,
              items: [
                for (var i = 0; i < lines.length; i++) LineChipItem(id: i, label: shortOf(lines[i]), color: lineColor(lines[i])),
              ],
              selected: {lines.indexOf(effectiveLine)},
              onTap: (i) => setState(() => _lineFilter = lines[i]),
            ),
            const SizedBox(height: Gap.x2),
            Row(
              children: [
                for (final (i, item) in const [
                  (_CatalogFilter.all, '全部'),
                  (_CatalogFilter.uncollected, '未集齐'),
                  (_CatalogFilter.collected, '已打卡'),
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: Gap.x2),
                  Pressable(
                    onTap: () => setState(() => _filter = item.$1),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: _filter == item.$1 ? c.accent : c.accentSoft,
                        shape: squircle(17) as OutlinedBorder,
                      ),
                      child: Text(
                        item.$2,
                        style: AppText.subhead.copyWith(
                          color: _filter == item.$1 ? c.onAccent : c.accentText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Gap.x3),
            () {
              final raw = CityFleetDatabase.seriesByLine(activeCityId, effectiveLine);
              final filtered = switch (_filter) {
                _CatalogFilter.all => raw,
                _CatalogFilter.uncollected => raw.where((s) => s.trainNumbers.any((n) => !checkedNums.contains(n.toUpperCase()))).toList(),
                _CatalogFilter.collected => raw.where((s) => s.trainNumbers.any((n) => checkedNums.contains(n.toUpperCase()))).toList(),
              };
              if (filtered.isEmpty) {
                return AppCard(
                  child: EmptyHint(
                    glyph: G.train,
                    title: _filter == _CatalogFilter.collected ? '本线还没有打卡车型' : '本线车型已全部集齐',
                    message: _filter == _CatalogFilter.collected ? '点选任意车型下的车号即可完成首次打卡' : '太强了，切换到「全部」查看完整车号库',
                  ),
                );
              }
              return _Gallery(key: ValueKey((activeCityId, effectiveLine, _filter)), models: filtered, checked: checkedNums);
            }(),
          ] else if (records.isEmpty)
            const AppCard(
              child: EmptyHint(glyph: G.train, title: '还没有打卡的列车', message: '在车型总览里点按车号，或直接搜索车号'),
            )
          else
            for (final line in {for (final r in records) r.lineName}) ...[
              SectionLabel('$line · ${records.where((r) => r.lineName == line).length} 列'),
              AppCard(
                accentBar: lineColor(line),
                padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
                child: Column(
                  children: [
                    for (final r in records.where((r) => r.lineName == line))
                      Pressable(
                        onTap: () => openTrainDetail(context, r.trainNumber),
                        scale: 0.985,
                        child: SizedBox(
                          height: 56,
                          child: Row(
                            children: [
                              _Head(
                                name:
                                    CityFleetDatabase.lookupAnyCity(r.trainNumber)?.headAssetName ??
                                    MetroFleetDatabase.trainHeadAssetName(r.modelCode, r.modelCode, r.trainNumber),
                                size: 40,
                              ),
                              const SizedBox(width: Gap.x3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      children: [
                                        Text(r.trainNumber, style: AppText.num(18).copyWith(color: c.label)),
                                        if (r.rideCount > 1) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(6) as OutlinedBorder),
                                            child: Text('×${r.rideCount}', style: AppText.num(11).copyWith(color: c.accentText)),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      r.note.isEmpty ? r.modelCode : '${r.modelCode} · ${r.note}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.footnote.copyWith(color: c.label2),
                                    ),
                                  ],
                                ),
                              ),
                              GlyphIcon(G.chevron, size: 14, color: c.label3),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
        ],
        ],
      ],
    );
  }
}

/// 透明原图在同一基线上停靠，线路色只用于背景和收藏进度。
class _Head extends StatelessWidget {
  const _Head({required this.name, this.size = 96});
  final String? name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: GlyphIcon(G.train, size: size * .4, color: context.c.label2),
    );
    return SizedBox(
      width: size * .88,
      height: size,
      child: name == null
          ? fallback
          : Image.asset(
              MetroFleetDatabase.headAssetPath(name)!,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => fallback,
              frameBuilder: (_, child, frame, cached) => cached || context.reduceMotion
                  ? child
                  : AnimatedSwitcher(duration: Motion.base, child: frame == null ? fallback : child),
            ),
    );
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({super.key, required this.models, required this.checked});
  final List<MetroTrainSeries> models;
  final Set<String> checked;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return LayoutBuilder(
      builder: (ctx, box) {
        const gap = LayoutToken.galleryGap;
        final columns = box.maxWidth > 520 ? 3 : 2;
        final width = (box.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (i, s) in models.indexed)
              SizedBox(
                width: width,
                child: Entrance(
                  index: i,
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    onTap: () => _inspect(context, s),
                    child: Column(
                      children: [
                        Container(
                          width: width,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [c.illuminated(Color(s.lineColorArgb)), c.elev1],
                            ),
                          ),
                          padding: const EdgeInsets.only(top: 12),
                          child: Center(
                            child: Hero(
                              tag: s,
                              child: _Head(name: s.headAssetName, size: LayoutToken.imageHeight),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(s.id, style: AppText.vehicle.copyWith(color: c.label)),
                                    ),
                                  ),
                                  GlyphIcon(G.chevron, size: 16, color: c.label2),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      s.introYear,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.footnote.copyWith(color: c.muted),
                                    ),
                                  ),
                                  Text('${count(s)}/${s.trainNumbers.length}', style: AppText.num(14).copyWith(color: c.label2)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ProgressTrack(value: count(s) / s.trainNumbers.length, height: 4, color: Color(s.lineColorArgb)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  int count(MetroTrainSeries s) => s.trainNumbers.where((n) => checked.contains(n.toUpperCase())).length;

  void _inspect(BuildContext context, MetroTrainSeries series) {
    // 统一使用 CardPageRoute，避免半透明淡出时两页文字重影，同时恢复 iOS/Android 边缘侧滑返回与 Hero 飞跃。
    pushPage<void>(context, (_) => _ModelPage(series));
  }
}

class _ModelPage extends StatelessWidget {
  const _ModelPage(this.series);
  final MetroTrainSeries series;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    return AppPage(
      title: series.id,
      showBack: true,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.card),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [c.illuminated(Color(series.lineColorArgb)), c.canvas],
            ),
          ),
          child: Center(
            child: Hero(
              tag: series,
              child: _Head(name: series.headAssetName, size: 240),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SeriesCard(
          series: series,
          checkedNums: {for (final r in ctl.state.trainCheckIns) r.trainNumber.toUpperCase()},
          expanded: true,
          onToggle: null,
        ),
      ],
    );
  }
}

class _SeriesCard extends StatelessWidget {
  const _SeriesCard({super.key, required this.series, required this.checkedNums, required this.expanded, required this.onToggle});
  final MetroTrainSeries series;
  final Set<String> checkedNums;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final col = Color(series.lineColorArgb);
    final done = series.trainNumbers.where((n) => checkedNums.contains(n.toUpperCase())).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.x3),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (onToggle == null) ...[
              Row(
                children: [
                  LineBadge(label: series.lineName, color: col),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(series.formation, style: AppText.subhead.copyWith(color: c.label)),
                  ),
                  Text('${series.maxSpeedKmh} km/h', style: AppText.num(16).copyWith(color: c.label)),
                ],
              ),
              const SizedBox(height: 12),
              Text(series.features, style: AppText.body.copyWith(color: c.label)),
              const SizedBox(height: 10),
              _ModelDetailAccordion(series: series, lineColor: col),
              const SizedBox(height: 12),
              ProgressTrack(value: done / series.trainNumbers.length, color: col),
            ] else
              Pressable(
                onTap: onToggle,
                scale: 0.99,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedScale(
                      scale: expanded ? 1.06 : 1,
                      curve: Motion.springCurve(Motion.gentle),
                      duration: context.reduceMotion ? Duration.zero : Motion.slow,
                      child: _Head(name: series.headAssetName, size: MediaQuery.sizeOf(context).width < 360 ? 74 : 96),
                    ),
                    const SizedBox(width: Gap.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: LineBadge(label: series.id, color: col),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '$done/${series.trainNumbers.length}',
                                style: AppText.num(
                                  14,
                                  weight: FontWeight.w600,
                                ).copyWith(color: done == series.trainNumbers.length ? c.success : c.label2),
                              ),
                              AnimatedRotation(
                                turns: expanded ? 0.5 : 0,
                                duration: context.reduceMotion ? Duration.zero : Motion.slow,
                                curve: Motion.emphasized,
                                child: GlyphIcon(G.chevronDown, size: 16, color: c.label3),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            series.features,
                            maxLines: expanded ? 4 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${series.formation} · ${series.introYear} · ${series.maxSpeedKmh} km/h',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.footnote.copyWith(color: c.label2),
                          ),
                          const SizedBox(height: Gap.x2),
                          ProgressTrack(value: done / series.trainNumbers.length, color: col, height: 4),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            AnimatedSize(
              duration: context.reduceMotion ? Duration.zero : Motion.slow,
              curve: Motion.emphasized,
              alignment: Alignment.topCenter,
              child: !expanded
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: Gap.x3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (onToggle != null) ...[
                            _ModelDetailAccordion(series: series, lineColor: col),
                            const SizedBox(height: Gap.x2),
                          ] else ...[
                            Text(
                              [series.manufacturer, ?series.legacyCode].join(' · '),
                              style: AppText.footnote.copyWith(color: c.label2),
                            ),
                            const SizedBox(height: Gap.x2),
                          ],
                          LayoutBuilder(
                            builder: (context, box) {
                              final cols = (box.maxWidth / 64).floor().clamp(2, 8);
                              final w = (box.maxWidth - (cols - 1) * 6) / cols;
                              return Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final n in series.trainNumbers)
                                    _TrainChip(
                                      width: w,
                                      number: n,
                                      color: col,
                                      checked: checkedNums.contains(n.toUpperCase()),
                                      rideCount: ctl.trainCheckIn(n)?.rideCount ?? 0,
                                      onTap: () {
                                        if (checkedNums.contains(n.toUpperCase())) {
                                          openTrainDetail(context, n);
                                        } else {
                                          ctl.checkInTrain(n, series.modelCode, series.lineName);
                                          context.toast('已打卡 $n · ${series.modelCode}');
                                        }
                                      },
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelDetailAccordion extends StatefulWidget {
  const _ModelDetailAccordion({required this.series, required this.lineColor});
  final MetroTrainSeries series;
  final Color lineColor;

  @override
  State<_ModelDetailAccordion> createState() => _ModelDetailAccordionState();
}

class _ModelDetailAccordionState extends State<_ModelDetailAccordion> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = widget.series;
    final tech = MetroTrivia.modelTechProfile(
      modelCode: s.modelCode,
      lineName: s.lineName,
      formation: s.formation,
      maxSpeedKmh: s.maxSpeedKmh,
      introYear: s.introYear,
    );
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;

    return Container(
      decoration: ShapeDecoration(color: c.elev2, shape: squircle(14) as OutlinedBorder),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _open,
            button: true,
            child: Pressable(
              onTap: () => setState(() => _open = !_open),
              scale: 0.99,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: 11),
                child: Row(
                  children: [
                    GlyphIcon(G.sparkle, size: 15, color: lineTextTone(widget.lineColor, c)),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Text(
                        '车型技术档案 · ${_open ? '收起' : '点按展开更多细节'}',
                        style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600),
                      ),
                    ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0.0,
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
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(Gap.x3, 0, Gap.x3, Gap.x3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(height: 0.5, color: c.separator),
                        const SizedBox(height: Gap.x2),
                        _SpecRow('制造厂商', s.manufacturer),
                        if (s.legacyCode != null) _SpecRow('旧代号 / 平台', s.legacyCode!),
                        _SpecRow('投运年份', s.introYear),
                        _SpecRow('车号区间', '${s.rangeLabel}（共 ${s.trainNumbers.length} 列）'),
                        _SpecRow('供电方式', tech.power),
                        _SpecRow('车体规格', tech.body),
                        _SpecRow('信号与驾驶', tech.driving),
                        const SizedBox(height: Gap.x2),
                        Container(
                          padding: const EdgeInsets.all(Gap.x2 + 2),
                          decoration: ShapeDecoration(color: c.elev1, shape: squircle(10) as OutlinedBorder),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                MetroTrivia.decodeModelTip(s.modelCode, s.formation),
                                style: AppText.footnote.copyWith(color: c.label, height: 1.45),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '车迷看点：${tech.spotting}',
                                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  const _SpecRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label, style: AppText.footnote.copyWith(color: c.label2)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrainChip extends StatelessWidget {
  const _TrainChip({
    required this.width,
    required this.number,
    required this.color,
    required this.checked,
    this.rideCount = 0,
    required this.onTap,
  });
  final double width;
  final String number;
  final Color color;
  final bool checked;
  final int rideCount;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      semanticLabel: '$number${checked ? '，已打卡' : ''}',
      child: AnimatedContainer(
        duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 340),
        curve: Motion.standard,
        width: width,
        height: Gap.hit,
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: checked ? color : c.elev2, shape: squircle(12) as OutlinedBorder),
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSize(
                  duration: context.reduceMotion ? Duration.zero : Motion.slow,
                  curve: Motion.standard,
                  child: checked ? GlyphIcon(G.check, size: 14, color: onLineColor(color)) : const SizedBox.shrink(),
                ),
                Text(
                  rideCount > 1 ? '$number×$rideCount' : number,
                  style: AppText.num(
                    15,
                    weight: checked ? FontWeight.w700 : FontWeight.w400,
                  ).copyWith(color: checked ? onLineColor(color) : c.label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LookupCard extends StatelessWidget {
  const _LookupCard({super.key, required this.match, required this.checked});
  final TrainLookupMatch match;
  final bool checked;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final s = match.series;
    final col = Color(s.lineColorArgb);
    return AppCard(
      accentBar: col,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Head(name: match.headAssetName, size: 112),
              const SizedBox(width: Gap.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(match.trainNumber, style: AppText.num(36).copyWith(color: c.label)),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        LineBadge(label: s.lineName, color: col, size: LineBadgeSize.small),
                        Text(
                          s.modelCode,
                          style: AppText.num(14, weight: FontWeight.w600).copyWith(color: c.label2),
                        ),
                      ],
                    ),
                    if (match.matchedCarriageNumber != null) ...[
                      const SizedBox(height: 6),
                      Text('由车厢号 ${match.matchedCarriageNumber} 识别', style: AppText.footnote.copyWith(color: c.accentText)),
                    ],
                    const SizedBox(height: 6),
                    Text('${s.formation} · ${s.introYear}', style: AppText.footnote.copyWith(color: c.label2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x3),
          MorphButton(
            label: checked ? '已打卡 · 查看档案' : '打卡这列车',
            glyph: checked ? G.info : G.check,
            tone: checked ? ButtonTone.secondary : ButtonTone.primary,
            successLabel: '打卡成功',
            onPressed: () {
              if (checked) {
                openTrainDetail(context, match.trainNumber);
                return false;
              }
              ctl.checkInTrain(match.trainNumber, s.modelCode, s.lineName);
              return true;
            },
          ),
        ],
      ),
    );
  }
}

/// 未收录的新车：选择线路后自定义打卡。
class _CustomCheckIn extends StatefulWidget {
  const _CustomCheckIn({required this.number});
  final String number;
  @override
  State<_CustomCheckIn> createState() => _CustomCheckInState();
}

class _CustomCheckInState extends State<_CustomCheckIn> {
  String? _line;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final fm = ctl.fullMap;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EmptyHint(glyph: G.search, title: '未收录「${widget.number}」'),
          LineChipBar(
            padding: EdgeInsets.zero,
            items: [for (final l in fm.lines) LineChipItem(id: l.id, label: l.shortName, color: Color(l.colorArgb))],
            selected: {if (_line != null) fm.lineID(_line!)!},
            onTap: (id) => setState(() => _line = fm.line(id)!.name),
          ),
          const SizedBox(height: Gap.x3),
          MorphButton(
            label: '自定义打卡 ${widget.number}',
            glyph: G.plus,
            successLabel: '已打卡',
            onPressed: _line == null
                ? null
                : () {
                    ctl.checkInTrain(widget.number, '自定义', _line!);
                    return true;
                  },
          ),
          if (_line == null)
            Padding(
              padding: const EdgeInsets.only(top: Gap.x2),
              child: Text(
                '先选择线路',
                textAlign: TextAlign.center,
                style: AppText.footnote.copyWith(color: c.label3),
              ),
            ),
        ],
      ),
    );
  }
}

/// 列车档案抽屉：立绘、参数、备注、取消打卡。
Future<void> openTrainDetail(BuildContext context, String number) => openSheet<void>(context, (_) => _TrainDetail(number: number));

class _TrainDetail extends StatefulWidget {
  const _TrainDetail({required this.number});
  final String number;
  @override
  State<_TrainDetail> createState() => _TrainDetailState();
}

class _TrainDetailState extends State<_TrainDetail> {
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: ToolboxScope.read(context).trainCheckIn(widget.number)?.note ?? '');
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final rec = ctl.trainCheckIn(widget.number);
    final match = CityFleetDatabase.lookupAnyCity(widget.number);
    final s = match?.series;
    final first = rec == null ? null : DateTime.fromMillisecondsSinceEpoch(rec.firstRiddenAt);
    return SheetBody(
      title: '列车档案 · ${widget.number}',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: _Head(
                name:
                    match?.headAssetName ??
                    (rec == null ? null : MetroFleetDatabase.trainHeadAssetName(rec.modelCode, rec.modelCode, rec.trainNumber)),
                size: 160,
              ),
            ),
            const SizedBox(height: Gap.x4),
            Inset(
              child: Column(
                children: [
                  KeyValue('车型', s?.modelCode ?? rec?.modelCode ?? '—'),
                  KeyValue('所属线路', s?.lineName ?? rec?.lineName ?? '—'),
                  if (s != null) ...[
                    KeyValue('编组', s.formation),
                    KeyValue('投运年份', s.introYear),
                    KeyValue('最高速度', '${s.maxSpeedKmh} km/h'),
                    KeyValue('车号区间', s.rangeLabel),
                  ],
                  if (first != null)
                    KeyValue(
                      '首次打卡',
                      '${first.year}.${first.month.toString().padLeft(2, '0')}.${first.day.toString().padLeft(2, '0')}',
                    ),
                  if (rec != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '累计乘坐',
                              style: AppText.subhead.copyWith(color: c.label2, fontWeight: FontWeight.w400),
                            ),
                          ),
                          RollingNumber('${rec.rideCount}', style: AppText.num(17), color: c.label),
                          Text(' 次', style: AppText.footnote.copyWith(color: c.label2)),
                          const SizedBox(width: Gap.x2),
                          PillButton(
                            label: '+1 再遇',
                            onTap: () {
                              ctl.incrementTrainRideCount(widget.number);
                              context.toast('${widget.number} 乘坐次数 +1');
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (s != null) ...[
              const SizedBox(height: Gap.x3),
              Text('${s.manufacturer}。${s.features}', style: AppText.footnote.copyWith(color: c.label2)),
            ],
            if (rec != null) ...[
              const SizedBox(height: Gap.x4),
              Text('备注', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              InputBox(controller: _note, hint: '例如：首班车、特殊涂装、车厢号…', onChanged: (v) => ctl.updateTrainNote(widget.number, v)),
              const SizedBox(height: Gap.x4),
              MorphButton(
                label: '取消打卡',
                tone: ButtonTone.danger,
                onPressed: () async {
                  if (!await confirmRemoval(
                        context,
                        '清除 ${widget.number} 的打卡及备注',
                        message: '将移除该列车的累计乘坐记录与个人备注。',
                      ) ||
                      !context.mounted) {
                    return false;
                  }
                  ctl.removeTrainCheckIn(widget.number);
                  Navigator.of(context).pop();
                  context.toast('已取消 ${widget.number} 的打卡', kind: ToastKind.info);
                  return false;
                },
              ),
            ] else if (s != null) ...[
              const SizedBox(height: Gap.x4),
              MorphButton(
                label: '打卡这列车',
                glyph: G.check,
                successLabel: '打卡成功',
                onPressed: () {
                  ctl.checkInTrain(widget.number, s.modelCode, s.lineName);
                  return true;
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
