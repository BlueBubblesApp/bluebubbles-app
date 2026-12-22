import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/open_pigeon_view.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_part_row.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/timestamp_separator.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// A whole message: its parts' [MessagePartRow]s stacked, for lists that show one row per message (the reply thread
/// view, the conversation peek). The conversation list renders part rows directly, and uses this only for messages
/// that draw as one piece ([drawsWhole]).
class MessageHolder extends StatefulWidget {
  MessageHolder({
    super.key,
    required this.cvController,
    this.oldMessage,
    this.newMessage,
    required this.message,
    this.isReplyThread = false,
    this.replyPart,
  }) : ms = MessagesSvc(cvController.chat.guid).getOrCreateState(message);

  final MessageState ms;
  final Message message;
  final Message? oldMessage;
  final Message? newMessage;
  final ConversationViewController cvController;
  final bool isReplyThread;
  final int? replyPart;

  /// Whether [message] draws as one piece rather than a row per part: a kept audio message (drawn as nothing) or an
  /// app turn a later one replaced (a game turn collapsed to one line, an earlier poll state hidden).
  static bool drawsWhole(Message message) =>
      (message.itemType == 5 && message.subject != null) || AppSessionTypes.isEarlierTurn(message);

  @override
  State<StatefulWidget> createState() => _MessageHolderState();
}

class _MessageHolderState extends State<MessageHolder> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  @override
  bool get wantKeepAlive => true;

  MessageState get controller => widget.ms;

  Message get message => controller.message;

  Message? get olderMessage => controller.oldMessage;

  @override
  void initState() {
    super.initState();
    controller.built = true;
    _syncNeighbours();
  }

  @override
  void didUpdateWidget(MessageHolder old) {
    super.didUpdateWidget(old);
    if (old.ms != widget.ms) controller.built = true;
    _syncNeighbours();
  }

  void _syncNeighbours() {
    if (widget.isReplyThread) return;
    controller.cvController = widget.cvController;
    controller.oldMessage = widget.oldMessage;
    controller.newMessage = widget.newMessage;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    // Item Type 5 indicates a kept audio message, we don't need to show this
    if (message.itemType == 5 && message.subject != null) {
      return const SizedBox.shrink();
    }
    return MessageStateScope(
      messageState: controller,
      child: Obx(() {
        // Read so a game turn collapses when an update marks it replaced
        controller.associatedMessageType.value;
        if (!widget.isReplyThread && AppSessionTypes.isEarlierTurn(message)) return _earlierTurn(context);

        // replyPart is a message-part id, not a list index. A miss must not fall through to the full parts list —
        // that would show the whole message.
        final targetingPart = widget.isReplyThread && widget.replyPart != null;
        final matchedPart = targetingPart ? controller.partById(widget.replyPart!) : null;
        // displayParts is memoized, so collection parts keep their identity across rebuilds of this Obx.
        final messageParts = targetingPart
            ? MessagePart.collapseMediaCollections([
                if (matchedPart != null)
                  matchedPart
                else
                  MessagePart(
                    part: widget.replyPart!,
                    text: "This message is no longer available",
                  ),
              ])
            : controller.displayParts;
        if (messageParts.isEmpty) return TimestampSeparator(olderMessage: olderMessage);

        // The gap to neighbouring rows is applied by the list (TranscriptSpacing), not here
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final part in messageParts)
              MessagePartRow(
                key: ValueKey(part.part),
                cvController: widget.cvController,
                message: widget.message,
                partId: part.part,
                oldMessage: widget.oldMessage,
                newMessage: widget.newMessage,
                isReplyThread: widget.isReplyThread,
                parts: targetingPart ? messageParts : null,
              ),
          ],
        );
      }),
    );
  }

  /// An app turn a later one replaced: a received game turn shrinks to one line, and the rest (sent turns, earlier
  /// states of a poll, whose newest state draws the whole poll further down) are hidden.
  Widget _earlierTurn(BuildContext context) {
    final metrics = TranscriptMetrics.current;
    final avatarInset = metrics.avatarInset(
      showAvatars: widget.cvController.chat.isGroup || SettingsSvc.settings.alwaysShowAvatars.value,
      avatarScale: SettingsSvc.settings.avatarScale.value,
    );
    // Hidden, but the next message's time is measured against this one, so it keeps any separator it starts
    if (message.isFromMe! || !AppSessionTypes.isGame(message)) {
      return Center(child: TimestampSeparator(olderMessage: olderMessage));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(child: TimestampSeparator(olderMessage: olderMessage)),
        Padding(
          padding: EdgeInsets.only(left: avatarInset + metrics.labelInset),
          child: OpenPigeonEarlierTurn(
            data: message.payloadData?.appData?.firstOrNull,
            onTap: OpenPigeon.offered ? () => openOpenPigeonGame(context, message, widget.cvController.chat) : null,
          ),
        ),
      ],
    );
  }
}
