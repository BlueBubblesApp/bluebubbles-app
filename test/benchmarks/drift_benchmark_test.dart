// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/chat_repository.dart';
import 'package:bluebubbles/database/repositories/handle_repository.dart';
import 'package:bluebubbles/database/repositories/message_repository.dart';
import 'package:bluebubbles/database/repositories/stats_repository.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

const int _seed = 42;
const int _chatCount = 200;
const int _deletedChatCount = 5;
const int _pinnedChatCount = 8;
const int _handleCount = 500;
const int _contactCount = 200;
const int _messageCount = 25000;
const int _attachmentCount = 5000;

const List<String> _messageTemplates = [
  'Hey, are we still on for dinner tonight around 7?',
  'Sounds good to me, I will head over after work.',
  'Did you see the photos from last weekend? They came out great.',
  'Running about ten minutes late, traffic is backed up on the highway.',
  'Can you send over the address when you get a chance?',
  'Just got back from the grocery store, picked up everything on the list.',
  'Let me double check my calendar and get back to you in a bit.',
  'That movie was way better than I expected, definitely worth watching.',
  'Happy birthday! Hope you have an amazing day celebrating.',
  'Do you want coffee on the way in? Stopping by the cafe now.',
  'Let me know when you land so I can come pick you up.',
  'Thanks again for helping out with the move this morning!',
  'Weather looks awesome for Saturday, should we plan a hike?',
  'Just finished reading that article you shared, really interesting take.',
  'Wait, did we forget to grab extra ice for the cooler?',
  'All set on my end, just ping me whenever you are ready.',
  'Totally forgot to reply earlier, crazy busy afternoon over here.',
  'I left the spare keys on the kitchen counter by the fruit bowl.',
  'Can we reschedule our call to tomorrow afternoon instead?',
  'Just wrapped up the workout, feeling great today.',
];

const List<String> _meetingTemplates = [
  'Quick reminder about the team meeting at 2pm tomorrow.',
  'Meeting notes are uploaded to the shared drive for everyone.',
  'Are we still meeting up before the concert starts?',
  'Just walked out of a long MEETING with the design group.',
  'Let us sync after the product meeting to finalize the timeline.',
];

const List<String> _reactionTypes = ['love', 'like', 'laugh', 'emphasize', 'question'];

const List<({String mime, String ext, String uti})> _attachmentTypes = [
  (mime: 'image/jpeg', ext: 'jpg', uti: 'public.jpeg'),
  (mime: 'image/png', ext: 'png', uti: 'public.png'),
  (mime: 'image/heic', ext: 'heic', uti: 'public.heic'),
  (mime: 'image/jpeg', ext: 'jpg', uti: 'public.jpeg'),
  (mime: 'image/heic', ext: 'heic', uti: 'public.heic'),
  (mime: 'image/png', ext: 'png', uti: 'public.png'),
  (mime: 'video/mp4', ext: 'mp4', uti: 'public.mpeg-4'),
  (mime: 'video/quicktime', ext: 'mov', uti: 'com.apple.quicktime-movie'),
  (mime: 'audio/m4a', ext: 'm4a', uti: 'public.mpeg-4-audio'),
  (mime: 'audio/caf', ext: 'caf', uti: 'com.apple.coreaudio-format'),
  (mime: 'application/pdf', ext: 'pdf', uti: 'com.adobe.pdf'),
];

class _BenchmarkStats {
  _BenchmarkStats({required this.name, required this.iterations, required this.samplesMs, this.detail = ''});

  final String name;
  final int iterations;
  final List<double> samplesMs;
  final String detail;

  double get avgMs => samplesMs.reduce((a, b) => a + b) / samplesMs.length;

  double get minMs => samplesMs.reduce(min);

  double get maxMs => samplesMs.reduce(max);

  double get p50Ms => _percentile(0.50);

  double get p95Ms => _percentile(0.95);

  double _percentile(double p) {
    final sorted = List<double>.of(samplesMs)..sort();
    final idx = ((sorted.length - 1) * p).round();
    return sorted[idx];
  }
}

Future<_BenchmarkStats> _runBenchmark({
  required String name,
  required int warmup,
  required int iterations,
  required Future<void> Function(int iteration, Future<void> Function(Future<void> Function()) measure) body,
  String detail = '',
}) async {
  Future<void> runUnmeasured(Future<void> Function() fn) => fn();

  for (var i = 0; i < warmup; i++) {
    await body(-warmup + i, runUnmeasured);
  }
  final samples = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < iterations; i++) {
    double? measuredMs;
    await body(i, (fn) async {
      sw
        ..reset()
        ..start();
      await fn();
      sw.stop();
      measuredMs = sw.elapsedMicroseconds / 1000.0;
    });
    samples.add(measuredMs!);
  }
  return _BenchmarkStats(name: name, iterations: iterations, samplesMs: samples, detail: detail);
}

Future<AppDatabase> _openTempDb(Directory dir, {String filename = 'bluebubbles_bench.sqlite'}) {
  return AppDatabase.open(dbPath: '${dir.path}/$filename', enableIsolateSharing: false);
}

/// Deterministic message count per chat summing to exactly [_messageCount] (25,000):
/// - Chat 0: 1,000 messages (heavy group chat for pagination & stats benchmarks)
/// - Chats 1..19 (19 chats): 400 messages each = 7,600
/// - Chats 20..79 (60 chats): 200 messages each = 12,000
/// - Chats 80..159 (80 chats): 37 messages each = 2,960
/// - Chats 160..199 (40 chats): 36 messages each = 1,440
int _messagesForChatIndex(int chatIndex) {
  if (chatIndex == 0) return 1000;
  if (chatIndex < 20) return 400;
  if (chatIndex < 80) return 200;
  if (chatIndex < 160) return 37;
  return 36;
}

class _SeedSummary {
  _SeedSummary({
    required this.heavyChatId,
    required this.heavyChatGuid,
    required this.heavyChatMessageCount,
    required this.heavyChatHandleIds,
    required this.heavyChatHandleRowIds,
    required this.expectedMeetingMatches,
    required this.seedElapsedMs,
    required this.sqliteVersion,
    required this.journalMode,
  });

  final int heavyChatId;
  final String heavyChatGuid;
  final int heavyChatMessageCount;
  final List<int> heavyChatHandleIds;
  final List<int> heavyChatHandleRowIds;
  final int expectedMeetingMatches;
  final double seedElapsedMs;
  final String sqliteVersion;
  final String journalMode;
}

class _SeedHandleSpec {
  _SeedHandleSpec({
    required this.id,
    required this.originalRowId,
    required this.address,
    required this.formattedAddress,
    required this.service,
  });

  final int id;
  final int originalRowId;
  final String address;
  final String formattedAddress;
  final String service;

  String get uniqueKey => '$address/$service';
}

class _SeedMessageSpec {
  _SeedMessageSpec({
    required this.id,
    required this.originalRowId,
    required this.guid,
    required this.chatId,
    required this.handleId,
    required this.handleFk,
    required this.text,
    required this.dateCreatedMs,
    required this.dateDeliveredMs,
    required this.dateReadMs,
    required this.isFromMe,
    required this.associatedMessageGuid,
    required this.associatedMessageType,
    required this.associatedMessagePart,
    required this.isBookmarked,
  });

  final int id;
  final int originalRowId;
  final String guid;
  final int chatId;
  final int handleId;
  final int? handleFk;
  final String? text;
  final int dateCreatedMs;
  final int? dateDeliveredMs;
  final int? dateReadMs;
  final bool isFromMe;
  final String? associatedMessageGuid;
  final String? associatedMessageType;
  final int? associatedMessagePart;
  final bool isBookmarked;
  bool hasAttachments = false;
}

Future<_SeedSummary> _seedBaselineDataset(AppDatabase db) async {
  final rng = Random(_seed);
  final sw = Stopwatch()..start();

  // Mirror the exact deterministic generation and RNG call order from db_benchmark_test.dart.
  // 1. Handles (500)
  final handleSpecs = <_SeedHandleSpec>[];
  final handleCompanions = <HandlesTableCompanion>[];
  for (var i = 0; i < _handleCount; i++) {
    final isEmail = i % 5 == 0;
    final address = isEmail ? 'user$i@example.com' : '+1555${(1000000 + i).toString()}';
    final service = i % 7 == 0 ? 'SMS' : 'iMessage';
    final formattedAddress = isEmail ? address : '(555) ${100 + (i ~/ 1000)}-${(1000 + i % 1000).toString()}';
    final spec = _SeedHandleSpec(
      id: i + 1,
      originalRowId: i + 1,
      address: address,
      formattedAddress: formattedAddress,
      service: service,
    );
    handleSpecs.add(spec);
    handleCompanions.add(
      HandlesTableCompanion(
        id: Value(spec.id),
        originalRowid: Value(spec.originalRowId),
        uniqueAddressAndService: Value(spec.uniqueKey),
        address: Value(spec.address),
        formattedAddress: Value(spec.formattedAddress),
        service: Value(spec.service),
        country: const Value('US'),
      ),
    );
  }

  // 2. Contacts (200) linked to handles (1..3 handles per contact)
  final contactCompanions = <ContactsV2TableCompanion>[];
  final contactHandleCompanions = <ContactHandlesTableCompanion>[];
  var handleCursor = 0;
  for (var i = 0; i < _contactCount; i++) {
    final count = 1 + (i % 3); // average 2 handles per contact -> 400 linked handles
    final linked = <_SeedHandleSpec>[];
    for (var j = 0; j < count && handleCursor < handleSpecs.length; j++) {
      linked.add(handleSpecs[handleCursor++]);
    }
    final contactId = i + 1;
    contactCompanions.add(
      ContactsV2TableCompanion(
        id: Value(contactId),
        nativeContactId: Value('native-contact-$i'),
        displayName: Value('Contact $i Last$i'),
        firstName: Value('Contact$i'),
        lastName: Value('Last$i'),
        isNative: Value(i % 2 == 0),
        addressesJson: Value(encodeStringList([for (final h in linked) h.address])),
      ),
    );
    for (final h in linked) {
      contactHandleCompanions.add(ContactHandlesTableCompanion.insert(contactId: contactId, handleId: h.id));
    }
  }

  // 3. Chats (200) linked to handles via chat_handles
  final chatCompanions = <ChatsTableCompanion>[];
  final chatHandleCompanions = <ChatHandlesTableCompanion>[];
  final chatParticipants = <List<_SeedHandleSpec>>[];
  final chatGuids = <String>[];
  final baseTime = DateTime.utc(2024, 1, 1, 9, 0, 0);

  for (var i = 0; i < _chatCount; i++) {
    final isGroup = i == 0 || i % 3 == 0;
    final participantCount = i == 0 ? 6 : (isGroup ? 3 + (i % 6) : 1);
    final participants = <_SeedHandleSpec>[];
    for (var p = 0; p < participantCount; p++) {
      participants.add(handleSpecs[(i * 2 + p) % handleSpecs.length]);
    }
    chatParticipants.add(participants);

    final isDeleted = i >= _chatCount - _deletedChatCount;
    final isPinned = !isDeleted && i < _pinnedChatCount;
    final chatId = i + 1;
    final guid = isGroup ? 'iMessage;+;chat$i' : 'iMessage;-;${participants.first.address}';
    chatGuids.add(guid);

    chatCompanions.add(
      ChatsTableCompanion(
        id: Value(chatId),
        guid: Value(guid),
        chatIdentifier: Value(isGroup ? 'chat$i' : participants.first.address),
        displayName: Value(isGroup ? 'Group Chat $i' : null),
        style: Value(isGroup ? 43 : 45),
        isPinned: Value(isPinned),
        pinIndex: Value(isPinned ? i : null),
        isArchived: const Value(false),
        hasUnreadMessage: Value(i % 10 == 0),
        dateDeleted: Value(isDeleted ? baseTime.add(Duration(days: 300 + i)).millisecondsSinceEpoch : null),
      ),
    );

    for (var p = 0; p < participants.length; p++) {
      chatHandleCompanions.add(
        ChatHandlesTableCompanion.insert(chatId: chatId, handleId: participants[p].id, sortOrder: Value(p)),
      );
    }
  }

  // 4. Messages (25,000) distributed across chats
  final allMessages = <_SeedMessageSpec>[];
  final attachmentCandidates = <_SeedMessageSpec>[];
  final chat0AttachmentCandidates = <_SeedMessageSpec>[];
  final latestByChatId = <int, ({int messageId, int dateMs})>{};
  var globalRowId = 1;
  var meetingMatches = 0;

  for (var c = 0; c < _chatCount; c++) {
    final chatId = c + 1;
    final participants = chatParticipants[c];
    final count = _messagesForChatIndex(c);
    final chatStart = baseTime.add(Duration(hours: c * 3));
    final chatRealGuids = <String>[];
    _SeedMessageSpec? latestNonDeleted;

    for (var m = 0; m < count; m++) {
      final guid = 'msg-$c-$m';
      final date = chatStart.add(Duration(minutes: m * 7 + rng.nextInt(5)));
      final isFromMe = rng.nextInt(100) < 45;
      final sender = isFromMe ? null : participants[rng.nextInt(participants.length)];
      final isReaction = m > 0 && chatRealGuids.isNotEmpty && rng.nextInt(100) < 6;
      final isBookmarked = !isReaction && rng.nextInt(100) < 2;

      String? text;
      String? assocGuid;
      String? assocType;
      int? assocPart;
      if (isReaction) {
        assocGuid = chatRealGuids[max(0, chatRealGuids.length - 1 - rng.nextInt(min(5, chatRealGuids.length)))];
        assocType = _reactionTypes[rng.nextInt(_reactionTypes.length)];
        assocPart = 0;
        text = 'Reacted to a message';
      } else {
        chatRealGuids.add(guid);
        if (rng.nextInt(25) == 0) {
          text = _meetingTemplates[rng.nextInt(_meetingTemplates.length)];
          meetingMatches++;
        } else {
          text = _messageTemplates[rng.nextInt(_messageTemplates.length)];
        }
      }

      final id = globalRowId++;
      final msgSpec = _SeedMessageSpec(
        id: id,
        originalRowId: id,
        guid: guid,
        chatId: chatId,
        handleId: isFromMe ? 0 : sender!.originalRowId,
        handleFk: sender?.id,
        text: text,
        dateCreatedMs: date.millisecondsSinceEpoch,
        dateDeliveredMs: isFromMe ? date.add(const Duration(seconds: 2)).millisecondsSinceEpoch : null,
        dateReadMs: isFromMe && m % 2 == 0 ? date.add(const Duration(minutes: 1)).millisecondsSinceEpoch : null,
        isFromMe: isFromMe,
        associatedMessageGuid: assocGuid,
        associatedMessageType: assocType,
        associatedMessagePart: assocPart,
        isBookmarked: isBookmarked,
      );
      allMessages.add(msgSpec);

      if (!isReaction) {
        if (c == 0) {
          chat0AttachmentCandidates.add(msgSpec);
        } else {
          attachmentCandidates.add(msgSpec);
        }
      }
      latestNonDeleted = msgSpec;
    }

    if (latestNonDeleted != null) {
      latestByChatId[chatId] = (messageId: latestNonDeleted.id, dateMs: latestNonDeleted.dateCreatedMs);
    }
  }

  assert(allMessages.length == _messageCount);

  // Pick exactly 5,000 attachment-bearing messages evenly across the full timeline
  // (~200 in Chat 0 including recent messages, 4,800 across other chats).
  final selectedAttachmentMsgs = <_SeedMessageSpec>[];
  const chat0TargetAttachments = 200;
  for (var k = 0; k < chat0TargetAttachments && k < chat0AttachmentCandidates.length; k++) {
    final idx = (k * chat0AttachmentCandidates.length) ~/ chat0TargetAttachments;
    final candidate = chat0AttachmentCandidates[idx];
    if (!candidate.hasAttachments) {
      candidate.hasAttachments = true;
      selectedAttachmentMsgs.add(candidate);
    }
  }
  final remainingNeeded = _attachmentCount - selectedAttachmentMsgs.length;
  for (var k = 0; k < remainingNeeded && k < attachmentCandidates.length; k++) {
    final idx = (k * attachmentCandidates.length) ~/ remainingNeeded;
    final candidate = attachmentCandidates[idx];
    if (!candidate.hasAttachments) {
      candidate.hasAttachments = true;
      selectedAttachmentMsgs.add(candidate);
    }
  }
  for (var i = 0; i < attachmentCandidates.length && selectedAttachmentMsgs.length < _attachmentCount; i++) {
    if (!attachmentCandidates[i].hasAttachments) {
      attachmentCandidates[i].hasAttachments = true;
      selectedAttachmentMsgs.add(attachmentCandidates[i]);
    }
  }

  final messageCompanions = <MessagesTableCompanion>[
    for (final m in allMessages)
      MessagesTableCompanion(
        id: Value(m.id),
        originalRowid: Value(m.originalRowId),
        guid: Value(m.guid),
        chatId: Value(m.chatId),
        handleId: Value(m.handleId),
        handleFk: Value(m.handleFk),
        messageText: Value(m.text),
        dateCreated: Value(m.dateCreatedMs),
        dateDelivered: Value(m.dateDeliveredMs),
        dateRead: Value(m.dateReadMs),
        isFromMe: Value(m.isFromMe),
        itemType: const Value(0),
        associatedMessageGuid: Value(m.associatedMessageGuid),
        associatedMessageType: Value(m.associatedMessageType),
        associatedMessagePart: Value(m.associatedMessagePart),
        hasAttachments: Value(m.hasAttachments),
        isBookmarked: Value(m.isBookmarked),
      ),
  ];

  // 5. Attachments (5,000) linked to messages via message_id
  final attachmentCompanions = <AttachmentsTableCompanion>[];
  for (var i = 0; i < selectedAttachmentMsgs.length; i++) {
    final msg = selectedAttachmentMsgs[i];
    final spec = _attachmentTypes[i % _attachmentTypes.length];
    attachmentCompanions.add(
      AttachmentsTableCompanion(
        id: Value(i + 1),
        originalRowid: Value(i + 1),
        guid: Value('att-$i'),
        messageId: Value(msg.id),
        uti: Value(spec.uti),
        mimeType: Value(spec.mime),
        isOutgoing: Value(msg.isFromMe),
        transferName: Value('file_$i.${spec.ext}'),
        totalBytes: Value(50000 + rng.nextInt(4000000)),
        width: Value(spec.mime.startsWith('image/') || spec.mime.startsWith('video/') ? 1920 : 0),
        height: Value(spec.mime.startsWith('image/') || spec.mime.startsWith('video/') ? 1080 : 0),
        isDownloaded: Value(i % 3 == 0),
      ),
    );
  }

  // Persist entire synthetic dataset in a single write transaction using AppDatabase's
  // drop-triggers + batch-insert + single-pass FTS5 rebuild pattern.
  await db.transaction(() async {
    await db.dropFtsTriggers();

    await db.batch((b) {
      b.insertAll(db.handlesTable, handleCompanions);
      b.insertAll(db.contactsV2Table, contactCompanions);
      b.insertAll(db.contactHandlesTable, contactHandleCompanions);
      b.insertAll(db.chatsTable, chatCompanions);
      b.insertAll(db.chatHandlesTable, chatHandleCompanions);
      b.insertAll(db.messagesTable, messageCompanions);
      b.insertAll(db.attachmentsTable, attachmentCompanions);

      for (final entry in latestByChatId.entries) {
        b.update(
          db.chatsTable,
          ChatsTableCompanion(
            latestMessageId: Value(entry.value.messageId),
            latestMessageDate: Value(entry.value.dateMs),
          ),
          where: (t) => t.id.equals(entry.key),
        );
      }
    });

    await db.recreateFtsTriggersAndRebuild();
  });

  sw.stop();

  final versionRow = await db.customSelect('SELECT sqlite_version() AS ver').getSingle();
  final journalRow = await db.customSelect('PRAGMA journal_mode').getSingle();

  return _SeedSummary(
    heavyChatId: 1,
    heavyChatGuid: chatGuids[0],
    heavyChatMessageCount: _messagesForChatIndex(0),
    heavyChatHandleIds: [for (final h in chatParticipants[0]) h.id],
    heavyChatHandleRowIds: [for (final h in chatParticipants[0]) h.originalRowId],
    expectedMeetingMatches: meetingMatches,
    seedElapsedMs: sw.elapsedMicroseconds / 1000.0,
    sqliteVersion: versionRow.read<String>('ver'),
    journalMode: journalRow.read<String>('journal_mode'),
  );
}

void main() {
  Directory? rootTempDir;
  AppDatabase? mainDb;
  late ChatRepository mainChatRepo;
  late MessageRepository mainMessageRepo;
  late StatsRepository mainStatsRepo;
  _SeedSummary? seed;
  final results = <_BenchmarkStats>[];

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    rootTempDir = Directory.systemTemp.createTempSync('bb_drift_bench_');
    final mainDir = Directory('${rootTempDir!.path}/main')..createSync(recursive: true);
    mainDb = await _openTempDb(mainDir);
    mainChatRepo = ChatRepository(mainDb!);
    mainMessageRepo = MessageRepository(mainDb!);
    mainStatsRepo = StatsRepository(mainDb!);
    seed = await _seedBaselineDataset(mainDb!);
  });

  tearDownAll(() async {
    await mainDb?.close();

    if (seed != null && results.isNotEmpty) {
      print('');
      print('=== Drift (SQLite WAL) Benchmark Summary ===');
      print(
        'Engine: SQLite ${seed!.sqliteVersion} (journal_mode=${seed!.journalMode}), '
        'Dataset: $_chatCount chats (${_chatCount - _deletedChatCount} active, $_pinnedChatCount pinned), '
        '$_handleCount handles, $_contactCount contacts, $_messageCount messages, $_attachmentCount attachments '
        '(seed: ${seed!.seedElapsedMs.toStringAsFixed(1)} ms)',
      );
      print('');
      print('| Workload | Iters | Avg (ms) | Median (ms) | P95 (ms) | Min (ms) | Max (ms) | Notes |');
      print('|---|---:|---:|---:|---:|---:|---:|---|');
      for (final r in results) {
        print(
          '| ${r.name} | ${r.iterations} '
          '| ${r.avgMs.toStringAsFixed(2)} '
          '| ${r.p50Ms.toStringAsFixed(2)} '
          '| ${r.p95Ms.toStringAsFixed(2)} '
          '| ${r.minMs.toStringAsFixed(2)} '
          '| ${r.maxMs.toStringAsFixed(2)} '
          '| ${r.detail} |',
        );
      }
      print('');
    }

    if (rootTempDir != null && rootTempDir!.existsSync()) {
      rootTempDir!.deleteSync(recursive: true);
    }
  });

  test('verify synthetic dataset counts, WAL mode, FTS5, and relations', () async {
    final db = mainDb!;
    final s = seed!;

    expect(s.journalMode.toLowerCase(), 'wal');
    expect(s.expectedMeetingMatches, 899);

    final counts = await mainStatsRepo.getGlobalCounts();
    expect(counts.chats, _chatCount - _deletedChatCount);
    expect(counts.handles, _handleCount);
    expect(counts.contacts, _contactCount);
    expect(counts.messages, _messageCount);
    expect(counts.attachments, _attachmentCount);

    final totalChatsRow = await db.customSelect('SELECT COUNT(*) AS c FROM chats').getSingle();
    expect(totalChatsRow.read<int>('c'), _chatCount);

    final heavyChat = await mainChatRepo.findById(s.heavyChatId);
    expect(heavyChat, isNotNull);
    expect(heavyChat!.handles.length, 6);
    expect(heavyChat.latestMessage, isNotNull);
    expect(heavyChat.latestMessageDate, isNotNull);
    expect(heavyChat.handles.any((h) => h.contacts.isNotEmpty), isTrue);
  });

  test('Workload 1a: Bulk sync upsert (1,000 messages + 200 attachments + 20 handles in single write tx)', () async {
    var iterSeq = 0;
    final stats = await _runBenchmark(
      name: '1a. Bulk sync upsert (1k msgs + 200 att + 20 handles)',
      warmup: 1,
      iterations: 5,
      detail: 'single write tx, fresh WAL DB/iter',
      body: (_, measure) async {
        final dir = Directory('${rootTempDir!.path}/w1a_${iterSeq++}')..createSync(recursive: true);
        final db = await _openTempDb(dir);
        final handleRepo = HandleRepository(db);
        final chatRepo = ChatRepository(db);
        final messageRepo = MessageRepository(db);
        final attachmentRepo = AttachmentRepository(db);
        try {
          // Pre-seed 10 existing handles + 1 chat to mirror real incremental sync upsert.
          final preHandles = [
            for (var i = 0; i < 10; i++) Handle(originalROWID: i + 1, address: '+155500000$i', service: 'iMessage'),
          ];
          await handleRepo.bulkUpsertHandles(preHandles);
          await chatRepo.upsertChat(Chat(guid: 'iMessage;+;sync-chat-1', chatIdentifier: 'sync-chat-1', style: 43));

          final incomingHandles = [
            for (var i = 0; i < 20; i++)
              Handle(
                originalROWID: i + 1,
                address: '+15550000${i.toString().padLeft(2, '0')}',
                formattedAddress: '(555) 000-00${i.toString().padLeft(2, '0')}',
                service: 'iMessage',
              ),
          ];
          final baseDate = DateTime.utc(2025, 6, 1);
          final incomingMessages = [
            for (var i = 0; i < 1000; i++)
              Message(
                originalROWID: i + 1,
                guid: 'bulk1k-msg-$i',
                handleId: i % 2 == 0 ? 0 : (i % 20) + 1,
                text: _messageTemplates[i % _messageTemplates.length],
                dateCreated: baseDate.add(Duration(seconds: i * 15)),
                isFromMe: i % 2 == 0,
                hasAttachments: i % 5 == 0,
              ),
          ];
          final incomingAttachments = [
            for (var i = 0; i < 200; i++)
              Attachment(
                originalROWID: i + 1,
                guid: 'bulk1k-att-$i',
                mimeType: _attachmentTypes[i % _attachmentTypes.length].mime,
                uti: _attachmentTypes[i % _attachmentTypes.length].uti,
                transferName: 'sync_$i.${_attachmentTypes[i % _attachmentTypes.length].ext}',
                totalBytes: 120000 + i * 1024,
              ),
          ];

          // Measure only the single write transaction (exclude fixture allocation/DB open above).
          await measure(() async {
            await db.transaction(() async {
              // Upsert handles
              final savedHandles = await handleRepo.bulkUpsertHandles(incomingHandles);
              final handlesByRowId = {
                for (final h in savedHandles)
                  if (h.originalROWID != null) h.originalROWID!: h,
              };

              // Lookup chat & link handles
              final chat = (await chatRepo.findByGuid('iMessage;+;sync-chat-1'))!;
              await chatRepo.setHandles(chat.id!, [for (final h in savedHandles) h.id!]);

              // Wire & upsert messages
              for (final m in incomingMessages) {
                m.chatId = chat.id;
                if (m.isFromMe != true && m.handleId != null && m.handleId! > 0) {
                  m.handleFk = handlesByRowId[m.handleId!]?.id;
                }
              }
              await messageRepo.bulkUpsertMessages(incomingMessages);

              // Wire & upsert attachments
              for (var i = 0; i < incomingAttachments.length; i++) {
                incomingAttachments[i].messageId = incomingMessages[i * 5].id;
              }
              await attachmentRepo.bulkUpsertAttachments(incomingAttachments);

              // Update chat latest message
              final latest = incomingMessages.last;
              await chatRepo.updateLatestMessage(chat.id!, latest.id, latest.dateCreated);
            });
          });

          final msgCountRow = await db.customSelect('SELECT COUNT(*) AS c FROM messages').getSingle();
          final attCountRow = await db.customSelect('SELECT COUNT(*) AS c FROM attachments').getSingle();
          expect(msgCountRow.read<int>('c'), 1000);
          expect(attCountRow.read<int>('c'), 200);
          expect(await handleRepo.count(), 20);
        } finally {
          await db.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      },
    );
    results.add(stats);
  });

  test('Workload 1b: Bulk sync upsert (10,000 messages in single write tx)', () async {
    var iterSeq = 0;
    final stats = await _runBenchmark(
      name: '1b. Bulk sync upsert (10k msgs)',
      warmup: 1,
      iterations: 5,
      detail: 'single write tx, fresh WAL DB/iter',
      body: (_, measure) async {
        final dir = Directory('${rootTempDir!.path}/w1b_${iterSeq++}')..createSync(recursive: true);
        final db = await _openTempDb(dir);
        final handleRepo = HandleRepository(db);
        final chatRepo = ChatRepository(db);
        final messageRepo = MessageRepository(db);
        try {
          final handles = await handleRepo.bulkUpsertHandles([
            for (var i = 0; i < 20; i++)
              Handle(originalROWID: i + 1, address: '+155511100${i.toString().padLeft(2, '0')}', service: 'iMessage'),
          ]);
          final chats = await chatRepo.bulkUpsertChats([
            for (var i = 0; i < 10; i++)
              Chat(guid: 'iMessage;+;bulk10k-chat-$i', chatIdentifier: 'bulk10k-$i', style: 43),
          ]);

          final baseDate = DateTime.utc(2025, 1, 1);
          final incomingMessages = [
            for (var i = 0; i < 10000; i++)
              Message(
                originalROWID: i + 1,
                guid: 'bulk10k-msg-$i',
                handleId: i % 2 == 0 ? 0 : (i % 20) + 1,
                text: _messageTemplates[i % _messageTemplates.length],
                dateCreated: baseDate.add(Duration(seconds: i * 10)),
                isFromMe: i % 2 == 0,
              ),
          ];

          final handlesByRowId = {for (final h in handles) h.originalROWID!: h};

          // Measure only the single write transaction (exclude fixture allocation/DB open above).
          await measure(() async {
            await db.transaction(() async {
              for (var i = 0; i < incomingMessages.length; i++) {
                final m = incomingMessages[i];
                m.chatId = chats[i % chats.length].id;
                if (m.isFromMe != true && m.handleId != null && m.handleId! > 0) {
                  m.handleFk = handlesByRowId[m.handleId!]?.id;
                }
              }
              await messageRepo.bulkUpsertMessages(incomingMessages);
            });
          });

          final msgCountRow = await db.customSelect('SELECT COUNT(*) AS c FROM messages').getSingle();
          expect(msgCountRow.read<int>('c'), 10000);
        } finally {
          await db.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      },
    );
    results.add(stats);
  });

  test(
    'Workload 2: Initial chat list load (active chats + latestMessage + handles + contacts + pin/date sort)',
    () async {
      late List<Chat> lastChats;
      final stats = await _runBenchmark(
        name: '2. Initial chat list load',
        warmup: 5,
        iterations: 30,
        detail: '195 active chats + latestMsg + handles + contacts + sort',
        body: (_, measure) async {
          await measure(() async {
            lastChats = await mainChatRepo.getActiveChats();
          });
        },
      );

      expect(lastChats.length, _chatCount - _deletedChatCount);
      expect(lastChats.take(_pinnedChatCount).every((c) => c.isPinned == true), isTrue);
      for (var i = 0; i < _pinnedChatCount; i++) {
        expect(lastChats[i].pinIndex, i);
      }
      for (var i = _pinnedChatCount + 1; i < lastChats.length; i++) {
        expect(
          lastChats[i - 1].latestMessageDate!.millisecondsSinceEpoch,
          greaterThanOrEqualTo(lastChats[i].latestMessageDate!.millisecondsSinceEpoch),
        );
      }
      expect(lastChats.first.latestMessage, isNotNull);
      expect(lastChats.first.handles, isNotEmpty);
      expect(lastChats.any((c) => c.handles.any((h) => h.contacts.isNotEmpty)), isTrue);
      results.add(stats);
    },
  );

  test('Workload 3: Conversation pagination (50 latest messages + sender handle + attachments)', () async {
    final s = seed!;
    late List<Message> lastPage;
    final stats = await _runBenchmark(
      name: '3. Conversation pagination (50 msgs)',
      warmup: 5,
      iterations: 50,
      detail: '50 msgs + sender handle + contacts + attachments',
      body: (_, measure) async {
        await measure(() async {
          lastPage = await mainMessageRepo.getMessagesForChat(s.heavyChatId, limit: 50);
        });
      },
    );

    expect(lastPage.length, 50);
    expect(lastPage.where((m) => m.handle != null).length, greaterThan(0));
    expect(lastPage.fold<int>(0, (sum, m) => sum + m.attachments.length), greaterThan(0));
    for (var i = 1; i < lastPage.length; i++) {
      expect(
        lastPage[i - 1].dateCreated!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(lastPage[i].dateCreated!.millisecondsSinceEpoch),
      );
    }
    results.add(stats);
  });

  test('Workload 4: Message text search (FTS5 across 25,000 messages)', () async {
    final s = seed!;
    late List<Message> matches;
    final stats = await _runBenchmark(
      name: '4. Message text search ("meeting")',
      warmup: 5,
      iterations: 25,
      detail: '${s.expectedMeetingMatches} matches / 25k msgs via FTS5',
      body: (_, measure) async {
        await measure(() async {
          matches = await mainMessageRepo.searchMessages('meeting', limit: 1000);
        });
      },
    );

    expect(matches.length, s.expectedMeetingMatches);
    expect(matches, isNotEmpty);
    for (var i = 1; i < matches.length; i++) {
      expect(
        matches[i - 1].dateCreated!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(matches[i].dateCreated!.millisecondsSinceEpoch),
      );
    }
    results.add(stats);

    // Supplementary breakdown to isolate FTS5 index query time vs full entity hydration
    // (since MessageRepo.searchMessages hydrates chat, handles, contacts, and attachments
    // for every matched row, whereas ObjectBox's q.find() returns unhydrated Message rows).
    final rawFtsStats = await _runBenchmark(
      name: '4 (breakdown). Raw FTS5 query only (899 matches, unhydrated)',
      warmup: 5,
      iterations: 25,
      body: (_, measure) async {
        late int count;
        await measure(() async {
          final rows = await mainDb!
              .customSelect(
                'SELECT m.* FROM messages_fts f '
                'INNER JOIN messages m ON m.id = f.rowid '
                'WHERE messages_fts MATCH ? AND m.date_deleted IS NULL '
                'ORDER BY m.date_created DESC LIMIT 1000',
                variables: [Variable.withString('"meeting"*')],
              )
              .get();
          count = rows.length;
        });
        expect(count, s.expectedMeetingMatches);
      },
    );
    final page50Stats = await _runBenchmark(
      name: '4 (breakdown). searchMessages("meeting", limit: 50) hydrated',
      warmup: 5,
      iterations: 25,
      body: (_, measure) async {
        late List<Message> page;
        await measure(() async {
          page = await mainMessageRepo.searchMessages('meeting', limit: 50);
        });
        expect(page.length, 50);
      },
    );
    print(
      '  [Workload 4 breakdown] '
      'raw FTS5 (899 unhydrated): avg=${rawFtsStats.avgMs.toStringAsFixed(2)} ms '
      '(med=${rawFtsStats.p50Ms.toStringAsFixed(2)} ms, p95=${rawFtsStats.p95Ms.toStringAsFixed(2)} ms) | '
      'hydrated UI page (limit 50): avg=${page50Stats.avgMs.toStringAsFixed(2)} ms '
      '(med=${page50Stats.p50Ms.toStringAsFixed(2)} ms, p95=${page50Stats.p95Ms.toStringAsFixed(2)} ms)',
    );
  });

  test('Workload 5: Chat stats aggregation (per-sender counts + attachment MIME breakdown)', () async {
    final s = seed!;
    late List<SenderMessageCount> countsBySender;
    late MimeCategoryStats mediaStats;

    final stats = await _runBenchmark(
      name: '5. Chat stats aggregation (1k-msg chat)',
      warmup: 5,
      iterations: 30,
      detail: 'SQL GROUP BY sender + MIME CASE aggregation',
      body: (_, measure) async {
        await measure(() async {
          countsBySender = await mainStatsRepo.getChatMessageCountsBySender(s.heavyChatId);
          mediaStats = await mainStatsRepo.getChatAttachmentStats(s.heavyChatId);
        });
      },
    );

    final totalReal = countsBySender.fold<int>(0, (sum, entry) => sum + entry.count);
    expect(totalReal, greaterThan(500));
    expect(countsBySender.length, greaterThanOrEqualTo(s.heavyChatHandleIds.length));
    expect(mediaStats.images, greaterThan(0));
    expect(mediaStats.videos, greaterThan(0));
    expect(mediaStats.audio, greaterThan(0));
    expect(mediaStats.totalCount, 200);
    results.add(stats);
  });

  test('Workload 6: Single incoming message write + chat latestMessage update in transaction', () async {
    final db = mainDb!;
    final s = seed!;
    final senderRowId = s.heavyChatHandleRowIds.first;
    final insertedIds = <int>[];
    final baseIncomingTime = DateTime.utc(2026, 6, 1, 12, 0, 0);

    final stats = await _runBenchmark(
      name: '6. Single incoming msg write + chat update',
      warmup: 5,
      iterations: 50,
      detail: 'lookup + insert msg (FTS trigger) + update chat latest',
      body: (iter, measure) async {
        final seq = iter + 100;
        final incomingDate = baseIncomingTime.add(Duration(seconds: seq));
        final incomingGuid = 'incoming-bench-$seq';

        late int id;
        await measure(() async {
          id = await db.transaction(() async {
            // Check for existing message by guid
            final existing =
                await (db.select(db.messagesTable)
                      ..where((t) => t.guid.equals(incomingGuid))
                      ..limit(1))
                    .getSingleOrNull();

            // Resolve sender handle by originalROWID
            final handleRow =
                await (db.select(db.handlesTable)
                      ..where((t) => t.originalRowid.equals(senderRowId))
                      ..limit(1))
                    .getSingleOrNull();

            // Resolve target chat by guid
            final chatRow =
                await (db.select(db.chatsTable)
                      ..where((t) => t.guid.equals(s.heavyChatGuid))
                      ..limit(1))
                    .getSingle();

            final companion = MessagesTableCompanion(
              originalRowid: Value(100000 + seq),
              guid: Value(incomingGuid),
              chatId: Value(chatRow.id),
              handleId: Value(senderRowId),
              handleFk: Value(handleRow?.id),
              messageText: Value('Incoming live message #$seq for benchmark'),
              dateCreated: Value(incomingDate.millisecondsSinceEpoch),
              isFromMe: const Value(false),
              itemType: const Value(0),
            );

            late final int msgId;
            if (existing != null) {
              await (db.update(db.messagesTable)..where((t) => t.id.equals(existing.id))).write(companion);
              msgId = existing.id;
            } else {
              msgId = await db.into(db.messagesTable).insert(companion);
            }

            await mainChatRepo.updateLatestMessage(chatRow.id, msgId, incomingDate);
            return msgId;
          });
        });

        insertedIds.add(id);
      },
    );

    final updatedChat = (await mainChatRepo.findById(s.heavyChatId))!;
    expect(updatedChat.latestMessage?.guid, 'incoming-bench-149');
    expect(
      updatedChat.latestMessageDate?.millisecondsSinceEpoch,
      baseIncomingTime.add(const Duration(seconds: 149)).millisecondsSinceEpoch,
    );
    expect(insertedIds.length, 55);
    results.add(stats);
  });
}
