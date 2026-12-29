import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart'
    show ServerDetails, StorageAgeFilter, StorageAnalysisResult, StorageSegmentType;
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:bluebubbles/services/backend/interfaces/attachment_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/chat_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/contact_v2_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/message_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/prefs_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/send_message_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/storage_interface.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response, FormData;
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

class _RecordingNotificationsService extends NotificationsService {
  final List<({String chatGuid, int? readBefore})> clearedDesktopNotifs = [];

  @override
  Future<void> clearDesktopNotificationsForChat(String chatGuid, {int? readBefore}) async {
    clearedDesktopNotifs.add((chatGuid: chatGuid, readBefore: readBefore));
  }
}

class _RecordedIsolateSend {
  final IsolateRequestType type;
  final dynamic input;
  final Duration? customTimeout;

  const _RecordedIsolateSend({required this.type, required this.input, required this.customTimeout});
}

class _FakeGlobalIsolate extends Fake implements GlobalIsolate {
  final List<_RecordedIsolateSend> sentRequests = [];
  final List<({IsolateRequestType type, dynamic data})> broadcasts = [];
  final Map<IsolateEvent, List<Function(dynamic)>> listeners = {};
  bool runningOverride = true;
  Future<dynamic> Function(IsolateRequestType type, dynamic input)? onSend;

  @override
  bool get isRunning => runningOverride;

  @override
  void addEventListener(IsolateEvent event, Function(dynamic) callback) {
    listeners.putIfAbsent(event, () => []).add(callback);
  }

  void fireEvent(IsolateEvent event, dynamic payload) {
    for (final cb in listeners[event] ?? const []) {
      cb(payload);
    }
  }

  @override
  void broadcast(IsolateRequestType type, [dynamic data]) {
    broadcasts.add((type: type, data: data));
  }

  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    sentRequests.add(_RecordedIsolateSend(type: type, input: input, customTimeout: customTimeout));
    if (onSend != null) {
      return (await onSend!(type, input)) as T;
    }
    return null as T;
  }
}

class _RecordedHttpRequest {
  final String method;
  final String path;
  final dynamic data;
  final Map<String, dynamic> queryParameters;

  const _RecordedHttpRequest({
    required this.method,
    required this.path,
    required this.data,
    required this.queryParameters,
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
    if (requestStream != null) {
      await for (final _ in requestStream) {}
    }
    requests.add(
      _RecordedHttpRequest(
        method: options.method,
        path: options.path,
        data: options.data,
        queryParameters: Map<String, dynamic>.from(options.queryParameters),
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

class _FakeMethodChannelService extends MethodChannelService {
  final List<MethodCall> calls = [];

  _FakeMethodChannelService() {
    channel = const MethodChannel('com.bluebubbles.messaging.test_interfaces');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    actions = MethodChannelActions(this);
  }

  void dispose() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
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

ResponseBody _bytesResponse(Uint8List bytes, {int statusCode = 200}) {
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['image/jpeg'],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tempDir;
  late _ConfigurableSettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late FilesystemService filesystemSvc;
  late LifecycleService lifecycleSvc;
  late _RecordingNotificationsService notifSvc;
  late _FakeGlobalIsolate fakeIsolate;
  late _StubHttpAdapter httpAdapter;
  late _FakeHttpService httpSvc;
  late _FakeMethodChannelService methodChannelSvc;
  late EventDispatcher eventDispatcher;

  _HttpResponder? nextHttpResponder;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bb_interfaces_routing_test_');
    await GetIt.I.reset();
    Get.reset();
    isIsolateOverride = false;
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
    settingsSvc.settings.unarchiveOnNewMessage.value = true;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    eventDispatcher = EventDispatcher();
    GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

    lifecycleSvc = LifecycleService()..isBubble = false;
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc, signalsReady: true);
    GetIt.I.signalReady(lifecycleSvc);

    fakeIsolate = _FakeGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    notifSvc = _RecordingNotificationsService();
    GetIt.I.registerSingleton<NotificationsService>(notifSvc, signalsReady: true);
    GetIt.I.signalReady(notifSvc);

    methodChannelSvc = _FakeMethodChannelService();
    GetIt.I.registerSingleton<MethodChannelService>(methodChannelSvc);

    httpAdapter = _StubHttpAdapter((options) async {
      if (nextHttpResponder != null) return nextHttpResponder!(options);
      return _jsonResponse({'status': 200, 'data': {'guid': 'server-ok-1'}});
    });
    httpSvc = _FakeHttpService(httpAdapter);
    await httpSvc.initWithAdapter();
    GetIt.I.registerSingleton<HttpService>(httpSvc);
  });

  tearDown(() async {
    isIsolateOverride = false;
    setCapabilitiesForTesting(null);
    methodChannelSvc.dispose();
    Get.reset();
    await Database.close();
    await GetIt.I.reset();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  // ── 1. ChatInterface ────────────────────────────────────────────────────────
  group('ChatInterface', () {
    test('clearNotificationForChat routes via GlobalIsolate, skips in bubble, and runs inline in isolate', () async {
      // Main isolate, non-bubble -> sends to GlobalIsolate.
      await ChatInterface.clearNotificationForChat(chatId: 7, chatGuid: 'iMessage;-;+1555', readBefore: 12345);
      expect(fakeIsolate.sentRequests, hasLength(1));
      expect(fakeIsolate.sentRequests.single.type, IsolateRequestType.clearNotificationForChat);
      expect(fakeIsolate.sentRequests.single.input, {
        'chatId': 7,
        'chatGuid': 'iMessage;-;+1555',
        'readBefore': 12345,
      });

      // Bubble engine -> no-op.
      lifecycleSvc.isBubble = true;
      await ChatInterface.clearNotificationForChat(chatId: 7, chatGuid: 'iMessage;-;+1555');
      expect(fakeIsolate.sentRequests, hasLength(1));
      expect(methodChannelSvc.calls, isEmpty);

      // Inside isolate on Android -> invokes MethodChannel directly.
      lifecycleSvc.isBubble = false;
      isIsolateOverride = true;
      await ChatInterface.clearNotificationForChat(chatId: 9, chatGuid: 'iMessage;-;+1555', readBefore: 999);
      expect(fakeIsolate.sentRequests, hasLength(1));
      expect(methodChannelSvc.calls, hasLength(1));
      expect(methodChannelSvc.calls.single.method, 'delete-notification');
      expect((methodChannelSvc.calls.single.arguments as Map)['notification_id'], 9);
      expect((methodChannelSvc.calls.single.arguments as Map)['read_before'], 999);
    });

    test('saveChat, softDeleteChat, unDeleteChat, deleteChat persist and clean up cleanly', () async {
      final savedId = await ChatInterface.saveChat(
        guid: 'iMessage;-;+15550001111',
        chatData: {
          'guid': 'iMessage;-;+15550001111',
          'chatIdentifier': '+15550001111',
          'displayName': 'Initial',
          'isPinned': true,
          'hasUnreadMessage': true,
        },
        updateFields: const {
          ChatUpdateField.displayName,
          ChatUpdateField.isPinned,
          ChatUpdateField.hasUnreadMessage,
        },
      );
      expect(savedId, isNotNull);

      // Partial update of displayName preserves isPinned.
      await ChatInterface.saveChat(
        guid: 'iMessage;-;+15550001111',
        chatData: {
          'guid': 'iMessage;-;+15550001111',
          'displayName': 'Renamed',
          'isPinned': false,
        },
        updateFields: const {ChatUpdateField.displayName},
      );
      var loaded = (await ChatRepo.findByGuid('iMessage;-;+15550001111'))!;
      expect(loaded.displayName, 'Renamed');
      expect(loaded.isPinned, isTrue);

      // softDeleteChat sets dateDeleted and marks read; unDeleteChat restores.
      await ChatInterface.softDeleteChat(chatData: {'guid': 'iMessage;-;+15550001111'});
      loaded = (await ChatRepo.findByGuid('iMessage;-;+15550001111'))!;
      expect(loaded.dateDeleted, isNotNull);
      expect(loaded.hasUnreadMessage, isFalse);

      await ChatInterface.unDeleteChat(chatData: {'guid': 'iMessage;-;+15550001111'});
      loaded = (await ChatRepo.findByGuid('iMessage;-;+15550001111'))!;
      expect(loaded.dateDeleted, isNull);

      // deleteChat removes chat + messages + handles atomically.
      final handle = await HandleRepo.upsertHandle(Handle(address: '+15550001111', service: 'iMessage'));
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'del-msg-1', chatId: savedId, handleFk: handle.id, text: 'bye'),
      );
      await ChatInterface.deleteChat(chatId: savedId!, messageIds: [msg.id!], handleIds: [handle.id!]);
      expect(await ChatRepo.findById(savedId), isNull);
      expect(await MessageRepo.findByGuid('del-msg-1'), isNull);
      expect(await HandleRepo.findById(handle.id!), isNull);
    });

    test('markChatReadUnread, markAllChatsRead, startTyping, stopTyping respect Private API settings', () async {
      final c1 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555100', hasUnreadMessage: true));
      final c2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555200', hasUnreadMessage: true));

      // markChatReadUnread with shouldMarkOnServer: false -> no HTTP request.
      await ChatInterface.markChatReadUnread(chatGuid: c1.guid, markAsRead: true, shouldMarkOnServer: false);
      expect(httpAdapter.requests, isEmpty);

      // Private API disabled -> no HTTP request even when shouldMarkOnServer: true.
      settingsSvc.settings.enablePrivateAPI.value = false;
      await ChatInterface.markChatReadUnread(chatGuid: c1.guid, markAsRead: true, shouldMarkOnServer: true);
      expect(httpAdapter.requests, isEmpty);

      // Private API enabled -> read and unread endpoints invoked.
      settingsSvc.settings.enablePrivateAPI.value = true;
      await ChatInterface.markChatReadUnread(chatGuid: c1.guid, markAsRead: true, shouldMarkOnServer: true);
      await ChatInterface.markChatReadUnread(chatGuid: c1.guid, markAsRead: false, shouldMarkOnServer: true);
      expect(httpAdapter.requests.map((r) => r.path).toList(), [
        endsWith('/read'),
        endsWith('/unread'),
      ]);

      // markAllChatsRead marks DB read; only hits server when privateMarkChatAsRead is true.
      httpAdapter.requests.clear();
      settingsSvc.settings.privateMarkChatAsRead.value = false;
      await ChatInterface.markAllChatsRead(chatIds: [c1.id!, c2.id!], shouldMarkOnServer: true);
      expect((await ChatRepo.findById(c1.id!))!.hasUnreadMessage, isFalse);
      expect((await ChatRepo.findById(c2.id!))!.hasUnreadMessage, isFalse);
      expect(httpAdapter.requests, isEmpty);

      settingsSvc.settings.privateMarkChatAsRead.value = true;
      await ChatInterface.markAllChatsRead(chatIds: [c1.id!, c2.id!], shouldMarkOnServer: true);
      expect(httpAdapter.requests, hasLength(2));
      expect(httpAdapter.requests.every((r) => r.path.endsWith('/read')), isTrue);

      // startTyping / stopTyping
      httpAdapter.requests.clear();
      await ChatInterface.startTyping(chatGuid: c1.guid);
      await ChatInterface.stopTyping(chatGuid: c1.guid);
      expect(httpAdapter.requests.map((r) => '${r.method} ${r.path}').toList(), [
        allOf(startsWith('POST '), endsWith('/typing')),
        allOf(startsWith('DELETE '), endsWith('/typing')),
      ]);
    });

    test('clearTranscriptAsync, getParticipantsAsync, getMessagesAsync, getMessageIds, getChatsAsync, loadSupplementalData, bulkSyncChats', () async {
      final h = await HandleRepo.upsertHandle(Handle(address: '+1555999', service: 'iMessage', originalROWID: 55));
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555999', chatIdentifier: '+1555999'));
      await ChatRepo.setHandles(chat.id!, [h.id!]);

      final t1 = DateTime.utc(2026, 1, 1, 10, 0);
      final t2 = DateTime.utc(2026, 1, 1, 11, 0);
      final m1 = await MessageRepo.upsertMessage(
        Message(guid: 'm-1', originalROWID: 1, chatId: chat.id, isFromMe: true, text: 'First', dateCreated: t1),
      );
      final m2 = await MessageRepo.upsertMessage(
        Message(
          guid: 'm-2',
          originalROWID: 2,
          chatId: chat.id,
          handleFk: h.id,
          handleId: 55,
          isFromMe: false,
          text: 'Second',
          dateCreated: t2,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'r-2',
          originalROWID: 20,
          chatId: chat.id,
          associatedMessageGuid: 'm-1',
          associatedMessagePart: 0,
          associatedMessageType: 'love',
          dateCreated: t2,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'r-1',
          originalROWID: 10,
          chatId: chat.id,
          associatedMessageGuid: 'm-1',
          associatedMessagePart: 0,
          associatedMessageType: 'like',
          dateCreated: t2,
        ),
      );

      // getParticipantsAsync (found + missing)
      expect((await ChatInterface.getParticipantsAsync(chatId: chat.id!, chatGuid: chat.guid)).map((e) => e.id), [h.id]);
      expect(await ChatInterface.getParticipantsAsync(chatId: 999999, chatGuid: 'missing'), isEmpty);

      // getMessagesAsync & getMessageIds
      final msgs = await ChatInterface.getMessagesAsync(
        chatId: chat.id!,
        chatGuid: chat.guid,
        participantsData: [h.toMap()],
        limit: 10,
      );
      expect(msgs.map((m) => m.guid), containsAll(['m-1', 'm-2']));

      final ids = await ChatInterface.getMessageIds(
        chatId: chat.id!,
        chatGuid: chat.guid,
        participantsData: const [],
        limit: 2,
      );
      expect(ids, hasLength(2));

      // loadSupplementalData returns reactions sorted by originalROWID; empty input returns empty.
      expect(await ChatInterface.loadSupplementalData(messageGuids: const []), isEmpty);
      final reactions = await ChatInterface.loadSupplementalData(messageGuids: [m1.guid!]);
      expect(reactions.map((r) => r.guid).toList(), ['r-1', 'r-2']);

      // getChatsAsync with explicit ids slicing vs active list
      final c2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555888'));
      final sliced = await ChatInterface.getChatsAsync(ids: [chat.id!, c2.id!], offset: 1, limit: 1);
      expect(sliced.map((c) => c.guid), [c2.guid]);
      final active = await ChatInterface.getChatsAsync(limit: 10);
      expect(active.map((c) => c.guid), containsAll([chat.guid, c2.guid]));

      // clearTranscriptAsync wipes chat messages
      await ChatInterface.clearTranscriptAsync(chatId: chat.id!, chatGuid: chat.guid);
      expect(
        await ChatInterface.getMessageIds(chatId: chat.id!, chatGuid: chat.guid, participantsData: const []),
        isEmpty,
      );
      expect(m2.id, isNotNull);

      // bulkSyncChats routes to GlobalIsolate when !isIsolate and hydrates returned IDs.
      fakeIsolate.onSend = (type, input) async {
        expect(type, IsolateRequestType.bulkSyncChats);
        return {'chatIds': [chat.id!], 'affectedHandleIds': [h.id!]};
      };
      final viaIsolate = await ChatInterface.bulkSyncChats(chatsData: [
        {'guid': chat.guid},
      ]);
      expect(viaIsolate.chats.map((c) => c.guid), [chat.guid]);
      expect(viaIsolate.affectedHandleIds, [h.id!]);

      // bulkSyncChats runs inline when isIsolate == true.
      isIsolateOverride = true;
      final inlineSync = await ChatInterface.bulkSyncChats(chatsData: [
        {
          'guid': 'iMessage;-;+15557770000',
          'chatIdentifier': '+15557770000',
          'participants': [
            {'address': '+15557770000', 'service': 'iMessage'},
          ],
        },
      ]);
      expect(inlineSync.chats.map((c) => c.guid), ['iMessage;-;+15557770000']);
    });

    test('toggleHasUnreadAsync handles no-op guard, Desktop notification clear, per-chat read receipts, and error tolerance', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+1555444', hasUnreadMessage: false, autoSendReadReceipts: true),
      );

      // Desktop clears desktop notifications even when already read (early return).
      setCapabilitiesForTesting(PlatformCapabilities.linux());
      await ChatInterface.toggleHasUnreadAsync(chat, false, readBefore: 5000);
      expect(notifSvc.clearedDesktopNotifs, [(chatGuid: chat.guid, readBefore: 5000)]);
      expect(httpAdapter.requests, isEmpty);

      // force: true writes anyway and sends private-API mark read.
      await ChatInterface.toggleHasUnreadAsync(chat, false, force: true, privateMark: true);
      expect(httpAdapter.requests.single.path, endsWith('/read'));

      // Switching back to Android: flip to unread, then mark read -> clears local notification & calls server.
      setCapabilitiesForTesting(PlatformCapabilities.android());
      httpAdapter.requests.clear();
      await ChatInterface.toggleHasUnreadAsync(chat, true, privateMark: true);
      expect((await ChatRepo.findByGuid(chat.guid))!.hasUnreadMessage, isTrue);
      expect(httpAdapter.requests.single.path, endsWith('/unread'));

      // Even if GlobalIsolate throws while clearing notifications, DB persistence still succeeds and returns chat.
      fakeIsolate.onSend = (_, _) async => throw StateError('isolate unavailable');
      final returned = await ChatInterface.toggleHasUnreadAsync(chat, false, clearLocalNotifications: true);
      expect(returned.hasUnreadMessage, isFalse);
      expect((await ChatRepo.findByGuid(chat.guid))!.hasUnreadMessage, isFalse);
    });

    test('clearNotificationsForPartialRead returns false unless readBefore precedes latest incoming message', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555666'));
      final tLatest = DateTime.utc(2026, 2, 1, 12, 0);

      // No latest message -> false.
      expect(await ChatInterface.clearNotificationsForPartialRead(chat, tLatest.millisecondsSinceEpoch), isFalse);

      // Latest message is from me -> false.
      final fromMe = await MessageRepo.upsertMessage(
        Message(guid: 'fm-1', chatId: chat.id, isFromMe: true, dateCreated: tLatest),
      );
      await ChatRepo.updateLatestMessage(chat.id!, fromMe.id, tLatest);
      expect(
        await ChatInterface.clearNotificationsForPartialRead(
          chat,
          tLatest.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
        ),
        isFalse,
      );

      // Latest message is incoming -> null readBefore or readBefore >= latest returns false.
      final incoming = await MessageRepo.upsertMessage(
        Message(guid: 'in-1', chatId: chat.id, isFromMe: false, dateCreated: tLatest.add(const Duration(minutes: 5))),
      );
      await ChatRepo.updateLatestMessage(chat.id!, incoming.id, incoming.dateCreated);

      expect(await ChatInterface.clearNotificationsForPartialRead(chat, null), isFalse);
      expect(
        await ChatInterface.clearNotificationsForPartialRead(chat, incoming.dateCreated!.millisecondsSinceEpoch),
        isFalse,
      );

      // readBefore < latest incoming -> true + clears notification via GlobalIsolate on Android.
      final partialTs = incoming.dateCreated!.subtract(const Duration(minutes: 2)).millisecondsSinceEpoch;
      expect(await ChatInterface.clearNotificationsForPartialRead(chat, partialTs), isTrue);
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.clearNotificationForChat);
      expect((fakeIsolate.sentRequests.last.input as Map)['readBefore'], partialTs);

      // On Desktop -> calls NotificationsSvc.clearDesktopNotificationsForChat directly.
      setCapabilitiesForTesting(PlatformCapabilities.linux());
      expect(await ChatInterface.clearNotificationsForPartialRead(chat, partialTs), isTrue);
      expect(notifSvc.clearedDesktopNotifs.last, (chatGuid: chat.guid, readBefore: partialTs));
    });

    test('settleLatestMessage handles missing GUID/chat, Send Later replacement, older sent message, and soft-deleted chat resurrection', () async {
      // Missing chat.id or missing message GUID -> null.
      expect(await ChatInterface.settleLatestMessage(Chat(guid: 'no-id'), 'missing'), isNull);

      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+1555777', dateDeleted: DateTime.utc(2026, 1, 1)),
      );
      expect(await ChatInterface.settleLatestMessage(chat, 'does-not-exist'), isNull);

      final t1 = DateTime.utc(2026, 3, 1, 10, 0);
      final t2 = DateTime.utc(2026, 3, 1, 11, 0);
      final t3 = DateTime.utc(2026, 3, 1, 12, 0);

      final mOld = await MessageRepo.upsertMessage(
        Message(guid: 'm-old', chatId: chat.id, text: 'Earlier', dateCreated: t1),
      );
      final mLater = await MessageRepo.upsertMessage(
        Message(
          guid: 'm-send-later',
          chatId: chat.id,
          text: 'Scheduled',
          dateCreated: t3,
          scheduleType: Message.sendLaterType,
          scheduleState: 1,
        ),
      );

      // Make mLater the current latest, then settle it -> reverts latest to mOld (excluding Send Later).
      chat.latestMessage = mLater;
      chat.latestMessageId = mLater.id;
      chat.latestMessageDate = t3;
      await ChatRepo.updateLatestMessage(chat.id!, mLater.id, t3);

      final settled1 = await ChatInterface.settleLatestMessage(chat, 'm-send-later');
      expect(settled1?.guid, 'm-old');
      expect(chat.latestMessageId, mOld.id);

      // Settling a Send Later message that is NOT currently latest -> returns null.
      expect(await ChatInterface.settleLatestMessage(chat, 'm-send-later'), isNull);

      // A newly sent normal message older than current latest -> returns null.
      chat.latestMessageDate = t2;
      final mTooOld = await MessageRepo.upsertMessage(
        Message(guid: 'm-too-old', chatId: chat.id, text: 'Before t2', dateCreated: t1),
      );
      expect(await ChatInterface.settleLatestMessage(chat, mTooOld.guid!), isNull);

      // A newly sent normal message newer than current latest -> updates latest AND clears chat.dateDeleted!
      final mSent = await MessageRepo.upsertMessage(
        Message(guid: 'm-sent', chatId: chat.id, text: 'Now sent', dateCreated: t3),
      );
      final settled2 = await ChatInterface.settleLatestMessage(chat, mSent.guid!);
      expect(settled2?.guid, 'm-sent');
      expect(chat.dateDeleted, isNull);
      final reloaded = (await ChatRepo.findById(chat.id!))!;
      expect(reloaded.latestMessageId, mSent.id);
      expect(reloaded.dateDeleted, isNull);
    });

    test('addMessageToChat and addMessageToChatFull handle newer/older, attachments, unarchive, unread, notification clear, and null GUID', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(
          guid: 'iMessage;-;+1555321',
          isArchived: true,
          dateDeleted: DateTime.utc(2026, 1, 1),
          hasUnreadMessage: false,
        ),
      );
      final t1 = DateTime.utc(2026, 4, 1, 10, 0);
      final t2 = DateTime.utc(2026, 4, 1, 11, 0);
      final t3 = DateTime.utc(2026, 4, 1, 12, 0);

      // addMessageToChat with attachments & newer timestamp
      final save1 = await ChatInterface.addMessageToChat(
        messageData: {
          'guid': 'msg-add-1',
          'text': 'Hello with pic',
          'isFromMe': false,
          'dateCreated': t2.millisecondsSinceEpoch,
        },
        attachmentsData: [
          {'guid': 'att-add-1', 'transferName': 'pic.jpg', 'mimeType': 'image/jpeg'},
        ],
        chatData: {'guid': chat.guid},
        latestMessageData: {'guid': 'prev', 'dateCreated': t1.millisecondsSinceEpoch},
        checkForMessageText: true,
      );
      expect(save1.isNewer, isTrue);
      expect(save1.message.guid, 'msg-add-1');
      expect(save1.message.attachments.map((a) => a.guid), ['att-add-1']);

      // addMessageToChat with older timestamp -> isNewer: false.
      final saveOlder = await ChatInterface.addMessageToChat(
        messageData: {
          'guid': 'msg-add-old',
          'text': 'Older',
          'isFromMe': false,
          'dateCreated': t1.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch,
        },
        chatData: {'guid': chat.guid},
        latestMessageData: {'guid': 'msg-add-1', 'dateCreated': t2.millisecondsSinceEpoch},
        checkForMessageText: true,
      );
      expect(saveOlder.isNewer, isFalse);

      // addMessageToChatFull: newer incoming unarchives chat, clears dateDeleted, marks unread.
      final fullIn = await ChatInterface.addMessageToChatFull(
        chat,
        Message(guid: 'msg-full-in', text: 'Wake up', isFromMe: false, dateCreated: t3),
        attachments: [Attachment(guid: 'att-full-1', transferName: 'doc.pdf', mimeType: 'application/pdf')],
      );
      expect(fullIn.isNewer, isTrue);
      expect(chat.isArchived, isFalse);
      expect(chat.dateDeleted, isNull);
      expect(chat.hasUnreadMessage, isTrue);
      expect(chat.latestMessageId, fullIn.message.id);
      final dbChatAfterIn = (await ChatRepo.findById(chat.id!))!;
      expect(dbChatAfterIn.hasUnreadMessage, isTrue);
      expect(dbChatAfterIn.isArchived, isFalse);
      expect(dbChatAfterIn.dateDeleted, isNull);

      // addMessageToChatFull: newer outgoing marks chat read and clears notifications.
      fakeIsolate.sentRequests.clear();
      final fullOut = await ChatInterface.addMessageToChatFull(
        chat,
        Message(
          guid: 'msg-full-out',
          text: 'Got it',
          isFromMe: true,
          dateCreated: t3.add(const Duration(minutes: 1)),
        ),
      );
      expect(fullOut.isNewer, isTrue);
      expect(chat.hasUnreadMessage, isFalse);
      expect(fakeIsolate.sentRequests.map((r) => r.type), contains(IsolateRequestType.clearNotificationForChat));

      // addMessageToChat with null GUID falls back safely without throwing.
      final nullGuidRes = await ChatInterface.addMessageToChat(
        messageData: {'text': 'No guid', 'isFromMe': true, 'dateCreated': t3.millisecondsSinceEpoch},
        chatData: {'guid': chat.guid},
        latestMessageData: {'guid': 'msg-full-out', 'dateCreated': t3.millisecondsSinceEpoch},
        checkForMessageText: false,
      );
      expect(nullGuidRes.message.text, 'No guid');
      expect(nullGuidRes.isNewer, isFalse);
    });

    test('getIcon honors lockChatIcon/force, caches icon file on 200, and removes stale icon on error', () async {
      final chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;+;group-icon', lockChatIcon: true),
      );

      // Locked and force == false -> skipped without HTTP call.
      await ChatInterface.getIcon(chat);
      expect(httpAdapter.requests, isEmpty);

      // force == true with 200 bytes -> writes file and persists customAvatarPath.
      nextHttpResponder = (_) async => _bytesResponse(Uint8List.fromList([1, 2, 3, 4]));
      await ChatInterface.getIcon(chat, force: true);
      expect(chat.customAvatarPath, isNotNull);
      final savedFile = File(chat.customAvatarPath!);
      expect(savedFile.existsSync(), isTrue);
      expect(savedFile.readAsBytesSync(), [1, 2, 3, 4]);
      expect((await ChatRepo.findByGuid(chat.guid))!.customAvatarPath, savedFile.path);

      // 404/empty response -> deletes existing file and clears customAvatarPath.
      nextHttpResponder = (_) async => _bytesResponse(Uint8List(0), statusCode: 404);
      await ChatInterface.getIcon(chat, force: true);
      expect(chat.customAvatarPath, isNull);
      expect(savedFile.existsSync(), isFalse);
      expect((await ChatRepo.findByGuid(chat.guid))!.customAvatarPath, isNull);
    });
  });

  // ── 2. SendMessageInterface ─────────────────────────────────────────────────
  group('SendMessageInterface', () {
    test('routes all 6 outgoing methods to GlobalIsolate when on main isolate with expected payloads', () async {
      fakeIsolate.onSend = (type, input) async => {'status': 200, 'routed': type.name};

      final textRes = await SendMessageInterface.sendTextMessage(
        chatGuid: 'c-1',
        tempGuid: 't-1',
        message: 'hi',
        method: 'private-api',
        effectId: 'slam',
        subject: 'subj',
        selectedMessageGuid: 'reply-1',
        partIndex: 2,
        ddScan: true,
      );
      expect(textRes['routed'], IsolateRequestType.sendTextMessage.name);
      expect(fakeIsolate.sentRequests.last.input, {
        'chatGuid': 'c-1',
        'tempGuid': 't-1',
        'message': 'hi',
        'method': 'private-api',
        'effectId': 'slam',
        'subject': 'subj',
        'selectedMessageGuid': 'reply-1',
        'partIndex': 2,
        'ddScan': true,
      });

      final tapRes = await SendMessageInterface.sendTapback(
        chatGuid: 'c-1',
        selectedMessageText: 'hi',
        selectedMessageGuid: 'm-1',
        reaction: 'emoji',
        partIndex: 0,
        emoji: '🔥',
      );
      expect(tapRes['routed'], IsolateRequestType.sendTapback.name);
      expect(fakeIsolate.sentRequests.last.input['emoji'], '🔥');

      final mpRes = await SendMessageInterface.sendMultipartMessage(
        chatGuid: 'c-1',
        tempGuid: 't-2',
        parts: [
          {'text': 'part0', 'partIndex': 0},
        ],
        ddScan: false,
      );
      expect(mpRes['routed'], IsolateRequestType.sendMultipartMessage.name);
      expect(fakeIsolate.sentRequests.last.input['parts'], hasLength(1));

      final multiAttRes = await SendMessageInterface.sendMultiAttachmentMessage(
        chatGuid: 'c-1',
        tempGuid: 't-3',
        files: [
          {'guid': 'a-1', 'path': '/tmp/x.png', 'name': 'x.png'},
        ],
      );
      expect(multiAttRes['routed'], IsolateRequestType.sendMultiAttachmentMessage.name);
      expect(fakeIsolate.sentRequests.last.input['files'], hasLength(1));

      final appRes = await SendMessageInterface.sendAppMessage(
        chatGuid: 'c-1',
        tempGuid: 't-4',
        balloonBundleId: 'com.example.balloon',
        url: 'https://example.com',
      );
      expect(appRes['routed'], IsolateRequestType.sendAppMessage.name);
      expect(fakeIsolate.sentRequests.last.input['liveLayout'], isFalse);

      final attRes = await SendMessageInterface.sendAttachmentMessage(
        chatGuid: 'c-1',
        tempGuid: 't-5',
        fileBytes: Uint8List.fromList([1, 2, 3]),
        fileName: 'a.bin',
        fileSize: 3,
        chunked: true,
      );
      expect(attRes['routed'], IsolateRequestType.sendAttachmentMessage.name);
      expect(fakeIsolate.sentRequests.last.input['isAudioMessage'], isFalse);
      expect(fakeIsolate.sentRequests.last.input['chunked'], isTrue);
      expect(httpAdapter.requests, isEmpty);
    });

    test('executes SendMessageActions directly when running inside an isolate', () async {
      isIsolateOverride = true;

      final res = await SendMessageInterface.sendTextMessage(
        chatGuid: 'iMessage;-;+1555',
        tempGuid: 'temp-inline',
        message: 'Direct isolate send',
      );
      expect(res['data']['guid'], 'server-ok-1');
      expect(fakeIsolate.sentRequests, isEmpty);
      expect(httpAdapter.requests.single.path, endsWith('/api/v1/message/text'));

      await SendMessageInterface.sendTapback(
        chatGuid: 'iMessage;-;+1555',
        selectedMessageText: 'Direct isolate send',
        selectedMessageGuid: 'server-ok-1',
        reaction: 'love',
      );
      expect(httpAdapter.requests.last.path, endsWith('/api/v1/message/react'));

      await SendMessageInterface.sendMultipartMessage(
        chatGuid: 'iMessage;-;+1555',
        tempGuid: 'temp-mp-inline',
        parts: [
          {'text': 'hello', 'partIndex': 0},
        ],
      );
      expect(httpAdapter.requests.last.path, endsWith('/api/v1/message/multipart'));

      await SendMessageInterface.sendAppMessage(
        chatGuid: 'iMessage;-;+1555',
        tempGuid: 'temp-app-inline',
        balloonBundleId: 'com.example.app',
        url: 'data:test',
      );
      expect(httpAdapter.requests.last.path, endsWith('/api/v2/message/app'));

      await SendMessageInterface.sendAttachmentMessage(
        chatGuid: 'iMessage;-;+1555',
        tempGuid: 'temp-att-inline',
        fileBytes: Uint8List.fromList([7, 8, 9]),
        fileName: 'hello.txt',
        fileSize: 3,
      );
      expect(httpAdapter.requests.last.path, endsWith('/api/v1/message/attachment'));
      expect(fakeIsolate.sentRequests, isEmpty);
    });
  });

  // ── 3. AttachmentInterface ──────────────────────────────────────────────────
  group('AttachmentInterface', () {
    test('saveAttachmentAsync links message, hydrates optionally, and adopts rekeyed GUID + file move', () async {
      final msg = await MessageRepo.upsertMessage(Message(guid: 'att-parent-msg', text: 'Pic'));

      // Seed an existing row & directory under the old GUID to test rekey adoption.
      await AttachmentRepo.upsertAttachment(
        Attachment(guid: 'old-rekey-guid', transferName: 'photo.jpg', mimeType: 'image/jpeg', messageId: msg.id),
      );
      final oldDir = Directory(p.join(filesystemSvc.attachmentsPath, 'old-rekey-guid'))..createSync(recursive: true);
      File(p.join(oldDir.path, 'photo.jpg')).writeAsBytesSync([1, 2, 3]);

      final saved = await AttachmentInterface.saveAttachmentAsync(
        attachmentData: {
          'guid': 'new-rekey-guid',
          'originalGuid': 'old-rekey-guid',
          'transferName': 'photo.jpg',
          'mimeType': 'image/jpeg',
        },
        messageData: {'id': msg.id, 'guid': msg.guid},
        hydrateMessage: true,
      );
      expect(saved.guid, 'new-rekey-guid');
      expect(saved.messageId, msg.id);
      expect(saved.message?.guid, 'att-parent-msg');
      expect(oldDir.existsSync(), isFalse);
      expect(File(p.join(filesystemSvc.attachmentsPath, 'new-rekey-guid', 'photo.jpg')).existsSync(), isTrue);

      // hydrateMessage: false leaves saved.message null.
      final unhydrated = await AttachmentInterface.saveAttachmentAsync(
        attachmentData: {'guid': 'att-no-hydrate', 'transferName': 'a.txt'},
        messageData: {'id': msg.id, 'guid': msg.guid},
        hydrateMessage: false,
      );
      expect(unhydrated.messageId, msg.id);
      expect(unhydrated.message, isNull);
    });

    test('bulkSaveAttachmentsAsync, findOneAttachmentAsync, findAttachmentsAsync, deleteAttachmentAsync', () async {
      final msg1 = await MessageRepo.upsertMessage(Message(guid: 'bulk-m-1', text: 'One'));
      final msg2 = await MessageRepo.upsertMessage(Message(guid: 'bulk-m-2', text: 'Two'));

      // Empty map is a safe no-op.
      await AttachmentInterface.bulkSaveAttachmentsAsync(mapData: const {});

      await AttachmentInterface.bulkSaveAttachmentsAsync(
        mapData: {
          {'id': msg1.id, 'guid': msg1.guid}: [
            {'guid': 'bulk-a-1', 'transferName': 'one.png', 'mimeType': 'image/png'},
            {'guid': 'bulk-a-2', 'transferName': 'two.pdf', 'mimeType': 'application/pdf'},
          ],
          {'id': msg2.id, 'guid': msg2.guid}: [
            {'guid': 'bulk-a-3', 'transferName': 'three.png', 'mimeType': 'image/png'},
          ],
        },
      );

      // findOneAttachmentAsync: missing, hydrated, unhydrated.
      expect(await AttachmentInterface.findOneAttachmentAsync(guid: 'missing'), isNull);
      final foundHydrated = await AttachmentInterface.findOneAttachmentAsync(guid: 'bulk-a-1', hydrateMessage: true);
      expect(foundHydrated?.message?.guid, 'bulk-m-1');
      final foundRaw = await AttachmentInterface.findOneAttachmentAsync(guid: 'bulk-a-1', hydrateMessage: false);
      expect(foundRaw?.message, isNull);

      // findAttachmentsAsync with descriptor filters and batch-hydrates messages.
      final pngs = await AttachmentInterface.findAttachmentsAsync(
        queryDescriptor: AttachmentQueryDescriptor(
          conditions: [
            AttachmentQueryCondition(
              field: AttachmentQueryField.mimeType,
              operator: AttachmentQueryOperator.equals,
              value: 'image/png',
            ),
          ],
        ),
        hydrateMessage: true,
      );
      expect(pngs.map((a) => a.guid).toSet(), {'bulk-a-1', 'bulk-a-3'});
      expect(pngs.every((a) => a.message != null), isTrue);

      // deleteAttachmentAsync removes row.
      await AttachmentInterface.deleteAttachmentAsync(guid: 'bulk-a-2');
      expect(await AttachmentInterface.findOneAttachmentAsync(guid: 'bulk-a-2'), isNull);
    });

    test('replaceAttachmentAsync and replaceAttachmentWithDiskRename handle renames, .part exclusion, and missing oldGuid', () async {
      final msg = await MessageRepo.upsertMessage(Message(guid: 'rep-m-1', text: 'Replace me'));
      await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'temp-att-1',
          messageId: msg.id,
          transferName: 'old_name.jpg',
          mimeType: 'image/jpeg',
          width: 640,
          height: 480,
          metadata: {'k': 'v'},
          isDownloaded: true,
        ),
      );

      // Missing oldGuid throws on both methods.
      await expectLater(
        AttachmentInterface.replaceAttachmentAsync(oldGuid: 'missing', newAttachmentData: {'guid': 'x'}),
        throwsException,
      );
      await expectLater(
        AttachmentInterface.replaceAttachmentWithDiskRename('missing', Attachment(guid: 'x')),
        throwsException,
      );

      // Seed disk directory with both a `.part` file and the real file.
      final tempDirAtt = Directory(p.join(filesystemSvc.attachmentsPath, 'temp-att-1'))..createSync(recursive: true);
      File(p.join(tempDirAtt.path, 'inprogress.part')).writeAsBytesSync([0]);
      File(p.join(tempDirAtt.path, 'old_name.jpg')).writeAsBytesSync([9, 8, 7]);

      final replacement = Attachment(guid: 'real-att-1', transferName: 'final_name.jpg', mimeType: 'image/jpeg');
      final renamed = await AttachmentInterface.replaceAttachmentWithDiskRename('temp-att-1', replacement);
      expect(renamed.guid, 'real-att-1');
      expect(renamed.id, isNotNull);
      expect(renamed.width, 640);
      expect(renamed.height, 480);
      expect(renamed.metadata, {'k': 'v'});
      expect(renamed.isDownloaded, isTrue);

      final newDir = Directory(p.join(filesystemSvc.attachmentsPath, 'real-att-1'));
      expect(tempDirAtt.existsSync(), isFalse);
      expect(newDir.existsSync(), isTrue);
      expect(File(p.join(newDir.path, 'final_name.jpg')).existsSync(), isTrue);
      expect(File(p.join(newDir.path, 'inprogress.part')).existsSync(), isTrue);

      // replaceAttachmentAsync updates DB and hydrates message.
      final replacedAgain = await AttachmentInterface.replaceAttachmentAsync(
        oldGuid: 'real-att-1',
        newAttachmentData: {'guid': 'real-att-2', 'transferName': 'v2.jpg', 'mimeType': 'image/jpeg'},
        hydrateMessage: true,
      );
      expect(replacedAgain.guid, 'real-att-2');
      expect(replacedAgain.message?.guid, 'rep-m-1');
    });
  });

  // ── 4. ContactV2Interface ───────────────────────────────────────────────────
  group('ContactV2Interface', () {
    test('routes sync/account/avatar/upload through GlobalIsolate with account filter and isV2Server', () async {
      // Partial account filter (only name set, type null) -> omitted.
      settingsSvc.settings.contactSyncAccountName.value = 'user@gmail.com';
      settingsSvc.settings.contactSyncAccountType.value = null;

      fakeIsolate.onSend = (type, input) async {
        return switch (type) {
          IsolateRequestType.syncContactsToHandles => <int>[1, 2],
          IsolateRequestType.syncContactsToHandlesWithStats => {'affectedHandleIds': [1], 'matchedCount': 1},
          IsolateRequestType.getAccountContactCounts => <dynamic>[
            {'accountName': 'user@gmail.com', 'count': 42},
          ],
          IsolateRequestType.getContactAvatar => Uint8List.fromList([5, 6]),
          IsolateRequestType.uploadContactsV2 => null,
          _ => null,
        };
      };

      expect(await ContactV2Interface.syncContactsToHandles(), [1, 2]);
      expect(fakeIsolate.sentRequests.last.input, {'isV2Server': true});

      // Both accountName and accountType set -> both included.
      settingsSvc.settings.contactSyncAccountType.value = 'com.google';
      final stats = await ContactV2Interface.syncContactsToHandlesWithStats();
      expect(stats['matchedCount'], 1);
      expect(fakeIsolate.sentRequests.last.input, {
        'accountName': 'user@gmail.com',
        'accountType': 'com.google',
        'isV2Server': true,
      });

      final accounts = await ContactV2Interface.getAccountContactCounts();
      expect(accounts, [
        {'accountName': 'user@gmail.com', 'count': 42},
      ]);

      final avatar = await ContactV2Interface.getContactAvatar(nativeContactId: 'c-1');
      expect(avatar, Uint8List.fromList([5, 6]));

      await ContactV2Interface.uploadContacts(
        [
          {'displayName': 'Alice'},
        ],
        deviceId: 'dev-1',
      );
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.uploadContactsV2);
      expect(fakeIsolate.sentRequests.last.input['deviceId'], 'dev-1');
      expect(fakeIsolate.sentRequests.last.input['isV2Server'], isTrue);
    });

    test('direct DB queries deduplicate shared contacts across handles and handle empty inputs', () async {
      expect(await ContactV2Interface.getContactsForHandles(handleIds: const []), isEmpty);

      final h1 = await HandleRepo.upsertHandle(Handle(address: '+15551110001', service: 'iMessage'));
      final h2 = await HandleRepo.upsertHandle(Handle(address: 'alice@example.com', service: 'iMessage'));

      final alice = await ContactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'native-alice',
          displayName: 'Alice',
          addresses: ['+15551110001', 'alice@example.com'],
        ),
      );
      await ContactRepo.replaceHandleLinks(alice.id, [h1.id!, h2.id!]);

      expect(await ContactV2Interface.getStoredContactIds(), ['native-alice']);
      expect((await ContactV2Interface.findOneContact(nativeContactId: 'native-alice'))?.displayName, 'Alice');
      expect((await ContactV2Interface.getContactByAddress(address: '+15551110001'))?.nativeContactId, 'native-alice');
      expect((await ContactV2Interface.getAllContacts()).map((c) => c.nativeContactId), ['native-alice']);

      // Both handles link to Alice -> deduplicated to a single ContactV2 entry.
      final byHandles = await ContactV2Interface.getContactsForHandles(handleIds: [h1.id!, h2.id!]);
      expect(byHandles, hasLength(1));
      expect(byHandles.single.nativeContactId, 'native-alice');
    });

    test('inline isolate mode reads local avatar file directly via ContactV2Actions', () async {
      isIsolateOverride = true;
      final avatarsDir = Directory(filesystemSvc.contactAvatarsPath)..createSync(recursive: true);
      File(p.join(avatarsDir.path, 'native-avatar.jpg')).writeAsBytesSync([11, 22, 33]);

      final bytes = await ContactV2Interface.getContactAvatar(nativeContactId: 'native-avatar');
      expect(bytes, Uint8List.fromList([11, 22, 33]));
      expect(fakeIsolate.sentRequests, isEmpty);
    });
  });

  // ── 5. MessageInterface ─────────────────────────────────────────────────────
  group('MessageInterface', () {
    test('saveMessageAsync, findOneAsync, replaceMessage, softDeleteMessage, deleteMessage, getMessages', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555888'));
      final now = DateTime.now().toUtc();

      // Empty DB -> getMessages returns empty list.
      expect(await MessageInterface.getMessages(), isEmpty);

      final saved = await MessageInterface.saveMessageAsync(
        messageData: {
          'guid': 'temp-msg-1',
          'text': 'Original',
          'isFromMe': true,
          'isBookmarked': true,
          'dateCreated': now.millisecondsSinceEpoch,
        },
        chatData: {'guid': chat.guid},
        updateIsBookmarked: true,
      );
      expect(saved, isNotNull);
      expect(saved!.isBookmarked, isTrue);
      expect(saved.chatId, chat.id);

      // updateIsBookmarked: false preserves existing bookmark true even if payload says false.
      final preserved = await MessageInterface.saveMessageAsync(
        messageData: {
          'guid': 'temp-msg-1',
          'text': 'Updated text',
          'isFromMe': true,
          'isBookmarked': false,
          'dateCreated': now.millisecondsSinceEpoch,
        },
        updateIsBookmarked: false,
      );
      expect(preserved!.isBookmarked, isTrue);
      expect(preserved.text, 'Updated text');

      // getMessages returns recent message.
      expect((await MessageInterface.getMessages()).map((m) => m?.guid), ['temp-msg-1']);

      // replaceMessage swaps tempGuid -> realGuid; missing oldGuid throws.
      await expectLater(
        MessageInterface.replaceMessage(oldGuid: 'no-such-guid', newMessage: Message(guid: 'x')),
        throwsException,
      );
      final replaced = await MessageInterface.replaceMessage(
        oldGuid: 'temp-msg-1',
        newMessage: Message(guid: 'real-msg-1', text: 'Server text', isDelivered: true),
      );
      expect(replaced.guid, 'real-msg-1');
      expect(await MessageInterface.findOneAsync(guid: 'temp-msg-1'), isNull);
      expect((await MessageInterface.findOneAsync(guid: 'real-msg-1'))?.text, 'Server text');

      // findOneAsync by associatedMessageGuid locates reaction; null args returns null.
      expect(await MessageInterface.findOneAsync(), isNull);
      await MessageRepo.upsertMessage(
        Message(
          guid: 'react-msg-1',
          chatId: chat.id,
          associatedMessageGuid: 'real-msg-1',
          associatedMessagePart: 0,
          associatedMessageType: 'love',
          dateCreated: now,
        ),
      );
      final foundReact = await MessageInterface.findOneAsync(associatedMessageGuid: 'real-msg-1');
      expect(foundReact?.guid, 'react-msg-1');

      // softDeleteMessage and deleteMessage.
      await MessageInterface.softDeleteMessage(guid: 'real-msg-1');
      expect((await MessageRepo.findByGuid('real-msg-1'))?.dateDeleted, isNotNull);

      await MessageInterface.deleteMessage(guid: 'real-msg-1');
      expect(await MessageRepo.findByGuid('real-msg-1'), isNull);
    });

    test('fetchAssociatedMessagesAsync, relinkMessagesToHandle, and loadPollThread', () async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555999'));
      final handle = await HandleRepo.upsertHandle(Handle(address: '+1555999', service: 'iMessage', originalROWID: 77));
      final now = DateTime.utc(2026, 5, 1, 12, 0);

      final origin = await MessageRepo.upsertMessage(
        Message(guid: 'origin-1', originalROWID: 1, chatId: chat.id, text: 'Root', dateCreated: now),
      );
      final target = await MessageRepo.upsertMessage(
        Message(
          guid: 'reply-1',
          originalROWID: 2,
          chatId: chat.id,
          handleId: 77,
          isFromMe: false,
          text: 'Reply',
          dateCreated: now,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'from-me-77',
          originalROWID: 3,
          chatId: chat.id,
          handleId: 77,
          isFromMe: true,
          text: 'Outgoing',
          dateCreated: now,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'react-on-reply',
          originalROWID: 4,
          chatId: chat.id,
          associatedMessageGuid: 'reply-1',
          associatedMessagePart: 0,
          associatedMessageType: 'like',
          dateCreated: now,
        ),
      );

      final assoc = await MessageInterface.fetchAssociatedMessagesAsync(
        messageGuid: target.guid!,
        messageId: target.id,
        threadOriginatorGuid: origin.guid,
      );
      final assocList = (assoc['associatedMessages'] as List).cast<Map<String, dynamic>>();
      expect(assocList.map((m) => m['guid']).toList(), ['origin-1', 'react-on-reply']);

      // relinkMessagesToHandle updates incoming message matching server ROWID 77, skips outgoing.
      final relinkedCount = await MessageInterface.relinkMessagesToHandle(handleId: 77, localHandleId: handle.id!);
      expect(relinkedCount, 1);
      expect((await MessageRepo.findByGuid('reply-1'))!.handleFk, handle.id);
      expect((await MessageRepo.findByGuid('from-me-77'))!.handleFk, isNull);

      // loadPollThread loads poll root, updated state, and votes on later states (excluding deleted).
      const pollBundle = AppSessionTypes.pollsBalloonBundleId;
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-root',
          chatId: chat.id,
          balloonBundleId: pollBundle,
          dateCreated: now,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-state-2',
          chatId: chat.id,
          balloonBundleId: pollBundle,
          threadOriginatorGuid: 'poll-root',
          associatedMessageGuid: 'poll-root',
          associatedMessageType: '2',
          dateCreated: now.add(const Duration(seconds: 5)),
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-vote-1',
          chatId: chat.id,
          balloonBundleId: pollBundle,
          associatedMessageGuid: 'poll-state-2',
          associatedMessageType: '4000',
          dateCreated: now.add(const Duration(seconds: 10)),
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-vote-deleted',
          chatId: chat.id,
          balloonBundleId: pollBundle,
          associatedMessageGuid: 'poll-state-2',
          associatedMessageType: '4000',
          dateDeleted: now,
          dateCreated: now.add(const Duration(seconds: 11)),
        ),
      );

      final pollThread = await MessageInterface.loadPollThread(rootGuid: 'poll-root');
      expect(pollThread.map((m) => m.guid).toSet(), {'poll-root', 'poll-state-2', 'poll-vote-1'});
    });
  });

  // ── 6. PrefsInterface ───────────────────────────────────────────────────────
  group('PrefsInterface', () {
    test('reply-to-message state routes through GlobalIsolate on main and executes inline inside isolate', () async {
      fakeIsolate.onSend = (type, input) async {
        if (type == IsolateRequestType.loadReplyToMessageState) {
          return {'messageGuid': 'iso-m', 'messagePart': 1};
        }
        return null;
      };

      await PrefsInterface.saveReplyToMessageState('chat-1', 'msg-1', 2);
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.saveReplyToMessageState);
      expect(fakeIsolate.sentRequests.last.input, {'chatGuid': 'chat-1', 'messageGuid': 'msg-1', 'messagePart': 2});

      final fromIso = await PrefsInterface.loadReplyToMessageState('chat-1');
      expect(fromIso, {'messageGuid': 'iso-m', 'messagePart': 1});

      await PrefsInterface.clearAllReplyToMessageStates();
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.clearAllReplyToMessageStates);

      // Inside isolate -> round-trips directly through PrefsActions / SharedPreferencesService.
      isIsolateOverride = true;
      await PrefsInterface.saveReplyToMessageState('chat-inline', 'msg-inline', 3);
      expect(await PrefsInterface.loadReplyToMessageState('chat-inline'), {
        'messageGuid': 'msg-inline',
        'messagePart': 3,
      });
      await PrefsInterface.clearAllReplyToMessageStates();
      expect(await PrefsInterface.loadReplyToMessageState('chat-inline'), isNull);
    });

    test('syncAllSettings and syncSettings short-circuit on Web, route to GlobalIsolate on main, and emit in isolate', () async {
      // Web short-circuits completely.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await PrefsInterface.syncAllSettings(settings: {'showDeliveryTimestamps': true});
      await PrefsInterface.syncSettings({'showDeliveryTimestamps': true});
      expect(fakeIsolate.sentRequests, isEmpty);

      // Native main isolate -> dispatches to GlobalIsolate.
      setCapabilitiesForTesting(PlatformCapabilities.android());
      await PrefsInterface.syncAllSettings(settings: {'serverAddress': 'https://a.example'});
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.syncAllSettings);
      expect(fakeIsolate.sentRequests.last.input, {
        'settings': {'serverAddress': 'https://a.example'},
      });

      await PrefsInterface.syncSettings({'colorfulAvatars': true});
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.syncSettings);
      expect(fakeIsolate.sentRequests.last.input, {'colorfulAvatars': true});

      // Native inside isolate -> updates SettingsSvc directly & emits settingsChanged.
      isIsolateOverride = true;
      final receivePort = ReceivePort();
      addTearDown(receivePort.close);
      IsolateEventEmitter.setSendPort(receivePort.sendPort);

      final emitted = <Map<String, dynamic>>[];
      final sub = receivePort.listen((msg) {
        if (msg is Map) emitted.add(Map<String, dynamic>.from(msg));
      });
      addTearDown(sub.cancel);

      final map = SettingsSvc.settings.toMap()..['colorfulAvatars'] = true;
      await PrefsInterface.syncAllSettings(settings: map);
      expect(SettingsSvc.settings.colorfulAvatars.value, isTrue);

      await PrefsInterface.syncSettings({'colorfulAvatars': false});
      expect(SettingsSvc.settings.colorfulAvatars.value, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        emitted.any(
          (e) =>
              e['event'] == IsolateEvent.settingsChanged.name &&
              (e['data'] as Map)['colorfulAvatars'] == false,
        ),
        isTrue,
      );
    });

    test('listenForIsolateSettings updates local settings and only broadcasts to running GlobalIsolate when from another isolate', () async {
      final secondaryIsolate = _FakeGlobalIsolate();

      // Listening on GlobalIsolate itself updates Settings but does NOT echo broadcast back.
      PrefsInterface.listenForIsolateSettings(fakeIsolate);
      fakeIsolate.runningOverride = true;
      fakeIsolate.fireEvent(IsolateEvent.settingsChanged, {'colorfulAvatars': true});
      expect(SettingsSvc.settings.colorfulAvatars.value, isTrue);
      expect(fakeIsolate.broadcasts, isEmpty);

      // Listening on a different isolate broadcasts when global is running.
      PrefsInterface.listenForIsolateSettings(secondaryIsolate);
      secondaryIsolate.fireEvent(IsolateEvent.settingsChanged, {'colorfulAvatars': false});
      expect(SettingsSvc.settings.colorfulAvatars.value, isFalse);
      expect(fakeIsolate.broadcasts, hasLength(1));
      expect(fakeIsolate.broadcasts.single.type, IsolateRequestType.syncSettings);
      expect(fakeIsolate.broadcasts.single.data, {'colorfulAvatars': false});

      // Does not broadcast if GlobalIsolate is stopped.
      fakeIsolate.runningOverride = false;
      secondaryIsolate.fireEvent(IsolateEvent.settingsChanged, {'colorfulAvatars': true});
      expect(SettingsSvc.settings.colorfulAvatars.value, isTrue);
      expect(fakeIsolate.broadcasts, hasLength(1));
    });
  });

  // ── 7. StorageInterface ─────────────────────────────────────────────────────
  group('StorageInterface', () {
    test('analyze and deleteAttachments route via GlobalIsolate with 10m timeout and perform main-thread cleanup', () async {
      final purgedEvents = <Map<String, dynamic>>[];
      final sub = eventDispatcher.stream.listen((event) {
        if (event.type == 'storage-attachments-purged') {
          purgedEvents.add(Map<String, dynamic>.from(event.data as Map));
        }
      });
      addTearDown(sub.cancel);

      fakeIsolate.onSend = (type, input) async {
        if (type == IsolateRequestType.analyzeStorage) {
          return StorageAnalysisResult(
            segments: const [],
            chatGuid: 'chat-a',
            ageFilter: StorageAgeFilter.month1,
            computedAt: DateTime.utc(2026, 6, 1),
            globalScanValid: false,
          ).toMap();
        }
        return {
          'bytesFreed': 1024,
          'filesDeleted': 2,
          'attachmentsReset': 1,
          'guids': ['purged-att-1'],
        };
      };

      final analysis = await StorageInterface.analyze(
        chatGuid: 'chat-a',
        ageFilter: StorageAgeFilter.month1,
        runId: 'run-42',
      );
      expect(analysis.chatGuid, 'chat-a');
      expect(analysis.ageFilter, StorageAgeFilter.month1);
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.analyzeStorage);
      expect(fakeIsolate.sentRequests.last.customTimeout, const Duration(minutes: 10));
      expect(fakeIsolate.sentRequests.last.input['attachmentsPath'], filesystemSvc.attachmentsPath);
      expect(fakeIsolate.sentRequests.last.input['urlPreviewsPath'], filesystemSvc.urlPreviewsPath);

      final deleted = await StorageInterface.deleteAttachments(
        chatGuid: 'chat-a',
        ageFilter: StorageAgeFilter.month1,
        segments: {StorageSegmentType.photos},
      );
      expect(deleted.bytesFreed, 1024);
      expect(deleted.filesDeleted, 2);
      expect(deleted.attachmentsReset, 1);
      expect(fakeIsolate.sentRequests.last.type, IsolateRequestType.deleteStorageAttachments);
      expect(fakeIsolate.sentRequests.last.customTimeout, const Duration(minutes: 10));
      expect(imageCache.currentSize, 0);

      await Future<void>.delayed(Duration.zero);
      expect(purgedEvents, [
        {
          'guids': ['purged-att-1'],
        },
      ]);
    });

    test('analyze and deleteAttachments execute inline inside isolate against real files and Drift rows', () async {
      isIsolateOverride = true;

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+1555012'));
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'st-m-1', chatId: chat.id, dateCreated: DateTime.utc(2025, 1, 1)),
      );
      await AttachmentRepo.upsertAttachment(
        Attachment(
          guid: 'st-photo-1',
          messageId: msg.id,
          transferName: 'sunset.jpg',
          mimeType: 'image/jpeg',
          isDownloaded: true,
        ),
      );

      // Seed an attachment folder (original + derived thumbnail), an orphan folder, and a URL preview file.
      final photoDir = Directory(p.join(filesystemSvc.attachmentsPath, 'st-photo-1'))..createSync(recursive: true);
      File(p.join(photoDir.path, 'sunset.jpg')).writeAsBytesSync(List<int>.filled(200, 1));
      File(p.join(photoDir.path, 'sunset.jpg.thumbnail')).writeAsBytesSync(List<int>.filled(50, 2));

      final orphanDir = Directory(p.join(filesystemSvc.attachmentsPath, 'orphan-guid'))..createSync(recursive: true);
      File(p.join(orphanDir.path, 'stale.bin')).writeAsBytesSync(List<int>.filled(80, 3));

      final previewsDir = Directory(filesystemSvc.urlPreviewsPath)..createSync(recursive: true);
      File(p.join(previewsDir.path, 'preview_hash')).writeAsBytesSync(List<int>.filled(40, 4));

      final analysis = await StorageInterface.analyze(ageFilter: StorageAgeFilter.all, runId: 'run-inline');
      expect(analysis.globalScanValid, isTrue);
      final byType = {for (final s in analysis.segments) s.type: s};
      expect(byType[StorageSegmentType.photos]?.bytes, 200);
      expect(byType[StorageSegmentType.thumbnailsAndConversions]?.bytes, 50);
      expect(byType[StorageSegmentType.orphaned]?.bytes, 80);
      expect(byType[StorageSegmentType.urlPreviews]?.bytes, 40);

      // Delete photos + orphans + urlPreviews; verify files deleted and DB row reset.
      final purgedEvents = <Map<String, dynamic>>[];
      final sub = eventDispatcher.stream.listen((event) {
        if (event.type == 'storage-attachments-purged') {
          purgedEvents.add(Map<String, dynamic>.from(event.data as Map));
        }
      });
      addTearDown(sub.cancel);

      final result = await StorageInterface.deleteAttachments(
        ageFilter: StorageAgeFilter.all,
        segments: {
          StorageSegmentType.photos,
          StorageSegmentType.orphaned,
          StorageSegmentType.urlPreviews,
        },
      );
      expect(result.bytesFreed, 200 + 50 + 80 + 40);
      expect(result.attachmentsReset, 1);
      expect(photoDir.existsSync(), isFalse);
      expect(orphanDir.existsSync(), isFalse);
      expect(File(p.join(previewsDir.path, 'preview_hash')).existsSync(), isFalse);
      expect((await AttachmentRepo.findByGuid('st-photo-1'))!.isDownloaded, isFalse);

      await Future<void>.delayed(Duration.zero);
      expect(purgedEvents, [
        {
          'guids': ['st-photo-1'],
        },
      ]);
      expect(fakeIsolate.sentRequests, isEmpty);
    });
  });
}
