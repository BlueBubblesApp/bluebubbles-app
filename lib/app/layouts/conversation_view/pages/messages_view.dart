import 'dart:async';
import 'dart:math';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:bluebubbles/app/layouts/conversation_view/mixins/messages_service_mixin.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_part_row.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_line_sliver.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_dynamics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_spacing.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/messages_view_components.dart';
import 'package:bluebubbles/app/wrappers/scrollbar_wrapper.dart';
import 'package:bluebubbles/app/wrappers/theme_switcher.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:defer_pointer/defer_pointer.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:get/get.dart';
import 'package:universal_io/io.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import 'handlers/drop_zone_manager.dart';
import 'handlers/message_animation_orchestrator.dart';
import 'handlers/message_list_diff.dart';
import 'handlers/smart_replies_manager.dart';

class MessagesView extends StatefulWidget {
  final MessagesService? customService;
  final ConversationViewController controller;
  final String? initialScrollToGuid;

  const MessagesView({
    super.key,
    this.customService,
    this.initialScrollToGuid,
    required this.controller,
  });

  @override
  MessagesViewState createState() => MessagesViewState();
}

class MessagesViewState extends State<MessagesView>
    with MessagesServiceMixin, ThemeHelpers, TickerProviderStateMixin {
  bool handlersInitialized = false;
  bool fetching = false;
  bool noMoreMessages = false;
  /// The list's messages, newest first. One instance for the view's lifetime ([MessagesService.messagesRef] holds
  /// it); change it only through [_setRows].
  final List<Message> _messages = <Message>[];

  /// The key (GUID) of each message as of the last [_setRows]. Compared against rather than the messages' current
  /// GUIDs, because sending and retrying rewrite a message's GUID in place.
  final List<String> _messageGuids = <String>[];

  /// The list's rows, in list order (newest first, so a message's last part comes before its first): one per
  /// displayed part, like native Messages' balloon chat items. Derived from [_messages] by [_setRows].
  final List<_TranscriptRow> _rows = <_TranscriptRow>[];

  /// Each row's key ([_rowKeyOf]), as of the last [_setRows]; what the diff compares.
  final List<String> _rowKeys = <String>[];

  /// Each row's widget and what it was built from. Editing the list rebuilds every row it has shown, and one that gets
  /// the same widget back is skipped. So anything a row reads that isn't reactive has to be one of its inputs.
  final _builtRows = <String, ({List<Object?> inputs, Widget widget})>{};

  /// Each message's displayed part ids (empty: drawn whole), by message key, so [_setRows] only reads the parts of
  /// messages it hasn't seen. Dropped for a message when an update or a row says its parts changed.
  final Map<String, List<int>> _partIds = {};

  // GlobalKey for SliverAnimatedList
  GlobalKey<SliverAnimatedListState> _listKey = GlobalKey<SliverAnimatedListState>();

  // Per-row GlobalKeys, by row key, so that element state (e.g. UrlPreview) survives index shifts when rows are
  // inserted or removed around it, and a temp -> real GUID swap.
  final Map<String, GlobalKey> _rowGlobalKeys = {};

  /// How long a deleted row takes to close its gap.
  static const Duration _removeDuration = Duration(milliseconds: 200);

  /// Above this many edits the list is rebuilt instead of edited. Every edit is an animation controller plus a re-sort
  /// of the list's pending edits, so a large batch is a visible stall; a rebuild only costs re-decoding the media of
  /// rows that were kept alive.
  static const int _maxEdits = 100;

  StreamSubscription? _eventSubscription;

  /// Fires when the user comes back to this open chat (the app resumed, or a page over the chat closed), so a screen
  /// effect that arrived meanwhile gets its chance to play.
  Worker? _activeWorker;

  // Managers for different responsibilities
  late final SmartRepliesManager smartRepliesManager;
  late final DropZoneManager dropZoneManager;
  late final MessageAnimationOrchestrator animationOrchestrator;

  RxMap<String, Widget> quickActions = <String, Widget>{}.obs;
  final RxBool latestMessageDeliveredState = false.obs;
  final RxBool jumpingToOldestUnread = false.obs;

  ConversationViewController get controller => widget.controller;
  AutoScrollController get scrollController => controller.scrollController;

  Chat get chat => controller.chat;

  bool get smartRepliesEnabled => !kIsWeb && !kIsDesktop && SettingsSvc.settings.smartReply.value;

  bool get showSmartReplies => smartRepliesEnabled && smartRepliesManager.shouldShowSmartReplies(_messages.isEmpty);

  /// How far the iOS timestamp drawer is pulled, in pixels; every row reads it through
  /// [ConversationViewController.timestampDrawer].
  late final AnimationController _timestampDrawer = AnimationController.unbounded(vsync: this);

  /// Over the messages and under the header, for their `MessageHoverBar`s. Beside the list rather than around it, so
  /// nothing else in it uses this overlay.
  final hoverBarOverlay = GlobalKey<OverlayState>();

  /// The give rows have while the list scrolls (iOS skin); see [TranscriptDynamics].
  late final TranscriptDynamics _dynamics = TranscriptDynamics(vsync: this);

  /// The point the rows give around in the current scroll gesture, in global coordinates: the rows near it lag least.
  /// It's the finger while it's down, then the content it let go of, which a fling carries off with it.
  double? _dragY;

  @override
  void initState() {
    super.initState();
    controller.timestampDrawer = _timestampDrawer;
    controller.scheduledRowsHeight = _scheduledRowsHeight;
    smartRepliesManager = SmartRepliesManager();
    dropZoneManager = DropZoneManager(controller: controller);
    animationOrchestrator = MessageAnimationOrchestrator();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      // Fires after this frame rather than racing against loadChunk.
      controller.markMessagesViewReady();

      // Trigger a rebuild to display the messages.
      setState(() {});
    });

    // A message that arrives while the user isn't looking at this chat keeps its screen effect unplayed. Bubble effects
    // need no equivalent: they play on their bubble's first laid-out frame.
    final chatState = ChatsSvc.getChatState(chat.guid);
    if (chatState != null) {
      _activeWorker = everAll([chatState.isActive, chatState.isAlive, chatState.isCovered], (_) {
        if (mounted && isMessagesServiceInitialized && chatState.isChatActive) _playPendingScreenEffect();
      });
    }

    _eventSubscription = EventDispatcherSvc.stream.listen((e) async {
      if (!mounted) return;
      if ((e.type == "refresh-messagebloc" && e.data == chat.guid) || e.type == "storage-attachments-purged") {
        // Clear state items
        noMoreMessages = false;
        _setRows(const []);
        _rowGlobalKeys.clear();
        // Reload the state after refreshing
        await reloadMessagesService(
          chat,
          controller,
          onNewMessage: handleNewMessage,
          onUpdatedMessage: handleUpdatedMessage,
          onDeletedMessage: handleDeletedMessage,
          onJumpToMessage: jumpToMessage,
          messages: _messages,
        );
        if (!mounted) return;
        setState(() {});
      } else if (e.type == "offer-recent-photo") {
        if (!mounted) return;
        if (e.data != null && quickActions['attach-recent'] == null) {
          // Gated: this chip sits between the message list and the text field, so adding or removing it while a send
          // animates would move that animation's target, as the typing indicator would.
          controller.messageListGate.run(() {
            quickActions['attach-recent'] = _buildQuickAction("Attach recent photo", onTap: () async {
              controller.pickedAttachments.add(e.data);
              controller.messageListGate.run(() => quickActions.clear());
            });
          });
        }
      }
    });

    () async {
      if (chat.isIMessage && !chat.isGroup) {
        getFocusState();
      }

      // Only load if not already initialized from customService
      if (!handlersInitialized) {
        // Get or create the service
        final service =
            widget.customService != null ? registerMessagesSvc(widget.customService!) : ensureMessagesSvc(chat.guid);

        // Initialize with handlers
        service.init(
          chat,
          handleNewMessage,
          handleUpdatedMessage,
          handleDeletedMessage,
          jumpToMessage,
          _messages,
        );

        // Load messages if needed (check service flag to avoid redundant loads).
        // Wrap in try-catch: if loadChunk throws (e.g. server HTTP error for a
        // brand-new chat), we must still initialize handlers and mark the view
        // ready so pendingSend can fire and handleNewMessage works correctly.
        try {
          if (!service.messagesLoaded) {
            await service.loadChunk(0, controller);
          }
        } catch (e, s) {
          Logger.error('MessagesView: loadChunk failed, continuing with empty state',
              error: e, trace: s, tag: 'MessagesView');
        }

        final initial = service.struct.messages..sort(Message.sort);

        // Initialize the mixin's service reference and create controllers.
        // This MUST always run so _messageService is non-null when
        // handleNewMessage → createStateForMessage is later called.
        initializeMessagesService(
          chat,
          initial,
          controller,
          customService: service,
          onNewMessage: handleNewMessage,
          onUpdatedMessage: handleUpdatedMessage,
          onDeletedMessage: handleDeletedMessage,
          onJumpToMessage: jumpToMessage,
          messagesRef: _messages,
        );

        handlersInitialized = true;
        if (!mounted) return;
        _setRows(_withAdded(initial));
        setState(() {});
        // A chat too short to scroll, or one whose size didn't change, gets no scroll notification to load from
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final position = scrollController.positions.firstOrNull;
          if (position != null && position.hasContentDimensions) _loadHistoryIfNeeded(position);
        });

        // Notify SendAnimation that handlers + list key are fully ready so that
        // any pending send fires after the rebuilt SliverAnimatedList is mounted.
        controller.markMessagesViewReady();

        // Play the screen effect on the newest message of the initial page, if
        // it was sent with one and hasn't been played yet. Only the initial page
        // is evaluated — paging further back never brings in a newer message, so
        // scrolling through history can't set this off.
        _playPendingScreenEffect();
      }

      // If this is a search result, load surrounding context and scroll/highlight it
      if (widget.initialScrollToGuid != null) {
        await _scrollToSearchResult(widget.initialScrollToGuid!);
      }

      if (!(_newestMessage?.isFromMe ?? true)) {
        updateReplies();
      }
      if (SettingsSvc.settings.scrollToLastUnread.value && chat.lastReadMessageGuid != null) {
        Future.delayed(const Duration(milliseconds: 100), () {
          if (!mounted) return;
          if (messageService.getMessageStateIfExists(chat.lastReadMessageGuid!)?.built ?? false) return;
          quickActions['scroll-last-read'] = _buildQuickAction("Jump to oldest unread", onTap: () async {
            if (jumpingToOldestUnread.value) return;
            jumpingToOldestUnread.value = true;
            await jumpToMessage(chat.lastReadMessageGuid!);
            quickActions.remove('scroll-last-read');
            jumpingToOldestUnread.value = false;
          });
        });
      }
    }();
  }

  @override
  void dispose() {
    if (identical(controller.timestampDrawer, _timestampDrawer)) {
      controller.timestampDrawer = null;
      controller.scheduledRowsHeight = null;
    }
    _timestampDrawer.dispose();
    _dynamics.dispose();
    // Clean up managers
    final newest = _newestMessage;
    if (newest != null) {
      chat.lastReadMessageGuid = newest.guid;
      chat.saveAsync(updateLastReadMessageGuid: true);
    }

    // Reset the ready-signal so a future pendingSend on the same CVC starts fresh.
    controller.resetMessagesViewReady();

    // When a customService is provided it is shared with (or transferred to) the
    // ConversationView we are navigating to.  Calling close() on it can delete
    // it from GetX's registry when lastReloadedChat differs from the chat's tag
    // (e.g. the user arrived from a different conversation).  That would cause
    // prepMessage's Get.isRegistered guard to return false, silently skipping
    // addNewMessage so the pending send never appears in the list — a bug that
    // only surfaces in release/AOT mode where the dispose races the send.
    // Solution: just detach our local reference and leave the service intact.
    disposeMessagesService(
      force: widget.customService == null,
      onlyDetach: widget.customService != null,
    );

    // Controllers are now disposed by MessagesService.onClose()
    _eventSubscription?.cancel();
    _activeWorker?.dispose();
    super.dispose();
  }

  Future<void> _scrollToSearchResult(String guid) async {
    if (!mounted) return;

    // Find the target message in the current (pre-seeded) message list
    final targetMessage = _messages.firstWhereOrNull((m) => m.guid == guid);
    if (targetMessage == null) return;

    // Load messages surrounding the search result
    final method = messageService.method == "local" ? SearchMethod.local : SearchMethod.network;
    await loadSearchChunk(targetMessage, method);

    if (!mounted) return;

    // Merge newly loaded messages into the list
    final newMessages = _notInRows(messageService.struct.messages);

    if (newMessages.isNotEmpty) {
      createStatesForMessages(newMessages, controller);
      _setRows(_withAdded(newMessages));
      // Allow the list to render before scrolling
      await Future.delayed(const Duration(milliseconds: 300));
    }

    if (!mounted) return;
    await jumpToMessage(guid);
  }

  void getFocusState() {
    if (!SettingsSvc.serverDetails.isMinMonterey) return;
    final recipient = chat.handles.firstOrNull;
    if (recipient != null) {
      HttpSvc.handle.handleFocusState(recipient.address).then((response) {
        if (!mounted) return;
        final status = response.data['data']['status'];
        controller.recipientNotifsSilenced.value = status != "none";
      }).catchError((error, stack) async {
        Logger.error('Failed to get focus state!', error: error, trace: stack);
      });
    }
  }

  Future<void> jumpToMessage(String guid) async {
    // check if the message is already loaded
    int index = _messages.indexWhere((element) => element.guid == guid);
    if (index != -1) {
      await _scrollToMessageAt(index);
      return;
    }
    // otherwise fetch until it is loaded
    final message = Message.findOne(guid: guid);
    final query = (Database.messages.query(Message_.dateDeleted.isNull().and(Message_.dateCreated.notNull()))
          ..link(Message_.chat, Chat_.id.equals(chat.id!))
          ..order(Message_.dateCreated, flags: Order.descending))
        .build();
    final ids = await query.findIdsAsync();
    final pos = ids.indexOf(message!.id!);
    await _loadMoreMessages(limit: pos + 10);
    index = _messages.indexWhere((element) => element.guid == guid);
    if (index != -1) {
      await _scrollToMessageAt(index);
    } else {
      showSnackbar("Error", "Failed to find message!", type: SnackbarType.error);
    }
  }

  /// Scrolls the message at [messageIndex] into the middle of the list and highlights every row it has.
  Future<void> _scrollToMessageAt(int messageIndex) async {
    final rows = [
      for (int i = 0; i < _rows.length; i++)
        if (_rows[i].messageIndex == messageIndex) i,
    ];
    if (rows.isEmpty) return;
    // Its first part (the topmost row)
    await scrollController.scrollToIndex(rows.last, preferPosition: AutoScrollPosition.middle);
    for (int i = 0; i < rows.length; i++) {
      unawaited(scrollController.highlight(
        rows[i],
        cancelExistHighlights: i == 0,
        highlightDuration: const Duration(milliseconds: 2000),
      ));
    }
  }

  void updateReplies({bool updateConversation = true}) async {
    if (!smartRepliesEnabled || isNullOrEmpty(_messages) || !mounted || !LifecycleSvc.isAlive) {
      return;
    }

    if (updateConversation) {
      _messages.reversed
          .where((e) => !isNullOrEmpty(e.fullText) && e.dateCreated != null && !e.isSendLater)
          .skip(max(_messages.length - 5, 0))
          .forEach((message) {
        smartRepliesManager.addMessageToContext(message);
      });
    }
    Logger.info("Getting smart replies...");
    await smartRepliesManager.generateSuggestions();
    if (mounted) {
      // Update observable if smart replies changed
      if (smartRepliesManager.smartReplies.isNotEmpty) {
        // Note: the RxList is already updated in the manager, just ensure UI knows
      }
    }
  }

  /// How far short of the oldest loaded message the next chunk starts loading, in screens. A chunk is 25 messages,
  /// usually several screens, so one screen is enough lead for it to arrive without loading well ahead of the reader.
  static const double _historyPrefetchScreens = 1;

  /// Loads older messages once the reader, or where their fling will come to rest ([target]), is within
  /// [_historyPrefetchScreens] of the oldest loaded one. Native Messages makes the same check against a drag's target
  /// offset (`_loadMessagesIfNeededWithTargetContentOffset:velocity:`) instead of waiting for its spinner to show.
  /// The list is reversed, so older messages are toward the max scroll extent.
  void _loadHistoryIfNeeded(ScrollMetrics metrics, {double? target}) {
    if (!mounted || !handlersInitialized || fetching || noMoreMessages) return;
    final remaining = metrics.maxScrollExtent - (target ?? metrics.pixels);
    if (remaining < metrics.viewportDimension * _historyPrefetchScreens) unawaited(_loadMoreMessages());
  }

  /// Scrolling, and the list's size changing (a chunk arriving, a short chat's first layout), can bring the oldest
  /// loaded message into range.
  bool _onScrollNotification(Notification notification) {
    switch (notification) {
      case ScrollUpdateNotification(depth: 0, :final metrics):
        _loadHistoryIfNeeded(metrics);
        _scrollDynamics(notification);
      case ScrollMetricsNotification(depth: 0, :final metrics):
        _loadHistoryIfNeeded(metrics);
      case ScrollStartNotification(depth: 0, :final dragDetails):
        _dragY = dragDetails?.globalPosition.dy;
      case ScrollEndNotification(depth: 0):
        _dragY = null;
    }
    return false;
  }

  /// Off for reduced motion (the app's setting or the system's), high performance mode, and where native Messages
  /// doesn't have it: other skins, desktop.
  bool get _dynamicsAllowed => iOS && !kIsDesktop && !kIsWeb && !_reducesMotion;

  bool get _reducesMotion =>
      SettingsSvc.settings.reduceMotion.value ||
      SettingsSvc.settings.highPerfMode.value ||
      MediaQuery.disableAnimationsOf(context);

  /// Auto-plays the newest screen effect that hasn't been seen, unless motion is reduced. Tapping "sent with ..." still
  /// plays it then.
  void _playPendingScreenEffect({Duration delay = const Duration(seconds: 1)}) {
    if (!_reducesMotion) messageService.playPendingScreenEffect(delay: delay);
  }

  void _scrollDynamics(ScrollUpdateNotification notification) {
    _dynamics.enabled = _dynamicsAllowed;
    final delta = notification.scrollDelta;
    if (!_dynamics.enabled || delta == null) return;
    // The list is reversed: scrolling toward older messages moves its content down
    final onScreen = notification.metrics.axisDirection == AxisDirection.up ? delta : -delta;
    final drag = notification.dragDetails;
    final lastY = _dragY;
    // Without a finger (a scroll to the bottom, say), the rows by the composer lead
    final double anchorY;
    if (drag != null) {
      anchorY = drag.globalPosition.dy;
      _dragY = anchorY;
    } else if (lastY != null) {
      anchorY = lastY + onScreen;
      _dragY = anchorY;
    } else {
      final box = context.findRenderObject() as RenderBox?;
      anchorY = box?.localToGlobal(Offset(0, box.size.height)).dy ?? 0;
    }
    _dynamics.scrolled(onScreen, anchorY: anchorY);
  }

  /// A fling starts loading as it begins if it will come to rest within range.
  void _onFling(ScrollMetrics metrics, Simulation simulation) {
    var t = 0.0;
    while (!simulation.isDone(t) && t < 10) {
      t += 0.1;
    }
    _loadHistoryIfNeeded(metrics, target: simulation.x(t));
  }

  void _closeTimestampDrawer() {
    if (_timestampDrawer.value == 0) return;
    _timestampDrawer.animateTo(0, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
  }

  Future<void> _loadMoreMessages({int limit = 25}) async {
    if (noMoreMessages || fetching) {
      Logger.debug("_loadMoreMessages: Skipping - noMoreMessages=$noMoreMessages, fetching=$fetching");
      return;
    }
    fetching = true;
    final previousLength = _messages.length;
    Logger.debug("_loadMoreMessages: Starting - current messages: $previousLength");

    // Start loading the next chunk of messages using mixin method
    noMoreMessages = !(await loadNextChunk(controller, _messages, limit: limit).catchError((e, stack) {
      Logger.error("Failed to fetch message chunk!", error: e, trace: stack);
      fetching = false;
      return true;
    }));

    if (!mounted) return;

    if (noMoreMessages) {
      Logger.debug("loadNextChunk: No more messages available");
      fetching = false;
      setState(() {});
      return;
    }

    final newMessages = _notInRows(messageService.struct.messages);
    Logger.debug("loadNextChunk: Found ${newMessages.length} new messages (had $previousLength)");

    // Initialize message widget controllers for new messages
    for (final newMsg in newMessages) {
      createStateForMessage(newMsg, controller);
    }
    fetching = false;

    if (!mounted) return;

    // Bulk load: inserted without animation, and without rebuilding the list, which would tear down the sliver and
    // its AutomaticKeepAlive cache of loaded images / URL previews (they'd redecode when scrolling back down)
    _setRows(_withAdded(newMessages));
  }

  /// Entry point registered as [MessagesService.newFunc].
  ///
  /// Insertion is routed through [ConversationViewController.messageListGate]
  /// so that a message arriving while a send animation is in flight waits until
  /// the animated bubble has landed and been torn down. Inserting mid-flight
  /// grows the list and can toggle the smart reply / typing indicator rows,
  /// which moves the target `SendAnimation` is animating toward — the bubble
  /// then lands short and snaps into place.
  ///
  /// Messages this device is currently sending bypass the gate entirely. The
  /// animation lands *on* the real bubble, so it has to already be in the list
  /// by the time the flight ends, and a send must never be delayed — including
  /// a second send fired while the first is still animating.
  void handleNewMessage(Message message) {
    if (message.isSending) {
      _applyNewMessage(message);
      return;
    }
    controller.messageListGate.run(() => _applyNewMessage(message));
  }

  void _applyNewMessage(Message message) async {
    // Check if widget is still mounted before processing
    if (!mounted) {
      return;
    }

    // service.init() registers this callback before the initial loadChunk above
    // has awaited, so a message arriving in that window (e.g. from incremental
    // sync) lands here while the mixin's service reference is still null.
    // MessagesService._handleNewMessage has already added the message to struct
    // and created its MessageState, so the initializeMessagesService pass that
    // follows the load picks it up — there is no built list to insert into yet.
    if (!isMessagesServiceInitialized) {
      Logger.debug("handleNewMessage: View not initialized yet, deferring ${message.guid} to initial load");
      return;
    }

    Logger.debug("handleNewMessage: Received new message ${message.guid}, current count: ${_messages.length}");

    // Check if message already exists to prevent duplicates
    final key = _keyOf(message);
    final existingIndex = _messageGuids.indexOf(key);
    if (existingIndex != -1) {
      Logger.debug("handleNewMessage: Message $key already exists at index $existingIndex, skipping duplicate");
      return;
    }

    // Initialize message widget controller
    createStateForMessage(message, controller);

    // Mark this message for animation (all new messages). Only the specific message SendAnimation is flying to gets
    // MessageInsertion.flownTo (tracked by GUID in sendLanding); anything else sent from here (an attachment, a retry,
    // or a send with no bubble in flight) fades in where it belongs. With Send Later messages in view the row goes in
    // above them and slides in like a received one.
    final sentHere = message.isFromMe == true && message.isSending && !controller.scheduledInView;
    final flownTo = sentHere && !message.hasAttachments && controller.sendLanding.isTracking(message.guid);
    final insertion = !sentHere
        ? MessageInsertion.received
        : flownTo
            ? MessageInsertion.flownTo
            : MessageInsertion.sentInPlace;
    animationOrchestrator.markAnimating(message, insertion);

    // Animate the list sliding up to make space (all messages)
    final duration = animationOrchestrator.insertionDuration(insertion);
    final inserted = _setRows(_withAdded([message]), insertDuration: duration);

    // Clear animation flag after animation completes
    Future.delayed(duration, () => animationOrchestrator.clearAnimating(key));

    if (inserted.isEmpty) return;

    // Play this message's screen effect if it has one — waiting out the
    // insertion animation (or the flying bubble's full flight) so the bubble is
    // settled before it fires. Its bubble effect, if any, plays itself once
    // BubbleEffects builds below.
    final settleDuration =
        insertion == MessageInsertion.flownTo ? SendFlight.durationFor(desktop: kIsDesktop) : duration;
    _playPendingScreenEffect(delay: settleDuration + const Duration(milliseconds: 100));

    final newest = _newestMessage;
    final isNewest = newest != null && _keyOf(newest) == key;

    if (isNewest && smartRepliesEnabled) {
      smartRepliesManager.addMessageToContext(message);
      if (message.isFromMe!) {
        smartRepliesManager.smartReplies.clear();
      } else {
        updateReplies(updateConversation: false);
      }
    }

    if (isNewest && !message.isFromMe! && SettingsSvc.settings.receiveSoundPath.value != null) {
      // Desktop plays it while the window is unfocused (the chat is then active but not alive), never while covered
      final chatState = ChatsSvc.getChatState(chat.guid);
      if (kIsDesktop && chatState != null && chatState.isActive.value && !chatState.isCovered.value) {
        Player player = Player();
        player.stream.completed
            .firstWhere((completed) => completed)
            .then((_) async => Future.delayed(const Duration(milliseconds: 500), () async => await player.dispose()));
        await player.setVolume(SettingsSvc.settings.soundVolume.value.toDouble());
        await player.open(Media(SettingsSvc.settings.receiveSoundPath.value!));
      } else if (ChatsSvc.isChatActive(chat.guid)) {
        PlayerController controller = PlayerController();
        await controller
            .preparePlayer(
                path: SettingsSvc.settings.receiveSoundPath.value!,
                volume: SettingsSvc.settings.soundVolume.value / 100)
            .then((_) => controller.startPlayer());
      }
    }
  }

  void handleUpdatedMessage(Message message, {String? oldGuid, bool moved = false}) {
    // Check if widget is still mounted before processing
    if (!mounted) return;

    Logger.debug("handleUpdatedMessage: Updating message ${oldGuid ?? message.guid}");
    _updateRow(message, oldGuid: oldGuid);
    // Gated like an insertion: it changes the list's height, which a send may be landing on
    if (moved) controller.messageListGate.run(() => _moveToSortedPosition(_keyOf(message)));
    if (message.wasDeliveredQuietly != latestMessageDeliveredState.value) {
      latestMessageDeliveredState.value = message.wasDeliveredQuietly;
    }
  }

  /// Deliberately NOT routed through [ConversationViewController.messageListGate].
  ///
  /// Removal is not order-independent with insertion the way [handleNewMessage]
  /// is: [MessagesService.retryFailedMessage] calls `removeFunc` immediately
  /// followed by `newFunc` on the same message, which by then carries a temp
  /// GUID and so bypasses the gate. Deferring only the removal would invert that
  /// pair — the re-insert would run first, see the entry already present and
  /// skip as a duplicate, then the deferred removal would delete it, dropping
  /// the retried message from the list.
  ///
  /// Deletions are also user-initiated rather than something that races a send
  /// by arriving from the network, so they don't exhibit the timing collision
  /// the gate exists to solve.
  void handleDeletedMessage(Message message) {
    // Check if widget is still mounted before processing
    if (!mounted) return;

    Logger.debug("handleDeletedMessage: Deleting message ${message.guid}");
    final index = _messageGuids.indexOf(_keyOf(message));
    if (index == -1) {
      Logger.warn("handleDeletedMessage: Message ${message.guid} not found in list");
      return;
    }
    _keepingNewestInPlace(
      _messageGuids[index],
      () => _setRows(List.of(_messages)..removeAt(index), removeDuration: _removeDuration),
    );
    Logger.debug("handleDeletedMessage: Removed message at index $index");
  }

  // ========== List rows ==========
  //
  // Every change to which messages are in the list, and where, goes through [_setRows]: handlers work out the
  // messages they want, [_setRows] turns them into rows (one per displayed part) and the diff ([MessageListDiff]) tells
  // the animated list what changed. Content changes to a row that stays (reactions, receipts, edits, a GUID swap) are
  // MessageState's job and don't touch the list, unless they change which parts a message shows.

  /// The newest message that has been sent or received: Send Later messages sort below it until they're sent.
  Message? get _newestMessage => _messages.firstWhereOrNull((m) => !m.isSendLater);

  /// The height of the Send Later messages below [_newestMessage], counting the message keyed [changing] as one: it may
  /// have just been sent, with its row still laid out as it was.
  double _scheduledRowsHeight({String? changing}) {
    double height = 0;
    for (int i = 0; i < _rows.length; i++) {
      final index = _rows[i].messageIndex;
      if (!_messages[index].isSendLater && _messageGuids[index] != changing) break;
      height += _rowHeight(_rowKeys[i]) ?? 0;
    }
    return height;
  }

  /// Applies [change] to the message keyed [key], which may take it from the Send Later messages below the newest. If they were scrolled out of
  /// view, the list would otherwise be left that much too far up, with the newest message below the edge.
  void _keepingNewestInPlace(String key, VoidCallback change) {
    final position = scrollController.positions.firstOrNull;
    final height = _scheduledRowsHeight(changing: key);
    final wasAtNewest = height > 0 && position != null && (position.pixels - height).abs() < 1;
    change();
    if (!wasAtNewest) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(controller.scrollToNewest());
    });
  }

  /// Moves a message whose date changed to where it now belongs.
  void _moveToSortedPosition(String key) {
    if (!mounted) return;
    final from = _messageGuids.indexOf(key);
    if (from == -1) return;
    final next = List.of(_messages);
    final message = next.removeAt(from);
    final to = next.indexWhere((other) => Message.sort(message, other) < 0);
    next.insert(to == -1 ? next.length : to, message);
    _keepingNewestInPlace(key, () => _setRows(next));
    // Its date header, and its neighbour's, follow the date even where it stays put
    setState(() {});
  }

  static String _keyOf(Message message) => message.guid ?? 'unknown-${identityHashCode(message)}';

  /// A row's key: its message's key, and the part it shows (none for a message drawn whole).
  static String _rowKeyOf(String messageKey, int? partId) => partId == null ? messageKey : '$messageKey#$partId';

  /// The messages in [candidates] that aren't in the list yet.
  List<Message> _notInRows(Iterable<Message> candidates) {
    final present = _messageGuids.toSet();
    return candidates.where((m) => !present.contains(_keyOf(m))).toList();
  }

  /// The messages with [additions] merged in at their sorted positions, skipping any already present. Existing
  /// messages keep their relative order, so messages that tie on date never come out of a merge as moves.
  List<Message> _withAdded(Iterable<Message> additions) {
    final present = _messageGuids.toSet();
    final added = additions.where((m) => present.add(_keyOf(m))).toList()..sort(Message.sort);
    if (added.isEmpty) return List.of(_messages);
    final merged = <Message>[];
    int a = 0;
    for (final row in _messages) {
      while (a < added.length && Message.sort(added[a], row) < 0) {
        merged.add(added[a++]);
      }
      merged.add(row);
    }
    merged.addAll(added.skip(a));
    return merged;
  }

  /// The rows the message at [messageIndex] draws as, in list order: one per displayed part, last part first, or one
  /// for the whole message when it draws as one piece ([MessageHolder.drawsWhole]) or has no parts yet.
  List<_TranscriptRow> _rowsOf(Message message, int messageIndex, String messageKey) {
    final ids = _partIds[messageKey] ??= _readPartIds(message);
    if (ids.isEmpty) {
      return [_TranscriptRow(messageIndex, _rowKeyOf(messageKey, null), null, const [], isTop: true)];
    }
    return [
      for (int i = ids.length - 1; i >= 0; i--)
        _TranscriptRow(messageIndex, _rowKeyOf(messageKey, ids[i]), ids[i], ids, isTop: i == 0),
    ];
  }

  List<int> _readPartIds(Message message) {
    if (!isMessagesServiceInitialized || MessageHolder.drawsWhole(message)) return const [];
    final parts = messageService.getOrCreateState(message).displayParts;
    return List<int>.unmodifiable([for (final p in parts) p.part]);
  }

  /// Makes [next] the list's messages, telling the animated list only which rows changed. Returns the inserted rows'
  /// indices.
  ///
  /// Rows that stay get no edit, and the animated list's own rebuild after the edits refreshes their neighbours.
  /// Inserted rows animate over [insertDuration]. A removed row on screen closes its gap over [removeDuration]; its
  /// content goes at once, since its MessageState is already disposed.
  List<int> _setRows(
    List<Message> next, {
    Duration insertDuration = Duration.zero,
    Duration removeDuration = Duration.zero,
  }) {
    final nextMessages = List<Message>.of(next);
    final nextMessageKeys = [for (final m in nextMessages) _keyOf(m)];
    final nextRows = [
      for (int i = 0; i < nextMessages.length; i++) ..._rowsOf(nextMessages[i], i, nextMessageKeys[i]),
    ];
    final nextKeys = [for (final row in nextRows) row.key];
    final diff = MessageListDiff.between(_rowKeys, nextKeys);
    if (_partIds.length > nextMessageKeys.length * 2) {
      final present = nextMessageKeys.toSet();
      _partIds.removeWhere((key, _) => !present.contains(key));
    }

    final oldKeys = List<String>.of(_rowKeys);
    final wasEmpty = _messages.isEmpty;
    final removedHeights = <int, double?>{
      for (final i in diff.removals) i: removeDuration == Duration.zero ? null : _rowHeight(oldKeys[i]),
    };

    _messages
      ..clear()
      ..addAll(nextMessages);
    _messageGuids
      ..clear()
      ..addAll(nextMessageKeys);
    _rows
      ..clear()
      ..addAll(nextRows);
    _rowKeys
      ..clear()
      ..addAll(nextKeys);
    if (diff.isEmpty) return const [];

    // A moved row comes back with a new key: its old element is still in the list until the next build
    for (final i in diff.removals) {
      _rowGlobalKeys.remove(oldKeys[i]);
      _builtRows.remove(oldKeys[i]);
    }

    final list = _listKey.currentState;
    // Filling an empty list without animation (the first chunk, a refresh): there's no row state to keep, so one
    // rebuild is cheaper than an edit per row. Animated inserts (a first message, a send into a new chat) still go
    // through the list so they animate.
    final fillingEmpty = oldKeys.isEmpty && insertDuration == Duration.zero;
    if (list == null || fillingEmpty || diff.length > _maxEdits) {
      // Rebuild the list from the rows instead (also the recovery path, like native's TranscriptBatchUpdateRecovered)
      _listKey = GlobalKey<SliverAnimatedListState>();
      if (mounted) setState(() {});
      return diff.insertions;
    }

    for (final i in diff.removals) {
      final height = removedHeights[i];
      list.removeItem(
        i,
        (context, animation) => _ClosingGap(height: height ?? 0, animation: animation),
        duration: height == null ? Duration.zero : removeDuration,
      );
    }
    for (final j in diff.insertions) {
      list.insertItem(j, duration: insertDuration);
    }

    // The loader and empty-state opacity are siblings of the animated list, which its edits don't rebuild
    if (wasEmpty != _messages.isEmpty && mounted) setState(() {});
    return diff.insertions;
  }

  /// Swaps in [message]'s new object (found by [oldGuid] when its GUID changed), without rebuilding anything: its
  /// rows render from its MessageState. Only a change to which parts it shows edits the list.
  void _updateRow(Message message, {String? oldGuid}) {
    int index = oldGuid != null ? _messageGuids.indexOf(oldGuid) : -1;
    if (index == -1) index = _messageGuids.indexOf(_keyOf(message));
    if (index == -1) {
      Logger.warn("handleUpdatedMessage: Message ${oldGuid ?? message.guid} not found in list");
      return;
    }

    final oldKey = _messageGuids[index];
    final newKey = _keyOf(message);
    if (newKey != oldKey) {
      final duplicate = _messageGuids.indexOf(newKey);
      if (duplicate != -1) {
        // The confirmed message was already added as a row of its own; keep this one, which a send may be landing on
        Logger.warn("handleUpdatedMessage: $newKey is already a row, removing the duplicate", tag: 'MessagesView');
        _setRows(List.of(_messages)..removeAt(duplicate));
        if (duplicate < index) index--;
      }
      _messageGuids[index] = newKey;
      _partIds.remove(oldKey);
      // Rename the message's rows, and their GlobalKeys, so they keep their state
      for (int i = 0; i < _rows.length; i++) {
        final row = _rows[i];
        if (row.messageIndex != index) continue;
        final renamed = row.withKey(_rowKeyOf(newKey, row.partId));
        final rowKey = _rowGlobalKeys.remove(row.key);
        if (rowKey != null) _rowGlobalKeys[renamed.key] = rowKey;
        _rows[i] = renamed;
        _rowKeys[i] = renamed.key;
      }
      animationOrchestrator.renameGuid(oldKey, newKey);
      controller.sendLanding.renameGuid(oldKey, newKey);
    }
    _messages[index] = message;

    // The messages either side keep their own reference to this one as a neighbour; point them at the new object
    if (isMessagesServiceInitialized) {
      if (index > 0) messageService.getMessageStateIfExists(_messageGuids[index - 1])?.oldMessage = message;
      if (index + 1 < _messageGuids.length) {
        messageService.getMessageStateIfExists(_messageGuids[index + 1])?.newMessage = message;
      }
    }

    // The update may have changed which parts it shows (an edit, an unsend, attachments arriving)
    _partIds.remove(newKey);
    final current = [
      for (final row in _rows)
        if (row.messageIndex == index) row.key,
    ];
    final wanted = [for (final row in _rowsOf(message, index, newKey)) row.key];
    if (!listEquals(current, wanted)) _setRows(List.of(_messages));
    Logger.debug("handleUpdatedMessage: Updated message at index $index");
  }

  /// A row found its message's parts no longer match the rows it was given; redo the rows.
  void _partsChanged() {
    if (!mounted || !isMessagesServiceInitialized) return;
    _partIds.clear();
    _setRows(List.of(_messages));
  }

  /// The laid-out height of a row's widget, if it has one.
  double? _rowHeight(String key) {
    final box = _rowGlobalKeys[key]?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box.size.height : null;
  }

  Widget _buildQuickAction(String text, {Function()? onTap}) => Builder(
        builder: (actionContext) {
          final theme = Theme.of(actionContext);
          final hasBackground =
              ChatsSvc.getChatState(controller.chat.guid)?.hasCustomWallpaper ?? false;
          return Container(
            margin: const EdgeInsets.all(5),
            decoration: hasBackground
                ? BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(19),
                  )
                : BoxDecoration(
                    border: Border.all(
                      width: 2,
                      style: BorderStyle.solid,
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                    borderRadius: BorderRadius.circular(19),
                  ),
            child: InkWell(
              borderRadius: BorderRadius.circular(19),
              onTap: onTap ??
                  () {
                    OutgoingMsgHandler.queue(OutgoingMessage(
                      chat: controller.chat,
                      message: Message(
                        text: text,
                        dateCreated: DateTime.now(),
                        hasAttachments: false,
                        isFromMe: true,
                        handleId: 0,
                      ),
                    ));
                  },
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 1.5, left: 13.0, right: 13.0),
                  child: Obx(() => RichText(
                        text: TextSpan(
                          children: MessageHelper.buildEmojiText(
                            jumpingToOldestUnread.value && text == "Jump to oldest unread"
                                ? "Jumping to oldest unread..."
                                : text,
                            theme.extension<BubbleText>()!.bubbleText,
                          ),
                        ),
                      )),
                ),
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    // For anything rows don't list as an input, such as the theme
    _builtRows.clear();
    return DropTarget(
      // desktop_drop 0.7 releases Android's URI permission before Dart can read a drop, so nothing would attach.
      // Upstream 0.9 fixes it but needs cross_file 0.4, which the pickers and share_plus don't support yet.
      enable: !Platform.isAndroid,
      onDragEntered: (DropEventDetails details) => dropZoneManager.onDropOver(details),
      onDragUpdated: (DropEventDetails details) => dropZoneManager.onDropOver(details),
      onDragExited: (DropEventDetails details) => dropZoneManager.onDropLeave(details),
      onDragDone: (DropDoneDetails details) async => await dropZoneManager.onPerformDrop(details, controller),
      child: GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          onHorizontalDragUpdate: (details) {
            if (controller.isCollectionDragging) return;
            if (iOS && !kIsWeb && !kIsDesktop) {
              // Setting the value stops a snap-back still running
              _timestampDrawer.value = (_timestampDrawer.value - details.delta.dx * 0.3)
                  .clamp(0.0, TranscriptMetrics.current.timestampDrawerWidth);
            }
          },
          onHorizontalDragEnd: (_) => _closeTimestampDrawer(),
          onHorizontalDragCancel: _closeTimestampDrawer,
          child: Stack(
            children: [
              Obx(
                // Only the drag-over dim animates: an animating opacity paints the whole list, images included,
                // through an offscreen layer, which is worth it for a drag but not on every chat open
                () => TweenAnimationBuilder<double>(
                  tween: Tween(end: dropZoneManager.dragging.value ? 0.3 : 1),
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeIn,
                  builder: (context, dim, child) =>
                      Opacity(opacity: _messages.isEmpty && widget.customService == null ? 0 : dim, child: child),
                  child: DeferredPointerHandler(
                    child: ScrollbarWrapper(
                      reverse: true,
                      controller: scrollController,
                      showScrollbar: true,
                      child: NotificationListener<Notification>(
                        onNotification: _onScrollNotification,
                        child: CustomScrollView(
                          controller: scrollController,
                          reverse: true,
                          physics: _FlingTargetPhysics(onFling: _onFling, parent: ThemeSwitcher.getScrollPhysics()),
                          // Rows (MessagePartRow / MessageHolder) implement AutomaticKeepAliveClientMixin, so
                          // already-built messages survive scrolling arbitrarily far away without needing a large
                          // cache extent (which forces eager build/layout of everything within its
                          // window on every layout pass. A 10k px extent visibly stuttered chat open
                          // for exactly that reason). This is just a small bump over the 250px default
                          // for minor smoothing of local scroll gestures.
                          scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                          slivers: <Widget>[
                            SliverToBoxAdapter(
                              child: ConversationPillsRow(
                                controller: controller,
                                smartReplies: smartRepliesManager.smartReplies,
                                quickActions: quickActions,
                              ),
                            ),
                            if (!chat.isGroup && chat.isIMessage)
                              SliverToBoxAdapter(
                                child: NotificationsSilencedBanner(
                                  controller: controller,
                                  latestMessage: _newestMessage,
                                ),
                              ),
                            SliverToBoxAdapter(
                              child: TypingIndicatorRow(
                                controller: controller,
                              ),
                            ),
                            if (_messages.isEmpty)
                              const SliverToBoxAdapter(
                                child: Loader(text: "Loading surrounding message context..."),
                              ),
                            ThreadLineSliver(
                              enabled: iOS,
                              color: context.theme.colorScheme.surfaceContainerHighest,
                              metrics: TranscriptMetrics.current,
                              drawer: _timestampDrawer,
                              dynamics: _dynamics,
                              sliver: SliverAnimatedList(
                                  key: _listKey,
                                  initialItemCount: _rows.length + 1,
                                  itemBuilder: (BuildContext context, int index, Animation<double> animation) {
                                    try {
                                      // Older messages load from scroll notifications (_onScrollNotification)
                                      if (index >= _rows.length) {
                                        if (!noMoreMessages && handlersInitialized && index == _rows.length) {
                                          return const Loader();
                                        }

                                        return const SizedBox.shrink();
                                      }

                                      final row = _rows[index];
                                      final messageIndex = row.messageIndex;
                                      final message = _messages[messageIndex];
                                      final olderMessage =
                                          messageIndex + 1 < _messages.length ? _messages[messageIndex + 1] : null;
                                      final newerMessage = messageIndex > 0 ? _messages[messageIndex - 1] : null;
                                      final rowKey = _rowGlobalKeys.putIfAbsent(row.key, () => GlobalKey());
                                      // The gap between messages goes above a message's first part only; its parts
                                      // space themselves
                                      final gapAbove = row.isTop
                                          ? TranscriptSpacing.above(message, olderMessage, threadLines: iOS)
                                          : 0.0;
                                      final trackingFlight = controller.sendLanding.isTracking(message.guid);
                                      final animating = animationOrchestrator.isMessageAnimating(message) || trackingFlight;
                                      final quoted = messageService.quotedBy(message);
                                      final inputs = [
                                        index,
                                        row.partId,
                                        row.partIds,
                                        row.isTop,
                                        gapAbove,
                                        message,
                                        message.guid,
                                        messageService.getMessageStateIfExists(message.guid!),
                                        olderMessage,
                                        newerMessage,
                                        quoted,
                                        // A quoted message is only shown while it has a state
                                        quoted == null ? null : messageService.getMessageStateIfExists(quoted.guid!),
                                        SettingsSvc.settings.skin.value,
                                      ];
                                      final built = _builtRows[row.key];
                                      if (!animating && built != null && listEquals(built.inputs, inputs)) {
                                        return built.widget;
                                      }
                                      final messageWidget = RepaintBoundary(
                                        key: rowKey,
                                        child: AnimatedPadding(
                                          duration: const Duration(milliseconds: 100),
                                          padding: EdgeInsets.only(
                                            left: TranscriptMetrics.current.listEdgeInset,
                                            right: TranscriptMetrics.current.listEdgeInset,
                                            top: gapAbove,
                                          ),
                                          child: AutoScrollTag(
                                            // Stable across a GUID swap, so the row keeps its state
                                            key: ObjectKey(rowKey),
                                            index: index,
                                            controller: scrollController,
                                            highlightColor: context.theme.colorScheme.surface.withValues(alpha: 0.7),
                                            child: row.partId == null
                                                ? MessageHolder(
                                                    cvController: controller,
                                                    message: message,
                                                    oldMessage: olderMessage,
                                                    newMessage: newerMessage,
                                                  )
                                                : MessagePartRow(
                                                    cvController: controller,
                                                    message: message,
                                                    partId: row.partId!,
                                                    oldMessage: olderMessage,
                                                    newMessage: newerMessage,
                                                    expectedPartIds: row.partIds,
                                                    onPartsChanged: _partsChanged,
                                                  ),
                                          ),
                                        ),
                                      );

                                      Widget item = messageWidget;
                                      final insertion = animationOrchestrator.insertionOf(message);
                                      if (insertion != null) {
                                        item = animationOrchestrator.buildInsertion(
                                          insertion,
                                          child: messageWidget,
                                          animation: animation,
                                          landing: controller.sendLanding,
                                          guid: message.guid,
                                        );
                                      } else if (trackingFlight && message.guid != null) {
                                        // The list finished making room before the bubble landed; keep the row bound
                                        // to SendLanding until the handoff completes.
                                        item = FlownRowVisibility(
                                          landing: controller.sendLanding,
                                          guid: message.guid!,
                                          child: messageWidget,
                                        );
                                      }
                                      if (iOS && !kIsDesktop && !kIsWeb) {
                                        item = TranscriptDynamicsItem(
                                          dynamics: _dynamics,
                                          // Only parts of the same message stay locked together; separate messages
                                          // stretch independently like native iOS Messages even within a sender run
                                          continuesAbove: !row.isTop,
                                          gapAbove: gapAbove,
                                          child: item,
                                        );
                                      }
                                      if (!animating) _builtRows[row.key] = (inputs: inputs, widget: item);
                                      return item;
                                    } catch (e, stack) {
                                      Logger.error("Error in SliverAnimatedList itemBuilder at index $index",
                                          error: e, trace: stack);
                                      return SizedBox(
                                        key: ValueKey('error-$index'),
                                        height: 50,
                                        child: Center(
                                          child: Text('Error loading message at index $index'),
                                        ),
                                      );
                                    }
                                  },
                              ),
                            ),
                            const SliverPadding(
                              padding: EdgeInsets.all(70),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              DragDropOverlay(
                dragging: dropZoneManager.dragging,
              ),
              // Hidden from screen readers, which have the popup for this, here rather than in the bar: its tooltips are
              // drawn in this overlay, outside the bar, and would point at buttons the accessibility tree doesn't have
              if (kIsDesktop) Positioned.fill(child: ExcludeSemantics(child: Overlay(key: hoverBarOverlay))),
            ],
          )),
    );
  }
}

/// One list row: a displayed part of the message at [messageIndex] in `_messages`, or the whole message when
/// [partId] is null.
@immutable
class _TranscriptRow {
  const _TranscriptRow(this.messageIndex, this.key, this.partId, this.partIds, {required this.isTop});

  final int messageIndex;
  final String key;
  final int? partId;

  /// Every displayed part id of the message, top to bottom, as the rows were made.
  final List<int> partIds;

  /// The message's first part, the topmost of its rows: the gap to the message above goes here.
  final bool isTop;

  _TranscriptRow withKey(String key) => _TranscriptRow(messageIndex, key, partId, partIds, isTop: isTop);
}

/// What a deleted row leaves behind while the list closes its gap: the row's height, shrinking to nothing.
class _ClosingGap extends StatelessWidget {
  const _ClosingGap({required this.height, required this.animation});

  final double height;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => SizeTransition(
        sizeFactor: animation.drive(CurveTween(curve: Curves.easeInOut)),
        child: SizedBox(height: height, width: double.infinity),
      );
}

class Loader extends StatelessWidget {
  const Loader({super.key, this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Text(
            text ?? "Loading more messages...",
            style: context.theme.textTheme.labelLarge!.copyWith(color: context.theme.colorScheme.outline),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: SettingsSvc.settings.skin.value == Skins.iOS
              ? Theme(
                  data: ThemeData(
                    cupertinoOverrideTheme: const CupertinoThemeData(brightness: Brightness.dark),
                  ),
                  child: const CupertinoActivityIndicator(),
                )
              : const SizedBox(height: 20, width: 20, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        ),
      ],
    );
  }
}

/// [parent]'s physics, reporting each fling as it starts: where [onFling]'s simulation comes to rest is where the
/// fling will end.
class _FlingTargetPhysics extends ScrollPhysics {
  const _FlingTargetPhysics({required this.onFling, super.parent});

  final void Function(ScrollMetrics metrics, Simulation simulation) onFling;

  @override
  _FlingTargetPhysics applyTo(ScrollPhysics? ancestor) =>
      _FlingTargetPhysics(onFling: onFling, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final simulation = super.createBallisticSimulation(position, velocity);
    // A separate copy to predict with, so sampling it can't disturb the one that runs the fling
    final prediction = velocity == 0 ? null : super.createBallisticSimulation(position, velocity);
    if (prediction != null) onFling(position, prediction);
    return simulation;
  }
}
