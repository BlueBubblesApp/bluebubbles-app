import 'package:bluebubbles/app/components/custom/custom_bouncing_scroll_physics.dart';
import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/app/state/attachment_state_scope.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/wrappers/bb_annotated_region.dart';
import 'package:bluebubbles/app/wrappers/bb_app_bar.dart';
import 'package:bluebubbles/app/wrappers/bb_scaffold.dart';
import 'package:bluebubbles/app/wrappers/cupertino_icon_wrapper.dart';
import 'package:bluebubbles/app/wrappers/fade_on_scroll.dart';
import 'package:bluebubbles/app/wrappers/tablet_mode_wrapper.dart';
import 'package:bluebubbles/app/wrappers/theme_switcher.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_acrylic/window_effect.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<SharedPreferencesService> _initMockPrefs({
  Map<String, Object> legacyInitialValues = const {},
}) async {
  SharedPreferences.setMockInitialValues(legacyInitialValues);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

Widget _wrapApp(
  Widget child, {
  Size size = const Size(800, 600),
  ThemeData? theme,
  EdgeInsets viewPadding = EdgeInsets.zero,
}) {
  return MediaQuery(
    data: MediaQueryData(size: size, viewPadding: viewPadding, padding: viewPadding),
    child: MaterialApp(
      theme: theme ?? ThemeData.light(useMaterial3: true),
      themeAnimationDuration: Duration.zero,
      home: child,
    ),
  );
}

class _CountingChatReader extends StatelessWidget {
  const _CountingChatReader({required this.onBuild});

  final void Function(ChatState state, Chat chat) onBuild;

  @override
  Widget build(BuildContext context) {
    final state = ChatStateScope.of(context);
    final chat = ChatStateScope.chatOf(context);
    onBuild(state, chat);
    return Text(chat.guid);
  }
}

class _ReadOnceChatWidget extends StatefulWidget {
  const _ReadOnceChatWidget({required this.onInit, required this.onBuild});

  final void Function(Chat chat) onInit;
  final VoidCallback onBuild;

  @override
  State<_ReadOnceChatWidget> createState() => _ReadOnceChatWidgetState();
}

class _ReadOnceChatWidgetState extends State<_ReadOnceChatWidget> {
  late final Chat _initialChat;

  @override
  void initState() {
    super.initState();
    _initialChat = ChatStateScope.readChatOnce(context);
    widget.onInit(_initialChat);
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text(_initialChat.guid);
  }
}

class _CountingMessageReader extends StatelessWidget {
  const _CountingMessageReader({required this.onBuild});

  final void Function(MessageState state, Message message) onBuild;

  @override
  Widget build(BuildContext context) {
    final state = MessageStateScope.of(context);
    final message = MessageStateScope.messageOf(context);
    onBuild(state, message);
    return Text(message.guid ?? '');
  }
}

class _ReadOnceMessageWidget extends StatefulWidget {
  const _ReadOnceMessageWidget({required this.onInit, required this.onBuild});

  final void Function(MessageState state, Message message) onInit;
  final VoidCallback onBuild;

  @override
  State<_ReadOnceMessageWidget> createState() => _ReadOnceMessageWidgetState();
}

class _ReadOnceMessageWidgetState extends State<_ReadOnceMessageWidget> {
  late final MessageState _state;
  late final Message _message;

  @override
  void initState() {
    super.initState();
    _state = MessageStateScope.readStateOnce(context);
    _message = MessageStateScope.readMessageOnce(context);
    widget.onInit(_state, _message);
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text(_message.guid ?? '');
  }
}

class _CountingAttachmentReader extends StatelessWidget {
  const _CountingAttachmentReader({required this.onBuild});

  final void Function(AttachmentState state, Attachment attachment) onBuild;

  @override
  Widget build(BuildContext context) {
    final state = AttachmentStateScope.of(context);
    final attachment = AttachmentStateScope.attachmentOf(context);
    onBuild(state, attachment);
    return Text(attachment.guid ?? '');
  }
}

class _ReadOnceAttachmentWidget extends StatefulWidget {
  const _ReadOnceAttachmentWidget({required this.onInit, required this.onBuild});

  final void Function(Attachment attachment) onInit;
  final VoidCallback onBuild;

  @override
  State<_ReadOnceAttachmentWidget> createState() => _ReadOnceAttachmentWidgetState();
}

class _ReadOnceAttachmentWidgetState extends State<_ReadOnceAttachmentWidget> {
  late final Attachment _attachment;

  @override
  void initState() {
    super.initState();
    _attachment = AttachmentStateScope.readAttachmentOnce(context);
    widget.onInit(_attachment);
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text(_attachment.guid ?? '');
  }
}

/// Custom [ScrollController] that tracks listener additions/removals so tests
/// can assert zero listener leaks after widget disposal.
class _TrackingScrollController extends ScrollController {
  int listenerCount = 0;

  @override
  void addListener(VoidCallback listener) {
    listenerCount++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listenerCount--;
    super.removeListener(listener);
  }
}

void main() {
  late SettingsService settingsSvc;
  late HandleService handleSvc;
  late EventDispatcher eventDispatcher;
  late LifecycleService lifecycleSvc;
  late SocketService socketSvc;
  late ThemesService themesSvc;
  late SharedPreferencesService prefsSvc;

  setUp(() async {
    Get.reset();
    await GetIt.I.reset();
    // Use web capabilities by default: no desktop window controls, in-memory prefs, no native channels.
    setCapabilitiesForTesting(PlatformCapabilities.web());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    handleSvc = HandleService();
    eventDispatcher = EventDispatcher();
    lifecycleSvc = LifecycleService();
    socketSvc = SocketService();
    themesSvc = ThemesService();
    prefsSvc = await _initMockPrefs();

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    GetIt.I.registerSingleton<HandleService>(handleSvc);
    GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);
    GetIt.I.registerSingleton<LifecycleService>(lifecycleSvc);
    GetIt.I.registerSingleton<SocketService>(socketSvc);
    GetIt.I.registerSingleton<ThemesService>(themesSvc);
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    handleSvc.init();
  });

  tearDown(() async {
    handleSvc.close();
    eventDispatcher.close();
    Get.reset();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  // ===========================================================================
  // State Scopes
  // ===========================================================================

  group('ChatStateScope', () {
    testWidgets('of/maybeOf/chatOf/maybeChatOf/readChatOnce resolve nearest scope and handle nesting', (tester) async {
      final outerState = ChatState(Chat(guid: 'iMessage;-;outer', style: 45));
      final innerState = ChatState(Chat(guid: 'iMessage;-;inner', style: 45));
      addTearDown(outerState.dispose);
      addTearDown(innerState.dispose);

      ChatState? resolvedState;
      Chat? resolvedChat;
      Chat? resolvedMaybeChat;
      Chat? resolvedOnce;
      Chat? resolvedMaybeOnce;

      await tester.pumpWidget(
        _wrapApp(
          ChatStateScope(
            chatState: outerState,
            child: ChatStateScope(
              chatState: innerState,
              child: Builder(
                builder: (context) {
                  resolvedState = ChatStateScope.of(context);
                  resolvedChat = ChatStateScope.chatOf(context);
                  resolvedMaybeChat = ChatStateScope.maybeChatOf(context);
                  resolvedOnce = ChatStateScope.readChatOnce(context);
                  resolvedMaybeOnce = ChatStateScope.maybeReadChatOnce(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      expect(resolvedState, same(innerState));
      expect(resolvedChat, same(innerState.chat));
      expect(resolvedMaybeChat, same(innerState.chat));
      expect(resolvedOnce, same(innerState.chat));
      expect(resolvedMaybeOnce, same(innerState.chat));
      expect(ChatStateScope(chatState: outerState, child: const SizedBox.shrink()).chat, same(outerState.chat));
    });

    testWidgets('updateShouldNotify rebuilds dependents on state swap and suppresses on identical state', (
      tester,
    ) async {
      final stateA = ChatState(Chat(guid: 'iMessage;-;chat-a', style: 45));
      final stateB = ChatState(Chat(guid: 'iMessage;-;chat-b', style: 45));
      addTearDown(stateA.dispose);
      addTearDown(stateB.dispose);

      var dependentBuilds = 0;
      var readOnceBuilds = 0;
      Chat? readOnceChat;
      ChatState? lastSeen;

      final activeState = ValueNotifier<ChatState>(stateA);
      final parentBump = ValueNotifier<int>(0);
      addTearDown(activeState.dispose);
      addTearDown(parentBump.dispose);

      // Keep child widget const so only InheritedWidget notifications can rebuild it.
      final dependentChild = _CountingChatReader(
        onBuild: (s, _) {
          dependentBuilds++;
          lastSeen = s;
        },
      );
      final readOnceChild = _ReadOnceChatWidget(
        onInit: (c) => readOnceChat = c,
        onBuild: () => readOnceBuilds++,
      );

      await tester.pumpWidget(
        _wrapApp(
          ValueListenableBuilder<int>(
            valueListenable: parentBump,
            builder: (_, _, _) => ValueListenableBuilder<ChatState>(
              valueListenable: activeState,
              builder: (_, chatState, _) => ChatStateScope(
                chatState: chatState,
                child: Column(children: [dependentChild, readOnceChild]),
              ),
            ),
          ),
        ),
      );

      expect(dependentBuilds, 1);
      expect(readOnceBuilds, 1);
      expect(lastSeen, same(stateA));
      expect(readOnceChat, same(stateA.chat));

      // Rebuilding parent with the IDENTICAL ChatState must NOT notify dependents.
      parentBump.value++;
      await tester.pump();
      expect(dependentBuilds, 1);
      expect(readOnceBuilds, 1);

      // Swapping to a DIFFERENT ChatState notifies dependent but NOT readOnce widget.
      activeState.value = stateB;
      await tester.pump();
      expect(dependentBuilds, 2);
      expect(lastSeen, same(stateB));
      expect(readOnceBuilds, 1);
    });

    testWidgets('missing scope returns null for maybe* accessors and asserts for required accessors', (tester) async {
      late BuildContext captured;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(ChatStateScope.maybeOf(captured), isNull);
      expect(ChatStateScope.maybeChatOf(captured), isNull);
      expect(ChatStateScope.maybeReadChatOnce(captured), isNull);
      expect(() => ChatStateScope.of(captured), throwsA(isA<AssertionError>()));
      expect(() => ChatStateScope.chatOf(captured), throwsA(isA<AssertionError>()));
      expect(() => ChatStateScope.readChatOnce(captured), throwsA(isA<AssertionError>()));
    });
  });

  group('MessageStateScope', () {
    testWidgets('lookup, updateShouldNotify suppression/firing, and readOnce dependency isolation', (tester) async {
      final stateA = MessageState(Message(guid: 'msg-a', text: 'Hello', isFromMe: true));
      final stateB = MessageState(Message(guid: 'msg-b', text: 'World', isFromMe: false));
      addTearDown(stateA.onClose);
      addTearDown(stateB.onClose);

      var dependentBuilds = 0;
      var readOnceBuilds = 0;
      MessageState? lastSeen;
      MessageState? initStateSeen;
      Message? initMsgSeen;

      final activeState = ValueNotifier<MessageState>(stateA);
      final parentBump = ValueNotifier<int>(0);
      addTearDown(activeState.dispose);
      addTearDown(parentBump.dispose);

      final dependentChild = _CountingMessageReader(
        onBuild: (s, m) {
          dependentBuilds++;
          lastSeen = s;
          expect(m, same(s.message));
        },
      );
      final readOnceChild = _ReadOnceMessageWidget(
        onInit: (s, m) {
          initStateSeen = s;
          initMsgSeen = m;
        },
        onBuild: () => readOnceBuilds++,
      );

      await tester.pumpWidget(
        _wrapApp(
          ValueListenableBuilder<int>(
            valueListenable: parentBump,
            builder: (_, _, _) => ValueListenableBuilder<MessageState>(
              valueListenable: activeState,
              builder: (_, ms, _) => MessageStateScope(
                messageState: ms,
                child: Column(children: [dependentChild, readOnceChild]),
              ),
            ),
          ),
        ),
      );

      expect(dependentBuilds, 1);
      expect(readOnceBuilds, 1);
      expect(lastSeen, same(stateA));
      expect(initStateSeen, same(stateA));
      expect(initMsgSeen, same(stateA.message));
      expect(MessageStateScope(messageState: stateA, child: const SizedBox.shrink()).message, same(stateA.message));

      // Identical instance suppresses updateShouldNotify.
      parentBump.value++;
      await tester.pump();
      expect(dependentBuilds, 1);

      // Different instance fires updateShouldNotify for dependent only.
      activeState.value = stateB;
      await tester.pump();
      expect(dependentBuilds, 2);
      expect(lastSeen, same(stateB));
      expect(readOnceBuilds, 1);
    });

    testWidgets('missing scope returns null for maybe* and asserts for required accessors', (tester) async {
      late BuildContext captured;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(MessageStateScope.maybeOf(captured), isNull);
      expect(MessageStateScope.maybeMessageOf(captured), isNull);
      expect(() => MessageStateScope.of(captured), throwsA(isA<AssertionError>()));
      expect(() => MessageStateScope.messageOf(captured), throwsA(isA<AssertionError>()));
      expect(() => MessageStateScope.readMessageOnce(captured), throwsA(isA<AssertionError>()));
      expect(() => MessageStateScope.readStateOnce(captured), throwsA(isA<AssertionError>()));
    });
  });

  group('AttachmentStateScope', () {
    testWidgets('lookup, updateShouldNotify suppression/firing, and readAttachmentOnce isolation', (tester) async {
      final stateA = AttachmentState(Attachment(guid: 'att-a', mimeType: 'image/png', transferName: 'a.png'));
      final stateB = AttachmentState(Attachment(guid: 'att-b', mimeType: 'video/mp4', transferName: 'b.mp4'));
      addTearDown(stateA.dispose);
      addTearDown(stateB.dispose);

      var dependentBuilds = 0;
      var readOnceBuilds = 0;
      AttachmentState? lastSeen;
      Attachment? initAttSeen;

      final activeState = ValueNotifier<AttachmentState>(stateA);
      final parentBump = ValueNotifier<int>(0);
      addTearDown(activeState.dispose);
      addTearDown(parentBump.dispose);

      final dependentChild = _CountingAttachmentReader(
        onBuild: (s, a) {
          dependentBuilds++;
          lastSeen = s;
          expect(a, same(s.attachment));
        },
      );
      final readOnceChild = _ReadOnceAttachmentWidget(
        onInit: (a) => initAttSeen = a,
        onBuild: () => readOnceBuilds++,
      );

      await tester.pumpWidget(
        _wrapApp(
          ValueListenableBuilder<int>(
            valueListenable: parentBump,
            builder: (_, _, _) => ValueListenableBuilder<AttachmentState>(
              valueListenable: activeState,
              builder: (_, attState, _) => AttachmentStateScope(
                attachmentState: attState,
                child: Column(children: [dependentChild, readOnceChild]),
              ),
            ),
          ),
        ),
      );

      expect(dependentBuilds, 1);
      expect(readOnceBuilds, 1);
      expect(lastSeen, same(stateA));
      expect(initAttSeen, same(stateA.attachment));
      expect(
        AttachmentStateScope(attachmentState: stateA, child: const SizedBox.shrink()).attachment,
        same(stateA.attachment),
      );

      // Identical instance suppresses updateShouldNotify.
      parentBump.value++;
      await tester.pump();
      expect(dependentBuilds, 1);

      // Swapping to different AttachmentState notifies dependent only.
      activeState.value = stateB;
      await tester.pump();
      expect(dependentBuilds, 2);
      expect(lastSeen, same(stateB));
      expect(readOnceBuilds, 1);
    });

    testWidgets('missing scope returns null for maybe* and asserts for required accessors', (tester) async {
      late BuildContext captured;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(AttachmentStateScope.maybeOf(captured), isNull);
      expect(AttachmentStateScope.maybeAttachmentOf(captured), isNull);
      expect(() => AttachmentStateScope.of(captured), throwsA(isA<AssertionError>()));
      expect(() => AttachmentStateScope.attachmentOf(captured), throwsA(isA<AssertionError>()));
      expect(() => AttachmentStateScope.readAttachmentOnce(captured), throwsA(isA<AssertionError>()));
    });
  });

  // ===========================================================================
  // AppLayout (MediaQuery + PlatformCapabilities)
  // ===========================================================================

  group('AppLayout via real MediaQuery', () {
    Future<({bool isWide, bool isCompact, bool usesDesktop, bool extWide, bool extCompact, bool extDesktop})>
        probeLayout(
      WidgetTester tester, {
      required Size size,
      required PlatformCapabilities capabilities,
      bool tabletModeEnabled = true,
    }) async {
      setCapabilitiesForTesting(capabilities);
      late bool isWide;
      late bool isCompact;
      late bool usesDesktop;
      late bool extWide;
      late bool extCompact;
      late bool extDesktop;

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) {
              isWide = AppLayout.isWideLayout(context, tabletModeEnabled: tabletModeEnabled);
              isCompact = AppLayout.isCompactLayout(context, tabletModeEnabled: tabletModeEnabled);
              usesDesktop = AppLayout.usesDesktopUi(context, tabletModeEnabled: tabletModeEnabled);
              extWide = context.isWideLayout;
              extCompact = context.isCompactLayout;
              extDesktop = context.usesDesktopUi;
              return const SizedBox.shrink();
            },
          ),
          size: size,
        ),
      );

      return (
        isWide: isWide,
        isCompact: isCompact,
        usesDesktop: usesDesktop,
        extWide: extWide,
        extCompact: extCompact,
        extDesktop: extDesktop,
      );
    }

    testWidgets('partitions compact (<600), exact 600, and wide (>600) cleanly on Web', (tester) async {
      final compact = await probeLayout(
        tester,
        size: const Size(599, 800),
        capabilities: PlatformCapabilities.web(),
      );
      expect(compact.isWide, isFalse);
      expect(compact.isCompact, isTrue);
      expect(compact.usesDesktop, isFalse);
      expect(compact.extCompact, isTrue);
      expect(compact.extWide, isFalse);
      expect(compact.extDesktop, isFalse);

      final exact = await probeLayout(
        tester,
        size: const Size(600, 800),
        capabilities: PlatformCapabilities.web(),
      );
      expect(exact.isWide, isTrue);
      expect(exact.isCompact, isFalse);
      expect(exact.usesDesktop, isTrue);
      expect(exact.extWide, isTrue);
      expect(exact.extDesktop, isTrue);

      final wide = await probeLayout(
        tester,
        size: const Size(1280, 800),
        capabilities: PlatformCapabilities.web(),
      );
      expect(wide.isWide, isTrue);
      expect(wide.isCompact, isFalse);
      expect(wide.usesDesktop, isTrue);
    });

    testWidgets('tabletModeEnabled: false forces compact layout and disables Desktop UI on Web', (tester) async {
      final webNoTablet = await probeLayout(
        tester,
        size: const Size(1280, 800),
        capabilities: PlatformCapabilities.web(),
        tabletModeEnabled: false,
      );
      expect(webNoTablet.isWide, isFalse);
      expect(webNoTablet.isCompact, isTrue);
      expect(webNoTablet.usesDesktop, isFalse);
    });

    testWidgets('native Desktop always uses Desktop UI while Android never uses Desktop UI', (tester) async {
      // Narrow native desktop window still uses desktop UI even if tabletModeEnabled is false.
      final narrowMac = await probeLayout(
        tester,
        size: const Size(390, 700),
        capabilities: PlatformCapabilities.macOS(),
        tabletModeEnabled: false,
      );
      expect(narrowMac.isWide, isFalse);
      expect(narrowMac.usesDesktop, isTrue);

      // Wide Android tablet has wide layout, but usesDesktopUi stays false.
      final wideAndroid = await probeLayout(
        tester,
        size: const Size(1024, 768),
        capabilities: PlatformCapabilities.android(),
      );
      expect(wideAndroid.isWide, isTrue);
      expect(wideAndroid.isCompact, isFalse);
      expect(wideAndroid.usesDesktop, isFalse);

      final narrowAndroid = await probeLayout(
        tester,
        size: const Size(390, 844),
        capabilities: PlatformCapabilities.android(),
      );
      expect(narrowAndroid.isWide, isFalse);
      expect(narrowAndroid.usesDesktop, isFalse);
    });
  });

  // ===========================================================================
  // TabletModeWrapper
  // ===========================================================================

  group('TabletModeWrapper', () {
    testWidgets('compact phone layout without rightOpen mounts only left pane', (tester) async {
      settingsSvc.settings.tabletMode.value = true;

      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            initialRatio: 0.35,
            minRatio: 0.2,
            maxRatio: 0.6,
            left: Text('LEFT_PANE'),
            right: Text('RIGHT_PANE'),
          ),
          size: const Size(390, 844),
        ),
      );

      expect(find.text('LEFT_PANE'), findsOneWidget);
      expect(find.text('RIGHT_PANE'), findsNothing);
    });

    testWidgets('compact phone layout with rightOpen/rightCovered toggles IgnorePointer and Offstage reactively', (
      tester,
    ) async {
      settingsSvc.settings.tabletMode.value = true;
      final rightOpen = false.obs;
      final rightCovered = false.obs;
      var rightTaps = 0;

      await tester.pumpWidget(
        _wrapApp(
          TabletModeWrapper(
            initialRatio: 0.35,
            minRatio: 0.2,
            maxRatio: 0.6,
            rightOpen: rightOpen,
            rightCovered: rightCovered,
            left: const Text('LEFT_PANE'),
            right: GestureDetector(
              onTap: () => rightTaps++,
              child: const ColoredBox(color: Colors.blue, child: Center(child: Text('RIGHT_PANE'))),
            ),
          ),
          size: const Size(390, 844),
        ),
      );

      // Initially rightOpen == false -> left is onstage, right ignores pointers.
      expect(find.text('LEFT_PANE'), findsOneWidget);
      expect(find.text('RIGHT_PANE'), findsOneWidget);
      await tester.tap(find.text('RIGHT_PANE'), warnIfMissed: false);
      expect(rightTaps, 0);

      // Opening right pane (before covered) enables right pointers while keeping left onstage.
      rightOpen.value = true;
      await tester.pump();
      await tester.tap(find.text('RIGHT_PANE'));
      expect(rightTaps, 1);
      final offstageFinder = find.descendant(
        of: find.byType(TabletModeWrapper),
        matching: find.byType(Offstage),
      );
      final offstageBeforeCover = tester.widget<Offstage>(offstageFinder);
      expect(offstageBeforeCover.offstage, isFalse);

      // Once covered, left goes offstage with TickerMode disabled and ExcludeFocus enabled.
      rightCovered.value = true;
      await tester.pump();
      final offstageAfterCover = tester.widget<Offstage>(offstageFinder);
      expect(offstageAfterCover.offstage, isTrue);
      final tickerMode = tester.widget<TickerMode>(
        find.descendant(
          of: offstageFinder,
          matching: find.byType(TickerMode, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(tickerMode.enabled, isFalse);
      final excludeFocus = tester.widget<ExcludeFocus>(
        find.descendant(
          of: offstageFinder,
          matching: find.byType(ExcludeFocus, skipOffstage: false),
          skipOffstage: false,
        ),
      );
      expect(excludeFocus.excluding, isTrue);
    });

    testWidgets('wide layout renders split panes, honors tabletMode=false & isBubble=true, and resizes via drag', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1001, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      settingsSvc.settings.tabletMode.value = true;

      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            initialRatio: 0.3,
            minRatio: 0.2,
            maxRatio: 0.6,
            minWidthLeft: 200,
            maxWidthLeft: 500,
            allowResize: true,
            left: SizedBox.expand(child: Text('LEFT_WIDE')),
            right: SizedBox.expand(child: Text('RIGHT_WIDE')),
          ),
          size: const Size(1001, 800),
        ),
      );

      expect(find.text('LEFT_WIDE'), findsOneWidget);
      expect(find.text('RIGHT_WIDE'), findsOneWidget);

      // Available width is 1001 - 1 hairline = 1000. 0.3 * 1000 = 300.
      final initialLeftWidth = tester.getSize(find.text('LEFT_WIDE')).width;
      expect(initialLeftWidth, closeTo(300.0, 1.0));

      // Drag the divider right by 100px -> left width increases to ~400px.
      final dividerFinder = find.byWidgetPredicate(
        (w) => w is MouseRegion && w.cursor == SystemMouseCursors.resizeLeftRight,
      );
      expect(dividerFinder, findsOneWidget);
      await tester.drag(dividerFinder, const Offset(100, 0));
      await tester.pump();

      final draggedLeftWidth = tester.getSize(find.text('LEFT_WIDE')).width;
      expect(draggedLeftWidth, greaterThan(initialLeftWidth + 50));
      expect(draggedLeftWidth, lessThanOrEqualTo(500.0));

      // Wait for debounce worker (GetX default 800ms) so no pending timer remains.
      await tester.pump(const Duration(seconds: 1));
      expect(prefsSvc.desktop.getSplitRatio(), isNotNull);

      // With allowResize: false, resize MouseRegion is omitted.
      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            initialRatio: 0.3,
            minRatio: 0.2,
            maxRatio: 0.6,
            allowResize: false,
            left: Text('LEFT_WIDE'),
            right: Text('RIGHT_WIDE'),
          ),
          size: const Size(1001, 800),
        ),
      );
      expect(
        find.byWidgetPredicate((w) => w is MouseRegion && w.cursor == SystemMouseCursors.resizeLeftRight),
        findsNothing,
      );

      // Disabling tabletMode collapses wide viewport back to single-pane compact layout.
      settingsSvc.settings.tabletMode.value = false;
      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            key: ValueKey('disabled-tablet'),
            initialRatio: 0.3,
            minRatio: 0.2,
            maxRatio: 0.6,
            left: Text('LEFT_ONLY'),
            right: Text('RIGHT_HIDDEN'),
          ),
          size: const Size(1001, 800),
        ),
      );
      expect(find.text('LEFT_ONLY'), findsOneWidget);
      expect(find.text('RIGHT_HIDDEN'), findsNothing);

      // Bubble mode forces single-pane compact layout even when tabletMode is true.
      settingsSvc.settings.tabletMode.value = true;
      lifecycleSvc.isBubble = true;
      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            key: ValueKey('bubble-tablet'),
            initialRatio: 0.3,
            minRatio: 0.2,
            maxRatio: 0.6,
            left: Text('LEFT_BUBBLE'),
            right: Text('RIGHT_BUBBLE_HIDDEN'),
          ),
          size: const Size(1001, 800),
        ),
      );
      expect(find.text('LEFT_BUBBLE'), findsOneWidget);
      expect(find.text('RIGHT_BUBBLE_HIDDEN'), findsNothing);
    });

    testWidgets('event bus override-split respects persistSplitRatio and unmount disposes Worker & subscription', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1001, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      settingsSvc.settings.tabletMode.value = true;

      // Mount a wrapper with persistSplitRatio: true.
      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            initialRatio: 0.3,
            minRatio: 0.1,
            maxRatio: 0.7,
            persistSplitRatio: true,
            left: SizedBox.expand(child: Text('LEFT')),
            right: SizedBox.expand(child: Text('RIGHT')),
          ),
          size: const Size(1001, 800),
        ),
      );

      // Emit override-split -> updates ratio without persisting back to prefs.
      eventDispatcher.emit('override-split', 0.5);
      await tester.pump();
      expect(tester.getSize(find.text('LEFT')).width, closeTo(500.0, 1.0));
      await tester.pump(const Duration(seconds: 1));
      expect(prefsSvc.desktop.getSplitRatio(), isNull);

      // Update prefs and emit split-refresh -> mounted wrapper picks up new ratio.
      await prefsSvc.desktop.setSplitRatio(0.4);
      eventDispatcher.emit('split-refresh', null);
      await tester.pump();
      await tester.pump();
      expect(tester.getSize(find.text('LEFT')).width, closeTo(400.0, 1.0));
      await tester.pump(const Duration(seconds: 1));

      // Wrapper with persistSplitRatio: false ignores override-split events.
      await tester.pumpWidget(
        _wrapApp(
          const TabletModeWrapper(
            key: ValueKey('no-persist'),
            initialRatio: 0.3,
            minRatio: 0.1,
            maxRatio: 0.7,
            persistSplitRatio: false,
            left: SizedBox.expand(child: Text('LEFT_NP')),
            right: SizedBox.expand(child: Text('RIGHT_NP')),
          ),
          size: const Size(1001, 800),
        ),
      );
      final widthBeforeOverride = tester.getSize(find.text('LEFT_NP')).width;
      eventDispatcher.emit('override-split', 0.65);
      await tester.pump();
      expect(tester.getSize(find.text('LEFT_NP')).width, closeTo(widthBeforeOverride, 1.0));

      // Unmount wrapper -> cancels _eventSub & disposes _ratioWorker so later events cause zero errors.
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink(), size: const Size(1001, 800)));
      await tester.pump(const Duration(seconds: 1));
      eventDispatcher.emit('split-refresh', null);
      eventDispatcher.emit('override-split', 0.25);
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });

  // ===========================================================================
  // FadeOnScroll
  // ===========================================================================

  group('FadeOnScroll', () {
    testWidgets('fades in linearly between zeroOpacityOffset and fullOpacityOffset and clamps at bounds', (
      tester,
    ) async {
      final controller = _TrackingScrollController();
      addTearDown(controller.dispose);

      // Mount ScrollView first so ScrollController has a client when FadeOnScroll mounts.
      await tester.pumpWidget(
        _wrapApp(
          Stack(
            children: [
              ListView.builder(
                controller: controller,
                itemCount: 40,
                itemExtent: 50,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
              FadeOnScroll(
                scrollController: controller,
                zeroOpacityOffset: 50,
                fullOpacityOffset: 150,
                child: const Text('FADING_IN'),
              ),
            ],
          ),
        ),
      );

      double currentOpacity() => tester.widget<Opacity>(find.byType(Opacity)).opacity;

      // Offset 0 <= 50 -> 0.0
      expect(currentOpacity(), 0.0);

      // Offset 50 -> 0.0
      controller.jumpTo(50);
      await tester.pump();
      expect(currentOpacity(), 0.0);

      // Offset 100 -> 0.5
      controller.jumpTo(100);
      await tester.pump();
      expect(currentOpacity(), closeTo(0.5, 0.001));

      // Offset 150 -> 1.0
      controller.jumpTo(150);
      await tester.pump();
      expect(currentOpacity(), 1.0);

      // Offset 300 >= 150 -> clamped at 1.0
      controller.jumpTo(300);
      await tester.pump();
      expect(currentOpacity(), 1.0);
    });

    testWidgets('fades out when zeroOpacityOffset > fullOpacityOffset and stays 1.0 when equal', (tester) async {
      final controller = _TrackingScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapApp(
          Stack(
            children: [
              ListView.builder(
                controller: controller,
                itemCount: 40,
                itemExtent: 50,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
              FadeOnScroll(
                key: const ValueKey('fade-out'),
                scrollController: controller,
                zeroOpacityOffset: 100,
                fullOpacityOffset: 0,
                child: const Text('FADING_OUT'),
              ),
              FadeOnScroll(
                key: const ValueKey('constant'),
                scrollController: controller,
                zeroOpacityOffset: 40,
                fullOpacityOffset: 40,
                child: const Text('ALWAYS_VISIBLE'),
              ),
            ],
          ),
        ),
      );

      double opacityFor(Key key) => tester
          .widget<Opacity>(find.descendant(of: find.byKey(key), matching: find.byType(Opacity)))
          .opacity;

      expect(opacityFor(const ValueKey('fade-out')), 1.0);
      expect(opacityFor(const ValueKey('constant')), 1.0);

      controller.jumpTo(25);
      await tester.pump();
      expect(opacityFor(const ValueKey('fade-out')), closeTo(0.75, 0.001));
      expect(opacityFor(const ValueKey('constant')), 1.0);

      controller.jumpTo(100);
      await tester.pump();
      expect(opacityFor(const ValueKey('fade-out')), 0.0);
      expect(opacityFor(const ValueKey('constant')), 1.0);

      controller.jumpTo(200);
      await tester.pump();
      expect(opacityFor(const ValueKey('fade-out')), 0.0);
      expect(opacityFor(const ValueKey('constant')), 1.0);
    });

    testWidgets('removes scroll listener cleanly on dispose without setState-after-dispose errors', (tester) async {
      final controller = _TrackingScrollController();
      addTearDown(controller.dispose);

      final showFade = ValueNotifier<bool>(true);
      addTearDown(showFade.dispose);

      await tester.pumpWidget(
        _wrapApp(
          Stack(
            children: [
              ListView.builder(
                controller: controller,
                itemCount: 40,
                itemExtent: 50,
                itemBuilder: (_, i) => Text('Item $i'),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: showFade,
                builder: (_, visible, _) => visible
                    ? FadeOnScroll(
                        scrollController: controller,
                        zeroOpacityOffset: 0,
                        fullOpacityOffset: 100,
                        child: const Text('DISPOSABLE'),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );

      final listenersWhileMounted = controller.listenerCount;
      expect(listenersWhileMounted, greaterThanOrEqualTo(1));

      // Unmount FadeOnScroll while keeping ScrollController alive.
      showFade.value = false;
      await tester.pump();
      expect(controller.listenerCount, listenersWhileMounted - 1);

      // Scrolling after unmount must not throw.
      controller.jumpTo(120);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  // ===========================================================================
  // ThemeSwitcher, CupertinoIconWrapper, BBScaffold, BBAppBar
  // ===========================================================================

  group('ThemeSwitcher & CupertinoIconWrapper', () {
    testWidgets('ThemeSwitcher switches skins reactively and falls back samsungSkin to materialSkin', (tester) async {
      settingsSvc.settings.skin.value = Skins.iOS;

      await tester.pumpWidget(
        _wrapApp(
          const Column(
            children: [
              ThemeSwitcher(
                key: ValueKey('with-samsung'),
                iOSSkin: Text('IOS_BRANCH'),
                materialSkin: Text('MATERIAL_BRANCH'),
                samsungSkin: Text('SAMSUNG_BRANCH'),
              ),
              ThemeSwitcher(
                key: ValueKey('without-samsung'),
                iOSSkin: Text('IOS_2'),
                materialSkin: Text('MATERIAL_FALLBACK'),
              ),
            ],
          ),
        ),
      );

      expect(find.text('IOS_BRANCH'), findsOneWidget);
      expect(find.text('IOS_2'), findsOneWidget);
      expect(find.text('MATERIAL_BRANCH'), findsNothing);
      expect(find.text('SAMSUNG_BRANCH'), findsNothing);

      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pump();
      expect(find.text('MATERIAL_BRANCH'), findsOneWidget);
      expect(find.text('MATERIAL_FALLBACK'), findsOneWidget);
      expect(find.text('IOS_BRANCH'), findsNothing);

      settingsSvc.settings.skin.value = Skins.Samsung;
      await tester.pump();
      expect(find.text('SAMSUNG_BRANCH'), findsOneWidget);
      expect(find.text('MATERIAL_FALLBACK'), findsOneWidget);
      expect(find.text('MATERIAL_BRANCH'), findsNothing);
    });

    test('ThemeSwitcher.getScrollPhysics and buildPageRoute select skin-appropriate physics and routes', () {
      settingsSvc.settings.skin.value = Skins.iOS;
      final iosPhysics = ThemeSwitcher.getScrollPhysics();
      expect(iosPhysics, isA<AlwaysScrollableScrollPhysics>());
      expect(iosPhysics.parent, isA<CustomBouncingScrollPhysics>());

      final iosRoute = ThemeSwitcher.buildPageRoute<void>(builder: (_) => const SizedBox.shrink());
      expect(iosRoute, isA<PageRouteBuilder<void>>());

      settingsSvc.settings.skin.value = Skins.Material;
      final matPhysics = ThemeSwitcher.getScrollPhysics();
      expect(matPhysics.parent, isA<ClampingScrollPhysics>());
      final matRoute = ThemeSwitcher.buildPageRoute<void>(builder: (_) => const SizedBox.shrink());
      expect(matRoute, isA<MaterialPageRoute<void>>());

      settingsSvc.settings.skin.value = Skins.Samsung;
      expect(ThemeSwitcher.getScrollPhysics().parent, isA<ClampingScrollPhysics>());
      expect(ThemeSwitcher.buildPageRoute<void>(builder: (_) => const SizedBox.shrink()), isA<MaterialPageRoute<void>>());

      // Desktop acrylic + active windowEffect uses covering route instead of plain MaterialPageRoute.
      setCapabilitiesForTesting(PlatformCapabilities.windows());
      settingsSvc.settings.windowEffect.value = WindowEffect.mica;
      final acrylicRoute = ThemeSwitcher.buildPageRoute<void>(builder: (_) => const SizedBox.shrink());
      expect(acrylicRoute, isA<PageRouteBuilder<void>>());
      expect(acrylicRoute, isNot(isA<MaterialPageRoute<void>>()));
    });

    testWidgets('CupertinoIconWrapper adds 1px left padding only on iOS skin and reacts to skin changes', (
      tester,
    ) async {
      settingsSvc.settings.skin.value = Skins.iOS;

      await tester.pumpWidget(
        _wrapApp(
          const CupertinoIconWrapper(icon: Icon(CupertinoIcons.chat_bubble)),
        ),
      );

      final iosPaddingFinder = find.descendant(
        of: find.byType(CupertinoIconWrapper),
        matching: find.byType(Padding),
      );
      expect(iosPaddingFinder, findsOneWidget);
      expect(tester.widget<Padding>(iosPaddingFinder).padding, const EdgeInsets.only(left: 1.0));

      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pump();
      expect(iosPaddingFinder, findsNothing);
      expect(find.byIcon(CupertinoIcons.chat_bubble), findsOneWidget);

      settingsSvc.settings.skin.value = Skins.Samsung;
      await tester.pump();
      expect(iosPaddingFinder, findsNothing);
    });
  });

  group('BBScaffold & BBAppBar', () {
    testWidgets('BBScaffold computes backgroundColor for windowEffect and SafeArea bottom for immersiveMode', (
      tester,
    ) async {
      final lightTheme = ThemeData.light(useMaterial3: true);
      settingsSvc.settings.windowEffect.value = WindowEffect.disabled;
      settingsSvc.settings.immersiveMode.value = false;

      await tester.pumpWidget(
        _wrapApp(
          const BBScaffold(body: Text('BODY')),
          theme: lightTheme,
        ),
      );

      expect(find.byType(BBAnnotatedRegion), findsOneWidget);
      final scaffold1 = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold1.backgroundColor, lightTheme.colorScheme.surface);
      final safeArea1 = tester.widget<SafeArea>(find.byType(SafeArea));
      expect(safeArea1.bottom, isTrue);
      expect(safeArea1.top, isFalse);

      // Active window effect -> transparent scaffold background; immersive + extendBody -> safeArea.bottom == false.
      settingsSvc.settings.windowEffect.value = WindowEffect.mica;
      settingsSvc.settings.immersiveMode.value = true;
      await tester.pumpWidget(
        _wrapApp(
          const BBScaffold(key: ValueKey('mica'), body: Text('BODY')),
          theme: lightTheme,
        ),
      );

      final scaffold2 = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold2.backgroundColor, Colors.transparent);
      final safeArea2 = tester.widget<SafeArea>(find.byType(SafeArea));
      expect(safeArea2.bottom, isFalse);

      // Explicit backgroundColor and safeAreaBottom overrides win over settings.
      await tester.pumpWidget(
        _wrapApp(
          const BBScaffold(
            key: ValueKey('override'),
            backgroundColor: Colors.teal,
            safeAreaBottom: true,
            safeAreaTop: true,
            body: Text('BODY'),
          ),
          theme: lightTheme,
        ),
      );
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, Colors.teal);
      final safeArea3 = tester.widget<SafeArea>(find.byType(SafeArea));
      expect(safeArea3.bottom, isTrue);
      expect(safeArea3.top, isTrue);

      // Null body builds cleanly without a SafeArea wrapper.
      await tester.pumpWidget(_wrapApp(const BBScaffold(key: ValueKey('empty')), theme: lightTheme));
      expect(find.byType(SafeArea), findsNothing);
    });

    testWidgets('BBAppBar resolves preferredSize, title precedence, skin centerTitle, and transparent brightness', (
      tester,
    ) async {
      // Mobile / Web (no window controls) -> 50.0 height; Desktop (has window controls) -> 80.0 height.
      setCapabilitiesForTesting(PlatformCapabilities.android());
      expect(const BBAppBar().preferredSize.height, 50.0);
      const bottomBar = PreferredSize(preferredSize: Size.fromHeight(48), child: SizedBox.shrink());
      expect(const BBAppBar(bottom: bottomBar).preferredSize.height, 98.0);
      expect(const BBAppBar(toolbarHeight: 64, bottom: bottomBar).preferredSize.height, 112.0);

      setCapabilitiesForTesting(PlatformCapabilities.windows());
      expect(const BBAppBar().preferredSize.height, 80.0);

      // Skin-based centerTitle + title widget precedence over titleText.
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            appBar: BBAppBar(
              titleText: 'Ignored Text',
              title: Text('Custom Title'),
              backgroundColor: Colors.transparent,
            ),
          ),
          theme: ThemeData.light(useMaterial3: true),
        ),
      );

      expect(find.text('Custom Title'), findsOneWidget);
      expect(find.text('Ignored Text'), findsNothing);
      final iosAppBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(iosAppBar.centerTitle, isTrue);
      // Light theme + transparent AppBar must compute brightness from light surface -> dark status bar icons.
      expect(iosAppBar.systemOverlayStyle?.statusBarIconBrightness, Brightness.dark);

      // Material skin defaults centerTitle to false and renders titleText when title is omitted.
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            appBar: BBAppBar(titleText: 'Settings'),
          ),
          theme: ThemeData.dark(useMaterial3: true),
        ),
      );
      expect(find.text('Settings'), findsOneWidget);
      final matAppBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(matAppBar.centerTitle, isFalse);
      expect(matAppBar.systemOverlayStyle?.statusBarIconBrightness, Brightness.light);
    });
  });
}
