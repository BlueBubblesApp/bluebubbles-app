import 'dart:io';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/migration/storage_migration_service.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_fcm_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_theme_repository.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('StorageMigrationService', () {
    test('reports native supported engines and valid migration targets', () {
      expect(
        StorageMigrationService.supportedEngines,
        containsAll([DatabaseStorageEngine.drift, DatabaseStorageEngine.objectbox]),
      );
      expect(
        StorageMigrationService.migrationTargetsFrom(DatabaseStorageEngine.drift),
        contains(DatabaseStorageEngine.objectbox),
      );
      expect(
        StorageMigrationService.migrationTargetsFrom(DatabaseStorageEngine.objectbox),
        contains(DatabaseStorageEngine.drift),
      );
      expect(
        StorageMigrationService.canMigrate(from: DatabaseStorageEngine.drift, to: DatabaseStorageEngine.objectbox),
        isTrue,
      );
      expect(
        StorageMigrationService.canMigrate(from: DatabaseStorageEngine.objectbox, to: DatabaseStorageEngine.drift),
        isTrue,
      );
      expect(
        StorageMigrationService.canMigrate(from: DatabaseStorageEngine.drift, to: DatabaseStorageEngine.drift),
        isFalse,
      );
    });

    test('full bidirectional round-trip: Drift -> ObjectBox -> Drift preserves all entities & relations', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_roundtrip_migration_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final driftPath = p.join(tempDir.path, 'bluebubbles.sqlite');

      // 1. Seed Drift database with all 8 entity types + 3 junction tables + latestMessage.
      final seedDb = await AppDatabase.open(dbPath: driftPath, mode: DriftConnectionMode.directBackground);
      try {
        await DriftFcmRepository(seedDb).saveFcmData(
          FCMData(
            projectID: 'rt-proj',
            storageBucket: 'rt-bucket',
            apiKey: 'rt-key',
            firebaseURL: 'https://rt.firebaseio.com',
            clientID: 'rt-client',
            applicationID: 'rt-app',
          ),
        );
        await DriftThemeRepository(seedDb).upsertTheme(
          ThemeStruct(name: 'RoundTripTheme', gradientBg: true, googleFont: 'Inter'),
        );

        final h1 = await DriftHandleRepository(seedDb).upsertHandle(
          Handle(originalROWID: 101, address: '+15550101010', service: 'iMessage', color: 'ff00ff'),
        );
        final h2 = await DriftHandleRepository(seedDb).upsertHandle(
          Handle(originalROWID: 102, address: 'bob@example.com', service: 'iMessage'),
        );

        final c1 = await DriftContactRepository(seedDb).upsertContact(
          ContactV2(
            nativeContactId: 'rt-contact-1',
            displayName: 'Alice Roundtrip',
            isNative: true,
            addresses: ['+15550101010'],
            phoneNumbers: [const ContactPhone(number: '+15550101010', label: 'mobile')],
          ),
        );
        await DriftContactRepository(seedDb).replaceHandleLinks(c1.id, [h1.id!]);

        final groupChat = await DriftChatRepository(seedDb).upsertChat(
          Chat(
            guid: 'iMessage;+;rt-group',
            chatIdentifier: 'rt-group',
            displayName: 'Perf Test Group',
            isPinned: true,
            pinIndex: 0,
            lockChatName: true,
          ),
        );
        await DriftChatRepository(seedDb).setHandles(groupChat.id!, [h2.id!, h1.id!]);

        final m1 = await DriftMessageRepository(seedDb).upsertMessage(
          Message(
            guid: 'rt-msg-1',
            chatId: groupChat.id,
            handleFk: h1.id,
            handleId: 101,
            isFromMe: false,
            text: 'Observatory benchmark payload',
            subject: 'Benchmarks',
            isBookmarked: true,
            hasEffectPlayed: true,
            hasAttachments: true,
            metadata: {'customKey': 'customVal'},
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1700000001000),
          ),
        );
        await DriftAttachmentRepository(seedDb).upsertAttachment(
          Attachment(
            guid: 'rt-att-1',
            messageId: m1.id,
            transferName: 'chart.png',
            mimeType: 'image/png',
            totalBytes: 4096,
            isDownloaded: true,
          ),
        );
        await DriftChatRepository(seedDb).updateLatestMessage(groupChat.id!, m1.id, m1.dateCreated);

        await DriftCustomGroupRepository(seedDb).upsertGroup(
          CustomGroup(name: 'Benchmark Group', sortOrder: 0, chatIds: [groupChat.id!]),
          replaceChats: true,
        );
      } finally {
        await seedDb.close();
      }

      // 2. Migrate Drift -> ObjectBox via StorageMigrationService (runs in background isolate).
      final progressToObx = <MigrationProgress>[];
      final toObxResult = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
        onProgress: progressToObx.add,
      );
      expect(toObxResult.success, isTrue, reason: toObxResult.error);
      expect(progressToObx.last.stage, MigrationStage.done);
      expect(toObxResult.migratedCounts[MigrationTable.chats], 1);
      expect(toObxResult.migratedCounts[MigrationTable.messages], 1);
      expect(toObxResult.migratedCounts[MigrationTable.attachments], 1);
      expect(toObxResult.migratedCounts[MigrationTable.customGroups], 1);

      // 3. Open the migrated ObjectBox store, verify every entity/relation, and write a new message there.
      final obxStore = await obx.openStore(directory: p.join(tempDir.path, 'objectbox'));
      try {
        expect((await ObjectBoxFcmRepository(obxStore).getFcmData())?.projectID, 'rt-proj');
        expect((await ObjectBoxThemeRepository(obxStore).findByName('RoundTripTheme'))?.googleFont, 'Inter');
        expect((await ObjectBoxHandleRepository(obxStore).getAll()).length, 2);

        final obxContact = await ObjectBoxContactRepository(obxStore).findByNativeId(
          'rt-contact-1',
          hydrateHandles: true,
        );
        expect(obxContact?.displayName, 'Alice Roundtrip');
        expect(obxContact?.handles.single.address, '+15550101010');

        final obxChat = (await ObjectBoxChatRepository(obxStore).findByGuid('iMessage;+;rt-group'))!;
        expect(obxChat.displayName, 'Perf Test Group');
        expect(obxChat.lockChatName, isTrue);
        // ObjectBox ToMany stores relations ordered by target ID ascending; verify membership is preserved.
        expect(obxChat.handles.map((h) => h.address).toList(), unorderedEquals(['bob@example.com', '+15550101010']));
        expect(obxChat.latestMessage?.guid, 'rt-msg-1');
        expect(obxChat.latestMessage?.attachments.single.guid, 'rt-att-1');

        final obxMsg = (await ObjectBoxMessageRepository(obxStore).findByGuid('rt-msg-1'))!;
        expect(obxMsg.isBookmarked, isTrue);
        expect(obxMsg.hasEffectPlayed, isTrue);
        expect(obxMsg.metadata?['customKey'], 'customVal');

        final obxGroup = (await ObjectBoxCustomGroupRepository(obxStore).findByName('Benchmark Group'))!;
        expect(obxGroup.chatIds, [obxChat.id]);

        // Add a brand-new message while running on ObjectBox to verify round-trip back to Drift captures it.
        final m2 = await ObjectBoxMessageRepository(obxStore).upsertMessage(
          Message(
            guid: 'rt-msg-2-from-obx',
            chatId: obxChat.id,
            isFromMe: true,
            text: 'Written while testing ObjectBox speed',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1700000009000),
          ),
        );
        await ObjectBoxChatRepository(obxStore).updateLatestMessage(obxChat.id!, m2.id, m2.dateCreated);
      } finally {
        obxStore.close();
      }

      // 4. Migrate back ObjectBox -> Drift via StorageMigrationService.
      final backToDriftResult = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.objectbox,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: tempDir.path,
      );
      expect(backToDriftResult.success, isTrue, reason: backToDriftResult.error);
      expect(backToDriftResult.migratedCounts[MigrationTable.messages], 2);

      // 5. Reopen Drift and verify both original + ObjectBox-authored messages, FTS5 search, and relations.
      final verifyDb = await AppDatabase.open(dbPath: driftPath, mode: DriftConnectionMode.directBackground);
      try {
        final chat = (await DriftChatRepository(verifyDb).findByGuid('iMessage;+;rt-group'))!;
        expect(chat.latestMessage?.guid, 'rt-msg-2-from-obx');
        expect(chat.handles.map((h) => h.address).toList(), unorderedEquals(['bob@example.com', '+15550101010']));

        final ftsHits = await DriftMessageRepository(verifyDb).searchMessages('ObjectBox speed');
        expect(ftsHits.map((m) => m.guid).toList(), ['rt-msg-2-from-obx']);

        final origMsg = (await DriftMessageRepository(verifyDb).findByGuid('rt-msg-1'))!;
        expect(origMsg.isBookmarked, isTrue);
        expect(origMsg.attachments.single.transferName, 'chart.png');
        expect(origMsg.attachments.single.message?.guid, 'rt-msg-1');

        final groups = await DriftCustomGroupRepository(verifyDb).getAll();
        expect(groups.single.name, 'Benchmark Group');
        expect(groups.single.chatIds, [chat.id]);
      } finally {
        await verifyDb.close();
      }
    });

    test('supports registering a custom StorageMigrationBackend without modifying pipeline code', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_custom_backend_');
      addTearDown(() {
        StorageMigrationService.unregisterBackend(DatabaseStorageEngine.objectbox);
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final driftPath = p.join(tempDir.path, 'bluebubbles.sqlite');
      final db = await AppDatabase.open(dbPath: driftPath, mode: DriftConnectionMode.directBackground);
      try {
        final chat = await DriftChatRepository(db).upsertChat(Chat(guid: 'iMessage;-;custom-target'));
        await DriftMessageRepository(db).upsertMessage(
          Message(guid: 'custom-m1', chatId: chat.id, text: 'Hello pluggable backend'),
        );
      } finally {
        await db.close();
      }

      final recorder = _InMemoryRecordingBackend(DatabaseStorageEngine.objectbox);
      StorageMigrationService.registerBackend(recorder);

      final result = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
      );

      expect(result.success, isTrue, reason: result.error);
      expect(recorder.committed, isTrue);
      expect(recorder.writtenChats.single.chat.guid, 'iMessage;-;custom-target');
      expect(recorder.writtenMessages.single.text, 'Hello pluggable backend');
    });
  });
}

class _InMemoryRecordingBackend implements StorageMigrationBackend {
  _InMemoryRecordingBackend(this.engine);

  @override
  final DatabaseStorageEngine engine;

  bool committed = false;
  final List<ChatMigrationRecord> writtenChats = <ChatMigrationRecord>[];
  final List<Message> writtenMessages = <Message>[];

  @override
  Future<bool> exists(String appDocDirPath) async => true;

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) => throw UnimplementedError();

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) async => _InMemoryRecordingWriter(this);

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {}

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {}
}

class _InMemoryRecordingWriter implements StorageMigrationWriter {
  _InMemoryRecordingWriter(this._backend);

  final _InMemoryRecordingBackend _backend;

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
  ) async {
    _backend.writtenChats.addAll(rows);
    return (
      chatIdMap: {
        for (final r in rows)
          if (r.chat.id != null) r.chat.id!: r.chat.id!,
      },
      chats: rows.length,
      links: 0,
    );
  }

  @override
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  ) async {
    _backend.writtenMessages.addAll(rows);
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
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts) async {}

  @override
  Future<void> commit() async {
    _backend.committed = true;
  }

  @override
  Future<void> rollback() async {}
}
