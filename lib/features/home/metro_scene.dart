// 首页上海地铁驶过陆家嘴实景插画动效：浅色清晨 / 深色夜景双套分层视差 + 透明底列车平顺进站 + 点击发车重播。

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../design/tokens.dart';
import '../../widgets/core.dart';

/// 首次录入前，一列现代上海地铁列车驶过陆家嘴高架；轻点可发车重播，减弱动态效果时直接停靠。
class MetroScene extends StatefulWidget {
  const MetroScene({super.key});

  @override
  State<MetroScene> createState() => _MetroSceneState();
}

class _MetroSceneState extends State<MetroScene> with TickerProviderStateMixin {
  late final AnimationController _train = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
    lowerBound: 0.0,
    upperBound: 2.0,
  );
  late final AnimationController _ambient = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _departing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _train.value = 1.0;
      _ambient.stop();
    } else {
      if (_train.status == AnimationStatus.dismissed && _train.value == 0.0) {
        _train.animateTo(1.0, duration: const Duration(milliseconds: 1900), curve: Curves.linear);
      }
      if (!_ambient.isAnimating) {
        _ambient.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _train.dispose();
    _ambient.dispose();
    super.dispose();
  }

  Future<void> _replay() async {
    if (context.reduceMotion || _departing) return;
    Haptic.light();
    setState(() => _departing = true);
    await _train.animateTo(1.72, duration: const Duration(milliseconds: 780), curve: Curves.easeInCubic);
    if (!mounted) return;
    _train.value = 0;
    setState(() => _departing = false);
    await _train.animateTo(1.0, duration: const Duration(milliseconds: 1750), curve: Curves.easeOutQuart);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = c.isDark;
    final reduce = context.reduceMotion;

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: reduce ? null : _replay,
        child: Semantics(
          label: '上海地铁驶过陆家嘴高架插画，轻点可重新进站',
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(18),
            child: AspectRatio(
              aspectRatio: 960 / 430,
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth;
                  final h = box.maxHeight;
                  // 高架桥面精准对齐比例（与 assets/scenes/skyline_*.png 一致）
                  final deckY = h * 0.742;
                  final trainW = w * 0.64;
                  final trainH = trainW * (139 / 1040);

                  return AnimatedBuilder(
                    animation: Listenable.merge([_train, _ambient]),
                    builder: (_, _) {
                      final raw = reduce ? 1.0 : _train.value;
                      final double trainX;
                      final double skyShift;
                      final double beamAlpha;
                      if (raw <= 1.0) {
                        final p = Curves.easeOutQuart.transform(raw.clamp(0.0, 1.0));
                        trainX = lerp(-trainW * 0.92, w * 0.055, p);
                        skyShift = lerp(8.0, 0.0, p);
                        beamAlpha = (dark ? 0.52 : 0.22) * (0.45 + 0.55 * (1 - p * 0.5));
                      } else {
                        final out = ((raw - 1.0) / 0.72).clamp(0.0, 1.0);
                        trainX = lerp(w * 0.055, w + trainW * 0.12, out);
                        skyShift = lerp(0.0, -6.0, out);
                        beamAlpha = (dark ? 0.58 : 0.24) * (1 - out * 0.4);
                      }
                      final pulse = reduce ? 0.6 : _ambient.value;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: c.elev1),
                          // 远景天际线 + 高架（轻微视差平移）
                          Transform.translate(
                            offset: Offset(skyShift, 0),
                            child: Transform.scale(
                              scale: 1.05,
                              alignment: Alignment.bottomCenter,
                              child: Image.asset(
                                dark ? 'assets/scenes/skyline_dark.png' : 'assets/scenes/skyline_light.png',
                                fit: BoxFit.cover,
                                alignment: Alignment.bottomCenter,
                                filterQuality: FilterQuality.medium,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                              ),
                            ),
                          ),
                          // 列车头灯光束与高架微光信号灯
                          CustomPaint(
                            painter: _SceneAtmospherePainter(
                              noseX: trainX + trainW * 0.985,
                              noseY: deckY - trainH * 0.34,
                              deckY: deckY,
                              beamAlpha: beamAlpha,
                              pulse: pulse,
                              isDark: dark,
                              accent: c.accentText,
                            ),
                          ),
                          // 透明底现代上海地铁四编组列车
                          Positioned(
                            left: trainX,
                            top: deckY - trainH + 1.5,
                            width: trainW,
                            height: trainH,
                            child: Image.asset(
                              'assets/scenes/train_side.png',
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.medium,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          ),
                          // 四周柔和融边，确保无硬边框割裂感
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [c.elev1, c.elev1.withValues(alpha: 0), c.elev1.withValues(alpha: 0), c.elev1],
                                  stops: const [0, 0.14, 0.88, 1],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SceneAtmospherePainter extends CustomPainter {
  _SceneAtmospherePainter({
    required this.noseX,
    required this.noseY,
    required this.deckY,
    required this.beamAlpha,
    required this.pulse,
    required this.isDark,
    required this.accent,
  });

  final double noseX;
  final double noseY;
  final double deckY;
  final double beamAlpha;
  final double pulse;
  final bool isDark;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // 列车前照灯光锥
    if (noseX > -20 && noseX < size.width + 20) {
      final beamLen = size.width * (isDark ? 0.24 : 0.14);
      final cone = Path()
        ..moveTo(noseX, noseY - 1.5)
        ..lineTo(noseX + beamLen, noseY - 12)
        ..lineTo(noseX + beamLen, deckY + 2)
        ..lineTo(noseX, noseY + 2.5)
        ..close();
      final warm = isDark ? const Color(0xFFFFF2C6) : const Color(0xFFFFF8E1);
      canvas.drawPath(
        cone,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(noseX, noseY),
            Offset(noseX + beamLen, noseY),
            [warm.withValues(alpha: beamAlpha), warm.withValues(alpha: 0)],
          ),
      );
      canvas.drawCircle(
        Offset(noseX, noseY + 0.5),
        isDark ? 5.5 : 3.5,
        Paint()
          ..color = warm.withValues(alpha: (beamAlpha * 1.35).clamp(0.0, 0.9))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // 右侧高架信号灯柔和呼吸
    final sigX = size.width * 0.875;
    final sigY = deckY - 10;
    final sigColor = isDark ? const Color(0xFF4ED189) : accent;
    canvas.drawCircle(
      Offset(sigX, sigY),
      3.5 + 2.5 * pulse,
      Paint()..color = sigColor.withValues(alpha: (isDark ? 0.26 : 0.14) * (0.4 + 0.6 * pulse)),
    );
    canvas.drawCircle(Offset(sigX, sigY), 1.8, Paint()..color = sigColor.withValues(alpha: isDark ? 0.9 : 0.7));
  }

  @override
  bool shouldRepaint(_SceneAtmospherePainter old) =>
      old.noseX != noseX || old.pulse != pulse || old.beamAlpha != beamAlpha || old.isDark != isDark;
}

/// 已购次卡时的精简轨道进度条：一列迷你列车随使用进度沿轨道行进。
class MiniMetroRail extends StatelessWidget {
  const MiniMetroRail({super.key, required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final c = context.c;
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final trainW = 46.0;
          final x = ((w - trainW) * p).clamp(0.0, (w - trainW).clamp(0.0, double.infinity));
          return Stack(
            alignment: Alignment.bottomLeft,
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 2,
                height: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.elev2, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Positioned(
                left: 0,
                bottom: 2,
                width: (x + trainW * 0.85).clamp(0.0, w),
                height: 2.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              AnimatedPositioned(
                duration: context.reduceMotion ? Duration.zero : Motion.slow,
                curve: Motion.standard,
                left: x,
                bottom: 4,
                width: trainW,
                height: 12,
                child: Image.asset(
                  'assets/scenes/train_side.png',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => Container(
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
