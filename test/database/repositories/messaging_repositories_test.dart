import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/helpers/types/constants.dart' show PayloadType;
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ChatRepository chatRepo;
  late MessageRepository messageRepo;
  late AttachmentRepository attachmentRepo;

  setUp(() {
    db = AppDatabase.inMemory();
    chatRepo = DriftChatRepository(db);
    messageRepo = DriftMessageRepository(db);
    attachmentRepo = DriftAttachmentRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> insertHandle({
    required String address,
    String service = 'iMessage',
    int? originalRowid,
    String? formattedAddress,
  }) {
    return db
        .into(db.handlesTable)
        .insert(
          HandlesTableCompanion.insert(
            originalRowid: Value(originalRowid),
            uniqueAddressAndService: '$address/$service',
            address: address,
            service: Value(service),
            formattedAddress: Value(formattedAddress),
          ),
        );
  }

  Future<int> insertContact({
    required String nativeId,
    required String displayName,
    bool isNative = true,
    List<int> handleIds = const [],
  }) async {
    final contactId = await db
        .into(db.contactsV2Table)
        .insert(
          ContactsV2TableCompanion.insert(
            nativeContactId: nativeId,
            displayName: displayName,
            isNative: Value(isNative),
          ),
        );
    for (final handleId in handleIds) {
      await db
          .into(db.contactHandlesTable)
          .insert(ContactHandlesTableCompanion.insert(contactId: contactId, handleId: handleId));
    }
    return contactId;
  }

  group('Messaging mappers round-trip', () {
    test('persists and restores full Chat, Message, and Attachment fields without data loss', () async {
      final createdAt = DateTime.fromMillisecondsSinceEpoch(1700000100123);
      final deliveredAt = DateTime.fromMillisecondsSinceEpoch(1700000105456);
      final readAt = DateTime.fromMillisecondsSinceEpoch(1700000110789);
      final editedAt = DateTime.fromMillisecondsSinceEpoch(1700000120000);
      final playedAt = DateTime.fromMillisecondsSinceEpoch(1700000130000);

      final savedChat = await chatRepo.upsertChat(
        Chat(
          guid: 'iMessage;-;+15550001111',
          chatIdentifier: '+15550001111',
          displayName: 'Project Alpha',
          style: 43,
          isArchived: true,
          isPinned: true,
          pinIndex: 2,
          hasUnreadMessage: true,
          muteType: 'mute',
          muteArgs: 'forever',
          autoSendReadReceipts: true,
          autoSendTypingIndicators: false,
          textFieldText: 'Draft text',
          textFieldRuns: '[{"start":0,"end":5}]',
          textFieldAttachments: ['/tmp/draft1.jpg', '/tmp/draft2.png'],
          latestMessageDate: createdAt,
          lockChatName: true,
          lockChatIcon: true,
          lastReadMessageGuid: 'msg-prev',
          customThemeLight: 'light-1',
          customThemeDark: 'dark-1',
          customAvatarPath: '/avatars/a.png',
          customBackgroundPath: '/bg/b.png',
          wallpaperType: 'dynamic',
          dynamicWallpaperId: 'aurora',
          dynamicWallpaperConfig: '{"speed":1}',
          knownGroupPhotoGuid: 'photo-guid-1',
        ),
      );

      expect(savedChat.id, isNotNull);
      expect(savedChat.displayName, 'Project Alpha');
      expect(savedChat.style, 43);
      expect(savedChat.isArchived, isTrue);
      expect(savedChat.isPinned, isTrue);
      expect(savedChat.pinIndex, 2);
      expect(savedChat.hasUnreadMessage, isTrue);
      expect(savedChat.textFieldAttachments, ['/tmp/draft1.jpg', '/tmp/draft2.png']);
      expect(savedChat.latestMessageDate?.millisecondsSinceEpoch, createdAt.millisecondsSinceEpoch);
      expect(savedChat.lockChatName, isTrue);
      expect(savedChat.lockChatIcon, isTrue);
      expect(savedChat.wallpaperType, 'dynamic');
      expect(savedChat.dynamicWallpaperId, 'aurora');
      expect(savedChat.knownGroupPhotoGuid, 'photo-guid-1');

      final handleId = await insertHandle(address: '+15550001111', originalRowid: 99);

      final savedMsg = await messageRepo.upsertMessage(
        Message(
          originalROWID: 500,
          guid: 'msg-full-1',
          chatId: savedChat.id,
          handleFk: handleId,
          handleId: 99,
          otherHandle: 100,
          text: 'Hello world',
          subject: 'Greetings',
          country: 'US',
          dateCreated: createdAt,
          dateDelivered: deliveredAt,
          dateRead: readAt,
          datePlayed: playedAt,
          dateEdited: editedAt,
          isDelivered: true,
          isFromMe: false,
          hasDdResults: true,
          hasEffectPlayed: true,
          itemType: 0,
          groupTitle: null,
          groupActionType: 0,
          balloonBundleId: 'com.apple.messages.URLBalloonProvider',
          associatedMessageGuid: 'assoc-1',
          associatedMessagePart: 0,
          associatedMessageType: '2000',
          associatedMessageEmoji: '🔥',
          expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.confetti',
          scheduleType: null,
          scheduleState: null,
          hasAttachments: true,
          hasReactions: true,
          threadOriginatorGuid: 'root-1',
          threadOriginatorPart: '0:0:5',
          bigEmoji: false,
          hasApplePayloadData: true,
          wasDeliveredQuietly: true,
          didNotifyRecipient: true,
          isBookmarked: true,
          error: 4,
          errorMessage: 'Temporary error',
          attributedBody: [AttributedBody(string: 'Hello world', runs: const [])],
          messageSummaryInfo: [
            MessageSummaryInfo(
              retractedParts: [1],
              editedContent: const {},
              originalTextRange: const {},
              editedParts: const [],
            ),
          ],
          payloadData: PayloadData(
            type: PayloadType.url,
            urlData: [UrlPreviewData(title: 'Example', url: 'https://example.com')],
          ),
          metadata: {'customKey': 'customVal'},
        ),
      );

      expect(savedMsg.id, isNotNull);
      expect(savedMsg.originalROWID, 500);
      expect(savedMsg.text, 'Hello world');
      expect(savedMsg.subject, 'Greetings');
      expect(savedMsg.dateCreated?.millisecondsSinceEpoch, createdAt.millisecondsSinceEpoch);
      expect(savedMsg.dateDelivered?.millisecondsSinceEpoch, deliveredAt.millisecondsSinceEpoch);
      expect(savedMsg.dateRead?.millisecondsSinceEpoch, readAt.millisecondsSinceEpoch);
      expect(savedMsg.datePlayed?.millisecondsSinceEpoch, playedAt.millisecondsSinceEpoch);
      expect(savedMsg.dateEdited?.millisecondsSinceEpoch, editedAt.millisecondsSinceEpoch);
      expect(savedMsg.isDelivered, isTrue);
      expect(savedMsg.isFromMe, isFalse);
      expect(savedMsg.hasEffectPlayed, isTrue);
      expect(savedMsg.associatedMessageEmoji, '🔥');
      expect(savedMsg.isBookmarked, isTrue);
      expect(savedMsg.error, 4);
      expect(savedMsg.errorMessage, 'Temporary error');
      expect(savedMsg.attributedBody.single.string, 'Hello world');
      expect(savedMsg.retractedParts, [1]);
      expect(savedMsg.payloadData?.urlData?.first.url, 'https://example.com');
      expect(savedMsg.metadata?['customKey'], 'customVal');

      final savedAtt = await attachmentRepo.upsertAttachment(
        Attachment(
          originalROWID: 77,
          guid: 'att-full-1',
          messageId: savedMsg.id,
          uti: 'public.jpeg',
          mimeType: 'image/jpeg',
          isOutgoing: true,
          transferName: 'photo.jpg',
          totalBytes: 204800,
          height: 1080,
          width: 1920,
          webUrl: 'https://cdn.example.com/photo.jpg',
          hasLivePhoto: true,
          isDownloaded: true,
          metadata: {'_orientation': 6},
          exif: {'Make': 'Apple'},
          stickerPlacement: {'xScalar': 0.5, 'yScalar': 0.5, 'scale': 1.0, 'rotation': 0.0, 'parentPreviewWidth': 300},
        ),
      );

      expect(savedAtt.id, isNotNull);
      expect(savedAtt.originalROWID, 77);
      expect(savedAtt.messageId, savedMsg.id);
      expect(savedAtt.mimeType, 'image/jpeg');
      expect(savedAtt.totalBytes, 204800);
      expect(savedAtt.width, 1920);
      expect(savedAtt.height, 1080);
      expect(savedAtt.hasLivePhoto, isTrue);
      expect(savedAtt.isDownloaded, isTrue);
      expect(savedAtt.metadata?['_orientation'], 6);
      expect(savedAtt.exif?['Make'], 'Apple');
      expect(savedAtt.stickerPlacement?['xScalar'], 0.5);
    });
  });

  group('ChatRepository', () {
    test('orders active chats by isPinned DESC, pinIndex ASC, latestMessageDate DESC and hydrates relations', () async {
      final h1 = await insertHandle(address: '+15551111111');
      final h2 = await insertHandle(address: '+15552222222');
      await insertContact(nativeId: 'c1', displayName: 'Alice', handleIds: [h1]);
      await insertContact(nativeId: 'c2', displayName: 'Bob', handleIds: [h2]);

      final groupId = await db.into(db.customGroupsTable).insert(CustomGroupsTableCompanion.insert(name: 'VIP'));

      final unpinnedOld = await chatRepo.upsertChat(
        Chat(guid: 'chat-unpinned-old', latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1000)),
      );
      final unpinnedNew = await chatRepo.upsertChat(
        Chat(guid: 'chat-unpinned-new', latestMessageDate: DateTime.fromMillisecondsSinceEpoch(5000)),
      );
      final pinnedSecond = await chatRepo.upsertChat(
        Chat(
          guid: 'chat-pinned-1',
          isPinned: true,
          pinIndex: 1,
          latestMessageDate: DateTime.fromMillisecondsSinceEpoch(2000),
        ),
      );
      final pinnedFirst = await chatRepo.upsertChat(
        Chat(
          guid: 'chat-pinned-0',
          isPinned: true,
          pinIndex: 0,
          latestMessageDate: DateTime.fromMillisecondsSinceEpoch(1500),
        ),
      );
      final deletedChat = await chatRepo.upsertChat(
        Chat(
          guid: 'chat-deleted',
          latestMessageDate: DateTime.fromMillisecondsSinceEpoch(9999),
          dateDeleted: DateTime.fromMillisecondsSinceEpoch(10000),
        ),
      );

      // Link handles in reverse ID order [h2, h1] to verify sortOrder preservation.
      await chatRepo.setHandles(pinnedFirst.id!, [h2, h1]);
      await db
          .into(db.customGroupChatsTable)
          .insert(CustomGroupChatsTableCompanion.insert(groupId: groupId, chatId: pinnedFirst.id!));

      // Attach a latest message + attachment to pinnedFirst.
      final latestMsg = await messageRepo.upsertMessage(
        Message(
          guid: 'latest-m1',
          chatId: pinnedFirst.id,
          handleFk: h1,
          text: 'See attached',
          hasAttachments: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1500),
        ),
      );
      await attachmentRepo.upsertAttachment(
        Attachment(guid: 'latest-att-1', messageId: latestMsg.id, mimeType: 'image/png'),
      );
      await chatRepo.updateLatestMessage(pinnedFirst.id!, latestMsg.id, latestMsg.dateCreated);

      final active = await chatRepo.getActiveChats();
      expect(active.map((c) => c.guid).toList(), [
        'chat-pinned-0',
        'chat-pinned-1',
        'chat-unpinned-new',
        'chat-unpinned-old',
      ]);

      // Verify pagination.
      final page = await chatRepo.getActiveChats(limit: 2, offset: 1);
      expect(page.map((c) => c.guid).toList(), ['chat-pinned-1', 'chat-unpinned-new']);

      // Verify full batch hydration on pinnedFirst.
      final hydratedFirst = active.first;
      expect(hydratedFirst.handles.map((h) => h.id).toList(), [h2, h1]);
      expect(hydratedFirst.handles[0].contacts.single.displayName, 'Bob');
      expect(hydratedFirst.handles[1].contacts.single.displayName, 'Alice');
      expect(hydratedFirst.customGroupIds, [groupId]);
      expect(hydratedFirst.latestMessage?.guid, 'latest-m1');
      expect(hydratedFirst.latestMessage?.handle?.contacts.single.displayName, 'Alice');
      expect(hydratedFirst.latestMessage?.attachments.single.guid, 'latest-att-1');

      // Verify deleted / all / count queries.
      final deleted = await chatRepo.getDeletedChats();
      expect(deleted.map((c) => c.id).toList(), [deletedChat.id]);
      expect(await chatRepo.countActiveChats(), 4);
      expect((await chatRepo.getAllChats()).length, 5);
      expect(unpinnedOld.id, isNotNull);
      expect(unpinnedNew.id, isNotNull);
      expect(pinnedSecond.id, isNotNull);
    });

    test('supports selective updateFlags and syncHandles on upsertChat', () async {
      final created = await chatRepo.upsertChat(
        Chat(
          guid: 'chat-flags',
          displayName: 'Original Name',
          isPinned: true,
          pinIndex: 0,
          muteType: 'mute',
          textFieldText: 'Keep me',
          textFieldRuns: '[1]',
          handles: [
            Handle(address: '+15553334444'),
            Handle(address: '+15556667777'),
          ],
        ),
        syncHandles: true,
      );
      expect(created.handles.map((h) => h.address).toList(), ['+15553334444', '+15556667777']);

      // Update ONLY displayName & customThemes; muteType, isPinned, and draft must stay intact.
      final updated = await chatRepo.upsertChat(
        Chat(
          guid: 'chat-flags',
          displayName: 'Renamed',
          isPinned: false,
          muteType: null,
          textFieldText: 'Should be ignored',
          customThemeLight: 'solarized-light',
          customThemeDark: 'solarized-dark',
        ),
        updateFields: const {ChatUpdateField.displayName, ChatUpdateField.customThemes},
      );

      expect(updated.id, created.id);
      expect(updated.displayName, 'Renamed');
      expect(updated.customThemeLight, 'solarized-light');
      expect(updated.customThemeDark, 'solarized-dark');
      expect(updated.isPinned, isTrue);
      expect(updated.pinIndex, 0);
      expect(updated.muteType, 'mute');
      expect(updated.textFieldText, 'Keep me');
      expect(updated.textFieldRuns, '[1]');
    });

    test('lookup methods, bulkUpsertChats, updatePinOrder, markAllRead, softDelete/unDelete', () async {
      final hImessage = await insertHandle(address: '+15559990000', service: 'iMessage');
      final hSms = await insertHandle(address: '+15559990000', service: 'SMS');

      final chats = await chatRepo.bulkUpsertChats([
        Chat(guid: 'g1', chatIdentifier: 'id-1', isPinned: true, pinIndex: 0, hasUnreadMessage: true),
        Chat(guid: 'g2', chatIdentifier: 'id-2', isPinned: true, pinIndex: 1, hasUnreadMessage: true),
        Chat(guid: 'g3', chatIdentifier: 'id-3', hasUnreadMessage: true),
      ]);
      expect(chats.every((c) => c.id != null && c.id! > 0), isTrue);

      // Merged chat linked to two handles with same address should not duplicate in findByHandleAddress.
      await chatRepo.setHandles(chats[0].id!, [hImessage, hSms]);
      final byAddr = await chatRepo.findByHandleAddress('+15559990000');
      expect(byAddr.map((c) => c.guid).toList(), ['g1']);

      expect((await chatRepo.findByGuid('g2'))?.chatIdentifier, 'id-2');
      expect((await chatRepo.findByChatIdentifier('id-3'))?.guid, 'g3');
      expect((await chatRepo.findByGuids(['g1', 'g3'])).map((c) => c.guid).toSet(), {'g1', 'g3'});

      // Reorder pins in a single transaction.
      await chatRepo.updatePinOrder({chats[0].id!: 1, chats[1].id!: 0});
      final active = await chatRepo.getActiveChats();
      expect(active.take(2).map((c) => c.guid).toList(), ['g2', 'g1']);

      // Mark read.
      await chatRepo.markAllRead([chats[0].id!, chats[1].id!]);
      expect((await chatRepo.findById(chats[0].id!))?.hasUnreadMessage, isFalse);
      expect((await chatRepo.findById(chats[1].id!))?.hasUnreadMessage, isFalse);
      expect((await chatRepo.findById(chats[2].id!))?.hasUnreadMessage, isTrue);

      // Soft delete and restore.
      await chatRepo.softDelete('g3', DateTime.fromMillisecondsSinceEpoch(20000));
      expect(await chatRepo.countActiveChats(), 2);
      await chatRepo.unDelete('g3');
      expect(await chatRepo.countActiveChats(), 3);
    });

    test('clearTranscript soft-deletes messages and deleteChat cascades all children', () async {
      final h1 = await insertHandle(address: '+15550002222');
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-cascade'));
      await chatRepo.setHandles(chat.id!, [h1]);

      final m1 = await messageRepo.upsertMessage(
        Message(guid: 'c-m1', chatId: chat.id, text: 'hello', dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
      );
      await attachmentRepo.upsertAttachment(Attachment(guid: 'c-a1', messageId: m1.id, mimeType: 'image/jpeg'));

      await chatRepo.clearTranscript(chat.id!);
      expect(await messageRepo.countForChat(chat.id!), 0);
      expect(await messageRepo.countForChat(chat.id!, includeDeleted: true), 1);

      await chatRepo.deleteChat(chat.id!);
      expect(await chatRepo.findById(chat.id!), isNull);
      expect(await messageRepo.findByGuid('c-m1'), isNull);
      expect(await attachmentRepo.findByGuid('c-a1'), isNull);
      expect(await db.select(db.chatHandlesTable).get(), isEmpty);
    });

    test('watchActiveChatCount and watchNewestActiveChat stream live changes', () async {
      final countEvents = <int>[];
      final newestEvents = <String?>[];

      final countSub = chatRepo.watchActiveChatCount().listen(countEvents.add);
      final newestSub = chatRepo.watchNewestActiveChat().listen((c) => newestEvents.add(c?.guid));

      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(countEvents.last, 0);
      expect(newestEvents.last, isNull);

      await chatRepo.upsertChat(Chat(guid: 'stream-chat-1'));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(countEvents.last, 1);
      expect(newestEvents.last, 'stream-chat-1');

      await chatRepo.upsertChat(Chat(guid: 'stream-chat-2'));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(countEvents.last, 2);
      expect(newestEvents.last, 'stream-chat-2');

      await chatRepo.softDelete('stream-chat-2', DateTime.now());
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(countEvents.last, 1);
      expect(newestEvents.last, 'stream-chat-1');

      await countSub.cancel();
      await newestSub.cancel();
    });
  });

  group('MessageRepository', () {
    test('paginates chat timeline, filters deleted & Send Later, and batch-hydrates handle + attachments', () async {
      final h1 = await insertHandle(address: '+15551234567');
      await insertContact(nativeId: 'c-alice', displayName: 'Alice', handleIds: [h1]);
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-timeline'));

      final msgs = await messageRepo.bulkUpsertMessages([
        Message(
          guid: 'm1',
          chatId: chat.id,
          handleFk: h1,
          text: 'First',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
        ),
        Message(
          guid: 'm2',
          chatId: chat.id,
          handleFk: h1,
          text: 'Second',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
          hasAttachments: true,
        ),
        Message(
          guid: 'm3-deleted',
          chatId: chat.id,
          text: 'Deleted',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          dateDeleted: DateTime.fromMillisecondsSinceEpoch(3500),
        ),
        Message(
          guid: 'm4-send-later',
          chatId: chat.id,
          text: 'Scheduled tomorrow',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(9000),
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
        ),
      ]);

      await attachmentRepo.upsertAttachment(
        Attachment(guid: 'att-m2', messageId: msgs[1].id, mimeType: 'image/jpeg', transferName: 'pic.jpg'),
      );

      // Default includes Send Later, excludes deleted.
      final allActive = await messageRepo.getMessagesForChat(chat.id!);
      expect(allActive.map((m) => m.guid).toList(), ['m4-send-later', 'm2', 'm1']);

      // Verify hydration on m2.
      final m2 = allActive[1];
      expect(m2.handle?.contacts.single.displayName, 'Alice');
      expect(m2.attachments.single.guid, 'att-m2');

      // Exclude Send Later.
      final noSendLater = await messageRepo.getMessagesForChat(chat.id!, includeSendLater: false);
      expect(noSendLater.map((m) => m.guid).toList(), ['m2', 'm1']);

      // Include deleted.
      final withDeleted = await messageRepo.getMessagesForChat(chat.id!, includeDeleted: true);
      expect(withDeleted.map((m) => m.guid).toList(), ['m4-send-later', 'm3-deleted', 'm2', 'm1']);

      // findLatestForChat excludes Send Later by default.
      expect((await messageRepo.findLatestForChat(chat.id!))?.guid, 'm2');
      expect((await messageRepo.findLatestForChat(chat.id!, excludeSendLater: false))?.guid, 'm4-send-later');

      // findSendLaterMessages.
      final scheduled = await messageRepo.findSendLaterMessages();
      expect(scheduled.map((m) => m.guid).toList(), ['m4-send-later']);

      // findExistingGuids & findManyByIds & findByGuids.
      expect(await messageRepo.findExistingGuids(['m1', 'm2', 'missing']), {'m1', 'm2'});
      expect((await messageRepo.findManyByIds([msgs[0].id!, msgs[1].id!])).length, 2);
      expect((await messageRepo.findByGuids(['m1', 'm4-send-later'])).length, 2);
    });

    test('queries associated messages, thread originators, bookmarks, and links', () async {
      final chat1 = await chatRepo.upsertChat(Chat(guid: 'chat-q1'));
      final chat2 = await chatRepo.upsertChat(Chat(guid: 'chat-q2'));

      await messageRepo.bulkUpsertMessages([
        Message(
          guid: 'root-msg',
          chatId: chat1.id,
          text: 'Original message',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          isBookmarked: true,
        ),
        Message(
          guid: 'tapback-1',
          chatId: chat1.id,
          associatedMessageGuid: 'root-msg',
          associatedMessageType: 'love',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1100),
        ),
        Message(
          guid: 'tapback-2',
          chatId: chat1.id,
          associatedMessageGuid: 'root-msg',
          associatedMessageType: 'laugh',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1200),
        ),
        Message(
          guid: 'reply-1',
          chatId: chat1.id,
          text: 'Replying to root',
          threadOriginatorGuid: 'root-msg',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1300),
        ),
        Message(
          guid: 'link-balloon',
          chatId: chat1.id,
          text: 'https://bluebubbles.app',
          balloonBundleId: 'com.apple.messages.URLBalloonProvider',
          hasDdResults: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1400),
        ),
        Message(
          guid: 'link-dd',
          chatId: chat1.id,
          text: 'Check out http://example.org today',
          hasDdResults: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1500),
        ),
        Message(
          guid: 'non-link-dd',
          chatId: chat1.id,
          text: 'Meet at 5pm tomorrow',
          hasDdResults: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1600),
        ),
        Message(
          guid: 'other-bookmark',
          chatId: chat2.id,
          text: 'Saved note',
          isBookmarked: true,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1700),
        ),
      ]);

      final assocSingle = await messageRepo.findByAssociatedGuid('root-msg');
      expect(assocSingle.map((m) => m.guid).toList(), ['tapback-1', 'tapback-2']);

      final assocBatch = await messageRepo.findAssociatedMessagesForGuids(['root-msg', 'nonexistent']);
      expect(assocBatch.keys, ['root-msg']);
      expect(assocBatch['root-msg']!.map((m) => m.guid).toList(), ['tapback-1', 'tapback-2']);

      final replies = await messageRepo.findByThreadOriginator('root-msg');
      expect(replies.map((m) => m.guid).toList(), ['reply-1']);
      final threadWithRoot = await messageRepo.findByThreadOriginator('root-msg', includeOriginator: true);
      expect(threadWithRoot.map((m) => m.guid).toList(), ['root-msg', 'reply-1']);

      expect((await messageRepo.findBookmarked()).map((m) => m.guid).toList(), ['other-bookmark', 'root-msg']);
      expect((await messageRepo.findBookmarked(chatId: chat1.id)).map((m) => m.guid).toList(), ['root-msg']);

      final links = await messageRepo.findMessagesWithLinks(chat1.id!);
      expect(links.map((m) => m.guid).toList(), ['link-dd', 'link-balloon']);
    });

    test('searchMessages uses FTS5, sanitizes hazardous syntax, and hydrates chat, handle, and attachments', () async {
      final h1 = await insertHandle(address: '+15554445555');
      await insertContact(nativeId: 'c-sam', displayName: 'Sam', handleIds: [h1]);
      final chat1 = await chatRepo.upsertChat(Chat(guid: 'chat-fts-1', displayName: 'Work'));
      final chat2 = await chatRepo.upsertChat(Chat(guid: 'chat-fts-2', displayName: 'Personal'));
      await chatRepo.setHandles(chat1.id!, [h1]);

      final m1 = await messageRepo.upsertMessage(
        Message(
          guid: 'fts-m1',
          chatId: chat1.id,
          handleFk: h1,
          text: 'Quarterly budget review at noon',
          subject: 'Finance',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          hasAttachments: true,
        ),
      );
      await attachmentRepo.upsertAttachment(
        Attachment(guid: 'fts-att-1', messageId: m1.id, mimeType: 'application/pdf', transferName: 'q4.pdf'),
      );
      await messageRepo.upsertMessage(
        Message(
          guid: 'fts-m2',
          chatId: chat2.id,
          text: 'Budget vacation ideas',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(2000),
        ),
      );
      await messageRepo.upsertMessage(
        Message(
          guid: 'fts-deleted',
          chatId: chat1.id,
          text: 'Deleted budget draft',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          dateDeleted: DateTime.fromMillisecondsSinceEpoch(3100),
        ),
      );

      // Prefix search across all chats excludes deleted and orders newest first.
      final allMatches = await messageRepo.searchMessages('budg');
      expect(allMatches.map((m) => m.guid).toList(), ['fts-m2', 'fts-m1']);

      // Scoped to chat1 + verify full hydration (chat, handle+contacts, attachments).
      final scoped = await messageRepo.searchMessages('finan', chatId: chat1.id);
      expect(scoped, hasLength(1));
      expect(scoped.single.guid, 'fts-m1');
      expect(scoped.single.chat?.displayName, 'Work');
      expect(scoped.single.chat?.handles.single.contacts.single.displayName, 'Sam');
      expect(scoped.single.handle?.contacts.single.displayName, 'Sam');
      expect(scoped.single.attachments.single.transferName, 'q4.pdf');

      // Hazardous FTS5 operators / quotes / blank input never throw.
      expect(await messageRepo.searchMessages('   '), isEmpty);
      expect(await messageRepo.searchMessages('""'), isEmpty);
      expect(await messageRepo.searchMessages('budget OR "NOT" NEAR:'), isEmpty);
      final safeMatch = await messageRepo.searchMessages('"budget" review');
      expect(safeMatch.map((m) => m.guid).toList(), ['fts-m1']);
    });

    test(
      'replaceMessage preserves local id, attachments, latestMessage FK, sticky effect, and resolves conflicts',
      () async {
        final h1 = await insertHandle(address: '+15557778888');
        final chat = await chatRepo.upsertChat(Chat(guid: 'chat-replace'));

        final tempMsg = await messageRepo.upsertMessage(
          Message(
            guid: 'temp-abc123',
            chatId: chat.id,
            handleFk: h1,
            text: 'Sending...',
            hasEffectPlayed: true,
            dateCreated: DateTime.fromMillisecondsSinceEpoch(1000),
          ),
        );
        await attachmentRepo.upsertAttachment(
          Attachment(guid: 'temp-att-1', messageId: tempMsg.id, mimeType: 'image/jpeg'),
        );
        await chatRepo.updateLatestMessage(chat.id!, tempMsg.id, tempMsg.dateCreated);

        final replaced = await messageRepo.replaceMessage(
          'temp-abc123',
          Message(
            guid: 'real-guid-1',
            text: 'Sending...',
            hasEffectPlayed: false,
            dateDelivered: DateTime.fromMillisecondsSinceEpoch(1500),
            isDelivered: true,
          ),
        );

        expect(replaced, isNotNull);
        expect(replaced!.id, tempMsg.id);
        expect(replaced.guid, 'real-guid-1');
        expect(replaced.chatId, chat.id);
        expect(replaced.handleFk, h1);
        expect(replaced.hasEffectPlayed, isTrue); // sticky
        expect(replaced.isDelivered, isTrue);
        expect(replaced.attachments.single.guid, 'temp-att-1');
        expect((await chatRepo.findById(chat.id!))?.latestMessageId, tempMsg.id);

        // Conflict case: target guid already persisted separately.
        final temp2 = await messageRepo.upsertMessage(Message(guid: 'temp-race', chatId: chat.id, text: 'Race msg'));
        await attachmentRepo.upsertAttachment(Attachment(guid: 'race-att', messageId: temp2.id, mimeType: 'image/png'));
        final alreadyReal = await messageRepo.upsertMessage(
          Message(guid: 'real-race', chatId: chat.id, text: 'Race msg'),
        );

        final merged = await messageRepo.replaceMessage(
          'temp-race',
          Message(guid: 'real-race', text: 'Race msg updated', isDelivered: true),
        );
        expect(merged?.id, alreadyReal.id);
        expect(merged?.text, 'Race msg updated');
        expect(merged?.attachments.single.guid, 'race-att');
        expect(await messageRepo.findByGuid('temp-race'), isNull);
      },
    );

    test(
      'mutations: setEffectPlayed, setDatePlayed, relinkMessagesToHandle, softDelete, deleteByGuid, deleteManyByIds',
      () async {
        final hOld = await insertHandle(address: '+15551110000');
        final hNew = await insertHandle(address: '+15551110001');
        final chat = await chatRepo.upsertChat(Chat(guid: 'chat-mut'));

        final m1 = await messageRepo.upsertMessage(
          Message(guid: 'mut-1', chatId: chat.id, handleFk: hOld, text: 'One'),
        );
        await messageRepo.upsertMessage(Message(guid: 'mut-2', chatId: chat.id, handleFk: hOld, text: 'Two'));
        final m3 = await messageRepo.upsertMessage(
          Message(guid: 'mut-3', chatId: chat.id, handleFk: hNew, text: 'Three'),
        );

        await messageRepo.setEffectPlayed('mut-1');
        final playedAt = DateTime.fromMillisecondsSinceEpoch(1700009999000);
        await messageRepo.setDatePlayed('mut-1', playedAt);

        final reloaded = await messageRepo.findByGuid('mut-1');
        expect(reloaded?.hasEffectPlayed, isTrue);
        expect(reloaded?.datePlayed?.millisecondsSinceEpoch, playedAt.millisecondsSinceEpoch);

        final relinked = await messageRepo.relinkMessagesToHandle(hOld, hNew);
        expect(relinked, 2);
        expect((await messageRepo.findByGuid('mut-2'))?.handleFk, hNew);

        await messageRepo.softDelete('mut-1', DateTime.fromMillisecondsSinceEpoch(1700010000000));
        expect(await messageRepo.countForChat(chat.id!), 2);

        await messageRepo.deleteByGuid('mut-2');
        expect(await messageRepo.findByGuid('mut-2'), isNull);

        await messageRepo.deleteManyByIds([m1.id!, m3.id!]);
        expect(await messageRepo.countForChat(chat.id!, includeDeleted: true), 0);
      },
    );
  });

  group('AttachmentRepository', () {
    test('queries by id, guid, guids, messageId, messageIds, and chat with mimeTypePrefix', () async {
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-att'));
      final m1 = await messageRepo.upsertMessage(
        Message(guid: 'att-m1', chatId: chat.id, dateCreated: DateTime.fromMillisecondsSinceEpoch(1000)),
      );
      final m2 = await messageRepo.upsertMessage(
        Message(guid: 'att-m2', chatId: chat.id, dateCreated: DateTime.fromMillisecondsSinceEpoch(2000)),
      );
      final mDeleted = await messageRepo.upsertMessage(
        Message(
          guid: 'att-m3-del',
          chatId: chat.id,
          dateCreated: DateTime.fromMillisecondsSinceEpoch(3000),
          dateDeleted: DateTime.fromMillisecondsSinceEpoch(3100),
        ),
      );

      final saved = await attachmentRepo.bulkUpsertAttachments([
        Attachment(guid: 'a1', messageId: m1.id, mimeType: 'image/jpeg', transferName: '1.jpg'),
        Attachment(guid: 'a2', messageId: m1.id, mimeType: 'video/mp4', transferName: '2.mp4'),
        Attachment(guid: 'a3', messageId: m2.id, mimeType: 'image/png', transferName: '3.png'),
        Attachment(guid: 'a4', messageId: mDeleted.id, mimeType: 'image/jpeg', transferName: '4.jpg'),
      ]);

      expect((await attachmentRepo.findById(saved[0].id!))?.guid, 'a1');
      expect((await attachmentRepo.findByGuid('a2'))?.mimeType, 'video/mp4');
      expect((await attachmentRepo.findByGuids(['a1', 'a3'])).map((a) => a.guid).toSet(), {'a1', 'a3'});
      expect((await attachmentRepo.findByMessageId(m1.id!)).map((a) => a.guid).toList(), ['a1', 'a2']);

      final byMsgIds = await attachmentRepo.findByMessageIds([m1.id!, m2.id!]);
      expect(byMsgIds[m1.id!]!.map((a) => a.guid).toList(), ['a1', 'a2']);
      expect(byMsgIds[m2.id!]!.map((a) => a.guid).toList(), ['a3']);

      // findForChat orders newest message first, excludes deleted messages, and hydrates parent message.
      final allChatAtts = await attachmentRepo.findForChat(chat.id!);
      expect(allChatAtts.map((a) => a.guid).toList(), ['a3', 'a2', 'a1']);
      expect(allChatAtts.first.message?.guid, 'att-m2');

      // Filter by mimeTypePrefix + pagination.
      final imagesOnly = await attachmentRepo.findForChat(chat.id!, mimeTypePrefix: 'image/');
      expect(imagesOnly.map((a) => a.guid).toList(), ['a3', 'a1']);

      final limited = await attachmentRepo.findForChat(chat.id!, mimeTypePrefix: 'image/', limit: 1, offset: 1);
      expect(limited.map((a) => a.guid).toList(), ['a1']);
    });

    test('replaceAttachment preserves messageId, dimensions, metadata, sticky flags, and handles conflicts', () async {
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-att-rep'));
      final msg = await messageRepo.upsertMessage(Message(guid: 'att-rep-m1', chatId: chat.id));

      final tempAtt = await attachmentRepo.upsertAttachment(
        Attachment(
          guid: 'temp-att-01',
          messageId: msg.id,
          mimeType: 'image/heic',
          width: 4032,
          height: 3024,
          isOutgoing: true,
          hasLivePhoto: true,
          isDownloaded: true,
          metadata: {'_orientation': 1},
        ),
      );

      final replaced = await attachmentRepo.replaceAttachment(
        'temp-att-01',
        Attachment(
          guid: 'p:0/real-att-01',
          originalROWID: 42,
          transferName: 'IMG_0001.HEIC',
          totalBytes: 512000,
          isOutgoing: false,
          hasLivePhoto: false,
          isDownloaded: false,
        ),
      );

      expect(replaced, isNotNull);
      expect(replaced!.id, tempAtt.id);
      expect(replaced.guid, 'p:0/real-att-01');
      expect(replaced.originalROWID, 42);
      expect(replaced.messageId, msg.id);
      expect(replaced.mimeType, 'image/heic');
      expect(replaced.width, 4032);
      expect(replaced.height, 3024);
      expect(replaced.metadata?['_orientation'], 1);
      expect(replaced.isOutgoing, isTrue);
      expect(replaced.hasLivePhoto, isTrue);
      expect(replaced.isDownloaded, isTrue);

      // Conflict case: target guid already exists.
      await attachmentRepo.upsertAttachment(Attachment(guid: 'temp-conflict', messageId: msg.id, isDownloaded: true));
      final target = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'real-conflict', mimeType: 'image/jpeg', width: 800, height: 600),
      );

      final merged = await attachmentRepo.replaceAttachment(
        'temp-conflict',
        Attachment(guid: 'real-conflict', transferName: 'merged.jpg'),
      );
      expect(merged?.id, target.id);
      expect(merged?.messageId, msg.id);
      expect(merged?.isDownloaded, isTrue);
      expect(merged?.width, 800);
      expect(await attachmentRepo.findByGuid('temp-conflict'), isNull);
    });

    test('adoptRekeyedGuids renames stale guids and deduplicates collisions', () async {
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-rekey'));
      final msg = await messageRepo.upsertMessage(Message(guid: 'rekey-m1', chatId: chat.id));

      // Case 1: simple rename.
      final stale1 = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'old-guid-1', messageId: msg.id, transferName: 'a.jpg'),
      );

      // Case 2: target guid already exists without messageId / isDownloaded; stale has both.
      await attachmentRepo.upsertAttachment(Attachment(guid: 'old-guid-2', messageId: msg.id, isDownloaded: true));
      final target2 = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'new-guid-2', transferName: 'b.jpg', isDownloaded: false),
      );

      final adopted = await attachmentRepo.adoptRekeyedGuids({
        'old-guid-1': 'new-guid-1',
        'old-guid-2': 'new-guid-2',
        'missing-guid': 'new-guid-3',
        'same-guid': 'same-guid',
      });

      expect(adopted, {'old-guid-1': 'new-guid-1', 'old-guid-2': 'new-guid-2'});

      final renamed1 = await attachmentRepo.findByGuid('new-guid-1');
      expect(renamed1?.id, stale1.id);
      expect(await attachmentRepo.findByGuid('old-guid-1'), isNull);

      final deduped2 = await attachmentRepo.findByGuid('new-guid-2');
      expect(deduped2?.id, target2.id);
      expect(deduped2?.messageId, msg.id);
      expect(deduped2?.isDownloaded, isTrue);
      expect(await attachmentRepo.findByGuid('old-guid-2'), isNull);
    });

    test('markDownloaded, deleteByGuid, and deleteByIds', () async {
      final a1 = await attachmentRepo.upsertAttachment(Attachment(guid: 'del-a1', isDownloaded: false));
      final a2 = await attachmentRepo.upsertAttachment(Attachment(guid: 'del-a2', isDownloaded: false));
      final a3 = await attachmentRepo.upsertAttachment(Attachment(guid: 'del-a3', isDownloaded: false));

      await attachmentRepo.markDownloaded('del-a1', true);
      expect((await attachmentRepo.findByGuid('del-a1'))?.isDownloaded, isTrue);

      await attachmentRepo.deleteByGuid('del-a1');
      expect(await attachmentRepo.findByGuid('del-a1'), isNull);

      await attachmentRepo.deleteByIds([a2.id!, a3.id!]);
      expect(await attachmentRepo.findByGuids(['del-a2', 'del-a3']), isEmpty);
      expect(a1.id, isNotNull);
    });

    test('findByDescriptor and findIdsByDescriptor evaluate AND/OR conditions cleanly', () async {
      final a1 = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'desc-1', mimeType: 'image/jpeg', totalBytes: 500, isOutgoing: true, transferName: 'pic.jpg'),
      );
      final a2 = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'desc-2', mimeType: 'video/mp4', totalBytes: 2000, isOutgoing: false, transferName: 'vid.mp4'),
      );
      final a3 = await attachmentRepo.upsertAttachment(
        Attachment(guid: 'desc-3', mimeType: 'image/png', totalBytes: 1500, isOutgoing: true, transferName: 'shot.png'),
      );

      final all = await attachmentRepo.findByDescriptor(null);
      expect(all.map((a) => a.id), containsAll([a1.id, a2.id, a3.id]));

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
            value: 1000,
          ),
        ],
      );
      expect((await attachmentRepo.findByDescriptor(andDesc)).map((a) => a.guid), ['desc-3']);
      expect(await attachmentRepo.findIdsByDescriptor(andDesc), [a3.id]);

      final orDesc = AttachmentQueryDescriptor(
        logic: AttachmentQueryLogic.or,
        conditions: [
          AttachmentQueryCondition(
            field: AttachmentQueryField.guid,
            operator: AttachmentQueryOperator.equals,
            value: 'DESC-1',
          ),
          AttachmentQueryCondition(
            field: AttachmentQueryField.isOutgoing,
            operator: AttachmentQueryOperator.equals,
            value: false,
          ),
        ],
      );
      expect((await attachmentRepo.findIdsByDescriptor(orDesc)).toSet(), {a1.id, a2.id});
    });
  });

  group('Stage 1 Repository Contract Extensions', () {
    test('ChatRepository findByIds, findGuidsByIds, findChatIds, softDeleteAndMarkRead, linkHandleToEmptyChats', () async {
      final c1 = await chatRepo.upsertChat(
        Chat(
          guid: 'iMessage;-;+15551234567',
          hasUnreadMessage: true,
          textFieldText: 'unsent draft',
          textFieldAttachments: ['a.jpg'],
          latestMessageDate: DateTime.utc(2025, 1, 1),
        ),
      );
      final c2 = await chatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15559999999', latestMessageDate: DateTime.utc(2025, 1, 2)),
      );

      // findByIds preserves input order
      final ordered = await chatRepo.findByIds([c2.id!, c1.id!, 99999]);
      expect(ordered.map((c) => c.id), [c2.id, c1.id]);

      // findGuidsByIds returns id -> guid map
      expect(await chatRepo.findGuidsByIds([c1.id!, c2.id!]), {
        c1.id!: 'iMessage;-;+15551234567',
        c2.id!: 'iMessage;-;+15559999999',
      });

      // findChatIds active ordering + explicit ids
      expect(await chatRepo.findChatIds(limit: 10), [c2.id, c1.id]);
      expect(await chatRepo.findChatIds(ids: [c1.id!]), [c1.id]);

      // linkHandleToEmptyChats links handle only to chats with no handles
      final hId = await insertHandle(address: '+15551234567');
      expect(await chatRepo.linkHandleToEmptyChats(hId, '+15551234567'), 1);
      expect((await chatRepo.findById(c1.id!))!.handles.map((h) => h.id), [hId]);
      // Second call is a no-op since chat now has a handle
      expect(await chatRepo.linkHandleToEmptyChats(hId, '+15551234567'), 0);

      // softDeleteAndMarkRead clears unread + draft + sets dateDeleted
      final deletedAt = DateTime.utc(2025, 2, 1);
      await chatRepo.softDeleteAndMarkRead(c1.guid, deletedAt);
      final deleted = await chatRepo.findById(c1.id!);
      expect(deleted!.dateDeleted?.toUtc(), deletedAt);
      expect(deleted.hasUnreadMessage, isFalse);
      expect(deleted.textFieldText, isNull);
      expect(deleted.textFieldAttachments, isEmpty);
    });

    test('MessageRepository Stage 1 query helpers', () async {
      final chat = await chatRepo.upsertChat(Chat(guid: 'chat-stage1-msgs'));
      final hId = await insertHandle(address: '+15550001111', originalRowid: 77);
      final t0 = DateTime.utc(2025, 3, 1, 12, 0, 0);

      final m1 = await messageRepo.upsertMessage(
        Message(guid: 's1-m1', chatId: chat.id, dateCreated: t0, handleId: 77, isFromMe: false),
      );
      final m2 = await messageRepo.upsertMessage(
        Message(guid: 's1-m2', chatId: chat.id, dateCreated: t0.add(const Duration(minutes: 1)), isFromMe: true),
      );
      final m3 = await messageRepo.upsertMessage(
        Message(
          guid: 's1-m3',
          chatId: chat.id,
          dateCreated: t0.add(const Duration(minutes: 2)),
          associatedMessageType: 'sticker',
          balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:abc',
        ),
      );
      final m4 = await messageRepo.upsertMessage(
        Message(
          guid: 's1-m4',
          chatId: chat.id,
          dateCreated: t0.add(const Duration(minutes: 3)),
          associatedMessageType: '2006',
          associatedMessageEmoji: null,
        ),
      );
      final chatless = await messageRepo.upsertMessage(
        Message(guid: 's1-chatless', metadata: {'FetchedAt': 12345}),
      );

      // countNewerInChat
      expect(await messageRepo.countNewerInChat(chat.id!, t0), 3);
      expect(await messageRepo.countNewerInChat(chat.id!, t0.add(const Duration(minutes: 2))), 1);

      // relinkHandleByRowId
      final relinked = await messageRepo.relinkHandleByRowId(hId, 77);
      expect(relinked, 1);
      expect((await messageRepo.findById(m1.id!))!.handleFk, hId);

      // findChatlessMetadataMessageIds
      expect(await messageRepo.findChatlessMetadataMessageIds(), [chatless.id]);

      // findIdsForChat (paginated, since, searchAround)
      expect(await messageRepo.findIdsForChat(chat.id!, limit: 2), [m4.id, m3.id]);
      expect(
        await messageRepo.findIdsForChat(chat.id!, since: t0.add(const Duration(minutes: 2)).millisecondsSinceEpoch),
        [m4.id, m3.id],
      );
      expect(
        await messageRepo.findIdsForChat(
          chat.id!,
          limit: 2,
          searchAround: t0.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        ),
        [m1.id, m3.id, m4.id],
      );

      // findAroundTimestamp
      final around = await messageRepo.findAroundTimestamp(
        chat.id!,
        t0.add(const Duration(minutes: 1)),
        before: 1,
        after: 1,
      );
      expect(around.map((m) => m.id).toSet(), {m1.id, m3.id});

      // findAllIds & findAllNonNullGuids & findCreatedAfter
      expect(await messageRepo.findAllIds(), containsAll([m1.id, m2.id, m3.id, m4.id, chatless.id]));
      expect(await messageRepo.findAllNonNullGuids(), containsAll(['s1-m1', 's1-m2', 's1-m3', 's1-m4', 's1-chatless']));
      expect((await messageRepo.findCreatedAfter(t0.add(const Duration(minutes: 2)))).map((m) => m.id), [m4.id]);

      // findIdsByBalloonBundleSubstring, findPlacedStickerIds, findEmojiReactionIdsMissingEmoji
      expect(
        await messageRepo.findIdsByBalloonBundleSubstring('MSMessageExtensionBalloonPlugin', requireGuid: true),
        [m3.id],
      );
      expect(await messageRepo.findPlacedStickerIds(), [m3.id]);
      expect(await messageRepo.findEmojiReactionIdsMissingEmoji(), [m4.id]);
    });
  });
}
