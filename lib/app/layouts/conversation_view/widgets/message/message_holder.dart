import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/sticker_drop_target.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/chat_event/chat_event.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/open_pigeon_view.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_indicators.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_reactions.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_timestamps.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_holder_wrappers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_reactions.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/reply_bubble_section.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/bubble_effects.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_edit_field.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_part_content.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_properties.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_sender.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/select_checkbox.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/slide_to_reply.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/swipe_to_reply_wrapper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/tail_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_line_sliver.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_lines.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/text_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/message_timestamp.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/timestamp_separator.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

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

  @override
  State<StatefulWidget> createState() => _MessageHolderState();
}

class _MessageHolderState extends State<MessageHolder> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  @override
  bool get wantKeepAlive => true;

  MessageState get controller => widget.ms;

  Message get message => controller.message;

  Message? get olderMessage => controller.oldMessage;

  Message? get newerMessage => controller.newMessage;

  // Computed reactive replyTo getter
  Message? get replyTo => message.threadOriginatorGuid == null
      ? null
      : SettingsSvc.settings.repliesToPrevious.value
          ? (service.struct
                  .getPreviousReply(message.threadOriginatorGuid!, message.normalizedThreadPart, message.guid!) ??
              service.struct.getThreadOriginator(message.threadOriginatorGuid!))
          : service.struct.getThreadOriginator(message.threadOriginatorGuid!);

  Chat get chat => widget.cvController.chat;

  MessagesService get service => MessagesSvc(widget.cvController.chat.guid);

  // Computed reactive properties
  bool get showSender =>
      !message.isGroupEvent &&
      (!message.sameSender(olderMessage) ||
          (olderMessage?.isGroupEvent ?? false) ||
          (olderMessage == null || !message.dateCreated!.isWithin(olderMessage!.dateCreated!, minutes: 30)));

  bool get canSwipeToReply =>
      SettingsSvc.settings.enablePrivateAPI.value &&
      SettingsSvc.serverDetails.isMinBigSur &&
      chat.isIMessage &&
      !widget.isReplyThread &&
      !controller.isSending.value &&
      !controller.hasError.value;

  bool get showAvatar => chat.isGroup;

  bool isEditing(int part) =>
      message.isFromMe! &&
      widget.cvController.editing.firstWhereOrNull((e2) => e2.message.guid == message.guid! && e2.part.part == part) !=
          null;

  List<RxDouble> replyOffsets = [];
  List<GlobalKey> keys = [];
  final RxBool tapped = false.obs;

  @override
  void initState() {
    super.initState();
    if (widget.isReplyThread) {
      replyOffsets = List.generate(widget.replyPart != null ? 1 : controller.parts.length, (_) => 0.0.obs);
      keys = List.generate(widget.replyPart != null ? 1 : controller.parts.length, (_) => GlobalKey());
    } else {
      controller.cvController = widget.cvController;
      controller.oldMessage = widget.oldMessage;
      controller.newMessage = widget.newMessage;
      replyOffsets = List.generate(controller.parts.length, (_) => 0.0.obs);
      keys = List.generate(controller.parts.length, (_) => GlobalKey());
    }
  }

  @override
  void didUpdateWidget(MessageHolder old) {
    super.didUpdateWidget(old);
    if (!widget.isReplyThread) {
      controller.oldMessage = widget.oldMessage;
      controller.newMessage = widget.newMessage;
    }
  }

  void completeEdit(String newEdit, int part) async {
    widget.cvController.editing.removeWhere((e2) => e2.message.guid == message.guid! && e2.part.part == part);
    if (newEdit.isNotEmpty && newEdit != controller.parts.firstWhere((element) => element.part == part).text) {
      await service.editMessage(message, part, newEdit);
    }
    widget.cvController.lastFocusedNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    controller.built = true;

    // Cache settings values to avoid repeated observable reads
    final alwaysShowAvatars = SettingsSvc.settings.alwaysShowAvatars.value;
    final avatarScale = SettingsSvc.settings.avatarScale.value;

    /// Layout tree
    /// - Timestamp
    /// - Stack (see code comment)
    ///    - avatar | message row
    ///                - spacing (for avatar) | message column | message timestamp
    ///                                          - message part column
    ///                                             - message sender
    ///                                             - reaction spacing box
    ///                                             - previous edits
    ///                                             - message content row
    ///                                                - text / attachment / chat event / interactive | slide to reply
    ///                                                   |-> stack: stickers & reactions
    ///                                             - message properties
    ///                                          - delivered indicator
    // Item Type 5 indicates a kept audio message, we don't need to show this
    if (message.itemType == 5 && message.subject != null) {
      return const SizedBox.shrink();
    }
    final messageState = controller;
    return MessageStateScope(
      messageState: messageState,
      child: Obx(() {
        // Ensure this Obx always has direct reactive dependencies from MessageState.
        // Some render paths can avoid touching other Rx fields.
        // ignore: unused_local_variable
        final _rxGuard = (controller.isSending.value, controller.hasError.value, controller.parts.length);

        // Read controller.parts reactively so Obx rebuilds when parts change.
        // replyPart is a message-part id, not a list index. A miss must not fall
        // through to the full parts list — that would show the whole message.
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

        // Grow per-part arrays so replyOffsets[index] and keys[index] are
        // always safe to access, even when parts are added after initState.
        while (replyOffsets.length < messageParts.length) {
          replyOffsets.add(0.0.obs);
          keys.add(GlobalKey());
        }

        // Use MessageState observables for proper reactivity
        final isFromMe = controller.message.isFromMe!;
        // The quoted message, shown above the first part on iOS when the row above isn't part of the same thread
        final showReplyPreview = iOS &&
            !widget.isReplyThread &&
            olderMessage != null &&
            message.threadOriginatorGuid != null &&
            message.showUpperMessage(olderMessage!) &&
            replyTo != null &&
            service.getMessageStateIfExists(replyTo!.guid!) != null;
        // Thread lines are painted by the list (ThreadLineSliver); labels the line passes through move out of its way
        final threadLines = iOS && !widget.isReplyThread;
        final metrics = TranscriptMetrics.current;
        final avatarInset =
            metrics.avatarInset(showAvatars: showAvatar || alwaysShowAvatars, avatarScale: avatarScale);
        // Each part's bubble shape, decided once for every clip and effect that draws it
        final bubbleStyles = [
          for (final part in messageParts) BubbleStyle.forPart(controller, part, newer: newerMessage),
        ];
        // Read so a game turn collapses when an update marks it replaced
        controller.associatedMessageType.value;
        if (!widget.isReplyThread && AppSessionTypes.isEarlierTurn(message)) {
          // Hidden, but the next message's time is measured against this one, so it keeps any separator it starts
          if (isFromMe) return Center(child: TimestampSeparator(olderMessage: olderMessage));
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

        // The gap to neighbouring rows is applied by the list (TranscriptSpacing), not here
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // large timestamp between messages
            TimestampSeparator(olderMessage: olderMessage),
            // use stack so avatar can be placed at bottom
            Row(
              children: [
                if (!isFromMe && !message.isGroupEvent) SelectCheckbox(controller: widget.cvController),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                    children: [
                      // message column
                      ...messageParts.mapIndexed((index, e) => Padding(
                            padding: e.isMediaCollection
                                ? EdgeInsets.only(top: metrics.partSpacing, bottom: metrics.collectionBottomSpacing)
                                : EdgeInsets.symmetric(vertical: metrics.partSpacing),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                              children: [
                                // add previous edits if needed
                                if (e.isEdited)
                                  EditHistoryObserver(
                                    part: e,
                                    newerMessage: newerMessage,
                                    showAvatar: showAvatar,
                                    alwaysShowAvatars: alwaysShowAvatars,
                                    avatarScale: avatarScale,
                                  ),
                                if (index == 0 && showReplyPreview)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      left: replyTo!.isFromMe! ? avatarInset : 0,
                                      bottom: threadLines ? metrics.threadPreviewSpace : 0,
                                    ),
                                    child: ThreadLineAnchor(
                                      state: controller,
                                      kind: ThreadLineAnchorKind.preview,
                                      isFromMe: replyTo!.isFromMe!,
                                      child: ReplyBubbleSection(
                                        replyTo: replyTo!,
                                        cvController: widget.cvController,
                                        showAvatar: showAvatar,
                                        alwaysShowAvatars: alwaysShowAvatars,
                                        avatarScale: avatarScale,
                                        isIOS: true,
                                        isFirstPart: true,
                                      ),
                                    ),
                                  ),
                                // show sender, if needed
                                if (chat.isGroup &&
                                    !message.isFromMe! &&
                                    showSender &&
                                    e.part == (messageParts.firstWhereOrNull((e) => !e.isUnsent)?.part))
                                  Padding(
                                    padding: EdgeInsets.only(
                                      left: avatarInset +
                                          (threadLines &&
                                                  ThreadLines.labelInsetAbove(message, olderMessage,
                                                      showsReplyPreview: showReplyPreview)
                                              ? metrics.threadLabelInset
                                              : 0),
                                    ),
                                    child: MessageSender(olderMessage: olderMessage),
                                  ),
                                // add a box to account for height of reactions.
                                // iOS stacks reserve space between the "X Items" label and cards
                                // instead; skip the bubble-level spacer so it doesn't sit above the label.
                                if (!(iOS && e.isMediaCollection)) ReactionSpacing(part: e),
                                if (!iOS &&
                                    index == 0 &&
                                    !widget.isReplyThread &&
                                    olderMessage != null &&
                                    message.threadOriginatorGuid != null &&
                                    replyTo != null &&
                                    service.getMessageStateIfExists(replyTo!.guid!) != null)
                                  ReplyBubbleSection(
                                    replyTo: replyTo!,
                                    cvController: widget.cvController,
                                    showAvatar: showAvatar,
                                    alwaysShowAvatars: alwaysShowAvatars,
                                    avatarScale: avatarScale,
                                    isIOS: false,
                                    isFirstPart: true,
                                  ),
                                Stack(
                                  alignment: Alignment.bottomLeft,
                                  children: [
                                    // avatar, if needed
                                    if (BubbleStyle.endsGroup(controller, e, newer: newerMessage) &&
                                        (showAvatar || SettingsSvc.settings.alwaysShowAvatars.value) &&
                                        !message.isFromMe! &&
                                        !message.isGroupEvent)
                                      Padding(
                                        padding: EdgeInsets.only(left: metrics.avatarLeading),
                                        child: ContactAvatarWidget(
                                          handle: message.handleRelation.target,
                                          size: metrics.avatarSize,
                                          fontSize: context.theme.textTheme.bodyLarge!.fontSize!,
                                          borderThickness: 0.1,
                                        ),
                                      ),
                                    Padding(
                                      padding:
                                          !(message.isGroupEvent || e.isUnsent)
                                              ? EdgeInsets.only(left: avatarInset)
                                              : EdgeInsets.zero,
                                      child: ThreadLineAnchor(
                                        state: controller,
                                        kind: ThreadLineAnchorKind.bubble,
                                        isFromMe: isFromMe,
                                        partIds: e.coveredPartIds,
                                        child: SelectModeWrapper(
                                          cvController: widget.cvController,
                                          tapped: tapped,
                                          child: LayoutBuilder(
                                            builder: (context, constraints) => Align(
                                              alignment:
                                                  message.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  // show group event
                                                  if (message.isGroupEvent || e.isUnsent)
                                                    ChatEvent(
                                                      part: e,
                                                    ),
                                                  if (samsung)
                                                    SamsungTimestampObserver(
                                                      part: e,
                                                      cvController: widget.cvController,
                                                    ),
                                                  // otherwise show content
                                                  if (!message.isGroupEvent && !e.isUnsent)
                                                    Column(
                                                      crossAxisAlignment:
                                                          isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                                      children: [
                                                        // interactive messages may have subjects, so render them here
                                                        // also render the subject for attachments that may have not rendered already
                                                        if ((message.hasApplePayloadData ||
                                                                message.isLegacyUrlPreview ||
                                                                message.isInteractive ||
                                                                (controller.isLeadingMessagePart(e) &&
                                                                    isNullOrEmpty(e.text) &&
                                                                    e.attachments.isNotEmpty)) &&
                                                            !isNullOrEmpty(message.subject))
                                                          Padding(
                                                            padding: const EdgeInsets.only(bottom: 6.0),
                                                            child: ClipPath(
                                                              clipper: TailClipper(bubbleStyles[index].copyWith(
                                                                hasTail: false,
                                                                // The collection grid tightens its top corners
                                                                // against this subject (hasSubjectAbove), so
                                                                // the subject tightens its bottom to match.
                                                                tightenBottom: bubbleStyles[index].tightenBottom ||
                                                                    (!iOS && e.isMediaCollection),
                                                              )),
                                                              child: TextBubble(
                                                                subjectOnly: true,
                                                                message: MessagePart(
                                                                  subject: message.subject,
                                                                  part: e.part,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        Stack(
                                                          alignment:
                                                              isFromMe ? Alignment.centerRight : Alignment.centerLeft,
                                                          fit: StackFit.loose,
                                                          clipBehavior: Clip.none,
                                                          children: [
                                                            // Inner Stack: bubble + reactions, sized by the bubble alone
                                                            // so reactions are always anchored to the bubble edge
                                                            StickerSpace(
                                                              part: e,
                                                              columnWidth: constraints.maxWidth,
                                                              child: Stack(
                                                                alignment: isFromMe
                                                                    ? Alignment.centerRight
                                                                    : Alignment.centerLeft,
                                                                fit: StackFit.loose,
                                                                clipBehavior: Clip.none,
                                                                children: [
                                                                  // actual message content
                                                                  BubbleEffects(
                                                                    part: e.part,
                                                                    globalKey: keys.length > index ? keys[index] : null,
                                                                    style: bubbleStyles[index],
                                                                    messageState: controller,
                                                                    child: MessagePopupHolder(
                                                                      key: keys.length > index ? keys[index] : null,
                                                                      controller: controller,
                                                                      cvController: widget.cvController,
                                                                      part: e,
                                                                      isEditing: isEditing(e.part),
                                                                      enableGestures: !e.isMediaCollection,
                                                                      child: SwipeToReplyWrapper(
                                                                        enabled: canSwipeToReply &&
                                                                            !isEditing(e.part) &&
                                                                            !e.isMediaCollection,
                                                                        partIndex: e.part,
                                                                        replyOffset: replyOffsets[index],
                                                                        cvController: widget.cvController,
                                                                        child: Builder(
                                                                          builder: (_) {
                                                                            final isCollection = e.isMediaCollection;
                                                                            final inner = Stack(
                                                                              alignment: Alignment.centerRight,
                                                                              children: [
                                                                                MessagePartContent(
                                                                                  messagePart: e,
                                                                                  cvController: widget.cvController,
                                                                                  canSwipeToReply: canSwipeToReply,
                                                                                ),
                                                                                if (message.isFromMe!)
                                                                                  Obx(() {
                                                                                    final editStuff = widget
                                                                                        .cvController.editing
                                                                                        .firstWhereOrNull((e2) =>
                                                                                            e2.message.guid ==
                                                                                                message.guid! &&
                                                                                            e2.part.part == e.part);
                                                                                    return AnimatedSize(
                                                                                        duration: const Duration(
                                                                                            milliseconds: 250),
                                                                                        alignment: Alignment.centerRight,
                                                                                        curve: Curves.easeOutBack,
                                                                                        child: editStuff == null
                                                                                            ? const SizedBox.shrink()
                                                                                            : MessageEditField(
                                                                                                part: e.part,
                                                                                                editController:
                                                                                                    editStuff.controller,
                                                                                                cvController:
                                                                                                    widget.cvController,
                                                                                                onComplete: completeEdit,
                                                                                              ));
                                                                                  }),
                                                                              ],
                                                                            );
                                                                            if (isCollection) return inner;
                                                                            return ClipPath(
                                                                              clipper: TailClipper(bubbleStyles[index]),
                                                                              child: inner,
                                                                            );
                                                                          },
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                  StickerObserver(
                                                                    part: e,
                                                                    cvController: widget.cvController,
                                                                    placed: true,
                                                                  ),
                                                                  if (!kIsWeb &&
                                                                      SettingsSvc.getServerDetails().supportsStickers)
                                                                    Positioned.fill(
                                                                      child: StickerDropTarget(
                                                                        message: message,
                                                                        part: e.part,
                                                                        chat: widget.cvController.chat,
                                                                        tailGutter: !e.isMediaCollection,
                                                                      ),
                                                                    ),
                                                                  // Reactions are in the inner Stack so they are always
                                                                  // positioned relative to the bubble, not the sticker.
                                                                  // Collection parts show a reaction per attachment instead
                                                                  // (inside CollectionAttachmentCard), since a tapback can be
                                                                  // associated with just one image/video in the collection.
                                                                  if (!e.isMediaCollection)
                                                                    MessageReactions(
                                                                      part: e,
                                                                      chatGuid: chat.guid,
                                                                    ),
                                                                ],
                                                              ),
                                                            ),
                                                            // Stickers are in the outer Stack so they contribute to
                                                            // the message holder's size but don't affect bubble alignment
                                                            StickerObserver(
                                                              part: e,
                                                              cvController: widget.cvController,
                                                            ),
                                                          ],
                                                        ),
                                                      ],
                                                    ),
                                                  // swipe to reply
                                                  if (canSwipeToReply &&
                                                      !message.isGroupEvent &&
                                                      !e.isUnsent &&
                                                      !widget.isReplyThread &&
                                                      index < replyOffsets.length)
                                                    Obx(() => SlideToReply(
                                                        width: replyOffsets[index].value.abs(),
                                                        isFromMe: message.isFromMe!)),
                                                ].conditionalReverse(message.isFromMe!),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                // message properties (replies, edits, effect)
                                Padding(
                                  padding: EdgeInsets.only(
                                    left: avatarInset +
                                        (threadLines &&
                                                ThreadLines.labelInsetBelow(message, newerMessage,
                                                    part: e, isLastPart: index == messageParts.length - 1)
                                            ? metrics.threadLabelInset
                                            : 0),
                                  ),
                                  child:
                                      MessageProperties(globalKey: keys.length > index ? keys[index] : null, part: e),
                                ),
                              ],
                            ),
                          )),
                      // delivered / read receipt
                      DeliveredIndicatorObserver(
                        tapped: tapped,
                        // Below the last part: in the way only if the run continues to the row below
                        threadLineInset: threadLines &&
                            messageParts.isNotEmpty &&
                            ThreadLines.labelInsetBelow(message, newerMessage,
                                part: messageParts.last, isLastPart: true),
                      ),
                    ],
                  ),
                ),
                if (isFromMe && !message.isGroupEvent) SelectCheckbox(controller: widget.cvController),
                ErrorIndicatorObserver(chat: chat, service: service),
                // slide to view timestamp
                if (iOS) MessageTimestamp(controller: controller, cvController: widget.cvController),
              ],
            ),
          ],
        );
      }),
    );
  }
}

