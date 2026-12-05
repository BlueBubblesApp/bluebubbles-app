import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/attachment_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/interactive_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/tail_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_thread_popup.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ReplyBubble extends StatefulWidget {
  /// Space around the iOS quoted preview's bubble inside its box. Thread lines end at the bubble, not the box.
  static const double iosPreviewPadding = 10;

  const ReplyBubble({
    super.key,
    required this.part,
    required this.showAvatar,
    required this.cvController,
  });

  final int part;
  final bool showAvatar;
  final ConversationViewController cvController;

  @override
  State<StatefulWidget> createState() => _ReplyBubbleState();
}

class _ReplyBubbleState extends State<ReplyBubble> with ThemeHelpers {
  late MessageState _ms;
  MessageState get controller => _ms;

  /// Resolves [widget.part] as a message-part id. Null when the part is missing —
  /// never substitutes another part.
  MessagePart? get part => controller.partById(widget.part);
  Message get message => controller.message;

  /// The quoted message can change under a row (the preview switches to the previous reply once a sent reply is
  /// confirmed), so follow the scope rather than reading it once.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ms = MessageStateScope.of(context);
  }

  void _openReplyThread(BuildContext context, String chatGuid, MessagePart? part) {
    if (part == null) return;
    showReplyThread(context, message, part, MessagesSvc(chatGuid), widget.cvController);
  }

  /// The colour of a received quoted bubble. Reads the sender's contact colour, so call it inside an Obx.
  Color getBubbleColor() => BubbleFill.receivedColorOf(context, controller);

  /// Material preview text for [part], redacted the same way as the composer's reply preview (ReplyHolder).
  /// Reads redaction settings, so call it inside an Obx.
  String _previewText(MessagePart? part) {
    if (part == null) return "Failed to parse thread parts!";
    // A Genmoji sits inside the text, so the part reads as that text
    final inline = part.hasInlineAttachments;
    final previewMessage = Message(
      text: inline ? withoutInlineAttachments(part.text!) : part.text,
      subject: part.subject,
      hasAttachments: !inline && part.attachments.isNotEmpty,
    )
      ..dbAttachments.addAll(inline ? const <Attachment>[] : part.attachments)
      ..mergeWith(message);
    final redacted = SettingsSvc.settings.redactedMode.value;
    return previewMessage.getNotificationText(
      hideContactInfo: redacted && SettingsSvc.settings.hideContactInfo.value,
      hideMessageContent: redacted && SettingsSvc.settings.hideMessageContent.value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatGuid = widget.cvController.chat.guid;
    final hasBackground = ChatStateScope.maybeOf(context)?.hasCustomWallpaper ?? false;
    final resolvedPart = part;
    if (!iOS) {
      return MouseRegion(
        cursor: MouseCursor.defer,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: TranscriptMetrics.current.maxBubbleWidth(context) - 30,
            minHeight: 30,
          ),
          child: GestureDetector(
            onTap: () => _openReplyThread(context, chatGuid, resolvedPart),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 15),
              decoration: hasBackground
                  ? BoxDecoration(
                      color: context.theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    )
                  : null,
              // Obx: redacted-mode toggles and sender-name changes update the preview in place.
              child: Obx(() => Text.rich(
                    TextSpan(children: [
                      TextSpan(
                        text: controller.senderDisplayName,
                        style: context.textTheme.bodyMedium!
                            .copyWith(fontWeight: FontWeight.w400, color: context.theme.colorScheme.outline),
                      ),
                      const TextSpan(text: "\n"),
                      TextSpan(
                        text: _previewText(resolvedPart),
                        style: context.textTheme.bodyMedium!.apply(fontSizeFactor: 1.15),
                      ),
                    ]),
                    style: context.textTheme.labelLarge!.copyWith(color: context.theme.colorScheme.onSurface),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )),
            ),
          ),
        ),
      );
    }

    final iOSContent = Padding(
      padding: const EdgeInsets.all(ReplyBubble.iosPreviewPadding),
      child: SizeTransition(
        sizeFactor: const AlwaysStoppedAnimation<double>(0.8),
        axisAlignment: 0,
        child: Align(
          alignment: message.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
          child: Transform.scale(
            scale: 0.8,
            alignment: message.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
            child: MouseRegion(
              cursor: MouseCursor.defer,
              child: GestureDetector(
                onTap: () => _openReplyThread(context, chatGuid, resolvedPart),
                behavior: HitTestBehavior.opaque,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (widget.showAvatar)
                        ContactAvatarWidget(
                          handle: message.handleRelation.target,
                          size: 30,
                          fontSize: context.theme.textTheme.bodyLarge!.fontSize!,
                          borderThickness: 0.1,
                        ),
                      ClipPath(
                        clipper: TailClipper(BubbleStyle.current(isFromMe: message.isFromMe!, hasTail: true)),
                        child: resolvedPart == null
                            ? Container(
                                color: hasBackground
                                    ? context.theme.colorScheme.errorContainer.withValues(alpha: 0.4)
                                    : null,
                                constraints: BoxConstraints(
                                  maxWidth: TranscriptMetrics.current.maxBubbleWidth(context) - 30,
                                  minHeight: 30,
                                ),
                                child: CustomPaint(
                                  painter: TailPainter(
                                    style: BubbleStyle.current(isFromMe: message.isFromMe!, hasTail: true),
                                    color: context.theme.colorScheme.errorContainer,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 15).add(
                                        EdgeInsets.only(
                                            left: message.isFromMe! ? 0 : 10, right: message.isFromMe! ? 10 : 0)),
                                    child: Text(
                                      "Failed to parse thread parts!",
                                      style: (context.theme.extensions[BubbleText] as BubbleText).bubbleText.apply(
                                            color: context.theme.colorScheme.onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ),
                              )
                            : message.hasApplePayloadData || message.isLegacyUrlPreview || message.isInteractive
                                ? ConstrainedBox(
                                    constraints: const BoxConstraints(maxHeight: 100),
                                    child: ReplyScope(
                                      child: InteractiveHolder(
                                        message: resolvedPart,
                                      ),
                                    ),
                                  )
                                : resolvedPart.attachments.isEmpty || resolvedPart.hasInlineAttachments
                                    ? Container(
                                        color: hasBackground
                                            ? (message.isFromMe! ? context.theme.colorScheme.primary : getBubbleColor())
                                                .withValues(alpha: 0.4)
                                            : null,
                                        constraints: BoxConstraints(
                                          maxWidth:
                                              TranscriptMetrics.current.maxBubbleWidth(context) - 30,
                                          minHeight: 30,
                                        ),
                                        child: CustomPaint(
                                          painter: TailPainter(
                                            style: BubbleStyle.current(isFromMe: message.isFromMe!, hasTail: true),
                                            color:
                                                message.isFromMe! ? context.theme.colorScheme.primary : getBubbleColor(),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 15).add(
                                                EdgeInsets.only(
                                                    left: message.isFromMe! ? 0 : 10,
                                                    right: message.isFromMe! ? 10 : 0)),
                                            child: FutureBuilder<List<InlineSpan>>(
                                                future: buildEnrichedMessageSpans(
                                                  context,
                                                  resolvedPart,
                                                  message,
                                                  colorOverride: (message.isFromMe!
                                                          ? context.theme.colorScheme.primary
                                                          : getBubbleColor())
                                                      .themeLightenOrDarken(context, hasBackground ? 70 : 30),
                                                ),
                                                initialData: buildMessageSpans(
                                                  context,
                                                  resolvedPart,
                                                  message,
                                                  colorOverride: (message.isFromMe!
                                                          ? context.theme.colorScheme.primary
                                                          : getBubbleColor())
                                                      .themeLightenOrDarken(context, hasBackground ? 70 : 30),
                                                ),
                                                builder: (context, snapshot) {
                                                  if (snapshot.data != null) {
                                                    return RichText(
                                                      text: TextSpan(
                                                        children: snapshot.data!,
                                                      ),
                                                    );
                                                  }
                                                  return const SizedBox.shrink();
                                                }),
                                          ),
                                        ),
                                      )
                                    : ConstrainedBox(
                                        constraints: const BoxConstraints(maxHeight: 100),
                                        child: ReplyScope(
                                          child: AttachmentHolder(
                                            message: resolvedPart,
                                          ),
                                        ),
                                      ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return hasBackground ? iOSContent : Opacity(opacity: 0.6, child: iOSContent);
  }
}

class ReplyScope extends InheritedWidget {
  const ReplyScope({
    super.key,
    required super.child,
  });

  static ReplyScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ReplyScope>();
  }

  static ReplyScope of(BuildContext context) {
    final ReplyScope? result = maybeOf(context);
    assert(result != null, 'No ReplyScope found in context');
    return result!;
  }

  @override
  bool updateShouldNotify(ReplyScope oldWidget) => true;
}
