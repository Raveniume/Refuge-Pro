import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

/// Paints a capsule with a one-device-pixel coverage ramp. Some GLES
/// surfaces rasterize rounded geometry without multisampling.
class ControlCapsule extends StatelessWidget {
  const ControlCapsule(this.color, {super.key, this.shadow});
  final Color color;
  final BoxShadow? shadow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CapsulePainter(
      color,
      MediaQuery.devicePixelRatioOf(context),
      shadow,
    ),
    child: const SizedBox.expand(),
  );
}

class _CapsulePainter extends CustomPainter {
  const _CapsulePainter(this.color, this.pixelRatio, this.shadow);
  final Color color;
  final double pixelRatio;
  final BoxShadow? shadow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (shadow case final shade?) {
      final pill = RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(size.shortestSide / 2),
      );
      canvas.drawRRect(pill.shift(shade.offset), shade.toPaint());
    }
    canvas.save();
    if (size.width < size.height) {
      canvas.translate(size.width, 0);
      canvas.rotate(math.pi / 2);
    }
    final width = size.longestSide, height = size.shortestSide;
    final r = height / 2;
    final fringe = math.min(r, 1 / pixelRatio);
    final clear = color.withValues(alpha: 0);
    final paint = Paint()..isAntiAlias = false;
    final endStops = [0.0, 1 - fringe / r, 1.0];
    final endColors = [color, color, clear];
    for (final (center, left, right) in [
      (r, 0.0, r),
      (width - r, width - r, width),
    ]) {
      paint.shader = ui.Gradient.radial(
        Offset(center, r),
        r,
        endColors,
        endStops,
      );
      canvas.drawRect(Rect.fromLTRB(left, 0, right, height), paint);
    }
    if (width > height) {
      paint.shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, height),
        [clear, color, color, clear],
        [0, fringe / height, 1 - fringe / height, 1],
      );
      canvas.drawRect(Rect.fromLTRB(r, 0, width - r, height), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CapsulePainter old) =>
      color != old.color ||
      pixelRatio != old.pixelRatio ||
      shadow != old.shadow;
}
