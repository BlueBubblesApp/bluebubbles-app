import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_style.dart';
import 'package:flutter/material.dart';

export 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_style.dart';

/// Clips content to a bubble's shape ([BubbleStyle.outline]).
///
/// [RenderClipPath] keeps the clip until the box's size changes or [shouldReclip] says the style did, so the outline
/// is built once per size.
class TailClipper extends CustomClipper<Path> {
  TailClipper(this.style);

  final BubbleStyle style;

  @override
  Path getClip(Size size) => style.outline(size);

  @override
  bool shouldReclip(covariant TailClipper oldClipper) => style != oldClipper.style;
}

/// Strokes a bubble's outline ([BubbleStyle.outline]), for outlined bubbles.
class TailPainter extends CustomPainter {
  TailPainter({
    required this.style,
    required this.color,
    this.width,
    this.dashed = false,
  });

  final BubbleStyle style;
  final Color color;
  final double? width;

  /// Whether the outline is broken into dashes.
  final bool dashed;

  static const double _dash = 6;
  static const double _gap = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width ?? 3;
    final outline = style.outline(size);
    if (!dashed) {
      canvas.drawPath(outline, paint);
      return;
    }
    for (final contour in outline.computeMetrics()) {
      for (double from = 0; from < contour.length; from += _dash + _gap) {
        canvas.drawPath(contour.extractPath(from, from + _dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant TailPainter oldDelegate) =>
      style != oldDelegate.style ||
      color != oldDelegate.color ||
      width != oldDelegate.width ||
      dashed != oldDelegate.dashed;
}
