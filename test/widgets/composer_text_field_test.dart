import 'dart:io';

import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/message_edit_field.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/conversation_text_field.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/picked_attachment.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/reply_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/send_button.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/text_field_suffix.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show MessageReplyContext, ServerDetails;
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/send_data.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Valid 1x1 transparent PNG bytes for testing image attachment chips without disk I/O.
final Uint8List _tinyPngBytes = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

const ServerDetails _sequoiaV2Server = ServerDetails(
  macOSVersion: 15,
  macOSMinorVersion: 2,
  serverVersion: '1.9.9',
  serverVersionCode: 298,
  apiVersions: [1, 2],
);

class _TestSettingsService extends SettingsService {
  final Rx<ServerDetails> testServerDetails = const ServerDetails.empty().obs;

  @override
  ServerDetails get serverDetails => testServerDetails.value;

  @override
  ServerDetails getServerDetails() => testServerDetails.value;
}

class _FakeTypingIndicatorService extends TypingIndicatorService {
  final List<String> started = [];
  final List<String> stopped = [];

  @override
  Future<void> startTyping(String chatGuid) async {
    started.add(chatGuid);
  }

  @override
  Future<void> stopTyping(String chatGuid) async {
    stopped.add(chatGuid);
  }

  @override
  Future<void> stopAllTyping() async {
    stopped.add('*');
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

ThemeData _testTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
  );
  return base.copyWith(
    extensions: [
      const BubbleText(bubbleText: TextStyle(fontSize: 15)),
      BubbleColors(
        iMessageBubbleColor: base.colorScheme.primary,
        oniMessageBubbleColor: base.colorScheme.onPrimary,
        receivedBubbleColor: base.colorScheme.surfaceContainerHighest,
        onReceivedBubbleColor: base.colorScheme.onSurface,
      ),
    ],
  );
}

Widget _wrapApp(Widget child, {Chat? chat, Size size = const Size(600, 800)}) {
  Widget body = Align(alignment: Alignment.bottomCenter, child: child);
  if (chat != null) {
    final state = ChatsSvc.getChatState(chat.guid);
    if (state != null) {
      body = ChatStateScope(chatState: state, child: body);
    }
  }
  return GetMaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _testTheme(),
    home: MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: true),
      child: Scaffold(body: body),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tempDir;
  late _TestSettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late FilesystemService filesystemSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late ChatsService chatsSvc;
  late _FakeTypingIndicatorService typingSvc;
  late Chat iMessageChat;
  late Chat groupChat;
  late Chat smsChat;

  const MethodChannel recordChannel = MethodChannel('com.llfbandit.record/messages');

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      recordChannel,
      (MethodCall call) async => null,
    );
    tempDir = await Directory.systemTemp.createTemp('bb_composer_test_');
    await GetIt.I.reset();
    Get.reset();
    Get.testMode = true;
    MentionTextEditingController.richClipboard = null;
    // Web capabilities keep Capabilities.hasLocalFileSystem == false so
    // RecorderController (audio_waveforms) doesn't touch native channels unless
    // explicitly enabled, while prefersDesktopInteractions == true.
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = _TestSettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.skin.value = Skins.iOS;
    settingsSvc.settings.spellcheck.value = false;
    settingsSvc.settings.replaceEmoticonsWithEmoji.value = false;
    settingsSvc.settings.autoOpenKeyboard.value = false;
    settingsSvc.settings.sendDelay.value = 0;
    settingsSvc.settings.enablePrivateAPI.value = false;
    settingsSvc.settings.privateSubjectLine.value = false;
    settingsSvc.settings.privateSendTypingIndicators.value = false;
    settingsSvc.settings.recipientAsPlaceholder.value = false;
    settingsSvc.settings.scrollToBottomOnSend.value = false;
    settingsSvc.settings.redactedMode.value = false;
    settingsSvc.settings.hideContactInfo.value = false;
    settingsSvc.settings.hideMessageContent.value = false;
    settingsSvc.settings.reduceMotion.value = true;
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService()
      ..appDocDir = tempDir
      ..fontExistsOnDisk.value = false;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    GetIt.I.registerSingleton<ThemesService>(ThemesService());

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    chatsSvc.loadedAllChats.complete();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    typingSvc = _FakeTypingIndicatorService();
    GetIt.I.registerSingleton<TypingIndicatorService>(typingSvc);

    final aliceHandle = await HandleRepo.upsertHandle(
      Handle(
        address: '+15551112222',
        formattedAddress: '+1 (555) 111-2222',
        service: 'iMessage',
        contacts: [ContactV2(nativeContactId: 'c-alice', displayName: 'Alice Smith', firstName: 'Alice')],
      ),
    );
    final bobHandle = await HandleRepo.upsertHandle(
      Handle(
        address: '+15553334444',
        formattedAddress: '+1 (555) 333-4444',
        service: 'iMessage',
        contacts: [ContactV2(nativeContactId: 'c-bob', displayName: 'Bob Jones', firstName: 'Bob')],
      ),
    );
    final alicePopulated = Handle(
      id: aliceHandle.id,
      address: '+15551112222',
      formattedAddress: '+1 (555) 111-2222',
      service: 'iMessage',
      contacts: [
        ContactV2(
          id: 1,
          nativeContactId: 'c-alice',
          displayName: 'Alice Smith',
          firstName: 'Alice',
          lastName: 'Smith',
          isNative: true,
        ),
      ],
    );
    final bobPopulated = Handle(
      id: bobHandle.id,
      address: '+15553334444',
      formattedAddress: '+1 (555) 333-4444',
      service: 'iMessage',
      contacts: [
        ContactV2(
          id: 2,
          nativeContactId: 'c-bob',
          displayName: 'Bob Jones',
          firstName: 'Bob',
          lastName: 'Jones',
          isNative: true,
        ),
      ],
    );

    iMessageChat = await ChatRepo.upsertChat(
      Chat(
        guid: 'iMessage;-;+15551112222',
        chatIdentifier: '+15551112222',
        style: 45,
        handles: [aliceHandle],
      ),
      syncHandles: true,
    );
    iMessageChat.handles = [alicePopulated];

    groupChat = await ChatRepo.upsertChat(
      Chat(
        guid: 'iMessage;+;group-chat-1',
        chatIdentifier: 'group-chat-1',
        displayName: 'Project Crew',
        style: 43,
        handles: [aliceHandle, bobHandle],
      ),
      syncHandles: true,
    );
    groupChat.handles = [alicePopulated, bobPopulated];

    smsChat = await ChatRepo.upsertChat(
      Chat(
        guid: 'SMS;-;+15559998888',
        chatIdentifier: '+15559998888',
        style: 45,
      ),
    );

    await chatsSvc.addChat(iMessageChat, immediate: true);
    await chatsSvc.addChat(groupChat, immediate: true);
    await chatsSvc.addChat(smsChat, immediate: true);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(recordChannel, null);
    MentionTextEditingController.richClipboard = null;
    Get.reset();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ConversationViewController makeCvc(Chat chat, {String? tag}) {
    final controller = cvc(chat, tag: tag);
    addTearDown(() {
      controller.disposeComposer();
      controller.deleteIfCurrent();
    });
    return controller;
  }

  /// Mounts [ConversationTextField] and intercepts `controller.sendFunc` so sends
  /// are captured in [sent] without hitting [OutgoingMsgHandler].
  Future<List<SendData>> mountConversationComposer(
    WidgetTester tester,
    ConversationViewController controller, {
    Size size = const Size(600, 800),
  }) async {
    final sent = <SendData>[];
    await tester.pumpWidget(
      _wrapApp(
        ConversationTextField(parentController: controller),
        chat: controller.chat,
        size: size,
      ),
    );
    await tester.pump();
    // Snapshot data.attachments because ConversationTextField.sendMessage passes
    // the live RxList reference into SendData and clears it immediately after send().
    controller.sendFunc = (data) async => sent.add(
          SendData(
            attachments: List<PlatformFile>.from(data.attachments),
            text: data.text,
            runs: List<Run>.from(data.runs),
            subject: data.subject,
            replyGuid: data.replyGuid,
            replyPart: data.replyPart,
            effectId: data.effectId,
            isAudioMessage: data.isAudioMessage,
          ),
        );
    return sent;
  }

  // ===========================================================================
  // 1. Rendering — iMessage vs SMS, skins, placeholder & send button state
  // ===========================================================================

  group('Rendering — iMessage vs SMS, skins, placeholder & send button state', () {
    testWidgets('renders iMessage vs SMS hint text, recipientAsPlaceholder, and toggles SendButton visibility on text',
        (tester) async {
      final imCvc = makeCvc(iMessageChat);
      await mountConversationComposer(tester, imCvc);

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration?.hintText, 'iMessage');

      // Empty composer shows firstChild of AnimatedCrossFade (not SendButton).
      AnimatedCrossFade crossFade() => tester.widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade));
      expect(crossFade().crossFadeState, CrossFadeState.showFirst);

      // Typing text switches to showSecond (SendButton with iOS arrow_up + primary circle).
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pumpAndSettle();
      expect(crossFade().crossFadeState, CrossFadeState.showSecond);
      expect(find.byIcon(CupertinoIcons.arrow_up), findsOneWidget);

      final sendTextButton = tester.widget<TextButton>(
        find.descendant(of: find.byType(SendButton), matching: find.byType(TextButton)),
      );
      final bgColor = sendTextButton.style?.backgroundColor?.resolve({});
      expect(bgColor, _testTheme().colorScheme.primary);

      // Clearing text transitions back to showFirst.
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      expect(crossFade().crossFadeState, CrossFadeState.showFirst);

      // recipientAsPlaceholder uses ChatState title when enabled.
      chatsSvc.getChatState(iMessageChat.guid)!.title.value = 'Alice Smith';
      settingsSvc.settings.recipientAsPlaceholder.value = true;
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'Alice Smith');
      settingsSvc.settings.recipientAsPlaceholder.value = false;

      // Flush debounced draft timer from typing above before unmounting.
      await tester.pump(const Duration(milliseconds: 600));

      // SMS chat renders "Text Forwarding" hint text.
      final smsCvc = makeCvc(smsChat);
      await mountConversationComposer(tester, smsCvc);
      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'Text Forwarding');
    });

    testWidgets('adapts SendButton icon and TextFieldSuffix placement across iOS, Material, and Samsung skins',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      controller.textController.text = 'Ready';

      // Material skin: Icons.send_outlined inside TextFieldComponent suffixIcon
      settingsSvc.settings.skin.value = Skins.Material;
      await mountConversationComposer(tester, controller);
      expect(find.byIcon(Icons.send_outlined), findsOneWidget);
      expect(
        find.descendant(of: find.byType(TextFieldComponent), matching: find.byType(TextFieldSuffix)),
        findsOneWidget,
      );

      // Samsung skin: TextFieldSuffix is placed OUTSIDE TextFieldComponent in the outer Row
      settingsSvc.settings.skin.value = Skins.Samsung;
      await tester.pumpWidget(
        _wrapApp(ConversationTextField(parentController: controller), chat: iMessageChat),
      );
      await tester.pump();
      expect(
        find.descendant(of: find.byType(TextFieldComponent), matching: find.byType(TextFieldSuffix)),
        findsNothing,
      );
      expect(find.byType(TextFieldSuffix), findsOneWidget);
    });

    testWidgets('chat creator mode uses New Message / custom hint, hides SendButton when empty, respects alwaysShowSend',
        (tester) async {
      final focusNode = FocusNode();
      final textCtrl = MentionTextEditingController(focusNode: focusNode);
      addTearDown(() {
        textCtrl.dispose();
        focusNode.dispose();
      });

      var sendCount = 0;
      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            textController: textCtrl,
            controller: null,
            recorderController: null,
            focusNode: focusNode,
            sendMessage: ({String? effect}) async => sendCount++,
          ),
        ),
      );
      await tester.pump();

      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'New Message');
      expect(find.byType(SendButton), findsNothing);

      // Typing text reveals SendButton in chat creator mode
      await tester.enterText(find.byType(TextField), 'Hi new chat');
      await tester.pump();
      expect(find.byType(SendButton), findsOneWidget);
      await tester.tap(find.byType(SendButton));
      await tester.pump();
      expect(sendCount, 1);

      // Custom hintText & alwaysShowSend with a resolved controller
      textCtrl.clear();
      final resolvedCvc = makeCvc(iMessageChat);
      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            textController: resolvedCvc.textController,
            controller: resolvedCvc,
            recorderController: null,
            focusNode: focusNode,
            hintText: 'iMessage (Alice)',
            alwaysShowSend: true,
            hideMediaPicker: true,
            sendMessage: ({String? effect}) async => sendCount++,
          ),
        ),
      );
      await tester.pump();

      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'iMessage (Alice)');
      expect(find.byType(SendButton), findsOneWidget);
    });

    testWidgets('SendButton sendDelay counts down, allows cancelling mid-countdown, and sends on completion',
        (tester) async {
      settingsSvc.settings.sendDelay.value = 2;
      var sendCount = 0;

      await tester.pumpWidget(
        _wrapApp(
          SendButton(
            onLongPress: () {},
            sendMessage: () => sendCount++,
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.arrow_up), findsOneWidget);

      // First tap starts delay animation -> icon turns into cancel xmark
      await tester.tap(find.byType(SendButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(sendCount, 0);
      expect(find.byIcon(CupertinoIcons.xmark), findsOneWidget);

      // Tapping again mid-countdown cancels the send and restores arrow_up
      await tester.tap(find.byType(SendButton));
      await tester.pump();
      expect(sendCount, 0);
      expect(find.byIcon(CupertinoIcons.arrow_up), findsOneWidget);

      // Starting countdown and letting it complete fires sendMessage once
      await tester.tap(find.byType(SendButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pump();
      expect(sendCount, 1);
      expect(find.byIcon(CupertinoIcons.arrow_up), findsOneWidget);
    });
  });

  // ===========================================================================
  // 2. Text input, send guards, keyboard shortcuts & auto-effects
  // ===========================================================================

  group('Text input, send guards, keyboard shortcuts & auto-effects', () {
    testWidgets('entering text and tapping SendButton submits SendData, clears composer, and clears draft',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      await tester.enterText(find.byType(TextField), 'Hello world!');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();

      expect(sent, hasLength(1));
      expect(sent.single.text, 'Hello world!');
      expect(sent.single.subject, '');
      expect(sent.single.attachments, isEmpty);
      expect(sent.single.effectId, isNull);
      expect(controller.textController.text, isEmpty);
      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value, '');

      // Flush any 500ms draft debounce timer from enterText
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('onSubmitted guards empty and whitespace-only text while allowing non-empty submission',
        (tester) async {
      // Mobile mode with sendWithReturn sets TextInputAction.send
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      settingsSvc.settings.sendWithReturn.value = true;

      final controller = makeCvc(iMessageChat);
      var sendCalls = 0;

      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            subjectTextController: controller.subjectTextController,
            textController: controller.textController,
            controller: controller,
            recorderController: null,
            sendMessage: ({String? effect}) async => sendCalls++,
          ),
          chat: iMessageChat,
        ),
      );
      await tester.pump();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.textInputAction, TextInputAction.send);

      // Empty & whitespace-only onSubmitted must be ignored
      field.onSubmitted?.call('');
      field.onSubmitted?.call('   \t\n  ');
      await tester.pump();
      expect(sendCalls, 0);

      // Non-empty onSubmitted sends
      field.onSubmitted?.call('Valid message');
      await tester.pump();
      expect(sendCalls, 1);
    });

    testWidgets('Desktop Enter sends message whereas Shift+Enter does not send', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Line 1');
      await tester.pump();

      // Shift+Enter must NOT submit
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(sent, isEmpty);

      // Plain Enter submits and clears the field
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.text, 'Line 1');
      expect(controller.textController.text, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('Mobile physical Enter with sendWithReturn blocks whitespace-only text and sends non-empty text',
        (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));
      settingsSvc.settings.sendWithReturn.value = true;

      final controller = makeCvc(iMessageChat);
      var sendCalls = 0;

      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            subjectTextController: controller.subjectTextController,
            textController: controller.textController,
            controller: controller,
            recorderController: null,
            sendMessage: ({String? effect}) async => sendCalls++,
          ),
          chat: iMessageChat,
        ),
      );
      await tester.pump();

      controller.focusNode.requestFocus();
      await tester.pump();

      // Whitespace-only + Enter clears text and does NOT call sendMessage
      controller.textController.text = '   ';
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sendCalls, 0);
      expect(controller.textController.text, isEmpty);

      // Real text + Enter calls sendMessage
      controller.textController.text = 'Hello mobile';
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sendCalls, 1);
    });

    testWidgets('auto-detects screen effects from trigger phrases only when Private API is enabled', (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      await tester.enterText(find.byType(TextField), 'Happy Birthday!!!');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();
      expect(sent.last.effectId, effectMap['balloons']);

      await tester.enterText(find.byType(TextField), 'Congrats!');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();
      expect(sent.last.effectId, effectMap['confetti']);

      // With Private API disabled, trigger phrases send without an effect
      settingsSvc.settings.enablePrivateAPI.value = false;
      await tester.enterText(find.byType(TextField), 'pew pew');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();
      expect(sent.last.effectId, isNull);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('scheduled send rejects past dates and messages containing mentions or formatting runs',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.testServerDetails.value = _sequoiaV2Server;
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      // Past scheduled date blocks send and keeps text
      controller.scheduledDate.value = DateTime.now().subtract(const Duration(hours: 1));
      controller.textController.text = 'Too late';
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(controller.textController.text, 'Too late');

      // Future scheduled date + formatted run blocks send
      controller.scheduledDate.value = DateTime.now().add(const Duration(hours: 2));
      controller.textController.setTextAndRuns('Bold later', [
        Run(range: const [0, 4], attributes: Attributes(rawAttributes: const {'__kIMTextBoldAttributeName': 1})),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(controller.textController.text, 'Bold later');

      // Future scheduled date + mention run blocks send
      controller.textController.setTextAndRuns('Hi Alice', [
        Run(
          range: const [3, 5],
          attributes: Attributes(rawAttributes: const {'__kIMMentionConfirmedMention': '+15551112222'}),
        ),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  // ===========================================================================
  // 3. Subject line mode
  // ===========================================================================

  group('Subject line mode', () {
    testWidgets('shows subject field only for iMessage when Private API and privateSubjectLine are enabled',
        (tester) async {
      final imCvc = makeCvc(iMessageChat);
      final smsCvc = makeCvc(smsChat);

      // Private API off -> no subject field
      settingsSvc.settings.enablePrivateAPI.value = false;
      settingsSvc.settings.privateSubjectLine.value = true;
      await mountConversationComposer(tester, imCvc);
      expect(find.byType(TextField), findsOneWidget);

      // Private API on + privateSubjectLine on + iMessage -> 2 TextFields (Subject + Body)
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateSubjectLine.value = true;
      await mountConversationComposer(tester, imCvc);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(tester.widget<TextField>(find.byType(TextField).first).decoration?.hintText, 'Subject');
      expect(tester.widget<TextField>(find.byType(TextField).last).decoration?.hintText, 'iMessage');

      // SMS chat hides subject field even when settings are enabled
      await mountConversationComposer(tester, smsCvc);
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'Text Forwarding');
    });

    testWidgets('supports sending subject-only and subject+body messages, and Tab / Shift+Tab focus switching',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateSubjectLine.value = true;

      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      final subjectField = find.byType(TextField).first;
      final bodyField = find.byType(TextField).last;

      // Focus subject -> Tab moves focus to body -> Shift+Tab moves back to subject
      controller.subjectFocusNode.requestFocus();
      await tester.pump();
      expect(controller.subjectFocusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(controller.focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(controller.subjectFocusNode.hasPrimaryFocus, isTrue);

      // Subject-only enables SendButton and sends subject with empty body
      await tester.enterText(subjectField, 'Quick Headline');
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade)).crossFadeState,
        CrossFadeState.showSecond,
      );
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();

      expect(sent, hasLength(1));
      expect(sent.single.subject, 'Quick Headline');
      expect(sent.single.text, '');
      expect(controller.subjectTextController.text, isEmpty);

      // Subject + body sends both and clears both controllers
      await tester.enterText(subjectField, 'Meeting');
      await tester.enterText(bodyField, 'Starts at 3pm');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();

      expect(sent, hasLength(2));
      expect(sent.last.subject, 'Meeting');
      expect(sent.last.text, 'Starts at 3pm');
      expect(controller.subjectTextController.text, isEmpty);
      expect(controller.textController.text, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  // ===========================================================================
  // 4. Reply mode banner & scheduled banner (ReplyHolder)
  // ===========================================================================

  group('Reply mode banner (ReplyHolder)', () {
    testWidgets('displays reply preview for received and self messages, reacts to redaction, and clears via close button',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      await mountConversationComposer(tester, controller);

      // Initially hidden (no close icon inside ReplyHolder)
      expect(
        find.descendant(of: find.byType(ReplyHolder), matching: find.byIcon(CupertinoIcons.xmark_circle_fill)),
        findsNothing,
      );

      // Set reply to Alice's message
      final received = Message(
        guid: 'msg-from-alice',
        text: 'Are we still on for lunch?',
        isFromMe: false,
        handle: iMessageChat.handles.first,
      );
      controller.replyToMessage = MessageReplyContext(received, 0);
      await tester.pumpAndSettle();

      expect(find.textContaining('Replying to', findRichText: true), findsOneWidget);
      expect(find.textContaining('Alice Smith', findRichText: true), findsOneWidget);
      expect(find.textContaining('Are we still on for lunch?', findRichText: true), findsOneWidget);

      // Redacted mode masks both sender name and message body
      settingsSvc.settings.redactedMode.value = true;
      settingsSvc.settings.hideContactInfo.value = true;
      settingsSvc.settings.hideMessageContent.value = true;
      await tester.pump();
      expect(find.textContaining('Are we still on for lunch?', findRichText: true), findsNothing);
      settingsSvc.settings.redactedMode.value = false;

      // Reply to own message displays "Yourself"
      final own = Message(guid: 'msg-from-me', text: 'My earlier note', isFromMe: true);
      controller.replyToMessage = MessageReplyContext(own, 0);
      await tester.pump();
      expect(find.textContaining('Yourself', findRichText: true), findsOneWidget);
      expect(find.textContaining('My earlier note', findRichText: true), findsOneWidget);

      // Tapping iOS close button clears replyToMessage and focuses lastFocusedNode
      controller.focusNode.unfocus();
      await tester.pump();
      await tester.tap(
        find.descendant(of: find.byType(ReplyHolder), matching: find.byIcon(CupertinoIcons.xmark_circle_fill)),
      );
      await tester.pumpAndSettle();
      expect(controller.replyToMessage, isNull);
      expect(controller.focusNode.hasFocus, isTrue);

      // Material skin shows Icons.close and clears both reply and scheduledDate
      settingsSvc.settings.skin.value = Skins.Material;
      controller.scheduledDate.value = DateTime(2027, 1, 15, 14, 30);
      await tester.pumpAndSettle();
      expect(find.textContaining('Scheduling for', findRichText: true), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(ReplyHolder), matching: find.byIcon(Icons.close)));
      await tester.pumpAndSettle();
      expect(controller.scheduledDate.value, isNull);
    });

    testWidgets('sending while replying attaches threadOriginatorGuid/partIndex and clears reply state', (tester) async {
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      final threadedMsg = Message(
        guid: 'child-msg',
        threadOriginatorGuid: 'root-thread-guid',
        text: 'Threaded message',
        isFromMe: false,
      );
      controller.replyToMessage = MessageReplyContext(threadedMsg, 2);
      await tester.enterText(find.byType(TextField), 'Replying here');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();

      expect(sent, hasLength(1));
      expect(sent.single.replyGuid, 'root-thread-guid');
      expect(sent.single.replyPart, 2);
      expect(controller.replyToMessage, isNull);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('Escape clears replyToMessage first, then clears pickedAttachments on second Escape', (tester) async {
      final controller = makeCvc(iMessageChat);
      await mountConversationComposer(tester, controller);

      controller.replyToMessage = MessageReplyContext(Message(guid: 'm-esc', text: 'Reply target'), 0);
      controller.pickedAttachments.add(PlatformFile(name: 'doc.pdf', size: 128, bytes: Uint8List(4)));
      controller.focusNode.requestFocus();
      await tester.pumpAndSettle();

      // First Escape clears replyToMessage while keeping pickedAttachments
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.replyToMessage, isNull);
      expect(controller.pickedAttachments, hasLength(1));

      // Second Escape clears pickedAttachments
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.pickedAttachments, isEmpty);
    });
  });

  // ===========================================================================
  // 5. Edit mode — Up-arrow shortcut & inline MessageEditField integration
  // ===========================================================================

  group('Edit mode — Up-arrow shortcut & inline edit preservation', () {
    testWidgets('Up arrow in empty composer opens edit for recent sent message and respects text/age/setting guards',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.editLastSentMessageOnUpArrow.value = true;
      settingsSvc.testServerDetails.value = _sequoiaV2Server;

      final controller = makeCvc(iMessageChat);
      final msgSvc = ensureMessagesSvc(iMessageChat.guid);

      final recentSent = Message(
        guid: 'sent-recent',
        text: 'Original typo text',
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 2)),
      );
      msgSvc.struct.addMessages([recentSent]);
      await mountConversationComposer(tester, controller);

      // Focus empty body field and press Up Arrow -> adds MessageEditEntry with original text
      controller.focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();

      expect(controller.editing, hasLength(1));
      expect(controller.editing.single.message.guid, 'sent-recent');
      expect(controller.editing.single.controller.text, 'Original typo text');

      // Dispose the edit entry's FocusNode/controller and clear editing
      controller.editing.single.controller.focusNode?.dispose();
      controller.editing.single.controller.dispose();
      controller.editing.clear();

      // When composer has text, Up Arrow must NOT trigger edit mode
      controller.textController.text = 'Draft in progress';
      controller.focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.editing, isEmpty);

      // When editLastSentMessageOnUpArrow is disabled, Up Arrow does nothing even if empty
      controller.textController.clear();
      settingsSvc.settings.editLastSentMessageOnUpArrow.value = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.editing, isEmpty);

      // When most recent sent message is older than 15 minutes, Up Arrow does not trigger edit mode
      settingsSvc.settings.editLastSentMessageOnUpArrow.value = true;
      final oldSent = Message(
        guid: 'sent-old',
        text: 'Too old to edit',
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 30)),
      );
      msgSvc.struct.messages.clear();
      msgSvc.struct.addMessages([oldSent]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(controller.editing, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('inline MessageEditField displays original text and Escape cancels while restoring composer focus & draft',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      controller.textController.text = 'Unsent composer draft';

      final msgSvc = ensureMessagesSvc(iMessageChat.guid);
      final msg = Message(guid: 'edit-msg-1', text: 'Original body', isFromMe: true, dateCreated: DateTime.now());
      final msgState = msgSvc.getOrCreateState(msg);

      final editFocus = FocusNode();
      final editCtrl = SpellCheckTextEditingController(text: 'Original body', focusNode: editFocus);
      addTearDown(() {
        editFocus.dispose();
        editCtrl.dispose();
      });

      controller.editing.add(
        MessageEditEntry(message: msg, part: MessagePart(part: 0, text: 'Original body'), controller: editCtrl),
      );

      String? submittedText;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MessageStateScope(
                messageState: msgState,
                child: MessageEditField(
                  part: 0,
                  editController: editCtrl,
                  cvController: controller,
                  onComplete: (text, _) => submittedText = text,
                ),
              ),
              ConversationTextField(parentController: controller),
            ],
          ),
          chat: iMessageChat,
        ),
      );
      await tester.pump();

      expect(find.text('Original body'), findsOneWidget);

      // Modify text inside edit field, then press Escape to cancel
      editFocus.requestFocus();
      await tester.pump();
      editCtrl.text = 'Changed but cancelled';
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(submittedText, isNull);
      expect(controller.editing, isEmpty);
      expect(controller.focusNode.hasFocus, isTrue);
      expect(controller.textController.text, 'Unsent composer draft');

      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  // ===========================================================================
  // 6. Attachment chip strip (PickedAttachmentsHolder & PickedAttachment)
  // ===========================================================================

  group('Attachment chip strip (PickedAttachmentsHolder & PickedAttachment)', () {
    testWidgets('renders file & image attachment chips, enables Send when text is empty, and removes chips on tap',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      // Add a non-image document and a PNG image (bytes-only)
      controller.pickedAttachments.addAll([
        PlatformFile(name: 'quarterly_report.pdf', size: 1024, bytes: Uint8List.fromList([1, 2, 3])),
        PlatformFile(name: 'photo.png', size: _tinyPngBytes.length, bytes: _tinyPngBytes),
      ]);
      await tester.pumpAndSettle();

      expect(find.byType(PickedAttachment), findsNWidgets(2));
      expect(find.text('quarterly_report.pdf'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);

      // SendButton is active even with empty text & subject
      expect(
        tester.widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade)).crossFadeState,
        CrossFadeState.showSecond,
      );

      // Remove the first attachment via its iOS xmark button
      final removeButtons = find.descendant(
        of: find.byType(PickedAttachment),
        matching: find.byIcon(CupertinoIcons.xmark),
      );
      expect(removeButtons, findsNWidgets(2));
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle();

      expect(controller.pickedAttachments, hasLength(1));
      expect(controller.pickedAttachments.single.name, 'photo.png');
      expect(find.text('quarterly_report.pdf'), findsNothing);

      // Sending with remaining attachment and empty text delivers attachment and clears list
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();

      expect(sent, hasLength(1));
      expect(sent.single.text, '');
      expect(sent.single.attachments, hasLength(1));
      expect(sent.single.attachments.single.name, 'photo.png');
      expect(controller.pickedAttachments, isEmpty);
      expect(
        tester.widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade)).crossFadeState,
        CrossFadeState.showFirst,
      );
    });

    testWidgets('blocks attachment-only reply when privateAPIAttachmentSend is disabled', (tester) async {
      settingsSvc.settings.privateAPIAttachmentSend.value = false;
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      controller.pickedAttachments.add(PlatformFile(name: 'pic.png', size: _tinyPngBytes.length, bytes: _tinyPngBytes));
      controller.replyToMessage = MessageReplyContext(Message(guid: 'm-1', text: 'Reply target'), 0);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SendButton));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(sent, isEmpty);
      expect(controller.pickedAttachments, hasLength(1));
      expect(controller.replyToMessage, isNotNull);
    });

    testWidgets('shows large attachment (>100 MB) confirmation dialog: Cancel keeps chip, Send Anyway sends',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      final sent = await mountConversationComposer(tester, controller);

      controller.pickedAttachments.add(
        PlatformFile(name: 'huge_video.bin', size: largeAttachmentWarningBytes + 5000, bytes: Uint8List(4)),
      );
      await tester.pumpAndSettle();

      // Tap Send -> dialog appears -> Cancel keeps attachment staged
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();
      expect(find.text('Large Attachment'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(controller.pickedAttachments, hasLength(1));

      // Tap Send again -> Send Anyway delivers attachment and clears it
      await tester.tap(find.byType(SendButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Anyway'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.attachments.single.name, 'huge_video.bin');
      expect(controller.pickedAttachments, isEmpty);
    });

    testWidgets('chat creator mode with initialAttachments renders chip, shows SendButton, and removes locally',
        (tester) async {
      final focusNode = FocusNode();
      final textCtrl = MentionTextEditingController(focusNode: focusNode);
      addTearDown(() {
        textCtrl.dispose();
        focusNode.dispose();
      });

      final initial = <PlatformFile>[
        PlatformFile(name: 'shared.pdf', size: 512, bytes: Uint8List.fromList([9, 8, 7])),
      ];

      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            textController: textCtrl,
            controller: null,
            recorderController: null,
            focusNode: focusNode,
            initialAttachments: initial,
            sendMessage: ({String? effect}) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('shared.pdf'), findsOneWidget);
      expect(find.byType(SendButton), findsOneWidget);

      await tester.tap(
        find.descendant(of: find.byType(PickedAttachment), matching: find.byIcon(CupertinoIcons.xmark)),
      );
      await tester.pumpAndSettle();
      expect(initial, isEmpty);
      expect(find.text('shared.pdf'), findsNothing);
    });
  });

  // ===========================================================================
  // 7. Draft persistence & restoration
  // ===========================================================================

  group('Draft persistence & restoration', () {
    testWidgets('debounces draft save by 500ms and restores text + formatting runs on re-mount', (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.testServerDetails.value = _sequoiaV2Server;

      final firstCvc = makeCvc(iMessageChat, tag: 'draft-1');
      await mountConversationComposer(tester, firstCvc);

      // Enter text and bold the first word
      await tester.enterText(find.byType(TextField), 'Bold draft');
      firstCvc.textController.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
      firstCvc.textController.toggleStyle('__kIMTextBoldAttributeName');
      await tester.pump(const Duration(milliseconds: 200));
      // Not saved yet before 500ms debounce fires
      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value, isNull);

      // Advance past 500ms debounce
      await tester.pump(const Duration(milliseconds: 400));
      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value, 'Bold draft');
      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldRuns.value, isNotNull);

      // Unmount and re-mount with a fresh ConversationViewController -> draft + runs restored
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();

      final secondCvc = makeCvc(iMessageChat, tag: 'draft-2');
      await mountConversationComposer(tester, secondCvc);
      expect(secondCvc.textController.text, 'Bold draft');
      expect(secondCvc.textController.runs, hasLength(1));
      expect(secondCvc.textController.runs.single.range, [0, 4]);
      expect(secondCvc.textController.runs.single.attributes?.isBold, isTrue);
    });

    testWidgets('restores legacy U+FFFC mention drafts, degrades malformed JSON runs gracefully, and skips fromChatCreator',
        (tester) async {
      // 1. Legacy draft (textFieldRuns == null, U+FFFC index escape)
      final state = chatsSvc.getChatState(groupChat.guid)!;
      state.textFieldText.value = 'Hey ${objectReplacementChar}0$objectReplacementChar!';
      state.textFieldRuns.value = null;

      final legacyCvc = makeCvc(groupChat, tag: 'legacy-draft');
      await mountConversationComposer(tester, legacyCvc);
      expect(legacyCvc.textController.text, 'Hey Alice!');
      expect(legacyCvc.textController.mentionRuns, hasLength(1));
      expect(legacyCvc.textController.mentionRuns.single.attributes?.mention, '+15551112222');

      // 2. Malformed JSON in textFieldRuns drops formatting instead of losing draft text
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      state.textFieldText.value = 'Keep my text';
      state.textFieldRuns.value = '{not valid json';

      final malformedCvc = makeCvc(groupChat, tag: 'malformed-draft');
      await mountConversationComposer(tester, malformedCvc);
      expect(malformedCvc.textController.text, 'Keep my text');
      expect(malformedCvc.textController.runs, isEmpty);

      // 3. fromChatCreator skips restoring stale drafts
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      final creatorCvc = ConversationViewController(groupChat)..fromChatCreator = true;
      Get.put<ConversationViewController>(creatorCvc, tag: 'from-creator', permanent: true);
      addTearDown(() {
        creatorCvc.disposeComposer();
        creatorCvc.deleteIfCurrent();
      });

      await mountConversationComposer(tester, creatorCvc);
      expect(creatorCvc.textController.text, isEmpty);
    });

    testWidgets('keeps drafts isolated across chats, saves/clears on dispose, and restores existing attachment drafts from disk',
        (tester) async {
      // Create a real temp file synchronously (async dart:io hangs in FakeAsync)
      final draftFile = File('${tempDir.path}/saved_attachment.txt');
      draftFile.writeAsStringSync('attachment bytes');

      chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value = 'Draft A';
      chatsSvc.getChatState(smsChat.guid)!.textFieldText.value = 'Draft B';

      final cA = makeCvc(iMessageChat, tag: 'chat-a');
      await tester.pumpWidget(_wrapApp(ConversationTextField(parentController: cA), chat: iMessageChat));
      await tester.pump();

      // Exercise getAttachmentDrafts inside runAsync so dart:io File.exists/readAsBytes complete deterministically
      chatsSvc.getChatState(iMessageChat.guid)!.textFieldAttachments.assignAll([
        draftFile.path,
        '${tempDir.path}/does_not_exist.txt',
      ]);
      final stateA = tester.state<ConversationTextFieldState>(find.byType(ConversationTextField));
      await tester.runAsync(() => stateA.getAttachmentDrafts());
      await tester.pumpAndSettle();

      expect(cA.textController.text, 'Draft A');
      expect(cA.pickedAttachments, hasLength(1));
      expect(cA.pickedAttachments.single.name, 'saved_attachment.txt');

      // Switch to whitespace-only text and unmount -> dispose microtask clears draft to ''
      cA.textController.text = '   ';
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value, '');

      // Mount Chat B -> Chat B's draft is untouched and restored cleanly
      final cB = makeCvc(smsChat, tag: 'chat-b');
      await mountConversationComposer(tester, cB);
      expect(cB.textController.text, 'Draft B');
      expect(cB.pickedAttachments, isEmpty);

      // Update Draft B without waiting for 500ms timer, then unmount -> dispose saves it immediately
      cB.textController.text = 'Updated Draft B';
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      expect(chatsSvc.getChatState(smsChat.guid)!.textFieldText.value, 'Updated Draft B');
    });
  });

  // ===========================================================================
  // 8. Mention, emoji & formatting keyboard/overlay interactions
  // ===========================================================================

  group('Mention, emoji & formatting interactions in composer', () {
    testWidgets('typing :smi shows emoji suggestion overlay, supports ArrowDown + Tab insertion and Escape dismissal',
        (tester) async {
      final controller = makeCvc(iMessageChat);
      await mountConversationComposer(tester, controller);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'hi :smi');
      await tester.pumpAndSettle();

      expect(controller.emojiMatches, isNotEmpty);
      expect(controller.emojiMatches.length, greaterThan(1));
      final secondEmoji = controller.emojiMatches[1];
      // Overlay displays the shortcode suggestion
      expect(find.text(':${controller.emojiMatches.first.shortName}:'), findsOneWidget);

      // ArrowDown selects index 1, Tab inserts that emoji and dismisses overlay
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controller.emojiSelectedIndex.value, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(controller.emojiMatches, isEmpty);
      expect(controller.textController.text, 'hi ${secondEmoji.emoji} ');

      // Typing another partial shortcode and pressing Escape dismisses overlay without inserting
      await tester.enterText(find.byType(TextField), 'yo :hea');
      await tester.pumpAndSettle();
      expect(controller.emojiMatches, isNotEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.emojiMatches, isEmpty);
      expect(controller.textController.text, 'yo :hea');

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('tapping an emoji suggestion tile inserts the emoji and clears suggestions', (tester) async {
      final controller = makeCvc(iMessageChat);
      await mountConversationComposer(tester, controller);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'yay :smi');
      await tester.pumpAndSettle();

      final first = controller.emojiMatches.first;
      await tester.tap(find.text(':${first.shortName}:'));
      await tester.pumpAndSettle();

      expect(controller.emojiMatches, isEmpty);
      expect(controller.textController.text, 'yay ${first.emoji} ');

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('typing @ shows mention suggestions; Enter inserts @mention; bare name lets Enter send while Tab inserts',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      final controller = makeCvc(groupChat);
      final sent = await mountConversationComposer(tester, controller);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hey @al');
      await tester.pumpAndSettle();

      expect(controller.mentionMatches, hasLength(1));
      expect(find.text('Alice'), findsOneWidget);

      // Enter with explicit "@" inserts mention instead of sending
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(controller.mentionMatches, isEmpty);
      expect(controller.textController.text, 'Hey Alice ');
      expect(controller.textController.mentionRuns, hasLength(1));
      expect(controller.textController.mentionRuns.single.attributes?.mention, '+15551112222');

      // Bare 3+ char name in group chat shows suggestion; Tab accepts mention
      await tester.enterText(find.byType(TextField), 'Ping Bob');
      await tester.pumpAndSettle();
      expect(controller.mentionMatches.map((m) => m.displayName), ['Bob']);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(controller.textController.text, 'Ping Bob ');
      expect(controller.textController.mentionRuns, hasLength(1));
      expect(controller.textController.mentionRuns.single.attributes?.mention, '+15553334444');

      // Bare 3+ char name + Enter sends the message rather than inserting mention
      await tester.enterText(find.byType(TextField), 'Tell Ali');
      await tester.pumpAndSettle();
      expect(controller.mentionMatches.map((m) => m.displayName), ['Alice']);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.text, 'Tell Ali');
      expect(sent.single.runs, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('Ctrl+B/I/U and Ctrl+Shift+X toggle formatting only in message field when formatting is allowed',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateSubjectLine.value = true;
      settingsSvc.testServerDetails.value = _sequoiaV2Server;

      final controller = makeCvc(iMessageChat);
      await mountConversationComposer(tester, controller);

      controller.textController.text = 'Format me';
      controller.focusNode.requestFocus();
      await tester.pump();
      controller.textController.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
      await tester.pump();

      // Ctrl+B applies bold
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.textController.runs.single.attributes?.isBold, isTrue);

      // Ctrl+I applies italic
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.textController.runs.single.attributes?.isItalic, isTrue);

      // Ctrl+U applies underline
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.textController.runs.single.attributes?.isUnderlined, isTrue);

      // Ctrl+Shift+X applies strikethrough
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.textController.runs.single.attributes?.isStrikethrough, isTrue);

      // When subject field has focus, Ctrl+B does NOT toggle message formatting
      controller.subjectFocusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.textController.runs.single.attributes?.isBold, isTrue);

      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  // ===========================================================================
  // 9. Clean disposal & lifecycle
  // ===========================================================================

  group('Clean disposal & lifecycle', () {
    testWidgets('unmounting ConversationTextField mid-typing cancels timers, stops typing indicator, and detaches listeners',
        (tester) async {
      settingsSvc.settings.enablePrivateAPI.value = true;
      settingsSvc.settings.privateSendTypingIndicators.value = true;
      settingsSvc.testServerDetails.value = _sequoiaV2Server;

      final controller = makeCvc(groupChat);
      await mountConversationComposer(tester, controller);

      // Start typing with emoji suggestions open -> activates 500ms draft timer + 3s typing timer
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'typing :smi');
      await tester.pump();

      expect(typingSvc.started, [groupChat.guid]);
      expect(controller.emojiMatches, isNotEmpty);

      // Unmount immediately mid-typing (before 500ms draft timer and 3s typing timer expire)
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();

      // Typing indicator stop was called on dispose
      expect(typingSvc.stopped, contains(groupChat.guid));
      // Draft was persisted via dispose microtask
      expect(chatsSvc.getChatState(groupChat.guid)!.textFieldText.value, 'typing :smi');

      // Mutating the surviving ConversationViewController after unmount must NOT trigger detached listeners
      final startedBefore = typingSvc.started.length;
      controller.textController.text = 'mutated after unmount :hea';
      controller.subjectTextController.text = 'mutated subject';
      controller.showAttachmentPicker.value = true;
      await tester.pump(const Duration(seconds: 5));

      expect(typingSvc.started.length, startedBefore);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TextFieldComponent disposes cleanly and handles controller swap via didUpdateWidget', (tester) async {
      final c1 = makeCvc(iMessageChat, tag: 'swap-1');
      final c2 = makeCvc(smsChat, tag: 'swap-2');

      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            subjectTextController: c1.subjectTextController,
            textController: c1.textController,
            controller: c1,
            recorderController: null,
            sendMessage: ({String? effect}) async {},
          ),
          chat: iMessageChat,
        ),
      );
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'iMessage');

      // Swap to c2 via didUpdateWidget
      await tester.pumpWidget(
        _wrapApp(
          TextFieldComponent(
            subjectTextController: c2.subjectTextController,
            textController: c2.textController,
            controller: c2,
            recorderController: null,
            sendMessage: ({String? effect}) async {},
          ),
          chat: smsChat,
        ),
      );
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).decoration?.hintText, 'Text Forwarding');

      // Unmount while focused
      c2.focusNode.requestFocus();
      await tester.pump();
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
