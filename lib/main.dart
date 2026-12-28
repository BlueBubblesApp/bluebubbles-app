import 'dart:async';
import 'dart:ui';

import 'package:adaptive_theme/adaptive_theme.dart';
import 'package:bluebubbles/app/components/custom/custom_error_box.dart';
import 'package:bluebubbles/app/layouts/conversation_list/pages/conversation_list.dart';
import 'package:bluebubbles/app/layouts/setup/setup_view.dart';
import 'package:bluebubbles/app/layouts/startup/database_migration_screen.dart';
import 'package:bluebubbles/app/layouts/startup/failure_to_start.dart';
import 'package:bluebubbles/app/layouts/startup/splash_screen.dart';
import 'package:bluebubbles/app/wrappers/bb_scaffold.dart';
import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:bluebubbles/database/migration/objectbox_to_drift_migrator.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/main_platform_hooks.dart';
import 'package:bluebubbles/helpers/platform/web_browser_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' hide Priority;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/date_symbol_data_local.dart';

@pragma('vm:entry-point')
//ignore: prefer_void_to_null
Future<Null> main(List<String> arguments) async {
  await initApp(false, arguments);
}

@pragma('vm:entry-point')
// ignore: prefer_void_to_null
Future<Null> bubble() async {
  logNamePrefix = 'Bubble';
  await initApp(true, []);
}

//ignore: prefer_void_to_null
Future<Null> initApp(bool bubble, List<String> arguments) async {
  runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      /* ----- DESKTOP NATIVE SPLASH STATUS ----- */
      // Pushes startup status to the native splash; detached once it's dismissed.
      final detachSplashStatus = attachDesktopSplashStatus(bubble: bubble, arguments: arguments);

      await StartupTasks.initStartupServices(isBubble: bubble);

      // If an existing ObjectBox DB was detected on native, pause startup to let the user
      // either migrate their existing data into Drift or start fresh (resyncing from server).
      if (StartupTasks.pendingDatabaseMigration) {
        await showDesktopMigrationWindow(detachSplashStatus);

        final migrationCompleter = Completer<void>();
        runApp(
          MaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            darkTheme: ThemeData.dark(useMaterial3: true),
            themeMode: ThemeMode.system,
            home: DatabaseMigrationScreen(
              onMigrate: (onProgress) =>
                  ObjectBoxToDriftMigrator.migrate(appDocDirPath: FilesystemSvc.appDocDir.path, onProgress: onProgress),
              onMigrationComplete: (_) async {
                await PrefsSvc.database.setDriftMigrationComplete(true);
                StartupTasks.pendingDatabaseMigration = false;
                if (!migrationCompleter.isCompleted) migrationCompleter.complete();
              },
              onStartFresh: () async {
                await ObjectBoxToDriftMigrator.archiveLegacyStore(FilesystemSvc.appDocDir.path);
                await PrefsSvc.database.setDriftMigrationComplete(true);
                SettingsSvc.settings.finishedSetup.value = false;
                await SettingsSvc.settings.saveOneAsync('finishedSetup');
                StartupTasks.startFreshResyncOnly = true;
                StartupTasks.pendingDatabaseMigration = false;
                if (!migrationCompleter.isCompleted) migrationCompleter.complete();
              },
            ),
          ),
        );
        await migrationCompleter.future;
        await StartupTasks.completeStartupAfterMigration(isBubble: bubble);
      }

      /* ----- RANDOM STUFF INITIALIZATION ----- */
      initNativeHttpOverrides();
      dynamic exception;
      StackTrace? stacktrace;

      FlutterError.onError = (details) {
        Logger.error("Rendering Error: ${details.exceptionAsString()}", error: details.exception, trace: details.stack);
      };

      try {
        // Once all the services are initialized, we need to perform some
        // startup tasks to ensure that the app has the information it needs.
        StartupTasks.onStartup()
            .then((_) {
              Logger.info("Startup tasks completed");
            })
            .catchError((e, s) {
              Logger.error("Failed to complete startup tasks!", error: e, trace: s);
            });

        /* ----- DATE FORMATTING INITIALIZATION ----- */
        Future.microtask(() => initializeDateFormatting());

        /* ----- MEDIAKIT INITIALIZATION ----- */
        initNativeMediaKit();

        /* ----- SPLASH SCREEN INITIALIZATION ----- */
        if (!SettingsSvc.settings.finishedSetup.value && !kIsWeb && !kIsDesktop) {
          runApp(
            MaterialApp(
              home: const SplashScreen(shouldNavigate: false),
              theme: ThemeData(
                colorScheme: ColorScheme.fromSwatch(
                  backgroundColor: PlatformDispatcher.instance.platformBrightness == Brightness.dark
                      ? Colors.black
                      : Colors.white,
                ),
              ),
            ),
          );
        }

        /* ----- TIME ZONE INITIALIZATION ----- */
        if (!kIsWeb) {
          await initNativeTimeZone();
        }

        /* ----- ANDROID SPECIFIC INITIALIZATION ----- */
        if (!kIsWeb && !kIsDesktop) {
          initMobileMlKit();
        }

        /* ----- DESKTOP SPECIFIC INITIALIZATION ----- */
        if (kIsDesktop) {
          await initDesktopWindowAndServices(arguments: arguments, detachSplashStatus: detachSplashStatus);
        }

        /* ----- EMOJI FONT INITIALIZATION ----- */
        Future.microtask(() => FilesystemSvc.checkFont());
      } catch (e, s) {
        print(s.toString());
        Logger.error("Failure during app initialization!", error: e, trace: s);
        exception = e;
        stacktrace = s;
      }

      if (exception == null) {
        /* ----- THEME INITIALIZATION ----- */
        ThemeData light = ThemeSvc.getLightTheme().data;
        ThemeData dark = ThemeSvc.getDarkTheme().data;

        final pair = ThemeSvc.getStructsFromData(light, dark);
        light = pair.light;
        dark = pair.dark;

        runApp(
          MaterialApp(
            onNavigationNotification: (_) => true,
            home: Main(lightTheme: light, darkTheme: dark, savedThemeMode: await AdaptiveTheme.getThemeMode()),
          ),
        );
      } else {
        runApp(FailureToStart(e: exception, s: stacktrace));
        throw Exception("$exception $stacktrace");
      }
    },
    (dynamic error, StackTrace stackTrace) {
      print("Failure during app initialization: $error");
      print(stackTrace);
      Logger.error("Unhandled Exception", trace: stackTrace, error: error);
    },
  );
}

class Main extends StatelessWidget {
  final ThemeData darkTheme;
  final ThemeData lightTheme;
  final AdaptiveThemeMode? savedThemeMode;

  const Main({super.key, required this.lightTheme, required this.darkTheme, this.savedThemeMode});

  Widget _withBackAction(BuildContext context, Widget? navigator) =>
      Actions(actions: {GoBackIntent: GoBackAction(context)}, child: navigator ?? Container());

  @override
  Widget build(BuildContext context) {
    return AdaptiveTheme(
      light: lightTheme.copyWith(
        textSelectionTheme: TextSelectionThemeData(selectionColor: lightTheme.colorScheme.primary),
      ),
      dark: darkTheme.copyWith(
        textSelectionTheme: TextSelectionThemeData(selectionColor: darkTheme.colorScheme.primary),
      ),
      initial: savedThemeMode ?? AdaptiveThemeMode.system,
      builder: (theme, darkTheme) => GetMaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'BlueBubbles',
        theme: theme.withEmojiFallback.copyWith(
          appBarTheme: theme.appBarTheme.copyWith(elevation: 0.0),
          dialogTheme: DialogThemeData(
            barrierColor: theme.colorScheme.shadow.withValues(alpha: 0.6),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
        darkTheme: darkTheme.withEmojiFallback.copyWith(
          appBarTheme: darkTheme.appBarTheme.copyWith(elevation: 0.0),
          dialogTheme: DialogThemeData(
            barrierColor: darkTheme.colorScheme.shadow.withValues(alpha: 0.6),
            backgroundColor: darkTheme.colorScheme.surfaceContainerHighest,
          ),
        ),
        navigatorKey: NavigationSvc.key,
        navigatorObservers: [NavigationSvc.sectionObserver],
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          // Specifically for GNU/Linux & Android-x86 family, where touch isn't interpreted as a drag device by Flutter apparently.
          dragDevices: Capabilities.isLinux || Capabilities.isAndroid ? PointerDeviceKind.values.toSet() : null,
          // Prevent scrolling with multiple fingers accelerating the scrolling
          multitouchDragStrategy: MultitouchDragStrategy.latestPointer,
        ),
        home: const Home(),
        shortcuts: {
          LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.comma): const OpenSettingsIntent(),
          LogicalKeySet(LogicalKeyboardKey.alt, LogicalKeyboardKey.keyN): const OpenNewChatCreatorIntent(),
          if (kIsDesktop)
            LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyN): const OpenNewChatCreatorIntent(),
          LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyF): const OpenSearchIntent(),
          LogicalKeySet(LogicalKeyboardKey.alt, LogicalKeyboardKey.keyR): const ReplyRecentIntent(),
          if (kIsDesktop) LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyR): const ReplyRecentIntent(),
          LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.arrowDown): const OpenNextChatIntent(),
          if (kIsDesktop) LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.tab): const OpenNextChatIntent(),
          LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.arrowUp): const OpenPreviousChatIntent(),
          if (kIsDesktop)
            LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.shift, LogicalKeyboardKey.tab):
                const OpenPreviousChatIntent(),
          LogicalKeySet(LogicalKeyboardKey.escape): const GoBackIntent(),
        },
        // A route only reports its own pop state, so a pushed page could tell Android nothing handles back and the
        // gesture left the app. Back always goes through Flutter instead, which still exits when nothing can pop.
        // Above the navigator so back reaches pages pushed over Home; GetMaterialApp ignores its actions parameter
        builder: (context, navigator) => NotificationListener<NavigationNotification>(
          onNotification: (notification) {
            if (notification.canHandlePop) return false;
            const NavigationNotification(canHandlePop: true).dispatch(context);
            return true;
          },
          child: SafeArea(
            top: false,
            bottom: false,
            child: buildSecureAppWrapper(context: context, child: _withBackAction(context, navigator)),
          ),
        ),
        defaultTransition: Transition.cupertino,
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  bool serverCompatible = true;
  bool fullyLoaded = false;

  @override
  void initState() {
    super.initState();

    // Bind the lifecycle events
    WidgetsBinding.instance.addObserver(this);

    /* ----- APP REFRESH LISTENER INITIALIZATION ----- */
    EventDispatcherSvc.stream.listen((event) {
      if (event.type == 'refresh-all') {
        setState(() {});
      }
    });

    SchedulerBinding.instance.addPostFrameCallback((_) async {
      StartupTasks.uiReady.complete();

      if (!LifecycleSvc.isBubble && !kIsWeb && !kIsDesktop) {
        LifecycleSvc.createFakePort();
      }

      ErrorWidget.builder = (FlutterErrorDetails error) {
        Logger.error("An unexpected error occurred when rendering.", error: error.exception, trace: error.stack);
        return CustomErrorWidget("An unexpected error occurred when rendering.");
      };
      /* ----- SERVER VERSION CHECK ----- */
      if (kIsWeb && SettingsSvc.settings.finishedSetup.value) {
        final serverDetails = SettingsSvc.getServerDetails();
        if (!serverDetails.minimumWebSupportedVersion) {
          setState(() {
            serverCompatible = false;
          });
        }

        /* ----- CTRL-F OVERRIDE ----- */
        registerWebFindShortcutBlocker();
      }

      if (kIsDesktop) {
        await initDesktopPostFrameServices(getContext: () => context, isMounted: () => mounted);
      }

      if (!SettingsSvc.settings.finishedSetup.value) {
        setState(() {
          fullyLoaded = true;
        });
      } else {
        requestAndroidNotificationPermissionIfNeeded();
      }
    });
  }

  @override
  void dispose() {
    // Clean up observer when app is fully closed
    WidgetsBinding.instance.removeObserver(this);
    disposeDesktopWindowListener();
    super.dispose();
  }

  /// Just in case the theme doesn't change automatically
  /// Workaround for adaptive_theme issue #32
  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (AdaptiveTheme.maybeOf(context)?.mode == AdaptiveThemeMode.system) {
      if (AdaptiveTheme.maybeOf(context)?.brightness == Brightness.light) {
        AdaptiveTheme.maybeOf(context)?.setLight();
      } else {
        AdaptiveTheme.maybeOf(context)?.setDark();
      }
      AdaptiveTheme.maybeOf(context)?.setSystem();

      EventDispatcherSvc.emit("theme-update", null);
    }
  }

  /// Render
  @override
  Widget build(BuildContext context) {
    // Not in the Obx: tracking it swaps in the chat list before setup's last page offers a backup restore
    final finishedSetup = SettingsSvc.settings.finishedSetup.value;
    return Actions(
      actions: {
        OpenSettingsIntent: OpenSettingsAction(context),
        OpenNewChatCreatorIntent: OpenNewChatCreatorAction(context),
        OpenSearchIntent: OpenSearchAction(context),
        OpenNextChatIntent: OpenNextChatAction(context),
        OpenPreviousChatIntent: OpenPreviousChatAction(context),
        GoBackIntent: GoBackAction(context),
      },
      child: Obx(
        () => BBScaffold(
          backgroundColor: context.theme.colorScheme.surface.themeOpacity(context),
          resizeToAvoidBottomInset: !finishedSetup,
          safeAreaBottom: finishedSetup ? false : null,
          body: Builder(
            builder: (BuildContext context) {
              if (SettingsSvc.settings.finishedSetup.value) {
                if (!serverCompatible && kIsWeb) {
                  return const FailureToStart(
                    otherTitle: "Server version too low, please upgrade!",
                    e: "Required Server Version: v0.2.0",
                  );
                }
                return ConversationList(showArchivedChats: false, showUnknownSenders: false);
              } else if (StartupTasks.startFreshResyncOnly) {
                return const PopScope(canPop: false, child: TitleBarWrapper(child: SetupView(resyncOnly: true)));
              } else {
                return PopScope(
                  canPop: false,
                  child: TitleBarWrapper(
                    child: kIsWeb || kIsDesktop ? const SetupView() : SplashScreen(shouldNavigate: fullyLoaded),
                  ),
                );
              }
            },
          ),
        ),
      ),
    );
  }
}
