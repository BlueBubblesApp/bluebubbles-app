import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/backend/actions/attachment_actions.dart';
import 'package:bluebubbles/services/backend/actions/message_actions.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

const _gpBundleA = 'com.apple.messages.MSMessageExtensionBalloonPlugin:TEAM1:com.gamerdelights.gamepigeon.ext';
const _gpBundleB = 'com.apple.messages.MSMessageExtensionBalloonPlugin:TEAM2:com.gamerdelights.gamepigeon.ext';
const _otherAppBundle = 'com.apple.messages.MSMessageExtensionBalloonPlugin:OTHER:com.example.otherapp';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_msg_att_actions_test_');

    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    if (!GetIt.I.isRegistered<SettingsService>()) {
      final settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    }
    if (!GetIt.I.isRegistered<FilesystemService>()) {
      final fsSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);
    }

    await Database.init(testOverride: AppDatabase.inMemory());
  });

  tearDown(() async {
    setCapabilitiesForTesting(null);
    await Database.close();
    if (GetIt.I.isRegistered<FilesystemService>()) {
      GetIt.I.unregister<FilesystemService>();
    }
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('MessageActions.retireEarlierTurns', () {
    test('retires root and earlier GamePigeon turns across team IDs while sparing tapbacks, other apps, and later turns', () async {
      final t1 = DateTime.utc(2025, 8, 1, 10, 0);
      final t2 = DateTime.utc(2025, 8, 1, 10, 1);
      final t3 = DateTime.utc(2025, 8, 1, 10, 2);
      final t4 = DateTime.utc(2025, 8, 1, 10, 3);

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550001111', chatIdentifier: '+15550001111'));

      // Root invite (type "0") + earlier turn (different team ID) + tapback + other app + newer turn + future turn
      await MessageRepo.bulkUpsertMessages([
        Message(
          guid: 'gp-root',
          chatId: chat.id,
          balloonBundleId: _gpBundleA,
          associatedMessageType: '0',
          dateCreated: t1,
        ),
        Message(
          guid: 'gp-turn-1',
          chatId: chat.id,
          balloonBundleId: _gpBundleB,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t2,
        ),
        Message(
          guid: 'gp-tapback',
          chatId: chat.id,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: ReactionTypes.LOVE,
          dateCreated: t2,
        ),
        Message(
          guid: 'other-app-turn',
          chatId: chat.id,
          balloonBundleId: _otherAppBundle,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t2,
        ),
        Message(
          guid: 'gp-turn-3-later',
          chatId: chat.id,
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t4,
        ),
      ]);

      final turn2 = await MessageRepo.upsertMessage(
        Message(
          guid: 'gp-turn-2',
          chatId: chat.id,
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t3,
        ),
      );

      final retired = await MessageActions.retireEarlierTurns(turn2);
      expect(retired.map((m) => m.guid).toSet(), {'gp-root', 'gp-turn-1'});

      final rootAfter = await MessageRepo.findByGuid('gp-root');
      final turn1After = await MessageRepo.findByGuid('gp-turn-1');
      final tapbackAfter = await MessageRepo.findByGuid('gp-tapback');
      final otherAppAfter = await MessageRepo.findByGuid('other-app-turn');
      final turn2After = await MessageRepo.findByGuid('gp-turn-2');
      final turn3After = await MessageRepo.findByGuid('gp-turn-3-later');

      expect(rootAfter!.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(rootAfter.associatedMessageGuid, 'gp-root');
      expect(turn1After!.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(turn1After.associatedMessageGuid, 'gp-root');

      // Unaffected rows
      expect(tapbackAfter!.associatedMessageType, ReactionTypes.LOVE);
      expect(otherAppAfter!.associatedMessageType, AppSessionTypes.UPDATE);
      expect(turn2After!.associatedMessageType, AppSessionTypes.UPDATE);
      expect(turn3After!.associatedMessageType, AppSessionTypes.UPDATE);

      // Idempotent on second call — already SUPERSEDED rows are not rewritten again
      final retiredAgain = await MessageActions.retireEarlierTurns(turn2);
      expect(retiredAgain, isEmpty);
    });

    test('retires earlier poll states while leaving poll votes untouched, and ignores non-replacing messages', () async {
      final t1 = DateTime.utc(2025, 8, 2, 9, 0);
      final t2 = DateTime.utc(2025, 8, 2, 9, 1);
      final t3 = DateTime.utc(2025, 8, 2, 9, 2);

      await MessageRepo.bulkUpsertMessages([
        Message(
          guid: 'poll-root',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          dateCreated: t1,
        ),
        Message(
          guid: 'poll-vote-1',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'poll-root',
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          dateCreated: t2,
        ),
      ]);

      final pollState2 = await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-state-2',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'poll-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t3,
        ),
      );

      final retired = await MessageActions.retireEarlierTurns(pollState2);
      expect(retired.map((m) => m.guid), ['poll-root']);

      expect((await MessageRepo.findByGuid('poll-root'))!.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect((await MessageRepo.findByGuid('poll-vote-1'))!.associatedMessageType, AppSessionTypes.POLL_VOTE);

      // Non-replacing messages return empty immediately
      final vote = (await MessageRepo.findByGuid('poll-vote-1'))!;
      expect(await MessageActions.retireEarlierTurns(vote), isEmpty);
      expect(
        await MessageActions.retireEarlierTurns(Message(guid: 'plain-text', text: 'hi', dateCreated: t3)),
        isEmpty,
      );
      expect(
        await MessageActions.retireEarlierTurns(
          Message(
            guid: null,
            balloonBundleId: _gpBundleA,
            associatedMessageGuid: 'poll-root',
            associatedMessageType: AppSessionTypes.UPDATE,
            dateCreated: t3,
          ),
        ),
        isEmpty,
      );
    });
  });

  group('MessageActions.loadPollThread & loadPollThreadMessages', () {
    test('loads root, later states, and votes on all states while excluding soft-deleted and non-poll replies', () async {
      final t1 = DateTime.utc(2025, 8, 3, 10, 0);
      final t2 = DateTime.utc(2025, 8, 3, 10, 1);
      final t3 = DateTime.utc(2025, 8, 3, 10, 2);
      final t4 = DateTime.utc(2025, 8, 3, 10, 3);

      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'p-root', balloonBundleId: AppSessionTypes.pollsBalloonBundleId, dateCreated: t1),
        Message(
          guid: 'p-vote-root',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'p-root',
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          dateCreated: t2,
        ),
        Message(
          guid: 'p-state-2',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'p-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t3,
        ),
        Message(
          guid: 'p-vote-state2',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'p-state-2',
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          dateCreated: t4,
        ),
        Message(
          guid: 'p-vote-superseded',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'p-state-2',
          associatedMessageType: '4001',
          dateCreated: t4,
        ),
        Message(
          guid: 'p-vote-deleted',
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'p-state-2',
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          dateCreated: t4,
          dateDeleted: t4,
        ),
        Message(
          guid: 'non-poll-reply',
          text: 'Nice poll!',
          threadOriginatorGuid: 'p-root',
          dateCreated: t4,
        ),
      ]);

      final messages = await MessageActions.loadPollThreadMessages('p-root');
      final guids = messages.map((m) => m.guid).toList();
      expect(guids, unorderedEquals(['p-root', 'p-vote-root', 'p-state-2', 'p-vote-state2', 'p-vote-superseded']));
      expect(guids.length, guids.toSet().length); // no duplicates

      final ids = await MessageActions.loadPollThread({'rootGuid': 'p-root'});
      expect(ids, unorderedEquals(messages.map((m) => m.id!)));
    });
  });

  group('MessageActions.replaceMessageEntity & replaceMessage', () {
    test('swaps temp -> real GUID, updates delivery/read/edit/error fields, preserves sticky flags, and retires earlier app turns', () async {
      final t1 = DateTime.utc(2025, 8, 4, 10, 0);
      final t2 = DateTime.utc(2025, 8, 4, 10, 1);
      final tDelivered = DateTime.utc(2025, 8, 4, 10, 2);
      final tRead = DateTime.utc(2025, 8, 4, 10, 3);
      final tEdited = DateTime.utc(2025, 8, 4, 10, 4);

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15551112222', chatIdentifier: '+15551112222'));

      await MessageRepo.upsertMessage(
        Message(guid: 'gp-root', chatId: chat.id, balloonBundleId: _gpBundleA, dateCreated: t1),
      );

      await MessageRepo.upsertMessage(
        Message(
          guid: 'temp-abc',
          chatId: chat.id,
          text: 'Draft turn',
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t2,
          wasDeliveredQuietly: true,
          didNotifyRecipient: true,
        ),
      );

      final incoming = Message(
        guid: 'real-abc',
        text: 'Confirmed turn',
        balloonBundleId: _gpBundleA,
        associatedMessageGuid: 'gp-root',
        associatedMessageType: AppSessionTypes.UPDATE,
        dateCreated: t2,
        dateDelivered: tDelivered,
        isDelivered: true,
        dateRead: tRead,
        dateEdited: tEdited,
        wasDeliveredQuietly: false, // should NOT clear true
        didNotifyRecipient: false, // should NOT clear true
        error: 22,
        errorMessage: 'Delivery warning',
      );

      final replaced = await MessageActions.replaceMessageEntity('temp-abc', incoming);
      expect(replaced.guid, 'real-abc');
      expect(replaced.text, 'Confirmed turn');
      expect(replaced.dateDelivered?.millisecondsSinceEpoch, tDelivered.millisecondsSinceEpoch);
      expect(replaced.isDelivered, isTrue);
      expect(replaced.dateRead?.millisecondsSinceEpoch, tRead.millisecondsSinceEpoch);
      expect(replaced.dateEdited?.millisecondsSinceEpoch, tEdited.millisecondsSinceEpoch);
      expect(replaced.wasDeliveredQuietly, isTrue);
      expect(replaced.didNotifyRecipient, isTrue);
      expect(replaced.error, 22);
      expect(replaced.errorMessage, 'Delivery warning');

      expect(await MessageRepo.findByGuid('temp-abc'), isNull);
      // Outgoing turn swap also retired earlier turns of the session
      final rootAfter = await MessageRepo.findByGuid('gp-root');
      expect(rootAfter!.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(rootAfter.associatedMessageGuid, 'gp-root');
    });

    test('never downgrades a SUPERSEDED app turn back to UPDATE on stale replace', () async {
      final t1 = DateTime.utc(2025, 8, 4, 12, 0);
      await MessageRepo.upsertMessage(
        Message(
          guid: 'gp-turn-1',
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'gp-root',
          associatedMessageType: AppSessionTypes.SUPERSEDED,
          dateCreated: t1,
        ),
      );

      final staleUpdate = Message(
        guid: 'gp-turn-1',
        balloonBundleId: _gpBundleA,
        associatedMessageGuid: 'different-guid',
        associatedMessageType: AppSessionTypes.UPDATE,
        dateCreated: t1,
      );

      final result = await MessageActions.replaceMessageEntity('gp-turn-1', staleUpdate);
      expect(result.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(result.associatedMessageGuid, 'gp-root');
    });

    test('handles Send Later ScheduleUpdate.apply and ignores ScheduleUpdate.stale', () async {
      final future1 = DateTime.now().toUtc().add(const Duration(hours: 2));
      final future2 = DateTime.now().toUtc().add(const Duration(hours: 3));
      final sentTime = DateTime.now().toUtc().subtract(const Duration(minutes: 5));

      await MessageRepo.upsertMessage(
        Message(
          guid: 'sched-1',
          text: 'Scheduled v1',
          dateCreated: future1,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
        ),
      );

      // Reschedule (ScheduleUpdate.apply): date & text move
      final rescheduled = await MessageActions.replaceMessageEntity(
        'sched-1',
        Message(
          guid: 'sched-1',
          text: 'Scheduled v2',
          dateCreated: future2,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
        ),
      );
      expect(rescheduled.text, 'Scheduled v2');
      expect(rescheduled.dateCreated?.millisecondsSinceEpoch, future2.millisecondsSinceEpoch);

      // Sent (scheduleType becomes null -> ScheduleUpdate.apply)
      final sent = await MessageActions.replaceMessageEntity(
        'sched-1',
        Message(guid: 'sched-1', text: 'Scheduled v2', dateCreated: sentTime, scheduleType: null, scheduleState: null),
      );
      expect(sent.isSendLater, isFalse);
      expect(sent.dateCreated?.millisecondsSinceEpoch, sentTime.millisecondsSinceEpoch);

      // Stale Send Later copy arriving after it was sent -> ignored
      final stale = await MessageActions.replaceMessageEntity(
        'sched-1',
        Message(
          guid: 'sched-1',
          text: 'Stale scheduled text',
          dateCreated: future2,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
        ),
      );
      expect(stale.isSendLater, isFalse);
      expect(stale.text, 'Scheduled v2');
      expect(stale.dateCreated?.millisecondsSinceEpoch, sentTime.millisecondsSinceEpoch);
    });

    test('replaceMessage throws when oldGuid does not exist', () async {
      await expectLater(
        MessageActions.replaceMessage({
          'oldGuid': 'missing-guid',
          'newMessageData': {'guid': 'new-guid', 'text': 'hello'},
        }),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('MessageActions.saveMessageEntity & CRUD helpers', () {
    test('resolves chat by guid, links incoming handle by originalROWID, preserves bookmark unless explicitly updating', () async {
      final handle = await HandleRepo.upsertHandle(
        Handle(originalROWID: 42, address: '+15554443333', service: 'iMessage'),
      );
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15554443333', chatIdentifier: '+15554443333'));

      // Chat passed without local id — saveMessageEntity resolves via ChatRepo.findByGuid
      final saved = await MessageActions.saveMessageEntity(
        Message(
          guid: 'msg-save-1',
          text: 'Hello',
          isFromMe: false,
          handleId: 42,
          isBookmarked: true,
          dateCreated: DateTime.utc(2025, 8, 5, 10, 0),
        ),
        chat: Chat(guid: chat.guid, chatIdentifier: chat.chatIdentifier),
        updateIsBookmarked: true,
      );

      expect(saved.chatId, chat.id);
      expect(saved.handleFk, handle.id);
      expect(saved.isBookmarked, isTrue);

      // Re-saving with isBookmarked: false and updateIsBookmarked: false preserves bookmark and existing handle/chat/text
      final resaved = await MessageActions.saveMessageEntity(
        Message(
          guid: 'msg-save-1',
          text: null,
          isFromMe: false,
          isBookmarked: false,
          dateCreated: DateTime.utc(2025, 8, 5, 10, 0),
        ),
        updateIsBookmarked: false,
      );
      expect(resaved.id, saved.id);
      expect(resaved.text, 'Hello');
      expect(resaved.chatId, chat.id);
      expect(resaved.handleFk, handle.id);
      expect(resaved.isBookmarked, isTrue);

      // Explicit updateIsBookmarked: true clears it
      final unbookmarked = await MessageActions.saveMessageEntity(
        Message(guid: 'msg-save-1', isFromMe: false, isBookmarked: false),
        updateIsBookmarked: true,
      );
      expect(unbookmarked.isBookmarked, isFalse);
    });

    test('propagates hasReactions in both directions without falsely flagging GamePigeon turns as reactions', () async {
      final t1 = DateTime.utc(2025, 8, 5, 11, 0);
      final t2 = DateTime.utc(2025, 8, 5, 11, 1);

      // Direction 1: parent saved first, then reaction arrives
      await MessageActions.saveMessageEntity(Message(guid: 'parent-1', text: 'Hey', dateCreated: t1));
      await MessageActions.saveMessageEntity(
        Message(
          guid: 'react-1',
          associatedMessageGuid: 'parent-1',
          associatedMessageType: ReactionTypes.LIKE,
          dateCreated: t2,
        ),
      );
      expect((await MessageRepo.findByGuid('parent-1'))!.hasReactions, isTrue);

      // Direction 2: reaction saved first, then parent arrives
      await MessageActions.saveMessageEntity(
        Message(
          guid: 'react-2',
          associatedMessageGuid: 'parent-2',
          associatedMessageType: ReactionTypes.LOVE,
          dateCreated: t2,
        ),
      );
      final parent2 = await MessageActions.saveMessageEntity(Message(guid: 'parent-2', text: 'Late parent', dateCreated: t1));
      expect(parent2.hasReactions, isTrue);

      // Regression guard: a non-reaction GamePigeon turn pointing at gp-root-late must NOT mark it hasReactions=true
      await MessageActions.saveMessageEntity(
        Message(
          guid: 'gp-turn-early',
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'gp-root-late',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t2,
        ),
      );
      final gpRoot = await MessageActions.saveMessageEntity(
        Message(guid: 'gp-root-late', balloonBundleId: _gpBundleA, dateCreated: t1),
      );
      expect(gpRoot.hasReactions, isFalse);
    });

    test('deleteMessage, softDeleteMessage, getMessages, fetchAssociatedMessages, findOneEntity, and relinkMessagesToHandle', () async {
      final now = DateTime.now().toUtc();
      final twoDaysAgo = now.subtract(const Duration(days: 2));

      // Empty/old-only getMessages returns null
      await MessageRepo.upsertMessage(Message(guid: 'old-msg', text: 'Old', dateCreated: twoDaysAgo));
      expect(await MessageActions.getMessages(), isNull);

      // Recent message shows up in getMessages
      await MessageRepo.upsertMessage(Message(guid: 'recent-msg', text: 'Recent', dateCreated: now, originalROWID: 10));
      final recent = await MessageActions.getMessages();
      expect(recent?.map((m) => m.guid), ['recent-msg']);

      // Soft delete vs hard delete
      await MessageActions.softDeleteMessage({'guid': 'recent-msg'});
      expect((await MessageRepo.findByGuid('recent-msg'))!.dateDeleted, isNotNull);

      await MessageActions.deleteMessage({'guid': 'old-msg'});
      expect(await MessageRepo.findByGuid('old-msg'), isNull);

      // fetchAssociatedMessagesEntities + threadOriginator sorted by originalROWID
      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'orig-1', text: 'Thread start', originalROWID: 5, dateCreated: now),
        Message(
          guid: 'target-1',
          text: 'Reply',
          threadOriginatorGuid: 'orig-1',
          originalROWID: 20,
          dateCreated: now,
        ),
        Message(
          guid: 'tap-b',
          associatedMessageGuid: 'target-1',
          associatedMessageType: ReactionTypes.LOVE,
          originalROWID: 30,
          dateCreated: now,
        ),
        Message(
          guid: 'tap-a',
          associatedMessageGuid: 'target-1',
          associatedMessageType: ReactionTypes.LIKE,
          originalROWID: 15,
          dateCreated: now,
        ),
      ]);

      final assoc = await MessageActions.fetchAssociatedMessagesEntities(
        messageGuid: 'target-1',
        threadOriginatorGuid: 'orig-1',
      );
      expect(assoc.map((m) => m.guid), ['orig-1', 'tap-a', 'tap-b']);

      // findOneEntity by guid, by associatedMessageGuid (reactions only), and missing
      expect((await MessageActions.findOneEntity(guid: 'target-1'))?.guid, 'target-1');
      expect((await MessageActions.findOneEntity(associatedMessageGuid: 'target-1'))?.isReaction, isTrue);
      expect(await MessageActions.findOneEntity(guid: 'nonexistent'), isNull);

      // Non-reaction associated message is NOT returned by findOneEntity(associatedMessageGuid:)
      await MessageRepo.upsertMessage(
        Message(
          guid: 'app-turn-only',
          balloonBundleId: _gpBundleA,
          associatedMessageGuid: 'app-root-only',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: now,
        ),
      );
      expect(await MessageActions.findOneEntity(associatedMessageGuid: 'app-root-only'), isNull);

      // relinkMessagesToHandle relinks incoming messages only
      final h = await HandleRepo.upsertHandle(Handle(originalROWID: 99, address: '+15559990000'));
      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'in-unlinked', isFromMe: false, handleId: 99, dateCreated: now),
        Message(guid: 'out-same-rowid', isFromMe: true, handleId: 99, dateCreated: now),
      ]);
      final relinkedCount = await MessageActions.relinkMessagesToHandle({'handleId': 99, 'localHandleId': h.id!});
      expect(relinkedCount, 1);
      expect((await MessageRepo.findByGuid('in-unlinked'))!.handleFk, h.id);
      expect((await MessageRepo.findByGuid('out-same-rowid'))!.handleFk, isNull);
    });
  });

  group('AttachmentActions.adoptRekeyedGuids & moveRekeyedFiles', () {
    test('renames stale row in DB and moves attachment directory on disk when target GUID does not exist', () async {
      final stale = await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'att-old-1', transferName: 'pic.jpg', mimeType: 'image/jpeg', isDownloaded: true),
      );

      final oldDir = Directory(p.join(FilesystemSvc.attachmentsPath, 'att-old-1'))..createSync(recursive: true);
      final oldFile = File(p.join(oldDir.path, 'pic.jpg'))..writeAsStringSync('jpeg-bytes');

      final moves = await AttachmentActions.adoptRekeyedGuids([
        Attachment(guid: 'att-new-1', originalGuid: 'att-old-1', transferName: 'pic.jpg'),
      ]);

      expect(moves.length, 1);
      expect(moves.single.from, stale.directory);
      expect(moves.single.to, p.join(FilesystemSvc.attachmentsPath, 'att-new-1'));

      // DB row was rekeyed before files moved
      expect(await AttachmentRepo.findByGuid('att-old-1'), isNull);
      final rekeyed = await AttachmentRepo.findByGuid('att-new-1');
      expect(rekeyed, isNotNull);
      expect(rekeyed!.id, stale.id);

      // File still at old path until moveRekeyedFiles runs
      expect(oldFile.existsSync(), isTrue);

      AttachmentActions.moveRekeyedFiles(moves);

      expect(oldDir.existsSync(), isFalse);
      final newFile = File(p.join(FilesystemSvc.attachmentsPath, 'att-new-1', 'pic.jpg'));
      expect(newFile.existsSync(), isTrue);
      expect(newFile.readAsStringSync(), 'jpeg-bytes');
    });

    test('deduplicates when target GUID already exists, preserves metadata/messageId, and never overwrites existing destination file', () async {
      final msg = await MessageRepo.upsertMessage(Message(guid: 'm-att', text: 'img', dateCreated: DateTime.utc(2025, 8, 6)));

      // Case 1: target row exists with missing messageId/isDownloaded and NO file on disk -> merges & schedules file move
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'dup-old', messageId: msg.id, transferName: 'a.png', isDownloaded: true),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'dup-new', messageId: null, transferName: 'a.png', isDownloaded: false),
      );

      final oldFile = File(p.join(FilesystemSvc.attachmentsPath, 'dup-old', 'a.png'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('old-file-data');

      final moves = await AttachmentActions.adoptRekeyedGuids([
        Attachment(guid: 'dup-new', originalGuid: 'dup-old', transferName: 'a.png'),
      ]);

      expect(moves.length, 1);
      expect(await AttachmentRepo.findByGuid('dup-old'), isNull);
      final merged = await AttachmentRepo.findByGuid('dup-new');
      expect(merged!.messageId, msg.id);
      expect(merged.isDownloaded, isTrue);

      AttachmentActions.moveRekeyedFiles(moves);
      final movedFile = File(p.join(FilesystemSvc.attachmentsPath, 'dup-new', 'a.png'));
      expect(movedFile.existsSync(), isTrue);
      expect(movedFile.readAsStringSync(), 'old-file-data');
      expect(oldFile.existsSync(), isFalse);

      // Case 2: destination file already exists -> moveRekeyedFiles refuses to overwrite
      final src2 = File(p.join(FilesystemSvc.attachmentsPath, 'src-2', 'x.txt'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('should-not-overwrite');
      final dst2 = File(p.join(FilesystemSvc.attachmentsPath, 'dst-2', 'x.txt'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('existing-content');

      AttachmentActions.moveRekeyedFiles([(from: src2.path, to: dst2.path)]);
      expect(dst2.readAsStringSync(), 'existing-content');
      expect(src2.existsSync(), isTrue);

      // Missing source file is skipped cleanly without throwing
      AttachmentActions.moveRekeyedFiles([(from: p.join(tempDir.path, 'does-not-exist'), to: dst2.path)]);
    });

    test('returns empty moves when no rekeying needed and respects Capabilities.hasLocalFileSystem == false', () async {
      expect(
        await AttachmentActions.adoptRekeyedGuids([
          Attachment(guid: 'same-guid', originalGuid: 'same-guid'),
          Attachment(guid: 'no-orig'),
          Attachment(guid: 'unknown-new', originalGuid: 'not-in-db'),
        ]),
        isEmpty,
      );

      final src = File(p.join(tempDir.path, 'web-src.bin'))..writeAsStringSync('data');
      final dst = File(p.join(tempDir.path, 'web-dst.bin'));

      setCapabilitiesForTesting(PlatformCapabilities.web());
      AttachmentActions.moveRekeyedFiles([(from: src.path, to: dst.path)]);
      expect(src.existsSync(), isTrue);
      expect(dst.existsSync(), isFalse);
    });
  });

  group('AttachmentActions CRUD, replacement, metadata/dimensions, and queries', () {
    test('saveAttachmentAsync, bulkSaveAttachmentsAsync, findOne, findAttachmentsAsync, deleteAttachmentAsync', () async {
      final msg1 = await MessageRepo.upsertMessage(Message(guid: 'att-m1', dateCreated: DateTime.utc(2025, 8, 7)));
      final msg2 = await MessageRepo.upsertMessage(Message(guid: 'att-m2', dateCreated: DateTime.utc(2025, 8, 7)));

      final savedId = await AttachmentActions.saveAttachmentAsync({
        'attachmentData': {
          'guid': 'att-single',
          'transferName': 'report.pdf',
          'mimeType': 'application/pdf',
          'totalBytes': 4096,
        },
        'messageData': {'ROWID': msg1.id, 'guid': msg1.guid},
      });
      expect(savedId, greaterThan(0));

      final fetched = await AttachmentActions.findOne('att-single');
      expect(fetched?.messageId, msg1.id);
      expect(await AttachmentActions.findOneAttachmentAsync({'guid': 'att-single'}), savedId);

      await AttachmentActions.bulkSaveAttachmentsAsync({
        'mapData': <Map<String, dynamic>, List<Map<String, dynamic>>>{
          {'ROWID': msg2.id, 'guid': msg2.guid}: [
            {'guid': 'att-bulk-1', 'transferName': 'cat.jpg', 'mimeType': 'image/jpeg', 'totalBytes': 1000},
            {'guid': 'att-bulk-2', 'transferName': 'clip.mp4', 'mimeType': 'video/mp4', 'totalBytes': 9000},
          ],
        },
      });

      final imageIds = await AttachmentActions.findAttachmentsAsync({
        'queryDescriptor': AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.mimeType,
              operator: AttachmentQueryOperator.startsWith,
              value: 'image/',
            ),
          ],
        ).toMap(),
      });
      final bulk1 = await AttachmentActions.findOne('att-bulk-1');
      expect(imageIds, [bulk1!.id]);

      await AttachmentActions.deleteAttachmentAsync({'guid': 'att-single'});
      expect(await AttachmentActions.findOne('att-single'), isNull);
    });

    test('replaceAttachmentAsync updates GUID, merges metadata/dimensions without zeroing valid dimensions, and throws on missing oldGuid', () async {
      await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'temp-att-1',
          transferName: 'photo.heic',
          mimeType: 'image/heic',
          width: 1920,
          height: 1080,
          metadata: {'_orientation': 6},
          isDownloaded: true,
        ),
      );

      // Replacement omits dimensions (0/0) and metadata — existing non-zero dimensions and metadata are preserved
      final replacedId = await AttachmentActions.replaceAttachmentAsync({
        'oldGuid': 'temp-att-1',
        'newAttachmentData': {
          'guid': 'real-att-1',
          'transferName': 'photo.heic',
          'mimeType': 'image/heic',
          'totalBytes': 250000,
          'width': 0,
          'height': 0,
          'exif': {'Make': 'Apple'},
        },
      });

      final after = await AttachmentRepo.findById(replacedId);
      expect(after!.guid, 'real-att-1');
      expect(after.width, 1920);
      expect(after.height, 1080);
      expect(after.metadata, {'_orientation': 6});
      expect(after.exif, {'Make': 'Apple'});
      expect(after.isDownloaded, isTrue);
      expect(after.totalBytes, 250000);

      // Now update with explicit positive dimensions -> overwrites old dimensions
      await AttachmentActions.replaceAttachmentAsync({
        'oldGuid': 'real-att-1',
        'newAttachmentData': {
          'guid': 'real-att-1',
          'width': 4032,
          'height': 3024,
          'metadata': {'_orientation': 1, '_raw_width': 4032, '_raw_height': 3024},
        },
      });
      final updatedDims = await AttachmentActions.findOne('real-att-1');
      expect(updatedDims!.width, 4032);
      expect(updatedDims.height, 3024);
      expect(updatedDims.metadata?['_raw_width'], 4032);

      // Missing oldGuid throws
      await expectLater(
        AttachmentActions.replaceAttachmentAsync({
          'oldGuid': 'nonexistent-att',
          'newAttachmentData': {'guid': 'anything'},
        }),
        throwsA(isA<Exception>()),
      );
    });
  });
}
