// 出行智能观测台的视觉基座：浅 / 深两套独立的仪器色板、信号色、仪器面板外壳与图形原子。
//
// 设计取向：「精密仪器」而非「霓虹屏保」。
// · 浅色 = 实验室瓷白：冷调瓷面 + 墨色刻线，信号色压暗到 ≥4.5:1，光晕只做微弱衬托；
// · 深色 = 深空石墨：低饱和底 + 自发光信号，光晕用加色混合，像示波器荧光。
// 两套色板共享同一组语义（neural / bayes / explore / memory / alert），组件只认语义不认色值。

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';

import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';

// MARK: - 信号色

@immutable
class Signal {
  const Signal(this.line, this.glow);

  /// 描边、文字与数字：已按所在模式校正到 ≥4.5:1。
  final Color line;

  /// 光晕、填充、粒子：只用于装饰层。
  final Color glow;

  Color soft(NeuralPalette p, [double k = 1]) => glow.withValues(alpha: (p.isDark ? .16 : .11) * k);
}

// MARK: - 色板

@immutable
class NeuralPalette {
  const NeuralPalette._({
    required this.isDark,
    required this.stageTop,
    required this.stageBottom,
    required this.stageEdge,
    required this.sheen,
    required this.grid,
    required this.gridStrong,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.glass,
    required this.glassEdge,
    required this.well,
    required this.neural,
    required this.bayes,
    required this.explore,
    required this.memory,
    required this.alert,
    required this.neutral,
    required this.glowBlend,
    required this.glowGain,
    required this.shadow,
  });

  final bool isDark;
  final Color stageTop, stageBottom, stageEdge, sheen;
  final Color grid, gridStrong;
  final Color ink, ink2, ink3;
  final Color glass, glassEdge, well;
  final Signal neural, bayes, explore, memory, alert, neutral;
  final BlendMode glowBlend;
  final double glowGain;
  final List<BoxShadow> shadow;

  static const light = NeuralPalette._(
    isDark: false,
    stageTop: Color(0xFFFFFFFF),
    stageBottom: Color(0xFFF2F6FB),
    stageEdge: Color(0x170B2545),
    sheen: Color(0xFFFFFFFF),
    grid: Color(0x0B0B2545),
    gridStrong: Color(0x170B2545),
    ink: Color(0xFF0B1626),
    ink2: Color(0xFF475467),
    ink3: Color(0xFF6B7789),
    glass: Color(0xB3FFFFFF),
    glassEdge: Color(0x140B2545),
    well: Color(0xFFE9EEF5),
    neural: Signal(Color(0xFF0369A1), Color(0xFF0EA5E9)),
    bayes: Signal(Color(0xFF047857), Color(0xFF10B981)),
    explore: Signal(Color(0xFF5B45D6), Color(0xFF8B7CF6)),
    memory: Signal(Color(0xFFA34B06), Color(0xFFF59E0B)),
    alert: Signal(Color(0xFFBE123C), Color(0xFFF43F5E)),
    neutral: Signal(Color(0xFF475569), Color(0xFF94A3B8)),
    glowBlend: BlendMode.srcOver,
    glowGain: .5,
    shadow: [
      BoxShadow(color: Color(0x0F0B2545), blurRadius: 28, offset: Offset(0, 12)),
      BoxShadow(color: Color(0x0A0B2545), blurRadius: 3, offset: Offset(0, 1)),
    ],
  );

  static const dark = NeuralPalette._(
    isDark: true,
    stageTop: Color(0xFF111A28),
    stageBottom: Color(0xFF0A1019),
    stageEdge: Color(0x1CFFFFFF),
    sheen: Color(0x1FFFFFFF),
    grid: Color(0x09FFFFFF),
    gridStrong: Color(0x14FFFFFF),
    ink: Color(0xFFF0F5FC),
    ink2: Color(0xFFA3B0C2),
    ink3: Color(0xFF7A879A),
    glass: Color(0x0FFFFFFF),
    glassEdge: Color(0x17FFFFFF),
    well: Color(0xFF0D1520),
    neural: Signal(Color(0xFF67CFFF), Color(0xFF22C3EE)),
    bayes: Signal(Color(0xFF4ADE9B), Color(0xFF10B981)),
    explore: Signal(Color(0xFFB4B2FF), Color(0xFF8B7CF6)),
    memory: Signal(Color(0xFFFCC34D), Color(0xFFF59E0B)),
    alert: Signal(Color(0xFFFF8A9C), Color(0xFFF43F5E)),
    neutral: Signal(Color(0xFFA0AEC0), Color(0xFF64748B)),
    glowBlend: BlendMode.plus,
    glowGain: 1,
    shadow: [],
  );

  static NeuralPalette of(BuildContext context) => context.c.isDark ? dark : light;

  /// 光晕画笔：深色加色混合 + 模糊，浅色只留淡淡的色雾。
  Paint glowPaint(Color color, double sigma, [double alpha = 1]) => Paint()
    ..color = color.withValues(alpha: (alpha * glowGain).clamp(0.0, 1.0))
    ..blendMode = glowBlend
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
}

extension NeuralPaletteX on BuildContext {
  NeuralPalette get np => NeuralPalette.of(this);
}

// MARK: - 动效

abstract final class NMotion {
  /// 仪器指针的「先快后稳」：expo-out。
  static const settle = Cubic(0.16, 1, 0.3, 1);

  /// 形态切换：对称的丝滑。
  static const morph = Cubic(0.65, 0, 0.35, 1);

  static const reveal = Duration(milliseconds: 900);
  static const swap = Duration(milliseconds: 520);
  static const value = Duration(milliseconds: 760);
  static const stepHold = Duration(milliseconds: 2800);

  static Duration of(BuildContext context, Duration d) => context.reduceMotion ? Duration.zero : d;
}

// MARK: - 图标（与 prism 同一笔触：24 画板）

abstract final class NG {
  static const core = Glyph([
    GlyphPath('M12 3 L19.8 7.5 V16.5 L12 21 L4.2 16.5 V7.5 Z'),
    GlyphCircle(12, 12, 3, role: GlyphRole.detail),
  ]);
  static const embed = Glyph([
    GlyphCircle(6, 7, 2.2),
    GlyphCircle(18, 6, 2.2),
    GlyphCircle(12, 18, 2.2),
    GlyphPath('M8 7.7 L16 6.4 M7.2 9 L11 16 M17 8 L13 16', role: GlyphRole.detail),
  ]);
  static const memory = Glyph([
    GlyphPath('M4 8 L12 4 L20 8 L12 12 Z'),
    GlyphPath('M4 12 L12 16 L20 12 M4 16 L12 20 L20 16', role: GlyphRole.detail),
  ]);
  static const route = Glyph([
    GlyphPath('M4 12 H9 C12 12 12 6 16 6 H20 M9 12 C12 12 12 18 16 18 H20', role: GlyphRole.line),
    GlyphCircle(4, 12, 1.6, solid: true),
  ]);
  static const attention = Glyph([
    GlyphCircle(5, 12, 2),
    GlyphPath('M7 12 L19 5 M7 12 L19 12 M7 12 L19 19', role: GlyphRole.detail),
    GlyphCircle(19.5, 12, 1.2, solid: true),
  ]);
  static const gate = Glyph([
    GlyphPath('M12 4 V20 M6 20 H18', role: GlyphRole.line),
    GlyphPath('M4 9 L12 7 L20 9', role: GlyphRole.detail),
    GlyphPath('M2.5 13 L4 9 L5.5 13 Z M18.5 13 L20 9 L21.5 13 Z'),
  ]);
  static const verdict = Glyph([
    GlyphCircle(12, 12, 8),
    GlyphCircle(12, 12, 3.6, role: GlyphRole.detail),
    GlyphPath('M12 1.8 V5 M12 19 V22.2 M1.8 12 H5 M19 12 H22.2', role: GlyphRole.line),
  ]);
  static const bolt = Glyph([GlyphPath('M13.5 3 L5.5 13.5 H11.5 L10.5 21 L18.5 10.5 H12.5 Z')]);
  static const pulse = Glyph([GlyphPath('M3 12 H7 L9.5 6 L14 18 L16.5 12 H21', role: GlyphRole.line)]);
  static const latent = Glyph([
    GlyphPath('M12 3.5 L19.5 9 L16.8 19 H7.2 L4.5 9 Z', role: GlyphRole.detail),
    GlyphPath('M12 7.5 L16 10.2 L14.2 15.5 H9.5 L8.4 10.4 Z'),
  ]);
  static const play = Glyph([GlyphPath('M8 5.5 V18.5 L18.5 12 Z')]);
  static const pause = Glyph([GlyphPath('M8.5 5.5 V18.5 M15.5 5.5 V18.5', role: GlyphRole.line)]);
  static const lock = Glyph([
    GlyphBox(5, 10.5, 19, 20.5, 2.5),
    GlyphPath('M8 10.5 V8 a4 4 0 0 1 8 0 V10.5', role: GlyphRole.detail),
  ]);
  static const drift = Glyph([GlyphPath('M3 16 C7 16 8 8 12 8 S17 16 21 16', role: GlyphRole.line), GlyphPath('M17 5 L21 5 L21 9', role: GlyphRole.line)]);
  static const curve = Glyph([GlyphPath('M4 4 V20 H20', role: GlyphRole.line), GlyphPath('M7 16 C10 15 11 8 14 9 S17 7 19 6', role: GlyphRole.detail)]);
  static const network = Glyph([
    GlyphCircle(12, 12, 8.5, role: GlyphRole.detail),
    GlyphPath('M12 3.5 V20.5 M3.5 12 H20.5'),
    GlyphCircle(15.5, 8.5, 1.5, solid: true),
  ]);
  static const stream = Glyph([GlyphPath('M5 6 H19 M5 12 H15 M5 18 H11', role: GlyphRole.line)]);
  static const sliders = Glyph([
    GlyphPath('M5 4 V20 M12 4 V20 M19 4 V20', role: GlyphRole.detail),
    GlyphCircle(5, 14, 2.2, solid: true),
    GlyphCircle(12, 8, 2.2, solid: true),
    GlyphCircle(19, 16, 2.2, solid: true),
  ]);
  static const chip = Glyph([
    GlyphBox(6.5, 6.5, 17.5, 17.5, 2),
    GlyphPath('M9.5 3 V6.5 M14.5 3 V6.5 M9.5 17.5 V21 M14.5 17.5 V21 M3 9.5 H6.5 M3 14.5 H6.5 M17.5 9.5 H21 M17.5 14.5 H21', role: GlyphRole.line),
  ]);
  static const bypass = Glyph([GlyphPath('M4 17 H8 C11 17 11 7 14 7 H20 M17 4 L20 7 L17 10', role: GlyphRole.line)]);
}

// MARK: - 数字格式

String fmtInt(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String fmtPct(double v, [int digits = 0]) => '${(v * 100).toStringAsFixed(digits)}%';

String fmtMicros(int us) => us >= 10000 ? '${(us / 1000).toStringAsFixed(1)} ms' : '$us µs';

TextStyle din(double size, Color color, {FontWeight weight = FontWeight.w700, double ls = 0}) =>
    AppText.num(size, weight: weight).copyWith(color: color, letterSpacing: ls);

// MARK: - 仪器面板外壳

/// 瓷面 / 石墨面的仪器面板：连续曲率圆角、发丝描边、顶部受光、可选刻度网格。
class InstrumentPanel extends StatelessWidget {
  const InstrumentPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Gap.x4),
    this.grid = false,
    this.accent,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool grid;

  /// 面板的主信号：只在边缘留一缕极淡的色温，不做整片染色。
  final Signal? accent;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    const r = Radii.card;
    return PanelEntrance(child: DecoratedBox(
      decoration: ShapeDecoration(shape: squircle(r), shadows: p.shadow),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: squircle(r)),
        child: CustomPaint(
          painter: _PanelPainter(p, grid: grid, accent: accent),
          foregroundPainter: _PanelEdgePainter(p, accent),
          child: Padding(padding: padding, child: child),
        ),
      ),
    ));
  }
}

class _PanelPainter extends CustomPainter {
  _PanelPainter(this.p, {required this.grid, this.accent});
  final NeuralPalette p;
  final bool grid;
  final Signal? accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [p.stageTop, p.stageBottom]),
    );
    if (accent != null) {
      // 右上角一缕色温，像仪器指示灯照在面板上。
      canvas.drawCircle(
        Offset(size.width * .92, -size.height * .05),
        size.width * .62,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width * .92, -size.height * .05),
            size.width * .62,
            [accent!.glow.withValues(alpha: p.isDark ? .10 : .06), accent!.glow.withValues(alpha: 0)],
          ),
      );
    }
    if (grid) paintFadedGrid(canvas, size, p, step: 16);
  }

  @override
  bool shouldRepaint(_PanelPainter o) => o.p != p || o.grid != grid || o.accent != accent;
}

class _PanelEdgePainter extends CustomPainter {
  _PanelEdgePainter(this.p, this.accent);
  final NeuralPalette p;
  final Signal? accent;

  @override
  void paint(Canvas canvas, Size size) {
    final path = squircle(Radii.card).getOuterPath(Offset.zero & size);
    // 发丝描边：上缘更亮，模拟顶部受光的倒角。
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          [Color.alphaBlend(p.sheen.withValues(alpha: p.isDark ? .22 : 1), p.stageEdge), p.stageEdge, p.stageEdge],
          const [0, .18, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_PanelEdgePainter o) => o.p != p || o.accent != accent;
}

/// 中心清晰、向四周淡出的刻度网格（径向遮罩），避免「方格纸」的廉价感。
void paintFadedGrid(Canvas canvas, Size size, NeuralPalette p, {double step = 16, Offset? focus}) {
  final rect = Offset.zero & size;
  canvas.saveLayer(rect, Paint());
  final minor = Paint()
    ..color = p.grid
    ..strokeWidth = .5;
  for (var x = step; x < size.width; x += step) {
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), minor);
  }
  for (var y = step; y < size.height; y += step) {
    canvas.drawLine(Offset(0, y), Offset(size.width, y), minor);
  }
  // 主刻度：十字准星点阵
  final major = Paint()
    ..color = p.gridStrong
    ..strokeWidth = .8;
  for (var x = step * 4; x < size.width; x += step * 4) {
    for (var y = step * 4; y < size.height; y += step * 4) {
      canvas.drawLine(Offset(x - 2.5, y), Offset(x + 2.5, y), major);
      canvas.drawLine(Offset(x, y - 2.5), Offset(x, y + 2.5), major);
    }
  }
  final c = focus ?? rect.center;
  canvas.drawRect(
    rect,
    Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = ui.Gradient.radial(
        c,
        size.longestSide * .62,
        const [Color(0xFF000000), Color(0x55000000), Color(0x00000000)],
        const [0, .55, 1],
      ),
  );
  canvas.restore();
}

// MARK: - 标题行

/// 面板标题：图标方块 + 短标题 + 右侧读数。全页只用这一种标题，建立稳定的视觉节奏。
class PanelHeading extends StatelessWidget {
  const PanelHeading({super.key, required this.glyph, required this.title, required this.signal, this.trailing});

  final Glyph glyph;
  final String title;
  final Signal signal;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: squircle(9),
            color: signal.soft(p, 1.1),
          ),
          child: GlyphIcon(glyph, size: 16, color: signal.line),
        ),
        const SizedBox(width: Gap.x2 + 2),
        Expanded(
          child: Text(
            title,
            style: AppText.headline.copyWith(color: p.ink, fontSize: 16, letterSpacing: -.1),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 玻璃胶囊读数：图标 + DIN 数字。
class ReadoutChip extends StatelessWidget {
  const ReadoutChip({super.key, this.glyph, required this.text, required this.signal, this.dense = false});

  final Glyph? glyph;
  final String text;
  final Signal signal;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 3 : 4.5),
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: signal.glow.withValues(alpha: p.isDark ? .30 : .26), width: .6)),
        color: signal.soft(p, .8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (glyph != null) ...[
            GlyphIcon(glyph!, size: dense ? 11 : 12.5, color: signal.line),
            SizedBox(width: dense ? 3 : 4),
          ],
          Text(text, style: din(dense ? 10.5 : 11.5, signal.line, ls: .3)),
        ],
      ),
    );
  }
}

// MARK: - 呼吸指示灯

class SignalLamp extends StatefulWidget {
  const SignalLamp({super.key, required this.signal, this.size = 7, this.live = true});
  final Signal signal;
  final double size;
  final bool live;
  @override
  State<SignalLamp> createState() => _SignalLampState();
}

class _SignalLampState extends State<SignalLamp> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SignalLamp oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.live && !context.reduceMotion && TickerMode.valuesOf(context).enabled;
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox.square(
      dimension: widget.size * 3,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _LampPainter(p, widget.signal, widget.size, _c.isAnimating ? _c.value : .3)),
        ),
      ),
    );
  }
}

class _LampPainter extends CustomPainter {
  _LampPainter(this.p, this.s, this.d, this.t);
  final NeuralPalette p;
  final Signal s;
  final double d, t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // 扩散环：一次心跳一圈，透明度随半径衰减。
    final ring = Curves.easeOutCubic.transform(t);
    canvas.drawCircle(
      c,
      d / 2 + ring * d,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = s.glow.withValues(alpha: (1 - ring) * (p.isDark ? .55 : .45)),
    );
    canvas.drawCircle(c, d * .9, p.glowPaint(s.glow, d * .6, .55));
    canvas.drawCircle(c, d / 2, Paint()..color = p.isDark ? s.glow : s.line);
  }

  @override
  bool shouldRepaint(_LampPainter o) => o.t != t || o.s != s || o.p != p;
}

// MARK: - 数值过渡

/// 数字由弹簧驱动：新值到来时带着当前速度改道，过冲后回稳，像机械计数器被拨动。
class TweenNumber extends StatelessWidget {
  const TweenNumber({super.key, required this.value, required this.format, required this.style, this.textAlign, this.spring});
  final double value;
  final String Function(double) format;
  final TextStyle style;
  final TextAlign? textAlign;
  final SpringDescription? spring;

  @override
  Widget build(BuildContext context) => SpringValue(
        value: value,
        from: 0,
        spring: spring ?? NSpring.gauge,
        builder: (_, v, _) => Text(format(v), style: style, textAlign: textAlign, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
      );
}

// MARK: - 环形量规

class RingGauge extends StatelessWidget {
  const RingGauge({
    super.key,
    required this.value,
    required this.signal,
    this.size = 64,
    this.stroke = 5,
    this.marker,
    this.child,
  });

  final double value; // 0..1
  final Signal signal;
  final double size, stroke;

  /// 阈值刻度（0..1），如弃权阈值。
  final double? marker;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox.square(
      dimension: size,
      child: SpringValue(
        value: value.clamp(0.0, 1.0),
        from: 0,
        spring: NSpring.gauge,
        visibilityGated: true,
        builder: (_, v, child) => CustomPaint(painter: _RingPainter(p, signal, v.clamp(0.0, 1.06), stroke, marker), child: child),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.p, this.s, this.v, this.stroke, this.marker);
  final NeuralPalette p;
  final Signal s;
  final double v, stroke;
  final double? marker;

  static const _start = math.pi * .75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - stroke / 2 - 1;
    final rect = Rect.fromCircle(center: c, radius: r);
    // 刻度齿：24 格，像机械表盘。
    final tick = Paint()
      ..color = p.gridStrong
      ..strokeWidth = .8;
    for (var i = 0; i <= 24; i++) {
      final a = _start + _sweep * i / 24;
      final o = c + Offset(math.cos(a), math.sin(a)) * (r + stroke / 2 + 1.5);
      final inner = c + Offset(math.cos(a), math.sin(a)) * (r + stroke / 2 + (i % 6 == 0 ? -1.0 : .5));
      canvas.drawLine(inner, o, tick);
    }
    canvas.drawArc(
      rect,
      _start,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = p.isDark ? const Color(0x14FFFFFF) : const Color(0x0F0B2545),
    );
    if (v > 0.001) {
      final sweep = math.min(_sweep * v, math.pi * 1.98);
      canvas.drawArc(rect, _start, sweep, false, p.glowPaint(s.glow, stroke * .9, .5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke);
      canvas.drawArc(
        rect,
        _start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.sweep(
            c,
            [s.glow.withValues(alpha: .35), p.isDark ? s.glow : s.line],
            const [0, 1],
            TileMode.clamp,
            _start,
            _start + math.max(sweep, .01),
          ),
      );
      final a = _start + sweep;
      final tip = c + Offset(math.cos(a), math.sin(a)) * r;
      canvas.drawCircle(tip, stroke * .42, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : p.stageTop);
    }
    if (marker != null) {
      final a = _start + _sweep * marker!.clamp(0.0, 1.0);
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        c + d * (r - stroke * .9),
        c + d * (r + stroke * .9),
        Paint()
          ..color = p.memory.line
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.s != s || o.p != p || o.marker != marker;
}

// MARK: - 迷你折线

class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, required this.signal, this.height = 30});
  final List<double> values;
  final Signal signal;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: height,
      child: RevealBuilder(
        key: ValueKey(values.length),
        builder: (_, t) => CustomPaint(painter: _SparkPainter(p, signal, values, t.clamp(0.0, 1.0)), size: Size.infinite),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.p, this.s, this.values, this.t);
  final NeuralPalette p;
  final Signal s;
  final List<double> values;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) {
      canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), Paint()
        ..color = p.gridStrong
        ..strokeWidth = 1);
      return;
    }
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = math.max(1e-9, hi - lo);
    Offset at(int i) => Offset(
          size.width * i / (values.length - 1),
          size.height - 3 - (size.height - 6) * ((values[i] - lo) / span),
        );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = at(i - 1), b = at(i);
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, -4, size.width * t, size.height + 8));
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [s.glow.withValues(alpha: p.isDark ? .28 : .16), s.glow.withValues(alpha: 0)]),
    );
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round
      ..color = p.isDark ? s.glow : s.line);
    canvas.restore();
    final end = at(((values.length - 1) * t).round());
    canvas.drawCircle(end, 4.5, p.glowPaint(s.glow, 4, .7));
    canvas.drawCircle(end, 2.2, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : s.line);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => o.t != t || o.values != values || o.p != p;
}

// MARK: - 揭示动画

/// 进入视口后，由弹簧从 0 推到 1（带一点点过冲）的一次性进度，供绘制逐步显影。
/// 首屏以下的面板不会在看不见的时候把动画播完：滚动到视口 88% 以内才开始。
class RevealBuilder extends StatefulWidget {
  const RevealBuilder({super.key, required this.builder, this.spring, this.duration, this.curve});
  final Widget Function(BuildContext, double) builder;
  final SpringDescription? spring;

  /// 兼容旧调用：给出时长则按时长缩放弹簧刚度（越长越柔）。
  final Duration? duration;
  final Curve? curve;

  @override
  State<RevealBuilder> createState() => _RevealBuilderState();
}

class _RevealBuilderState extends State<RevealBuilder> with SingleTickerProviderStateMixin, _ViewportWatch {
  late final AnimationController _c = AnimationController.unbounded(vsync: this);

  SpringDescription get _spring {
    if (widget.spring != null) return widget.spring!;
    final ms = widget.duration?.inMilliseconds ?? 900;
    return NSpring.make(120 * math.pow(900 / ms, 2).toDouble(), .84);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.value = 1;
      return;
    }
    watchViewport();
  }

  @override
  void onVisible() => _c.animateWith(SpringSimulation(_spring, _c.value, 1, 0));

  @override
  bool get pending => _c.value == 0 && !_c.isAnimating;

  @override
  void dispose() {
    stopWatching();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (context, _) => widget.builder(context, _c.value));
}

/// 可见性监听：挂在最近的 Scrollable 上，进入视口 88% 以内时回调一次。
mixin _ViewportWatch<T extends StatefulWidget> on State<T> {
  ScrollPosition? _pos;
  bool get pending;
  void onVisible();

  void watchViewport() {
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != _pos) {
      _pos?.removeListener(_check);
      _pos = pos?..addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void stopWatching() => _pos?.removeListener(_check);

  void _check() {
    if (!mounted || !pending) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    if (top < MediaQuery.sizeOf(context).height * .88) {
      stopWatching();
      _pos = null;
      onVisible();
    }
  }
}

// MARK: - 弹簧

abstract final class NSpring {
  static SpringDescription make(double stiffness, double zeta) =>
      SpringDescription(mass: 1, stiffness: stiffness, damping: 2 * zeta * math.sqrt(stiffness));

  /// 仪表指针：一次轻过冲（≈6%）后回稳。
  static final gauge = make(150, .66);

  /// 交互反馈：干脆利落。
  static final snap = make(420, .82);

  /// 面板入场：柔和上浮。
  static final float = make(170, .78);

  /// 节点 / 徽章：明显的回弹。
  static final wobble = make(300, .48);

  /// 轨道位移：稳而快。
  static final glide = make(240, .9);
}

/// 可改道的弹簧值：目标变化时以当前位置与速度为初值重新求解，永远不会「跳帧重来」。
class SpringValue extends StatefulWidget {
  const SpringValue({
    super.key,
    required this.value,
    required this.builder,
    this.from,
    this.spring,
    this.visibilityGated = false,
    this.child,
  });

  final double value;

  /// 首次出现时从哪里弹入；为空则直接落在 value。
  final double? from;
  final SpringDescription? spring;

  /// 为 true 时，首次弹入要等进入视口。
  final bool visibilityGated;
  final Widget Function(BuildContext, double, Widget?) builder;
  final Widget? child;

  @override
  State<SpringValue> createState() => _SpringValueState();
}

class _SpringValueState extends State<SpringValue> with SingleTickerProviderStateMixin, _ViewportWatch {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.from ?? widget.value);
  bool _started = false;

  SpringDescription get _spring => widget.spring ?? NSpring.gauge;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.value = widget.value;
      _started = true;
      return;
    }
    if (!_started) {
      if (widget.visibilityGated) {
        watchViewport();
      } else {
        onVisible();
      }
    }
  }

  @override
  bool get pending => !_started;

  @override
  void onVisible() {
    _started = true;
    if (_c.value != widget.value) _c.animateWith(SpringSimulation(_spring, _c.value, widget.value, 0));
  }

  @override
  void didUpdateWidget(covariant SpringValue old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value || !_started) return;
    if (context.reduceMotion) {
      _c.value = widget.value;
      return;
    }
    _c.animateWith(SpringSimulation(_spring, _c.value, widget.value, _c.velocity));
  }

  @override
  void dispose() {
    stopWatching();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) => widget.builder(context, _c.value, child),
        child: widget.child,
      );
}

// MARK: - 面板入场

/// 面板进入视口时由弹簧上浮：位移 28 → 0、缩放 0.96 → 1、透明度随前 60% 行程淡入。
class PanelEntrance extends StatefulWidget {
  const PanelEntrance({super.key, required this.child});
  final Widget child;
  @override
  State<PanelEntrance> createState() => _PanelEntranceState();
}

class _PanelEntranceState extends State<PanelEntrance> with SingleTickerProviderStateMixin, _ViewportWatch {
  late final AnimationController _c = AnimationController.unbounded(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.value = 1;
      return;
    }
    watchViewport();
  }

  @override
  bool get pending => _c.value == 0 && !_c.isAnimating;

  @override
  void onVisible() => _c.animateWith(SpringSimulation(NSpring.float, 0, 1, 0));

  @override
  void dispose() {
    stopWatching();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final v = _c.value;
          // Keep the wrapper tree stable so descendants retain their controllers.
          return Opacity(
            opacity: (v / .6).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 28 * (1 - v)),
              child: Transform.scale(scale: .96 + .04 * v, alignment: Alignment.topCenter, child: child),
            ),
          );
        },
        child: widget.child,
      );
}

// MARK: - HUD 刻度框

/// 舞台取景框：四角括号、上下边缘刻度尺、两角微型读数、一次性扫描线。
class HudFramePainter extends CustomPainter {
  HudFramePainter(this.p, {required this.accent, this.tl = '', this.tr = '', this.bl = '', this.br = '', this.scan = 1});
  final NeuralPalette p;
  final Signal accent;
  final String tl, tr, bl, br;

  /// 0..1：扫描线自上而下扫过一次（1 表示已结束）。
  final double scan;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final bracket = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.square
      ..color = (p.isDark ? accent.glow : accent.line).withValues(alpha: .7);
    const l = 11.0, i = 6.0;
    for (final (x, y, sx, sy) in [(i, i, 1.0, 1.0), (w - i, i, -1.0, 1.0), (i, h - i, 1.0, -1.0), (w - i, h - i, -1.0, -1.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + l * sy)
          ..lineTo(x, y)
          ..lineTo(x + l * sx, y),
        bracket,
      );
    }
    // 边缘刻度尺
    final tick = Paint()
      ..color = p.gridStrong
      ..strokeWidth = .7;
    for (var x = 24.0, k = 0; x < w - 24; x += 8, k++) {
      final major = k % 5 == 0;
      canvas.drawLine(Offset(x, 0), Offset(x, major ? 5 : 2.5), tick);
      canvas.drawLine(Offset(x, h), Offset(x, h - (major ? 5 : 2.5)), tick);
    }
    for (var y = 24.0, k = 0; y < h - 24; y += 8, k++) {
      final major = k % 5 == 0;
      canvas.drawLine(Offset(0, y), Offset(major ? 4 : 2, y), tick);
      canvas.drawLine(Offset(w, y), Offset(w - (major ? 4 : 2), y), tick);
    }
    void micro(String s, Offset at, {bool right = false, Color? color}) {
      if (s.isEmpty) return;
      final tp = TextPainter(
        text: TextSpan(text: s, style: AppText.num(8.2, weight: FontWeight.w600).copyWith(color: color ?? p.ink3, letterSpacing: .9)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(right ? at.dx - tp.width : at.dx, at.dy));
    }

    micro(tl, const Offset(22, 9), color: (p.isDark ? accent.glow : accent.line).withValues(alpha: .9));
    micro(tr, Offset(w - 22, 9), right: true);
    micro(bl, Offset(22, h - 19));
    micro(br, Offset(w - 22, h - 19), right: true);

    if (scan < 1) {
      final y = h * Curves.easeInOutCubic.transform(scan);
      final fade = math.sin(scan * math.pi);
      canvas.drawRect(
        Rect.fromLTWH(0, y - 26, w, 26),
        Paint()
          ..blendMode = p.glowBlend
          ..shader = ui.Gradient.linear(Offset(0, y - 26), Offset(0, y), [accent.glow.withValues(alpha: 0), accent.glow.withValues(alpha: (p.isDark ? .16 : .10) * fade)]),
      );
      canvas.drawLine(Offset(0, y), Offset(w, y), Paint()
        ..strokeWidth = 1
        ..blendMode = p.glowBlend
        ..color = accent.glow.withValues(alpha: (p.isDark ? .75 : .5) * fade));
    }
  }

  @override
  bool shouldRepaint(HudFramePainter o) => o.scan != scan || o.tl != tl || o.tr != tr || o.bl != bl || o.br != br || o.p != p || o.accent != accent;
}

// MARK: - 遥测跑马灯

class TickerItem {
  const TickerItem(this.key, this.value, this.signal);
  final String key, value;
  final Signal signal;
}

/// 横向循环滚动的遥测读数带；不在前台或减弱动效时静止。
class TelemetryTicker extends StatefulWidget {
  const TelemetryTicker({super.key, required this.items, required this.active});
  final List<TickerItem> items;
  final bool active;
  @override
  State<TelemetryTicker> createState() => _TelemetryTickerState();
}

class _TelemetryTickerState extends State<TelemetryTicker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 22));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant TelemetryTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.active && !context.reduceMotion;
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: 26,
      child: ClipRect(
        child: ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
            stops: [0, .08, .92, 1],
          ).createShader(r),
          blendMode: BlendMode.dstIn,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(painter: _TickerPainter(p, widget.items, _c.value), size: Size.infinite),
            ),
          ),
        ),
      ),
    );
  }
}

class _TickerPainter extends CustomPainter {
  _TickerPainter(this.p, this.items, this.t);
  final NeuralPalette p;
  final List<TickerItem> items;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty) return;
    final painters = <(TextPainter, TextPainter, Signal)>[];
    var total = 0.0;
    for (final it in items) {
      final k = TextPainter(
        text: TextSpan(text: it.key, style: AppText.num(9, weight: FontWeight.w600).copyWith(color: p.ink3, letterSpacing: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      final v = TextPainter(
        text: TextSpan(text: it.value, style: AppText.num(11.5).copyWith(color: it.signal.line)),
        textDirection: TextDirection.ltr,
      )..layout();
      painters.add((k, v, it.signal));
      total += 10 + k.width + 5 + v.width + 14;
    }
    final y = size.height / 2;
    var x = -t * total;
    while (x < size.width) {
      for (final (k, v, s) in painters) {
        if (x > -200 && x < size.width + 10) {
          canvas.drawCircle(Offset(x + 3, y), 2, Paint()..color = p.isDark ? s.glow : s.line);
          k.paint(canvas, Offset(x + 10, y - k.height / 2));
          v.paint(canvas, Offset(x + 10 + k.width + 5, y - v.height / 2));
        }
        x += 10 + k.width + 5 + v.width + 14;
      }
    }
  }

  @override
  bool shouldRepaint(_TickerPainter o) => o.t != t || o.items != items || o.p != p;
}

/// 分段进度：把总进度 t 映射为某段 [a, b] 内的 0..1。
double seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

Color lineColorOf(String hex) => Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

// MARK: - 解码文字

/// 文字变化时逐字「解码」：未就位的字符在同类字形池里翻滚，自左向右依次锁定。
/// 中文从站名常用字里取，数字 / 拉丁从十六进制池里取，避免出现风格突兀的乱码。
class DecodeText extends StatefulWidget {
  const DecodeText(this.text, {super.key, required this.style, this.duration = const Duration(milliseconds: 720)});
  final String text;
  final TextStyle style;
  final Duration duration;

  @override
  State<DecodeText> createState() => _DecodeTextState();
}

class _DecodeTextState extends State<DecodeText> with SingleTickerProviderStateMixin {
  static const _cjk = '上海虹桥人民广场徐家汇陆家嘴世纪大道张江高科莘庄滴水湖龙阳路静安寺南京东西中山公园火车站浦东国际机场';
  static const _latin = '0123456789ABCDEF#%/';
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !context.reduceMotion) _c.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(covariant DecodeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text && !context.reduceMotion) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _frame(double t) {
    if (t >= 1) return widget.text;
    final chars = widget.text.characters.toList();
    final n = chars.length;
    final b = StringBuffer();
    final tick = (t * 30).floor();
    for (var i = 0; i < n; i++) {
      final lock = .25 + .75 * (i + 1) / n;
      if (t >= lock) {
        b.write(chars[i]);
      } else {
        final ch = chars[i];
        final isCjk = ch.codeUnitAt(0) > 0x2E80;
        final pool = isCjk ? _cjk : _latin;
        b.write(ch.trim().isEmpty ? ch : pool[(i * 7 + tick * 13 + ch.codeUnitAt(0)) % pool.length]);
      }
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.isAnimating ? _c.value : 1.0;
          return Text(_frame(t), style: widget.style, maxLines: 1, overflow: TextOverflow.ellipsis);
        },
      );
}

// MARK: - 权重纹理

/// 把真实权重矩阵（行主序 Float32）烘焙成发散色图像：负值 → explore，正值 → neural，零 → 底色。
/// 以 95 分位数作为饱和点，避免极端值把整张图压成灰。
Future<ui.Image> bakeWeightImage(Float32List data, int rows, int cols, NeuralPalette p) {
  final n = rows * cols;
  final abs = Float32List(math.min(n, data.length));
  for (var i = 0; i < abs.length; i++) {
    abs[i] = data[i].abs();
  }
  final sorted = Float32List.fromList(abs)..sort();
  final sat = sorted.isEmpty ? 1.0 : math.max(1e-6, sorted[(sorted.length * .95).floor().clamp(0, sorted.length - 1)]);
  final pixels = Uint8List(n * 4);
  final base = p.isDark ? const Color(0xFF0A1019) : const Color(0xFFF6F8FB);
  final pos = p.isDark ? p.neural.glow : p.neural.line;
  final neg = p.isDark ? p.explore.glow : p.explore.line;
  for (var i = 0; i < n; i++) {
    final v = i < data.length ? data[i] / sat : 0.0;
    final k = math.pow(v.abs().clamp(0.0, 1.0), .7).toDouble();
    final c = Color.lerp(base, v >= 0 ? pos : neg, k)!;
    pixels[i * 4] = (c.r * 255).round();
    pixels[i * 4 + 1] = (c.g * 255).round();
    pixels[i * 4 + 2] = (c.b * 255).round();
    pixels[i * 4 + 3] = 255;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(pixels, cols, rows, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// 权重统计：L2、均值、标准差、近零占比、分布直方图（32 桶，对称区间）。
class WeightStats {
  WeightStats(Float32List d) {
    var s = 0.0, s2 = 0.0, mx = 0.0;
    var near = 0;
    for (final v in d) {
      s += v;
      s2 += v * v;
      mx = math.max(mx, v.abs());
      if (v.abs() < 1e-3) near++;
    }
    final n = math.max(1, d.length);
    mean = s / n;
    l2 = math.sqrt(s2);
    std = math.sqrt(math.max(0, s2 / n - mean * mean));
    maxAbs = mx;
    sparsity = near / n;
    final lim = math.max(1e-6, math.min(mx, 4 * std));
    hist = List.filled(32, 0);
    for (final v in d) {
      final b = (((v / lim) + 1) / 2 * 32).floor().clamp(0, 31);
      hist[b]++;
    }
    range = lim;
  }
  late final double mean, l2, std, maxAbs, sparsity, range;
  late final List<int> hist;
}
