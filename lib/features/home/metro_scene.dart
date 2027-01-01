import 'package:flutter/widgets.dart';

import '../../design/tokens.dart';

/// 首次录入前，一列车驶过陆家嘴，减弱动态效果时直接停靠。
class MetroScene extends StatelessWidget {
  const MetroScene({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.c;
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 1750),
        curve: const Interval(.06, 1, curve: Curves.easeOutCubic),
        builder: (_, t, _) => CustomPaint(size: const Size(double.infinity, 112), painter: _Viaduct(colors, t)),
      ),
    );
  }
}

class _Viaduct extends CustomPainter {
  _Viaduct(this.c, this.t);
  final AppColors c;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = c.accentText;
    final paint = Paint()..strokeCap = StrokeCap.round;
    void box(double x, double y, double w, double h, Color color, [double r = 0]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), paint..color = color);
    }

    void line(double x, double y, double a, double b, Color color, double w) {
      canvas.drawLine(
        Offset(x, y),
        Offset(a, b),
        paint
          ..color = color
          ..strokeWidth = w,
      );
    }

    final w = size.width;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(w - 146, 0);
    final far = Color.alphaBlend(ink.withValues(alpha: .12), c.elev1);
    final near = Color.alphaBlend(ink.withValues(alpha: .26), c.elev1);
    canvas.drawCircle(const Offset(87, 57), 49, paint..color = c.accentSoft);
    for (var i = -12; i < 10; i++) {
      final h = 15.0 + ((i * 17) % 27);
      box(i * 17.0, 95 - h, 14, h, far, 2);
    }
    // 东方明珠、环球金融中心、上海中心。
    line(26, 14, 26, 87, near, 2);
    for (final dx in [-1, 1]) {
      line(26 + dx * 2, 44, 26 + dx * 2, 73, near, 2);
      line(26, 68, 26 + dx * 12, 94, near, 3);
    }
    for (final (y, r) in [(29.0, 2.5), (43.0, 6.0), (68.0, 10.0)]) {
      canvas.drawCircle(Offset(26, y), r, paint..color = near);
    }
    box(69, 30, 15, 65, near, 1);
    box(72, 33, 9, 7, c.elev1, 1);
    final tower = Path()
      ..moveTo(91, 95)
      ..quadraticBezierTo(99, 60, 94, 11)
      ..lineTo(105, 7)
      ..quadraticBezierTo(118, 50, 114, 95)
      ..close();
    canvas.drawPath(tower, paint..color = near);
    line(96, 20, 110, 79, far, 1.5);
    canvas.restore();

    for (var x = 17.0; x < w; x += 66) {
      box(x, 98, 6, 14, near);
      box(x - 4, 98, 14, 5, near, 2);
    }
    box(0, 94, w, 5, near, 2);
    box(0, 94, w, 1.5, ink);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(-10 + (w * .64 + 10) * t, 0);
    for (var i = 0; i < 4; i++) {
      final x = -52.0 - i * 54;
      box(x + 6, 89, 40, 4, c.label2, 2);
      box(x, 69, 52, 22, ink, 5);
      box(x + 1, 71, 50, 18, c.elev1, 4);
      box(x, 82, 52, 4, ink);
      for (var j = 0; j < 4; j++) {
        box(x + 4 + j * 11, 74, 9, 6, c.label, 1.5);
      }
      if (i == 0) {
        box(-9, 73, 9, 8, c.label, 2);
        box(-6, 84, 5, 2, c.elev1, 1);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Viaduct old) => old.t != t || old.c != c;
}
