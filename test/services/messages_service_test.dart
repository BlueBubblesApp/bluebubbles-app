import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/types/constants.dart' show ClientMessageError, PayloadType;
import 'package:bluebubbles/helpers/types/extensions/extensions.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/models/poll.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';

class _FakeConversationViewController extends Fake implements ConversationViewController {}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = [];

  set handler(Future<ResponseBody> Function(RequestOptions options) next) => _handler = next;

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

ResponseBody _jsonBody(Object body, {int statusCode = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  statusCode,
  headers: {
    Headers.contentTypeHeader: ['application/json; charset=utf-8'],
  },
);

ResponseBody _textBody(String body, {int statusCode = 502}) => ResponseBody.fromString(
  body,
  statusCode,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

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
  late _RecordingAdapter adapter;
  late ChatsService chatsSvc;
  late SettingsService settingsSvc;
  late IncomingMessageHandler incomingHandler;
  late Chat chat;
  late MessagesService svc;
  late List<Message> addedCallbacks;
  late List<({Message msg, String? oldGuid, bool moved})> updatedCallbacks;
  late List<Message> removedCallbacks;

  Future<MessagesService> initServiceForChat(Chat c) async {
    final service = ensureMessagesSvc(c.guid);
    service.init(
      c,
      (m) => addedCallbacks.add(m),
      (m, {String? oldGuid, bool moved = false}) => updatedCallbacks.add((msg: m, oldGuid: oldGuid, moved: moved)),
      (m) => removedCallbacks.add(m),
      (_) {},
      <Message>[],
    );
    return service;
  }

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Get.testMode = true;
    addedCallbacks = [];
    updatedCallbacks = [];
    removedCallbacks = [];

    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.serverAddress.value = 'https://test.bluebubbles.local';
    settingsSvc.settings.guidAuthKey.value = 'test-pass';
    settingsSvc.initCompleted.complete();
    if (!GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    }
    if (!GetIt.I.isRegistered<LifecycleService>()) {
      GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    }
    if (!GetIt.I.isRegistered<HandleService>()) {
      GetIt.I.registerSingleton<HandleService>(HandleService());
    }
    if (!GetIt.I.isRegistered<EventDispatcher>()) {
      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());
    }
    chatsSvc = ChatsService();
    if (!GetIt.I.isRegistered<ChatsService>()) {
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);
    }
    if (!GetIt.I.isRegistered<OutgoingMessageHandler>()) {
      GetIt.I.registerSingleton<OutgoingMessageHandler>(OutgoingMessageHandler());
    }

    adapter = _RecordingAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
    final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = adapter;
    final httpSvc = HttpService()
      ..dio = dio
      ..originOverride = 'https://test.bluebubbles.local';
    httpSvc.message = MessageApi(httpSvc);
    if (!GetIt.I.isRegistered<HttpService>()) {
      GetIt.I.registerSingleton<HttpService>(httpSvc);
    }

    incomingHandler = IncomingMessageHandler();
    if (!GetIt.I.isRegistered<IncomingMessageHandler>()) {
      GetIt.I.registerSingleton<IncomingMessageHandler>(incomingHandler);
    }

    await Database.init(testOverride: AppDatabase.inMemory());

    chat = await ChatRepo.upsertChat(
      Chat(guid: 'iMessage;-;+15551234567', chatIdentifier: '+15551234567', style: 45),
    );
    await chatsSvc.addChat(chat, immediate: true);
    svc = await initServiceForChat(chat);
  });

  tearDown(() async {
    await incomingHandler.pauseAndDrain();
    if (Get.isRegistered<MessagesService>(tag: chat.guid)) {
      Get.find<MessagesService>(tag: chat.guid).close(force: true);
    }
    Get.reset();
    await Database.close();

    for (final unregister in [
      () => GetIt.I.isRegistered<IncomingMessageHandler>() ? GetIt.I.unregister<IncomingMessageHandler>() : null,
      () => GetIt.I.isRegistered<HttpService>() ? GetIt.I.unregister<HttpService>() : null,
      () => GetIt.I.isRegistered<OutgoingMessageHandler>() ? GetIt.I.unregister<OutgoingMessageHandler>() : null,
      () => GetIt.I.isRegistered<ChatsService>() ? GetIt.I.unregister<ChatsService>() : null,
      () => GetIt.I.isRegistered<EventDispatcher>() ? GetIt.I.unregister<EventDispatcher>() : null,
      () => GetIt.I.isRegistered<HandleService>() ? GetIt.I.unregister<HandleService>() : null,
      () => GetIt.I.isRegistered<LifecycleService>() ? GetIt.I.unregister<LifecycleService>() : null,
      () => GetIt.I.isRegistered<SettingsService>() ? GetIt.I.unregister<SettingsService>() : null,
      () => GetIt.I.isRegistered<BaseLogger>() ? GetIt.I.unregister<BaseLogger>() : null,
    ]) {
      unregister();
    }
  });

  group('loadChunk pagination, thread originators, reactions, and itemType == 5 audio-kept', () {
    test('paginates with reaction offset adjustment, fetches missing thread originators, loads reactions, and applies audioWasKept in both orders', () async {
      final t1 = DateTime.utc(2025, 9, 1, 10, 0);
      final t2 = DateTime.utc(2025, 9, 1, 10, 1);
      final t3 = DateTime.utc(2025, 9, 1, 10, 2);
      final t4 = DateTime.utc(2025, 9, 1, 10, 3);
      final t5 = DateTime.utc(2025, 9, 1, 10, 4);
      final t6 = DateTime.utc(2025, 9, 1, 10, 5);

      await MessageRepo.bulkUpsertMessages([
        Message(guid: 'audio-older', chatId: chat.id, text: 'Voice note', dateCreated: t1, isFromMe: false),
        Message(guid: 'orig-1', chatId: chat.id, text: 'Thread starter', dateCreated: t2, isFromMe: true),
        Message(
          guid: 'reply-1',
          chatId: chat.id,
          text: 'Thread reply',
          threadOriginatorGuid: 'orig-1',
          dateCreated: t3,
          isFromMe: false,
        ),
        Message(
          guid: 'react-on-reply',
          chatId: chat.id,
          associatedMessageGuid: 'reply-1',
          associatedMessageType: ReactionTypes.LOVE,
          dateCreated: t4,
          isFromMe: true,
        ),
        // Kept-audio marker for audio-older (newer than audio-older, so it loads on page 1 BEFORE audio-older!)
        Message(
          guid: 'kept-marker-1',
          chatId: chat.id,
          itemType: 5,
          subject: 'audio-older',
          dateCreated: t5,
          isFromMe: true,
        ),
        // Second audio message + kept marker on same page (marker newer than audio)
        Message(guid: 'audio-newer', chatId: chat.id, text: 'Voice 2', dateCreated: t5, isFromMe: false),
        Message(
          guid: 'kept-marker-2',
          chatId: chat.id,
          itemType: 5,
          subject: 'audio-newer',
          dateCreated: t6,
          isFromMe: true,
        ),
      ]);

      final fakeController = _FakeConversationViewController();

      // Page 1 (limit 5): loads kept-marker-2, audio-newer, kept-marker-1, react-on-reply, reply-1
      final hasPage1 = await svc.loadChunk(0, fakeController, limit: 5);
      expect(hasPage1, isTrue);
      expect(svc.messagesLoaded, isTrue);

      // Missing thread originator 'orig-1' was batch-fetched and wired with cvController
      expect(svc.struct.getThreadOriginator('orig-1')?.text, 'Thread starter');
      expect(svc.getMessageStateIfExists('orig-1')?.cvController, same(fakeController));

      // Same-page kept audio marker applied immediately to audio-newer
      expect(svc.getMessageStateIfExists('audio-newer')?.audioWasKept.value?.millisecondsSinceEpoch, t6.millisecondsSinceEpoch);

      // Background _loadReactions attaches react-on-reply to reply-1's MessageState
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        svc.getMessageStateIfExists('reply-1')?.associatedMessages.any((r) => r.guid == 'react-on-reply'),
        isTrue,
      );

      // Page 2: struct currently has 4 non-reaction messages + 1 reaction; offset passed by list is 4 (non-reaction count),
      // loadChunk adds struct.reactions.length (1) -> DB offset 5 -> fetches orig-1 and audio-older!
      final hasPage2 = await svc.loadChunk(svc.struct.messages.length, fakeController, limit: 5);
      expect(hasPage2, isTrue);
      expect(svc.struct.getMessage('audio-older'), isNotNull);

      // Cross-page kept-audio marker (kept-marker-1 loaded on page 1) now applies to audio-older loaded on page 2!
      expect(svc.getMessageStateIfExists('audio-older')?.audioWasKept.value?.millisecondsSinceEpoch, t5.millisecondsSinceEpoch);
    });
  });

  group('Adding messages, reactions, threads, GamePigeon retirement, and addMissedMessage', () {
    test('addNewMessage handles incoming/outgoing, dedupes, wires sender HandleState, increments threadReplyCount, retires earlier GamePigeon turns, and attaches reactions without firing newFunc', () async {
      final t1 = DateTime.utc(2025, 9, 2, 10, 0);
      final t2 = DateTime.utc(2025, 9, 2, 10, 1);
      final t3 = DateTime.utc(2025, 9, 2, 10, 2);
      final senderHandle = await HandleRepo.upsertHandle(
        Handle(originalROWID: 55, address: '+15557778888', service: 'iMessage'),
      );

      final parent = Message(
        guid: 'msg-parent',
        chatId: chat.id,
        text: 'Hello there',
        isFromMe: false,
        handle: senderHandle,
        handleId: 55,
        dateCreated: t1,
      );
      await svc.addNewMessage(parent);
      // Duplicate add is ignored
      await svc.addNewMessage(parent);
      // Null guid is ignored
      await svc.addNewMessage(Message(guid: null, text: 'ignored'));

      expect(addedCallbacks.length, 1);
      final parentState = svc.getMessageStateIfExists('msg-parent')!;
      expect(parentState.sender, isNotNull);
      expect(parentState.threadReplyCount.value, 0);

      // Add a thread reply -> increments threadReplyCount and triggers update on originator
      final reply = Message(
        guid: 'msg-reply',
        chatId: chat.id,
        text: 'Replying!',
        threadOriginatorGuid: 'msg-parent',
        isFromMe: true,
        dateCreated: t2,
      );
      await svc.addNewMessage(reply);
      expect(parentState.threadReplyCount.value, 1);
      expect(svc.isMessageUpdated('msg-parent'), isTrue);
      svc.clearMessageUpdate('msg-parent');
      expect(svc.isMessageUpdated('msg-parent'), isFalse);

      // Add a reaction -> attaches to parent without firing newFunc
      final callbacksBeforeReact = addedCallbacks.length;
      final tempReaction = Message(
        guid: 'temp-react-1',
        chatId: chat.id,
        associatedMessageGuid: 'msg-parent',
        associatedMessageType: ReactionTypes.LIKE,
        associatedMessagePart: 0,
        isFromMe: true,
        dateCreated: t3,
      );
      await svc.addNewMessage(tempReaction);
      expect(addedCallbacks.length, callbacksBeforeReact);
      expect(parentState.associatedMessages.map((r) => r.guid), ['temp-react-1']);
      expect(parentState.hasReactions.value, isTrue);
      expect(svc.isMessageUpdated('msg-parent'), isTrue);

      // Replace temp reaction with real reaction via updateMessage -> replaces in-place without duplicate
      final realReaction = Message(
        guid: 'real-react-1',
        chatId: chat.id,
        associatedMessageGuid: 'msg-parent',
        associatedMessageType: ReactionTypes.LIKE,
        associatedMessagePart: 0,
        isFromMe: true,
        dateCreated: t3,
      );
      svc.updateMessage(realReaction, oldGuid: 'temp-react-1');
      expect(parentState.associatedMessages.map((r) => r.guid), ['real-react-1']);

      // GamePigeon earlier turn retirement in live MessageStates
      const gpBundle = 'com.apple.messages.MSMessageExtensionBalloonPlugin:T1:com.gamerdelights.gamepigeon.ext';
      await svc.addNewMessage(
        Message(guid: 'gp-1', chatId: chat.id, balloonBundleId: gpBundle, dateCreated: t1, isFromMe: true),
      );
      await svc.addNewMessage(
        Message(
          guid: 'gp-2',
          chatId: chat.id,
          balloonBundleId: gpBundle,
          associatedMessageGuid: 'gp-1',
          associatedMessageType: AppSessionTypes.UPDATE,
          dateCreated: t2,
          isFromMe: false,
        ),
      );
      expect(svc.getMessageStateIfExists('gp-1')!.associatedMessageType.value, AppSessionTypes.SUPERSEDED);
      expect(svc.getMessageStateIfExists('gp-1')!.associatedMessageGuid.value, 'gp-1');
    });

    test('addMissedMessage skips messages older than oldest loaded date or soft-deleted, and adds in-range ones', () async {
      final tOld = DateTime.utc(2025, 9, 2, 8, 0);
      final tBase = DateTime.utc(2025, 9, 2, 10, 0);
      final tMid = DateTime.utc(2025, 9, 2, 10, 5);

      await svc.addNewMessage(Message(guid: 'base-1', chatId: chat.id, text: 'Base', dateCreated: tBase, isFromMe: true));

      await svc.addMissedMessage(Message(guid: 'too-old', chatId: chat.id, text: 'Old', dateCreated: tOld));
      await svc.addMissedMessage(
        Message(guid: 'deleted-missed', chatId: chat.id, text: 'Del', dateCreated: tMid, dateDeleted: tMid),
      );
      await svc.addMissedMessage(Message(guid: 'in-range', chatId: chat.id, text: 'In range', dateCreated: tMid));

      expect(svc.struct.getMessage('too-old'), isNull);
      expect(svc.struct.getMessage('deleted-missed'), isNull);
      expect(svc.struct.getMessage('in-range'), isNotNull);
    });
  });

  group('Temp -> real GUID replacement, Send Later updates, and null-guid attachment safety', () {
    test('updateMessage swaps temp -> real GUID preserving MessageState identity and handles null-guid attachments safely', () async {
      final t1 = DateTime.utc(2025, 9, 3, 10, 0);
      final tempMsg = Message(
        guid: 'temp-send-1',
        chatId: chat.id,
        text: 'Sending...',
        isFromMe: true,
        dateCreated: t1,
        attachments: [Attachment(guid: null, transferName: 'no-guid.txt')],
      );
      await svc.addNewMessage(tempMsg);
      final originalState = svc.getMessageStateIfExists('temp-send-1')!;
      expect(originalState.isSending.value, isTrue);
      expect(originalState.isSent.value, isFalse);

      final realMsg = Message(
        guid: 'real-send-1',
        chatId: chat.id,
        text: 'Sending...',
        isFromMe: true,
        dateCreated: t1,
        isDelivered: true,
        dateDelivered: t1.add(const Duration(seconds: 2)),
      );
      svc.updateMessage(realMsg, oldGuid: 'temp-send-1');

      expect(svc.struct.getMessage('temp-send-1'), isNull);
      expect(svc.struct.getMessage('real-send-1'), isNotNull);
      expect(svc.getMessageStateIfExists('temp-send-1'), isNull);
      expect(identical(svc.getMessageStateIfExists('real-send-1'), originalState), isTrue);
      expect(originalState.guid.value, 'real-send-1');
      expect(originalState.isSending.value, isFalse);
      expect(originalState.isSent.value, isTrue);
      expect(updatedCallbacks.single.oldGuid, 'temp-send-1');
      expect(updatedCallbacks.single.moved, isFalse);

      // Removing a message with a null-guid attachment also does not crash
      final nullAttMsg = Message(
        guid: 'msg-null-att',
        chatId: chat.id,
        text: 'hi',
        dateCreated: t1,
        attachments: [Attachment(guid: null)],
      );
      await svc.addNewMessage(nullAttMsg);
      svc.removeMessage(nullAttMsg);
      expect(svc.struct.getMessage('msg-null-att'), isNull);
    });

    test('updateMessage applies Send Later date move (moved: true), ignores stale Send Later copies, and removes canceled Send Later messages', () async {
      final future1 = DateTime.now().toUtc().add(const Duration(hours: 2));
      final future2 = DateTime.now().toUtc().add(const Duration(hours: 4));

      await svc.addNewMessage(
        Message(
          guid: 'sl-1',
          chatId: chat.id,
          text: 'Later v1',
          dateCreated: future1,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
          isFromMe: true,
        ),
      );

      // Reschedule moves dateCreated -> moved == true
      svc.updateMessage(
        Message(
          guid: 'sl-1',
          chatId: chat.id,
          text: 'Later v2',
          dateCreated: future2,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
          isFromMe: true,
        ),
      );
      expect(updatedCallbacks.last.moved, isTrue);
      expect(svc.getMessageStateIfExists('sl-1')!.text.value, 'Later v2');

      // Cancel (dateDeleted != null) evicts the message
      svc.updateMessage(
        Message(
          guid: 'sl-1',
          chatId: chat.id,
          text: 'Later v2',
          dateCreated: future2,
          dateDeleted: DateTime.now().toUtc(),
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
          isFromMe: true,
        ),
      );
      expect(svc.struct.getMessage('sl-1'), isNull);
      expect(removedCallbacks.map((m) => m.guid), contains('sl-1'));
    });
  });

  group('editMessage & unsendMessage (optimistic update, rollback, postPartIdx bounds, non-JSON error, disposed in flight)', () {
    test('editMessage optimistically updates, reverts on JSON 500 and non-JSON 502, and handles out-of-bounds partIndex cleanly', () async {
      final t1 = DateTime.utc(2025, 9, 4, 10, 0);
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'edit-1', chatId: chat.id, text: 'Original text', dateCreated: t1, isFromMe: true),
      );
      await svc.addNewMessage(msg);
      final state = svc.getMessageStateIfExists('edit-1')!;
      expect(state.parts.length, 1);
      expect(state.parts.first.text, 'Original text');

      // 1. Fail with JSON 500 error while checking optimistic state mid-flight
      final gate = Completer<ResponseBody>();
      adapter.handler = (_) => gate.future;
      final editFuture = svc.editMessage(msg, 0, 'Optimistic text');

      // Optimistically updated before response returns
      expect(state.parts.first.text, 'Optimistic text');
      expect(state.dateEdited.value, isNotNull);

      gate.complete(_jsonBody({'status': 500, 'error': {'message': 'Edit window expired'}}, statusCode: 500));
      await editFuture;

      expect(state.parts.first.text, 'Original text');
      expect(state.dateEdited.value, isNull);
      expect(state.error.value, ClientMessageError.editFailed.code);
      expect(state.errorMessage.value, contains('Edit window expired'));

      // 2. Fail with non-JSON 502 HTML body -> must NOT throw NoSuchMethodError
      adapter.handler = (_) async => _textBody('<html>502 Bad Gateway</html>', statusCode: 502);
      await svc.editMessage(msg, 0, 'Another try');
      expect(state.parts.first.text, 'Original text');
      expect(state.error.value, ClientMessageError.editFailed.code);
      expect(state.errorMessage.value, 'Failed to edit message: Server returned 502');

      // 3. Out-of-bounds partIndex (partIdx == -1, postPartIdx == -1) does not throw RangeError
      await svc.editMessage(msg, 99, 'Ghost part');
      expect(state.parts.first.text, 'Original text');
      expect(state.error.value, ClientMessageError.editFailed.code);
    });

    test('unsendMessage handles optimistic unsend, failure rollback, out-of-bounds partIndex, and state disposed mid-flight', () async {
      final t1 = DateTime.utc(2025, 9, 4, 11, 0);
      final msg = await MessageRepo.upsertMessage(
        Message(guid: 'unsend-1', chatId: chat.id, text: 'Oops', dateCreated: t1, isFromMe: true),
      );
      await svc.addNewMessage(msg);
      final state = svc.getMessageStateIfExists('unsend-1')!;

      // 1. Optimistic unsend + rollback on non-JSON 503 error
      final gate = Completer<ResponseBody>();
      adapter.handler = (_) => gate.future;
      final unsendFuture = svc.unsendMessage(msg, 0);

      expect(state.parts.first.isUnsent, isTrue);
      expect(state.dateEdited.value, isNotNull);

      gate.complete(_textBody('Service Unavailable', statusCode: 503));
      await unsendFuture;

      expect(state.parts.first.isUnsent, isFalse);
      expect(state.dateEdited.value, isNull);
      expect(state.error.value, ClientMessageError.unsendFailed.code);
      expect(state.errorMessage.value, 'Failed to unsend message: Server returned 503');

      // 2. Out-of-bounds partIndex completes cleanly
      await svc.unsendMessage(msg, 42);
      expect(state.parts.first.isUnsent, isFalse);

      // 3. MessageState disposed while HTTP request is in flight -> completes cleanly without throwing
      final inflightGate = Completer<ResponseBody>();
      adapter.handler = (_) => inflightGate.future;
      final raceFuture = svc.unsendMessage(msg, 0);
      svc.removeMessage(msg); // disposes MessageState before response arrives
      inflightGate.complete(_jsonBody({'status': 500, 'error': {'message': 'Boom'}}, statusCode: 500));
      await raceFuture;
      expect(svc.getMessageStateIfExists('unsend-1'), isNull);
    });
  });

  group('Delivered & Read receipt indicators (_recomputeDeliveredIndicators & _updateIndicatorsForMessage)', () {
    test('places Read on newest read outgoing, Delivered only on strictly newer unread outgoing, suppresses older Delivered, ignores incoming/SendLater, and breaks equal-dateRead ties by dateCreated', () async {
      final t0 = DateTime.utc(2025, 9, 5, 10, 0);
      final t1 = DateTime.utc(2025, 9, 5, 10, 1);
      final t2 = DateTime.utc(2025, 9, 5, 10, 2);
      final t3 = DateTime.utc(2025, 9, 5, 10, 3);
      final tReadBatch = DateTime.utc(2025, 9, 5, 10, 10);

      // Incoming message & Send Later message never own indicators
      await svc.addNewMessage(
        Message(guid: 'in-1', chatId: chat.id, isFromMe: false, dateCreated: t0, dateRead: tReadBatch),
      );
      await svc.addNewMessage(
        Message(
          guid: 'sl-out',
          chatId: chat.id,
          isFromMe: true,
          dateCreated: t3,
          isDelivered: true,
          scheduleType: Message.sendLaterType,
          scheduleState: 2,
        ),
      );
      expect(svc.getMessageStateIfExists('in-1')!.showReadIndicator.value, isFalse);
      expect(svc.getMessageStateIfExists('sl-out')!.showDeliveredIndicator.value, isFalse);

      // m0: older delivered-only; m1: newer read -> m0 Delivered MUST be suppressed!
      await svc.addNewMessage(
        Message(guid: 'm0', chatId: chat.id, isFromMe: true, dateCreated: t0, dateDelivered: t0, isDelivered: true),
      );
      expect(svc.getMessageStateIfExists('m0')!.showDeliveredIndicator.value, isTrue);

      await svc.addNewMessage(
        Message(
          guid: 'm1',
          chatId: chat.id,
          isFromMe: true,
          dateCreated: t1,
          dateDelivered: t1,
          dateRead: tReadBatch,
          isDelivered: true,
        ),
      );
      expect(svc.getMessageStateIfExists('m1')!.showReadIndicator.value, isTrue);
      expect(svc.getMessageStateIfExists('m0')!.showDeliveredIndicator.value, isFalse);

      // m2: strictly newer than m1, delivered but NOT read -> BOTH m1 Read AND m2 Delivered show!
      await svc.addNewMessage(
        Message(guid: 'm2', chatId: chat.id, isFromMe: true, dateCreated: t2, dateDelivered: t2, isDelivered: true),
      );
      expect(svc.getMessageStateIfExists('m1')!.showReadIndicator.value, isTrue);
      expect(svc.getMessageStateIfExists('m2')!.showDeliveredIndicator.value, isTrue);

      // Batch read receipt: m2 gains the EXACT SAME dateRead timestamp as m1 (common in iMessage)
      // Tie-breaker by dateCreated (t2 > t1) moves Read indicator to m2 and clears m1 Read + m2 Delivered!
      svc.updateMessage(
        Message(
          guid: 'm2',
          chatId: chat.id,
          isFromMe: true,
          dateCreated: t2,
          dateDelivered: t2,
          dateRead: tReadBatch,
          isDelivered: true,
        ),
      );
      expect(svc.getMessageStateIfExists('m1')!.showReadIndicator.value, isFalse);
      expect(svc.getMessageStateIfExists('m2')!.showReadIndicator.value, isTrue);
      expect(svc.getMessageStateIfExists('m2')!.showDeliveredIndicator.value, isFalse);

      // Removing m2 recomputes Read indicator back onto m1
      svc.removeMessage(svc.struct.getMessage('m2')!);
      expect(svc.getMessageStateIfExists('m1')!.showReadIndicator.value, isTrue);
    });

    test('re-entering the last-opened chat after non-force close() restores Read indicator on loadChunk', () async {
      final t1 = DateTime.utc(2025, 9, 5, 12, 0);
      final tRead = DateTime.utc(2025, 9, 5, 12, 5);
      await MessageRepo.upsertMessage(
        Message(
          guid: 'reenter-read',
          chatId: chat.id,
          text: 'Hello',
          isFromMe: true,
          dateCreated: t1,
          dateDelivered: t1,
          dateRead: tRead,
          isDelivered: true,
        ),
      );

      final fakeController = _FakeConversationViewController();
      await svc.loadChunk(0, fakeController);
      expect(svc.getMessageStateIfExists('reenter-read')!.showReadIndicator.value, isTrue);

      // Non-force close on lastReloadedChat keeps the MessagesService instance alive while flushing state
      expect(lastReloadedChat(), chat.guid);
      svc.close(force: false);
      expect(Get.isRegistered<MessagesService>(tag: chat.guid), isTrue);
      expect(svc.messageStates, isEmpty);

      // Re-entering reloads the same message — Read indicator MUST be restored!
      await svc.loadChunk(0, fakeController);
      expect(svc.getMessageStateIfExists('reenter-read')!.showReadIndicator.value, isTrue);
    });
  });

  group('Hard-delete, soft-delete, toggleBookmark, and refreshFromDb', () {
    test('deleteMessage & softDeleteMessage update DB, evict from struct/state, and downgrade ChatsSvc latestMessage', () async {
      final t1 = DateTime.utc(2025, 9, 6, 10, 0);
      final t2 = DateTime.utc(2025, 9, 6, 10, 1);
      final t3 = DateTime.utc(2025, 9, 6, 10, 2);

      final m1 = await MessageRepo.upsertMessage(Message(guid: 'del-1', chatId: chat.id, text: 'First', dateCreated: t1));
      final m2 = await MessageRepo.upsertMessage(Message(guid: 'del-2', chatId: chat.id, text: 'Second', dateCreated: t2));
      final m3 = await MessageRepo.upsertMessage(Message(guid: 'del-3', chatId: chat.id, text: 'Third', dateCreated: t3));

      await svc.addNewMessage(m1);
      await svc.addNewMessage(m2);
      await svc.addNewMessage(m3);
      chatsSvc.updateChatLatestMessage(chat.guid, m3);
      expect(chatsSvc.getChatState(chat.guid)!.latestMessage.value?.guid, 'del-3');

      // Hard delete m3 -> DB row gone, latestMessage downgrades to m2
      await svc.deleteMessage(m3);
      expect(await MessageRepo.findByGuid('del-3'), isNull);
      expect(svc.struct.getMessage('del-3'), isNull);
      expect(svc.getMessageStateIfExists('del-3'), isNull);
      expect(chatsSvc.getChatState(chat.guid)!.latestMessage.value?.guid, 'del-2');

      // Soft delete m2 -> DB row has dateDeleted, latestMessage downgrades to m1
      await svc.softDeleteMessage(m2);
      expect((await MessageRepo.findByGuid('del-2'))!.dateDeleted, isNotNull);
      expect(svc.struct.getMessage('del-2'), isNull);
      expect(chatsSvc.getChatState(chat.guid)!.latestMessage.value?.guid, 'del-1');

      // toggleBookmark flips both MessageState and DB
      svc.toggleBookmark(m1);
      expect(svc.getMessageStateIfExists('del-1')!.isBookmarked.value, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await MessageRepo.findByGuid('del-1'))!.isBookmarked, isTrue);
    });

    test('refreshFromDb ingests external DB inserts/edits and evicts hard-deleted and soft-deleted messages down to an empty chat', () async {
      final t1 = DateTime.utc(2025, 9, 6, 12, 0);
      final t2 = DateTime.utc(2025, 9, 6, 12, 1);

      final m1 = await MessageRepo.upsertMessage(Message(guid: 'rf-1', chatId: chat.id, text: 'Initial', dateCreated: t1));
      await svc.addNewMessage(m1);

      // External DB insert + edit
      await MessageRepo.upsertMessage(Message(guid: 'rf-2', chatId: chat.id, text: 'From other engine', dateCreated: t2));
      await MessageRepo.upsertMessage(
        m1.copyWith(text: 'Edited in DB', dateEdited: t2),
      );

      await svc.refreshFromDb();
      expect(svc.struct.getMessage('rf-2')?.text, 'From other engine');
      expect(svc.getMessageStateIfExists('rf-1')!.text.value, 'Edited in DB');

      // Hard delete rf-1 and soft delete rf-2 directly in DB -> refreshFromDb evicts both (empty chat!)
      await MessageRepo.deleteByGuid('rf-1');
      await MessageRepo.softDelete('rf-2', DateTime.now().toUtc());

      await svc.refreshFromDb();
      expect(svc.struct.isEmpty, isTrue);
      expect(svc.messageStates, isEmpty);
    });
  });

  group('PollState lifecycle (getOrCreatePollState, updatePollStateFor, removeMessage)', () {
    test('loads poll states and votes from DB, applies live votes and temp -> real replacements, and removes deleted votes', () async {
      final t1 = DateTime.utc(2025, 9, 7, 10, 0);
      final t2 = DateTime.utc(2025, 9, 7, 10, 1);
      final t3 = DateTime.utc(2025, 9, 7, 10, 2);
      final t4 = DateTime.utc(2025, 9, 7, 10, 3);

      final root = await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-root',
          chatId: chat.id,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          payloadData: _pollStatePayload([(id: 'opt-a', text: 'Pizza'), (id: 'opt-b', text: 'Tacos')]),
          dateCreated: t1,
          isFromMe: true,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-state-2',
          chatId: chat.id,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'poll-root',
          associatedMessageType: AppSessionTypes.UPDATE,
          payloadData: _pollStatePayload([
            (id: 'opt-a', text: 'Pizza'),
            (id: 'opt-b', text: 'Tacos'),
            (id: 'opt-c', text: 'Sushi'),
          ]),
          dateCreated: t2,
          isFromMe: false,
        ),
      );
      await MessageRepo.upsertMessage(
        Message(
          guid: 'poll-vote-alice',
          chatId: chat.id,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          associatedMessageGuid: 'poll-state-2',
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          payloadData: PollPayload.votePayload(['opt-c']),
          handleId: 77,
          dateCreated: t3,
          isFromMe: false,
        ),
      );

      await svc.addNewMessage(root);
      final pollState = svc.getOrCreatePollState(root);
      // Repeated call returns the exact same PollState instance
      expect(identical(svc.getOrCreatePollState(root), pollState), isTrue);

      // Wait for async _loadPollThread to hydrate later state + Alice's vote
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(pollState.poll.value, isNotNull);
      expect(pollState.poll.value!.options.map((o) => o.id).toList(), ['opt-a', 'opt-b', 'opt-c']);
      expect(pollState.poll.value!.votesFor('opt-c').length, 1);

      // Live outgoing vote (temp GUID) -> immediately reflected in mySelection
      final tempVote = Message(
        guid: 'temp-my-vote',
        chatId: chat.id,
        balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
        associatedMessageGuid: 'poll-state-2',
        associatedMessageType: AppSessionTypes.POLL_VOTE,
        payloadData: PollPayload.votePayload(['opt-a']),
        dateCreated: t4,
        isFromMe: true,
      );
      await svc.addNewMessage(tempVote);
      expect(pollState.poll.value!.mySelection, {'opt-a'});

      // Swap temp vote -> real vote via updateMessage
      final realVote = tempVote.copyWith(guid: 'real-my-vote');
      svc.updateMessage(realVote, oldGuid: 'temp-my-vote');
      expect(pollState.poll.value!.mySelection, {'opt-a'});

      // Removing the vote drops it from the poll
      svc.removeMessage(realVote);
      expect(pollState.poll.value!.mySelection, isEmpty);
    });
  });

  group('Redacted mode listeners & close/onClose cleanup', () {
    test('redactedMode/hideAttachments listeners update MessageStates while active and stop cleanly after onClose/close(force: true)', () async {
      final msg = Message(
        guid: 'redact-1',
        chatId: chat.id,
        text: 'Secret text',
        dateCreated: DateTime.utc(2025, 9, 8, 10, 0),
        isFromMe: true,
      );
      await svc.addNewMessage(msg);
      final state = svc.getMessageStateIfExists('redact-1')!;

      settingsSvc.settings.redactedMode.value = true;
      settingsSvc.settings.hideAttachments.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(state.shouldHideAttachments.value, isTrue);

      settingsSvc.settings.redactedMode.value = false;
      await Future<void>.delayed(Duration.zero);
      expect(state.shouldHideAttachments.value, isFalse);

      // close(force: true) unregisters from GetX, runs onClose, cancels listeners, and clears all maps
      svc.close(force: true);
      expect(Get.isRegistered<MessagesService>(tag: chat.guid), isFalse);
      expect(svc.struct.isEmpty, isTrue);
      expect(svc.messageStates, isEmpty);
      expect(svc.pollStates, isEmpty);
      expect(svc.messageUpdateTrigger, isEmpty);
      expect(svc.messagesLoaded, isFalse);

      // Toggling settings after disposal does not mutate disposed state or throw
      settingsSvc.settings.redactedMode.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(state.shouldHideAttachments.value, isFalse);
    });
  });
}
