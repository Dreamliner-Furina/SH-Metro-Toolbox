// 24 线全路网 2D 拓扑点亮地图（高性能视口直绘引擎）：
// - 视口尺寸直接绘制 + ValueNotifier 相机驱动，拖动/缩放/惯性滑动全程零 setState 重建；
// - 预计算全部 530 段折线路径（含 3/4 号线共线错开）与 435 站 TextPainter 缓存，零帧内排版开销；
// - 屏幕空间恒定线宽与字号 + 四向贪心矩形碰撞剔除，任意缩放倍率下彻底杜绝文字重叠；
// - RawGestureDetector 独占手势，避免外层滚动页抢夺纵向拖拽；支持惯性滑动、双指缩放、双击放大与 +/- 单手缩放。

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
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
    this.height = 410,
    this.fullScreen = false,
  });

  final Set<String> checked;
  final void Function(int lineID, int stationID) onJumpToStation;
  final double? height;
  final bool fullScreen;

  @override
  State<MetroMapCanvas> createState() => _MetroMapCanvasState();
}

@immutable
class _MapCamera {
  const _MapCamera(this.offset, this.scale);
  final Offset offset;
  final double scale;
}

class _PreparedSegment {
  const _PreparedSegment({required this.key, required this.color, required this.points});
  final String key;
  final Color color;
  final List<Offset> points;
}

class _MapRenderCache {
  _MapRenderCache({
    required this.fm,
    required this.isDark,
    required this.labelColor,
    required this.label2Color,
    required this.accentText,
  }) {
    final pairGroups = <(int, int), List<MetroTrackSegment>>{};
    for (final seg in fm.allSegments) {
      final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
      pairGroups.putIfAbsent(pair, () => []).add(seg);
    }

    segments = <_PreparedSegment>[
      for (final seg in fm.allSegments)
        () {
          final a = fm.station(seg.fromID)!;
          final b = fm.station(seg.toID)!;
          final rawPts = <Offset>[
            Offset(a.x, a.y),
            for (final wp in seg.waypoints) Offset(wp.$1, wp.$2),
            Offset(b.x, b.y),
          ];
          final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
          final group = pairGroups[pair]!;
          List<Offset> pts = rawPts;
          if (group.length > 1) {
            final idx = group.indexOf(seg);
            final centered = idx - (group.length - 1) / 2.0;
            final sign = seg.fromID < seg.toID ? 1.0 : -1.0;
            final lateral = centered * 9.0 * sign;
            final dx = rawPts.last.dx - rawPts.first.dx;
            final dy = rawPts.last.dy - rawPts.first.dy;
            final len = math.sqrt(dx * dx + dy * dy);
            if (len > 0.001) {
              final nx = -dy / len * lateral;
              final ny = dx / len * lateral;
              pts = [for (final p in rawPts) Offset(p.dx + nx, p.dy + ny)];
            }
          }
          final line = fm.line(seg.lineID);
          return _PreparedSegment(
            key: seg.key,
            color: line == null ? label2Color : Color(line.colorArgb),
            points: pts,
          );
        }(),
    ];

    // 车站按重要度预排序（多线大枢纽优先占位，彻底防止普通站挤掉核心枢纽名）
    stationsByPriority = [...fm.stations]
      ..sort((a, b) {
        final lc = b.lineIDs.length.compareTo(a.lineIDs.length);
        return lc != 0 ? lc : a.id.compareTo(b.id);
      });

    // 预排版所有站名 TextPainter（仅构建一次，帧内零文本排版开销！）
    labelHub = <int, TextPainter>{};
    labelVisited = <int, TextPainter>{};
    labelMuted = <int, TextPainter>{};
    labelSelected = <int, TextPainter>{};

    TextPainter buildPainter(String name, double size, FontWeight weight, Color color) => TextPainter(
      text: TextSpan(
        text: name,
        style: TextStyle(
          fontFamily: AppFonts.fallback.first,
          fontFamilyFallback: AppFonts.fallback,
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.05,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    for (final st in fm.stations) {
      final fs = st.lineIDs.length >= 3 ? 12.0 : (st.isTransfer ? 11.2 : 10.5);
      labelHub[st.id] = buildPainter(st.name, fs, FontWeight.w700, labelColor);
      labelVisited[st.id] = buildPainter(st.name, fs, FontWeight.w600, labelColor);
      labelMuted[st.id] = buildPainter(st.name, fs, FontWeight.w500, label2Color);
      labelSelected[st.id] = buildPainter(st.name, 12.8, FontWeight.w700, accentText);
    }
  }

  final MetroFullMapNetwork fm;
  final bool isDark;
  final Color labelColor;
  final Color label2Color;
  final Color accentText;

  late final List<_PreparedSegment> segments;
  late final List<FullMapStation> stationsByPriority;
  late final Map<int, TextPainter> labelHub;
  late final Map<int, TextPainter> labelVisited;
  late final Map<int, TextPainter> labelMuted;
  late final Map<int, TextPainter> labelSelected;
}

class _MetroMapCanvasState extends State<MetroMapCanvas> with SingleTickerProviderStateMixin {
  final ValueNotifier<_MapCamera> _camera = ValueNotifier(const _MapCamera(Offset.zero, 0.2));
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));

  _MapRenderCache? _cache;
  bool _initialized = false;
  bool _litOnly = false;
  int? _selectedStationId;
  Size _viewport = Size.zero;
  double _fitScale = 0.2;

  // 手势状态
  double _gestureStartScale = 0.2;
  Offset _gestureStartOffset = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;
  Offset _lastFocal = Offset.zero;
  double _totalMove = 0;
  int _maxPointers = 0;
  DateTime _downAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;

  // 相机平滑动画插值状态
  _MapCamera _animFrom = const _MapCamera(Offset.zero, 0.2);
  _MapCamera _animTo = const _MapCamera(Offset.zero, 0.2);
  Curve _animCurve = Motion.standard;

  @override
  void initState() {
    super.initState();
    _anim.addListener(_onAnimTick);
  }

  @override
  void dispose() {
    _anim.removeListener(_onAnimTick);
    _anim.dispose();
    _camera.dispose();
    super.dispose();
  }

  void _onAnimTick() {
    final t = _animCurve.transform(_anim.value);
    final off = Offset.lerp(_animFrom.offset, _animTo.offset, t)!;
    final sc = lerp(_animFrom.scale, _animTo.scale, t);
    _camera.value = _MapCamera(off, sc);
  }

  void _animateCameraTo(_MapCamera target, {Duration duration = const Duration(milliseconds: 280), Curve curve = Motion.standard}) {
    final clamped = _clampCamera(target);
    if (context.reduceMotion) {
      _anim.stop();
      _camera.value = clamped;
      return;
    }
    _animFrom = _camera.value;
    _animTo = clamped;
    _animCurve = curve;
    _anim
      ..duration = duration
      ..forward(from: 0);
  }

  _MapCamera _fitCamera(Size viewport, MetroFullMapNetwork fm) {
    final fit = math.min(viewport.width / fm.canvasWidth, viewport.height / fm.canvasHeight) * 0.94;
    final tx = (viewport.width - fm.canvasWidth * fit) / 2;
    final ty = (viewport.height - fm.canvasHeight * fit) / 2;
    return _MapCamera(Offset(tx, ty), fit);
  }

  _MapCamera _clampCamera(_MapCamera cam) {
    final fm = _cache?.fm;
    if (fm == null || _viewport.isEmpty) return cam;
    final minScale = (_fitScale * 0.85).clamp(0.08, 1.0);
    final maxScale = math.max(2.6, _fitScale * 11.0);
    final sc = cam.scale.clamp(minScale, maxScale);
    final mapW = fm.canvasWidth * sc;
    final mapH = fm.canvasHeight * sc;
    final marginX = _viewport.width * 0.42;
    final marginY = _viewport.height * 0.42;
    final minX = _viewport.width - mapW - marginX;
    final maxX = marginX;
    final minY = _viewport.height - mapH - marginY;
    final maxY = marginY;
    final ox = minX <= maxX ? cam.offset.dx.clamp(minX, maxX) : (_viewport.width - mapW) / 2;
    final oy = minY <= maxY ? cam.offset.dy.clamp(minY, maxY) : (_viewport.height - mapH) / 2;
    return _MapCamera(Offset(ox, oy), sc);
  }

  void _zoomByFactor(double factor, [Offset? focal]) {
    if (_viewport.isEmpty) return;
    final cur = _camera.value;
    final f = focal ?? Offset(_viewport.width / 2, _viewport.height / 2);
    final minScale = (_fitScale * 0.85).clamp(0.08, 1.0);
    final maxScale = math.max(2.6, _fitScale * 11.0);
    final nextScale = (cur.scale * factor).clamp(minScale, maxScale);
    final world = (f - cur.offset) / cur.scale;
    final nextOffset = f - world * nextScale;
    _animateCameraTo(_MapCamera(nextOffset, nextScale), duration: const Duration(milliseconds: 240));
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

  void _onScaleStart(ScaleStartDetails d) {
    _anim.stop();
    _gestureStartScale = _camera.value.scale;
    _gestureStartOffset = _camera.value.offset;
    _gestureStartFocal = d.localFocalPoint;
    _lastFocal = d.localFocalPoint;
    _totalMove = 0;
    _maxPointers = d.pointerCount;
    _downAt = DateTime.now();
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    _maxPointers = math.max(_maxPointers, d.pointerCount);
    _totalMove += (d.localFocalPoint - _lastFocal).distance;
    _lastFocal = d.localFocalPoint;

    final minScale = (_fitScale * 0.85).clamp(0.08, 1.0);
    final maxScale = math.max(2.6, _fitScale * 11.0);
    final nextScale = (_gestureStartScale * d.scale).clamp(minScale, maxScale);
    final worldFocal = (_gestureStartFocal - _gestureStartOffset) / _gestureStartScale;
    final nextOffset = d.localFocalPoint - worldFocal * nextScale;
    _camera.value = _clampCamera(_MapCamera(nextOffset, nextScale));
  }

  void _onScaleEnd(ScaleEndDetails d, MetroFullMapNetwork fm) {
    // 只有当所有手指都抬起（pointerCount == 0）时才判定点击或惯性滑动，
    // 防止单指转双指捏合时误触发点击/双击放大。
    if (d.pointerCount > 0) return;

    final elapsedMs = DateTime.now().difference(_downAt).inMilliseconds;
    if (_maxPointers == 1 && _totalMove < 10 && elapsedMs < 320) {
      final now = DateTime.now();
      final isDoubleTap =
          now.difference(_lastTapAt).inMilliseconds < 280 && (_gestureStartFocal - _lastTapPos).distance < 32;
      _lastTapAt = now;
      _lastTapPos = _gestureStartFocal;
      if (isDoubleTap) {
        Haptic.tap();
        if (_camera.value.scale > _fitScale * 2.2) {
          _animateCameraTo(_fitCamera(_viewport, fm));
        } else {
          _zoomByFactor(2.3, _gestureStartFocal);
        }
        return;
      }
      _handleTapAt(_gestureStartFocal, fm);
      return;
    }

    // 单指松手惯性滑动（仅移动相机 notifier，零重建）
    final v = d.velocity.pixelsPerSecond;
    if (_maxPointers == 1 && v.distance > 110 && !context.reduceMotion) {
      final delta = Offset((v.dx * 0.22).clamp(-360.0, 360.0), (v.dy * 0.22).clamp(-360.0, 360.0));
      _animateCameraTo(
        _MapCamera(_camera.value.offset + delta, _camera.value.scale),
        duration: const Duration(milliseconds: 340),
        curve: Curves.decelerate,
      );
    }
  }

  void _handleTapAt(Offset localPos, MetroFullMapNetwork fm) {
    final cam = _camera.value;
    final worldPt = (localPos - cam.offset) / cam.scale;
    // 屏幕恒定 26dp 点击热区
    final hitRadiusWorld = (26.0 / cam.scale).clamp(18.0, 95.0);
    final visited = _litOnly ? _visitedStationIds(fm) : null;
    FullMapStation? best;
    var bestDist = hitRadiusWorld * hitRadiusWorld;
    for (final st in fm.stations) {
      if (visited != null && !visited.contains(st.id)) continue;
      final dx = st.x - worldPt.dx;
      final dy = st.y - worldPt.dy;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDist) {
        bestDist = d2;
        best = st;
      }
    }
    if (best != null) Haptic.tap();
    setState(() => _selectedStationId = best?.id);
  }

  _MapRenderCache _ensureCache(MetroFullMapNetwork fm, AppColors c) {
    final cur = _cache;
    if (cur != null &&
        identical(cur.fm, fm) &&
        cur.isDark == c.isDark &&
        cur.labelColor == c.label &&
        cur.label2Color == c.label2 &&
        cur.accentText == c.accentText) {
      return cur;
    }
    final next = _MapRenderCache(fm: fm, isDark: c.isDark, labelColor: c.label, label2Color: c.label2, accentText: c.accentText);
    _cache = next;
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final fm = ctl.fullMap;
    final c = context.c;
    final cache = _ensureCache(fm, c);
    final fp = ctl.footprintSummary();
    final visited = _visitedStationIds(fm);
    final selected = _selectedStationId == null ? null : fm.station(_selectedStationId!);

    final mapSurface = LayoutBuilder(
      builder: (context, box) {
        final viewport = Size(box.maxWidth, box.maxHeight);
        if (viewport != _viewport && !viewport.isEmpty) {
          final wasEmpty = !_initialized || _viewport.isEmpty;
          _viewport = viewport;
          final fit = _fitCamera(viewport, fm);
          _fitScale = fit.scale;
          if (wasEmpty) {
            _initialized = true;
            _camera.value = fit;
          } else {
            _camera.value = _clampCamera(_camera.value);
          }
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.isDark ? const Color(0xFF0E141D) : const Color(0xFFF6F8FB)),
            // 独占手势层：防止外层 CustomScrollView 抢走地图拖拽，保证 360° 丝滑平移与双指缩放
            RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                _EagerMapScaleRecognizer: GestureRecognizerFactoryWithHandlers<_EagerMapScaleRecognizer>(
                  () => _EagerMapScaleRecognizer(),
                  (instance) {
                    instance
                      ..onStart = _onScaleStart
                      ..onUpdate = _onScaleUpdate
                      ..onEnd = (d) => _onScaleEnd(d, fm);
                  },
                ),
              },
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _ViewportMetroPainter(
                    cache: cache,
                    camera: _camera,
                    checked: widget.checked,
                    visitedStations: visited,
                    colors: c,
                    litOnly: _litOnly,
                    selectedStationId: _selectedStationId,
                    fitScale: _fitScale,
                    topSafeInset: widget.fullScreen ? MediaQuery.paddingOf(context).top + 56 : 44,
                    bottomSafeInset: (widget.fullScreen ? MediaQuery.paddingOf(context).bottom : 0) + (selected != null ? 130 : 48),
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
                      if (_litOnly && _selectedStationId != null && !visited.contains(_selectedStationId)) {
                        _selectedStationId = null;
                      }
                    }),
                  ),
                  const SizedBox(width: 6),
                  _MapHudPill(
                    label: '重置',
                    onTap: () {
                      setState(() => _selectedStationId = null);
                      if (!_viewport.isEmpty) _animateCameraTo(_fitCamera(_viewport, fm));
                    },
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
            // 右侧单手 +/- 缩放按钮（地铁站立单手操作也能顺滑放大）
            Positioned(
              right: Gap.x2,
              bottom: (widget.fullScreen ? MediaQuery.paddingOf(context).bottom : 0) + (selected != null ? 136 : Gap.x3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapHudIcon(glyph: G.plus, label: '放大', onTap: () => _zoomByFactor(1.45)),
                  const SizedBox(height: 6),
                  _MapHudIcon(glyph: G.minus, label: '缩小', onTap: () => _zoomByFactor(1 / 1.45)),
                ],
              ),
            ),
            // 左上返回（全屏模式）与底部提示
            if (widget.fullScreen) ...[
              Positioned(
                top: MediaQuery.paddingOf(context).top + Gap.x2,
                left: Gap.x2,
                child: GlassIconButton(glyph: G.back, label: '返回', onTap: () => Navigator.of(context).maybePop()),
              ),
              if (selected == null)
                Positioned(
                  left: Gap.page,
                  right: 56,
                  bottom: MediaQuery.paddingOf(context).bottom + Gap.x3,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.centerLeft,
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
                        '拖动平移 · 双击/双指缩放',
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
                                  child: LineBadge(label: l.shortName, color: Color(l.colorArgb)),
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

/// 立即声明手势所有权，彻底阻止外层 CustomScrollView 抢走地图区域内的纵向拖拽。
class _EagerMapScaleRecognizer extends ScaleGestureRecognizer {
  _EagerMapScaleRecognizer();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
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

class _ViewportMetroPainter extends CustomPainter {
  _ViewportMetroPainter({
    required this.cache,
    required this.camera,
    required this.checked,
    required this.visitedStations,
    required this.colors,
    required this.litOnly,
    required this.selectedStationId,
    required this.fitScale,
    required this.topSafeInset,
    required this.bottomSafeInset,
  }) : super(repaint: camera);

  final _MapRenderCache cache;
  final ValueNotifier<_MapCamera> camera;
  final Set<String> checked;
  final Set<int> visitedStations;
  final AppColors colors;
  final bool litOnly;
  final int? selectedStationId;
  final double fitScale;
  final double topSafeInset;
  final double bottomSafeInset;

  @override
  void paint(Canvas canvas, Size size) {
    final cam = camera.value;
    final scale = cam.scale;
    final ox = cam.offset.dx;
    final oy = cam.offset.dy;
    final zoomRatio = fitScale > 0 ? scale / fitScale : 1.0;

    // 视口剔除边界（屏幕坐标外扩 48dp）
    final minX = -48.0;
    final maxX = size.width + 48.0;
    final minY = -48.0;
    final maxY = size.height + 48.0;

    // 屏幕恒定线宽（不随放大糊成粗柱、也不随缩小细到消失）
    final unlitW = (1.6 + zoomRatio * 0.45).clamp(1.6, 3.6);
    final litW = (2.6 + zoomRatio * 0.65).clamp(2.6, 5.2);
    final haloW = litW + 4.2;

    final unlitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = unlitW;

    final litHaloPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = haloW;

    final litPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = litW;

    bool segVisible(List<Offset> pts) {
      var loX = double.infinity, hiX = double.negativeInfinity;
      var loY = double.infinity, hiY = double.negativeInfinity;
      for (final p in pts) {
        final sx = p.dx * scale + ox;
        final sy = p.dy * scale + oy;
        if (sx < loX) loX = sx;
        if (sx > hiX) hiX = sx;
        if (sy < loY) loY = sy;
        if (sy > hiY) hiY = sy;
      }
      return hiX >= minX && loX <= maxX && hiY >= minY && loY <= maxY;
    }

    void drawPolyline(List<Offset> pts, Paint paint) {
      if (pts.length == 2) {
        canvas.drawLine(
          Offset(pts[0].dx * scale + ox, pts[0].dy * scale + oy),
          Offset(pts[1].dx * scale + ox, pts[1].dy * scale + oy),
          paint,
        );
        return;
      }
      final path = Path()..moveTo(pts.first.dx * scale + ox, pts.first.dy * scale + oy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx * scale + ox, pts[i].dy * scale + oy);
      }
      canvas.drawPath(path, paint);
    }

    // 1) 未点亮底网
    final unlitAlpha = litOnly ? (colors.isDark ? 0.08 : 0.06) : (colors.isDark ? 0.30 : 0.24);
    final litSegments = <_PreparedSegment>[];
    for (final seg in cache.segments) {
      if (!segVisible(seg.points)) continue;
      if (checked.contains(seg.key)) {
        litSegments.add(seg);
        continue;
      }
      unlitPaint.color = seg.color.withValues(alpha: unlitAlpha);
      drawPolyline(seg.points, unlitPaint);
    }

    // 2) 已点亮区间（轻量半透明光晕层 + 实线层，彻底告别昂贵的逐段 MaskFilter.blur）
    for (final seg in litSegments) {
      litHaloPaint.color = seg.color.withValues(alpha: colors.isDark ? 0.26 : 0.16);
      drawPolyline(seg.points, litHaloPaint);
      litPaint.color = seg.color;
      drawPolyline(seg.points, litPaint);
    }

    // 3) 车站节点（仅绘制视口内可见站点）
    final dotR = (2.1 + zoomRatio * 0.55).clamp(2.0, 4.4);
    final hubR = (3.3 + zoomRatio * 0.72).clamp(3.2, 6.2);
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()..style = PaintingStyle.stroke;
    final visibleStations = <(FullMapStation, Offset)>[];

    for (final st in cache.stationsByPriority) {
      final visited = visitedStations.contains(st.id);
      final isSel = st.id == selectedStationId;
      if (litOnly && !visited && !isSel) continue;

      final sx = st.x * scale + ox;
      final sy = st.y * scale + oy;
      if (sx < minX || sx > maxX || sy < minY || sy > maxY) continue;
      final pos = Offset(sx, sy);
      visibleStations.add((st, pos));

      final r = st.isTransfer ? hubR : dotR;
      if (isSel) {
        canvas.drawCircle(pos, r + 9, Paint()..color = colors.accent.withValues(alpha: 0.22));
        canvas.drawCircle(
          pos,
          r + 4.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = colors.accent,
        );
      }
      if (visited) {
        final col = st.lineIDs.isNotEmpty ? Color(cache.fm.line(st.lineIDs.first)!.colorArgb) : colors.accent;
        fillPaint.color = colors.elev1;
        strokePaint
          ..color = st.isTransfer ? colors.label : col
          ..strokeWidth = st.isTransfer ? 2.1 : 1.7;
        canvas.drawCircle(pos, r, fillPaint);
        canvas.drawCircle(pos, r, strokePaint);
      } else {
        fillPaint.color = colors.isDark ? const Color(0xFF1A2230) : const Color(0xFFFFFFFF);
        strokePaint
          ..color = colors.label3.withValues(alpha: 0.58)
          ..strokeWidth = 1.3;
        canvas.drawCircle(pos, r * 0.88, fillPaint);
        canvas.drawCircle(pos, r * 0.88, strokePaint);
      }
    }

    // 4) 屏幕空间四向贪心碰撞剔除标签引擎（零排版开销 + 数学保证 100% 永不重叠！）
    final placed = <Rect>[];
    final safeBounds = Rect.fromLTWH(
      8,
      topSafeInset,
      math.max(0, size.width - 54),
      math.max(0, size.height - topSafeInset - bottomSafeInset),
    );
    final pillPaint = Paint()..color = colors.isDark ? const Color(0xCC0E141D) : const Color(0xDEFFFFFF);

    // 选中站点优先占位
    if (selectedStationId != null) {
      final selIdx = visibleStations.indexWhere((e) => e.$1.id == selectedStationId);
      if (selIdx > 0) {
        final item = visibleStations.removeAt(selIdx);
        visibleStations.insert(0, item);
      }
    }

    for (final (st, pos) in visibleStations) {
      final isSel = st.id == selectedStationId;
      final visited = visitedStations.contains(st.id);

      // 按缩放倍率分层开放候选标签，保持画幅通透干净
      if (!isSel) {
        if (zoomRatio < 1.35 && st.lineIDs.length < 3) continue;
        if (zoomRatio < 2.0 && !st.isTransfer && !visited) continue;
        if (zoomRatio < 2.5 && !st.isTransfer) continue;
      }

      final tp = isSel
          ? cache.labelSelected[st.id]!
          : (st.lineIDs.length >= 3
              ? cache.labelHub[st.id]!
              : (visited ? cache.labelVisited[st.id]! : cache.labelMuted[st.id]!));

      final w = tp.width + 8;
      final h = tp.height + 4;
      final r = (st.isTransfer ? hubR : dotR) + 4.5;

      // 依次尝试右、左、下、上 4 个方位，选第一个完全不重叠的空位
      final candidates = <Rect>[
        Rect.fromLTWH(pos.dx + r, pos.dy - h / 2, w, h),
        Rect.fromLTWH(pos.dx - r - w, pos.dy - h / 2, w, h),
        Rect.fromLTWH(pos.dx - w / 2, pos.dy + r, w, h),
        Rect.fromLTWH(pos.dx - w / 2, pos.dy - r - h, w, h),
      ];

      Rect? chosen;
      for (final rect in candidates) {
        if (!isSel && (!safeBounds.contains(rect.topLeft) || !safeBounds.contains(rect.bottomRight))) continue;
        final padded = rect.inflate(4.5);
        var collides = false;
        for (final other in placed) {
          if (padded.overlaps(other)) {
            collides = true;
            break;
          }
        }
        if (!collides) {
          chosen = rect;
          break;
        }
      }

      if (chosen == null) continue;
      placed.add(chosen);

      canvas.drawRRect(RRect.fromRectAndRadius(chosen, const Radius.circular(5)), pillPaint);
      tp.paint(canvas, Offset(chosen.left + 4, chosen.top + 2));
    }
  }

  @override
  bool shouldRepaint(_ViewportMetroPainter old) =>
      !identical(old.cache, cache) ||
      old.checked != checked ||
      old.colors != colors ||
      old.litOnly != litOnly ||
      old.selectedStationId != selectedStationId ||
      old.fitScale != fitScale ||
      old.topSafeInset != topSafeInset ||
      old.bottomSafeInset != bottomSafeInset;
}
