import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/migration/backends/drift_migration_backend.dart';
import 'package:bluebubbles/database/migration/storage_migration_service.dart';
import 'package:bluebubbles/database/repositories/drift/drift_chat_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_message_repository.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// In-memory source reader with intentional duplicate handles/chats/messages
/// to verify sourceId aliasing and bounded latestMessageDate tracking.
class _DuplicateSourceReader implements StorageMigrationReader {
  @override
  Future<List<FCMData>> readFcmData() async => const [];

  @override
  Future<List<RawThemeMigrationRecord>> readThemes() async => const [];

  @override
  Future<List<Handle>> readHandles() async => [
    Handle(id: 1, address: '+15551112222', service: 'iMessage'),
    // Duplicate uniqueAddressAndService with different sourceId:
    Handle(id: 2, address: '+15551112222', service: 'iMessage'),
  ];

  @override
  Future<List<ContactV2>> readContacts() async => [
    ContactV2(id: 1, nativeContactId: 'c1', displayName: 'Alice', handleIds: [2]),
  ];

  @override
  Future<List<ChatMigrationRecord>> readChats() async => [
    ChatMigrationRecord(
      chat: Chat(id: 10, guid: 'chat-dup'),
      orderedHandleSourceIds: const [2],
      latestMessageSourceId: 101,
    ),
    // Duplicate chat GUID with different sourceId:
    ChatMigrationRecord(
      chat: Chat(id: 11, guid: 'chat-dup'),
      orderedHandleSourceIds: const [1],
      latestMessageSourceId: null,
    ),
  ];

  @override
  Future<int> countMessages() async => 2;

  @override
  Stream<List<Message>> streamMessages({int chunkSize = 1000}) async* {
    yield [
      Message(
        id: 100,
        guid: 'msg-dup',
        chatId: 11, // References duplicate chat sourceId 11 -> must alias to 10!
        handleFk: 2, // References duplicate handle sourceId 2 -> must alias to 1!
        text: 'hello',
        dateCreated: DateTime.utc(2025, 5, 1, 12, 0),
      ),
      Message(
        id: 101,
        guid: 'msg-dup', // Duplicate GUID -> must alias 101 -> 100!
        chatId: 10,
        handleFk: 1,
        text: 'hello',
        dateCreated: DateTime.utc(2025, 5, 1, 12, 0),
      ),
    ];
  }

  @override
  Future<int> countAttachments() async => 1;

  @override
  Stream<List<Attachment>> streamAttachments({int chunkSize = 1000}) async* {
    yield [
      // References duplicate message sourceId 101 -> must alias to surviving target message 100!
      Attachment(id: 500, guid: 'att-alias', messageId: 101, transferName: 'pic.jpg'),
    ];
  }

  @override
  Future<List<CustomGroup>> readCustomGroups() async => [
    CustomGroup(id: 1, name: 'VIP', chatIds: [11]),
  ];

  @override
  Future<void> close() async {}
}

class _BlockingBackend implements StorageMigrationBackend {
  _BlockingBackend(this.engine, this.started, this.release);

  @override
  final DatabaseStorageEngine engine;
  final Completer<void> started;
  final Completer<void> release;

  @override
  Future<bool> exists(String appDocDirPath) async => true;

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    return _DuplicateSourceReader();
  }

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) {
    throw UnimplementedError();
  }

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {}

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {}
}

void main() {
  group('StorageMigrationPipeline duplicate sourceId aliasing', () {
    test('aliases duplicate handle/chat/message IDs into surviving Drift rows without orphaning FKs', () async {
      final dir = await Directory.systemTemp.createTemp('bb_mig_alias_');
      try {
        const backend = DriftMigrationBackend();
        final writer = await backend.openWriter(dir.path);

        final result = await StorageMigrationPipeline.run(reader: _DuplicateSourceReader(), writer: writer);
        expect(result.success, isTrue, reason: result.error);
        expect(result.migratedCounts[MigrationTable.handles], 1);
        expect(result.migratedCounts[MigrationTable.chats], 1);
        expect(result.migratedCounts[MigrationTable.messages], 1);
        expect(result.migratedCounts[MigrationTable.attachments], 1);
        expect(result.migratedCounts[MigrationTable.customGroupChats], 1);

        final db = await AppDatabase.open(
          dbPath: p.join(dir.path, driftDbFilename),
          mode: DriftConnectionMode.directBackground,
        );
        try {
          final chatRepo = DriftChatRepository(db);
          final msgRepo = DriftMessageRepository(db);
          final chat = await chatRepo.findByGuid('chat-dup');
          expect(chat, isNotNull);
          expect(chat!.handles.length, 1);
          expect(chat.handles.first.id, 1);
          expect(chat.latestMessageId, 100);
          expect(chat.customGroupIds, [1]);

          final msg = await msgRepo.findByGuid('msg-dup');
          expect(msg, isNotNull);
          expect(msg!.chatId, 10);
          expect(msg.handleFk, 1);
          expect(msg.attachments.map((a) => a.guid), ['att-alias']);
        } finally {
          await db.close();
        }
      } finally {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
  });

  group('StorageMigrationService re-entrancy mutex', () {
    tearDown(() {
      StorageMigrationService.unregisterBackend(DatabaseStorageEngine.objectbox);
      StorageMigrationService.unregisterBackend(DatabaseStorageEngine.drift);
    });

    test('rejects concurrent second migrate() while first migration is in flight', () async {
      final dir = await Directory.systemTemp.createTemp('bb_mig_mutex_');
      final started = Completer<void>();
      final release = Completer<void>();
      StorageMigrationService.registerBackend(_BlockingBackend(DatabaseStorageEngine.objectbox, started, release));
      StorageMigrationService.registerBackend(const DriftMigrationBackend());

      try {
        final firstFuture = StorageMigrationService.migrate(
          from: DatabaseStorageEngine.objectbox,
          to: DatabaseStorageEngine.drift,
          appDocDirPath: dir.path,
        );
        await started.future;

        final secondResult = await StorageMigrationService.migrate(
          from: DatabaseStorageEngine.objectbox,
          to: DatabaseStorageEngine.drift,
          appDocDirPath: dir.path,
        );
        expect(secondResult.success, isFalse);
        expect(secondResult.error, contains('already in progress'));

        release.complete();
        final firstResult = await firstFuture;
        expect(firstResult.success, isTrue);
      } finally {
        if (!release.isCompleted) release.complete();
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });
  });
}
