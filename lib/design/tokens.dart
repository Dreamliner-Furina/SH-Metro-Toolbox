// 设计令牌（Design Tokens）：色彩、字体、间距、圆角、动效。浅色 / 深色各自独立定义，禁止机械反色。
// 所有界面只引用这里的语义名，不直接写色值。

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

// MARK: - 色彩

@immutable
class AppColors {
  const AppColors({
    required this.isDark,
    required this.canvas,
    required this.elev1,
    required this.elev2,
    required this.elev3,
    required this.separator,
    required this.label,
    required this.label2,
    required this.label3,
    required this.accent,
    required this.accentText,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.danger,
    required this.shadow,
  });

  final bool isDark;
  final Color canvas; // 页面底
  final Color elev1; // 卡片
  final Color elev2; // 卡内分组 / 输入框 / 分段轨道
  final Color elev3; // 抽屉、分段滑块、Toast
  final Color separator; // 仅列表发丝线
  final Color label; // 正文与数字
  final Color label2; // 说明文字（≥4.5:1）
  final Color label3; // 占位 / 禁用
  final Color accent; // 主按钮填充
  final Color accentText; // 链接、选中文字
  final Color onAccent;
  final Color accentSoft; // 选中底色
  final Color success;
  final Color warning;
  final Color danger;
  final Color shadow;

  static AppColors light(Color seed) => AppColors(
    isDark: false,
    canvas: const Color(0xFFF1F3F6),
    elev1: const Color(0xFFFFFFFF),
    elev2: const Color(0xFFEAEDF2),
    elev3: const Color(0xFFFFFFFF),
    separator: const Color(0x1F3C3C43),
    label: const Color(0xFF141B26),
    label2: const Color(0xFF576477),
    label3: const Color(0xFF626D7C),
    accent: _toneFor(seed, 0.47),
    accentText: _toneFor(seed, 0.45),
    onAccent: const Color(0xFFFFFFFF),
    accentSoft: _toneFor(seed, 0.47).withValues(alpha: 0.10),
    success: const Color(0xFF1A7F45),
    warning: const Color(0xFFA75400),
    danger: const Color(0xFFC9262E),
    shadow: const Color(0x080E2238),
  );

  static AppColors dark(Color seed) {
    final accent = _toneFor(seed, 0.50, isDark: true);
    final accentText = _toneFor(seed, 0.74, isDark: true);
    final accentSoftBase = _toneFor(seed, 0.60, isDark: true);
    return AppColors(
      isDark: true,
      canvas: const Color(0xFF0B0F15),
      elev1: const Color(0xFF161C25),
      elev2: const Color(0xFF222B37),
      elev3: const Color(0xFF303A47),
      separator: const Color(0x1AFFFFFF),
      label: const Color(0xFFF5F5F7),
      label2: const Color(0xFFB5BAC5),
      label3: const Color(0xFF909CAF),
      accent: accent,
      accentText: accentText,
      onAccent: onLineColor(accent),
      accentSoft: accentSoftBase.withValues(alpha: 0.18),
      success: const Color(0xFF4ED189),
      warning: const Color(0xFFFFB054),
      danger: const Color(0xFFFF6B6B),
      shadow: const Color(0x00000000),
    );
  }

  /// 把种子色调到指定 HSL 明度，用于在两种模式下得到对比度合格的强调色。
  static Color _toneFor(Color seed, double lightness, {bool isDark = false}) {
    final hsl = HSLColor.fromColor(seed);
    if (hsl.saturation < 0.08) {
      // 石墨色：浅色为沉稳深墨，深色为高对比银白（搭配深色字），避免在深色卡片上像禁用态。
      return HSLColor.fromAHSL(1, hsl.hue, 0.04, isDark ? 0.86 : 0.24).toColor();
    }
    final darkBackground = lightness > .6;
    final bg = darkBackground ? const Color(0xFF26262A) : const Color(0xFFF0F0F3);
    var l = lightness;
    while (l > 0 && l < 1 && contrastRatio(hsl.withLightness(l).toColor(), bg) < 4.5) {
      l += darkBackground ? .015 : -.015;
    }
    return hsl.withLightness(l.clamp(0.0, 1.0)).toColor();
  }
}

class AppTheme extends InheritedWidget {
  const AppTheme({super.key, required this.colors, required this.reduceMotion, required super.child});

  final AppColors colors;
  final bool reduceMotion;

  static AppTheme of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppTheme>()!;

  @override
  bool updateShouldNotify(AppTheme old) => old.colors != colors || old.reduceMotion != reduceMotion;
}

extension AppThemeX on BuildContext {
  AppColors get c => AppTheme.of(this).colors;
  bool get reduceMotion => AppTheme.of(this).reduceMotion;
}

// MARK: - 轨交色：WCAG 相对亮度自动取字色 + 文字色调整

double _lin(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
double relativeLuminance(Color c) => 0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);
double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a), lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

const inkDark = Color(0xFF111114);
const inkLight = Color(0xFFFFFFFF);

/// 徽章字色：白 / 近黑中对比度更高者。实测 24 条线全部 ≥ 4.52:1。
Color onLineColor(Color line) => contrastRatio(line, inkLight) >= contrastRatio(line, inkDark) ? inkLight : inkDark;

/// 线路色作为文字落在表面上时，按模式压暗 / 提亮到 ≥ 4.5:1。
Color lineTextTone(Color line, AppColors c) {
  var hsl = HSLColor.fromColor(line);
  final bg = c.elev1;
  for (var i = 0; i < 24 && contrastRatio(hsl.toColor(), bg) < 4.5; i++) {
    hsl = hsl.withLightness((hsl.lightness + (c.isDark ? 0.03 : -0.03)).clamp(0.0, 1.0));
  }
  return hsl.toColor();
}

// MARK: - 字体

abstract final class AppFonts {
  static const din = 'DIN';
  // 中文回归系统无衬线：HyperOS 为 MiSans，iOS 为苹方，其它为 Noto Sans CJK。
  static const fallback = <String>['PingFang SC', 'MiSans', 'HarmonyOS Sans SC', 'Noto Sans CJK SC', 'Noto Sans SC'];
}

abstract final class AppText {
  static TextStyle _s(double size, double height, FontWeight w, {double ls = 0}) => TextStyle(
    fontFamily: AppFonts.fallback.first,
    fontSize: size,
    height: height / size,
    fontWeight: w,
    letterSpacing: ls,
    fontFamilyFallback: AppFonts.fallback,
    leadingDistribution: TextLeadingDistribution.even,
  );

  // 站牌字只用于短标签，车号保留原版 DIN 的比例数字。
  static final station = _s(20, 26, FontWeight.w400).copyWith(fontFamily: 'Panel12');
  static final vehicle = _s(22, 26, FontWeight.w700).copyWith(fontFamily: 'DINOriginal');
  static final plate = station.copyWith(fontSize: 14, height: 20 / 14, letterSpacing: 1);
  static final largeTitle = _s(30, 36, FontWeight.w700, ls: -0.4);
  static final title = _s(22, 28, FontWeight.w600, ls: -0.2);
  static final headline = _s(17, 22, FontWeight.w600);
  static final body = _s(15, 22, FontWeight.w400);
  static final bodyStrong = _s(15, 22, FontWeight.w600);
  static final subhead = _s(13, 18, FontWeight.w500);
  static final footnote = _s(12, 16, FontWeight.w400);
  static final caption = _s(11, 14, FontWeight.w500, ls: 0.2);

  /// 数字：D-DIN Tabular（等宽数字衍生版），仅用于票价 / 里程 / 车号。
  static TextStyle num(double size, {FontWeight weight = FontWeight.w700}) => TextStyle(
    fontFamily: AppFonts.din,
    fontFamilyFallback: AppFonts.fallback,
    fontSize: size,
    height: 1.0,
    fontWeight: weight,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

// MARK: - 间距与圆角（4pt 网格）

abstract final class LayoutToken {
  static const fare = 76.0, monthlyCost = 64.0, heroInset = 20.0;
  static const imageHeight = 144.0, galleryGap = 12.0, maxPage = 720.0;
}

extension SurfaceRoles on AppColors {
  Color get focusRing => accentText;
  Color get hoverFill => accentText.withValues(alpha: .07);
  Color get pressedFill => accentText.withValues(alpha: .13);
  Color get selectedSurface => elev3;
  Color get muted => label2;
  Color get track => elev2;
  Color illuminated(Color tint) => Color.alphaBlend(tint.withValues(alpha: isDark ? .16 : .075), elev1);
}

abstract final class Gap {
  static const x1 = 4.0, x2 = 8.0, x3 = 12.0, x4 = 16.0, x5 = 20.0, x6 = 24.0, x7 = 28.0, x8 = 32.0, x10 = 40.0;
  static const page = 16.0;
  static const hit = 48.0; // 最小触控热区
}

abstract final class Radii {
  static const badge = 6.0, chip = 12.0, button = 16.0, card = 18.0, sheet = 28.0;
}

/// 连续曲率圆角（超椭圆），替代标准圆弧。
ShapeBorder squircle(double r) => RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r));

// MARK: - 动效

abstract final class Motion {
  static const snappy = SpringDescription(mass: 1, stiffness: 700, damping: 2 * 0.9 * 26.457); // ζ≈0.9
  static const smooth = SpringDescription(mass: 1, stiffness: 380, damping: 2 * 0.86 * 19.494); // ζ≈0.86
  static const gentle = SpringDescription(mass: 1, stiffness: 420, damping: 2 * 0.78 * 20.494); // ζ≈0.78
  static const bouncy = SpringDescription(mass: 1, stiffness: 520, damping: 2 * 0.62 * 22.804); // 庆祝时刻

  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 280);
  static const stagger = Duration(milliseconds: 24);

  static const standard = Cubic(0.2, 0, 0, 1);
  static const emphasized = Cubic(0.05, 0.7, 0.1, 1);
  static const exit = Cubic(0.3, 0, 1, 1);

  /// 把弹簧近似成 Curve，供 Implicit 动画使用（保持一处定义）。
  static Curve springCurve(SpringDescription s) => _SpringCurve(s);
}

class _SpringCurve extends Curve {
  const _SpringCurve(this.spring);
  final SpringDescription spring;
  @override
  double transformInternal(double t) {
    final sim = SpringSimulation(spring, 0, 1, 0);
    // 以 0.6s 为满程归一化，末端强制收敛到 1。
    final v = sim.x(t * 0.6);
    return t >= 1 ? 1 : v;
  }
}

double lerp(double a, double b, double t) => lerpDouble(a, b, t)!;
