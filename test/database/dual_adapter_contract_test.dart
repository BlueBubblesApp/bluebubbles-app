import 'dart:io';
import 'dart:ui';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_fcm_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_theme_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_transaction_runner.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

/// Backend-agnostic test harness exposing all 9 repositories and the transaction runner.
class _AdapterHarness {
  final String name;
  final ChatRepository chats;
  final MessageRepository messages;
  final AttachmentRepository attachments;
  final HandleRepository handles;
  final ContactRepository contacts;
  final CustomGroupRepository customGroups;
  final ThemeRepository themes;
  final FcmRepository fcm;
  final StatsRepository stats;
  final DatabaseTransactionRunner tx;
  final Future<void> Function() dispose;
  final Future<void> Function(String name, String malformedJson) insertCorruptedTheme;
  final Future<void> Function(List<FCMData> rows) insertDuplicateFcmRows;

  const _AdapterHarness({
    required this.name,
    required this.chats,
    required this.messages,
    required this.attachments,
    required this.handles,
    required this.contacts,
    required this.customGroups,
    required this.themes,
    required this.fcm,
    required this.stats,
    required this.tx,
    required this.dispose,
    required this.insertCorruptedTheme,
    required this.insertDuplicateFcmRows,
  });
}

Future<_AdapterHarness> _createDriftHarness() async {
  final db = AppDatabase.inMemory();
  return _AdapterHarness(
    name: 'Drift',
    chats: DriftChatRepository(db),
    messages: DriftMessageRepository(db),
    attachments: DriftAttachmentRepository(db),
    handles: DriftHandleRepository(db),
    contacts: DriftContactRepository(db),
    customGroups: DriftCustomGroupRepository(db),
    themes: DriftThemeRepository(db),
    fcm: DriftFcmRepository(db),
    stats: DriftStatsRepository(db),
    tx: DriftTransactionRunner(db),
    dispose: db.close,
    insertCorruptedTheme: (name, malformedJson) async {
      await db
          .into(db.themesTable)
          .insert(
            ThemesTableCompanion.insert(
              name: name,
              gradientBg: const Value(true),
              googleFont: const Value('Default'),
              themeDataJson: malformedJson,
            ),
          );
    },
    insertDuplicateFcmRows: (rows) async {
      for (final row in rows) {
        await db
            .into(db.fcmDataTable)
            .insert(
              FcmDataTableCompanion.insert(
                projectId: Value(row.projectID),
                storageBucket: Value(row.storageBucket),
                apiKey: Value(row.apiKey),
                firebaseUrl: Value(row.firebaseURL),
                clientId: Value(row.clientID),
                applicationId: Value(row.applicationID),
              ),
            );
      }
    },
  );
}

Future<_AdapterHarness> _createObjectBoxHarness() async {
  final tempDir = Directory.systemTemp.createTempSync('bb_dual_contract_obx_');
  final store = await obx.openStore(directory: tempDir.path, maxDBSizeInKB: 64 * 1024);
  return _AdapterHarness(
    name: 'ObjectBox',
    chats: ObjectBoxChatRepository(store),
    messages: ObjectBoxMessageRepository(store),
    attachments: ObjectBoxAttachmentRepository(store),
    handles: ObjectBoxHandleRepository(store),
    contacts: ObjectBoxContactRepository(store),
    customGroups: ObjectBoxCustomGroupRepository(store),
    themes: ObjectBoxThemeRepository(store),
    fcm: ObjectBoxFcmRepository(store),
    stats: ObjectBoxStatsRepository(store),
    tx: ObjectBoxTransactionRunner(store),
    dispose: () async {
      if (!store.isClosed()) {
        store.close();
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    },
    insertCorruptedTheme: (name, malformedJson) async {
      store.box<obx_io.ThemeStruct>().put(
        obx_io.ThemeStruct(name: name, gradientBg: true, googleFont: 'Default', dbThemeData: malformedJson),
      );
    },
    insertDuplicateFcmRows: (rows) async {
      store.box<obx_io.FCMData>().putMany([
        for (final row in rows)
          obx_io.FCMData(
            projectID: row.projectID,
            storageBucket: row.storageBucket,
            apiKey: row.apiKey,
            firebaseURL: row.firebaseURL,
            clientID: row.clientID,
            applicationID: row.applicationID,
          ),
      ]);
    },
  );
}

class _StatsSeedResult {
  final int mainChatId;
  final int otherChatId;
  final int aliceHandleId;
  final int bobHandleId;
  final int t1;
  final int t2;
  final int t3;
  final int t4;
  final int t5;

  const _StatsSeedResult({
    required this.mainChatId,
    required this.otherChatId,
    required this.aliceHandleId,
    required this.bobHandleId,
    required this.t1,
    required this.t2,
    required this.t3,
    required this.t4,
    required this.t5,
  });
}

Future<_StatsSeedResult> _seedIdenticalStatsDataset(_AdapterHarness h) async {
  final alice = await h.handles.upsertHandle(
    Handle(originalROWID: 501, address: '+15551110001', service: 'iMessage'),
  );
  final bob = await h.handles.upsertHandle(
    Handle(originalROWID: 502, address: '+15551110002', service: 'iMessage'),
  );
  await h.contacts.upsertContact(
    ContactV2(nativeContactId: 'stats-c1', displayName: 'Alice', isNative: true, addresses: ['+15551110001']),
  );

  final mainChat = await h.chats.upsertChat(Chat(guid: 'iMessage;+;stats-group', displayName: 'Stats Group'));
  final otherChat = await h.chats.upsertChat(Chat(guid: 'iMessage;-;stats-other'));
  await h.chats.upsertChat(
    Chat(guid: 'iMessage;-;stats-deleted', dateDeleted: DateTime.utc(2025, 3, 12, 0, 0)),
  );

  final t1 = DateTime.utc(2025, 3, 10, 9, 15).millisecondsSinceEpoch;
  final t2 = DateTime.utc(2025, 3, 10, 9, 45).millisecondsSinceEpoch;
  final t3 = DateTime.utc(2025, 3, 10, 23, 30).millisecondsSinceEpoch;
  final t4 = DateTime.utc(2025, 3, 11, 2, 10).millisecondsSinceEpoch;
  final t5 = DateTime.utc(2025, 3, 11, 18, 0).millisecondsSinceEpoch;

  // Outgoing real messages (3 total):
  // - m1: read, expressive effect, has text, has image + audio attachment
  final m1 = await h.messages.upsertMessage(
    Message(
      guid: 'st-me-1',
      chatId: mainChat.id,
      isFromMe: true,
      text: 'Hello everyone!',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t1, isUtc: true),
      dateRead: DateTime.fromMillisecondsSinceEpoch(t1 + 60000, isUtc: true),
      hasAttachments: true,
      expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.confetti',
    ),
  );
  // - m2: edited + unsent (retracted part), has text, read
  await h.messages.upsertMessage(
    Message(
      guid: 'st-me-2',
      chatId: mainChat.id,
      isFromMe: true,
      handleFk: alice.id, // Outgoing with handleFk populated must still group under isFromMe=true, handleFk=null
      text: 'Edited and unsent',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
      dateRead: DateTime.fromMillisecondsSinceEpoch(t2 + 120000, isUtc: true),
      dateEdited: DateTime.fromMillisecondsSinceEpoch(t2 + 30000, isUtc: true),
      messageSummaryInfo: [
        MessageSummaryInfo(
          retractedParts: [0],
          editedContent: const {},
          originalTextRange: const {},
          editedParts: const [],
        ),
      ],
    ),
  );
  // - m3: outgoing null text, has attachments (pdf)
  final m3 = await h.messages.upsertMessage(
    Message(
      guid: 'st-me-3',
      chatId: mainChat.id,
      isFromMe: true,
      text: null,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t5, isUtc: true),
      hasAttachments: true,
    ),
  );

  // Incoming real messages:
  // - alice1: edited (not unsent), has text, has audio (played!) + video attachment
  final alice1 = await h.messages.upsertMessage(
    Message(
      guid: 'st-alice-1',
      chatId: mainChat.id,
      handleFk: alice.id,
      isFromMe: false,
      text: 'Alice message one',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
      dateEdited: DateTime.fromMillisecondsSinceEpoch(t2 + 15000, isUtc: true),
      datePlayed: DateTime.fromMillisecondsSinceEpoch(t2 + 90000, isUtc: true),
      hasAttachments: true,
      itemType: 0,
    ),
  );
  // - alice2: incoming audio NOT played, expressive style
  final alice2 = await h.messages.upsertMessage(
    Message(
      guid: 'st-alice-2',
      chatId: mainChat.id,
      handleFk: alice.id,
      isFromMe: false,
      text: 'Voice note',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t3, isUtc: true),
      hasAttachments: true,
      expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.impact',
    ),
  );
  // - bob1: incoming from Bob, has text
  await h.messages.upsertMessage(
    Message(
      guid: 'st-bob-1',
      chatId: mainChat.id,
      handleFk: bob.id,
      isFromMe: false,
      text: 'Bob checking in',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t4, isUtc: true),
    ),
  );
  // - bob2: iMessage app turn (associatedMessageType == '2' is REAL, not a reaction)
  await h.messages.upsertMessage(
    Message(
      guid: 'st-bob-app',
      chatId: mainChat.id,
      handleFk: bob.id,
      isFromMe: false,
      text: 'Game move',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t4 + 1000, isUtc: true),
      associatedMessageGuid: 'st-me-1',
      associatedMessageType: '2',
    ),
  );
  // - anon1: incoming unattributed (handleFk == null)
  await h.messages.upsertMessage(
    Message(
      guid: 'st-anon-1',
      chatId: mainChat.id,
      handleFk: null,
      isFromMe: false,
      text: 'Unknown sender',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t3 + 500, isUtc: true),
    ),
  );

  // Non-real messages in mainChat:
  // 1. Soft-deleted message + attachment (must be excluded everywhere)
  final deletedMsg = await h.messages.upsertMessage(
    Message(
      guid: 'st-deleted',
      chatId: mainChat.id,
      handleFk: alice.id,
      isFromMe: false,
      text: 'Deleted text',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
      dateDeleted: DateTime.fromMillisecondsSinceEpoch(t5, isUtc: true),
      hasAttachments: true,
    ),
  );
  // 2. Undated message (must be excluded from real stats)
  await h.messages.upsertMessage(
    Message(guid: 'st-undated', chatId: mainChat.id, handleFk: alice.id, isFromMe: false, text: 'No date'),
  );
  // 3. Group events (itemType != 0)
  await h.messages.upsertMessage(
    Message(
      guid: 'st-event-rename',
      chatId: mainChat.id,
      handleFk: alice.id,
      isFromMe: false,
      itemType: 2,
      groupActionType: 0,
      groupTitle: 'Stats Group',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t1 + 500, isUtc: true),
    ),
  );
  await h.messages.upsertMessage(
    Message(
      guid: 'st-event-member',
      chatId: mainChat.id,
      isFromMe: true,
      itemType: 1,
      groupActionType: 1,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t3 + 100, isUtc: true),
    ),
  );
  // 4. Reactions (tapbacks + removal + sticker)
  await h.messages.upsertMessage(
    Message(
      guid: 'st-react-1',
      chatId: mainChat.id,
      handleFk: alice.id,
      isFromMe: false,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t2 + 500, isUtc: true),
      associatedMessageGuid: 'p:0/st-me-1',
      associatedMessageType: 'love',
    ),
  );
  await h.messages.upsertMessage(
    Message(
      guid: 'st-react-2',
      chatId: mainChat.id,
      isFromMe: true,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t4 + 500, isUtc: true),
      associatedMessageGuid: 'p:0/st-bob-1',
      associatedMessageType: '2006',
      associatedMessageEmoji: '🔥',
    ),
  );
  await h.messages.upsertMessage(
    Message(
      guid: 'st-react-remove',
      chatId: mainChat.id,
      handleFk: bob.id,
      isFromMe: false,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t5 + 500, isUtc: true),
      associatedMessageGuid: 'p:0/st-me-1',
      associatedMessageType: '-love',
    ),
  );
  await h.messages.upsertMessage(
    Message(
      guid: 'st-sticker-1',
      chatId: mainChat.id,
      handleFk: bob.id,
      isFromMe: false,
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t3 + 200, isUtc: true),
      associatedMessageGuid: 'p:0/st-me-1',
      associatedMessageType: 'sticker',
    ),
  );

  // Other chat message + attachments (must not leak into mainChat stats, included in global counts)
  final otherMsg = await h.messages.upsertMessage(
    Message(
      guid: 'st-other-1',
      chatId: otherChat.id,
      handleFk: alice.id,
      isFromMe: false,
      text: 'Other chat msg',
      dateCreated: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
      hasAttachments: true,
    ),
  );

  // Attachments
  await h.attachments.bulkUpsertAttachments([
    Attachment(
      guid: 'st-att-img',
      messageId: m1.id,
      transferName: 'photo.jpg',
      mimeType: 'image/jpeg',
      totalBytes: 1500,
      isDownloaded: true,
    ),
    Attachment(
      guid: 'st-att-aud-sent',
      messageId: m1.id,
      transferName: 'sent_note.caf',
      mimeType: 'audio/x-caf',
      totalBytes: 700,
      isDownloaded: true,
    ),
    Attachment(
      guid: 'st-att-vid',
      messageId: alice1.id,
      transferName: 'clip.mov',
      mimeType: 'video/quicktime',
      totalBytes: 9000,
      isDownloaded: false,
    ),
    Attachment(
      guid: 'st-att-aud-rx1',
      messageId: alice1.id,
      transferName: 'rx_note1.m4a',
      mimeType: 'audio/mp4',
      totalBytes: 800,
      isDownloaded: true,
    ),
    Attachment(
      guid: 'st-att-aud-rx2',
      messageId: alice2.id,
      transferName: 'rx_note2.m4a',
      mimeType: 'audio/mp4',
      totalBytes: 900,
      isDownloaded: false,
    ),
    Attachment(
      guid: 'st-att-pdf',
      messageId: m3.id,
      transferName: 'report.pdf',
      mimeType: 'application/pdf',
      totalBytes: 400,
      isDownloaded: true,
    ),
    Attachment(
      guid: 'st-att-loc1',
      messageId: otherMsg.id,
      transferName: 'pin.loc.vcf',
      mimeType: 'text/x-vlocation',
      totalBytes: 120,
      isDownloaded: false,
    ),
    Attachment(
      guid: 'st-att-loc2',
      messageId: otherMsg.id,
      transferName: 'pin2.vcf',
      uti: 'public.vlocation',
      totalBytes: 130,
      isDownloaded: false,
    ),
    Attachment(
      guid: 'st-att-deleted-msg',
      messageId: deletedMsg.id,
      transferName: 'gone.png',
      mimeType: 'image/png',
      totalBytes: 99999,
      isDownloaded: true,
    ),
  ]);

  return _StatsSeedResult(
    mainChatId: mainChat.id!,
    otherChatId: otherChat.id!,
    aliceHandleId: alice.id!,
    bobHandleId: bob.id!,
    t1: t1,
    t2: t2,
    t3: t3,
    t4: t4,
    t5: t5,
  );
}

/// Runs the full backend-agnostic repository contract suite against [createHarness].
void _runContractSuite(String adapterName, Future<_AdapterHarness> Function() createHarness) {
  group('[$adapterName]', () {
    late _AdapterHarness h;

    setUp(() async {
      h = await createHarness();
    });

    tearDown(() async {
      await h.dispose();
    });

    // =========================================================================
    // 1. ChatRepository
    // =========================================================================
    group('ChatRepository', () {
      test('upsertChat inserts, resolves guid conflicts, respects updateFlags and syncHandles', () async {
        final created = await h.chats.upsertChat(
          Chat(
            guid: 'iMessage;-;+15550001001',
            chatIdentifier: '+15550001001',
            displayName: 'Original Chat',
            style: 45,
            isPinned: true,
            pinIndex: 0,
            hasUnreadMessage: true,
            muteType: 'mute',
            muteArgs: 'forever',
            textFieldText: 'Draft keep',
            textFieldRuns: '[{"start":0,"end":5}]',
            textFieldAttachments: ['/tmp/a.jpg'],
            lockChatName: true,
            handles: [
              Handle(address: '+15550001001', service: 'iMessage'),
              Handle(address: '+15550001002', service: 'iMessage'),
            ],
          ),
          syncHandles: true,
        );

        expect(created.id, isNotNull);
        expect(created.handles.map((e) => e.address).toSet(), {'+15550001001', '+15550001002'});

        // Partial update via updateFlags preserves untouched fields & handles
        final flagged = await h.chats.upsertChat(
          Chat(
            guid: 'iMessage;-;+15550001001',
            displayName: 'Renamed Chat',
            isPinned: false,
            muteType: null,
            textFieldText: 'Ignored draft',
            customThemeLight: 'nord-light',
            customThemeDark: 'nord-dark',
          ),
          updateFields: const {ChatUpdateField.displayName, ChatUpdateField.customThemes},
        );

        expect(flagged.id, created.id);
        expect(flagged.displayName, 'Renamed Chat');
        expect(flagged.customThemeLight, 'nord-light');
        expect(flagged.customThemeDark, 'nord-dark');
        expect(flagged.isPinned, isTrue);
        expect(flagged.pinIndex, 0);
        expect(flagged.muteType, 'mute');
        expect(flagged.textFieldText, 'Draft keep');
        expect(flagged.textFieldAttachments, ['/tmp/a.jpg']);
        expect(flagged.handles, hasLength(2));

        // Full conflict update replaces scalar fields while keeping id; syncHandles replaces handle list
        final replaced = await h.chats.upsertChat(
          Chat(
            guid: 'iMessage;-;+15550001001',
            chatIdentifier: '+15550001001',
            displayName: 'Fully Updated',
            isPinned: false,
            muteType: null,
            handles: [Handle(address: '+15550001003', service: 'SMS')],
          ),
          syncHandles: true,
        );

        expect(replaced.id, created.id);
        expect(replaced.displayName, 'Fully Updated');
        expect(replaced.isPinned, isFalse);
        expect(replaced.muteType, isNull);
        expect(replaced.handles.map((e) => e.address).toList(), ['+15550001003']);
      });

      test('getActiveChats orders by isPinned DESC, pinIndex ASC, latestMessageDate DESC and hydrates relations', () async {
        final h1 = await h.handles.upsertHandle(Handle(address: '+15551111111', service: 'iMessage'));
        final h2 = await h.handles.upsertHandle(Handle(address: '+15552222222', service: 'iMessage'));
        final c1 = await h.contacts.upsertContact(
          ContactV2(nativeContactId: 'chat-c1', displayName: 'Alice', isNative: true),
        );
        final c2 = await h.contacts.upsertContact(
          ContactV2(nativeContactId: 'chat-c2', displayName: 'Bob', isNative: true),
        );
        await h.contacts.replaceHandleLinks(c1.id, [h1.id!]);
        await h.contacts.replaceHandleLinks(c2.id, [h2.id!]);

        final unpinnedOld = await h.chats.upsertChat(
          Chat(guid: 'chat-unpinned-old', latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1000)),
        );
        final unpinnedNew = await h.chats.upsertChat(
          Chat(guid: 'chat-unpinned-new', latestMessageDate: DateTime.fromMillisecondsSinceEpoch(5000)),
        );
        final pinned1 = await h.chats.upsertChat(
          Chat(
            guid: 'chat-pinned-1',
            isPinned: true,
            pinIndex: 1,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        final pinned0 = await h.chats.upsertChat(
          Chat(
            guid: 'chat-pinned-0',
            isPinned: true,
            pinIndex: 0,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1500),
          ),
        );
        final deleted = await h.chats.upsertChat(
          Chat(
            guid: 'chat-deleted',
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(9999),
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(10000),
          ),
        );

        await h.chats.setHandles(pinned0.id!, [h1.id!, h2.id!]);
        final vip = await h.customGroups.upsertGroup(
          CustomGroup(name: 'VIP', sortOrder: 0, chatIds: [pinned0.id!]),
          replaceChats: true,
        );

        final latestMsg = await h.messages.upsertMessage(
          Message(
            guid: 'chat-latest-m1',
            chatId: pinned0.id,
            handleFk: h1.id,
            text: 'Check this photo',
            hasAttachments: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1500),
          ),
        );
        await h.attachments.upsertAttachment(
          Attachment(guid: 'chat-latest-att1', messageId: latestMsg.id, mimeType: 'image/png'),
        );
        await h.chats.updateLatestMessage(pinned0.id!, latestMsg.id, latestMsg.dateCreated);

        final active = await h.chats.getActiveChats();
        expect(active.map((c) => c.guid).toList(), [
          'chat-pinned-0',
          'chat-pinned-1',
          'chat-unpinned-new',
          'chat-unpinned-old',
        ]);

        // Pagination
        final page = await h.chats.getActiveChats(limit: 2, offset: 1);
        expect(page.map((c) => c.guid).toList(), ['chat-pinned-1', 'chat-unpinned-new']);

        // Full hydration on pinned0
        final first = active.first;
        expect(first.handles.map((e) => e.id).toSet(), {h1.id, h2.id});
        final aliceHandle = first.handles.firstWhere((e) => e.id == h1.id);
        final bobHandle = first.handles.firstWhere((e) => e.id == h2.id);
        expect(aliceHandle.contacts.single.displayName, 'Alice');
        expect(bobHandle.contacts.single.displayName, 'Bob');
        expect(first.customGroupIds, [vip.id]);
        expect(first.latestMessage?.guid, 'chat-latest-m1');
        expect(first.latestMessage?.handle?.contacts.single.displayName, 'Alice');
        expect(first.latestMessage?.attachments.single.guid, 'chat-latest-att1');

        expect(await h.chats.countActiveChats(), 4);
        expect((await h.chats.getAllChats()).length, 5);
        expect((await h.chats.getDeletedChats()).map((c) => c.id).toList(), [deleted.id]);
        expect(unpinnedOld.id, isNotNull);
        expect(unpinnedNew.id, isNotNull);
        expect(pinned1.id, isNotNull);
      });

      test('lookup queries, bulkUpsertChats, updatePinOrder, markAllRead, findChatIds', () async {
        final hIm = await h.handles.upsertHandle(Handle(address: '+15559990000', service: 'iMessage'));
        final hSms = await h.handles.upsertHandle(Handle(address: '+15559990000', service: 'SMS'));

        final chats = await h.chats.bulkUpsertChats([
          Chat(
            guid: 'g1',
            chatIdentifier: 'id-1',
            isPinned: true,
            pinIndex: 0,
            hasUnreadMessage: true,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
          Chat(
            guid: 'g2',
            chatIdentifier: 'id-2',
            isPinned: true,
            pinIndex: 1,
            hasUnreadMessage: true,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(3000),
          ),
          Chat(
            guid: 'g3',
            chatIdentifier: 'id-3',
            hasUnreadMessage: true,
            latestMessageDate: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        ]);
        expect(chats.every((c) => c.id != null && c.id! > 0), isTrue);

        // findById / findByIds (order preservation!) / findGuidsByIds
        expect((await h.chats.findById(chats[1].id!))?.guid, 'g2');
        final ordered = await h.chats.findByIds([chats[2].id!, chats[0].id!, 999999]);
        expect(ordered.map((c) => c.guid).toList(), ['g3', 'g1']);
        expect(await h.chats.findGuidsByIds([chats[0].id!, chats[2].id!]), {
          chats[0].id!: 'g1',
          chats[2].id!: 'g3',
        });

        // findByGuid / findByGuids / findByChatIdentifier
        expect((await h.chats.findByGuid('g2'))?.chatIdentifier, 'id-2');
        expect((await h.chats.findByGuids(['g1', 'g3'])).map((c) => c.guid).toSet(), {'g1', 'g3'});
        expect((await h.chats.findByChatIdentifier('id-3'))?.guid, 'g3');

        // findByHandleAddress deduplicates chat linked to two handles with same address
        await h.chats.setHandles(chats[0].id!, [hIm.id!, hSms.id!]);
        expect((await h.chats.findByHandleAddress('+15559990000')).map((c) => c.guid).toList(), ['g1']);

        // findChatIds without ids -> active ordered by latestMessageDate DESC
        expect(await h.chats.findChatIds(limit: 2, offset: 0), [chats[1].id!, chats[2].id!]);
        expect(await h.chats.findChatIds(limit: 2, offset: 2), [chats[0].id!]);
        // findChatIds with explicit ids filter
        expect((await h.chats.findChatIds(ids: [chats[0].id!, chats[2].id!])).toSet(), {
          chats[0].id!,
          chats[2].id!,
        });

        // updatePinOrder swaps pin order
        await h.chats.updatePinOrder({chats[0].id!: 1, chats[1].id!: 0});
        final reordered = await h.chats.getActiveChats();
        expect(reordered.take(2).map((c) => c.guid).toList(), ['g2', 'g1']);

        // markAllRead clears hasUnreadMessage on targeted chats only
        await h.chats.markAllRead([chats[0].id!, chats[2].id!]);
        expect((await h.chats.findById(chats[0].id!))?.hasUnreadMessage, isFalse);
        expect((await h.chats.findById(chats[1].id!))?.hasUnreadMessage, isTrue);
        expect((await h.chats.findById(chats[2].id!))?.hasUnreadMessage, isFalse);
      });

      test('softDelete, softDeleteAndMarkRead, unDelete, clearTranscript, deleteChat cascade, linkHandleToEmptyChats', () async {
        final handle = await h.handles.upsertHandle(Handle(address: '+15558887777', service: 'iMessage'));
        final chat = await h.chats.upsertChat(
          Chat(
            guid: 'iMessage;-;+15558887777',
            hasUnreadMessage: true,
            textFieldText: 'Pending draft',
            textFieldRuns: '[0]',
            textFieldAttachments: ['/tmp/draft.png'],
          ),
        );
        final msg = await h.messages.upsertMessage(
          Message(guid: 'del-chat-m1', chatId: chat.id, text: 'Hello', dateCreated: DateTime.utc(2025, 1, 1)),
        );
        final att = await h.attachments.upsertAttachment(
          Attachment(guid: 'del-chat-a1', messageId: msg.id, mimeType: 'image/jpeg'),
        );
        final group = await h.customGroups.upsertGroup(
          CustomGroup(name: 'Cleanup Group', chatIds: [chat.id!]),
          replaceChats: true,
        );

        // linkHandleToEmptyChats links handle to chat without handles, idempotent on second call
        expect(await h.chats.linkHandleToEmptyChats(handle.id!, '+15558887777'), 1);
        expect((await h.chats.findById(chat.id!))?.handles.map((e) => e.id).toList(), [handle.id]);
        expect(await h.chats.linkHandleToEmptyChats(handle.id!, '+15558887777'), 0);

        // softDelete & unDelete
        final tDel1 = DateTime.utc(2025, 2, 1);
        await h.chats.softDelete(chat.guid, tDel1);
        expect((await h.chats.getDeletedChats()).map((c) => c.guid).toList(), [chat.guid]);
        expect(await h.chats.findByHandleAddress('+15558887777', includeDeleted: false), isEmpty);
        expect((await h.chats.findByHandleAddress('+15558887777', includeDeleted: true)).single.guid, chat.guid);

        await h.chats.unDelete(chat.guid);
        expect(await h.chats.getDeletedChats(), isEmpty);
        expect((await h.chats.findByGuid(chat.guid))?.dateDeleted, isNull);

        // softDeleteAndMarkRead clears unread flag and composer drafts
        await h.chats.softDeleteAndMarkRead(chat.guid, DateTime.utc(2025, 2, 2));
        final softDeleted = (await h.chats.findByGuid(chat.guid))!;
        expect(softDeleted.dateDeleted, isNotNull);
        expect(softDeleted.hasUnreadMessage, isFalse);
        expect(softDeleted.textFieldText, isNull);
        expect(softDeleted.textFieldRuns, isNull);
        expect(softDeleted.textFieldAttachments, isEmpty);

        // clearTranscript soft-deletes all messages in chat
        await h.chats.unDelete(chat.guid);
        await h.chats.clearTranscript(chat.id!, deletedAt: DateTime.utc(2025, 2, 3));
        expect(await h.messages.countForChat(chat.id!, includeDeleted: false), 0);
        expect(await h.messages.countForChat(chat.id!, includeDeleted: true), 1);

        // deleteChat permanently removes chat + cascades messages/attachments + unlinks custom groups
        await h.chats.deleteChat(chat.id!);
        expect(await h.chats.findById(chat.id!), isNull);
        expect(await h.messages.findById(msg.id!), isNull);
        expect(await h.attachments.findById(att.id!), isNull);
        expect((await h.customGroups.findById(group.id!))?.chatIds, isEmpty);
      });

      test('watchActiveChatCount emits reactively on insert, softDelete, unDelete, and deleteChat', () async {
        final counts = <int>[];
        final sub = h.chats.watchActiveChatCount().listen(counts.add);

        Future<void> waitForLast(int expected) async {
          final deadline = DateTime.now().add(const Duration(seconds: 3));
          while (DateTime.now().isBefore(deadline)) {
            if (counts.isNotEmpty && counts.last == expected) return;
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          fail('Timed out waiting for watchActiveChatCount() to emit $expected; saw $counts');
        }

        try {
          await waitForLast(0);

          final c1 = await h.chats.upsertChat(Chat(guid: 'watch-c1'));
          await waitForLast(1);

          final c2 = await h.chats.upsertChat(Chat(guid: 'watch-c2'));
          await waitForLast(2);

          await h.chats.softDelete(c1.guid, DateTime.utc(2025, 3, 1));
          await waitForLast(1);

          await h.chats.unDelete(c1.guid);
          await waitForLast(2);

          await h.chats.deleteChat(c2.id!);
          await waitForLast(1);
        } finally {
          await sub.cancel();
        }
      });
    });

    // =========================================================================
    // 2. MessageRepository
    // =========================================================================
    group('MessageRepository', () {
      test('upsertMessage and bulkUpsertMessages preserve chatId and handleFk on partial updates', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'msg-chat-1'));
        final handle = await h.handles.upsertHandle(Handle(originalROWID: 10, address: '+15551112222'));

        final m1 = await h.messages.upsertMessage(
          Message(
            guid: 'm-partial-1',
            chatId: chat.id,
            handleFk: handle.id,
            text: 'Initial text',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        expect(m1.chatId, chat.id);
        expect(m1.handleFk, handle.id);

        // Single partial upsert omitting chatId & handleFk preserves them
        final m1Updated = await h.messages.upsertMessage(
          Message(
            guid: 'm-partial-1',
            text: 'Updated text',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        expect(m1Updated.id, m1.id);
        expect(m1Updated.chatId, chat.id);
        expect(m1Updated.handleFk, handle.id);
        expect(m1Updated.text, 'Updated text');

        // Bulk upsert: updates m-partial-1 without chatId/handleFk, inserts m-partial-2
        final bulk = await h.messages.bulkUpsertMessages([
          Message(guid: 'm-partial-1', text: 'Bulk updated', dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
          Message(
            guid: 'm-partial-2',
            chatId: chat.id,
            handleFk: handle.id,
            text: 'Second msg',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        ]);
        expect(bulk[0].id, m1.id);
        final reloaded1 = (await h.messages.findByGuid('m-partial-1'))!;
        expect(reloaded1.chatId, chat.id);
        expect(reloaded1.handleFk, handle.id);
        expect(reloaded1.text, 'Bulk updated');
        expect((await h.messages.findByGuid('m-partial-2'))?.chatId, chat.id);
      });

      test('getMessagesForChat pagination, includeDeleted, includeSendLater, and findLatestForChat', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'msg-page-chat'));
        final msgs = await h.messages.bulkUpsertMessages([
          Message(guid: 'p-1', chatId: chat.id, text: 'one', dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
          Message(guid: 'p-2', chatId: chat.id, text: 'two', dateCreated: DateTime.fromMillisecondsSinceEpoch(2000)),
          Message(guid: 'p-3', chatId: chat.id, text: 'three', dateCreated: DateTime.fromMillisecondsSinceEpoch(3000)),
          Message(
            guid: 'p-deleted',
            chatId: chat.id,
            text: 'deleted',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3500),
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(4000),
          ),
          Message(
            guid: 'p-send-later',
            chatId: chat.id,
            text: 'scheduled',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(5000),
            scheduleType: Message.sendLaterType,
            scheduleState: 1,
          ),
        ]);
        expect(msgs, hasLength(5));

        final withSendLater = await h.messages.getMessagesForChat(chat.id!, limit: 10, includeSendLater: true);
        expect(withSendLater.map((m) => m.guid).toList(), ['p-send-later', 'p-3', 'p-2', 'p-1']);

        final withoutSendLater = await h.messages.getMessagesForChat(chat.id!, limit: 10, includeSendLater: false);
        expect(withoutSendLater.map((m) => m.guid).toList(), ['p-3', 'p-2', 'p-1']);

        final page = await h.messages.getMessagesForChat(chat.id!, limit: 2, offset: 1, includeSendLater: false);
        expect(page.map((m) => m.guid).toList(), ['p-2', 'p-1']);

        final withDeleted = await h.messages.getMessagesForChat(chat.id!, limit: 10, includeDeleted: true);
        expect(withDeleted.map((m) => m.guid).toList(), ['p-send-later', 'p-deleted', 'p-3', 'p-2', 'p-1']);

        expect((await h.messages.findLatestForChat(chat.id!, excludeSendLater: true))?.guid, 'p-3');
        expect((await h.messages.findLatestForChat(chat.id!, excludeSendLater: false))?.guid, 'p-send-later');
      });

      test('findIdsForChat (since & searchAround), findAroundTimestamp, countNewerInChat', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'msg-window-chat'));
        final seeded = await h.messages.bulkUpsertMessages([
          for (var i = 1; i <= 6; i++)
            Message(
              guid: 'w-$i',
              chatId: chat.id,
              text: 'Message $i',
              dateCreated: DateTime.fromMillisecondsSinceEpoch(i * 1000),
            ),
        ]);
        // Soft-deleted message at 3500 must be skipped
        await h.messages.upsertMessage(
          Message(
            guid: 'w-del',
            chatId: chat.id,
            text: 'Gone',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3500),
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(9000),
          ),
        );

        // since filter (inclusive >= 4000, DESC)
        final sinceIds = await h.messages.findIdsForChat(chat.id!, since: 4000);
        expect(sinceIds, [seeded[5].id, seeded[4].id, seeded[3].id]);

        // searchAround 3500 with limit=2: up to 2 strictly before (DESC) then up to 2 strictly after (ASC)
        final aroundIds = await h.messages.findIdsForChat(chat.id!, searchAround: 3500, limit: 2);
        expect(aroundIds, [seeded[2].id, seeded[1].id, seeded[3].id, seeded[4].id]);

        // findAroundTimestamp around 3500 with before=2, after=2
        final aroundMsgs = await h.messages.findAroundTimestamp(
          chat.id!,
          DateTime.fromMillisecondsSinceEpoch(3500),
          before: 2,
          after: 2,
        );
        expect(aroundMsgs.map((m) => m.guid).toList(), ['w-3', 'w-2', 'w-4', 'w-5']);

        // countNewerInChat strictly after 3000 -> w-4, w-5, w-6
        expect(await h.messages.countNewerInChat(chat.id!, DateTime.fromMillisecondsSinceEpoch(3000)), 3);
      });

      test('lookups, associated messages, threads, bookmarks, sendLater, stickers, reactions, repair queries', () async {
        final chat1 = await h.chats.upsertChat(Chat(guid: 'meta-chat-1'));
        final chat2 = await h.chats.upsertChat(Chat(guid: 'meta-chat-2'));

        final root = await h.messages.upsertMessage(
          Message(
            guid: 'root-1',
            chatId: chat1.id,
            text: 'Thread root',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
            isBookmarked: true,
          ),
        );
        final reply1 = await h.messages.upsertMessage(
          Message(
            guid: 'reply-1',
            chatId: chat1.id,
            text: 'First reply',
            threadOriginatorGuid: 'root-1',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        final assoc1 = await h.messages.upsertMessage(
          Message(
            guid: 'assoc-1',
            chatId: chat1.id,
            associatedMessageGuid: 'root-1',
            associatedMessageType: '2000',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2500),
          ),
        );
        final emojiMissing = await h.messages.upsertMessage(
          Message(
            guid: 'emoji-missing-1',
            chatId: chat1.id,
            associatedMessageGuid: 'root-1',
            associatedMessageType: '2006',
            associatedMessageEmoji: null,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2600),
          ),
        );
        await h.messages.upsertMessage(
          Message(
            guid: 'emoji-present-1',
            chatId: chat1.id,
            associatedMessageGuid: 'root-1',
            associatedMessageType: '2006',
            associatedMessageEmoji: '🎉',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2700),
          ),
        );
        final sticker = await h.messages.upsertMessage(
          Message(
            guid: 'sticker-1',
            chatId: chat1.id,
            associatedMessageGuid: 'root-1',
            associatedMessageType: 'sticker',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2800),
          ),
        );
        final sendLater = await h.messages.upsertMessage(
          Message(
            guid: 'sl-1',
            chatId: chat2.id,
            text: 'Later',
            scheduleType: Message.sendLaterType,
            scheduleState: 1,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(9000),
            isBookmarked: true,
          ),
        );
        final balloonMsg = await h.messages.upsertMessage(
          Message(
            guid: 'balloon-1',
            chatId: chat1.id,
            balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:0000:com.apple.Handwriting',
            associatedMessageType: '2',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          ),
        );
        final chatlessMeta = await h.messages.upsertMessage(
          Message(
            guid: null,
            chatId: null,
            metadata: {'FetchedAt': '2025-01-01'},
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3100),
          ),
        );

        // Basic lookup helpers
        expect((await h.messages.findByGuid('root-1'))?.id, root.id);
        expect((await h.messages.findByGuids(['root-1', 'reply-1'])).map((m) => m.guid).toSet(), {
          'root-1',
          'reply-1',
        });
        expect((await h.messages.findManyByIds([root.id!, sendLater.id!])).map((m) => m.id).toSet(), {
          root.id,
          sendLater.id,
        });
        expect((await h.messages.findAllIds()).length, 9);
        final nonNullGuids = await h.messages.findAllNonNullGuids();
        expect(nonNullGuids.length, 8);
        expect(nonNullGuids, containsAll(['root-1', 'reply-1', 'sl-1', 'balloon-1']));
        expect(await h.messages.findExistingGuids(['root-1', 'sl-1', 'does-not-exist']), {'root-1', 'sl-1'});
        expect(
          (await h.messages.findCreatedAfter(DateTime.fromMillisecondsSinceEpoch(3050))).map((m) => m.id).toSet(),
          {chatlessMeta.id, sendLater.id},
        );

        // Associated messages grouped by associatedMessageGuid (ordered ASC)
        final assocMap = await h.messages.findAssociatedMessagesForGuids(['root-1', 'none']);
        expect(assocMap.keys.toList(), ['root-1']);
        expect(assocMap['root-1']!.map((m) => m.guid).toList(), [
          'assoc-1',
          'emoji-missing-1',
          'emoji-present-1',
          'sticker-1',
        ]);

        // Thread messages
        expect((await h.messages.findByThreadOriginator('root-1')).map((m) => m.guid).toList(), ['reply-1']);
        expect(
          (await h.messages.findByThreadOriginator('root-1', includeOriginator: true)).map((m) => m.guid).toList(),
          ['root-1', 'reply-1'],
        );
        expect(
          (await h.messages.findByThreadOriginator(
            'root-1',
            includeOriginator: true,
            includeAssociated: true,
          )).map((m) => m.guid).toList(),
          ['root-1', 'reply-1', 'assoc-1', 'emoji-missing-1', 'emoji-present-1', 'sticker-1'],
        );

        // Bookmarked (global & scoped to chatId)
        expect((await h.messages.findBookmarked()).map((m) => m.guid).toList(), ['sl-1', 'root-1']);
        expect((await h.messages.findBookmarked(chatId: chat1.id)).map((m) => m.guid).toList(), ['root-1']);

        // Send Later
        expect((await h.messages.findSendLaterMessages()).map((m) => m.guid).toList(), ['sl-1']);

        // Stickers, missing emoji reactions, chatless metadata, balloon bundle substring
        expect(await h.messages.findPlacedStickerIds(), [sticker.id]);
        expect(await h.messages.findEmojiReactionIdsMissingEmoji(), [emojiMissing.id]);
        expect(await h.messages.findChatlessMetadataMessageIds(), [chatlessMeta.id]);
        expect(
          await h.messages.findIdsByBalloonBundleSubstring(
            'Handwriting',
            associatedMessageType: '2',
            requireGuid: true,
          ),
          [balloonMsg.id],
        );
        expect(assoc1.id, isNotNull);
        expect(reply1.id, isNotNull);
      });

      test('searchMessages supports multi-token case-insensitive queries, chatId filter, and hydrates chat/handle/attachments', () async {
        final handle = await h.handles.upsertHandle(Handle(address: '+15557776666'));
        final chat1 = await h.chats.upsertChat(Chat(guid: 'search-c1', displayName: 'Astronomy'));
        final chat2 = await h.chats.upsertChat(Chat(guid: 'search-c2', displayName: 'Cooking'));
        await h.chats.setHandles(chat1.id!, [handle.id!]);

        final m1 = await h.messages.upsertMessage(
          Message(
            guid: 's-1',
            chatId: chat1.id,
            handleFk: handle.id,
            text: 'Quantum telescope observations tonight',
            subject: 'Observatory Log',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
            hasAttachments: true,
          ),
        );
        await h.attachments.upsertAttachment(
          Attachment(guid: 's-att-1', messageId: m1.id, mimeType: 'image/jpeg'),
        );
        await h.messages.upsertMessage(
          Message(
            guid: 's-2',
            chatId: chat2.id,
            text: 'Quantum physics cookbook telescope edition',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          ),
        );
        // Deleted message must be excluded from search
        await h.messages.upsertMessage(
          Message(
            guid: 's-deleted',
            chatId: chat1.id,
            text: 'Quantum telescope deleted',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(4000),
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(5000),
          ),
        );

        // Multi-token case-insensitive match across chats, newest first
        final allHits = await h.messages.searchMessages('QUANTUM telescope');
        expect(allHits.map((m) => m.guid).toList(), ['s-2', 's-1']);

        // Filtered by chatId + hydrates chat, handle, and attachments
        final chat1Hits = await h.messages.searchMessages('quantum observatory', chatId: chat1.id);
        expect(chat1Hits.map((m) => m.guid).toList(), ['s-1']);
        expect(chat1Hits.single.chat?.guid, 'search-c1');
        expect(chat1Hits.single.handle?.address, '+15557776666');
        expect(chat1Hits.single.attachments.single.guid, 's-att-1');

        // Empty/whitespace query returns empty list
        expect(await h.messages.searchMessages('   '), isEmpty);
      });

      test('replaceMessage handles in-place swap and conflict merge preserving attachments, sticky effect, and latestMessage', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'replace-chat'));
        final handle = await h.handles.upsertHandle(Handle(address: '+15554443333'));

        // Case A: in-place temp -> real swap preserving local id, chatId, handleFk, and sticky hasEffectPlayed
        final tempA = await h.messages.upsertMessage(
          Message(
            guid: 'temp-guid-A',
            chatId: chat.id,
            handleFk: handle.id,
            text: 'Sending...',
            hasEffectPlayed: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        final attA = await h.attachments.upsertAttachment(
          Attachment(guid: 'att-A', messageId: tempA.id, mimeType: 'image/png'),
        );

        final replacedA = await h.messages.replaceMessage(
          'temp-guid-A',
          Message(
            guid: 'real-guid-A',
            text: 'Sent!',
            hasEffectPlayed: false, // Sticky true must win!
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        expect(replacedA, isNotNull);
        expect(replacedA!.id, tempA.id);
        expect(replacedA.guid, 'real-guid-A');
        expect(replacedA.chatId, chat.id);
        expect(replacedA.handleFk, handle.id);
        expect(replacedA.hasEffectPlayed, isTrue);
        expect(replacedA.attachments.single.id, attA.id);
        expect(await h.messages.findByGuid('temp-guid-A'), isNull);

        // Case B: conflict merge when real-guid-B already exists from server sync
        final tempB = await h.messages.upsertMessage(
          Message(
            guid: 'temp-guid-B',
            chatId: chat.id,
            text: 'Temp B',
            hasEffectPlayed: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        final attB = await h.attachments.upsertAttachment(
          Attachment(guid: 'att-B', messageId: tempB.id, mimeType: 'image/jpeg'),
        );
        await h.chats.updateLatestMessage(chat.id!, tempB.id, tempB.dateCreated);

        final realB = await h.messages.upsertMessage(
          Message(
            guid: 'real-guid-B',
            chatId: chat.id,
            text: 'Server B',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );

        final mergedB = await h.messages.replaceMessage(
          'temp-guid-B',
          Message(
            guid: 'real-guid-B',
            text: 'Server B Confirmed',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          ),
        );
        expect(mergedB, isNotNull);
        expect(mergedB!.id, realB.id);
        expect(mergedB.text, 'Server B Confirmed');
        expect(mergedB.hasEffectPlayed, isTrue);
        expect(await h.messages.findByGuid('temp-guid-B'), isNull);
        // Attachment reparented to realB
        expect((await h.attachments.findById(attB.id!))?.messageId, realB.id);
        // Chat latestMessage pointer reparented to realB
        expect((await h.chats.findById(chat.id!))?.latestMessageId, realB.id);
      });

      test('softDelete, deleteByGuid, deleteManyByIds, setEffectPlayed, relinkMessagesToHandle, relinkHandleByRowId', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'mut-chat'));
        final h1 = await h.handles.upsertHandle(Handle(originalROWID: 701, address: '+1555000701'));
        final h2 = await h.handles.upsertHandle(Handle(originalROWID: 702, address: '+1555000702'));

        final m1 = await h.messages.upsertMessage(
          Message(guid: 'mut-1', chatId: chat.id, handleFk: h1.id, handleId: 701, isFromMe: false),
        );
        final m2 = await h.messages.upsertMessage(
          Message(guid: 'mut-2', chatId: chat.id, handleFk: null, handleId: 702, isFromMe: false),
        );
        final m3 = await h.messages.upsertMessage(
          Message(guid: 'mut-3', chatId: chat.id, handleFk: null, handleId: 702, isFromMe: true),
        );
        final m4 = await h.messages.upsertMessage(
          Message(guid: 'mut-4', chatId: chat.id, handleFk: h1.id, handleId: 702, isFromMe: false),
        );

        await h.messages.setEffectPlayed('mut-1');
        expect((await h.messages.findByGuid('mut-1'))?.hasEffectPlayed, isTrue);

        final playedAt = DateTime.utc(2025, 4, 1, 12, 0);
        await h.messages.setDatePlayed('mut-1', playedAt);
        expect((await h.messages.findByGuid('mut-1'))?.datePlayed?.millisecondsSinceEpoch, playedAt.millisecondsSinceEpoch);

        // relinkHandleByRowId: onlyUnlinked=true, incomingOnly=true -> updates ONLY m2
        expect(await h.messages.relinkHandleByRowId(h2.id!, 702, onlyUnlinked: true, incomingOnly: true), 1);
        expect((await h.messages.findById(m2.id!))?.handleFk, h2.id);
        expect((await h.messages.findById(m3.id!))?.handleFk, isNull);
        expect((await h.messages.findById(m4.id!))?.handleFk, h1.id);

        // relinkHandleByRowId: onlyUnlinked=false, incomingOnly=false -> updates m3 (null) and m4 (h1 != h2)
        expect(await h.messages.relinkHandleByRowId(h2.id!, 702, onlyUnlinked: false, incomingOnly: false), 2);
        expect((await h.messages.findById(m3.id!))?.handleFk, h2.id);
        expect((await h.messages.findById(m4.id!))?.handleFk, h2.id);

        // relinkMessagesToHandle: reassigns m1 from h1 -> h2
        expect(await h.messages.relinkMessagesToHandle(h1.id!, h2.id!), 1);
        expect((await h.messages.findById(m1.id!))?.handleFk, h2.id);

        // softDelete, deleteByGuid, deleteManyByIds
        await h.messages.softDelete('mut-1', DateTime.utc(2025, 4, 2));
        expect((await h.messages.findByGuid('mut-1'))?.dateDeleted, isNotNull);

        await h.messages.deleteByGuid('mut-2');
        expect(await h.messages.findByGuid('mut-2'), isNull);

        await h.messages.deleteManyByIds([m3.id!, m4.id!]);
        expect(await h.messages.findById(m3.id!), isNull);
        expect(await h.messages.findById(m4.id!), isNull);
      });
    });

    // =========================================================================
    // 3. AttachmentRepository
    // =========================================================================
    group('AttachmentRepository', () {
      test('upsert, bulkUpsert, lookups, findForChat with mimeTypePrefix, pagination, and message hydration', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'att-chat-1'));
        final mOld = await h.messages.upsertMessage(
          Message(guid: 'att-m-old', chatId: chat.id, text: 'Old', dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
        );
        final mNew = await h.messages.upsertMessage(
          Message(guid: 'att-m-new', chatId: chat.id, text: 'New', dateCreated: DateTime.fromMillisecondsSinceEpoch(3000)),
        );
        final mDeleted = await h.messages.upsertMessage(
          Message(
            guid: 'att-m-del',
            chatId: chat.id,
            text: 'Deleted',
            dateCreated: DateTime.fromMillisecondsSinceEpoch(5000),
            dateDeleted: DateTime.fromMillisecondsSinceEpoch(6000),
          ),
        );

        final inserted = await h.attachments.bulkUpsertAttachments([
          Attachment(
            guid: 'a-img-1',
            messageId: mOld.id,
            mimeType: 'image/jpeg',
            transferName: 'old.jpg',
            totalBytes: 1000,
          ),
          Attachment(
            guid: 'a-img-2',
            messageId: mNew.id,
            mimeType: 'image/heic',
            transferName: 'new.heic',
            totalBytes: 2000,
          ),
          Attachment(
            guid: 'a-vid-1',
            messageId: mNew.id,
            mimeType: 'video/mp4',
            transferName: 'clip.mp4',
            totalBytes: 8000,
          ),
          Attachment(
            guid: 'a-del-img',
            messageId: mDeleted.id,
            mimeType: 'image/png',
            transferName: 'gone.png',
            totalBytes: 500,
          ),
        ]);
        expect(inserted, hasLength(4));

        // Partial upsert omitting messageId preserves existing link
        final updated = await h.attachments.upsertAttachment(
          Attachment(guid: 'a-img-1', mimeType: 'image/jpeg', transferName: 'old_renamed.jpg', totalBytes: 1200),
        );
        expect(updated.id, inserted[0].id);
        expect(updated.messageId, mOld.id);
        expect(updated.transferName, 'old_renamed.jpg');

        // Lookups
        expect((await h.attachments.findByGuid('a-vid-1'))?.totalBytes, 8000);
        expect((await h.attachments.findByGuids(['a-img-1', 'a-vid-1'])).map((a) => a.guid).toSet(), {
          'a-img-1',
          'a-vid-1',
        });
        expect((await h.attachments.findByMessageId(mNew.id!)).map((a) => a.guid).toList(), ['a-img-2', 'a-vid-1']);
        final byMsgMap = await h.attachments.findByMessageIds([mOld.id!, mNew.id!]);
        expect(byMsgMap[mOld.id!]!.map((a) => a.guid).toList(), ['a-img-1']);
        expect(byMsgMap[mNew.id!]!.map((a) => a.guid).toList(), ['a-img-2', 'a-vid-1']);

        // findForChat: excludes deleted message's attachment, filters by mimeTypePrefix, hydrates parent message
        final images = await h.attachments.findForChat(chat.id!, mimeTypePrefix: 'image/');
        expect(images.map((a) => a.guid).toList(), ['a-img-2', 'a-img-1']);
        expect(images.first.message?.guid, 'att-m-new');
        expect(images.last.message?.guid, 'att-m-old');

        // Pagination on findForChat
        final paged = await h.attachments.findForChat(chat.id!, limit: 1, offset: 1);
        expect(paged, hasLength(1));
      });

      test('findByDescriptor and findIdsByDescriptor support string/bool/int operators with AND/OR logic', () async {
        final seeded = await h.attachments.bulkUpsertAttachments([
          Attachment(
            originalROWID: 1,
            guid: 'desc-1',
            uti: 'public.jpeg',
            mimeType: 'image/jpeg',
            isOutgoing: true,
            transferName: 'IMG_001.JPG',
            totalBytes: 500,
            width: 800,
            height: 600,
            hasLivePhoto: false,
          ),
          Attachment(
            originalROWID: 2,
            guid: 'desc-2',
            uti: 'public.heic',
            mimeType: 'image/heic',
            isOutgoing: false,
            transferName: 'IMG_002.HEIC',
            totalBytes: 2500,
            width: 4032,
            height: 3024,
            hasLivePhoto: true,
          ),
          Attachment(
            originalROWID: 3,
            guid: 'desc-3',
            uti: 'public.mpeg-4',
            mimeType: 'video/mp4',
            isOutgoing: false,
            transferName: 'CLIP_003.MP4',
            totalBytes: 10000,
            width: 1920,
            height: 1080,
            hasLivePhoto: false,
          ),
        ]);

        // Null / empty descriptor returns all
        expect((await h.attachments.findByDescriptor(null)).length, 3);
        expect((await h.attachments.findIdsByDescriptor(AttachmentQueryDescriptor(conditions: []))).length, 3);

        // String startsWith + int greaterOrEqual (AND)
        final andDesc = AttachmentQueryDescriptor(
          logic: AttachmentQueryLogic.and,
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.mimeType,
              operator: AttachmentQueryOperator.startsWith,
              value: 'image/',
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.totalBytes,
              operator: AttachmentQueryOperator.greaterOrEqual,
              value: 2000,
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(andDesc)).map((a) => a.guid).toList(), ['desc-2']);
        expect(await h.attachments.findIdsByDescriptor(andDesc), [seeded[1].id]);

        // Bool equals + String endsWith (OR)
        final orDesc = AttachmentQueryDescriptor(
          logic: AttachmentQueryLogic.or,
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.hasLivePhoto,
              operator: AttachmentQueryOperator.equals,
              value: true,
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.transferName,
              operator: AttachmentQueryOperator.endsWith,
              value: '.mp4',
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(orDesc)).map((a) => a.guid).toSet(), {'desc-2', 'desc-3'});

        // Int between
        final betweenDesc = AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.totalBytes,
              operator: AttachmentQueryOperator.between,
              value: [1000, 5000],
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(betweenDesc)).map((a) => a.guid).toList(), ['desc-2']);

        // Int oneOf / notOneOf & String contains / oneOf / notEquals & Bool notEquals
        final oneOfDesc = AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.originalROWID,
              operator: AttachmentQueryOperator.oneOf,
              value: [1, 3],
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(oneOfDesc)).map((a) => a.guid).toSet(), {'desc-1', 'desc-3'});

        final notOneOfDesc = AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.originalROWID,
              operator: AttachmentQueryOperator.notOneOf,
              value: [1, 3],
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(notOneOfDesc)).map((a) => a.guid).toList(), ['desc-2']);

        final containsAndBool = AttachmentQueryDescriptor(
          logic: AttachmentQueryLogic.and,
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.transferName,
              operator: AttachmentQueryOperator.contains,
              value: 'img_',
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.isOutgoing,
              operator: AttachmentQueryOperator.notEquals,
              value: true,
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(containsAndBool)).map((a) => a.guid).toList(), ['desc-2']);

        // Int greaterThan / lessThan / lessOrEqual / notEquals and String equals / notEquals / oneOf
        final numericBounds = AttachmentQueryDescriptor(
          logic: AttachmentQueryLogic.and,
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.width,
              operator: AttachmentQueryOperator.greaterThan,
              value: 800,
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.height,
              operator: AttachmentQueryOperator.lessOrEqual,
              value: 1080,
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.totalBytes,
              operator: AttachmentQueryOperator.notEquals,
              value: 500,
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(numericBounds)).map((a) => a.guid).toList(), ['desc-3']);

        final stringOps = AttachmentQueryDescriptor(
          logic: AttachmentQueryLogic.and,
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.uti,
              operator: AttachmentQueryOperator.oneOf,
              value: ['PUBLIC.JPEG', 'PUBLIC.HEIC'],
            ),
            AttachmentQueryCondition(
              field: AttachmentQueryField.mimeType,
              operator: AttachmentQueryOperator.notEquals,
              value: 'IMAGE/JPEG',
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(stringOps)).map((a) => a.guid).toList(), ['desc-2']);

        final ltDesc = AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.totalBytes,
              operator: AttachmentQueryOperator.lessThan,
              value: 1000,
            ),
          ],
        );
        expect((await h.attachments.findByDescriptor(ltDesc)).map((a) => a.guid).toList(), ['desc-1']);
      });

      test('replaceAttachment, adoptRekeyedGuids, markDownloaded, deleteByGuid, deleteByIds', () async {
        final chat = await h.chats.upsertChat(Chat(guid: 'att-mut-chat'));
        final msg = await h.messages.upsertMessage(Message(guid: 'att-mut-msg', chatId: chat.id));

        final temp = await h.attachments.upsertAttachment(
          Attachment(
            guid: 'temp-att-1',
            messageId: msg.id,
            mimeType: 'image/jpeg',
            width: 1200,
            height: 900,
            isDownloaded: true,
            metadata: {'localKey': 'keep'},
          ),
        );

        // In-place replace preserving messageId, dimensions, metadata, isDownloaded
        final swapped = await h.attachments.replaceAttachment(
          'temp-att-1',
          Attachment(guid: 'real-att-1', transferName: 'synced.jpg', totalBytes: 4096),
        );
        expect(swapped, isNotNull);
        expect(swapped!.id, temp.id);
        expect(swapped.guid, 'real-att-1');
        expect(swapped.messageId, msg.id);
        expect(swapped.width, 1200);
        expect(swapped.height, 900);
        expect(swapped.isDownloaded, isTrue);
        expect(swapped.metadata?['localKey'], 'keep');

        // adoptRekeyedGuids: rename case + merge case
        final staleRename = await h.attachments.upsertAttachment(
          Attachment(guid: 'old-guid-1', messageId: msg.id, isDownloaded: true),
        );
        final staleMerge = await h.attachments.upsertAttachment(
          Attachment(guid: 'old-guid-2', messageId: msg.id, isDownloaded: true),
        );
        final existingTarget = await h.attachments.upsertAttachment(
          Attachment(guid: 'new-guid-2', messageId: null, isDownloaded: false),
        );

        final adopted = await h.attachments.adoptRekeyedGuids({
          'old-guid-1': 'new-guid-1',
          'old-guid-2': 'new-guid-2',
          'nonexistent': 'ignored',
        });
        expect(adopted, {'old-guid-1': 'new-guid-1', 'old-guid-2': 'new-guid-2'});

        expect((await h.attachments.findByGuid('new-guid-1'))?.id, staleRename.id);
        expect(await h.attachments.findByGuid('old-guid-1'), isNull);
        expect(await h.attachments.findByGuid('old-guid-2'), isNull);
        final mergedTarget = (await h.attachments.findByGuid('new-guid-2'))!;
        expect(mergedTarget.id, existingTarget.id);
        expect(mergedTarget.messageId, msg.id);
        expect(mergedTarget.isDownloaded, isTrue);
        expect(staleMerge.id, isNotNull);

        // markDownloaded
        await h.attachments.markDownloaded('real-att-1', false);
        expect((await h.attachments.findByGuid('real-att-1'))?.isDownloaded, isFalse);
        await h.attachments.markDownloaded('real-att-1', true);
        expect((await h.attachments.findByGuid('real-att-1'))?.isDownloaded, isTrue);

        // deleteByGuid & deleteByIds
        await h.attachments.deleteByGuid('real-att-1');
        expect(await h.attachments.findByGuid('real-att-1'), isNull);

        await h.attachments.deleteByIds([staleRename.id!, existingTarget.id!]);
        expect(await h.attachments.findByGuid('new-guid-1'), isNull);
        expect(await h.attachments.findByGuid('new-guid-2'), isNull);
      });
    });

    // =========================================================================
    // 4. Handle, Contact, CustomGroup, Theme, FCM Repositories
    // =========================================================================
    group('HandleRepository', () {
      test('upsert by uniqueAddressAndService, findMissingOriginalRowId, updateColor, updateDefaults, deleteById', () async {
        final created = await h.handles.upsertHandle(
          Handle(
            originalROWID: 101,
            address: '+15551234567',
            formattedAddress: '(555) 123-4567',
            service: 'iMessage',
            country: 'US',
            color: '#3366FF',
          ),
        );
        expect(created.id, isNotNull);

        // Partial conflict upsert preserves originalROWID & color
        final merged = await h.handles.upsertHandle(
          Handle(address: '+15551234567', service: 'iMessage', defaultEmail: 'alice@example.com'),
        );
        expect(merged.id, created.id);
        expect(merged.originalROWID, 101);
        expect(merged.color, '#3366FF');
        expect(merged.defaultEmail, 'alice@example.com');
        expect(await h.handles.count(), 1);

        final missingRowId = await h.handles.upsertHandle(Handle(address: 'missing@example.com', service: 'iMessage'));
        expect((await h.handles.findMissingOriginalRowId()).map((e) => e.id).toList(), [missingRowId.id]);

        // updateColor & updateDefaults
        await h.handles.updateColor(created.id!, '#FF00AA');
        expect((await h.handles.findById(created.id!, hydrateContacts: false))?.color, '#FF00AA');
        await h.handles.updateColor(created.id!, null);
        expect((await h.handles.findById(created.id!, hydrateContacts: false))?.color, isNull);

        await h.handles.updateDefaults(created.id!, defaultPhone: '+15551234567');
        final withDefaults = (await h.handles.findById(created.id!, hydrateContacts: false))!;
        expect(withDefaults.defaultEmail, 'alice@example.com');
        expect(withDefaults.defaultPhone, '+15551234567');

        // Lookups & deleteById
        expect((await h.handles.findByUniqueKey('+15551234567/iMessage'))?.id, created.id);
        expect(
          (await h.handles.findManyByUniqueKeys(['+15551234567/iMessage', 'missing/iMessage'])).map((e) => e.id),
          [created.id],
        );
        expect((await h.handles.findByOriginalRowId(101))?.id, created.id);
        expect((await h.handles.findManyByOriginalRowIds([101, 999999])).map((e) => e.id), [created.id]);
        expect(await h.handles.deleteById(created.id!), 1);
        expect(await h.handles.findById(created.id!), isNull);
        expect(await h.handles.count(), 1);
      });
    });

    group('ContactRepository', () {
      test('upsert by nativeContactId, handle links, findByAddress (exact + normalized phone), getContactsForHandleIds, deleteByIds', () async {
        final handles = await h.handles.bulkUpsertHandles([
          Handle(address: '+15552223333', service: 'iMessage'),
          Handle(address: 'jane@example.com', service: 'iMessage'),
        ]);

        final serverContact = await h.contacts.upsertContact(
          ContactV2(
            nativeContactId: 'srv-jane',
            displayName: 'Jane (Server)',
            isNative: false,
            addresses: ['+15552223333', 'jane@example.com'],
          ),
        );
        final nativeContact = await h.contacts.upsertContact(
          ContactV2(
            nativeContactId: 'nat-jane',
            displayName: 'Jane Native',
            isNative: true,
            addresses: ['+1 (555) 222-3333', 'JANE@Example.COM'],
            phoneNumbers: const [ContactPhone(number: '+1 555-222-3333', label: 'mobile')],
            emailAddresses: const [ContactEmail(address: 'jane@example.com', label: 'work')],
          ),
        );

        await h.contacts.bulkReplaceContactHandleLinks({
          serverContact.id: [handles[0].id!],
          nativeContact.id: [handles[0].id!, handles[1].id!],
        });

        // Upsert conflict on nativeContactId preserves id & existing handle links
        final updatedNative = await h.contacts.upsertContact(
          ContactV2(
            nativeContactId: 'nat-jane',
            displayName: 'Jane Doe',
            isNative: true,
            addresses: ['+1 (555) 222-3333', 'JANE@Example.COM'],
          ),
        );
        expect(updatedNative.id, nativeContact.id);
        final fetched = (await h.contacts.findByNativeId('nat-jane', hydrateHandles: true))!;
        expect(fetched.displayName, 'Jane Doe');
        expect(fetched.handleIds.toSet(), {handles[0].id, handles[1].id});

        // Also seed a formatted 10-digit phone contact to test fallback scan normalization
        await h.contacts.upsertContact(
          ContactV2(
            nativeContactId: 'nat-formatted',
            displayName: 'Formatted Only',
            isNative: true,
            addresses: ['(555) 333-4444'],
          ),
        );

        // findByAddress: exact email, normalized phone (formatted with +1 / parens), prefers native
        expect((await h.contacts.findByAddress('jane@example.com'))?.nativeContactId, 'nat-jane');
        expect((await h.contacts.findByAddress('+15552223333'))?.nativeContactId, 'nat-jane');
        expect((await h.contacts.findByAddress('5553334444'))?.nativeContactId, 'nat-formatted');
        expect(await h.contacts.findByAddress('nobody@example.com'), isNull);

        // getContactsForHandleIds orders native first
        final byHandle = await h.contacts.getContactsForHandleIds([handles[0].id!, handles[1].id!, 99999]);
        expect(byHandle[handles[0].id!]!.map((c) => c.nativeContactId).toList(), ['nat-jane', 'srv-jane']);
        expect(byHandle[handles[1].id!]!.map((c) => c.nativeContactId).toList(), ['nat-jane']);
        expect(byHandle.containsKey(99999), isFalse);

        // replaceHandleLinks replaces atomically
        await h.contacts.replaceHandleLinks(nativeContact.id, [handles[1].id!]);
        expect((await h.contacts.findById(nativeContact.id))?.handleIds, [handles[1].id!]);

        // deleteByIds
        expect(await h.contacts.deleteByIds([serverContact.id]), 1);
        expect(await h.contacts.count(), 2);
      });
    });

    group('CustomGroupRepository', () {
      test('upsertGroup (replaceChats), addChat, removeChat, reorder, deleteById', () async {
        final c1 = await h.chats.upsertChat(Chat(guid: 'cg-c1'));
        final c2 = await h.chats.upsertChat(Chat(guid: 'cg-c2'));
        final c3 = await h.chats.upsertChat(Chat(guid: 'cg-c3'));

        final work = await h.customGroups.upsertGroup(
          CustomGroup(name: 'Work', sortOrder: 2, showUnreadBadge: true, chatIds: [c1.id!, c2.id!]),
          replaceChats: true,
        );
        final family = await h.customGroups.upsertGroup(
          CustomGroup(name: 'Family', sortOrder: 0, showUnreadBadge: false, chatIds: [c2.id!]),
          replaceChats: true,
        );
        final vip = await h.customGroups.upsertGroup(CustomGroup(name: 'VIP', sortOrder: 1));

        expect((await h.customGroups.getAll()).map((g) => g.name).toList(), ['Family', 'VIP', 'Work']);

        // Upsert by name without replaceChats preserves existing chatIds
        final workUpdated = await h.customGroups.upsertGroup(
          CustomGroup(name: 'Work', sortOrder: 2, showUnreadBadge: false),
          replaceChats: false,
        );
        expect(workUpdated.id, work.id);
        expect(workUpdated.showUnreadBadge, isFalse);
        expect(workUpdated.chatIds.toSet(), {c1.id, c2.id});

        // Upsert with replaceChats: true clears chatIds when empty
        final workCleared = await h.customGroups.upsertGroup(
          CustomGroup(id: work.id, name: 'Work', sortOrder: 2, showUnreadBadge: false, chatIds: const []),
          replaceChats: true,
        );
        expect(workCleared.chatIds, isEmpty);

        // addChat (idempotent) & removeChat
        await h.customGroups.addChat(work.id!, c3.id!);
        await h.customGroups.addChat(work.id!, c3.id!);
        expect((await h.customGroups.findById(work.id!))?.chatIds, [c3.id]);
        expect(await h.customGroups.removeChat(work.id!, c3.id!), 1);
        expect(await h.customGroups.removeChat(work.id!, c3.id!), 0);
        expect((await h.customGroups.findById(work.id!))?.chatIds, isEmpty);

        // reorder updates sortOrder to index
        await h.customGroups.reorder([vip.id!, work.id!, family.id!]);
        expect((await h.customGroups.getAll()).map((g) => g.name).toList(), ['VIP', 'Work', 'Family']);

        // deleteById
        expect(await h.customGroups.deleteById(family.id!), 1);
        expect(await h.customGroups.findById(family.id!), isNull);
        expect((await h.customGroups.getAll()).map((g) => g.name).toList(), ['VIP', 'Work']);
      });
    });

    group('ThemeRepository', () {
      test('upsertTheme, bulkUpsertThemes, deleteByName, and malformed JSON fallback', () async {
        expect(await h.themes.isEmpty(), isTrue);

        final customData = ThemeStruct.defaultLightThemeData.copyWith(
          colorScheme: ThemeStruct.defaultLightThemeData.colorScheme.copyWith(primary: const Color(0xFF123456)),
        );
        final saved = await h.themes.upsertTheme(
          ThemeStruct(name: 'Ocean', gradientBg: true, googleFont: 'Default', themeData: customData),
        );
        expect(saved.id, isNotNull);
        expect(await h.themes.isEmpty(), isFalse);
        expect(saved.data.colorScheme.primary.toARGB32(), const Color(0xFF123456).toARGB32());

        final altData = ThemeStruct.defaultLightThemeData.copyWith(
          colorScheme: ThemeStruct.defaultLightThemeData.colorScheme.copyWith(primary: const Color(0xFF654321)),
        );
        // Conflict on name preserves id and updates fields
        final updated = await h.themes.upsertTheme(
          ThemeStruct(name: 'Ocean', gradientBg: false, googleFont: 'Default', themeData: altData),
        );
        expect(updated.id, saved.id);
        expect(updated.gradientBg, isFalse);

        // bulkUpsertThemes
        final bulk = await h.themes.bulkUpsertThemes([
          ThemeStruct(name: 'Ocean', gradientBg: true, themeData: customData),
          ThemeStruct(name: 'Forest', gradientBg: false, themeData: altData),
        ]);
        expect(bulk, hasLength(2));
        expect(bulk[0].id, saved.id);
        expect((await h.themes.getAll()).map((t) => t.name).toList(), ['Ocean', 'Forest']);

        // Malformed JSON stored directly in DB falls back safely to defaultLightThemeData
        await h.insertCorruptedTheme('CorruptedTheme', '{not-valid-json!!!');
        final corrupted = await h.themes.findByName('CorruptedTheme');
        expect(corrupted, isNotNull);
        expect(corrupted!.name, 'CorruptedTheme');
        expect(corrupted.gradientBg, isTrue);
        expect(
          corrupted.data.colorScheme.primary.toARGB32(),
          ThemeStruct.defaultLightThemeData.colorScheme.primary.toARGB32(),
        );

        expect(await h.themes.deleteByName('Forest'), 1);
        expect(await h.themes.findByName('Forest'), isNull);
      });
    });

    group('FcmRepository', () {
      test('maintains singleton semantics across saves, prunes stale duplicates, and clears cleanly', () async {
        expect(await h.fcm.getFcmData(), isNull);

        final first = await h.fcm.saveFcmData(
          FCMData(
            projectID: 'proj-1',
            storageBucket: 'proj-1.appspot.com',
            apiKey: 'key-1',
            firebaseURL: 'https://proj-1.firebaseio.com',
            clientID: 'client-1',
            applicationID: 'app-1',
          ),
        );
        expect(first.id, isNotNull);
        expect((await h.fcm.getFcmData())?.projectID, 'proj-1');

        // Updating keeps the singleton row id
        final second = await h.fcm.saveFcmData(
          FCMData(projectID: 'proj-2', apiKey: 'key-2', applicationID: 'app-2'),
        );
        expect(second.id, first.id);
        expect((await h.fcm.getFcmData())?.projectID, 'proj-2');

        // Inject extra duplicate rows and verify saveFcmData prunes back to 1
        await h.insertDuplicateFcmRows([
          FCMData(projectID: 'dup-a', apiKey: 'ka'),
          FCMData(projectID: 'dup-b', apiKey: 'kb'),
        ]);
        final pruned = await h.fcm.saveFcmData(FCMData(projectID: 'proj-3', apiKey: 'key-3'));
        expect(pruned.id, first.id);
        expect((await h.fcm.getFcmData())?.projectID, 'proj-3');

        expect(await h.fcm.clearFcmData(), 1);
        expect(await h.fcm.getFcmData(), isNull);
      });
    });

    // =========================================================================
    // 5. StatsRepository
    // =========================================================================
    group('StatsRepository', () {
      test('aggregates global counts, sender counts, attachments, hourly/daily activity, and ChatStats projections', () async {
        final seed = await _seedIdenticalStatsDataset(h);

        final global = await h.stats.getGlobalCounts();
        expect(
          global,
          const GlobalDbCounts(
            messages: 16, // 17 total minus 1 soft-deleted
            chats: 2, // 3 total minus 1 soft-deleted
            attachments: 8, // 9 total minus 1 attached to soft-deleted message
            handles: 2,
            contacts: 1,
            images: 1, // 2 total minus 1 attached to soft-deleted message
            videos: 1,
            locations: 2,
          ),
        );

        final bySender = await h.stats.getChatMessageCountsBySender(seed.mainChatId);
        expect(bySender, [
          const SenderMessageCount(handleFk: null, isFromMe: true, count: 3),
          SenderMessageCount(handleFk: seed.aliceHandleId, isFromMe: false, count: 2),
          SenderMessageCount(handleFk: seed.bobHandleId, isFromMe: false, count: 2),
          const SenderMessageCount(handleFk: null, isFromMe: false, count: 1),
        ]);

        final attStats = await h.stats.getChatAttachmentStats(seed.mainChatId);
        expect(attStats, const MimeCategoryStats(images: 1, videos: 1, audio: 3, other: 1, totalBytes: 13300));

        final hourlyUtc = await h.stats.getChatHourlyActivity(seed.mainChatId);
        expect(hourlyUtc, const [
          HourlyBucket(hour: 2, count: 2),
          HourlyBucket(hour: 9, count: 3),
          HourlyBucket(hour: 18, count: 1),
          HourlyBucket(hour: 23, count: 2),
        ]);

        const est = Duration(hours: -5);
        final dailyEst = await h.stats.getChatDailyActivity(seed.mainChatId, timezoneOffset: est);
        expect(dailyEst, [
          DailyBucket(
            dayEpochMs: DateTime.utc(2025, 3, 10).millisecondsSinceEpoch - est.inMilliseconds,
            count: 7,
          ),
          DailyBucket(
            dayEpochMs: DateTime.utc(2025, 3, 11).millisecondsSinceEpoch - est.inMilliseconds,
            count: 1,
          ),
        ]);

        // ChatStats projections
        expect(await h.stats.getRealMessageCount(seed.mainChatId), 8);
        expect(await h.stats.getSentMessageCount(seed.mainChatId), 3);
        expect(await h.stats.getReceivedMessageCount(seed.mainChatId), 5);
        expect(await h.stats.getReceivedMessageCount(seed.mainChatId, handleIds: [seed.aliceHandleId]), 2);
        expect(await h.stats.getUnattributedMessageCount(seed.mainChatId), 1);
        expect(await h.stats.getAttachmentMessageCount(seed.mainChatId), 4);
        expect(await h.stats.getEditedMessageCount(seed.mainChatId), 2);
        expect(await h.stats.getEditedMessageCount(seed.mainChatId, fromMe: true), 1);
        expect(await h.stats.getUnsentMessageCount(seed.mainChatId), 1);
        expect(await h.stats.getUnsentMessageCount(seed.mainChatId, fromMe: false), 0);
        expect(await h.stats.getTextCoverage(seed.mainChatId), closeTo(7 / 8, 1e-9));
        expect(await h.stats.getFirstRealMessageMillis(seed.mainChatId), seed.t1);
        expect(await h.stats.getChatStatsCacheKey(seed.mainChatId), (count: 8, latestMillis: seed.t5));

        final audioStats = await h.stats.getAudioStats(seed.mainChatId);
        expect(audioStats.sent, 1);
        expect(audioStats.received, 2);
        expect(audioStats.playedOfReceived, closeTo(0.5, 1e-9));

        final mimes = await h.stats.getAttachmentMimeTypes(seed.mainChatId);
        expect(
          mimes,
          unorderedEquals(['image/jpeg', 'audio/x-caf', 'video/quicktime', 'audio/mp4', 'audio/mp4', 'application/pdf']),
        );

        final reactions = await h.stats.getRawReactionRows(seed.mainChatId);
        expect(reactions.map((r) => r.type).toSet(), {'2', 'love', '2006', '-love', 'sticker'});
      });
    });

    // =========================================================================
    // 6. DatabaseTransactionRunner
    // =========================================================================
    group('DatabaseTransactionRunner', () {
      test('supports nested re-entrant runInTransaction without deadlocking and serializes concurrent calls', () async {
        // 3-level nested re-entrancy across multiple repositories
        final result = await h.tx.runInTransaction(() async {
          final chat = await h.chats.upsertChat(Chat(guid: 'tx-nested-chat'));
          return h.tx.runInTransaction(() async {
            final msg = await h.messages.upsertMessage(
              Message(guid: 'tx-nested-msg', chatId: chat.id, text: 'Inside level 2'),
            );
            return h.tx.runInTransaction(() async {
              final att = await h.attachments.upsertAttachment(
                Attachment(guid: 'tx-nested-att', messageId: msg.id, mimeType: 'image/png'),
              );
              return (chatId: chat.id!, msgId: msg.id!, attId: att.id!);
            });
          });
        });

        expect((await h.chats.findById(result.chatId))?.guid, 'tx-nested-chat');
        expect((await h.messages.findById(result.msgId))?.text, 'Inside level 2');
        expect((await h.attachments.findById(result.attId))?.guid, 'tx-nested-att');

        // Concurrent transactions serialize cleanly without deadlock
        final concurrentResults = await Future.wait([
          for (var i = 0; i < 5; i++)
            h.tx.runInTransaction(() async {
              final c = await h.chats.upsertChat(Chat(guid: 'tx-concurrent-$i'));
              await Future<void>.delayed(const Duration(milliseconds: 5));
              return c.guid;
            }),
        ]);
        expect(concurrentResults, ['tx-concurrent-0', 'tx-concurrent-1', 'tx-concurrent-2', 'tx-concurrent-3', 'tx-concurrent-4']);

        // Throwing inside a transaction propagates error and leaves runner usable
        await expectLater(
          h.tx.runInTransaction<void>(() async {
            throw StateError('boom');
          }),
          throwsA(isA<StateError>()),
        );

        final afterErr = await h.tx.runInTransaction(() async {
          final c = await h.chats.upsertChat(Chat(guid: 'tx-after-error'));
          return c.guid;
        });
        expect(afterErr, 'tx-after-error');
      });
    });
  });
}

void main() {
  _runContractSuite('Drift', _createDriftHarness);
  _runContractSuite('ObjectBox', _createObjectBoxHarness);

  // ===========================================================================
  // Direct side-by-side StatsRepository parity verification
  // ===========================================================================
  group('Cross-adapter identical StatsRepository parity (Drift vs ObjectBox)', () {
    late _AdapterHarness drift;
    late _AdapterHarness obxHarness;

    setUp(() async {
      drift = await _createDriftHarness();
      obxHarness = await _createObjectBoxHarness();
    });

    tearDown(() async {
      await drift.dispose();
      await obxHarness.dispose();
    });

    test('produces identical results across every StatsRepository method for the exact same seeded dataset', () async {
      final dSeed = await _seedIdenticalStatsDataset(drift);
      final oSeed = await _seedIdenticalStatsDataset(obxHarness);

      // Helper to normalize backend-specific handleFk values to logical labels ('alice' / 'bob' / null)
      String? normHandle(int? fk, _StatsSeedResult s) {
        if (fk == null) return null;
        if (fk == s.aliceHandleId) return 'alice';
        if (fk == s.bobHandleId) return 'bob';
        return 'unknown($fk)';
      }

      // 1. Global counts
      expect(await obxHarness.stats.getGlobalCounts(), await drift.stats.getGlobalCounts());

      // 2. Sender counts (full + windowed)
      final dSenders = await drift.stats.getChatMessageCountsBySender(dSeed.mainChatId);
      final oSenders = await obxHarness.stats.getChatMessageCountsBySender(oSeed.mainChatId);
      expect(
        oSenders.map((e) => (e.isFromMe, normHandle(e.handleFk, oSeed), e.count)).toList(),
        dSenders.map((e) => (e.isFromMe, normHandle(e.handleFk, dSeed), e.count)).toList(),
      );

      final dSendersWin = await drift.stats.getChatMessageCountsBySender(
        dSeed.mainChatId,
        afterMs: dSeed.t2,
        beforeMs: dSeed.t5,
      );
      final oSendersWin = await obxHarness.stats.getChatMessageCountsBySender(
        oSeed.mainChatId,
        afterMs: oSeed.t2,
        beforeMs: oSeed.t5,
      );
      expect(
        oSendersWin.map((e) => (e.isFromMe, normHandle(e.handleFk, oSeed), e.count)).toList(),
        dSendersWin.map((e) => (e.isFromMe, normHandle(e.handleFk, dSeed), e.count)).toList(),
      );

      // 3. Attachment stats (full + windowed)
      expect(
        await obxHarness.stats.getChatAttachmentStats(oSeed.mainChatId),
        await drift.stats.getChatAttachmentStats(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getChatAttachmentStats(oSeed.mainChatId, afterMs: oSeed.t2, beforeMs: oSeed.t5),
        await drift.stats.getChatAttachmentStats(dSeed.mainChatId, afterMs: dSeed.t2, beforeMs: dSeed.t5),
      );

      // 4. Hourly & Daily activity (UTC + EST timezone offset)
      const est = Duration(hours: -5);
      expect(
        await obxHarness.stats.getChatHourlyActivity(oSeed.mainChatId),
        await drift.stats.getChatHourlyActivity(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getChatHourlyActivity(oSeed.mainChatId, timezoneOffset: est),
        await drift.stats.getChatHourlyActivity(dSeed.mainChatId, timezoneOffset: est),
      );
      expect(
        await obxHarness.stats.getChatDailyActivity(oSeed.mainChatId),
        await drift.stats.getChatDailyActivity(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getChatDailyActivity(oSeed.mainChatId, timezoneOffset: est),
        await drift.stats.getChatDailyActivity(dSeed.mainChatId, timezoneOffset: est),
      );

      // 5. Storage attachment candidates (full, filtered by chatId, filtered by beforeDateMs)
      List<(String?, String?, int?, int?, bool)> normStorage(List<StorageAttachmentRow> rows) => [
        for (final r in rows) (r.guid, r.mimeType, r.totalBytes, r.messageDateCreated, r.isDownloaded),
      ];
      expect(
        normStorage(await obxHarness.stats.getStorageAttachmentCandidates(chatId: oSeed.mainChatId)),
        normStorage(await drift.stats.getStorageAttachmentCandidates(chatId: dSeed.mainChatId)),
      );
      expect(
        normStorage(await obxHarness.stats.getStorageAttachmentCandidates(beforeDateMs: oSeed.t3)),
        normStorage(await drift.stats.getStorageAttachmentCandidates(beforeDateMs: dSeed.t3)),
      );

      // 6. All ChatStats projections
      final dTs = await drift.stats.getRealMessageTimestamps(dSeed.mainChatId);
      final oTs = await obxHarness.stats.getRealMessageTimestamps(oSeed.mainChatId);
      expect(
        oTs.map((r) => (r.isFromMe, normHandle(r.handleFk, oSeed), r.dateCreated)).toList(),
        dTs.map((r) => (r.isFromMe, normHandle(r.handleFk, dSeed), r.dateCreated)).toList(),
      );

      expect(
        (await obxHarness.stats.getDistinctIncomingHandleIds(oSeed.mainChatId))
            .map((id) => normHandle(id, oSeed))
            .toSet(),
        (await drift.stats.getDistinctIncomingHandleIds(dSeed.mainChatId))
            .map((id) => normHandle(id, dSeed))
            .toSet(),
      );

      expect(
        await obxHarness.stats.getUnattributedMessageCount(oSeed.mainChatId),
        await drift.stats.getUnattributedMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getReadTimestamps(oSeed.mainChatId),
        await drift.stats.getReadTimestamps(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getRealMessageCount(oSeed.mainChatId),
        await drift.stats.getRealMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getSentMessageCount(oSeed.mainChatId),
        await drift.stats.getSentMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getReceivedMessageCount(oSeed.mainChatId),
        await drift.stats.getReceivedMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getReceivedMessageCount(oSeed.mainChatId, handleIds: [oSeed.aliceHandleId]),
        await drift.stats.getReceivedMessageCount(dSeed.mainChatId, handleIds: [dSeed.aliceHandleId]),
      );
      expect(
        await obxHarness.stats.getAttachmentMessageCount(oSeed.mainChatId),
        await drift.stats.getAttachmentMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getEditedMessageCount(oSeed.mainChatId),
        await drift.stats.getEditedMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getEditedMessageCount(oSeed.mainChatId, fromMe: false, handleIds: [oSeed.aliceHandleId]),
        await drift.stats.getEditedMessageCount(dSeed.mainChatId, fromMe: false, handleIds: [dSeed.aliceHandleId]),
      );

      final dReactions = await drift.stats.getRawReactionRows(dSeed.mainChatId);
      final oReactions = await obxHarness.stats.getRawReactionRows(oSeed.mainChatId);
      expect(
        oReactions.map((r) => (r.type, r.isFromMe, normHandle(r.handleFk, oSeed))).toList(),
        unorderedEquals(dReactions.map((r) => (r.type, r.isFromMe, normHandle(r.handleFk, dSeed))).toList()),
      );

      expect(
        await obxHarness.stats.getAttachmentMimeTypes(oSeed.mainChatId),
        unorderedEquals(await drift.stats.getAttachmentMimeTypes(dSeed.mainChatId)),
      );
      expect(
        await obxHarness.stats.getTextCoverage(oSeed.mainChatId),
        await drift.stats.getTextCoverage(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getRecentMessageTexts(oSeed.mainChatId, fromMe: true, limit: 2),
        await drift.stats.getRecentMessageTexts(dSeed.mainChatId, fromMe: true, limit: 2),
      );
      expect(
        await obxHarness.stats.getRecentMessageTexts(
          oSeed.mainChatId,
          fromMe: false,
          handleIds: [oSeed.aliceHandleId],
        ),
        await drift.stats.getRecentMessageTexts(
          dSeed.mainChatId,
          fromMe: false,
          handleIds: [dSeed.aliceHandleId],
        ),
      );

      final dLengths = await drift.stats.getMessageTextLengths(dSeed.mainChatId);
      final oLengths = await obxHarness.stats.getMessageTextLengths(oSeed.mainChatId);
      expect(
        oLengths.map((r) => (r.isFromMe, normHandle(r.handleFk, oSeed), r.textLength)).toList(),
        dLengths.map((r) => (r.isFromMe, normHandle(r.handleFk, dSeed), r.textLength)).toList(),
      );

      expect(
        await obxHarness.stats.getExpressiveSendStyleIds(oSeed.mainChatId),
        unorderedEquals(await drift.stats.getExpressiveSendStyleIds(dSeed.mainChatId)),
      );
      expect(
        await obxHarness.stats.getUnsentMessageCount(oSeed.mainChatId),
        await drift.stats.getUnsentMessageCount(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getAudioStats(oSeed.mainChatId),
        await drift.stats.getAudioStats(dSeed.mainChatId),
      );

      final dEvents = await drift.stats.getGroupEventRows(dSeed.mainChatId);
      final oEvents = await obxHarness.stats.getGroupEventRows(oSeed.mainChatId);
      expect(
        oEvents
            .map((r) => (r.itemType, r.groupActionType, r.groupTitle, r.dateMillis, r.isFromMe, normHandle(r.handleFk, oSeed)))
            .toList(),
        dEvents
            .map((r) => (r.itemType, r.groupActionType, r.groupTitle, r.dateMillis, r.isFromMe, normHandle(r.handleFk, dSeed)))
            .toList(),
      );

      final dMatrix = await drift.stats.getReactionMatrixRawData(dSeed.mainChatId, sinceMillis: dSeed.t1 - 1);
      final oMatrix = await obxHarness.stats.getReactionMatrixRawData(oSeed.mainChatId, sinceMillis: oSeed.t1 - 1);
      expect(
        oMatrix.messages.map((m) => (m.guid, m.isFromMe, normHandle(m.handleFk, oSeed))).toList(),
        unorderedEquals(dMatrix.messages.map((m) => (m.guid, m.isFromMe, normHandle(m.handleFk, dSeed))).toList()),
      );
      expect(
        oMatrix.reactions.map((r) => (r.targetGuid, r.type, r.isFromMe, normHandle(r.handleFk, oSeed))).toList(),
        unorderedEquals(
          dMatrix.reactions.map((r) => (r.targetGuid, r.type, r.isFromMe, normHandle(r.handleFk, dSeed))).toList(),
        ),
      );

      expect(
        await obxHarness.stats.getFirstRealMessageMillis(oSeed.mainChatId),
        await drift.stats.getFirstRealMessageMillis(dSeed.mainChatId),
      );
      expect(
        await obxHarness.stats.getChatStatsCacheKey(oSeed.mainChatId),
        await drift.stats.getChatStatsCacheKey(dSeed.mainChatId),
      );
    });
  });
}
