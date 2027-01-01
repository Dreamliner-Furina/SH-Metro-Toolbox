// 出行智能观测台的视觉基座：浅 / 深两套独立的仪器色板、信号色、仪器面板外壳与图形原子。
//
// 设计取向：「精密仪器」而非「霓虹屏保」。
// · 浅色 = 实验室瓷白：冷调瓷面 + 墨色刻线，信号色压暗到 ≥4.5:1，光晕只做微弱衬托；
// · 深色 = 深空石墨：低饱和底 + 自发光信号，光晕用加色混合，像示波器荧光。
// 两套色板共享同一组语义（neural / bayes / explore / memory / alert），组件只认语义不认色值。

import 'dart:math' as math;
import 'dart:ui' as ui;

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
    return DecoratedBox(
      decoration: ShapeDecoration(shape: squircle(r), shadows: p.shadow),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: squircle(r)),
        child: CustomPaint(
          painter: _PanelPainter(p, grid: grid, accent: accent),
          foregroundPainter: _PanelEdgePainter(p, accent),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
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

/// 数字从旧值平滑过渡到新值（仪器指针式的 expo-out），格式由调用方决定。
class TweenNumber extends StatelessWidget {
  const TweenNumber({super.key, required this.value, required this.format, required this.style, this.textAlign});
  final double value;
  final String Function(double) format;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: NMotion.of(context, NMotion.value),
        curve: NMotion.settle,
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
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: NMotion.of(context, NMotion.reveal),
        curve: NMotion.settle,
        builder: (_, v, child) => CustomPaint(painter: _RingPainter(p, signal, v, stroke, marker), child: child),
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
      final sweep = _sweep * v;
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
      child: TweenAnimationBuilder<double>(
        key: ValueKey(values.length),
        tween: Tween(begin: 0, end: 1),
        duration: NMotion.of(context, NMotion.reveal),
        curve: NMotion.settle,
        builder: (_, t, _) => CustomPaint(painter: _SparkPainter(p, signal, values, t), size: Size.infinite),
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

/// 进入视口后，从 0 推到 1 的一次性进度（供绘制逐步显影）。
/// 首屏以下的面板不会在看不见的时候把动画播完：滚动到视口 88% 以内才开始。
class RevealBuilder extends StatefulWidget {
  const RevealBuilder({super.key, required this.builder, this.duration = NMotion.reveal, this.curve = NMotion.settle});
  final Widget Function(BuildContext, double) builder;
  final Duration duration;
  final Curve curve;

  @override
  State<RevealBuilder> createState() => _RevealBuilderState();
}

class _RevealBuilderState extends State<RevealBuilder> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  ScrollPosition? _pos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.value = 1;
      return;
    }
    final pos = Scrollable.maybeOf(context)?.position;
    if (pos != _pos) {
      _pos?.removeListener(_check);
      _pos = pos?..addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || _c.value > 0 || _c.isAnimating) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final h = MediaQuery.sizeOf(context).height;
    if (top < h * .88) {
      _pos?.removeListener(_check);
      _pos = null;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _pos?.removeListener(_check);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => widget.builder(context, widget.curve.transform(_c.value)),
      );
}

/// 分段进度：把总进度 t 映射为某段 [a, b] 内的 0..1。
double seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

Color lineColorOf(String hex) => Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));
