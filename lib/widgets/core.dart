import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
// 基础组件：按压形变、液态玻璃按钮、卡片、滚动数字、线路徽章、进度轨道、入场节奏。

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../design/glyphs.dart';
import '../design/tokens.dart';

// MARK: - 触感

abstract final class Haptic {
  static bool enabled = true;
  static void tap() {
    if (enabled) HapticFeedback.selectionClick();
  }

  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  static void confirm() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void reject() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}

// MARK: - 按压形变：prism ElasticPress（按下膨胀、拖拽拉伸）+ 缩放回弹

class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.978,
    this.elastic = false,
    this.haptic = true,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool elastic;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);

  bool _hover = false, _focus = false, _down = false;

  void _activate() {
    if (widget.onTap == null) return;
    if (widget.haptic) Haptic.tap();
    widget.onTap!();
  }

  void _to(double target, SpringDescription s) {
    if (_down != (target != 1)) setState(() => _down = target != 1);
    if (context.reduceMotion) {
      _c.value = 1;
      return;
    }
    _c.animateWith(SpringSimulation(s, _c.value, target, _c.velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    Widget child = AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Transform.scale(scale: _c.value, child: child),
      child: widget.child,
    );
    if (context.reduceMotion) child = widget.child;
    if (widget.elastic && enabled && !context.reduceMotion) {
      child = ElasticPress(child: child);
    }
    final c = context.c;
    return FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: AnimatedContainer(
        duration: context.reduceMotion ? Duration.zero : Motion.fast,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.button),
          color: enabled && _down
              ? c.pressedFill
              : enabled && _hover
              ? c.hoverFill
              : const Color(0x00000000),
          border: Border.all(width: 2, color: _focus && enabled ? c.focusRing : const Color(0x00000000)),
        ),
        child: Semantics(
          button: true,
          enabled: enabled,
          label: widget.semanticLabel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _to(widget.scale, Motion.snappy) : null,
            onTapCancel: enabled ? () => _to(1, Motion.gentle) : null,
            onTapUp: enabled ? (_) => _to(1, Motion.gentle) : null,
            onTap: widget.onTap == null ? null : _activate,
            onLongPress: widget.onLongPress,
            child: AnimatedOpacity(duration: context.reduceMotion ? Duration.zero : Motion.base, opacity: enabled ? 1 : 0.38, child: child),
          ),
        ),
      ),
    );
  }
}

// MARK: - 液态玻璃

class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 999, this.pressed = false});
  final Widget child;
  final double radius;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (context.reduceMotion) {
      return DecoratedBox(
        decoration: BoxDecoration(color: c.elev3, borderRadius: BorderRadius.circular(radius)),
        child: child,
      );
    }
    return LiquidGlass(
      style: LiquidGlassStyle.regular(context.colorScheme),
      borderRadius: BorderRadius.circular(radius),
      pressed: pressed,
      shadows: [BoxShadow(color: c.isDark ? const Color(0x55000000) : const Color(0x1A000000), blurRadius: 18, offset: const Offset(0, 6))],
      child: child,
    );
  }
}

/// 圆形液态玻璃图标按钮（48dp 热区），按下时玻璃膨胀形变。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.glyph, required this.onTap, required this.label, this.size = 44});
  final Glyph glyph;
  final VoidCallback onTap;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      scale: 0.92,
      child: SizedBox.square(
        dimension: math.max(size, Gap.hit),
        child: Center(
          child: SizedBox.square(
            dimension: size,
            child: defaultTargetPlatform == TargetPlatform.iOS && !context.reduceMotion
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      const IgnorePointer(child: UiKitView(viewType: "metro/glass")),
                      Center(child: GlyphIcon(glyph, size: 22, color: context.c.label)),
                    ],
                  )
                : Glass(
                    child: Center(child: GlyphIcon(glyph, size: 22, color: context.c.label)),
                  ),
          ),
        ),
      ),
    );
  }
}

// MARK: - 卡片（表面层级，无描边；嵌套 ≤ 2 层）

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(Gap.x4), this.onTap, this.color, this.accentBar});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? accentBar; // 左侧线路色条

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget card = DecoratedBox(
      decoration: ShapeDecoration(
        color: color ?? c.elev1,
        shape: (squircle(Radii.card) as OutlinedBorder).copyWith(side: BorderSide(color: c.separator, width: 0)),
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Padding(padding: padding, child: child),
            if (accentBar != null)
              Positioned(
                left: 0,
                top: 14,
                bottom: 14,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: accentBar,
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(2)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (onTap != null) card = Pressable(onTap: onTap, scale: 0.985, child: card);
    return card;
  }
}

/// 卡内分组（第二层）。
class Inset extends StatelessWidget {
  const Inset({super.key, required this.child, this.padding = const EdgeInsets.all(Gap.x3), this.radius = 14});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: context.c.elev2, shape: squircle(radius) as OutlinedBorder),
    child: Padding(padding: padding, child: child),
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Gap.x1, Gap.x7, Gap.x1, Gap.x2),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: AppText.subhead.copyWith(color: context.c.label2, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

// MARK: - 滚动数字（逐位弹簧滚动，固定槽宽不抖动）

class RollingNumber extends StatelessWidget {
  const RollingNumber(this.text, {super.key, required this.style, this.color});
  final String text;
  final TextStyle style;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = style.copyWith(color: color ?? context.c.label);
    if (context.reduceMotion) return Text(text, style: s);
    final chars = text.split('');
    final split = text.contains('.') ? text.indexOf('.') : chars.length;
    final numeric = double.tryParse(text.replaceAll(',', ''));
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (var i = 0; i < chars.length; i++)
            _isDigit(chars[i])
                ? _Digit(key: ValueKey(split - i), char: chars[i], style: s, place: math.max(0, split - 1 - i), number: numeric)
                : Text(chars[i], style: s),
        ],
      ),
    );
  }

  static bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
}

class _Digit extends StatefulWidget {
  const _Digit({super.key, required this.char, required this.style, required this.place, required this.number});
  final double? number;
  final int place;
  final String char;
  final TextStyle style;
  @override
  State<_Digit> createState() => _DigitState();
}

class _DigitState extends State<_Digit> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);
  late String _from = widget.char;
  late String _to = widget.char;
  bool _up = true;

  @override
  void didUpdateWidget(_Digit old) {
    super.didUpdateWidget(old);
    if (old.char != widget.char) {
      _from = _c.value < .45 ? _from : old.char;
      _to = widget.char;
      final wasUp = _up;
      _up = widget.number != null && old.number != null ? widget.number! > old.number! : widget.char.compareTo(old.char) > 0;
      if (_to == _from) {
        _c.value = 1;
        return;
      }
      final velocity = wasUp == _up ? _c.velocity.clamp(0.0, 6.0) : 0.0;
      _c.value = 0;
      // 高位稍慢，快速连按时沿用当前占比更高的字形。
      final mass = 1.0 + math.min(4, widget.place) * .16;
      _c.animateWith(SpringSimulation(SpringDescription.withDampingRatio(mass: mass, stiffness: 590, ratio: .91), 0, 1, velocity));
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.textScalerOf(context).scale(widget.style.fontSize ?? 16) * 1.05;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value.clamp(-0.2, 1.2);
          final dir = _up ? -1.0 : 1.0;
          final blur = (1 - (t - 0.5).abs() * 2).clamp(0.0, 1.0) * 1.6;
          return SizedBox(
            height: h,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, -dir * h * (1 - t)),
                    child: Text(_to, style: widget.style),
                  ),
                ),
                if (t < 1)
                  Opacity(
                    opacity: (1 - t).clamp(0.0, 1.0),
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaY: blur, sigmaX: 0),
                      child: Transform.translate(
                        offset: Offset(0, dir * h * t),
                        child: Text(_from, style: widget.style),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// MARK: - 线路徽章（官方色 + 自动字色）

class LineBadge extends StatelessWidget {
  const LineBadge({super.key, required this.label, required this.color, this.size = LineBadgeSize.regular});
  final String label;
  final Color color;
  final LineBadgeSize size;

  @override
  Widget build(BuildContext context) {
    final (h, fs, px) = switch (size) {
      LineBadgeSize.small => (18.0, 11.0, 5.0),
      LineBadgeSize.regular => (22.0, 12.5, 7.0),
      LineBadgeSize.large => (30.0, 16.0, 10.0),
    };
    final isNum = int.tryParse(label) != null;
    return Container(
      height: h,
      constraints: BoxConstraints(minWidth: h),
      padding: EdgeInsets.symmetric(horizontal: px),
      decoration: ShapeDecoration(color: color, shape: squircle(Radii.badge) as OutlinedBorder),
      child: Center(
        widthFactor: 1,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: isNum
                ? AppText.num(fs + 1).copyWith(color: onLineColor(color))
                : AppText.caption.copyWith(fontSize: fs - 1, fontWeight: FontWeight.w700, color: onLineColor(color)),
          ),
        ),
      ),
    );
  }
}

enum LineBadgeSize { small, regular, large }

// MARK: - 进度轨道（弹簧填充 + 增长时掠光）

class ProgressTrack extends StatefulWidget {
  const ProgressTrack({super.key, required this.value, this.color, this.height = 6, this.divisions = 0});
  final int divisions;
  final double value;
  final Color? color;
  final double height;
  @override
  State<ProgressTrack> createState() => _ProgressTrackState();
}

class _ProgressTrackState extends State<ProgressTrack> with TickerProviderStateMixin {
  late final AnimationController _v = AnimationController.unbounded(vsync: this, value: 0);
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(widget.value, initial: true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _shine.stop();
      _v.value = widget.value.clamp(0.0, 1.0);
    }
  }

  @override
  void didUpdateWidget(ProgressTrack old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _go(widget.value);
  }

  void _go(double target, {bool initial = false}) {
    if (!mounted) return;
    final t = target.clamp(0.0, 1.0);
    if (context.reduceMotion) {
      _v.value = t;
      return;
    }
    if (_v.value == t && !_v.isAnimating) return;
    if (t > _v.value + 0.001 && !initial) _shine.forward(from: 0);
    _v.animateWith(SpringSimulation(Motion.smooth, _v.value, t, _v.velocity));
  }

  @override
  void dispose() {
    _v.dispose();
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = widget.color ?? c.accent;
    return Semantics(
      value: '${(widget.value.clamp(0.0, 1.0) * 100).round()}%',
      child: SizedBox(
        height: widget.height,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_v, _shine]),
            builder: (_, _) => CustomPaint(
              painter: _TrackPainter(_v.value.clamp(0.0, 1.0), color, c.elev2, _shine.isAnimating ? _shine.value : -1, widget.divisions),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.v, this.color, this.track, this.shine, this.divisions);
  final int divisions;
  final double v;
  final Color color;
  final Color track;
  final double shine;

  @override
  void paint(Canvas canvas, Size size) {
    // 次卡按实际次数分格，过密时回退到连续轨道。
    if (divisions > 1 && size.width / divisions >= 2.6) {
      final step = size.width / divisions;
      final paint = Paint();
      final pulse = shine * (divisions + 5) - 2;
      for (var i = 0; i < divisions; i++) {
        final fraction = (v * divisions - i).clamp(0.0, 1.0);
        final glow = (1 - (i - pulse).abs() / 3).clamp(0.0, 1.0) * fraction;
        final h = size.height * (.76 + .24 * fraction);
        final rect = Rect.fromLTWH(i * step + .5, (size.height - h) / 2, step - 1, h);
        paint.color = Color.lerp(Color.lerp(track, color, fraction), inkLight, .45 * glow)!;
        canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1.5)), paint);
      }
      return;
    }
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = track);
    if (v <= 0) return;
    final w = math.max(size.height, size.width * v);
    final fill = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r);
    canvas.drawRRect(fill, Paint()..color = color);
    if (shine >= 0) {
      canvas.save();
      canvas.clipRRect(fill);
      final x = -60 + (w + 120) * shine;
      canvas.drawRect(
        Rect.fromLTWH(x - 40, 0, 80, size.height),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x - 40, 0),
            Offset(x + 40, 0),
            [const Color(0x00FFFFFF), const Color(0x8CFFFFFF), const Color(0x00FFFFFF)],
            [0, 0.5, 1],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TrackPainter o) => o.divisions != divisions || o.v != v || o.color != color || o.shine != shine || o.track != track;
}

// MARK: - 入场节奏：列表逐项错峰浮现（每项 24ms，最多 8 项）

class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 245));
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.index >= 5 || context.getInheritedWidgetOfExactType<AppTheme>()?.reduceMotion == true) {
      _c.value = 1;
      return;
    }
    if (widget.index == 0) {
      _c.forward();
      return;
    }
    _t = Timer(Duration(milliseconds: 16 * widget.index), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion || widget.index >= 5) return widget.child;
    final a = _c.drive(CurveTween(curve: Motion.emphasized));
    return AnimatedBuilder(
      animation: a,
      builder: (_, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, 6 * (1 - a.value)), child: child),
      ),
      child: widget.child,
    );
  }
}

// MARK: - 空状态

class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.glyph, required this.title, this.message, this.action});
  final Glyph glyph;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.x6, horizontal: Gap.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(18) as OutlinedBorder),
              child: Center(child: GlyphIcon(glyph, size: 26, color: c.accentText)),
            ),
            const SizedBox(height: Gap.x3),
            Text(
              title,
              style: AppText.headline.copyWith(color: c.label),
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: Gap.x1),
              Text(
                message!,
                style: AppText.footnote.copyWith(color: c.label2),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: Gap.x4), action!],
          ],
        ),
      ),
    );
  }
}

/// 同一票面内的金额区和行程区用切口与虚线分隔。
class TicketFold extends StatelessWidget {
  const TicketFold({super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(double.infinity, 32), painter: _Perforation(context.c));
}

class _Perforation extends CustomPainter {
  _Perforation(this.colors);
  final AppColors colors;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = colors.canvas;
    for (final x in [-LayoutToken.heroInset, size.width + LayoutToken.heroInset]) {
      canvas.drawCircle(Offset(x, 16), 8, pen);
    }
    pen
      ..color = colors.separator
      ..strokeWidth = 1;
    for (double x = 0; x < size.width - 4; x += 8) {
      canvas.drawLine(Offset(x, 16), Offset(x + 4, 16), pen);
    }
  }

  @override
  bool shouldRepaint(_Perforation old) => old.colors != colors;
}

/// Decorative artwork has a reserved aspect ratio, including while the WebP decodes.
class SceneBanner extends StatelessWidget {
  const SceneBanner(this.asset, {super.key});
  final String asset;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ClipRSuperellipse(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 2.65,
        child: ColoredBox(
          color: context.c.elev2,
          child: Image.asset(
            'assets/scenes/$asset.webp',
            excludeFromSemantics: true,
            fit: BoxFit.cover,
            color: context.c.isDark ? const Color(0x44121E37) : null,
            colorBlendMode: BlendMode.srcATop,
            cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round().clamp(360, 1440),
            errorBuilder: (_, _, _) => Center(child: GlyphIcon(G.train, size: 36, color: context.c.label2)),
            frameBuilder: (_, child, frame, cached) => cached || context.reduceMotion
                ? child
                : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: Motion.base, curve: Motion.standard, child: child),
          ),
        ),
      ),
    ),
  );
}
