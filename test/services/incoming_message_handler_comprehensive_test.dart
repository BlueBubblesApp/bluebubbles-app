import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show PollPayload;
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/isolate_actions.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/contact_api.dart';
import 'package:bluebubbles/services/network/api/handle_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/network/api/server_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  _AdapterHandler _handler;
  final List<RequestOptions> requests = [];

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

/// Minimal in-process [GlobalIsolate] that dispatches [IsolateActons.actions]
/// directly on the test isolate without spawning background Dart isolates.
class _LocalGlobalIsolate extends GlobalIsolate {
  final Map<IsolateEvent, List<Function(dynamic)>> _localListeners = {};

  @override
  bool get isRunning => false;

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    final action = IsolateActons.actions[type];
    if (action == null) {
      throw StateError('Unknown IsolateRequestType: $type');
    }
    final result = await action(input);
    return result as T;
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {}

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    _localListeners.putIfAbsent(event, () => []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    _localListeners[event]?.remove(listener);
  }

  @override
  void close() {
    _localListeners.clear();
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

const _v2TahoeDetails = ServerDetails(
  macOSVersion: 26,
  macOSMinorVersion: 0,
  serverVersion: '2.0.0',
  serverVersionCode: 300,
  apiVersions: [1, 2],
  privateApiEnabled: true,
);

const _gamePigeonBundleId = 'com.apple.messages.MSMessageExtensionBalloonPlugin:E4775534:com.gamerdelights.gamepigeon.ext';

PayloadData _pollStatePayload(List<({String id, String text})> options) => PayloadData(
  type: PayloadType.app,
  appData: [
    iMessageAppData(
      appName: 'Polls',
      url: PollPayload.encode({
        'version': 1,
        'item': {
          'orderedPollOptions': [
            for (final o in options) {'optionIdentifier': o.id, 'text': o.text},
          ],
        },
      }),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;
  late ContactServiceV2 contactSvcV2;
  late HttpService httpSvc;
  late _FakeHttpAdapter adapter;
  late _LocalGlobalIsolate localIsolate;
  late IncomingMessageHandler handler;

  const dmChatGuid = 'iMessage;-;alice@example.com';
  const groupChatGuid = 'iMessage;+;chat123456';

  Future<({Chat chat, Handle alice, MessagesService msgSvc})> seedDmChat({
    String guid = dmChatGuid,
    String address = 'alice@example.com',
    int handleRowId = 10,
    bool openView = true,
  }) async {
    final alice = await HandleRepo.upsertHandle(
      Handle(originalROWID: handleRowId, address: address, service: 'iMessage', country: 'US'),
    );
    final chat = await ChatRepo.upsertChat(
      Chat(
        guid: guid,
        chatIdentifier: address,
        style: 45,
        handles: [alice],
        latestMessageDate: DateTime.utc(2026, 1, 1, 0, 0),
      ),
      syncHandles: true,
    );
    await ChatsSvc.init(force: true);
    final msgSvc = ensureMessagesSvc(guid);
    if (openView) {
      msgSvc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);
    }
    return (chat: chat, alice: alice, msgSvc: msgSvc);
  }

  Future<({Chat chat, Handle alice, Handle bob, MessagesService msgSvc})> seedGroupChat({
    String guid = groupChatGuid,
    String? displayName = 'Squad',
    String? knownGroupPhotoGuid,
    String? customAvatarPath,
  }) async {
    final alice = await HandleRepo.upsertHandle(
      Handle(originalROWID: 10, address: 'alice@example.com', service: 'iMessage', country: 'US'),
    );
    final bob = await HandleRepo.upsertHandle(
      Handle(originalROWID: 20, address: 'bob@example.com', service: 'iMessage', country: 'US'),
    );
    final chat = await ChatRepo.upsertChat(
      Chat(
        guid: guid,
        chatIdentifier: 'chat123456',
        displayName: displayName,
        style: 43,
        handles: [alice, bob],
        knownGroupPhotoGuid: knownGroupPhotoGuid,
        customAvatarPath: customAvatarPath,
        latestMessageDate: DateTime.utc(2026, 1, 1, 0, 0),
      ),
      syncHandles: true,
    );
    await ChatsSvc.init(force: true);
    final msgSvc = ensureMessagesSvc(guid);
    msgSvc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);
    return (chat: chat, alice: alice, bob: bob, msgSvc: msgSvc);
  }

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    tempDir = await Directory.systemTemp.createTemp('bb_incoming_handler_test_');
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://bb.test.local:1234';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.receiveSoundPath.value = null;
    settingsSvc.settings.soundVolume.value = 0;
    settingsSvc.serverDetailsChanges.value = _v2TahoeDetails;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    contactSvcV2 = ContactServiceV2();
    GetIt.I.registerSingleton<ContactServiceV2>(contactSvcV2);

    GetIt.I.registerSingleton<MediaStore>(NativeMediaStore(baseDirOverride: tempDir.path));

    localIsolate = _LocalGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(localIsolate);

    adapter = _FakeHttpAdapter((_) async => _jsonBody({'status': 200, 'data': null}));
    httpSvc = HttpService();
    httpSvc.dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(milliseconds: 5000),
        receiveTimeout: const Duration(milliseconds: 5000),
        sendTimeout: const Duration(milliseconds: 5000),
      ),
    );
    httpSvc.dio.httpClientAdapter = adapter;
    httpSvc.dio.interceptors.add(ApiInterceptor());
    httpSvc.server = ServerApi(httpSvc);
    httpSvc.chat = ChatApi(httpSvc);
    httpSvc.message = MessageApi(httpSvc);
    httpSvc.handle = HandleApi(httpSvc);
    httpSvc.contact = ContactApi(httpSvc);
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    handler = IncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(handler);
  });

  tearDown(() async {
    handler.dispose();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    localIsolate.close();
    Get.reset();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ===========================================================================
  // 1. Regular Messages & Core Ingestion Invariants
  // ===========================================================================

  group('Regular messages & core ingestion invariants', () {
    test('incoming text persists, links handle, marks unread, updates ChatState & MessagesService, emits event', () async {
      final seeded = await seedDmChat();
      final emitted = <Map<String, dynamic>>[];
      EventDispatcherSvc.stream.listen((event) {
        if (event.type == 'new-message') {
          emitted.add(Map<String, dynamic>.from(event.data as Map));
        }
      });

      final ts = DateTime.utc(2026, 2, 1, 12, 0);
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-in-1',
            text: 'Hello from Alice!',
            isFromMe: false,
            handleId: 10,
            originalROWID: 101,
            dateCreated: ts,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final dbMsg = await MessageRepo.findByGuid('msg-in-1');
      expect(dbMsg, isNotNull);
      expect(dbMsg!.text, 'Hello from Alice!');
      expect(dbMsg.handleFk, seeded.alice.id);
      expect(dbMsg.chatId, seeded.chat.id);

      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.latestMessageId, dbMsg.id);
      expect(dbChat.latestMessageDate?.millisecondsSinceEpoch, ts.millisecondsSinceEpoch);
      expect(dbChat.hasUnreadMessage, isTrue);

      final chatState = ChatsSvc.getChatState(dmChatGuid);
      expect(chatState!.latestMessage.value?.guid, 'msg-in-1');
      expect(seeded.msgSvc.struct.getMessage('msg-in-1')?.text, 'Hello from Alice!');
      expect(emitted.any((e) => e['chatGuid'] == dmChatGuid && (e['message'] as Message).guid == 'msg-in-1'), isTrue);
    });

    test('incoming message for active chat clears unread status immediately', () async {
      final seeded = await seedDmChat();
      ChatsSvc.setActiveChat(seeded.chat);

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-active-1',
            text: 'Ping while open',
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 1, 12, 1),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.hasUnreadMessage, isFalse);
      expect(ChatsSvc.getChatState(dmChatGuid)!.hasUnreadMessage.value, isFalse);
    });

    test('outgoing message synced from another Apple device does not mark unread and inserts into open view', () async {
      final seeded = await seedDmChat();

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          tempGuid: 'temp-other-mac-client',
          message: Message(
            guid: 'msg-from-mac-1',
            text: 'Sent from MacBook',
            isFromMe: true,
            handleId: 0,
            dateCreated: DateTime.utc(2026, 2, 1, 12, 2),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final dbMsg = await MessageRepo.findByGuid('msg-from-mac-1');
      expect(dbMsg, isNotNull);
      expect(dbMsg!.isFromMe, isTrue);
      expect(dbMsg.handleFk, isNull);

      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.hasUnreadMessage, isFalse);
      expect(dbChat.latestMessageId, dbMsg.id);
      expect(seeded.msgSvc.struct.getMessage('msg-from-mac-1')?.text, 'Sent from MacBook');
    });

    test('subject + text, multi-part attributedBody, and empty/null text all persist cleanly', () async {
      await seedDmChat();

      // Subject + text
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-subj-1',
            subject: 'Announcement',
            text: 'Dinner at 7',
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 1, 12, 3),
          ),
        ),
      );

      // Multi-part attributedBody
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-multi-1',
            text: 'Part 0 Part 1',
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 1, 12, 4),
            attributedBody: [
              AttributedBody(
                string: 'Part 0 Part 1',
                runs: [
                  Run(range: [0, 6], attributes: Attributes(messagePart: 0)),
                  Run(range: [7, 6], attributes: Attributes(messagePart: 1)),
                ],
              ),
            ],
          ),
        ),
      );

      // Empty / null text
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-empty-1',
            text: null,
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 1, 12, 5),
          ),
        ),
      );

      final subj = await MessageRepo.findByGuid('msg-subj-1');
      expect(subj!.subject, 'Announcement');
      expect(subj.fullText, 'Announcement\nDinner at 7');

      final multi = await MessageRepo.findByGuid('msg-multi-1');
      expect(multi!.attributedBody, hasLength(1));
      expect(multi.attributedBody.first.runs.map((r) => r.attributes?.messagePart).toList(), [0, 1]);

      final empty = await MessageRepo.findByGuid('msg-empty-1');
      expect(empty, isNotNull);
      expect(empty!.fullText, isEmpty);
    });

    test('duplicate new-message delivery is idempotent (ring-buffer dedupe and DB fallback)', () async {
      final seeded = await seedDmChat();
      final ts = DateTime.utc(2026, 2, 1, 12, 10);
      final payload = IncomingPayload(
        type: MessageEventType.newMessage,
        source: MessageSource.socket,
        chat: Chat(guid: dmChatGuid),
        message: Message(
          guid: 'msg-dup-1',
          text: 'Only once',
          isFromMe: false,
          handleId: 10,
          dateCreated: ts,
        ),
      );

      await handler.handle(payload);
      await handler.handle(payload); // Skipped by _processedGuids

      // Fresh handler without ring-buffer memory hits DB check and routes to updated-message
      final freshHandler = IncomingMessageHandler();
      addTearDown(freshHandler.dispose);
      await freshHandler.handle(payload);

      final ids = await MessageRepo.findIdsForChat(seeded.chat.id!, limit: 20);
      expect(ids, hasLength(1));
      final saved = await MessageRepo.findByGuid('msg-dup-1');
      expect(saved!.text, 'Only once');
    });

    test('out-of-order older message does NOT overwrite chat.latestMessage in DB or ChatState', () async {
      await seedDmChat();
      final newerTime = DateTime.utc(2026, 2, 1, 13, 0);
      final olderTime = DateTime.utc(2026, 2, 1, 12, 0);

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-newer',
            text: 'Latest message',
            isFromMe: false,
            handleId: 10,
            dateCreated: newerTime,
          ),
        ),
      );

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-older',
            text: 'Delayed older message',
            isFromMe: false,
            handleId: 10,
            dateCreated: olderTime,
          ),
        ),
      );

      final newerDb = await MessageRepo.findByGuid('msg-newer');
      final olderDb = await MessageRepo.findByGuid('msg-older');
      expect(olderDb, isNotNull);

      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.latestMessageId, newerDb!.id);
      expect(dbChat.latestMessageDate?.millisecondsSinceEpoch, newerTime.millisecondsSinceEpoch);
      expect(ChatsSvc.getChatState(dmChatGuid)!.latestMessage.value?.guid, 'msg-newer');
    });

    test('unknown chat triggers server hydration, creates chat + handles in DB, and registers ChatState', () async {
      const unknownGuid = 'iMessage;-;newuser@example.com';
      var fetchCount = 0;
      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/$unknownGuid')) {
          fetchCount++;
          return _jsonBody({
            'status': 200,
            'data': {
              'guid': unknownGuid,
              'chatIdentifier': 'newuser@example.com',
              'style': 45,
              'participants': [
                {'originalROWID': 77, 'address': 'newuser@example.com', 'service': 'iMessage', 'country': 'US'},
              ],
            },
          });
        }
        return _jsonBody({'status': 200, 'data': null});
      };

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: unknownGuid),
          message: Message(
            guid: 'msg-new-chat-1',
            text: 'Nice to meet you!',
            isFromMe: false,
            handleId: 77,
            dateCreated: DateTime.utc(2026, 2, 1, 14, 0),
          ),
        ),
      );

      expect(fetchCount, 1);
      final dbChat = await ChatRepo.findByGuid(unknownGuid);
      expect(dbChat, isNotNull);
      expect(dbChat!.handles.map((h) => h.address), ['newuser@example.com']);

      final dbMsg = await MessageRepo.findByGuid('msg-new-chat-1');
      expect(dbMsg, isNotNull);
      expect(dbMsg!.chatId, dbChat.id);
      expect(dbMsg.handleFk, dbChat.handles.first.id);
      expect(ChatsSvc.findChatByGuid(unknownGuid), isNotNull);
      expect(ChatsSvc.getChatState(unknownGuid)!.latestMessage.value?.guid, 'msg-new-chat-1');
    });

    test('unattributed sender: 1:1 falls back to sole participant; group chat saves unlinked without crashing', () async {
      final dm = await seedDmChat();
      final group = await seedGroupChat();

      // 1:1 with unknown handleId=999 -> falls back to Alice
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-dm-fallback',
            text: 'DM fallback',
            isFromMe: false,
            handleId: 999,
            dateCreated: DateTime.utc(2026, 2, 1, 14, 1),
          ),
        ),
      );

      // Group with unknown handleId=999 -> saved with null handleFk
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: group.chat.guid),
          message: Message(
            guid: 'msg-group-unknown-sender',
            text: 'Group unknown sender',
            isFromMe: false,
            handleId: 999,
            dateCreated: DateTime.utc(2026, 2, 1, 14, 2),
          ),
        ),
      );

      final dmMsg = await MessageRepo.findByGuid('msg-dm-fallback');
      expect(dmMsg!.handleFk, dm.alice.id);

      final grpMsg = await MessageRepo.findByGuid('msg-group-unknown-sender');
      expect(grpMsg, isNotNull);
      expect(grpMsg!.handleFk, isNull);
    });

    test('sticky flags (isBookmarked, hasEffectPlayed) survive updated-message and latest_message_id stays non-null', () async {
      await seedDmChat();
      final t1 = DateTime.utc(2026, 2, 1, 15, 0);

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sticky-1',
            text: 'Happy Birthday!',
            isFromMe: true,
            expressiveSendStyleId: 'com.apple.messages.effect.CKConfettiEffect',
            dateCreated: t1,
          ),
        ),
      );

      // Mark locally bookmarked + effect played
      final saved = (await MessageRepo.findByGuid('msg-sticky-1'))!;
      final originalId = saved.id!;
      saved.isBookmarked = true;
      saved.hasEffectPlayed = true;
      await MessageRepo.upsertMessage(saved);

      // 1) Newer delivery update arrives (with default false flags)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sticky-1',
            text: 'Happy Birthday!',
            isFromMe: true,
            dateCreated: t1,
            dateDelivered: t1.add(const Duration(seconds: 5)),
            isDelivered: true,
            isBookmarked: false,
            hasEffectPlayed: false,
          ),
        ),
      );

      final afterDelivery = (await MessageRepo.findByGuid('msg-sticky-1'))!;
      expect(afterDelivery.id, originalId);
      expect(afterDelivery.isBookmarked, isTrue);
      expect(afterDelivery.hasEffectPlayed, isTrue);
      expect(
        afterDelivery.dateDelivered?.millisecondsSinceEpoch,
        t1.add(const Duration(seconds: 5)).millisecondsSinceEpoch,
      );

      // 2) Stale update (no newer dates, shouldTake == false) must NOT wipe latest_message_id
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sticky-1',
            text: 'Happy Birthday!',
            isFromMe: true,
            dateCreated: t1,
            isDelivered: false,
          ),
        ),
      );

      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.latestMessageId, originalId);
      expect(ChatsSvc.getChatState(dmChatGuid)!.latestMessage.value?.id, originalId);
    });

    test('out-of-order updated-message arriving before new-message is buffered and flushed immediately', () async {
      final seeded = await seedDmChat();
      final tCreated = DateTime.utc(2026, 2, 1, 16, 0);
      final tRead = DateTime.utc(2026, 2, 1, 16, 1);

      // updated-message arrives first -> parked
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-ooo-1',
            text: 'Out of order',
            isFromMe: true,
            dateCreated: tCreated,
            dateDelivered: tCreated.add(const Duration(seconds: 2)),
            dateRead: tRead,
            isDelivered: true,
          ),
        ),
      );
      expect(await MessageRepo.findByGuid('msg-ooo-1'), isNull);

      // new-message arrives -> persists and flushes parked update
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-ooo-1',
            text: 'Out of order',
            isFromMe: true,
            dateCreated: tCreated,
          ),
        ),
      );

      // Allow flushed update queued via unawaited(handle(..., front: true)) to run
      await handler.pauseAndDrain();
      handler.resume();

      final dbMsg = await MessageRepo.findByGuid('msg-ooo-1');
      expect(dbMsg, isNotNull);
      expect(dbMsg!.dateRead?.millisecondsSinceEpoch, tRead.millisecondsSinceEpoch);
      expect(seeded.msgSvc.messageStates['msg-ooo-1']?.dateRead.value?.millisecondsSinceEpoch, tRead.millisecondsSinceEpoch);
    });

    test('pauseAndDrain defers queued work until resume, and dispose rejects waiting items', () async {
      await seedDmChat();
      await handler.pauseAndDrain();

      var completed = false;
      final future = handler
          .handle(
            IncomingPayload(
              type: MessageEventType.newMessage,
              source: MessageSource.socket,
              chat: Chat(guid: dmChatGuid),
              message: Message(
                guid: 'msg-paused-1',
                text: 'Queued while paused',
                isFromMe: false,
                handleId: 10,
                dateCreated: DateTime.utc(2026, 2, 1, 16, 10),
              ),
            ),
          )
          .then((_) => completed = true);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(completed, isFalse);
      expect(handler.queueDepth.value, 1);

      handler.resume();
      await future;
      expect(completed, isTrue);
      expect(await MessageRepo.findByGuid('msg-paused-1'), isNotNull);

      // Separate handler disposed while paused rejects waiting future with StateError
      final h2 = IncomingMessageHandler();
      await h2.pauseAndDrain();
      final pending = h2.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(guid: 'msg-disposed', text: 'Never runs', dateCreated: DateTime.utc(2026, 2, 1, 16, 11)),
        ),
      );
      h2.dispose();
      await expectLater(pending, throwsStateError);
    });
  });

  // ===========================================================================
  // 2. Attachments
  // ===========================================================================

  group('Attachments ingestion & GUID adoption/swaps', () {
    test('single, multi-attachment, and attachment-only messages persist and hydrate in Drift & MessagesService', () async {
      final seeded = await seedDmChat();

      // Multi-attachment message with text
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-att-multi',
            text: 'Vacation photos',
            hasAttachments: true,
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 2, 10, 0),
          ),
          attachments: [
            Attachment(guid: 'att-1', transferName: 'beach.jpg', mimeType: 'image/jpeg', totalBytes: 1024),
            Attachment(guid: 'att-2', transferName: 'sunset.png', mimeType: 'image/png', totalBytes: 2048),
          ],
        ),
      );

      // Attachment-only message (empty text)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-att-only',
            text: '',
            hasAttachments: true,
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 2, 10, 1),
          ),
          attachments: [
            Attachment(guid: 'att-3', transferName: 'voice.caf', mimeType: 'audio/x-caf', totalBytes: 4096),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final multi = await MessageRepo.findByGuid('msg-att-multi');
      expect(multi!.hasAttachments, isTrue);
      expect(multi.attachments.map((a) => a.guid).toSet(), {'att-1', 'att-2'});
      expect(seeded.msgSvc.struct.getMessage('msg-att-multi')!.attachments, hasLength(2));

      final only = await MessageRepo.findByGuid('msg-att-only');
      expect(only!.hasAttachments, isTrue);
      expect(only.attachments.single.guid, 'att-3');
      expect(only.attachments.single.messageId, only.id);
    });

    test('rekeyed attachment GUID adoption renames existing attachment row in place', () async {
      final seeded = await seedDmChat();
      final preMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'msg-rekey-1',
          chatId: seeded.chat.id,
          text: '',
          hasAttachments: true,
          isFromMe: false,
          dateCreated: DateTime.utc(2026, 2, 2, 10, 5),
        ),
      );
      final preAtt = await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'at_0_OLD-GUID',
          messageId: preMsg.id,
          transferName: 'photo.heic',
          mimeType: 'image/heic',
          width: 1200,
          height: 900,
        ),
      );

      // Server delivers message carrying attachment rekeyed from originalGuid -> new guid
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-rekey-2',
            text: '',
            hasAttachments: true,
            isFromMe: false,
            handleId: 10,
            dateCreated: DateTime.utc(2026, 2, 2, 10, 6),
          ),
          attachments: [
            Attachment(
              guid: 'at_0_NEW-GUID',
              originalGuid: 'at_0_OLD-GUID',
              transferName: 'photo.heic',
              mimeType: 'image/heic',
            ),
          ],
        ),
      );

      expect(await AttachmentRepo.findByGuid('at_0_OLD-GUID'), isNull);
      final adopted = await AttachmentRepo.findByGuid('at_0_NEW-GUID');
      expect(adopted, isNotNull);
      expect(adopted!.id, preAtt.id);
    });

    test('temp attachment GUID swaps to real server GUID on updated-message and updates MessagesService', () async {
      final seeded = await seedDmChat();
      final tSent = DateTime.utc(2026, 2, 2, 11, 0);

      // Seed local optimistic outgoing message + temp attachment
      final tempMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'temp-att-msg',
          chatId: seeded.chat.id,
          text: '',
          isFromMe: true,
          hasAttachments: true,
          dateCreated: tSent,
        ),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'temp-att-msg',
          messageId: tempMsg.id,
          transferName: 'clip.mp4',
          mimeType: 'video/mp4',
          width: 1920,
          height: 1080,
          isDownloaded: true,
        ),
      );
      final hydratedTemp = (await MessageRepo.findByGuid('temp-att-msg'))!;
      await seeded.msgSvc.addNewMessage(hydratedTemp);

      // Server echoes back real GUIDs via updated-message
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          tempGuid: 'temp-att-msg',
          message: Message(
            guid: 'real-att-msg-1',
            text: '',
            isFromMe: true,
            hasAttachments: true,
            dateCreated: tSent,
            isDelivered: true,
          ),
          attachments: [
            Attachment(
              guid: 'at_0_real-att-msg-1',
              transferName: 'clip.mp4',
              mimeType: 'video/mp4',
              totalBytes: 55000,
            ),
          ],
        ),
      );

      expect(await MessageRepo.findByGuid('temp-att-msg'), isNull);
      expect(await AttachmentRepo.findByGuid('temp-att-msg'), isNull);

      final realMsg = await MessageRepo.findByGuid('real-att-msg-1');
      expect(realMsg, isNotNull);
      expect(realMsg!.attachments.single.guid, 'at_0_real-att-msg-1');
      // Local dimensions & download flag preserved across replaceAttachment
      expect(realMsg.attachments.single.width, 1920);
      expect(realMsg.attachments.single.isDownloaded, isTrue);

      final uiMsg = seeded.msgSvc.struct.getMessage('real-att-msg-1');
      expect(uiMsg, isNotNull);
      expect(uiMsg!.attachments.single.guid, 'at_0_real-att-msg-1');
      expect(uiMsg.attachments.single.width, 1920);
      expect(uiMsg.attachments.single.isDownloaded, isTrue);
    });
  });

  // ===========================================================================
  // 3. URL Previews / Balloons & Push-Copy Gap Filling
  // ===========================================================================

  group('URL previews / balloons & push-copy gap filling', () {
    test('URLBalloonProvider with payloadData and hasDdResults round-trips through Drift', () async {
      await seedDmChat();

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-url-1',
            text: 'https://bluebubbles.app',
            isFromMe: false,
            handleId: 10,
            hasDdResults: true,
            balloonBundleId: 'com.apple.messages.URLBalloonProvider',
            dateCreated: DateTime.utc(2026, 2, 3, 9, 0),
            payloadData: PayloadData(
              type: PayloadType.url,
              urlData: [
                UrlPreviewData(
                  title: 'BlueBubbles',
                  summary: 'Open-source iMessage ecosystem',
                  url: 'https://bluebubbles.app',
                ),
              ],
            ),
          ),
        ),
      );

      final saved = await MessageRepo.findByGuid('msg-url-1');
      expect(saved, isNotNull);
      expect(saved!.isLegacyUrlPreview, isTrue);
      expect(saved.hasDdResults, isTrue);
      expect(saved.payloadData?.urlData?.first.title, 'BlueBubbles');
      expect(saved.payloadData?.urlData?.first.url, 'https://bluebubbles.app');
    });

    test('push/trimmed copy saved first is enriched by full socket copy, and a later push copy never clobbers rich fields', () async {
      final seeded = await seedDmChat();
      final ts = DateTime.utc(2026, 2, 3, 10, 0);

      // 1) Trimmed push copy arrives via MethodChannel without payloadData / attributedBody
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.methodChannel,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-push-rich-1',
            text: 'https://example.com',
            isFromMe: false,
            handleId: 10,
            hasDdResults: true,
            balloonBundleId: 'com.apple.messages.URLBalloonProvider',
            dateCreated: ts,
          ),
        ),
      );

      final afterPush = (await MessageRepo.findByGuid('msg-push-rich-1'))!;
      expect(afterPush.payloadData, isNull);
      expect(afterPush.attributedBody, isEmpty);

      // 2) Full socket copy arrives with the exact same GUID & dateCreated -> bypasses dedupe & fills gaps
      final fullMessage = Message(
        guid: 'msg-push-rich-1',
        text: 'https://example.com',
        isFromMe: false,
        handleId: 10,
        hasDdResults: true,
        balloonBundleId: 'com.apple.messages.URLBalloonProvider',
        dateCreated: ts,
        country: 'US',
        attributedBody: [
          AttributedBody(
            string: 'https://example.com',
            runs: [Run(range: [0, 19], attributes: Attributes(messagePart: 0))],
          ),
        ],
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [UrlPreviewData(title: 'Example Domain', url: 'https://example.com')],
        ),
      );
      expect(fullMessage.fillsGapsIn(afterPush), isTrue);

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: fullMessage,
        ),
      );

      final afterSocket = (await MessageRepo.findByGuid('msg-push-rich-1'))!;
      expect(afterSocket.payloadData?.urlData?.first.title, 'Example Domain');
      expect(afterSocket.attributedBody, hasLength(1));
      expect(afterSocket.country, 'US');
      expect(seeded.msgSvc.struct.getMessage('msg-push-rich-1')!.payloadData?.urlData?.first.title, 'Example Domain');

      // 3) Another trimmed push updated-message arrives (e.g. delivery receipt) without payloadData -> preserves rich data
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.methodChannel,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-push-rich-1',
            text: 'https://example.com',
            isFromMe: false,
            handleId: 10,
            hasDdResults: true,
            balloonBundleId: 'com.apple.messages.URLBalloonProvider',
            dateCreated: ts,
            dateDelivered: ts.add(const Duration(seconds: 1)),
            isDelivered: true,
          ),
        ),
      );

      final afterLatePush = (await MessageRepo.findByGuid('msg-push-rich-1'))!;
      expect(afterLatePush.payloadData?.urlData?.first.title, 'Example Domain');
      expect(afterLatePush.attributedBody, hasLength(1));
      expect(afterLatePush.country, 'US');
    });
  });

  // ===========================================================================
  // 4. GamePigeon App Sessions
  // ===========================================================================

  group('GamePigeon app sessions', () {
    test('UPDATE turns retire earlier turns to SUPERSEDED in DB & MessagesService; stale UPDATE never downgrades', () async {
      final seeded = await seedDmChat();
      final t1 = DateTime.utc(2026, 2, 4, 12, 0);
      final t2 = DateTime.utc(2026, 2, 4, 12, 1);
      final t3 = DateTime.utc(2026, 2, 4, 12, 2);

      // Turn 1: Root invite
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'gp-turn-1',
            isFromMe: false,
            handleId: 10,
            balloonBundleId: _gamePigeonBundleId,
            dateCreated: t1,
            payloadData: PayloadData(
              type: PayloadType.app,
              appData: [iMessageAppData(appName: 'GamePigeon', sessionId: 'sess-8ball', ldText: "Let's play 8-Ball")],
            ),
          ),
        ),
      );

      // Turn 2: UPDATE pointing at gp-turn-1 -> retires gp-turn-1 to SUPERSEDED
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'gp-turn-2',
            isFromMe: true,
            balloonBundleId: _gamePigeonBundleId,
            associatedMessageGuid: 'gp-turn-1',
            associatedMessageType: AppSessionTypes.UPDATE,
            dateCreated: t2,
            payloadData: PayloadData(
              type: PayloadType.app,
              appData: [iMessageAppData(appName: 'GamePigeon', sessionId: 'sess-8ball', ldText: 'Your turn')],
            ),
          ),
        ),
      );

      final turn1After2 = (await MessageRepo.findByGuid('gp-turn-1'))!;
      expect(turn1After2.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(turn1After2.associatedMessageGuid, 'gp-turn-1');
      // UPDATE is NOT a reaction -> must NOT set false hasReactions on root
      expect(turn1After2.hasReactions, isFalse);
      expect(seeded.msgSvc.messageStates['gp-turn-1']!.associatedMessageType.value, AppSessionTypes.SUPERSEDED);

      // Turn 3: UPDATE pointing at gp-turn-1 -> retires gp-turn-2 to SUPERSEDED
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'gp-turn-3',
            isFromMe: false,
            handleId: 10,
            balloonBundleId: _gamePigeonBundleId,
            associatedMessageGuid: 'gp-turn-1',
            associatedMessageType: AppSessionTypes.UPDATE,
            dateCreated: t3,
            payloadData: PayloadData(
              type: PayloadType.app,
              appData: [iMessageAppData(appName: 'GamePigeon', sessionId: 'sess-8ball', ldText: 'You win!')],
            ),
          ),
        ),
      );

      final turn2After3 = (await MessageRepo.findByGuid('gp-turn-2'))!;
      expect(turn2After3.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(seeded.msgSvc.messageStates['gp-turn-2']!.associatedMessageType.value, AppSessionTypes.SUPERSEDED);

      // Stale updated-message for gp-turn-2 still claiming UPDATE (with a delivery receipt) must NOT downgrade SUPERSEDED
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'gp-turn-2',
            isFromMe: true,
            balloonBundleId: _gamePigeonBundleId,
            associatedMessageGuid: 'gp-turn-1',
            associatedMessageType: AppSessionTypes.UPDATE,
            dateCreated: t2,
            dateDelivered: t2.add(const Duration(seconds: 10)),
            isDelivered: true,
          ),
        ),
      );

      final turn2AfterStale = (await MessageRepo.findByGuid('gp-turn-2'))!;
      expect(turn2AfterStale.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(
        turn2AfterStale.dateDelivered?.millisecondsSinceEpoch,
        t2.add(const Duration(seconds: 10)).millisecondsSinceEpoch,
      );
      expect(seeded.msgSvc.messageStates['gp-turn-2']!.associatedMessageType.value, AppSessionTypes.SUPERSEDED);
    });
  });

  // ===========================================================================
  // 5. Polls (com.apple.messages.Polls)
  // ===========================================================================

  group('Polls (com.apple.messages.Polls)', () {
    test('root poll, re-sent state UPDATE retiring earlier state, and 4000/4001 votes update PollState cleanly', () async {
      final seeded = await seedDmChat();
      final t0 = DateTime.utc(2026, 2, 5, 10, 0);

      // 1) Root poll state
      final rootPoll = Message(
        guid: 'poll-root-1',
        isFromMe: false,
        handleId: 10,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        dateCreated: t0,
        payloadData: _pollStatePayload([(id: 'opt-pizza', text: 'Pizza'), (id: 'opt-tacos', text: 'Tacos')]),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: rootPoll,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final savedRoot = (await MessageRepo.findByGuid('poll-root-1'))!;
      final pollState = seeded.msgSvc.getOrCreatePollState(savedRoot);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(pollState.poll.value, isNotNull);
      expect(pollState.poll.value!.options.map((o) => o.text).toList(), ['Pizza', 'Tacos']);
      expect(pollState.poll.value!.latestState.guid, 'poll-root-1');

      // 2) Re-sent poll state (UPDATE adding a 3rd option) retires root to SUPERSEDED
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'poll-state-2',
            isFromMe: true,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'poll-root-1',
            associatedMessageType: AppSessionTypes.UPDATE,
            dateCreated: t0.add(const Duration(minutes: 1)),
            payloadData: _pollStatePayload([
              (id: 'opt-pizza', text: 'Pizza'),
              (id: 'opt-tacos', text: 'Tacos'),
              (id: 'opt-sushi', text: 'Sushi'),
            ]),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final rootAfterResend = (await MessageRepo.findByGuid('poll-root-1'))!;
      expect(rootAfterResend.associatedMessageType, AppSessionTypes.SUPERSEDED);
      expect(rootAfterResend.hasReactions, isFalse);
      expect(pollState.poll.value!.options.map((o) => o.text).toList(), ['Pizza', 'Tacos', 'Sushi']);
      expect(pollState.poll.value!.latestState.guid, 'poll-state-2');

      // 3) Alice casts vote (4000) for Pizza, then changes vote (older rewritten to 4001, newer 4000 for Sushi)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'poll-vote-alice-1',
            isFromMe: false,
            handleId: 10,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'poll-state-2',
            associatedMessageType: AppSessionTypes.POLL_VOTE,
            dateCreated: t0.add(const Duration(minutes: 2)),
            payloadData: PollPayload.votePayload(['opt-pizza']),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(pollState.poll.value!.voterCount, 1);
      expect(pollState.poll.value!.votesFor('opt-pizza'), hasLength(1));

      // Older vote updated to 4001, newer 4000 vote from Alice for Sushi + my 4000 vote for Tacos
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'poll-vote-alice-1',
            isFromMe: false,
            handleId: 10,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'poll-state-2',
            associatedMessageType: '4001',
            dateCreated: t0.add(const Duration(minutes: 2)),
            payloadData: PollPayload.votePayload(['opt-pizza']),
          ),
        ),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'poll-vote-alice-2',
            isFromMe: false,
            handleId: 10,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'poll-state-2',
            associatedMessageType: AppSessionTypes.POLL_VOTE,
            dateCreated: t0.add(const Duration(minutes: 3)),
            payloadData: PollPayload.votePayload(['opt-sushi']),
          ),
        ),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'poll-vote-me-1',
            isFromMe: true,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            associatedMessageGuid: 'poll-state-2',
            associatedMessageType: AppSessionTypes.POLL_VOTE,
            dateCreated: t0.add(const Duration(minutes: 4)),
            payloadData: PollPayload.votePayload(['opt-tacos']),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final assembled = pollState.poll.value!;
      expect(assembled.voterCount, 2);
      expect(assembled.votesFor('opt-pizza'), isEmpty);
      expect(assembled.votesFor('opt-sushi'), hasLength(1));
      expect(assembled.votesFor('opt-tacos'), hasLength(1));
      expect(assembled.mySelection, {'opt-tacos'});

      // Poll votes are not rendered as standalone message bubbles or tapback badges
      expect(seeded.msgSvc.struct.messages.where((m) => AppSessionTypes.isPollVote(m)), isEmpty);
      final state2 = seeded.msgSvc.struct.getMessage('poll-state-2')!;
      expect(state2.reactions, isEmpty);

      // Chat latestMessage stays valid (points to newest persisted vote with non-null ID)
      final dbChat = await ChatRepo.findByGuid(dmChatGuid);
      expect(dbChat!.latestMessageId, isNotNull);
    });
  });

  // ===========================================================================
  // 6. Genmoji
  // ===========================================================================

  group('Genmoji ingestion (inline vs standalone)', () {
    test('inline Genmoji with U+FFFC + __kIMEmojiImageAttributeName preserves inlineRuns and attachment; standalone has empty inlineRuns', () async {
      await seedDmChat();
      const objChar = '\uFFFC';

      // Inline Genmoji paired with text in the same messagePart (part 0)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-genmoji-inline',
            text: 'Look at this $objChar!',
            isFromMe: false,
            handleId: 10,
            hasAttachments: true,
            dateCreated: DateTime.utc(2026, 2, 6, 10, 0),
            attributedBody: [
              AttributedBody(
                string: 'Look at this $objChar!',
                runs: [
                  Run(range: [0, 13], attributes: Attributes(messagePart: 0)),
                  Run(
                    range: [13, 1],
                    attributes: Attributes(
                      messagePart: 0,
                      attachmentGuid: 'att-genmoji-1',
                      emojiImage: true,
                    ),
                  ),
                  Run(range: [14, 1], attributes: Attributes(messagePart: 0)),
                ],
              ),
            ],
          ),
          attachments: [
            Attachment(guid: 'att-genmoji-1', transferName: 'genmoji.heics', mimeType: 'image/heics'),
          ],
        ),
      );

      // Standalone Genmoji (only run in its part -> renders as standalone image, not inline)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-genmoji-standalone',
            text: objChar,
            isFromMe: false,
            handleId: 10,
            hasAttachments: true,
            dateCreated: DateTime.utc(2026, 2, 6, 10, 1),
            attributedBody: [
              AttributedBody(
                string: objChar,
                runs: [
                  Run(
                    range: [0, 1],
                    attributes: Attributes(
                      messagePart: 0,
                      attachmentGuid: 'att-genmoji-2',
                      emojiImage: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
          attachments: [
            Attachment(guid: 'att-genmoji-2', transferName: 'big_genmoji.heics', mimeType: 'image/heics'),
          ],
        ),
      );

      final inline = (await MessageRepo.findByGuid('msg-genmoji-inline'))!;
      expect(inline.attachments.single.guid, 'att-genmoji-1');
      final inlineRuns = inline.attributedBody.first.inlineRuns.toList();
      expect(inlineRuns, hasLength(1));
      expect(inlineRuns.first.isEmojiImage, isTrue);
      expect(inlineRuns.first.attributes!.attachmentGuid, 'att-genmoji-1');
      expect(inlineRuns.first.attributes!.rawAttributes['__kIMEmojiImageAttributeName'], isNotNull);

      final standalone = (await MessageRepo.findByGuid('msg-genmoji-standalone'))!;
      expect(standalone.attachments.single.guid, 'att-genmoji-2');
      expect(standalone.attributedBody.first.runs.single.isEmojiImage, isTrue);
      expect(standalone.attributedBody.first.inlineRuns, isEmpty);
    });
  });

  // ===========================================================================
  // 7. Reactions & Stickers
  // ===========================================================================

  group('Reactions & stickers', () {
    test('classic, emoji (2006/3006), sticker tapback (2007/3007), placed sticker, removal & failed removal', () async {
      final seeded = await seedDmChat();
      final t0 = DateTime.utc(2026, 2, 7, 10, 0);

      // Parent target message
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-react-target',
            text: 'React to me',
            isFromMe: true,
            dateCreated: t0,
          ),
        ),
      );

      // 1) Classic tapback (love)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-love-1',
            isFromMe: false,
            handleId: 10,
            associatedMessageGuid: 'msg-react-target',
            associatedMessageType: ReactionTypes.LOVE,
            dateCreated: t0.add(const Duration(seconds: 5)),
          ),
        ),
      );

      // 2) Emoji tapback (2006 + 🔥) from me
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-emoji-1',
            isFromMe: true,
            associatedMessageGuid: 'msg-react-target',
            associatedMessageType: ReactionTypes.EMOJI,
            associatedMessageEmoji: '🔥',
            dateCreated: t0.add(const Duration(seconds: 10)),
          ),
        ),
      );

      // 3) Sticker tapback (2007 + attachment)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-sticker-tb-1',
            isFromMe: false,
            handleId: 10,
            hasAttachments: true,
            associatedMessageGuid: 'msg-react-target',
            associatedMessageType: ReactionTypes.STICKER,
            dateCreated: t0.add(const Duration(seconds: 15)),
          ),
          attachments: [
            Attachment(guid: 'att-st-tb-1', transferName: 'cat.png', mimeType: 'image/png'),
          ],
        ),
      );

      // 4) Placed sticker with stickerPlacement coordinates
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-placed-sticker-1',
            isFromMe: false,
            handleId: 10,
            hasAttachments: true,
            associatedMessageGuid: 'msg-react-target',
            associatedMessageType: ReactionTypes.PLACED_STICKER,
            dateCreated: t0.add(const Duration(seconds: 20)),
          ),
          attachments: [
            Attachment(
              guid: 'att-placed-1',
              transferName: 'star.png',
              mimeType: 'image/png',
              stickerPlacement: const {
                'xScalar': 0.4,
                'yScalar': 0.6,
                'scale': 1.25,
                'rotation': 0.15,
                'parentPreviewWidth': 280.0,
              },
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final parentDb = (await MessageRepo.findByGuid('msg-react-target'))!;
      expect(parentDb.hasReactions, isTrue);

      final placedDb = (await MessageRepo.findByGuid('rx-placed-sticker-1'))!;
      expect(placedDb.isSticker, isTrue);
      expect(placedDb.attachments.single.stickerPlacement?['xScalar'], closeTo(0.4, 0.001));
      expect(placedDb.attachments.single.stickerPlacement?['scale'], closeTo(1.25, 0.001));

      final parentState = seeded.msgSvc.messageStates['msg-react-target']!;
      expect(parentState.associatedMessages.length, 4);

      // 5) Successful removal of my emoji tapback (3006)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-emoji-remove-1',
            isFromMe: true,
            associatedMessageGuid: 'msg-react-target',
            associatedMessageType: ReactionTypes.REMOVED_EMOJI,
            associatedMessageEmoji: '🔥',
            dateCreated: t0.add(const Duration(seconds: 25)),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final tapbacksOnly = parentState.associatedMessages
          .where((m) => ReactionTypes.isTapbackType(m.associatedMessageType))
          .toList();
      final uniqueAfterRemove = getUniqueReactionMessages(tapbacksOnly);
      // My emoji tapback was removed; Alice's latest tapback is her sticker tapback (2007)
      expect(uniqueAfterRemove.map((m) => m.guid), ['rx-sticker-tb-1']);

      // 6) Failed removal (-love with error > 0) stays visible in getUniqueReactionMessages so user can retry/dismiss
      final failedRemoval = Message(
        guid: 'rx-failed-unlove',
        isFromMe: true,
        associatedMessageGuid: 'msg-react-target',
        associatedMessageType: '-${ReactionTypes.LOVE}',
        error: 4,
        dateCreated: t0.add(const Duration(seconds: 30)),
      );
      final withFailed = getUniqueReactionMessages([
        ...parentState.associatedMessages.where((m) => ReactionTypes.isTapbackType(m.associatedMessageType)),
        failedRemoval,
      ]);
      expect(withFailed.any((m) => m.guid == 'rx-failed-unlove'), isTrue);
    });

    test('out-of-order reaction arriving BEFORE target propagates hasReactions in both directions', () async {
      await seedDmChat();
      final t0 = DateTime.utc(2026, 2, 7, 11, 0);

      // Reaction arrives first while target doesn't exist yet
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'rx-early-1',
            isFromMe: false,
            handleId: 10,
            associatedMessageGuid: 'msg-late-target',
            associatedMessageType: ReactionTypes.LIKE,
            dateCreated: t0.add(const Duration(seconds: 2)),
          ),
        ),
      );

      // Target message arrives second -> ChatActions detects the waiting reaction and sets hasReactions = true
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-late-target',
            text: 'Arrived after its reaction',
            isFromMe: true,
            dateCreated: t0,
          ),
        ),
      );

      final target = (await MessageRepo.findByGuid('msg-late-target'))!;
      expect(target.hasReactions, isTrue);
    });
  });

  // ===========================================================================
  // 8. Edits, Unsends & Receipt Progression
  // ===========================================================================

  group('Edits, unsends & receipt progression', () {
    test('delivery -> read -> played progression, edit, stale edit ignored, and full unsend', () async {
      final seeded = await seedDmChat();
      final t0 = DateTime.utc(2026, 2, 8, 10, 0);
      final tDeliv = t0.add(const Duration(seconds: 3));
      final tRead = t0.add(const Duration(seconds: 10));
      final tPlayed = t0.add(const Duration(seconds: 20));
      final tEdit1 = t0.add(const Duration(seconds: 30));
      final tEdit2 = t0.add(const Duration(seconds: 40));
      final tUnsend = t0.add(const Duration(seconds: 50));

      // Initial message
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Original typo',
            isFromMe: true,
            dateCreated: t0,
          ),
        ),
      );

      // Delivered -> Read -> Played
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Original typo',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            isDelivered: true,
          ),
        ),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Original typo',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            dateRead: tRead,
            isDelivered: true,
          ),
        ),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Original typo',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            dateRead: tRead,
            datePlayed: tPlayed,
            isDelivered: true,
          ),
        ),
      );

      final afterReceipts = (await MessageRepo.findByGuid('msg-lifecycle-1'))!;
      expect(afterReceipts.dateDelivered?.millisecondsSinceEpoch, tDeliv.millisecondsSinceEpoch);
      expect(afterReceipts.dateRead?.millisecondsSinceEpoch, tRead.millisecondsSinceEpoch);
      expect(afterReceipts.datePlayed?.millisecondsSinceEpoch, tPlayed.millisecondsSinceEpoch);

      // Edit v2 arrives via push (omits datePlayed -> handler preserves existing datePlayed so edit applies!)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.methodChannel,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Fixed v2',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            dateRead: tRead,
            dateEdited: tEdit2,
            isDelivered: true,
            messageSummaryInfo: [
              MessageSummaryInfo(
                retractedParts: [],
                editedContent: {},
                originalTextRange: {},
                editedParts: [0],
              ),
            ],
          ),
        ),
      );

      final afterEdit2 = (await MessageRepo.findByGuid('msg-lifecycle-1'))!;
      expect(afterEdit2.text, 'Fixed v2');
      expect(afterEdit2.dateEdited?.millisecondsSinceEpoch, tEdit2.millisecondsSinceEpoch);
      expect(afterEdit2.datePlayed?.millisecondsSinceEpoch, tPlayed.millisecondsSinceEpoch);
      expect(afterEdit2.messageSummaryInfo.first.editedParts, [0]);

      // Stale older edit v1 arrives -> MUST be ignored
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: 'Stale v1',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            dateRead: tRead,
            datePlayed: tPlayed,
            dateEdited: tEdit1,
            isDelivered: true,
          ),
        ),
      );

      final afterStale = (await MessageRepo.findByGuid('msg-lifecycle-1'))!;
      expect(afterStale.text, 'Fixed v2');
      expect(afterStale.dateEdited?.millisecondsSinceEpoch, tEdit2.millisecondsSinceEpoch);
      expect(seeded.msgSvc.messageStates['msg-lifecycle-1']!.text.value, 'Fixed v2');

      // Full unsend arrives (empty text & body, retractedParts: [0])
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-lifecycle-1',
            text: '',
            isFromMe: true,
            dateCreated: t0,
            dateDelivered: tDeliv,
            dateRead: tRead,
            datePlayed: tPlayed,
            dateEdited: tUnsend,
            isDelivered: true,
            attributedBody: const [],
            messageSummaryInfo: [
              MessageSummaryInfo(
                retractedParts: [0],
                editedContent: {},
                originalTextRange: {},
                editedParts: [],
              ),
            ],
          ),
        ),
      );

      final afterUnsend = (await MessageRepo.findByGuid('msg-lifecycle-1'))!;
      expect(afterUnsend.text, isEmpty);
      expect(afterUnsend.attributedBody, isEmpty);
      expect(afterUnsend.hasUnsentParts, isTrue);
      expect(afterUnsend.retractedParts, [0]);
      expect(seeded.msgSvc.messageStates['msg-lifecycle-1']!.text.value, isEmpty);
    });
  });

  // ===========================================================================
  // 9. Send Later
  // ===========================================================================

  group('Send Later lifecycle', () {
    test('scheduled message does not become latestMessage, reschedules backward & forward, transitions to sent, and ignores stale copies', () async {
      await seedDmChat();
      final now = DateTime.now().toUtc();
      final regularTime = now.subtract(const Duration(minutes: 10));
      final dueInitial = now.add(const Duration(hours: 4));
      final dueEarlier = now.add(const Duration(hours: 2));
      final dueLater = now.add(const Duration(hours: 6));
      final sentTime = now.subtract(const Duration(seconds: 5));

      // Seed a regular message as current chat.latestMessage
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-before-sl',
            text: 'Current latest',
            isFromMe: false,
            handleId: 10,
            dateCreated: regularTime,
          ),
        ),
      );
      final beforeDb = (await MessageRepo.findByGuid('msg-before-sl'))!;

      // 1) Scheduled Send Later message arrives (future dateCreated)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-1',
            text: 'Scheduled hello',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 1,
            dateCreated: dueInitial,
          ),
        ),
      );

      // Must be saved in DB, but chat.latestMessage MUST stay on msg-before-sl
      final slSaved = (await MessageRepo.findByGuid('msg-sl-1'))!;
      expect(slSaved.isPendingSendLater, isTrue);
      expect((await ChatRepo.findByGuid(dmChatGuid))!.latestMessageId, beforeDb.id);

      // 2) Reschedule BACKWARD (earlier date) and change text
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-1',
            text: 'Scheduled earlier',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: dueEarlier,
          ),
        ),
      );
      final afterBackward = (await MessageRepo.findByGuid('msg-sl-1'))!;
      expect(afterBackward.dateCreated?.millisecondsSinceEpoch, dueEarlier.millisecondsSinceEpoch);
      expect(afterBackward.text, 'Scheduled earlier');

      // 3) Reschedule FORWARD (later date)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-1',
            text: 'Scheduled later',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: dueLater,
          ),
        ),
      );
      final afterForward = (await MessageRepo.findByGuid('msg-sl-1'))!;
      expect(afterForward.dateCreated?.millisecondsSinceEpoch, dueLater.millisecondsSinceEpoch);
      expect((await ChatRepo.findByGuid(dmChatGuid))!.latestMessageId, beforeDb.id);

      // 4) Transition from Send Later -> regular sent message (scheduleType/scheduleState cleared)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-1',
            text: 'Scheduled later',
            isFromMe: true,
            scheduleType: null,
            scheduleState: null,
            dateCreated: sentTime,
            isDelivered: true,
          ),
        ),
      );

      final afterSent = (await MessageRepo.findByGuid('msg-sl-1'))!;
      expect(afterSent.isSendLater, isFalse);
      expect(afterSent.dateCreated?.millisecondsSinceEpoch, sentTime.millisecondsSinceEpoch);
      expect((await ChatRepo.findByGuid(dmChatGuid))!.latestMessageId, afterSent.id);
      expect(ChatsSvc.getChatState(dmChatGuid)!.latestMessage.value?.guid, 'msg-sl-1');

      // 5) Stale Send Later copy arriving AFTER sent MUST be ignored
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-1',
            text: 'Stale scheduled copy',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: dueLater,
          ),
        ),
      );

      final afterStale = (await MessageRepo.findByGuid('msg-sl-1'))!;
      expect(afterStale.isSendLater, isFalse);
      expect(afterStale.text, 'Scheduled later');
      expect(afterStale.dateCreated?.millisecondsSinceEpoch, sentTime.millisecondsSinceEpoch);
    });

    test('canceled Send Later sets dateDeleted, removes from live view, and ignores stale pending copy', () async {
      final seeded = await seedDmChat();
      final now = DateTime.now().toUtc();
      final due = now.add(const Duration(hours: 3));

      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-cancel',
            text: 'Cancel me',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: due,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(seeded.msgSvc.struct.getMessage('msg-sl-cancel'), isNotNull);

      // Cancel via updated-message with dateDeleted
      final canceledAt = now;
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-cancel',
            text: 'Cancel me',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: due,
            dateDeleted: canceledAt,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final canceledDb = (await MessageRepo.findByGuid('msg-sl-cancel'))!;
      expect(canceledDb.dateDeleted, isNotNull);
      expect(canceledDb.isPendingSendLater, isFalse);
      expect(seeded.msgSvc.struct.getMessage('msg-sl-cancel'), isNull);

      // Stale pending copy arriving after cancellation is ignored
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: dmChatGuid),
          message: Message(
            guid: 'msg-sl-cancel',
            text: 'Resurrect attempt',
            isFromMe: true,
            scheduleType: Message.sendLaterType,
            scheduleState: 2,
            dateCreated: due.add(const Duration(hours: 1)),
            dateDeleted: null,
          ),
        ),
      );

      final afterStale = (await MessageRepo.findByGuid('msg-sl-cancel'))!;
      expect(afterStale.dateDeleted, isNotNull);
      expect(afterStale.text, 'Cancel me');
    });
  });

  // ===========================================================================
  // 10. Group Events & Group Photo Resend Dropping
  // ===========================================================================

  group('Group events & group photo resend dropping', () {
    test('participant add/remove, group rename, audio kept (itemType 5), and FaceTime call (itemType 6)', () async {
      await seedGroupChat();
      final t0 = DateTime.utc(2026, 2, 9, 10, 0);

      var serverParticipants = [
        {'originalROWID': 10, 'address': 'alice@example.com', 'service': 'iMessage'},
        {'originalROWID': 20, 'address': 'bob@example.com', 'service': 'iMessage'},
        {'originalROWID': 30, 'address': 'carol@example.com', 'service': 'iMessage'},
      ];
      var serverDisplayName = 'Squad';

      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/$groupChatGuid')) {
          return _jsonBody({
            'status': 200,
            'data': {
              'guid': groupChatGuid,
              'chatIdentifier': 'chat123456',
              'displayName': serverDisplayName,
              'style': 43,
              'participants': serverParticipants,
            },
          });
        }
        return _jsonBody({'status': 200, 'data': null});
      };

      // 1) Participant added (itemType: 1, groupActionType: 0)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-add-carol',
            itemType: 1,
            groupActionType: 0,
            isFromMe: false,
            handleId: 10,
            otherHandle: 30,
            dateCreated: t0,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final chatAfterAdd = (await ChatRepo.findByGuid(groupChatGuid))!;
      expect(chatAfterAdd.handles.map((h) => h.address).toSet(), {
        'alice@example.com',
        'bob@example.com',
        'carol@example.com',
      });
      final addMsg = (await MessageRepo.findByGuid('grp-add-carol'))!;
      expect(addMsg.buildGroupEventText('Alice', otherName: 'Carol'), 'Alice added Carol to the conversation.');

      // 2) Participant removed (itemType: 1, groupActionType: 1)
      serverParticipants = serverParticipants.where((p) => p['address'] != 'carol@example.com').toList();
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-rem-carol',
            itemType: 1,
            groupActionType: 1,
            isFromMe: true,
            otherHandle: 30,
            dateCreated: t0.add(const Duration(minutes: 1)),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final chatAfterRem = (await ChatRepo.findByGuid(groupChatGuid))!;
      expect(chatAfterRem.handles.map((h) => h.address).toSet(), {'alice@example.com', 'bob@example.com'});
      final remMsg = (await MessageRepo.findByGuid('grp-rem-carol'))!;
      expect(remMsg.buildGroupEventText('You', otherName: 'Carol'), 'You removed Carol from the conversation.');

      // 3) Group rename (itemType: 2)
      serverDisplayName = 'Weekend Trip';
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-rename-1',
            itemType: 2,
            groupTitle: 'Weekend Trip',
            isFromMe: false,
            handleId: 10,
            dateCreated: t0.add(const Duration(minutes: 2)),
          ),
        ),
      );

      final chatAfterRename = (await ChatRepo.findByGuid(groupChatGuid))!;
      expect(chatAfterRename.displayName, 'Weekend Trip');
      final renameMsg = (await MessageRepo.findByGuid('grp-rename-1'))!;
      expect(renameMsg.buildGroupEventText('Alice'), 'Alice named the conversation "Weekend Trip".');

      // 4) Audio kept (itemType: 5) and FaceTime call (itemType: 6)
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-audio-kept',
            itemType: 5,
            subject: 'Audio Message',
            isFromMe: false,
            handleId: 20,
            dateCreated: t0.add(const Duration(minutes: 3)),
          ),
        ),
      );
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-facetime',
            itemType: 6,
            isFromMe: true,
            dateCreated: t0.add(const Duration(minutes: 4)),
          ),
        ),
      );

      final kept = (await MessageRepo.findByGuid('grp-audio-kept'))!;
      expect(kept.isKeptAudio, isTrue);
      expect(kept.buildGroupEventText('Bob'), 'Bob kept an audio message.');

      final ft = (await MessageRepo.findByGuid('grp-facetime'))!;
      expect(ft.groupEventText, 'You started a FaceTime call.');
    });

    test('group photo change, remove, and duplicate 3/3 resend dropping (new GUID & same GUID)', () async {
      await seedGroupChat(customAvatarPath: 'cached://chatAvatars/old.jpg');
      final t0 = DateTime.utc(2026, 2, 9, 12, 0);

      adapter.handler = (options) async {
        if (options.path.endsWith('/chat/$groupChatGuid/icon')) {
          return ResponseBody.fromBytes([0xFF, 0xD8, 0xFF, 0xD9], 200);
        }
        if (options.path.endsWith('/chat/$groupChatGuid')) {
          return _jsonBody({
            'status': 200,
            'data': {
              'guid': groupChatGuid,
              'chatIdentifier': 'chat123456',
              'displayName': 'Squad',
              'style': 43,
              'participants': [
                {'originalROWID': 10, 'address': 'alice@example.com', 'service': 'iMessage'},
                {'originalROWID': 20, 'address': 'bob@example.com', 'service': 'iMessage'},
              ],
            },
          });
        }
        return _jsonBody({'status': 200, 'data': null});
      };

      // 1) Person changes group photo (itemType: 3, groupActionType: 1) with photo GUID 'photo-A'
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid, serverGroupPhotoGuid: 'photo-A'),
          message: Message(
            guid: 'grp-photo-change-A',
            itemType: 3,
            groupActionType: 1,
            isFromMe: false,
            handleId: 10,
            dateCreated: t0,
          ),
          attachments: [
            Attachment(guid: 'photo-A', transferName: 'group.jpg', mimeType: 'image/jpeg'),
          ],
        ),
      );
      expect((await ChatRepo.findByGuid(groupChatGuid))!.knownGroupPhotoGuid, 'photo-A');
      expect(await MessageRepo.findByGuid('grp-photo-change-A'), isNotNull);

      // 2) Duplicate 3/3 photo state resend under a NEW message GUID carrying the SAME 'photo-A' -> DROPPED!
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid, serverGroupPhotoGuid: 'photo-A'),
          message: Message(
            guid: 'grp-photo-state-resend-A',
            itemType: 3,
            groupActionType: 3,
            isFromMe: false,
            dateCreated: t0.add(const Duration(minutes: 5)),
          ),
          attachments: [
            Attachment(guid: 'photo-A', transferName: 'group.jpg', mimeType: 'image/jpeg'),
          ],
        ),
      );
      expect(await MessageRepo.findByGuid('grp-photo-state-resend-A'), isNull);

      // 3) New 3/3 photo state with DIFFERENT photo GUID 'photo-B' -> ACCEPTED & updates knownGroupPhotoGuid
      final tPhotoB = t0.add(const Duration(minutes: 10));
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid, serverGroupPhotoGuid: 'photo-B'),
          message: Message(
            guid: 'grp-photo-state-B',
            itemType: 3,
            groupActionType: 3,
            isFromMe: false,
            dateCreated: tPhotoB,
          ),
          attachments: [
            Attachment(guid: 'photo-B', transferName: 'group_b.jpg', mimeType: 'image/jpeg'),
          ],
        ),
      );
      expect((await ChatRepo.findByGuid(groupChatGuid))!.knownGroupPhotoGuid, 'photo-B');
      final savedPhotoB = (await MessageRepo.findByGuid('grp-photo-state-B'))!;
      expect(savedPhotoB.dateCreated?.millisecondsSinceEpoch, tPhotoB.millisecondsSinceEpoch);

      // 4) Same-GUID 3/3 resend via updated-message dated later -> DROPPED by isGroupPhotoResend!
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.updatedMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid, serverGroupPhotoGuid: 'photo-B'),
          message: Message(
            guid: 'grp-photo-state-B',
            itemType: 3,
            groupActionType: 3,
            isFromMe: false,
            dateCreated: tPhotoB.add(const Duration(hours: 1)),
          ),
        ),
      );
      expect((await MessageRepo.findByGuid('grp-photo-state-B'))!.dateCreated?.millisecondsSinceEpoch, tPhotoB.millisecondsSinceEpoch);

      // 5) Group photo explicitly removed (itemType: 3, groupActionType: 2) -> clears customAvatarPath
      // Allow unawaited getIcon() from step 3 to settle before removing the photo.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await handler.handle(
        IncomingPayload(
          type: MessageEventType.newMessage,
          source: MessageSource.socket,
          chat: Chat(guid: groupChatGuid),
          message: Message(
            guid: 'grp-photo-removed',
            itemType: 3,
            groupActionType: 2,
            isFromMe: true,
            dateCreated: t0.add(const Duration(minutes: 20)),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final chatAfterRemove = (await ChatRepo.findByGuid(groupChatGuid))!;
      expect(chatAfterRemove.customAvatarPath, isNull);
    });
  });
}
