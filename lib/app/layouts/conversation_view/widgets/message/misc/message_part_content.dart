import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/attachment_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/collection_group_collage.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/collection_group_grid.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/collection_group_stack.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/interactive_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/url_preview.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/text_bubble.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';

/// Renders the appropriate content widget based on message type
/// Extracted from MessageHolder to reduce nesting and improve readability
class MessagePartContent extends StatelessWidget {
  /// Author-side inset matching single attachments / [TailClipper].
  static const double _collectionEdgeInset = 10.0;

  const MessagePartContent({
    super.key,
    required this.messagePart,
    required this.cvController,
    this.canSwipeToReply = false,
  });

  final MessagePart messagePart;
  final ConversationViewController cvController;

  /// Passed through to collage for per-card swipe-to-reply (stack has no swipe).
  final bool canSwipeToReply;

  /// Apple's URL payload for [message], when it has one.
  static UrlPreviewData? payloadUrlDataOf(Message message) {
    final data = message.payloadData;
    if (data == null || data.type != PayloadType.url) return null;
    final urlData = data.urlData;
    return (urlData != null && urlData.isNotEmpty) ? urlData.first : null;
  }

  /// Whether a payload URL message's non-bare text should render its text and
  /// payload preview together in one bubble instead of replacing the bubble
  /// with the card alone.
  static bool embedsPayloadTextPreview(Message message, MessagePart part) {
    if (part.shouldRedact || part.isBareUrl || isNullOrEmpty(part.text)) return false;
    if (payloadUrlDataOf(message) == null) return false;
    if (part.attachments.isNotEmpty && !part.hasInlineAttachments) return false;
    final partUrl = part.url;
    final messageUrl = message.url;
    return partUrl != null && (messageUrl == null || partUrl == messageUrl);
  }

  @override
  Widget build(BuildContext context) {
    final message = MessageStateScope.messageOf(context);
    final isInteractiveMessage =
        message.hasApplePayloadData || message.isLegacyUrlPreview || message.isInteractive;
    final partUrl = messagePart.url;
    final messageUrl = message.url;
    // One metadata cache slot per message: only the message's first URL gets a
    // preview. Redacted text must never leak the link through a preview.
    final previewsMessageUrl = partUrl != null && (messageUrl == null || partUrl == messageUrl);
    final showTextPreview = !messagePart.shouldRedact && previewsMessageUrl;
    final payloadUrlData = payloadUrlDataOf(message);
    final parts = MessageStateScope.of(context).parts;
    final firstPart = parts.isEmpty ? messagePart.part : parts.map((p) => p.part).reduce((a, b) => a < b ? a : b);
    final isFirstPart = messagePart.part == firstPart;
    final embedPayloadPreview = isInteractiveMessage &&
        isFirstPart &&
        payloadUrlData != null &&
        embedsPayloadTextPreview(message, messagePart);

    // Interactive messages (URL previews, GamePigeon, etc.)
    if (isInteractiveMessage && !embedPayloadPreview) {
      // These checks are message-level, not part-level, but Apple's attributedBody
      // can split a single interactive balloon (e.g. a Photos share with its
      // underlying attachment) across multiple MessageParts. InteractiveHolder
      // already renders everything from message-level payloadData, so only the
      // first part should render it - other parts would otherwise duplicate the
      // widget (or, for an attachment part, risk falling through to
      // AttachmentHolder and auto-downloading media the interactive widget
      // intentionally avoids downloading).
      if (!isFirstPart) {
        return const SizedBox.shrink();
      }
      return InteractiveHolder(
        message: messagePart,
      );
    }

    if (showTextPreview && messagePart.isBareUrl) {
      return InteractiveHolder(
        message: messagePart,
      );
    }

    // Text-only messages
    if ((messagePart.attachments.isEmpty || messagePart.hasInlineAttachments) &&
        (messagePart.text != null || messagePart.subject != null)) {
      final footerUrl = showTextPreview && !messagePart.isBareUrl ? partUrl : null;
      final footerData = embedPayloadPreview
          ? payloadUrlData
          : (footerUrl == null ? null : UrlPreviewData(originalUrl: footerUrl, url: footerUrl));
      return TextBubble(
        message: messagePart,
        footer: footerData == null
            ? null
            : Padding(
                padding: EdgeInsets.only(
                  top: 8,
                  left: message.isFromMe == true ? 0 : 10,
                  right: message.isFromMe == true ? 10 : 0,
                ),
                child: UrlPreview(
                  key: ValueKey<Object?>(embedPayloadPreview ? footerData : footerUrl),
                  data: footerData,
                  embedded: true,
                ),
              ),
      );
    }

    // Messages with attachments
    if (messagePart.attachments.isNotEmpty) {
      if (messagePart.isMediaCollection) {
        final layout = resolveMediaCollectionLayout(messagePart.attachments.length);
        final Widget collection = switch (layout) {
          MediaCollectionLayout.collage => CollectionGroupCollage(
              messagePart: messagePart,
              cvController: cvController,
              canSwipeToReply: canSwipeToReply,
            ),
          MediaCollectionLayout.stack => CollectionGroupStack(
              messagePart: messagePart,
              cvController: cvController,
            ),
          MediaCollectionLayout.grid || MediaCollectionLayout.skinDefault => CollectionGroupGrid(
              messagePart: messagePart,
              cvController: cvController,
            ),
        };
        final isFromMe = message.isFromMe == true;
        return Padding(
          padding: EdgeInsets.only(
            left: isFromMe ? 0 : _collectionEdgeInset,
            right: isFromMe ? _collectionEdgeInset : 0,
          ),
          child: collection,
        );
      }
      return AttachmentHolder(
        message: messagePart,
      );
    }

    // Empty/unsupported message
    return const SizedBox.shrink();
  }
}
