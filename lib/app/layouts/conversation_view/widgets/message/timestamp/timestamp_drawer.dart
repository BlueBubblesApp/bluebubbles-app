import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Shows a message row's time while the list is dragged sideways (iOS skin), like native Messages' transcript drawer.
///
/// Sent rows ([slides]) slide aside to make room for the label; received rows stay put and the label comes in over the
/// list's trailing edge. Either way the row moves by a translation and the label fades through its text colour, so a
/// drag repaints rows without laying them out again; native likewise only sets the drawer label's frame and alpha
/// (`-[CKTranscriptMessageContentCell layoutSubviewsForDrawer]`). The label is in the tree only while the drawer is
/// open, and its text is formatted by the row, not per frame.
class TimestampDrawer extends StatelessWidget {
  const TimestampDrawer({super.key, required this.reveal, required this.slides, this.time, required this.child});

  /// How far the drawer is pulled, from 0 to [TranscriptMetrics.timestampDrawerWidth].
  final Animation<double> reveal;

  /// The row slides aside with the drawer (a sent message, on the side the drag pulls from). Otherwise only the label
  /// moves.
  final bool slides;

  /// The drawer's label ([labelFor]), or null for a row that only slides along (a message's other parts).
  final String? time;

  final Widget child;

  /// The label for a message sent at [date]: the time, with the date above it when it isn't today.
  static String labelFor(DateTime? date) {
    final time = buildTime(date);
    final day = buildDate(date);
    return day == time ? "   $time" : "   $day\n   ${time.toLowerCase()}";
  }

  @override
  Widget build(BuildContext context) {
    final width = TranscriptMetrics.current.timestampDrawerWidth;
    final style = context.theme.textTheme.labelSmall!
        .copyWith(color: context.theme.colorScheme.outline, fontWeight: FontWeight.normal);
    final color = style.color!;
    return AnimatedBuilder(
      animation: reveal,
      child: child,
      builder: (context, child) {
        final x = reveal.value;
        return Transform.translate(
          offset: Offset(slides ? -x : 0, 0),
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.passthrough,
            children: [
              child!,
              if (time != null && x > 0)
                Positioned(
                  top: 0,
                  bottom: 0,
                  // The label's leading edge is x in from the row's trailing edge either way
                  right: slides ? -width : x - width,
                  width: width,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      time!,
                      style: style.copyWith(color: color.withValues(alpha: color.a * (x / width).clamp(0.0, 1.0))),
                      overflow: TextOverflow.visible,
                      softWrap: false,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
