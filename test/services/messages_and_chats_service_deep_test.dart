import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show AttachmentUploadProgress;
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/isolate_actions.dart';
import 'package:bluebubbles/services/network/api/attachment_api.dart';
import 'package:bluebubbles/services/network/api/chat_api.dart';
import 'package:bluebubbles/services/network/api/message_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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

class _InlineGlobalIsolate extends GlobalIsolate {
  @override
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    final action = IsolateActons.actions[type];
    if (action == null) {
      throw StateError('No isolate action registered for $type');
    }
    return (await action(input)) as T;
  }

  @override
  void broadcast(IsolateRequestType type, dynamic input) {
    final action = IsolateActons.actions[type];
    if (action != null) {
      unawaited(action(input));
    }
  }

  @override
  void close() {}

  @override
  void stop({bool clearEventListeners = false, bool closeOutputStream = false}) {}
}

ResponseBody _jsonBody(Object body, {int statusCode = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  statusCode,
  headers: {
    Headers.contentTypeHeader: ['application/json; charset=utf-8'],
  },
);

ResponseBody _bytesBody(List<int> bytes, {int statusCode = 200, String contentType = 'application/octet-stream'}) =>
    ResponseBody.fromBytes(
      bytes,
      statusCode,
      headers: {
        Headers.contentTypeHeader: [contentType],
        Headers.contentLengthHeader: [bytes.length.toString()],
      },
    );

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

Future<Chat> _seedChat({
  required String guid,
  String? chatIdentifier,
  String? displayName,
  int style = 45,
  bool isPinned = false,
  int? pinIndex,
  bool isArchived = false,
  bool hasUnread = false,
  DateTime? latestMessageDate,
  String? latestMessageText,
  List<Handle> handles = const [],
}) async {
  final savedHandles = <Handle>[];
  for (final h in handles) {
    final saved = await HandleRepo.upsertHandle(h);
    savedHandles.add(saved);
  }
  final chat = await ChatRepo.upsertChat(
    Chat(
      guid: guid,
      chatIdentifier: chatIdentifier ?? guid,
      displayName: displayName,
      style: style,
      isPinned: isPinned,
      pinIndex: pinIndex,
      isArchived: isArchived,
      hasUnreadMessage: hasUnread,
      latestMessageDate: latestMessageDate,
      handles: savedHandles,
    ),
    syncHandles: savedHandles.isNotEmpty,
  );
  if (latestMessageText != null && latestMessageDate != null) {
    final msg = await MessageRepo.upsertMessage(
      Message(
        guid: 'msg-$guid',
        chatId: chat.id,
        text: latestMessageText,
        isFromMe: false,
        dateCreated: latestMessageDate,
      ),
    );
    await ChatRepo.updateLatestMessage(chat.id!, msg.id, latestMessageDate);
    chat.latestMessage = msg;
    chat.latestMessageId = msg.id;
    chat.latestMessageDate = latestMessageDate;
  }
  return chat;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ===========================================================================
  // PART 1: DEEP MessagesService TESTS
  // ===========================================================================
  group('MessagesService deep', () {
    late Directory tempDir;
    late _RecordingAdapter adapter;
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late FilesystemService filesystemSvc;
    late HandleService handleSvc;
    late ChatsService chatsSvc;
    late OutgoingMessageHandler outgoingHandler;
    late IncomingMessageHandler incomingHandler;
    late Chat chat;
    late MessagesService svc;
    late List<Message> addedCallbacks;
    late List<({Message msg, String? oldGuid, bool moved})> updatedCallbacks;
    late List<Message> removedCallbacks;

    MessagesService initServiceForChat(Chat c) {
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
      tempDir = await Directory.systemTemp.createTemp('bb_messages_deep_test_');
      Get.testMode = true;
      Get.reset();
      await GetIt.I.reset();
      // macOS capability preset enables local filesystem paths for attachment tests
      // without invoking mobile MethodChannels.
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      addedCallbacks = [];
      updatedCallbacks = [];
      removedCallbacks = [];

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://test.bluebubbles.local';
      settingsSvc.settings.guidAuthKey.value = 'test-pass';
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.settings.autoDownload.value = false;
      settingsSvc.settings.onlyWifiDownload.value = false;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      filesystemSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

      GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      await Database.init(testOverride: AppDatabase.inMemory());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      chatsSvc = ChatsService();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);

      outgoingHandler = OutgoingMessageHandler();
      GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingHandler);

      adapter = _RecordingAdapter((_) async => _jsonBody({'status': 200, 'data': {}}));
      final dio = Dio(
        BaseOptions(
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 5),
          sendTimeout: const Duration(seconds: 5),
        ),
      )..httpClientAdapter = adapter;
      final httpSvc = HttpService()
        ..dio = dio
        ..originOverride = 'https://test.bluebubbles.local';
      httpSvc.message = MessageApi(httpSvc);
      httpSvc.chat = ChatApi(httpSvc);
      httpSvc.attachment = AttachmentApi(httpSvc);
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      incomingHandler = IncomingMessageHandler();
      GetIt.I.registerSingleton<IncomingMessageHandler>(incomingHandler);

      // Reset GetX-managed singletons cleanly after Get.reset().
      AttachmentsSvc = Get.put(AttachmentsService());
      AttachmentDownloader = Get.put(AttachmentDownloadService());

      chat = await ChatRepo.upsertChat(
        Chat(guid: 'iMessage;-;+15551234567', chatIdentifier: '+15551234567', style: 45),
      );
      await chatsSvc.addChat(chat, immediate: true);
      svc = initServiceForChat(chat);
    });

    tearDown(() async {
      await incomingHandler.pauseAndDrain();
      if (Get.isRegistered<MessagesService>(tag: chat.guid)) {
        Get.find<MessagesService>(tag: chat.guid).close(force: true);
      }
      chatsSvc.close();
      handleSvc.close();
      Get.reset();
      await Database.close();
      setCapabilitiesForTesting(null);
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    group('Service registration lifecycle & disposal', () {
      test('maybeFindMessagesSvc, ensureMessagesSvc, registerMessagesSvc, MessagesSvc, and close(force) semantics', () async {
        const otherGuid = 'iMessage;-;+15559990001';

        expect(maybeFindMessagesSvc(otherGuid), isNull);
        expect(() => MessagesSvc(otherGuid), throwsStateError);

        // registerMessagesSvc registers custom instance and returns existing on duplicate call
        final custom = MessagesService(otherGuid);
        expect(identical(registerMessagesSvc(custom), custom), isTrue);
        expect(identical(maybeFindMessagesSvc(otherGuid), custom), isTrue);
        expect(identical(MessagesSvc(otherGuid), custom), isTrue);

        final second = MessagesService(otherGuid);
        expect(identical(registerMessagesSvc(second), custom), isTrue);
        expect(identical(ensureMessagesSvc(otherGuid), custom), isTrue);

        // When lastReloadedChat != otherGuid, non-force close deletes the GetX registration
        expect(lastReloadedChat(), chat.guid);
        custom.close(force: false);
        expect(maybeFindMessagesSvc(otherGuid), isNull);

        // When lastReloadedChat == tag, non-force close flushes state but keeps registration alive.
        // Clear the existing lastReloadedChat tag first (Get.put does not overwrite an existing tag).
        Get.delete<String>(tag: 'lastReloadedChat', force: true);
        final otherChat = await ChatRepo.upsertChat(Chat(guid: otherGuid, chatIdentifier: '+15559990001', style: 45));
        final reloadedSvc = initServiceForChat(otherChat);
        expect(lastReloadedChat(), otherGuid);
        await reloadedSvc.addNewMessage(
          Message(guid: 'temp-in-other', chatId: otherChat.id, text: 'hi', dateCreated: DateTime.now().toUtc()),
        );
        reloadedSvc.triggerMessageUpdate('temp-in-other');
        reloadedSvc.messagesLoaded = true;

        reloadedSvc.close(force: false);
        expect(identical(maybeFindMessagesSvc(otherGuid), reloadedSvc), isTrue);
        expect(reloadedSvc.struct.isEmpty, isTrue);
        expect(reloadedSvc.messageStates, isEmpty);
        expect(reloadedSvc.messageUpdateTrigger, isEmpty);
        expect(reloadedSvc.messagesLoaded, isFalse);

        // force: true always deletes the GetX registration even for lastReloadedChat
        reloadedSvc.close(force: true);
        expect(maybeFindMessagesSvc(otherGuid), isNull);
      });
    });

    group('reload(), lastReloadedChat tracking, and concurrent refreshFromDb coalescing/races', () {
      test('reload() resets messagesLoaded and registers lastReloadedChat when tag is cleared', () async {
        Get.delete<String>(tag: 'lastReloadedChat', force: true);
        expect(lastReloadedChat(), isNull);

        svc.messagesLoaded = true;
        svc.reload();
        expect(svc.messagesLoaded, isFalse);
        expect(lastReloadedChat(), chat.guid);
      });

      test('concurrent refreshFromDb calls coalesce into a single re-run and close() cancels an in-flight refresh cleanly', () async {
        final t1 = DateTime.utc(2025, 10, 1, 10, 0);
        final t2 = DateTime.utc(2025, 10, 1, 10, 1);
        final t3 = DateTime.utc(2025, 10, 1, 10, 2);

        final m1 = await MessageRepo.upsertMessage(Message(guid: 'coal-1', chatId: chat.id, text: 'One', dateCreated: t1));
        await svc.addNewMessage(m1);

        // Insert m2 externally and kick off two concurrent refreshFromDb() calls
        await MessageRepo.upsertMessage(Message(guid: 'coal-2', chatId: chat.id, text: 'Two', dateCreated: t2));
        final f1 = svc.refreshFromDb();
        // While f1 is in flight, insert m3 and request another refresh — must coalesce and pick up m3!
        await MessageRepo.upsertMessage(Message(guid: 'coal-3', chatId: chat.id, text: 'Three', dateCreated: t3));
        final f2 = svc.refreshFromDb();
        expect(identical(f1, f2), isTrue);

        await Future.wait([f1, f2]);
        expect(svc.struct.getMessage('coal-2'), isNotNull);
        expect(svc.struct.getMessage('coal-3'), isNotNull);

        // Close mid-refresh increments _loadGeneration so stale refresh aborts without mutating flushed state
        await MessageRepo.upsertMessage(
          Message(guid: 'coal-4', chatId: chat.id, text: 'Four', dateCreated: t3.add(const Duration(minutes: 1))),
        );
        final midCloseRefresh = svc.refreshFromDb();
        svc.close(force: false);
        await midCloseRefresh;
        expect(svc.struct.isEmpty, isTrue);
        expect(svc.messageStates, isEmpty);
      });
    });

    group('playPendingScreenEffect', () {
      test('respects effectMaxAge, dateDelivered recency fallback, active-chat guard, deduplication, and persists hasEffectPlayed', () async {
        final now = DateTime.now().toUtc();
        const balloons = 'com.apple.messages.effect.CKHappyBirthdayEffect';
        const slamBubble = 'com.apple.messages.effect.CKImpactEffect';

        // 1. Stale screen effect (> 72h old) does NOT play
        final stale = await MessageRepo.upsertMessage(
          Message(
            guid: 'fx-stale',
            chatId: chat.id,
            text: 'Old party',
            expressiveSendStyleId: balloons,
            dateCreated: now.subtract(const Duration(days: 10)),
            isFromMe: false,
          ),
        );
        await svc.addNewMessage(stale);
        chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);

        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 10));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(svc.getMessageStateIfExists('fx-stale')!.playScreenEffect.value, 0);

        // 2. Bubble effect is ignored by screen-effect auto-play
        final bubbleOnly = await MessageRepo.upsertMessage(
          Message(
            guid: 'fx-bubble',
            chatId: chat.id,
            text: 'Slam!',
            expressiveSendStyleId: slamBubble,
            dateCreated: now.subtract(const Duration(minutes: 5)),
            isFromMe: false,
          ),
        );
        await svc.addNewMessage(bubbleOnly);
        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 10));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(svc.getMessageStateIfExists('fx-bubble')!.playScreenEffect.value, 0);
        expect(svc.getMessageStateIfExists('fx-bubble')!.playEffectPart.value, isNull);

        // 3. Message with old dateCreated but recent dateDelivered counts as recent
        final recentViaDelivered = await MessageRepo.upsertMessage(
          Message(
            guid: 'fx-recent',
            chatId: chat.id,
            text: 'Happy Birthday!',
            expressiveSendStyleId: balloons,
            dateCreated: now.subtract(const Duration(days: 5)),
            dateDelivered: now.subtract(const Duration(minutes: 1)),
            isFromMe: false,
          ),
        );
        await svc.addNewMessage(recentViaDelivered);
        final state = svc.getMessageStateIfExists('fx-recent')!;

        // 4. Inactive chat (covered/dead) suppresses playback without flagging played
        chatsSvc.setActiveToDead();
        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 10));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(state.playScreenEffect.value, 0);
        expect(state.hasEffectPlayed.value, isFalse);

        // 5. Chat becomes inactive DURING the delay -> timer fires but bails out
        chatsSvc.setActiveToAlive();
        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 40));
        chatsSvc.setActiveToDead();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(state.playScreenEffect.value, 0);

        // 6. Active chat: repeated calls while scheduled don't restart delay; timer triggers effect once
        chatsSvc.setActiveToAlive();
        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 30));
        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 500)); // deduped while queued
        await Future<void>.delayed(const Duration(milliseconds: 55));
        expect(state.playScreenEffect.value, 1);

        // 7. Marking played updates state + persists to Drift DB, suppressing subsequent auto-play
        state.markEffectPlayed();
        expect(state.hasEffectPlayed.value, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect((await MessageRepo.findByGuid('fx-recent'))!.hasEffectPlayed, isTrue);

        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 10));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(state.playScreenEffect.value, 1);
      });

      test('close() cancels pending screen effect timer', () async {
        final now = DateTime.now().toUtc();
        final msg = Message(
          guid: 'fx-cancel',
          chatId: chat.id,
          text: 'Confetti!',
          expressiveSendStyleId: 'com.apple.messages.effect.CKConfettiEffect',
          dateCreated: now,
          isFromMe: false,
        );
        await svc.addNewMessage(msg);
        final state = svc.getMessageStateIfExists('fx-cancel')!;
        chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);

        svc.playPendingScreenEffect(delay: const Duration(milliseconds: 40));
        svc.close(force: false);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(state.playScreenEffect.value, 0);
      });
    });

    group('quotedBy reply-chain lookup edge cases', () {
      test('handles non-replies, missing originator, multi-part isolation, nested chains, and temp replies', () async {
        final t0 = DateTime.utc(2025, 10, 2, 10, 0);
        final t1 = DateTime.utc(2025, 10, 2, 10, 1);
        final t2 = DateTime.utc(2025, 10, 2, 10, 2);
        final t3 = DateTime.utc(2025, 10, 2, 10, 3);
        final t4 = DateTime.utc(2025, 10, 2, 10, 4);

        final plain = Message(guid: 'q-plain', chatId: chat.id, text: 'Not a reply', dateCreated: t0);
        expect(svc.quotedBy(plain), isNull);

        // Missing originator returns null when no prior replies exist
        final orphanReply = Message(
          guid: 'q-orphan-1',
          chatId: chat.id,
          text: 'Orphan 1',
          threadOriginatorGuid: 'missing-orig',
          threadOriginatorPart: '0:0:5',
          dateCreated: t1,
        );
        await svc.addNewMessage(orphanReply);
        settingsSvc.settings.repliesToPrevious.value = false;
        expect(svc.quotedBy(orphanReply), isNull);

        // Second reply under missing originator: with repliesToPrevious ON it quotes orphanReply!
        final orphanReply2 = Message(
          guid: 'q-orphan-2',
          chatId: chat.id,
          text: 'Orphan 2',
          threadOriginatorGuid: 'missing-orig',
          threadOriginatorPart: '0:0:5',
          dateCreated: t2,
        );
        await svc.addNewMessage(orphanReply2);
        settingsSvc.settings.repliesToPrevious.value = true;
        expect(svc.quotedBy(orphanReply2)?.guid, 'q-orphan-1');
        settingsSvc.settings.repliesToPrevious.value = false;
        expect(svc.quotedBy(orphanReply2), isNull);

        // Multi-part originator with replies on part 0 and part 1
        final orig = Message(guid: 'q-orig', chatId: chat.id, text: 'Multi-part root', dateCreated: t0);
        final p0r1 = Message(
          guid: 'q-p0-r1',
          chatId: chat.id,
          text: 'Part 0 reply 1',
          threadOriginatorGuid: 'q-orig',
          threadOriginatorPart: '0:0:4',
          dateCreated: t1,
        );
        final p1r1 = Message(
          guid: 'q-p1-r1',
          chatId: chat.id,
          text: 'Part 1 reply 1',
          threadOriginatorGuid: 'q-orig',
          threadOriginatorPart: '1:0:4',
          dateCreated: t2,
        );
        final p0r2 = Message(
          guid: 'q-p0-r2',
          chatId: chat.id,
          text: 'Part 0 reply 2',
          threadOriginatorGuid: 'q-orig',
          threadOriginatorPart: '0:0:4',
          dateCreated: t3,
        );
        final p0Temp = Message(
          guid: 'temp-q-p0-r3',
          chatId: chat.id,
          text: 'Sending reply 3',
          threadOriginatorGuid: 'q-orig',
          threadOriginatorPart: '0:0:4',
          dateCreated: t4,
          isFromMe: true,
        );
        await svc.addNewMessage(orig);
        await svc.addNewMessage(p0r1);
        await svc.addNewMessage(p1r1);
        await svc.addNewMessage(p0r2);
        await svc.addNewMessage(p0Temp);

        // repliesToPrevious == false -> every reply quotes the originator
        settingsSvc.settings.repliesToPrevious.value = false;
        expect(svc.quotedBy(p0r1)?.guid, 'q-orig');
        expect(svc.quotedBy(p0r2)?.guid, 'q-orig');
        expect(svc.quotedBy(p1r1)?.guid, 'q-orig');
        expect(svc.quotedBy(p0Temp)?.guid, 'q-orig');

        // repliesToPrevious == true -> chains within the same normalizedThreadPart, ignoring other parts
        settingsSvc.settings.repliesToPrevious.value = true;
        expect(svc.quotedBy(p0r1)?.guid, 'q-orig');
        expect(svc.quotedBy(p1r1)?.guid, 'q-orig'); // part 1 doesn't quote part 0's reply!
        expect(svc.quotedBy(p0r2)?.guid, 'q-p0-r1'); // part 0 skips part 1's reply!
        expect(svc.quotedBy(p0Temp)?.guid, 'q-p0-r2'); // temp reply quotes latest confirmed part-0 reply!
      });
    });

    group('Attachment transfer state lifecycle & download orchestration', () {
      test('upload start, progress clamping, error, rename, and send completion (HTTP-first, socket-first, multi-attachment)', () async {
        final t1 = DateTime.utc(2025, 10, 3, 10, 0);
        final tempAtt = Attachment(
          guid: 'temp-att-1',
          transferName: 'photo.jpg',
          mimeType: 'image/jpeg',
          totalBytes: 12,
          isOutgoing: true,
          isDownloaded: true,
        );
        final tempMsg = Message(
          guid: 'temp-msg-1',
          chatId: chat.id,
          text: '',
          isFromMe: true,
          dateCreated: t1,
          hasAttachments: true,
          attachments: [tempAtt],
        );

        // Stage local preview file at tempAtt.path
        final localPreview = File(tempAtt.path);
        await localPreview.parent.create(recursive: true);
        await localPreview.writeAsBytes([1, 2, 3, 4]);

        expect(svc.getAttachmentState('temp-msg-1', 'temp-att-1'), isNull);

        // 1. notifyAttachmentUploadStarted registers struct + MessageState + AttachmentState + uploadPreviewFile
        svc.notifyAttachmentUploadStarted(tempMsg, tempAtt);
        final attState = svc.getAttachmentState('temp-msg-1', 'temp-att-1')!;
        expect(attState.transferState.value, AttachmentTransferState.uploading);
        expect(attState.isSending.value, isTrue);
        expect(attState.uploadPreviewFile.value?.path, tempAtt.path);

        // 2. notifyAttachmentUploadProgress updates & clamps values
        svc.notifyAttachmentUploadProgress('temp-msg-1', 'temp-att-1', 0.45);
        expect(attState.uploadProgress.value, closeTo(0.45, 0.0001));
        svc.notifyAttachmentUploadProgress('temp-msg-1', 'temp-att-1', 2.5);
        expect(attState.uploadProgress.value, 1.0);
        svc.notifyAttachmentUploadProgress('temp-msg-1', 'temp-att-1', -0.5);
        expect(attState.uploadProgress.value, 0.0);

        // 3. notifyAttachmentTransferError transitions to error
        svc.notifyAttachmentTransferError('temp-msg-1', 'temp-att-1');
        expect(attState.transferState.value, AttachmentTransferState.error);
        expect(attState.hasError.value, isTrue);
        expect(attState.isSending.value, isFalse);

        // 4. renameAttachmentState re-keys state preserving instance identity (and no-ops on same GUID)
        svc.renameAttachmentState('temp-msg-1', 'temp-att-1', 'temp-att-1');
        expect(identical(svc.getAttachmentState('temp-msg-1', 'temp-att-1'), attState), isTrue);

        svc.renameAttachmentState('temp-msg-1', 'temp-att-1', 'temp-att-renamed');
        expect(svc.getAttachmentState('temp-msg-1', 'temp-att-1'), isNull);
        expect(identical(svc.getAttachmentState('temp-msg-1', 'temp-att-renamed'), attState), isTrue);
        expect(attState.guid.value, 'temp-att-renamed');

        // 5. notifyAttachmentSendComplete (HTTP-beats-socket): keeps temp key until updateMessage promotes it
        final resolvedAtt = Attachment(
          guid: 'real-att-1',
          transferName: 'photo.jpg',
          mimeType: 'image/jpeg',
          totalBytes: 12,
          isOutgoing: true,
          isDownloaded: true,
        );
        final realFile = File(resolvedAtt.path);
        await realFile.parent.create(recursive: true);
        await realFile.writeAsBytes([1, 2, 3, 4, 5, 6]);

        svc.notifyAttachmentSendComplete('temp-msg-1', 'real-msg-1', 'temp-att-renamed', resolvedAtt);
        // Still accessible under the temp key before updateMessage
        expect(identical(svc.getAttachmentState('temp-msg-1', 'temp-att-renamed'), attState), isTrue);
        expect(attState.transferState.value, AttachmentTransferState.complete);
        expect(attState.isDownloaded.value, isTrue);
        expect(attState.resolvedFile.value?.path, resolvedAtt.path);

        // updateMessage promotes temp-att-renamed -> real-att-1 deterministically
        final realMsg = Message(
          guid: 'real-msg-1',
          chatId: chat.id,
          text: '',
          isFromMe: true,
          dateCreated: t1,
          hasAttachments: true,
          attachments: [resolvedAtt],
        );
        svc.updateMessage(realMsg, oldGuid: 'temp-msg-1');
        expect(svc.getAttachmentState('real-msg-1', 'temp-att-renamed'), isNull);
        expect(identical(svc.getAttachmentState('real-msg-1', 'real-att-1'), attState), isTrue);

        // 6. Socket-beats-HTTP fallback: MessageState already moved to realMsgGuid
        final attA = Attachment(guid: 'temp-m2-a', transferName: 'a.txt', isOutgoing: true);
        final attB = Attachment(guid: 'temp-m2-b', transferName: 'b.txt', isOutgoing: true);
        final realMsg2 = Message(
          guid: 'real-msg-2',
          chatId: chat.id,
          isFromMe: true,
          dateCreated: t1,
          hasAttachments: true,
          attachments: [attA, attB],
        );
        await svc.addNewMessage(realMsg2);
        final stateA = svc.getAttachmentState('real-msg-2', 'temp-m2-a')!;
        final stateB = svc.getAttachmentState('real-msg-2', 'temp-m2-b')!;

        final realAttA = Attachment(guid: 'real-m2-a', transferName: 'a.txt', isOutgoing: true, isDownloaded: true);
        final realAttB = Attachment(guid: 'real-m2-b', transferName: 'b.txt', isOutgoing: true, isDownloaded: true);
        svc.notifyAttachmentSendComplete('temp-msg-2-gone', 'real-msg-2', 'temp-m2-a', realAttA);
        svc.notifyAttachmentSendComplete('temp-msg-2-gone', 'real-msg-2', 'temp-m2-b', realAttB);

        svc.updateMessage(realMsg2.copyWith(attachments: [realAttA, realAttB]));
        expect(identical(svc.getAttachmentState('real-msg-2', 'real-m2-a'), stateA), isTrue);
        expect(identical(svc.getAttachmentState('real-msg-2', 'real-m2-b'), stateB), isTrue);
        expect(stateA.transferState.value, AttachmentTransferState.complete);
        expect(stateB.transferState.value, AttachmentTransferState.complete);
      });

      test('download lifecycle: notifyAttachmentDownloadStarted, progress forwarding, completion, retry, redownload, and loadAttachmentContent guards', () async {
        final t1 = DateTime.utc(2025, 10, 4, 10, 0);
        final att = Attachment(
          guid: 'att-dl-1',
          transferName: 'doc.txt',
          mimeType: 'text/plain',
          totalBytes: 11,
          isOutgoing: false,
          isDownloaded: false,
        );
        final msg = await MessageRepo.upsertMessage(
          Message(
            guid: 'msg-dl-1',
            chatId: chat.id,
            isFromMe: false,
            dateCreated: t1,
            hasAttachments: true,
            attachments: [att],
          ),
        );
        att.messageId = msg.id;
        att.message = msg;
        await AttachmentRepo.upsertAttachment(att);
        msg.attachments = [att];
        await svc.addNewMessage(msg);

        final attState = svc.getAttachmentState('msg-dl-1', 'att-dl-1')!;
        expect(attState.transferState.value, AttachmentTransferState.idle);

        // 1. First download fails with 500 -> controller errors
        adapter.handler = (_) async => _jsonBody({'status': 500, 'error': {'message': 'fail'}}, statusCode: 500);
        svc.startAttachmentDownload('msg-dl-1', att);
        expect(attState.transferState.value, AttachmentTransferState.downloading);
        expect(attState.activeDownload.value, isNotNull);

        // Forward progress updates while active
        attState.activeDownload.value!.setProgress(0.6);
        expect(attState.downloadProgress.value, closeTo(0.6, 0.001));

        // Wait for failed download to settle
        await Future<void>.delayed(const Duration(milliseconds: 50));
        svc.notifyAttachmentTransferError('msg-dl-1', 'att-dl-1');
        expect(attState.transferState.value, AttachmentTransferState.error);

        // 2. retryAttachmentDownload clears stale controller and succeeds on 200
        final payloadV1 = utf8.encode('hello world');
        adapter.handler = (_) async => _bytesBody(payloadV1, contentType: 'text/plain');
        svc.retryAttachmentDownload('msg-dl-1', att);
        expect(attState.transferState.value, AttachmentTransferState.downloading);

        // Wait for stream write + rename + completion callback
        for (var i = 0; i < 40 && attState.transferState.value != AttachmentTransferState.complete; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(attState.transferState.value, AttachmentTransferState.complete);
        expect(attState.isDownloaded.value, isTrue);
        expect(attState.activeDownload.value, isNull);
        expect(attState.resolvedFile.value?.path, att.path);
        expect(await File(att.path).readAsBytes(), payloadV1);

        // 3. loadAttachmentContent early-returns when already complete with resolvedFile
        final requestsBefore = adapter.requests.length;
        await svc.loadAttachmentContent('msg-dl-1', att);
        expect(adapter.requests.length, requestsBefore);

        // 4. redownloadAttachment wipes disk files (including thumbnail), resets state, and fetches fresh bytes
        final thumbFile = File('${att.path}.thumbnail');
        await thumbFile.writeAsBytes([9, 9]);
        final payloadV2 = utf8.encode('fresh bytes');
        adapter.handler = (_) async => _bytesBody(payloadV2, contentType: 'text/plain');

        await svc.redownloadAttachment('msg-dl-1', att);
        expect(await thumbFile.exists(), isFalse);
        for (var i = 0; i < 40 && attState.transferState.value != AttachmentTransferState.complete; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(attState.transferState.value, AttachmentTransferState.complete);
        expect(attState.isDownloaded.value, isTrue);
        expect(await File(att.path).readAsBytes(), payloadV2);

        // 5. Explicit notifyAttachmentDownloadComplete transitions idle -> complete
        final att2 = Attachment(guid: 'att-dl-2', transferName: 'b.txt', isDownloaded: false);
        final msg2 = Message(guid: 'msg-dl-2', chatId: chat.id, dateCreated: t1, attachments: [att2]);
        await svc.addNewMessage(msg2);
        svc.notifyAttachmentDownloadComplete('msg-dl-2', 'att-dl-2');
        final state2 = svc.getAttachmentState('msg-dl-2', 'att-dl-2')!;
        expect(state2.transferState.value, AttachmentTransferState.complete);
        expect(state2.isDownloaded.value, isTrue);
        expect(state2.activeDownload.value, isNull);
      });

      test('loadAttachmentContent handles local file, in-flight upload (with and without preview), failed messages, and temp attachments', () async {
        final t1 = DateTime.utc(2025, 10, 4, 12, 0);

        // 1. Existing file on disk -> resolves PlatformFile & marks complete
        final diskAtt = Attachment(
          guid: 'att-on-disk',
          transferName: 'cached.txt',
          mimeType: 'text/plain',
          totalBytes: 5,
          isDownloaded: false,
        );
        final diskFile = File(diskAtt.path);
        await diskFile.parent.create(recursive: true);
        await diskFile.writeAsBytes(utf8.encode('12345'));

        final diskMsg = Message(guid: 'msg-disk', chatId: chat.id, dateCreated: t1, attachments: [diskAtt]);
        await svc.addNewMessage(diskMsg);
        await svc.loadAttachmentContent('msg-disk', diskAtt);
        final diskState = svc.getAttachmentState('msg-disk', 'att-on-disk')!;
        expect(diskState.transferState.value, AttachmentTransferState.complete);
        expect(diskState.isDownloaded.value, isTrue);
        expect(diskState.resolvedFile.value?.path, diskAtt.path);

        // 2. Temp attachment in OutgoingMsgHandler.attachmentProgress WITH local file -> AttachmentWithProgress
        final upWithPreview = Attachment(
          guid: 'temp-up-preview',
          transferName: 'pic.jpg',
          totalBytes: 3,
          isOutgoing: true,
        );
        final upFile = File(upWithPreview.path);
        await upFile.parent.create(recursive: true);
        await upFile.writeAsBytes([7, 8, 9]);
        outgoingHandler.attachmentProgress.add(AttachmentUploadProgress('temp-up-preview', 0.3.obs));

        final upMsg1 = Message(guid: 'temp-msg-up1', chatId: chat.id, dateCreated: t1, attachments: [upWithPreview]);
        await svc.addNewMessage(upMsg1);
        // Reset state to idle first so loadAttachmentContent exercises the AttachmentWithProgress branch
        svc.getAttachmentState('temp-msg-up1', 'temp-up-preview')!.updateTransferStateInternal(AttachmentTransferState.idle);
        await svc.loadAttachmentContent('temp-msg-up1', upWithPreview);
        final upState1 = svc.getAttachmentState('temp-msg-up1', 'temp-up-preview')!;
        expect(upState1.transferState.value, AttachmentTransferState.uploading);
        expect(upState1.uploadPreviewFile.value?.path, upWithPreview.path);

        // 3. Temp attachment in OutgoingMsgHandler.attachmentProgress WITHOUT local file -> AttachmentUploadProgress
        final upNoFile = Attachment(guid: 'temp-up-nofile', transferName: 'missing.bin', isOutgoing: true);
        outgoingHandler.attachmentProgress.add(AttachmentUploadProgress('temp-up-nofile', 0.7.obs));
        final upMsg2 = Message(guid: 'temp-msg-up2', chatId: chat.id, dateCreated: t1, attachments: [upNoFile]);
        await svc.addNewMessage(upMsg2);
        svc.getAttachmentState('temp-msg-up2', 'temp-up-nofile')!.updateTransferStateInternal(AttachmentTransferState.idle);
        await svc.loadAttachmentContent('temp-msg-up2', upNoFile);
        expect(svc.getAttachmentState('temp-msg-up2', 'temp-up-nofile')!.transferState.value, AttachmentTransferState.uploading);

        // 4. Failed message with non-downloaded attachment does NOT trigger download
        final failedAtt = Attachment(guid: 'att-failed-msg', transferName: 'f.txt', isDownloaded: false);
        final failedMsg = Message(
          guid: 'msg-failed',
          chatId: chat.id,
          dateCreated: t1,
          error: 4,
          isFromMe: true,
          attachments: [failedAtt],
        );
        await svc.addNewMessage(failedMsg);
        final reqBefore = adapter.requests.length;
        await svc.loadAttachmentContent('msg-failed', failedAtt);
        expect(adapter.requests.length, reqBefore);
        expect(svc.getAttachmentState('msg-failed', 'att-failed-msg')!.transferState.value, AttachmentTransferState.idle);
      });
    });

    group('syncMessageStateFromDB & messageUpdateTrigger helpers', () {
      test('syncMessageStateFromDB updates existing state, creates missing state, and no-ops for absent DB row', () async {
        final t1 = DateTime.utc(2025, 10, 5, 10, 0);
        final tRead = DateTime.utc(2025, 10, 5, 10, 5);

        final persisted = await MessageRepo.upsertMessage(
          Message(guid: 'sync-1', chatId: chat.id, text: 'Initial', isFromMe: true, dateCreated: t1),
        );
        await svc.addNewMessage(persisted);
        final existingState = svc.getMessageStateIfExists('sync-1')!;
        expect(existingState.text.value, 'Initial');
        expect(existingState.dateRead.value, isNull);

        // Mutate DB externally without going through MessagesService
        await MessageRepo.upsertMessage(persisted.copyWith(text: 'Updated in DB', dateRead: tRead, isBookmarked: true));
        await svc.syncMessageStateFromDB('sync-1');
        expect(identical(svc.getMessageStateIfExists('sync-1'), existingState), isTrue);
        expect(existingState.text.value, 'Updated in DB');
        expect(existingState.dateRead.value?.toUtc(), tRead);
        expect(existingState.isBookmarked.value, isTrue);

        // DB row exists but MessageState does not -> creates MessageState
        await MessageRepo.upsertMessage(
          Message(guid: 'sync-new-state', chatId: chat.id, text: 'From DB', dateCreated: t1),
        );
        expect(svc.getMessageStateIfExists('sync-new-state'), isNull);
        await svc.syncMessageStateFromDB('sync-new-state');
        expect(svc.getMessageStateIfExists('sync-new-state')?.text.value, 'From DB');

        // Missing from DB -> no-op
        await svc.syncMessageStateFromDB('does-not-exist');
        expect(svc.getMessageStateIfExists('does-not-exist'), isNull);
      });

      test('triggerMessageUpdate, isMessageUpdated, and clearMessageUpdate track granular updates', () {
        const guid = 'gran-1';
        expect(svc.isMessageUpdated(guid), isFalse);

        svc.triggerMessageUpdate(guid);
        expect(svc.isMessageUpdated(guid), isTrue);
        expect(svc.messageUpdateTrigger[guid], isNotNull);

        svc.clearMessageUpdate(guid);
        expect(svc.isMessageUpdated(guid), isFalse);
      });
    });
  });

  // ===========================================================================
  // PART 2: DEEP ChatsService TESTS
  // ===========================================================================
  group('ChatsService deep', () {
    late Directory tempDir;
    late _RecordingAdapter adapter;
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late HandleService handleSvc;
    late FilesystemService filesystemSvc;
    late CustomGroupsService customGroupsSvc;
    late ChatsService chatsSvc;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_chats_deep_test_');
      Get.testMode = true;
      Get.reset();
      await GetIt.I.reset();
      setCapabilitiesForTesting(PlatformCapabilities.web());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://test.bluebubbles.local';
      settingsSvc.settings.guidAuthKey.value = 'test-pass';
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      filesystemSvc = FilesystemService()..appDocDir = tempDir;
      GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

      GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
      GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

      adapter = _RecordingAdapter((_) async => _jsonBody({'status': 200, 'data': null}));
      final dio = Dio(BaseOptions(validateStatus: (_) => true))..httpClientAdapter = adapter;
      final httpSvc = HttpService()
        ..dio = dio
        ..originOverride = 'https://test.bluebubbles.local';
      httpSvc.chat = ChatApi(httpSvc);
      httpSvc.message = MessageApi(httpSvc);
      GetIt.I.registerSingleton<HttpService>(httpSvc);

      GetIt.I.registerSingleton<GlobalIsolate>(_InlineGlobalIsolate());
      GetIt.I.registerSingleton<TaskRunner>(NativeTaskRunner(usesBackgroundIsolates: false));

      await Database.init(testOverride: AppDatabase.inMemory());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      customGroupsSvc = CustomGroupsService();
      GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

      chatsSvc = ChatsService();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);
    });

    tearDown(() async {
      chatsSvc.close();
      customGroupsSvc.dispose();
      handleSvc.close();
      Get.reset();
      await Database.close();
      setCapabilitiesForTesting(null);
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    group('initDbWatchers live Drift stream & disposal', () {
      test('ingests externally inserted single and burst chats via Drift watch stream and stops cleanly after close()', () async {
        await chatsSvc.init(force: true);
        expect(chatsSvc.isEmpty, isTrue);
        expect(chatsSvc.hasChats.value, isFalse);

        final t1 = DateTime.utc(2026, 5, 1, 10, 0);
        final t2 = DateTime.utc(2026, 5, 1, 11, 0);
        final t3 = DateTime.utc(2026, 5, 1, 12, 0);

        // Single external insert (with latestMessageDate set so watcher doesn't need the 500ms wait)
        await _seedChat(guid: 'watch-1', displayName: 'Watched One', latestMessageDate: t1);
        for (var i = 0; i < 30 && chatsSvc.findChatByGuid('watch-1') == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(chatsSvc.findChatByGuid('watch-1'), isNotNull);
        expect(chatsSvc.hasChats.value, isTrue);
        expect(chatsSvc.currentCount, 1);

        // Burst of two chats inserted back-to-back -> both must be picked up past _maxSeenChatId
        await _seedChat(guid: 'watch-2', displayName: 'Watched Two', latestMessageDate: t2);
        await _seedChat(guid: 'watch-3', displayName: 'Watched Three', latestMessageDate: t3);
        for (var i = 0; i < 30 && chatsSvc.length < 3; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(chatsSvc.allChats.map((c) => c.guid), ['watch-3', 'watch-2', 'watch-1']);
        expect(chatsSvc.currentCount, 3);

        // After close(), external DB inserts must NOT add to ChatsService
        chatsSvc.close();
        await _seedChat(guid: 'watch-after-close', displayName: 'Ignored', latestMessageDate: t3);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(chatsSvc.chatStates, isEmpty);
      });

      test('initDbWatchers is a no-op when headless or finishedSetup is false', () async {
        chatsSvc.headless = true;
        chatsSvc.initDbWatchers();
        expect(chatsSvc.countSub, isNull);

        chatsSvc.headless = false;
        settingsSvc.settings.finishedSetup.value = false;
        chatsSvc.initDbWatchers();
        expect(chatsSvc.countSub, isNotNull);

        await _seedChat(guid: 'ignored-pre-setup', latestMessageDate: DateTime.utc(2026, 5, 2));
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(chatsSvc.findChatByGuid('ignored-pre-setup'), isNull);
      });
    });

    group('fetchChat HTTP sync, persistence, concurrency, and error handling', () {
      test('fetches chat metadata with query params, persists via bulkSyncChats, handles concurrent calls and HTTP/network errors', () async {
        const targetGuid = 'iMessage;-;+15558889999';
        adapter.handler = (options) async {
          return _jsonBody({
            'status': 200,
            'data': {
              'originalROWID': 101,
              'guid': targetGuid,
              'style': 45,
              'chatIdentifier': '+15558889999',
              'displayName': 'Server Name',
              'isArchived': false,
              'participants': [
                {'originalROWID': 7, 'address': '+15558889999', 'service': 'iMessage'},
              ],
            },
          });
        };

        final fetched = await chatsSvc.fetchChat(targetGuid, withParticipants: true, withLastMessage: true);
        expect(fetched, isNotNull);
        expect(fetched!.guid, targetGuid);
        expect(fetched.displayName, 'Server Name');
        expect(fetched.handles.map((h) => h.address), ['+15558889999']);
        expect(adapter.requests.last.queryParameters['with'], 'participants,lastmessage');

        // Verify persisted in Drift DB
        final inDb = await ChatRepo.findByGuid(targetGuid);
        expect(inDb?.displayName, 'Server Name');

        // Concurrent fetchChat calls both succeed cleanly
        final results = await Future.wait([
          chatsSvc.fetchChat(targetGuid, withParticipants: false, withLastMessage: false),
          chatsSvc.fetchChat(targetGuid, withParticipants: true, withLastMessage: false),
        ]);
        expect(results.every((c) => c?.guid == targetGuid), isTrue);

        // Non-200 HTTP response returns null
        adapter.handler = (_) async => _jsonBody({'status': 404, 'error': {'message': 'Not found'}}, statusCode: 404);
        expect(await chatsSvc.fetchChat('iMessage;-;missing'), isNull);

        // 200 with null data returns null
        adapter.handler = (_) async => _jsonBody({'status': 200, 'data': null});
        expect(await chatsSvc.fetchChat('iMessage;-;null-data'), isNull);

        // Thrown DioException is caught and returns null
        adapter.handler = (opts) async => throw DioException(requestOptions: opts, message: 'offline');
        expect(await chatsSvc.fetchChat('iMessage;-;offline'), isNull);
      });
    });

    group('searchChats matching across displayName, chatIdentifier, handle address, and contact name', () {
      test('matches displayName, chatIdentifier, handle address, contact name, case-insensitively, and handles empty query', () async {
        final t = DateTime.utc(2026, 5, 3);

        // 1. Named group chat
        await _seedChat(guid: 'iMessage;+;group-named', style: 43, displayName: 'Weekend Hiking', latestMessageDate: t);

        // 2. Chat with no displayName and no handles -> falls back to chatIdentifier
        await _seedChat(
          guid: 'iMessage;-;ident-only',
          chatIdentifier: 'alerts@acme.io',
          latestMessageDate: t,
        );

        // 3. Direct chat with handle address only (no contact)
        final rawHandle = await HandleRepo.upsertHandle(
          Handle(address: '+15554443333', formattedAddress: '+1 (555) 444-3333', service: 'iMessage'),
        );
        await _seedChat(
          guid: 'iMessage;-;+15554443333',
          chatIdentifier: '+15554443333',
          handles: [rawHandle],
          latestMessageDate: t,
        );

        // 4. Direct chat with linked ContactV2 displayName
        final contactHandle = await HandleRepo.upsertHandle(Handle(address: '+15556667777', service: 'iMessage'));
        final contact = await ContactRepo.upsertContact(
          ContactV2(
            nativeContactId: 'sc-1',
            displayName: 'Elena Vance',
            firstName: 'Elena',
            lastName: 'Vance',
            addresses: ['+15556667777'],
          ),
        );
        await ContactRepo.replaceHandleLinks(contact.id, [contactHandle.id!]);
        final hydrated = (await HandleRepo.findById(contactHandle.id!, hydrateContacts: true))!;
        await _seedChat(
          guid: 'iMessage;-;+15556667777',
          chatIdentifier: '+15556667777',
          handles: [hydrated],
          latestMessageDate: t,
        );

        await chatsSvc.init(force: true);

        // Empty query returns all chats
        expect(chatsSvc.searchChats('').length, 4);

        // displayName (case-insensitive, single token & spaceless)
        expect(chatsSvc.searchChats('HIKING').map((c) => c.guid), ['iMessage;+;group-named']);
        expect(chatsSvc.searchChats('weekendhiking').map((c) => c.guid), ['iMessage;+;group-named']);

        // chatIdentifier fallback
        expect(chatsSvc.searchChats('ACME.IO').map((c) => c.guid), ['iMessage;-;ident-only']);

        // Handle formattedAddress
        expect(chatsSvc.searchChats('444-3333').map((c) => c.guid), ['iMessage;-;+15554443333']);

        // Contact displayName
        expect(chatsSvc.searchChats('vance').map((c) => c.guid), ['iMessage;-;+15556667777']);

        // No match
        expect(chatsSvc.searchChats('nonexistent-xyz'), isEmpty);
      });
    });

    group('getNextChat / getPreviousChat navigation edge cases', () {
      test('handles empty list, unknown/removed GUID, boundaries, and dynamic re-ordering', () async {
        await chatsSvc.init(force: true);

        // Empty list
        expect(chatsSvc.getNextChat('any'), isNull);
        expect(chatsSvc.getPreviousChat('any'), isNull);

        final t1 = DateTime.utc(2026, 5, 4, 10, 0);
        final t2 = DateTime.utc(2026, 5, 4, 11, 0);
        final t3 = DateTime.utc(2026, 5, 4, 12, 0);
        final t4 = DateTime.utc(2026, 5, 4, 13, 0);

        final c1 = await _seedChat(guid: 'nav-1', latestMessageDate: t1);
        final c2 = await _seedChat(guid: 'nav-2', latestMessageDate: t2);
        final c3 = await _seedChat(guid: 'nav-3', latestMessageDate: t3);
        await chatsSvc.init(force: true);

        // Initial order: nav-3, nav-2, nav-1
        expect(chatsSvc.getPreviousChat('nav-3'), isNull);
        expect(chatsSvc.getNextChat('nav-3')?.guid, 'nav-2');
        expect(chatsSvc.getPreviousChat('nav-2')?.guid, 'nav-3');
        expect(chatsSvc.getNextChat('nav-2')?.guid, 'nav-1');
        expect(chatsSvc.getPreviousChat('nav-1')?.guid, 'nav-2');
        expect(chatsSvc.getNextChat('nav-1'), isNull);

        // Unknown GUID -> null
        expect(chatsSvc.getNextChat('not-in-list'), isNull);
        expect(chatsSvc.getPreviousChat('not-in-list'), isNull);

        // Advance nav-1 with newer persisted message -> order becomes nav-1, nav-3, nav-2
        final bumped = await MessageRepo.upsertMessage(
          Message(guid: 'm-new', chatId: c1.id, text: 'bump', dateCreated: t4, isFromMe: true),
        );
        chatsSvc.updateChatLatestMessage('nav-1', bumped);
        expect(chatsSvc.getNextChat('nav-1')?.guid, 'nav-3');
        expect(chatsSvc.getPreviousChat('nav-3')?.guid, 'nav-1');

        // Remove nav-3 -> navigation skips cleanly from nav-1 to nav-2
        chatsSvc.removeChat(c3);
        expect(chatsSvc.getNextChat('nav-3'), isNull);
        expect(chatsSvc.getNextChat('nav-1')?.guid, 'nav-2');
        expect(chatsSvc.getPreviousChat('nav-2')?.guid, 'nav-1');

        expect([c1.guid, c2.guid], hasLength(2));
      });
    });

    group('Filter defaults, pruneStaleCustomGroupIds, toggleUngroupedOnly, dead/alive, and refreshSortOrder', () {
      test('saveChatListFiltersAsDefault persists/clears defaults and init reloads + prunes stale group IDs', () async {
        final c1 = await _seedChat(guid: 'flt-1', latestMessageDate: DateTime.utc(2026, 5, 5));
        final g1 = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'Keep', chatIds: [c1.id!]), replaceChats: true);
        final g2 = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'Drop', chatIds: [c1.id!]), replaceChats: true);
        await customGroupsSvc.refresh();
        await chatsSvc.init(force: true);

        expect(chatsSvc.savedDefaultChatListFilters, const ChatListFilters());

        // Save active filter with both groups + unread
        chatsSvc.chatListFilters.value = ChatListFilters(
          readFilter: ChatReadFilter.unread,
          customGroupIds: {g1.id!, g2.id!},
        );
        chatsSvc.saveChatListFiltersAsDefault();
        expect(settingsSvc.settings.savedChatFilters.value, isNotEmpty);
        expect(chatsSvc.savedDefaultChatListFilters.readFilter, ChatReadFilter.unread);
        expect(chatsSvc.savedDefaultChatListFilters.customGroupIds, {g1.id!, g2.id!});

        // Delete g2 before next init -> init restores saved default and prunes g2
        await CustomGroupRepo.deleteById(g2.id!);
        await customGroupsSvc.refresh();
        await chatsSvc.init(force: true);
        expect(chatsSvc.chatListFilters.value.readFilter, ChatReadFilter.unread);
        expect(chatsSvc.chatListFilters.value.customGroupIds, {g1.id!});

        // Saving when no filter is active clears savedChatFilters to empty map
        chatsSvc.chatListFilters.value = const ChatListFilters();
        chatsSvc.saveChatListFiltersAsDefault();
        expect(settingsSvc.settings.savedChatFilters.value, isEmpty);
        expect(chatsSvc.savedDefaultChatListFilters, const ChatListFilters());
      });

      test('toggleUngroupedOnly preserves stash only when untouched and pruneStaleCustomGroupIds safely no-ops without CustomGroupsService', () async {
        final c1 = await _seedChat(guid: 'ug-1', latestMessageDate: DateTime.utc(2026, 5, 5));
        final g1 = await CustomGroupRepo.upsertGroup(CustomGroup(name: 'G1', chatIds: [c1.id!]), replaceChats: true);
        await customGroupsSvc.refresh();
        await chatsSvc.init(force: true);

        chatsSvc.chatListFilters.value = ChatListFilters(
          readFilter: ChatReadFilter.unread,
          customGroupIds: {g1.id!},
        );

        // Toggle on -> stashes {g1} + unread, applies showUngroupedOnly: true with empty customGroupIds
        chatsSvc.toggleUngroupedOnly();
        expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isTrue);
        expect(chatsSvc.chatListFilters.value.customGroupIds, isEmpty);
        expect(chatsSvc.chatListFilters.value.readFilter, ChatReadFilter.unread);

        // User edits another dimension while ungrouped is active -> stash must be discarded on toggle off!
        chatsSvc.chatListFilters.value = chatsSvc.chatListFilters.value.copyWith(typeFilter: ChatTypeFilter.group);
        chatsSvc.toggleUngroupedOnly();
        expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isFalse);
        expect(chatsSvc.chatListFilters.value.typeFilter, ChatTypeFilter.group);
        expect(chatsSvc.chatListFilters.value.customGroupIds, isEmpty);

        // Unregister CustomGroupsService -> pruneStaleCustomGroupIds must be a safe no-op
        GetIt.I.unregister<CustomGroupsService>();
        chatsSvc.chatListFilters.value = ChatListFilters(customGroupIds: {g1.id!, 99999});
        chatsSvc.pruneStaleCustomGroupIds();
        expect(chatsSvc.chatListFilters.value.customGroupIds, {g1.id!, 99999});
        GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);
      });

      test('setActiveToDead / setActiveToAlive are safe when activeChat is null and preserve activeChatGuid when set', () async {
        await chatsSvc.init(force: true);

        // No-op when no active chat
        chatsSvc.setActiveToDead();
        chatsSvc.setActiveToAlive();
        expect(chatsSvc.activeChat, isNull);

        final c = await _seedChat(guid: 'alive-1', latestMessageDate: DateTime.utc(2026, 5, 5));
        await chatsSvc.init(force: true);
        chatsSvc.setActiveChatSync(c, clearNotifications: false, save: false);
        expect(chatsSvc.isChatActive('alive-1'), isTrue);

        chatsSvc.setActiveToDead();
        expect(chatsSvc.isChatActive('alive-1'), isFalse);
        expect(chatsSvc.activeChatGuid.value, 'alive-1');

        chatsSvc.setActiveToAlive();
        expect(chatsSvc.isChatActive('alive-1'), isTrue);
        expect(chatsSvc.activeChatGuid.value, 'alive-1');
      });

      test('refreshSortOrder re-sorts _sortedChats in-place after external mutations and bumps chatListVersion on next frame', () async {
        final t1 = DateTime.utc(2026, 5, 6, 10, 0);
        final t2 = DateTime.utc(2026, 5, 6, 11, 0);
        final t3 = DateTime.utc(2026, 5, 6, 12, 0);

        await _seedChat(guid: 'rs-old', latestMessageDate: t1);
        await _seedChat(guid: 'rs-new', latestMessageDate: t2);
        await chatsSvc.init(force: true);
        expect(chatsSvc.allChats.map((c) => c.guid), ['rs-new', 'rs-old']);

        // Mutate latestMessageDate externally (bypassing updateChat)
        chatsSvc.findChatByGuid('rs-old')!.latestMessageDate = t3;

        final versionBefore = chatsSvc.chatListVersion.value;
        chatsSvc.refreshSortOrder();
        expect(chatsSvc.allChats.map((c) => c.guid), ['rs-old', 'rs-new']);

        // Trigger the scheduled post-frame callback
        SchedulerBinding.instance.handleBeginFrame(Duration.zero);
        SchedulerBinding.instance.handleDrawFrame();
        expect(chatsSvc.chatListVersion.value, greaterThan(versionBefore));
      });
    });
  });
}
