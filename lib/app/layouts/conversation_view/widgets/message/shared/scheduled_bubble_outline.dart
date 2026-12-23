import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/tail_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Draws the dashed edge of a Send Later message's bubble over [child], as Messages does, until it's sent. The light
/// fill that goes with it is [BubbleFill]'s.
class ScheduledBubbleOutline extends StatelessWidget {
  const ScheduledBubbleOutline({super.key, required this.style, required this.child});

  /// Soft enough not to compete with the text.
  static const double _opacity = 0.6;

  final BubbleStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = MessageStateScope.of(context);
    return Obx(() {
      final color = BubbleFill.scheduledOutline(context, state);
      // Always the same widget, so the bubble keeps its state when the message is sent
      return CustomPaint(
        foregroundPainter: color == null || state.message.isBigEmoji
            ? null
            : TailPainter(
                style: style,
                color: color.withValues(alpha: _opacity),
                dashed: true,
              ),
        child: child,
      );
    });
  }
}
