// Offline schematic. Pre-layout glyphs once, then resolve label collisions
// in logical pixels at the actual camera scale.
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../data/engine/shanghai_station_semantics.dart';
import '../../data/network/metro_network.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

/// One instance per map tab. Search results may arrive while the sliver is offscreen.
class MetroMapMemory {
  int? focusStation;
  int? selected;
  _MapCamera? _camera;
  Size? size;
  bool litOnly = false;
  bool showBasemap = true;
}

class MetroMapCanvas extends StatefulWidget {
  const MetroMapCanvas({
    super.key,
    required this.checked,
    this.checkedStations = const {},
    required this.onJumpToStation,
    this.height = 420,
    this.fullScreen = false,
    this.memory,
    this.onOpenFare,
  });

  final Set<String> checked;
  final Set<String> checkedStations;
  final void Function(int lineID, int stationID) onJumpToStation;
  final double? height;
  final bool fullScreen;
  final MetroMapMemory? memory;
  final VoidCallback? onOpenFare;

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
  const _PreparedSegment({required this.key, required this.color, required this.unlitColor, required this.points});
  final String key;
  final Color color;
  final Color unlitColor;
  final List<Offset> points;
}

enum _LabelSide { right, left, bottom, top }

class _PreparedLabel {
  const _PreparedLabel({
    required this.stationId,
    required this.pos,
    required this.sides,
    required this.minScale,
    required this.fillPainter,
    required this.haloPainter,
  });

  final int stationId;
  final Offset pos;
  final List<_LabelSide> sides;
  final double minScale;
  final TextPainter fillPainter;
  final TextPainter haloPainter;
}

/// Schematic landmarks aligned with the station diagram, not GPS coordinates.
abstract final class _ShanghaiBasemap {
  static const mainland = <Offset>[
    Offset(-1800, -1800),
    Offset(1090, -1800),
    Offset(1420, -150),
    Offset(1500, 116),
    Offset(1570, 218),
    Offset(1620, 242),
    Offset(1710, 288),
    Offset(1870, 350),
    Offset(1970, 514),
    Offset(2130, 688),
    Offset(2170, 784),
    Offset(2248, 925),
    Offset(2280, 1080),
    Offset(2278, 1250),
    Offset(2310, 1420),
    Offset(2280, 1590),
    Offset(2260, 1740),
    Offset(2226, 1884),
    Offset(2120, 1912),
    Offset(1860, 1915),
    Offset(1420, 1930),
    Offset(1170, 1924),
    Offset(900, 1902),
    Offset(650, 1898),
    Offset(340, 1925),
    Offset(168, 2010),
    Offset(-1800, 2450),
  ];
  static const changxing = <Offset>[
    Offset(1780, 291),
    Offset(1880, 278),
    Offset(1960, 302),
    Offset(2110, 382),
    Offset(2150, 429),
    Offset(2054, 443),
    Offset(1930, 390),
    Offset(1820, 338),
  ];
  static const chongming = <Offset>[
    Offset(1590, 95),
    Offset(1750, 28),
    Offset(2020, 14),
    Offset(2186, 36),
    Offset(2398, 78),
    Offset(2490, 155),
    Offset(2340, 248),
    Offset(2180, 272),
    Offset(1960, 215),
    Offset(1775, 160),
  ];
  static const huangpu = <Offset>[
    Offset(-260, 1620),
    Offset(142, 1680),
    Offset(270, 1690),
    Offset(392, 1708),
    Offset(576, 1698),
    Offset(710, 1710),
    Offset(896, 1685),
    Offset(1036, 1614),
    Offset(1060, 1510),
    Offset(1040, 1415),
    Offset(1074, 1330),
    Offset(1060, 1265),
    Offset(1048, 1200),
    Offset(1130, 1168),
    Offset(1220, 1158),
    Offset(1310, 1120),
    Offset(1340, 1062),
    Offset(1320, 990),
    Offset(1304, 880),
    Offset(1318, 800),
    Offset(1400, 790),
    Offset(1500, 858),
    Offset(1615, 820),
    Offset(1670, 752),
    Offset(1668, 654),
    Offset(1630, 570),
    Offset(1600, 452),
    Offset(1626, 346),
    Offset(1588, 262),
    Offset(1594, 197),
  ];
  static const suzhou = <Offset>[
    Offset(-200, 768),
    Offset(312, 810),
    Offset(470, 782),
    Offset(556, 800),
    Offset(626, 750),
    Offset(756, 778),
    Offset(846, 714),
    Offset(960, 752),
    Offset(1050, 730),
    Offset(1120, 788),
    Offset(1196, 776),
    Offset(1316, 820),
  ];

  static const dianshan = <Offset>[
    Offset(28, 956),
    Offset(102, 974),
    Offset(110, 1076),
    Offset(88, 1148),
    Offset(20, 1126),
    Offset(4, 1030),
  ];

  static const dishuiCenter = Offset(2178, 1825);
  static const dishuiRadius = 29.0;

  static const areaLabels = <(String, Offset, bool)>[
    ('黄浦江', Offset(1430, 803), true),
    ('长江口', Offset(1740, 227), true),
    ('东海', Offset(2305, 920), true),
    ('淀山湖', Offset(58, 1052), true),
    ('浦东新区', Offset(1820, 1280), false),
    ('崇明岛', Offset(2010, 175), false),
    ('嘉定', Offset(390, 260), false),
    ('宝山', Offset(1020, 240), false),
    ('青浦', Offset(240, 1030), false),
    ('松江', Offset(290, 1460), false),
    ('闵行', Offset(740, 1520), false),
    ('奉贤', Offset(980, 1835), false),
    ('金山', Offset(470, 1845), false),
  ];
}

class _MapRenderCache {
  _MapRenderCache({required this.fm, required this.isDark, required this.labelColor, required this.label2Color, required this.accentText}) {
    final pairGroups = <(int, int), List<MetroTrackSegment>>{};
    for (final seg in fm.allSegments) {
      final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
      pairGroups.putIfAbsent(pair, () => []).add(seg);
    }

    Color readableUnlit(Color col) {
      // 浅色模式下黄色/浅卡其线路（如 3/14/15 号线）调低明度，防止在淡底图上发虚像断线
      if (!isDark) {
        final hsl = HSLColor.fromColor(col);
        if (hsl.lightness > 0.56) {
          return hsl.withLightness(0.44).toColor();
        }
      }
      if (isDark) {
        final hsl = HSLColor.fromColor(col);
        if (hsl.lightness < .60) return hsl.withLightness(.63).toColor();
      }
      return col;
    }

    segments = <_PreparedSegment>[
      for (final seg in fm.allSegments)
        () {
          final a = fm.station(seg.fromID)!;
          final b = fm.station(seg.toID)!;
          final rawPts = <Offset>[Offset(a.x, a.y), for (final wp in seg.waypoints) Offset(wp.$1, wp.$2), Offset(b.x, b.y)];
          final pair = seg.fromID < seg.toID ? (seg.fromID, seg.toID) : (seg.toID, seg.fromID);
          final group = pairGroups[pair]!;
          List<Offset> pts = rawPts;
          if (group.length > 1) {
            // 共线段采用两端严格锚定站心的斜切双轨，站点处 100% 连续不断线
            final idx = group.indexOf(seg);
            final centered = idx - (group.length - 1) / 2.0;
            final sign = seg.fromID < seg.toID ? 1.0 : -1.0;
            final lateral = centered * 7.2 * sign;
            final dx = rawPts.last.dx - rawPts.first.dx;
            final dy = rawPts.last.dy - rawPts.first.dy;
            final len = math.sqrt(dx * dx + dy * dy);
            if (len > 0.001) {
              final nx = -dy / len * lateral;
              final ny = dx / len * lateral;
              final pa = rawPts.first;
              final pb = rawPts.last;
              final shA = Offset(pa.dx + dx * 0.14 + nx, pa.dy + dy * 0.14 + ny);
              final shB = Offset(pb.dx - dx * 0.14 + nx, pb.dy - dy * 0.14 + ny);
              pts = <Offset>[pa, shA, for (var i = 1; i < rawPts.length - 1; i++) Offset(rawPts[i].dx + nx, rawPts[i].dy + ny), shB, pb];
            }
          }
          final line = fm.line(seg.lineID);
          final base = line == null ? label2Color : Color(line.colorArgb);
          return _PreparedSegment(key: seg.key, color: base, unlitColor: readableUnlit(base), points: pts);
        }(),
    ];

    // 预构建各站点相连线段方向，确定每站唯一稳定的首选标签方位（杜绝平移时左右乱跳）
    final incidentDirs = <int, List<Offset>>{};
    for (final seg in fm.allSegments) {
      final a = fm.station(seg.fromID)!;
      final b = fm.station(seg.toID)!;
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final l = math.sqrt(dx * dx + dy * dy);
      if (l > 0.001) {
        incidentDirs.putIfAbsent(seg.fromID, () => []).add(Offset(dx / l, dy / l));
        incidentDirs.putIfAbsent(seg.toID, () => []).add(Offset(-dx / l, -dy / l));
      }
    }

    stationsByPriority = [...fm.stations]
      ..sort((a, b) {
        final lc = b.lineIDs.length.compareTo(a.lineIDs.length);
        return lc != 0 ? lc : a.id.compareTo(b.id);
      });

    final haloColor = isDark ? const Color(0xF5161E28) : const Color(0xF7FAF9F6);

    TextPainter buildFill(String text, double size, FontWeight weight, Color color) => TextPainter(
      text: TextSpan(
        text: text,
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

    TextPainter buildHalo(String text, double size, FontWeight weight) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppFonts.fallback.first,
          fontFamilyFallback: AppFonts.fallback,
          fontSize: size,
          fontWeight: weight,
          height: 1.05,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeJoin = StrokeJoin.round
            ..color = haloColor,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    // 预排底图区域水印文字
    areaLabelPainters = <(TextPainter, Offset)>[
      for (final item in _ShanghaiBasemap.areaLabels)
        (
          buildFill(
            item.$1,
            item.$3 ? 11.5 : 13.0,
            item.$3 ? FontWeight.w500 : FontWeight.w600,
            item.$3
                ? (isDark ? const Color(0x667CA7D4) : const Color(0x994C7AA8))
                : (isDark ? const Color(0x3D9FB3C8) : const Color(0x5252657A)),
          ),
          item.$2,
        ),
    ];

    selectedFill = <int, TextPainter>{};
    selectedHalo = <int, TextPainter>{};

    final builtLabels = <_PreparedLabel>[];

    List<_LabelSide> preferredSides(int sid) {
      final dirs = incidentDirs[sid] ?? const [];
      var horiz = 0.0, vert = 0.0;
      for (final d in dirs) {
        horiz += d.dx.abs();
        vert += d.dy.abs();
      }
      // 水平走向的线优先把标签放在下方/上方；垂直走向优先放在右侧/左侧
      return horiz > vert * 1.15
          ? const [_LabelSide.bottom, _LabelSide.top, _LabelSide.right, _LabelSide.left]
          : const [_LabelSide.right, _LabelSide.left, _LabelSide.bottom, _LabelSide.top];
    }

    const anchors = {'人民广场', '上海火车站', '虹桥火车站', '世纪大道', '徐家汇', '滴水湖', '嘉定北', '花桥', '浦东1号2号航站楼', '莘庄', '金山卫', '奉贤新城', '裕安', '东方绿舟'};
    for (final st in stationsByPriority) {
      final major = anchors.contains(st.name) || st.lineIDs.length >= 3;
      final fs = major
          ? 12.0
          : st.isTransfer
          ? 12.0
          : 11.5;
      final fw = major ? FontWeight.w700 : FontWeight.w500;
      selectedFill[st.id] = buildFill(st.name, 14, FontWeight.w700, accentText);
      selectedHalo[st.id] = buildHalo(st.name, 14, FontWeight.w700);
      builtLabels.add(
        _PreparedLabel(
          stationId: st.id,
          pos: Offset(st.x, st.y),
          sides: preferredSides(st.id),
          minScale: anchors.contains(st.name)
              ? 0
              : major
              ? .23
              : st.isTransfer
              ? .34
              : .55,
          fillPainter: buildFill(st.name == '浦东1号2号航站楼' ? '浦东机场 T1/T2' : st.name, fs, fw, labelColor),
          haloPainter: buildHalo(st.name == '浦东1号2号航站楼' ? '浦东机场 T1/T2' : st.name, fs, fw),
        ),
      );
    }
    labels = builtLabels;
  }

  final MetroFullMapNetwork fm;
  final bool isDark;
  final Color labelColor;
  final Color label2Color;
  final Color accentText;

  late final List<_PreparedSegment> segments;
  late final List<FullMapStation> stationsByPriority;
  late final List<_PreparedLabel> labels;
  // Share the exact painted hit targets with the tap handler.
  final labelHits = <int, Rect>{};
  late final List<(TextPainter, Offset)> areaLabelPainters;
  late final Map<int, TextPainter> selectedFill;
  late final Map<int, TextPainter> selectedHalo;

  void dispose() {
    for (final lb in labels) {
      lb.fillPainter.dispose();
      lb.haloPainter.dispose();
    }
    for (final item in areaLabelPainters) {
      item.$1.dispose();
    }
    for (final tp in selectedFill.values) {
      tp.dispose();
    }
    for (final tp in selectedHalo.values) {
      tp.dispose();
    }
  }
}

class _MetroMapCanvasState extends State<MetroMapCanvas> with SingleTickerProviderStateMixin {
  final ValueNotifier<_MapCamera> _camera = ValueNotifier(const _MapCamera(Offset.zero, 0.2));
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));

  _MapRenderCache? _cache;
  bool _initialized = false;
  bool _litOnly = false;
  bool _showBasemap = true;
  int? _selectedStationId;
  Size _viewport = Size.zero;
  double _fitScale = 0.2;

  // 增量手势状态（增减手指自动重锚，数学保证零跳动）
  Offset _prevFocal = Offset.zero;
  double _prevScale = 1.0;
  int _prevPointerCount = 0;
  Offset _downFocal = Offset.zero;
  double _totalMove = 0;
  int _maxPointers = 0;
  DateTime _downAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;

  _MapCamera _animFrom = const _MapCamera(Offset.zero, 0.2);
  _MapCamera _animTo = const _MapCamera(Offset.zero, 0.2);
  Curve _animCurve = Motion.standard;

  @override
  void initState() {
    super.initState();
    _anim.addListener(_onAnimTick);
    _litOnly = widget.memory?.litOnly ?? false;
    _showBasemap = widget.memory?.showBasemap ?? true;
    _selectedStationId = widget.memory?.selected;
    _camera.addListener(_saveView);
    _focusSearch();
  }

  @override
  void didUpdateWidget(MetroMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _focusSearch();
  }

  void _focusSearch() {
    final id = widget.memory?.focusStation;
    if (id == null) return;
    widget.memory?.focusStation = null;
    _selectedStationId = id;
    _litOnly = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectedStationId != id || _viewport.isEmpty) return;
      final st = _cache?.fm.station(id);
      if (st == null) return;
      final zoom = math.max(_camera.value.scale, math.max(0.85, _fitScale * 3.4));
      final focus = Offset(_viewport.width * .47, _viewport.height * .36);
      _animateCameraTo(_MapCamera(focus - Offset(st.x, st.y) * zoom, zoom), duration: const Duration(milliseconds: 360));
    });
  }

  void _saveView() {
    final m = widget.memory;
    if (m == null || _viewport.isEmpty) return;
    m._camera = _camera.value;
    m.size = _viewport;
    m.selected = _selectedStationId;
    m.showBasemap = _showBasemap;
    m.litOnly = _litOnly;
  }

  @override
  void dispose() {
    _saveView();
    _anim.removeListener(_onAnimTick);
    _anim.dispose();
    _camera.dispose();
    _cache?.dispose();
    _cache = null;
    super.dispose();
  }

  void _onAnimTick() {
    final t = _animCurve.transform(_anim.value);
    _camera.value = _MapCamera(Offset.lerp(_animFrom.offset, _animTo.offset, t)!, lerp(_animFrom.scale, _animTo.scale, t));
  }

  void _animateCameraTo(_MapCamera target, {Duration duration = const Duration(milliseconds: 260), Curve curve = Motion.standard}) {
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
    final maxScale = math.max(2.4, _fitScale * 10.5);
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
    final maxScale = math.max(2.4, _fitScale * 10.5);
    final nextScale = (cur.scale * factor).clamp(minScale, maxScale);
    final world = (f - cur.offset) / cur.scale;
    _animateCameraTo(_MapCamera(f - world * nextScale, nextScale), duration: const Duration(milliseconds: 220));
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
    for (final name in widget.checkedStations) {
      final sid = fm.stationID(name);
      if (sid != null) ids.add(sid);
    }
    return ids;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _anim.stop();
    _prevFocal = d.localFocalPoint;
    _prevScale = 1.0;
    _prevPointerCount = d.pointerCount;
    _downFocal = d.localFocalPoint;
    _totalMove = 0;
    _maxPointers = d.pointerCount;
    _downAt = DateTime.now();
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    _maxPointers = math.max(_maxPointers, d.pointerCount);
    // 手指数量切换（如双指抬起一指）时立即平滑重锚，杜绝画面跳变
    if (d.pointerCount != _prevPointerCount) {
      _prevFocal = d.localFocalPoint;
      _prevScale = d.scale;
      _prevPointerCount = d.pointerCount;
      return;
    }

    final deltaFocal = d.localFocalPoint - _prevFocal;
    _totalMove += deltaFocal.distance;

    final cur = _camera.value;
    final ratio = _prevScale > 0.001 ? (d.scale / _prevScale).clamp(0.65, 1.55) : 1.0;
    final minScale = (_fitScale * 0.85).clamp(0.08, 1.0);
    final maxScale = math.max(2.4, _fitScale * 10.5);
    final nextScale = (cur.scale * ratio).clamp(minScale, maxScale);

    // 围绕当前焦点的增量缩放 + 增量平移
    final worldAtPrev = (_prevFocal - cur.offset) / cur.scale;
    final nextOffset = d.localFocalPoint - worldAtPrev * nextScale;

    _prevFocal = d.localFocalPoint;
    _prevScale = d.scale;
    _camera.value = _clampCamera(_MapCamera(nextOffset, nextScale));
  }

  void _onScaleEnd(ScaleEndDetails d, MetroFullMapNetwork fm) {
    if (d.pointerCount > 0) return;

    final elapsedMs = DateTime.now().difference(_downAt).inMilliseconds;
    if (_maxPointers == 1 && _totalMove < 10 && elapsedMs < 320) {
      final now = DateTime.now();
      final isDoubleTap = now.difference(_lastTapAt).inMilliseconds < 280 && (_downFocal - _lastTapPos).distance < 32;
      _lastTapAt = now;
      _lastTapPos = _downFocal;
      if (isDoubleTap) {
        Haptic.tap();
        if (_camera.value.scale > _fitScale * 2.2) {
          _animateCameraTo(_fitCamera(_viewport, fm));
        } else {
          _zoomByFactor(2.25, _downFocal);
        }
        return;
      }
      _handleTapAt(_downFocal, fm);
      return;
    }

    final v = d.velocity.pixelsPerSecond;
    if (_maxPointers == 1 && v.distance > 120 && !context.reduceMotion) {
      final delta = Offset((v.dx * 0.20).clamp(-340.0, 340.0), (v.dy * 0.20).clamp(-340.0, 340.0));
      _animateCameraTo(
        _MapCamera(_camera.value.offset + delta, _camera.value.scale),
        duration: const Duration(milliseconds: 320),
        curve: Curves.decelerate,
      );
    }
  }

  void _handleTapAt(Offset localPos, MetroFullMapNetwork fm) {
    final cam = _camera.value;
    for (final entry in _cache?.labelHits.entries ?? const <MapEntry<int, Rect>>[]) {
      if (entry.value.contains(localPos)) {
        Haptic.tap();
        setState(() => _selectedStationId = entry.key);
        return;
      }
    }
    final worldPt = (localPos - cam.offset) / cam.scale;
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
    cur?.dispose();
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
    final effectiveSelectedId = (_litOnly && _selectedStationId != null && !visited.contains(_selectedStationId))
        ? null
        : _selectedStationId;
    final selected = effectiveSelectedId == null ? null : fm.station(effectiveSelectedId);

    void useStation(String name, bool origin) {
      final d = ctl.state;
      if (name == (origin ? d.calcDestName : d.calcOriginName)) {
        ctl.swapCalcStations();
      } else if (origin) {
        ctl.setCalcOrigin(name);
      } else {
        ctl.setCalcDest(name);
      }
      widget.onOpenFare?.call();
    }

    if (widget.fullScreen) _saveView();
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
            final old = widget.memory?._camera;
            final oldSize = widget.memory?.size;
            _camera.value = old == null || oldSize == null
                ? fit
                : _clampCamera(_MapCamera(old.offset + viewport.center(Offset.zero) - oldSize.center(Offset.zero), old.scale));
          } else {
            _camera.value = _clampCamera(_camera.value);
          }
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: c.isDark ? const Color(0xFF102F46) : const Color(0xFFD0E7F1)),
            RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                _EagerMapScaleRecognizer: GestureRecognizerFactoryWithHandlers<_EagerMapScaleRecognizer>(() => _EagerMapScaleRecognizer(), (
                  instance,
                ) {
                  instance
                    ..onStart = _onScaleStart
                    ..onUpdate = _onScaleUpdate
                    ..onEnd = (d) => _onScaleEnd(d, fm);
                }),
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
                    showBasemap: _showBasemap,
                    selectedStationId: effectiveSelectedId,
                    fitScale: _fitScale,
                  ),
                ),
              ),
            ),
            // 右上控制浮层（轻量半透明实体表面，杜绝实时折射着色器导致的拖动闪烁与掉帧；16dp 同心圆角）
            Positioned(
              top: widget.fullScreen ? MediaQuery.paddingOf(context).top + Gap.x2 : Gap.x2,
              right: Gap.x2,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapHudPill(
                    label: _showBasemap ? '底图' : '纯网',
                    active: _showBasemap,
                    onTap: () => setState(() => _showBasemap = !_showBasemap),
                  ),
                  const SizedBox(width: 6),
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
                      onTap: () async {
                        _saveView();
                        final memory = widget.memory ?? MetroMapMemory();
                        await pushPage<void>(
                          context,
                          (_) => FullScreenMetroMapPage(
                            memory: memory,
                            onOpenFare: widget.onOpenFare == null
                                ? null
                                : () {
                                    Navigator.of(context).pop();
                                    widget.onOpenFare!();
                                  },
                            onJumpToStation: (lid, sid) {
                              Navigator.of(context).pop();
                              widget.onJumpToStation(lid, sid);
                            },
                          ),
                        );
                        if (!mounted || memory._camera == null || memory.size == null) return;
                        setState(() {
                          _litOnly = memory.litOnly;
                          _showBasemap = memory.showBasemap;
                          _selectedStationId = memory.selected;
                        });
                        _animateCameraTo(
                          _MapCamera(
                            memory._camera!.offset + _viewport.center(Offset.zero) - memory.size!.center(Offset.zero),
                            memory._camera!.scale,
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            // 右侧单手 +/- 缩放按钮
            Positioned(
              right: Gap.x2,
              bottom: (widget.fullScreen ? MediaQuery.paddingOf(context).bottom : 0) + (selected != null ? 178 : Gap.x2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapHudIcon(glyph: G.plus, label: '放大', onTap: () => _zoomByFactor(1.5)),
                  const SizedBox(height: 6),
                  _MapHudIcon(glyph: G.minus, label: '缩小', onTap: () => _zoomByFactor(1 / 1.5)),
                ],
              ),
            ),
            if (widget.fullScreen) ...[
              Positioned(
                top: MediaQuery.paddingOf(context).top + Gap.x2,
                left: Gap.x2,
                child: _MapHudIcon(glyph: G.back, label: '返回', size: 42, onTap: () => Navigator.of(context).maybePop()),
              ),
              if (selected == null)
                Positioned(
                  left: Gap.x3,
                  right: 56,
                  bottom: MediaQuery.paddingOf(context).bottom + Gap.x3,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _MapSurface(
                        radius: 16,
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
                child: Pressable(
                  semanticLabel: '放大市中心路网',
                  onTap: () {
                    final center = fm.stationID('人民广场');
                    final st = center == null ? null : fm.station(center);
                    if (st == null) return;
                    const zoom = .92;
                    _animateCameraTo(_MapCamera(_viewport.center(Offset.zero) - Offset(st.x, st.y) * zoom, zoom));
                  },
                  child: _MapSurface(
                    radius: 16,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GlyphIcon(G.search, size: 14, color: c.accentText),
                          const SizedBox(width: 6),
                          Text('市中心', style: AppText.footnote.copyWith(color: c.accentText)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            // 底部选中车站浮卡（平滑弹簧弹入）
            Positioned(
              left: Gap.x2,
              right: Gap.x2,
              bottom: (widget.fullScreen ? MediaQuery.paddingOf(context).bottom : 0) + Gap.x2,
              child: AnimatedSwitcher(
                duration: context.reduceMotion ? Duration.zero : Motion.base,
                switchInCurve: Motion.emphasized,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                child: selected == null
                    ? const SizedBox.shrink()
                    : _MapSurface(
                        key: ValueKey(selected.id),
                        radius: 16,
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
                                            widget.checkedStations.contains(selected.name)
                                                ? '已单站打卡'
                                                : (visited.contains(selected.id) ? '区段已达' : '未到达'),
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
                              if (ShanghaiStationSemantics.of(selected.name) case final sem?) ...[
                                const SizedBox(height: 3),
                                Text(
                                  sem.fullLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.copyWith(color: c.label2),
                                ),
                              ],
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
                                  () {
                                    final isManual = widget.checkedStations.contains(selected.name);
                                    return PillButton(
                                      label: isManual ? '已打卡本站' : '打卡本站',
                                      glyph: isManual ? G.check : G.plus,
                                      tone: isManual ? ButtonTone.secondary : ButtonTone.primary,
                                      onTap: () {
                                        final wasChecked = isManual;
                                        ctl.toggleStationCheckIn(selected.name);
                                        context.toast(
                                          wasChecked ? '已取消「${selected.name}」单站打卡' : '已单站打卡「${selected.name}」',
                                          kind: wasChecked ? ToastKind.info : ToastKind.success,
                                          action: ToastAction(
                                            label: '撤销',
                                            onTap: () => ctl.setStationCheckIns([selected.name], wasChecked),
                                          ),
                                        );
                                      },
                                    );
                                  }(),
                                  if (widget.onOpenFare != null && ctl.network.stationID(selected.name) != null) ...[
                                    PillButton(label: '从这出发', onTap: () => useStation(selected.name, true)),
                                    PillButton(label: '到这里', onTap: () => useStation(selected.name, false)),
                                  ],
                                  if (selected.lineIDs.isNotEmpty) ...[
                                    const SizedBox(width: 4),
                                    PillButton(label: '去线路 ›', onTap: () => widget.onJumpToStation(selected.lineIDs.first, selected.id)),
                                  ],
                                ],
                              ),
                            ],
                          ),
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

class _EagerMapScaleRecognizer extends ScaleGestureRecognizer {
  _EagerMapScaleRecognizer();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class FullScreenMetroMapPage extends StatelessWidget {
  const FullScreenMetroMapPage({super.key, required this.onJumpToStation, this.memory, this.onOpenFare});
  final MetroMapMemory? memory;
  final VoidCallback? onOpenFare;
  final void Function(int lineID, int stationID) onJumpToStation;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    return MetroMapCanvas(
      checked: ctl.state.checkedInSegments.toSet(),
      checkedStations: ctl.state.checkedInStations.toSet(),
      onJumpToStation: onJumpToStation,
      height: null,
      fullScreen: true,
      memory: memory,
      onOpenFare: onOpenFare,
    );
  }
}

/// 地图专用轻量浮层：零实时着色器采样，保证地图 120Hz 拖动丝滑无闪烁，与外框卡片形成 16dp 同心圆角。
class _MapSurface extends StatelessWidget {
  const _MapSurface({super.key, required this.child, this.radius = 16, this.tint});
  final Widget child;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tint ?? c.elev1.withValues(alpha: c.isDark ? 0.92 : 0.94),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: c.separator, width: 0.5),
        ),
        shadows: [
          BoxShadow(color: c.isDark ? const Color(0x44000000) : const Color(0x140E2238), blurRadius: 12, offset: const Offset(0, 3)),
        ],
      ),
      child: child,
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
      scale: 0.93,
      child: _MapSurface(
        radius: 16,
        tint: active ? Color.alphaBlend(c.accentSoft, c.elev1) : null,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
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
  const _MapHudIcon({required this.glyph, required this.label, required this.onTap, this.size = 34});
  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    scale: 0.9,
    semanticLabel: label,
    child: _MapSurface(
      radius: size / 2,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: GlyphIcon(glyph, size: size >= 40 ? 20 : 16, color: context.c.label),
        ),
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
    required this.showBasemap,
    required this.selectedStationId,
    required this.fitScale,
  }) : super(repaint: camera);

  final _MapRenderCache cache;
  final ValueNotifier<_MapCamera> camera;
  final Set<String> checked;
  final Set<int> visitedStations;
  final AppColors colors;
  final bool litOnly;
  final bool showBasemap;
  final int? selectedStationId;
  final double fitScale;

  Path _smoothPoly(List<Offset> pts, double scale, double ox, double oy, {bool close = false}) {
    final mapped = [for (final p in pts) Offset(p.dx * scale + ox, p.dy * scale + oy)];
    final path = Path();
    if (mapped.length < 3) {
      path.moveTo(mapped.first.dx, mapped.first.dy);
      for (var i = 1; i < mapped.length; i++) {
        path.lineTo(mapped[i].dx, mapped[i].dy);
      }
      if (close) path.close();
      return path;
    }
    if (close) {
      final firstMid = Offset((mapped.last.dx + mapped.first.dx) / 2, (mapped.last.dy + mapped.first.dy) / 2);
      path.moveTo(firstMid.dx, firstMid.dy);
      for (var i = 0; i < mapped.length; i++) {
        final cur = mapped[i];
        final next = mapped[(i + 1) % mapped.length];
        path.quadraticBezierTo(cur.dx, cur.dy, (cur.dx + next.dx) / 2, (cur.dy + next.dy) / 2);
      }
      path.close();
    } else {
      path.moveTo(mapped.first.dx, mapped.first.dy);
      for (var i = 1; i < mapped.length - 1; i++) {
        final cur = mapped[i];
        final next = mapped[i + 1];
        path.quadraticBezierTo(cur.dx, cur.dy, (cur.dx + next.dx) / 2, (cur.dy + next.dy) / 2);
      }
      path.lineTo(mapped.last.dx, mapped.last.dy);
    }
    return path;
  }

  void _paintBasemap(Canvas canvas, Size size, double scale, double ox, double oy) {
    final dark = colors.isDark;
    final landFill = Paint()..color = dark ? const Color(0xFF161E28) : const Color(0xFFFAF9F6);
    final coastStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = dark ? const Color(0xFF24384F) : const Color(0xFFC5D8EC);
    final waterFill = Paint()..color = dark ? const Color(0xFF102F46) : const Color(0xFFD0E7F1);

    // 陆地与长兴岛、崇明岛
    for (final poly in const [_ShanghaiBasemap.mainland, _ShanghaiBasemap.changxing, _ShanghaiBasemap.chongming]) {
      final p = _smoothPoly(poly, scale, ox, oy, close: true);
      canvas.drawPath(p, landFill);
      canvas.drawPath(p, coastStroke);
    }

    // 黄浦江与苏州河
    final huangpuPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (22.0 * scale).clamp(3.0, 35.0)
      ..color = dark ? const Color(0xFF102F46) : const Color(0xFFD0E7F1);
    canvas.drawPath(_smoothPoly(_ShanghaiBasemap.huangpu, scale, ox, oy), huangpuPaint);

    final suzhouPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (9.0 * scale).clamp(1.5, 16.0)
      ..color = dark ? const Color(0xFF102F46) : const Color(0xFFD0E7F1);
    canvas.drawPath(_smoothPoly(_ShanghaiBasemap.suzhou, scale, ox, oy), suzhouPaint);

    // 淀山湖 & 滴水湖
    final dianshanPath = _smoothPoly(_ShanghaiBasemap.dianshan, scale, ox, oy, close: true);
    canvas.drawPath(dianshanPath, waterFill);
    canvas.drawPath(dianshanPath, coastStroke);

    final dc = Offset(_ShanghaiBasemap.dishuiCenter.dx * scale + ox, _ShanghaiBasemap.dishuiCenter.dy * scale + oy);
    final dr = _ShanghaiBasemap.dishuiRadius * scale;
    canvas.drawCircle(dc, dr, waterFill);
    canvas.drawCircle(dc, dr, coastStroke);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cam = camera.value;
    final scale = cam.scale;
    final ox = cam.offset.dx;
    final oy = cam.offset.dy;
    final zoomRatio = fitScale > 0 ? scale / fitScale : 1.0;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // 1) 上海市矢量地理底图
    if (showBasemap) {
      _paintBasemap(canvas, size, scale, ox, oy);
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = colors.isDark ? const Color(0xFF0E141D) : const Color(0xFFF6F8FB));
    }

    final minX = -54.0, maxX = size.width + 54.0;
    final minY = -54.0, maxY = size.height + 54.0;

    // 屏幕空间清晰视觉层级：未点亮柔和清晰、已点亮白/深底描边 + 饱和高亮
    final unlitW = (1.05 + scale * 3.4).clamp(1.4, 3.8);
    final litW = (2.2 + scale * 5).clamp(2.8, 5.8);
    final casingW = litW + (scale < .3 ? 1.5 : 3.0);

    final unlitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = unlitW;

    final litCasingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = casingW
      ..color = colors.isDark ? const Color(0xFF0E141D) : const Color(0xFFFFFFFF);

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

    // 2) 未点亮底网
    final unlitAlpha = litOnly ? (colors.isDark ? 0.11 : 0.09) : (checked.isEmpty ? .94 : .72);
    final litSegments = <_PreparedSegment>[];
    // At overview zoom, prefer the side that covers the fewest tracks.
    final trackBoxes = <Rect>[];
    for (final seg in cache.segments) {
      if (!segVisible(seg.points)) continue;
      if (scale < .34) {
        for (var i = 1; i < seg.points.length; i++) {
          trackBoxes.add(Rect.fromPoints(seg.points[i - 1] * scale + cam.offset, seg.points[i] * scale + cam.offset).inflate(1));
        }
      }
      if (checked.contains(seg.key)) {
        litSegments.add(seg);
        continue;
      }
      unlitPaint.color = seg.unlitColor.withValues(alpha: unlitAlpha);
      drawPolyline(seg.points, unlitPaint);
    }

    // 3) 已点亮足迹（先描外框再绘核心色，强视觉层级立现）
    for (final seg in litSegments) {
      drawPolyline(seg.points, litCasingPaint);
    }
    for (final seg in litSegments) {
      litPaint.color = seg.color;
      drawPolyline(seg.points, litPaint);
    }

    // 4) 车站节点
    final dotR = (1.0 + scale * 4.0).clamp(1.5, 4.4);
    final hubR = (1.5 + scale * 6).clamp(2.2, 6.2);
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()..style = PaintingStyle.stroke;

    final nodes = <Rect>[];
    for (final st in cache.stationsByPriority.reversed) {
      final visited = visitedStations.contains(st.id);
      final isSel = st.id == selectedStationId;
      if (litOnly && !visited && !isSel) continue;

      final sx = st.x * scale + ox;
      final sy = st.y * scale + oy;
      if (sx < minX || sx > maxX || sy < minY || sy > maxY) continue;
      final pos = Offset(sx, sy);

      if (!visited && !isSel && scale < .31 && !st.isTransfer) continue;
      if (!visited && !isSel && scale < .19 && st.lineIDs.length < 3) continue;

      final r = st.isTransfer ? hubR : dotR;
      nodes.add(Rect.fromCircle(center: pos, radius: r + 1));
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
          ..strokeWidth = st.isTransfer ? 2.2 : 1.8;
        canvas.drawCircle(pos, r, fillPaint);
        canvas.drawCircle(pos, r, strokePaint);
      } else {
        fillPaint.color = colors.isDark ? const Color(0xFF1A2230) : const Color(0xFFFFFFFF);
        strokePaint
          ..color = st.isTransfer ? colors.label.withValues(alpha: .87) : colors.label2.withValues(alpha: .78)
          ..strokeWidth = st.isTransfer ? 1.6 : 1.1;
        canvas.drawCircle(pos, r * 0.88, fillPaint);
        canvas.drawCircle(pos, r * 0.88, strokePaint);
      }
    }

    // Use actual glyph bounds and screen pixels at every zoom. In particular,
    // the former zoom-ratio cutoff exposed *all* labels on narrow phones.
    final bounds = (Offset.zero & size).deflate(3);
    final hits = cache.labelHits..clear();
    final occupied = <Rect>[
      Rect.fromLTWH(size.width - 54, size.height - (selectedStationId == null ? 96 : 266), 54, 92),
      Rect.fromLTWH(size.width - 230, 0, 230, 46),
      if (selectedStationId == null) Rect.fromLTWH(0, size.height - 40, 176, 40),
    ];
    bool fits(Rect rect) => bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight) && !occupied.any(rect.inflate(3).overlaps);
    void drawLabel(_PreparedLabel lb) {
      final selected = lb.stationId == selectedStationId;
      final visited = visitedStations.contains(lb.stationId);
      if (!selected && (litOnly && !visited || scale < lb.minScale && !(visited && scale >= .22))) return;
      final pos = lb.pos * scale + cam.offset;
      if (!bounds.contains(pos)) return;
      final fill = selected ? cache.selectedFill[lb.stationId]! : lb.fillPainter;
      final halo = selected ? cache.selectedHalo[lb.stationId]! : lb.haloPainter;
      final gap = hubR + (selected ? 10 : 4);
      final w = fill.width, h = fill.height;
      Rect? chosen;
      var minCost = 100000;
      for (final side in lb.sides) {
        final offset = switch (side) {
          _LabelSide.right => Offset(gap, -h / 2),
          _LabelSide.left => Offset(-gap - w, -h / 2),
          _LabelSide.bottom => Offset(-w / 2, gap),
          _LabelSide.top => Offset(-w / 2, -gap - h),
        };
        final rect = (pos + offset) & fill.size;
        if (!fits(rect)) continue;
        final coversNode = nodes.any(rect.inflate(1).overlaps);
        if (coversNode && !selected && lb.minScale != 0 && !(visited && litOnly)) continue;
        var cost = coversNode ? 1000 : 0;
        for (final track in trackBoxes) {
          if (track.overlaps(rect)) cost++;
          if (cost >= minCost) break;
        }
        if (cost < minCost) {
          minCost = cost;
          chosen = rect;
        }
        if (cost == 0) break;
      }
      if (chosen == null || (!selected && minCost >= 1000 && !litOnly)) return;
      occupied.add(chosen);
      hits[lb.stationId] = chosen.inflate(1);
      if (selected) {
        canvas.drawRRect(RRect.fromRectAndRadius(chosen.inflate(4), const Radius.circular(7)), Paint()..color = colors.elev1);
      }
      halo.paint(canvas, chosen.topLeft);
      fill.paint(canvas, chosen.topLeft);
    }

    if (selectedStationId != null) {
      for (final lb in cache.labels) {
        if (lb.stationId == selectedStationId) drawLabel(lb);
      }
    }
    for (final lb in cache.labels) {
      if (lb.stationId != selectedStationId) drawLabel(lb);
    }
    if (showBasemap && !litOnly && zoomRatio >= 1.3 && scale < 1.2) {
      for (final (tp, worldPos) in cache.areaLabelPainters) {
        final rect = Rect.fromCenter(center: worldPos * scale + cam.offset, width: tp.width, height: tp.height);
        if (!fits(rect) || nodes.any(rect.inflate(4).overlaps)) continue;
        occupied.add(rect);
        tp.paint(canvas, rect.topLeft);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ViewportMetroPainter old) =>
      !identical(old.cache, cache) ||
      !setEquals(old.checked, checked) ||
      !setEquals(old.visitedStations, visitedStations) ||
      old.colors != colors ||
      old.litOnly != litOnly ||
      old.showBasemap != showBasemap ||
      old.selectedStationId != selectedStationId ||
      old.fitScale != fitScale;
}
