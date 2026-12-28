// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:bluebubbles/database/io/attachment.dart';
import 'package:bluebubbles/database/io/chat.dart';
import 'package:bluebubbles/database/io/contact_v2.dart';
import 'package:bluebubbles/database/io/handle.dart';
import 'package:bluebubbles/database/io/message.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';
import 'package:bluebubbles/helpers/types/helpers/pin_order_helpers.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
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
  _BenchmarkStats({
    required this.name,
    required this.iterations,
    required this.samplesMs,
    this.detail = '',
  });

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

_BenchmarkStats _runBenchmark({
  required String name,
  required int warmup,
  required int iterations,
  required void Function(int iteration, void Function(void Function()) measure) body,
  String detail = '',
}) {
  void runUnmeasured(void Function() fn) => fn();

  for (var i = 0; i < warmup; i++) {
    body(-warmup + i, runUnmeasured);
  }
  final samples = <double>[];
  final sw = Stopwatch();
  for (var i = 0; i < iterations; i++) {
    double? measuredMs;
    body(i, (fn) {
      sw
        ..reset()
        ..start();
      fn();
      sw.stop();
      measuredMs = sw.elapsedMicroseconds / 1000.0;
    });
    samples.add(measuredMs!);
  }
  return _BenchmarkStats(
    name: name,
    iterations: iterations,
    samplesMs: samples,
    detail: detail,
  );
}

Store _openTempStore(Directory dir) {
  return Store(
    getObjectBoxModel(),
    directory: dir.path,
    maxDBSizeInKB: 512 * 1024,
  );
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
  });

  final int heavyChatId;
  final String heavyChatGuid;
  final int heavyChatMessageCount;
  final List<int> heavyChatHandleIds;
  final List<int> heavyChatHandleRowIds;
  final int expectedMeetingMatches;
  final double seedElapsedMs;
}

_SeedSummary _seedBaselineDataset(Store store) {
  final rng = Random(_seed);
  final sw = Stopwatch()..start();

  final handleBox = store.box<Handle>();
  final contactBox = store.box<ContactV2>();
  final chatBox = store.box<Chat>();
  final messageBox = store.box<Message>();
  final attachmentBox = store.box<Attachment>();

  late int heavyChatId;
  late String heavyChatGuid;
  late List<int> heavyChatHandleIds;
  late List<int> heavyChatHandleRowIds;
  var meetingMatches = 0;

  store.runInTransaction(TxMode.write, () {
    // 1. Handles (500)
    final handles = <Handle>[];
    for (var i = 0; i < _handleCount; i++) {
      final isEmail = i % 5 == 0;
      final address = isEmail ? 'user$i@example.com' : '+1555${(1000000 + i).toString()}';
      final service = i % 7 == 0 ? 'SMS' : 'iMessage';
      handles.add(
        Handle(
          originalROWID: i + 1,
          address: address,
          formattedAddress: isEmail ? address : '(555) ${100 + (i ~/ 1000)}-${(1000 + i % 1000).toString()}',
          service: service,
          country: 'US',
        ),
      );
    }
    handleBox.putMany(handles);

    // 2. Contacts (200) linked to handles (1..3 handles per contact)
    final contacts = <ContactV2>[];
    var handleCursor = 0;
    for (var i = 0; i < _contactCount; i++) {
      final count = 1 + (i % 3); // average 2 handles per contact -> 400 linked handles
      final linked = <Handle>[];
      for (var j = 0; j < count && handleCursor < handles.length; j++) {
        linked.add(handles[handleCursor++]);
      }
      final contact = ContactV2(
        displayName: 'Contact $i Last$i',
        nativeContactId: 'native-contact-$i',
        firstName: 'Contact$i',
        lastName: 'Last$i',
        isNative: i % 2 == 0,
        addresses: linked.map((h) => h.address).toList(),
      );
      contact.handles.addAll(linked);
      contacts.add(contact);
    }
    contactBox.putMany(contacts);

    // 3. Chats (200) linked to handles via ToMany
    final chats = <Chat>[];
    final chatParticipants = <List<Handle>>[];
    final baseTime = DateTime.utc(2024, 1, 1, 9, 0, 0);

    for (var i = 0; i < _chatCount; i++) {
      final isGroup = i == 0 || i % 3 == 0;
      final participantCount = i == 0 ? 6 : (isGroup ? 3 + (i % 6) : 1);
      final participants = <Handle>[];
      for (var p = 0; p < participantCount; p++) {
        participants.add(handles[(i * 2 + p) % handles.length]);
      }
      chatParticipants.add(participants);

      final isDeleted = i >= _chatCount - _deletedChatCount;
      final isPinned = !isDeleted && i < _pinnedChatCount;
      final chat = Chat(
        guid: isGroup ? 'iMessage;+;chat$i' : 'iMessage;-;${participants.first.address}',
        chatIdentifier: isGroup ? 'chat$i' : participants.first.address,
        displayName: isGroup ? 'Group Chat $i' : null,
        style: isGroup ? 43 : 45,
        isPinned: isPinned,
        pinnedIndex: isPinned ? i : null,
        isArchived: false,
        hasUnreadMessage: i % 10 == 0,
        dateDeleted: isDeleted ? baseTime.add(Duration(days: 300 + i)) : null,
      );
      chats.add(chat);
    }
    chatBox.putMany(chats);

    for (var i = 0; i < chats.length; i++) {
      chats[i].handles.addAll(chatParticipants[i]);
      chats[i].handles.applyToDb();
    }

    // 4. Messages (25,000) distributed across chats
    final allMessages = <Message>[];
    final attachmentCandidates = <Message>[];
    final chat0AttachmentCandidates = <Message>[];
    var globalRowId = 1;

    for (var c = 0; c < _chatCount; c++) {
      final chat = chats[c];
      final participants = chatParticipants[c];
      final count = _messagesForChatIndex(c);
      final chatStart = baseTime.add(Duration(hours: c * 3));
      final chatRealGuids = <String>[];
      Message? latestNonDeleted;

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

        final message = Message(
          originalROWID: globalRowId++,
          guid: guid,
          handleId: isFromMe ? 0 : sender!.originalROWID,
          text: text,
          dateCreated: date,
          dateDelivered: isFromMe ? date.add(const Duration(seconds: 2)) : null,
          dateRead: isFromMe && m % 2 == 0 ? date.add(const Duration(minutes: 1)) : null,
          isFromMe: isFromMe,
          itemType: 0,
          associatedMessageGuid: assocGuid,
          associatedMessageType: assocType,
          associatedMessagePart: assocPart,
          isBookmarked: isBookmarked,
        );
        message.chat.target = chat;
        if (sender != null) {
          message.handleRelation.target = sender;
        }
        allMessages.add(message);

        if (!isReaction) {
          if (c == 0) {
            chat0AttachmentCandidates.add(message);
          } else {
            attachmentCandidates.add(message);
          }
        }
        latestNonDeleted = message;
      }

      if (latestNonDeleted != null) {
        chat.dbLatestMessage.target = latestNonDeleted;
        chat.dbOnlyLatestMessageDate = latestNonDeleted.dateCreated;
      }
    }

    assert(allMessages.length == _messageCount);

    // Pick exactly 5,000 attachment-bearing messages evenly across the full timeline
    // (~200 in Chat 0 including recent messages, 4,800 across other chats).
    final selectedAttachmentMsgs = <Message>[];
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

    // Put messages first so they get assigned IDs, then update chats' dbLatestMessage and save attachments.
    messageBox.putMany(allMessages);
    chatBox.putMany(chats);

    // 5. Attachments (5,000) linked to messages via ToOne
    final attachments = <Attachment>[];
    for (var i = 0; i < selectedAttachmentMsgs.length; i++) {
      final msg = selectedAttachmentMsgs[i];
      final spec = _attachmentTypes[i % _attachmentTypes.length];
      final att = Attachment(
        originalROWID: i + 1,
        guid: 'att-$i',
        uti: spec.uti,
        mimeType: spec.mime,
        isOutgoing: msg.isFromMe,
        transferName: 'file_$i.${spec.ext}',
        totalBytes: 50000 + rng.nextInt(4000000),
        width: spec.mime.startsWith('image/') || spec.mime.startsWith('video/') ? 1920 : 0,
        height: spec.mime.startsWith('image/') || spec.mime.startsWith('video/') ? 1080 : 0,
        isDownloaded: i % 3 == 0,
      );
      att.message.target = msg;
      attachments.add(att);
    }
    attachmentBox.putMany(attachments);

    heavyChatId = chats[0].id!;
    heavyChatGuid = chats[0].guid;
    heavyChatHandleIds = chatParticipants[0].map((h) => h.id!).toList();
    heavyChatHandleRowIds = chatParticipants[0].map((h) => h.originalROWID!).toList();
  });

  sw.stop();
  return _SeedSummary(
    heavyChatId: heavyChatId,
    heavyChatGuid: heavyChatGuid,
    heavyChatMessageCount: _messagesForChatIndex(0),
    heavyChatHandleIds: heavyChatHandleIds,
    heavyChatHandleRowIds: heavyChatHandleRowIds,
    expectedMeetingMatches: meetingMatches,
    seedElapsedMs: sw.elapsedMicroseconds / 1000.0,
  );
}

void main() {
  Directory? rootTempDir;
  Store? mainStore;
  _SeedSummary? seed;
  final results = <_BenchmarkStats>[];

  setUpAll(() {
    rootTempDir = Directory.systemTemp.createTempSync('bb_objectbox_bench_');
    final mainDir = Directory('${rootTempDir!.path}/main')..createSync(recursive: true);
    mainStore = _openTempStore(mainDir);
    seed = _seedBaselineDataset(mainStore!);
  });

  tearDownAll(() {
    mainStore?.close();

    if (seed != null && results.isNotEmpty) {
      print('');
      print('=== ObjectBox Baseline Benchmark Summary ===');
      print(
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

  test('verify synthetic dataset counts and relations', () {
    final store = mainStore!;
    final s = seed!;
    expect(store.box<Chat>().count(), _chatCount);
    expect(store.box<Handle>().count(), _handleCount);
    expect(store.box<ContactV2>().count(), _contactCount);
    expect(store.box<Message>().count(), _messageCount);
    expect(store.box<Attachment>().count(), _attachmentCount);

    final heavyChat = store.box<Chat>().get(s.heavyChatId)!;
    expect(heavyChat.handles.length, 6);
    expect(heavyChat.dbLatestMessage.target, isNotNull);
    expect(heavyChat.dbOnlyLatestMessageDate, isNotNull);

    final firstContact = store.box<ContactV2>().getAll().first;
    expect(firstContact.handles, isNotEmpty);
  });

  test('Workload 1a: Bulk sync upsert (1,000 messages + 200 attachments + 20 handles in single write tx)', () {
    var iterSeq = 0;
    final stats = _runBenchmark(
      name: '1a. Bulk sync upsert (1k msgs + 200 att + 20 handles)',
      warmup: 1,
      iterations: 5,
      detail: 'single write tx, fresh store/iter',
      body: (_, measure) {
        final dir = Directory('${rootTempDir!.path}/w1a_${iterSeq++}')..createSync(recursive: true);
        final store = _openTempStore(dir);
        try {
          final handleBox = store.box<Handle>();
          final chatBox = store.box<Chat>();
          final messageBox = store.box<Message>();
          final attachmentBox = store.box<Attachment>();

          // Pre-seed 10 existing handles + 1 chat to mirror real incremental sync upsert.
          final preHandles = [
            for (var i = 0; i < 10; i++)
              Handle(originalROWID: i + 1, address: '+155500000$i', service: 'iMessage'),
          ];
          handleBox.putMany(preHandles);
          final preChat = Chat(guid: 'iMessage;+;sync-chat-1', chatIdentifier: 'sync-chat-1', style: 43);
          chatBox.put(preChat);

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

          // Measure only the single write transaction.
          measure(() {
            store.runInTransaction(TxMode.write, () {
              // Upsert handles
              final handleKeys = incomingHandles.map((h) => h.uniqueAddressAndService).toList();
              final hq = handleBox.query(Handle_.uniqueAddressAndService.oneOf(handleKeys)).build();
              final existingHandles = {for (final h in hq.find()) h.uniqueAddressAndService: h};
              hq.close();
              for (final h in incomingHandles) {
                final existing = existingHandles[h.uniqueAddressAndService];
                if (existing != null) h.id = existing.id;
              }
              handleBox.putMany(incomingHandles);
              final handlesByRowId = {for (final h in incomingHandles) h.originalROWID!: h};

              // Upsert chat & link handles
              final cq = chatBox.query(Chat_.guid.equals('iMessage;+;sync-chat-1')).build();
              final chat = cq.findFirst()!;
              cq.close();
              chat.handles.clear();
              chat.handles.addAll(incomingHandles);
              chat.handles.applyToDb();

              // Upsert messages
              final msgGuids = incomingMessages.map((m) => m.guid!).toList();
              final mq = messageBox.query(Message_.guid.oneOf(msgGuids)).build();
              final existingMsgs = {for (final m in mq.find()) m.guid!: m};
              mq.close();
              for (final m in incomingMessages) {
                final existing = existingMsgs[m.guid!];
                if (existing != null) m.id = existing.id;
                m.chat.target = chat;
                if (m.isFromMe != true && m.handleId != null && m.handleId! > 0) {
                  m.handleRelation.target = handlesByRowId[m.handleId!];
                }
              }
              messageBox.putMany(incomingMessages);

              // Upsert attachments
              final attGuids = incomingAttachments.map((a) => a.guid!).toList();
              final aq = attachmentBox.query(Attachment_.guid.oneOf(attGuids)).build();
              final existingAtts = {for (final a in aq.find()) a.guid!: a};
              aq.close();
              for (var i = 0; i < incomingAttachments.length; i++) {
                final att = incomingAttachments[i];
                final existing = existingAtts[att.guid!];
                if (existing != null) att.id = existing.id;
                att.message.target = incomingMessages[i * 5];
              }
              attachmentBox.putMany(incomingAttachments);

              // Update chat latest message
              final latest = incomingMessages.last;
              chat.dbLatestMessage.target = latest;
              chat.dbOnlyLatestMessageDate = latest.dateCreated;
              chatBox.put(chat);
            });
          });

          expect(messageBox.count(), 1000);
          expect(attachmentBox.count(), 200);
          expect(handleBox.count(), 20);
        } finally {
          store.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      },
    );
    results.add(stats);
  });

  test('Workload 1b: Bulk sync upsert (10,000 messages in single write tx)', () {
    var iterSeq = 0;
    final stats = _runBenchmark(
      name: '1b. Bulk sync upsert (10k msgs)',
      warmup: 1,
      iterations: 5,
      detail: 'single write tx, fresh store/iter',
      body: (_, measure) {
        final dir = Directory('${rootTempDir!.path}/w1b_${iterSeq++}')..createSync(recursive: true);
        final store = _openTempStore(dir);
        try {
          final handleBox = store.box<Handle>();
          final chatBox = store.box<Chat>();
          final messageBox = store.box<Message>();

          final handles = [
            for (var i = 0; i < 20; i++)
              Handle(originalROWID: i + 1, address: '+155511100${i.toString().padLeft(2, '0')}', service: 'iMessage'),
          ];
          handleBox.putMany(handles);
          final chats = [
            for (var i = 0; i < 10; i++) Chat(guid: 'iMessage;+;bulk10k-chat-$i', chatIdentifier: 'bulk10k-$i', style: 43),
          ];
          chatBox.putMany(chats);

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

          // Measure only the single write transaction (exclude fixture allocation/store open above).
          final handlesByRowId = {for (final h in handles) h.originalROWID!: h};
          measure(() {
            store.runInTransaction(TxMode.write, () {
              final guids = incomingMessages.map((m) => m.guid!).toList();
              final mq = messageBox.query(Message_.guid.oneOf(guids)).build();
              final existingMsgs = {for (final m in mq.find()) m.guid!: m};
              mq.close();

              for (var i = 0; i < incomingMessages.length; i++) {
                final m = incomingMessages[i];
                final existing = existingMsgs[m.guid!];
                if (existing != null) m.id = existing.id;
                m.chat.target = chats[i % chats.length];
                if (m.isFromMe != true && m.handleId != null && m.handleId! > 0) {
                  m.handleRelation.target = handlesByRowId[m.handleId!];
                }
              }
              messageBox.putMany(incomingMessages);
            });
          });

          expect(messageBox.count(), 10000);
        } finally {
          store.close();
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        }
      },
    );
    results.add(stats);
  });

  test('Workload 2: Initial chat list load (active chats + latestMessage + handles + pin/date sort)', () {
    final store = mainStore!;
    late List<Chat> lastChats;
    final stats = _runBenchmark(
      name: '2. Initial chat list load',
      warmup: 5,
      iterations: 30,
      detail: '195 active chats + latestMsg + handles + sort',
      body: (_, measure) {
        measure(() {
          lastChats = store.runInTransaction(TxMode.read, () {
            final q = (store.box<Chat>().query(Chat_.dateDeleted.isNull())
                  ..order(Chat_.dbOnlyLatestMessageDate, flags: Order.descending))
                .build();
            final chats = q.find();
            q.close();

            // Hydrate dbLatestMessage.target and handles ToMany for every active chat.
            for (final chat in chats) {
              chat.dbLatestMessage.target;
              chat.handles.toList();
            }

            chats.sort((a, b) {
              final byPin = comparePinOrder(
                aPinned: a.isPinned ?? false,
                aIndex: a.pinIndex,
                bPinned: b.isPinned ?? false,
                bIndex: b.pinIndex,
              );
              if (byPin != 0) return byPin;
              final aDate = a.dbOnlyLatestMessageDate ?? DateTime.fromMillisecondsSinceEpoch(0);
              final bDate = b.dbOnlyLatestMessageDate ?? DateTime.fromMillisecondsSinceEpoch(0);
              return -aDate.compareTo(bDate);
            });
            return chats;
          });
        });
      },
    );
    expect(lastChats.length, _chatCount - _deletedChatCount);
    expect(lastChats.take(_pinnedChatCount).every((c) => c.isPinned == true), isTrue);
    expect(lastChats.first.dbLatestMessage.target, isNotNull);
    expect(lastChats.first.handles, isNotEmpty);
    results.add(stats);
  });

  test('Workload 3: Conversation pagination (50 latest messages + handleRelation + dbAttachments)', () {
    final store = mainStore!;
    final s = seed!;
    late List<Message> lastPage;
    var hydratedHandles = 0;
    var hydratedAttachments = 0;
    final stats = _runBenchmark(
      name: '3. Conversation pagination (50 msgs)',
      warmup: 5,
      iterations: 50,
      detail: '50 msgs + handleRelation + dbAttachments',
      body: (_, measure) {
        hydratedHandles = 0;
        hydratedAttachments = 0;
        measure(() {
          lastPage = store.runInTransaction(TxMode.read, () {
            final q = (store.box<Message>().query(Message_.dateDeleted.isNull() & Message_.dateCreated.notNull())
                  ..link(Message_.chat, Chat_.id.equals(s.heavyChatId))
                  ..order(Message_.dateCreated, flags: Order.descending))
                .build()
              ..limit = 50;
            final page = q.find();
            q.close();

            for (final msg in page) {
              if (msg.handleRelation.target != null) hydratedHandles++;
              hydratedAttachments += msg.dbAttachments.toList().length;
            }
            return page;
          });
        });
      },
    );
    expect(lastPage.length, 50);
    expect(hydratedHandles, greaterThan(0));
    expect(hydratedAttachments, greaterThan(0));
    // Verify descending chronological order.
    for (var i = 1; i < lastPage.length; i++) {
      expect(
        lastPage[i - 1].dateCreated!.millisecondsSinceEpoch,
        greaterThanOrEqualTo(lastPage[i].dateCreated!.millisecondsSinceEpoch),
      );
    }
    results.add(stats);
  });

  test('Workload 4: Message text search (case-insensitive contains across 25,000 messages)', () {
    final store = mainStore!;
    final s = seed!;
    late List<Message> matches;
    final stats = _runBenchmark(
      name: '4. Message text search ("meeting")',
      warmup: 5,
      iterations: 25,
      detail: '${s.expectedMeetingMatches} matches / 25k msgs',
      body: (_, measure) {
        measure(() {
          final q = (store
                  .box<Message>()
                  .query(Message_.text.contains('meeting', caseSensitive: false))
                ..order(Message_.dateCreated, flags: Order.descending))
              .build();
          matches = q.find();
          q.close();
        });
      },
    );
    expect(matches.length, s.expectedMeetingMatches);
    expect(matches, isNotEmpty);
    results.add(stats);
  });

  test('Workload 5: Chat stats aggregation (per-sender counts + attachment mimeType prefixes)', () {
    final store = mainStore!;
    final s = seed!;
    late Map<int, int> countsBySender;
    late ({int images, int videos, int audio}) mediaCounts;

    final stats = _runBenchmark(
      name: '5. Chat stats aggregation (1k-msg chat)',
      warmup: 5,
      iterations: 30,
      detail: 'per-sender + image/video/audio counts',
      body: (_, measure) {
        measure(() {
          store.runInTransaction(TxMode.read, () {
            final messageBox = store.box<Message>();
            final attachmentBox = store.box<Attachment>();

            final notReactionCondition = Message_.associatedMessageGuid.isNull() |
                Message_.associatedMessageType.isNull() |
                ReactionTypes.associatedTypes
                    .map((type) => Message_.associatedMessageType.notEquals(type))
                    .reduce((a, b) => a & b);

            final realCond = Message_.dateDeleted
                .isNull()
                .and(Message_.dateCreated.notNull())
                .and(notReactionCondition)
                .and(Message_.itemType.equals(0));

            // 1. Count messages per sender handle (0 = me, else handleRelation.targetId).
            final msgQuery = (messageBox.query(realCond)
                  ..link(Message_.chat, Chat_.id.equals(s.heavyChatId)))
                .build();
            final chatMessages = msgQuery.find();
            msgQuery.close();

            final bySender = <int, int>{};
            final attachmentMsgIds = <int>[];
            for (final m in chatMessages) {
              final key = m.isFromMe == true ? 0 : m.handleRelation.targetId;
              bySender[key] = (bySender[key] ?? 0) + 1;
              if (m.hasAttachments) {
                attachmentMsgIds.add(m.id!);
              }
            }
            countsBySender = bySender;

            // 2. Count attachments by mimeType prefix (image/, video/, audio/).
            int countPrefix(String prefix) {
              if (attachmentMsgIds.isEmpty) return 0;
              final q = (attachmentBox.query(Attachment_.mimeType.startsWith(prefix))
                    ..link(Attachment_.message, Message_.id.oneOf(attachmentMsgIds)))
                  .build();
              try {
                return q.count();
              } finally {
                q.close();
              }
            }

            mediaCounts = (
              images: countPrefix('image/'),
              videos: countPrefix('video/'),
              audio: countPrefix('audio/'),
            );
          });
        });
      },
    );

    final totalReal = countsBySender.values.reduce((a, b) => a + b);
    expect(totalReal, greaterThan(500));
    expect(countsBySender.length, greaterThanOrEqualTo(s.heavyChatHandleIds.length));
    expect(mediaCounts.images, greaterThan(0));
    expect(mediaCounts.videos, greaterThan(0));
    expect(mediaCounts.audio, greaterThan(0));
    results.add(stats);
  });

  test('Workload 6: Single incoming message write + chat latestMessage update in transaction', () {
    final store = mainStore!;
    final s = seed!;
    final messageBox = store.box<Message>();
    final chatBox = store.box<Chat>();
    final handleBox = store.box<Handle>();
    final senderRowId = s.heavyChatHandleRowIds.first;
    final insertedIds = <int>[];
    final baseIncomingTime = DateTime.utc(2026, 6, 1, 12, 0, 0);

    final stats = _runBenchmark(
      name: '6. Single incoming msg write + chat update',
      warmup: 5,
      iterations: 50,
      detail: 'lookup + put msg + update chat latest',
      body: (iter, measure) {
        final seq = iter + 100;
        final incomingDate = baseIncomingTime.add(Duration(seconds: seq));
        final incomingGuid = 'incoming-bench-$seq';

        late int id;
        measure(() {
          id = store.runInTransaction(TxMode.write, () {
            // Check for existing message by guid
            final existingQuery = messageBox.query(Message_.guid.equals(incomingGuid)).build()..limit = 1;
            final existing = existingQuery.findFirst();
            existingQuery.close();

            // Resolve sender handle by originalROWID
            final handleQuery = handleBox.query(Handle_.originalROWID.equals(senderRowId)).build()..limit = 1;
            final handle = handleQuery.findFirst();
            handleQuery.close();

            // Resolve target chat by guid
            final chatQuery = chatBox.query(Chat_.guid.equals(s.heavyChatGuid)).build()..limit = 1;
            final chat = chatQuery.findFirst()!;
            chatQuery.close();

            final message = existing ??
                Message(
                  originalROWID: 100000 + seq,
                  guid: incomingGuid,
                  handleId: senderRowId,
                  text: 'Incoming live message #$seq for benchmark',
                  dateCreated: incomingDate,
                  isFromMe: false,
                  itemType: 0,
                );
            message.chat.target = chat;
            if (handle != null) {
              message.handleRelation.target = handle;
            }
            final msgId = messageBox.put(message);

            chat.dbLatestMessage.target = message;
            chat.dbOnlyLatestMessageDate = message.dateCreated;
            chatBox.put(chat);
            return msgId;
          });
        });

        insertedIds.add(id);
      },
    );

    final updatedChat = chatBox.get(s.heavyChatId)!;
    expect(updatedChat.dbLatestMessage.target?.guid, 'incoming-bench-149');
    expect(
      updatedChat.dbOnlyLatestMessageDate?.millisecondsSinceEpoch,
      baseIncomingTime.add(const Duration(seconds: 149)).millisecondsSinceEpoch,
    );
    expect(insertedIds.length, 55);
    results.add(stats);
  });
}
