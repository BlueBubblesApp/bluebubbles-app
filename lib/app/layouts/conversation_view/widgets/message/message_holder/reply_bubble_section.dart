import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Extracted widget for reply bubble section
/// Displays the message being replied to, with appropriate styling based on platform
class ReplyBubbleSection extends StatelessWidget {
  const ReplyBubbleSection({
    super.key,
    required this.replyTo,
    required this.cvController,
    required this.showAvatar,
    required this.alwaysShowAvatars,
    required this.avatarScale,
    required this.isIOS,
    required this.isFirstPart,
  });

  final Message replyTo;
  final ConversationViewController cvController;
  final bool showAvatar;
  final bool alwaysShowAvatars;
  final double avatarScale;
  final bool isIOS;
  final bool isFirstPart;

  @override
  Widget build(BuildContext context) {
    final chat = ChatStateScope.chatOf(context);
    final message = MessageStateScope.messageOf(context);
    final part = replyTo.guid == message.threadOriginatorGuid ? message.normalizedThreadPart : 0;
    final showReplyAvatar = (chat.isGroup || alwaysShowAvatars || !isIOS) && !replyTo.isFromMe!;

    // Provide the replyTo message's state so ReplyBubble displays the original
    // message content rather than the current (reply) message's content.
    final replyToState = MessagesSvc(cvController.chat.guid).getOrCreateState(replyTo);

    Widget replyBubble = MessageStateScope(
      messageState: replyToState,
      child: ReplyBubble(
        // A different quoted message is a different preview: nothing inside should carry over
        key: ValueKey(replyTo.guid),
        part: part,
        showAvatar: showReplyAvatar,
        cvController: cvController,
      ),
    );

    if (isIOS) {
      // iOS style - integrated with message bubble
      // Note: Padding is handled by the parent MessageHolder, not here
      return Container(
        width: double.infinity,
        alignment: replyTo.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
        child: replyBubble,
      );
    } else {
      // Android/Material style - separate decorative box
      final hasBackground = ChatStateScope.maybeOf(context)?.hasCustomWallpaper ?? false;
      final metrics = TranscriptMetrics.current;
      return Padding(
        // Lines up with the bubble: past the avatar column and the tail gutter
        padding: EdgeInsets.symmetric(horizontal: metrics.tailGutter).add(EdgeInsets.only(
            left: metrics.avatarInset(showAvatars: showAvatar || alwaysShowAvatars, avatarScale: avatarScale),
            bottom: 6)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(25),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              color: hasBackground ? context.theme.colorScheme.surfaceContainerHighest : null,
              border: Border.fromBorderSide(BorderSide(color: context.theme.colorScheme.surfaceContainerHighest)),
            ),
            child: replyBubble,
          ),
        ),
      );
    }
  }
}
