// ignore_for_file: avoid_print
@Tags(['stress'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io';
import 'dart:math';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/custom_group.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/drift/drift_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_chat_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_message_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_stats_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/chat_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/message_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const int _chatCount = 500;
const int _deletedChatCount = 5;
const int _pinnedChatCount = 10;
const int _messagesPerChat = 2000; // 500 * 2,000 = 1,000,000 messages!
const int _totalMessages = _chatCount * _messagesPerChat;
const int _attachmentStride = 20; // 81 non-reaction attachments per chat = 40,500 attachments!
const int _totalAttachments = 40500;
const int _handleCount = 1000;
const int _contactCount = 400;
const int _customGroupCount = 5;

const List<String> _templates = [
  'Hey, are we still on for dinner tonight around 7?',
  'Sounds good to me, I will head over after work.',
  'Did you see the photos from last weekend? They came out great.',
  'Running about ten minutes late, traffic is backed up on the highway.',
  'Can you send over the address when you get a chance?',
  'Just got back from the grocery store, picked up everything on the list.',
  'Let me double check my calendar and get back to you in a bit.',
  'That movie was way better than I expected, definitely worth watching.',
  'Weather looks awesome for Saturday, should we plan a hike?',
  'All set on my end, just ping me whenever you are ready.',
];

const String _searchKeyword = 'quarterly_roadmap';
const String _searchSentence = 'Finalizing the quarterly_roadmap deliverables before Friday.';

class _StressMetrics {
  _StressMetrics(this.engineName);

  final String engineName;
  final Map<String, double> timingsMs = {};
  double diskSizeMb = 0;

  void record(String label, double ms) => timingsMs[label] = ms;
}

Future<T> _timed<T>(Future<T> Function() fn, void Function(double ms) onDone) async {
  final sw = Stopwatch()..start();
  final result = await fn();
  sw.stop();
  onDone(sw.elapsedMicroseconds / 1000.0);
  return result;
}

double _directorySizeMb(Directory dir) {
  if (!dir.existsSync()) return 0;
  var bytes = 0;
  for (final entity in dir.listSync(recursive: true, followLinks: false)) {
    if (entity is File) bytes += entity.lengthSync();
  }
  return bytes / (1024 * 1024);
}

/// Seeds 500 chats × 2,000 messages (1,000,000 messages) + 50,000 attachments +
/// 1,000 handles + 400 contacts + 5 custom groups into Drift SQLite WAL on disk.
/// Inserts one chat (2,000 messages + 100 attachments) per transaction so memory stays flat.
Future<({int heavyChatId, String heavyChatGuid, int deleteChatId, int expectedSearchHits})> _seedDrift(
  AppDatabase db,
) async {
  final baseTime = DateTime.utc(2023, 1, 1, 9, 0, 0);
  final rng = Random(1337);

  // 1. Handles (1,000) & Contacts (400) & CustomGroups (5)
  final handleIds = <int>[];
  await db.transaction(() async {
    await db.batch((b) {
      b.insertAll(db.handlesTable, [
        for (var i = 0; i < _handleCount; i++)
          HandlesTableCompanion.insert(
            id: Value(i + 1),
            originalRowid: Value(i + 1),
            address: i % 5 == 0 ? 'user$i@example.com' : '+1555${(1000000 + i)}',
            service: Value(i % 7 == 0 ? 'SMS' : 'iMessage'),
            uniqueAddressAndService: '${i % 5 == 0 ? 'user$i@example.com' : '+1555${(1000000 + i)}'}/${i % 7 == 0 ? 'SMS' : 'iMessage'}',
            country: const Value('US'),
          ),
      ]);
    });
    for (var i = 0; i < _handleCount; i++) {
      handleIds.add(i + 1);
    }

    await db.batch((b) {
      b.insertAll(db.contactsV2Table, [
        for (var i = 0; i < _contactCount; i++)
          ContactsV2TableCompanion.insert(
            id: Value(i + 1),
            displayName: 'Contact $i',
            nativeContactId: 'native-$i',
            firstName: Value('First$i'),
            lastName: Value('Last$i'),
          ),
      ]);
      b.insertAll(db.contactHandlesTable, [
        for (var i = 0; i < _contactCount; i++)
          ContactHandlesTableCompanion.insert(contactId: i + 1, handleId: (i * 2) + 1),
      ]);
      b.insertAll(db.customGroupsTable, [
        for (var i = 0; i < _customGroupCount; i++)
          CustomGroupsTableCompanion.insert(id: Value(i + 1), name: 'Group $i', sortOrder: Value(i)),
      ]);
    });
  });

  // 2. Chats (500) + chat_handles + custom_group_chats
  final chatParticipants = <List<int>>[];
  await db.transaction(() async {
    await db.batch((b) {
      for (var c = 0; c < _chatCount; c++) {
        final isGroup = c == 0 || c % 4 == 0;
        final pCount = c == 0 ? 6 : (isGroup ? 3 + (c % 4) : 1);
        final participants = [for (var k = 0; k < pCount; k++) handleIds[(c * 2 + k) % _handleCount]];
        chatParticipants.add(participants);

        final isDeleted = c >= _chatCount - _deletedChatCount;
        final isPinned = !isDeleted && c < _pinnedChatCount;
        b.insert(
          db.chatsTable,
          ChatsTableCompanion.insert(
            id: Value(c + 1),
            guid: isGroup ? 'iMessage;+;stress-chat-$c' : 'iMessage;-;stress-dm-$c',
            chatIdentifier: Value(isGroup ? 'stress-chat-$c' : 'stress-dm-$c'),
            displayName: Value(isGroup ? 'Stress Group $c' : null),
            style: Value(isGroup ? 43 : 45),
            isPinned: Value(isPinned),
            pinIndex: Value(isPinned ? c : null),
            hasUnreadMessage: Value(c % 15 == 0),
            dateDeleted: Value(isDeleted ? baseTime.add(Duration(days: 500 + c)).millisecondsSinceEpoch : null),
          ),
        );
      }
    });

    await db.batch((b) {
      for (var c = 0; c < _chatCount; c++) {
        final participants = chatParticipants[c];
        for (var pos = 0; pos < participants.length; pos++) {
          b.insert(
            db.chatHandlesTable,
            ChatHandlesTableCompanion.insert(chatId: c + 1, handleId: participants[pos], sortOrder: Value(pos)),
          );
        }
        if (c < 100) {
          b.insert(
            db.customGroupChatsTable,
            CustomGroupChatsTableCompanion.insert(groupId: (c % _customGroupCount) + 1, chatId: c + 1),
          );
        }
      }
    });
  });

  // 3. Messages (500 × 2,000 = 1,000,000) & Attachments (50,000), streamed 1 chat per tx!
  var nextMsgId = 1;
  var nextAttId = 1;
  var expectedSearchHits = 0;

  for (var c = 0; c < _chatCount; c++) {
    final chatId = c + 1;
    final participants = chatParticipants[c];
    final chatStart = baseTime.add(Duration(hours: c * 2));
    final msgCompanions = <MessagesTableCompanion>[];
    final attCompanions = <AttachmentsTableCompanion>[];
    late int lastMsgId;
    late int lastMsgDateMs;

    for (var m = 0; m < _messagesPerChat; m++) {
      final msgId = nextMsgId++;
      final dateMs = chatStart.add(Duration(minutes: m * 3)).millisecondsSinceEpoch;
      final isFromMe = (m & 1) == 0;
      final senderFk = isFromMe ? null : participants[m % participants.length];
      final isReaction = m > 0 && (m % 25 == 0);
      final hasAttachment = !isReaction && (m % _attachmentStride == 0);
      final isSearchHit = !isReaction && (c % 2 == 0) && (m == 101 || m == 1501);
      if (isSearchHit) expectedSearchHits++;

      final text = isReaction
          ? 'Loved a message'
          : (isSearchHit ? _searchSentence : _templates[(c + m) % _templates.length]);

      msgCompanions.add(
        MessagesTableCompanion.insert(
          id: Value(msgId),
          originalRowid: Value(msgId),
          guid: Value('m-$c-$m'),
          chatId: Value(chatId),
          handleFk: Value(senderFk),
          handleId: Value(isFromMe ? 0 : senderFk),
          messageText: Value(text),
          dateCreated: Value(dateMs),
          dateDelivered: Value(isFromMe ? dateMs + 1000 : null),
          dateRead: Value(isFromMe && (m % 4 == 0) ? dateMs + 30000 : null),
          isFromMe: Value(isFromMe),
          hasAttachments: Value(hasAttachment),
          associatedMessageGuid: Value(isReaction ? 'm-$c-${m - 1}' : null),
          associatedMessageType: Value(isReaction ? 'love' : null),
          associatedMessagePart: Value(isReaction ? 0 : null),
          isBookmarked: Value(!isReaction && m % 100 == 0),
        ),
      );

      if (hasAttachment) {
        final attId = nextAttId++;
        final isVideo = attId % 5 == 0;
        attCompanions.add(
          AttachmentsTableCompanion.insert(
            id: Value(attId),
            originalRowid: Value(attId),
            guid: Value('a-$c-$m'),
            messageId: Value(msgId),
            mimeType: Value(isVideo ? 'video/mp4' : 'image/jpeg'),
            uti: Value(isVideo ? 'public.mpeg-4' : 'public.jpeg'),
            transferName: Value(isVideo ? 'clip_$attId.mp4' : 'img_$attId.jpg'),
            totalBytes: Value(50000 + rng.nextInt(2000000)),
            isOutgoing: Value(isFromMe),
            isDownloaded: Value(attId % 2 == 0),
          ),
        );
      }

      lastMsgId = msgId;
      lastMsgDateMs = dateMs;
    }

    await db.transaction(() async {
      await db.batch((b) {
        b.insertAll(db.messagesTable, msgCompanions);
        if (attCompanions.isNotEmpty) {
          b.insertAll(db.attachmentsTable, attCompanions);
        }
      });
      await (db.update(db.chatsTable)..where((t) => t.id.equals(chatId))).write(
        ChatsTableCompanion(
          latestMessageId: Value(lastMsgId),
          latestMessageDate: Value(lastMsgDateMs),
        ),
      );
    });
  }

  return (
    heavyChatId: 1,
    heavyChatGuid: 'iMessage;+;stress-chat-0',
    deleteChatId: 490, // Active non-pinned chat to cascade-delete
    expectedSearchHits: expectedSearchHits,
  );
}

/// Seeds the identical 500 chats × 2,000 messages (1,000,000 messages) dataset into ObjectBox on disk.
({int heavyChatId, String heavyChatGuid, int deleteChatId, int expectedSearchHits}) _seedObjectBox(Store store) {
  final baseTime = DateTime.utc(2023, 1, 1, 9, 0, 0);
  final rng = Random(1337);

  final handleBox = store.box<obx.Handle>();
  final contactBox = store.box<obx.ContactV2>();
  final groupBox = store.box<obx.CustomGroup>();
  final chatBox = store.box<obx.Chat>();
  final messageBox = store.box<obx.Message>();
  final attachmentBox = store.box<obx.Attachment>();

  late List<obx.Handle> handles;
  late List<obx.Chat> chats;
  final chatParticipants = <List<obx.Handle>>[];

  store.runInTransaction(TxMode.write, () {
    handles = [
      for (var i = 0; i < _handleCount; i++)
        obx.Handle(
          originalROWID: i + 1,
          address: i % 5 == 0 ? 'user$i@example.com' : '+1555${(1000000 + i)}',
          service: i % 7 == 0 ? 'SMS' : 'iMessage',
          country: 'US',
        ),
    ];
    handleBox.putMany(handles);

    final contacts = <obx.ContactV2>[];
    for (var i = 0; i < _contactCount; i++) {
      final c = obx.ContactV2(
        displayName: 'Contact $i',
        nativeContactId: 'native-$i',
        firstName: 'First$i',
        lastName: 'Last$i',
      );
      c.handles.add(handles[(i * 2) % _handleCount]);
      contacts.add(c);
    }
    contactBox.putMany(contacts);

    final groups = [
      for (var i = 0; i < _customGroupCount; i++) obx.CustomGroup(name: 'Group $i', sortOrder: i),
    ];
    groupBox.putMany(groups);

    chats = <obx.Chat>[];
    for (var c = 0; c < _chatCount; c++) {
      final isGroup = c == 0 || c % 4 == 0;
      final pCount = c == 0 ? 6 : (isGroup ? 3 + (c % 4) : 1);
      final participants = [for (var k = 0; k < pCount; k++) handles[(c * 2 + k) % _handleCount]];
      chatParticipants.add(participants);

      final isDeleted = c >= _chatCount - _deletedChatCount;
      final isPinned = !isDeleted && c < _pinnedChatCount;
      chats.add(
        obx.Chat(
          guid: isGroup ? 'iMessage;+;stress-chat-$c' : 'iMessage;-;stress-dm-$c',
          chatIdentifier: isGroup ? 'stress-chat-$c' : 'stress-dm-$c',
          displayName: isGroup ? 'Stress Group $c' : null,
          style: isGroup ? 43 : 45,
          isPinned: isPinned,
          pinnedIndex: isPinned ? c : null,
          hasUnreadMessage: c % 15 == 0,
          dateDeleted: isDeleted ? baseTime.add(Duration(days: 500 + c)) : null,
        ),
      );
    }
    chatBox.putMany(chats);

    for (var c = 0; c < _chatCount; c++) {
      chats[c].handles.addAll(chatParticipants[c]);
      chats[c].handles.applyToDb();
    }
    for (var c = 0; c < 100; c++) {
      groups[c % _customGroupCount].chats.add(chats[c]);
    }
    for (final g in groups) {
      g.chats.applyToDb();
    }
  });

  // Stream 1 chat (2,000 messages + 100 attachments) per write transaction
  var nextRowId = 1;
  var nextAttId = 1;
  var expectedSearchHits = 0;

  for (var c = 0; c < _chatCount; c++) {
    final chat = chats[c];
    final participants = chatParticipants[c];
    final chatStart = baseTime.add(Duration(hours: c * 2));

    store.runInTransaction(TxMode.write, () {
      final msgs = <obx.Message>[];
      final atts = <obx.Attachment>[];

      for (var m = 0; m < _messagesPerChat; m++) {
        final rowId = nextRowId++;
        final date = chatStart.add(Duration(minutes: m * 3));
        final isFromMe = (m & 1) == 0;
        final sender = isFromMe ? null : participants[m % participants.length];
        final isReaction = m > 0 && (m % 25 == 0);
        final hasAttachment = !isReaction && (m % _attachmentStride == 0);
        final isSearchHit = !isReaction && (c % 2 == 0) && (m == 101 || m == 1501);
        if (isSearchHit) expectedSearchHits++;

        final text = isReaction
            ? 'Loved a message'
            : (isSearchHit ? _searchSentence : _templates[(c + m) % _templates.length]);

        final msg = obx.Message(
          originalROWID: rowId,
          guid: 'm-$c-$m',
          handleId: isFromMe ? 0 : sender!.originalROWID,
          text: text,
          dateCreated: date,
          dateDelivered: isFromMe ? date.add(const Duration(seconds: 1)) : null,
          dateRead: isFromMe && (m % 4 == 0) ? date.add(const Duration(seconds: 30)) : null,
          isFromMe: isFromMe,
          hasAttachments: hasAttachment,
          associatedMessageGuid: isReaction ? 'm-$c-${m - 1}' : null,
          associatedMessageType: isReaction ? 'love' : null,
          associatedMessagePart: isReaction ? 0 : null,
          isBookmarked: !isReaction && m % 100 == 0,
        );
        msg.chat.target = chat;
        if (sender != null) msg.handleRelation.target = sender;
        msgs.add(msg);

        if (hasAttachment) {
          final attId = nextAttId++;
          final isVideo = attId % 5 == 0;
          final att = obx.Attachment(
            originalROWID: attId,
            guid: 'a-$c-$m',
            mimeType: isVideo ? 'video/mp4' : 'image/jpeg',
            uti: isVideo ? 'public.mpeg-4' : 'public.jpeg',
            transferName: isVideo ? 'clip_$attId.mp4' : 'img_$attId.jpg',
            totalBytes: 50000 + rng.nextInt(2000000),
            isOutgoing: isFromMe,
            isDownloaded: attId % 2 == 0,
          );
          att.message.target = msg;
          atts.add(att);
        }
      }

      messageBox.putMany(msgs);
      if (atts.isNotEmpty) attachmentBox.putMany(atts);
      chat.dbLatestMessage.target = msgs.last;
      chat.dbOnlyLatestMessageDate = msgs.last.dateCreated;
      chatBox.put(chat);
    });
  }

  return (
    heavyChatId: chats[0].id!,
    heavyChatGuid: chats[0].guid,
    deleteChatId: chats[489].id!,
    expectedSearchHits: expectedSearchHits,
  );
}

Future<void> _runStressWorkloads({
  required _StressMetrics metrics,
  required ChatRepository chatRepo,
  required MessageRepository messageRepo,
  required AttachmentRepository attachmentRepo,
  required StatsRepository statsRepo,
  required int heavyChatId,
  required int deleteChatId,
  required int expectedSearchHits,
}) async {
  // W2. Global counts
  final counts = await _timed(
    () => statsRepo.getGlobalCounts(),
    (ms) => metrics.record('W2. Global counts (1M msgs)', ms),
  );
  expect(counts.messages, _totalMessages);
  expect(counts.chats, _chatCount - _deletedChatCount);
  expect(counts.attachments, _totalAttachments);
  expect(counts.handles, _handleCount);
  expect(counts.contacts, _contactCount);

  // W3. Active chat list load (first 100 & full 495)
  final top100 = await _timed(
    () => chatRepo.getActiveChats(limit: 100),
    (ms) => metrics.record('W3a. Chat list page (100)', ms),
  );
  expect(top100.length, 100);
  expect(top100.take(_pinnedChatCount).every((c) => c.isPinned == true), isTrue);
  expect(top100.first.latestMessage, isNotNull);
  expect(top100.first.handles, isNotEmpty);

  final allActive = await _timed(
    () => chatRepo.getActiveChats(),
    (ms) => metrics.record('W3b. Chat list all (495)', ms),
  );
  expect(allActive.length, _chatCount - _deletedChatCount);

  // W4. Conversation pagination (head / middle / deep tail on 2,000-msg chat)
  final head = await _timed(
    () => messageRepo.getMessagesForChat(heavyChatId, limit: 50, offset: 0),
    (ms) => metrics.record('W4a. Paginate head (0..50)', ms),
  );
  expect(head.length, 50);
  expect(head.first.dateCreated!.isAfter(head.last.dateCreated!), isTrue);

  final middle = await _timed(
    () => messageRepo.getMessagesForChat(heavyChatId, limit: 50, offset: 1000),
    (ms) => metrics.record('W4b. Paginate mid (1000..1050)', ms),
  );
  expect(middle.length, 50);
  expect(head.last.dateCreated!.isAfter(middle.first.dateCreated!), isTrue);

  final tail = await _timed(
    () => messageRepo.getMessagesForChat(heavyChatId, limit: 50, offset: 1950),
    (ms) => metrics.record('W4c. Paginate tail (1950..2000)', ms),
  );
  expect(tail.length, 50);

  // W5. Full-database text search across 1,000,000 messages
  final searchHits = await _timed(
    () => messageRepo.searchMessages(_searchKeyword, limit: 50),
    (ms) => metrics.record('W5. Search 1M msgs (limit 50)', ms),
  );
  expect(searchHits.length, 50);
  expect(searchHits.every((m) => (m.text ?? '').contains(_searchKeyword)), isTrue);
  expect(expectedSearchHits, greaterThanOrEqualTo(50));

  // W6. Chat stats projections on 2,000-message chat
  final timestamps = await _timed(
    () => statsRepo.getRealMessageTimestamps(heavyChatId),
    (ms) => metrics.record('W6. Chat stats timestamps (2k)', ms),
  );
  expect(timestamps.length, greaterThan(1800));

  // W7. Single incoming message write + latestMessage update at 1M-row scale
  final incomingDate = DateTime.utc(2026, 1, 1, 12, 0, 0);
  await _timed(() async {
    final saved = await messageRepo.upsertMessage(
      Message(
        guid: 'stress-live-msg-1',
        chatId: heavyChatId,
        text: 'Live incoming message at 1M scale',
        isFromMe: true,
        dateCreated: incomingDate,
      ),
    );
    await chatRepo.updateLatestMessage(heavyChatId, saved.id, incomingDate);
  }, (ms) => metrics.record('W7. Single msg insert + latest', ms));

  final updatedHeavy = await chatRepo.findById(heavyChatId);
  expect(updatedHeavy?.latestMessage?.guid, 'stress-live-msg-1');

  // W8. Cascade chat delete (delete 1 chat + its 2,000 messages + 100 attachments)
  await _timed(() async {
    final msgIds = await messageRepo.findIdsForChat(deleteChatId, limit: _messagesPerChat + 10);
    expect(msgIds.length, _messagesPerChat);
    await chatRepo.deleteChat(deleteChatId);
    await messageRepo.deleteManyByIds(msgIds);
  }, (ms) => metrics.record('W8. Cascade delete chat (2k msgs)', ms));

  final afterDelete = await statsRepo.getGlobalCounts();
  expect(afterDelete.chats, _chatCount - _deletedChatCount - 1);
  expect(afterDelete.messages, _totalMessages + 1 - _messagesPerChat);
  // Attachments were either cascade-deleted (Drift FK) or verified via repo
  final remainingAtts = await attachmentRepo.findForChat(deleteChatId);
  expect(remainingAtts, isEmpty);
}

void main() {
  late Directory rootDir;
  final driftMetrics = _StressMetrics('Drift (SQLite WAL)');
  final obxMetrics = _StressMetrics('ObjectBox (Legacy)');

  setUpAll(() {
    rootDir = Directory.systemTemp.createTempSync('bb_stress_1m_');
  });

  tearDownAll(() {
    print('');
    print('=== Dual-Engine 1,000,000-Message Stress Test Summary ===');
    print(
      'Dataset: $_chatCount chats ($_messagesPerChat msgs/chat = $_totalMessages messages), '
      '$_totalAttachments attachments, $_handleCount handles, $_contactCount contacts, $_customGroupCount groups',
    );
    print(
      'Disk footprint: Drift = ${driftMetrics.diskSizeMb.toStringAsFixed(1)} MB | '
      'ObjectBox = ${obxMetrics.diskSizeMb.toStringAsFixed(1)} MB',
    );
    print('');
    print('| Workload | Drift (ms) | ObjectBox (ms) |');
    print('|---|---:|---:|');
    final keys = {...driftMetrics.timingsMs.keys, ...obxMetrics.timingsMs.keys};
    for (final k in keys) {
      final d = driftMetrics.timingsMs[k]?.toStringAsFixed(2) ?? 'n/a';
      final o = obxMetrics.timingsMs[k]?.toStringAsFixed(2) ?? 'n/a';
      print('| $k | $d | $o |');
    }
    print('');

    if (rootDir.existsSync()) {
      rootDir.deleteSync(recursive: true);
    }
  });

  test('Drift (SQLite WAL): 500 chats × 2,000 messages (1,000,000 messages)', () async {
    final driftDir = Directory(p.join(rootDir.path, 'drift'))..createSync(recursive: true);
    final db = await AppDatabase.open(
      dbPath: p.join(driftDir.path, 'stress.sqlite'),
      mode: DriftConnectionMode.directBackground,
    );
    try {
      final seed = await _timed(
        () => _seedDrift(db),
        (ms) => driftMetrics.record('W1. Seed 1M msgs + 40.5k atts', ms),
      );
      driftMetrics.diskSizeMb = _directorySizeMb(driftDir);

      await _runStressWorkloads(
        metrics: driftMetrics,
        chatRepo: DriftChatRepository(db),
        messageRepo: DriftMessageRepository(db),
        attachmentRepo: DriftAttachmentRepository(db),
        statsRepo: DriftStatsRepository(db),
        heavyChatId: seed.heavyChatId,
        deleteChatId: seed.deleteChatId,
        expectedSearchHits: seed.expectedSearchHits,
      );
    } finally {
      await db.close();
      if (driftDir.existsSync()) driftDir.deleteSync(recursive: true);
    }
  });

  test('ObjectBox (Legacy): 500 chats × 2,000 messages (1,000,000 messages)', () async {
    final obxDir = Directory(p.join(rootDir.path, 'objectbox'))..createSync(recursive: true);
    final store = Store(
      getObjectBoxModel(),
      directory: obxDir.path,
      maxDBSizeInKB: 4 * 1024 * 1024, // 4 GB ceiling for 1M messages + indexes
    );
    try {
      final seed = await _timed(
        () async => _seedObjectBox(store),
        (ms) => obxMetrics.record('W1. Seed 1M msgs + 40.5k atts', ms),
      );
      obxMetrics.diskSizeMb = _directorySizeMb(obxDir);

      await _runStressWorkloads(
        metrics: obxMetrics,
        chatRepo: ObjectBoxChatRepository(store),
        messageRepo: ObjectBoxMessageRepository(store),
        attachmentRepo: ObjectBoxAttachmentRepository(store),
        statsRepo: ObjectBoxStatsRepository(store),
        heavyChatId: seed.heavyChatId,
        deleteChatId: seed.deleteChatId,
        expectedSearchHits: seed.expectedSearchHits,
      );
    } finally {
      store.close();
      if (obxDir.existsSync()) obxDir.deleteSync(recursive: true);
    }
  });
}
