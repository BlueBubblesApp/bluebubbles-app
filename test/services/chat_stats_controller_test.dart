import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_details/pages/chat_stats/chat_stats_controller.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_models.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_queries.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

/// Controllable [TaskRunner] that runs computations inline (no isolate spawn)
/// and lets tests pause, inspect, or inject errors into individual compute calls.
class _ControllableTaskRunner implements TaskRunner {
  int computeCalls = 0;
  Future<void> Function(int callIndex)? beforeCompute;
  Object? nextError;

  @override
  bool get usesBackgroundIsolates => false;

  @override
  Object? get driftIsolateConnectPort => null;

  @override
  set driftIsolateConnectPort(Object? port) {}

  @override
  Future<T> compute<T>(FutureOr<T> Function() computation) async {
    final idx = ++computeCalls;
    final hook = beforeCompute;
    if (hook != null) {
      await hook(idx);
    }
    final err = nextError;
    if (err != null) {
      nextError = null;
      throw err;
    }
    return await computation();
  }

  @override
  Future<void> yieldIfNeeded() => Future<void>.value();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ControllableTaskRunner taskRunner;
  late HandleService handleSvc;
  late SettingsService settingsSvc;

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    taskRunner = _ControllableTaskRunner();
    GetIt.I.registerSingleton<TaskRunner>(taskRunner);

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);
  });

  tearDown(() async {
    handleSvc.close();
    Get.reset();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  // ===========================================================================
  // 1. ChatStatsCache
  // ===========================================================================
  group('ChatStatsCache', () {
    test('hit, miss, invalidation on count/latestMillis change, timeframe isolation, and >10 eviction clear', () {
      const sampleStats = ChatStats(sourceMessageCount: 5, sourceLatestMillis: 1000);

      // Miss when empty
      expect(ChatStatsCache.get('cache-chat-a:year', (count: 5, latestMillis: 1000)), isNull);

      // Put & hit on exact key match
      ChatStatsCache.put('cache-chat-a:year', sampleStats);
      expect(identical(ChatStatsCache.get('cache-chat-a:year', (count: 5, latestMillis: 1000)), sampleStats), isTrue);

      // Separate timeframe key misses
      expect(ChatStatsCache.get('cache-chat-a:month', (count: 5, latestMillis: 1000)), isNull);

      // Count change invalidates cache
      expect(ChatStatsCache.get('cache-chat-a:year', (count: 6, latestMillis: 1000)), isNull);

      // latestMillis change invalidates cache
      expect(ChatStatsCache.get('cache-chat-a:year', (count: 5, latestMillis: 2000)), isNull);

      // Eviction bound: once > 10 entries are present, next put clears older entries
      for (var i = 0; i < 12; i++) {
        ChatStatsCache.put(
          'evict-chat-$i:year',
          ChatStats(sourceMessageCount: i, sourceLatestMillis: i * 100),
        );
      }
      expect(ChatStatsCache.get('cache-chat-a:year', (count: 5, latestMillis: 1000)), isNull);
      expect(ChatStatsCache.get('evict-chat-11:year', (count: 11, latestMillis: 1100)), isNotNull);
    });
  });

  // ===========================================================================
  // 2. ChatStatsQueries projection edge cases (against real in-memory Drift DB)
  // ===========================================================================
  group('ChatStatsQueries & ParticipantResolver edge cases', () {
    test('returns safe defaults when chat.id is null', () async {
      final unsaved = Chat(guid: 'iMessage;-;unsaved', style: 45);
      final resolver = ParticipantResolver(unsaved);

      expect(await ChatStatsQueries.timestampsByParticipant(unsaved, resolver), {kMeParticipantId: <int>[]});
      expect(await ChatStatsQueries.participantIds(unsaved, resolver), isEmpty);
      expect(await ChatStatsQueries.unattributedCount(unsaved), 0);
      expect(await ChatStatsQueries.readTimestamps(unsaved), isEmpty);
      expect(await ChatStatsQueries.totalMessages(unsaved), 0);
      expect(await ChatStatsQueries.sentCount(unsaved), 0);
      expect(await ChatStatsQueries.receivedCount(unsaved, resolver), 0);
      expect(await ChatStatsQueries.attachmentMessageCount(unsaved), 0);
      expect(await ChatStatsQueries.editedCount(unsaved, resolver), 0);
      expect(await ChatStatsQueries.reactions(unsaved, resolver), isEmpty);
      expect(await ChatStatsQueries.attachmentMimeTypes(unsaved), isEmpty);
      expect(await ChatStatsQueries.textCoverage(unsaved), 1.0);
      expect(await ChatStatsQueries.recentTexts(unsaved, resolver, fromMe: true), isEmpty);
      expect(await ChatStatsQueries.textLengthsByParticipant(unsaved, resolver), {kMeParticipantId: <int>[]});
      expect(await ChatStatsQueries.expressiveSendStyleIds(unsaved), isEmpty);
      expect(await ChatStatsQueries.unsentCount(unsaved, resolver), 0);
      expect(await ChatStatsQueries.audioStats(unsaved), (sent: 0, received: 0, playedOfReceived: null));
      expect(await ChatStatsQueries.groupEvents(unsaved, resolver), isEmpty);
      final matrix = await ChatStatsQueries.reactionMatrixData(unsaved, resolver, sinceMillis: 0);
      expect(matrix.reactionRows, isEmpty);
      expect(matrix.guidToSender, isEmpty);
      expect(await ChatStatsQueries.firstMessageMillis(unsaved), isNull);
      expect(await ChatStatsQueries.cacheKey(unsaved), (count: 0, latestMillis: 0));
    });

    test('ParticipantResolver merges iMessage/SMS handles preferring chat member handle, falls back to lowest ID for departed, and tolerates orphan IDs', () async {
      // Alice has SMS handle (lower ID) and iMessage handle (higher ID, linked to chat)
      final aliceSms = await HandleRepo.upsertHandle(Handle(address: '+15551110001', service: 'SMS'));
      final aliceIm = await HandleRepo.upsertHandle(Handle(address: '+15551110001', service: 'iMessage'));

      // Bob departed the chat (neither handle is in chat.handles); lower ID must win
      final bobSms = await HandleRepo.upsertHandle(Handle(address: '+15552220002', service: 'SMS'));
      final bobIm = await HandleRepo.upsertHandle(Handle(address: '+15552220002', service: 'iMessage'));

      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;+;resolve-test', style: 43, handles: [aliceIm]),
        syncHandles: true,
      );

      final resolver = ParticipantResolver(chat);
      await resolver.resolve([aliceSms.id!, aliceIm.id!, bobIm.id!, 999999]);

      // Alice: linked chat member (aliceIm) beats lower-ID non-member (aliceSms)
      expect(resolver.participantOf(aliceSms.id!), aliceIm.id!);
      expect(resolver.participantOf(aliceIm.id!), aliceIm.id!);
      expect(resolver.handlesOf(aliceIm.id!).toSet(), {aliceSms.id!, aliceIm.id!});

      // Bob (departed): lowest ID across same address (bobSms) wins
      expect(resolver.participantOf(bobIm.id!), bobSms.id!);
      expect(resolver.handlesOf(bobSms.id!).toSet(), {bobSms.id!, bobIm.id!});

      // Orphan/deleted handle ID stands for itself
      expect(resolver.participantOf(999999), 999999);
      expect(await resolver.handlesOfAsync(999999), [999999]);
    });

    test('audioStats, groupEvents, editedCount, unsentCount, textCoverage, reactionMatrixData, and time-window boundaries', () async {
      final aliceSms = await HandleRepo.upsertHandle(Handle(address: '+15553330001', service: 'SMS'));
      final aliceIm = await HandleRepo.upsertHandle(Handle(address: '+15553330001', service: 'iMessage'));
      final bob = await HandleRepo.upsertHandle(Handle(address: '+15553330002', service: 'iMessage'));

      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;+;queries-edge', style: 43, handles: [aliceIm, bob]),
        syncHandles: true,
      );
      final resolver = ParticipantResolver(chat);

      final t1 = DateTime.utc(2025, 8, 1, 10, 0);
      final t2 = DateTime.utc(2025, 8, 2, 10, 0); // exact window boundary
      final t3 = DateTime.utc(2025, 8, 3, 10, 0);
      final t4 = DateTime.utc(2025, 8, 4, 10, 0);
      final t5 = DateTime.utc(2025, 8, 5, 10, 0);

      // 1. Real messages across handles (Alice via SMS and iMessage, Bob, me, unattributed)
      final mMe1 = await MessageRepo.upsertMessage(
        Message(
          guid: 'q-me-1',
          chatId: chat.id,
          text: 'Hello',
          isFromMe: true,
          dateCreated: t1,
          dateRead: t1.add(const Duration(minutes: 1)),
          dateEdited: t1.add(const Duration(minutes: 2)), // edited, NOT unsent
          expressiveSendStyleId: 'com.apple.messages.effect.CKConfettiEffect',
        ),
      );
      final mMeUnsent = await MessageRepo.upsertMessage(
        Message(
          guid: 'q-me-unsent',
          chatId: chat.id,
          text: null, // tests textCoverage
          isFromMe: true,
          dateCreated: t2, // exact boundary
          dateEdited: t2.add(const Duration(seconds: 30)),
          hasAttachments: true,
          messageSummaryInfo: [
            MessageSummaryInfo(retractedParts: [0], editedContent: const {}, originalTextRange: const {}, editedParts: const []),
          ],
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'aud-sent', messageId: mMeUnsent.id, mimeType: 'audio/mp4', transferName: 'voice1.m4a'),
      );

      final mAliceSms = await MessageRepo.upsertMessage(
        Message(
          guid: 'q-alice-sms',
          chatId: chat.id,
          text: 'From Alice SMS (edited)',
          isFromMe: false,
          handleFk: aliceSms.id,
          dateCreated: t2, // exact boundary
          dateEdited: t2.add(const Duration(minutes: 1)),
          hasAttachments: true,
          datePlayed: t2.add(const Duration(minutes: 5)), // played audio
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'aud-recv-1', messageId: mAliceSms.id, mimeType: 'audio/caf', transferName: 'v1.caf'),
      );

      final mAliceIm = await MessageRepo.upsertMessage(
        Message(
          guid: 'q-alice-im',
          chatId: chat.id,
          text: 'Alice iMessage unsent',
          isFromMe: false,
          handleFk: aliceIm.id,
          dateCreated: t3,
          dateEdited: t3.add(const Duration(seconds: 10)),
          hasAttachments: true,
          messageSummaryInfo: [
            MessageSummaryInfo(retractedParts: [0], editedContent: const {}, originalTextRange: const {}, editedParts: const []),
          ],
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'aud-recv-2', messageId: mAliceIm.id, mimeType: 'audio/mpeg', transferName: 'v2.mp3'),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'img-non-aud', messageId: mAliceIm.id, mimeType: 'image/jpeg', transferName: 'p.jpg'),
      );

      await MessageRepo.upsertMessage(
        Message(
          guid: 'q-bob',
          chatId: chat.id,
          text: 'Bob text',
          isFromMe: false,
          handleFk: bob.id,
          dateCreated: t4,
        ),
      );

      // Unattributed incoming real message (handleFk == null)
      await MessageRepo.upsertMessage(
        Message(guid: 'q-unattr', chatId: chat.id, text: 'Mystery', isFromMe: false, handleFk: null, dateCreated: t4),
      );

      // Soft-deleted message + audio attachment (must be excluded everywhere)
      final mDeleted = await MessageRepo.upsertMessage(
        Message(
          guid: 'q-deleted',
          chatId: chat.id,
          text: 'Deleted',
          isFromMe: false,
          handleFk: bob.id,
          dateCreated: t5,
          dateDeleted: t5,
          hasAttachments: true,
          datePlayed: t5,
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'aud-del', messageId: mDeleted.id, mimeType: 'audio/mp4', transferName: 'del.m4a'),
      );

      // 2. Group events (itemType != 0, ascending order)
      await MessageRepo.upsertMessage(
        Message(
          guid: 'ge-name',
          chatId: chat.id,
          itemType: 2,
          groupActionType: 0,
          groupTitle: 'Squad',
          isFromMe: true,
          dateCreated: t3,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'ge-add',
          chatId: chat.id,
          itemType: 1,
          groupActionType: 0,
          isFromMe: false,
          handleFk: aliceSms.id,
          dateCreated: t1,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'ge-photo-unattr',
          chatId: chat.id,
          itemType: 3,
          groupActionType: 1,
          isFromMe: false,
          handleFk: null,
          dateCreated: t4,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(guid: 'ge-deleted', chatId: chat.id, itemType: 2, dateCreated: t5, dateDeleted: t5),
      );

      // 3. Reactions at boundary (== t2) and strictly after (> t2)
      await MessageRepo.upsertMessage(
        Message(
          guid: 'rx-at-boundary',
          chatId: chat.id,
          associatedMessageGuid: mMe1.guid,
          associatedMessageType: 'love',
          isFromMe: false,
          handleFk: aliceSms.id,
          dateCreated: t2, // exact sinceMillis -> EXCLUDED by reactionMatrixData's strict `>`
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'rx-after',
          chatId: chat.id,
          associatedMessageGuid: mAliceIm.guid,
          associatedMessageType: 'like',
          isFromMe: true,
          dateCreated: t3,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'rx-deleted',
          chatId: chat.id,
          associatedMessageGuid: mAliceIm.guid,
          associatedMessageType: 'laugh',
          isFromMe: false,
          handleFk: bob.id,
          dateCreated: t4,
          dateDeleted: t4,
        ),
      );

      // Verify audioStats: 1 sent audio, 2 received audio, 1 played -> ratio 0.5
      final audio = await ChatStatsQueries.audioStats(chat);
      expect(audio.sent, 1);
      expect(audio.received, 2);
      expect(audio.playedOfReceived, closeTo(0.5, 0.0001));

      // Verify groupEvents: 3 events ascending by date, merged handle & unattributed sender
      final events = await ChatStatsQueries.groupEvents(chat, resolver);
      expect(events.length, 3);
      expect(events.map((e) => e.itemType).toList(), [1, 2, 3]);
      expect(events[0].senderId, aliceIm.id!); // merged from aliceSms
      expect(events[1].senderId, kMeParticipantId);
      expect(events[1].groupTitle, 'Squad');
      expect(events[2].senderId, kUnattributedParticipantId);

      // Verify editedCount & unsentCount (including merged-handle participant scoping!)
      expect(await ChatStatsQueries.editedCount(chat, resolver), 4);
      expect(await ChatStatsQueries.editedCount(chat, resolver, fromMe: true), 2);
      expect(await ChatStatsQueries.editedCount(chat, resolver, fromMe: false, participantId: aliceIm.id!), 2);
      expect(await ChatStatsQueries.editedCount(chat, resolver, fromMe: false, participantId: bob.id!), 0);

      expect(await ChatStatsQueries.unsentCount(chat, resolver), 2);
      expect(await ChatStatsQueries.unsentCount(chat, resolver, fromMe: true), 1);
      expect(await ChatStatsQueries.unsentCount(chat, resolver, fromMe: false, participantId: aliceIm.id!), 1);
      expect(await ChatStatsQueries.unsentCount(chat, resolver, fromMe: false, participantId: bob.id!), 0);

      // Verify textCoverage: 6 real messages total (mMe1, mMeUnsent, mAliceSms, mAliceIm, q-bob, q-unattr), 5 with text
      expect(await ChatStatsQueries.textCoverage(chat), closeTo(5 / 6, 0.0001));

      // Verify time-window inclusive `>=` boundary at t2
      final boundaryTs = await ChatStatsQueries.timestampsByParticipant(
        chat,
        resolver,
        sinceMillis: t2.millisecondsSinceEpoch,
      );
      expect(boundaryTs[kMeParticipantId], [t2.millisecondsSinceEpoch]); // mMe1 (t1) excluded, mMeUnsent (t2) included
      expect(boundaryTs[aliceIm.id!], [t2.millisecondsSinceEpoch, t3.millisecondsSinceEpoch]); // merged!
      expect(boundaryTs[bob.id!], [t4.millisecondsSinceEpoch]);

      // Verify textLengthsByParticipant orders newest-first and honors limitPerParticipant per participant
      final limitedLengths = await ChatStatsQueries.textLengthsByParticipant(
        chat,
        resolver,
        limitPerParticipant: 1,
      );
      expect(limitedLengths[aliceIm.id!], ['Alice iMessage unsent'.length]); // t3 newest beats t2
      expect(limitedLengths[kMeParticipantId], ['Hello'.length]); // mMeUnsent has null text

      // Verify reactionMatrixData strict `>` boundary at t2 (excludes t2 message & t2 reaction, includes t3 & t4)
      final matrixData = await ChatStatsQueries.reactionMatrixData(
        chat,
        resolver,
        sinceMillis: t2.millisecondsSinceEpoch,
      );
      expect(matrixData.guidToSender.keys.toSet(), {'q-alice-im', 'q-bob', 'q-unattr'});
      expect(matrixData.guidToSender['q-unattr'], kUnattributedParticipantId);
      expect(matrixData.reactionRows.length, 1);
      expect(matrixData.reactionRows.single.targetGuid, 'q-alice-im');
      expect(matrixData.reactionRows.single.reactorId, kMeParticipantId);

      // Verify cacheKey counts real messages only (6) and latestMillis == t4 (ignoring deleted/group/reaction at t5)
      final keyBefore = await ChatStatsQueries.cacheKey(chat);
      expect(keyBefore, (count: 6, latestMillis: t4.millisecondsSinceEpoch));

      // Adding a reaction does NOT change cacheKey
      await MessageRepo.upsertMessage(
        Message(
          guid: 'rx-extra',
          chatId: chat.id,
          associatedMessageGuid: 'q-bob',
          associatedMessageType: 'love',
          isFromMe: true,
          dateCreated: t5,
        ),
      );
      expect(await ChatStatsQueries.cacheKey(chat), keyBefore);

      // Adding a real message DOES change cacheKey
      await MessageRepo.upsertMessage(
        Message(guid: 'q-new-real', chatId: chat.id, text: 'Fresh', isFromMe: true, dateCreated: t5),
      );
      expect(await ChatStatsQueries.cacheKey(chat), (count: 7, latestMillis: t5.millisecondsSinceEpoch));
    });
  });

  // ===========================================================================
  // 3. ChatStatsController lifecycle, timeframes, group attribution, concurrency, disposal
  // ===========================================================================
  group('ChatStatsController', () {
    test('empty chat handles init, all sections, groupEvents, reactionMatrix, and activityForParticipant cleanly', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;empty-stats', style: 45));
      final ctrl = ChatStatsController(chat);

      await ctrl.init();
      expect(ctrl.tier, StatsDetailTier.small);
      expect(ctrl.participants.keys, [kMeParticipantId]);
      expect(ctrl.participants[kMeParticipantId]!.displayName, 'You');

      await ctrl.ensureSection(StatsStage.computingOverview);
      await ctrl.ensureSection(StatsStage.computingActivity);
      await ctrl.ensureSection(StatsStage.computingEngagement);
      await ctrl.ensureSection(StatsStage.computingContent);

      expect(ctrl.error.value, isNull);
      expect(ctrl.progress.value, ChatStatsProgress.idle);
      expect(ctrl.hasAnalyzedContent, isTrue);
      expect(ctrl.stats.value!.overview!.total, 0);
      expect(ctrl.stats.value!.overview!.firstTrackedMessageMillis, isNull);
      expect(ctrl.stats.value!.activity!.busiestDayCount, 0);
      expect(ctrl.stats.value!.engagement!.readReceiptCoverage, 0.0);
      expect(ctrl.stats.value!.engagement!.leftOnReadCount, isNull);
      expect(ctrl.stats.value!.content!.textCoverage, 1.0);
      expect(ctrl.stats.value!.content!.correctionRateMine, isNull);
      expect(ctrl.stats.value!.content!.correctionRateTheirs, isNull);
      expect(await ctrl.loadGroupEvents(), isEmpty);

      await ctrl.computeReactionMatrixFor(months: 6);
      expect(ctrl.reactionMatrix.value!.total, 0);

      final myActivity = await ctrl.activityForParticipant(kMeParticipantId);
      expect(myActivity.busiestDayCount, 0);

      ctrl.onClose();
    });

    test('1:1 DM lifecycle: init, timeframe switching preserves firstTrackedMessageMillis, bucketSize does not recompute, read receipts computed', () async {
      final friend = await HandleRepo.upsertHandle(Handle(address: '+15550101010', service: 'iMessage'));
      final contact = await ContactRepo.upsertContact(
        ContactV2(nativeContactId: 'dm-c1', displayName: 'Jordan Lee', addresses: ['+15550101010']),
      );
      await ContactRepo.replaceHandleLinks(contact.id, [friend.id!]);
      final hydratedFriend = (await HandleRepo.findById(friend.id!, hydrateContacts: true))!;

      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15550101010', style: 45, handles: [hydratedFriend]),
        syncHandles: true,
      );

      final now = DateTime.now().toUtc();
      final veryOld = now.subtract(const Duration(days: 420)); // outside 1Y, inside All
      final lastMonth = now.subtract(const Duration(days: 20)); // inside 1M & 1Y, outside 1W
      final yesterday = now.subtract(const Duration(days: 1)); // inside 1W, 1M, 1Y

      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'dm-old', chatId: chat.id, text: 'Way back', isFromMe: true, dateCreated: veryOld, dateRead: veryOld.add(const Duration(minutes: 2))),
        Message(guid: 'dm-m1', chatId: chat.id, text: 'Last month', isFromMe: true, dateCreated: lastMonth, dateRead: lastMonth.add(const Duration(minutes: 3))),
        Message(guid: 'dm-m2', chatId: chat.id, text: 'Reply last month', isFromMe: false, handleFk: friend.id, dateCreated: lastMonth.add(const Duration(minutes: 5))),
        Message(guid: 'dm-y1', chatId: chat.id, text: 'Yesterday', isFromMe: true, dateCreated: yesterday, dateRead: yesterday.add(const Duration(minutes: 1))),
        Message(guid: 'dm-y2', chatId: chat.id, text: 'Hey!', isFromMe: false, handleFk: friend.id, dateCreated: yesterday.add(const Duration(minutes: 2))),
      ]);

      final ctrl = ChatStatsController(chat);
      await ctrl.init();

      expect(ctrl.isGroup, isFalse);
      expect(ctrl.participants[friend.id!]?.displayName, 'Jordan Lee');

      // Wait for small-tier eager activity compute to finish, then load Overview + Engagement
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await ctrl.ensureSection(StatsStage.computingOverview);
      await ctrl.ensureSection(StatsStage.computingEngagement);

      // Default timeframe is 1Y -> excludes dm-old from totals, but firstTrackedMessageMillis STILL equals veryOld!
      expect(ctrl.timeframe.value, StatsTimeframe.year);
      expect(ctrl.stats.value!.overview!.total, 4);
      expect(ctrl.stats.value!.overview!.firstTrackedMessageMillis, veryOld.millisecondsSinceEpoch);
      // 1:1 DM has 100% read receipt coverage (2/2 outgoing in 1Y have dateRead)
      expect(ctrl.stats.value!.engagement!.readReceiptCoverage, closeTo(1.0, 0.0001));
      // Content was never opened -> remains null
      expect(ctrl.stats.value!.content, isNull);

      // Re-calling ensureSection without force is a no-op
      final callsBeforeNoOp = taskRunner.computeCalls;
      await ctrl.ensureSection(StatsStage.computingOverview);
      expect(taskRunner.computeCalls, callsBeforeNoOp);

      // Changing bucketSize is UI-only and must NOT trigger any recompute
      ctrl.bucketSize.value = StatsBucketSize.week;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(taskRunner.computeCalls, callsBeforeNoOp);

      // Switching timeframe to All includes dm-old (5 total) and does NOT compute untouched Content section
      await ctrl.setTimeframe(StatsTimeframe.all);
      expect(ctrl.stats.value!.overview!.total, 5);
      expect(ctrl.stats.value!.activity, isNotNull);
      expect(ctrl.stats.value!.engagement, isNotNull);
      expect(ctrl.stats.value!.content, isNull);

      // Switching to Week only includes yesterday's 2 messages; firstTrackedMessageMillis still equals veryOld!
      await ctrl.setTimeframe(StatsTimeframe.week);
      expect(ctrl.stats.value!.overview!.total, 2);
      expect(ctrl.stats.value!.overview!.firstTrackedMessageMillis, veryOld.millisecondsSinceEpoch);

      // Setting the same timeframe again is a no-op
      final callsBeforeSameTf = taskRunner.computeCalls;
      await ctrl.setTimeframe(StatsTimeframe.week);
      expect(taskRunner.computeCalls, callsBeforeSameTf);

      ctrl.onClose();
    });

    test('group chat multi-sender attribution, comparisonParticipantId switching & caching, and reaction matrix', () async {
      final aliceSms = await HandleRepo.upsertHandle(Handle(address: '+15557000001', service: 'SMS'));
      final aliceIm = await HandleRepo.upsertHandle(Handle(address: '+15557000001', service: 'iMessage'));
      final bob = await HandleRepo.upsertHandle(Handle(address: '+15557000002', service: 'iMessage'));
      final departed = await HandleRepo.upsertHandle(Handle(address: '+15557000003', service: 'iMessage'));

      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;+;group-stats-ctrl', style: 43, handles: [aliceIm, bob]),
        syncHandles: true,
      );

      final now = DateTime.now().toUtc();
      final t1 = now.subtract(const Duration(days: 5));
      final t2 = now.subtract(const Duration(days: 4));
      final t3 = now.subtract(const Duration(days: 3));
      final t4 = now.subtract(const Duration(days: 2));
      final t5 = now.subtract(const Duration(days: 1));

      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'g-me-1', chatId: chat.id, text: 'espresso coffee morning', isFromMe: true, dateCreated: t1),
        Message(guid: 'g-alice-1', chatId: chat.id, text: 'matcha latte', isFromMe: false, handleFk: aliceSms.id, dateCreated: t2),
        Message(guid: 'g-alice-2', chatId: chat.id, text: 'matcha tea', isFromMe: false, handleFk: aliceIm.id, dateCreated: t3, dateEdited: t3.add(const Duration(seconds: 5))),
        Message(guid: 'g-bob-1', chatId: chat.id, text: 'pizza pasta', isFromMe: false, handleFk: bob.id, dateCreated: t4),
        Message(guid: 'g-dep-1', chatId: chat.id, text: 'bye everyone', isFromMe: false, handleFk: departed.id, dateCreated: t4.add(const Duration(minutes: 5))),
        Message(guid: 'g-unattr', chatId: chat.id, text: 'unknown sender', isFromMe: false, handleFk: null, dateCreated: t5),
        // Reactions for matrix + content
        Message(guid: 'g-rx-1', chatId: chat.id, associatedMessageGuid: 'g-me-1', associatedMessageType: 'love', isFromMe: false, handleFk: aliceSms.id, dateCreated: t2.add(const Duration(minutes: 1))),
        Message(guid: 'g-rx-2', chatId: chat.id, associatedMessageGuid: 'g-bob-1', associatedMessageType: 'like', isFromMe: true, dateCreated: t4.add(const Duration(minutes: 1))),
        // Group event
        Message(guid: 'g-ev-1', chatId: chat.id, itemType: 2, groupTitle: 'Coffee Club', isFromMe: true, dateCreated: t1),
      ]);

      final ctrl = ChatStatsController(chat);
      await ctrl.init();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ctrl.isGroup, isTrue);
      // Merged Alice (aliceIm), Bob, Departed, and You are all resolved
      expect(ctrl.participants.keys.toSet(), {kMeParticipantId, aliceIm.id!, bob.id!, departed.id!});

      await ctrl.ensureSection(StatsStage.computingOverview);
      await ctrl.ensureSection(StatsStage.computingEngagement);
      await ctrl.ensureSection(StatsStage.computingContent);

      final overview = ctrl.stats.value!.overview!;
      expect(overview.total, 5); // unattributed excluded from byParticipant timestamps, tracked separately
      expect(overview.unattributedCount, 1);
      // Alice's SMS + iMessage messages merged into count 2 under aliceIm.id!
      final aliceEntry = overview.leaderboard.firstWhere((e) => e.participantId == aliceIm.id!);
      expect(aliceEntry.count, 2);

      // Group engagement suppresses readReceiptCoverage & leftOnReadCount
      expect(ctrl.stats.value!.engagement!.readReceiptCoverage, isNull);
      expect(ctrl.stats.value!.engagement!.leftOnReadCount, isNull);

      // Whole-group Content includes Alice's love reaction and all 4 incoming messages (plus unattributed)
      expect(ctrl.stats.value!.content!.reactionsReceivedByType['love'], 1);
      expect(ctrl.stats.value!.content!.editedCountTheirs, 1);

      // Switch comparison target to Bob -> Alice's reaction & edit are filtered out
      await ctrl.setComparisonParticipant(bob.id!);
      expect(ctrl.stats.value!.content!.reactionsReceivedByType['love'], 0);
      expect(ctrl.stats.value!.content!.editedCountTheirs, 0);
      expect(ctrl.stats.value!.content!.receivedCountTheirs, 1);

      // Switch to Alice -> sees both of Alice's merged messages, her edit, and her love reaction
      await ctrl.setComparisonParticipant(aliceIm.id!);
      expect(ctrl.stats.value!.content!.receivedCountTheirs, 2);
      expect(ctrl.stats.value!.content!.editedCountTheirs, 1);
      expect(ctrl.stats.value!.content!.reactionsReceivedByType['love'], 1);

      // Switching back to Bob hits per-target cache (_contentByComparison) — note force:true in
      // setComparisonParticipant bypasses _contentByComparison, so compute still completes cleanly.
      await ctrl.setComparisonParticipant(bob.id!);
      expect(ctrl.stats.value!.content!.receivedCountTheirs, 1);

      // Group events & reaction matrix
      final events = await ctrl.loadGroupEvents();
      expect(events.length, 1);
      expect(events.single.groupTitle, 'Coffee Club');

      await ctrl.computeReactionMatrixFor(months: 6);
      final matrix = ctrl.reactionMatrix.value!;
      expect(matrix.total, 2);
      final meIdx = matrix.participantIds.indexOf(kMeParticipantId);
      final aliceIdx = matrix.participantIds.indexOf(aliceIm.id!);
      final bobIdx = matrix.participantIds.indexOf(bob.id!);
      expect(matrix.matrix[aliceIdx][meIdx], 1); // Alice loved me
      expect(matrix.matrix[meIdx][bobIdx], 1); // Me liked Bob

      // activityForParticipant returns isolated activity for Alice (2 messages)
      final aliceActivity = await ctrl.activityForParticipant(aliceIm.id!);
      expect(aliceActivity.byDay.values.fold<int>(0, (a, b) => a + b), 2);

      ctrl.onClose();
    });

    test('concurrent ensureSection deduplicates same stage, merges different stages without clobbering, and recovers after compute error', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;concurrency', style: 45));
      final now = DateTime.now().toUtc();
      await MessageRepo.upsertMessage(
        Message(guid: 'conc-1', chatId: chat.id, text: 'hello', isFromMe: true, dateCreated: now.subtract(const Duration(hours: 2))),
      );

      final ctrl = ChatStatsController(chat);
      await ctrl.init();
      // Let eager small-tier activity complete first, then reset stats for deterministic concurrency check
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ChatStatsCache.clear();
      ctrl.stats.value = null;

      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      final reached = <int>[];
      taskRunner.computeCalls = 0;
      taskRunner.beforeCompute = (callIndex) async {
        reached.add(callIndex);
        if (callIndex == 1) await gate1.future;
        if (callIndex == 2) await gate2.future;
      };

      // Launch two concurrent Overview calls (same stage -> second must dedupe) AND one Activity call (different stage)
      final overview1 = ctrl.ensureSection(StatsStage.computingOverview);
      final overview2 = ctrl.ensureSection(StatsStage.computingOverview);
      final activity1 = ctrl.ensureSection(StatsStage.computingActivity);

      // Let both distinct stages reach beforeCompute (Activity arrives first because Overview runs DB queries first)
      for (var i = 0; i < 20 && reached.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(taskRunner.computeCalls, 2); // 1 for Activity, 1 for Overview (duplicate Overview deduped)

      // Release Activity (call 1) first, then Overview (call 2) — Overview must NOT clobber Activity!
      gate1.complete();
      await activity1;
      expect(ctrl.stats.value?.activity, isNotNull);
      expect(ctrl.stats.value?.overview, isNull);

      gate2.complete();
      await Future.wait([overview1, overview2]);
      expect(ctrl.stats.value?.overview, isNotNull);
      expect(ctrl.stats.value?.activity, isNotNull);

      // Error handling: compute throws -> sets error, resets progress to idle, clears _inFlight so retry succeeds
      taskRunner.beforeCompute = null;
      taskRunner.nextError = StateError('boom');
      await ctrl.ensureSection(StatsStage.computingEngagement);
      expect(ctrl.error.value, 'Could not load these stats.');
      expect(ctrl.progress.value, ChatStatsProgress.idle);
      expect(ctrl.stats.value?.engagement, isNull);

      // Retry succeeds and clears error
      await ctrl.ensureSection(StatsStage.computingEngagement);
      expect(ctrl.error.value, isNull);
      expect(ctrl.stats.value?.engagement, isNotNull);

      ctrl.onClose();
    });

    test('disposal (onClose) mid-compute clears _byParticipant and settles without uncaught exception', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;dispose-mid', style: 45));
      await MessageRepo.upsertMessage(
        Message(guid: 'disp-1', chatId: chat.id, text: 'hi', isFromMe: true, dateCreated: DateTime.now().toUtc()),
      );

      final ctrl = ChatStatsController(chat);
      final gate = Completer<void>();
      taskRunner.beforeCompute = (_) => gate.future;

      // Kick off Overview compute and pause inside TaskRunner.compute
      final inFlight = ctrl.ensureSection(StatsStage.computingOverview);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(taskRunner.computeCalls, 1);

      // Dispose controller mid-compute
      ctrl.onClose();

      // Release compute gate -> must settle cleanly without throwing an unhandled error
      gate.complete();
      await inFlight;
      expect(ctrl.progress.value, ChatStatsProgress.idle);
    });
  });
}
