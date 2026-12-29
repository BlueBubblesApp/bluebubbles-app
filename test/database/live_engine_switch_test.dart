import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/migration/storage_migration_service.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

// =============================================================================
// Test Fakes & Harness Helpers
// =============================================================================

Future<SharedPreferencesService> _initMockPrefs([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

class _RecordingGlobalIsolate extends GlobalIsolate {
  final List<bool> drainAndStopCalls = [];

  @override
  Future<void> drainAndStop({bool rejectNewRequests = false}) async {
    drainAndStopCalls.add(rejectNewRequests);
  }
}

class _RecordingIncrementalSyncIsolate extends IncrementalSyncIsolate {
  final List<bool> drainAndStopCalls = [];

  @override
  Future<void> drainAndStop({bool rejectNewRequests = false}) async {
    drainAndStopCalls.add(rejectNewRequests);
  }
}

/// Captures seeded entity IDs and GUIDs for post-switch assertions.
class _SeedSnapshot {
  final Handle alice;
  final Handle bob;
  final Handle charlie;
  final ContactV2 aliceContact;
  final ContactV2 bobContact;
  final Chat pinnedDirect;
  final Chat pinnedGroup;
  final Chat unpinnedSms;
  final Chat softDeletedChat;
  final Message groupMsg1;
  final Message groupReaction;
  final Attachment groupAttachment;
  final CustomGroup vipGroup;
  final ThemeStruct customTheme;

  const _SeedSnapshot({
    required this.alice,
    required this.bob,
    required this.charlie,
    required this.aliceContact,
    required this.bobContact,
    required this.pinnedDirect,
    required this.pinnedGroup,
    required this.unpinnedSms,
    required this.softDeletedChat,
    required this.groupMsg1,
    required this.groupReaction,
    required this.groupAttachment,
    required this.vipGroup,
    required this.customTheme,
  });
}

/// Seeds realistic messaging + config data through the currently active repositories.
///
/// When [introduceIdGaps] is true (used when seeding Drift before migrating to
/// ObjectBox), inserts and deletes throwaway records first so surviving Drift rows
/// carry high non-contiguous IDs that ObjectBox will remap to fresh sequential IDs.
Future<_SeedSnapshot> _seedRealisticDataset({bool introduceIdGaps = false}) async {
  if (introduceIdGaps) {
    for (var i = 0; i < 4; i++) {
      final tmpH = await HandleRepo.upsertHandle(Handle(address: '+1999000000$i', service: 'iMessage'));
      await HandleRepo.deleteById(tmpH.id!);
      final tmpC = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;gap-chat-$i'));
      await ChatRepo.deleteChat(tmpC.id!);
      final tmpG = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'gap-group-$i'));
      await CustomGroupRepo.deleteById(tmpG.id!);
    }
  }

  await FcmRepo.saveFcmData(
    FCMData(
      projectID: 'live-switch-proj',
      storageBucket: 'live-switch-bucket',
      apiKey: 'live-switch-key',
      firebaseURL: 'https://live-switch.firebaseio.com',
      clientID: 'live-switch-client',
      applicationID: 'live-switch-app',
    ),
  );

  final customTheme = await ThemeRepo.upsertTheme(
    ThemeStruct(name: 'CustomMidnight', gradientBg: true, googleFont: 'JetBrains Mono'),
  );

  final alice = await HandleRepo.upsertHandle(
    Handle(originalROWID: 101, address: '+15551110001', formattedAddress: '+1 (555) 111-0001', service: 'iMessage'),
  );
  final bob = await HandleRepo.upsertHandle(
    Handle(originalROWID: 102, address: 'bob@example.com', service: 'iMessage'),
  );
  final charlie = await HandleRepo.upsertHandle(
    Handle(originalROWID: 103, address: '+15553330003', service: 'SMS'),
  );

  final aliceContact = await ContactRepo.upsertContact(
    ContactV2(
      nativeContactId: 'switch-c-alice',
      displayName: 'Alice Mercer',
      firstName: 'Alice',
      lastName: 'Mercer',
      isNative: true,
      addresses: ['+15551110001'],
      phoneNumbers: [const ContactPhone(number: '+15551110001', label: 'mobile')],
    ),
  );
  await ContactRepo.replaceHandleLinks(aliceContact.id, [alice.id!]);

  final bobContact = await ContactRepo.upsertContact(
    ContactV2(
      nativeContactId: 'switch-c-bob',
      displayName: 'Bob Vance',
      firstName: 'Bob',
      isNative: true,
      addresses: ['bob@example.com'],
    ),
  );
  await ContactRepo.replaceHandleLinks(bobContact.id, [bob.id!]);

  final t1 = DateTime.utc(2026, 5, 1, 10, 0);
  final t2 = DateTime.utc(2026, 5, 1, 11, 0);
  final t3 = DateTime.utc(2026, 5, 1, 12, 0);
  final t4 = DateTime.utc(2026, 5, 1, 12, 5);

  final pinnedDirect = await ChatRepo.upsertChat(
    Chat(
      guid: 'iMessage;-;+15551110001',
      chatIdentifier: '+15551110001',
      style: 45,
      isPinned: true,
      pinIndex: 0,
      hasUnreadMessage: true,
      latestMessageDate: t2,
    ),
  );
  await ChatRepo.setHandles(pinnedDirect.id!, [alice.id!]);

  final pinnedGroup = await ChatRepo.upsertChat(
    Chat(
      guid: 'iMessage;+;core-team',
      chatIdentifier: 'core-team',
      displayName: 'Core Team',
      style: 43,
      isPinned: true,
      pinIndex: 1,
      hasUnreadMessage: true,
      lockChatName: true,
      latestMessageDate: t4,
    ),
  );
  await ChatRepo.setHandles(pinnedGroup.id!, [alice.id!, bob.id!]);

  final unpinnedSms = await ChatRepo.upsertChat(
    Chat(
      guid: 'SMS;-;+15553330003',
      chatIdentifier: '+15553330003',
      style: 45,
      isPinned: false,
      hasUnreadMessage: false,
      latestMessageDate: t1,
    ),
  );
  await ChatRepo.setHandles(unpinnedSms.id!, [charlie.id!]);

  final softDeletedChat = await ChatRepo.upsertChat(
    Chat(
      guid: 'iMessage;-;+15559999999',
      chatIdentifier: '+15559999999',
      style: 45,
      dateDeleted: DateTime.utc(2026, 5, 1, 9, 0),
      latestMessageDate: t1,
    ),
  );

  // Messages + attachments + reactions
  final directMsg = await MessageRepo.upsertMessage(
    Message(
      guid: 'msg-direct-1',
      chatId: pinnedDirect.id,
      handleFk: alice.id,
      handleId: 101,
      isFromMe: false,
      text: 'Hey from Alice',
      dateCreated: t2,
    ),
  );
  await ChatRepo.updateLatestMessage(pinnedDirect.id!, directMsg.id, directMsg.dateCreated);

  final groupMsg1 = await MessageRepo.upsertMessage(
    Message(
      guid: 'msg-group-1',
      chatId: pinnedGroup.id,
      handleFk: alice.id,
      handleId: 101,
      isFromMe: false,
      text: 'Quarterly roadmap deck attached',
      isBookmarked: true,
      hasAttachments: true,
      metadata: {'priority': 'high'},
      dateCreated: t3,
    ),
  );
  final groupAttachment = await AttachmentRepo.upsertAttachment(
    Attachment(
      guid: 'att-group-1',
      messageId: groupMsg1.id,
      transferName: 'roadmap.png',
      mimeType: 'image/png',
      totalBytes: 8192,
      isDownloaded: true,
    ),
  );
  final groupReaction = await MessageRepo.upsertMessage(
    Message(
      guid: 'msg-group-react-1',
      chatId: pinnedGroup.id,
      handleFk: bob.id,
      handleId: 102,
      isFromMe: false,
      associatedMessageGuid: 'p:0/msg-group-1',
      associatedMessageType: 'love',
      dateCreated: t4,
    ),
  );
  await ChatRepo.updateLatestMessage(pinnedGroup.id!, groupMsg1.id, groupMsg1.dateCreated);

  final smsMsg = await MessageRepo.upsertMessage(
    Message(
      guid: 'msg-sms-1',
      chatId: unpinnedSms.id,
      handleFk: charlie.id,
      handleId: 103,
      isFromMe: false,
      text: 'SMS ping',
      dateCreated: t1,
    ),
  );
  await ChatRepo.updateLatestMessage(unpinnedSms.id!, smsMsg.id, smsMsg.dateCreated);

  final vipGroup = await CustomGroupRepo.upsertGroup(
    CustomGroup(name: 'VIP', sortOrder: 0, chatIds: [pinnedDirect.id!, pinnedGroup.id!]),
    replaceChats: true,
  );

  return _SeedSnapshot(
    alice: alice,
    bob: bob,
    charlie: charlie,
    aliceContact: aliceContact,
    bobContact: bobContact,
    pinnedDirect: pinnedDirect,
    pinnedGroup: pinnedGroup,
    unpinnedSms: unpinnedSms,
    softDeletedChat: softDeletedChat,
    groupMsg1: groupMsg1,
    groupReaction: groupReaction,
    groupAttachment: groupAttachment,
    vipGroup: vipGroup,
    customTheme: customTheme,
  );
}

/// Mirrors the live engine switch sequence performed by `TroubleshootPanel._openDatabaseSwitch`.
Future<MigrationResult> _performLiveEngineSwitch({
  required DatabaseStorageEngine from,
  required DatabaseStorageEngine to,
  required String appDocDirPath,
  void Function(MigrationProgress)? onProgress,
}) async {
  // 1. Quiesce DB watchers, stop background isolates, and release active DB handles.
  await ChatsSvc.countSub?.cancel();
  ChatsSvc.countSub = null;
  await Database.stopBackgroundIsolates();
  await Database.close();

  // 2. Migrate persisted data on disk.
  final result = await StorageMigrationService.migrate(
    from: from,
    to: to,
    appDocDirPath: appDocDirPath,
    onProgress: onProgress,
  );
  if (!result.success) {
    // Reopen source engine on failure so the running app stays uncorrupted.
    await Database.init(engineOverride: from);
    ChatsSvc.initDbWatchers();
    return result;
  }

  // 3. Tear down open per-chat MessagesService controllers before switching.
  for (final guid in ChatsSvc.chatStates.keys.toList()) {
    if (Get.isRegistered<MessagesService>(tag: guid)) {
      await Get.delete<MessagesService>(tag: guid, force: true);
    }
  }

  // 4. Switch active Database engine and re-hydrate all live UI services.
  await Database.switchStorageEngine(to);
  ChatsSvc.activeChat = null;
  HandleSvc.reset();
  await ChatsSvc.init(force: true);
  await CustomGroupsSvc.refresh();
  await ThemeSvc.init();
  return result;
}

/// Opens a live [MessagesService] for [chat] and loads its persisted messages from the active DB.
Future<MessagesService> _openMessagesService(Chat chat) async {
  final svc = ensureMessagesSvc(chat.guid);
  final liveList = <Message>[];
  svc.init(
    chat,
    liveList.add,
    (updated, {oldGuid, moved = false}) {},
    (deleted) => liveList.removeWhere((m) => m.guid == deleted.guid),
    (_) {},
    liveList,
  );
  await svc.refreshFromDb();
  return svc;
}

/// Custom backend that fails cleanly at a configurable stage to verify rollback safety.
class _FailingTargetBackend implements StorageMigrationBackend {
  _FailingTargetBackend(this.engine, {this.failInVerifyCounts = false});

  @override
  final DatabaseStorageEngine engine;
  final bool failInVerifyCounts;

  bool rolledBack = false;
  bool committed = false;

  @override
  Future<bool> exists(String appDocDirPath) async => false;

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) => throw UnimplementedError();

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) async => _FailingWriter(this);

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {
    rolledBack = true;
  }

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {}
}

class _FailingWriter implements StorageMigrationWriter {
  _FailingWriter(this._backend);

  final _FailingTargetBackend _backend;

  @override
  Future<void> prepareForBulkWrite() async {}

  @override
  Future<int> writeFcmData(List<FCMData> rows) async => rows.length;

  @override
  Future<int> writeThemes(List<RawThemeMigrationRecord> rows) async => rows.length;

  @override
  Future<Map<int, int>> writeHandles(List<Handle> rows) async => {
    for (final h in rows)
      if (h.id != null) h.id!: h.id!,
  };

  @override
  Future<({int contacts, int links})> writeContacts(List<ContactV2> rows, Map<int, int> handleIdMap) async =>
      (contacts: rows.length, links: 0);

  @override
  Future<({Map<int, int> chatIdMap, int chats, int links})> writeChats(
    List<ChatMigrationRecord> rows,
    Map<int, int> handleIdMap,
  ) async => (
    chatIdMap: {
      for (final r in rows)
        if (r.chat.id != null) r.chat.id!: r.chat.id!,
    },
    chats: rows.length,
    links: 0,
  );

  @override
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  ) async {
    if (!_backend.failInVerifyCounts) {
      throw StateError('Simulated disk full during message migration');
    }
    return {
      for (final m in rows)
        if (m.id != null) m.id!: m.id!,
    };
  }

  @override
  Future<int> writeAttachmentChunk(List<Attachment> rows, Map<int, int> messageIdMap) async => rows.length;

  @override
  Future<void> backfillChatLatestMessages(
    Map<int, int> latestMsgSourceIdByChatSourceId,
    Map<int, int> chatIdMap,
    Map<int, int> messageIdMap,
    Map<int, int?> latestMsgDateMsByTargetMsgId,
  ) async {}

  @override
  Future<({int groups, int links})> writeCustomGroups(List<CustomGroup> rows, Map<int, int> chatIdMap) async =>
      (groups: rows.length, links: 0);

  @override
  Future<void> finalizeIndexes() async {}

  @override
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts) async {
    if (_backend.failInVerifyCounts) {
      throw StateError('Simulated count verification mismatch');
    }
  }

  @override
  Future<void> commit() async {
    _backend.committed = true;
  }

  @override
  Future<void> rollback() async {
    _backend.rolledBack = true;
  }
}

/// Custom backend that blocks on `writeFcmData` to deterministically test the concurrent-migration guard.
class _SlowTargetBackend implements StorageMigrationBackend {
  _SlowTargetBackend(this.engine, this.started, this.gate);

  @override
  final DatabaseStorageEngine engine;
  final Completer<void> started;
  final Completer<void> gate;

  @override
  Future<bool> exists(String appDocDirPath) async => false;

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) => throw UnimplementedError();

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) async => _SlowWriter(started, gate);

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {}

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {}
}

class _SlowWriter implements StorageMigrationWriter {
  _SlowWriter(this._started, this._gate);

  final Completer<void> _started;
  final Completer<void> _gate;

  @override
  Future<void> prepareForBulkWrite() async {}

  @override
  Future<int> writeFcmData(List<FCMData> rows) async {
    if (!_started.isCompleted) _started.complete();
    await _gate.future;
    return rows.length;
  }

  @override
  Future<int> writeThemes(List<RawThemeMigrationRecord> rows) async => rows.length;

  @override
  Future<Map<int, int>> writeHandles(List<Handle> rows) async => {
    for (final h in rows)
      if (h.id != null) h.id!: h.id!,
  };

  @override
  Future<({int contacts, int links})> writeContacts(List<ContactV2> rows, Map<int, int> handleIdMap) async =>
      (contacts: rows.length, links: 0);

  @override
  Future<({Map<int, int> chatIdMap, int chats, int links})> writeChats(
    List<ChatMigrationRecord> rows,
    Map<int, int> handleIdMap,
  ) async => (
    chatIdMap: {
      for (final r in rows)
        if (r.chat.id != null) r.chat.id!: r.chat.id!,
    },
    chats: rows.length,
    links: 0,
  );

  @override
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  ) async => {
    for (final m in rows)
      if (m.id != null) m.id!: m.id!,
  };

  @override
  Future<int> writeAttachmentChunk(List<Attachment> rows, Map<int, int> messageIdMap) async => rows.length;

  @override
  Future<void> backfillChatLatestMessages(
    Map<int, int> latestMsgSourceIdByChatSourceId,
    Map<int, int> chatIdMap,
    Map<int, int> messageIdMap,
    Map<int, int?> latestMsgDateMsByTargetMsgId,
  ) async {}

  @override
  Future<({int groups, int links})> writeCustomGroups(List<CustomGroup> rows, Map<int, int> chatIdMap) async =>
      (groups: rows.length, links: 0);

  @override
  Future<void> finalizeIndexes() async {}

  @override
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts) async {}

  @override
  Future<void> commit() async {}

  @override
  Future<void> rollback() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SharedPreferencesService prefsSvc;
  late SettingsService settingsSvc;
  late FilesystemService filesystemSvc;
  late HandleService handleSvc;
  late ChatsService chatsSvc;
  late CustomGroupsService customGroupsSvc;
  late ThemesService themesSvc;
  late LifecycleService lifecycleSvc;
  late _RecordingGlobalIsolate globalIsolate;
  late _RecordingIncrementalSyncIsolate syncIsolate;

  Future<void> initServices({required DatabaseStorageEngine initialEngine}) async {
    tempDir = await Directory.systemTemp.createTemp('bb_live_engine_switch_');
    await GetIt.I.reset();
    Get.reset();

    // Use web preset with hasLocalFileSystem=true so ChatsService/ThemesService skip
    // Desktop AppLinks/Notifications and DynamicColorPlugin while Database uses real
    // native ObjectBox & Drift SQLite stores (kIsWeb is compile-time false).
    setCapabilitiesForTesting(PlatformCapabilities.web().copyWith(hasLocalFileSystem: true));

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    globalIsolate = _RecordingGlobalIsolate();
    syncIsolate = _RecordingIncrementalSyncIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(globalIsolate);
    GetIt.I.registerSingleton<IncrementalSyncIsolate>(syncIsolate);

    lifecycleSvc = LifecycleService();
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc);

    await Database.init(engineOverride: initialEngine);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    themesSvc = ThemesService();
    GetIt.I.registerSingleton<ThemesService>(themesSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);
  }

  tearDown(() async {
    StorageMigrationService.unregisterBackend(DatabaseStorageEngine.drift);
    StorageMigrationService.unregisterBackend(DatabaseStorageEngine.objectbox);
    Get.reset();
    if (GetIt.I.isRegistered<ChatsService>()) chatsSvc.close();
    if (GetIt.I.isRegistered<CustomGroupsService>()) customGroupsSvc.dispose();
    if (GetIt.I.isRegistered<HandleService>()) handleSvc.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Live ObjectBox -> Drift engine switch', () {
    test(
      'migrates full dataset, drains isolates, leaves zero orphaned ChatStates, and reloads all services cleanly',
      () async {
        await initServices(initialEngine: DatabaseStorageEngine.objectbox);
        expect(Database.activeEngine, DatabaseStorageEngine.objectbox);

        final seed = await _seedRealisticDataset();
        await themesSvc.init();
        await customGroupsSvc.init();
        await chatsSvc.init(force: true);

        // Verify pre-switch live state on ObjectBox.
        expect(chatsSvc.length, 3); // soft-deleted chat excluded
        expect(chatsSvc.unreadCount.value, 2);
        expect(
          chatsSvc.allChats.map((c) => c.guid).toList(),
          [seed.pinnedDirect.guid, seed.pinnedGroup.guid, seed.unpinnedSms.guid],
        );

        final oldPinnedDirectState = chatsSvc.getChatState(seed.pinnedDirect.guid)!;
        final oldPinnedGroupState = chatsSvc.getChatState(seed.pinnedGroup.guid)!;
        final oldAliceHandleState = handleSvc.getHandleState(seed.alice.id!)!;
        expect(oldPinnedDirectState.title.value, 'Alice Mercer');

        // Activate a chat and open a live MessagesService with hydrated MessageStates.
        chatsSvc.setActiveChatSync(chatsSvc.findChatByGuid(seed.pinnedGroup.guid)!, clearNotifications: false, save: false);
        final oldMsgSvc = await _openMessagesService(chatsSvc.findChatByGuid(seed.pinnedGroup.guid)!);
        expect(oldMsgSvc.struct.getMessage(seed.groupMsg1.guid!), isNotNull);
        expect(oldMsgSvc.messageStates[seed.groupMsg1.guid!], isNotNull);
        expect(oldMsgSvc.struct.reactions.map((r) => r.guid), contains(seed.groupReaction.guid));

        // Perform live switch: ObjectBox -> Drift.
        final progressEvents = <MigrationProgress>[];
        final result = await _performLiveEngineSwitch(
          from: DatabaseStorageEngine.objectbox,
          to: DatabaseStorageEngine.drift,
          appDocDirPath: tempDir.path,
          onProgress: progressEvents.add,
        );

        expect(result.success, isTrue, reason: result.error);
        expect(progressEvents.last.stage, MigrationStage.done);
        expect(result.migratedCounts[MigrationTable.chats], 4); // includes soft-deleted
        expect(result.migratedCounts[MigrationTable.messages], 4);
        expect(result.migratedCounts[MigrationTable.attachments], 1);
        expect(result.migratedCounts[MigrationTable.customGroups], 1);

        // Engine + prefs + isolate shutdown verification.
        expect(Database.activeEngine, DatabaseStorageEngine.drift);
        expect(prefsSvc.database.getStorageEngine(), DatabaseStorageEngine.drift.key);
        expect(prefsSvc.database.getDriftMigrationComplete(), isTrue);
        expect(globalIsolate.drainAndStopCalls, contains(true));
        expect(syncIsolate.drainAndStopCalls, contains(true));

        // Zero orphaned ChatStates & old ChatStates were disposed cleanly.
        expect(chatsSvc.length, 3);
        expect(chatsSvc.chatStates.keys.toSet(), {
          seed.pinnedDirect.guid,
          seed.pinnedGroup.guid,
          seed.unpinnedSms.guid,
        });
        expect(chatsSvc.getChatState(seed.softDeletedChat.guid), isNull);
        expect((await ChatRepo.getDeletedChats()).map((c) => c.guid), [seed.softDeletedChat.guid]);
        expect(chatsSvc.activeChat, isNull);
        expect(chatsSvc.activeChatGuid.value, isNull);

        final newPinnedDirectState = chatsSvc.getChatState(seed.pinnedDirect.guid)!;
        final newPinnedGroupState = chatsSvc.getChatState(seed.pinnedGroup.guid)!;
        expect(identical(newPinnedDirectState, oldPinnedDirectState), isFalse);
        expect(identical(newPinnedGroupState, oldPinnedGroupState), isFalse);

        // Old ChatState was disposed (updating HandleService must NOT mutate disposed state).
        final newAlice = (await HandleRepo.findByUniqueKey('+15551110001/iMessage', hydrateContacts: true))!;
        final newAliceHandleState = handleSvc.getHandleState(newAlice.id!)!;
        expect(identical(newAliceHandleState, oldAliceHandleState), isFalse);

        handleSvc.updateHandleStates([
          Handle(
            id: newAlice.id,
            address: newAlice.address,
            service: newAlice.service,
            contacts: [ContactV2(id: 99, nativeContactId: 'renamed', displayName: 'Alice Renamed')],
          ),
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(newPinnedDirectState.title.value, 'Alice Renamed');
        expect(oldPinnedDirectState.title.value, 'Alice Mercer'); // detached/disposed

        // HandleService redacted-mode listeners still work after reset().
        settingsSvc.settings.redactedMode.value = true;
        await Future<void>.delayed(Duration.zero);
        expect(newAliceHandleState.displayName.value, isNot('Alice Renamed'));
        settingsSvc.settings.redactedMode.value = false;
        await Future<void>.delayed(Duration.zero);

        // ChatsService sorting, unread count, and latest messages preserved.
        expect(
          chatsSvc.allChats.map((c) => c.guid).toList(),
          [seed.pinnedDirect.guid, seed.pinnedGroup.guid, seed.unpinnedSms.guid],
        );
        expect(chatsSvc.unreadCount.value, 2);
        expect(newPinnedGroupState.latestMessage.value?.guid, seed.groupMsg1.guid);
        expect(newPinnedGroupState.chat.latestMessage?.attachments.single.transferName, 'roadmap.png');

        // CustomGroupsService reloaded with live Drift chat IDs.
        expect(customGroupsSvc.groups, hasLength(1));
        final reloadedVip = customGroupsSvc.groups.single;
        expect(reloadedVip.name, 'VIP');
        expect(
          reloadedVip.chatIds.toSet(),
          {newPinnedDirectState.chat.id!, newPinnedGroupState.chat.id!},
        );
        expect(
          chatsSvc
              .getFilteredChats(filters: ChatListFilters(customGroupIds: {reloadedVip.id!}))
              .map((c) => c.guid)
              .toSet(),
          {seed.pinnedDirect.guid, seed.pinnedGroup.guid},
        );

        // ThemesService & FCM preserved.
        final reloadedTheme = themesSvc.findByName('CustomMidnight');
        expect(reloadedTheme, isNotNull);
        expect(reloadedTheme!.gradientBg, isTrue);
        expect(reloadedTheme.googleFont, 'JetBrains Mono');
        expect((await FcmRepo.getFcmData())?.projectID, 'live-switch-proj');

        // Old MessagesService was unregistered; re-opening on Drift loads messages, attachments, reactions, and FTS5.
        expect(maybeFindMessagesSvc(seed.pinnedGroup.guid), isNull);
        final newMsgSvc = await _openMessagesService(newPinnedGroupState.chat);
        expect(identical(newMsgSvc, oldMsgSvc), isFalse);
        final loadedGroupMsg = newMsgSvc.struct.getMessage(seed.groupMsg1.guid!);
        expect(loadedGroupMsg, isNotNull);
        expect(loadedGroupMsg!.isBookmarked, isTrue);
        expect(loadedGroupMsg.metadata?['priority'], 'high');
        expect(loadedGroupMsg.attachments.single.guid, seed.groupAttachment.guid);
        expect(newMsgSvc.struct.reactions.map((r) => r.guid), contains(seed.groupReaction.guid));

        final ftsHits = await MessageRepo.searchMessages('roadmap deck');
        expect(ftsHits.map((m) => m.guid), [seed.groupMsg1.guid]);

        // Legacy ObjectBox store was archived to objectbox.bak.
        expect(Directory(p.join(tempDir.path, 'objectbox.bak')).existsSync(), isTrue);
      },
    );
  });

  group('Live Drift -> ObjectBox engine switch with DB ID remapping', () {
    test(
      'remaps non-contiguous Drift IDs cleanly across ChatsService, HandleService, CustomGroupsService, and MessagesService',
      () async {
        await initServices(initialEngine: DatabaseStorageEngine.drift);
        expect(Database.activeEngine, DatabaseStorageEngine.drift);

        // Introduce ID gaps in Drift so ObjectBox assigns strictly different sequential IDs!
        final seed = await _seedRealisticDataset(introduceIdGaps: true);
        expect(seed.alice.id!, greaterThan(4));
        expect(seed.pinnedDirect.id!, greaterThan(4));
        expect(seed.vipGroup.id!, greaterThan(4));

        await themesSvc.init();
        await customGroupsSvc.init();
        await chatsSvc.init(force: true);

        // Select the old Drift custom group ID in filters to verify stale-ID pruning on remap.
        chatsSvc.chatListFilters.value = ChatListFilters(customGroupIds: {seed.vipGroup.id!});

        // Open a MessagesService before switching.
        final preSwitchMsgSvc = await _openMessagesService(chatsSvc.findChatByGuid(seed.pinnedGroup.guid)!);
        expect(preSwitchMsgSvc.struct.getMessage(seed.groupMsg1.guid!), isNotNull);

        // Switch Drift -> ObjectBox live.
        final result = await _performLiveEngineSwitch(
          from: DatabaseStorageEngine.drift,
          to: DatabaseStorageEngine.objectbox,
          appDocDirPath: tempDir.path,
        );
        expect(result.success, isTrue, reason: result.error);
        expect(Database.activeEngine, DatabaseStorageEngine.objectbox);
        expect(prefsSvc.database.getStorageEngine(), DatabaseStorageEngine.objectbox.key);

        // Verify ObjectBox assigned new sequential IDs distinct from gapped Drift IDs.
        final obxPinnedDirect = chatsSvc.findChatByGuid(seed.pinnedDirect.guid)!;
        final obxPinnedGroup = chatsSvc.findChatByGuid(seed.pinnedGroup.guid)!;
        final obxAlice = (await HandleRepo.findByUniqueKey('+15551110001/iMessage', hydrateContacts: true))!;
        final obxVip = customGroupsSvc.groups.single;

        expect(obxPinnedDirect.id, isNotNull);
        expect(obxPinnedDirect.id, isNot(seed.pinnedDirect.id));
        expect(obxAlice.id, isNot(seed.alice.id));
        expect(obxVip.id, isNot(seed.vipGroup.id));

        // Stale Drift handle ID is evicted from HandleService; new ObjectBox handle ID is live.
        expect(handleSvc.getHandleState(seed.alice.id!), isNull);
        expect(handleSvc.getHandleState(obxAlice.id!), isNotNull);
        expect(handleSvc.getHandleState(obxAlice.id!)!.displayName.value, 'Alice Mercer');

        // CustomGroupsService has remapped chatIds and pruned the stale Drift group filter ID.
        expect(obxVip.chatIds.toSet(), {obxPinnedDirect.id!, obxPinnedGroup.id!});
        expect(chatsSvc.chatListFilters.value.customGroupIds, isEmpty);
        expect(
          chatsSvc
              .getFilteredChats(filters: ChatListFilters(customGroupIds: {obxVip.id!}))
              .map((c) => c.guid)
              .toSet(),
          {seed.pinnedDirect.guid, seed.pinnedGroup.guid},
        );

        // Re-opened MessagesService on ObjectBox reads all messages + reactions using the new chat.id.
        final postSwitchMsgSvc = await _openMessagesService(obxPinnedGroup);
        expect(postSwitchMsgSvc.chat.id, obxPinnedGroup.id);
        expect(postSwitchMsgSvc.struct.getMessage(seed.groupMsg1.guid!)?.chatId, obxPinnedGroup.id);
        expect(postSwitchMsgSvc.struct.reactions.map((r) => r.guid), contains(seed.groupReaction.guid));

        // Live writes on ObjectBox work cleanly after switch.
        final obxNewMsg = await MessageRepo.upsertMessage(
          Message(
            guid: 'msg-authored-on-obx',
            chatId: obxPinnedGroup.id,
            isFromMe: true,
            text: 'Written on ObjectBox after live switch',
            dateCreated: DateTime.utc(2026, 5, 2, 10, 0),
          ),
        );
        chatsSvc.updateChatLatestMessage(obxPinnedGroup.guid, obxNewMsg);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(chatsSvc.getChatState(obxPinnedGroup.guid)!.latestMessage.value?.guid, 'msg-authored-on-obx');
        expect((await ChatRepo.findByGuid(obxPinnedGroup.guid))?.latestMessageId, obxNewMsg.id);
      },
    );

    test(
      'full Drift -> ObjectBox -> Drift round-trip preserves ObjectBox-authored messages and keeps DB watchers alive',
      () async {
        await initServices(initialEngine: DatabaseStorageEngine.drift);
        final seed = await _seedRealisticDataset();
        await themesSvc.init();
        await customGroupsSvc.init();
        await chatsSvc.init(force: true);

        // Hop 1: Drift -> ObjectBox
        final toObx = await _performLiveEngineSwitch(
          from: DatabaseStorageEngine.drift,
          to: DatabaseStorageEngine.objectbox,
          appDocDirPath: tempDir.path,
        );
        expect(toObx.success, isTrue, reason: toObx.error);
        expect(Database.activeEngine, DatabaseStorageEngine.objectbox);

        // Author a new message + new chat while running live on ObjectBox.
        final obxGroup = chatsSvc.findChatByGuid(seed.pinnedGroup.guid)!;
        final obxMsg = await MessageRepo.upsertMessage(
          Message(
            guid: 'msg-roundtrip-obx',
            chatId: obxGroup.id,
            isFromMe: true,
            text: 'Created during ObjectBox phase',
            dateCreated: DateTime.utc(2026, 5, 3, 15, 0),
          ),
        );
        await ChatRepo.updateLatestMessage(obxGroup.id!, obxMsg.id, obxMsg.dateCreated);

        // Hop 2: ObjectBox -> Drift
        final backToDrift = await _performLiveEngineSwitch(
          from: DatabaseStorageEngine.objectbox,
          to: DatabaseStorageEngine.drift,
          appDocDirPath: tempDir.path,
        );
        expect(backToDrift.success, isTrue, reason: backToDrift.error);
        expect(Database.activeEngine, DatabaseStorageEngine.drift);

        expect(chatsSvc.getChatState(seed.pinnedGroup.guid)!.latestMessage.value?.guid, 'msg-roundtrip-obx');
        expect((await MessageRepo.searchMessages('ObjectBox phase')).map((m) => m.guid), ['msg-roundtrip-obx']);

        // Verify ChatsService reactive DB watcher (initDbWatchers) picks up a newly inserted Drift chat.
        final brandNew = await ChatRepo.upsertChat(
          Chat(
            guid: 'iMessage;-;+15557778888',
            chatIdentifier: '+15557778888',
            latestMessageDate: DateTime.utc(2026, 5, 4, 12, 0),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(chatsSvc.findChatByGuid(brandNew.guid), isNotNull);
        expect(chatsSvc.length, 4);
      },
    );
  });

  group('Migration failure rollback, guards & engine auto-detection', () {
    test('mid-write and verification failures roll back cleanly without corrupting active Drift store', () async {
      await initServices(initialEngine: DatabaseStorageEngine.drift);
      final seed = await _seedRealisticDataset();
      await themesSvc.init();
      await customGroupsSvc.init();
      await chatsSvc.init(force: true);

      for (final failInVerify in [false, true]) {
        final failingBackend = _FailingTargetBackend(
          DatabaseStorageEngine.objectbox,
          failInVerifyCounts: failInVerify,
        );
        StorageMigrationService.registerBackend(failingBackend);

        final progress = <MigrationProgress>[];
        final result = await _performLiveEngineSwitch(
          from: DatabaseStorageEngine.drift,
          to: DatabaseStorageEngine.objectbox,
          appDocDirPath: tempDir.path,
          onProgress: progress.add,
        );

        expect(result.success, isFalse);
        expect(result.error, contains(failInVerify ? 'verification mismatch' : 'disk full'));
        expect(progress.last.stage, MigrationStage.failed);
        expect(failingBackend.rolledBack, isTrue);
        expect(failingBackend.committed, isFalse);

        // Active engine was reopened cleanly on Drift with all data intact.
        expect(Database.activeEngine, DatabaseStorageEngine.drift);
        expect(Database.isInitialized, isTrue);
        expect(await ChatRepo.countActiveChats(), 3);
        expect((await MessageRepo.findByGuid(seed.groupMsg1.guid!))?.text, 'Quarterly roadmap deck attached');
        expect((await CustomGroupRepo.getAll()).single.name, 'VIP');
        expect((await ThemeRepo.findByName('CustomMidnight'))?.googleFont, 'JetBrains Mono');

        StorageMigrationService.unregisterBackend(DatabaseStorageEngine.objectbox);
      }
    });

    test('rejects identical engine, missing source store, and concurrent in-flight migrations', () async {
      await initServices(initialEngine: DatabaseStorageEngine.drift);
      await _seedRealisticDataset();

      // 1. Identical source & target
      final sameRes = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: tempDir.path,
      );
      expect(sameRes.success, isFalse);
      expect(sameRes.error, contains('identical'));

      // 2. Missing source store in empty directory
      final emptyDir = await Directory.systemTemp.createTemp('bb_empty_mig_');
      addTearDown(() async {
        if (await emptyDir.exists()) await emptyDir.delete(recursive: true);
      });
      final missingRes = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.objectbox,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: emptyDir.path,
      );
      expect(missingRes.success, isFalse);
      expect(missingRes.error, contains('not found'));

      // 3. Concurrent in-flight migration guard
      await Database.close();
      final started = Completer<void>();
      final gate = Completer<void>();
      StorageMigrationService.registerBackend(_SlowTargetBackend(DatabaseStorageEngine.objectbox, started, gate));

      final firstFuture = StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
      );
      await started.future;

      final concurrentRes = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
      );
      expect(concurrentRes.success, isFalse);
      expect(concurrentRes.error, contains('already in progress'));

      gate.complete();
      final firstRes = await firstFuture;
      expect(firstRes.success, isTrue, reason: firstRes.error);
    });

    test('Database.init auto-detects legacy ObjectBox store vs fresh Drift install when no engine is persisted', () async {
      // Seed a legacy ObjectBox directory on disk with no persisted engine preference.
      await initServices(initialEngine: DatabaseStorageEngine.objectbox);
      await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;legacy-detect'));
      await Database.close();

      // Clear persisted storageEngine & driftMigrationComplete prefs, then cold-init without override.
      prefsSvc = await _initMockPrefs();
      GetIt.I.unregister<SharedPreferencesService>();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      await Database.init();
      expect(Database.activeEngine, DatabaseStorageEngine.objectbox);
      expect(prefsSvc.database.getStorageEngine(), DatabaseStorageEngine.objectbox.key);
      expect((await ChatRepo.findByGuid('iMessage;-;legacy-detect')), isNotNull);

      // Fresh directory with no stores -> auto-selects Drift and persists 'drift'.
      await Database.close();
      final freshDir = await Directory.systemTemp.createTemp('bb_fresh_detect_');
      addTearDown(() async {
        if (await freshDir.exists()) await freshDir.delete(recursive: true);
      });
      filesystemSvc.appDocDir = freshDir;
      prefsSvc = await _initMockPrefs();
      GetIt.I.unregister<SharedPreferencesService>();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      await Database.init();
      expect(Database.activeEngine, DatabaseStorageEngine.drift);
      expect(prefsSvc.database.getStorageEngine(), DatabaseStorageEngine.drift.key);
    });
  });
}
