import 'dart:io';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart' as domain;
import 'package:bluebubbles/database/entities/theme_entity.dart' as domain;
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/custom_group.dart' as obx_io;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/database/io/theme_entry.dart' as obx_io;
import 'package:bluebubbles/database/io/theme_object.dart' as obx_io;
import 'package:bluebubbles/database/migration/objectbox_to_drift_migrator.dart';
import 'package:bluebubbles/database/repositories/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/chat_repository.dart';
import 'package:bluebubbles/database/repositories/contact_repository.dart';
import 'package:bluebubbles/database/repositories/custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/fcm_repository.dart';
import 'package:bluebubbles/database/repositories/handle_repository.dart';
import 'package:bluebubbles/database/repositories/message_repository.dart';
import 'package:bluebubbles/database/repositories/stats_repository.dart';
import 'package:bluebubbles/database/repositories/theme_repository.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _SeededIds {
  late int fcmId;
  late List<int> themeIds;
  late List<int> handleIds;
  late List<int> contactIds;
  late int dmChatId;
  late int groupChatId;
  late int deletedChatId;
  late List<int> groupOrderedHandleIds;
  late int richMessageId;
  late int sendLaterMessageId;
  late int dmLatestMessageId;
  late int groupLatestMessageId;
  late int orphanMessageId;
  late int richAttachmentId;
  late List<int> customGroupIds;
  late int totalMessages;
  late int totalAttachments;
  late int totalContactHandleLinks;
  late int totalChatHandleLinks;
  late int totalCustomGroupChatLinks;
  late DateTime groupLatestMessageDate;
}

_SeededIds _seedObjectBoxStore(String obDirPath) {
  Directory(obDirPath).createSync(recursive: true);
  final store = obx.Store(obx.getObjectBoxModel(), directory: obDirPath, maxDBSizeInKB: 128 * 1024);
  final seeded = _SeededIds();

  try {
    store.runInTransaction(obx.TxMode.write, () {
      // 1. FCMData
      final fcm = obx_io.FCMData(
        projectID: 'bb-proj-123',
        storageBucket: 'bb-proj-123.appspot.com',
        apiKey: 'AIzaSyTestKey',
        firebaseURL: 'https://bb-proj-123.firebaseio.com',
        clientID: 'client-456',
        applicationID: '1:123:android:abcdef',
      );
      seeded.fcmId = store.box<obx_io.FCMData>().put(fcm);

      // 2. Active ThemeStruct + Deprecated ThemeObject / ThemeEntry (must be skipped!)
      final validThemeJson = domain.ThemeStruct.themeDataToJson(
        domain.ThemeStruct.defaultLightThemeData,
        googleFont: 'Default',
      );
      final themes = [
        obx_io.ThemeStruct(
          name: 'Migrated Light',
          gradientBg: true,
          googleFont: 'Default',
          dbThemeData: validThemeJson,
        ),
        obx_io.ThemeStruct(
          name: 'Migrated Dark',
          gradientBg: false,
          googleFont: 'Default',
          dbThemeData: validThemeJson,
        ),
      ];
      seeded.themeIds = store.box<obx_io.ThemeStruct>().putMany(themes);

      // Seed deprecated ThemeObject & ThemeEntry to ensure migrator ignores them.
      // ignore: deprecated_member_use_from_same_package
      final legacyThemeObj = obx_io.ThemeObject(name: 'Deprecated Legacy Theme', selectedLightTheme: true);
      // ignore: deprecated_member_use_from_same_package
      store.box<obx_io.ThemeObject>().put(legacyThemeObj);
      final legacyEntry = obx_io.ThemeEntry(name: 'primary', dbColor: '0xFF0000FF', isFont: false);
      legacyEntry.themeObject.target = legacyThemeObj;
      store.box<obx_io.ThemeEntry>().put(legacyEntry);

      // 3. Handles (4 handles)
      final handles = [
        obx_io.Handle(
          originalROWID: 101,
          address: '+15551112222',
          formattedAddress: '(555) 111-2222',
          service: 'iMessage',
          country: 'US',
          defaultEmail: 'alice@example.com',
          defaultPhone: '+15551112222',
          color: 'ff1982fc',
        ),
        obx_io.Handle(
          originalROWID: 102,
          address: 'bob@example.com',
          formattedAddress: 'bob@example.com',
          service: 'iMessage',
          country: 'US',
          color: 'ff43cc47',
        ),
        obx_io.Handle(
          originalROWID: 103,
          address: '+15553334444',
          formattedAddress: '(555) 333-4444',
          service: 'SMS',
          country: 'US',
        ),
        obx_io.Handle(
          originalROWID: 104,
          address: '+15559998888',
          formattedAddress: '(555) 999-8888',
          service: 'iMessage',
          country: 'CA',
        ),
      ];
      seeded.handleIds = store.box<obx_io.Handle>().putMany(handles);

      // 4. ContactsV2 + contact_handles N:M
      final contact1 =
          obx_io.ContactV2(
              displayName: 'Alice Anderson',
              nativeContactId: 'native-alice-1',
              isNative: true,
              avatarPath: '/avatars/alice.png',
              addresses: ['15551112222', 'alice@example.com'],
              nickname: 'Ali',
              firstName: 'Alice',
              lastName: 'Anderson',
              middleName: 'Marie',
              namePrefix: 'Dr.',
              nameSuffix: 'PhD',
              company: 'Acme Labs',
            )
            ..phoneNumbers = const [obx_io.ContactPhone(number: '+15551112222', label: 'mobile')]
            ..emailAddresses = const [obx_io.ContactEmail(address: 'alice@example.com', label: 'work')];
      contact1.handles.addAll([handles[0], handles[1]]);

      final contact2 = obx_io.ContactV2(
        displayName: 'Charlie Clark',
        nativeContactId: 'server-charlie-2',
        isNative: false,
        addresses: ['15553334444'],
        firstName: 'Charlie',
        lastName: 'Clark',
      );
      contact2.handles.add(handles[2]);

      seeded.contactIds = store.box<obx_io.ContactV2>().putMany([contact1, contact2]);
      seeded.totalContactHandleLinks = 3;

      // 5. Chats + ordered chat_handles N:M
      final baseTime = DateTime.utc(2025, 3, 15, 10, 0, 0);
      final dmChat = obx_io.Chat(
        guid: 'iMessage;-;+15551112222',
        chatIdentifier: '+15551112222',
        displayName: null,
        style: 45,
        isArchived: false,
        isPinned: true,
        pinnedIndex: 0,
        hasUnreadMessage: true,
        muteType: 'mute_indiv',
        muteArgs: 'until_tomorrow',
        autoSendReadReceipts: true,
        autoSendTypingIndicators: false,
        textFieldText: 'Draft text',
        textFieldRuns: '[{"range":[0,5]}]',
        textFieldAttachments: ['/tmp/draft1.jpg', '/tmp/draft2.png'],
        lockChatName: true,
        lockChatIcon: false,
        lastReadMessageGuid: 'msg-rich-1',
        customThemeLight: 'Migrated Light',
        customThemeDark: 'Migrated Dark',
        customAvatar: '/custom/dm_avatar.jpg',
        customBackground: '/custom/dm_bg.jpg',
        wallpaperType: 'dynamic',
        dynamicWallpaperId: 'aurora-v1',
        dynamicWallpaperConfig: '{"speed":1.2}',
        knownGroupPhotoGuid: 'photo-guid-dm',
      );

      final groupChat = obx_io.Chat(
        guid: 'iMessage;+;chat_group_42',
        chatIdentifier: 'chat_group_42',
        displayName: 'Weekend Crew',
        style: 43,
        isArchived: false,
        isPinned: false,
        hasUnreadMessage: false,
        lockChatName: false,
        lockChatIcon: true,
      );

      final deletedChat = obx_io.Chat(
        guid: 'SMS;-;+15553334444',
        chatIdentifier: '+15553334444',
        style: 45,
        isArchived: true,
        dateDeleted: baseTime.subtract(const Duration(days: 5)),
      );

      final chatBox = store.box<obx_io.Chat>();
      chatBox.putMany([dmChat, groupChat, deletedChat]);
      seeded.dmChatId = dmChat.id!;
      seeded.groupChatId = groupChat.id!;
      seeded.deletedChatId = deletedChat.id!;

      // Link handles in an intentionally non-ascending ID order to test sortOrder preservation!
      dmChat.handles.add(handles[0]);
      dmChat.handles.applyToDb();

      final orderedGroupHandles = [handles[3], handles[1], handles[0], handles[2]];
      groupChat.handles.addAll(orderedGroupHandles);
      groupChat.handles.applyToDb();
      // ObjectBox stores ToMany relations sorted by target ID; record the exact read order from ObjectBox.
      final reloadedGroup = chatBox.get(groupChat.id!)!;
      seeded.groupOrderedHandleIds = reloadedGroup.handles.map((h) => h.id!).toList();

      deletedChat.handles.add(handles[2]);
      deletedChat.handles.applyToDb();
      seeded.totalChatHandleLinks = 1 + 4 + 1;

      // 6. Messages (>1,000 rows to exercise multi-chunk 1,000-row streaming!)
      final allMessages = <obx_io.Message>[];

      // Rich message exercising every persisted column + JSON payloads.
      final richMessage = obx_io.Message(
        originalROWID: 5001,
        guid: 'msg-rich-1',
        handleId: handles[0].originalROWID,
        otherHandle: 99,
        text: 'Quantum entanglement notes for the astrophysics symposium',
        subject: 'Symposium Agenda',
        country: 'US',
        dateCreated: baseTime,
        dateRead: baseTime.add(const Duration(minutes: 2)),
        dateDelivered: baseTime.add(const Duration(seconds: 5)),
        isDelievered: true,
        isFromMe: false,
        hasDdResults: true,
        datePlayed: baseTime.add(const Duration(minutes: 3)),
        hasEffectPlayed: true,
        itemType: 0,
        groupTitle: 'Old Title',
        groupActionType: 1,
        balloonBundleId: 'com.apple.messages.URLBalloonProvider',
        associatedMessageGuid: 'p:0/parent-guid',
        associatedMessagePart: 0,
        associatedMessageType: 'emoji',
        associatedMessageEmoji: '🔥',
        expressiveSendStyleId: 'com.apple.messages.effect.CKConfettiEffect',
        scheduleType: 0,
        scheduleState: 0,
        hasAttachments: true,
        hasReactions: true,
        threadOriginatorGuid: 'thread-root-guid',
        threadOriginatorPart: '0:0:5',
        hasApplePayloadData: true,
        dateEdited: baseTime.add(const Duration(minutes: 4)),
        wasDeliveredQuietly: true,
        didNotifyRecipient: true,
        isBookmarked: true,
        error: 0,
        errorMessage: null,
        attributedBody: [
          AttributedBody(
            string: 'Quantum entanglement notes',
            runs: [
              Run(
                range: [0, 7],
                attributes: Attributes(messagePart: 0, mention: '+15551112222'),
              ),
            ],
          ),
        ],
        messageSummaryInfo: [
          MessageSummaryInfo(
            retractedParts: [1],
            editedContent: {
              '0': [
                EditedContent(
                  date: 1742032800.0,
                  text: Content(
                    values: [AttributedBody(string: 'Initial draft', runs: [])],
                  ),
                ),
              ],
            },
            originalTextRange: {
              '0': [0, 13],
            },
            editedParts: [0],
          ),
        ],
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [
            UrlPreviewData(
              url: 'https://example.org/symposium',
              title: 'Astrophysics Symposium',
              summary: 'Annual keynote notes',
              siteName: 'Example Science',
            ),
          ],
        ),
        metadata: {'customFlag': true, 'score': 42},
      );
      richMessage.bigEmoji = false;
      richMessage.chat.target = dmChat;
      richMessage.handleRelation.target = handles[0];
      allMessages.add(richMessage);

      // Send Later message (scheduleType = 2, scheduleState = 1).
      final sendLaterMsg = obx_io.Message(
        originalROWID: 5002,
        guid: 'msg-send-later-1',
        handleId: 0,
        text: 'Scheduled birthday greeting',
        dateCreated: baseTime.add(const Duration(hours: 12)),
        isFromMe: true,
        scheduleType: 2,
        scheduleState: 1,
        error: 12,
        errorMessage: 'Pending schedule',
      );
      sendLaterMsg.chat.target = dmChat;
      allMessages.add(sendLaterMsg);

      // Soft-deleted message containing searchable keyword (FTS search must exclude deleted rows).
      final deletedSearchMsg = obx_io.Message(
        originalROWID: 5003,
        guid: 'msg-deleted-search',
        text: 'Quantum secret that was deleted',
        dateCreated: baseTime.add(const Duration(minutes: 1)),
        dateDeleted: baseTime.add(const Duration(minutes: 5)),
        isFromMe: true,
      );
      deletedSearchMsg.chat.target = dmChat;
      allMessages.add(deletedSearchMsg);

      // Orphaned message (no chat, no handle) to verify nullable FKs.
      final orphanMsg = obx_io.Message(
        originalROWID: 5004,
        guid: 'msg-orphan-1',
        text: 'Detached preview message',
        dateCreated: baseTime.add(const Duration(minutes: 6)),
        isFromMe: true,
      );
      allMessages.add(orphanMsg);

      // Bulk messages to exceed 1,000-row chunk boundary (1,150 bulk + 4 above = 1,154 messages).
      obx_io.Message? lastDmMessage;
      obx_io.Message? lastGroupMessage;
      for (var i = 0; i < 1150; i++) {
        final inGroup = i.isOdd;
        final createdAt = baseTime.add(Duration(minutes: 10 + i));
        final msg = obx_io.Message(
          originalROWID: 6000 + i,
          guid: 'msg-bulk-$i',
          handleId: inGroup ? handles[1].originalROWID : 0,
          text: i == 1149 ? 'Final rendezvous at the observatory telescope' : 'Bulk conversation message #$i',
          dateCreated: createdAt,
          isFromMe: !inGroup,
          hasAttachments: i < 1049,
        );
        msg.chat.target = inGroup ? groupChat : dmChat;
        if (inGroup) {
          msg.handleRelation.target = handles[1];
          lastGroupMessage = msg;
        } else {
          lastDmMessage = msg;
        }
        allMessages.add(msg);
      }

      store.box<obx_io.Message>().putMany(allMessages);
      seeded.richMessageId = richMessage.id!;
      seeded.sendLaterMessageId = sendLaterMsg.id!;
      seeded.orphanMessageId = orphanMsg.id!;
      seeded.dmLatestMessageId = lastDmMessage!.id!;
      seeded.groupLatestMessageId = lastGroupMessage!.id!;
      seeded.groupLatestMessageDate = lastGroupMessage.dateCreated!;
      seeded.totalMessages = allMessages.length;

      // Wire dbLatestMessage:
      // - dmChat has BOTH dbLatestMessage and dbOnlyLatestMessageDate set.
      dmChat.dbLatestMessage.target = lastDmMessage;
      dmChat.dbOnlyLatestMessageDate = lastDmMessage.dateCreated;
      // - groupChat has ONLY dbLatestMessage set (dbOnlyLatestMessageDate intentionally null to verify backfill!).
      groupChat.dbLatestMessage.target = lastGroupMessage;
      groupChat.dbOnlyLatestMessageDate = null;
      chatBox.putMany([dmChat, groupChat]);

      // 7. Attachments (>1,000 rows to exercise multi-chunk 1,000-row streaming!)
      final allAttachments = <obx_io.Attachment>[];
      final richAtt = obx_io.Attachment(
        originalROWID: 9001,
        guid: 'att-rich-1',
        uti: 'public.heic',
        mimeType: 'image/heic',
        isOutgoing: false,
        transferName: 'IMG_4242.HEIC',
        totalBytes: 2456789,
        height: 3024,
        width: 4032,
        webUrl: 'https://cdn.example.org/img_4242.heic',
        hasLivePhoto: true,
        isDownloaded: true,
        metadata: {'caption': 'Night sky', 'verified': true},
        exif: {'Make': 'Apple', 'Model': 'iPhone 16 Pro', 'ISO': 800},
        stickerPlacement: {'x': 0.25, 'y': 0.75, 'scale': 1.5, 'rotation': 0.1},
      );
      richAtt.message.target = richMessage;
      allAttachments.add(richAtt);

      for (var i = 0; i < 1049; i++) {
        final att = obx_io.Attachment(
          originalROWID: 10000 + i,
          guid: 'att-bulk-$i',
          uti: 'public.jpeg',
          mimeType: 'image/jpeg',
          isOutgoing: i.isEven,
          transferName: 'photo_$i.jpg',
          totalBytes: 10000 + i,
          width: 1920,
          height: 1080,
          isDownloaded: i % 2 == 0,
        );
        att.message.target = allMessages[4 + i];
        allAttachments.add(att);
      }

      store.box<obx_io.Attachment>().putMany(allAttachments);
      seeded.richAttachmentId = richAtt.id!;
      seeded.totalAttachments = allAttachments.length;

      // 8. CustomGroups + custom_group_chats N:M
      final groupA = obx_io.CustomGroup(name: 'VIPs', sortOrder: 0, showUnreadBadge: true);
      groupA.chats.addAll([dmChat, groupChat]);

      final groupB = obx_io.CustomGroup(name: 'Archive Watch', sortOrder: 1, showUnreadBadge: false);
      groupB.chats.add(deletedChat);

      seeded.customGroupIds = store.box<obx_io.CustomGroup>().putMany([groupA, groupB]);
      seeded.totalCustomGroupChatLinks = 3;
    });
  } finally {
    store.close();
  }

  return seeded;
}

void main() {
  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('bb_obx_drift_migration_test_');
  });

  tearDown(() {
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  test('E2E migration transfers all 8 active entities, 3 N:M relations, FTS5 index, and archives backup', () async {
    final appDocDir = tempRoot.path;
    final obDir = p.join(appDocDir, 'objectbox');
    final seeded = _seedObjectBoxStore(obDir);

    // Detection before migration
    expect(await ObjectBoxToDriftMigrator.hasLegacyStore(appDocDir), isTrue);
    expect(await ObjectBoxToDriftMigrator.hasLegacyBackup(appDocDir), isFalse);
    expect(await ObjectBoxToDriftMigrator.getLegacyBackupSizeBytes(appDocDir), 0);
    expect(await ObjectBoxToDriftMigrator.needsMigration(appDocDir, driftMigrationMarkedComplete: false), isTrue);
    expect(await ObjectBoxToDriftMigrator.needsMigration(appDocDir, driftMigrationMarkedComplete: true), isFalse);

    // Run migration and capture progress stream
    final progressEvents = <MigrationProgress>[];
    final result = await ObjectBoxToDriftMigrator.migrate(appDocDirPath: appDocDir, onProgress: progressEvents.add);

    expect(result.success, isTrue, reason: 'Migration failed: ${result.error}\n${result.stackTrace}');
    expect(result.error, isNull);
    expect(result.stackTrace, isNull);

    // Verify progress monotonicity and stage coverage
    expect(progressEvents, isNotEmpty);
    expect(progressEvents.first.stage, MigrationStage.opening);
    expect(progressEvents.last.stage, MigrationStage.done);
    expect(progressEvents.last.overallFraction, 1.0);
    for (var i = 1; i < progressEvents.length; i++) {
      expect(
        progressEvents[i].overallFraction,
        greaterThanOrEqualTo(progressEvents[i - 1].overallFraction),
        reason: 'overallFraction regressed at event $i: ${progressEvents[i - 1]} -> ${progressEvents[i]}',
      );
    }
    final seenStages = progressEvents.map((e) => e.stage).toSet();
    expect(
      seenStages,
      containsAll([
        MigrationStage.opening,
        MigrationStage.fcmData,
        MigrationStage.themes,
        MigrationStage.handles,
        MigrationStage.contacts,
        MigrationStage.chats,
        MigrationStage.messages,
        MigrationStage.attachments,
        MigrationStage.latestMessages,
        MigrationStage.customGroups,
        MigrationStage.rebuildingSearchIndex,
        MigrationStage.verifying,
        MigrationStage.finalizing,
        MigrationStage.done,
      ]),
    );

    // Verify migratedCounts
    expect(result.migratedCounts, {
      'fcm_data': 1,
      'themes': 2, // Deprecated ThemeObject & ThemeEntry skipped!
      'handles': 4,
      'contacts_v2': 2,
      'contact_handles': seeded.totalContactHandleLinks,
      'chats': 3,
      'chat_handles': seeded.totalChatHandleLinks,
      'messages': seeded.totalMessages,
      'attachments': seeded.totalAttachments,
      'custom_groups': 2,
      'custom_group_chats': seeded.totalCustomGroupChatLinks,
    });

    // Verify filesystem state after migration
    final finalDbPath = p.join(appDocDir, driftDbFilename);
    final tmpDbPath = p.join(appDocDir, driftDbTempFilename);
    expect(File(finalDbPath).existsSync(), isTrue);
    expect(File(tmpDbPath).existsSync(), isFalse);
    expect(File('$tmpDbPath-wal').existsSync(), isFalse);
    expect(File('$tmpDbPath-shm').existsSync(), isFalse);
    expect(Directory(obDir).existsSync(), isFalse);
    expect(Directory(p.join(appDocDir, 'objectbox.bak')).existsSync(), isTrue);
    expect(await ObjectBoxToDriftMigrator.hasLegacyStore(appDocDir), isFalse);
    expect(await ObjectBoxToDriftMigrator.hasLegacyBackup(appDocDir), isTrue);
    expect(await ObjectBoxToDriftMigrator.getLegacyBackupSizeBytes(appDocDir), greaterThan(0));
    expect(await ObjectBoxToDriftMigrator.needsMigration(appDocDir, driftMigrationMarkedComplete: false), isFalse);

    // Open produced Drift DB and validate through Repositories
    final db = await AppDatabase.open(dbPath: finalDbPath, enableIsolateSharing: false);
    try {
      final fcmRepo = FcmRepository(db);
      final themeRepo = ThemeRepository(db);
      final handleRepo = HandleRepository(db);
      final contactRepo = ContactRepository(db);
      final chatRepo = ChatRepository(db);
      final messageRepo = MessageRepository(db);
      final attachmentRepo = AttachmentRepository(db);
      final customGroupRepo = CustomGroupRepository(db);
      final statsRepo = StatsRepository(db);

      // Global counts (StatsRepository counts non-deleted chats & messages)
      final globalCounts = await statsRepo.getGlobalCounts();
      expect(globalCounts.chats, 2); // 2 active + 1 soft-deleted = 3 total
      expect((await chatRepo.getAllChats()).length, 3);
      expect(globalCounts.messages, seeded.totalMessages - 1); // 1 soft-deleted message
      expect(globalCounts.attachments, seeded.totalAttachments);
      expect(globalCounts.handles, 4);
      expect(globalCounts.contacts, 2);

      // 1. FCMData
      final migratedFcm = await fcmRepo.getFcmData();
      expect(migratedFcm, isNotNull);
      expect(migratedFcm!.id, seeded.fcmId);
      expect(migratedFcm.projectID, 'bb-proj-123');
      expect(migratedFcm.storageBucket, 'bb-proj-123.appspot.com');
      expect(migratedFcm.apiKey, 'AIzaSyTestKey');
      expect(migratedFcm.firebaseURL, 'https://bb-proj-123.firebaseio.com');
      expect(migratedFcm.clientID, 'client-456');
      expect(migratedFcm.applicationID, '1:123:android:abcdef');

      // 2. Themes (verify deprecated ThemeObject / ThemeEntry skipped)
      final migratedThemes = await themeRepo.getAll();
      expect(migratedThemes.length, 2);
      expect(migratedThemes.map((t) => t.name), containsAll(['Migrated Light', 'Migrated Dark']));
      expect(migratedThemes.any((t) => t.name.contains('Deprecated')), isFalse);
      final lightTheme = migratedThemes.firstWhere((t) => t.name == 'Migrated Light');
      expect(lightTheme.id, seeded.themeIds[0]);
      expect(lightTheme.gradientBg, isTrue);
      expect(lightTheme.googleFont, 'Default');

      // 3. Handles
      final migratedHandles = await handleRepo.getAll();
      expect(migratedHandles.length, 4);
      final aliceHandle = await handleRepo.findById(seeded.handleIds[0]);
      expect(aliceHandle, isNotNull);
      expect(aliceHandle!.originalROWID, 101);
      expect(aliceHandle.address, '+15551112222');
      expect(aliceHandle.formattedAddress, '(555) 111-2222');
      expect(aliceHandle.service, 'iMessage');
      expect(aliceHandle.uniqueAddressAndService, '+15551112222/iMessage');
      expect(aliceHandle.country, 'US');
      expect(aliceHandle.defaultEmail, 'alice@example.com');
      expect(aliceHandle.defaultPhone, '+15551112222');
      expect(aliceHandle.color, 'ff1982fc');

      // 4. ContactsV2 + contact_handles
      final migratedContacts = await contactRepo.getAll(hydrateHandles: true);
      expect(migratedContacts.length, 2);
      final aliceContact = migratedContacts.firstWhere((c) => c.nativeContactId == 'native-alice-1');
      expect(aliceContact.id, seeded.contactIds[0]);
      expect(aliceContact.displayName, 'Alice Anderson');
      expect(aliceContact.isNative, isTrue);
      expect(aliceContact.avatarPath, '/avatars/alice.png');
      expect(aliceContact.addresses, ['15551112222', 'alice@example.com']);
      expect(aliceContact.nickname, 'Ali');
      expect(aliceContact.firstName, 'Alice');
      expect(aliceContact.lastName, 'Anderson');
      expect(aliceContact.middleName, 'Marie');
      expect(aliceContact.namePrefix, 'Dr.');
      expect(aliceContact.nameSuffix, 'PhD');
      expect(aliceContact.company, 'Acme Labs');
      expect(aliceContact.phoneNumbers, [const domain.ContactPhone(number: '+15551112222', label: 'mobile')]);
      expect(aliceContact.emailAddresses, [const domain.ContactEmail(address: 'alice@example.com', label: 'work')]);
      expect(aliceContact.handleIds, unorderedEquals([seeded.handleIds[0], seeded.handleIds[1]]));
      expect(aliceContact.handles.map((h) => h.id), unorderedEquals([seeded.handleIds[0], seeded.handleIds[1]]));

      // 5. Chats + chat_handles (ordered!) + latestMessageId & latestMessageDate backfill
      final migratedDm = await chatRepo.findById(seeded.dmChatId);
      expect(migratedDm, isNotNull);
      expect(migratedDm!.guid, 'iMessage;-;+15551112222');
      expect(migratedDm.isPinned, isTrue);
      expect(migratedDm.pinIndex, 0);
      expect(migratedDm.hasUnreadMessage, isTrue);
      expect(migratedDm.muteType, 'mute_indiv');
      expect(migratedDm.muteArgs, 'until_tomorrow');
      expect(migratedDm.autoSendReadReceipts, isTrue);
      expect(migratedDm.autoSendTypingIndicators, isFalse);
      expect(migratedDm.textFieldText, 'Draft text');
      expect(migratedDm.textFieldRuns, '[{"range":[0,5]}]');
      expect(migratedDm.textFieldAttachments, ['/tmp/draft1.jpg', '/tmp/draft2.png']);
      expect(migratedDm.lockChatName, isTrue);
      expect(migratedDm.lockChatIcon, isFalse);
      expect(migratedDm.lastReadMessageGuid, 'msg-rich-1');
      expect(migratedDm.customThemeLight, 'Migrated Light');
      expect(migratedDm.customThemeDark, 'Migrated Dark');
      expect(migratedDm.customAvatarPath, '/custom/dm_avatar.jpg');
      expect(migratedDm.customBackgroundPath, '/custom/dm_bg.jpg');
      expect(migratedDm.wallpaperType, 'dynamic');
      expect(migratedDm.dynamicWallpaperId, 'aurora-v1');
      expect(migratedDm.dynamicWallpaperConfig, '{"speed":1.2}');
      expect(migratedDm.knownGroupPhotoGuid, 'photo-guid-dm');
      expect(migratedDm.latestMessageId, seeded.dmLatestMessageId);
      expect(migratedDm.latestMessage?.id, seeded.dmLatestMessageId);
      expect(migratedDm.latestMessageDate, isNotNull);

      final migratedGroup = await chatRepo.findById(seeded.groupChatId);
      expect(migratedGroup, isNotNull);
      expect(migratedGroup!.displayName, 'Weekend Crew');
      expect(migratedGroup.style, 43);
      expect(migratedGroup.lockChatIcon, isTrue);
      // Verify exact chat_handles sort_order preservation (0..n-1) matching ObjectBox read order!
      expect(migratedGroup.handles.map((h) => h.id).toList(), orderedEquals(seeded.groupOrderedHandleIds));
      final groupHandleLinks = await (db.select(
        db.chatHandlesTable,
      )..where((t) => t.chatId.equals(seeded.groupChatId))).get();
      groupHandleLinks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(groupHandleLinks.map((r) => r.sortOrder).toList(), [0, 1, 2, 3]);
      expect(groupHandleLinks.map((r) => r.handleId).toList(), orderedEquals(seeded.groupOrderedHandleIds));
      // Verify latestMessageId and latestMessageDate backfilled from dbLatestMessage.target.dateCreated
      expect(migratedGroup.latestMessageId, seeded.groupLatestMessageId);
      expect(migratedGroup.latestMessage?.id, seeded.groupLatestMessageId);
      expect(
        migratedGroup.latestMessageDate?.millisecondsSinceEpoch,
        seeded.groupLatestMessageDate.millisecondsSinceEpoch,
      );

      final migratedDeletedChat = await chatRepo.findById(seeded.deletedChatId);
      expect(migratedDeletedChat, isNotNull);
      expect(migratedDeletedChat!.isArchived, isTrue);
      expect(migratedDeletedChat.dateDeleted, isNotNull);

      // 6. Messages (rich fields, scheduleType/scheduleState, JSON payloads, orphan nullable FK)
      final migratedRichMsg = await messageRepo.findById(seeded.richMessageId);
      expect(migratedRichMsg, isNotNull);
      expect(migratedRichMsg!.guid, 'msg-rich-1');
      expect(migratedRichMsg.originalROWID, 5001);
      expect(migratedRichMsg.chatId, seeded.dmChatId);
      expect(migratedRichMsg.handleFk, seeded.handleIds[0]);
      expect(migratedRichMsg.handle?.address, '+15551112222');
      expect(migratedRichMsg.otherHandle, 99);
      expect(migratedRichMsg.text, 'Quantum entanglement notes for the astrophysics symposium');
      expect(migratedRichMsg.subject, 'Symposium Agenda');
      expect(migratedRichMsg.country, 'US');
      expect(migratedRichMsg.isDelivered, isTrue);
      expect(migratedRichMsg.isFromMe, isFalse);
      expect(migratedRichMsg.hasDdResults, isTrue);
      expect(migratedRichMsg.dateRead, isNotNull);
      expect(migratedRichMsg.dateDelivered, isNotNull);
      expect(migratedRichMsg.datePlayed, isNotNull);
      expect(migratedRichMsg.dateEdited, isNotNull);
      expect(migratedRichMsg.hasEffectPlayed, isTrue);
      expect(migratedRichMsg.groupTitle, 'Old Title');
      expect(migratedRichMsg.groupActionType, 1);
      expect(migratedRichMsg.balloonBundleId, 'com.apple.messages.URLBalloonProvider');
      expect(migratedRichMsg.associatedMessageGuid, 'p:0/parent-guid');
      expect(migratedRichMsg.associatedMessagePart, 0);
      expect(migratedRichMsg.associatedMessageType, 'emoji');
      expect(migratedRichMsg.associatedMessageEmoji, '🔥');
      expect(migratedRichMsg.expressiveSendStyleId, 'com.apple.messages.effect.CKConfettiEffect');
      expect(migratedRichMsg.hasAttachments, isTrue);
      expect(migratedRichMsg.hasReactions, isTrue);
      expect(migratedRichMsg.threadOriginatorGuid, 'thread-root-guid');
      expect(migratedRichMsg.threadOriginatorPart, '0:0:5');
      expect(migratedRichMsg.bigEmoji, isFalse);
      expect(migratedRichMsg.hasApplePayloadData, isTrue);
      expect(migratedRichMsg.wasDeliveredQuietly, isTrue);
      expect(migratedRichMsg.didNotifyRecipient, isTrue);
      expect(migratedRichMsg.isBookmarked, isTrue);
      expect(migratedRichMsg.attributedBody.length, 1);
      expect(migratedRichMsg.attributedBody.first.string, 'Quantum entanglement notes');
      expect(migratedRichMsg.attributedBody.first.runs.first.attributes?.mention, '+15551112222');
      expect(migratedRichMsg.messageSummaryInfo.length, 1);
      expect(migratedRichMsg.messageSummaryInfo.first.retractedParts, [1]);
      expect(migratedRichMsg.messageSummaryInfo.first.editedParts, [0]);
      expect(migratedRichMsg.payloadData?.type, PayloadType.url);
      expect(migratedRichMsg.payloadData?.urlData?.first.title, 'Astrophysics Symposium');
      expect(migratedRichMsg.metadata, {'customFlag': true, 'score': 42});
      expect(migratedRichMsg.attachments.length, 1);
      expect(migratedRichMsg.attachments.first.id, seeded.richAttachmentId);

      // Send Later fields
      final sendLaterMessages = await messageRepo.findSendLaterMessages();
      expect(sendLaterMessages.length, 1);
      expect(sendLaterMessages.first.id, seeded.sendLaterMessageId);
      expect(sendLaterMessages.first.scheduleType, 2);
      expect(sendLaterMessages.first.scheduleState, 1);
      expect(sendLaterMessages.first.error, 12);
      expect(sendLaterMessages.first.errorMessage, 'Pending schedule');

      // Orphaned message (null chatId, null handleFk)
      final migratedOrphan = await messageRepo.findById(seeded.orphanMessageId);
      expect(migratedOrphan, isNotNull);
      expect(migratedOrphan!.chatId, isNull);
      expect(migratedOrphan.handleFk, isNull);

      // 7. Attachments (rich fields including metadata, exif, stickerPlacement)
      final migratedRichAtt = await attachmentRepo.findById(seeded.richAttachmentId);
      expect(migratedRichAtt, isNotNull);
      expect(migratedRichAtt!.guid, 'att-rich-1');
      expect(migratedRichAtt.originalROWID, 9001);
      expect(migratedRichAtt.messageId, seeded.richMessageId);
      expect(migratedRichAtt.uti, 'public.heic');
      expect(migratedRichAtt.mimeType, 'image/heic');
      expect(migratedRichAtt.isOutgoing, isFalse);
      expect(migratedRichAtt.transferName, 'IMG_4242.HEIC');
      expect(migratedRichAtt.totalBytes, 2456789);
      expect(migratedRichAtt.height, 3024);
      expect(migratedRichAtt.width, 4032);
      expect(migratedRichAtt.webUrl, 'https://cdn.example.org/img_4242.heic');
      expect(migratedRichAtt.hasLivePhoto, isTrue);
      expect(migratedRichAtt.isDownloaded, isTrue);
      expect(migratedRichAtt.metadata, {'caption': 'Night sky', 'verified': true});
      expect(migratedRichAtt.exif, {'Make': 'Apple', 'Model': 'iPhone 16 Pro', 'ISO': 800});
      expect(migratedRichAtt.stickerPlacement, {'x': 0.25, 'y': 0.75, 'scale': 1.5, 'rotation': 0.1});

      // 8. CustomGroups + custom_group_chats
      final migratedGroups = await customGroupRepo.getAll();
      expect(migratedGroups.length, 2);
      expect(migratedGroups[0].id, seeded.customGroupIds[0]);
      expect(migratedGroups[0].name, 'VIPs');
      expect(migratedGroups[0].sortOrder, 0);
      expect(migratedGroups[0].showUnreadBadge, isTrue);
      expect(migratedGroups[0].chatIds, unorderedEquals([seeded.dmChatId, seeded.groupChatId]));

      expect(migratedGroups[1].id, seeded.customGroupIds[1]);
      expect(migratedGroups[1].name, 'Archive Watch');
      expect(migratedGroups[1].sortOrder, 1);
      expect(migratedGroups[1].showUnreadBadge, isFalse);
      expect(migratedGroups[1].chatIds, [seeded.deletedChatId]);

      // 9. FTS5 search index rebuilt & live triggers restored!
      final quantumHits = await messageRepo.searchMessages('Quantum');
      // Only the non-deleted rich message should match (soft-deleted 'Quantum secret' is filtered out).
      expect(quantumHits.map((m) => m.id), [seeded.richMessageId]);

      // Search by subject column
      final subjectHits = await messageRepo.searchMessages('Symposium');
      expect(subjectHits.map((m) => m.id), [seeded.richMessageId]);

      // Search across chunk-2 bulk messages
      final telescopeHits = await messageRepo.searchMessages('observatory telescope');
      expect(telescopeHits.length, 1);
      expect(telescopeHits.first.id, seeded.groupLatestMessageId);

      // Verify post-migration inserts work (AUTOINCREMENT sequence & recreated FTS5 insert trigger!)
      final postMigrationSaved = await messageRepo.upsertMessage(
        migratedOrphan.copyWith(id: null, guid: 'post-migration-msg-1', text: 'Freshly indexed supernova update'),
      );
      expect(postMigrationSaved.id, greaterThan(seeded.totalMessages));
      final supernovaHits = await messageRepo.searchMessages('supernova');
      expect(supernovaHits.map((m) => m.guid), ['post-migration-msg-1']);
    } finally {
      await db.close();
    }

    // 10. Backup delete helper reclaims objectbox.bak cleanly
    await ObjectBoxToDriftMigrator.deleteLegacyBackup(appDocDir);
    expect(await ObjectBoxToDriftMigrator.hasLegacyBackup(appDocDir), isFalse);
    expect(await ObjectBoxToDriftMigrator.getLegacyBackupSizeBytes(appDocDir), 0);
  });

  test('archiveLegacyObjectBoxStore replaces existing objectbox.bak cleanly', () async {
    final appDocDir = tempRoot.path;
    final obDir = Directory(p.join(appDocDir, 'objectbox'))..createSync(recursive: true);
    File(p.join(obDir.path, 'data.mdb')).writeAsBytesSync([1, 2, 3, 4, 5]);

    final existingBak = Directory(p.join(appDocDir, 'objectbox.bak'))..createSync(recursive: true);
    File(p.join(existingBak.path, 'stale.txt')).writeAsStringSync('old backup');

    await ObjectBoxToDriftMigrator.archiveLegacyStore(appDocDir);

    expect(obDir.existsSync(), isFalse);
    expect(existingBak.existsSync(), isTrue);
    expect(File(p.join(existingBak.path, 'stale.txt')).existsSync(), isFalse);
    expect(File(p.join(existingBak.path, 'data.mdb')).readAsBytesSync(), [1, 2, 3, 4, 5]);
    expect(await ObjectBoxToDriftMigrator.getLegacyBackupSizeBytes(appDocDir), 5);
  });

  test('rollback safety: corrupted ObjectBox store leaves objectbox/ intact and cleans up temp DB files', () async {
    final appDocDir = tempRoot.path;
    final obDir = Directory(p.join(appDocDir, 'objectbox'))..createSync(recursive: true);
    final corruptedBytes = List<int>.filled(4096, 0xAB);
    final dataFile = File(p.join(obDir.path, 'data.mdb'))..writeAsBytesSync(corruptedBytes);

    // Also plant stale staging files to ensure they get cleaned up on failure.
    final tmpPath = p.join(appDocDir, driftDbTempFilename);
    File(tmpPath).writeAsStringSync('stale tmp');
    File('$tmpPath-wal').writeAsStringSync('stale wal');
    File('$tmpPath-shm').writeAsStringSync('stale shm');

    final progressEvents = <MigrationProgress>[];
    final result = await ObjectBoxToDriftMigrator.migrate(appDocDirPath: appDocDir, onProgress: progressEvents.add);

    expect(result.success, isFalse);
    expect(result.error, isNotNull);
    expect(result.migratedCounts, isEmpty);
    expect(progressEvents.last.stage, MigrationStage.failed);

    // Staging and final Drift files must NOT exist after rollback.
    expect(File(tmpPath).existsSync(), isFalse);
    expect(File('$tmpPath-wal').existsSync(), isFalse);
    expect(File('$tmpPath-shm').existsSync(), isFalse);
    expect(File(p.join(appDocDir, driftDbFilename)).existsSync(), isFalse);

    // Original ObjectBox store must remain untouched and NOT archived.
    expect(obDir.existsSync(), isTrue);
    expect(dataFile.readAsBytesSync(), corruptedBytes);
    expect(await ObjectBoxToDriftMigrator.hasLegacyBackup(appDocDir), isFalse);
  });

  test('fails gracefully when legacy ObjectBox store is missing or empty', () async {
    final appDocDir = tempRoot.path;

    // Missing directory
    expect(await ObjectBoxToDriftMigrator.hasLegacyStore(appDocDir), isFalse);
    final missingResult = await ObjectBoxToDriftMigrator.migrate(appDocDirPath: appDocDir);
    expect(missingResult.success, isFalse);
    expect(missingResult.error, isNotNull);

    // Empty 0-byte data.mdb
    final obDir = Directory(p.join(appDocDir, 'objectbox'))..createSync(recursive: true);
    File(p.join(obDir.path, 'data.mdb')).createSync();
    expect(await ObjectBoxToDriftMigrator.hasLegacyStore(appDocDir), isFalse);
    expect(await ObjectBoxToDriftMigrator.needsMigration(appDocDir, driftMigrationMarkedComplete: false), isFalse);
  });
}
