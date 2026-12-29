import 'dart:io';

import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

Future<Chat> _seedChat({
  required String guid,
  String? chatIdentifier,
  String? displayName,
  int style = 45,
  bool isPinned = false,
  int? pinIndex,
  bool isArchived = false,
  bool hasUnread = false,
  String? muteType,
  DateTime? latestMessageDate,
  String? latestMessageText,
  List<Handle> handles = const [],
}) async {
  final savedHandles = <Handle>[];
  for (final h in handles) {
    final saved = await HandleRepo.upsertHandle(h);
    savedHandles.add(saved);
  }
  final chat = await ChatRepo.upsertChat(
    Chat(
      guid: guid,
      chatIdentifier: chatIdentifier ?? guid,
      displayName: displayName,
      style: style,
      isPinned: isPinned,
      pinIndex: pinIndex,
      isArchived: isArchived,
      hasUnreadMessage: hasUnread,
      muteType: muteType,
      latestMessageDate: latestMessageDate,
      handles: savedHandles,
    ),
    syncHandles: savedHandles.isNotEmpty,
  );
  if (latestMessageText != null && latestMessageDate != null) {
    final msg = await MessageRepo.upsertMessage(
      Message(
        guid: 'msg-$guid',
        chatId: chat.id,
        text: latestMessageText,
        isFromMe: false,
        dateCreated: latestMessageDate,
      ),
    );
    await ChatRepo.updateLatestMessage(chat.id!, msg.id, latestMessageDate);
    chat.latestMessage = msg;
    chat.latestMessageId = msg.id;
    chat.latestMessageDate = latestMessageDate;
  }
  return chat;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HandleService handleSvc;
  late FilesystemService filesystemSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bb_chats_service_test_');
    await GetIt.I.reset();
    // Web capability preset avoids Desktop AppLinks/DesktopNotifications and Mobile MethodChannel calls
    // while exercising full Drift SQLite + ChatsService logic.
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);
  });

  tearDown(() async {
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Initial load, sorting & navigation', () {
    test('loads empty database cleanly with loadedFirstChatBatch and loadedAllChats completed', () async {
      await chatsSvc.init(force: true);
      expect(chatsSvc.isEmpty, isTrue);
      expect(chatsSvc.hasChats.value, isFalse);
      expect(chatsSvc.loadedFirstChatBatch.value, isTrue);
      expect(chatsSvc.loadedAllChats.isCompleted, isTrue);
      expect(chatsSvc.unreadCount.value, 0);
    });

    test('sorts pinned chats by pinIndex ASC NULLS LAST, then unpinned chats by latestMessageDate DESC', () async {
      final t1 = DateTime.utc(2026, 1, 1, 10, 0);
      final t2 = DateTime.utc(2026, 1, 2, 10, 0);
      final t3 = DateTime.utc(2026, 1, 3, 10, 0);
      final t4 = DateTime.utc(2026, 1, 4, 10, 0);

      await _seedChat(guid: 'unpinned-old', latestMessageDate: t1, hasUnread: true);
      await _seedChat(guid: 'pinned-idx-2', isPinned: true, pinIndex: 2, latestMessageDate: t4);
      await _seedChat(guid: 'pinned-null-older', isPinned: true, pinIndex: null, latestMessageDate: t2);
      await _seedChat(guid: 'unpinned-new', latestMessageDate: t3, hasUnread: true);
      await _seedChat(guid: 'pinned-idx-0', isPinned: true, pinIndex: 0, latestMessageDate: t1);
      await _seedChat(guid: 'pinned-null-newer', isPinned: true, pinIndex: null, latestMessageDate: t3);

      await chatsSvc.init(force: true);

      expect(chatsSvc.hasChats.value, isTrue);
      expect(chatsSvc.length, 6);
      expect(chatsSvc.unreadCount.value, 2);
      expect(
        chatsSvc.allChats.map((c) => c.guid).toList(),
        [
          'pinned-idx-0',
          'pinned-idx-2',
          'pinned-null-newer',
          'pinned-null-older',
          'unpinned-new',
          'unpinned-old',
        ],
      );

      // Lookup and keyboard navigation helpers
      expect(chatsSvc.findChatByGuid('unpinned-new')?.guid, 'unpinned-new');
      expect(chatsSvc.findChatByChatIdentifier('unpinned-old')?.guid, 'unpinned-old');
      expect(chatsSvc.getChatAtIndex(-1), isNull);
      expect(chatsSvc.getChatAtIndex(99), isNull);
      expect(chatsSvc.getChatAtIndex(0)?.guid, 'pinned-idx-0');
      expect(chatsSvc.getNextChat('pinned-idx-0')?.guid, 'pinned-idx-2');
      expect(chatsSvc.getPreviousChat('pinned-idx-0'), isNull);
      expect(chatsSvc.getPreviousChat('unpinned-old')?.guid, 'unpinned-new');
      expect(chatsSvc.getNextChat('unpinned-old'), isNull);
    });
  });

  group('addChat, removeChat & unread count + dispose cleanup', () {
    test('addChat updates unreadCount, deduplicates existing GUID, and removeChat disposes ChatState workers', () async {
      await chatsSvc.init(force: true);

      final handle = await HandleRepo.upsertHandle(
        Handle(address: '+15550001234', formattedAddress: '+1 (555) 000-1234', service: 'iMessage'),
      );
      final c1 = Chat(
        id: 10,
        guid: 'iMessage;-;+15550001234',
        style: 45,
        hasUnreadMessage: true,
        latestMessageDate: DateTime.utc(2026, 2, 1),
        handles: [handle],
      );

      final beforeVersion = chatsSvc.chatListVersion.value;
      await chatsSvc.addChat(c1, immediate: true);

      expect(chatsSvc.length, 1);
      expect(chatsSvc.unreadCount.value, 1);
      expect(chatsSvc.chatListVersion.value, greaterThan(beforeVersion));

      final state = chatsSvc.getChatState(c1.guid)!;
      expect(state.title.value, '+1 (555) 000-1234');

      // Re-adding same GUID updates existing state rather than duplicating
      await chatsSvc.addChat(c1.copyWith(hasUnreadMessage: false), immediate: true);
      expect(chatsSvc.length, 1);
      expect(chatsSvc.unreadCount.value, 0);

      // Mark unread again, then removeChat -> unreadCount drops and ChatState.dispose() detaches workers
      state.updateHasUnreadInternal(true);
      await Future<void>.delayed(Duration.zero);
      expect(chatsSvc.unreadCount.value, 1);

      chatsSvc.removeChat(c1);
      expect(chatsSvc.length, 0);
      expect(chatsSvc.getChatState(c1.guid), isNull);
      expect(chatsSvc.unreadCount.value, 0);

      // Mutating handle after removeChat must NOT mutate the disposed ChatState
      handleSvc.updateHandleStates([
        Handle(
          id: handle.id,
          address: '+15550001234',
          formattedAddress: '+1 (555) 000-1234',
          contacts: [ContactV2(id: 1, nativeContactId: 'c1', displayName: 'New Contact', firstName: 'New')],
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(state.title.value, '+1 (555) 000-1234');
    });
  });

  group('updateChatLatestMessage', () {
    test('advances latest message, repositions chat, guards null message.id, rejects stale/sendLater messages', () async {
      final t1 = DateTime.utc(2026, 3, 1, 10, 0);
      final t2 = DateTime.utc(2026, 3, 1, 11, 0);
      final t3 = DateTime.utc(2026, 3, 1, 12, 0);
      final t4 = DateTime.utc(2026, 3, 1, 12, 5);

      final chatA = await _seedChat(guid: 'chat-a', latestMessageDate: t1, latestMessageText: 'Old A');
      await _seedChat(guid: 'chat-b', latestMessageDate: t2, latestMessageText: 'Newer B');
      await chatsSvc.init(force: true);

      expect(chatsSvc.allChats.map((c) => c.guid), ['chat-b', 'chat-a']);
      final origChatALatestId = chatA.latestMessageId!;

      // 1) New message with NULL id must NOT overwrite DB with (origChatALatestId, t3)!
      final unsavedNew = Message(
        id: null,
        guid: 'temp-new-a',
        text: 'Optimistic message',
        isFromMe: true,
        dateCreated: t3,
      );
      chatsSvc.updateChatLatestMessage('chat-a', unsavedNew);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // In-memory state & sort order advance immediately
      expect(chatsSvc.allChats.map((c) => c.guid), ['chat-a', 'chat-b']);
      final stateA = chatsSvc.getChatState('chat-a')!;
      expect(stateA.latestMessage.value?.guid, 'temp-new-a');
      expect(stateA.subtitle.value, 'Optimistic message');
      expect(stateA.chat.latestMessageId, isNull);

      // DB still points at the last real persisted message ID and original date (not corrupted!)
      final dbAfterNullId = await ChatRepo.findByGuid('chat-a');
      expect(dbAfterNullId?.latestMessageId, origChatALatestId);
      expect(dbAfterNullId?.latestMessageDate?.toUtc(), t1);

      // 2) Stale older message (>2s earlier than t3) is rejected unless allowOlder is true
      final staleMsg = Message(id: 999, guid: 'stale-msg', text: 'Too old', isFromMe: false, dateCreated: t1);
      chatsSvc.updateChatLatestMessage('chat-a', staleMsg);
      expect(stateA.latestMessage.value?.guid, 'temp-new-a');

      // 3) Send-Later message is ignored
      final sendLater = Message(
        id: 1000,
        guid: 'sched-msg',
        text: 'Tomorrow',
        isFromMe: true,
        dateCreated: t4,
        scheduleType: 2,
        scheduleState: 1,
      );
      chatsSvc.updateChatLatestMessage('chat-a', sendLater);
      expect(stateA.latestMessage.value?.guid, 'temp-new-a');

      // 4) Persisted message with real DB id advances both state and DB
      final persisted = await MessageRepo.upsertMessage(
        Message(guid: 'real-new-a', chatId: chatA.id, text: 'Saved message', isFromMe: true, dateCreated: t4),
      );
      chatsSvc.updateChatLatestMessage('chat-a', persisted);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(stateA.latestMessage.value?.guid, 'real-new-a');
      expect(stateA.chat.latestMessageId, persisted.id);
      final dbAfterRealId = await ChatRepo.findByGuid('chat-a');
      expect(dbAfterRealId?.latestMessageId, persisted.id);
      expect(dbAfterRealId?.latestMessageDate?.toUtc(), t4);

      // 5) Updating the SAME GUID with id == null preserves its latestMessageId
      final receiptCopy = persisted.copyWith(dateRead: t4.add(const Duration(seconds: 5)));
      receiptCopy.id = null;
      chatsSvc.updateChatLatestMessage('chat-a', receiptCopy);
      expect(stateA.chat.latestMessageId, persisted.id);
      expect(stateA.latestMessageStatus.value, MessageStatusIndicator.READ);

      // 6) allowOlder: true lets deletion fallback rewind to an older surviving message
      final fallback = await MessageRepo.upsertMessage(
        Message(guid: 'fallback-a', chatId: chatA.id, text: 'Fallback', isFromMe: false, dateCreated: t1),
      );
      chatsSvc.updateChatLatestMessage('chat-a', fallback, allowOlder: true);
      expect(stateA.latestMessage.value?.guid, 'fallback-a');
      expect(chatsSvc.allChats.map((c) => c.guid), ['chat-b', 'chat-a']);
    });
  });

  group('markAllAsRead & active chat O(1) lifecycle', () {
    test('markAllAsRead supports scoped subset and full reset, updating unreadCount and Drift DB', () async {
      final t = DateTime.utc(2026, 3, 1);
      await _seedChat(guid: 'u1', hasUnread: true, latestMessageDate: t);
      await _seedChat(guid: 'u2', hasUnread: true, latestMessageDate: t);
      await _seedChat(guid: 'u3', hasUnread: true, latestMessageDate: t);
      await chatsSvc.init(force: true);

      expect(chatsSvc.unreadCount.value, 3);

      // Scoped mark-read only marks u1
      await chatsSvc.markAllAsRead(chatGuids: {'u1'});
      expect(chatsSvc.unreadCount.value, 2);
      expect(chatsSvc.getChatState('u1')!.hasUnreadMessage.value, isFalse);
      expect(chatsSvc.getChatState('u2')!.hasUnreadMessage.value, isTrue);
      expect((await ChatRepo.findByGuid('u1'))!.hasUnreadMessage, isFalse);
      expect((await ChatRepo.findByGuid('u2'))!.hasUnreadMessage, isTrue);

      // Full markAllAsRead clears remaining unread chats to 0
      await chatsSvc.markAllAsRead();
      expect(chatsSvc.unreadCount.value, 0);
      expect((await ChatRepo.findByGuid('u2'))!.hasUnreadMessage, isFalse);
      expect((await ChatRepo.findByGuid('u3'))!.hasUnreadMessage, isFalse);
    });

    test('setActiveChatSync / setAllInactiveSync track active chat in O(1), cover/uncover, and reject non-forced unread on active chat', () async {
      final t = DateTime.utc(2026, 3, 1);
      final c1 = await _seedChat(guid: 'act-1', hasUnread: true, latestMessageDate: t);
      final c2 = await _seedChat(guid: 'act-2', hasUnread: true, latestMessageDate: t);
      await chatsSvc.init(force: true);
      expect(chatsSvc.unreadCount.value, 2);

      // Activate c1 -> marks active & alive, clears previous active, clears unread via microtask
      chatsSvc.setActiveChatSync(c1, clearNotifications: true, save: true);
      expect(chatsSvc.activeChat?.chat.guid, 'act-1');
      expect(chatsSvc.activeChatGuid.value, 'act-1');
      expect(chatsSvc.isChatActive('act-1'), isTrue);
      expect(chatsSvc.isChatActive('act-2'), isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chatsSvc.getChatState('act-1')!.hasUnreadMessage.value, isFalse);
      expect(chatsSvc.unreadCount.value, 1);

      // Attempting to mark active chat unread without force must be rejected in BOTH DB and ChatState
      await chatsSvc.setChatHasUnread(c1, true, force: false);
      expect(chatsSvc.getChatState('act-1')!.hasUnreadMessage.value, isFalse);
      expect(chatsSvc.unreadCount.value, 1);
      expect((await ChatRepo.findByGuid('act-1'))!.hasUnreadMessage, isFalse);

      // Covering active chat makes isChatActive false; uncovering clears unread if it became unread while covered
      chatsSvc.setChatCovered(c1, true);
      expect(chatsSvc.isChatActive('act-1'), isFalse);
      await chatsSvc.setChatHasUnread(c1, true);
      expect(chatsSvc.getChatState('act-1')!.hasUnreadMessage.value, isTrue);

      chatsSvc.setChatCovered(c1, false);
      expect(chatsSvc.isChatActive('act-1'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(chatsSvc.getChatState('act-1')!.hasUnreadMessage.value, isFalse);

      // Switching active chat to c2 automatically deactivates c1
      chatsSvc.setActiveChatSync(c2, clearNotifications: false, save: false);
      expect(chatsSvc.isChatActive('act-1'), isFalse);
      expect(chatsSvc.isChatActive('act-2'), isTrue);
      expect(chatsSvc.activeChatGuid.value, 'act-2');

      // Dead/alive transitions
      chatsSvc.setActiveToDead();
      expect(chatsSvc.isChatActive('act-2'), isFalse);
      chatsSvc.setActiveToAlive();
      expect(chatsSvc.isChatActive('act-2'), isTrue);

      // setAllInactiveSync deactivates everything
      chatsSvc.setAllInactiveSync(save: false);
      expect(chatsSvc.activeChat, isNull);
      expect(chatsSvc.activeChatGuid.value, isNull);
      expect(chatsSvc.isChatActive('act-2'), isFalse);
    });
  });

  group('Pinning, archiving & reorderPins', () {
    test('pins sequentially, unpins on archive, and reorders full and filtered pin subsets cleanly', () async {
      final t1 = DateTime.utc(2026, 3, 1);
      final t2 = DateTime.utc(2026, 3, 2);
      final t3 = DateTime.utc(2026, 3, 3);
      final c1 = await _seedChat(guid: 'p1', latestMessageDate: t1);
      final c2 = await _seedChat(guid: 'p2', latestMessageDate: t2);
      final c3 = await _seedChat(guid: 'p3', latestMessageDate: t3);
      await chatsSvc.init(force: true);

      await chatsSvc.setChatPinned(chatsSvc.findChatByGuid('p1')!, true);
      await chatsSvc.setChatPinned(chatsSvc.findChatByGuid('p2')!, true);
      await chatsSvc.setChatPinned(chatsSvc.findChatByGuid('p3')!, true);

      expect(chatsSvc.pinnedChats.map((c) => c.guid), ['p1', 'p2', 'p3']);
      expect(chatsSvc.pinnedChats.map((c) => c.pinIndex), [0, 1, 2]);

      // Filtered subset reorder: only p1 and p3 are visible and swapped; hidden p2 stays at slot 1!
      await chatsSvc.reorderPins([chatsSvc.findChatByGuid('p3')!, chatsSvc.findChatByGuid('p1')!]);
      expect(chatsSvc.pinnedChats.map((c) => c.guid), ['p3', 'p2', 'p1']);
      expect((await ChatRepo.findByGuid('p3'))!.pinIndex, 0);
      expect((await ChatRepo.findByGuid('p2'))!.pinIndex, 1);
      expect((await ChatRepo.findByGuid('p1'))!.pinIndex, 2);

      // Archiving a pinned chat unpins it and clears pinIndex
      await chatsSvc.setChatArchived(chatsSvc.findChatByGuid('p2')!, true);
      final p2State = chatsSvc.getChatState('p2')!;
      expect(p2State.isArchived.value, isTrue);
      expect(p2State.isPinned.value, isFalse);
      expect(p2State.pinIndex.value, isNull);
      expect(chatsSvc.pinnedChats.map((c) => c.guid), ['p3', 'p1']);

      // Unpinning p3 moves it back to unpinned section
      await chatsSvc.setChatPinned(chatsSvc.findChatByGuid('p3')!, false);
      expect(chatsSvc.pinnedChats.map((c) => c.guid), ['p1']);

      // Silence unused locals warning
      expect([c1.guid, c2.guid, c3.guid], hasLength(3));
    });
  });

  group('Filtering via ChatListFilters & custom groups', () {
    test('filters by unread, known/unknown sender, group/direct, muted, service, custom groups, and ungrouped', () async {
      final t = DateTime.utc(2026, 4, 1);
      final knownHandle = await HandleRepo.upsertHandle(Handle(address: '+15551111111', service: 'iMessage'));
      final contact = await ContactRepo.upsertContact(
        ContactV2(nativeContactId: 'k1', displayName: 'Alice', addresses: ['+15551111111']),
      );
      await ContactRepo.replaceHandleLinks(contact.id, [knownHandle.id!]);
      final hydratedKnown = (await HandleRepo.findById(knownHandle.id!, hydrateContacts: true))!;

      final unknownHandle = await HandleRepo.upsertHandle(Handle(address: '+15552222222', service: 'SMS'));

      final cKnownIm = await _seedChat(
        guid: 'iMessage;-;+15551111111',
        style: 45,
        hasUnread: true,
        isPinned: true,
        pinIndex: 0,
        latestMessageDate: t,
        handles: [hydratedKnown],
      );
      final cUnknownSms = await _seedChat(
        guid: 'SMS;-;+15552222222',
        style: 45,
        muteType: ChatMuteType.mute.key,
        latestMessageDate: t,
        handles: [unknownHandle],
      );
      final cGroupIm = await _seedChat(
        guid: 'iMessage;+;group-1',
        style: 43,
        hasUnread: true,
        latestMessageDate: t,
        handles: [hydratedKnown, unknownHandle],
      );
      final cArchived = await _seedChat(
        guid: 'iMessage;-;+15553333333',
        style: 45,
        isArchived: true,
        latestMessageDate: t,
      );

      // Seed two custom groups
      final gWork = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'Work', chatIds: [cKnownIm.id!]), replaceChats: true);
      final gFriends = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'Friends', chatIds: [cGroupIm.id!]), replaceChats: true);
      await customGroupsSvc.refresh();
      await chatsSvc.init(force: true);

      // Archived vs active
      expect(chatsSvc.getFilteredChats(showArchived: true).map((c) => c.guid), [cArchived.guid]);
      expect(chatsSvc.getFilteredChats(showArchived: false).length, 3);

      // Unread filter
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(readFilter: ChatReadFilter.unread))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cGroupIm.guid},
      );

      // Known vs unknown sender (groups always count as known)
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(senderFilter: ChatSenderFilter.known))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cGroupIm.guid},
      );
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(senderFilter: ChatSenderFilter.unknown))
            .map((c) => c.guid),
        [cUnknownSms.guid],
      );

      // Direct vs Group
      expect(
        chatsSvc.getFilteredChats(showArchived: false, filters: const ChatListFilters(typeFilter: ChatTypeFilter.group)).map((c) => c.guid),
        [cGroupIm.guid],
      );
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(typeFilter: ChatTypeFilter.direct))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cUnknownSms.guid},
      );

      // Muted vs Unmuted
      expect(
        chatsSvc.getFilteredChats(showArchived: false, filters: const ChatListFilters(muteFilter: ChatMuteFilter.muted)).map((c) => c.guid),
        [cUnknownSms.guid],
      );
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(muteFilter: ChatMuteFilter.unmuted))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cGroupIm.guid},
      );

      // Service filter (iMessage vs other/SMS)
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(serviceFilter: ChatServiceFilter.other))
            .map((c) => c.guid),
        [cUnknownSms.guid],
      );
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(serviceFilter: ChatServiceFilter.iMessage))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cGroupIm.guid},
      );

      // Custom groups (OR across selected IDs) and ungrouped
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: ChatListFilters(customGroupIds: {gWork.id!, gFriends.id!}))
            .map((c) => c.guid)
            .toSet(),
        {cKnownIm.guid, cGroupIm.guid},
      );
      expect(
        chatsSvc
            .getFilteredChats(showArchived: false, filters: const ChatListFilters(showUngroupedOnly: true))
            .map((c) => c.guid),
        [cUnknownSms.guid],
      );

      // Split into pinned and unpinned in a single pass
      final split = chatsSvc.getFilteredChatsSplit(
        showArchived: false,
        filters: const ChatListFilters(readFilter: ChatReadFilter.unread),
      );
      expect(split.pinned.map((c) => c.guid), [cKnownIm.guid]);
      expect(split.unpinned.map((c) => c.guid), [cGroupIm.guid]);

      // toggleUngroupedOnly stashes previous customGroupIds and restores on toggle off,
      // and pruneStaleCustomGroupIds cleans deleted group IDs from both live filter and stash!
      chatsSvc.chatListFilters.value = ChatListFilters(customGroupIds: {gWork.id!, gFriends.id!});
      chatsSvc.toggleUngroupedOnly();
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isTrue);
      expect(chatsSvc.chatListFilters.value.customGroupIds, isEmpty);

      // Delete gFriends while ungrouped chip is active -> stash must be pruned too
      await CustomGroupRepo.deleteById(gFriends.id!);
      await customGroupsSvc.refresh();
      chatsSvc.toggleUngroupedOnly();
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isFalse);
      expect(chatsSvc.chatListFilters.value.customGroupIds, {gWork.id!});
    });
  });

  group('Soft-delete, undelete, deleteChat & deleteAllMessagingData', () {
    test('softDeleteChat clears transcript/drafts/unread and removes chat; unDeleteChat restores it in DB', () async {
      final t = DateTime.utc(2026, 4, 1);
      final chat = await _seedChat(
        guid: 'soft-1',
        hasUnread: true,
        latestMessageDate: t,
        latestMessageText: 'Hello',
      );
      await chatsSvc.init(force: true);
      expect(chatsSvc.unreadCount.value, 1);

      final liveChat = chatsSvc.findChatByGuid('soft-1')!;
      liveChat.textFieldText = 'Draft to clear';
      final state = chatsSvc.getChatState('soft-1')!;

      await chatsSvc.softDeleteChat(liveChat);

      expect(state.dateDeleted.value, isNotNull);
      expect(chatsSvc.findChatByGuid('soft-1'), isNull);
      expect(chatsSvc.unreadCount.value, 0);

      final dbDeleted = await ChatRepo.findByGuid('soft-1');
      expect(dbDeleted?.dateDeleted, isNotNull);
      expect(dbDeleted?.hasUnreadMessage, isFalse);
      expect(dbDeleted?.textFieldText, isNull);
      // Transcript messages were cleared
      final remainingMsgs = await MessageRepo.findIdsForChat(chat.id!);
      expect(remainingMsgs, isEmpty);

      // Undelete restores dateDeleted = null in DB so next init loads it again
      await chatsSvc.unDeleteChat(liveChat);
      expect((await ChatRepo.findByGuid('soft-1'))?.dateDeleted, isNull);

      await chatsSvc.init(force: true);
      expect(chatsSvc.findChatByGuid('soft-1'), isNotNull);
    });

    test('deleteChat(deleteHandles: true) deletes exclusive handle but keeps handle shared with another chat', () async {
      final shared = await HandleRepo.upsertHandle(Handle(address: '+15551110000', service: 'iMessage'));
      final exclusive = await HandleRepo.upsertHandle(Handle(address: '+15552220000', service: 'iMessage'));
      await _seedChat(guid: 'del-1', handles: [shared, exclusive], latestMessageDate: DateTime.utc(2026, 4, 1));
      await _seedChat(guid: 'keep-2', handles: [shared], latestMessageDate: DateTime.utc(2026, 4, 1));
      await chatsSvc.init(force: true);

      await chatsSvc.deleteChat(chatsSvc.findChatByGuid('del-1')!, deleteHandles: true);

      expect(chatsSvc.findChatByGuid('del-1'), isNull);
      expect(await ChatRepo.findByGuid('del-1'), isNull);
      expect(await HandleRepo.findById(exclusive.id!), isNull);
      expect(await HandleRepo.findById(shared.id!), isNotNull);
    });

    test('deleteAllMessagingData wipes DB, resets unreadCount to 0, and leaves loadedFirstChatBatch true', () async {
      final t = DateTime.utc(2026, 4, 1);
      final h = await HandleRepo.upsertHandle(Handle(address: '+15559990000', service: 'iMessage'));
      await ContactRepo.upsertContact(ContactV2(nativeContactId: 'n1', displayName: 'Test'));
      final c = await _seedChat(
        guid: 'wipe-1',
        hasUnread: true,
        latestMessageDate: t,
        latestMessageText: 'Secret',
        handles: [h],
      );
      await CustomGroupRepo.upsertGroup(CustomGroup(name: 'G1', chatIds: [c.id!]), replaceChats: true);
      await customGroupsSvc.refresh();
      await chatsSvc.init(force: true);

      expect(chatsSvc.length, 1);
      expect(chatsSvc.unreadCount.value, 1);

      await chatsSvc.deleteAllMessagingData();

      expect(chatsSvc.isEmpty, isTrue);
      expect(chatsSvc.hasChats.value, isFalse);
      expect(chatsSvc.unreadCount.value, 0);
      expect(chatsSvc.loadedFirstChatBatch.value, isTrue);
      expect(chatsSvc.loadedAllChats.isCompleted, isTrue);
      expect(await ChatRepo.countActiveChats(), 0);
      expect(await HandleRepo.getAll(), isEmpty);
      expect(await ContactRepo.count(), 0);
    });
  });
}
