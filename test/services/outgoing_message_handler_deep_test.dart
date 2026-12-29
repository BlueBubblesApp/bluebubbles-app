import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/poll.dart';
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/models/sticker_placement.dart';
import 'package:bluebubbles/services/backend/sync/send_later_reconciler.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/send_data.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide FormData, Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../helpers/mock_bluebubbles_server.dart';

class _SilentLogger extends BaseLogger {
  @override
  void debug(dynamic message, {Object? error, StackTrace? trace, String? tag}) {}
  @override
  void info(dynamic message, {Object? error, StackTrace? trace, String? tag}) {}
  @override
  void warn(dynamic message, {Object? error, StackTrace? trace, String? tag}) {}
  @override
  void error(dynamic message, {Object? error, StackTrace? trace, String? tag}) {}
}

class _EventDispatchingGlobalIsolate extends InProcessGlobalIsolate {
  final Map<IsolateEvent, List<void Function(dynamic)>> _testListeners = {};

  @override
  void addEventListener(IsolateEvent event, void Function(dynamic) listener) {
    _testListeners.putIfAbsent(event, () => []).add(listener);
  }

  @override
  void removeEventListener(IsolateEvent event, void Function(dynamic) listener) {
    _testListeners[event]?.remove(listener);
  }

  void dispatchEvent(IsolateEvent event, dynamic data) {
    final listeners = List<void Function(dynamic)>.from(_testListeners[event] ?? const []);
    for (final l in listeners) {
      l(data);
    }
  }
}

class _SpyNotificationsService extends NotificationsService {
  final List<String> failedToSendChatGuids = [];
  final List<int> clearedFailedToSendChatIds = [];

  @override
  Future<void> tryCreateNewMessageNotification(Message message, Chat chat) async {}

  @override
  Future<void> createNotification(Chat chat, Message message, {bool notify = true}) async {}

  @override
  Future<void> createFailedToSend(Chat chat, {bool scheduled = false}) async {
    failedToSendChatGuids.add(chat.guid);
  }

  @override
  Future<void> clearFailedToSend(int id) async {
    clearedFailedToSendChatIds.add(id);
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

/// Extracts fields from a Dio [FormData] request body as a flat `Map<String, String>`.
Map<String, String> _formFields(RecordedRequest req) {
  final form = req.data as FormData;
  return {for (final entry in form.fields) entry.key: entry.value};
}

/// Extracts uploaded file names from a Dio [FormData] request body.
List<String?> _formFileNames(RecordedRequest req) {
  final form = req.data as FormData;
  return form.files.map((e) => e.value.filename).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late MockBlueBubblesServer server;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HttpService httpSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;
  late _SpyNotificationsService spyNotifSvc;
  late IncomingMessageHandler incomingHandler;
  late OutgoingMessageHandler outgoingHandler;
  late _EventDispatchingGlobalIsolate fakeIsolate;
  late Map<String, dynamic> baseServerInfoData;

  const chatAGuid = 'iMessage;-;alice@example.com';
  const chatBGuid = 'iMessage;-;bob@example.com';

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    tempDir = await Directory.systemTemp.createTemp('bb_outgoing_deep_');

    setCapabilitiesForTesting(PlatformCapabilities.web());
    GetIt.I.registerSingleton<BaseLogger>(_SilentLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.privateAPISend.value = true;
    settingsSvc.settings.privateAPIAttachmentSend.value = true;
    settingsSvc.settings.cancelQueuedMessages.value = false;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    spyNotifSvc = _SpyNotificationsService();
    GetIt.I.registerSingletonAsync<NotificationsService>(() async => spyNotifSvc);
    await GetIt.I.isReady<NotificationsService>();

    fakeIsolate = _EventDispatchingGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    httpSvc = HttpService();
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    server = MockBlueBubblesServer(expectedPassword: 'v2-secret-password');
    server.attachTo(httpSvc, serverAddress: 'https://bb-v2.test.local:1234', password: 'v2-secret-password');

    final infoRes = await httpSvc.server.info();
    baseServerInfoData = Map<String, dynamic>.from(infoRes.data['data'] as Map);
    settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(baseServerInfoData);
    server.clearRequests();

    incomingHandler = IncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(incomingHandler);

    outgoingHandler = OutgoingMessageHandler();
    GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingHandler);

    MessageHandlerSvc = Get.put(ActionHandler());
  });

  tearDown(() async {
    outgoingHandler.dispose();
    incomingHandler.dispose();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    fakeIsolate.close();
    Get.reset();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<({Chat chat, MessagesService msgSvc})> seedActiveChat({
    required String guid,
    String handleAddress = 'alice@example.com',
    int handleRowId = 10,
    bool markActive = true,
  }) async {
    final handle = await HandleRepo.upsertHandle(
      Handle(originalROWID: handleRowId, address: handleAddress, service: 'iMessage', country: 'US'),
    );
    final chat = await ChatRepo.upsertChat(
      Chat(
        guid: guid,
        chatIdentifier: handleAddress,
        style: 45,
        handles: [handle],
        latestMessageDate: DateTime.utc(2026, 1, 1),
      ),
      syncHandles: true,
    );
    await ChatsSvc.init(force: true);
    if (markActive) {
      ChatsSvc.getChatState(guid)?.updateActiveAndAliveInternal(true);
    }
    final msgSvc = ensureMessagesSvc(guid);
    msgSvc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);
    return (chat: chat, msgSvc: msgSvc);
  }

  /// Registers a `/api/v1/message/text` handler that assigns a unique real GUID per send.
  void installUniqueTextSendResponder() {
    var seq = 0;
    server.onExact('POST', '/api/v1/message/text', (req) {
      seq++;
      final body = req.jsonBody!;
      return MockResponse.json({
        'status': 200,
        'message': 'Message sent!',
        'data': MockBlueBubblesServer.buildMessageEventMap(
          guid: 'REAL-TEXT-$seq',
          chatGuid: body['chatGuid'] as String,
          text: body['message'] as String?,
          subject: body['subject'] as String?,
          isFromMe: true,
          tempGuid: body['tempGuid'] as String?,
        ),
      });
    });
  }

  Message makeTextMessage(
    String text, {
    String? subject,
    String? threadOriginatorGuid,
    String? threadOriginatorPart,
    String? expressiveSendStyleId,
    DateTime? dateCreated,
  }) => Message(
    text: text,
    subject: subject,
    threadOriginatorGuid: threadOriginatorGuid,
    threadOriginatorPart: threadOriginatorPart,
    expressiveSendStyleId: expressiveSendStyleId,
    dateCreated: dateCreated ?? DateTime.now(),
    hasAttachments: false,
    isFromMe: true,
    handleId: 0,
  );

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. Per-Chat Queue Serialization, FIFO, Parallelism & Cancellation
  // ═══════════════════════════════════════════════════════════════════════════

  group('Per-chat send queue serialization, FIFO, parallelism & cancellation', () {
    test('rapid sends in the same chat persist optimistically immediately and dispatch strictly FIFO', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      // Gate request #1 so #2 and #3 remain queued behind it
      final gate1 = server.gate('POST', '/api/v1/message/text', once: true);
      final done1 = Completer<void>();
      final done2 = Completer<void>();
      final done3 = Completer<void>();

      final m1 = makeTextMessage('First');
      final m2 = makeTextMessage('Second');
      final m3 = makeTextMessage('Third');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m1, completer: done1));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m2, completer: done2));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m3, completer: done3));

      // All 3 optimistic temp messages must already be in Drift and MessagesService
      expect(await MessageRepo.findByGuid(m1.guid!), isNotNull);
      expect(await MessageRepo.findByGuid(m2.guid!), isNotNull);
      expect(await MessageRepo.findByGuid(m3.guid!), isNotNull);
      expect(seeded.msgSvc.struct.getMessage(m1.guid!), isNotNull);
      expect(seeded.msgSvc.struct.getMessage(m2.guid!), isNotNull);
      expect(seeded.msgSvc.struct.getMessage(m3.guid!), isNotNull);

      final arrived1 = await gate1.arrived;
      expect(arrived1.jsonBody!['message'], 'First');

      // While #1 is in flight, #2 and #3 must NOT have hit the server yet
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.requestsFor('POST', '/api/v1/message/text'), hasLength(1));
      expect(outgoingHandler.pendingChatGuids.contains(chatAGuid), isTrue);
      expect(outgoingHandler.hasPendingMessage(m1.guid!), isFalse); // already dequeued
      expect(outgoingHandler.hasPendingMessage(m2.guid!), isTrue);
      expect(outgoingHandler.hasPendingMessage(m3.guid!), isTrue);

      // Release #1 -> #2 and #3 drain in exact FIFO order
      gate1.releaseWith(
        MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-TEXT-GATE-1',
            chatGuid: chatAGuid,
            text: 'First',
            isFromMe: true,
            tempGuid: m1.guid,
          ),
        }),
      );

      await Future.wait([done1.future, done2.future, done3.future]);
      await outgoingHandler.waitForIdle();

      final sentTexts = server.requestsFor('POST', '/api/v1/message/text').map((r) => r.jsonBody!['message']).toList();
      expect(sentTexts, ['First', 'Second', 'Third']);
      expect(outgoingHandler.pendingChatGuids.contains(chatAGuid), isFalse);
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(3));
    });

    test('parallel sends across different chats do not block each other', () async {
      final chatA = await seedActiveChat(guid: chatAGuid, handleAddress: 'alice@example.com', handleRowId: 10);
      final chatB = await seedActiveChat(guid: chatBGuid, handleAddress: 'bob@example.com', handleRowId: 11);

      // Hold chat A's send while allowing chat B's send to answer immediately
      final chatAGate = Completer<void>();
      final chatAArrived = Completer<void>();
      server.onExact('POST', '/api/v1/message/text', (req) async {
        final body = req.jsonBody!;
        if (body['chatGuid'] == chatAGuid) {
          if (!chatAArrived.isCompleted) chatAArrived.complete();
          await chatAGate.future;
        }
        return MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-${body['chatGuid']}',
            chatGuid: body['chatGuid'] as String,
            text: body['message'] as String?,
            isFromMe: true,
            tempGuid: body['tempGuid'] as String?,
          ),
        });
      });

      final doneA = Completer<void>();
      final doneB = Completer<void>();
      await outgoingHandler.queue(OutgoingMessage(chat: chatA.chat, message: makeTextMessage('Slow A'), completer: doneA));
      await chatAArrived.future;

      // Queue chat B while chat A is blocked
      await outgoingHandler.queue(OutgoingMessage(chat: chatB.chat, message: makeTextMessage('Fast B'), completer: doneB));
      await doneB.future;

      expect(doneB.isCompleted, isTrue);
      expect(doneA.isCompleted, isFalse);
      expect(await MessageRepo.findByGuid('REAL-$chatBGuid'), isNotNull);

      chatAGate.complete();
      await doneA.future;
      expect(await MessageRepo.findByGuid('REAL-$chatAGuid'), isNotNull);
    });

    test('queue moves on to next item after apiTimeout while earlier item keeps awaiting its own outcome', () async {
      settingsSvc.settings.apiTimeout.value = 50;
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      final gate1 = server.gate('POST', '/api/v1/message/text', once: true);
      final done1 = Completer<void>();
      final done2 = Completer<void>();
      final m1 = makeTextMessage('Stuck on iMessage');
      final m2 = makeTextMessage('Sent after move-on');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m1, completer: done1));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m2, completer: done2));

      await gate1.arrived;
      // After apiTimeout (50ms), the queue releases so m2 sends and completes even though m1 is still held!
      await done2.future.timeout(const Duration(seconds: 2));
      expect(done2.isCompleted, isTrue);
      expect(done1.isCompleted, isFalse);

      // Releasing m1 later still settles m1 cleanly
      gate1.releaseWith(
        MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-STUCK-1',
            chatGuid: chatAGuid,
            text: 'Stuck on iMessage',
            isFromMe: true,
            tempGuid: m1.guid,
          ),
        }),
      );
      await done1.future;
      expect(await MessageRepo.findByGuid('REAL-STUCK-1'), isNotNull);
    });

    test('cancelQueuedMessages=true cancels queued items behind a failed send; false lets them proceed', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);

      // Part A: cancelQueuedMessages = true
      settingsSvc.settings.cancelQueuedMessages.value = true;
      final failGate = server.gate('POST', '/api/v1/message/text', once: true);
      final d1 = Completer<void>();
      final d2 = Completer<void>();
      final d3 = Completer<void>();
      final m1 = makeTextMessage('Will fail');
      final m2 = makeTextMessage('Should cancel 1');
      final m3 = makeTextMessage('Should cancel 2');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m1, completer: d1));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m2, completer: d2));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m3, completer: d3));
      await failGate.arrived;

      failGate.releaseWith(MockResponse.json({'status': 500, 'message': 'Boom'}, statusCode: 500));
      await Future.wait([d1.future, d2.future, d3.future]);

      // Only m1 hit the server; m2 & m3 were canceled locally
      expect(server.requestsFor('POST', '/api/v1/message/text'), hasLength(1));
      final failed2 = await MessageRepo.findByGuid(m2.guid!);
      final failed3 = await MessageRepo.findByGuid(m3.guid!);
      expect(failed2?.error, MessageError.BAD_REQUEST.code);
      expect(failed2?.errorMessage, 'Canceled due to previous failure');
      expect(failed3?.error, MessageError.BAD_REQUEST.code);

      // Part B: cancelQueuedMessages = false
      server.clearRequests();
      settingsSvc.settings.cancelQueuedMessages.value = false;
      installUniqueTextSendResponder();
      final failGate2 = server.gate('POST', '/api/v1/message/text', once: true);
      final d4 = Completer<void>();
      final d5 = Completer<void>();
      final m4 = makeTextMessage('Fail 4');
      final m5 = makeTextMessage('Proceed 5');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m4, completer: d4));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m5, completer: d5));
      await failGate2.arrived;
      failGate2.releaseWith(MockResponse.json({'status': 500, 'message': 'Boom'}, statusCode: 500));
      await Future.wait([d4.future, d5.future]);

      expect(server.requestsFor('POST', '/api/v1/message/text'), hasLength(2));
      expect(await MessageRepo.findByGuid('REAL-TEXT-1'), isNotNull);
    });

    test('cancelMessage() cancels only the targeted waiting item; cancelPendingForChat() cancels all waiting items', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      final gate = server.gate('POST', '/api/v1/message/text', once: true);
      final d1 = Completer<void>();
      final d2 = Completer<void>();
      final d3 = Completer<void>();
      final m1 = makeTextMessage('In flight');
      final m2 = makeTextMessage('Cancel just me');
      final m3 = makeTextMessage('Keep me');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m1, completer: d1));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m2, completer: d2));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m3, completer: d3));
      await gate.arrived;

      // Cancelling the already-dispatched m1 is a no-op
      await outgoingHandler.cancelMessage(m1.guid!);
      // Cancelling waiting m2 marks it userCanceled and completes its completer
      await outgoingHandler.cancelMessage(m2.guid!);
      await d2.future;

      final canceledM2 = await MessageRepo.findByGuid(m2.guid!);
      expect(canceledM2?.error, ClientMessageError.userCanceled.code);
      expect(canceledM2?.errorMessage, 'Canceled by user');
      expect(outgoingHandler.hasPendingMessage(m2.guid!), isFalse);
      expect(outgoingHandler.hasPendingMessage(m3.guid!), isTrue);

      // Release m1 -> m3 still sends normally
      gate.release();
      await Future.wait([d1.future, d3.future]);
      expect(server.requestsFor('POST', '/api/v1/message/text').map((r) => r.jsonBody!['message']).toList(), [
        'In flight',
        'Keep me',
      ]);

      // Now test cancelPendingForChat(): leaves in-flight item alone and cancels all queued behind it
      server.clearRequests();
      final gate2 = server.gate('POST', '/api/v1/message/text', once: true);
      final d4 = Completer<void>();
      final d5 = Completer<void>();
      final d6 = Completer<void>();
      final m4 = makeTextMessage('In flight 4');
      final m5 = makeTextMessage('Bulk cancel 5');
      final m6 = makeTextMessage('Bulk cancel 6');

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m4, completer: d4));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m5, completer: d5));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m6, completer: d6));
      await gate2.arrived;

      await outgoingHandler.cancelPendingForChat(chatAGuid);
      await Future.wait([d5.future, d6.future]);
      expect((await MessageRepo.findByGuid(m5.guid!))?.error, ClientMessageError.userCanceled.code);
      expect((await MessageRepo.findByGuid(m6.guid!))?.error, ClientMessageError.userCanceled.code);
      expect(outgoingHandler.pendingChatGuids.contains(chatAGuid), isFalse);

      gate2.release();
      await d4.future;
      expect(server.requestsFor('POST', '/api/v1/message/text'), hasLength(1));
    });

    test('dispose() fails all queued (not-yet-dispatched) items with StateError', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final gate = server.gate('POST', '/api/v1/message/text', once: true);

      final d1 = Completer<void>();
      final d2 = Completer<void>();
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: makeTextMessage('In flight'), completer: d1));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: makeTextMessage('Queued'), completer: d2));
      await gate.arrived;

      final queuedError = expectLater(d2.future, throwsA(isA<StateError>()));
      outgoingHandler.dispose();
      await queuedError;

      // Release in-flight gate so no dangling future remains
      gate.release();
      await d1.future;
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. Error Persistence, latestMessage Invariant, Retry & Deletion
  // ═══════════════════════════════════════════════════════════════════════════

  group('Error persistence, latestMessage invariant, retry & deletion', () {
    test('classifies 400, 404, 502, 504, connectionError, timeouts, and masks passwords in errorMessage', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);

      Future<Message> sendAndExpectError() async {
        final done = Completer<void>();
        final msg = makeTextMessage('Error probe');
        await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
        await done.future;
        return (await MessageRepo.findByGuid(msg.guid!))!;
      }

      // 400 Validation Error -> normalized [status] error.type: error.message
      server.injectStatus('POST', '/api/v1/message/text', 400, once: true);
      final e400 = await sendAndExpectError();
      expect(e400.error, ClientMessageError.clientError.code);
      expect(e400.errorMessage, contains('400'));

      // 404 Not Found
      server.injectStatus('POST', '/api/v1/message/text', 404, once: true);
      final e404 = await sendAndExpectError();
      expect(e404.error, ClientMessageError.notFound.code);
      expect(e404.errorMessage, contains('404'));

      // 502 Bad Gateway (non-trycloudflare host does not auto-retry)
      server.injectStatus('POST', '/api/v1/message/text', 502, once: true);
      final e502 = await sendAndExpectError();
      expect(e502.error, ClientMessageError.badGateway.code);
      expect(e502.errorMessage, contains('502'));

      // 504 Gateway Timeout
      server.injectStatus('POST', '/api/v1/message/text', 504, once: true);
      final e504 = await sendAndExpectError();
      expect(e504.error, ClientMessageError.gatewayTimeout.code);
      expect(e504.errorMessage, contains('504'));

      // DioExceptionType.connectionError -> connectionRefused
      server.injectError(
        'POST',
        '/api/v1/message/text',
        (opts) => DioException(requestOptions: opts, type: DioExceptionType.connectionError),
        once: true,
      );
      final eConn = await sendAndExpectError();
      expect(eConn.error, ClientMessageError.connectionRefused.code);
      expect(eConn.errorMessage, contains('Connection refused'));

      // DioExceptionType.receiveTimeout (rewritten by ApiInterceptor into synthetic timeout Response)
      // classifies as ClientMessageError.gatewayTimeout (10003).
      server.injectError(
        'POST',
        '/api/v1/message/text',
        (opts) => DioException(requestOptions: opts, type: DioExceptionType.receiveTimeout),
        once: true,
      );
      final eTimeout = await sendAndExpectError();
      expect(eTimeout.error, ClientMessageError.gatewayTimeout.code);
      expect(eTimeout.errorMessage, contains('timeout'));
      // Direct handleSendError on an unrewritten DioException still classifies as gatewayTimeout
      final directTimeout = handleSendError(
        DioException(requestOptions: RequestOptions(path: '/api/v1/message/text'), type: DioExceptionType.receiveTimeout),
        makeTextMessage('Direct timeout'),
      );
      expect(directTimeout.error, ClientMessageError.gatewayTimeout.code);

      // Password masking in generic DioException message
      server.injectError(
        'POST',
        '/api/v1/message/text',
        (opts) => DioException(
          requestOptions: opts,
          type: DioExceptionType.unknown,
          message: 'Failed https://bb-v2.test.local:1234/api/v1/message/text?guid=v2-secret-password',
        ),
        once: true,
      );
      final eMasked = await sendAndExpectError();
      expect(eMasked.errorMessage, isNot(contains('v2-secret-password')));
      expect(eMasked.errorMessage, contains('guid=***'));
    });

    test('failed message notifies when chat is inactive and does NOT overwrite a newer latestMessage', () async {
      // Inactive chat (markActive: false)
      final seeded = await seedActiveChat(guid: chatAGuid, markActive: false);
      final gate = server.gate('POST', '/api/v1/message/text', once: true);
      final done = Completer<void>();

      final t0 = DateTime.utc(2026, 4, 1, 12, 0);
      final outgoing = makeTextMessage('Slow failing send', dateCreated: t0);
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: outgoing, completer: done));
      await gate.arrived;
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, outgoing.guid);

      // A NEWER incoming message arrives BEFORE the outgoing send fails
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'NEWER-INCOMING-1',
          chatGuid: chatAGuid,
          text: 'Arrived while sending',
          isFromMe: false,
          dateCreatedMs: t0.millisecondsSinceEpoch + 5000,
        ),
      );
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, 'NEWER-INCOMING-1');

      // Now the older outgoing send fails with 500
      gate.releaseWith(MockResponse.json({'status': 500, 'message': 'Server down'}, statusCode: 500));
      await done.future;

      final failedRow = await MessageRepo.findByGuid(outgoing.guid!);
      expect(failedRow?.error, greaterThan(0));
      // Failed notification must fire because chat is not active
      expect(spyNotifSvc.failedToSendChatGuids, contains(chatAGuid));
      // latestMessage MUST remain the newer incoming message, NOT revert to the older failed send!
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, 'NEWER-INCOMING-1');
    });

    test('MessagesService.retryFailedMessage() and deleteMessage() handle failed outgoing messages cleanly', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final t0 = DateTime.utc(2026, 4, 2, 10, 0);

      // Seed an earlier confirmed message so deletion has a predecessor to fall back to
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'PRIOR-MSG-1',
          chatGuid: chatAGuid,
          text: 'Earlier message',
          isFromMe: false,
          dateCreatedMs: t0.millisecondsSinceEpoch,
        ),
      );

      // Fail a send so it becomes latestMessage with error != 0
      server.injectStatus('POST', '/api/v1/message/text', 500, once: true);
      final done = Completer<void>();
      final failedOriginal = makeTextMessage('Retry or delete me', dateCreated: t0.add(const Duration(seconds: 5)));
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: failedOriginal, completer: done));
      await done.future;

      final persistedFail = (await MessageRepo.findByGuid(failedOriginal.guid!))!;
      expect(persistedFail.error, greaterThan(0));
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, persistedFail.guid);

      // 1. Retry via MessagesService.retryFailedMessage()
      installUniqueTextSendResponder();
      await seeded.msgSvc.retryFailedMessage(persistedFail);
      await outgoingHandler.waitForIdle();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(spyNotifSvc.clearedFailedToSendChatIds, contains(seeded.chat.id));
      expect(await MessageRepo.findByGuid('REAL-TEXT-1'), isNotNull);
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, 'REAL-TEXT-1');
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(2));

      // 2. Now fail another message and DELETE it -> latestMessage rolls back to REAL-TEXT-1
      server.injectStatus('POST', '/api/v1/message/text', 504, once: true);
      final done2 = Completer<void>();
      final toDelete = makeTextMessage('Delete this failure');
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: toDelete, completer: done2));
      await done2.future;

      final failedToDelete = (await MessageRepo.findByGuid(toDelete.guid!))!;
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, failedToDelete.guid);

      await seeded.msgSvc.deleteMessage(failedToDelete);
      expect(await MessageRepo.findByGuid(failedToDelete.guid!), isNull);
      expect(seeded.msgSvc.struct.getMessage(failedToDelete.guid!), isNull);
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, 'REAL-TEXT-1');
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. Method Resolution Matrix & Pre-Big Sur URL Splitting
  // ═══════════════════════════════════════════════════════════════════════════

  group('Method resolution matrix & pre-Big Sur URL splitting', () {
    test('resolves private-api vs apple-script across settings, subjects, replies, effects, and ddScan', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      Future<Map<String, dynamic>> sendAndCaptureBody(Message m) async {
        server.clearRequests();
        final done = Completer<void>();
        await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: m, completer: done));
        await done.future;
        return server.requestsFor('POST', '/api/v1/message/text').single.jsonBody!;
      }

      // 1. pAPI enabled + privateAPISend=true + URL -> private-api + ddScan: true
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPISend.value = true;
      final b1 = await sendAndCaptureBody(makeTextMessage('Check https://bluebubbles.app'));
      expect(b1['method'], 'private-api');
      expect(b1['ddScan'], isTrue);

      // 2. Plain text with no URL -> ddScan: false
      final b2 = await sendAndCaptureBody(makeTextMessage('No link here'));
      expect(b2['method'], 'private-api');
      expect(b2['ddScan'], isFalse);

      // 3. Reply + subject + effect with pAPI fully enabled -> all fields included
      final b3 = await sendAndCaptureBody(
        makeTextMessage(
          'Reply body',
          subject: 'Big Subject',
          threadOriginatorGuid: 'PARENT-1',
          threadOriginatorPart: '2:0:5',
          expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.slam',
        ),
      );
      expect(b3['method'], 'private-api');
      expect(b3['subject'], 'Big Subject');
      expect(b3['selectedMessageGuid'], 'PARENT-1');
      expect(b3['partIndex'], 2);
      expect(b3['effectId'], 'com.apple.MobileSMS.expressivesend.slam');

      // 4. enablePrivateAPI=true, privateAPISend=false -> plain text uses apple-script
      settingsSvc.settings.privateAPISend.value = false;
      final b4 = await sendAndCaptureBody(makeTextMessage('Plain AS'));
      expect(b4['method'], 'apple-script');

      // 5. enablePrivateAPI=false, privateAPISend=true -> plain text uses apple-script
      settingsSvc.settings.enablePrivateAPI.value = false;
      settingsSvc.settings.privateAPISend.value = true;
      final b5 = await sendAndCaptureBody(makeTextMessage('Plain AS 2'));
      expect(b5['method'], 'apple-script');

      // 6. Feature-forced Private API upgrade when privateAPISend=false:
      // _resolveMethod upgrades method to 'private-api' for subject, reply, and effect!
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPISend.value = false;

      final bSubject = await sendAndCaptureBody(makeTextMessage('Body', subject: 'Forced pAPI'));
      expect(bSubject['method'], 'private-api');
      // BUG documentation (lib/services/network/api/message_api.dart:156-167):
      // MessageApi.sendText gates adding subject/effectId/selectedMessageGuid/partIndex/ddScan on
      // `enablePrivateAPI && privateAPISend` rather than `method == 'private-api'`, silently stripping
      // the very fields that forced _resolveMethod to choose 'private-api'.
      expect(bSubject.containsKey('subject'), isFalse);

      final bReply = await sendAndCaptureBody(
        makeTextMessage('Reply', threadOriginatorGuid: 'PARENT-2', threadOriginatorPart: '0:0:0'),
      );
      expect(bReply['method'], 'private-api');

      final bEffect = await sendAndCaptureBody(
        makeTextMessage('Boom', expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.loud'),
      );
      expect(bEffect['method'], 'private-api');
    });

    test('attachment _resolveMethod respects privateAPIAttachmentSend and upgrades for reply/effect', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      Future<Map<String, String>> sendAttAndCaptureFields(Message m) async {
        server.clearRequests();
        final done = Completer<void>();
        final att = Attachment(
          isOutgoing: true,
          mimeType: 'image/png',
          transferName: 'pic.png',
          totalBytes: bytes.length,
          bytes: bytes,
        );
        await outgoingHandler.queue(OutgoingAttachment(chat: seeded.chat, message: m, attachment: att, completer: done));
        await done.future;
        return _formFields(server.requestsFor('POST', '/api/v1/message/attachment').single);
      }

      // pAPI attachment enabled -> private-api
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPIAttachmentSend.value = true;
      final f1 = await sendAttAndCaptureFields(makeTextMessage(''));
      expect(f1['method'], 'private-api');

      // pAPI attachment disabled -> apple-script for plain attachment
      settingsSvc.settings.privateAPIAttachmentSend.value = false;
      final f2 = await sendAttAndCaptureFields(makeTextMessage(''));
      expect(f2['method'], 'apple-script');

      // pAPI attachment disabled + reply/effect -> upgraded to private-api
      final f3 = await sendAttAndCaptureFields(makeTextMessage('', threadOriginatorGuid: 'PARENT-ATT'));
      expect(f3['method'], 'private-api');
      final f4 = await sendAttAndCaptureFields(
        makeTextMessage('', expressiveSendStyleId: 'com.apple.MobileSMS.expressivesend.invisibleink'),
      );
      expect(f4['method'], 'private-api');
    });

    test('splits leading/trailing URL messages on pre-Big Sur macOS and skips empty messages', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      // Empty text + empty subject + no reaction -> no DB row, no HTTP request
      final emptyDone = Completer<void>();
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: makeTextMessage(''), completer: emptyDone));
      await outgoingHandler.waitForIdle();
      expect(server.requestsFor('POST', '/api/v1/message/text'), isEmpty);
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), isEmpty);

      // Configure serverDetails as macOS Catalina (10.15 -> isMinBigSur == false)
      final catalinaInfo = Map<String, dynamic>.from(baseServerInfoData)..['os_version'] = '10.15.7';
      settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(catalinaInfo);
      expect(settingsSvc.serverDetails.isMinBigSur, isFalse);

      // Leading URL splits into [URL, trailing text]
      final split1Done = Completer<void>();
      await outgoingHandler.queue(
        OutgoingMessage(chat: seeded.chat, message: makeTextMessage('https://bluebubbles.app check this out'), completer: split1Done),
      );
      await outgoingHandler.waitForIdle();

      final leadingBodies = server.requestsFor('POST', '/api/v1/message/text').map((r) => r.jsonBody!['message']).toList();
      expect(leadingBodies, ['https://bluebubbles.app', 'check this out']);

      // Trailing URL splits into [leading text, URL]
      server.clearRequests();
      await outgoingHandler.queue(
        OutgoingMessage(chat: seeded.chat, message: makeTextMessage('look at https://bluebubbles.app')),
      );
      await outgoingHandler.waitForIdle();
      final trailingBodies = server.requestsFor('POST', '/api/v1/message/text').map((r) => r.jsonBody!['message']).toList();
      expect(trailingBodies, ['look at', 'https://bluebubbles.app']);

      // Restore macOS Tahoe (isMinBigSur == true) -> same message is NOT split
      server.clearRequests();
      settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(baseServerInfoData);
      final done = Completer<void>();
      await outgoingHandler.queue(
        OutgoingMessage(chat: seeded.chat, message: makeTextMessage('https://bluebubbles.app stays together'), completer: done),
      );
      await done.future;
      expect(server.requestsFor('POST', '/api/v1/message/text').map((r) => r.jsonBody!['message']).toList(), [
        'https://bluebubbles.app stays together',
      ]);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 4. Audio, Location/vCard, Multi-Attachment, App Messages & Progress
  // ═══════════════════════════════════════════════════════════════════════════

  group('Audio memos, location/vCard, multi-attachment, app messages & upload progress', () {
    test('audio/voice memo sends with isAudioMessage=true, tracks upload progress, and settles attachment & message', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final audioBytes = Uint8List.fromList(List.generate(64, (i) => i));
      final gate = server.gate('POST', '/api/v1/message/attachment', once: true);
      final done = Completer<void>();

      final msg = Message(
        text: '',
        dateCreated: DateTime.now(),
        hasAttachments: true,
        isFromMe: true,
        handleId: 0,
      );
      final att = Attachment(
        isOutgoing: true,
        mimeType: 'audio/mp4',
        transferName: 'voice-memo.m4a',
        totalBytes: audioBytes.length,
        bytes: audioBytes,
      );

      await outgoingHandler.queue(
        OutgoingAttachment(chat: seeded.chat, message: msg, attachment: att, isAudioMessage: true, completer: done),
      );
      final tempGuid = msg.guid!;
      expect(att.guid, tempGuid);
      expect(outgoingHandler.attachmentProgress.any((p) => p.guid == tempGuid), isTrue);

      final req = await gate.arrived;
      final fields = _formFields(req);
      expect(fields['chatGuid'], chatAGuid);
      expect(fields['tempGuid'], tempGuid);
      expect(fields['name'], 'voice-memo.m4a');
      expect(fields['method'], 'private-api');
      expect(fields['isAudioMessage'], 'true');
      expect(_formFileNames(req), ['voice-memo.m4a']);

      // Simulate progress events via GlobalIsolate (including malformed & out-of-range clamped values)
      fakeIsolate.dispatchEvent(IsolateEvent.attachmentUploadProgress, {'bad': 'payload'});
      fakeIsolate.dispatchEvent(IsolateEvent.attachmentUploadProgress, {
        'chatGuid': chatAGuid,
        'messageGuid': tempGuid,
        'progress': 0.5,
      });
      expect(outgoingHandler.attachmentProgress.firstWhere((p) => p.guid == tempGuid).progress.value, 0.5);

      fakeIsolate.dispatchEvent(IsolateEvent.attachmentUploadProgress, {
        'chatGuid': chatAGuid,
        'messageGuid': tempGuid,
        'progress': 1.5, // clamped to 1.0
      });
      expect(outgoingHandler.attachmentProgress.firstWhere((p) => p.guid == tempGuid).progress.value, 1.0);

      // Release with realistic audio attachment server response
      gate.releaseWith(
        MockResponse.json({
          'status': 200,
          'message': 'Attachment sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-AUDIO-MSG-1',
            chatGuid: chatAGuid,
            text: '',
            isFromMe: true,
            tempGuid: tempGuid,
            attachments: [
              {
                'originalROWID': 8801,
                'guid': 'at_0_REAL-AUDIO-MSG-1',
                'uti': 'com.apple.m4a-audio',
                'mimeType': 'audio/mp4',
                'transferName': 'voice-memo.m4a',
                'totalBytes': audioBytes.length,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
            ],
          ),
        }),
      );
      await done.future;

      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      expect(await MessageRepo.findByGuid('REAL-AUDIO-MSG-1'), isNotNull);
      expect(await AttachmentRepo.findByGuid('at_0_REAL-AUDIO-MSG-1'), isNotNull);
      expect(outgoingHandler.attachmentProgress.any((p) => p.guid == tempGuid), isFalse);
    });

    test('location (.loc.vcf) and contact vCard (.vcf) attachments stage from native disk and upload cleanly', () async {
      // Enable local filesystem so prepAttachments stages from metadata['source_path'] to disk
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      final seeded = await seedActiveChat(guid: chatAGuid);

      const locationVcf =
          'BEGIN:VCARD\nVERSION:3.0\nN:;Current Location;;;\nFN:Current Location\n'
          'item1.URL;type=pref:http://maps.apple.com/?ll=37.7749\\,-122.4194\nEND:VCARD';
      const contactVcf =
          'BEGIN:VCARD\nVERSION:3.0\nN:Appleseed;John;;;\nFN:John Appleseed\n'
          'TEL;type=CELL:+15551234567\nEND:VCARD';

      final locFile = File('${tempDir.path}/src-CL.loc.vcf')..writeAsStringSync(locationVcf);
      final contactFile = File('${tempDir.path}/src-john.vcf')..writeAsStringSync(contactVcf);

      var seq = 0;
      server.onExact('POST', '/api/v1/message/attachment', (req) {
        seq++;
        final fields = _formFields(req);
        return MockResponse.json({
          'status': 200,
          'message': 'Attachment sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-VCF-$seq',
            chatGuid: fields['chatGuid']!,
            text: '',
            isFromMe: true,
            tempGuid: fields['tempGuid'],
            attachments: [
              {
                'originalROWID': 8900 + seq,
                'guid': 'at_0_REAL-VCF-$seq',
                'uti': 'public.vcard',
                'mimeType': 'text/vcard',
                'transferName': fields['name'],
                'totalBytes': 120,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
            ],
          ),
        });
      });

      // 1. Location vCard
      final locDone = Completer<void>();
      final locMsg = Message(text: '', dateCreated: DateTime.now(), hasAttachments: true, isFromMe: true, handleId: 0);
      final locAtt = Attachment(
        isOutgoing: true,
        mimeType: 'text/vcard',
        transferName: 'CL.loc.vcf',
        totalBytes: locFile.lengthSync(),
        metadata: {'source_path': locFile.path},
      );
      await outgoingHandler.queue(OutgoingAttachment(chat: seeded.chat, message: locMsg, attachment: locAtt, completer: locDone));
      await locDone.future;

      // 2. Contact vCard
      final contactDone = Completer<void>();
      final contactMsg = Message(text: '', dateCreated: DateTime.now(), hasAttachments: true, isFromMe: true, handleId: 0);
      final contactAtt = Attachment(
        isOutgoing: true,
        mimeType: 'text/vcard',
        transferName: 'John_Appleseed.vcf',
        totalBytes: contactFile.lengthSync(),
        metadata: {'source_path': contactFile.path},
      );
      await outgoingHandler.queue(
        OutgoingAttachment(chat: seeded.chat, message: contactMsg, attachment: contactAtt, completer: contactDone),
      );
      await contactDone.future;

      final reqs = server.requestsFor('POST', '/api/v1/message/attachment');
      expect(reqs, hasLength(2));
      expect(_formFields(reqs[0])['name'], 'CL.loc.vcf');
      expect(_formFields(reqs[1])['name'], 'John_Appleseed.vcf');
      expect((await AttachmentRepo.findByGuid('at_0_REAL-VCF-1'))?.mimeType, 'text/vcard');
      expect((await AttachmentRepo.findByGuid('at_0_REAL-VCF-2'))?.transferName, 'John_Appleseed.vcf');

      // 3. Missing attachment bytes (web) fails gracefully & cleans up attachmentProgress
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final failDone = Completer<void>();
      final missingMsg = Message(text: '', dateCreated: DateTime.now(), hasAttachments: true, isFromMe: true, handleId: 0);
      final emptyAtt = Attachment(
        isOutgoing: true,
        mimeType: 'image/png',
        transferName: 'missing.png',
        totalBytes: 0,
        bytes: Uint8List(0),
      );
      await outgoingHandler.queue(
        OutgoingAttachment(chat: seeded.chat, message: missingMsg, attachment: emptyAtt, completer: failDone),
      );
      await failDone.future;
      expect((await MessageRepo.findByGuid(missingMsg.guid!))?.error, greaterThan(0));
      expect(outgoingHandler.attachmentProgress.any((p) => p.guid == missingMsg.guid), isFalse);
    });

    test('multi-attachment uploads each file then sends single multipart message and swaps per-part GUIDs', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      var uploadIdx = 0;
      server.onExact('POST', '/api/v1/attachment/upload', (req) {
        uploadIdx++;
        return MockResponse.json({
          'status': 200,
          'message': 'Success',
          'data': {'path': '/tmp/staged-$uploadIdx.png'},
        });
      });

      server.onExact('POST', '/api/v1/message/multipart', (req) {
        final body = req.jsonBody!;
        return MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-MULTI-ATT-1',
            chatGuid: body['chatGuid'] as String,
            text: '\uFFFC\uFFFC',
            isFromMe: true,
            tempGuid: body['tempGuid'] as String?,
            attributedBody: [
              {
                'string': '\uFFFC\uFFFC',
                'runs': [
                  {
                    'range': [0, 1],
                    'attributes': {
                      '__kIMMessagePartAttributeName': 0,
                      '__kIMFileTransferGUIDAttributeName': 'at_0_REAL-MULTI-ATT-1',
                    },
                  },
                  {
                    'range': [1, 1],
                    'attributes': {
                      '__kIMMessagePartAttributeName': 1,
                      '__kIMFileTransferGUIDAttributeName': 'at_1_REAL-MULTI-ATT-1',
                    },
                  },
                ],
              },
            ],
            attachments: [
              // Intentionally return out of order to verify sentTempGuid part-index matching!
              {
                'originalROWID': 9102,
                'guid': 'at_1_REAL-MULTI-ATT-1',
                'uti': 'public.png',
                'mimeType': 'image/png',
                'transferName': 'second.png',
                'totalBytes': 4,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
              {
                'originalROWID': 9101,
                'guid': 'at_0_REAL-MULTI-ATT-1',
                'uti': 'public.png',
                'mimeType': 'image/png',
                'transferName': 'first.png',
                'totalBytes': 4,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
            ],
          ),
        });
      });

      final done = Completer<void>();
      final msg = Message(
        text: '',
        dateCreated: DateTime.now(),
        hasAttachments: true,
        isFromMe: true,
        handleId: 0,
        subject: 'Photo dump',
      );
      final a0 = Attachment(
        isOutgoing: true,
        mimeType: 'image/png',
        transferName: 'first.png',
        totalBytes: 4,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      final a1 = Attachment(
        isOutgoing: true,
        mimeType: 'image/png',
        transferName: 'second.png',
        totalBytes: 4,
        bytes: Uint8List.fromList([5, 6, 7, 8]),
      );

      await outgoingHandler.queue(
        OutgoingMultiAttachment(chat: seeded.chat, message: msg, attachments: [a0, a1], completer: done),
      );
      final tempGuid = msg.guid!;
      expect(a0.guid, OutgoingMultiAttachment.tempGuidFor(tempGuid, 0));
      expect(a1.guid, OutgoingMultiAttachment.tempGuidFor(tempGuid, 1));

      await done.future;

      final uploadReqs = server.requestsFor('POST', '/api/v1/attachment/upload');
      expect(uploadReqs, hasLength(2));
      expect(_formFileNames(uploadReqs[0]), ['first.png']);
      expect(_formFileNames(uploadReqs[1]), ['second.png']);

      final multiReq = server.requestsFor('POST', '/api/v1/message/multipart').single.jsonBody!;
      expect(multiReq['tempGuid'], tempGuid);
      expect(multiReq['subject'], 'Photo dump');
      expect(multiReq['parts'], [
        {'partIndex': 0, 'attachment': '/tmp/staged-1.png', 'name': 'first.png'},
        {'partIndex': 1, 'attachment': '/tmp/staged-2.png', 'name': 'second.png'},
      ]);

      expect(await MessageRepo.findByGuid('REAL-MULTI-ATT-1'), isNotNull);
      expect(await AttachmentRepo.findByGuid('at_0_REAL-MULTI-ATT-1'), isNotNull);
      expect(await AttachmentRepo.findByGuid('at_1_REAL-MULTI-ATT-1'), isNotNull);
      expect(await AttachmentRepo.findByGuid('$tempGuid-0'), isNull);
      expect(await AttachmentRepo.findByGuid('$tempGuid-1'), isNull);
    });

    test('OutgoingAppMessage sends base64 image & liveLayout to v2 endpoint and rejects non-v2 server', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final imgBytes = Uint8List.fromList([137, 80, 78, 71]);

      server.onExact('POST', '/api/v2/message/app', (req) {
        final body = req.jsonBody!;
        return MockResponse.json({
          'status': 200,
          'message': 'App message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-APP-1',
            chatGuid: body['chatGuid'] as String,
            text: '',
            isFromMe: true,
            tempGuid: body['tempGuid'] as String?,
            balloonBundleId: body['balloonBundleId'] as String?,
          ),
        });
      });

      final done = Completer<void>();
      final appMsg = Message(
        text: '',
        dateCreated: DateTime.now(),
        hasAttachments: true,
        isFromMe: true,
        handleId: 0,
        balloonBundleId: 'com.apple.messages.MSMessageExtensionBalloonPlugin:E425D840:com.gamerdelights.gamepigeon.ext',
        payloadData: PayloadData(
          type: PayloadType.app,
          appData: [
            iMessageAppData(
              appName: 'GamePigeon',
              sessionId: 'GAME-SESSION-1',
              url: 'data:?game=8ball&move=1',
              ldText: '8 Ball',
              userInfo: UserInfo(caption: 'Your turn!'),
            ),
          ],
        ),
      );
      final imgAtt = Attachment(
        isOutgoing: true,
        mimeType: 'image/png',
        transferName: 'board.png',
        totalBytes: imgBytes.length,
        bytes: imgBytes,
      );

      await outgoingHandler.queue(
        OutgoingAppMessage(chat: seeded.chat, message: appMsg, attachment: imgAtt, completer: done),
      );
      await done.future;

      final appReq = server.requestsFor('POST', '/api/v2/message/app').single.jsonBody!;
      expect(appReq['chatGuid'], chatAGuid);
      expect(appReq['url'], 'data:?game=8ball&move=1');
      expect(appReq['sessionId'], 'GAME-SESSION-1');
      expect(appReq['appName'], 'GamePigeon');
      expect(appReq['appId'], AppSessionTypes.gamePigeonAppId);
      expect(appReq['summary'], '8 Ball');
      expect(appReq['caption'], 'Your turn!');
      expect(appReq['liveLayout'], isTrue);
      expect(appReq['image'], base64Encode(imgBytes));
      expect(await MessageRepo.findByGuid('REAL-APP-1'), isNotNull);

      // Non-v2 server refuses cleanly and marks message failed without hitting network
      final v1Info = Map<String, dynamic>.from(baseServerInfoData)
        ..['server_version'] = '1.9.8'
        ..remove('api_versions');
      settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(v1Info);
      server.clearRequests();

      final failDone = Completer<void>();
      final failMsg = Message(
        text: '',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
        balloonBundleId: appMsg.balloonBundleId,
        payloadData: appMsg.payloadData,
      );
      await outgoingHandler.queue(OutgoingAppMessage(chat: seeded.chat, message: failMsg, completer: failDone));
      await failDone.future;
      expect(server.requestsFor('POST', '/api/v2/message/app'), isEmpty);
      expect((await MessageRepo.findByGuid(failMsg.guid!))?.error, greaterThan(0));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 5. Stickers, Tapback Guards, Polls & Send Later
  // ═══════════════════════════════════════════════════════════════════════════

  group('Stickers, tapback guards, polls & Send Later / scheduling', () {
    test('queueStickerTapback (add/remove) and queuePlacedSticker send v2 multipart sticker payloads and attach to parent', () async {
      // Stickers currently require local filesystem staging (see Web bug test below)
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      final seeded = await seedActiveChat(guid: chatAGuid);
      final parent = await MessageRepo.upsertMessage(
        Message(
          guid: 'STICKER-TARGET-1',
          chatId: seeded.chat.id,
          text: 'Stick something on me',
          isFromMe: false,
          dateCreated: DateTime.utc(2026, 4, 3),
        ),
      );
      await seeded.msgSvc.addNewMessage(parent);

      var stickerSeq = 0;
      server.onExact('POST', '/api/v2/message/sticker', (req) {
        stickerSeq++;
        final fields = _formFields(req);
        final isTapback = fields['tapback'] == 'true';
        final isRemove = fields['remove'] == 'true';
        return MockResponse.json({
          'status': 200,
          'message': 'Sticker sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-STICKER-$stickerSeq',
            chatGuid: fields['chatGuid']!,
            isFromMe: true,
            tempGuid: fields['tempGuid'],
            associatedMessageGuid: 'p:${fields['partIndex']}/${fields['selectedMessageGuid']}',
            associatedMessageType: isTapback
                ? (isRemove ? ReactionTypes.REMOVED_STICKER : ReactionTypes.STICKER)
                : ReactionTypes.PLACED_STICKER,
            attachments: [
              {
                'originalROWID': 9500 + stickerSeq,
                'guid': 'at_0_REAL-STICKER-$stickerSeq',
                'uti': 'public.png',
                'mimeType': 'image/png',
                'transferName': 'cat.png',
                'totalBytes': 4,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
            ],
          ),
        });
      });

      final stickerBytes = Uint8List.fromList([1, 2, 3, 4]);

      // 1. Sticker tapback add
      await outgoingHandler.queueStickerTapback(
        chat: seeded.chat,
        selected: parent,
        part: 0,
        bytes: stickerBytes,
        fileName: 'cat.png',
      );
      // 2. Sticker tapback remove
      await outgoingHandler.queueStickerTapback(
        chat: seeded.chat,
        selected: parent,
        part: 0,
        bytes: stickerBytes,
        fileName: 'cat.png',
        remove: true,
      );
      // 3. Placed sticker with coordinates
      await outgoingHandler.queuePlacedSticker(
        chat: seeded.chat,
        selected: parent,
        part: 0,
        bytes: stickerBytes,
        fileName: 'cat.png',
        placement: const StickerPlacement(
          xScalar: 0.25,
          yScalar: 0.75,
          scale: 1.2,
          rotation: 0.5,
          parentPreviewWidth: 200.0,
        ),
      );
      await outgoingHandler.waitForIdle();

      final reqs = server.requestsFor('POST', '/api/v2/message/sticker');
      expect(reqs, hasLength(3));

      final fAdd = _formFields(reqs[0]);
      expect(fAdd['tapback'], 'true');
      expect(fAdd.containsKey('remove'), isFalse);
      expect(fAdd['selectedMessageGuid'], 'STICKER-TARGET-1');

      final fRem = _formFields(reqs[1]);
      expect(fRem['tapback'], 'true');
      expect(fRem['remove'], 'true');

      final fPlaced = _formFields(reqs[2]);
      expect(fPlaced.containsKey('tapback'), isFalse);
      expect(fPlaced['xScalar'], '0.25');
      expect(fPlaced['yScalar'], '0.75');
      expect(fPlaced['scale'], '1.2');
      expect(fPlaced['rotation'], '0.5');
      expect(fPlaced['parentPreviewWidth'], '200.0');

      final parentState = seeded.msgSvc.getMessageStateIfExists('STICKER-TARGET-1')!;
      expect(parentState.associatedMessages.any((m) => m.guid == 'REAL-STICKER-1'), isTrue);
      expect(parentState.associatedMessages.any((m) => m.guid == 'REAL-STICKER-3'), isTrue);
      expect(await AttachmentRepo.findByGuid('at_0_REAL-STICKER-1'), isNotNull);
    });

    test('Web sticker tapbacks preserve in-memory bytes across DB hydration and send successfully', () async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final seeded = await seedActiveChat(guid: chatAGuid);
      final parent = await MessageRepo.upsertMessage(
        Message(guid: 'WEB-STICKER-PARENT', chatId: seeded.chat.id, text: 'Hi', isFromMe: false, dateCreated: DateTime.now()),
      );
      await seeded.msgSvc.addNewMessage(parent);

      server.onExact('POST', '/api/v2/message/sticker', (req) {
        final fields = _formFields(req);
        return MockResponse.json({
          'status': 200,
          'message': 'Sticker sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'REAL-WEB-STICKER-1',
            chatGuid: fields['chatGuid']!,
            isFromMe: true,
            tempGuid: fields['tempGuid'],
            associatedMessageGuid: 'p:${fields['partIndex']}/${fields['selectedMessageGuid']}',
            associatedMessageType: ReactionTypes.STICKER,
            attachments: [
              {
                'originalROWID': 9601,
                'guid': 'at_0_REAL-WEB-STICKER-1',
                'uti': 'public.png',
                'mimeType': 'image/png',
                'transferName': 'web.png',
                'totalBytes': 4,
                'isOutgoing': true,
                'hasLivePhoto': false,
              },
            ],
          ),
        });
      });

      await outgoingHandler.queueStickerTapback(
        chat: seeded.chat,
        selected: parent,
        part: 0,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        fileName: 'web.png',
      );
      await outgoingHandler.waitForIdle();

      expect(server.requestsFor('POST', '/api/v2/message/sticker'), hasLength(1));
      final msgs = await MessageRepo.getMessagesForChat(seeded.chat.id!);
      final sentSticker = msgs.singleWhere((m) => m.associatedMessageGuid == 'WEB-STICKER-PARENT');
      expect(sentSticker.guid, 'REAL-WEB-STICKER-1');
      expect(sentSticker.error, 0);
    });

    test('refuses unsendable tapbacks before DB write (empty emoji, unsupported server, disabled Private API)', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final parent = await MessageRepo.upsertMessage(
        Message(guid: 'GUARD-PARENT', chatId: seeded.chat.id, text: 'Hi', isFromMe: false, dateCreated: DateTime.now()),
      );

      // 1. Emoji tapback missing emoji string (attach listener before queue() since refusal completes synchronously)
      final c1 = Completer<void>();
      final err1 = expectLater(c1.future, throwsA(isA<StateError>()));
      final missingEmoji = Message(
        associatedMessageGuid: parent.guid,
        associatedMessageType: ReactionTypes.EMOJI,
        associatedMessageEmoji: '',
        dateCreated: DateTime.now(),
        isFromMe: true,
      );
      await outgoingHandler.queue(
        OutgoingReaction(
          chat: seeded.chat,
          message: missingEmoji,
          selectedMessage: parent,
          reaction: ReactionTypes.EMOJI,
          completer: c1,
        ),
      );
      await err1;
      expect(await MessageRepo.findByGuid(missingEmoji.guid!), isNull);

      // 2. Poll vote when Private API disabled
      settingsSvc.settings.enablePrivateAPI.value = false;
      final c2 = Completer<void>();
      final err2 = expectLater(c2.future, throwsA(isA<StateError>()));
      final voteNoPapi = Message(
        associatedMessageGuid: parent.guid,
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        payloadData: PollPayload.votePayload({'OPT-1'}),
        dateCreated: DateTime.now(),
        isFromMe: true,
      );
      await outgoingHandler.queue(
        OutgoingReaction(
          chat: seeded.chat,
          message: voteNoPapi,
          selectedMessage: parent,
          reaction: AppSessionTypes.POLL_VOTE,
          completer: c2,
        ),
      );
      await err2;
      expect(await MessageRepo.findByGuid(voteNoPapi.guid!), isNull);

      // 3. Sticker tapback / placed sticker on v1 server
      settingsSvc.settings.enablePrivateAPI.value = true;
      final v1Info = Map<String, dynamic>.from(baseServerInfoData)
        ..['server_version'] = '1.9.8'
        ..remove('api_versions');
      settingsSvc.serverDetailsChanges.value = ServerDetails.fromServerInfo(v1Info);

      final c3 = Completer<void>();
      final err3 = expectLater(c3.future, throwsA(isA<StateError>()));
      await outgoingHandler.queue(
        OutgoingReaction(
          chat: seeded.chat,
          message: Message(associatedMessageGuid: parent.guid, associatedMessageType: ReactionTypes.PLACED_STICKER),
          selectedMessage: parent,
          reaction: ReactionTypes.PLACED_STICKER,
          completer: c3,
        ),
      );
      await err3;
      expect(server.requestsFor('POST', '/api/v2/message/sticker'), isEmpty);
      expect(server.requestsFor('POST', '/api/v1/message/react'), isEmpty);
    });

    test('createPoll sends question first, aborts on question failure, addPollOption & failed vote reverts PollState', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      installUniqueTextSendResponder();

      server.onExact('POST', '/api/v2/message/poll', (req) {
        final body = req.jsonBody!;
        final opts = (body['options'] as List).cast<String>();
        return MockResponse.json({
          'status': 200,
          'message': 'Poll created!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'POLL-CREATED-1',
            chatGuid: body['chatGuid'] as String,
            text: null,
            isFromMe: true,
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            appPayload: MockBlueBubblesServer.buildPollStateAppPayload([
              for (var i = 0; i < opts.length; i++) (id: 'OPT-$i', text: opts[i]),
            ], sessionId: 'SESSION-CREATE-1'),
          ),
        });
      });

      // 1. createPoll with question -> sends question first, then POST /api/v2/message/poll
      await seeded.msgSvc.createPoll(['Tacos', 'Ramen'], question: 'Dinner tonight?');
      expect(server.requestsFor('POST', '/api/v1/message/text').single.jsonBody!['message'], 'Dinner tonight?');
      final pollCreateBody = server.requestsFor('POST', '/api/v2/message/poll').single.jsonBody!;
      expect(pollCreateBody['chatGuid'], chatAGuid);
      expect(pollCreateBody['options'], ['Tacos', 'Ramen']);
      final createdPoll = (await MessageRepo.findByGuid('POLL-CREATED-1'))!;
      final pollState = seeded.msgSvc.getOrCreatePollState(createdPoll);
      expect(pollState.poll.value?.options.map((o) => o.text), ['Tacos', 'Ramen']);

      // 2. createPoll when question fails -> throws PollQuestionNotSentException and does NOT create poll
      server.clearRequests();
      server.injectStatus('POST', '/api/v1/message/text', 500, once: true);
      await expectLater(
        seeded.msgSvc.createPoll(['A', 'B'], question: 'Will fail'),
        throwsA(isA<PollQuestionNotSentException>()),
      );
      expect(server.requestsFor('POST', '/api/v2/message/poll'), isEmpty);

      // 3. addPollOption -> POST /api/v2/message/poll/:guid/option
      server.onExact('POST', '/api/v2/message/poll/POLL-CREATED-1/option', (req) {
        final body = req.jsonBody!;
        return MockResponse.json({
          'status': 200,
          'message': 'Option added!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'POLL-STATE-2',
            chatGuid: chatAGuid,
            text: null,
            isFromMe: true,
            dateCreatedMs: DateTime.now().millisecondsSinceEpoch + 2000,
            associatedMessageGuid: 'POLL-CREATED-1',
            associatedMessageType: '2',
            balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
            appPayload: MockBlueBubblesServer.buildPollStateAppPayload([
              (id: 'OPT-0', text: 'Tacos'),
              (id: 'OPT-1', text: 'Ramen'),
              (id: 'OPT-2', text: body['text'] as String),
            ], sessionId: 'SESSION-CREATE-1'),
          ),
        });
      });
      await seeded.msgSvc.addPollOption(createdPoll, 'Burgers');
      expect(await MessageRepo.findByGuid('POLL-STATE-2'), isNotNull);

      // 4. queuePollVote: succeeds and settles real vote; then a subsequent failed vote is dropped (_dropFailedPollVote)
      final latestPollStateMsg = (await MessageRepo.findByGuid('POLL-STATE-2'))!;
      await outgoingHandler.queuePollVote(chat: seeded.chat, state: latestPollStateMsg, optionIds: {'OPT-0'});
      await outgoingHandler.waitForIdle();
      expect(pollState.poll.value?.votesFor('OPT-0'), hasLength(1));

      // Now inject 500 on vote -> failed vote MUST be deleted from DB so poll reverts to OPT-0
      server.injectStatus('POST', RegExp(r'/api/v2/message/poll/.+/vote$'), 500, once: true);
      await outgoingHandler.queuePollVote(chat: seeded.chat, state: latestPollStateMsg, optionIds: {'OPT-2'});
      await outgoingHandler.waitForIdle();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pollState.poll.value?.votesFor('OPT-0'), hasLength(1));
      expect(pollState.poll.value?.votesFor('OPT-2'), isEmpty);
    });

    test('scheduled message API CRUD & SendLaterReconciler.lookUp transitions', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final scheduledAt = DateTime.utc(2026, 5, 1, 14, 30);

      server.onExact('POST', '/api/v1/message/schedule', (req) {
        return MockResponse.json({
          'status': 200,
          'message': 'Success',
          'data': {'id': 42, ...req.jsonBody!},
        });
      });
      server.onExact('GET', '/api/v1/message/schedule', (_) {
        return MockResponse.json({'status': 200, 'message': 'Success', 'data': []});
      });
      server.onExact('PUT', '/api/v1/message/schedule/42', (req) {
        return MockResponse.json({'status': 200, 'message': 'Success', 'data': {'id': 42, ...req.jsonBody!}});
      });
      server.onExact('DELETE', '/api/v1/message/schedule/42', (_) {
        return MockResponse.json({'status': 200, 'message': 'Success'});
      });

      // Create scheduled message
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateAPISend.value = true;
      await httpSvc.message.createScheduled(chatAGuid, 'Happy May!', scheduledAt, {'type': 'once'});
      final createBody = server.requestsFor('POST', '/api/v1/message/schedule').single.jsonBody!;
      expect(createBody['type'], 'send-message');
      expect(createBody['scheduledFor'], scheduledAt.millisecondsSinceEpoch);
      expect(createBody['payload']['chatGuid'], chatAGuid);
      expect(createBody['payload']['message'], 'Happy May!');
      expect(createBody['payload']['method'], 'private-api');

      // Disabling enablePrivateAPI globally falls back to 'apple-script' even if privateAPISend is true.
      settingsSvc.settings.enablePrivateAPI.value = false;
      settingsSvc.settings.privateAPISend.value = true;
      server.clearRequests();
      await httpSvc.message.createScheduled(chatAGuid, 'PAPI off', scheduledAt, {'type': 'once'});
      expect(server.requestsFor('POST', '/api/v1/message/schedule').single.jsonBody!['payload']['method'], 'apple-script');

      // Update & Delete scheduled message honor Private API send setting.
      settingsSvc.settings.enablePrivateAPI.value = true;
      await httpSvc.message.updateScheduled(42, chatAGuid, 'Edited May!', scheduledAt, {'type': 'once'});
      final updateBody = server.requestsFor('PUT', '/api/v1/message/schedule/42').single.jsonBody!;
      expect(updateBody['payload']['message'], 'Edited May!');
      expect(updateBody['payload']['method'], 'private-api');

      await httpSvc.message.getScheduled();
      await httpSvc.message.deleteScheduled(42);
      expect(server.requestsFor('GET', '/api/v1/message/schedule'), hasLength(1));
      expect(server.requestsFor('DELETE', '/api/v1/message/schedule/42'), hasLength(1));

      // SendLaterReconciler.lookUp: unchanged -> null; sent -> update payload; 404 -> canceled payload; 500 -> null
      final storedPending = Message(
        guid: 'SL-RECON-1',
        text: 'Future msg',
        isFromMe: true,
        dateCreated: scheduledAt,
        scheduleType: Message.sendLaterType,
        scheduleState: 1,
      );

      Response fakeResp(Map<String, dynamic> body, {int status = 200}) => Response(
        requestOptions: RequestOptions(path: '/api/v1/message/SL-RECON-1'),
        statusCode: status,
        data: body,
      );

      // Unchanged schedule -> null
      final unchanged = await SendLaterReconciler.lookUp(
        storedPending,
        seeded.chat,
        fetch: (_) async => fakeResp({
          'status': 200,
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'SL-RECON-1',
            chatGuid: chatAGuid,
            text: 'Future msg',
            isFromMe: true,
            dateCreatedMs: scheduledAt.millisecondsSinceEpoch,
            scheduleType: Message.sendLaterType,
            scheduleState: 1,
          ),
        }),
      );
      expect(unchanged, isNull);

      // Sent (scheduleType cleared) -> returns updatedMessage payload
      final sent = await SendLaterReconciler.lookUp(
        storedPending,
        seeded.chat,
        fetch: (_) async => fakeResp({
          'status': 200,
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'SL-RECON-1',
            chatGuid: chatAGuid,
            text: 'Future msg',
            isFromMe: true,
            dateCreatedMs: scheduledAt.millisecondsSinceEpoch,
            scheduleType: null,
            scheduleState: null,
          ),
        }),
      );
      expect(sent, isNotNull);
      expect(sent!.message.isSendLater, isFalse);

      // Server 404 with JSON message -> canceled (dateDeleted populated)
      final canceled = await SendLaterReconciler.lookUp(
        storedPending,
        seeded.chat,
        fetch: (_) async => throw fakeResp({'status': 404, 'message': 'Message does not exist!'}, status: 404),
      );
      expect(canceled, isNotNull);
      expect(canceled!.message.dateDeleted, isNotNull);

      // 500 error -> null (leaves pending message untouched)
      final serverErr = await SendLaterReconciler.lookUp(
        storedPending,
        seeded.chat,
        fetch: (_) async => throw fakeResp({'status': 500, 'message': 'Internal error'}, status: 500),
      );
      expect(serverErr, isNull);
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 6. tempGuid Collision / Dedup & SendData Value Contract
  // ═══════════════════════════════════════════════════════════════════════════

  group('tempGuid dedup / stale cleanup & SendData contract', () {
    test('cleans up stale temp row when socket already inserted real GUID without matching tempGuid', () async {
      final seeded = await seedActiveChat(guid: chatAGuid);
      final gate = server.gate('POST', '/api/v1/message/text', once: true);
      final done = Completer<void>();

      final sentAt = DateTime.utc(2026, 4, 4, 9, 0);
      final msg = makeTextMessage('Dedup me', dateCreated: sentAt);
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
      final tempGuid = msg.guid!;
      await gate.arrived;

      // Simulate another path (e.g. sync or socket without tempGuid) inserting the real GUID
      // directly into DB BEFORE the HTTP response returns, leaving the temp row behind.
      const realGuid = 'REAL-DEDUP-COLLISION-1';
      await MessageRepo.upsertMessage(
        Message(
          guid: realGuid,
          chatId: seeded.chat.id,
          text: 'Dedup me',
          isFromMe: true,
          dateCreated: sentAt,
          dateDelivered: sentAt.add(const Duration(seconds: 2)),
          isDelivered: true,
        ),
      );
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(2));

      // Now HTTP response arrives with the same realGuid (and older/null dateDelivered)
      gate.releaseWith(
        MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: realGuid,
            chatGuid: chatAGuid,
            text: 'Dedup me',
            isFromMe: true,
            dateCreatedMs: sentAt.millisecondsSinceEpoch,
            dateDeliveredMs: null,
            tempGuid: tempGuid,
          ),
        }),
      );
      await done.future;

      // Stale temp row MUST be deleted; single real row preserved with newer dateDelivered intact
      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      final remaining = await MessageRepo.getMessagesForChat(seeded.chat.id!);
      expect(remaining, hasLength(1));
      expect(remaining.single.guid, realGuid);
      expect(remaining.single.dateDelivered?.millisecondsSinceEpoch, sentAt.add(const Duration(seconds: 2)).millisecondsSinceEpoch);
      expect(seeded.msgSvc.struct.getMessage(tempGuid), isNull);
      expect(ChatsSvc.getChatState(chatAGuid)?.latestMessage.value?.guid, realGuid);
    });

    test('SendData preserves all fields and defaults accurately for text, reply, effect, and audio sends', () {
      final audioFile = PlatformFile(name: 'clip.m4a', bytes: Uint8List.fromList([1, 2]), size: 2);
      final audioSend = SendData(attachments: [audioFile], text: '', subject: '', isAudioMessage: true);
      expect(audioSend.isAudioMessage, isTrue);
      expect(audioSend.attachments, hasLength(1));
      expect(audioSend.runs, isEmpty);
      expect(audioSend.replyGuid, isNull);
      expect(audioSend.replyPart, isNull);
      expect(audioSend.effectId, isNull);

      final richSend = SendData(
        attachments: const [],
        text: 'Hello @Alice',
        runs: [
          Run(range: [6, 6], attributes: Attributes(mention: 'alice@example.com')),
        ],
        subject: 'Greeting',
        replyGuid: 'PARENT-99',
        replyPart: 1,
        effectId: 'com.apple.MobileSMS.expressivesend.confetti',
      );
      expect(richSend.isAudioMessage, isFalse);
      expect(richSend.subject, 'Greeting');
      expect(richSend.replyGuid, 'PARENT-99');
      expect(richSend.replyPart, 1);
      expect(richSend.runs.single.attributes?.mention, 'alice@example.com');
    });
  });
}
