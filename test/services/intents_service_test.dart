import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/app/layouts/chat_creator/new_chat_creator.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/conversation_view.dart';
import 'package:bluebubbles/app/layouts/settings/pages/scheduling/scheduled_messages_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/server/server_management_panel.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/intents_service.dart';
import 'package:bluebubbles/services/network/api/facetime_api.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart' hide Intent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:receive_intent/receive_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _RecordingNavigatorService extends NavigatorService {
  final List<({Widget widget, String type})> pushed = [];
  final List<Widget?> openedSettings = [];
  int closeSectionsCalls = 0;
  int closeAllConversationViewCalls = 0;

  @override
  Future<void> pushAndRemoveUntil(
    BuildContext context,
    Widget widget,
    bool Function(Route) predicate, {
    bool closeActiveChat = true,
    bool animate = true,
  }) async {
    pushed.add((widget: widget, type: 'pushAndRemoveUntil'));
  }

  @override
  Future<void> openSettings({Widget? initialPage}) async {
    openedSettings.add(initialPage);
  }

  @override
  void closeSections() {
    closeSectionsCalls++;
  }

  @override
  void closeAllConversationView(BuildContext context) {
    closeAllConversationViewCalls++;
  }
}

class _FakeFaceTimeApi extends FaceTimeApi {
  _FakeFaceTimeApi(super.svc);

  final List<String> answeredUuids = [];
  String? linkToReturn;

  @override
  Future<Response> answer(String callUuid, {CancelToken? cancelToken}) async {
    answeredUuids.add(callUuid);
    return Response(
      requestOptions: RequestOptions(path: '/api/v1/facetime/answer/$callUuid'),
      statusCode: 200,
      data: linkToReturn == null
          ? {'status': 200, 'data': {}}
          : {
              'status': 200,
              'data': {'link': linkToReturn},
            },
    );
  }
}

class _FakeHttpService extends HttpService {
  _FakeHttpService() {
    init();
    dio.httpClientAdapter = _NoopAdapter();
  }

  late final _FakeFaceTimeApi fakeFaceTime = _FakeFaceTimeApi(this);

  @override
  FaceTimeApi get faceTime => fakeFaceTime;
}

class _NoopAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString('{"status":200,"data":{}}', 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _FakeMethodChannelService extends MethodChannelService {
  _FakeMethodChannelService() {
    actions = MethodChannelActions(this);
  }

  final Map<String, String> contentUriPaths = {};
  final List<String> requestedUris = [];

  @override
  Future<dynamic> invokeMethod(String method, [dynamic arguments]) async {
    if (method == 'get-content-uri-path') {
      final uri = (arguments as Map)['uri'] as String;
      requestedUris.add(uri);
      return contentUriPaths[uri] ?? '';
    }
    return null;
  }
}

Future<void> _waitUntil(bool Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) break;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  // Touch StartupTasks.uiReady in the root zone (outside any testWidgets FakeAsync zone)
  // so its Completer's future resolves cleanly across all tests in this file.
  final _ = StartupTasks.uiReady.isCompleted;

  late Directory tempDir;
  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late LifecycleService lifecycleSvc;
  late ChatsService chatsSvc;
  late HandleService handleSvc;
  late _RecordingNavigatorService navSvc;
  late _FakeHttpService httpSvc;
  late _FakeMethodChannelService mcSvc;
  late IntentsService intentsSvc;

  setUp(() async {
    await GetIt.I.reset();
    Get.reset();
    setCapabilitiesForTesting(PlatformCapabilities.android());

    tempDir = await Directory.systemTemp.createTemp('bb_intents_test_');
    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    await Database.init(testOverride: AppDatabase.inMemory());

    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    prefsSvc = SharedPreferencesService();
    await prefsSvc.init();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    lifecycleSvc = LifecycleService();
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc);

    handleSvc = HandleService();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    navSvc = _RecordingNavigatorService();
    Get.put<NavigatorService>(navSvc);

    httpSvc = _FakeHttpService();
    GetIt.I.registerSingleton<HttpService>(httpSvc);

    mcSvc = _FakeMethodChannelService();
    GetIt.I.registerSingleton<MethodChannelService>(mcSvc);

    GetIt.I.registerSingleton<NotificationsService>(NotificationsService());

    intentsSvc = IntentsService();
    GetIt.I.registerSingleton<IntentsService>(intentsSvc);
  });

  tearDown(() async {
    await intentsSvc.close();
    setCapabilitiesForTesting(null);
    Get.reset();
    await GetIt.I.reset();
    await Database.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> mountHostApp(WidgetTester tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: Text('Home'))));
    await tester.pump();
  }

  group('IntentsService — PR #3607 cold-start imessage:// & intent routing', () {
    // Must run first while StartupTasks.uiReady is still uncompleted!
    testWidgets('imessage:// link waits for StartupTasks.waitForUI, resolves HandleRepo, and opens NewChatCreator', (
      tester,
    ) async {
      expect(StartupTasks.uiReady.isCompleted, isFalse);
      await mountHostApp(tester);

      await tester.runAsync(() async {
        final contact = await ContactRepo.upsertContact(
          ContactV2(nativeContactId: 'c-alice', displayName: 'Alice Example', firstName: 'Alice', lastName: 'Example'),
        );
        final handle = await HandleRepo.upsertHandle(
          Handle(
            address: '+15551234567',
            service: 'iMessage',
            originalROWID: 101,
          ),
        );
        await ContactRepo.replaceHandleLinks(contact.id!, [handle.id!]);

        intentsSvc.handleIntent(
          const Intent(
            action: 'android.intent.action.VIEW',
            data: 'imessage://+15551234567&body=Hello%20there',
          ),
          isInitialIntent: true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // Must NOT attempt navigation before UI is ready.
        expect(navSvc.pushed, isEmpty);

        // Once UI signals ready, handle resolves via HandleRepo and opens NewChatCreator.
        StartupTasks.uiReady.complete();
        await _waitUntil(() => navSvc.pushed.isNotEmpty);
      });

      expect(navSvc.pushed, hasLength(1));
      final creator = navSvc.pushed.single.widget as NewChatCreator;
      expect(creator.initialSelected, hasLength(1));
      expect(creator.initialSelected.single.address, '+15551234567');
      expect(creator.initialSelected.single.displayName, 'Alice Example');
      expect(creator.initialText, 'Hello there');
    });

    testWidgets('imessage:// link falls back to raw address when handle is absent in Drift', (tester) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);

      await tester.runAsync(() async {
        intentsSvc.handleIntent(
          const Intent(
            action: 'android.intent.action.VIEW',
            data: 'imessage://unknown@example.com?body=Ping',
          ),
          isInitialIntent: false,
        );
        await _waitUntil(() => navSvc.pushed.isNotEmpty);
      });

      expect(navSvc.pushed, hasLength(1));
      final creator = navSvc.pushed.single.widget as NewChatCreator;
      expect(creator.initialSelected.single.address, 'unknown@example.com');
      expect(creator.initialSelected.single.displayName, 'unknown@example.com');
      expect(creator.initialText, 'Ping');
    });

    testWidgets('SEND and SEND_MULTIPLE intents resolve content URIs, preserve text, and open NewChatCreator or chat', (
      tester,
    ) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);

      late Chat chat;
      await tester.runAsync(() async {
        final f1 = File(p.join(tempDir.path, 'pic1.png'))..writeAsBytesSync([1, 2, 3]);
        final f2 = File(p.join(tempDir.path, 'pic2.png'))..writeAsBytesSync([4, 5, 6, 7]);
        mcSvc.contentUriPaths['content://media/1'] = f1.path;
        mcSvc.contentUriPaths['content://media/2'] = f2.path;

        // 1. SEND_MULTIPLE with no shortcut ID -> opens NewChatCreator with both attachments & text.
        intentsSvc.handleIntent(
          const Intent(
            action: 'android.intent.action.SEND_MULTIPLE',
            extra: {
              'android.intent.extra.TEXT': 'Check these out',
              'android.intent.extra.STREAM': ['content://media/1', 'content://media/2'],
            },
          ),
          isInitialIntent: false,
        );
        await _waitUntil(() => navSvc.pushed.isNotEmpty);

        expect(mcSvc.requestedUris, ['content://media/1', 'content://media/2']);
        expect(navSvc.pushed, hasLength(1));
        final creator = navSvc.pushed.single.widget as NewChatCreator;
        expect(creator.initialText, 'Check these out');
        expect(creator.initialAttachments, hasLength(2));
        expect(creator.initialAttachments[0].name, 'pic1.png');
        expect(creator.initialAttachments[1].size, 4);

        // 2. SEND targeting an existing chat shortcut ID -> opens ConversationView and pre-fills controller.
        chat = await ChatRepo.upsertChat(
          Chat(guid: 'iMessage;-;+15559990000', chatIdentifier: '+15559990000'),
        );
        navSvc.pushed.clear();

        intentsSvc.handleIntent(
          Intent(
            action: 'android.intent.action.SEND',
            extra: {
              'android.intent.extra.shortcut.ID': chat.guid,
              'android.intent.extra.TEXT': 'Shared note',
              'android.intent.extra.STREAM': 'content://media/1',
            },
          ),
          isInitialIntent: false,
        );
        await _waitUntil(() => navSvc.pushed.isNotEmpty);
      });

      expect(navSvc.pushed, hasLength(1));
      expect(navSvc.pushed.single.widget, isA<ConversationView>());
      expect(cvc(chat).textController.text, 'Shared note');
      expect(cvc(chat).pickedAttachments.value, hasLength(1));
      expect(cvc(chat).pickedAttachments.value.single.name, 'pic1.png');
    });

    testWidgets('updates LifecycleSvc.isBubble on EVERY intent so non-bubble launches clear stale bubble flag', (
      tester,
    ) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);

      intentsSvc.handleIntent(
        const Intent(action: 'android.intent.action.MAIN', extra: {'bubble': true}),
        isInitialIntent: true,
      );
      await tester.pump();
      expect(LifecycleSvc.isBubble, isTrue);

      intentsSvc.handleIntent(
        const Intent(action: 'android.intent.action.MAIN', extra: {}),
        isInitialIntent: false,
      );
      await tester.pump();
      expect(LifecycleSvc.isBubble, isFalse);
    });

    testWidgets('openChat routes special GUIDs (-1, -2, scheduled), active chat vs isInitialIntent, and missing chat', (
      tester,
    ) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);

    await tester.runAsync(() async {
      // -2 -> ServerManagementPanel
      await intentsSvc.openChat('-2', isInitialIntent: false);
      expect(navSvc.openedSettings.last, isA<ServerManagementPanel>());

      // scheduled -> ScheduledMessagesPanel
      await intentsSvc.openChat('chat-scheduled', isInitialIntent: false);
      expect(navSvc.openedSettings.last, isA<ScheduledMessagesPanel>());

      // Unknown chat GUID -> safe no-op
      await intentsSvc.openChat('iMessage;-;missing', isInitialIntent: false);
      expect(navSvc.pushed, isEmpty);

      // Active chat on stream path (isInitialIntent: false) -> skips navigation, closes sections, fills draft
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;active1', chatIdentifier: 'active1'));
      chatsSvc.getOrCreateChatState(chat);
      chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);

      await intentsSvc.openChat(chat.guid, text: 'Draft on open chat', isInitialIntent: false);
      expect(navSvc.pushed, isEmpty);
      expect(navSvc.closeSectionsCalls, 1);
      expect(cvc(chat).textController.text, 'Draft on open chat');

      // Same chat on initial intent path (isInitialIntent: true) -> navigates explicitly despite stale activeChat
      await intentsSvc.openChat(chat.guid, isInitialIntent: true);
      expect(navSvc.pushed, hasLength(1));
      expect(navSvc.pushed.single.widget, isA<ConversationView>());
      expect(intentsSvc.pendingOpenChatGuid, isNull);

      // -1 -> closes sections, conversation views, and clears active chat
      await intentsSvc.openChat('-1', isInitialIntent: false);
      expect(navSvc.closeAllConversationViewCalls, 1);
      expect(chatsSvc.activeChat, isNull);
    });
    });

    testWidgets('leaveBubbleChat deactivates chat and closes nested sections/conversation views safely', (tester) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);
      await tester.runAsync(() async {
        final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;bubble1', chatIdentifier: 'bubble1'));
        chatsSvc.getOrCreateChatState(chat);
        chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);
      });

      intentsSvc.leaveBubbleChat();
      await tester.pump();

      expect(chatsSvc.activeChat, isNull);
      expect(navSvc.closeSectionsCalls, 1);
      expect(navSvc.closeAllConversationViewCalls, 1);
    });

    test('close() is safe even when init() was never called (desktop/web)', () async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await intentsSvc.init(); // early returns on non-mobile
      await expectLater(intentsSvc.close(), completes);
    });

    testWidgets('answerFaceTime calls FaceTimeApi.answer and closes loading dialog', (tester) async {
      if (!StartupTasks.uiReady.isCompleted) StartupTasks.uiReady.complete();
      await mountHostApp(tester);
      const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
      final launchedUrls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        urlLauncherChannel,
        (call) async {
          if (call.method == 'launch' || call.method == 'launchUrl') {
            launchedUrls.add((call.arguments as Map)['url'] as String);
            return true;
          }
          return true;
        },
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(urlLauncherChannel, null),
      );

      httpSvc.fakeFaceTime.linkToReturn = 'https://facetime.apple.com/join#abc';
      await tester.runAsync(() => intentsSvc.answerFaceTime('ft-uuid-1'));
      await tester.pump();

      expect(httpSvc.fakeFaceTime.answeredUuids, ['ft-uuid-1']);
      expect(launchedUrls, ['https://facetime.apple.com/join#abc']);
    });
  });
}
