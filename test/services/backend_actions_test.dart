import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/chat_actions.dart';
import 'package:bluebubbles/services/backend/actions/sync_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  group('Backend actions against in-memory Drift (ChatActions & SyncActions)', () {
    setUp(() async {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        final settingsSvc = SettingsService()..settings = Settings();
        settingsSvc.initCompleted.complete();
        GetIt.I.registerSingleton<SettingsService>(settingsSvc);
      }
      await Database.init(testOverride: AppDatabase.inMemory());
    });

    tearDown(() async {
      await Database.close();
      if (GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.unregister<SettingsService>();
      }
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('ChatActions.addMessageToChatEntity inserts message+attachments, resolves handle, and advances latestMessage', () async {
      final t0 = DateTime.utc(2025, 6, 1, 11, 55);
      final t1 = DateTime.utc(2025, 6, 1, 12, 0);
      final t2 = DateTime.utc(2025, 6, 1, 12, 5);

      final handle = await HandleRepo.upsertHandle(
        Handle(originalROWID: 77, address: '+15551112222', service: 'iMessage'),
      );
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15551112222', chatIdentifier: '+15551112222', handles: [handle]),
        syncHandles: true,
      );

      final m0 = Message(guid: 'msg-0', text: 'Earlier', isFromMe: true, dateCreated: t0);
      final m1 = Message(
        guid: 'msg-1',
        text: 'First message',
        isFromMe: false,
        handleId: 77,
        dateCreated: t1,
        hasAttachments: true,
      );
      final att1 = Attachment(guid: 'att-1', transferName: 'photo.jpg', mimeType: 'image/jpeg', totalBytes: 1024);

      final r1 = await ChatActions.addMessageToChatEntity(
        inputMessage: m1,
        inputAttachments: [att1],
        inputChat: chat,
        inputLatest: m0,
        checkForMessageText: true,
      );

      expect(r1.isNewer, isTrue);
      expect(r1.message?.id, isNotNull);
      expect(r1.message?.handleFk, handle.id);
      expect(r1.message?.chatId, chat.id);

      final persistedM1 = await MessageRepo.findByGuid('msg-1');
      expect(persistedM1, isNotNull);
      expect(persistedM1!.attachments.map((a) => a.guid), ['att-1']);

      // syncLatestMessages updates chat.latestMessageId to m1
      await ChatActions.syncLatestMessages({'chatGuids': [chat.guid], 'toggleUnread': true});
      final persistedChat = await ChatRepo.findByGuid(chat.guid);
      expect(persistedChat?.latestMessageId, r1.message!.id);
      expect(persistedChat?.hasUnreadMessage, isTrue);

      // Adding a reaction propagates hasReactions on the parent message
      final reaction = Message(
        guid: 'react-1',
        isFromMe: true,
        associatedMessageGuid: 'msg-1',
        associatedMessageType: 'love',
        associatedMessagePart: 0,
        dateCreated: t2,
      );
      await ChatActions.addMessageToChatEntity(
        inputMessage: reaction,
        inputAttachments: const [],
        inputChat: chat,
        inputLatest: m1,
        checkForMessageText: true,
      );

      final parentAfterReaction = await MessageRepo.findByGuid('msg-1');
      expect(parentAfterReaction?.hasReactions, isTrue);
    });

    test('SyncActions.bulkSyncData atomically syncs handles, chats, messages, attachments, and latestMessage', () async {
      final t1 = DateTime.utc(2025, 7, 1, 10, 0).millisecondsSinceEpoch;
      final t2 = DateTime.utc(2025, 7, 1, 10, 5).millisecondsSinceEpoch;

      final result = await SyncActions.bulkSyncData({
        'chatData': {
          'guid': 'iMessage;-;+15559998888',
          'chatIdentifier': '+15559998888',
          'style': 45,
          'participants': [
            {'originalROWID': 88, 'address': '+15559998888', 'service': 'iMessage'},
          ],
        },
        'messagesData': [
          {
            'guid': 'sync-m1',
            'text': 'Earlier',
            'isFromMe': false,
            'handleId': 88,
            'dateCreated': t1,
            'handle': {'originalROWID': 88, 'address': '+15559998888', 'service': 'iMessage'},
            'attachments': [
              {'guid': 'sync-att-1', 'transferName': 'doc.pdf', 'mimeType': 'application/pdf', 'totalBytes': 2048},
            ],
          },
          {
            'guid': 'sync-m2',
            'text': 'Latest',
            'isFromMe': true,
            'handleId': 0,
            'dateCreated': t2,
          },
        ],
      });

      final messageIds = (result['messageIds'] as List).cast<int>();
      final chatIds = (result['chatIds'] as List).cast<int>();
      expect(messageIds.length, 2);
      expect(chatIds.length, 1);

      final chat = await ChatRepo.findByGuid('iMessage;-;+15559998888');
      expect(chat, isNotNull);
      expect(chat!.handles.length, 1);
      expect(chat.handles.first.address, '+15559998888');

      final m1 = await MessageRepo.findByGuid('sync-m1');
      final m2 = await MessageRepo.findByGuid('sync-m2');
      expect(m1, isNotNull);
      expect(m2, isNotNull);
      expect(m1!.attachments.map((a) => a.guid), ['sync-att-1']);
      expect(m1.handleFk, chat.handles.first.id);
      expect(chat.latestMessageId, m2!.id);
    });
  });
}
