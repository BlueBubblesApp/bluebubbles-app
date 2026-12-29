import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/scheduled_bubble_outline.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/collection_download_button.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/sticker_drop_target.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/chat_event/chat_event.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder.dart';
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
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_action_rules.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_hover_bar.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_line_sliver.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_lines.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/text_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/timestamp_drawer.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/timestamp_separator.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// One displayed part of a message (a text bubble, an attachment, a media collection, an app balloon): the unit the
/// message list virtualizes and animates, like a native Messages balloon chat item.
///
/// A message's pieces that aren't a bubble ride on its rows: the date separator above the first part, the delivered
/// label below the last. Pieces that sit beside the whole message (select checkbox, error button, slide-to-view
/// timestamp) are drawn on the last part; the other parts keep the same room for them, invisible, so every part
/// shifts together.
///
/// The conversation list renders one of these per row. [MessageHolder] stacks them for lists that show whole
/// messages (the reply thread view, the conversation peek).
class MessagePartRow extends StatefulWidget {
  MessagePartRow({
    super.key,
    required this.cvController,
    required this.message,
    required this.partId,
    this.oldMessage,
    this.newMessage,
    this.isReplyThread = false,
    this.parts,
    this.expectedPartIds,
    this.onPartsChanged,
  }) : ms = MessagesSvc(cvController.chat.guid).getOrCreateState(message);

  final MessageState ms;
  final Message message;

  /// The displayed part's id ([MessagePart.part]; a collection's first id).
  final int partId;
  final Message? oldMessage;
  final Message? newMessage;
  final ConversationViewController cvController;
  final bool isReplyThread;

  /// The parts the message shows, when not its [MessageState.displayParts] (the reply thread view's targeted part).
  final List<MessagePart>? parts;

  /// The message's displayed part ids the list made rows for. When they no longer match (a part added, removed or
  /// merged into a collection outside an update the list hears about), [onPartsChanged] asks it to redo them.
  final List<int>? expectedPartIds;
  final VoidCallback? onPartsChanged;

  @override
  State<MessagePartRow> createState() => _MessagePartRowState();
}

class _MessagePartRowState extends State<MessagePartRow> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  @override
  bool get wantKeepAlive => true;

  MessageState get controller => widget.ms;

  Message get message => controller.message;

  Message? get olderMessage => controller.oldMessage;

  Message? get newerMessage => controller.newMessage;

  Message? get replyTo => message.threadOriginatorGuid == null
      ? null
      : SettingsSvc.settings.repliesToPrevious.value
          ? (service.struct
                  .getPreviousReply(message.threadOriginatorGuid!, message.normalizedThreadPart, message) ??
              service.struct.getThreadOriginator(message.threadOriginatorGuid!))
          : service.struct.getThreadOriginator(message.threadOriginatorGuid!);

  Chat get chat => widget.cvController.chat;

  MessagesService get service => MessagesSvc(widget.cvController.chat.guid);

  bool get showSender =>
      !message.isGroupEvent &&
      (!message.sameSender(olderMessage) ||
          (olderMessage?.isGroupEvent ?? false) ||
          (olderMessage == null || !message.dateCreated!.isWithin(olderMessage!.dateCreated!, minutes: 30)));

  bool get canSwipeToReply => controller.canReply(chat) && !widget.isReplyThread;

  bool get showAvatar => chat.isGroup;

  bool isEditing(int part) =>
      message.isFromMe! &&
      widget.cvController.editing.firstWhereOrNull((e2) => e2.message.guid == message.guid! && e2.part.part == part) !=
          null;

  /// This part's swipe-to-reply offset.
  final RxDouble replyOffset = 0.0.obs;

  /// Locates this part's bubble for its popup, effects and properties.
  final GlobalKey<MessagePopupHolderState> partKey = GlobalKey();

  Worker? _partsWorker;
  Worker? _typeWorker;
  bool _partsCheckScheduled = false;

  @override
  void initState() {
    super.initState();
    controller.built = true;
    _syncNeighbours();
    _watchParts();
  }

  @override
  void didUpdateWidget(MessagePartRow old) {
    super.didUpdateWidget(old);
    _syncNeighbours();
    if (old.ms != widget.ms ||
        old.partId != widget.partId ||
        old.onPartsChanged != widget.onPartsChanged ||
        !listEquals(old.expectedPartIds, widget.expectedPartIds)) {
      controller.built = true;
      _watchParts();
    }
  }

  @override
  void dispose() {
    _partsWorker?.dispose();
    _typeWorker?.dispose();
    super.dispose();
  }

  void _syncNeighbours() {
    if (widget.isReplyThread) return;
    controller.cvController = widget.cvController;
    controller.oldMessage = widget.oldMessage;
    controller.newMessage = widget.newMessage;
  }

  void completeEdit(String newEdit, int part) async {
    widget.cvController.editing.removeWhere((e2) => e2.message.guid == message.guid! && e2.part.part == part);
    if (newEdit.isNotEmpty && newEdit != controller.parts.firstWhere((element) => element.part == part).text) {
      await service.editMessage(message, part, newEdit);
    }
    widget.cvController.lastFocusedNode.requestFocus();
  }

  /// Checks the message's parts against the ones the list built its rows for, now (they may have changed while the
  /// row was off-screen) and whenever they change, when the list asked to hear about it.
  void _watchParts() {
    _partsWorker?.dispose();
    _typeWorker?.dispose();
    _partsWorker = null;
    _typeWorker = null;
    if (widget.expectedPartIds == null || widget.onPartsChanged == null || widget.parts != null) return;
    _partsWorker = ever<List<MessagePart>>(controller.parts, (_) => _checkParts());
    // An app turn a newer one replaced draws as one piece, which is a different row
    _typeWorker = ever<String?>(controller.associatedMessageType, (_) => _checkParts());
    _checkParts();
  }

  /// Tells the list, after this frame, when the message's displayed parts no longer match its rows. Only the
  /// message's first row (or a row whose part is gone) reports, once per frame.
  void _checkParts() {
    final expected = widget.expectedPartIds!;
    if (_partsCheckScheduled) return;
    final ids = MessageHolder.drawsWhole(message) ? const <int>[] : [for (final p in controller.displayParts) p.part];
    final found = ids.contains(widget.partId);
    if (found && (expected.isEmpty || expected.first != widget.partId)) return;
    if (found && listEquals(ids, expected)) return;
    _partsCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _partsCheckScheduled = false;
      if (mounted) widget.onPartsChanged?.call();
    });
  }

  /// [child] sliding with the list's timestamp drawer (iOS skin). Every part slides; the last carries the label.
  Widget _timestampDrawer({required bool isLast, required Widget child}) {
    final reveal = widget.cvController.timestampDrawer;
    if (!iOS || reveal == null || message.isGroupEvent) return child;
    return TimestampDrawer(
      reveal: reveal,
      slides: message.isFromMe ?? false,
      time: isLast ? TimestampDrawer.labelFor(controller.dateCreated.value) : null,
      child: child,
    );
  }

  /// [child] on the row that owns it (the last part), otherwise the same room, empty.
  Widget _ownedBy(bool owner, Widget child) => owner
      ? child
      : Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: child);

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final alwaysShowAvatars = SettingsSvc.settings.alwaysShowAvatars.value;
    final avatarScale = SettingsSvc.settings.avatarScale.value;

    return MessageStateScope(
      messageState: controller,
      child: Obx(() {
        // Direct reactive dependencies, so this always rebuilds on the states that change the row
        // ignore: unused_local_variable
        final rxGuard = (controller.isSending.value, controller.hasError.value, controller.parts.length);
        // Read so a game turn collapses when an update marks it replaced
        controller.associatedMessageType.value;
        // Read so replying is offered once a Send Later message is sent
        controller.scheduleType.value;

        // displayParts is memoized, so a part keeps its identity across rebuilds of this Obx
        final messageParts = widget.parts ?? controller.displayParts;
        final index = messageParts.indexWhere((p) => p.part == widget.partId);
        // A part that's gone draws nothing until the list rebuilds the message's rows (see _checkParts)
        if (index == -1) return const SizedBox.shrink();

        final e = messageParts[index];
        final isFirst = index == 0;
        final isLast = index == messageParts.length - 1;
        final isFromMe = controller.message.isFromMe!;
        // The quoted message, shown above the first part on iOS when the row above isn't part of the same thread
        final showReplyPreview = isFirst &&
            iOS &&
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
        // The bubble's shape, decided once for every clip and effect that draws it
        final bubbleStyle = BubbleStyle.forPart(controller, e, newer: newerMessage);

        final part = Padding(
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
              if (showReplyPreview)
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
                  isFirst &&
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
                    padding: !(message.isGroupEvent || e.isUnsent) ? EdgeInsets.only(left: avatarInset) : EdgeInsets.zero,
                    child: ThreadLineAnchor(
                      state: controller,
                      kind: ThreadLineAnchorKind.bubble,
                      isFromMe: isFromMe,
                      partIds: e.coveredPartIds,
                      child: SelectModeWrapper(
                        cvController: widget.cvController,
                        child: LayoutBuilder(
                          builder: (context, constraints) => Align(
                            alignment: message.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // First, as a received message's row is reversed
                                if (_hasSaveButton(e))
                                  Obx(() => controller.shouldHideAttachments.value
                                      ? const SizedBox.shrink()
                                      : Padding(
                                          padding: const EdgeInsets.only(left: CollectionDownloadButton.gap),
                                          child: CollectionDownloadButton(attachments: e.attachments),
                                        )),
                                // show group event
                                if (message.isGroupEvent || e.isUnsent) ChatEvent(part: e),
                                if (samsung) SamsungTimestampObserver(part: e, cvController: widget.cvController),
                                // otherwise show content
                                if (!message.isGroupEvent && !e.isUnsent)
                                  _content(e, bubbleStyle, isFromMe, constraints),
                                // swipe to reply
                                if (canSwipeToReply && !message.isGroupEvent && !e.isUnsent && !widget.isReplyThread)
                                  Obx(() => SlideToReply(
                                      width: replyOffset.value.abs(), isFromMe: message.isFromMe!)),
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
                              ThreadLines.labelInsetBelow(message, newerMessage, part: e, isLastPart: isLast)
                          ? metrics.threadLabelInset
                          : 0),
                ),
                child: MessageProperties(part: e),
              ),
            ],
          ),
        );

        // The gap to the row above is applied by the list (TranscriptSpacing), not here
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // large timestamp between messages
            if (isFirst) TimestampSeparator(olderMessage: olderMessage),
            _timestampDrawer(
              isLast: isLast,
              child: Row(
                children: [
                  if (!isFromMe && !message.isGroupEvent)
                    _ownedBy(isLast, SelectCheckbox(controller: widget.cvController)),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                      children: [
                        part,
                        // delivered / read receipt
                        if (isLast)
                          DeliveredIndicatorObserver(
                            cvController: widget.cvController,
                            // Below the last part: in the way only if the run continues to the row below
                            threadLineInset: threadLines &&
                                ThreadLines.labelInsetBelow(message, newerMessage, part: e, isLastPart: true),
                          ),
                      ],
                    ),
                  ),
                  if (isFromMe && !message.isGroupEvent)
                    _ownedBy(isLast, SelectCheckbox(controller: widget.cvController)),
                  _ownedBy(isLast, ErrorIndicatorObserver(chat: chat, service: service)),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }

  /// Whether [e] is a single received photo or video; collections place their own button.
  bool _hasSaveButton(MessagePart e) =>
      !kIsDesktop &&
      CollectionDownloadButton.isSupported &&
      !message.isFromMe! &&
      !message.isGroupEvent &&
      !message.hasApplePayloadData &&
      !message.isLegacyUrlPreview &&
      !message.isInteractive &&
      !e.isUnsent &&
      e.isMediaOnlyPart &&
      e.attachments.length == 1;

  Widget _withHoverBar(MessagePart e, Widget bubble) {
    // A collection's items each have their own popup and tapbacks, so there's no one part for the bar to act on
    if (!kIsDesktop || widget.isReplyThread || e.isMediaCollection) return bubble;
    return MessageHoverBar(
      messageState: controller,
      part: e,
      cvController: widget.cvController,
      popupKey: partKey,
      child: bubble,
    );
  }

  /// The bubble itself, with its subject, stickers, sticker drop target and tapbacks.
  Widget _content(MessagePart e, BubbleStyle bubbleStyle, bool isFromMe, BoxConstraints constraints) {
    return Column(
      crossAxisAlignment: isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        // interactive messages may have subjects, so render them here
        // also render the subject for attachments that may have not rendered already
        if ((message.hasApplePayloadData ||
                message.isLegacyUrlPreview ||
                message.isInteractive ||
                (controller.isLeadingMessagePart(e) && isNullOrEmpty(e.text) && e.attachments.isNotEmpty)) &&
            !isNullOrEmpty(message.subject))
          Padding(
            padding: const EdgeInsets.only(bottom: 6.0),
            child: ClipPath(
              clipper: TailClipper(bubbleStyle.copyWith(
                hasTail: false,
                // The collection grid tightens its top corners against this subject (hasSubjectAbove), so the
                // subject tightens its bottom to match.
                tightenBottom: bubbleStyle.tightenBottom || (!iOS && e.isMediaCollection),
              )),
              child: TextBubble(
                subjectOnly: true,
                message: MessagePart(subject: message.subject, part: e.part),
              ),
            ),
          ),
        Stack(
          alignment: isFromMe ? Alignment.centerRight : Alignment.centerLeft,
          fit: StackFit.loose,
          clipBehavior: Clip.none,
          children: [
            // Inner Stack: bubble + reactions, sized by the bubble alone so reactions are always anchored to the
            // bubble edge
            StickerSpace(
              part: e,
              columnWidth: constraints.maxWidth,
              child: Stack(
                alignment: isFromMe ? Alignment.centerRight : Alignment.centerLeft,
                fit: StackFit.loose,
                clipBehavior: Clip.none,
                children: [
                  // actual message content
                  _withHoverBar(
                    e,
                    BubbleEffects(
                      part: e.part,
                      globalKey: partKey,
                      style: bubbleStyle,
                      messageState: controller,
                      child: MessagePopupHolder(
                        key: partKey,
                        controller: controller,
                        cvController: widget.cvController,
                        part: e,
                        enableGestures: !e.isMediaCollection,
                        child: SwipeToReplyWrapper(
                          enabled: canSwipeToReply && !isEditing(e.part) && !e.isMediaCollection,
                          partIndex: e.part,
                          replyOffset: replyOffset,
                          cvController: widget.cvController,
                          child: Builder(
                            builder: (_) {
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
                                      final editStuff = widget.cvController.editing.firstWhereOrNull(
                                          (e2) => e2.message.guid == message.guid! && e2.part.part == e.part);
                                      return AnimatedSize(
                                          duration: const Duration(milliseconds: 250),
                                          alignment: Alignment.centerRight,
                                          curve: Curves.easeOutBack,
                                          child: editStuff == null
                                              ? const SizedBox.shrink()
                                              : MessageEditField(
                                                  part: e.part,
                                                  editController: editStuff.controller,
                                                  cvController: widget.cvController,
                                                  onComplete: completeEdit,
                                                ));
                                    }),
                                ],
                              );
                              if (e.isMediaCollection) return inner;
                              return ClipPath(
                                clipper: TailClipper(bubbleStyle),
                                child: ScheduledBubbleOutline(style: bubbleStyle, child: inner),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  StickerObserver(part: e, cvController: widget.cvController, placed: true),
                  if (!kIsWeb && SettingsSvc.getServerDetails().supportsStickers)
                    Positioned.fill(
                      child: StickerDropTarget(
                        message: message,
                        part: e.part,
                        chat: widget.cvController.chat,
                        tailGutter: !e.isMediaCollection,
                      ),
                    ),
                  // Reactions are in the inner Stack so they are always positioned relative to the bubble, not the
                  // sticker. Collection parts show a reaction per attachment instead (inside
                  // CollectionAttachmentCard), since a tapback can be associated with just one image/video in the
                  // collection.
                  if (!e.isMediaCollection) MessageReactions(part: e, chatGuid: chat.guid),
                ],
              ),
            ),
            // Stickers are in the outer Stack so they contribute to the row's size but don't affect bubble alignment
            StickerObserver(part: e, cvController: widget.cvController),
          ],
        ),
      ],
    );
  }
}
