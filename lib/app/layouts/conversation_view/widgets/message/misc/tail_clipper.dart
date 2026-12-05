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
  });

  final BubbleStyle style;
  final Color color;
  final double? width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width ?? 3;
    canvas.drawPath(style.outline(size), paint);
  }

  @override
  bool shouldRepaint(covariant TailPainter oldDelegate) =>
      style != oldDelegate.style || color != oldDelegate.color || width != oldDelegate.width;
}
