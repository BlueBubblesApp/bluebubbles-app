import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:app_links/app_links.dart';
import 'package:bluebubbles/app/components/wallpaper/chat_wallpaper_type.dart';
import 'package:bluebubbles/app/components/wallpaper/wallpaper_config_codec.dart';
import 'package:bluebubbles/app/layouts/chat_creator/chat_creator.dart';
import 'package:bluebubbles/app/layouts/chat_creator/new_chat_creator.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/interfaces/chat_interface.dart';
import 'package:bluebubbles/services/backend/notifications/desktop_notification.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:bluebubbles/models/models.dart' show MessageSaveResult;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart' hide Response;
import 'package:universal_io/io.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
ChatsService get ChatsSvc => GetIt.I<ChatsService>();

class ChatsService {
  static const batchSize = 100;
  int currentCount = 0;
  int _maxSeenChatId = 0;
  int _initGeneration = 0;
  StreamSubscription? countSub;
  bool headless = false;

  final RxBool hasChats = false.obs;
  Completer<void> loadedAllChats = Completer();
  final RxBool loadedFirstChatBatch = false.obs;

  /// Global unread count across all chats
  final RxInt unreadCount = 0.obs;

  /// Map of chat states for granular reactivity
  /// Key is the chat GUID, value is the ChatState
  /// The map itself doesn't need to be Rx because the underlying ChatState fields are
  final Map<String, ChatState> chatStates = {};

  ChatState? _activeChat;
  ChatState? get activeChat => _activeChat;
  set activeChat(ChatState? value) {
    _activeChat = value;
    final guid = value?.chat.guid;
    if (activeChatGuid.value != guid) activeChatGuid.value = guid;
  }

  /// Reactive guid of the active chat. Tiles observe this for highlighting instead
  /// of a ChatState instance — it survives chatStates being cleared/rebuilt (reset,
  /// reload) and never diverges from a permanent tile controller's captured state.
  final RxnString activeChatGuid = RxnString();

  /// Sorted list of chats maintained for efficient access
  /// Updated on add/update using binary search insertion O(log n + n)
  /// instead of sorting entire list O(n log n) on every access
  final List<Chat> _sortedChats = [];

  /// Reactive counter that increments when chat list order changes
  /// Used to trigger UI rebuilds when chats are repositioned
  final RxInt chatListVersion = 0.obs;

  /// Currently selected conversation-list filter dimensions. Persisted to
  /// [Settings] only via an explicit "Save as Default" action in the filter
  /// sheet — see [saveChatListFiltersAsDefault].
  final Rx<ChatListFilters> chatListFilters = const ChatListFilters().obs;

  /// Filter selection captured the last time the "other chats" (ungrouped) chip
  /// was activated via [toggleUngroupedOnly], restored when it's toggled back
  /// off. Session-only — never persisted, and dropped once used.
  ChatListFilters? _filtersBeforeUngroupedOnly;

  /// The exact filter value [toggleUngroupedOnly] wrote when it activated the
  /// ungrouped chip. If the current selection no longer matches it, the user
  /// changed filters some other way in the meantime, so the snapshot above is
  /// discarded instead of clobbering that newer selection.
  ChatListFilters? _ungroupedOnlyApplied;

  /// Timer for debouncing chatListVersion updates to prevent rapid UI rebuilds
  Timer? _listVersionUpdateTimer;

  /// Listeners for redacted mode settings to update all ChatStates
  StreamSubscription? _redactedModeListener;
  StreamSubscription? _hideContactInfoListener;
  StreamSubscription? _hideMessageContentListener;
  StreamSubscription? _generateFakeAvatarsListener;
  StreamSubscription? _hideAttachmentsListener;

  /// Rebuilds the chat list whenever [CustomGroupsSvc.groups] changes (e.g.
  /// a chat added to/removed from a group via the conversation peek view),
  /// since the `customGroupIds` filter branch in [getFilteredChats] reads
  /// membership from there.
  StreamSubscription? _customGroupsListener;
  StreamSubscription<String>? _appLinksSub;
  final Map<String, StreamSubscription<bool>> _chatUnreadSubs = {};
  final Set<ChatState> _activeChatStates = {};
  bool _suppressUnreadRecalc = false;
  Future<void> _countSubChain = Future.value();

  // ========== Helper Getters (replacing direct chats access) ==========

  /// Get all chats as a list (non-reactive), sorted by pin index and latest message date
  /// Returns the pre-sorted list for O(1) access instead of O(n log n) sorting
  List<Chat> get allChats {
    return _sortedChats;
  }

  /// Check if chats list is empty
  bool get isEmpty {
    return chatStates.isEmpty;
  }

  /// Get number of chats
  int get length {
    return chatStates.length;
  }

  /// Find chat by GUID
  Chat? findChatByGuid(String guid) {
    return chatStates[guid]?.chat;
  }

  /// Find chat by chat identifier
  Chat? findChatByChatIdentifier(String chatIdentifier) {
    return chatStates.values.map((state) => state.chat).firstWhereOrNull((c) => c.chatIdentifier == chatIdentifier);
  }

  /// Get chat at specific index (from sorted list)
  Chat? getChatAtIndex(int index) {
    final sortedChats = getSortedChats();
    if (index < 0 || index >= sortedChats.length) return null;
    return sortedChats[index];
  }

  /// Get filtered chats (archived, unknown senders, pinned)
  List<Chat> getFilteredChats({
    bool? showArchived,
    bool? showUnknown,
    bool? pinnedOnly,
    bool? excludePinned,
    ChatListFilters? filters,
  }) {
    var chats = allChats;

    // Apply archived filter
    if (showArchived != null) {
      if (showArchived) {
        chats = chats.where((e) => e.isArchived ?? false).toList();
      } else {
        chats = chats.where((e) => !(e.isArchived ?? false)).toList();
      }
    }

    // Apply unknown senders filter
    if (showUnknown != null && SettingsSvc.settings.filterUnknownSenders.value) {
      if (showUnknown) {
        chats = chats.where((e) => !e.isGroup && e.handles.firstOrNull?.contacts.isEmpty != false).toList();
      } else {
        chats = chats
            .where((e) => e.isGroup || (!e.isGroup && e.handles.firstOrNull?.contacts.isNotEmpty == true))
            .toList();
      }
    }

    // Apply conversation-list filter dimensions (chip selections) — these combine with AND semantics.
    if (filters != null) {
      if (filters.readFilter == ChatReadFilter.unread) {
        // Read from ChatState rather than the Chat model directly — markAllAsRead()
        // updates ChatState.hasUnreadMessage instantly but writes the underlying
        // Chat.hasUnreadMessage field asynchronously via a background DB/HTTP call,
        // so the model field can briefly lag behind the reactive state.
        chats = chats
            .where((e) => getChatState(e.guid)?.hasUnreadMessage.value ?? (e.hasUnreadMessage ?? false))
            .toList();
      }

      // The legacy "Filter Unknown Senders" setting already siphons unknown-sender
      // chats into their own separate list (see the showUnknown block above and
      // Chat.shouldMuteNotification) — when it's on, it takes precedence over this
      // chip so the two mechanisms can't fight and produce a confusing empty list.
      if (!SettingsSvc.settings.filterUnknownSenders.value) {
        if (filters.senderFilter == ChatSenderFilter.known) {
          chats = chats
              .where((e) => e.isGroup || (!e.isGroup && e.handles.firstOrNull?.contacts.isNotEmpty == true))
              .toList();
        } else if (filters.senderFilter == ChatSenderFilter.unknown) {
          chats = chats.where((e) => !e.isGroup && e.handles.firstOrNull?.contacts.isEmpty != false).toList();
        }
      }

      if (filters.typeFilter == ChatTypeFilter.group) {
        chats = chats.where((e) => e.isGroup).toList();
      } else if (filters.typeFilter == ChatTypeFilter.direct) {
        chats = chats.where((e) => !e.isGroup).toList();
      }

      if (filters.muteFilter == ChatMuteFilter.muted) {
        chats = chats.where((e) => e.muteType != null).toList();
      } else if (filters.muteFilter == ChatMuteFilter.unmuted) {
        chats = chats.where((e) => e.muteType == null).toList();
      }

      if (filters.serviceFilter == ChatServiceFilter.iMessage) {
        chats = chats.where((e) => e.isIMessage).toList();
      } else if (filters.serviceFilter == ChatServiceFilter.other) {
        chats = chats.where((e) => !e.isIMessage).toList();
      }

      if (filters.customGroupIds.isNotEmpty) {
        // Sourced from CustomGroupsSvc.groups (refreshed on every
        // 'custom-groups-updated' event) so membership changes immediately
        // reflect in the filtered chat list.
        final matchingIds = CustomGroupsSvc.groups
            .where((g) => filters.customGroupIds.contains(g.id))
            .expand((g) => g.chatIds)
            .toSet();
        chats = chats.where((e) => e.id != null && matchingIds.contains(e.id)).toList();
      } else if (filters.showUngroupedOnly) {
        final groupedIds = CustomGroupsSvc.groups.expand((g) => g.chatIds).toSet();
        chats = chats.where((e) => e.id == null || !groupedIds.contains(e.id)).toList();
      }
    }

    // Apply pinned filter
    if (pinnedOnly == true) {
      chats = chats.where((e) => e.isPinned ?? false).toList();
    } else if (excludePinned == true) {
      chats = chats.where((e) => !(e.isPinned ?? false)).toList();
    }

    return chats;
  }

  /// [getFilteredChats] once, split into its pinned and unpinned chats, for a list that draws both: one filtering pass
  /// instead of one per half.
  ({List<Chat> pinned, List<Chat> unpinned}) getFilteredChatsSplit({
    bool? showArchived,
    bool? showUnknown,
    ChatListFilters? filters,
  }) {
    final pinned = <Chat>[];
    final unpinned = <Chat>[];
    for (final chat in getFilteredChats(showArchived: showArchived, showUnknown: showUnknown, filters: filters)) {
      ((chat.isPinned ?? false) ? pinned : unpinned).add(chat);
    }
    return (pinned: pinned, unpinned: unpinned);
  }

  /// Get only group chats
  List<Chat> get groupChats {
    return allChats.where((c) => c.isGroup).toList();
  }

  /// Pinned chats in pin order ([getSortedChats] already puts them first, ordered).
  List<Chat> get pinnedChats => getSortedChats().where((c) => c.isPinned ?? false).toList();

  /// Saves a new pin order. [visible] may be a filtered subset of the pins: the pins it leaves out keep their
  /// positions, and the visible ones fill the remaining positions in the new order.
  Future<void> reorderPins(List<Chat> visible) async {
    final pins = pinnedChats;
    final byGuid = {for (final chat in pins) chat.guid: chat};
    final ordered = mergePinOrder(
      pins.map((c) => c.guid).toList(),
      visible.where((c) => c.isPinned ?? false).map((c) => c.guid).toList(),
    ).map((guid) => byGuid[guid]!).toList();
    // Each changed chat's index before this reorder, to put back if the save fails.
    final previous = <Chat, int?>{};
    ordered.forEachIndexed((i, chat) {
      if (chat.pinIndex == i) return;
      previous[chat] = chat.pinIndex;
      _setPinIndex(chat, i);
    });
    if (previous.isEmpty) return;
    // Re-sort before saving so the grid shows the new order without waiting on the DB.
    _refreshPinOrder();
    final pinUpdates = <int, int?>{
      for (final chat in previous.keys)
        if (chat.id != null) chat.id!: chat.pinIndex,
    };
    try {
      await ChatRepo.updatePinOrder(pinUpdates);
    } catch (e, s) {
      Logger.error("Failed to save the pin order", error: e, trace: s, tag: "ChatsService");
      showToast("Failed to save the pin order!", isError: true);
      // Back to the order before the drag, so the pins show what the database has.
      previous.forEach(_setPinIndex);
      _refreshPinOrder();
    }
  }

  void _setPinIndex(Chat chat, int? index) {
    chat.pinIndex = index;
    chatStates[chat.guid]?.updatePinIndexInternal(index);
  }

  int get _nextPinIndex => pinnedChats.fold<int>(-1, (m, c) => max(m, c.pinIndex ?? -1)) + 1;

  /// Search chats by title
  List<Chat> searchChats(String query) {
    final normalizedQuery = query.toLowerCase().replaceAll(" ", "");
    return allChats
        .where((element) => element.getTitle().toLowerCase().replaceAll(" ", "").contains(normalizedQuery))
        .toList();
  }

  /// Get next chat in sorted list (for keyboard navigation)
  Chat? getNextChat(String currentGuid) {
    final sortedChats = getSortedChats();
    final index = sortedChats.indexWhere((e) => e.guid == currentGuid);
    if (index > -1 && index < sortedChats.length - 1) {
      return sortedChats[index + 1];
    }
    return null;
  }

  /// Get previous chat in sorted list (for keyboard navigation)
  Chat? getPreviousChat(String currentGuid) {
    final sortedChats = getSortedChats();
    final index = sortedChats.indexWhere((e) => e.guid == currentGuid);
    if (index > 0 && index < sortedChats.length) {
      return sortedChats[index - 1];
    }
    return null;
  }

  void initDbWatchers() {
    if (headless) return;
    countSub?.cancel();
    // Watch for newly inserted active chats via reactive count stream and fetch
    // every chat inserted past _maxSeenChatId so multi-chat bursts never drop rows.
    countSub = ChatRepo.watchActiveChatCount().listen((newCount) {
      _countSubChain = _countSubChain
          .then((_) async {
            if (!SettingsSvc.settings.finishedSetup.value) return;
            if (newCount > currentCount) {
              final newChats = await ChatRepo.findActiveAfterId(_maxSeenChatId);
              for (var chat in newChats) {
                if (chat.id != null && chat.id! > _maxSeenChatId) {
                  _maxSeenChatId = chat.id!;
                }
                if (chat.latestMessageDate == null || chat.latestMessageDate!.millisecondsSinceEpoch == 0) {
                  // Wait briefly for addMessageToChat to land.
                  await Future.delayed(const Duration(milliseconds: 500));
                  chat = (await ChatRepo.findByGuid(chat.guid)) ?? chat;
                }
                await addChat(chat, immediate: true);
              }
              if (newChats.isNotEmpty) {
                hasChats.value = true;
              }
            }
            currentCount = newCount;
          })
          .catchError((Object e, StackTrace s) {
            Logger.warn('Failed to process active chat count change', error: e, trace: s, tag: 'ChatsService');
          });
    });
  }

  Future<void> init({bool force = false, bool headless = false}) async {
    this.headless = headless;
    if ((!force && !SettingsSvc.settings.finishedSetup.value) || headless) return;
    Logger.info("Fetching chats...", tag: "ChatBloc");

    reset();
    final int gen = _initGeneration;

    // Preload the saved default filter selection (if any) — independent of
    // chat count, so set this up unconditionally.
    _loadDefaultChatListFilters();

    // Get current count from Drift database
    currentCount = await getChatCount() ?? 0;
    if (gen != _initGeneration) return;

    if (currentCount != 0) {
      hasChats.value = true;
    } else {
      loadedFirstChatBatch.value = true;
      if (!loadedAllChats.isCompleted) {
        loadedAllChats.complete();
      }
      _setupPostInitListeners();
      return;
    }

    // Clear existing chats to avoid duplicates on re-init
    if (chatStates.isNotEmpty) {
      chatStates.clear();
      _sortedChats.clear();
    }

    final batches = (currentCount / batchSize).ceil();
    for (int i = 0; i < batches; i++) {
      final chatBatch = await ChatRepo.getActiveChats(limit: batchSize, offset: i * batchSize);
      if (gen != _initGeneration) return;

      // Insert each chat at the correct position using binary search
      // This maintains proper ordering including pinIndex which DB queries cannot handle
      for (Chat c in chatBatch) {
        if (c.id != null && c.id! > _maxSeenChatId) {
          _maxSeenChatId = c.id!;
        }
        if (chatStates.containsKey(c.guid)) continue;

        // Create ChatState and add to map
        final state = chatStates[c.guid] = _buildChatState(c);
        _setupChatStateListeners(state);

        if (activeChatGuid.value == c.guid) {
          _activeChat = state;
          state.updateActiveAndAliveInternal(true);
        }

        // Add to sorted list
        _insertChatSorted(c);
      }
      loadedFirstChatBatch.value = true;
      // Increment chatListVersion after every batch so the UI rebuilds for each batch,
      // not just the first. loadedFirstChatBatch only fires once (false→true), so
      // subsequent batches would otherwise silently mutate _sortedChats with no Obx signal.
      _scheduleListVersionUpdate();
    }

    if (gen != _initGeneration) return;
    if (!loadedAllChats.isCompleted) {
      loadedAllChats.complete();
    }
    Logger.info("Finished fetching chats (${chatStates.length}).", tag: "ChatBloc");

    // Calculate initial unread count now that all chat states are populated.
    // The listener only fires on changes, so we need an explicit call here to
    // seed the badge with the correct value before any message is received.
    _recalculateUnreadCount();

    if (Capabilities.isDesktopOs) {
      unawaited(
        DesktopNotifications.cancelStale(
          keepGroups: chatStates.values.where((s) => s.hasUnreadMessage.value).map((s) => s.chat.guid).toList(),
          keep: NotificationsService.isReminderId,
        ),
      );
    }

    // Initialize watchers and reactive listeners AFTER loading all chats to avoid duplicates
    _setupPostInitListeners();
  }

  void _setupPostInitListeners() {
    initDbWatchers();

    // Set up global listeners for redacted mode settings
    _setupRedactedModeListeners();

    // Rebuild the chat list whenever custom-group membership changes.
    _customGroupsListener?.cancel();
    if (GetIt.I.isRegistered<CustomGroupsService>()) {
      _customGroupsListener = CustomGroupsSvc.groups.listen((_) => _scheduleListVersionUpdate());
    }

    if (Capabilities.isDesktopOs) {
      /* ----- IMESSAGE:// HANDLER ----- */
      _appLinksSub?.cancel();
      final appLinks = AppLinks();
      _appLinksSub = appLinks.stringLinkStream.listen((String string) async {
        // Second instances forward their argument here, including COM launches the toast forwarder couldn't handle.
        Logger.info("Received app link: $string", tag: "ChatsService");
        if (!string.startsWith("imessage://")) return;
        final uri = Uri.tryParse(
          string
              .replaceFirst("imessage://", "imessage:")
              .replaceFirst("&body=", "?body=")
              .replaceFirst(RegExp(r'/$'), ''),
        );
        if (uri == null) return;

        final address = uri.path;
        final handle = await HandleRepo.findByUniqueKey("$address/iMessage");
        await NavigationSvc.pushAndRemoveUntil(
          Get.context!,
          NewChatCreator(
            initialSelected: [SelectedContact(displayName: handle?.displayName ?? address, address: address)],
            initialText: uri.queryParameters['body'],
          ),
          (route) => route.isFirst,
        );
      });
    }
  }

  /// Get ChatState for a specific chat GUID
  ChatState? getChatState(String guid) {
    return chatStates[guid];
  }

  ChatState _buildChatState(Chat chat) {
    final state = ChatState(chat);
    if (chat.customBackgroundPath == null && Capabilities.hasLocalFileSystem) {
      unawaited(_hydrateLegacyChatBackground(chat.guid));
    }
    return state;
  }

  /// Lazily checks for legacy disk-only chat backgrounds created before
  /// `Chat.customBackgroundPath` was persisted in the DB, then backfills the DB
  /// once so future launches avoid disk scans completely.
  Future<void> _hydrateLegacyChatBackground(String chatGuid) async {
    try {
      final path = await FilesystemSvc.getExistingChatBackgroundPathAsync(chatGuid);
      if (path == null) return;
      final state = getChatState(chatGuid);
      if (state == null) return;
      if (state.customBackgroundPath.value == null) {
        state.updateCustomBackgroundPathInternal(path);
        state.updateWallpaperTypeInternal(ChatWallpaperType.resolve(state.chat.wallpaperType, path));
      }
      if (state.chat.customBackgroundPath != path) {
        state.chat.customBackgroundPath = path;
        await ChatRepo.upsertChat(state.chat, updateFields: const {ChatUpdateField.customBackgroundPath});
      }
    } catch (_) {}
  }

  /// Returns the [ChatState] for [chat], creating a bare one if it doesn't exist yet.
  ///
  /// Used by [ConversationView] to obtain a state instance before the chat list
  /// has fully loaded (e.g. opened via deep-link or chat creator). The returned
  /// state is cached in [chatStates] so subsequent lookups return the same instance.
  ChatState getOrCreateChatState(Chat chat) {
    return chatStates.putIfAbsent(chat.guid, () => _buildChatState(chat));
  }

  /// Set up listeners on a ChatState to track unread count changes
  void _setupChatStateListeners(ChatState chatState) {
    final guid = chatState.chat.guid;
    _chatUnreadSubs.remove(guid)?.cancel();
    // Listen to hasUnreadMessage changes to update global unread count
    _chatUnreadSubs[guid] = chatState.hasUnreadMessage.listen((hasUnread) {
      if (!_suppressUnreadRecalc) {
        _recalculateUnreadCount();
      }
    });
  }

  /// The filter selection currently saved as default (see
  /// [saveChatListFiltersAsDefault]). Falls back to [ChatListFilters]'s
  /// built-in defaults if nothing has been explicitly saved.
  ChatListFilters get savedDefaultChatListFilters {
    final saved = SettingsSvc.settings.savedChatFilters.value;
    return saved.isEmpty ? const ChatListFilters() : ChatListFilters.fromSettingsMap(saved);
  }

  /// Loads the saved default filter selection (if one was explicitly saved via
  /// [saveChatListFiltersAsDefault]). If nothing has been saved, the chat list
  /// opens with no active filter, same as a fresh install. Also prunes any
  /// custom-group ids that no longer exist — this runs after
  /// [CustomGroupsSvc] has already loaded (see [CustomGroupsService.init]),
  /// unlike [pruneStaleCustomGroupIds]'s other call site during that same
  /// boot sequence, which runs before this filter is loaded and so has
  /// nothing yet to prune.
  void _loadDefaultChatListFilters() {
    chatListFilters.value = savedDefaultChatListFilters;
    pruneStaleCustomGroupIds();
  }

  /// Persists the current [chatListFilters] selection as the default applied on
  /// every future launch, overriding whatever was previously saved. If nothing
  /// is actively filtered (every dimension at its default value), clears the
  /// saved default instead, since there's nothing meaningful to restore.
  void saveChatListFiltersAsDefault() {
    final filters = chatListFilters.value;
    SettingsSvc.settings.savedChatFilters.value = filters.hasActiveFilter ? filters.toSettingsMap() : {};
    unawaited(SettingsSvc.settings.saveOneAsync('savedChatFilters'));
  }

  /// Drops any [ChatListFilters.customGroupIds] that no longer correspond to
  /// an existing [CustomGroup] (e.g. the group was deleted). Called once at
  /// boot (after [CustomGroupsSvc] has loaded) and every time
  /// [CustomGroupsSvc] refreshes in response to a `custom-groups-updated`
  /// event, so a deleted group's id can never sit "active" in the filter.
  void pruneStaleCustomGroupIds() {
    if (!GetIt.I.isRegistered<CustomGroupsService>()) return;
    final validIds = CustomGroupsSvc.groups.map((g) => g.id!).toSet();
    final current = chatListFilters.value;
    final pruned = current.customGroupIds.intersection(validIds);
    if (pruned.length != current.customGroupIds.length) {
      chatListFilters.value = current.copyWith(customGroupIds: pruned);
    }
    // The stash held for the ungrouped chip isn't in `chatListFilters` yet, so
    // prune it separately — otherwise toggling the chip back off could restore
    // a group that has since been deleted.
    final stash = _filtersBeforeUngroupedOnly;
    if (stash != null) {
      final prunedStash = stash.customGroupIds.intersection(validIds);
      if (prunedStash.length != stash.customGroupIds.length) {
        _filtersBeforeUngroupedOnly = stash.copyWith(customGroupIds: prunedStash);
      }
    }
  }

  /// Toggles the "other chats" (ungrouped) filter used by the custom group
  /// chip row.
  ///
  /// Turning it on stashes whatever was selected beforehand (typically one or
  /// more custom groups) and replaces it with the ungrouped-only selection;
  /// turning it back off restores that stash, so a quick peek at ungrouped
  /// chats doesn't cost the user their previous filter. The stash is only
  /// honored if the filters still match what was applied on activation — any
  /// change made elsewhere (the filter sheet, another chip, "Clear Filters")
  /// wins, and toggling off then just drops the ungrouped flag.
  void toggleUngroupedOnly() {
    final current = chatListFilters.value;
    if (current.showUngroupedOnly) {
      final restore = current == _ungroupedOnlyApplied ? _filtersBeforeUngroupedOnly : null;
      _filtersBeforeUngroupedOnly = null;
      _ungroupedOnlyApplied = null;
      chatListFilters.value = restore ?? current.copyWith(showUngroupedOnly: false);
    } else {
      _filtersBeforeUngroupedOnly = current;
      final applied = current.copyWith(customGroupIds: <int>{}, showUngroupedOnly: true);
      _ungroupedOnlyApplied = applied;
      chatListFilters.value = applied;
    }
  }

  /// Set up global listeners for redacted mode settings that update all chat states
  void _setupRedactedModeListeners() {
    // Cancel existing listeners if any
    _redactedModeListener?.cancel();
    _hideContactInfoListener?.cancel();
    _hideMessageContentListener?.cancel();
    _generateFakeAvatarsListener?.cancel();
    _hideAttachmentsListener?.cancel();

    // Listen to redacted mode master toggle - when enabled, redact all chats; when disabled, unredact all
    _redactedModeListener = SettingsSvc.settings.redactedMode.listen((enabled) {
      for (final chatState in chatStates.values) {
        if (enabled) {
          chatState.redactFields();
        } else {
          chatState.unredactFields();
        }
      }
    });

    // Listen to hideContactInfo toggle - only affects contact info fields
    _hideContactInfoListener = SettingsSvc.settings.hideContactInfo.listen((enabled) {
      for (final chatState in chatStates.values) {
        if (enabled) {
          chatState.redactContactInfo();
        } else {
          chatState.unredactContactInfo();
        }
      }
    });

    // Listen to hideMessageContent toggle - only affects subtitle/message text
    _hideMessageContentListener = SettingsSvc.settings.hideMessageContent.listen((enabled) {
      for (final chatState in chatStates.values) {
        if (enabled) {
          chatState.redactMessageContent();
        } else {
          chatState.unredactMessageContent();
        }
      }
    });

    // Listen to generateFakeAvatars toggle - only affects avatar field
    _generateFakeAvatarsListener = SettingsSvc.settings.generateFakeAvatars.listen((enabled) {
      for (final chatState in chatStates.values) {
        if (enabled) {
          chatState.redactAvatars();
        } else {
          chatState.unredactAvatars();
        }
      }
    });

    // Listen to hideAttachments toggle - updates shouldHideAttachments on all chat states
    _hideAttachmentsListener = SettingsSvc.settings.hideAttachments.listen((enabled) {
      final rm = SettingsSvc.settings.redactedMode.value;
      for (final chatState in chatStates.values) {
        chatState.updateShouldHideAttachmentsInternal(rm && enabled);
      }
    });
  }

  /// Recalculate the global unread count based on all chat states
  void _recalculateUnreadCount() {
    final count = chatStates.values.where((state) => state.hasUnreadMessage.value).length;
    if (unreadCount.value != count) {
      unreadCount.value = count;
    }
  }

  /// Schedule a debounced update to chatListVersion to prevent rapid UI rebuilds
  /// Debounces updates by 150ms - if multiple updates occur in rapid succession,
  /// only the last one will trigger a UI rebuild
  /// If [immediate] is true, bypasses debouncing and updates immediately (for new messages)
  void _scheduleListVersionUpdate({bool immediate = false}) {
    if (immediate) {
      _listVersionUpdateTimer?.cancel();
      chatListVersion.value++;
    } else {
      _listVersionUpdateTimer?.cancel();
      _listVersionUpdateTimer = Timer(const Duration(milliseconds: 250), () {
        chatListVersion.value++;
      });
    }
  }

  /// Re-sort [_sortedChats] in-place and notify the chat list UI.
  ///
  /// Call this after bulk changes to what the list sorts on that were applied outside of the normal [updateChat] /
  /// [_repositionChat] path. A pin reorder only moves pins, so [reorderPins] re-sorts just them.
  /// The UI notification is deferred to the next frame so this is safe to call
  /// from [State.dispose] (while the widget tree may still be locked).
  void refreshSortOrder() {
    _sortedChats.sort(_sortCompare);
    _notifySortChanged();
  }

  /// [refreshSortOrder] for a change of pin indexes alone: pins always lead [_sortedChats], so only that prefix is
  /// re-sorted.
  void _refreshPinOrder() {
    final pinCount = _sortedChats.takeWhile((c) => c.isPinned ?? false).length;
    final pins = _sortedChats.sublist(0, pinCount)..sort(_sortCompare);
    _sortedChats.setRange(0, pinCount, pins);
    _notifySortChanged();
  }

  void _notifySortChanged() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduleListVersionUpdate(immediate: true);
    });
  }

  void close() {
    countSub?.cancel();
    _listVersionUpdateTimer?.cancel();
    _listVersionUpdateTimer = null;
    _redactedModeListener?.cancel();
    _hideContactInfoListener?.cancel();
    _hideMessageContentListener?.cancel();
    _generateFakeAvatarsListener?.cancel();
    _hideAttachmentsListener?.cancel();
    _customGroupsListener?.cancel();
    _appLinksSub?.cancel();
    _appLinksSub = null;
    for (final sub in _chatUnreadSubs.values) {
      sub.cancel();
    }
    _chatUnreadSubs.clear();
    for (final state in chatStates.values) {
      state.dispose();
    }
    chatStates.clear();
    _activeChatStates.clear();
  }

  /// Get sorted chats (pin index first, then by latest message date)
  /// Returns the pre-sorted list - sorting is maintained on add/update
  List<Chat> getSortedChats() {
    return _sortedChats;
  }

  /// State-aware sort comparison used by [_findInsertionIndex] and [refreshSortOrder].
  ///
  /// Pins first in [Chat.pinIndex] order, then everything else by latest message. The date comes from
  /// [chatStates] rather than [Chat.latestMessageDate], because the DB write for a new message may not
  /// have landed yet when the list is repositioned.
  int _sortCompare(Chat a, Chat b) {
    final byPin = comparePinOrder(
      aPinned: a.isPinned ?? false,
      aIndex: a.pinIndex,
      bPinned: b.isPinned ?? false,
      bIndex: b.pinIndex,
    );
    if (byPin != 0) return byPin;

    final aDate =
        chatStates[a.guid]?.latestMessage.value?.dateCreated ??
        a.latestMessageDate ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final bDate =
        chatStates[b.guid]?.latestMessage.value?.dateCreated ??
        b.latestMessageDate ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return -aDate.compareTo(bDate);
  }

  /// Find the correct insertion index for a chat using binary search
  /// Returns the index where the chat should be inserted to maintain sort order
  int _findInsertionIndex(Chat chat) {
    int left = 0;
    int right = _sortedChats.length;

    while (left < right) {
      final mid = (left + right) ~/ 2;
      final midChat = _sortedChats[mid];
      final comparison = _sortCompare(chat, midChat);

      if (comparison < 0) {
        right = mid;
      } else {
        left = mid + 1;
      }
    }

    return left;
  }

  /// Insert a chat into the sorted list at the correct position
  void _insertChatSorted(Chat chat) {
    final index = _findInsertionIndex(chat);
    _sortedChats.insert(index, chat);
  }

  /// Reposition a chat in the sorted list (used when chat is updated)
  /// If [immediate] is true, UI updates immediately; otherwise debounced (default: true for new messages)
  void _repositionChat(Chat chat, {bool immediate = true}) {
    // Find current position
    final currentIndex = _sortedChats.indexWhere((c) => c.guid == chat.guid);

    if (currentIndex == -1) {
      // Chat not found, just insert it
      _insertChatSorted(chat);
      return;
    }

    // Find where it should be (excluding current position)
    _sortedChats.removeAt(currentIndex);
    final newIndex = _findInsertionIndex(chat);

    // Only reposition if the index actually changed
    if (newIndex != currentIndex) {
      _sortedChats.insert(newIndex, chat);
      // Schedule UI rebuild (immediate for new messages, debounced for batch loads)
      _scheduleListVersionUpdate(immediate: immediate);
    } else {
      // Put it back in the same position
      _sortedChats.insert(currentIndex, chat);
    }
  }

  bool updateChat(Chat updated, {bool override = false, bool immediate = true}) {
    if (headless) return false;

    final state = chatStates[updated.guid];
    if (state != null) {
      final currentLatestMessage = state.latestMessage.value;
      final currentPinIndex = state.pinIndex.value;
      final currentIsPinned = state.isPinned.value;

      // Check if sort-order-relevant fields have changed
      final latestMessageChanged =
          updated.latestMessage?.guid != currentLatestMessage?.guid ||
          updated.latestMessageDate != currentLatestMessage?.dateCreated;
      final latestMessageTimestampChanged = updated.latestMessageDate != currentLatestMessage?.dateCreated;
      final pinIndexChanged = updated.pinIndex != currentPinIndex;
      final isPinnedChanged = (updated.isPinned ?? false) != currentIsPinned;
      final sortOrderChanged =
          latestMessageChanged || latestMessageTimestampChanged || pinIndexChanged || isPinnedChanged;

      if (updated != state.chat || override) {
        state.updateFromChat(updated);
      }

      if (sortOrderChanged || override) {
        _repositionChat(state.chat, immediate: immediate);
      }

      return true;
    }

    return false;
  }

  void updateChats(List<Chat> updatedChats, {bool override = false}) {
    for (Chat c in updatedChats) {
      updateChat(c, override: override);
    }
  }

  Future<void> addChat(Chat toAdd, {bool immediate = false}) async {
    if (headless) return;
    if (toAdd.id != null && toAdd.id! > _maxSeenChatId) {
      _maxSeenChatId = toAdd.id!;
    }
    // Check if chat already exists
    if (chatStates.containsKey(toAdd.guid)) {
      // Update existing chat instead (debounced during init, immediate for new chats)
      updateChat(toAdd, override: true, immediate: immediate);
      return;
    }

    // Create new ChatState and add to map
    chatStates[toAdd.guid] = _buildChatState(toAdd);
    _setupChatStateListeners(chatStates[toAdd.guid]!);

    // Insert into sorted list at correct position
    _insertChatSorted(toAdd);
    _recalculateUnreadCount();

    // _sortedChats isn't reactive; bump the list version so the UI rebuilds.
    _scheduleListVersionUpdate(immediate: immediate);
  }

  void removeChat(Chat toRemove) {
    if (headless) return;
    _chatUnreadSubs.remove(toRemove.guid)?.cancel();
    final removed = chatStates.remove(toRemove.guid);
    if (removed != null) {
      _activeChatStates.remove(removed);
      removed.dispose();
    }
    _sortedChats.removeWhere((c) => c.guid == toRemove.guid);
    _recalculateUnreadCount();
    _scheduleListVersionUpdate(immediate: true);
  }

  /// Marks unread chats as read. When [chatGuids] is provided, only chats in
  /// that set are affected (e.g. the currently filtered/visible subset) —
  /// otherwise every unread chat is marked, regardless of any active filter.
  Future<void> markAllAsRead({Set<String>? chatGuids}) async {
    try {
      // Phase 1: instant UI update from in-memory state — no DB query needed.
      // Suppress per-item unread recalculation so marking K chats is O(K + N), not O(K * N).
      final unreadStates = chatStates.values
          .where((s) => s.hasUnreadMessage.value && (chatGuids == null || chatGuids.contains(s.chat.guid)))
          .toList();
      final chatIds = <int>[];

      _suppressUnreadRecalc = true;
      try {
        for (final state in unreadStates) {
          state.hasUnreadMessage.value = false;
          state.chat.hasUnreadMessage = false;
          final id = state.chat.id;
          if (id != null) {
            chatIds.add(id);
            if (Capabilities.isMobileOs) {
              MethodChannelSvc.actions.deleteNotification(
                notificationId: id,
                tag: NotificationsService.NEW_MESSAGE_TAG,
                keepBubble: true,
              );
            }
          }
        }
      } finally {
        _suppressUnreadRecalc = false;
      }
      _recalculateUnreadCount();

      if (chatIds.isEmpty) return;

      // Phase 2: DB write via Drift + optional server Private API mark-read calls
      await ChatRepo.markAllRead(chatIds);
      final shouldMark =
          SettingsSvc.settings.enablePrivateAPI.value && SettingsSvc.settings.privateMarkChatAsRead.value;
      if (shouldMark) {
        for (final state in unreadStates) {
          await HttpSvc.chat.markRead(state.chat.guid);
        }
      }
    } catch (e, stack) {
      Logger.error("Error marking all chats as read", error: e, trace: stack, tag: "ChatsService");
      showToast("Failed to mark all chats as read!", isError: true);
    }
  }

  Future<void> updateShareTargets() async {
    if (Capabilities.isAndroid) {
      StartupTasks.waitForUI().then((_) async {
        // Create a snapshot to avoid concurrent modification during iteration
        final chatList = getSortedChats();
        final chatSnapshot = chatList.where((e) => !isNullOrEmpty(e.displayName ?? e.chatIdentifier)).take(4).toList();
        for (Chat c in chatSnapshot) {
          await MethodChannelSvc.actions.pushShareTarget(
            title: c.getTitle(),
            guid: c.guid,
            icon: await avatarAsBytes(chat: c, quality: 256),
          );
        }
      });
    }
  }

  /// Fetch chat information from the server
  Future<Chat?> fetchChat(String chatGuid, {withParticipants = true, withLastMessage = false}) async {
    Logger.info("Fetching full chat metadata from server.", tag: "Fetch-Chat");

    final withQuery = <String>[];
    if (withParticipants) withQuery.add("participants");
    if (withLastMessage) withQuery.add("lastmessage");

    final response = await HttpSvc.chat.fetchOne(chatGuid, withQuery: withQuery.join(",")).catchError((err, stack) {
      Logger.error("Failed to fetch chat metadata!", error: err, trace: stack, tag: "Fetch-Chat");
      return Response(requestOptions: RequestOptions(path: ''));
    });

    if (response.statusCode == 200 && response.data["data"] != null) {
      Map<String, dynamic> chatData = response.data["data"];

      Logger.info("Got updated chat metadata from server. Saving.", tag: "Fetch-Chat");
      return (await ChatInterface.bulkSyncChats(chatsData: [chatData])).chats.firstOrNull;
    }

    return null;
  }

  Future<List<Chat>> getChats({
    bool withParticipants = false,
    bool withLastMessage = false,
    int offset = 0,
    int limit = 100,
  }) async {
    final withQuery = <String>[];
    if (withParticipants) withQuery.add("participants");
    if (withLastMessage) withQuery.add("lastmessage");

    final response = await HttpSvc.chat
        .query(withQuery: withQuery, offset: offset, limit: limit, sort: withLastMessage ? "lastmessage" : null)
        .catchError((err, stack) {
          Logger.error("Failed to fetch chats!", error: err, trace: stack, tag: "Fetch-Chat");
          return Response(requestOptions: RequestOptions(path: ''));
        });

    if (response.statusCode != 200 || response.data is! Map || response.data["data"] is! List) {
      return [];
    }

    // parse chats from the response
    final chats = <Chat>[];
    for (var item in response.data["data"]) {
      try {
        var chat = Chat.fromMap(item);
        chats.add(chat);
      } catch (ex) {
        chats.add(Chat(guid: "ERROR", displayName: item.toString()));
      }
    }

    return chats;
  }

  Future<List<dynamic>> getMessages(
    String guid, {
    bool withAttachment = true,
    bool withHandle = true,
    int offset = 0,
    int limit = 25,
    String sort = "DESC",
    int? after,
    int? before,
  }) async {
    Completer<List<dynamic>> completer = Completer();
    final withQuery = <String>[
      "message.attributedBody",
      "message.messageSummaryInfo",
      "message.payloadData",
      if (SettingsSvc.serverDetails.isV2Server) "message.appPayload",
    ];
    if (withAttachment) withQuery.add("attachment");
    if (withHandle) withQuery.add("handle");

    HttpSvc.chat
        .getMessages(
          guid,
          withQuery: withQuery.join(","),
          offset: offset,
          limit: limit,
          sort: sort,
          after: after,
          before: before,
        )
        .then((response) {
          if (!completer.isCompleted) completer.complete(response.data["data"]);
        })
        .catchError((err) {
          // completeError rejects null, so this must never resolve to one — a
          // server error body without a `message` key used to crash here rather
          // than surfacing the failure.
          final Object error =
              (err is Response ? err.data?["error"]?["message"] : null) ?? err?.toString() ?? 'Unknown error';
          if (!completer.isCompleted) completer.completeError(error);
        });

    return completer.future;
  }

  // ========== Chat Lifecycle Management Methods (migrated from ChatManager) ==========

  /// Set all chats to inactive synchronously
  void setAllInactiveSync({bool save = true, bool clearActive = true}) {
    Logger.debug('Setting chats to inactive (save: $save, clearActive: $clearActive)');

    String? skip;
    if (clearActive) {
      activeChat?.controller = null;
      activeChat = null;
    } else {
      skip = activeChat?.chat.guid;
    }

    final toDeactivate = _activeChatStates.where((s) => s.chat.guid != skip).toList();
    for (final state in toDeactivate) {
      state.updateActiveInternal(false);
      state.updateAliveInternal(false);
      _activeChatStates.remove(state);
    }

    if (save) {
      unawaited(PrefsSvc.messaging.clearLastOpenedChat());
    }
  }

  /// Set all chats to inactive asynchronously
  Future<void> setAllInactive() async {
    Logger.debug('Setting all chats to inactive');
    await PrefsSvc.messaging.clearLastOpenedChat();
    setAllInactiveSync(save: false);
  }

  /// Set a chat as the active chat
  Future<void> setActiveChat(Chat chat, {bool clearNotifications = true}) async {
    await PrefsSvc.messaging.setLastOpenedChat(chat.guid);
    setActiveChatSync(chat, clearNotifications: clearNotifications, save: false);
  }

  /// Set a chat as the active chat synchronously
  void setActiveChatSync(Chat chat, {bool clearNotifications = true, bool save = true}) {
    Logger.debug('Setting active chat to ${chat.guid} (${chat.displayName})');

    // Get or create the chat state
    final chatState = getOrCreateChatState(chat);

    // Set this chat as active
    activeChat = chatState;
    chatState.updateActiveAndAliveInternal(true);
    _activeChatStates.add(chatState);

    // Clear all other active chats to inactive in O(1)
    setAllInactiveSync(save: false, clearActive: false);

    if (clearNotifications) {
      // Defer the observable update to avoid updating during build phase
      Future.microtask(() {
        setChatHasUnread(chatState.chat, false, force: true);
      });
    }

    if (save) {
      unawaited(PrefsSvc.messaging.setLastOpenedChat(chat.guid));
    }
  }

  /// Set the active chat to dead (not alive)
  void setActiveToDead() {
    Logger.debug('Setting active chat to dead: ${activeChat?.chat.guid}');
    activeChat?.updateAliveInternal(false);
  }

  /// Set the active chat to alive
  void setActiveToAlive() {
    Logger.info('Setting active chat to alive: ${activeChat?.chat.guid}');
    activeChat?.updateAliveInternal(true);
  }

  /// Whether Settings, Find My or an opaque page covers the chat's open conversation view.
  ///
  /// Messages arriving while covered stay unread, since the user isn't reading them, so the chat is marked read when
  /// it's uncovered while still active and alive (as resuming the app does).
  void setChatCovered(Chat chat, bool covered) {
    final state = getOrCreateChatState(chat);
    final wasCovered = state.isCovered.value;
    state.updateCoveredInternal(covered);
    if (!wasCovered || covered) return;
    // Route observers can report the uncover mid-frame, and marking read updates observables the list is building from
    Future.microtask(() {
      if (state.isChatActive) return setChatHasUnread(state.chat, false);
    });
  }

  /// Check if a chat is currently active (active, alive and not covered)
  bool isChatActive(String guid) {
    final state = getChatState(guid);
    return state?.isChatActive ?? false;
  }

  // ========== End Chat Lifecycle Management ==========

  // ========== Chat Operations with Service Orchestration ==========

  /// Get active chat count from Drift.
  Future<int?> getChatCount() async {
    return ChatRepo.countActiveChats();
  }

  /// Delete a chat with full UI cleanup and service state management.
  /// Set [deleteHandles] to true to also remove the chat's participant handles.
  Future<void> deleteChat(Chat chat, {bool deleteHandles = false}) async {
    // Handle active chat cleanup
    if (activeChat?.chat.guid == chat.guid) {
      NavigationSvc.closeAllConversationView(Get.context!);
      await setAllInactive();
      await Future.delayed(const Duration(milliseconds: 500));
    }

    // Collect handle IDs before deleting the chat.
    // Only include handles that are not shared with any other chat — if a handle
    // participates in multiple chats, removing it would break those other chats.
    List<int> handleIds = <int>[];
    if (deleteHandles) {
      final otherChats = allChats.where((c) => c.guid != chat.guid).toList();
      final otherHandleIds = otherChats.expand((c) => c.handles).map((h) => h.id).whereType<int>().toSet();
      handleIds = chat.handles.map((e) => e.id).whereType<int>().where((id) => !otherHandleIds.contains(id)).toList();
    }

    // Perform the actual DB deletion (cascades messages, attachments, and junction rows)
    if (chat.id != null) {
      await ChatRepo.deleteChat(chat.id!);
    }
    for (final handleId in handleIds) {
      await HandleRepo.deleteById(handleId);
    }
    if (handleIds.isNotEmpty && GetIt.I.isRegistered<HandleService>()) {
      HandleSvc.removeHandleStates(handleIds);
    }
    await _clearChatPrefs(chat.guid);

    // Remove from service state
    removeChat(chat);
  }

  /// Forgets the prefs kept for [chatGuid]: its tapback emoji, its saved reply and being the chat to reopen.
  Future<void> _clearChatPrefs(String chatGuid) async {
    await PrefsSvc.messaging.clearChat(chatGuid);
    await PrefsSvc.messaging.saveReplyToMessageState(chatGuid: chatGuid, messageGuid: null, messagePart: null);
  }

  /// Performs a full messaging reset: wipes all Messages, Attachments, Chats,
  /// Handles, and Contacts (ContactV2) from the database, deletes all
  /// associated files from disk, and flushes every in-memory service cache
  /// tied to that data.
  ///
  /// Does NOT touch Settings, themes, FCM data, or scheduled messages. Does
  /// NOT show any confirmation UI — callers must confirm with the user
  /// before invoking this.
  Future<void> deleteAllMessagingData() async {
    // Close any active conversation view first (mirrors deleteChat() above).
    if (activeChat != null) {
      NavigationSvc.closeAllConversationView(Get.context!);
      await setAllInactive();
      await Future.delayed(const Duration(milliseconds: 500));
    }

    // Capture currently-registered per-chat MessagesService tags before
    // init() below clears chatStates — it's our only enumeration source.
    final chatGuids = chatStates.keys.toList();

    await Database.resetMessagingData();
    await FilesystemSvc.deleteCacheDirectories();
    await clearRemoteLibraryCaches();

    for (final guid in chatGuids) {
      maybeFindMessagesSvc(guid)?.close(force: true);
    }
    // By key, so chats that were never loaded (or were deleted before their prefs were cleared) go too
    await PrefsSvc.messaging.clearAllChats();
    await PrefsSvc.messaging.clearAllReplyToMessageStates();
    HandleSvc.reset();
    unreadCount.value = 0;

    // Use init() rather than reset() so the empty-database case is handled
    // correctly: reset() alone leaves loadedFirstChatBatch=false forever since
    // there are no chats left to trigger the "batch loaded" codepath, which
    // left the conversation list stuck on "Loading chats..." indefinitely.
    // init(force: true) calls reset() internally and then, for a zero-chat
    // database, sets loadedFirstChatBatch=true and re-initializes DB watchers
    // (same codepath FullSyncManager.complete() uses after a full resync).
    await init(force: true);
    if (GetIt.I.isRegistered<CustomGroupsService>()) {
      await CustomGroupsSvc.refresh();
    }
  }

  /// Soft delete a chat with full UI cleanup and service state management
  Future<void> softDeleteChat(Chat chat) async {
    // Handle active chat cleanup
    if (activeChat?.chat.guid == chat.guid) {
      NavigationSvc.closeAllConversationView(Get.context!);
      await setAllInactive();
      await Future.delayed(const Duration(milliseconds: 500));
    }

    final deletedAt = DateTime.now().toUtc();
    // The DB row's draft is cleared, and this object can be reused if the chat comes back
    chat.dateDeleted = deletedAt;
    chat.hasUnreadMessage = false;
    chat.textFieldText = null;
    chat.textFieldRuns = null;
    chat.textFieldAttachments = [];

    // Perform the actual DB soft delete + transcript clear
    await ChatRepo.upsertChat(
      chat,
      updateFields: const {
        ChatUpdateField.dateDeleted,
        ChatUpdateField.hasUnreadMessage,
        ChatUpdateField.textFieldText,
        ChatUpdateField.textFieldAttachments,
      },
    );
    if (chat.id != null) {
      await ChatRepo.clearTranscript(chat.id!, deletedAt: deletedAt);
    }

    // Its transcript is gone, so what was kept for it goes too
    await _clearChatPrefs(chat.guid);

    // Propagate dateDeleted to ChatState before removing it so any live
    // listeners (e.g. ConversationTileController) can react reactively.
    getChatState(chat.guid)?.updateDateDeletedInternal(deletedAt);

    // Remove from service state
    removeChat(chat);
  }

  /// Undelete a chat
  Future<void> unDeleteChat(Chat chat) async {
    chat.dateDeleted = null;
    await ChatRepo.unDelete(chat.guid);
  }

  /// Toggle chat pin status with service updates
  Future<Chat> _toggleChatPin(Chat chat, bool isPinned) async {
    // A new pin goes at the end, like Messages on the Mac.
    if (chat.id != null) {
      chat.isPinned = isPinned;
      chat.pinIndex = isPinned ? _nextPinIndex : null;
      await ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.isPinned, ChatUpdateField.pinIndex});
    }

    // Update service state
    updateChat(chat);

    // Pin status changes the filtered list (pinned vs non-pinned), so we must
    // explicitly trigger a list version update so all conversation list views re-filter.
    _scheduleListVersionUpdate(immediate: true);

    return chat;
  }

  /// Toggle chat archive status with service updates
  Future<Chat> _toggleChatArchive(Chat chat, bool isArchived) async {
    // Perform DB operation (archiving also unpins)
    if (chat.id != null) {
      chat.isPinned = false;
      chat.pinIndex = null;
      chat.isArchived = isArchived;
      await ChatRepo.upsertChat(
        chat,
        updateFields: const {ChatUpdateField.isPinned, ChatUpdateField.pinIndex, ChatUpdateField.isArchived},
      );
    }

    // Update service state
    updateChat(chat);

    // Archive status changes the filtered list (not sort order), so we must
    // explicitly trigger a list version update so all conversation list views re-filter.
    _scheduleListVersionUpdate(immediate: true);

    return chat;
  }

  /// Toggle chat unread status with active chat awareness
  Future<Chat> _toggleChatHasUnread(
    Chat chat,
    bool hasUnread, {
    bool force = false,
    bool clearLocalNotifications = true,
    bool privateMark = true,
    int? readBefore,
  }) async {
    // Check if chat is active and adjust behavior
    final isActive = isChatActive(chat.guid);

    if (isActive && hasUnread && !force) {
      // Don't mark as unread if chat is active (unless forced)
      return chat;
    }

    // Determine actual parameters based on active status.
    // Keep the caller's privateMark: the server echoes every read back, so marking again here would loop.
    bool actualClearNotifications = clearLocalNotifications;
    bool actualPrivateMark = privateMark;
    bool actualForce = force || isActive;

    if (Capabilities.isDesktopOs && !hasUnread) {
      unawaited(NotificationsSvc.clearDesktopNotificationsForChat(chat.guid, readBefore: readBefore));
    }

    if (chat.hasUnreadMessage != hasUnread || actualForce) {
      chat.hasUnreadMessage = hasUnread;
      await ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.hasUnreadMessage});

      try {
        if (actualClearNotifications &&
            !hasUnread &&
            chat.id != null &&
            Capabilities.isMobileOs &&
            !LifecycleSvc.isBubble) {
          await MethodChannelSvc.actions.deleteNotification(
            notificationId: chat.id!,
            tag: NotificationsService.NEW_MESSAGE_TAG,
            readBefore: readBefore,
            keepBubble: true,
          );
        }
        if (actualPrivateMark &&
            SettingsSvc.settings.enablePrivateAPI.value &&
            (chat.autoSendReadReceipts ?? SettingsSvc.settings.privateMarkChatAsRead.value)) {
          if (!hasUnread) {
            unawaited(HttpSvc.chat.markRead(chat.guid));
          } else {
            unawaited(HttpSvc.chat.markUnread(chat.guid));
          }
        }
      } catch (e, s) {
        Logger.warn("Failed to mark chat as read on message add", error: e, trace: s, tag: 'ChatsService');
      }
    }

    // Update service state
    updateChat(chat);

    return chat;
  }

  /// Add message to chat with full service orchestration
  Future<MessageSaveResult> addMessageToChat(
    Chat chat,
    Message message, {
    bool changeUnreadStatus = true,
    bool checkForMessageText = true,
    bool clearNotificationsIfFromMe = true,
    List<Attachment> attachments = const [],
  }) async {
    // Ensure chat has a local DB ID before saving the message.
    if (chat.id == null) {
      final dbChat = await ChatRepo.findByGuid(chat.guid);
      if (dbChat != null) {
        chat.id = dbChat.id;
      } else {
        final savedChat = await ChatRepo.upsertChat(chat, syncHandles: chat.handles.isNotEmpty);
        chat.id = savedChat.id;
      }
    }

    final existing = message.guid == null ? null : await MessageRepo.findByGuid(message.guid!);
    if (existing != null && existing.scheduleUpdateFrom(message) == ScheduleUpdate.stale) {
      return MessageSaveResult(existing, false);
    }
    if (existing != null) {
      message.id = existing.id;
      message.text ??= existing.text;
    }

    // Resolve sender handle foreign key for incoming messages.
    final bool hasSenderHandle = !(message.isFromMe ?? false) && (message.handleId ?? 0) != 0;
    if (message.handle != null) {
      final existingHandle = await HandleRepo.findByUniqueKey(message.handle!.uniqueAddressAndService);
      final resolved = existingHandle ?? await HandleRepo.upsertHandle(message.handle!);
      message.handle = resolved;
      message.handleFk = resolved.id;
    } else if (hasSenderHandle) {
      Handle? handleToLink = await HandleRepo.findByOriginalRowId(message.handleId!);
      if (handleToLink == null && chat.handles.length == 1) {
        handleToLink = chat.handles.first;
      }
      if (handleToLink != null) {
        message.handle = handleToLink;
        message.handleFk = handleToLink.id;
      }
    }

    // Link message to chat
    message.chatId = chat.id;
    message.chat = chat;

    // Maintain hasReactions flag on parent or incoming message
    if (message.associatedMessageType != null && message.isReaction && message.associatedMessageGuid != null) {
      final target = await MessageRepo.findByGuid(message.associatedMessageGuid!);
      if (target != null && !target.hasReactions) {
        target.hasReactions = true;
        await MessageRepo.upsertMessage(target);
      }
    } else if (!message.hasReactions && message.guid != null) {
      final existingReactions = await MessageRepo.findByAssociatedGuid(message.guid!);
      if (existingReactions.isNotEmpty) {
        message.hasReactions = true;
      }
    }

    final savedMessage = await MessageRepo.upsertMessage(message);

    // Retire earlier iMessage app turns superseded by this message
    if (AppSessionTypes.replacesEarlierTurns(savedMessage) && savedMessage.associatedMessageGuid != null) {
      final first = savedMessage.associatedMessageGuid!;
      final firstMsg = await MessageRepo.findByGuid(first);
      final associated = await MessageRepo.findByAssociatedGuid(first);
      final candidates = <Message>[?firstMsg, ...associated];
      final turnDate = savedMessage.dateCreated;
      final toRetire = <Message>[];
      for (final candidate in candidates) {
        if (candidate.guid == savedMessage.guid) continue;
        if (turnDate != null && candidate.dateCreated != null && !candidate.dateCreated!.isBefore(turnDate)) {
          continue;
        }
        if (AppSessionTypes.isReplacedBy(candidate, savedMessage)) {
          candidate.associatedMessageType = AppSessionTypes.SUPERSEDED;
          candidate.associatedMessageGuid = first;
          toRetire.add(candidate);
        }
      }
      if (toRetire.isNotEmpty) {
        await MessageRepo.bulkUpsertMessages(toRetire);
      }
    }

    // Persist attachments linked to this message
    final attachmentsToSave = attachments.isNotEmpty ? attachments : message.attachments;
    if (attachmentsToSave.isNotEmpty) {
      final rekeyMap = <String, String>{
        for (final a in attachmentsToSave)
          if (a.originalGuid != null && a.guid != null && a.originalGuid != a.guid) a.originalGuid!: a.guid!,
      };
      if (rekeyMap.isNotEmpty) {
        await AttachmentRepo.adoptRekeyedGuids(rekeyMap);
      }
      for (final a in attachmentsToSave) {
        a.messageId = savedMessage.id;
        a.message = savedMessage;
      }
      await AttachmentRepo.bulkUpsertAttachments(attachmentsToSave);
      savedMessage.attachments = List<Attachment>.from(attachmentsToSave);
    }

    // Determine whether this message advances the chat's latest-message pointer
    final currentLatestDate =
        chat.latestMessage?.dateCreated ?? chat.latestMessageDate ?? DateTime.fromMillisecondsSinceEpoch(0);
    final currentLatestGuid = chat.latestMessage?.guid ?? chat.guid;
    bool isNewer = false;
    if (savedMessage.id != null &&
        checkForMessageText &&
        !savedMessage.isSendLater &&
        savedMessage.dateCreated != null) {
      isNewer =
          savedMessage.dateCreated!.isAfter(currentLatestDate) ||
          (savedMessage.guid != currentLatestGuid && savedMessage.dateCreated == currentLatestDate);
    }

    if (isNewer) {
      chat.latestMessage = savedMessage;
      chat.latestMessageId = savedMessage.id;
      chat.latestMessageDate = savedMessage.dateCreated;
      if (chat.id != null) {
        await ChatRepo.updateLatestMessage(chat.id!, savedMessage.id, savedMessage.dateCreated);
      }
      if ((chat.isArchived ?? false) &&
          !(savedMessage.isFromMe ?? false) &&
          SettingsSvc.settings.unarchiveOnNewMessage.value) {
        await _toggleChatArchive(chat, false);
      }

      // Add chat to service if it was previously deleted
      if (chat.dateDeleted != null) {
        await addChat(chat);
      } else {
        // Just update the existing chat in service
        updateChat(chat);
      }
    }

    // Handle unread status with active chat awareness
    if (checkForMessageText && changeUnreadStatus && isNewer) {
      final isActive = isChatActive(chat.guid);

      if ((savedMessage.isFromMe ?? false) || isActive) {
        // Mark as read if from me or chat is active
        await _toggleChatHasUnread(
          chat,
          false,
          clearLocalNotifications: clearNotificationsIfFromMe,
          force: isActive,
          privateMark: isActive,
        );
      } else {
        // Mark as unread if not from me and chat is not active
        await _toggleChatHasUnread(chat, true, privateMark: false);
      }
    }

    // Sync participants from server when a participant-change group event arrives
    if (savedMessage.isParticipantEvent && checkForMessageText) {
      unawaited(fetchChat(chat.guid, withParticipants: true));
    }

    return MessageSaveResult(savedMessage, isNewer);
  }

  // ========== Chat Property Setters ==========
  // These update both the Chat model (DB) and ChatState (UI reactivity)

  /// Set chat pinned status
  Future<void> setChatPinned(Chat chat, bool value) async {
    final state = getChatState(chat.guid);

    if ((state?.isPinned.value ?? chat.isPinned ?? false) == value) return;

    // Update DB
    await _toggleChatPin(chat, value);

    // Update state if available
    state?.updateIsPinnedInternal(value);
    state?.updatePinIndexInternal(chat.pinIndex);
  }

  /// Set chat unread status
  Future<void> setChatHasUnread(
    Chat chat,
    bool value, {
    bool force = false,
    bool clearLocalNotifications = true,
    bool privateMark = true,
    int? readBefore,
  }) async {
    final state = getChatState(chat.guid);

    if (state != null && state.hasUnreadMessage.value == value && !force) return;
    if (isChatActive(chat.guid) && value && !force) return;

    // Update DB with active chat awareness
    await _toggleChatHasUnread(
      chat,
      value,
      force: force,
      clearLocalNotifications: clearLocalNotifications,
      privateMark: privateMark,
      readBefore: readBefore,
    );

    // Update state if available
    state?.updateHasUnreadInternal(value);
  }

  /// Set chat muted status
  Future<void> setChatMuted(Chat chat, bool isMuted) async {
    final state = getChatState(chat.guid);

    final newMuteType = isMuted ? ChatMuteType.mute.key : null;
    if (state != null && state.muteType.value == newMuteType) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    if (chatToUpdate.id != null) {
      chatToUpdate.muteType = newMuteType;
      chatToUpdate.muteArgs = null;
      await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
    }

    // Update state if available
    state?.updateMutedInternal(newMuteType, null);
  }

  /// Set chat archived status
  Future<void> setChatArchived(Chat chat, bool value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.isArchived.value == value) return;

    // Update DB
    await _toggleChatArchive(chat, value);

    // Update state if available
    state?.updateArchivedInternal(value);
    // Archiving unpins.
    state?.updateIsPinnedInternal(chat.isPinned ?? false);
    state?.updatePinIndexInternal(chat.pinIndex);
  }

  /// Set chat auto send read receipts
  Future<void> setChatAutoSendReadReceipts(Chat chat, bool? value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.autoSendReadReceipts.value == value) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    if (chatToUpdate.id != null) {
      chatToUpdate.autoSendReadReceipts = value;
      await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.autoSendReadReceipts});
      if (value ?? SettingsSvc.settings.privateMarkChatAsRead.value) {
        unawaited(HttpSvc.chat.markRead(chatToUpdate.guid));
      }
    }

    // Update state if available
    state?.updateAutoSendReadReceiptsInternal(value);
  }

  /// Set chat auto send typing indicators
  Future<void> setChatAutoSendTypingIndicators(Chat chat, bool? value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.autoSendTypingIndicators.value == value) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    if (chatToUpdate.id != null) {
      chatToUpdate.autoSendTypingIndicators = value;
      await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.autoSendTypingIndicators});
      if (!(value ?? SettingsSvc.settings.privateSendTypingIndicators.value)) {
        unawaited(HttpSvc.chat.stopTyping(chatToUpdate.guid));
      }
    }

    // Update state if available
    state?.updateAutoSendTypingIndicatorsInternal(value);
  }

  /// Set chat lock name status
  Future<void> setChatLockName(Chat chat, bool value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.lockChatName.value == value) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.lockChatName = value;
    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.lockChatName});

    // Update state if available
    state?.updateLockChatNameInternal(value);
  }

  /// Set chat lock icon status
  Future<void> setChatLockIcon(Chat chat, bool value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.lockChatIcon.value == value) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.lockChatIcon = value;
    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.lockChatIcon});

    // Update state if available
    state?.updateLockChatIconInternal(value);
  }

  /// Set chat display name
  Future<void> setChatDisplayName(Chat chat, String? value) async {
    final state = getChatState(chat.guid);

    if (state != null && state.displayName.value == value) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.displayName = value;

    // Update state eagerly so the UI reflects the change immediately
    state?.updateDisplayNameInternal(value);

    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.displayName});
  }

  /// Set chat custom avatar path
  Future<void> setChatCustomAvatarPath(Chat chat, String? value) async {
    final state = getChatState(chat.guid);
    final chatToUpdate = state?.chat ?? chat;
    final oldPath = chatToUpdate.customAvatarPath;

    if (oldPath == value) return;

    chatToUpdate.customAvatarPath = value;
    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.customAvatarPath});

    // Update state if available
    state?.updateCustomAvatarPathInternal(value);

    if (Capabilities.hasLocalFileSystem && oldPath != null && oldPath != value) {
      try {
        final file = File(oldPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
  }

  /// Set chat custom background path. Also updates [Chat.wallpaperType] to
  /// "image" (a path was set) or "none" (cleared) — use
  /// [setChatDynamicWallpaper] to switch to an animated wallpaper instead.
  Future<void> setChatCustomBackgroundPath(Chat chat, String? value) async {
    final state = getChatState(chat.guid);
    final resolvedPath = value ?? FilesystemSvc.getExistingChatBackgroundPath(chat.guid);
    final oldPath = state?.customBackgroundPath.value ?? FilesystemSvc.getExistingChatBackgroundPath(chat.guid);
    final newWallpaperType = resolvedPath != null ? ChatWallpaperType.image : ChatWallpaperType.none;
    if (state != null &&
        state.customBackgroundPath.value == resolvedPath &&
        state.wallpaperType.value == newWallpaperType) {
      return;
    }

    if (oldPath != null && oldPath != resolvedPath) {
      ThemesService.clearAdaptiveThemeCache(oldPath);
    }

    final lightThemeName = state?.customThemeLight.value ?? chat.customThemeLight;
    final darkThemeName = state?.customThemeDark.value ?? chat.customThemeDark;
    final usesAdaptiveBackgroundTheme =
        (lightThemeName != null && ThemesService.isAdaptiveBackgroundThemeName(lightThemeName)) ||
        (darkThemeName != null && ThemesService.isAdaptiveBackgroundThemeName(darkThemeName));
    if (resolvedPath != null && usesAdaptiveBackgroundTheme) {
      await ThemesService.upsertAdaptiveBackgroundThemesFromImage(resolvedPath, scopeKey: chat.guid);
    }

    state?.updateCustomBackgroundPathInternal(resolvedPath);
    state?.updateWallpaperTypeInternal(newWallpaperType);
    if (newWallpaperType == ChatWallpaperType.image) {
      state?.updateDynamicWallpaperInternal(null, null);
    }

    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.customBackgroundPath = resolvedPath;
    chatToUpdate.wallpaperType = newWallpaperType == ChatWallpaperType.none ? null : newWallpaperType.name;
    if (newWallpaperType == ChatWallpaperType.image) {
      chatToUpdate.dynamicWallpaperId = null;
      chatToUpdate.dynamicWallpaperConfig = null;
    }
    await ChatRepo.upsertChat(
      chatToUpdate,
      updateFields: const {ChatUpdateField.customBackgroundPath, ChatUpdateField.wallpaperSettings},
    );
  }

  /// Selects a dynamic (animated) wallpaper for [chat] — sets
  /// [Chat.wallpaperType] to "dynamic" and stores [wallpaperId] +
  /// JSON-encoded [config]. Leaves any existing custom background image file
  /// on disk untouched (switching back to "image" reuses it).
  Future<void> setChatDynamicWallpaper(Chat chat, String wallpaperId, Map<String, dynamic> config) async {
    final state = getChatState(chat.guid);

    state?.updateWallpaperTypeInternal(ChatWallpaperType.dynamic);
    state?.updateDynamicWallpaperInternal(wallpaperId, config);

    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.wallpaperType = ChatWallpaperType.dynamic.name;
    chatToUpdate.dynamicWallpaperId = wallpaperId;
    chatToUpdate.dynamicWallpaperConfig = WallpaperConfigCodec.encode(config);
    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.wallpaperSettings});
  }

  /// Clears any wallpaper (image or dynamic) back to the default app-wide
  /// background. Deletes the on-disk custom background file, if any.
  Future<void> clearChatWallpaper(Chat chat) async {
    final state = getChatState(chat.guid);
    final existingImagePath =
        state?.customBackgroundPath.value ?? FilesystemSvc.getExistingChatBackgroundPath(chat.guid);

    if (existingImagePath != null) {
      ThemesService.clearAdaptiveThemeCache(existingImagePath);
      final file = File(existingImagePath);
      if (await file.exists()) {
        await file.delete();
      }
    }

    state?.updateCustomBackgroundPathInternal(null);
    state?.updateWallpaperTypeInternal(ChatWallpaperType.none);
    state?.updateDynamicWallpaperInternal(null, null);

    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.customBackgroundPath = null;
    chatToUpdate.wallpaperType = null;
    chatToUpdate.dynamicWallpaperId = null;
    chatToUpdate.dynamicWallpaperConfig = null;
    await ChatRepo.upsertChat(
      chatToUpdate,
      updateFields: const {ChatUpdateField.customBackgroundPath, ChatUpdateField.wallpaperSettings},
    );
  }

  /// Set the custom light and dark themes for a specific chat.
  Future<void> setChatCustomThemes(Chat chat, {String? lightTheme, String? darkTheme}) async {
    final state = getChatState(chat.guid);
    final changed =
        state == null || state.customThemeLight.value != lightTheme || state.customThemeDark.value != darkTheme;
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.customThemeLight = lightTheme;
    chatToUpdate.customThemeDark = darkTheme;
    await ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.customThemes});

    state?.updateCustomThemeLightInternal(lightTheme);
    state?.updateCustomThemeDarkInternal(darkTheme);
    if (!changed) {
      state.bumpThemeVersion();
    }
  }

  /// Set chat latest message
  Future<void> setChatLatestMessage(Chat chat, Message value) async {
    final state = getChatState(chat.guid);
    if (state == null || value.isSendLater) return;

    // Update Chat model (use state.chat if available, otherwise use passed in chat)
    final chatToUpdate = state.chat;

    // Only save in the DB if it's not already the same latest message.
    if (state.latestMessage.value?.guid != value.guid) {
      chatToUpdate.latestMessage = value;
      chatToUpdate.latestMessageId = value.id;
      chatToUpdate.latestMessageDate = value.dateCreated;
      if (chatToUpdate.id != null) {
        await ChatRepo.updateLatestMessage(chatToUpdate.id!, value.id, value.dateCreated);
      }
    }

    // Update state if available
    state.updateLatestMessageInternal(value);
  }

  /// Update chat latest message and subtitle in response to a new or updated message.
  /// Called by IncomingMessageHandler and SyncService to keep ChatState as the single
  /// source of truth for the conversation tile subtitle.
  ///
  /// Only moves the latest-message pointer forward in time — sync can report an
  /// older delta message as a chat's latest, which would rewind its sort order.
  /// The 2s tolerance allows a temp->real GUID swap. [allowOlder] opts out for the
  /// post-deletion recompute, which must fall back to an older surviving message.
  /// [repositionImmediate] controls the chat list rebuild only — the ChatState update is always
  /// synchronous. Pass false when updating many chats in a row so the rebuilds coalesce.
  void updateChatLatestMessage(
    String chatGuid,
    Message message, {
    bool allowOlder = false,
    bool repositionImmediate = true,
  }) {
    final state = getChatState(chatGuid);
    // The preview and position are for what was sent; a Send Later message counts once it is
    if (state == null || message.isSendLater) return;

    if (!allowOlder) {
      final current = state.latestMessage.value;
      final currentDate = current?.dateCreated;
      final incomingDate = message.dateCreated;
      const staleTolerance = Duration(seconds: 2);
      if (current != null &&
          current.guid != message.guid &&
          currentDate != null &&
          currentDate.millisecondsSinceEpoch > 0 &&
          incomingDate != null &&
          incomingDate.isBefore(currentDate.subtract(staleTolerance))) {
        return;
      }
    }

    state.updateLatestMessageInternal(message);
    final redacted = SettingsSvc.settings.redactedMode.value;
    final hideContactInfo = redacted && SettingsSvc.settings.hideContactInfo.value;
    final hideMessageContent = redacted && SettingsSvc.settings.hideMessageContent.value;
    state.updateSubtitleInternal(
      message.getNotificationText(
        hideContactInfo: hideContactInfo,
        hideMessageContent: hideMessageContent,
        keepInlineAttachments: true,
      ),
    );
    final previousLatestGuid = state.chat.latestMessage?.guid;
    state.chat.latestMessage = message;
    final resolvedLatestId = message.id ??
        (previousLatestGuid != null && previousLatestGuid == message.guid ? state.chat.latestMessageId : null);
    state.chat.latestMessageId = resolvedLatestId;
    state.chat.latestMessageDate = message.dateCreated;
    if (state.chat.id != null && resolvedLatestId != null) {
      unawaited(ChatRepo.updateLatestMessage(state.chat.id!, resolvedLatestId, message.dateCreated));
    }
    _repositionChat(state.chat, immediate: repositionImmediate);
  }

  /// The composer replaces its runs list on every change to it, so the same list is the same runs: a draft saved
  /// again after only typing plain text reuses the JSON from last time instead of encoding it again.
  final _encodedDraftRuns = Expando<String>('encodedDraftRuns');

  String? _encodeDraftRuns(List<Run> runs) {
    if (runs.isEmpty) return null;
    return _encodedDraftRuns[runs] ??= jsonEncode(runs.map((r) => r.toMap()).toList());
  }

  /// Set chat text field text
  /// ChatState is updated synchronously and is the source of truth for the UI.
  /// The DB write is fire-and-forget so callers never need to await this.
  Future<void> setChatTextFieldText(Chat chat, String? value, {List<Run> runs = const []}) async {
    final state = getChatState(chat.guid);
    final encodedRuns = _encodeDraftRuns(runs);

    if (state != null && state.textFieldText.value == value && state.textFieldRuns.value == encodedRuns) return;

    // Update ChatState first — this is the source of truth for the text field UI.
    state?.updateTextFieldTextInternal(value, encodedRuns);

    // Persist to the chat model and DB asynchronously (fire-and-forget).
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.textFieldText = value;
    chatToUpdate.textFieldRuns = encodedRuns;
    unawaited(ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.textFieldText}));
  }

  /// Set chat text field attachments
  /// ChatState is updated synchronously and is the source of truth for the UI.
  /// The DB write is fire-and-forget so callers never need to await this.
  Future<void> setChatTextFieldAttachments(Chat chat, List<String> value) async {
    final state = getChatState(chat.guid);

    if (state != null && listEquals(state.textFieldAttachments, value)) return;

    // Update ChatState first — this is the source of truth for the text field UI.
    state?.updateTextFieldAttachmentsInternal(value);

    // Persist to the chat model and DB asynchronously (fire-and-forget).
    final chatToUpdate = state?.chat ?? chat;
    chatToUpdate.textFieldAttachments = value;
    unawaited(ChatRepo.upsertChat(chatToUpdate, updateFields: const {ChatUpdateField.textFieldAttachments}));
  }

  // ========== End Chat Property Setters ==========

  // ========== End Chat Operations ==========

  void reset({bool reinitWatchers = false}) {
    _initGeneration++;
    currentCount = 0;
    _maxSeenChatId = 0;
    hasChats.value = false;
    unreadCount.value = 0;
    _listVersionUpdateTimer?.cancel();
    _listVersionUpdateTimer = null;
    activeChat = null;
    _activeChatStates.clear();
    for (final sub in _chatUnreadSubs.values) {
      sub.cancel();
    }
    _chatUnreadSubs.clear();
    for (final state in chatStates.values) {
      state.dispose();
    }
    chatStates.clear();
    _sortedChats.clear();
    if (loadedAllChats.isCompleted) {
      loadedAllChats = Completer();
    }
    loadedFirstChatBatch.value = false;

    countSub?.cancel();
    if (reinitWatchers) {
      initDbWatchers();
    }
  }
}
