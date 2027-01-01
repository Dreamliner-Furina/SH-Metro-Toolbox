// 24 线全路网 2D 拓扑点亮地图：直接使用 shmetro_full_map.json 的 2400×1920 坐标与折点，
// 支持双指缩放平移、共线平行偏移（如 3/4 号线）、分级站名显示、点选车站跳转打卡及全屏浏览。

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../data/network/metro_network.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

class MetroMapCanvas extends StatefulWidget {
  const MetroMapCanvas({
    super.key,
    required this.checked,
    required this.onJumpToStation,
    this.height = 380,
    this.fullScreen = false,
  });

  final Set<String> checked;
  final void Function(int lineID, int stationID) onJumpToStation;
  final double? height;
  final bool fullScreen;

  @override
  State<MetroMapCanvas> createState() => _MetroMapCanvasState();
}

class _MetroMapCanvasState extends State<MetroMapCanvas> {
  final TransformationController _tx = TransformationController();
  bool _initialized = false;
  bool _litOnly = false;
  int? _selectedStationId;
  double _scale = 1.0;
  double _fitScale = 0.25;
  Size _lastViewport = Size.zero;
  TapDownDetails? _doubleTapDown;

  @override
  void initState() {
    super.initState();
    _tx.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _tx.removeListener(_onTransformChanged);
    _tx.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final next = _tx.value.getMaxScaleOnAxis();
    if ((next - _scale).abs() > 0.08 && mounted) {
      setState(() => _scale = next);
    }
  }

  void _fitToViewport(Size viewport, MetroFullMapNetwork fm, {bool focusCenter = false}) {
    if (viewport.isEmpty) return;
    final fitScale = math.min(viewport.width / fm.canvasWidth, viewport.height / fm.canvasHeight) * (focusCenter ? 1.55 : 0.94);
    final tx = (viewport.width - fm.canvasWidth * fitScale) / 2;
    final ty = (viewport.height - fm.canvasHeight * fitScale) / 2;
    _tx.value = Matrix4.diagonal3Values(fitScale, fitScale, 1.0)..setTranslationRaw(tx, ty, 0.0);
    _fitScale = fitScale;
    _scale = fitScale;
    _initialized = true;
  }

  void _handleDoubleTap(Size viewport, MetroFullMapNetwork fm) {
    final pos = _doubleTapDown?.localPosition ?? Offset(viewport.width / 2, viewport.height / 2);
    if (_scale > _fitScale * 1.45) {
      setState(() => _fitToViewport(viewport, fm));
      return;
    }
    final scenePt = _tx.toScene(pos);
    final nextScale = (_fitScale * 2.5).clamp(0.65, 1.8);
    final tx = viewport.width / 2 - scenePt.dx * nextScale;
    final ty = viewport.height / 2 - scenePt.dy * nextScale;
    Haptic.tap();
    setState(() {
      _tx.value = Matrix4.diagonal3Values(nextScale, nextScale, 1.0)..setTranslationRaw(tx, ty, 0.0);
      _scale = nextScale;
    });
  }

  Set<int> _visitedStationIds(MetroFullMapNetwork fm) {
    final ids = <int>{};
    for (final key in widget.checked) {
      final seg = fm.segmentByKey[key];
      if (seg == null) continue;
      ids
        ..add(seg.fromID)
        ..add(seg.toID);
    }
    return ids;
  }

  void _handleTap(TapUpDetails details, MetroFullMapNetwork fm) {
    final scenePt = _tx.toScene(details.localPosition);
    final hitRadius = (36.0 / _scale).clamp(24.0, 96.0);
    final visited = _litOnly ? _visitedStationIds(fm) : null;
    FullMapStation? best;
    var bestDist = hitRadius * hitRadius;
    for (final st in fm.stations) {
      if (visited != null && !visited.contains(st.id)) continue;
      final dx = st.x - scenePt.dx;
      final dy = st.y - scenePt.dy;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDist) {
        bestDist = d2;
        best = st;
      }
    }
    if (best != null) Haptic.tap();
    setState(() => _selectedStationId = best?.id);
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final fm = ctl.fullMap;
    final c = context.c;
    final fp = ctl.footprintSummary();
    final visited = _visitedStationIds(fm);
    final selected = _selectedStationId == null ? null : fm.station(_selectedStationId!);

    final mapSurface = LayoutBuilder(
      builder: (context, box) {
        final viewport = Size(box.maxWidth, box.maxHeight);
        if (!_initialized || (_lastViewport != viewport && _lastViewport.isEmpty)) {
          _lastViewport = viewport;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _fitToViewport(viewport, fm, focusCenter: false));
            }
          });
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.isDark ? const Color(0xFF0E141D) : const Color(0xFFF6F8FB)),
            GestureDetector(
              onTapUp: (d) => _handleTap(d, fm),
              onDoubleTapDown: (d) => _doubleTapDown = d,
              onDoubleTap: () => _handleDoubleTap(viewport, fm),
              child: InteractiveViewer(
                transformationController: _tx,
                constrained: false,
                boundaryMargin: const EdgeInsets.all(420),
                minScale: 0.14,
                maxScale: 2.2,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(fm.canvasWidth, fm.canvasHeight),
                    painter: _NetworkMapPainter(
                      fm: fm,
                      checked: widget.checked,
                      colors: c,
                      litOnly: _litOnly,
                      selectedStationId: _selectedStationId,
                      scale: _scale,
                    ),
                  ),
                ),
              ),
            ),
            // 右上控制胶囊
            Positioned(
              top: widget.fullScreen ? MediaQuery.paddingOf(context).top + Gap.x2 : Gap.x2,
              right: Gap.x2,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapHudPill(
                    label: _litOnly ? '显示全网' : '仅已点亮',
                    active: _litOnly,
                    onTap: () => setState(() {
                      _litOnly = !_litOnly;
                      if (_litOnly && _selectedStationId != null && !_visitedStationIds(fm).contains(_selectedStationId)) {
                        _selectedStationId = null;
                      }
                    }),
                  ),
                  const SizedBox(width: 6),
                  _MapHudPill(
                    label: '重置',
                    onTap: () => setState(() {
                      _selectedStationId = null;
                      _fitToViewport(viewport, fm);
                    }),
                  ),
                  if (!widget.fullScreen) ...[
                    const SizedBox(width: 6),
                    _MapHudIcon(
                      glyph: G.expand,
                      label: '全屏查看路网图',
                      onTap: () => pushPage(
                        context,
                        (_) => FullScreenMetroMapPage(
                          onJumpToStation: (lid, sid) {
                            Navigator.of(context).pop();
                            widget.onJumpToStation(lid, sid);
                          },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // 左上返回（全屏模式）或图例提示
            if (widget.fullScreen) ...[
              Positioned(
                top: MediaQuery.paddingOf(context).top + Gap.x2,
                left: Gap.x2,
                child: GlassIconButton(glyph: G.back, label: '返回', onTap: () => Navigator.of(context).maybePop()),
              ),
              Positioned(
                left: Gap.page,
                right: Gap.page,
                bottom: MediaQuery.paddingOf(context).bottom + (selected != null ? 132 : Gap.x3),
                child: IgnorePointer(
                  child: Center(
                    child: Glass(
                      radius: 18,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('上海轨交足迹 ', style: AppText.caption.copyWith(color: c.label2)),
                            Text('${(fp.segmentProgress * 100).toStringAsFixed(1)}%', style: AppText.num(14).copyWith(color: c.success)),
                            Text(
                              ' · ${fp.checkedSegmentCount}/${fp.totalSegmentCount} 段 · ${fp.checkedDistanceKm.toStringAsFixed(1)} km',
                              style: AppText.caption.copyWith(color: c.label2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ] else if (selected == null)
              Positioned(
                bottom: Gap.x2,
                left: Gap.x2,
                child: IgnorePointer(
                  child: Glass(
                    radius: 14,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text(
                        '双击/双指缩放 · 点选车站',
                        style: AppText.caption.copyWith(color: c.label2),
                      ),
                    ),
                  ),
                ),
              ),
            // 底部选中车站浮卡
            if (selected != null)
              Positioned(
                left: Gap.x3,
                right: Gap.x3,
                bottom: (widget.fullScreen ? MediaQuery.paddingOf(context).bottom : 0) + Gap.x3,
                child: Glass(
                  radius: 20,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x3, Gap.x3, Gap.x3),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      selected.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.station.copyWith(color: c.label),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: ShapeDecoration(
                                      color: (visited.contains(selected.id) ? c.success : c.label3).withValues(alpha: 0.14),
                                      shape: squircle(8) as OutlinedBorder,
                                    ),
                                    child: Text(
                                      visited.contains(selected.id) ? '已到达' : '未到达',
                                      style: AppText.caption.copyWith(color: visited.contains(selected.id) ? c.success : c.label2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Pressable(
                              onTap: () => setState(() => _selectedStationId = null),
                              semanticLabel: '关闭车站卡片',
                              child: SizedBox(
                                width: 32,
                                height: 32,
                                child: Center(child: GlyphIcon(G.close, size: 15, color: c.label2)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gap.x2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final lid in selected.lineIDs)
                              if (fm.line(lid) case final l?)
                                Pressable(
                                  onTap: () => widget.onJumpToStation(l.id, selected.id),
                                  scale: 0.94,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LineBadge(label: l.shortName, color: Color(l.colorArgb)),
                                    ],
                                  ),
                                ),
                            const SizedBox(width: 4),
                            PillButton(
                              label: '去打卡 ›',
                              onTap: () => widget.onJumpToStation(selected.lineIDs.first, selected.id),
                            ),
                          ],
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

    if (widget.fullScreen) return mapSurface;

    return AppCard(
      padding: EdgeInsets.zero,
      child: SizedBox(height: widget.height, child: mapSurface),
    );
  }
}

class FullScreenMetroMapPage extends StatelessWidget {
  const FullScreenMetroMapPage({super.key, required this.onJumpToStation});
  final void Function(int lineID, int stationID) onJumpToStation;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    return MetroMapCanvas(
      checked: ctl.state.checkedInSegments.toSet(),
      onJumpToStation: onJumpToStation,
      height: null,
      fullScreen: true,
    );
  }
}

class _MapHudPill extends StatelessWidget {
  const _MapHudPill({required this.label, required this.onTap, this.active = false});
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      scale: 0.94,
      child: Glass(
        radius: 16,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: active ? BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(16)) : null,
          child: Text(
            label,
            style: AppText.caption.copyWith(color: active ? c.accentText : c.label, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _MapHudIcon extends StatelessWidget {
  const _MapHudIcon({required this.glyph, required this.label, required this.onTap});
  final Glyph glyph;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    scale: 0.92,
    semanticLabel: label,
    child: Glass(
      radius: 17,
      child: SizedBox(
        width: 34,
        height: 34,
        child: Center(child: GlyphIcon(glyph, size: 16, color: context.c.label)),
      ),
    ),
  );
}

class _NetworkMapPainter extends CustomPainter {
  _NetworkMapPainter({
    required this.fm,
    required this.checked,
    required this.colors,
    required this.litOnly,
    required this.selectedStationId,
    required this.scale,
  });

  final MetroFullMapNetwork fm;
  final Set<String> checked;
  final AppColors colors;
  final bool litOnly;
  final int? selectedStationId;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    // 计算共线区间偏移（如 3/4 号线共线段平行错开）
    final pairGroups = <(int, int), List<MetroTrackSegment>>{};
    for (final seg in fm.allSegments) {
      final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
      pairGroups.putIfAbsent(pair, () => []).add(seg);
    }

    final unlitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 7.5;

    final litGlowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 17.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);

    final litPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 10.5;

    Path buildSegmentPath(MetroTrackSegment seg, double lateralOffset) {
      final a = fm.station(seg.fromID)!;
      final b = fm.station(seg.toID)!;
      final pts = <Offset>[
        Offset(a.x, a.y),
        for (final wp in seg.waypoints) Offset(wp.$1, wp.$2),
        Offset(b.x, b.y),
      ];
      if (lateralOffset.abs() < 0.01) {
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (var i = 1; i < pts.length; i++) {
          path.lineTo(pts[i].dx, pts[i].dy);
        }
        return path;
      }
      final dx = pts.last.dx - pts.first.dx;
      final dy = pts.last.dy - pts.first.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      final nx = len > 0.001 ? -dy / len * lateralOffset : 0.0;
      final ny = len > 0.001 ? dx / len * lateralOffset : 0.0;
      final path = Path()..moveTo(pts.first.dx + nx, pts.first.dy + ny);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx + nx, pts[i].dy + ny);
      }
      return path;
    }

    double offsetFor(MetroTrackSegment seg) {
      final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
      final group = pairGroups[pair]!;
      if (group.length <= 1) return 0;
      final idx = group.indexOf(seg);
      final centered = idx - (group.length - 1) / 2.0;
      final sign = seg.fromID < seg.toID ? 1.0 : -1.0;
      return centered * 9.5 * sign;
    }

    // 1) 先画未点亮底网
    final visitedStations = <int>{};
    for (final seg in fm.allSegments) {
      final lit = checked.contains(seg.key);
      if (lit) {
        visitedStations
          ..add(seg.fromID)
          ..add(seg.toID);
        continue;
      }
      final line = fm.line(seg.lineID);
      final baseColor = line == null ? colors.label3 : Color(line.colorArgb);
      final alpha = litOnly ? (colors.isDark ? 0.09 : 0.07) : (colors.isDark ? 0.28 : 0.24);
      unlitPaint.color = baseColor.withValues(alpha: alpha);
      canvas.drawPath(buildSegmentPath(seg, offsetFor(seg)), unlitPaint);
    }

    // 2) 再画已点亮区间（带微光）
    for (final seg in fm.allSegments) {
      if (!checked.contains(seg.key)) continue;
      final line = fm.line(seg.lineID);
      final col = line == null ? colors.accent : Color(line.colorArgb);
      final path = buildSegmentPath(seg, offsetFor(seg));
      litGlowPaint.color = col.withValues(alpha: colors.isDark ? 0.42 : 0.22);
      canvas.drawPath(path, litGlowPaint);
      litPaint.color = col;
      canvas.drawPath(path, litPaint);
    }

    // 3) 画车站节点
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    for (final st in fm.stations) {
      final pos = Offset(st.x, st.y);
      final visited = visitedStations.contains(st.id);
      final isSel = st.id == selectedStationId;
      final r = st.isTransfer ? 8.5 : 5.2;

      if (isSel) {
        canvas.drawCircle(pos, r + 15, Paint()..color = colors.accent.withValues(alpha: 0.22));
        canvas.drawCircle(
          pos,
          r + 8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = colors.accent,
        );
      }

      if (visited) {
        final col = st.lineIDs.isNotEmpty ? Color(fm.line(st.lineIDs.first)!.colorArgb) : colors.accent;
        fillPaint.color = colors.elev1;
        strokePaint.color = st.isTransfer ? colors.label : col;
        strokePaint.strokeWidth = st.isTransfer ? 3.8 : 3.2;
        canvas.drawCircle(pos, r, fillPaint);
        canvas.drawCircle(pos, r, strokePaint);
      } else {
        if (litOnly) continue;
        fillPaint.color = colors.isDark ? const Color(0xFF1A2230) : const Color(0xFFFFFFFF);
        strokePaint.color = colors.label3.withValues(alpha: 0.55);
        strokePaint.strokeWidth = 2.4;
        canvas.drawCircle(pos, r * 0.9, fillPaint);
        canvas.drawCircle(pos, r * 0.9, strokePaint);
      }
    }

    // 4) 按缩放层级绘制站名标签（避免缩小时密密麻麻糊成一团）
    final showMajorHubs = scale >= 0.42;
    final showAllTransfers = scale >= 0.72;
    final showAllStations = scale >= 1.15;
    if (showMajorHubs || selectedStationId != null) {
      for (final st in fm.stations) {
        final isSel = st.id == selectedStationId;
        final visited = visitedStations.contains(st.id);
        if (litOnly && !visited && !isSel) continue;
        final shouldDraw =
            isSel ||
            showAllStations ||
            (showAllTransfers && st.isTransfer) ||
            (showMajorHubs && st.lineIDs.length >= 3);
        if (!shouldDraw) continue;

        final fontSize = isSel ? 24.0 : (st.isTransfer ? 19.0 : 16.0);
        final tp = TextPainter(
          text: TextSpan(
            text: st.name,
            style: TextStyle(
              fontFamily: AppFonts.fallback.first,
              fontFamilyFallback: AppFonts.fallback,
              fontSize: fontSize,
              fontWeight: isSel || st.isTransfer ? FontWeight.w700 : FontWeight.w500,
              color: isSel ? colors.accentText : (visitedStations.contains(st.id) ? colors.label : colors.label2),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final offset = Offset(st.x + 12, st.y - tp.height / 2);
        final bgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(offset.dx - 5, offset.dy - 2, tp.width + 10, tp.height + 4),
          const Radius.circular(6),
        );
        canvas.drawRRect(
          bgRect,
          Paint()..color = (colors.isDark ? const Color(0xCC0E141D) : const Color(0xD9FFFFFF)),
        );
        tp.paint(canvas, offset);
      }
    }
  }

  @override
  bool shouldRepaint(_NetworkMapPainter old) =>
      old.checked != checked ||
      old.colors != colors ||
      old.litOnly != litOnly ||
      old.selectedStationId != selectedStationId ||
      (old.scale - scale).abs() > 0.08;
}
