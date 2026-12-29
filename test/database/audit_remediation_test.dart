import 'dart:io';
import 'dart:isolate';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/migration/objectbox_to_drift_migrator.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_worker.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/helpers/types/extensions/extensions.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/media/media_store.dart';
import 'package:bluebubbles/services/media/media_store_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _DualTestHarness {
  final String name;
  final ChatRepository chats;
  final MessageRepository messages;
  final AttachmentRepository attachments;
  final HandleRepository handles;
  final ContactRepository contacts;
  final StatsRepository stats;
  final Future<void> Function() dispose;

  const _DualTestHarness({
    required this.name,
    required this.chats,
    required this.messages,
    required this.attachments,
    required this.handles,
    required this.contacts,
    required this.stats,
    required this.dispose,
  });
}

Future<_DualTestHarness> _openDrift() async {
  final db = AppDatabase.inMemory();
  return _DualTestHarness(
    name: 'Drift',
    chats: DriftChatRepository(db),
    messages: DriftMessageRepository(db),
    attachments: DriftAttachmentRepository(db),
    handles: DriftHandleRepository(db),
    contacts: DriftContactRepository(db),
    stats: DriftStatsRepository(db),
    dispose: db.close,
  );
}

Future<_DualTestHarness> _openObjectBox() async {
  final dir = Directory.systemTemp.createTempSync('bb_audit_remediation_obx_');
  final store = await obx.openStore(directory: dir.path, maxDBSizeInKB: 64 * 1024);
  return _DualTestHarness(
    name: 'ObjectBox',
    chats: ObjectBoxChatRepository(store),
    messages: ObjectBoxMessageRepository(store),
    attachments: ObjectBoxAttachmentRepository(store),
    handles: ObjectBoxHandleRepository(store),
    contacts: ObjectBoxContactRepository(store),
    stats: ObjectBoxStatsRepository(store),
    dispose: () async {
      if (!store.isClosed()) store.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    },
  );
}

void main() {
  for (final factory in [_openDrift, _openObjectBox]) {
    group('Audit remediation dual-adapter contract', () {
      late _DualTestHarness h;

      setUp(() async {
        h = await factory();
      });

      tearDown(() async {
        await h.dispose();
      });

      test('pinIndex ASC NULLS LAST matches Chat.sort() for pinned chats with null pinIndex', () async {
        await h.chats.upsertChat(
          Chat(
            guid: 'pin-null',
            isPinned: true,
            pinIndex: null,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(9000),
          ),
        );
        await h.chats.upsertChat(
          Chat(
            guid: 'pin-1',
            isPinned: true,
            pinIndex: 1,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        await h.chats.upsertChat(
          Chat(
            guid: 'pin-0',
            isPinned: true,
            pinIndex: 0,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        await h.chats.upsertChat(
          Chat(
            guid: 'unpinned',
            isPinned: false,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(9999),
          ),
        );

        final active = await h.chats.getActiveChats();
        final expectedOrder = ['pin-0', 'pin-1', 'pin-null', 'unpinned'];
        expect(active.map((c) => c.guid).toList(), expectedOrder, reason: '[${h.name}]');

        final dartSorted = List<Chat>.of(active)..sort(Chat.sort);
        expect(dartSorted.map((c) => c.guid).toList(), expectedOrder, reason: '[${h.name}]');
      });

      test('searchMessages supports mid-word substring, punctuation-only, and SQL-pushed filters', () async {
        final alice = await h.handles.upsertHandle(
          Handle(originalROWID: 77, address: '+15551000001', service: 'iMessage'),
        );
        final bob = await h.handles.upsertHandle(
          Handle(originalROWID: 88, address: '+15551000002', service: 'iMessage'),
        );
        final chat = await h.chats.upsertChat(Chat(guid: 'iMessage;-;search-parity'));

        await h.messages.upsertMessage(
          Message(
            guid: 'srch-1',
            chatId: chat.id,
            handleFk: alice.id,
            handleId: 77,
            isFromMe: false,
            text: 'Observatory telescope calibration',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        await h.messages.upsertMessage(
          Message(
            guid: 'srch-2',
            chatId: chat.id,
            handleFk: bob.id,
            handleId: 88,
            isFromMe: false,
            text: 'Wait??? Did the telescope work???',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        await h.messages.upsertMessage(
          Message(
            guid: 'srch-me',
            chatId: chat.id,
            isFromMe: true,
            text: 'My telescope photo',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          ),
        );
        await h.messages.upsertMessage(
          Message(
            guid: 'srch-reaction',
            chatId: chat.id,
            handleFk: alice.id,
            handleId: 77,
            isFromMe: false,
            text: 'Loved "Observatory telescope calibration"',
            associatedMessageGuid: 'srch-1',
            associatedMessageType: 'love',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(4000),
          ),
        );

        // Mid-word substring fallback ('scope' inside 'telescope').
        final midWord = await h.messages.searchMessages('scope', excludeReactions: true);
        expect(midWord.map((m) => m.guid).toList(), ['srch-me', 'srch-2', 'srch-1'], reason: '[${h.name}]');

        // Punctuation-only query never throws and matches via LIKE fallback.
        final punct = await h.messages.searchMessages('???', excludeReactions: true);
        expect(punct.map((m) => m.guid).toList(), ['srch-2'], reason: '[${h.name}]');

        // isFromMe filter.
        final onlyMe = await h.messages.searchMessages('telescope', isFromMe: true, excludeReactions: true);
        expect(onlyMe.map((m) => m.guid).toList(), ['srch-me'], reason: '[${h.name}]');

        // handleFk/handleId filter + sinceMs filter.
        final fromBob = await h.messages.searchMessages(
          'telescope',
          handleFk: bob.id,
          handleId: 88,
          sinceMs: 1500,
          excludeReactions: true,
        );
        expect(fromBob.map((m) => m.guid).toList(), ['srch-2'], reason: '[${h.name}]');
      });

      test('hydrated attachments back-link attachment.message so isSeeThrough works', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'iMessage;-;att-backlink'));
        final msg = await h.messages.upsertMessage(
          Message(
            guid: 'msg-sticker-att',
            chatId: chat.id,
            balloonBundleId: 'com.apple.DigitalTouchBalloonProvider',
            hasAttachments: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(5000),
          ),
        );
        await h.attachments.upsertAttachment(
          Attachment(guid: 'att-sticker-1', messageId: msg.id, mimeType: 'image/png', transferName: 's.png'),
        );
        await h.chats.updateLatestMessage(chat.id!, msg.id, msg.dateCreated);

        final msgs = await h.messages.getMessagesForChat(chat.id!);
        expect(msgs.single.attachments.single.message?.guid, 'msg-sticker-att', reason: '[${h.name}]');

        final chats = await h.chats.getActiveChats();
        expect(chats.single.latestMessage?.attachments.single.message?.guid, 'msg-sticker-att', reason: '[${h.name}]');
      });

      test('isBookmarked and hasEffectPlayed stay sticky across Message.merge and replaceMessage', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'iMessage;-;sticky-fields'));
        final temp = await h.messages.upsertMessage(
          Message(
            guid: 'temp-sticky-1',
            chatId: chat.id,
            text: 'Hello',
            isBookmarked: true,
            hasEffectPlayed: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        expect(temp.id, isNotNull);

        // Message.merge preserves sticky isBookmarked when server payload sends false.
        final merged = Message.merge(
          Message(guid: 'g-merge', isBookmarked: true, dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
          Message(guid: 'g-merge', isBookmarked: false, dateCreated: DateTime.fromMillisecondsSinceEpoch(2000)),
        );
        expect(merged.isBookmarked, isTrue);

        // replaceMessage preserves sticky isBookmarked & hasEffectPlayed.
        final replaced = await h.messages.replaceMessage(
          'temp-sticky-1',
          Message(
            guid: 'real-sticky-1',
            text: 'Hello',
            isBookmarked: false,
            hasEffectPlayed: false,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        expect(replaced?.isBookmarked, isTrue, reason: '[${h.name}]');
        expect(replaced?.hasEffectPlayed, isTrue, reason: '[${h.name}]');
      });

      test('findActiveAfterId, deterministic findByChatIdentifier, and exact linkHandleToEmptyChats', () async {
        final c1 = await h.chats.upsertChat(Chat(guid: 'iMessage;-;+15551234', chatIdentifier: '+15551234'));
        final c2 = await h.chats.upsertChat(Chat(guid: 'iMessage;-;+15551234567', chatIdentifier: '+15551234567'));
        final c3 = await h.chats.upsertChat(Chat(guid: 'iMessage;-;+15559999999', chatIdentifier: '+15559999999'));

        // findActiveAfterId returns all chats created after c1 (multi-chat burst safety).
        final afterC1 = await h.chats.findActiveAfterId(c1.id!);
        expect(afterC1.map((c) => c.guid).toList(), [c2.guid, c3.guid], reason: '[${h.name}]');

        // linkHandleToEmptyChats must NOT prefix-collide +15551234 with +15551234567.
        final shortHandle = await h.handles.upsertHandle(Handle(address: '+15551234', service: 'iMessage'));
        final linkedCount = await h.chats.linkHandleToEmptyChats(shortHandle.id!, '+15551234');
        expect(linkedCount, 1, reason: '[${h.name}]');
        expect((await h.chats.findById(c1.id!))!.handles.map((e) => e.id).toList(), [shortHandle.id]);
        expect((await h.chats.findById(c2.id!))!.handles, isEmpty);

        // findByChatIdentifier deterministically prefers active chat over soft-deleted chat.
        await h.chats.upsertChat(
          Chat(
            guid: 'SMS;-;dup-ident-deleted',
            chatIdentifier: 'dup-ident',
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        await h.chats.upsertChat(
          Chat(
            guid: 'iMessage;-;dup-ident-active',
            chatIdentifier: 'dup-ident',
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        final resolved = await h.chats.findByChatIdentifier('dup-ident');
        expect(resolved?.guid, 'iMessage;-;dup-ident-active', reason: '[${h.name}]');
      });

      test('contact hydration orders isNative DESC on chats and messages', () async {
        final handle = await h.handles.upsertHandle(Handle(address: '+15554443333', service: 'iMessage'));
        final serverContact = await h.contacts.upsertContact(
          ContactV2(nativeContactId: 'server-1', displayName: 'Server Name', isNative: false),
        );
        final nativeContact = await h.contacts.upsertContact(
          ContactV2(nativeContactId: 'native-1', displayName: 'Device Name', isNative: true),
        );
        await h.contacts.replaceHandleLinks(serverContact.id, [handle.id!]);
        await h.contacts.replaceHandleLinks(nativeContact.id, [handle.id!]);

        final chat = await h.chats.upsertChat(Chat(guid: 'iMessage;-;native-order'));
        await h.chats.setHandles(chat.id!, [handle.id!]);
        final msg = await h.messages.upsertMessage(
          Message(guid: 'msg-native-order', chatId: chat.id, handleFk: handle.id, text: 'hi'),
        );
        await h.chats.updateLatestMessage(chat.id!, msg.id, DateTime.fromMillisecondsSinceEpoch(1000));

        final hydratedChat = (await h.chats.findById(chat.id!))!;
        expect(hydratedChat.handles.single.contacts.first.displayName, 'Device Name', reason: '[${h.name}]');
        expect(
          hydratedChat.latestMessage!.handle!.contacts.first.displayName,
          'Device Name',
          reason: '[${h.name}]',
        );

        final hydratedMsgs = await h.messages.getMessagesForChat(chat.id!);
        expect(hydratedMsgs.single.handle!.contacts.first.displayName, 'Device Name', reason: '[${h.name}]');
      });
    });
  }

  group('Multi-isolate DriftIsolate lifecycle & shutdown', () {
    test('AppDatabase.open(mode: DriftConnectionMode.sharedIsolate) + attach() shuts down cleanly and releases file', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_drift_isolate_shutdown_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbPath = p.join(tempDir.path, 'test_shared.sqlite');

      final mainDb = await AppDatabase.open(dbPath: dbPath, mode: DriftConnectionMode.sharedIsolate);
      final connectPort = mainDb.connectionInfo?.isolateConnectPort;
      expect(connectPort, isA<SendPort>());

      final mainChatRepo = DriftChatRepository(mainDb);
      await mainChatRepo.upsertChat(Chat(guid: 'iMessage;-;main-isolate-chat', displayName: 'From Main'));

      // Attach from a second isolate and read/write through the shared DriftIsolate.
      final seenGuids = await Isolate.run(() async {
        final workerDb = await AppDatabase.attach(connectPort!);
        try {
          final workerChats = DriftChatRepository(workerDb);
          await workerChats.upsertChat(Chat(guid: 'iMessage;-;worker-isolate-chat', displayName: 'From Worker'));
          final all = await workerChats.getAllChats();
          return all.map((c) => c.guid).toSet();
        } finally {
          await workerDb.close();
        }
      });

      expect(seenGuids, {'iMessage;-;main-isolate-chat', 'iMessage;-;worker-isolate-chat'});

      // Register & unregister with closeDb: true -> calls shutdownAll() and releases WAL handles.
      registerDriftRepositories(mainDb);
      await unregisterDriftRepositories(closeDb: true);

      // File deletion must succeed cleanly after shutdownAll().
      expect(() => File(dbPath).deleteSync(), returnsNormally);
    });
  });

  group('ObjectBox off-main isolate read worker', () {
    test('runObxReadOffMain transfers hydrated entities across a real spawned isolate', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_obx_worker_isolate_');
      final store = await obx.openStore(directory: tempDir.path, maxDBSizeInKB: 64 * 1024);
      final prevOverride = isIsolateOverride;
      final prevName = isolateNameOverride;
      try {
        final chatRepo = ObjectBoxChatRepository(store);
        final msgRepo = ObjectBoxMessageRepository(store);
        final statsRepo = ObjectBoxStatsRepository(store);

        final chat = await chatRepo.upsertChat(Chat(guid: 'iMessage;-;worker-test', displayName: 'Worker Chat'));
        await msgRepo.upsertMessage(
          Message(
            guid: 'worker-msg-1',
            chatId: chat.id,
            text: 'Cross-isolate ObjectBox read',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );

        // Force UI-isolate mode so runObxReadOffMain executes Store.runInTransactionAsync
        // in a real worker isolate.
        isIsolateOverride = false;
        isolateNameOverride = 'main';

        final chats = await chatRepo.getActiveChats();
        final msgs = await msgRepo.searchMessages('Cross-isolate');
        final counts = await statsRepo.getGlobalCounts();
        final directWorkerCount = await runObxReadOffMain(store, _countChatsStatic, null);

        expect(chats.single.displayName, 'Worker Chat');
        expect(msgs.single.guid, 'worker-msg-1');
        expect(msgs.single.chat?.guid, 'iMessage;-;worker-test');
        expect(counts.messages, 1);
        expect(directWorkerCount, 1);
      } finally {
        isIsolateOverride = prevOverride;
        isolateNameOverride = prevName;
        if (!store.isClosed()) store.close();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });
  });

  group('Dirty legacy ObjectBox migration deduplication', () {
    test('deduplicates normalized handle keys and migrates cleanly via background isolate', () async {
      final tempDir = Directory.systemTemp.createTempSync('bb_dirty_obx_migration_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final obxDir = Directory(p.join(tempDir.path, 'objectbox'))..createSync(recursive: true);
      final store = await obx.openStore(directory: obxDir.path, maxDBSizeInKB: 64 * 1024);
      try {
        // ObjectBox treats '' and '+15550001111/iMessage' as distinct, while Drift's
        // normalizer resolves both to '+15550001111/iMessage'. Migration must dedupe
        // instead of crashing with SQLITE_CONSTRAINT_UNIQUE.
        final dirtyHandle = obx_io.Handle(address: '+15550001111', service: 'iMessage')..uniqueAddressAndService = '';
        final cleanHandle = obx_io.Handle(
          address: '+15550001111',
          service: 'iMessage',
          uniqueAddressAndService: '+15550001111/iMessage',
        );
        store.box<obx_io.Handle>().putMany([dirtyHandle, cleanHandle]);
        final c1 = obx_io.Chat(guid: 'iMessage;-;dup-chat-1');
        store.box<obx_io.Chat>().put(c1);
        final m1 = obx_io.Message(guid: 'dup-msg-1', text: 'First copy')..chat.target = c1;
        store.box<obx_io.Message>().put(m1);
      } finally {
        store.close();
      }

      final result = await ObjectBoxToDriftMigrator.migrate(appDocDirPath: tempDir.path);
      expect(result.success, isTrue, reason: result.error);
      expect(result.migratedCounts[MigrationTable.handles], 1);
      expect(result.migratedCounts[MigrationTable.chats], 1);
      expect(result.migratedCounts[MigrationTable.messages], 1);
    });
  });

  group('MediaStore defaults & non-UI Web unification', () {
    test('NativeMediaStore resolves remote attachment URL using defaultServerApiRoot and defaultAuthGuid', () {
      final tempDir = Directory.systemTemp.createTempSync('bb_media_store_defaults_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final store = NativeMediaStore(
        baseDirOverride: tempDir.path,
        defaultServerApiRoot: () => 'https://bb.example.com/api/v1',
        defaultAuthGuid: () => 'secret-pass',
      );
      final att = Attachment(guid: 'att-remote-1', transferName: 'photo.jpg', mimeType: 'image/jpeg');
      final source = store.resolveAttachmentSource(att);

      expect(source, isA<RemoteStreamAttachmentSource>());
      final remote = source as RemoteStreamAttachmentSource;
      expect(remote.url.toString(), 'https://bb.example.com/api/v1/attachment/att-remote-1/download?guid=secret-pass');
    });

    test('getUniqueReactionMessages deduplicates by sender and honors removals', () {
      final t1 = DateTime.fromMillisecondsSinceEpoch(1000);
      final t2 = DateTime.fromMillisecondsSinceEpoch(2000);
      final reactions = [
        Message(
          guid: 'r-add',
          handleId: 5,
          isFromMe: false,
          associatedMessageGuid: 'm1',
          associatedMessageType: 'love',
          dateCreated: t1,
        ),
        Message(
          guid: 'r-remove',
          handleId: 5,
          isFromMe: false,
          associatedMessageGuid: 'm1',
          associatedMessageType: '-love',
          dateCreated: t2,
        ),
      ];
      expect(getUniqueReactionMessages(reactions), isEmpty);
    });

    test('String.hasUrl detects URLs consistently', () {
      expect('Check https://bluebubbles.app out!'.hasUrl, isTrue);
      expect('No links here'.hasUrl, isFalse);
    });
  });
}

int _countChatsStatic(obx.Store store, void _) => store.box<obx_io.Chat>().count();
