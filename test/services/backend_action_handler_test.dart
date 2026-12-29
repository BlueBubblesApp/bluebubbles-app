import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show ServerDetails;
import 'package:bluebubbles/services/backend/actions/handle_actions.dart';
import 'package:bluebubbles/services/backend/actions/image_actions.dart';
import 'package:bluebubbles/services/backend/actions/send_message_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response, FormData;
import 'package:get_it/get_it.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

class _ControllableLifecycleService extends LifecycleService {
  bool aliveOverride = false;

  @override
  bool get isAlive => aliveOverride;
}

class _RecordingIncomingMessageHandler extends IncomingMessageHandler {
  final List<({IncomingPayload payload, bool front})> handled = [];

  @override
  Future<void> handle(IncomingPayload payload, {bool front = false}) async {
    handled.add((payload: payload, front: front));
  }
}

class _RecordingNotificationsService extends NotificationsService {
  final List<({String? callUuid, String caller, Uint8List? chatIcon, bool isAudio})> incomingFaceTimeCalls = [];
  final List<String> clearedFaceTimeCalls = [];
  final List<List<String>> aliasesRemovedCalls = [];
  final List<({String chatGuid, int? readBefore})> clearedDesktopNotifs = [];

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
  Future<void> createAliasesRemovedNotification(List<String> aliases) async {
    aliasesRemovedCalls.add(List<String>.from(aliases));
  }

  @override
  Future<void> clearDesktopNotificationsForChat(String chatGuid, {int? readBefore}) async {
    clearedDesktopNotifs.add((chatGuid: chatGuid, readBefore: readBefore));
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

class _FakeChatsService extends ChatsService {
  final Map<String, Chat?> fetchedByGuid = {};
  final List<Chat> updatedChats = [];

  @override
  Future<Chat?> fetchChat(String chatGuid, {withParticipants = true, withLastMessage = false}) async {
    return fetchedByGuid[chatGuid];
  }

  @override
  bool updateChat(Chat updated, {bool override = false, bool immediate = true}) {
    updatedChats.add(updated);
    return super.updateChat(updated, override: override, immediate: immediate);
  }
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
  final Map<String, String> formFields;
  final List<String> formFileNames;

  _RecordedHttpRequest({
    required this.method,
    required this.path,
    required this.data,
    required this.formFields,
    required this.formFileNames,
  });
}

typedef _HttpResponder = Future<ResponseBody> Function(RequestOptions options);

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.responder);

  final _HttpResponder responder;
  final List<_RecordedHttpRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // Drain requestStream so Dio's onSendProgress callbacks fire deterministically.
    if (requestStream != null) {
      await for (final _ in requestStream) {}
    }

    final formFields = <String, String>{};
    final formFileNames = <String>[];
    if (options.data is FormData) {
      final fd = options.data as FormData;
      for (final f in fd.fields) {
        formFields[f.key] = f.value;
      }
      for (final file in fd.files) {
        formFileNames.add(file.value.filename ?? file.key);
      }
    }

    requests.add(
      _RecordedHttpRequest(
        method: options.method,
        path: options.path,
        data: options.data,
        formFields: formFields,
        formFileNames: formFileNames,
      ),
    );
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

class _ConfigurableSettingsService extends SettingsService {
  ServerDetails serverDetailsOverride = const ServerDetails(
    macOSVersion: 14,
    macOSMinorVersion: 0,
    serverVersion: '2.0.0',
    serverVersionCode: 200,
    apiVersions: [1, 2],
  );

  @override
  ServerDetails get serverDetails => serverDetailsOverride;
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

Uint8List _makeSolidPng(int width, int height, {int alpha = 255, int numChannels = 4}) {
  final image = img.Image(width: width, height: height, numChannels: numChannels);
  img.fill(image, color: img.ColorRgba8(40, 120, 200, alpha));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _makeSolidJpeg(int width, int height, {int? exifOrientation}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgba8(200, 80, 40, 255));
  if (exifOrientation != null) {
    image.exif.imageIfd.orientation = exifOrientation;
    image.exif.imageIfd.imageWidth = width;
    image.exif.imageIfd.imageHeight = height;
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

Uint8List _makeMultiFrameApng() {
  final frame1 = img.Image(width: 24, height: 24);
  img.fill(frame1, color: img.ColorRgba8(255, 0, 0, 255));
  final frame2 = img.Image(width: 24, height: 24);
  img.fill(frame2, color: img.ColorRgba8(0, 255, 0, 255));
  frame1.addFrame(frame2);
  return Uint8List.fromList(img.encodePng(frame1));
}

Uint8List _makeMinimalGifHeader(int width, int height) {
  final bytes = BytesBuilder();
  bytes.add(ascii.encode('GIF89a'));
  bytes.add([width & 0xFF, (width >> 8) & 0xFF, height & 0xFF, (height >> 8) & 0xFF]);
  return bytes.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tempDir;
  late _ConfigurableSettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late _ControllableLifecycleService lifecycleSvc;
  late _FakeChatsService chatsSvc;
  late _RecordingIncomingMessageHandler incomingSvc;
  late _RecordingNotificationsService notifSvc;
  late _FakeContactServiceV2 contactSvc;
  late _FakeGlobalIsolate fakeIsolate;
  late _StubHttpAdapter httpAdapter;
  late _FakeHttpService httpSvc;
  late ActionHandler actionHandler;

  _HttpResponder? nextHttpResponder;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_action_handler_test_');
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

    settingsSvc = _ConfigurableSettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://server.example.com';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.privateAPISend.value = true;
    settingsSvc.settings.privateAPIAttachmentSend.value = true;
    settingsSvc.settings.privateMarkChatAsRead.value = false;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    lifecycleSvc = _ControllableLifecycleService()..aliveOverride = false;
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc, signalsReady: true);
    GetIt.I.signalReady(lifecycleSvc);

    fakeIsolate = _FakeGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    chatsSvc = _FakeChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    incomingSvc = _RecordingIncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(incomingSvc);

    notifSvc = _RecordingNotificationsService();
    GetIt.I.registerSingleton<NotificationsService>(notifSvc, signalsReady: true);
    GetIt.I.signalReady(notifSvc);

    contactSvc = _FakeContactServiceV2();
    GetIt.I.registerSingleton<ContactServiceV2>(contactSvc);

    httpAdapter = _StubHttpAdapter((options) async {
      if (nextHttpResponder != null) return nextHttpResponder!(options);
      return _jsonResponse({'status': 200, 'data': {'guid': 'server-msg-1'}});
    });
    httpSvc = _FakeHttpService(httpAdapter);
    await httpSvc.initWithAdapter();
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    actionHandler = ActionHandler();
    MessageHandlerSvc = actionHandler;
    Get.put<ActionHandler>(actionHandler);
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

  // ── 1. ActionHandler ────────────────────────────────────────────────────────
  group('ActionHandler — Event Orchestration & FaceTime', () {
    test('handleNewOrUpdatedChat prefers fetched full chat and falls back to partialData', () async {
      final partial = Chat(guid: 'iMessage;+;group-1', chatIdentifier: 'group-1', displayName: 'Old');
      final fetched = Chat(guid: 'iMessage;+;group-1', chatIdentifier: 'group-1', displayName: 'Hydrated Name');
      chatsSvc.fetchedByGuid[partial.guid] = fetched;

      final result1 = await actionHandler.handleNewOrUpdatedChat(partial);
      expect(result1.displayName, 'Hydrated Name');
      expect(chatsSvc.updatedChats.last.displayName, 'Hydrated Name');

      // When fetchChat returns null, falls back to partialData.
      final partial2 = Chat(guid: 'iMessage;+;group-2', chatIdentifier: 'group-2', displayName: 'Partial Only');
      final result2 = await actionHandler.handleNewOrUpdatedChat(partial2);
      expect(result2.displayName, 'Partial Only');
      expect(chatsSvc.updatedChats.last.guid, 'iMessage;+;group-2');
    });

    test('handleEvent(new-message) parses ServerPayload, populates errorMessage, honors useQueue, and handles tempGuid echo timing', () async {
      final chatMap = {'guid': 'iMessage;-;+15550001111', 'chatIdentifier': '+15550001111'};

      // Empty map is a safe no-op.
      await actionHandler.handleEvent('new-message', {}, 'Socket');
      expect(incomingSvc.handled, isEmpty);

      // Incoming message with server error code populates errorMessage and routes with front: false (useQueue: true).
      await actionHandler.handleEvent(
        'new-message',
        {
          'data': {
            'guid': 'in-msg-1',
            'text': 'Hello',
            'isFromMe': false,
            'error': 4,
            'chats': [chatMap],
            'attachments': [
              {'guid': 'att-1', 'transferName': 'a.png', 'mimeType': 'image/png'},
            ],
          },
        },
        'Socket',
        useQueue: true,
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.handled.last.front, isFalse);
      expect(incomingSvc.handled.last.payload.type, MessageEventType.newMessage);
      expect(incomingSvc.handled.last.payload.source, MessageSource.socket);
      expect(incomingSvc.handled.last.payload.message.errorMessage, isNotEmpty);
      expect(incomingSvc.handled.last.payload.attachments.map((a) => a.guid), ['att-1']);

      // Outgoing echo WITH tempGuid dispatches immediately (no 500ms delay) and clears outOfOrderTempGuids.
      actionHandler.outOfOrderTempGuids.add('out-msg-fast');
      await actionHandler.handleEvent(
        'new-message',
        {
          'data': {
            'guid': 'out-msg-fast',
            'tempGuid': 'temp-1',
            'text': 'Echo',
            'isFromMe': true,
            'chats': [chatMap],
          },
        },
        'Socket',
        useQueue: false,
      );
      expect(actionHandler.outOfOrderTempGuids, isNot(contains('out-msg-fast')));
      expect(incomingSvc.handled, hasLength(2));
      expect(incomingSvc.handled.last.front, isTrue);
      expect(incomingSvc.handled.last.payload.tempGuid, 'temp-1');

      // Outgoing echo WITHOUT tempGuid waits 500ms and skips if removed during window.
      final pendingFuture = actionHandler.handleEvent(
        'new-message',
        {
          'data': {
            'guid': 'out-msg-cancelled',
            'text': 'Superseded',
            'isFromMe': true,
            'chats': [chatMap],
          },
        },
        'Socket',
      );
      expect(actionHandler.outOfOrderTempGuids, contains('out-msg-cancelled'));
      actionHandler.outOfOrderTempGuids.remove('out-msg-cancelled');
      await pendingFuture;
      expect(incomingSvc.handled, hasLength(2)); // skipped!
    });

    test('handleEvent(updated-message & message-send-error) filters non-Send-Later errors and forwards Send Later & updates', () async {
      final chatMap = {'guid': 'iMessage;-;+15550002222', 'chatIdentifier': '+15550002222'};

      // Regular message-send-error is ignored.
      await actionHandler.handleEvent(
        'message-send-error',
        {
          'data': {
            'guid': 'err-regular',
            'isFromMe': true,
            'error': 4,
            'scheduleType': 0,
            'chats': [chatMap],
          },
        },
        'Socket',
      );
      expect(incomingSvc.handled, isEmpty);

      // Refused Send Later message-send-error is forwarded as updatedMessage with errorMessage set.
      await actionHandler.handleEvent(
        'message-send-error',
        {
          'data': {
            'guid': 'err-send-later',
            'isFromMe': true,
            'error': 4,
            'scheduleType': Message.sendLaterType,
            'chats': [chatMap],
          },
        },
        'Socket',
      );
      expect(incomingSvc.handled, hasLength(1));
      expect(incomingSvc.handled.single.payload.type, MessageEventType.updatedMessage);
      expect(incomingSvc.handled.single.payload.message.errorMessage, isNotEmpty);

      // Standard updated-message forwards cleanly.
      await actionHandler.handleEvent(
        'updated-message',
        {
          'data': {
            'guid': 'upd-1',
            'text': 'Updated',
            'isFromMe': false,
            'chats': [chatMap],
          },
        },
        'Socket',
      );
      expect(incomingSvc.handled, hasLength(2));
      expect(incomingSvc.handled.last.payload.message.guid, 'upd-1');
    });

    test('handleEvent routes group updates safely and swallows malformed group payloads', () async {
      for (final event in ['group-name-change', 'participant-removed', 'participant-added', 'participant-left']) {
        await actionHandler.handleEvent(
          event,
          {
            'chats': [
              {'guid': 'iMessage;+;$event', 'chatIdentifier': event},
            ],
          },
          'Socket',
        );
      }
      expect(chatsSvc.updatedChats, hasLength(4));

      // Missing `chats` key is caught internally without throwing.
      await expectLater(actionHandler.handleEvent('group-name-change', {}, 'Socket'), completes);
    });

    test('handleEvent(chat-read-status-changed) updates Drift + ChatState and preserves unread on partial reads', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15553334444', chatIdentifier: '+15553334444', hasUnreadMessage: true),
      );
      final chatState = chatsSvc.getOrCreateChatState(chat);
      chatState.updateHasUnreadInternal(true);

      // Seed latest incoming message at T=12:00.
      final msgTime = DateTime.utc(2025, 10, 1, 12, 0);
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'm-latest', text: 'Hi', isFromMe: false, dateCreated: msgTime, chatId: chat.id),
      );
      await ChatRepo.updateLatestMessage(chat.id!, msg.id, msgTime);

      // Partial read at T=11:55 -> clears notifications only, chat remains unread!
      await actionHandler.handleEvent(
        'chat-read-status-changed',
        {
          'chatGuid': chat.guid,
          'read': true,
          'lastReadMessageTimestamp': msgTime.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
        },
        'Socket',
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);
      expect(chatState.hasUnreadMessage.value, isTrue);
      expect(fakeIsolate.sentRequests.map((r) => r.type), contains(IsolateRequestType.clearNotificationForChat));

      // Full read at T=12:01 -> marks read in Drift and ChatState.
      await actionHandler.handleEvent(
        'chat-read-status-changed',
        {
          'chatGuid': chat.guid,
          'read': true,
          'lastReadMessageTimestamp': msgTime.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        },
        'Socket',
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isFalse);
      expect(chatState.hasUnreadMessage.value, isFalse);

      // Unread event -> flips back to unread.
      await actionHandler.handleEvent(
        'chat-read-status-changed',
        {'chatGuid': chat.guid, 'read': false},
        'Socket',
      );
      expect((await ChatRepo.findByGuid(chat.guid))?.hasUnreadMessage, isTrue);
      expect(chatState.hasUnreadMessage.value, isTrue);

      // Missing chat / non-bool read -> safe no-op.
      await actionHandler.handleEvent('chat-read-status-changed', {'chatGuid': 'missing', 'read': true}, 'Socket');
      await actionHandler.handleEvent('chat-read-status-changed', {'chatGuid': chat.guid, 'read': 'nope'}, 'Socket');
    });

    test('handleEvent(typing-indicator, incoming-facetime, ft-call-status-changed, imessage-aliases-removed, unknown)', () async {
      final chat = Chat(guid: 'iMessage;-;+15557778888', chatIdentifier: '+15557778888');
      final state = chatsSvc.getOrCreateChatState(chat);

      // typing-indicator toggles ChatState.showTypingIndicator.
      await actionHandler.handleEvent('typing-indicator', {'guid': chat.guid, 'display': true}, 'Socket');
      expect(state.showTypingIndicator.value, isTrue);
      await actionHandler.handleEvent('typing-indicator', {'guid': chat.guid, 'display': false}, 'Socket');
      expect(state.showTypingIndicator.value, isFalse);
      await actionHandler.handleEvent('typing-indicator', {'display': true}, 'Socket'); // null guid no-op

      // incoming-facetime resolves contact name & avatar.
      final avatarBytes = Uint8List.fromList([1, 2, 3, 4]);
      contactSvc.contactsByAddress['+15557778888'] = ContactV2(
        nativeContactId: 'c-alice',
        displayName: 'Alice FT',
        avatarPath: '/fake/avatar.png',
      );
      contactSvc.avatarsByNativeId['c-alice'] = avatarBytes;

      await actionHandler.handleEvent('incoming-facetime', {'caller': '+15557778888'}, 'Socket');
      expect(notifSvc.incomingFaceTimeCalls, hasLength(1));
      expect(notifSvc.incomingFaceTimeCalls.single.caller, 'Alice FT');
      expect(notifSvc.incomingFaceTimeCalls.single.chatIcon, avatarBytes);
      expect(notifSvc.incomingFaceTimeCalls.single.isAudio, isFalse);

      // ft-call-status-changed: status_id == null no-op; status_id 4 creates notification; status_id 6 clears it.
      await actionHandler.handleEvent('ft-call-status-changed', {'uuid': 'ft-x'}, 'Socket');
      expect(notifSvc.incomingFaceTimeCalls, hasLength(1));

      lifecycleSvc.aliveOverride = false;
      await actionHandler.handleEvent(
        'ft-call-status-changed',
        {
          'status_id': 4,
          'uuid': 'ft-ring',
          'address': '+15550009999',
          'handle': {'address': '+15557778888'},
          'is_audio': true,
        },
        'Socket',
      );
      expect(notifSvc.incomingFaceTimeCalls, hasLength(2));
      expect(notifSvc.incomingFaceTimeCalls.last.callUuid, 'ft-ring');
      expect(notifSvc.incomingFaceTimeCalls.last.caller, 'Alice FT');
      expect(notifSvc.incomingFaceTimeCalls.last.isAudio, isTrue);

      await actionHandler.handleEvent('ft-call-status-changed', {'status_id': 6, 'uuid': 'ft-ring'}, 'Socket');
      expect(notifSvc.clearedFaceTimeCalls, ['ft-ring']);

      // imessage-aliases-removed
      await actionHandler.handleEvent(
        'imessage-aliases-removed',
        {
          'aliases': ['a@icloud.com'],
        },
        'Socket',
      );
      expect(notifSvc.aliasesRemovedCalls, [
        ['a@icloud.com'],
      ]);

      // unknown event -> safe no-op
      await expectLater(actionHandler.handleEvent('unknown-future-event', {'x': 1}, 'Socket'), completes);
    });
  });

  // ── 2. SendMessageActions ───────────────────────────────────────────────────
  group('SendMessageActions — HTTP Payload Building & Upload Progress', () {
    test('sendTextMessage builds expected Private API payload and substitutes space for subject-only message', () async {
      final result = await SendMessageActions.sendTextMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-text-1',
        'message': '',
        'method': 'private-api',
        'effectId': 'com.apple.MobileSMS.expressivesend.slam',
        'subject': 'Urgent',
        'selectedMessageGuid': 'reply-parent-1',
        'partIndex': 0,
        'ddScan': true,
      });

      expect(result['data']['guid'], 'server-msg-1');
      final req = httpAdapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, endsWith('/api/v1/message/text'));
      final body = req.data as Map<String, dynamic>;
      expect(body['chatGuid'], 'iMessage;-;+15551112222');
      expect(body['tempGuid'], 'temp-text-1');
      expect(body['message'], ' '); // empty body with non-empty subject becomes single space
      expect(body['effectId'], 'com.apple.MobileSMS.expressivesend.slam');
      expect(body['subject'], 'Urgent');
      expect(body['selectedMessageGuid'], 'reply-parent-1');
      expect(body['partIndex'], 0);
      expect(body['ddScan'], isTrue);
    });

    test('sendTapback posts reaction with optional emoji', () async {
      await SendMessageActions.sendTapback({
        'chatGuid': 'iMessage;-;+15551112222',
        'selectedMessageText': 'Nice!',
        'selectedMessageGuid': 'target-guid-1',
        'reaction': 'emoji',
        'partIndex': 1,
        'emoji': '🔥',
      });

      final req = httpAdapter.requests.single;
      expect(req.path, endsWith('/api/v1/message/react'));
      final body = req.data as Map<String, dynamic>;
      expect(body['reaction'], 'emoji');
      expect(body['emoji'], '🔥');
      expect(body['partIndex'], 1);
      expect(body['selectedMessageGuid'], 'target-guid-1');
    });

    test('sendMultipartMessage sends parts and metadata to /message/multipart', () async {
      await SendMessageActions.sendMultipartMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-mp-1',
        'parts': [
          {'text': 'Hey @Alice', 'partIndex': 0},
        ],
        'subject': 'Mention',
        'ddScan': false,
      });

      final req = httpAdapter.requests.single;
      expect(req.path, endsWith('/api/v1/message/multipart'));
      final body = req.data as Map<String, dynamic>;
      expect(body['parts'], hasLength(1));
      expect(body['subject'], 'Mention');
      expect(body['ddScan'], isFalse);
    });

    test('sendMultiAttachmentMessage uploads each file, emits progress via IsolateEventEmitter, then sends multipart', () async {
      final receivePort = ReceivePort();
      addTearDown(receivePort.close);
      IsolateEventEmitter.setSendPort(receivePort.sendPort);

      final emittedEvents = <Map<String, dynamic>>[];
      final sub = receivePort.listen((msg) {
        if (msg is Map) emittedEvents.add(Map<String, dynamic>.from(msg));
      });
      addTearDown(sub.cancel);

      final nativeFile = File(p.join(tempDir.path, 'doc.txt'))..writeAsStringSync('hello world');
      var uploadIdx = 0;
      nextHttpResponder = (options) async {
        if (options.path.endsWith('/attachment/upload')) {
          uploadIdx++;
          return _jsonResponse({
            'status': 200,
            'data': {'path': '/server/staged/file_$uploadIdx'},
          });
        }
        return _jsonResponse({
          'status': 200,
          'data': {'guid': 'multi-att-real-guid'},
        });
      };

      final result = await SendMessageActions.sendMultiAttachmentMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-multi-1',
        'files': [
          {'guid': 'att-g-1', 'name': 'doc.txt', 'path': nativeFile.path, 'bytes': null},
          {'guid': 'att-g-2', 'name': 'mem.bin', 'path': null, 'bytes': Uint8List.fromList([10, 20, 30])},
        ],
        'subject': 'Two files',
      });

      expect(result['data']['guid'], 'multi-att-real-guid');
      expect(httpAdapter.requests, hasLength(3));
      expect(httpAdapter.requests[0].path, endsWith('/api/v1/attachment/upload'));
      expect(httpAdapter.requests[0].formFileNames, ['doc.txt']);
      expect(httpAdapter.requests[1].path, endsWith('/api/v1/attachment/upload'));
      expect(httpAdapter.requests[1].formFileNames, ['mem.bin']);

      final multipartBody = httpAdapter.requests[2].data as Map<String, dynamic>;
      expect(httpAdapter.requests[2].path, endsWith('/api/v1/message/multipart'));
      expect(multipartBody['parts'], [
        {'partIndex': 0, 'attachment': '/server/staged/file_1', 'name': 'doc.txt'},
        {'partIndex': 1, 'attachment': '/server/staged/file_2', 'name': 'mem.bin'},
      ]);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(emittedEvents, isNotEmpty);
      expect(
        emittedEvents.any(
          (e) =>
              e['event'] == IsolateEvent.attachmentUploadProgress.name &&
              (e['data'] as Map)['attachmentGuid'] == 'att-g-1',
        ),
        isTrue,
      );
    });

    test('sendAppMessage base64-encodes imageBytes, reads imagePath from disk, or sends null when absent', () async {
      // 1. From imageBytes.
      await SendMessageActions.sendAppMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'balloonBundleId': 'com.apple.messages.MSMessageExtensionBalloonPlugin:000:com.gamerdelights.gamepigeon',
        'url': 'data:game',
        'sessionId': 'sess-1',
        'appName': 'GamePigeon',
        'appId': 1124197642,
        'summary': '8 Ball',
        'caption': 'Your turn',
        'imageBytes': Uint8List.fromList([1, 2, 3]),
        'tempGuid': 'temp-app-1',
        'liveLayout': true,
      });
      final req1 = httpAdapter.requests.last;
      expect(req1.path, endsWith('/api/v2/message/app'));
      expect((req1.data as Map)['image'], base64Encode([1, 2, 3]));
      expect((req1.data as Map)['liveLayout'], isTrue);

      // 2. From imagePath on disk.
      final imgFile = File(p.join(tempDir.path, 'board.png'))..writeAsBytesSync([9, 8, 7, 6]);
      await SendMessageActions.sendAppMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'balloonBundleId': 'com.example.app',
        'url': 'https://example.com',
        'imagePath': imgFile.path,
        'tempGuid': 'temp-app-2',
      });
      expect((httpAdapter.requests.last.data as Map)['image'], base64Encode([9, 8, 7, 6]));
      expect((httpAdapter.requests.last.data as Map)['liveLayout'], isFalse);

      // 3. No image.
      await SendMessageActions.sendAppMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'balloonBundleId': 'com.example.app',
        'url': 'https://example.com',
        'tempGuid': 'temp-app-3',
      });
      expect((httpAdapter.requests.last.data as Map)['image'], isNull);
    });

    test('sendAttachmentMessage dispatches single upload and chunked upload based on chunked flag', () async {
      final bytes = Uint8List.fromList(List.generate(64, (i) => i));

      // Non-chunked upload.
      await SendMessageActions.sendAttachmentMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-att-1',
        'fileBytes': bytes,
        'fileName': 'voice.caf',
        'fileSize': bytes.length,
        'method': 'private-api',
        'isAudioMessage': true,
        'chunked': false,
      });
      final singleReq = httpAdapter.requests.last;
      expect(singleReq.path, endsWith('/api/v1/message/attachment'));
      expect(singleReq.formFileNames, ['voice.caf']);
      expect(singleReq.formFields['isAudioMessage'], 'true');
      expect(singleReq.formFields['tempGuid'], 'temp-att-1');

      // Chunked upload.
      await SendMessageActions.sendAttachmentMessage({
        'chatGuid': 'iMessage;-;+15551112222',
        'tempGuid': 'temp-att-chunk-1',
        'fileBytes': bytes,
        'fileName': 'clip.mp4',
        'fileSize': bytes.length,
        'chunked': true,
      });
      final chunkReq = httpAdapter.requests.last;
      expect(chunkReq.path, endsWith('/api/v1/message/attachment/chunk'));
      expect(chunkReq.formFields['chunkIndex'], '0');
      expect(chunkReq.formFields['totalChunks'], '1');
      expect(chunkReq.formFields['isComplete'], 'true');
      expect(chunkReq.formFields['attachmentGuid'], 'temp-att-chunk-1');
    });
  });

  // ── 3. HandleActions (Drift-backed) ─────────────────────────────────────────
  group('HandleActions — Formatting, Upsert/Dedup, Color Preservation & Lookups', () {
    test('saveHandleAsync formats phone/email/business addresses, deduplicates, and respects updateColor', () async {
      // 1. Insert phone handle with color.
      final phoneId = await HandleActions.saveHandleAsync({
        'handleData': {
          'originalROWID': 10,
          'address': '+15551234567',
          'service': 'iMessage',
          'country': 'US',
          'color': 'ff00ff',
        },
        'updateColor': true,
        'matchOnOriginalROWID': false,
      });
      final savedPhone = await HandleRepo.findById(phoneId, hydrateContacts: false);
      expect(savedPhone, isNotNull);
      expect(savedPhone!.formattedAddress, isNotNull);
      expect(savedPhone.formattedAddress, contains('555'));
      expect(savedPhone.color, 'ff00ff');

      // 2. Re-save same handle with updateColor=false and omitted originalROWID -> preserves both originalROWID & color!
      final phoneId2 = await HandleActions.saveHandleAsync({
        'handleData': {
          'address': '+15551234567',
          'service': 'iMessage',
          'color': '000000',
        },
        'updateColor': false,
        'matchOnOriginalROWID': false,
      });
      expect(phoneId2, phoneId);
      final afterPreserve = await HandleRepo.findById(phoneId, hydrateContacts: false);
      expect(afterPreserve!.originalROWID, 10);
      expect(afterPreserve.color, 'ff00ff');

      // 3. Re-save with updateColor=true and color=null -> explicitly clears color in Drift!
      await HandleActions.saveHandleAsync({
        'handleData': {
          'originalROWID': 10,
          'address': '+15551234567',
          'service': 'iMessage',
          'color': null,
        },
        'updateColor': true,
        'matchOnOriginalROWID': true,
      });
      final afterClear = await HandleRepo.findById(phoneId, hydrateContacts: false);
      expect(afterClear!.color, isNull);

      // 4. Email & business handles keep address trimmed as-is.
      final emailId = await HandleActions.saveHandleAsync({
        'handleData': {'address': '  alice@example.com  ', 'service': 'iMessage'},
        'updateColor': false,
        'matchOnOriginalROWID': false,
      });
      final bizId = await HandleActions.saveHandleAsync({
        'handleData': {'address': 'urn:biz:12345', 'service': 'iMessage'},
        'updateColor': false,
        'matchOnOriginalROWID': false,
      });
      expect((await HandleRepo.findById(emailId, hydrateContacts: false))!.formattedAddress, 'alice@example.com');
      expect((await HandleRepo.findById(bizId, hydrateContacts: false))!.formattedAddress, 'urn:biz:12345');
    });

    test('bulkSaveHandlesAsync inserts, formats, deduplicates, and returns persisted IDs', () async {
      final firstIds = await HandleActions.bulkSaveHandlesAsync({
        'handlesData': [
          {'originalROWID': 101, 'address': '+15552001111', 'service': 'iMessage', 'country': 'US'},
          {'originalROWID': 102, 'address': 'bob@example.com', 'service': 'iMessage'},
        ],
        'matchOnOriginalROWID': false,
      });
      expect(firstIds, hasLength(2));

      // Upsert existing + add a new SMS handle for the same phone number (distinct uniqueAddressAndService!).
      final secondIds = await HandleActions.bulkSaveHandlesAsync({
        'handlesData': [
          {'originalROWID': 101, 'address': '+15552001111', 'service': 'iMessage', 'country': 'US'},
          {'originalROWID': 103, 'address': '+15552001111', 'service': 'SMS', 'country': 'US'},
        ],
        'matchOnOriginalROWID': true,
      });
      expect(secondIds, hasLength(2));
      expect(secondIds[0], firstIds[0]); // deduplicated!
      expect(secondIds[1], isNot(firstIds[0])); // different service -> distinct row

      final allIds = await HandleActions.findHandlesAsync(null);
      expect(allIds, hasLength(3));
    });

    test('findOneHandleAsync resolves by id, id->originalROWID fallback, originalROWID, address+service, and returns null on miss', () async {
      final saved = await HandleRepo.upsertHandle(
        Handle(originalROWID: 777, address: '+15559876543', service: 'iMessage'),
      );

      // By primary key id.
      expect(await HandleActions.findOneHandleAsync({'id': saved.id}), saved.id);

      // By id falling back to originalROWID when no primary key matches 777.
      expect(await HandleActions.findOneHandleAsync({'id': 777}), saved.id);

      // By originalROWID when id is 0 or null.
      expect(await HandleActions.findOneHandleAsync({'id': 0, 'originalROWID': 777}), saved.id);
      expect(await HandleActions.findOneHandleAsync({'originalROWID': 777}), saved.id);

      // By address + service.
      expect(
        await HandleActions.findOneHandleAsync({'address': '+15559876543', 'service': 'iMessage'}),
        saved.id,
      );

      // Misses and empty criteria.
      expect(await HandleActions.findOneHandleAsync({'address': '+15559876543', 'service': 'SMS'}), isNull);
      expect(await HandleActions.findOneHandleAsync({'address': '+15559876543'}), isNull);
      expect(await HandleActions.findOneHandleAsync(<String, dynamic>{}), isNull);
    });
  });

  // ── 4. ImageActions ─────────────────────────────────────────────────────────
  group('ImageActions — Conversion, EXIF, APNG, Previews & GIF Dimensions', () {
    test('convertToPng converts JPEG bytes & files, bakes EXIF orientation, and handles corrupt/missing inputs', () {
      // 1. From bytes with EXIF orientation 6 (90° CW): 20x10 landscape becomes 10x20 upright PNG.
      final rotatedJpeg = _makeSolidJpeg(20, 10, exifOrientation: 6);
      final pngBytes = ImageActions.convertToPng({'bytes': rotatedJpeg});
      expect(pngBytes, isNotNull);
      final decoded = img.decodePng(pngBytes!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 10);
      expect(decoded.height, 20);

      // 2. From file path on local filesystem.
      final jpegFile = File(p.join(tempDir.path, 'sample.jpg'))..writeAsBytesSync(_makeSolidJpeg(16, 12));
      final fromPath = ImageActions.convertToPng({'path': jpegFile.path});
      expect(fromPath, isNotNull);
      expect(img.decodePng(fromPath!)!.width, 16);

      // 3. Path-only blocked when local filesystem unavailable (Web).
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(ImageActions.convertToPng({'path': jpegFile.path}), isNull);
      setCapabilitiesForTesting(PlatformCapabilities.android());

      // 4. Corrupt / empty / nonexistent inputs return null safely without throwing.
      expect(ImageActions.convertToPng({'bytes': Uint8List.fromList([0, 1, 2, 3, 4])}), isNull);
      expect(ImageActions.convertToPng({'path': p.join(tempDir.path, 'does_not_exist.jpg')}), isNull);
      expect(ImageActions.convertToPng({}), isNull);
    });

    test('convertIcoToPng selects the largest embedded ICO frame, falls back for mislabeled PNGs, and handles corrupt bytes', () {
      final small = img.Image(width: 16, height: 16);
      img.fill(small, color: img.ColorRgba8(255, 0, 0, 255));
      final large = img.Image(width: 64, height: 64);
      img.fill(large, color: img.ColorRgba8(0, 0, 255, 255));
      final icoBytes = Uint8List.fromList(img.IcoEncoder().encodeImages([small, large]));

      final converted = ImageActions.convertIcoToPng({'bytes': icoBytes});
      expect(converted, isNotNull);
      final decoded = img.decodePng(converted!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 64);
      expect(decoded.height, 64);

      // Mislabeled PNG served under image/x-icon falls back to generic decodeImage.
      final fakeIcoPng = _makeSolidPng(32, 32);
      final recovered = ImageActions.convertIcoToPng({'bytes': fakeIcoPng});
      expect(recovered, isNotNull);
      expect(img.decodePng(recovered!)!.width, 32);

      // Corrupt bytes -> null without throwing.
      expect(ImageActions.convertIcoToPng({'bytes': Uint8List.fromList([9, 9, 9, 9])}), isNull);
    });

    test('flattenAnimatedPng leaves static PNGs untouched, flattens APNGs atomically to largest frame, and handles errors', () {
      final staticPath = p.join(tempDir.path, 'static.png');
      final staticBytes = _makeSolidPng(16, 16);
      File(staticPath).writeAsBytesSync(staticBytes);
      expect(ImageActions.flattenAnimatedPng(staticPath), isFalse);
      expect(File(staticPath).readAsBytesSync(), staticBytes);

      final apngPath = p.join(tempDir.path, 'anim.png');
      File(apngPath).writeAsBytesSync(_makeMultiFrameApng());
      expect(ImageActions.flattenAnimatedPng(apngPath), isTrue);
      expect(File('$apngPath.tmp').existsSync(), isFalse);

      final flattened = img.decodePng(File(apngPath).readAsBytesSync());
      expect(flattened, isNotNull);
      expect(flattened!.hasAnimation, isFalse);
      expect(flattened.width, 24);
      expect(flattened.height, 24);
      // Re-running on now-static PNG returns false.
      expect(ImageActions.flattenAnimatedPng(apngPath), isFalse);

      // Missing/corrupt file returns false.
      expect(ImageActions.flattenAnimatedPng(p.join(tempDir.path, 'missing.png')), isFalse);
    });

    test('readExifData and readExifOrientation extract EXIF tags & orientation and return null for missing/non-EXIF files', () async {
      final exifPath = p.join(tempDir.path, 'oriented.jpg');
      File(exifPath).writeAsBytesSync(_makeSolidJpeg(40, 20, exifOrientation: 6));

      final exifTags = await ImageActions.readExifData({'path': exifPath});
      expect(exifTags, isNotNull);
      expect(exifTags!.keys.any((k) => k.contains('Orientation')), isTrue);

      final orient = await ImageActions.readExifOrientation({'path': exifPath});
      expect(orient, isNotNull);
      expect(orient!['orientation'], 6);
      expect(orient['width'], 40);
      expect(orient['height'], 20);
      expect(orient['raw'], isA<Map<String, String>>());

      // Plain PNG has no EXIF -> readExifOrientation returns null.
      final pngPath = p.join(tempDir.path, 'plain.png');
      File(pngPath).writeAsBytesSync(_makeSolidPng(10, 10));
      expect(await ImageActions.readExifOrientation({'path': pngPath}), isNull);

      // Null/missing path or web capability -> null.
      expect(await ImageActions.readExifData({'path': null}), isNull);
      expect(await ImageActions.readExifData({'path': p.join(tempDir.path, 'nope.jpg')}), isNull);
      expect(await ImageActions.readExifOrientation({'path': null}), isNull);
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(await ImageActions.readExifOrientation({'path': exifPath}), isNull);
    });

    test('generatePreview downscales landscape/portrait, keeps opaque RGBA as JPEG, preserves alpha as PNG, and handles corrupt files', () async {
      // 1. Opaque landscape 120x60 -> maxDimension 40 -> 40x20 JPEG (FF D8).
      final landscapeIn = p.join(tempDir.path, 'land.png');
      final landscapeOut = p.join(tempDir.path, 'land_prev.jpg');
      File(landscapeIn).writeAsBytesSync(_makeSolidPng(120, 60, alpha: 255, numChannels: 4));

      expect(
        await ImageActions.generatePreview({
          'path': landscapeIn,
          'outputPath': landscapeOut,
          'maxDimension': 40,
          'quality': 80,
        }),
        isTrue,
      );
      final landBytes = File(landscapeOut).readAsBytesSync();
      expect(landBytes.sublist(0, 2), [0xFF, 0xD8]); // JPEG magic (opaque RGBA!)
      final landDecoded = img.decodeJpg(landBytes)!;
      expect(landDecoded.width, 40);
      expect(landDecoded.height, 20);

      // 2. Opaque portrait 60x120 -> maxDimension 40 -> 20x40 JPEG.
      final portraitIn = p.join(tempDir.path, 'port.jpg');
      final portraitOut = p.join(tempDir.path, 'port_prev.jpg');
      File(portraitIn).writeAsBytesSync(_makeSolidJpeg(60, 120));
      expect(
        await ImageActions.generatePreview({
          'path': portraitIn,
          'outputPath': portraitOut,
          'maxDimension': 40,
          'quality': 80,
        }),
        isTrue,
      );
      final portDecoded = img.decodeJpg(File(portraitOut).readAsBytesSync())!;
      expect(portDecoded.width, 20);
      expect(portDecoded.height, 40);

      // 3. Smaller than maxDimension -> no upscaling.
      final smallIn = p.join(tempDir.path, 'small.jpg');
      final smallOut = p.join(tempDir.path, 'small_prev.jpg');
      File(smallIn).writeAsBytesSync(_makeSolidJpeg(16, 12));
      expect(
        await ImageActions.generatePreview({
          'path': smallIn,
          'outputPath': smallOut,
          'maxDimension': 100,
          'quality': 80,
        }),
        isTrue,
      );
      final smallDecoded = img.decodeJpg(File(smallOut).readAsBytesSync())!;
      expect(smallDecoded.width, 16);
      expect(smallDecoded.height, 12);

      // 4. Transparent pixel -> encodes as PNG (89 50 4E 47) to preserve alpha.
      final alphaImg = img.Image(width: 20, height: 20, numChannels: 4);
      img.fill(alphaImg, color: img.ColorRgba8(100, 150, 200, 255));
      alphaImg.setPixelRgba(5, 5, 100, 150, 200, 0);
      final alphaIn = p.join(tempDir.path, 'alpha.png');
      final alphaOut = p.join(tempDir.path, 'alpha_prev.bin');
      File(alphaIn).writeAsBytesSync(img.encodePng(alphaImg));

      expect(
        await ImageActions.generatePreview({
          'path': alphaIn,
          'outputPath': alphaOut,
          'maxDimension': 40,
          'quality': 80,
        }),
        isTrue,
      );
      final alphaOutBytes = File(alphaOut).readAsBytesSync();
      expect(alphaOutBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // PNG magic

      // 5. Corrupt & missing files -> returns false without throwing.
      final corruptIn = p.join(tempDir.path, 'corrupt.jpg')..let((f) => File(f).writeAsBytesSync([1, 2, 3, 4]));
      expect(
        await ImageActions.generatePreview({
          'path': corruptIn,
          'outputPath': p.join(tempDir.path, 'corrupt_out.jpg'),
          'maxDimension': 40,
          'quality': 80,
        }),
        isFalse,
      );
      expect(
        await ImageActions.generatePreview({
          'path': p.join(tempDir.path, 'missing.jpg'),
          'outputPath': p.join(tempDir.path, 'missing_out.jpg'),
          'maxDimension': 40,
          'quality': 80,
        }),
        isFalse,
      );
    });

    test('getGifDimensions parses little-endian GIF dimensions and handles short/missing/web inputs', () async {
      final gifPath = p.join(tempDir.path, 'anim.gif');
      File(gifPath).writeAsBytesSync(_makeMinimalGifHeader(320, 240));
      expect(await ImageActions.getGifDimensions({'path': gifPath}), {'width': 320, 'height': 240});

      // Short/truncated file (<10 bytes) -> null.
      final shortPath = p.join(tempDir.path, 'short.gif');
      File(shortPath).writeAsBytesSync([0x47, 0x49, 0x46, 0x38]);
      expect(await ImageActions.getGifDimensions({'path': shortPath}), isNull);

      // Missing/null/web -> null.
      expect(await ImageActions.getGifDimensions({'path': null}), isNull);
      expect(await ImageActions.getGifDimensions({'path': p.join(tempDir.path, 'missing.gif')}), isNull);
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(await ImageActions.getGifDimensions({'path': gifPath}), isNull);
    });
  });
}

extension _LetExt<T> on T {
  R let<R>(R Function(T) fn) => fn(this);
}
