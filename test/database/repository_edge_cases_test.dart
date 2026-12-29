import 'dart:io';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/drift/drift_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_chat_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_handle_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_message_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_stats_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/chat_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/handle_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/message_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:flutter_test/flutter_test.dart';

class _Harness {
  _Harness({
    required this.name,
    required this.chatRepo,
    required this.handleRepo,
    required this.messageRepo,
    required this.attachmentRepo,
    required this.statsRepo,
    required this.dispose,
  });

  final String name;
  final ChatRepository chatRepo;
  final HandleRepository handleRepo;
  final MessageRepository messageRepo;
  final AttachmentRepository attachmentRepo;
  final StatsRepository statsRepo;
  final Future<void> Function() dispose;
}

Future<_Harness> _openDrift() async {
  final db = AppDatabase.inMemory();
  return _Harness(
    name: 'Drift',
    chatRepo: DriftChatRepository(db),
    handleRepo: DriftHandleRepository(db),
    messageRepo: DriftMessageRepository(db),
    attachmentRepo: DriftAttachmentRepository(db),
    statsRepo: DriftStatsRepository(db),
    dispose: () => db.close(),
  );
}

Future<_Harness> _openObjectBox() async {
  final dir = await Directory.systemTemp.createTemp('bb_edge_obx_');
  final store = obx.Store(obx.getObjectBoxModel(), directory: dir.path);
  return _Harness(
    name: 'ObjectBox',
    chatRepo: ObjectBoxChatRepository(store),
    handleRepo: ObjectBoxHandleRepository(store),
    messageRepo: ObjectBoxMessageRepository(store),
    attachmentRepo: ObjectBoxAttachmentRepository(store),
    statsRepo: ObjectBoxStatsRepository(store),
    dispose: () async {
      store.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    },
  );
}

void main() {
  for (final factory in [_openDrift, _openObjectBox]) {
    group('Dual-engine regression edge cases', () {
      late _Harness h;

      setUp(() async {
        h = await factory();
      });

      tearDown(() async {
        await h.dispose();
      });

      test('handles >550 IDs/GUIDs across chunked IN queries without SQLite bind overflow', () async {
        final handles = [
          for (var i = 0; i < 550; i++) Handle(address: '+1555${i.toString().padLeft(7, '0')}', service: 'iMessage'),
        ];
        final savedHandles = await h.handleRepo.bulkUpsertHandles(handles);
        final handleIds = savedHandles.map((e) => e.id!).toList();

        // Duplicate inputs should be deduplicated and globally sorted ascending by ID.
        final fetchedHandles = await h.handleRepo.findManyByIds([...handleIds.reversed, ...handleIds.take(50)]);
        expect(fetchedHandles.length, 550);
        for (var i = 1; i < fetchedHandles.length; i++) {
          expect(fetchedHandles[i].id!, greaterThan(fetchedHandles[i - 1].id!));
        }

        // ChatRepository.findChatIds with >500 IDs
        final chats = [for (var i = 0; i < 520; i++) Chat(guid: 'iMessage;-;chat-$i')];
        final savedChats = await h.chatRepo.bulkUpsertChats(chats);
        final chatIds = savedChats.map((c) => c.id!).toList();
        final pageIds = await h.chatRepo.findChatIds(ids: chatIds, limit: 25, offset: 500);
        expect(pageIds.length, 20);

        // StatsRepository chunked handleIds (>500)
        final count = await h.statsRepo.getReceivedMessageCount(savedChats.first.id!, handleIds: handleIds);
        expect(count, 0);
      });

      test('guidless bulkUpsertMessages & bulkUpsertAttachments update existing rows by id', () async {
        final chat = await h.chatRepo.upsertChat(Chat(guid: 'chat-guidless'));

        final m1 = Message(text: 'v1', chatId: chat.id, dateCreated: DateTime.utc(2025, 1, 1));
        await h.messageRepo.bulkUpsertMessages([m1]);
        final originalId = m1.id!;
        expect(originalId, greaterThan(0));

        final m1Updated = Message(id: originalId, text: 'v2', chatId: chat.id, dateCreated: DateTime.utc(2025, 1, 1));
        await h.messageRepo.bulkUpsertMessages([m1Updated]);
        expect(await h.messageRepo.countForChat(chat.id!), 1);
        expect((await h.messageRepo.findById(originalId))?.text, 'v2');

        final a1 = Attachment(transferName: 'a.txt', messageId: originalId);
        await h.attachmentRepo.bulkUpsertAttachments([a1]);
        final attId = a1.id!;
        final a1Updated = Attachment(id: attId, transferName: 'b.txt', messageId: originalId);
        await h.attachmentRepo.bulkUpsertAttachments([a1Updated]);
        expect((await h.attachmentRepo.findById(attId))?.transferName, 'b.txt');
        expect((await h.attachmentRepo.findByMessageId(originalId)).length, 1);
      });

      test('upsertChat(syncHandles: true) resolves stale handle IDs without FK violation', () async {
        final realHandle = await h.handleRepo.upsertHandle(Handle(address: '+15550009999', service: 'iMessage'));
        final staleHandle = Handle(id: 999999, address: '+15550009999', service: 'iMessage');

        final chat = await h.chatRepo.upsertChat(
          Chat(guid: 'chat-stale-handle', handles: [staleHandle]),
          syncHandles: true,
        );
        expect(chat.handles.length, 1);
        expect(chat.handles.first.id, realHandle.id);
      });

      test('AttachmentQueryDescriptor int notEquals excludes NULLs consistently across engines', () async {
        final chat = await h.chatRepo.upsertChat(Chat(guid: 'chat-att-null'));
        final msg = await h.messageRepo.upsertMessage(Message(guid: 'm-att-null', chatId: chat.id));
        await h.attachmentRepo.bulkUpsertAttachments([
          Attachment(guid: 'att-null-w', messageId: msg.id, width: null),
          Attachment(guid: 'att-100-w', messageId: msg.id, width: 100),
          Attachment(guid: 'att-200-w', messageId: msg.id, width: 200),
        ]);

        final matched = await h.attachmentRepo.findByDescriptor(
          AttachmentQueryDescriptor(
            conditions: [
              AttachmentQueryCondition(
                field: AttachmentQueryField.width,
                operator: AttachmentQueryOperator.notEquals,
                value: 100,
              ),
            ],
          ),
        );
        expect(matched.map((a) => a.guid).toList(), ['att-200-w']);
      });

      test('searchMessages paginates cleanly when >400 FTS5 hits combine with LIKE substring hits', () async {
        final chat = await h.chatRepo.upsertChat(Chat(guid: 'chat-search-450'));
        final base = DateTime.utc(2025, 4, 1);
        final batch = <Message>[
          for (var i = 0; i < 420; i++)
            Message(
              guid: 'fts-$i',
              chatId: chat.id,
              text: 'alpha message number $i',
              dateCreated: base.add(Duration(seconds: i)),
            ),
          // Mid-word substring only matched by LIKE fallback (not FTS5 prefix).
          for (var i = 0; i < 10; i++)
            Message(
              guid: 'like-$i',
              chatId: chat.id,
              text: 'prealphapost substring $i',
              dateCreated: base.add(Duration(seconds: 500 + i)),
            ),
        ];
        await h.messageRepo.bulkUpsertMessages(batch);

        final pageNearEnd = await h.messageRepo.searchMessages('alpha', chatId: chat.id, limit: 20, offset: 415);
        expect(pageNearEnd.length, 15);
        expect(pageNearEnd.map((m) => m.guid).toSet().length, 15);
      });

      test('watchActiveChatCount deduplicates unchanged count emissions', () async {
        final emissions = <int>[];
        final sub = h.chatRepo.watchActiveChatCount().listen(emissions.add);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final c = await h.chatRepo.upsertChat(Chat(guid: 'watch-1', displayName: 'Initial'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        // Updating displayName does not change active chat count.
        await h.chatRepo.upsertChat(c..displayName = 'Renamed', updateFields: const {ChatUpdateField.displayName});
        await Future<void>.delayed(const Duration(milliseconds: 50));

        await sub.cancel();
        expect(emissions, [0, 1]);
      });
    });
  }
}
