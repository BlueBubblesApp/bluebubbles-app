import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
  });

  group('AppDatabase schema & pragmas', () {
    test('creates all 11 tables, 17 indexes, and messages_fts virtual table', () async {
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
          .get();
      final tableNames = tables.map((r) => r.read<String>('name')).toSet();

      expect(
        tableNames,
        containsAll(<String>[
          'chats',
          'handles',
          'messages',
          'attachments',
          'contacts_v2',
          'custom_groups',
          'themes',
          'fcm_data',
          'chat_handles',
          'contact_handles',
          'custom_group_chats',
          'messages_fts',
        ]),
      );

      final indexes = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%'")
          .get();
      final indexNames = indexes.map((r) => r.read<String>('name')).toSet();

      expect(
        indexNames,
        containsAll(<String>[
          'idx_messages_chat_timeline',
          'idx_messages_associated_guid',
          'idx_messages_thread_originator',
          'idx_messages_bookmarked',
          'idx_messages_original_rowid',
          'idx_messages_handle_fk',
          'idx_messages_schedule_type',
          'idx_chats_active_order',
          'idx_chats_identifier',
          'idx_attachments_message',
          'idx_attachments_mime',
          'idx_handles_address',
          'idx_handles_original_rowid',
          'idx_chat_handles_handle',
          'idx_chat_handles_chat_order',
          'idx_contact_handles_handle',
          'idx_custom_group_chats_chat',
        ]),
      );

      final fkEnabled = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(fkEnabled.read<int>('foreign_keys'), 1);
    });

    test('enforces foreign keys and cascades chat deletion', () async {
      final chatId = await db.into(db.chatsTable).insert(
            ChatsTableCompanion.insert(guid: 'iMessage;-;+15551234567'),
          );
      final handleId = await db.into(db.handlesTable).insert(
            HandlesTableCompanion.insert(
              uniqueAddressAndService: '+15551234567/iMessage',
              address: '+15551234567',
            ),
          );
      await db.into(db.chatHandlesTable).insert(
            ChatHandlesTableCompanion.insert(chatId: chatId, handleId: handleId, sortOrder: const Value(0)),
          );
      final msgId = await db.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: const Value('msg-1'),
              chatId: Value(chatId),
              handleFk: Value(handleId),
              messageText: const Value('Hello Drift!'),
              dateCreated: const Value(1700000000123),
            ),
          );
      await db.into(db.attachmentsTable).insert(
            AttachmentsTableCompanion.insert(
              guid: const Value('att-1'),
              messageId: Value(msgId),
              mimeType: const Value('image/jpeg'),
            ),
          );
      await (db.update(db.chatsTable)..where((c) => c.id.equals(chatId))).write(
        ChatsTableCompanion(latestMessageId: Value(msgId), latestMessageDate: const Value(1700000000123)),
      );

      // Deleting the latest message sets chats.latest_message_id to NULL and cascades attachments
      await (db.delete(db.messagesTable)..where((m) => m.id.equals(msgId))).go();
      final updatedChat = await (db.select(db.chatsTable)..where((c) => c.id.equals(chatId))).getSingle();
      expect(updatedChat.latestMessageId, isNull);
      expect(await db.select(db.attachmentsTable).get(), isEmpty);

      // Deleting chat cascades chat_handles
      await (db.delete(db.chatsTable)..where((c) => c.id.equals(chatId))).go();
      expect(await db.select(db.chatHandlesTable).get(), isEmpty);
    });

    test('keeps messages_fts in sync on insert, update, delete, and bulk rebuild', () async {
      final chatId = await db.into(db.chatsTable).insert(
            ChatsTableCompanion.insert(guid: 'iMessage;-;fts-test'),
          );

      final msgId = await db.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: const Value('fts-1'),
              chatId: Value(chatId),
              messageText: const Value('Quarterly planning meeting tomorrow'),
              subject: const Value('Roadmap'),
              dateCreated: const Value(1700000001000),
            ),
          );

      Future<List<int>> searchFts(String raw) async {
        final q = sanitizeFts5Query(raw);
        final rows = await db.customSelect(
          'SELECT rowid FROM messages_fts WHERE messages_fts MATCH ?',
          variables: [Variable.withString(q)],
        ).get();
        return rows.map((r) => r.read<int>('rowid')).toList();
      }

      expect(await searchFts('meeting'), [msgId]);
      expect(await searchFts('road'), [msgId]); // prefix match on subject

      // Update text
      await (db.update(db.messagesTable)..where((m) => m.id.equals(msgId))).write(
        const MessagesTableCompanion(messageText: Value('Canceled sync call')),
      );
      expect(await searchFts('meeting'), isEmpty);
      expect(await searchFts('canceled'), [msgId]);

      // Delete
      await (db.delete(db.messagesTable)..where((m) => m.id.equals(msgId))).go();
      expect(await searchFts('canceled'), isEmpty);

      // Bulk import with dropped triggers + rebuild
      await db.dropFtsTriggers();
      final bulkId = await db.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: const Value('fts-bulk'),
              chatId: Value(chatId),
              messageText: const Value('Bulk imported lunch meeting'),
              dateCreated: const Value(1700000002000),
            ),
          );
      expect(await searchFts('lunch'), isEmpty);
      await db.recreateFtsTriggersAndRebuild();
      expect(await searchFts('lunch'), [bulkId]);
    });

    test('EXPLAIN QUERY PLAN confirms index usage for core BlueBubbles queries', () async {
      Future<String> plan(String sql) async {
        final rows = await db.customSelect('EXPLAIN QUERY PLAN $sql').get();
        return rows.map((r) => r.read<String>('detail')).join(' | ');
      }

      final timelinePlan = await plan(
        'SELECT * FROM messages WHERE chat_id = 1 AND date_deleted IS NULL ORDER BY date_created DESC LIMIT 50',
      );
      expect(timelinePlan, contains('idx_messages_chat_timeline'));

      final assocPlan = await plan(
        "SELECT * FROM messages WHERE associated_message_guid = 'p:0/abc'",
      );
      expect(assocPlan, contains('idx_messages_associated_guid'));

      final chatListPlan = await plan(
        'SELECT * FROM chats WHERE date_deleted IS NULL ORDER BY is_pinned DESC, pin_index ASC, latest_message_date DESC',
      );
      expect(chatListPlan, contains('idx_chats_active_order'));

      final attPlan = await plan('SELECT * FROM attachments WHERE message_id = 42');
      expect(attPlan, contains('idx_attachments_message'));

      final ftsPlan = await plan("SELECT rowid FROM messages_fts WHERE messages_fts MATCH '\"meeting\"*'");
      expect(ftsPlan.toLowerCase(), contains('messages_fts'));
    });

    test('resetMessagingData preserves themes and fcm_data', () async {
      await db.into(db.chatsTable).insert(ChatsTableCompanion.insert(guid: 'chat-a'));
      await db.into(db.themesTable).insert(
            ThemesTableCompanion.insert(name: 'OLED Dark', themeDataJson: '{}'),
          );
      await db.into(db.fcmDataTable).insert(
            const FcmDataTableCompanion(projectId: Value('proj-1')),
          );

      await db.resetMessagingData();

      expect(await db.select(db.chatsTable).get(), isEmpty);
      expect(await db.select(db.themesTable).get(), hasLength(1));
      expect(await db.select(db.fcmDataTable).get(), hasLength(1));

      await db.resetAll();
      expect(await db.select(db.themesTable).get(), isEmpty);
      expect(await db.select(db.fcmDataTable).get(), isEmpty);
    });
  });
}
