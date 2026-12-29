import 'dart:async';
import 'dart:convert';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/method_channel_constants.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/method_channel_handlers.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

class _FakeMethodChannelDelegate implements MethodChannelServiceDelegate {
  @override
  bool headless = false;

  @override
  bool shouldIgnoreMessage = false;

  @override
  bool isRunning = false;

  @override
  Uint8List? previousArt;
}

class _ControllableLifecycleService extends LifecycleService {
  bool aliveOverride = true;

  @override
  bool get isAlive => aliveOverride;
}

class _RecordingIncomingMessageHandler extends IncomingMessageHandler {
  final List<({IncomingPayload payload, bool front})> handled = [];
  int catchUpRequests = 0;

  @override
  Future<void> handle(IncomingPayload payload, {bool front = false}) async {
    handled.add((payload: payload, front: front));
  }

  @override
  void requestCatchUp() {
    catchUpRequests++;
  }
}

class _RecordingOutgoingMessageHandler extends OutgoingMessageHandler {
  final List<OutgoingQueueItem> queued = [];
  bool simulateFailure = false;
  int failureErrorCode = 4;
  String nextTempGuid = 'temp-reply-guid-1';

  @override
  Future<void> queue(OutgoingQueueItem item) async {
    queued.add(item);
    if (item is OutgoingMessage) {
      item.message.guid = nextTempGuid;
      if (simulateFailure) {
        item.message.error = failureErrorCode;
        item.message.chatId = item.chat.id;
        await MessageRepo.upsertMessage(item.message);
        if (!(item.completer?.isCompleted ?? true)) {
          item.completer!.complete();
        }
        return;
      }
      if (!(item.completer?.isCompleted ?? true)) {
        item.completer!.complete();
      }
    }
  }
}

class _RecordingSocketService extends SocketService {
  int restartCalls = 0;

  @override
  void restartSocket() {
    restartCalls++;
  }
}

class _RecordingNotificationsService extends NotificationsService {
  final List<({Chat chat, bool scheduled})> failedToSendCalls = [];
  final List<List<String>> aliasesRemovedCalls = [];
  final List<({String? callUuid, String caller, Uint8List? chatIcon, bool isAudio})> incomingFaceTimeCalls = [];
  final List<String> clearedFaceTimeCalls = [];
  final List<({String chatGuid, int? readBefore})> clearedDesktopNotifs = [];

  @override
  Future<void> createFailedToSend(Chat chat, {bool scheduled = false}) async {
    failedToSendCalls.add((chat: chat, scheduled: scheduled));
  }

  @override
  Future<void> createAliasesRemovedNotification(List<String> aliases) async {
    aliasesRemovedCalls.add(List<String>.from(aliases));
  }

  @override
  Future<void> createIncomingFaceTimeNotification(
    String? callUuid,
    String caller,
    Uint8List? chatIcon,
    bool isAudio,
  ) async {
    incomingFaceTimeCalls.add((callUuid: callUuid, caller: caller, chatIcon: chatIcon, isAudio: isAudio));
  }

  @override
  Future<void> clearFaceTimeNotification(String callUuid) async {
    clearedFaceTimeCalls.add(callUuid);
  }

  @override
  Future<void> clearDesktopNotificationsForChat(String chatGuid, {int? readBefore}) async {
    clearedDesktopNotifs.add((chatGuid: chatGuid, readBefore: readBefore));
  }
}

class _RecordingIntentsService extends IntentsService {
  final List<String> answeredCallUuids = [];

  @override
  Future<void> answerFaceTime(String callUuid) async {
    answeredCallUuids.add(callUuid);
  }
}

class _RecordingActionHandler extends ActionHandler {
  final List<Chat> updatedChats = [];
  final List<({String event, Map<String, dynamic> data, String source, bool useQueue})> handledEvents = [];

  @override
  Future<Chat> handleNewOrUpdatedChat(Chat partialData) async {
    updatedChats.add(partialData);
    return partialData;
  }

  @override
  Future<void> handleEvent(String event, Map<String, dynamic> data, String source, {bool useQueue = true}) async {
    handledEvents.add((event: event, data: data, source: source, useQueue: useQueue));
  }
}

class _FakeContactServiceV2 extends ContactServiceV2 {
  final Map<String, ContactV2> contactsByAddress = {};
  final Map<String, Uint8List> avatarsByNativeId = {};

  @override
  Future<ContactV2?> getContact(String address) async => contactsByAddress[address];

  @override
  Future<Uint8List?> getContactAvatar(String nativeContactId) async => avatarsByNativeId[nativeContactId];
}

class _FakeGlobalIsolate extends Fake implements GlobalIsolate {
  final List<({IsolateRequestType type, dynamic input})> sentRequests = [];

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) callback) {}

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    sentRequests.add((type: type, input: input));
    return null as T;
  }
}

class _RecordedHttpRequest {
  final String method;
  final String path;
  final dynamic data;

  _RecordedHttpRequest(this.method, this.path, this.data);
}

typedef _HttpResponder = Future<ResponseBody> Function(RequestOptions options);

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.responder);

  final _HttpResponder responder;
  final List<_RecordedHttpRequest> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    requests.add(_RecordedHttpRequest(options.method, options.path, options.data));
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeHttpService extends HttpService {
  _FakeHttpService(this.adapter);

  final _StubHttpAdapter adapter;

  Future<void> initWithAdapter() async {
    await init();
    dio.httpClientAdapter = adapter;
  }
}

class _FakeMethodChannelService extends MethodChannelService {
  _FakeMethodChannelService() {
    actions = MethodChannelActions(this);
  }

  final List<({String method, dynamic arguments})> invocations = [];
  Future<dynamic> Function(String method, dynamic arguments)? onInvoke;

  @override
  Future<dynamic> invokeMethod(String method, [dynamic arguments]) async {
    invocations.add((method: method, arguments: arguments));
    if (onInvoke != null) {
      return onInvoke!(method, arguments);
    }
    return null;
  }
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

FCMData _validFcmData({String projectId = 'bb-project-1'}) => FCMData(
      projectID: projectId,
      storageBucket: '$projectId.appspot.com',
      apiKey: 'AIzaTestKey123',
      firebaseURL: 'https://$projectId.firebaseio.com',
      clientID: '123456789',
      applicationID: '1:123456789:android:abcdef',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late _ControllableLifecycleService lifecycleSvc;
  late ChatsService chatsSvc;
  late _RecordingIncomingMessageHandler incomingSvc;
  late _RecordingOutgoingMessageHandler outgoingSvc;
  late _RecordingSocketService socketSvc;
  late _RecordingNotificationsService notifSvc;
  late _RecordingIntentsService intentsSvc;
  late _RecordingActionHandler actionHandler;
  late _FakeContactServiceV2 contactSvc;
  late _FakeGlobalIsolate fakeIsolate;
  late _FakeMethodChannelService mcSvc;
  late _StubHttpAdapter httpAdapter;
  late _FakeHttpService httpSvc;
  late _FakeMethodChannelDelegate delegate;
  late MethodChannelHandlers handlers;

  _HttpResponder? nextHttpResponder;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_push_mc_test_');
    await GetIt.I.reset();
    Get.reset();
    setCapabilitiesForTesting(PlatformCapabilities.android());
    nextHttpResponder = null;

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    await Database.init(testOverride: AppDatabase.inMemory());

    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    prefsSvc = SharedPreferencesService();
    await prefsSvc.init();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://old.example.com';
    settingsSvc.settings.guidAuthKey.value = 'secret-pass';
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.enableFcm.value = true;
    settingsSvc.settings.keepAppAlive.value = false;
    settingsSvc.settings.privateMarkChatAsRead.value = false;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    lifecycleSvc = _ControllableLifecycleService()..aliveOverride = false;
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc, signalsReady: true);
    GetIt.I.signalReady(lifecycleSvc);

    fakeIsolate = _FakeGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    incomingSvc = _RecordingIncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(incomingSvc);

    outgoingSvc = _RecordingOutgoingMessageHandler();
    GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingSvc);

    socketSvc = _RecordingSocketService();
    GetIt.I.registerSingleton<SocketService>(socketSvc);

    notifSvc = _RecordingNotificationsService();
    GetIt.I.registerSingleton<NotificationsService>(notifSvc, signalsReady: true);
    GetIt.I.signalReady(notifSvc);

    intentsSvc = _RecordingIntentsService();
    GetIt.I.registerSingleton<IntentsService>(intentsSvc);

    contactSvc = _FakeContactServiceV2();
    GetIt.I.registerSingleton<ContactServiceV2>(contactSvc);

    mcSvc = _FakeMethodChannelService();
    GetIt.I.registerSingleton<MethodChannelService>(mcSvc, signalsReady: true);
    GetIt.I.signalReady(mcSvc);

    httpAdapter = _StubHttpAdapter((options) async {
      if (nextHttpResponder != null) {
        return nextHttpResponder!(options);
      }
      return _jsonResponse({'status': 200, 'data': {}});
    });
    httpSvc = _FakeHttpService(httpAdapter);
    await httpSvc.initWithAdapter();
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    actionHandler = _RecordingActionHandler();
    MessageHandlerSvc = actionHandler;
    Get.put<ActionHandler>(actionHandler);

    upr = UnifiedPushPanelRefresh();
    Get.put<UnifiedPushPanelRefresh>(upr);

    delegate = _FakeMethodChannelDelegate();
    handlers = MethodChannelHandlers(delegate);
  });

  tearDown(() async {
    setCapabilitiesForTesting(null);
    Get.reset();
    await Database.close();
    await GetIt.I.reset();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  // ── 1. MethodChannelHandlers ────────────────────────────────────────────────
  group('MethodChannelHandlers — Inbound Method Routing & Resilience', () {
    test('unknown method returns ok (true) without throwing', () async {
      final result = await handlers.handle(const MethodCall('non-existent-method'), {'foo': 'bar'});
      expect(result, isTrue);
    });

    test('NewServerUrl updates serverAddress, restarts socket only when non-headless and changed, and retries on null args', () async {
      // Null args -> retry (false).
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.newServerUrl), null),
        isFalse,
      );

      // New URL in foreground mode -> updates setting and restarts socket.
      delegate.headless = false;
      expect(
        await handlers.handle(
          const MethodCall(MethodChannelInboundMethods.newServerUrl),
          {'server_url': 'https://new.example.com'},
        ),
        isTrue,
      );
      expect(settingsSvc.settings.serverAddress.value, 'https://new.example.com');
      expect(socketSvc.restartCalls, 1);

      // Identical URL -> no socket restart.
      expect(
        await handlers.handle(
          const MethodCall(MethodChannelInboundMethods.newServerUrl),
          {'server_url': 'https://new.example.com'},
        ),
        isTrue,
      );
      expect(socketSvc.restartCalls, 1);

      // Headless mode -> saves URL but does NOT restart socket.
      delegate.headless = true;
      expect(
        await handlers.handle(
          const MethodCall(MethodChannelInboundMethods.newServerUrl),
          {'server_url': 'https://headless.example.com'},
        ),
        isTrue,
      );
      expect(settingsSvc.settings.serverAddress.value, 'https://headless.example.com');
      expect(socketSvc.restartCalls, 1);
    });

    test('new-message forwards parsed payload with attachments & tempGuid, retries when handler unregistered, and surfaces malformed JSON errors', () async {
      // Valid wrapped payload (stringified JSON `data` as FCM sends it).
      final payload = {
        'type': 'NEW_MESAGE',
        'data': jsonEncode({
          'guid': 'msg-fcm-1',
          'tempGuid': 'temp-fcm-1',
          'text': 'Hello via FCM',
          'isFromMe': false,
          'dateCreated': DateTime.utc(2025, 8, 1, 12, 0).millisecondsSinceEpoch,
          'chats': [
            {'guid': 'iMessage;-;+15550001111', 'chatIdentifier': '+15550001111'},
          ],
          'attachments': [
            {'guid': 'att-fcm-1', 'transferName': 'pic.jpg', 'mimeType': 'image/jpeg'},
          ],
        }),
      };

      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.newMessage), payload),
        isTrue,
      );
      expect(incomingSvc.handled, hasLength(1));
      final delivered = incomingSvc.handled.single.payload;
      expect(delivered.type, MessageEventType.newMessage);
      expect(delivered.source, MessageSource.methodChannel);
      expect(delivered.chat.guid, 'iMessage;-;+15550001111');
      expect(delivered.message.guid, 'msg-fcm-1');
      expect(delivered.message.text, 'Hello via FCM');
      expect(delivered.tempGuid, 'temp-fcm-1');
      expect(delivered.attachments.map((a) => a.guid), ['att-fcm-1']);

      // Empty or null args -> safe no-op returning true.
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.newMessage), null), isTrue);
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.newMessage), {}), isTrue);
      expect(incomingSvc.handled, hasLength(1));

      // Malformed JSON string inside `data` -> returns Future.error.
      await expectLater(
        handlers.handle(const MethodCall(MethodChannelInboundMethods.newMessage), {'data': '{broken-json'}),
        throwsFormatException,
      );

      // Unregistered IncomingMessageHandler -> requests retry (false).
      GetIt.I.unregister<IncomingMessageHandler>();
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.newMessage), payload),
        isFalse,
      );
    });

    test('updated-message resolves missing chats from Drift, requests catch-up when unknown, and skips deleted unknown messages', () async {
      // Seed chat + message in Drift so an update push with no `chats` array resolves via DB.
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15552223333', chatIdentifier: '+15552223333'),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'stored-msg-1',
          text: 'Original',
          isFromMe: true,
          dateCreated: DateTime.utc(2025, 8, 1),
          chatId: chat.id,
        ),
      );

      final updateExisting = {
        'data': {
          'guid': 'stored-msg-1',
          'text': 'Edited text',
          'isFromMe': true,
          'dateEdited': DateTime.utc(2025, 8, 1, 0, 5).millisecondsSinceEpoch,
        },
      };
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.updatedMessage), updateExisting),
        isTrue,
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.handled.single.payload.type, MessageEventType.updatedMessage);
      expect(incomingSvc.handled.single.payload.chat.guid, chat.guid);
      expect(incomingSvc.catchUpRequests, 0);

      // Unknown GUID with no `chats` and no `dateDeleted` -> requests catch-up sync.
      final updateUnknown = {
        'data': {'guid': 'never-seen-msg', 'text': 'Mystery', 'isFromMe': false},
      };
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.updatedMessage), updateUnknown),
        isTrue,
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.catchUpRequests, 1);

      // Unknown GUID with `dateDeleted != null` (canceled before we knew of it) -> neither handled nor catch-up.
      final canceledUnknown = {
        'data': {
          'guid': 'canceled-before-seen',
          'isFromMe': true,
          'dateDeleted': DateTime.utc(2025, 8, 1).millisecondsSinceEpoch,
        },
      };
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.updatedMessage), canceledUnknown),
        isTrue,
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.catchUpRequests, 1);

      // Unregistered IncomingMessageHandler -> requests retry.
      GetIt.I.unregister<IncomingMessageHandler>();
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.updatedMessage), updateExisting),
        isFalse,
      );
    });

    test('message-send-error ignores regular sends and only forwards refused Send Later messages', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15554445555', chatIdentifier: '+15554445555'),
      );

      final regularFailure = {
        'data': {
          'guid': 'msg-err-regular',
          'text': 'Failed normal',
          'isFromMe': true,
          'error': 4,
          'scheduleType': 0,
          'chats': [chat.toMap()],
        },
      };
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.messageSendError), regularFailure),
        isTrue,
      );
      expect(incomingSvc.handled, isEmpty);

      final sendLaterFailure = {
        'data': {
          'guid': 'msg-err-send-later',
          'text': 'Refused Send Later',
          'isFromMe': true,
          'error': 4,
          'scheduleType': Message.sendLaterType,
          'chats': [chat.toMap()],
        },
      };
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.messageSendError), sendLaterFailure),
        isTrue,
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.handled.single.payload.type, MessageEventType.updatedMessage);
      expect(incomingSvc.handled.single.payload.message.guid, 'msg-err-send-later');
    });

    test('group updates and group-icon-changed respect shouldIgnoreMessage and delegate properly', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;+;chat12345', chatIdentifier: 'chat12345', displayName: 'Team'),
      );

      final groupPayload = {
        'data': {
          'chats': [chat.toMap()],
        },
      };

      // Ignored when shouldIgnoreMessage is true.
      delegate.shouldIgnoreMessage = true;
      for (final method in [
        MethodChannelInboundMethods.groupNameChange,
        MethodChannelInboundMethods.participantAdded,
        MethodChannelInboundMethods.participantRemoved,
        MethodChannelInboundMethods.participantLeft,
        MethodChannelInboundMethods.groupIconChanged,
      ]) {
        expect(await handlers.handle(MethodCall(method), groupPayload), isTrue);
      }
      expect(actionHandler.updatedChats, isEmpty);
      expect(httpAdapter.requests, isEmpty);

      // Active processing when shouldIgnoreMessage is false.
      delegate.shouldIgnoreMessage = false;
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.groupNameChange), groupPayload),
        isTrue,
      );
      expect(actionHandler.updatedChats.map((c) => c.guid), ['iMessage;+;chat12345']);

      // group-icon-changed downloads icon via HttpSvc.chat.getIcon and saves file + Drift customAvatarPath.
      nextHttpResponder = (_) async => ResponseBody.fromBytes([0xFF, 0xD8, 0xFF, 0xD9], 200);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.groupIconChanged), groupPayload),
        isTrue,
      );
      final persisted = await ChatRepo.findByGuid('iMessage;+;chat12345');
      expect(persisted?.customAvatarPath, isNotNull);
      expect(File(persisted!.customAvatarPath!).existsSync(), isTrue);
      expect(File(persisted.customAvatarPath!).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 0xD9]);
    });

    test('scheduled-message-error notifies for existing chat, handles missing args/chat, and retries when NotificationsService unregistered', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15556667777', chatIdentifier: '+15556667777'),
      );

      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.scheduledMessageError), {
          'data': {
            'payload': {'chatGuid': chat.guid},
          },
        }),
        isTrue,
      );
      expect(notifSvc.failedToSendCalls, hasLength(1));
      expect(notifSvc.failedToSendCalls.single.chat.guid, chat.guid);
      expect(notifSvc.failedToSendCalls.single.scheduled, isTrue);

      // Null args and unknown chat -> ok without notifying.
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.scheduledMessageError), null), isTrue);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.scheduledMessageError), {
          'data': {
            'payload': {'chatGuid': 'iMessage;-;missing'},
          },
        }),
        isTrue,
      );
      expect(notifSvc.failedToSendCalls, hasLength(1));

      // Unregistered NotificationsService -> retry.
      GetIt.I.unregister<NotificationsService>();
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.scheduledMessageError), {
          'data': {
            'payload': {'chatGuid': chat.guid},
          },
        }),
        isFalse,
      );
    });

    test('ReplyChat queues outgoing message, deduplicates recent replies, retries on failure without poisoning cache, and retries on unknown chat', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15558889999', chatIdentifier: '+15558889999'),
      );

      // Null args -> ok.
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.replyChat), null), isTrue);

      // Unknown chat -> retry (false).
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.replyChat), {
          'chatGuid': 'iMessage;-;unknown',
          'messageGuid': 'orig-1',
          'text': 'Hello?',
        }),
        isFalse,
      );
      expect(outgoingSvc.queued, isEmpty);

      // Failed send -> returns retry (false) and does NOT cache recent reply!
      outgoingSvc.simulateFailure = true;
      outgoingSvc.nextTempGuid = 'temp-fail-1';
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.replyChat), {
          'chatGuid': chat.guid,
          'messageGuid': 'orig-fail',
          'text': 'Retry me',
        }),
        isFalse,
      );
      expect(outgoingSvc.queued, hasLength(1));
      expect(prefsSvc.messaging.getRecentReply(), isNull);

      // Retrying the exact same reply now succeeds and records recent reply cache.
      outgoingSvc.simulateFailure = false;
      outgoingSvc.nextTempGuid = 'temp-ok-2';
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.replyChat), {
          'chatGuid': chat.guid,
          'messageGuid': 'orig-fail',
          'text': 'Retry me',
        }),
        isTrue,
      );
      expect(outgoingSvc.queued, hasLength(2));
      final sentItem = outgoingSvc.queued.last as OutgoingMessage;
      expect(sentItem.clearNotificationsIfFromMe, isFalse);
      expect(prefsSvc.messaging.getRecentReply()?.messageGuid, 'orig-fail');
      expect(prefsSvc.messaging.getRecentReply()?.text, 'Retry me');

      // Duplicate redelivery -> ignored, returns ok (true), does NOT queue again.
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.replyChat), {
          'chatGuid': chat.guid,
          'messageGuid': 'orig-fail',
          'text': 'Retry me',
        }),
        isTrue,
      );
      expect(outgoingSvc.queued, hasLength(2));
    });

    test('MarkChatRead and chat-read-status-changed bail when foregrounded, update Drift + ChatState in background, and handle partial reads', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15551010101', chatIdentifier: '+15551010101', hasUnreadMessage: true),
      );
      final chatState = chatsSvc.getOrCreateChatState(chat);
      chatState.updateHasUnreadInternal(true);

      // Foregrounded (!headless && isAlive) -> both bail out early without mutating DB.
      delegate.headless = false;
      lifecycleSvc.aliveOverride = true;
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.markChatRead), {'chatGuid': chat.guid}),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);

      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {
          'data': {'chatGuid': chat.guid, 'read': true},
        }),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);

      // Headless / background -> MarkChatRead marks read in Drift and updates ChatState.
      delegate.headless = true;
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.markChatRead), {'chatGuid': chat.guid}),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isFalse);
      expect(chatState.hasUnreadMessage.value, isFalse);

      // MarkChatRead missing/unknown chat -> retry (false).
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.markChatRead), null), isFalse);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.markChatRead), {'chatGuid': 'missing'}),
        isFalse,
      );

      // chat-read-status-changed read: false -> marks unread in Drift.
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {
          'data': {'chatGuid': chat.guid, 'read': false},
        }),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);

      // Partial read: latest incoming message is AFTER lastReadMessageTimestamp -> clears notifications only, keeps unread!
      final msgTime = DateTime.utc(2025, 9, 1, 12, 0);
      final latestMsg = await MessageRepo.upsertMessage(
        Message(guid: 'latest-in', text: 'Newer incoming', isFromMe: false, dateCreated: msgTime, chatId: chat.id),
      );
      await ChatRepo.updateLatestMessage(chat.id!, latestMsg.id, msgTime);

      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {
          'data': {
            'chatGuid': chat.guid,
            'read': true,
            'lastReadMessageTimestamp': msgTime.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
          },
        }),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);
      expect(fakeIsolate.sentRequests.map((r) => r.type), contains(IsolateRequestType.clearNotificationForChat));

      // Full read covering latest message -> marks chat read.
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {
          'data': {
            'chatGuid': chat.guid,
            'read': true,
            'lastReadMessageTimestamp': msgTime.add(const Duration(seconds: 1)).millisecondsSinceEpoch,
          },
        }),
        isTrue,
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isFalse);

      // Invalid/missing `read` or empty payload -> retry (false).
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {
          'data': {'chatGuid': chat.guid, 'read': 'yes'},
        }),
        isFalse,
      );
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.chatReadStatusChanged), {}),
        isFalse,
      );
    });

    test('FaceTime, aliases-removed, socket-event, unifiedpush-settings, and MediaColors route cleanly', () async {
      // incoming-facetime (legacy)
      contactSvc.contactsByAddress['+15551234567'] = ContactV2(
        nativeContactId: 'c-ft-1',
        displayName: 'Bob Caller',
      );
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.incomingFacetime), {
          'data': {'caller': '+15551234567'},
        }),
        isTrue,
      );
      expect(notifSvc.incomingFaceTimeCalls, hasLength(1));
      expect(notifSvc.incomingFaceTimeCalls.single.caller, 'Bob Caller');
      expect(notifSvc.incomingFaceTimeCalls.single.callUuid, isNull);
      expect(notifSvc.incomingFaceTimeCalls.single.isAudio, isFalse);

      // ft-call-status-changed: bails when foregrounded, handles status 4 (ringing) and 6 (ended) in background.
      delegate.headless = false;
      lifecycleSvc.aliveOverride = true;
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.ftCallStatusChanged), {
          'data': {'status_id': 6, 'uuid': 'ft-1'},
        }),
        isTrue,
      );
      expect(notifSvc.clearedFaceTimeCalls, isEmpty);

      lifecycleSvc.aliveOverride = false;
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.ftCallStatusChanged), {
          'data': {
            'status_id': 4,
            'uuid': 'ft-2',
            'address': '+15559990000',
            'is_audio': true,
          },
        }),
        isTrue,
      );
      expect(notifSvc.incomingFaceTimeCalls, hasLength(2));
      expect(notifSvc.incomingFaceTimeCalls.last.callUuid, 'ft-2');
      expect(notifSvc.incomingFaceTimeCalls.last.isAudio, isTrue);

      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.ftCallStatusChanged), {
          'data': {'status_id': 6, 'uuid': 'ft-2'},
        }),
        isTrue,
      );
      expect(notifSvc.clearedFaceTimeCalls, ['ft-2']);

      // answer-facetime
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.answerFacetime), null), isTrue);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.answerFacetime), {'callUuid': 'ft-2'}),
        isTrue,
      );
      expect(intentsSvc.answeredCallUuids, ['ft-2']);

      // imessage-aliases-removed
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.iMessageAliasesRemoved), {
          'data': {
            'aliases': ['me@icloud.com', '+15550001111'],
          },
        }),
        isTrue,
      );
      expect(notifSvc.aliasesRemovedCalls, [
        ['me@icloud.com', '+15550001111'],
      ]);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.iMessageAliasesRemoved), null),
        isTrue,
      );

      // socket-event
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.socketEvent), null), isTrue);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.socketEvent), {
          'event': 'typing-indicator',
          'data': jsonEncode({'guid': 'iMessage;-;+15550001111', 'display': true}),
        }),
        isTrue,
      );
      expect(actionHandler.handledEvents, hasLength(1));
      expect(actionHandler.handledEvents.single.event, 'typing-indicator');
      expect(actionHandler.handledEvents.single.source, 'MethodChannel');
      expect(actionHandler.handledEvents.single.useQueue, isFalse);
      expect(actionHandler.handledEvents.single.data['display'], isTrue);

      await expectLater(
        handlers.handle(const MethodCall(MethodChannelInboundMethods.socketEvent), {
          'event': 'typing-indicator',
          'data': '{not-json',
        }),
        throwsFormatException,
      );

      // unifiedpush-settings
      expect(await handlers.handle(const MethodCall(MethodChannelInboundMethods.unifiedpushSettings), null), isFalse);
      expect(
        await handlers.handle(const MethodCall(MethodChannelInboundMethods.unifiedpushSettings), {
          'endpoint': 'https://ntfy.sh/bb-topic-1',
        }),
        isTrue,
      );
      expect(upr.endpoint.value, 'https://ntfy.sh/bb-topic-1');
      expect(upr.enabled.value, isTrue);

      // MediaColors no-op when colorsFromMedia is disabled
      settingsSvc.settings.colorsFromMedia.value = false;
      expect(
        await handlers.handle(
          MethodCall(MethodChannelInboundMethods.mediaColors, {'albumArt': Uint8List.fromList([1, 2, 3])}),
          null,
        ),
        isTrue,
      );
    });

    test('MethodChannelService.shouldIgnoreMessage only drops when non-headless, not alive, and keepAppAlive enabled', () {
      final svc = MethodChannelService();

      // Headless never ignores.
      svc.headless = true;
      lifecycleSvc.aliveOverride = false;
      settingsSvc.settings.keepAppAlive.value = true;
      expect(svc.shouldIgnoreMessage, isFalse);

      // Non-headless + not alive + keepAppAlive -> ignores (hands off to headless isolate).
      svc.headless = false;
      expect(svc.shouldIgnoreMessage, isTrue);

      // Alive -> does not ignore.
      lifecycleSvc.aliveOverride = true;
      expect(svc.shouldIgnoreMessage, isFalse);

      // Not alive + keepAppAlive false -> does not ignore.
      lifecycleSvc.aliveOverride = false;
      settingsSvc.settings.keepAppAlive.value = false;
      expect(svc.shouldIgnoreMessage, isFalse);
    });
  });

  // ── 2. CloudMessagingService ────────────────────────────────────────────────
  group('CloudMessagingService — FCM Registration, Coalescing & Error Recovery', () {
    late CloudMessagingService fcmSvc;

    setUp(() {
      fcmSvc = CloudMessagingService();
      settingsSvc.fcmData = _validFcmData();
    });

    test('skips registration when FCM disabled, setup incomplete, keepAppAlive enabled, or fcmData missing', () async {
      // 1. FCM disabled on Android.
      settingsSvc.settings.enableFcm.value = false;
      await fcmSvc.registerDevice();
      expect(mcSvc.invocations, isEmpty);
      expect(httpAdapter.requests, isEmpty);
      settingsSvc.settings.enableFcm.value = true;

      // 2. Setup incomplete.
      settingsSvc.settings.finishedSetup.value = false;
      await fcmSvc.registerDevice();
      expect(mcSvc.invocations, isEmpty);
      settingsSvc.settings.finishedSetup.value = true;

      // 3. keepAppAlive enabled.
      settingsSvc.settings.keepAppAlive.value = true;
      await fcmSvc.registerDevice();
      expect(mcSvc.invocations, isEmpty);
      settingsSvc.settings.keepAppAlive.value = false;

      // 4. fcmData isNull.
      settingsSvc.fcmData = FCMData();
      await fcmSvc.registerDevice();
      expect(mcSvc.invocations, isEmpty);
      expect(httpAdapter.requests, isEmpty);
    });

    test('on non-FCM platforms (desktop/web) initializes uniqueId without calling firebaseAuth', () async {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isWindows: true));
      settingsSvc.settings.firstFcmRegisterDate.value = 0;

      await fcmSvc.registerDevice();

      expect(settingsSvc.settings.firstFcmRegisterDate.value, greaterThan(0));
      expect(mcSvc.invocations, isEmpty);
      expect(httpAdapter.requests, isEmpty);
    });

    test('performs Android firebaseAuth, caches token, registers device with server, and coalesces concurrent callers', () async {
      final authGate = Completer<String>();
      mcSvc.onInvoke = (method, args) async {
        if (method == 'firebase-auth') return authGate.future;
        return null;
      };

      final f1 = fcmSvc.registerDevice();
      final f2 = fcmSvc.registerDevice();
      expect(identical(f1, f2), isFalse); // async wrappers differ, but share underlying completer

      authGate.complete('  fcm-token-abc123  ');
      await Future.wait([f1, f2]);

      expect(fcmSvc.token, '  fcm-token-abc123  ');
      expect(mcSvc.invocations.where((c) => c.method == 'firebase-auth'), hasLength(1));
      final addDeviceCalls = httpAdapter.requests.where((r) => r.path.endsWith('/fcm/device')).toList();
      expect(addDeviceCalls, hasLength(1));
      expect((addDeviceCalls.single.data as Map)['identifier'], 'fcm-token-abc123');
      expect((addDeviceCalls.single.data as Map)['name'], isNotEmpty);
    });

    test('re-registers directly with server when token is already cached without re-calling firebaseAuth', () async {
      fcmSvc.token = 'cached-token-xyz';

      await fcmSvc.registerDevice();

      expect(mcSvc.invocations.where((c) => c.method == 'firebase-auth'), isEmpty);
      final addDeviceCalls = httpAdapter.requests.where((r) => r.path.endsWith('/fcm/device')).toList();
      expect(addDeviceCalls, hasLength(1));
      expect((addDeviceCalls.single.data as Map)['identifier'], 'cached-token-xyz');
    });

    test('returns quietly on de-Googled device (Google Play Services unavailable) without hitting server', () async {
      mcSvc.onInvoke = (method, args) async {
        if (method == 'firebase-auth') {
          throw PlatformException(code: 'UNAVAILABLE', message: 'Google Play Services is not available');
        }
        return null;
      };

      await expectLater(fcmSvc.registerDevice(), completes);
      expect(fcmSvc.token, isNull);
      expect(httpAdapter.requests, isEmpty);
      expect(fcmSvc.completer?.isCompleted, isTrue);
    });

    test('recovers from initial PlatformException by fetching fresh google-services config from server and retrying auth', () async {
      var authAttempt = 0;
      mcSvc.onInvoke = (method, args) async {
        if (method == 'firebase-auth') {
          authAttempt++;
          if (authAttempt == 1) {
            throw PlatformException(code: 'AUTH_FAIL', message: 'Stale Firebase config');
          }
          expect((args as Map)['project_id'], 'fresh-proj');
          expect(args['client_id'], '998877');
          return 'recovered-token-999';
        }
        return null;
      };

      nextHttpResponder = (options) async {
        if (options.path.endsWith('/fcm/client')) {
          return _jsonResponse({
            'status': 200,
            'data': {
              'project_info': {
                'project_id': 'fresh-proj',
                'storage_bucket': 'fresh-proj.appspot.com',
                'firebase_url': 'https://fresh-proj.firebaseio.com',
              },
              'client': [
                {
                  'client_info': {'mobilesdk_app_id': '1:998877:android:new'},
                  'oauth_client': [
                    {'client_id': '998877-abc.apps.googleusercontent.com'},
                  ],
                  'api_key': [
                    {'current_key': 'AIzaFreshKey'},
                  ],
                },
              ],
            },
          });
        }
        return _jsonResponse({'status': 200, 'data': {}});
      };

      await fcmSvc.registerDevice();

      expect(authAttempt, 2);
      expect(fcmSvc.token, 'recovered-token-999');
      expect(settingsSvc.fcmData.projectID, 'fresh-proj');
      expect(settingsSvc.fcmData.clientID, '998877');
      expect(httpAdapter.requests.any((r) => r.path.endsWith('/fcm/client')), isTrue);
      expect(httpAdapter.requests.any((r) => r.path.endsWith('/fcm/device')), isTrue);
    });

    test('resolves completer with error on empty token, server config failure, or addDevice failure so future retries do not hang', () async {
      // Note: CloudMessagingService.registerDevice() calls completer!.completeError(e, s) AND rethrows,
      // which leaves completer!.future with an unhandled async error when no second caller is awaiting it.
      // Attach `.ignore()` to the completer future here to observe the rethrown error cleanly in tests.

      // 1. Empty token from firebaseAuth.
      mcSvc.onInvoke = (method, args) async => '';
      final emptyAttempt = fcmSvc.registerDevice();
      fcmSvc.completer?.future.ignore();
      await expectLater(
        emptyAttempt,
        throwsA(isA<Exception>().having((e) => e.toString(), 'message', contains('empty result'))),
      );
      expect(fcmSvc.completer?.isCompleted, isTrue);

      // 2. PlatformException + server returns 500 on /fcm/client.
      mcSvc.onInvoke = (method, args) async => throw PlatformException(code: 'ERR', message: 'boom');
      nextHttpResponder = (options) async => _jsonResponse({'status': 500, 'error': 'down'}, statusCode: 500);
      final configErrAttempt = fcmSvc.registerDevice();
      fcmSvc.completer?.future.ignore();
      await expectLater(
        configErrAttempt,
        throwsA(isA<Exception>().having((e) => e.toString(), 'message', contains('API Error 500'))),
      );
      expect(fcmSvc.completer?.isCompleted, isTrue);

      // 3. Subsequent attempt is NOT stuck on old completer and fails cleanly on /fcm/device 500.
      mcSvc.onInvoke = (method, args) async => 'good-token';
      nextHttpResponder = (options) async => _jsonResponse({'status': 500}, statusCode: 500);
      final addDeviceErrAttempt = fcmSvc.registerDevice();
      fcmSvc.completer?.future.ignore();
      await expectLater(
        addDeviceErrAttempt,
        throwsA(isA<Exception>().having((e) => e.toString(), 'message', contains('Failed to add FCM device'))),
      );
      expect(fcmSvc.completer?.isCompleted, isTrue);
    });

    test('FCMData.fromMap parses nested google-services.json, flat maps, and reports isNull accurately', () {
      final nested = FCMData.fromMap({
        'project_info': {
          'project_id': 'p1',
          'storage_bucket': 'p1.appspot.com',
          'firebase_url': 'https://p1.firebaseio.com',
        },
        'client': [
          {
            'client_info': {'mobilesdk_app_id': 'app-1'},
            'oauth_client': [
              {'client_id': '4242-suffix.apps.googleusercontent.com'},
            ],
            'api_key': [
              {'current_key': 'key-1'},
            ],
          },
        ],
      });
      expect(nested.isNull, isFalse);
      expect(nested.clientID, '4242');
      expect(FCMData.fromMap(nested.toMap()), equals(nested));

      expect(FCMData(projectID: 'p1').isNull, isTrue);
    });
  });

  // ── 3. UnifiedPush ──────────────────────────────────────────────────────────
  group('UnifiedPushPanelRefresh & UnifiedPush Registration', () {
    test('mirrors initial settings, enables on non-empty endpoint, disables on empty endpoint, and persists to Drift', () async {
      settingsSvc.settings.enableUnifiedPush.value = false;
      settingsSvc.settings.endpointUnifiedPush.value = '';
      final panel = UnifiedPushPanelRefresh();
      expect(panel.enabled.value, isFalse);
      expect(panel.endpoint.value, '');

      // Registering a distributor endpoint enables UnifiedPush and persists both keys.
      panel.update('https://push.example.org/up/xyz');
      expect(panel.endpoint.value, 'https://push.example.org/up/xyz');
      expect(panel.enabled.value, isTrue);
      expect(settingsSvc.settings.endpointUnifiedPush.value, 'https://push.example.org/up/xyz');
      expect(settingsSvc.settings.enableUnifiedPush.value, isTrue);

      // Wait briefly for fire-and-forget saveManyAsync to land in SharedPreferences.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(PrefsSvc.admin.get('endpointUnifiedPush'), 'https://push.example.org/up/xyz');
      expect(PrefsSvc.admin.get('enableUnifiedPush'), isTrue);

      // Unregistering (empty endpoint) disables UnifiedPush and clears endpoint in prefs.
      panel.update('');
      expect(panel.endpoint.value, '');
      expect(panel.enabled.value, isFalse);
      expect(settingsSvc.settings.enableUnifiedPush.value, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(PrefsSvc.admin.get('endpointUnifiedPush'), '');
      expect(PrefsSvc.admin.get('enableUnifiedPush'), isFalse);
    });

    test('MethodChannelActions.updateUnifiedPushRegistration dispatches register and unregister operations', () async {
      await mcSvc.actions.updateUnifiedPushRegistration(enabled: true);
      await mcSvc.actions.updateUnifiedPushRegistration(enabled: false);

      expect(mcSvc.invocations, hasLength(2));
      expect(mcSvc.invocations[0].method, 'UnifiedPushHandler');
      expect(mcSvc.invocations[0].arguments, {'operation': 'register'});
      expect(mcSvc.invocations[1].method, 'UnifiedPushHandler');
      expect(mcSvc.invocations[1].arguments, {'operation': 'unregister'});
    });
  });
}
