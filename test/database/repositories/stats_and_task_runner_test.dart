import 'dart:isolate';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/services/execution/task_runner.dart';
import 'package:bluebubbles/services/execution/task_runner_web.dart' show WebTaskRunner;
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  late AppDatabase db;
  late StatsRepository stats;

  setUp(() {
    db = AppDatabase.inMemory();
    stats = DriftStatsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> insertChat(String guid, {int? dateDeleted}) {
    return db.into(db.chatsTable).insert(ChatsTableCompanion.insert(guid: guid, dateDeleted: Value(dateDeleted)));
  }

  Future<int> insertHandle(String address, {String service = 'iMessage'}) {
    return db
        .into(db.handlesTable)
        .insert(
          HandlesTableCompanion.insert(
            uniqueAddressAndService: '$address/$service',
            address: address,
            service: Value(service),
          ),
        );
  }

  Future<int> insertMessage({
    required String guid,
    required int chatId,
    int? handleFk,
    bool isFromMe = false,
    int? dateCreated,
    int? dateDeleted,
    int? itemType,
    String? associatedMessageGuid,
    String? associatedMessageType,
  }) {
    return db
        .into(db.messagesTable)
        .insert(
          MessagesTableCompanion.insert(
            guid: Value(guid),
            chatId: Value(chatId),
            handleFk: Value(handleFk),
            isFromMe: Value(isFromMe),
            dateCreated: Value(dateCreated),
            dateDeleted: Value(dateDeleted),
            itemType: Value(itemType),
            associatedMessageGuid: Value(associatedMessageGuid),
            associatedMessageType: Value(associatedMessageType),
          ),
        );
  }

  Future<int> insertAttachment({
    required String guid,
    int? messageId,
    String? transferName,
    String? mimeType,
    String? uti,
    int? totalBytes,
    bool isDownloaded = false,
  }) {
    return db
        .into(db.attachmentsTable)
        .insert(
          AttachmentsTableCompanion.insert(
            guid: Value(guid),
            messageId: Value(messageId),
            transferName: Value(transferName),
            mimeType: Value(mimeType),
            uti: Value(uti),
            totalBytes: Value(totalBytes),
            isDownloaded: Value(isDownloaded),
          ),
        );
  }

  group('StatsRepository', () {
    test('getGlobalCounts returns zeros on an empty database', () async {
      final counts = await stats.getGlobalCounts();
      expect(
        counts,
        const GlobalDbCounts(
          messages: 0,
          chats: 0,
          attachments: 0,
          handles: 0,
          contacts: 0,
          images: 0,
          videos: 0,
          locations: 0,
        ),
      );
    });

    test('getGlobalCounts aggregates all tables in one query and excludes soft-deleted rows', () async {
      final chat1 = await insertChat('iMessage;-;+15550001');
      final chat2 = await insertChat('iMessage;-;+15550002');
      await insertChat('iMessage;-;deleted', dateDeleted: 1700000000000);

      final handle1 = await insertHandle('+15550001');
      await insertHandle('+15550002');

      await db
          .into(db.contactsV2Table)
          .insert(ContactsV2TableCompanion.insert(nativeContactId: 'c1', displayName: 'Alice'));

      final msg1 = await insertMessage(guid: 'm1', chatId: chat1, handleFk: handle1, dateCreated: 1700000001000);
      await insertMessage(guid: 'm2', chatId: chat2, isFromMe: true, dateCreated: 1700000002000);
      await insertMessage(guid: 'm3-deleted', chatId: chat1, dateCreated: 1700000003000, dateDeleted: 1700000004000);

      await insertAttachment(guid: 'a1', messageId: msg1, mimeType: 'image/jpeg', totalBytes: 100);
      await insertAttachment(guid: 'a2', messageId: msg1, mimeType: 'video/mp4', totalBytes: 200);
      await insertAttachment(guid: 'a3', messageId: msg1, mimeType: 'text/x-vlocation', totalBytes: 50);
      await insertAttachment(guid: 'a4', messageId: msg1, uti: 'public.vlocation', totalBytes: 50);
      await insertAttachment(guid: 'a5', messageId: msg1, mimeType: 'application/pdf', totalBytes: 300);

      final counts = await stats.getGlobalCounts();
      expect(
        counts,
        const GlobalDbCounts(
          messages: 2,
          chats: 2,
          attachments: 5,
          handles: 2,
          contacts: 1,
          images: 1,
          videos: 1,
          locations: 2,
        ),
      );
    });

    test(
      'getChatMessageCountsBySender groups by sender, excludes non-real messages, and filters date window',
      () async {
        final chat1 = await insertChat('iMessage;-;group1');
        final chat2 = await insertChat('iMessage;-;other');
        final alice = await insertHandle('+15551111');
        final bob = await insertHandle('+15552222');

        const t1 = 1700000001000;
        const t2 = 1700000002000;
        const t3 = 1700000003000;
        const t4 = 1700000004000;

        // Outgoing messages (even if handleFk is populated on one, they group into me)
        await insertMessage(guid: 'me-1', chatId: chat1, isFromMe: true, dateCreated: t1);
        await insertMessage(guid: 'me-2', chatId: chat1, isFromMe: true, handleFk: alice, dateCreated: t2);
        await insertMessage(guid: 'me-3', chatId: chat1, isFromMe: true, dateCreated: t4);

        // Incoming messages from Alice, Bob, and unattributed
        await insertMessage(guid: 'alice-1', chatId: chat1, handleFk: alice, dateCreated: t2, itemType: 0);
        await insertMessage(guid: 'alice-2', chatId: chat1, handleFk: alice, dateCreated: t3);
        await insertMessage(guid: 'bob-1', chatId: chat1, handleFk: bob, dateCreated: t3);
        await insertMessage(guid: 'anon-1', chatId: chat1, handleFk: null, dateCreated: t3);

        // Excluded rows in chat1:
        // 1. Soft-deleted
        await insertMessage(guid: 'del', chatId: chat1, handleFk: alice, dateCreated: t2, dateDeleted: t4);
        // 2. Undated
        await insertMessage(guid: 'nodate', chatId: chat1, handleFk: alice, dateCreated: null);
        // 3. Group event (itemType != 0)
        await insertMessage(guid: 'event', chatId: chat1, handleFk: alice, dateCreated: t2, itemType: 2);
        // 4. Tapback reaction & sticker
        await insertMessage(
          guid: 'react-1',
          chatId: chat1,
          handleFk: alice,
          dateCreated: t2,
          associatedMessageGuid: 'me-1',
          associatedMessageType: 'love',
        );
        await insertMessage(
          guid: 'react-2',
          chatId: chat1,
          handleFk: bob,
          dateCreated: t2,
          associatedMessageGuid: 'me-1',
          associatedMessageType: '2006',
        );
        await insertMessage(
          guid: 'sticker-1',
          chatId: chat1,
          handleFk: bob,
          dateCreated: t2,
          associatedMessageGuid: 'me-1',
          associatedMessageType: 'sticker',
        );

        // Included: iMessage app session update (associatedMessageType == '2' is NOT a reaction)
        await insertMessage(
          guid: 'app-turn',
          chatId: chat1,
          handleFk: bob,
          dateCreated: t2,
          associatedMessageGuid: 'me-1',
          associatedMessageType: '2',
        );

        // Different chat should never leak in
        await insertMessage(guid: 'other-chat', chatId: chat2, handleFk: alice, dateCreated: t2);

        final allCounts = await stats.getChatMessageCountsBySender(chat1);
        expect(allCounts, [
          const SenderMessageCount(handleFk: null, isFromMe: true, count: 3),
          SenderMessageCount(handleFk: alice, isFromMe: false, count: 2),
          SenderMessageCount(handleFk: bob, isFromMe: false, count: 2),
          const SenderMessageCount(handleFk: null, isFromMe: false, count: 1),
        ]);

        // Window [t2, t4): includes t2 and t3, excludes t1 and t4
        final windowed = await stats.getChatMessageCountsBySender(chat1, afterMs: t2, beforeMs: t4);
        expect(windowed, [
          SenderMessageCount(handleFk: alice, isFromMe: false, count: 2),
          SenderMessageCount(handleFk: bob, isFromMe: false, count: 2),
          const SenderMessageCount(handleFk: null, isFromMe: true, count: 1),
          const SenderMessageCount(handleFk: null, isFromMe: false, count: 1),
        ]);
      },
    );

    test('getChatAttachmentStats categorizes MIME types, sums bytes, and respects chat/date filters', () async {
      final chat1 = await insertChat('iMessage;-;att1');
      final chat2 = await insertChat('iMessage;-;att2');

      // Empty chat returns all zeros
      expect(
        await stats.getChatAttachmentStats(chat1),
        const MimeCategoryStats(images: 0, videos: 0, audio: 0, other: 0, totalBytes: 0),
      );

      const t1 = 1700000001000;
      const t2 = 1700000005000;
      const t3 = 1700000009000;

      final m1 = await insertMessage(guid: 'am1', chatId: chat1, dateCreated: t1);
      final m2 = await insertMessage(guid: 'am2', chatId: chat1, dateCreated: t2);
      final m3 = await insertMessage(guid: 'am3', chatId: chat1, dateCreated: t3);
      final mDeleted = await insertMessage(guid: 'am-del', chatId: chat1, dateCreated: t2, dateDeleted: t3);
      final mOther = await insertMessage(guid: 'am-other', chatId: chat2, dateCreated: t2);

      await insertAttachment(guid: 'img1', messageId: m1, mimeType: 'image/jpeg', totalBytes: 1000);
      await insertAttachment(guid: 'img2', messageId: m2, mimeType: 'IMAGE/HEIC', totalBytes: 2500);
      await insertAttachment(guid: 'vid1', messageId: m2, mimeType: 'video/quicktime', totalBytes: 10000);
      await insertAttachment(guid: 'aud1', messageId: m2, mimeType: 'audio/mp4', totalBytes: 500);
      await insertAttachment(guid: 'pdf1', messageId: m3, mimeType: 'application/pdf', totalBytes: 400);
      await insertAttachment(guid: 'nullmime', messageId: m3, mimeType: null, totalBytes: null);

      // Should be excluded: soft-deleted message & other chat
      await insertAttachment(guid: 'del-att', messageId: mDeleted, mimeType: 'image/png', totalBytes: 99999);
      await insertAttachment(guid: 'other-att', messageId: mOther, mimeType: 'video/mp4', totalBytes: 88888);

      final all = await stats.getChatAttachmentStats(chat1);
      expect(all, const MimeCategoryStats(images: 2, videos: 1, audio: 1, other: 2, totalBytes: 14400));
      expect(all.totalCount, 6);

      // Window [t2, t3): only m2 attachments
      final windowed = await stats.getChatAttachmentStats(chat1, afterMs: t2, beforeMs: t3);
      expect(windowed, const MimeCategoryStats(images: 1, videos: 1, audio: 1, other: 0, totalBytes: 13000));
    });

    test(
      'getChatHourlyActivity and getChatDailyActivity bucket real messages accurately with timezone support',
      () async {
        final chat1 = await insertChat('iMessage;-;activity');

        final day1Morning = DateTime.utc(2025, 3, 10, 9, 15).millisecondsSinceEpoch;
        final day1Morning2 = DateTime.utc(2025, 3, 10, 9, 45).millisecondsSinceEpoch;
        final day1Late = DateTime.utc(2025, 3, 10, 23, 30).millisecondsSinceEpoch;
        final day2Early = DateTime.utc(2025, 3, 11, 2, 10).millisecondsSinceEpoch;
        final day2Evening = DateTime.utc(2025, 3, 11, 18, 0).millisecondsSinceEpoch;

        await insertMessage(guid: 'h1', chatId: chat1, dateCreated: day1Morning);
        await insertMessage(guid: 'h2', chatId: chat1, dateCreated: day1Morning2);
        await insertMessage(guid: 'h3', chatId: chat1, dateCreated: day1Late);
        await insertMessage(guid: 'h4', chatId: chat1, dateCreated: day2Early);
        await insertMessage(guid: 'h5', chatId: chat1, dateCreated: day2Evening);

        // Excluded reaction and soft-deleted message at hour 9
        await insertMessage(
          guid: 'h-react',
          chatId: chat1,
          dateCreated: day1Morning,
          associatedMessageGuid: 'h1',
          associatedMessageType: 'like',
        );
        await insertMessage(guid: 'h-del', chatId: chat1, dateCreated: day1Morning, dateDeleted: day2Evening);

        final hourlyUtc = await stats.getChatHourlyActivity(chat1);
        expect(hourlyUtc, const [
          HourlyBucket(hour: 2, count: 1),
          HourlyBucket(hour: 9, count: 2),
          HourlyBucket(hour: 18, count: 1),
          HourlyBucket(hour: 23, count: 1),
        ]);

        final dailyUtc = await stats.getChatDailyActivity(chat1);
        expect(dailyUtc, [
          DailyBucket(dayEpochMs: DateTime.utc(2025, 3, 10).millisecondsSinceEpoch, count: 3),
          DailyBucket(dayEpochMs: DateTime.utc(2025, 3, 11).millisecondsSinceEpoch, count: 2),
        ]);

        // Shift by UTC-5: 2025-03-11 02:10 UTC becomes 2025-03-10 21:10 local!
        const estOffset = Duration(hours: -5);
        final hourlyEst = await stats.getChatHourlyActivity(chat1, timezoneOffset: estOffset);
        expect(hourlyEst, const [
          HourlyBucket(hour: 4, count: 2),
          HourlyBucket(hour: 13, count: 1),
          HourlyBucket(hour: 18, count: 1),
          HourlyBucket(hour: 21, count: 1),
        ]);

        final dailyEst = await stats.getChatDailyActivity(chat1, timezoneOffset: estOffset);
        expect(dailyEst, [
          DailyBucket(
            dayEpochMs: DateTime.utc(2025, 3, 10).millisecondsSinceEpoch - estOffset.inMilliseconds,
            count: 4,
          ),
          DailyBucket(
            dayEpochMs: DateTime.utc(2025, 3, 11).millisecondsSinceEpoch - estOffset.inMilliseconds,
            count: 1,
          ),
        ]);

        // Date window filter [day2Early, day2Evening): only day2Early
        final filteredDaily = await stats.getChatDailyActivity(chat1, afterMs: day2Early, beforeMs: day2Evening);
        expect(filteredDaily, [DailyBucket(dayEpochMs: DateTime.utc(2025, 3, 11).millisecondsSinceEpoch, count: 1)]);
      },
    );

    test('getStorageAttachmentCandidates filters by beforeDateMs and chatId and preserves metadata', () async {
      final chat1 = await insertChat('iMessage;-;store1');
      final chat2 = await insertChat('iMessage;-;store2');

      const tOld = 1700000001000;
      const tMid = 1700000005000;
      const tNew = 1700000010000;

      final mOld1 = await insertMessage(guid: 'sm1', chatId: chat1, dateCreated: tOld);
      final mNew1 = await insertMessage(guid: 'sm2', chatId: chat1, dateCreated: tNew);
      final mOld2 = await insertMessage(guid: 'sm3', chatId: chat2, dateCreated: tOld);

      final a1 = await insertAttachment(
        guid: 'sa1',
        messageId: mOld1,
        transferName: 'photo.jpg',
        mimeType: 'image/jpeg',
        totalBytes: 4096,
        isDownloaded: true,
      );
      final a2 = await insertAttachment(
        guid: 'sa2',
        messageId: mNew1,
        transferName: 'clip.mov',
        mimeType: 'video/quicktime',
        totalBytes: 20480,
        isDownloaded: false,
      );
      final a3 = await insertAttachment(
        guid: 'sa3',
        messageId: mOld2,
        transferName: 'note.pdf',
        mimeType: 'application/pdf',
        totalBytes: 1024,
        isDownloaded: true,
      );
      final aOrphan = await insertAttachment(
        guid: 'sa-orphan',
        messageId: null,
        transferName: 'orphan.bin',
        mimeType: null,
        totalBytes: 512,
        isDownloaded: false,
      );

      // Unfiltered returns all 4 ordered by COALESCE(date_created, 0) ASC, id ASC
      final all = await stats.getStorageAttachmentCandidates();
      expect(all.map((r) => r.id).toList(), [aOrphan, a1, a3, a2]);
      expect(
        all[1],
        StorageAttachmentRow(
          id: a1,
          guid: 'sa1',
          transferName: 'photo.jpg',
          mimeType: 'image/jpeg',
          totalBytes: 4096,
          messageDateCreated: tOld,
          chatId: chat1,
          isDownloaded: true,
        ),
      );
      expect(all[0].chatId, isNull);
      expect(all[0].messageDateCreated, isNull);

      // Filter by beforeDateMs only (strictly < tMid)
      final olderOnly = await stats.getStorageAttachmentCandidates(beforeDateMs: tMid);
      expect(olderOnly.map((r) => r.guid).toList(), ['sa1', 'sa3']);

      // Filter by chatId only
      final chat1Only = await stats.getStorageAttachmentCandidates(chatId: chat1);
      expect(chat1Only.map((r) => r.guid).toList(), ['sa1', 'sa2']);

      // Filter by both beforeDateMs and chatId
      final combined = await stats.getStorageAttachmentCandidates(beforeDateMs: tMid, chatId: chat1);
      expect(combined.map((r) => r.guid).toList(), ['sa1']);
    });
  });

  group('TaskRunner', () {
    test('createPlatformTaskRunner returns NativeTaskRunner on Dart VM', () {
      final runner = createPlatformTaskRunner();
      expect(runner, isA<NativeTaskRunner>());
      expect(runner.usesBackgroundIsolates, isTrue);
      expect(runner.driftIsolateConnectPort, isNull);
    });

    test('NativeTaskRunner dispatches to onNativeIsolate when provided and falls back to inlineWork', () async {
      final runner = NativeTaskRunner();
      var inlineCalls = 0;
      var isolateCalls = 0;

      final res1 = await runner.runHeavy<String>(
        'sync',
        () async {
          inlineCalls++;
          return 'inline';
        },
        onNativeIsolate: () async {
          isolateCalls++;
          return 'isolate';
        },
      );
      expect(res1, 'isolate');
      expect(isolateCalls, 1);
      expect(inlineCalls, 0);

      final res2 = await runner.runHeavy<String>('inline-only', () async {
        inlineCalls++;
        return 'inline';
      });
      expect(res2, 'inline');
      expect(inlineCalls, 1);

      // When isolates are explicitly disabled, falls back to inlineWork even if onNativeIsolate is supplied
      final inlineRunner = NativeTaskRunner(usesBackgroundIsolates: false);
      expect(inlineRunner.usesBackgroundIsolates, isFalse);
      final res3 = await inlineRunner.runHeavy<String>(
        'disabled-isolate',
        () async => 'inline-fallback',
        onNativeIsolate: () async => 'should-not-run',
      );
      expect(res3, 'inline-fallback');
    });

    test(
      'NativeTaskRunner stores/validates driftIsolateConnectPort, runs compute in isolate, and yields cleanly',
      () async {
        final runner = NativeTaskRunner();
        final rp = ReceivePort();
        addTearDown(rp.close);

        runner.driftIsolateConnectPort = rp.sendPort;
        expect(runner.driftIsolateConnectPort, same(rp.sendPort));
        expect(runner.sendPort, same(rp.sendPort));

        expect(() => runner.driftIsolateConnectPort = 'not-a-send-port', throwsArgumentError);

        runner.driftIsolateConnectPort = null;
        expect(runner.driftIsolateConnectPort, isNull);

        final sum = await runner.compute(() => 21 + 21);
        expect(sum, 42);

        await runner.yieldIfNeeded();
      },
    );

    test('WebTaskRunner always runs inline, ignores isolate callbacks/ports, and yields to event loop', () async {
      const runner = WebTaskRunner();
      expect(runner.usesBackgroundIsolates, isFalse);
      expect(runner.driftIsolateConnectPort, isNull);

      // Setting driftIsolateConnectPort is a safe no-op on web
      runner.driftIsolateConnectPort = 'ignored';
      expect(runner.driftIsolateConnectPort, isNull);

      var isolateCalled = false;
      final res = await runner.runHeavy<String>(
        'web-sync',
        () async => 'web-inline',
        onNativeIsolate: () async {
          isolateCalled = true;
          return 'native-isolate';
        },
      );
      expect(res, 'web-inline');
      expect(isolateCalled, isFalse);

      // compute yields and executes inline
      final computed = await runner.compute(() => 6 * 7);
      expect(computed, 42);

      // yieldIfNeeded defers past synchronous microtasks
      final order = <String>[];
      final yieldFuture = runner.yieldIfNeeded().then((_) => order.add('after-yield'));
      Future<void>.microtask(() => order.add('microtask'));
      await yieldFuture;
      expect(order, ['microtask', 'after-yield']);
    });
  });

  group('StatsRepository ChatStats projections & Database.runInTransaction', () {
    test('ChatStats projection methods match real-message filtering and aggregations', () async {
      final chatId = await insertChat('chat-stats-proj');
      final h1 = await insertHandle('+15551112222');
      final h2 = await insertHandle('+15553334444');

      // Outgoing message (read, with text & effect)
      final m1 = await db
          .into(db.messagesTable)
          .insert(
            MessagesTableCompanion.insert(
              guid: const Value('cs-m1'),
              chatId: Value(chatId),
              isFromMe: const Value(true),
              dateCreated: const Value(1000),
              dateRead: const Value(1500),
              messageText: const Value('Hello world'),
              expressiveSendStyleId: const Value('com.apple.MobileSMS.expressivesend.impact'),
              hasAttachments: const Value(true),
            ),
          );
      await db
          .into(db.attachmentsTable)
          .insert(
            AttachmentsTableCompanion.insert(
              guid: const Value('cs-a1'),
              messageId: Value(m1),
              mimeType: const Value('audio/mpeg'),
            ),
          );

      // Incoming message from h1 (edited, played audio)
      final m2 = await db
          .into(db.messagesTable)
          .insert(
            MessagesTableCompanion.insert(
              guid: const Value('cs-m2'),
              chatId: Value(chatId),
              handleFk: Value(h1),
              isFromMe: const Value(false),
              dateCreated: const Value(2000),
              dateEdited: const Value(2500),
              datePlayed: const Value(2600),
              messageText: const Value('Hi'),
              hasAttachments: const Value(true),
              messageSummaryInfoJson: const Value('[{"rp":[0]}]'),
            ),
          );
      await db
          .into(db.attachmentsTable)
          .insert(
            AttachmentsTableCompanion.insert(
              guid: const Value('cs-a2'),
              messageId: Value(m2),
              mimeType: const Value('audio/mp4'),
            ),
          );

      // Unattributed incoming message
      await insertMessage(guid: 'cs-m3', chatId: chatId, handleFk: null, isFromMe: false, dateCreated: 3000);

      // Reaction (excluded from real messages, included in raw reactions & matrix)
      await insertMessage(
        guid: 'cs-rxn',
        chatId: chatId,
        handleFk: h2,
        isFromMe: false,
        dateCreated: 3500,
        associatedMessageGuid: 'cs-m1',
        associatedMessageType: 'love',
      );

      // Group event (excluded from real messages, included in group events)
      await db
          .into(db.messagesTable)
          .insert(
            MessagesTableCompanion.insert(
              guid: const Value('cs-evt'),
              chatId: Value(chatId),
              handleFk: Value(h1),
              isFromMe: const Value(false),
              dateCreated: const Value(4000),
              itemType: const Value(2),
              groupTitle: const Value('Squad'),
            ),
          );

      expect(await stats.getRealMessageCount(chatId), 3);
      expect(await stats.getSentMessageCount(chatId), 1);
      expect(await stats.getReceivedMessageCount(chatId), 2);
      expect(await stats.getReceivedMessageCount(chatId, handleIds: [h1]), 1);
      expect(await stats.getUnattributedMessageCount(chatId), 1);
      expect(await stats.getDistinctIncomingHandleIds(chatId), [h1]);
      expect(await stats.getReadTimestamps(chatId), [1500]);
      expect(await stats.getAttachmentMessageCount(chatId), 2);
      expect(await stats.getEditedMessageCount(chatId), 1);
      expect(await stats.getUnsentMessageCount(chatId), 1);
      expect(await stats.getAttachmentMimeTypes(chatId), unorderedEquals(['audio/mpeg', 'audio/mp4']));
      expect(await stats.getExpressiveSendStyleIds(chatId), ['com.apple.MobileSMS.expressivesend.impact']);
      expect(await stats.getRecentMessageTexts(chatId, fromMe: true), ['Hello world']);
      expect(await stats.getRecentMessageTexts(chatId, fromMe: false, handleIds: [h1]), ['Hi']);
      expect(await stats.getTextCoverage(chatId), closeTo(2 / 3, 1e-9));
      expect((await stats.getRealMessageTimestamps(chatId)).map((r) => r.dateCreated), [1000, 2000, 3000]);
      expect((await stats.getMessageTextLengths(chatId)).map((r) => r.textLength), [2, 11]);
      expect((await stats.getRawReactionRows(chatId)).single.type, 'love');

      final audio = await stats.getAudioStats(chatId);
      expect(audio.sent, 1);
      expect(audio.received, 1);
      expect(audio.playedOfReceived, 1.0);

      final events = await stats.getGroupEventRows(chatId);
      expect(events.length, 1);
      expect(events.single.groupTitle, 'Squad');

      final matrix = await stats.getReactionMatrixRawData(chatId, sinceMillis: 500);
      expect(matrix.messages.length, 3);
      expect(matrix.reactions.single.targetGuid, 'cs-m1');

      expect(await stats.getFirstRealMessageMillis(chatId), 1000);
      expect(await stats.getChatStatsCacheKey(chatId), (count: 3, latestMillis: 3000));
    });

    test('registerDriftRepositories registers DatabaseTransactionRunner for Database.runInTransaction', () async {
      registerDriftRepositories(db);
      addTearDown(() async {
        await unregisterDriftRepositories(closeDb: false);
        if (GetIt.I.isRegistered<TaskRunner>()) {
          GetIt.I.unregister<TaskRunner>();
        }
      });

      final chatId = await Database.runInTransaction(() async {
        final chat = await ChatRepo.upsertChat(
          Chat(guid: 'tx-chat-1'),
        );
        return chat.id!;
      });
      expect((await ChatRepo.findById(chatId))?.guid, 'tx-chat-1');
    });
  });
}
