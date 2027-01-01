// 首页上海地铁驶过陆家嘴实景插画动效：
// 浅色清晨 / 深色夜景双套分层视差 + 1号线/2号线双涂装透明底列车交替进站 +
// 车体接触投影、前照灯光锥、受电弓电弧微光、晴空飘云与夜景浦江星光水影。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../design/tokens.dart';
import '../../widgets/core.dart';

/// 首次录入前，一列现代上海地铁列车驶过陆家嘴高架；轻点可发车并切换 1/2 号线涂装进站。
class MetroScene extends StatefulWidget {
  const MetroScene({super.key, this.initialLivery = 0});
  final int initialLivery;

  @override
  State<MetroScene> createState() => _MetroSceneState();
}

class _MetroSceneState extends State<MetroScene> with TickerProviderStateMixin {
  static const _liveries = <(String, String, Color)>[
    ('1号线', 'assets/scenes/train_side.png', Color(0xFFE3002A)),
    ('2号线', 'assets/scenes/train_side_green.png', Color(0xFF88C52E)),
  ];

  late final AnimationController _train = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
    lowerBound: 0.0,
    upperBound: 2.0,
  );
  late final AnimationController _ambient = AnimationController(vsync: this, duration: const Duration(milliseconds: 9000));
  bool _departing = false;
  late int _liveryIndex = widget.initialLivery % _liveries.length;

  @override
  void didUpdateWidget(MetroScene old) {
    super.didUpdateWidget(old);
    if (old.initialLivery != widget.initialLivery) {
      _liveryIndex = widget.initialLivery % _liveries.length;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _train.value = 1.0;
      _ambient.stop();
      _departing = false;
    } else {
      if (_train.status == AnimationStatus.dismissed && _train.value == 0.0) {
        _train.animateTo(1.0, duration: const Duration(milliseconds: 1900), curve: Curves.linear);
      }
      if (_ambient.isDismissed) {
        _ambient.forward();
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
    if (_departing) return;
    if (context.reduceMotion) {
      setState(() => _liveryIndex = (_liveryIndex + 1) % _liveries.length);
      return;
    }
    if (_ambient.isCompleted) _ambient.forward(from: 0);
    Haptic.light();
    setState(() => _departing = true);
    await _train.animateTo(1.75, duration: const Duration(milliseconds: 820), curve: Curves.easeInCubic);
    if (!mounted) return;
    _train.value = 0.0;
    setState(() {
      _departing = false;
      _liveryIndex = (_liveryIndex + 1) % _liveries.length;
    });
    await _train.animateTo(1.0, duration: const Duration(milliseconds: 1800), curve: Curves.linear);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = c.isDark;
    final reduce = context.reduceMotion;
    final livery = _liveries[_liveryIndex];

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _replay,
        child: Semantics(
          button: true,
          label: '上海地铁${livery.$1}列车与陆家嘴，轻点切换涂装',
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 960 / 430,
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth;
                  final h = box.maxHeight;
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
                      final double motionSpeed;
                      if (raw <= 1.0) {
                        final p = Curves.easeOutQuart.transform(raw.clamp(0.0, 1.0));
                        trainX = lerp(-trainW * 0.92, w * 0.055, p);
                        skyShift = lerp(8.0, 0.0, p);
                        motionSpeed = (1 - p).clamp(0.0, 1.0);
                        beamAlpha = (dark ? 0.54 : 0.22) * (0.45 + 0.55 * (1 - p * 0.5));
                      } else {
                        final out = ((raw - 1.0) / 0.75).clamp(0.0, 1.0);
                        trainX = lerp(w * 0.055, w + trainW * 0.14, out);
                        skyShift = lerp(0.0, -7.0, out);
                        motionSpeed = (0.35 + 0.65 * out).clamp(0.0, 1.0);
                        beamAlpha = (dark ? 0.60 : 0.26) * (1 - out * 0.35);
                      }
                      final phase = reduce ? 0.25 : _ambient.value;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: c.elev1),
                          // 1) 远景天际线 + 高架（微视差）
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
                          // 2) 环境光影层：飘云 / 夜景星光与水影、高架投影、头灯光锥、信号灯与受电弓电弧
                          CustomPaint(
                            painter: _SceneAtmospherePainter(
                              trainX: trainX,
                              trainW: trainW,
                              trainH: trainH,
                              deckY: deckY,
                              beamAlpha: beamAlpha,
                              motionSpeed: motionSpeed,
                              phase: phase,
                              isDark: dark,
                              accent: livery.$3,
                            ),
                          ),
                          // 3) 透明底现代上海地铁四编组列车（1/2 号线交替）
                          Positioned(
                            left: trainX,
                            top: deckY - trainH + 1.5,
                            width: trainW,
                            height: trainH,
                            child: Image.asset(
                              livery.$2,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.medium,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                          ),
                          // 4) 柔和融边，确保无缝融入卡片底色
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
                          // 5) 极简涂装与交互提示角标
                          if (!reduce)
                            Positioned(
                              left: 10,
                              top: 8,
                              child: IgnorePointer(
                                child: AnimatedOpacity(
                                  duration: Motion.base,
                                  opacity: _departing ? 0.45 : 0.92,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: ShapeDecoration(
                                      color: (dark ? const Color(0x99161C25) : const Color(0xCCFFFFFF)),
                                      shape: squircle(10) as OutlinedBorder,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(color: livery.$3, shape: BoxShape.circle),
                                        ),
                                        const SizedBox(width: 5),
                                        Text('${livery.$1} · 轻点发车', style: AppText.caption.copyWith(color: c.label2, fontSize: 10.5)),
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
    required this.trainX,
    required this.trainW,
    required this.trainH,
    required this.deckY,
    required this.beamAlpha,
    required this.motionSpeed,
    required this.phase,
    required this.isDark,
    required this.accent,
  });

  final double trainX;
  final double trainW;
  final double trainH;
  final double deckY;
  final double beamAlpha;
  final double motionSpeed;
  final double phase;
  final bool isDark;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pulse = 0.5 + 0.5 * math.sin(phase * math.pi * 4);

    // A) 天空与江面微氛围
    if (!isDark) {
      // 浅色清晨：两朵极轻薄云缓慢飘移
      final cloudPaint = Paint()
        ..color = const Color(0x55FFFFFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      final c1x = ((phase * size.width * 1.35) % (size.width + 140)) - 70;
      final c2x = (((phase + 0.48) * size.width * 1.35) % (size.width + 160)) - 80;
      canvas.drawOval(Rect.fromCenter(center: Offset(c1x, size.height * 0.22), width: 92, height: 18), cloudPaint);
      canvas.drawOval(Rect.fromCenter(center: Offset(c2x, size.height * 0.31), width: 68, height: 14), cloudPaint);
    } else {
      // 深色夜景：微弱星点与江面波光倒影
      final starPaint = Paint();
      const stars = <(double, double, double)>[
        (0.14, 0.18, 0.0),
        (0.28, 0.24, 0.35),
        (0.41, 0.15, 0.7),
        (0.56, 0.22, 0.2),
        (0.73, 0.16, 0.55),
      ];
      for (final s in stars) {
        final twinkle = 0.25 + 0.75 * (0.5 + 0.5 * math.sin((phase + s.$3) * math.pi * 6));
        starPaint.color = const Color(0xFFEAF2FF).withValues(alpha: 0.42 * twinkle);
        canvas.drawCircle(Offset(size.width * s.$1, size.height * s.$2), 1.1, starPaint);
      }
      // 桥下江面柔和暖光倒影
      final shimmerY = deckY + (size.height - deckY) * 0.45;
      final shimmerPaint = Paint()..strokeCap = StrokeCap.round;
      for (var i = 0; i < 4; i++) {
        final rx = size.width * (0.58 + i * 0.09) + math.sin(phase * math.pi * 4 + i) * 3;
        shimmerPaint
          ..color = const Color(0xFFFFD584).withValues(alpha: 0.10 + 0.06 * pulse)
          ..strokeWidth = 1.6;
        canvas.drawLine(Offset(rx - 10, shimmerY + i * 3.0), Offset(rx + 10, shimmerY + i * 3.0), shimmerPaint);
      }
    }

    // B) 列车底部高架接触投影（让车身稳稳落在轨道梁上）
    if (trainX + trainW > -10 && trainX < size.width + 10) {
      final shadowRect = Rect.fromLTWH(trainX + trainW * 0.03, deckY - 1.5, trainW * 0.94, 4.5);
      canvas.drawOval(
        shadowRect,
        Paint()
          ..color = (isDark ? const Color(0x99000000) : const Color(0x381A2433))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    // C) 列车前照灯光锥
    final noseX = trainX + trainW * 0.985;
    final noseY = deckY - trainH * 0.34;
    if (noseX > -20 && noseX < size.width + 20) {
      final beamLen = size.width * (isDark ? 0.25 : 0.14);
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
          ..shader = ui.Gradient.linear(Offset(noseX, noseY), Offset(noseX + beamLen, noseY), [
            warm.withValues(alpha: beamAlpha),
            warm.withValues(alpha: 0),
          ]),
      );
      canvas.drawCircle(
        Offset(noseX, noseY + 0.5),
        isDark ? 5.5 : 3.5,
        Paint()
          ..color = warm.withValues(alpha: (beamAlpha * 1.35).clamp(0.0, 0.92))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // D) 列车运行时的受电弓接触网微弱电弧火花
    if (motionSpeed > 0.25 && ((phase * 30).floor() % 7 == 0)) {
      final pantoX = trainX + trainW * 0.445;
      final pantoY = deckY - trainH * 0.96;
      if (pantoX > 0 && pantoX < size.width) {
        canvas.drawCircle(
          Offset(pantoX, pantoY),
          3.2,
          Paint()
            ..color = const Color(0xFF9BE7FF).withValues(alpha: isDark ? 0.72 : 0.42)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
    }

    // E) 右侧高架信号灯柔和呼吸
    final sigX = size.width * 0.875;
    final sigY = deckY - 10;
    final sigColor = isDark ? const Color(0xFF4ED189) : accent;
    canvas.drawCircle(
      Offset(sigX, sigY),
      3.5 + 2.5 * pulse,
      Paint()..color = sigColor.withValues(alpha: (isDark ? 0.26 : 0.14) * (0.4 + 0.6 * pulse)),
    );
    canvas.drawCircle(Offset(sigX, sigY), 1.8, Paint()..color = sigColor.withValues(alpha: isDark ? 0.9 : 0.72));
  }

  @override
  bool shouldRepaint(_SceneAtmospherePainter old) =>
      old.trainX != trainX || old.phase != phase || old.beamAlpha != beamAlpha || old.isDark != isDark || old.accent != accent;
}

/// 已购次卡时的精简轨道进度条：一列迷你列车随使用进度沿轨道行进。
class MiniMetroRail extends StatelessWidget {
  const MiniMetroRail({super.key, required this.progress, required this.color, this.useGreenLivery = false});
  final double progress;
  final Color color;
  final bool useGreenLivery;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final c = context.c;
    final reduce = context.reduceMotion;
    return Semantics(
      value: '${(p * 100).round()}%',
      child: RepaintBoundary(
        child: SizedBox(
          height: 24,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final trainW = math.min(76.0, w);
              return TweenAnimationBuilder<double>(
                duration: reduce ? Duration.zero : const Duration(milliseconds: 480),
                curve: Curves.easeOutCubic,
                tween: Tween(begin: reduce ? p : 0, end: p),
                child: Image.asset(
                  useGreenLivery ? 'assets/scenes/train_side_green.png' : 'assets/scenes/train_side.png',
                  excludeFromSemantics: true,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => ColoredBox(color: color),
                ),
                builder: (_, value, train) {
                  final left = ((w - trainW) * value).clamp(0.0, w);
                  return Stack(
                    alignment: Alignment.bottomLeft,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 2,
                        height: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: c.elev2, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        bottom: 2,
                        width: w * value,
                        height: 3,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      Positioned(left: left, bottom: 5, width: trainW, height: trainW * 139 / 1040, child: train!),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
