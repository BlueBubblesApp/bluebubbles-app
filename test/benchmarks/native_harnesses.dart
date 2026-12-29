import 'dart:io';

import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_transaction_runner.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import 'app_workload_runner.dart';

/// Measures on-disk byte breakdown of all files inside [dir].
Future<Map<String, int>> measureDirBytes(Directory dir) async {
  if (!await dir.exists()) return const {};
  final breakdown = <String, int>{};
  await for (final entity in dir.list(recursive: true, followLinks: false)) {
    if (entity is File) {
      breakdown[p.basename(entity.path)] = await entity.length();
    }
  }
  return breakdown;
}

/// Shared Drift (SQLite WAL on background isolate) benchmark harness for native VM & Android AOT.
Future<AppDbBenchmarkHarness> createNativeDriftHarness(Directory tempDir, String tag) async {
  final dbDir = Directory(p.join(tempDir.path, 'drift_$tag'));
  await dbDir.create(recursive: true);
  final dbPath = p.join(dbDir.path, 'bluebubbles.sqlite');
  final db = await AppDatabase.open(dbPath: dbPath, mode: DriftConnectionMode.directBackground);

  return AppDbBenchmarkHarness(
    engineId: 'drift',
    engineLabel: 'Drift (SQLite WAL)',
    executionModel: 'Background isolate (NativeDatabase.createInBackground + WAL + FTS5)',
    chats: DriftChatRepository(db),
    messages: DriftMessageRepository(db),
    attachments: DriftAttachmentRepository(db),
    handles: DriftHandleRepository(db),
    contacts: DriftContactRepository(db),
    stats: DriftStatsRepository(db),
    tx: DriftTransactionRunner(db),
    seedDataset: (dataset) async {
      final sw = Stopwatch()..start();
      await db.dropFtsTriggers();
      await db.transaction(() async {
        // 1. Handles
        await db.batch((b) {
          b.insertAll(db.handlesTable, [
            for (final h in dataset.handles)
              HandlesTableCompanion.insert(
                id: Value(h.index + 1),
                originalRowid: Value(h.originalRowId),
                uniqueAddressAndService: h.uniqueKey,
                address: h.address,
                formattedAddress: Value(h.formattedAddress),
                service: Value(h.service),
              ),
          ]);
        });

        // 2. Contacts + links
        await db.batch((b) {
          b.insertAll(db.contactsV2Table, [
            for (final c in dataset.contacts)
              ContactsV2TableCompanion.insert(
                id: Value(c.index + 1),
                nativeContactId: c.nativeContactId,
                displayName: c.displayName,
                firstName: Value(c.firstName),
                lastName: Value(c.lastName),
              ),
          ]);
          b.insertAll(db.contactHandlesTable, [
            for (final c in dataset.contacts)
              for (final hi in c.handleIndexes)
                ContactHandlesTableCompanion.insert(contactId: c.index + 1, handleId: hi + 1),
          ]);
        });

        // 3. Chats + participant links
        await db.batch((b) {
          b.insertAll(db.chatsTable, [
            for (final c in dataset.chats)
              ChatsTableCompanion.insert(
                id: Value(c.index + 1),
                guid: c.guid,
                chatIdentifier: Value(c.chatIdentifier),
                displayName: Value(c.displayName),
                isPinned: Value(c.isPinned),
                pinIndex: Value(c.pinIndex),
                hasUnreadMessage: Value(c.hasUnreadMessage),
                dateDeleted: Value(c.dateDeletedMs),
              ),
          ]);
          b.insertAll(db.chatHandlesTable, [
            for (final c in dataset.chats)
              for (var pos = 0; pos < c.handleIndexes.length; pos++)
                ChatHandlesTableCompanion.insert(
                  chatId: c.index + 1,
                  handleId: c.handleIndexes[pos] + 1,
                  sortOrder: Value(pos),
                ),
          ]);
        });

        // 4. Messages in chunks of 5,000
        const chunk = 5000;
        for (var start = 0; start < dataset.messages.length; start += chunk) {
          final end = (start + chunk < dataset.messages.length) ? start + chunk : dataset.messages.length;
          await db.batch((b) {
            b.insertAll(db.messagesTable, [
              for (var i = start; i < end; i++)
                () {
                  final m = dataset.messages[i];
                  return MessagesTableCompanion.insert(
                    id: Value(m.index + 1),
                    originalRowid: Value(m.originalRowId),
                    guid: Value(m.guid),
                    chatId: Value(m.chatIndex + 1),
                    handleFk: Value(m.handleIndex == null ? null : m.handleIndex! + 1),
                    handleId: Value(m.handleOriginalRowId),
                    messageText: Value(m.text),
                    dateCreated: Value(m.dateCreatedMs),
                    dateDelivered: Value(m.dateDeliveredMs),
                    dateRead: Value(m.dateReadMs),
                    isFromMe: Value(m.isFromMe),
                    associatedMessageGuid: Value(m.associatedMessageGuid),
                    associatedMessageType: Value(m.associatedMessageType),
                    associatedMessagePart: Value(m.associatedMessagePart),
                    hasReactions: Value(m.hasReactions),
                    isBookmarked: Value(m.isBookmarked),
                    hasAttachments: Value(m.hasAttachments),
                  );
                }(),
            ]);
          });
        }

        // 5. Attachments
        for (var start = 0; start < dataset.attachments.length; start += chunk) {
          final end = (start + chunk < dataset.attachments.length) ? start + chunk : dataset.attachments.length;
          await db.batch((b) {
            b.insertAll(db.attachmentsTable, [
              for (var i = start; i < end; i++)
                () {
                  final a = dataset.attachments[i];
                  return AttachmentsTableCompanion.insert(
                    id: Value(a.index + 1),
                    originalRowid: Value(a.originalRowId),
                    guid: Value(a.guid),
                    messageId: Value(a.messageIndex + 1),
                    mimeType: Value(a.mimeType),
                    uti: Value(a.uti),
                    transferName: Value(a.transferName),
                    totalBytes: Value(a.totalBytes),
                    width: Value(a.width),
                    height: Value(a.height),
                  );
                }(),
            ]);
          });
        }

        // 6. Denormalized chat latest message pointers
        await db.batch((b) {
          for (var c = 0; c < dataset.chats.length; c++) {
            final latestIdx = dataset.chatLatestMessageIndex[c];
            if (latestIdx == null) continue;
            final latestMsg = dataset.messages[latestIdx];
            b.update(
              db.chatsTable,
              ChatsTableCompanion(
                latestMessageId: Value(latestMsg.index + 1),
                latestMessageDate: Value(latestMsg.dateCreatedMs),
              ),
              where: (t) => t.id.equals(c + 1),
            );
          }
        });
      });

      await db.recreateFtsTriggersAndRebuild();
      sw.stop();

      final heavyChat = dataset.chats.first;
      final heavyHandle = dataset.handles[heavyChat.handleIndexes.first];
      return SeededIds(
        seedElapsedMs: sw.elapsedMicroseconds / 1000.0,
        chatIds: [for (final c in dataset.chats) c.index + 1],
        chatGuids: [for (final c in dataset.chats) c.guid],
        handleIds: [for (final h in dataset.handles) h.index + 1],
        handleUniqueKeys: [for (final h in dataset.handles) h.uniqueKey],
        heavyChatId: 1,
        heavyChatGuid: heavyChat.guid,
        heavyChatHandleId: heavyHandle.index + 1,
        heavyChatHandleRowId: heavyHandle.originalRowId,
      );
    },
    measureDiskBytes: () async {
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
      return measureDirBytes(dbDir);
    },
    measureRssBytes: () => ProcessInfo.currentRss,
    measureMaxRssBytes: () => ProcessInfo.maxRss,
    dispose: () async {
      await db.close();
      if (await dbDir.exists()) await dbDir.delete(recursive: true);
    },
  );
}

/// Shared ObjectBox (LMDB) benchmark harness for native VM & Android AOT.
Future<AppDbBenchmarkHarness> createNativeObjectBoxHarness(Directory tempDir, String tag) async {
  final dbDir = Directory(p.join(tempDir.path, 'objectbox_$tag'));
  await dbDir.create(recursive: true);
  final store = await obx.openStore(directory: dbDir.path, maxDBSizeInKB: 2 * 1024 * 1024);

  return AppDbBenchmarkHarness(
    engineId: 'objectbox',
    engineLabel: 'ObjectBox (LMDB)',
    executionModel: 'Synchronous C FFI on calling isolate (LMDB memory-mapped)',
    chats: ObjectBoxChatRepository(store),
    messages: ObjectBoxMessageRepository(store),
    attachments: ObjectBoxAttachmentRepository(store),
    handles: ObjectBoxHandleRepository(store),
    contacts: ObjectBoxContactRepository(store),
    stats: ObjectBoxStatsRepository(store),
    tx: ObjectBoxTransactionRunner(store),
    seedDataset: (dataset) async {
      final sw = Stopwatch()..start();
      late List<int> chatIds;
      late List<int> handleIds;

      store.runInTransaction(obx.TxMode.write, () {
        final handleBox = store.box<obx_io.Handle>();
        final contactBox = store.box<obx_io.ContactV2>();
        final chatBox = store.box<obx_io.Chat>();
        final msgBox = store.box<obx_io.Message>();
        final attBox = store.box<obx_io.Attachment>();

        final obxHandles = [
          for (final h in dataset.handles)
            obx_io.Handle(
              originalROWID: h.originalRowId,
              address: h.address,
              formattedAddress: h.formattedAddress,
              service: h.service,
            ),
        ];
        handleIds = handleBox.putMany(obxHandles);

        final obxContacts = <obx_io.ContactV2>[];
        for (final c in dataset.contacts) {
          final oc = obx_io.ContactV2(
            nativeContactId: c.nativeContactId,
            displayName: c.displayName,
            firstName: c.firstName,
            lastName: c.lastName,
          );
          for (final hi in c.handleIndexes) {
            oc.handles.add(obxHandles[hi]);
          }
          obxContacts.add(oc);
        }
        contactBox.putMany(obxContacts);

        final obxChats = <obx_io.Chat>[];
        for (final c in dataset.chats) {
          final oc = obx_io.Chat(
            guid: c.guid,
            chatIdentifier: c.chatIdentifier,
            displayName: c.displayName,
            isPinned: c.isPinned,
            hasUnreadMessage: c.hasUnreadMessage,
            dateDeleted: c.dateDeletedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(c.dateDeletedMs!, isUtc: true),
          )..pinIndex = c.pinIndex;
          for (final hi in c.handleIndexes) {
            oc.handles.add(obxHandles[hi]);
          }
          obxChats.add(oc);
        }
        chatIds = chatBox.putMany(obxChats);

        final attMessageIndexes = <int>{for (final a in dataset.attachments) a.messageIndex};
        final latestMessageIndexes = <int>{
          for (final idx in dataset.chatLatestMessageIndex)
            if (idx != null) idx,
        };
        final retainedMsgs = <int, obx_io.Message>{};
        const msgChunk = 50000;
        for (var start = 0; start < dataset.messages.length; start += msgChunk) {
          final end = (start + msgChunk < dataset.messages.length) ? start + msgChunk : dataset.messages.length;
          final batch = <obx_io.Message>[];
          for (var i = start; i < end; i++) {
            final m = dataset.messages[i];
            final om = obx_io.Message(
              originalROWID: m.originalRowId,
              guid: m.guid,
              handleId: m.handleOriginalRowId,
              text: m.text,
              dateCreated: DateTime.fromMillisecondsSinceEpoch(m.dateCreatedMs, isUtc: true),
              dateDelivered: m.dateDeliveredMs == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(m.dateDeliveredMs!, isUtc: true),
              dateRead: m.dateReadMs == null ? null : DateTime.fromMillisecondsSinceEpoch(m.dateReadMs!, isUtc: true),
              isFromMe: m.isFromMe,
              associatedMessageGuid: m.associatedMessageGuid,
              associatedMessageType: m.associatedMessageType,
              associatedMessagePart: m.associatedMessagePart,
              hasReactions: m.hasReactions,
              isBookmarked: m.isBookmarked,
              hasAttachments: m.hasAttachments,
            );
            om.chat.target = obxChats[m.chatIndex];
            if (m.handleIndex != null) {
              om.handleRelation.target = obxHandles[m.handleIndex!];
            }
            batch.add(om);
            if (attMessageIndexes.contains(i) || latestMessageIndexes.contains(i)) {
              retainedMsgs[i] = om;
            }
          }
          msgBox.putMany(batch);
        }

        final obxAtts = <obx_io.Attachment>[];
        for (final a in dataset.attachments) {
          final oa = obx_io.Attachment(
            originalROWID: a.originalRowId,
            guid: a.guid,
            mimeType: a.mimeType,
            uti: a.uti,
            transferName: a.transferName,
            totalBytes: a.totalBytes,
            width: a.width,
            height: a.height,
          );
          oa.message.target = retainedMsgs[a.messageIndex];
          obxAtts.add(oa);
        }
        attBox.putMany(obxAtts);

        for (var c = 0; c < dataset.chats.length; c++) {
          final latestIdx = dataset.chatLatestMessageIndex[c];
          if (latestIdx == null) continue;
          obxChats[c].dbLatestMessage.target = retainedMsgs[latestIdx];
          obxChats[c].dbOnlyLatestMessageDate = DateTime.fromMillisecondsSinceEpoch(
            dataset.messages[latestIdx].dateCreatedMs,
            isUtc: true,
          );
        }
        chatBox.putMany(obxChats);
      });

      sw.stop();
      final heavyChat = dataset.chats.first;
      final heavyHandleIdx = heavyChat.handleIndexes.first;
      return SeededIds(
        seedElapsedMs: sw.elapsedMicroseconds / 1000.0,
        chatIds: chatIds,
        chatGuids: [for (final c in dataset.chats) c.guid],
        handleIds: handleIds,
        handleUniqueKeys: [for (final h in dataset.handles) h.uniqueKey],
        heavyChatId: chatIds.first,
        heavyChatGuid: heavyChat.guid,
        heavyChatHandleId: handleIds[heavyHandleIdx],
        heavyChatHandleRowId: dataset.handles[heavyHandleIdx].originalRowId,
      );
    },
    measureDiskBytes: () => measureDirBytes(dbDir),
    measureRssBytes: () => ProcessInfo.currentRss,
    measureMaxRssBytes: () => ProcessInfo.maxRss,
    dispose: () async {
      store.close();
      if (await dbDir.exists()) await dbDir.delete(recursive: true);
    },
  );
}
