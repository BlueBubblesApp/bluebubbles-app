import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/pages/messages_view.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/reaction_details.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/tapback_icon.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/messages_view_components.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show ServerDetails;
import 'package:bluebubbles/services/services.dart';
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
import 'package:universal_io/io.dart';

class _TestSettingsService extends SettingsService {
  final Rx<ServerDetails> testServerDetails = const ServerDetails.empty().obs;

  @override
  ServerDetails get serverDetails => testServerDetails.value;

  @override
  ServerDetails getServerDetails() => testServerDetails.value;
}

class _ControlledMessagesService extends MessagesService {
  _ControlledMessagesService(super.tag, {this.onLoadChunk});

  final Future<bool> Function(int offset, ConversationViewController controller, int limit)? onLoadChunk;
  int loadChunkCalls = 0;

  @override
  Future<bool> loadChunk(int offset, ConversationViewController controller, {int limit = 25}) async {
    loadChunkCalls++;
    if (onLoadChunk != null) {
      return onLoadChunk!(offset, controller, limit);
    }
    return super.loadChunk(offset, controller, limit: limit);
  }
}

const ServerDetails _venturaV1Server = ServerDetails(
  macOSVersion: 13,
  macOSMinorVersion: 0,
  serverVersion: '1.9.7',
  serverVersionCode: 197,
  apiVersions: [1],
);

const ServerDetails _sequoiaV2Server = ServerDetails(
  macOSVersion: 15,
  macOSMinorVersion: 1,
  serverVersion: '2.0.0',
  serverVersionCode: 200,
  apiVersions: [1, 2],
);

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

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

void _disposeCvc(ConversationViewController cvc) {
  cvc.textController.dispose();
  cvc.subjectTextController.dispose();
  cvc.focusNode.dispose();
  cvc.subjectFocusNode.dispose();
  cvc.emojiScrollController.dispose();
  cvc.scrollController.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late _TestSettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late FilesystemService filesystemSvc;
  late HandleService handleSvc;
  late EventDispatcher eventDispatcher;
  late LifecycleService lifecycleSvc;
  late SocketService socketSvc;
  late ThemesService themesSvc;
  late NavigatorService navSvc;
  late ChatsService chatsSvc;
  late OutgoingMessageHandler outgoingHandler;
  late SubscriptionService subscriptionSvc;
  late StickerLibraryService stickerLibrarySvc;

  setUp(() async {
    await GetIt.I.reset();
    Get.reset();
    Get.testMode = true;
    setCapabilitiesForTesting(PlatformCapabilities.forPlatform(isAndroid: true));

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = _TestSettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.skin.value = Skins.iOS;
    settingsSvc.settings.highPerfMode.value = true;
    settingsSvc.settings.reduceMotion.value = true;
    settingsSvc.settings.redactedMode.value = false;
    settingsSvc.settings.enablePrivateAPI.value = true;
    settingsSvc.settings.smartReply.value = false;
    settingsSvc.settings.scrollToLastUnread.value = false;
    settingsSvc.settings.spellcheck.value = false;
    settingsSvc.settings.showDeliveryTimestamps.value = false;
    settingsSvc.settings.alwaysShowAvatars.value = false;
    settingsSvc.settings.hideNamesForReactions.value = false;
    settingsSvc.settings.userName.value = 'Me';
    settingsSvc.testServerDetails.value = _venturaV1Server;
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService();
    filesystemSvc.appDocDir = Directory.systemTemp;
    filesystemSvc.fontExistsOnDisk.value = false;
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter_keyboard_visibility'),
      (call) async => null,
    );

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    eventDispatcher = EventDispatcher();
    GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

    lifecycleSvc = LifecycleService();
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc);

    socketSvc = SocketService();
    GetIt.I.registerSingleton<SocketService>(socketSvc);

    themesSvc = ThemesService();
    GetIt.I.registerSingleton<ThemesService>(themesSvc);

    navSvc = NavigatorService();
    GetIt.I.registerSingleton<NavigatorService>(navSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    outgoingHandler = OutgoingMessageHandler();
    GetIt.I.registerSingleton<OutgoingMessageHandler>(outgoingHandler);

    subscriptionSvc = SubscriptionService();
    GetIt.I.registerSingleton<SubscriptionService>(subscriptionSvc);

    stickerLibrarySvc = StickerLibraryService();
    GetIt.I.registerSingleton<StickerLibraryService>(stickerLibrarySvc);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter_keyboard_visibility'),
      null,
    );
    Get.reset();
    chatsSvc.close();
    handleSvc.close();
    eventDispatcher.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  // ===========================================================================
  // 1. MessagePopup
  // ===========================================================================

  group('MessagePopup', () {
    /// Pushes [MessagePopup] onto a real Navigator route so `popDetails()`
    /// behaves identically to production. Returns a future that resolves with
    /// the route's pop result and the parent context.
    Future<({Future<dynamic> popResult, BuildContext hostContext})> pushPopup(
      WidgetTester tester, {
      required Chat chat,
      required Message message,
      required MessagePart part,
      required ConversationViewController cvc,
      MessageState? messageState,
      MessagePopupServerDetails serverDetails = const MessagePopupServerDetails(
        supportsOriginalDownload: false,
        supportsStickerTapbacks: false,
      ),
      Function([String? type, int? part, String? emoji])? sendTapback,
    }) async {
      final svc = registerMessagesSvc(MessagesService(chat.guid)..chat = chat);
      if (message.guid != null && svc.struct.getMessage(message.guid!) == null) {
        svc.struct.addMessages([message]);
      }
      final ms = messageState ?? (svc.getOrCreateState(message)..cvController = cvc);
      final chatState = chatsSvc.getChatState(chat.guid) ?? ChatState(chat);
      if (chatsSvc.getChatState(chat.guid) == null) {
        addTearDown(chatState.dispose);
      }

      late BuildContext hostContext;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: _testTheme(),
          home: ChatStateScope(
            chatState: chatState,
            child: Scaffold(
              body: Builder(
                builder: (ctx) {
                  hostContext = ctx;
                  return const Center(child: Text('HOST_PAGE'));
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final popResult = Navigator.of(hostContext).push<dynamic>(
        PageRouteBuilder<dynamic>(
          opaque: false,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (ctx, _, _) => ChatStateScope(
            chatState: chatState,
            child: MessagePopup(
              childPosition: const Offset(160, 260),
              size: const Size(220, 44),
              part: part,
              controller: ms,
              cvController: cvc,
              serverDetails: serverDetails,
              sendTapback: sendTapback ?? ([_, _, _]) {},
              widthContext: () => hostContext,
              child: const SizedBox(width: 220, height: 44, child: Center(child: Text('BUBBLE_PREVIEW'))),
            ),
          ),
        ),
      );

      // Advance past open / lift / pop-in animations (500ms).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      return (popResult: popResult, hostContext: hostContext);
    }

    testWidgets('tapback bar visibility on iMessage vs SMS vs Private API disabled, and reaction selection', (
      tester,
    ) async {
      final imChat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550001111', style: 45));
      await chatsSvc.addChat(imChat, immediate: true);
      final imCvc = ConversationViewController(imChat);
      addTearDown(() => _disposeCvc(imCvc));

      final msg = Message(
        guid: 'im-tapback-1',
        chatId: imChat.id,
        text: 'React to me',
        isFromMe: false,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 30)),
      );
      final part = MessagePart(part: 0, text: 'React to me');

      final sentCalls = <({String? type, int? part, String? emoji})>[];
      final pushed = await pushPopup(
        tester,
        chat: imChat,
        message: msg,
        part: part,
        cvc: imCvc,
        sendTapback: ([type, p, emoji]) => sentCalls.add((type: type, part: p, emoji: emoji)),
      );

      // All 6 standard tapback icons are visible on iMessage with Private API enabled.
      expect(find.byType(TapbackIcon), findsNWidgets(ReactionTypes.toList().length));

      // Tapping "love" triggers sendTapback('love', 0, null) and dismisses the popup.
      final loveIcon = find.byWidgetPredicate((w) => w is TapbackIcon && w.type == ReactionTypes.LOVE);
      expect(loveIcon, findsOneWidget);
      await tester.tap(loveIcon);
      await tester.pumpAndSettle();

      expect(sentCalls, hasLength(1));
      expect(sentCalls.single.type, ReactionTypes.LOVE);
      expect(sentCalls.single.part, 0);
      expect(await pushed.popResult, isTrue);
      expect(find.byType(MessagePopup), findsNothing);

      // Selecting an already-own reaction sends the removal type ('-love').
      final ms = MessagesSvc(imChat.guid).getOrCreateState(msg);
      ms.addAssociatedMessageInternal(
        Message(
          guid: 'own-love-1',
          isFromMe: true,
          associatedMessageGuid: msg.guid,
          associatedMessageType: ReactionTypes.LOVE,
          associatedMessagePart: 0,
          dateCreated: DateTime.now(),
        ),
      );
      sentCalls.clear();
      await pushPopup(
        tester,
        chat: imChat,
        message: msg,
        part: part,
        cvc: imCvc,
        messageState: ms,
        sendTapback: ([type, p, emoji]) => sentCalls.add((type: type, part: p, emoji: emoji)),
      );
      expect(find.byType(ReactionDetails), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(InkWell),
          matching: find.byWidgetPredicate((w) => w is TapbackIcon && w.type == ReactionTypes.LOVE),
        ),
      );
      await tester.pumpAndSettle();
      expect(sentCalls.single.type, '-${ReactionTypes.LOVE}');

      // Emoji tapbacks supported on v2 + Sequoia shows the add-emoji '+' circle button.
      settingsSvc.testServerDetails.value = _sequoiaV2Server;
      await pushPopup(tester, chat: imChat, message: msg, part: part, cvc: imCvc, messageState: ms);
      expect(find.byIcon(CupertinoIcons.add), findsOneWidget);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // Private API disabled on iMessage -> tapback picker is hidden (only existing ReactionDetails icon remains).
      settingsSvc.settings.enablePrivateAPI.value = false;
      await pushPopup(tester, chat: imChat, message: msg, part: part, cvc: imCvc, messageState: ms);
      expect(
        find.descendant(of: find.byType(InkWell), matching: find.byType(TapbackIcon)),
        findsNothing,
      );
      expect(find.byType(ReactionDetails), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.add), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // SMS chat with Private API enabled -> tapback picker is hidden.
      settingsSvc.settings.enablePrivateAPI.value = true;
      final smsChat = await ChatRepo.upsertChat(Chat(guid: 'SMS;-;+15550002222', style: 45));
      await chatsSvc.addChat(smsChat, immediate: true);
      final smsCvc = ConversationViewController(smsChat);
      addTearDown(() => _disposeCvc(smsCvc));
      final smsMsg = Message(
        guid: 'sms-tapback-1',
        chatId: smsChat.id,
        text: 'SMS text',
        isFromMe: false,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 30)),
      );
      await pushPopup(
        tester,
        chat: smsChat,
        message: smsMsg,
        part: MessagePart(part: 0, text: 'SMS text'),
        cvc: smsCvc,
      );
      expect(find.byType(TapbackIcon), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets('edit & unsend window gating: <2m, 2m..15m, >15m, incoming, sending, errored, and retracted', (
      tester,
    ) async {
      // Put Edit, UndoSend, Reply, CopyText at the top of detailsMenuActions so they render without "More...".
      settingsSvc.settings.detailsMenuActions
        ..clear()
        ..addAll([
          DetailsMenuAction.Edit,
          DetailsMenuAction.UndoSend,
          DetailsMenuAction.Reply,
          DetailsMenuAction.CopyText,
          ...DetailsMenuAction.values.where(
            (a) =>
                a != DetailsMenuAction.Edit &&
                a != DetailsMenuAction.UndoSend &&
                a != DetailsMenuAction.Reply &&
                a != DetailsMenuAction.CopyText,
          ),
        ]);

      final imChat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550003333', style: 45));
      await chatsSvc.addChat(imChat, immediate: true);
      final cvc = ConversationViewController(imChat);
      addTearDown(() => _disposeCvc(cvc));

      // 1. Outgoing iMessage within 2-min window -> both Edit & Undo Send visible and enabled.
      final freshMsg = Message(
        guid: 'out-fresh',
        chatId: imChat.id,
        text: 'Editable fresh',
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 30)),
      );
      final freshPart = MessagePart(part: 0, text: 'Editable fresh');
      await pushPopup(tester, chat: imChat, message: freshMsg, part: freshPart, cvc: cvc);

      final editTile = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.Edit),
      );
      final unsendTile = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.UndoSend),
      );
      expect(editTile.title, 'Edit');
      expect(editTile.isDisabled, isFalse);
      expect(unsendTile.title, 'Undo Send');
      expect(unsendTile.isDisabled, isFalse);

      // Tapping enabled Edit enters edit mode on cvc and pops the popup cleanly.
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(cvc.editing, hasLength(1));
      expect(cvc.editing.single.message.guid, 'out-fresh');
      expect(cvc.editing.single.controller.text, 'Editable fresh');
      cvc.editing.single.controller.dispose();
      cvc.editing.clear();
      expect(find.byType(MessagePopup), findsNothing);

      // 2. Outgoing iMessage 5 min old (>2m unsend window, <15m edit window) -> Edit enabled, Undo Send disabled.
      final midAgeMsg = Message(
        guid: 'out-5m',
        chatId: imChat.id,
        text: 'Five minutes old',
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: midAgeMsg,
        part: MessagePart(part: 0, text: 'Five minutes old'),
        cvc: cvc,
      );
      final midEdit = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.Edit),
      );
      final midUnsend = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.UndoSend),
      );
      expect(midEdit.title, 'Edit');
      expect(midEdit.isDisabled, isFalse);
      expect(midUnsend.title, 'Undo Send (too old)');
      expect(midUnsend.isDisabled, isTrue);

      // Tapping disabled "Undo Send (too old)" is a no-op and keeps the popup open.
      await tester.tap(find.text('Undo Send (too old)'));
      await tester.pump();
      expect(find.byType(MessagePopup), findsOneWidget);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 3. Outgoing iMessage 20 min old (>15m edit window, >2m unsend window) -> both disabled.
      final oldMsg = Message(
        guid: 'out-20m',
        chatId: imChat.id,
        text: 'Twenty minutes old',
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 20)),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: oldMsg,
        part: MessagePart(part: 0, text: 'Twenty minutes old'),
        cvc: cvc,
      );
      final oldEdit = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.Edit),
      );
      final oldUnsend = tester.widget<DetailsMenuActionWidget>(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.UndoSend),
      );
      expect(oldEdit.title, 'Edit (too old)');
      expect(oldEdit.isDisabled, isTrue);
      expect(oldUnsend.title, 'Undo Send (too old)');
      expect(oldUnsend.isDisabled, isTrue);

      await tester.tap(find.text('Edit (too old)'));
      await tester.pump();
      expect(cvc.editing, isEmpty);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 4. Incoming message (recent) -> Edit & Undo Send are completely absent.
      final incomingMsg = Message(
        guid: 'in-fresh',
        chatId: imChat.id,
        text: 'From friend',
        isFromMe: false,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 20)),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: incomingMsg,
        part: MessagePart(part: 0, text: 'From friend'),
        cvc: cvc,
      );
      expect(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.Edit),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate((w) => w is DetailsMenuActionWidget && w.action == DetailsMenuAction.UndoSend),
        findsNothing,
      );
      expect(find.text('Reply'), findsOneWidget);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 5. In-flight sending outgoing message (`temp-...`, error == 0) -> Tapback, Reply, Edit, Undo Send all hidden.
      final sendingMsg = Message(
        guid: 'temp-sending-1',
        chatId: imChat.id,
        text: 'Still sending',
        isFromMe: true,
        dateCreated: DateTime.now(),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: sendingMsg,
        part: MessagePart(part: 0, text: 'Still sending'),
        cvc: cvc,
      );
      expect(find.byType(TapbackIcon), findsNothing);
      expect(find.text('Reply'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Undo Send'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 5b. Send Later scheduled outgoing message -> Tapback, Reply, Edit, Undo Send all hidden.
      final scheduledMsg = Message(
        guid: 'scheduled-1',
        chatId: imChat.id,
        text: 'Send later text',
        isFromMe: true,
        scheduleType: Message.sendLaterType,
        scheduleState: 1,
        dateCreated: DateTime.now().add(const Duration(hours: 1)),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: scheduledMsg,
        part: MessagePart(part: 0, text: 'Send later text'),
        cvc: cvc,
      );
      expect(find.byType(TapbackIcon), findsNothing);
      expect(find.text('Reply'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Undo Send'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 6. Errored outgoing message (`error == 4`) -> Tapback and Reply are hidden.
      final erroredMsg = Message(
        guid: 'temp-failed-1',
        chatId: imChat.id,
        text: 'Failed to deliver',
        isFromMe: true,
        error: 4,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 10)),
      );
      await pushPopup(
        tester,
        chat: imChat,
        message: erroredMsg,
        part: MessagePart(part: 0, text: 'Failed to deliver'),
        cvc: cvc,
      );
      expect(find.byType(TapbackIcon), findsNothing);
      expect(find.text('Reply'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 7. Retracted / unsent part (`isUnsent: true`, no text) -> Edit and Copy are absent.
      final retractedMsg = Message(
        guid: 'out-retracted',
        chatId: imChat.id,
        text: null,
        isFromMe: true,
        dateCreated: DateTime.now().subtract(const Duration(seconds: 30)),
        dateEdited: DateTime.now().subtract(const Duration(seconds: 10)),
      );
      final retractedPart = MessagePart(part: 0, isUnsent: true);
      await pushPopup(tester, chat: imChat, message: retractedMsg, part: retractedPart, cvc: cvc);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Copy'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // 8. Private API disabled -> Edit & Undo Send are absent even for fresh outgoing iMessage.
      settingsSvc.settings.enablePrivateAPI.value = false;
      await pushPopup(tester, chat: imChat, message: freshMsg, part: freshPart, cvc: cvc);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Undo Send'), findsNothing);
      expect(find.text('Reply'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets('standard actions: Copy (text vs attachment-only), Reply, Bookmark toggle, Forward, Delete, Details', (
      tester,
    ) async {
      String? copiedClipboardText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedClipboardText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550004444', style: 45));
      await chatsSvc.addChat(chat, immediate: true);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final msg = await MessageRepo.upsertMessage(
        Message(
          guid: 'std-actions-1',
          chatId: chat.id,
          text: 'Hello standard actions',
          isFromMe: false,
          isBookmarked: false,
          dateCreated: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      final textPart = MessagePart(part: 0, text: 'Hello standard actions');

      // Put Copy, Reply, Bookmark, Forward in the top 4 slots first.
      void prioritize(List<DetailsMenuAction> top) {
        settingsSvc.settings.detailsMenuActions
          ..clear()
          ..addAll([...top, ...DetailsMenuAction.values.where((a) => !top.contains(a))]);
      }

      prioritize([
        DetailsMenuAction.CopyText,
        DetailsMenuAction.Reply,
        DetailsMenuAction.Bookmark,
        DetailsMenuAction.Forward,
      ]);

      // --- Copy (text present) ---
      await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Add Bookmark'), findsOneWidget);
      expect(find.text('Forward'), findsOneWidget);
      expect(find.text('More...'), findsOneWidget);

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copiedClipboardText, 'Hello standard actions');
      expect(find.byType(MessagePopup), findsNothing);

      // --- Copy hidden on attachment-only message ---
      final attOnlyMsg = Message(
        guid: 'att-only-1',
        chatId: chat.id,
        text: null,
        hasAttachments: true,
        isFromMe: false,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 1)),
        attachments: [Attachment(guid: 'att-1', mimeType: 'image/jpeg', transferName: 'photo.jpg')],
      );
      final attOnlyPart = MessagePart(part: 0, attachments: attOnlyMsg.attachments);
      await pushPopup(tester, chat: chat, message: attOnlyMsg, part: attOnlyPart, cvc: cvc);
      expect(find.text('Copy'), findsNothing);
      Navigator.of(tester.element(find.byType(MessagePopup))).pop();
      await tester.pumpAndSettle();

      // --- Reply sets cvc.replyToMessage ---
      await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(cvc.replyToMessage?.message.guid, msg.guid);
      expect(cvc.replyToMessage?.partIndex, 0);

      // --- Bookmark toggle: Add Bookmark -> Remove Bookmark ---
      await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      expect(find.text('Add Bookmark'), findsOneWidget);
      await tester.tap(find.text('Add Bookmark'));
      await tester.pumpAndSettle();
      expect(msg.isBookmarked, isTrue);
      expect(MessagesSvc(chat.guid).getMessageStateIfExists(msg.guid!)?.isBookmarked.value, isTrue);

      await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      expect(find.text('Remove Bookmark'), findsOneWidget);
      await tester.tap(find.text('Remove Bookmark'));
      await tester.pumpAndSettle();
      expect(msg.isBookmarked, isFalse);

      // --- Forward hidden in Android bubble mode; Message Info opens dialog; Delete removes from service & DB ---
      prioritize([
        DetailsMenuAction.MessageInfo,
        DetailsMenuAction.Delete,
        DetailsMenuAction.Forward,
        DetailsMenuAction.SelectMultiple,
      ]);

      lifecycleSvc.isBubble = true;
      final pushedSelect = await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      expect(find.text('Forward'), findsNothing);
      expect(find.text('Message Info'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      // Select Multiple enters select mode, selects the message on iOS, and pops with returnVal == false.
      expect(find.text('Select Multiple'), findsOneWidget);
      await tester.tap(find.text('Select Multiple'));
      await tester.pumpAndSettle();
      expect(cvc.inSelectMode.value, isTrue);
      expect(cvc.isSelected(msg.guid!), isTrue);
      expect(await pushedSelect.popResult, isFalse);
      cvc.inSelectMode.value = false;
      cvc.selected.clear();

      // Open Message Info dialog and close it cleanly, then Delete removes from service & DB.
      await pushPopup(tester, chat: chat, message: msg, part: textPart, cvc: cvc);
      await tester.tap(find.text('Message Info'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      // Delete action invokes service.deleteMessage -> removes from Drift & struct and pops popup.
      final svc = MessagesSvc(chat.guid);
      svc.init(chat, (_) {}, (_, {String? oldGuid, bool moved = false}) {}, (_) {}, (_) {}, []);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(MessagePopup), findsNothing);
      expect(svc.struct.getMessage(msg.guid!), isNull);
      expect(await MessageRepo.findByGuid(msg.guid!), isNull);
      lifecycleSvc.isBubble = false;
    });

    testWidgets('More... overflow dialog, Material skin app bar, and clean dismissal via backdrop & back', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15550005555', style: 45));
      await chatsSvc.addChat(chat, immediate: true);
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final msg = Message(
        guid: 'dismiss-msg-1',
        chatId: chat.id,
        text: 'Dismiss cleanly',
        isFromMe: false,
        dateCreated: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final part = MessagePart(part: 0, text: 'Dismiss cleanly');

      // 1. Tap "More..." to open overflow actions dialog, then dismiss popup cleanly via backdrop tap.
      final pushed1 = await pushPopup(tester, chat: chat, message: msg, part: part, cvc: cvc);
      expect(find.text('More...'), findsOneWidget);
      await tester.tap(find.text('More...'));
      await tester.pumpAndSettle();
      expect(find.text('Message Info'), findsOneWidget);

      // Dismiss the "More..." dialog, then tap the backdrop outside the menu to dismiss MessagePopup.
      Navigator.of(tester.element(find.text('Message Info'))).pop();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(await pushed1.popResult, isTrue);
      expect(find.byType(MessagePopup), findsNothing);

      // 2. Dismiss immediately mid-animation via back navigation (no disposed Ticker/AnimationController error).
      final pushed2 = await pushPopup(tester, chat: chat, message: msg, part: part, cvc: cvc);
      Navigator.of(pushed2.hostContext).pop();
      await tester.pumpAndSettle();
      expect(find.byType(MessagePopup), findsNothing);

      // 3. Material skin renders BBAppBar icons, overflow PopupMenuButton, floating Reply button, and BackButton.
      settingsSvc.settings.skin.value = Skins.Material;
      final pushedMat = await pushPopup(tester, chat: chat, message: msg, part: part, cvc: cvc);
      expect(find.byType(PopupMenuButton<DetailsMenuActionWidget>), findsOneWidget);
      expect(find.byIcon(Icons.reply), findsWidgets);
      expect(find.byType(TapbackIcon), findsNWidgets(ReactionTypes.toList().length));

      // Tap BackButton in Material app bar -> pops cleanly with returnVal == true.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(await pushedMat.popResult, isTrue);
      expect(find.byType(MessagePopup), findsNothing);
    });
  });

  // ===========================================================================
  // 2. MessagesView
  // ===========================================================================

  group('MessagesView', () {
    Future<void> pumpMessagesView(
      WidgetTester tester, {
      required Chat chat,
      required ConversationViewController cvc,
      MessagesService? customService,
      bool includeScrollDownButton = false,
    }) async {
      if (chatsSvc.getChatState(chat.guid) == null) {
        await chatsSvc.addChat(chat, immediate: true);
      }
      final chatState = chatsSvc.getChatState(chat.guid)!;

      await tester.pumpWidget(
        GetMaterialApp(
          theme: _testTheme(),
          home: ChatStateScope(
            chatState: chatState,
            child: Scaffold(
              body: Stack(
                children: [
                  MessagesView(controller: cvc, customService: customService),
                  if (includeScrollDownButton) ScrollDownButton(controller: cvc),
                ],
              ),
            ),
          ),
        ),
      );
    }

    /// Pumps several frames without tripping over infinite CupertinoActivityIndicator /
    /// CircularProgressIndicator animations inside [Loader].
    Future<void> pumpSettledFrames(WidgetTester tester, {int count = 6}) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('renders Drift-backed messages in chronological order (oldest above newest) and marks view ready', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-chrono', style: 43));
      final base = DateTime.utc(2026, 6, 1, 10, 0);

      for (var i = 0; i < 4; i++) {
        await MessageRepo.upsertMessage(
          Message(
            guid: 'mv-msg-$i',
            chatId: chat.id,
            text: 'Chrono message $i',
            isFromMe: i.isEven,
            dateCreated: base.add(Duration(minutes: i)),
          ),
        );
      }

      // Use a controlled service that delegates offset==0 to real Drift loadChunk and stops pagination cleanly.
      final service = _ControlledMessagesService(
        chat.guid,
        onLoadChunk: (offset, ctrl, limit) async {
          if (offset > 0) return false;
          return superLoadChunkFromDrift(chat, offset, ctrl, limit);
        },
      );
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      await pumpMessagesView(tester, chat: chat, cvc: cvc, customService: service);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await pumpSettledFrames(tester);

      await expectLater(cvc.messagesViewReady, completes);

      for (var i = 0; i < 4; i++) {
        expect(find.text('Chrono message $i', findRichText: true), findsOneWidget);
      }

      // List is reversed (newest at bottom -> largest Y, oldest at top -> smallest Y).
      final y0 = tester.getCenter(find.text('Chrono message 0', findRichText: true)).dy;
      final y1 = tester.getCenter(find.text('Chrono message 1', findRichText: true)).dy;
      final y2 = tester.getCenter(find.text('Chrono message 2', findRichText: true)).dy;
      final y3 = tester.getCenter(find.text('Chrono message 3', findRichText: true)).dy;
      expect(y0, lessThan(y1));
      expect(y1, lessThan(y2));
      expect(y2, lessThan(y3));

      // Cleanly unmount so no active tickers remain.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('displays loading state while chunk is in flight and handles 0-message empty chat cleanly', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-empty', style: 43));
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      final loadCompleter = Completer<bool>();
      final service = _ControlledMessagesService(
        chat.guid,
        onLoadChunk: (_, _, _) => loadCompleter.future,
      );

      await pumpMessagesView(tester, chat: chat, cvc: cvc, customService: service);
      await tester.pump();

      // While loadChunk is pending and _messages is empty, Loader with context message is rendered.
      expect(find.text('Loading surrounding message context...'), findsOneWidget);
      expect(find.byType(Loader), findsOneWidget);

      // Resolve loadChunk with 0 messages (returns false -> no more messages).
      loadCompleter.complete(false);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await pumpSettledFrames(tester);

      final state = tester.state<MessagesViewState>(find.byType(MessagesView));
      expect(state.handlersInitialized, isTrue);
      expect(state.noMoreMessages, isTrue);
      expect(find.text('Loading surrounding message context...'), findsOneWidget);

      // Unmount cleanly, then verify customService==null hides empty list with Opacity(0) while empty.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final chat2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-empty-default', style: 43));
      final cvc2 = ConversationViewController(chat2);
      addTearDown(() => _disposeCvc(cvc2));
      // Pre-register a controlled service under chat2.guid so MessagesView uses customService == null path without HTTP.
      registerMessagesSvc(
        _ControlledMessagesService(chat2.guid, onLoadChunk: (_, _, _) async => false),
      );

      await pumpMessagesView(tester, chat: chat2, cvc: cvc2);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await pumpSettledFrames(tester);

      final opacityWidget = tester.widget<Opacity>(
        find.descendant(of: find.byType(MessagesView), matching: find.byType(Opacity)).first,
      );
      expect(opacityWidget.opacity, 0.0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('live insertion via MessagesService.addNewMessage, update, and removal update rendered list cleanly', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-live', style: 43));
      final base = DateTime.utc(2026, 6, 1, 12, 0);
      final initialMsg = await MessageRepo.upsertMessage(
        Message(
          guid: 'live-1',
          chatId: chat.id,
          text: 'Initial hello',
          isFromMe: false,
          dateCreated: base,
        ),
      );

      final service = _ControlledMessagesService(
        chat.guid,
        onLoadChunk: (offset, ctrl, limit) async {
          if (offset > 0) return false;
          return superLoadChunkFromDrift(chat, offset, ctrl, limit);
        },
      );
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      await pumpMessagesView(tester, chat: chat, cvc: cvc, customService: service);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await pumpSettledFrames(tester);

      expect(find.text('Initial hello', findRichText: true), findsOneWidget);

      // Live insertion via MessagesService.addNewMessage
      final liveMsg = Message(
        guid: 'live-2',
        chatId: chat.id,
        text: 'Arrived live!',
        isFromMe: true,
        dateCreated: base.add(const Duration(minutes: 1)),
      );
      await service.addNewMessage(liveMsg);
      await pumpSettledFrames(tester, count: 10);

      expect(find.text('Arrived live!', findRichText: true), findsOneWidget);
      // Newer message appears below older message in reversed list.
      expect(
        tester.getCenter(find.text('Arrived live!', findRichText: true)).dy,
        greaterThan(tester.getCenter(find.text('Initial hello', findRichText: true)).dy),
      );

      // Duplicate addNewMessage is ignored cleanly.
      await service.addNewMessage(liveMsg);
      await pumpSettledFrames(tester);
      expect(find.text('Arrived live!', findRichText: true), findsOneWidget);

      // Removing initial message via service.removeMessage updates the list without errors.
      service.removeMessage(initialMsg);
      await pumpSettledFrames(tester, count: 8);
      expect(find.text('Initial hello', findRichText: true), findsNothing);
      expect(find.text('Arrived live!', findRichText: true), findsOneWidget);

      // Flush animationOrchestrator's clearAnimating timer and unmount.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('scroll pagination loads older Drift chunk and ScrollDownButton scrolls back to newest', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-paging', style: 43));
      final base = DateTime.utc(2026, 6, 1, 8, 0);

      // Seed 35 messages so initial chunk (25) leaves 10 older messages in Drift for pagination.
      for (var i = 0; i < 35; i++) {
        await MessageRepo.upsertMessage(
          Message(
            guid: 'page-msg-$i',
            chatId: chat.id,
            text: 'Paged message $i with enough text to occupy vertical height in the transcript',
            isFromMe: i.isEven,
            dateCreated: base.add(Duration(minutes: i)),
          ),
        );
      }

      final service = _ControlledMessagesService(
        chat.guid,
        onLoadChunk: (offset, ctrl, limit) async {
          final loaded = await superLoadChunkFromDrift(chat, offset, ctrl, limit);
          return loaded;
        },
      );
      final controller = cvc(chat);
      addTearDown(() => controller.disposeComposer());

      await pumpMessagesView(
        tester,
        chat: chat,
        cvc: controller,
        customService: service,
        includeScrollDownButton: true,
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await pumpSettledFrames(tester);

      // First chunk loaded the newest 25 messages (indices 10..34).
      expect(service.struct.messages.length, 25);
      expect(service.struct.getMessage('page-msg-34'), isNotNull);
      expect(service.struct.getMessage('page-msg-0'), isNull);
      expect(controller.showScrollDown.value, isFalse);

      // Scroll up toward older messages (>500px triggers ScrollDownButton, near maxScrollExtent triggers pagination).
      final maxExtent = controller.scrollController.position.maxScrollExtent;
      expect(maxExtent, greaterThan(500));
      controller.scrollController.jumpTo(maxExtent);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await pumpSettledFrames(tester);

      // Pagination loaded the remaining 10 older messages from Drift.
      expect(service.struct.messages.length, 35);
      expect(service.struct.getMessage('page-msg-0'), isNotNull);

      // ScrollDownButton became visible when scrolled >500px; tapping it returns to offset 0.
      expect(controller.showScrollDown.value, isTrue);
      final scrollBtn = find.byIcon(CupertinoIcons.chevron_down);
      expect(scrollBtn, findsOneWidget);
      await tester.tap(scrollBtn);
      await pumpSettledFrames(tester, count: 12);
      expect(controller.scrollController.offset, closeTo(0.0, 1.0));
      expect(controller.showScrollDown.value, isFalse);

      // Flush the 3s scroll-down debounce timer in ConversationViewController before teardown.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('clean disposal cancels listeners, resets controller hooks, persists lastReadMessageGuid, and avoids leaks', (
      tester,
    ) async {
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-dispose', style: 43));
      final base = DateTime.utc(2026, 6, 1, 14, 0);
      await MessageRepo.upsertMessage(
        Message(
          guid: 'disp-msg-1',
          chatId: chat.id,
          text: 'Before dispose',
          isFromMe: false,
          dateCreated: base,
        ),
      );

      final customSvc = _ControlledMessagesService(
        chat.guid,
        onLoadChunk: (offset, ctrl, limit) async {
          if (offset > 0) return false;
          return superLoadChunkFromDrift(chat, offset, ctrl, limit);
        },
      );
      final cvc = ConversationViewController(chat);
      addTearDown(() => _disposeCvc(cvc));

      await pumpMessagesView(tester, chat: chat, cvc: cvc, customService: customSvc);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await pumpSettledFrames(tester);

      expect(cvc.timestampDrawer, isNotNull);
      expect(cvc.scheduledRowsHeight, isNotNull);
      await expectLater(cvc.messagesViewReady, completes);

      // Unmount MessagesView.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // Controller hooks are cleared and messagesViewReady is reset.
      expect(cvc.timestampDrawer, isNull);
      expect(cvc.scheduledRowsHeight, isNull);
      expect(chat.lastReadMessageGuid, 'disp-msg-1');

      // Because customService was supplied, MessagesView only detached it (service stays registered).
      expect(Get.isRegistered<MessagesService>(tag: chat.guid), isTrue);

      // Post-dispose events & ChatState mutations must not throw.
      expect(() => eventDispatcher.emit('refresh-messagebloc', chat.guid), returnsNormally);
      expect(() => eventDispatcher.emit('offer-recent-photo', null), returnsNormally);
      expect(() => chatsSvc.getChatState(chat.guid)!.isActive.toggle(), returnsNormally);
      await tester.pump();

      // Now verify standard (non-customService) unmount closes & unregisters MessagesService.
      final chat2 = await ChatRepo.upsertChat(Chat(guid: 'iMessage;+;mv-dispose-owned', style: 43));
      await MessageRepo.upsertMessage(
        Message(
          guid: 'disp-owned-1',
          chatId: chat2.id,
          text: 'Owned service message',
          isFromMe: true,
          dateCreated: base,
        ),
      );
      final ownedSvc = registerMessagesSvc(
        _ControlledMessagesService(
          chat2.guid,
          onLoadChunk: (offset, ctrl, limit) async {
            if (offset > 0) return false;
            return superLoadChunkFromDrift(chat2, offset, ctrl, limit);
          },
        ),
      );
      final cvc2 = ConversationViewController(chat2);
      addTearDown(() => _disposeCvc(cvc2));

      await pumpMessagesView(tester, chat: chat2, cvc: cvc2);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await pumpSettledFrames(tester);
      expect(identical(maybeFindMessagesSvc(chat2.guid), ownedSvc), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(Get.isRegistered<MessagesService>(tag: chat2.guid), isFalse);
      // Let any fire-and-forget lastReadMessageGuid upsert settle before DB closes.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    });
  });
}

/// Loads a page of messages directly from the in-memory Drift DB into the
/// registered [MessagesService] without falling through to HTTP when a chunk
/// is empty (mirrors [MessagesService.loadChunk]'s local DB path).
Future<bool> superLoadChunkFromDrift(
  Chat chat,
  int offset,
  ConversationViewController controller,
  int limit,
) async {
  final svc = MessagesSvc(chat.guid);
  final effectiveOffset = offset + svc.struct.reactions.length;
  final rows = chat.id == null
      ? <Message>[]
      : await MessageRepo.getMessagesForChat(chat.id!, offset: effectiveOffset, limit: limit);
  if (rows.isEmpty) {
    svc.messagesLoaded = true;
    return false;
  }
  svc.struct.addMessages(rows);
  for (final m in rows) {
    if (m.guid != null) {
      svc.getOrCreateState(m).cvController = controller;
    }
  }
  svc.messagesLoaded = true;
  return true;
}
