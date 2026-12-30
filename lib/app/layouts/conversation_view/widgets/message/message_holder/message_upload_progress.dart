import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The bar under a sent message while its attachments upload, tucked in beside the bubble's tail like native Messages.
///
/// iOS skin only: Material and Samsung show a ring on the attachment instead (`UploadProgressContent`). There's one bar
/// per message, however many attachments it has.
class MessageUploadProgress extends StatelessWidget {
  const MessageUploadProgress({super.key});

  static const double _width = 48;
  static const double _height = 5;

  /// Space between the bubble and the bar.
  static const double _gap = 4;

  /// Space between the bubble's edge and the bar's end, which keeps it clear of the tail.
  static const double _edgeInset = 6;

  @override
  Widget build(BuildContext context) {
    final state = MessageStateScope.of(context);
    // The bubble above builds during layout, and an attachment in it can move to uploading as it does. Building this
    // during layout too puts it after the bubble, so that change never marks it dirty in the middle of a build.
    return LayoutBuilder(
      builder: (context, _) => AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        alignment: Alignment.topRight,
        child: Obx(() {
          final progress = state.uploadProgress;
          if (progress == null) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(top: _gap, right: TranscriptMetrics.current.tailGutter + _edgeInset),
            child: SizedBox(
              width: _width,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: progress),
                duration: const Duration(milliseconds: 200),
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: _height,
                  borderRadius: BorderRadius.circular(_height / 2),
                  color: BubbleFill.sentColor(context, iMessage: state.message.chat.target?.isIMessage ?? true),
                  backgroundColor: BubbleFill.receivedColor(context),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
