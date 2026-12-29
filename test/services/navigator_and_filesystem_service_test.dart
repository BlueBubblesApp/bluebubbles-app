import 'dart:async';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:universal_io/io.dart';

class _TestBindings extends Bindings {
  int dependenciesCalls = 0;

  @override
  void dependencies() {
    dependenciesCalls++;
  }
}

class _FakeSocketService extends Fake implements SocketService {
  @override
  final Rx<SocketState> state = SocketState.disconnected.obs;
}

class _RecordingRouteAware with RouteAware {
  int pushed = 0;
  int popped = 0;
  int pushedNext = 0;
  int poppedNext = 0;

  @override
  void didPush() => pushed++;

  @override
  void didPop() => popped++;

  @override
  void didPushNext() => pushedNext++;

  @override
  void didPopNext() => poppedNext++;
}

class _FakeMediaStore extends Fake implements MediaStore {
  final List<MediaCacheNamespace> clearedNamespaces = [];
  final Set<MediaCacheNamespace> throwOnClear = {};
  final Map<(MediaCacheNamespace, String), Uint8List> assets = {};

  @override
  Future<void> clearNamespace(MediaCacheNamespace namespace) async {
    clearedNamespaces.add(namespace);
    if (throwOnClear.contains(namespace)) {
      throw StateError('clear failed for $namespace');
    }
  }

  @override
  Future<Uint8List?> readCachedAsset(MediaCacheNamespace namespace, String key) async {
    return assets[(namespace, key)];
  }
}

class _FakeMethodChannelService extends MethodChannelService {
  _FakeMethodChannelService() {
    actions = MethodChannelActions(this);
  }

  final List<({String method, dynamic args})> calls = [];
  bool shouldThrowOnSaveDownloads = false;

  @override
  Future<dynamic> invokeMethod(String method, [dynamic arguments]) async {
    calls.add((method: method, args: arguments));
    if (method == 'save-file-to-downloads' && shouldThrowOnSaveDownloads) {
      throw PlatformException(code: 'UNSUPPORTED', message: 'API < 29');
    }
    return null;
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

class _PageA extends StatelessWidget {
  const _PageA();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('PageA'));
}

class _PageB extends StatelessWidget {
  const _PageB();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('PageB'));
}

class _SplitTestApp extends StatelessWidget {
  const _SplitTestApp({
    required this.navSvc,
    required this.size,
    required this.onLeftContext,
    required this.onRightContext,
    required this.onSettingsContext,
  });

  final NavigatorService navSvc;
  final Size size;
  final ValueChanged<BuildContext> onLeftContext;
  final ValueChanged<BuildContext> onRightContext;
  final ValueChanged<BuildContext> onSettingsContext;

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQueryData(size: size),
      child: GetMaterialApp(
        navigatorKey: navSvc.key,
        navigatorObservers: [navSvc.sectionObserver],
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: Navigator(
                  key: Get.nestedKey(1),
                  pages: [
                    MaterialPage<void>(
                      name: 'left-root',
                      child: Builder(
                        builder: (ctx) {
                          onLeftContext(ctx);
                          return const Text('LeftRoot');
                        },
                      ),
                    ),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
              Expanded(
                child: Navigator(
                  key: Get.nestedKey(2),
                  observers: [navSvc.chatPaneObserver, navSvc.paneRouteObserver],
                  pages: [
                    MaterialPage<void>(
                      name: 'right-root',
                      child: Builder(
                        builder: (ctx) {
                          onRightContext(ctx);
                          return const Text('RightRoot');
                        },
                      ),
                    ),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
              Expanded(
                child: Navigator(
                  key: Get.nestedKey(3),
                  observers: [PaneObserver(navSvc.settingsPaneOpen, covered: navSvc.settingsPaneCovered)],
                  pages: [
                    MaterialPage<void>(
                      name: 'settings-root',
                      child: Builder(
                        builder: (ctx) {
                          onSettingsContext(ctx);
                          return const Text('SettingsRoot');
                        },
                      ),
                    ),
                  ],
                  onDidRemovePage: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // ===========================================================================
  // PART 1: NavigatorService
  // ===========================================================================
  group('NavigatorService', () {
    late SettingsService settingsSvc;
    late SharedPreferencesService prefsSvc;
    late ChatsService chatsSvc;
    late HandleService handleSvc;
    late CustomGroupsService customGroupsSvc;
    late EventDispatcher eventDispatcher;
    late NavigatorService navSvc;

    setUp(() async {
      await GetIt.I.reset();
      Get.reset();
      Get.testMode = true;
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

      prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.tabletMode.value = true;
      settingsSvc.settings.skin.value = Skins.Material;
      settingsSvc.settings.spellcheck.value = false;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      GetIt.I.registerSingleton<SocketService>(_FakeSocketService());
      GetIt.I.registerSingleton<FilesystemService>(FilesystemService());

      await Database.init(testOverride: AppDatabase.inMemory());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      eventDispatcher = EventDispatcher();
      GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

      customGroupsSvc = CustomGroupsService();
      GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

      chatsSvc = ChatsService();
      GetIt.I.registerSingleton<ChatsService>(chatsSvc);

      navSvc = NavigatorService();
      Get.put<NavigatorService>(navSvc);
    });

    tearDown(() async {
      Get.reset();
      chatsSvc.close();
      customGroupsSvc.dispose();
      handleSvc.close();
      await Database.close();
      setCapabilitiesForTesting(null);
      await GetIt.I.reset();
    });

    testWidgets('isTabletMode, widthChatListLeft, width, ratio, and isAvatarOnly respect breakpoints, setting, and nested navigators', (
      tester,
    ) async {
      late BuildContext leftCtx;
      late BuildContext rightCtx;
      late BuildContext settingsCtx;
      late BuildContext rootCtx;

      Future<void> pumpSize(Size size) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: size),
            child: GetMaterialApp(
              navigatorKey: navSvc.key,
              home: Builder(
                builder: (ctx) {
                  rootCtx = ctx;
                  return Row(
                    children: [
                      Expanded(
                        child: Navigator(
                          key: Get.nestedKey(1),
                          onGenerateRoute: (_) => MaterialPageRoute(
                            builder: (c) {
                              leftCtx = c;
                              return const SizedBox();
                            },
                          ),
                        ),
                      ),
                      Expanded(
                        child: Navigator(
                          key: Get.nestedKey(2),
                          onGenerateRoute: (_) => MaterialPageRoute(
                            builder: (c) {
                              rightCtx = c;
                              return const SizedBox();
                            },
                          ),
                        ),
                      ),
                      Expanded(
                        child: Navigator(
                          key: Get.nestedKey(3),
                          onGenerateRoute: (_) => MaterialPageRoute(
                            builder: (c) {
                              settingsCtx = c;
                              return const SizedBox();
                            },
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      }

      // Desktop wide window (1200x800) -> tablet mode true
      await pumpSize(const Size(1200, 800));
      expect(navSvc.isTabletMode(rootCtx), isTrue);

      navSvc.maxWidthLeft = 260;
      navSvc.maxWidthRight = 940;
      navSvc.maxWidthSettings = 800;

      expect(navSvc.widthChatListLeft(rootCtx), 260);
      expect(navSvc.width(leftCtx), 260);
      expect(navSvc.width(rightCtx), 940);
      expect(navSvc.width(settingsCtx), 800);
      expect(navSvc.width(rootCtx), 1200);
      expect(navSvc.ratio(rootCtx), closeTo(260 / 1200, 1e-6));

      // Avatar-only requires prefersDesktopInteractions + tabletMode + leftWidth < 300
      expect(navSvc.isAvatarOnly(rootCtx), isTrue);
      navSvc.maxWidthLeft = 320;
      expect(navSvc.isAvatarOnly(rootCtx), isFalse);
      navSvc.maxWidthLeft = 260;
      setCapabilitiesForTesting(PlatformCapabilities.android());
      expect(navSvc.isAvatarOnly(rootCtx), isFalse);
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      // Disabling tabletMode setting forces false even on wide screen
      settingsSvc.settings.tabletMode.value = false;
      expect(navSvc.isTabletMode(rootCtx), isFalse);
      expect(navSvc.widthChatListLeft(rootCtx), 0);
      expect(navSvc.isAvatarOnly(rootCtx), isFalse);

      // Re-enable and verify phone portrait, exact 600 boundary, tablet portrait, and phone landscape
      settingsSvc.settings.tabletMode.value = true;
      await pumpSize(const Size(400, 800));
      expect(navSvc.isTabletMode(rootCtx), isFalse);

      await pumpSize(const Size(600, 900)); // width == 600 (needs > 600)
      expect(navSvc.isTabletMode(rootCtx), isFalse);

      await pumpSize(const Size(700, 900)); // tablet portrait (shortestSide >= 600, width > 600)
      expect(navSvc.isTabletMode(rootCtx), isTrue);

      await pumpSize(const Size(800, 400)); // phone landscape (width/height = 2.0 > 0.8, width > 600)
      expect(navSvc.isTabletMode(rootCtx), isTrue);
    });

    testWidgets('push routes to right pane or settings pane, tracks onChatList, and falls back to context navigator when unmounted', (
      tester,
    ) async {
      late BuildContext leftCtx;
      late BuildContext rightCtx;
      late BuildContext settingsCtx;

      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1200, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (c) => rightCtx = c,
          onSettingsContext: (c) => settingsCtx = c,
        ),
      );
      await tester.pump();

      expect(navSvc.onChatList, isTrue);

      // Push with no openSection -> goes to right pane (navigator 2)
      unawaited(navSvc.push(leftCtx, const _PageA()));
      await tester.pumpAndSettle();
      expect(find.text('PageA'), findsOneWidget);
      expect(Get.keys[2]!.currentState!.canPop(), isTrue);
      expect(Get.keys[3]!.currentState!.canPop(), isFalse);
      expect(navSvc.onChatList, isFalse);
      expect(navSvc.chatPaneOpen.value, isTrue);
      expect(navSvc.chatPaneCovered.value, isTrue);

      // Push while openSection == settings -> goes to settings pane (navigator 3)
      navSvc.openSection.value = AppSection.settings;
      final bindings = _TestBindings();
      unawaited(navSvc.pushSettings(rightCtx, const _PageB(), binding: bindings));
      await tester.pumpAndSettle();
      expect(bindings.dependenciesCalls, 1);
      expect(find.text('PageB'), findsOneWidget);
      expect(Get.keys[3]!.currentState!.canPop(), isTrue);
      expect(navSvc.settingsPaneOpen.value, isTrue);

      // Clearing settingsPaneOpen clears activeSettingsPage via constructor ever() worker
      navSvc.activeSettingsPage.value = _PageB;
      navSvc.settingsPaneOpen.value = false;
      expect(navSvc.activeSettingsPage.value, isNull);

      // Suppress unused local warning
      expect(settingsCtx, isNotNull);
    });

    testWidgets('push falls back to Navigator.of(context) wrapped in TitleBarWrapper when pane key is unmounted', (
      tester,
    ) async {
      setCapabilitiesForTesting(PlatformCapabilities.android());
      late BuildContext homeCtx;

      await tester.pumpWidget(
        GetMaterialApp(
          home: Builder(
            builder: (ctx) {
              homeCtx = ctx;
              return const Scaffold(body: Text('SoloHome'));
            },
          ),
        ),
      );

      // No Get.keys[2] mounted -> falls back to Navigator.of(context)
      unawaited(navSvc.push(homeCtx, const _PageA()));
      await tester.pumpAndSettle();
      expect(find.text('PageA'), findsOneWidget);

      navSvc.pop(homeCtx);
      await tester.pumpAndSettle();
      expect(find.text('SoloHome'), findsOneWidget);
    });

    testWidgets('pushLeft expands and restores avatar-only split ratio across nested pushes, and redirects to right pane on mobile when chatPaneOpen', (
      tester,
    ) async {
      late BuildContext leftCtx;

      final splitEvents = <double>[];
      final sub = eventDispatcher.stream.listen((event) {
        if (event.type == 'override-split') {
          splitEvents.add(event.data as double);
        }
      });
      addTearDown(sub.cancel);

      // 1. Desktop tablet in avatar-only mode (left width 100 < 300 on 1000px window -> ratio 0.1)
      navSvc.maxWidthLeft = 100;
      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1000, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (_) {},
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();

      final push1 = navSvc.pushLeft(leftCtx, const _PageA());
      await tester.pumpAndSettle();
      expect(splitEvents, hasLength(1));
      expect(splitEvents.single, closeTo(0.34, 1e-6)); // max(0.3, 340/1000)

      // Nested pushLeft must NOT emit a second expand or overwrite saved ratio
      final push2 = navSvc.pushLeft(leftCtx, const _PageB());
      await tester.pumpAndSettle();
      expect(splitEvents, hasLength(1));

      // Pop inner route -> still expanded
      Get.keys[1]!.currentState!.pop();
      await tester.pumpAndSettle();
      await push2;
      expect(splitEvents, hasLength(1));

      // Pop outer route -> restores original 0.1 ratio
      Get.keys[1]!.currentState!.pop();
      await tester.pumpAndSettle();
      await push1;
      expect(splitEvents, hasLength(2));
      expect(splitEvents.last, closeTo(0.1, 1e-6));

      // 2. Mobile mode (400x800) with chatPaneOpen == true redirects pushLeft to right pane
      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(400, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (_) {},
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();
      navSvc.chatPaneOpen.value = true;

      unawaited(navSvc.pushLeft(leftCtx, const _PageA()));
      await tester.pumpAndSettle();
      expect(Get.keys[2]!.currentState!.canPop(), isTrue);
      expect(Get.keys[1]!.currentState!.canPop(), isFalse);
    });

    testWidgets('pushAndRemoveUntil closes sections, optionally closes activeChat in tablet mode, and handles mobile animate flag', (
      tester,
    ) async {
      late BuildContext leftCtx;
      final chat = await ChatRepo.upsertChat(Chat(guid: 'iMessage;-;+15551234567', chatIdentifier: '+15551234567'));
      await chatsSvc.addChat(chat, immediate: true);

      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1200, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (_) {},
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();

      // Open a section route directly on root so sectionObserver tracks it
      navSvc.key.currentState!.push(
        MaterialPageRoute(
          settings: RouteSettings(name: AppSection.settings.name),
          builder: (_) => const Text('FakeSettingsSection'),
        ),
      );
      await tester.pumpAndSettle();
      expect(navSvc.openSection.value, AppSection.settings);

      // Activate chat and create CVC
      chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);
      final controller = cvc(chat);
      expect(Get.isRegistered<ConversationViewController>(tag: chat.guid), isTrue);

      // pushAndRemoveUntil with closeActiveChat: true closes section AND closes activeChat + CVC
      unawaited(navSvc.pushAndRemoveUntil(leftCtx, const _PageA(), (r) => r.isFirst, closeActiveChat: true));
      await tester.pumpAndSettle();
      expect(navSvc.openSection.value, isNull);
      expect(chatsSvc.activeChat, isNull);
      expect(Get.isRegistered<ConversationViewController>(tag: chat.guid), isFalse);
      expect(find.text('PageA'), findsOneWidget);
      controller.disposeComposer();

      // With closeActiveChat: false, active chat stays open
      chatsSvc.setActiveChatSync(chat, clearNotifications: false, save: false);
      unawaited(navSvc.pushAndRemoveUntil(leftCtx, const _PageB(), (r) => r.isFirst, closeActiveChat: false));
      await tester.pumpAndSettle();
      expect(chatsSvc.activeChat?.chat.guid, chat.guid);
      expect(find.text('PageB'), findsOneWidget);

      // closeAllConversationView pops right pane back to first route
      navSvc.closeAllConversationView(leftCtx);
      await tester.pumpAndSettle();
      expect(Get.keys[2]!.currentState!.canPop(), isFalse);
      expect(find.text('RightRoot'), findsOneWidget);

      // Mobile layout with animate: false uses zero-duration appearing route
      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(400, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (_) {},
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();
      unawaited(navSvc.pushAndRemoveUntil(leftCtx, const _PageA(), (r) => r.isFirst, animate: false));
      await tester.pump(); // single pump sufficient for Duration.zero transition
      expect(find.text('PageA'), findsOneWidget);
    });

    testWidgets('pushAndRemoveSettingsUntil swaps instantly with activeSettingsPage on tablet and pushes on mobile', (
      tester,
    ) async {
      late BuildContext settingsCtx;
      final bindings = _TestBindings();

      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1200, 800),
          onLeftContext: (_) {},
          onRightContext: (_) {},
          onSettingsContext: (c) => settingsCtx = c,
        ),
      );
      await tester.pump();

      navSvc.pushAndRemoveSettingsUntil(settingsCtx, const _PageA(), (r) => r.isFirst, binding: bindings);
      await tester.pump();
      expect(bindings.dependenciesCalls, 1);
      expect(navSvc.activeSettingsPage.value, _PageA);
      expect(find.text('PageA'), findsOneWidget);

      navSvc.pushAndRemoveSettingsUntil(settingsCtx, const _PageB(), (r) => r.isFirst);
      await tester.pump();
      expect(navSvc.activeSettingsPage.value, _PageB);
      expect(find.text('PageB'), findsOneWidget);
      expect(find.text('PageA'), findsNothing);

      // Mobile layout pushes over current page instead of replacing
      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(400, 800),
          onLeftContext: (_) {},
          onRightContext: (_) {},
          onSettingsContext: (c) => settingsCtx = c,
        ),
      );
      await tester.pump();
      navSvc.pushAndRemoveSettingsUntil(settingsCtx, const _PageA(), (r) => r.isFirst);
      await tester.pumpAndSettle();
      expect(find.text('PageA'), findsOneWidget);
    });

    testWidgets('back() obeys full precedence (root overlay -> section/settings -> right -> left -> false)', (
      tester,
    ) async {
      late BuildContext leftCtx;

      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1200, 800),
          onLeftContext: (c) => leftCtx = c,
          onRightContext: (_) {},
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();

      // Nothing to pop -> returns false
      expect(navSvc.back(), isFalse);

      // Stack routes in left, right, settings section + settings pane, and a root non-section overlay
      unawaited(Get.keys[1]!.currentState!.push(MaterialPageRoute(builder: (_) => const Text('LeftChild'))));
      unawaited(Get.keys[2]!.currentState!.push(MaterialPageRoute(builder: (_) => const Text('RightChild'))));
      unawaited(Get.keys[3]!.currentState!.push(MaterialPageRoute(builder: (_) => const Text('SettingsChild'))));
      unawaited(
        navSvc.key.currentState!.push(
          MaterialPageRoute(
            settings: RouteSettings(name: AppSection.settings.name),
            builder: (_) => const Text('SettingsSection'),
          ),
        ),
      );
      unawaited(
        navSvc.key.currentState!.push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'popup-overlay'),
            builder: (_) => const Text('RootOverlay'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Root non-section overlay pops first
      expect(navSvc.back(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('RootOverlay'), findsNothing);
      expect(navSvc.openSection.value, AppSection.settings);

      // 2. Settings right pane pops before Settings section closes
      expect(navSvc.back(), isTrue);
      await tester.pumpAndSettle();
      expect(Get.keys[3]!.currentState!.canPop(), isFalse);
      expect(navSvc.openSection.value, AppSection.settings);

      // 3. Settings section itself pops from root
      expect(navSvc.back(), isTrue);
      await tester.pumpAndSettle();
      expect(navSvc.openSection.value, isNull);

      // 4. Right pane pops before left pane
      expect(navSvc.back(), isTrue);
      await tester.pumpAndSettle();
      expect(Get.keys[2]!.currentState!.canPop(), isFalse);
      expect(Get.keys[1]!.currentState!.canPop(), isTrue);

      // 5. Left pane pops last (via backConversationView alias)
      navSvc.backConversationView(leftCtx);
      await tester.pumpAndSettle();
      expect(Get.keys[1]!.currentState!.canPop(), isFalse);

      // 6. Now back at chat list -> returns false
      expect(navSvc.onChatList, isTrue);
      expect(navSvc.back(), isFalse);
    });

    testWidgets('PaneObserver, SectionObserver, and opaque paneRouteObserver handle translucent routes, replace, and reset', (
      tester,
    ) async {
      final routeAware = _RecordingRouteAware();
      late ModalRoute<dynamic> rootRoute;

      await tester.pumpWidget(
        _SplitTestApp(
          navSvc: navSvc,
          size: const Size(1200, 800),
          onLeftContext: (_) {},
          onRightContext: (ctx) {
            rootRoute = ModalRoute.of(ctx)!;
          },
          onSettingsContext: (_) {},
        ),
      );
      await tester.pump();
      navSvc.paneRouteObserver.subscribe(routeAware, rootRoute);
      addTearDown(() => navSvc.paneRouteObserver.unsubscribe(routeAware));

      // Push a non-opaque (translucent) popup onto right pane:
      // chatPaneOpen becomes true, chatPaneCovered stays false, and paneRouteObserver ignores it!
      final translucentRoute = PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => const Text('Translucent'),
      );
      unawaited(Get.keys[2]!.currentState!.push(translucentRoute));
      await tester.pumpAndSettle();
      expect(navSvc.chatPaneOpen.value, isTrue);
      expect(navSvc.chatPaneCovered.value, isFalse);
      expect(routeAware.pushedNext, 0);

      // Replace translucent route with an opaque route -> PaneObserver.didReplace updates chatPaneCovered to true
      unawaited(
        Get.keys[2]!.currentState!.pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const _PageA()),
        ),
      );
      await tester.pumpAndSettle();
      expect(navSvc.chatPaneOpen.value, isTrue);
      expect(navSvc.chatPaneCovered.value, isTrue);

      // Pop opaque _PageA back to rootRoute -> paneRouteObserver notifies didPopNext (1)
      Get.keys[2]!.currentState!.pop();
      await tester.pumpAndSettle();
      expect(navSvc.chatPaneOpen.value, isFalse);
      expect(navSvc.chatPaneCovered.value, isFalse);
      expect(routeAware.poppedNext, 1);

      // Push & pop an opaque route directly -> paneRouteObserver notifies didPushNext (1) and didPopNext (2)
      unawaited(Get.keys[2]!.currentState!.push(MaterialPageRoute<void>(builder: (_) => const _PageB())));
      await tester.pumpAndSettle();
      expect(routeAware.pushedNext, 1);

      Get.keys[2]!.currentState!.pop();
      await tester.pumpAndSettle();
      expect(routeAware.poppedNext, 2);

      // Push again and verify PaneObserver.reset() clears tracked routes and schedules post-frame reset
      unawaited(Get.keys[2]!.currentState!.push(MaterialPageRoute<void>(builder: (_) => const _PageA())));
      await tester.pumpAndSettle();
      expect(navSvc.chatPaneOpen.value, isTrue);
      expect(navSvc.chatPaneCovered.value, isTrue);

      navSvc.chatPaneObserver.reset();
      // PaneObserver.reset() registers a postFrameCallback without scheduling a frame,
      // so explicitly schedule one here to flush the callback.
      tester.binding.scheduleFrame();
      await tester.pump();
      expect(navSvc.chatPaneObserver.routes, isEmpty);
      expect(navSvc.chatPaneOpen.value, isFalse);
      expect(navSvc.chatPaneCovered.value, isFalse);
    });

    test('edge cases with completely unmounted navigator keys do not throw', () {
      expect(navSvc.onChatList, isTrue);
      expect(() => navSvc.closeSections(), returnsNormally);
      expect(() => navSvc.openFindMy(), returnsNormally);
      expect(() => navSvc.back(), returnsNormally);
    });

    testWidgets('nested panes with onDidRemovePage bubble maybePop and keep initial page intact on back/pop', (
      tester,
    ) async {
      final removedPages = <Page<Object?>>[];
      late BuildContext rightRootCtx;
      BuildContext? pushedCtx;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1200, 800)),
          child: GetMaterialApp(
            navigatorKey: navSvc.key,
            navigatorObservers: [navSvc.sectionObserver],
            home: Scaffold(
              body: Row(
                children: [
                  Expanded(
                    child: Navigator(
                      key: Get.nestedKey(1),
                      onDidRemovePage: removedPages.add,
                      pages: const [MaterialPage<void>(name: 'initial', child: Text('LeftInitial'))],
                    ),
                  ),
                  Expanded(
                    child: Navigator(
                      key: Get.nestedKey(2),
                      observers: [navSvc.chatPaneObserver, navSvc.paneRouteObserver],
                      onDidRemovePage: removedPages.add,
                      pages: [
                        MaterialPage<void>(
                          name: 'initial',
                          child: Builder(
                            builder: (ctx) {
                              rightRootCtx = ctx;
                              return const Text('RightInitial');
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final rightNav = Get.keys[2]!.currentState!;
      expect(rightNav.canPop(), isFalse);
      expect(await rightNav.maybePop(), isFalse);
      expect(navSvc.back(), isFalse);
      // Duplicate/stray NavigationSvc.pop on the root page must not pop the initial page.
      navSvc.pop(rightRootCtx);
      await tester.pumpAndSettle();
      expect(find.text('RightInitial'), findsOneWidget);
      expect(removedPages, isEmpty);

      // Pushing a route and popping it returns cleanly to the initial page.
      unawaited(
        navSvc.push(
          rightRootCtx,
          Builder(
            builder: (ctx) {
              pushedCtx = ctx;
              return const Text('PushedPage');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PushedPage'), findsOneWidget);
      expect(navSvc.chatPaneOpen.value, isTrue);

      navSvc.pop(pushedCtx!);
      await tester.pumpAndSettle();
      expect(find.text('RightInitial'), findsOneWidget);
      expect(navSvc.chatPaneOpen.value, isFalse);

      // A second pop after returning to initial still preserves the initial page.
      navSvc.pop(rightRootCtx);
      await tester.pumpAndSettle();
      expect(find.text('RightInitial'), findsOneWidget);
      expect(removedPages, isEmpty);
    });
  });

  // ===========================================================================
  // PART 2: FilesystemService
  // ===========================================================================
  group('FilesystemService', () {
    late Directory tempRoot;
    late Directory appDocDir;
    late FilesystemService fsSvc;

    setUp(() async {
      await GetIt.I.reset();
      Get.reset();
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      tempRoot = await Directory.systemTemp.createTemp('bb_fs_test_');
      appDocDir = await Directory(p.join(tempRoot.path, 'app_doc')).create(recursive: true);

      fsSvc = FilesystemService()..appDocDir = appDocDir;
      GetIt.I.registerSingleton<FilesystemService>(fsSvc);
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      setCapabilitiesForTesting(null);
      Get.reset();
      await GetIt.I.reset();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('derives all named app-doc subdirectories and URL preview image paths', () {
      expect(fsSvc.appTempPath, p.join(appDocDir.path, 'temp'));
      expect(fsSvc.appTemp.path, fsSvc.appTempPath);
      expect(fsSvc.attachmentsPath, p.join(appDocDir.path, 'attachments'));
      expect(fsSvc.avatarsPath, p.join(appDocDir.path, 'avatars'));
      expect(fsSvc.messagesPath, p.join(appDocDir.path, 'messages'));
      expect(fsSvc.fontPath, p.join(appDocDir.path, 'font'));
      expect(fsSvc.soundsPath, p.join(appDocDir.path, 'sounds'));
      expect(fsSvc.logsPath, p.join(appDocDir.path, 'logs'));
      expect(fsSvc.contactAvatarsPath, p.join(appDocDir.path, 'contact_avatars'));
      expect(fsSvc.customBackgroundsPath, p.join(appDocDir.path, 'custom_backgrounds'));
      expect(fsSvc.urlPreviewsPath, p.join(appDocDir.path, 'url_previews'));
      expect(fsSvc.stickerLibraryPath, p.join(appDocDir.path, 'stickers'));
      expect(fsSvc.genmojiLibraryPath, p.join(appDocDir.path, 'genmoji'));
      expect(fsSvc.urlPreviewImagePath('abc123'), p.join(appDocDir.path, 'url_previews', 'abc123'));
    });

    test('sanitizeGuid strips path traversal and special characters, and chatAvatarPath stays inside avatarsPath', () {
      expect(FilesystemService.sanitizeGuid('iMessage;-;+15551234567'), 'iMessage15551234567');
      expect(FilesystemService.sanitizeGuid('../../etc/passwd'), 'etcpasswd');
      expect(FilesystemService.sanitizeGuid('chat\\..\\secret/file?a=1'), 'chatsecretfilea1');
      expect(FilesystemService.sanitizeGuid(''), '');
      expect(FilesystemService.sanitizeGuid('!@#\$%^&*()-_=+./\\'), '');

      final avatarPath = fsSvc.chatAvatarPath('iMessage;+;chat_123/../../evil');
      expect(avatarPath, p.join(fsSvc.avatarsPath, 'iMessagechat123evil', 'avatar.jpg'));
      expect(p.isWithin(fsSvc.avatarsPath, avatarPath), isTrue);
    });

    test('saveUrlPreviewImage writes SHA-256 content-addressed file, deduplicates writes, and throws on web', () async {
      final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
      final expectedHash = sha256.convert(bytes).toString();

      final hash1 = await fsSvc.saveUrlPreviewImage(bytes);
      expect(hash1, expectedHash);

      final savedFile = File(fsSvc.urlPreviewImagePath(hash1));
      expect(await savedFile.exists(), isTrue);
      expect(await savedFile.readAsBytes(), bytes);

      // Re-saving identical bytes returns same hash without failing
      final hash2 = await fsSvc.saveUrlPreviewImage(bytes);
      expect(hash2, expectedHash);

      // On web without local filesystem, throws
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await expectLater(() => fsSvc.saveUrlPreviewImage(bytes), throwsA(isA<String>()));
    });

    test('getExistingChatBackgroundPath (sync & async) selects newest background* file, ignores non-matching files & dirs, and returns null on web', () async {
      const chatGuid = 'iMessage;-;+15551234567';
      final sanitized = FilesystemService.sanitizeGuid(chatGuid);

      // Missing directory -> null
      expect(fsSvc.getExistingChatBackgroundPath(chatGuid), isNull);
      expect(await fsSvc.getExistingChatBackgroundPathAsync(chatGuid), isNull);

      final bgDir = await Directory(p.join(fsSvc.customBackgroundsPath, sanitized)).create(recursive: true);

      // Non-matching file and a subdirectory starting with 'background' should be ignored
      await File(p.join(bgDir.path, 'other.jpg')).writeAsBytes([1]);
      await Directory(p.join(bgDir.path, 'background_nested')).create();
      expect(fsSvc.getExistingChatBackgroundPath(chatGuid), isNull);
      expect(await fsSvc.getExistingChatBackgroundPathAsync(chatGuid), isNull);

      // Create two background* files with distinct modification timestamps
      final older = await File(p.join(bgDir.path, 'background_1.png')).writeAsBytes([1, 2]);
      await older.setLastModified(DateTime.utc(2026, 1, 1, 10, 0));
      final newer = await File(p.join(bgDir.path, 'background_2.jpg')).writeAsBytes([3, 4]);
      await newer.setLastModified(DateTime.utc(2026, 1, 2, 10, 0));

      expect(fsSvc.getExistingChatBackgroundPath(chatGuid), newer.path);
      expect(await fsSvc.getExistingChatBackgroundPathAsync(chatGuid), newer.path);

      // Web returns null even if files exist on disk
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(fsSvc.getExistingChatBackgroundPath(chatGuid), isNull);
      expect(await fsSvc.getExistingChatBackgroundPathAsync(chatGuid), isNull);
    });

    test('toDisplayPath strips Android storage root only on Android, and movedSnapPath rewrites snap revision paths', () {
      const androidPath = '/storage/emulated/0/Download/photo.jpg';

      setCapabilitiesForTesting(PlatformCapabilities.android());
      expect(fsSvc.toDisplayPath(androidPath), 'Download/photo.jpg');

      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      expect(fsSvc.toDisplayPath(androidPath), androidPath);

      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(fsSvc.toDisplayPath(androidPath), androidPath);

      // Snap revision path rewriting (numeric and x-prefixed local revisions)
      expect(
        fsSvc.movedSnapPath('/home/alice/snap/bluebubbles/42/.local/share/bluebubbles/attachments/pic.png'),
        '${appDocDir.path}/attachments/pic.png',
      );
      expect(
        fsSvc.movedSnapPath('/home/alice/snap/bluebubbles/x3/.local/share/bluebubbles/avatars/a.jpg'),
        '${appDocDir.path}/avatars/a.jpg',
      );
      expect(fsSvc.movedSnapPath('/var/tmp/unrelated/file.txt'), '/var/tmp/unrelated/file.txt');
    });

    test('uriToFilename handles null URI, MIME suffixes (+xml), full paths, slugification, and missing extension', () {
      expect(fsSvc.uriToFilename(null, 'image/png'), 'unknown.png');
      expect(fsSvc.uriToFilename(null, 'image/svg+xml'), 'unknown.svg');
      expect(fsSvc.uriToFilename(null, null), 'unknown');

      expect(fsSvc.uriToFilename('content://media/external/My Vacation Photo!.JPG', 'image/jpeg'), 'my_vacation_photo.JPG');
      expect(fsSvc.uriToFilename('https://example.com/files/Quarterly Report', 'application/pdf'), 'quarterly_report.pdf');
      expect(fsSvc.uriToFilename('plain name', null), 'plain_name');
    });

    test('deleteCacheDirectories removes cache dirs while preserving logs/font/sounds/temp, and clears MediaStore namespaces resiliently', () async {
      final fakeMediaStore = _FakeMediaStore()..throwOnClear.add(MediaCacheNamespace.chatAvatars);
      GetIt.I.registerSingleton<MediaStore>(fakeMediaStore);

      // Create all cache directories and preserved directories with sentinel files
      final cacheDirs = [
        fsSvc.attachmentsPath,
        fsSvc.avatarsPath,
        fsSvc.customBackgroundsPath,
        fsSvc.messagesPath,
        fsSvc.urlPreviewsPath,
        fsSvc.contactAvatarsPath,
        fsSvc.stickerLibraryPath,
        fsSvc.genmojiLibraryPath,
      ];
      final preservedDirs = [
        fsSvc.logsPath,
        fsSvc.fontPath,
        fsSvc.soundsPath,
        fsSvc.appTempPath,
      ];

      for (final dirPath in [...cacheDirs, ...preservedDirs]) {
        await Directory(dirPath).create(recursive: true);
        await File(p.join(dirPath, 'sentinel.dat')).writeAsBytes([1, 2, 3]);
      }

      await fsSvc.deleteCacheDirectories();

      // All 5 MediaStore cache namespaces attempted despite one throwing; fonts NOT cleared
      expect(
        fakeMediaStore.clearedNamespaces,
        [
          MediaCacheNamespace.contactAvatars,
          MediaCacheNamespace.chatAvatars,
          MediaCacheNamespace.contactCards,
          MediaCacheNamespace.urlPreviews,
          MediaCacheNamespace.stickers,
        ],
      );

      for (final dirPath in cacheDirs) {
        expect(Directory(dirPath).existsSync(), isFalse, reason: '$dirPath should be deleted');
      }
      for (final dirPath in preservedDirs) {
        expect(File(p.join(dirPath, 'sentinel.dat')).existsSync(), isTrue, reason: '$dirPath must be preserved');
      }

      // On web, skips local filesystem deletion while still clearing MediaStore namespaces
      fakeMediaStore.clearedNamespaces.clear();
      await Directory(fsSvc.attachmentsPath).create(recursive: true);
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await fsSvc.deleteCacheDirectories();
      expect(fakeMediaStore.clearedNamespaces, hasLength(5));
      expect(Directory(fsSvc.attachmentsPath).existsSync(), isTrue);
    });

    test('downloadsDirectory and saveToDownloads handle web rejection, Android MethodChannel, and Android fallback', () async {
      final srcFile = await File(p.join(tempRoot.path, 'doc.pdf')).writeAsBytes([10, 20, 30]);

      // Web rejects downloads folder operations
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await expectLater(() => fsSvc.downloadsDirectory, throwsA(isA<String>()));
      await expectLater(() => fsSvc.saveToDownloads(srcFile), throwsA(isA<String>()));

      // Android returns androidDownloadsPath and delegates saveToDownloads to MethodChannelSvc
      setCapabilitiesForTesting(PlatformCapabilities.android());
      expect(await fsSvc.downloadsDirectory, FilesystemService.androidDownloadsPath);

      final fakeMc = _FakeMethodChannelService();
      GetIt.I.registerSingleton<MethodChannelService>(fakeMc);

      final savedName = await fsSvc.saveToDownloads(srcFile, mimeType: 'application/pdf');
      expect(savedName, 'doc.pdf');
      expect(fakeMc.calls, hasLength(1));
      expect(fakeMc.calls.single.method, 'save-file-to-downloads');
      expect(fakeMc.calls.single.args, {
        'filePath': srcFile.path,
        'fileName': 'doc.pdf',
        'mimeType': 'application/pdf',
      });
    });

    test('checkFont detects apple.ttf on native disk and via MediaStore on web', () async {
      // Missing on native disk -> stays false
      fsSvc.checkFont();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fsSvc.fontExistsOnDisk.value, isFalse);

      // Present on web MediaStore -> flips true (FontLoader.load is mocked/no-op in test binding)
      final fakeMediaStore = _FakeMediaStore()
        ..assets[(MediaCacheNamespace.fonts, 'apple.ttf')] = Uint8List.fromList([0, 1, 0, 0]);
      GetIt.I.registerSingleton<MediaStore>(fakeMediaStore);
      setCapabilitiesForTesting(PlatformCapabilities.web());

      fsSvc.checkFont();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fsSvc.fontExistsOnDisk.value, isTrue);

      // Also verify native disk path with a fresh FilesystemService instance
      final nativeFs = FilesystemService()..appDocDir = appDocDir;
      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      await Directory(nativeFs.fontPath).create(recursive: true);
      await File(p.join(nativeFs.fontPath, 'apple.ttf')).writeAsBytes([0, 1, 0, 0]);

      nativeFs.checkFont();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(nativeFs.fontExistsOnDisk.value, isTrue);
    });

    test('init(headless: true) initializes packageInfo cleanly on web without touching native path_provider', () async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      PackageInfo.setMockInitialValues(
        appName: 'BlueBubbles',
        packageName: 'com.bluebubbles.messaging',
        version: '2.1.6',
        buildNumber: '96',
        buildSignature: '',
      );

      final webFs = FilesystemService();
      await webFs.init(headless: true);
      expect(webFs.packageInfo.appName, 'BlueBubbles');
      expect(webFs.packageInfo.version, '2.1.6');
      expect(webFs.packageInfo.buildNumber, '96');
    });
  });
}
