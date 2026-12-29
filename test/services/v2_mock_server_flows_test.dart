import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart' hide PayloadType;
import 'package:bluebubbles/models/server_details.dart';
import 'package:bluebubbles/services/backend/sync/chat_sync_manager.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/server_refusal.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../helpers/mock_bluebubbles_server.dart';

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

/// Seeds a chat with one handle into Drift and loads it into [ChatsSvc] + [MessagesService].
Future<({Chat chat, MessagesService msgSvc})> _seedActiveChat({
  required String guid,
  String handleAddress = 'person@example.com',
  int handleRowId = 4,
  String? displayName,
  int style = 45,
}) async {
  final handle = await HandleRepo.upsertHandle(
    Handle(originalROWID: handleRowId, address: handleAddress, service: 'iMessage', country: 'US'),
  );
  final chat = await ChatRepo.upsertChat(
    Chat(
      guid: guid,
      chatIdentifier: handleAddress,
      displayName: displayName,
      style: style,
      handles: [handle],
      latestMessageDate: DateTime.utc(2026, 1, 1),
    ),
    syncHandles: true,
  );
  await ChatsSvc.init(force: true);
  final msgSvc = ensureMessagesSvc(guid);
  msgSvc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, <Message>[]);
  return (chat: chat, msgSvc: msgSvc);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late MockBlueBubblesServer server;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late HttpService httpSvc;
  late HandleService handleSvc;
  late ChatsService chatsSvc;
  late IncomingMessageHandler incomingHandler;
  late OutgoingMessageHandler outgoingHandler;
  late SubscriptionService subscriptionSvc;
  late CustomGroupsService customGroupsSvc;
  late FilesystemService filesystemSvc;
  late InProcessGlobalIsolate fakeIsolate;

  const testChatGuid = 'any;-;person@example.com';

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    tempDir = await Directory.systemTemp.createTemp('bb_v2_mock_flows_');

    // Web capability preset avoids desktop/mobile plugin channels while still
    // running full Drift SQLite, IncomingMessageHandler, OutgoingMessageHandler,
    // ChatsService, and MessagesService in-process.
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.finishedSetup.value = true;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.privateAPISend.value = true;
    settingsSvc.settings.privateAPIAttachmentSend.value = true;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()..appDocDir = tempDir;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<LifecycleService>(LifecycleService());
    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    fakeIsolate = InProcessGlobalIsolate();
    GetIt.I.registerSingleton<GlobalIsolate>(fakeIsolate);

    httpSvc = HttpService();
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    server = MockBlueBubblesServer(expectedPassword: 'v2-secret-password');
    server.attachTo(httpSvc, serverAddress: 'https://bb-v2.test.local:1234', password: 'v2-secret-password');

    // Hydrate ServerDetails from the curated v2 server_info fixture so all v2
    // capability gates (isV2Server, supportsPolls, supportsEmojiTapbacks, etc.)
    // match a real Swift v2 Tahoe server.
    final infoRes = await httpSvc.server.info();
    final details = ServerDetails.fromServerInfo(Map<String, dynamic>.from(infoRes.data['data'] as Map));
    settingsSvc.serverDetailsChanges.value = details;
    server.clearRequests();

    subscriptionSvc = SubscriptionService();
    GetIt.I.registerSingleton<SubscriptionService>(subscriptionSvc);

    incomingHandler = IncomingMessageHandler();
    GetIt.I.registerSingleton<IncomingMessageHandler>(incomingHandler);

    outgoingHandler = OutgoingMessageHandler();
    GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingHandler);

    // Ensure MessageHandlerSvc points to a fresh ActionHandler after Get.reset().
    MessageHandlerSvc = Get.put(ActionHandler());
  });

  tearDown(() async {
    outgoingHandler.dispose();
    incomingHandler.dispose();
    subscriptionSvc.dispose();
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

  // ═══════════════════════════════════════════════════════════════════════════
  // 1. Golden v2 Fixture Contract Parsing & Auth
  // ═══════════════════════════════════════════════════════════════════════════

  group('Golden v2 fixture contract parsing & auth', () {
    test('curated fixture directory contains all 25 expected files and stays compact (<200 KB)', () {
      final names = server.listFixtureNames();
      expect(names.length, 25);
      expect(
        names,
        containsAll([
          'server_info.json',
          'ping_200.json',
          'ping_401.json',
          'server_subscription.json',
          'server_capabilities.json',
          'handle_query.json',
          'chat_query.json',
          'chat_one.json',
          'chat_messages.json',
          'message_query.json',
          'message_text_papi.json',
          'message_text_applescript.json',
          'message_edit.json',
          'message_unsend.json',
          'message_react.json',
          'message_multipart.json',
          'message_attachment_200.json',
          'message_attachment_504.json',
          'message_poll.json',
          'message_app.json',
          'message_send_later.json',
          'sticker_list.json',
          'contact_list.json',
          'chat_typing.json',
          'error_envelopes.json',
        ]),
      );

      final totalBytes = names.fold<int>(0, (sum, f) => sum + File('${server.fixturesDir}/$f').lengthSync());
      expect(totalBytes, lessThan(200 * 1024));
    });

    test('server_info parses into v2 Tahoe ServerDetails with all v2 capability gates enabled', () {
      final fixture = server.loadFixture('server_info');
      final data = Map<String, dynamic>.from((fixture['body'] as Map)['data'] as Map);
      final details = ServerDetails.fromServerInfo(data);

      expect(details.isV2Server, isTrue);
      expect(details.apiVersions, [1, 2]);
      expect(details.serverVersion, '1.9.9');
      expect(details.serverBuildVersion, '2.0.0');
      expect(details.macOSVersion, 26);
      expect(details.macOSMinorVersion, 5);
      expect(details.privateApiEnabled, isTrue);
      expect(details.isMinTahoe, isTrue);
      expect(details.supportsHandleSync, isTrue);
      expect(details.supportsRowIdSync, isTrue);
      expect(details.supportsPolls, isTrue);
      expect(details.supportsEmojiTapbacks, isTrue);
      expect(details.supportsStickers, isTrue);
      expect(details.supportsStickerTapbacks, isTrue);
      expect(details.supportsTextFormatting, isTrue);
      expect(details.supportsGenmoji, isTrue);
      expect(details.supportsFaceTimeCalls, isTrue);
      expect(details.supportsLinkScan, isTrue);
    });

    test('ping authenticates via guid query param and Authorization Bearer header, rejects wrong password with 401', () async {
      final ok = await httpSvc.server.ping();
      expect(ok.statusCode, 200);
      expect(ok.data['data'], 'pong');

      // Authorization: Bearer header auth (per docs/AUTH.md PasswordQueryScheme)
      final bearerRes = await httpSvc.dio.get(
        '${httpSvc.apiRoot}/ping',
        options: Options(headers: {'Authorization': 'Bearer v2-secret-password'}),
      );
      expect(bearerRes.statusCode, 200);
      expect(bearerRes.data['data'], 'pong');

      // Wrong password -> 401 fixture envelope parsed by ServerRefusal
      settingsSvc.settings.guidAuthKey.value = 'wrong-password';
      Object? caught;
      try {
        await httpSvc.server.ping();
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<Response>());
      final refusal = ServerRefusal.from(caught);
      expect(refusal.statusCode, 401);
      expect(refusal.message, 'Unauthorized');
    });

    test('server_subscription and 402 refusal drive SubscriptionService state cleanly', () async {
      await subscriptionSvc.refresh();
      expect(subscriptionSvc.hasPro, isFalse);
      expect(subscriptionSvc.locked, isTrue);
      expect(subscriptionSvc.offline, isFalse);
      expect(subscriptionSvc.purchaseUrl.value, 'https://bluebubbles.app/pricing');

      // Now simulate an active Pro subscription, then a runtime 402 refusal on a paid route.
      server.onExact('GET', '/api/v2/server/subscription', (_) {
        final fixture = server.loadFixture('server_subscription');
        final body = fixture['body'] as Map<String, dynamic>;
        (body['data'] as Map<String, dynamic>)['tier'] = 'pro';
        (body['data'] as Map<String, dynamic>)['status'] = 'active';
        return MockResponse.json(body);
      }, once: true);
      await subscriptionSvc.refresh();
      expect(subscriptionSvc.hasPro, isTrue);
      expect(subscriptionSvc.locked, isFalse);

      // Paid route answers 402 -> HttpSvc.runApiGuarded notifies SubscriptionSvc.refused
      server.injectStatus('GET', '/api/v2/sticker', 402, once: true);
      Object? err;
      try {
        await httpSvc.sticker.library();
      } catch (e) {
        err = e;
      }
      final refusal = ServerRefusal.from(err);
      expect(refusal.statusCode, 402);
      expect(refusal.reason, 'no_license');
      expect(refusal.purchaseUrl, 'https://bluebubbles.app/pricing');
      expect(subscriptionSvc.hasPro, isFalse);
      expect(subscriptionSvc.locked, isTrue);
    });

    test('server_capabilities fixture carries valid macOS metadata and capability entries', () async {
      final res = await httpSvc.dio.get(
        '${httpSvc.apiRootV2}/server/capabilities',
        queryParameters: httpSvc.buildQueryParams(),
      );
      expect(res.statusCode, 200);
      final data = res.data['data'] as Map<String, dynamic>;
      expect(data['macos_major'], isA<int>());
      expect(data['macos_name'], isNotEmpty);
      final caps = (data['capabilities'] as List).cast<Map<String, dynamic>>();
      expect(caps, isNotEmpty);
      for (final cap in caps) {
        expect(cap['id'], isA<String>());
        expect(cap['available'], isA<bool>());
        expect(cap['category'], isA<String>());
        expect(cap['title'], isA<String>());
      }
    });

    test('handle_query, chat_query, chat_one, chat_messages, and message_query parse into real entities', () async {
      final handlesRes = await httpSvc.handle.handles(limit: 5);
      final handles = (handlesRes.data['data'] as List)
          .map((e) => Handle.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(handles, hasLength(5));
      expect(handles.every((h) => h.originalROWID != null && h.service == 'iMessage'), isTrue);

      final chatsRes = await httpSvc.chat.query(withQuery: ['participants'], limit: 5);
      final chats = (chatsRes.data['data'] as List)
          .map((e) => Chat.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(chats, hasLength(5));
      expect(chats.first.guid, testChatGuid);
      expect(chats.first.handles, isNotEmpty);
      expect(chats.where((c) => c.isGroup).length, 4);

      final oneChatRes = await httpSvc.chat.fetchOne(testChatGuid, withQuery: 'participants');
      final oneChat = Chat.fromMap(Map<String, dynamic>.from(oneChatRes.data['data'] as Map));
      expect(oneChat.guid, testChatGuid);
      expect(oneChat.handles, isNotEmpty);

      final chatMsgsRes = await httpSvc.chat.getMessages(testChatGuid, limit: 5);
      final chatMsgs = (chatMsgsRes.data['data'] as List)
          .map((e) => Message.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(chatMsgs, hasLength(5));
      expect(chatMsgs.every((m) => m.guid != null && m.dateCreated != null), isTrue);

      final msgQueryRes = await httpSvc.message.query(limit: 5, withQuery: ['chats', 'handle']);
      final queriedMsgs = (msgQueryRes.data['data'] as List)
          .map((e) => Message.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(queriedMsgs, hasLength(5));
      expect(queriedMsgs.every((m) => m.guid != null && m.originalROWID != null), isTrue);
    });

    test('message_text (pAPI + AppleScript), edit, unsend, react, multipart, and attachment fixtures parse cleanly', () async {
      final papiFixture = server.loadFixture('message_text_papi');
      final papiMsg = Message.fromMap(Map<String, dynamic>.from((papiFixture['body'] as Map)['data'] as Map));
      expect(papiMsg.guid, 'EF248F2D-F021-4DC6-A465-7DE11B908AE2');
      expect(papiMsg.text, 'Fixture: private-api send');
      expect(papiMsg.subject, 'Fixture subject');
      expect(papiMsg.isFromMe, isTrue);

      final asFixture = server.loadFixture('message_text_applescript');
      final asMsg = Message.fromMap(Map<String, dynamic>.from((asFixture['body'] as Map)['data'] as Map));
      expect(asMsg.guid, '365C3685-287B-49BF-B418-76F35E386C4D');
      expect(asMsg.text, 'Fixture: apple-script send');
      expect(asMsg.subject, isNull);

      final editRes = await httpSvc.message.edit(papiMsg.guid!, 'Edited text', 'Edited to: Edited text');
      final editedMsg = Message.fromMap(Map<String, dynamic>.from(editRes.data['data'] as Map));
      expect(editedMsg.guid, papiMsg.guid);
      expect(editedMsg.messageSummaryInfo, isNotEmpty);

      final unsendRes = await httpSvc.message.unsend(papiMsg.guid!);
      final unsentMsg = Message.fromMap(Map<String, dynamic>.from(unsendRes.data['data'] as Map));
      expect(unsentMsg.guid, papiMsg.guid);
      expect(unsentMsg.dateEdited, isNotNull);
      expect(unsentMsg.hasUnsentParts, isTrue);
      expect(unsentMsg.retractedParts, contains(0));

      final reactFixture = server.loadFixture('message_react');
      final reactMsg = Message.fromMap(Map<String, dynamic>.from((reactFixture['body'] as Map)['data'] as Map));
      expect(reactMsg.isReaction, isTrue);
      expect(reactMsg.associatedMessageGuid, isNotNull);

      final multiFixture = server.loadFixture('message_multipart');
      final multiMsg = Message.fromMap(Map<String, dynamic>.from((multiFixture['body'] as Map)['data'] as Map));
      expect(multiMsg.text, 'Fixture multipart message');
      expect(multiMsg.attributedBody, isNotEmpty);

      final att200 = server.loadFixture('message_attachment_200');
      final attMsg = Message.fromMap(Map<String, dynamic>.from((att200['body'] as Map)['data'] as Map));
      expect(attMsg.hasAttachments, isTrue);
      expect(attMsg.attachments, hasLength(1));
      final att = attMsg.attachments.first;
      expect(att.mimeType, 'image/png');
      expect(att.width, 16);
      expect(att.height, 16);
      expect(att.totalBytes, 183);

      final att504 = server.loadFixture('message_attachment_504');
      final refusal504 = ServerRefusal.from(
        Response(
          statusCode: att504['status'] as int,
          data: att504['body'],
          requestOptions: RequestOptions(path: '/api/v1/message/attachment'),
        ),
      );
      expect(refusal504.statusCode, 504);
      expect(refusal504.message, contains('timed-out'));
    });

    test('v2 poll, app message, send-later, sticker library, contact list, and chat typing fixtures parse cleanly', () async {
      // Poll endpoint
      final pollRes = await httpSvc.dio.get(
        '${httpSvc.apiRootV2}/message/poll/10C9DBB0-61B4-41E1-82D9-35139FE060AD',
        queryParameters: httpSvc.buildQueryParams(),
      );
      final pollData = pollRes.data['data'] as Map<String, dynamic>;
      expect(pollData['guid'], '10C9DBB0-61B4-41E1-82D9-35139FE060AD');
      expect(pollData['latest_state_guid'], pollData['guid']);
      expect((pollData['options'] as List), hasLength(2));

      // App message endpoint (GamePigeon)
      final appRes = await httpSvc.message.getAppMessage('APP-GUID-1');
      final appData = appRes.data['data'] as Map<String, dynamic>;
      expect(appData['app_id'], 1124197642);
      final gp = appData['game_pigeon'] as Map<String, dynamic>;
      expect(gp['game_id'], 'iconTest00000001');
      expect((gp['fields'] as List), isNotEmpty);

      // Send Later endpoint
      final sendLaterRes = await httpSvc.dio.get(
        '${httpSvc.apiRootV2}/message/send-later',
        queryParameters: httpSvc.buildQueryParams(),
      );
      expect(sendLaterRes.statusCode, 200);
      expect(sendLaterRes.data['data'], isA<List>());
      expect(sendLaterRes.data['metadata']['count'], 0);

      // Sticker library v2 via StickerApi.library()
      final lib = await httpSvc.sticker.library();
      expect(lib.stickers, hasLength(9));
      expect(lib.stickers.first.identifier, 'E5319610-D541-4467-ADB1-FAD35A1654CB');
      expect(lib.stickers.first.shelf, 'recent');
      expect(lib.stickers.first.mimeType, 'image/png');
      expect(lib.stickers.first.longestSide, 160);
      expect(lib.stickers.every((s) => s.identifier.isNotEmpty && s.longestSide > 0), isTrue);

      // Contacts list via ContactApi.fetchAllPages(isV2Server: true)
      final contacts = await httpSvc.contact.fetchAllPages(isV2Server: true);
      expect(contacts, hasLength(11));
      expect(contacts.every((c) => c['id'] is String && const {'db', 'api'}.contains(c['sourceType'])), isTrue);

      // Chat typing start & stop
      final startRes = await httpSvc.chat.startTyping(testChatGuid);
      expect(startRes.statusCode, 200);
      final stopRes = await httpSvc.chat.stopTyping(testChatGuid);
      expect(stopRes.statusCode, 200);
    });

    test('400, 404 (plain text & JSON), 500 error envelopes and 502 Cloudflare retry behave per contract', () async {
      // 400 Validation Error
      server.injectStatus('POST', '/api/v1/message/query', 400, once: true);
      Object? err400;
      try {
        await httpSvc.message.query();
      } catch (e) {
        err400 = e;
      }
      final r400 = ServerRefusal.from(err400);
      expect(r400.statusCode, 400);
      expect(r400.message, 'The limit must be a number.');

      // 404 plain-text route miss -> ApiInterceptor synthesizes JSON envelope
      Object? err404Plain;
      try {
        await httpSvc.runApiGuarded(() async {
          final r = await httpSvc.dio.get(
            '${httpSvc.apiRoot}/no/such/route',
            queryParameters: httpSvc.buildQueryParams(),
          );
          return httpSvc.returnSuccessOrError(r);
        });
      } catch (e) {
        err404Plain = e;
      }
      final r404Plain = ServerRefusal.from(err404Plain);
      expect(r404Plain.statusCode, 404);
      expect(r404Plain.message, 'Not Found');

      // 404 JSON envelope
      server.injectStatus('GET', RegExp(r'/api/v1/chat/'), 404, once: true);
      Object? err404Json;
      try {
        await httpSvc.chat.fetchOne('iMessage;-;missing@example.com');
      } catch (e) {
        err404Json = e;
      }
      final r404Json = ServerRefusal.from(err404Json);
      expect(r404Json.statusCode, 404);
      expect(r404Json.message, isNotEmpty);

      // 500 Server Error
      server.injectStatus('GET', '/api/v1/ping', 500, once: true);
      Object? err500;
      try {
        await httpSvc.server.ping();
      } catch (e) {
        err500 = e;
      }
      final r500 = ServerRefusal.from(err500);
      expect(r500.statusCode, 500);
      expect(r500.message, 'Selector not found!');

      // 502 on trycloudflare origin triggers automatic single retry in runApiGuarded
      settingsSvc.settings.serverAddress.value = 'https://my-tunnel.trycloudflare.com';
      server.clearRequests();
      server.injectStatus('GET', '/api/v1/ping', 502, once: true);
      final retried = await httpSvc.server.ping();
      expect(retried.statusCode, 200);
      expect(server.requestsFor('GET', '/api/v1/ping'), hasLength(2));
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 2. Outgoing Send Flows & HTTP-vs-Socket Races
  // ═══════════════════════════════════════════════════════════════════════════

  group('Outgoing send flows & HTTP-vs-socket races', () {
    test('text send settles temp GUID -> real GUID with single DB row and updated latestMessage', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final done = Completer<void>();

      final msg = Message(
        text: 'Hello v2 server!',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
      final tempGuid = msg.guid!;
      expect(tempGuid, startsWith('temp-'));

      // Optimistic row must be in Drift & MessagesService before HTTP finishes.
      final optimistic = await MessageRepo.findByGuid(tempGuid);
      expect(optimistic, isNotNull);
      final optimisticDbId = optimistic!.id;
      expect(seeded.msgSvc.struct.getMessage(tempGuid), isNotNull);

      await done.future;

      // Verify HTTP payload matched v2 server contract.
      final sendReqs = server.requestsFor('POST', '/api/v1/message/text');
      expect(sendReqs, hasLength(1));
      final body = sendReqs.single.jsonBody!;
      expect(body['chatGuid'], testChatGuid);
      expect(body['tempGuid'], tempGuid);
      expect(body['message'], 'Hello v2 server!');
      expect(body['method'], 'private-api');

      // Verify temp -> real settlement with preserved DB id and zero duplicates.
      const expectedRealGuid = 'EF248F2D-F021-4DC6-A465-7DE11B908AE2';
      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      final settled = await MessageRepo.findByGuid(expectedRealGuid);
      expect(settled, isNotNull);
      expect(settled!.id, optimisticDbId);
      expect(settled.text, 'Hello v2 server!');
      expect(settled.error, 0);

      final allInChat = await MessageRepo.getMessagesForChat(seeded.chat.id!);
      expect(allInChat, hasLength(1));
      expect(allInChat.single.guid, expectedRealGuid);

      expect(seeded.msgSvc.struct.getMessage(tempGuid), isNull);
      expect(seeded.msgSvc.struct.getMessage(expectedRealGuid), isNotNull);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, expectedRealGuid);
    });

    test('text send uses apple-script method when Private API is disabled', () async {
      settingsSvc.settings.enablePrivateAPI.value = false;
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final done = Completer<void>();

      final msg = Message(
        text: 'AppleScript fallback text',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );
      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
      await done.future;

      final req = server.requestsFor('POST', '/api/v1/message/text').single;
      expect(req.jsonBody!['method'], 'apple-script');
      expect(await MessageRepo.findByGuid('365C3685-287B-49BF-B418-76F35E386C4D'), isNotNull);
    });

    test('socket-before-HTTP race settles without duplicates, preserves DB id, and keeps newer socket fields', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final httpGate = server.gate('POST', '/api/v1/message/text');
      final done = Completer<void>();

      final sentAt = DateTime.now();
      final msg = Message(
        text: 'Race condition test',
        dateCreated: sentAt,
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
      final tempGuid = msg.guid!;
      final optimistic = await MessageRepo.findByGuid(tempGuid);
      expect(optimistic, isNotNull);
      final originalDbId = optimistic!.id!;

      // Wait deterministically until the HTTP POST is in flight and held.
      final arrivedReq = await httpGate.arrived;
      expect(arrivedReq.jsonBody!['tempGuid'], tempGuid);
      expect(done.isCompleted, isFalse);

      // Socket delivers new-message echo BEFORE HTTP returns, with dateDelivered populated.
      const realGuid = 'RACE-REAL-GUID-0001';
      final deliveredMs = sentAt.millisecondsSinceEpoch + 1500;
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: realGuid,
          chatGuid: testChatGuid,
          text: 'Race condition test',
          isFromMe: true,
          dateCreatedMs: sentAt.millisecondsSinceEpoch,
          dateDeliveredMs: deliveredMs,
          tempGuid: tempGuid,
        ),
      );

      // Socket win should have completed the send future early, swapped temp -> real in DB,
      // and updated ChatState.latestMessage immediately without waiting for HTTP.
      await done.future;
      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      final afterSocket = await MessageRepo.findByGuid(realGuid);
      expect(afterSocket, isNotNull);
      expect(afterSocket!.id, originalDbId);
      expect(afterSocket.dateDelivered?.millisecondsSinceEpoch, deliveredMs);
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(1));
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, realGuid);

      // Now release the slower HTTP response carrying the SAME realGuid but WITHOUT dateDelivered.
      httpGate.releaseWith(
        MockResponse.json({
          'status': 200,
          'message': 'Message sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: realGuid,
            chatGuid: testChatGuid,
            text: 'Race condition test',
            isFromMe: true,
            dateCreatedMs: sentAt.millisecondsSinceEpoch,
            dateDeliveredMs: null,
            tempGuid: tempGuid,
          ),
        }),
      );

      // Wait for the HTTP response callback (_matchMessageWithExisting) to finish cleanly.
      await outgoingHandler.waitForIdle();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final allAfterHttp = await MessageRepo.getMessagesForChat(seeded.chat.id!);
      expect(allAfterHttp, hasLength(1));
      expect(allAfterHttp.single.guid, realGuid);
      expect(allAfterHttp.single.id, originalDbId);
      // Newer dateDelivered from socket MUST NOT be clobbered by stale HTTP response.
      expect(allAfterHttp.single.dateDelivered?.millisecondsSinceEpoch, deliveredMs);
      expect(seeded.msgSvc.struct.messages.where((m) => m.guid == realGuid), hasLength(1));
      expect(seeded.msgSvc.struct.getMessage(tempGuid), isNull);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, realGuid);
    });

    test('504 Gateway Timeout preserves temp GUID with error state, and subsequent retry settles cleanly', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      // Mark chat active so _finalizeOutgoingFailure does not attempt platform notification dispatch.
      ChatsSvc.getChatState(testChatGuid)?.updateActiveAndAliveInternal(true);

      server.injectStatus('POST', '/api/v1/message/text', 504, once: true);
      final firstAttemptDone = Completer<void>();
      final msg = Message(
        text: 'Will timeout then retry',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: firstAttemptDone));
      final tempGuid = msg.guid!;
      await firstAttemptDone.future;

      // Failed message must retain temp- GUID with non-zero error code and errorMessage.
      final failed = await MessageRepo.findByGuid(tempGuid);
      expect(failed, isNotNull);
      expect(failed!.guid, tempGuid);
      expect(failed.error, greaterThan(0));
      expect(failed.errorMessage, isNotEmpty);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, tempGuid);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.error, greaterThan(0));

      // Retry the same failed message (resetting error, reusing tempGuid, isRetry: true).
      failed.error = 0;
      failed.errorMessage = null;
      final retryDone = Completer<void>();
      await outgoingHandler.queue(
        OutgoingMessage(chat: seeded.chat, message: failed, isRetry: true, completer: retryDone),
      );
      await retryDone.future;

      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      final retried = await MessageRepo.findByGuid('EF248F2D-F021-4DC6-A465-7DE11B908AE2');
      expect(retried, isNotNull);
      expect(retried!.id, failed.id);
      expect(retried.error, 0);
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(1));
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, retried.guid);
    });

    test('500 Server Error preserves temp GUID with server error message', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      ChatsSvc.getChatState(testChatGuid)?.updateActiveAndAliveInternal(true);

      server.injectStatus('POST', '/api/v1/message/text', 500, once: true);
      final done = Completer<void>();
      final msg = Message(
        text: 'Will fail with 500',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );

      await outgoingHandler.queue(OutgoingMessage(chat: seeded.chat, message: msg, completer: done));
      await done.future;

      final failed = await MessageRepo.findByGuid(msg.guid!);
      expect(failed, isNotNull);
      expect(failed!.error, greaterThan(0));
      expect(failed.errorMessage, isNotEmpty);
    });

    test('classic tapback and v2 emoji tapback send exact v2 payloads and attach to parent message', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final parent = await MessageRepo.upsertMessage(
        Message(
          guid: 'PARENT-MSG-001',
          chatId: seeded.chat.id,
          text: 'React to me',
          isFromMe: false,
          dateCreated: DateTime.utc(2026, 1, 2),
        ),
      );
      await seeded.msgSvc.addNewMessage(parent);

      // 1. Classic tapback ('love')
      final loveDone = Completer<void>();
      final loveMsg = Message(
        associatedMessageGuid: parent.guid,
        associatedMessageType: ReactionTypes.LOVE,
        associatedMessagePart: 0,
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );
      await outgoingHandler.queue(
        OutgoingReaction(
          chat: seeded.chat,
          message: loveMsg,
          selectedMessage: parent,
          reaction: ReactionTypes.LOVE,
          completer: loveDone,
        ),
      );
      await loveDone.future;

      final reactReq1 = server.requestsFor('POST', '/api/v1/message/react').last;
      expect(reactReq1.jsonBody!['chatGuid'], testChatGuid);
      expect(reactReq1.jsonBody!['selectedMessageGuid'], 'PARENT-MSG-001');
      expect(reactReq1.jsonBody!['selectedMessageText'], 'React to me');
      expect(reactReq1.jsonBody!['reaction'], 'love');
      expect(reactReq1.jsonBody!['partIndex'], 0);
      expect(reactReq1.jsonBody!.containsKey('emoji'), isFalse);

      // 2. v2 Emoji tapback ('emoji' + emoji: '🔥')
      server.onExact('POST', '/api/v1/message/react', (req) {
        return MockResponse.json({
          'status': 200,
          'message': 'Reaction sent!',
          'data': MockBlueBubblesServer.buildMessageEventMap(
            guid: 'EMOJI-TAPBACK-REAL-1',
            chatGuid: testChatGuid,
            isFromMe: true,
            associatedMessageGuid: 'p:0/${req.jsonBody!['selectedMessageGuid']}',
            associatedMessageType: '2006',
            associatedMessageEmoji: req.jsonBody!['emoji'] as String?,
          ),
        });
      }, once: true);

      final emojiDone = Completer<void>();
      final emojiMsg = Message(
        associatedMessageGuid: parent.guid,
        associatedMessageType: ReactionTypes.EMOJI,
        associatedMessageEmoji: '🔥',
        associatedMessagePart: 0,
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
      );
      await outgoingHandler.queue(
        OutgoingReaction(
          chat: seeded.chat,
          message: emojiMsg,
          selectedMessage: parent,
          reaction: ReactionTypes.EMOJI,
          completer: emojiDone,
        ),
      );
      await emojiDone.future;

      final reactReq2 = server.requestsFor('POST', '/api/v1/message/react').last;
      expect(reactReq2.jsonBody!['reaction'], 'emoji');
      expect(reactReq2.jsonBody!['emoji'], '🔥');
      expect(reactReq2.jsonBody!['selectedMessageGuid'], 'PARENT-MSG-001');

      final savedEmoji = await MessageRepo.findByGuid('EMOJI-TAPBACK-REAL-1');
      expect(savedEmoji, isNotNull);
      expect(savedEmoji!.associatedMessageEmoji, '🔥');
      expect(savedEmoji.associatedMessageType, '2006');
      final parentState = seeded.msgSvc.getMessageStateIfExists(parent.guid!);
      expect(parentState?.associatedMessages.any((m) => m.guid == 'EMOJI-TAPBACK-REAL-1'), isTrue);
    });

    test('multipart send emits structured parts with mentions and textFormatting and settles temp GUID', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final done = Completer<void>();

      final msg = Message(
        text: 'Hey @Alex!',
        dateCreated: DateTime.now(),
        hasAttachments: false,
        isFromMe: true,
        handleId: 0,
        attributedBody: [
          AttributedBody(
            string: 'Hey @Alex!',
            runs: [
              Run(
                range: [0, 4],
                attributes: Attributes(messagePart: 0, rawAttributes: const {'__kIMTextBoldAttributeName': 1}),
              ),
              Run(
                range: [4, 6],
                attributes: Attributes(messagePart: 0, mention: 'person@example.com'),
              ),
            ],
          ),
        ],
      );

      await outgoingHandler.queue(OutgoingMultipartMessage(chat: seeded.chat, message: msg, completer: done));
      final tempGuid = msg.guid!;
      await done.future;

      final req = server.requestsFor('POST', '/api/v1/message/multipart').single;
      final body = req.jsonBody!;
      expect(body['chatGuid'], testChatGuid);
      expect(body['tempGuid'], tempGuid);
      final parts = (body['parts'] as List).cast<Map<String, dynamic>>();
      expect(parts, hasLength(2));
      expect(parts[0]['text'], 'Hey ');
      expect(parts[0]['textFormatting'], [
        {'start': 0, 'length': 4, 'styles': ['bold']},
      ]);
      expect(parts[1]['text'], '@Alex!');
      expect(parts[1]['mention'], 'person@example.com');

      expect(await MessageRepo.findByGuid(tempGuid), isNull);
      expect(await MessageRepo.findByGuid('90819309-C1EB-4A12-89FC-81E6D46F30BC'), isNotNull);
    });

    test('edit and unsend HTTP requests send exact v2 body fields', () async {
      const targetGuid = 'EF248F2D-F021-4DC6-A465-7DE11B908AE2';
      await httpSvc.message.edit(targetGuid, 'Updated body', 'Edited to: Updated body', partIndex: 0);
      final editReq = server.requestsFor('POST', '/api/v1/message/$targetGuid/edit').single;
      expect(editReq.jsonBody, {
        'editedMessage': 'Updated body',
        'backwardsCompatibilityMessage': 'Edited to: Updated body',
        'partIndex': 0,
      });

      await httpSvc.message.unsend(targetGuid, partIndex: 0);
      final unsendReq = server.requestsFor('POST', '/api/v1/message/$targetGuid/unsend').single;
      expect(unsendReq.jsonBody, {'partIndex': 0});
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 3. Incoming Event Flows (IncomingMessageHandler + ActionHandler)
  // ═══════════════════════════════════════════════════════════════════════════

  group('Incoming v2 event flows', () {
    test('incoming text message persists to Drift, updates MessagesService, ChatState, and EventDispatcher', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final events = <Map<String, dynamic>>[];
      final sub = EventDispatcherSvc.stream.listen((e) {
        if (e.type == 'new-message') events.add(Map<String, dynamic>.from(e.data as Map));
      });
      addTearDown(sub.cancel);

      final ts = DateTime.utc(2026, 2, 1, 12, 0).millisecondsSinceEpoch;
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-TEXT-1',
          chatGuid: testChatGuid,
          text: 'Hello from macOS v2!',
          isFromMe: false,
          dateCreatedMs: ts,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final stored = await MessageRepo.findByGuid('INC-TEXT-1');
      expect(stored, isNotNull);
      expect(stored!.text, 'Hello from macOS v2!');
      expect(stored.isFromMe, isFalse);

      expect(seeded.msgSvc.struct.getMessage('INC-TEXT-1'), isNotNull);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, 'INC-TEXT-1');
      expect(ChatsSvc.getChatState(testChatGuid)?.hasUnreadMessage.value, isTrue);
      expect(events.any((e) => (e['message'] as Message).guid == 'INC-TEXT-1'), isTrue);
    });

    test('incoming attachment message persists linked Attachment row', () async {
      await _seedActiveChat(guid: testChatGuid);

      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-ATT-MSG-1',
          chatGuid: testChatGuid,
          text: null,
          isFromMe: false,
          attachments: [
            {
              'originalROWID': 9001,
              'guid': 'at_0_INC-ATT-MSG-1',
              'uti': 'public.jpeg',
              'mimeType': 'image/jpeg',
              'transferName': 'sunset.jpg',
              'totalBytes': 4096,
              'width': 800,
              'height': 600,
              'isOutgoing': false,
              'hasLivePhoto': false,
            },
          ],
        ),
      );

      final storedMsg = await MessageRepo.findByGuid('INC-ATT-MSG-1');
      expect(storedMsg, isNotNull);
      expect(storedMsg!.hasAttachments, isTrue);
      expect(storedMsg.attachments, hasLength(1));
      final storedAtt = await AttachmentRepo.findByGuid('at_0_INC-ATT-MSG-1');
      expect(storedAtt, isNotNull);
      expect(storedAtt!.mimeType, 'image/jpeg');
      expect(storedAtt.transferName, 'sunset.jpg');
      expect(storedAtt.width, 800);
      expect(storedAtt.height, 600);
    });

    test('incoming v2 emoji tapback persists and attaches to parent MessageState', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final t0 = DateTime.utc(2026, 2, 1, 10, 0).millisecondsSinceEpoch;

      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-PARENT-1',
          chatGuid: testChatGuid,
          text: 'Check out v2',
          isFromMe: true,
          dateCreatedMs: t0,
        ),
      );
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-EMOJI-REACT-1',
          chatGuid: testChatGuid,
          text: 'Reacted 🎉 to “Check out v2”',
          isFromMe: false,
          dateCreatedMs: t0 + 2000,
          associatedMessageGuid: 'p:0/INC-PARENT-1',
          associatedMessageType: '2006',
          associatedMessageEmoji: '🎉',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final stored = await MessageRepo.findByGuid('INC-EMOJI-REACT-1');
      expect(stored, isNotNull);
      expect(stored!.associatedMessageGuid, 'INC-PARENT-1');
      expect(stored.associatedMessageType, '2006');
      expect(stored.associatedMessageEmoji, '🎉');

      final parentState = seeded.msgSvc.getMessageStateIfExists('INC-PARENT-1');
      expect(parentState, isNotNull);
      expect(parentState!.associatedMessages.any((m) => m.guid == 'INC-EMOJI-REACT-1'), isTrue);
    });

    test('incoming edited and unsent updated-message events update stored row in place', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final t0 = DateTime.utc(2026, 2, 2, 10, 0).millisecondsSinceEpoch;

      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-EDITABLE-1',
          chatGuid: testChatGuid,
          text: 'Original typo',
          isFromMe: false,
          dateCreatedMs: t0,
        ),
      );
      final initialId = (await MessageRepo.findByGuid('INC-EDITABLE-1'))!.id!;

      // Edited update
      await server.emitUpdatedMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-EDITABLE-1',
          chatGuid: testChatGuid,
          text: 'Fixed spelling',
          isFromMe: false,
          dateCreatedMs: t0,
          dateEditedMs: t0 + 5000,
          messageSummaryInfo: [
            {'ust': true},
          ],
        ),
      );
      final afterEdit = await MessageRepo.findByGuid('INC-EDITABLE-1');
      expect(afterEdit!.id, initialId);
      expect(afterEdit.text, 'Fixed spelling');
      expect(afterEdit.dateEdited?.millisecondsSinceEpoch, t0 + 5000);
      expect(seeded.msgSvc.struct.getMessage('INC-EDITABLE-1')?.text, 'Fixed spelling');

      // Unsent update
      await server.emitUpdatedMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'INC-EDITABLE-1',
          chatGuid: testChatGuid,
          text: null,
          isFromMe: false,
          dateCreatedMs: t0,
          dateEditedMs: t0 + 10000,
          messageSummaryInfo: [
            {
              'ust': true,
              'retractedParts': [0],
              'originalTextRange': [0, 14],
            },
          ],
        ),
      );
      final afterUnsend = await MessageRepo.findByGuid('INC-EDITABLE-1');
      expect(afterUnsend!.id, initialId);
      expect(afterUnsend.hasUnsentParts, isTrue);
      expect(afterUnsend.retractedParts, contains(0));
    });

    test('incoming Poll state and vote events assemble live PollState and update standing votes', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final t0 = DateTime.utc(2026, 2, 3, 10, 0).millisecondsSinceEpoch;
      const pollGuid = 'POLL-ROOT-001';

      // 1. Poll creation message
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: pollGuid,
          chatGuid: testChatGuid,
          text: null,
          isFromMe: false,
          dateCreatedMs: t0,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          appPayload: MockBlueBubblesServer.buildPollStateAppPayload([
            (id: 'OPT-A', text: 'Pizza'),
            (id: 'OPT-B', text: 'Sushi'),
          ], sessionId: 'POLL-SESSION-1'),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final storedPoll = (await MessageRepo.findByGuid(pollGuid))!;
      final pollState = seeded.msgSvc.getOrCreatePollState(storedPoll);
      expect(pollState.poll.value?.options.map((o) => o.text), ['Pizza', 'Sushi']);
      expect(pollState.poll.value?.voterCount, 0);

      // 2. Participant votes for Pizza
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'POLL-VOTE-1',
          chatGuid: testChatGuid,
          text: null,
          isFromMe: false,
          handleId: 4,
          dateCreatedMs: t0 + 1000,
          associatedMessageGuid: pollGuid,
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          appPayload: MockBlueBubblesServer.buildPollVoteAppPayload(['OPT-A']),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(pollState.poll.value?.voterCount, 1);
      expect(pollState.poll.value?.votesFor('OPT-A'), hasLength(1));
      expect(pollState.poll.value?.votesFor('OPT-B'), isEmpty);

      // 3. Same participant changes vote to Sushi (newer 4000 supersedes earlier vote)
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'POLL-VOTE-2',
          chatGuid: testChatGuid,
          text: null,
          isFromMe: false,
          handleId: 4,
          dateCreatedMs: t0 + 2000,
          associatedMessageGuid: pollGuid,
          associatedMessageType: AppSessionTypes.POLL_VOTE,
          balloonBundleId: AppSessionTypes.pollsBalloonBundleId,
          appPayload: MockBlueBubblesServer.buildPollVoteAppPayload(['OPT-B']),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(pollState.poll.value?.voterCount, 1);
      expect(pollState.poll.value?.votesFor('OPT-A'), isEmpty);
      expect(pollState.poll.value?.votesFor('OPT-B'), hasLength(1));
    });

    test('Send Later scheduled -> sent transition settles latestMessage and suppresses stale pending copies', () async {
      await _seedActiveChat(guid: testChatGuid);
      final baseMs = DateTime.utc(2026, 2, 4, 9, 0).millisecondsSinceEpoch;
      final scheduledMs = DateTime.utc(2026, 2, 4, 15, 0).millisecondsSinceEpoch;

      // Existing ordinary message so chat has a real latestMessage first
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'NORMAL-MSG-1',
          chatGuid: testChatGuid,
          text: 'Before scheduled',
          isFromMe: false,
          dateCreatedMs: baseMs,
        ),
      );

      // 1. Pending Send Later message arrives (scheduleType: 2, scheduleState: 1)
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SEND-LATER-1',
          chatGuid: testChatGuid,
          text: 'Happy Birthday!',
          isFromMe: true,
          dateCreatedMs: scheduledMs,
          scheduleType: 2,
          scheduleState: 1,
          tempGuid: 'temp-sl-1',
        ),
      );

      final pending = await MessageRepo.findByGuid('SEND-LATER-1');
      expect(pending, isNotNull);
      expect(pending!.isPendingSendLater, isTrue);

      // 2. Scheduled time arrives -> macOS clears scheduleType/scheduleState and server emits updated-message
      await server.emitUpdatedMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SEND-LATER-1',
          chatGuid: testChatGuid,
          text: 'Happy Birthday!',
          isFromMe: true,
          dateCreatedMs: scheduledMs,
          dateDeliveredMs: scheduledMs + 500,
          scheduleType: null,
          scheduleState: null,
        ),
      );

      final sent = await MessageRepo.findByGuid('SEND-LATER-1');
      expect(sent!.isPendingSendLater, isFalse);
      expect(sent.isSendLater, isFalse);
      expect(ChatsSvc.getChatState(testChatGuid)?.latestMessage.value?.guid, 'SEND-LATER-1');

      // 3. Stale pending copy arrives late -> MUST be suppressed (ScheduleUpdate.stale)
      await server.emitUpdatedMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'SEND-LATER-1',
          chatGuid: testChatGuid,
          text: 'Happy Birthday!',
          isFromMe: true,
          dateCreatedMs: scheduledMs,
          scheduleType: 2,
          scheduleState: 1,
        ),
      );

      final afterStale = await MessageRepo.findByGuid('SEND-LATER-1');
      expect(afterStale!.isSendLater, isFalse);
      expect(afterStale.isPendingSendLater, isFalse);
    });

    test('duplicate new-message is deduped and out-of-order updated-message is buffered then flushed', () async {
      final seeded = await _seedActiveChat(guid: testChatGuid);
      final t0 = DateTime.utc(2026, 2, 5, 10, 0).millisecondsSinceEpoch;

      // 1. Duplicate new-message delivery
      final payload = MockBlueBubblesServer.buildMessageEventMap(
        guid: 'DUP-MSG-1',
        chatGuid: testChatGuid,
        text: 'Only once',
        isFromMe: false,
        dateCreatedMs: t0,
      );
      await server.emitNewMessage(payload);
      await server.emitNewMessage(payload);
      expect(await MessageRepo.getMessagesForChat(seeded.chat.id!), hasLength(1));

      // 2. Out-of-order: updated-message arrives BEFORE new-message
      final readMs = t0 + 9000;
      await server.emitUpdatedMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'OOO-MSG-1',
          chatGuid: testChatGuid,
          text: 'Out of order',
          isFromMe: true,
          dateCreatedMs: t0 + 1000,
          dateDeliveredMs: t0 + 2000,
          dateReadMs: readMs,
          tempGuid: 'temp-ooo-ignored',
        ),
      );
      // Must NOT exist in DB yet — it is parked waiting for new-message.
      expect(await MessageRepo.findByGuid('OOO-MSG-1'), isNull);

      // Now new-message arrives -> triggers flush of the parked updated-message!
      await server.emitNewMessage(
        MockBlueBubblesServer.buildMessageEventMap(
          guid: 'OOO-MSG-1',
          chatGuid: testChatGuid,
          text: 'Out of order',
          isFromMe: true,
          dateCreatedMs: t0 + 1000,
          tempGuid: 'temp-ooo-ignored',
        ),
      );
      // Allow the flushed front-of-queue update to finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final merged = await MessageRepo.findByGuid('OOO-MSG-1');
      expect(merged, isNotNull);
      expect(merged!.dateRead?.millisecondsSinceEpoch, readMs);
    });

    test('typing-indicator, chat-read-status-changed, and group-name-change socket events update state', () async {
      await _seedActiveChat(guid: testChatGuid);
      final chatState = ChatsSvc.getChatState(testChatGuid)!;

      // typing-indicator
      await server.emitTypingIndicator(chatGuid: testChatGuid, display: true);
      expect(chatState.showTypingIndicator.value, isTrue);
      await server.emitTypingIndicator(chatGuid: testChatGuid, display: false);
      expect(chatState.showTypingIndicator.value, isFalse);

      // chat-read-status-changed
      await server.emitChatReadStatusChanged(chatGuid: testChatGuid, read: false);
      expect(chatState.hasUnreadMessage.value, isTrue);
      await server.emitChatReadStatusChanged(
        chatGuid: testChatGuid,
        read: true,
        lastReadMessageTimestamp: DateTime.utc(2026, 3, 1).millisecondsSinceEpoch,
      );
      expect(chatState.hasUnreadMessage.value, isFalse);

      // group-name-change
      const groupGuid = 'any;+;bcb9a1843dfc4b65bb47ce50afec8d32';
      await _seedActiveChat(guid: groupGuid, displayName: 'Old Group', style: 43);
      server.onExact('GET', '/api/v1/chat/$groupGuid', (_) {
        final fixture = server.loadFixture('chat_one');
        final data = (fixture['body'] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
        data['guid'] = groupGuid;
        data['style'] = 43;
        data['displayName'] = 'Renamed Group';
        return MockResponse.json(fixture['body']!);
      }, once: true);

      await server.emitGroupNameChange(
        guid: 'GRP-NAME-CHG-1',
        chatGuid: groupGuid,
        newTitle: 'Renamed Group',
      );
      // ActionHandler calls handleNewOrUpdatedChat without awaiting it.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ChatsSvc.getChatState(groupGuid)?.displayName.value, 'Renamed Group');
    });
  });

  // ═══════════════════════════════════════════════════════════════════════════
  // 4. End-to-End Sync against Mock v2 Server
  // ═══════════════════════════════════════════════════════════════════════════

  group('End-to-end sync against MockBlueBubblesServer', () {
    test('ServerApi.info -> HandleSyncManager -> ChatSyncManager -> IncrementalSyncManager populates Drift cleanly', () async {
      // Load real curated fixture structures and assign distinct synthetic
      // addresses (replacing the server redactor's identical "REDACTED" strings)
      // so every handle/chat row has a distinct unique key in Drift.
      final rawHandles = ((server.loadFixture('handle_query')['body'] as Map)['data'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final syntheticAddresses = [
        'alice@example.com',
        'bob@example.com',
        '+15555550101',
        'person@example.com',
        '+15555550102',
      ];
      for (var i = 0; i < rawHandles.length; i++) {
        rawHandles[i]['address'] = syntheticAddresses[i];
      }
      server.handlesDataset = rawHandles;

      final rawChats = ((server.loadFixture('chat_query')['body'] as Map)['data'] as List)
          .take(2)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      rawChats[0]['chatIdentifier'] = 'person@example.com';
      rawChats[0]['displayName'] = '';
      rawChats[0]['participants'] = [rawHandles[3]];
      rawChats[1]['chatIdentifier'] = 'group-sync-test';
      rawChats[1]['displayName'] = 'Weekend Crew';
      rawChats[1]['participants'] = [rawHandles[0], rawHandles[1]];
      server.chatsDataset = rawChats;

      final rawMsgs = ((server.loadFixture('message_query')['body'] as Map)['data'] as List)
          .take(3)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      for (var i = 0; i < rawMsgs.length; i++) {
        rawMsgs[i]['text'] = 'Synced v2 message #$i';
        rawMsgs[i]['handle'] = rawHandles[3];
        rawMsgs[i]['handleId'] = rawHandles[3]['originalROWID'];
        rawMsgs[i]['chats'] = [
          {
            'originalROWID': rawChats[0]['originalROWID'],
            'guid': rawChats[0]['guid'],
            'style': 45,
            'chatIdentifier': 'person@example.com',
            'isArchived': false,
            'displayName': '',
          },
        ];
      }
      server.messagesDataset = rawMsgs;

      // Step 1: ServerApi.info()
      final infoRes = await httpSvc.server.info();
      final details = ServerDetails.fromServerInfo(Map<String, dynamic>.from(infoRes.data['data'] as Map));
      settingsSvc.serverDetailsChanges.value = details;
      expect(details.isV2Server, isTrue);

      // Step 2: HandleSyncManager
      final handleSync = HandleSyncManager();
      await handleSync.start();
      expect(handleSync.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(handleSync.handlesSynced, 5);
      final persistedHandles = await HandleRepo.getAll(hydrateContacts: false);
      expect(persistedHandles, hasLength(5));
      expect(persistedHandles.map((h) => h.address), containsAll(syntheticAddresses));

      // Step 3: ChatSyncManager
      final chatSync = ChatSyncManager();
      await chatSync.start();
      expect(chatSync.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(chatSync.chatsSynced, 2);
      final persistedChats = await ChatRepo.getAllChats();
      expect(persistedChats, hasLength(2));
      final groupChat = persistedChats.firstWhere((c) => c.guid == rawChats[1]['guid']);
      expect(groupChat.displayName, 'Weekend Crew');
      expect(groupChat.handles, hasLength(2));
      expect(ChatsSvc.findChatByGuid(rawChats[0]['guid'] as String), isNotNull);

      // Step 4: IncrementalSyncManager (v2 path with created + updated/edited/retracted passes)
      server.clearRequests();
      // Return rawMsgs only on the created pass (dateField == null), empty on change-date passes.
      server.onExact('POST', '/api/v1/message/query', (req) {
        final dateField = req.jsonBody?['dateField'];
        if (dateField != null) {
          return MockResponse.json({
            'status': 200,
            'message': 'Success',
            'data': <dynamic>[],
            'metadata': {'total': 0, 'offset': 0, 'limit': 100, 'count': 0},
          });
        }
        return MockResponse.json({
          'status': 200,
          'message': 'Success',
          'data': rawMsgs,
          'metadata': {'total': rawMsgs.length, 'offset': 0, 'limit': 100, 'count': rawMsgs.length},
        });
      });

      final incrementalSync = IncrementalSyncManager(
        startTimestamp: DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
        saveMarker: true,
      );
      await incrementalSync.start();

      expect(incrementalSync.status.value, SyncStatus.COMPLETED_SUCCESS);
      expect(incrementalSync.messagesSynced, 3);

      // Verify v2 IncrementalSyncManager queried all 4 dateField passes (null, updated, edited, retracted)
      // and requested 'appPayload' in withQuery.
      final queryReqs = server.requestsFor('POST', '/api/v1/message/query');
      expect(queryReqs.map((r) => r.jsonBody?['dateField']).toList(), [null, 'updated', 'edited', 'retracted']);
      expect(queryReqs.first.jsonBody?['with'], contains('appPayload'));

      // Verify all 3 messages persisted in Drift and linked to the synced chat.
      final dmChat = (await ChatRepo.findByGuid(rawChats[0]['guid'] as String))!;
      final syncedMsgs = await MessageRepo.getMessagesForChat(dmChat.id!);
      expect(syncedMsgs, hasLength(3));
      expect(syncedMsgs.map((m) => m.guid), containsAll(rawMsgs.map((m) => m['guid'])));
      expect(settingsSvc.settings.lastIncrementalSync.value, greaterThan(0));
    });
  });
}
