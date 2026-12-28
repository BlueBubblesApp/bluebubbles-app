import 'dart:async';
import 'dart:io';

import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/migration/objectbox_to_drift_migrator.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/backend/interfaces/prefs_interface.dart';
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:bluebubbles/services/backend/notifications/desktop_notification.dart';
import 'package:flutter/services.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:app_install_date/app_install_date.dart';
import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';

class StartupTasks {
  static final Completer<void> uiReady = Completer<void>();

  /// True when a legacy ObjectBox database was detected on native startup and
  /// the user has not yet chosen "Migrate My Data" or "Start Fresh".
  static bool pendingDatabaseMigration = false;

  /// True when the user chose "Start Fresh" from [DatabaseMigrationScreen],
  /// routing directly into `SetupView(resyncOnly: true)` while keeping settings.
  static bool startFreshResyncOnly = false;

  /// User-facing description of the current startup phase, surfaced by the
  /// desktop splash screen while services initialize. Updated by
  /// [initStartupServices] (main isolate only — isolate init paths don't drive UI).
  static final ValueNotifier<String> status = ValueNotifier<String>("Starting...");

  static Future<void> waitForUI() async {
    await uiReady.future;
  }

  /// Completion of the current determinate step (0..1), or -1 when there isn't
  /// one — the splash shows its indeterminate spinner instead.
  static final ValueNotifier<double> progress = ValueNotifier<double>(-1);

  static Future<void> setSplashStatus(String value) async {
    status.value = value;
    if (kIsDesktop) await Future.delayed(Duration.zero);
  }

  /// Drives the splash progress bar. The yield matters as much as the value:
  /// the platform thread can't deliver either to the native splash while a long
  /// synchronous step is hogging the isolate, so callers must reach this between
  /// chunks of work rather than around the whole of it.
  static Future<void> setSplashProgress(double value) async {
    progress.value = value;
    if (kIsDesktop) await Future.delayed(Duration.zero);
  }

  /// Narrates a startup step to both the log and the desktop splash, which
  /// shows the last few as a scrolling list.
  ///
  /// Reserved for the handful of phases that are slow enough to be worth
  /// showing and mean something to the user — everything else is a plain
  /// [Logger.info], since a wall of steps flying by tells them nothing. These
  /// strings are user-facing, so they describe the step in plain language
  /// rather than naming the service behind it. Pass [log] when the internals are
  /// worth having in the log file under a more precise name.
  static Future<void> _step(String value, {String? log}) async {
    Logger.info(log ?? value);
    await setSplashStatus(value);
  }

  static Completer<void> _preRegisterInteropServices({
    required bool headless,
    required bool isBubble,
    BinaryMessenger? binaryMessenger,
  }) {
    final interopReady = Completer<void>();
    Logger.info("Pre-registering LifecycleService, NotificationsService, and MethodChannelService...");

    GetIt.I.registerSingletonAsync<LifecycleService>(() async {
      await interopReady.future;
      final lifecycleService = LifecycleService();
      await lifecycleService.init(headless: headless, isBubble: isBubble);
      return lifecycleService;
    });
    GetIt.I.registerSingletonAsync<NotificationsService>(() async {
      await interopReady.future;
      final notificationsService = NotificationsService();
      await notificationsService.init(headless: headless);
      return notificationsService;
    });
    GetIt.I.registerSingletonAsync<MethodChannelService>(() async {
      await interopReady.future;
      final channelService = MethodChannelService();
      await channelService.init(headless: headless, isBubble: isBubble, binaryMessenger: binaryMessenger);
      return channelService;
    });

    return interopReady;
  }

  static Future<void> _initCoreServices({required bool headless}) async {
    // These run before the logger exists, so they narrate via debugPrint rather
    // than going through _step. They're fast, so only the last one reaches the
    // splash.
    debugPrint("Registering FilesystemService...");
    GetIt.I.registerSingletonAsync<FilesystemService>(() async {
      final fsService = FilesystemService();
      await fsService.init(headless: headless);
      return fsService;
    });
    await GetIt.I.isReady<FilesystemService>();
    debugPrint("FilesystemService ready");

    if (!GetIt.I.isRegistered<MediaStore>()) {
      GetIt.I.registerSingleton<MediaStore>(createPlatformMediaStore());
    }

    debugPrint("Registering SharedPreferencesService...");
    GetIt.I.registerSingletonAsync<SharedPreferencesService>(() async {
      final prefsService = SharedPreferencesService();
      await prefsService.init();
      return prefsService;
    });
    await GetIt.I.isReady<SharedPreferencesService>();
    debugPrint("SharedPreferencesService ready");

    debugPrint("Registering SettingsService...");
    await setSplashStatus("Loading settings...");
    GetIt.I.registerSingletonAsync<SettingsService>(() async {
      final settingsService = SettingsService();
      await settingsService.init(headless: headless);
      return settingsService;
    });
    await GetIt.I.isReady<SettingsService>();
    debugPrint("SettingsService ready");

    debugPrint("Registering BaseLogger...");
    GetIt.I.registerSingletonAsync<BaseLogger>(() async {
      final logService = BaseLogger();
      await logService.init();
      return logService;
    });
    await GetIt.I.isReady<BaseLogger>();
    Logger.info("BaseLogger ready - switching to Logger for remaining logs");
  }

  static Future<void> _initContactHandleChats({required bool headless}) async {
    Logger.info("Registering ContactServiceV2...");
    GetIt.I.registerSingletonAsync<ContactServiceV2>(() async {
      final contactServiceV2 = ContactServiceV2();
      await contactServiceV2.init(headless: headless);
      return contactServiceV2;
    });
    await GetIt.I.isReady<ContactServiceV2>();
    Logger.info("ContactServiceV2 ready");

    Logger.info("Registering HandleService...");
    GetIt.I.registerSingleton<HandleService>(HandleService());
    HandleSvc.init();

    Logger.info("Registering ChatsService...");
    GetIt.I.registerSingleton<ChatsService>(ChatsService());
    await ChatsSvc.init(headless: headless);
    Logger.info("ChatsService ready");
  }

  static Future<void> _initHttpService() async {
    Logger.info("Registering HttpService...");
    GetIt.I.registerSingleton<HttpService>(HttpService());
    await HttpSvc.init();
  }

  static Future<void> _waitForInterop({
    bool lifecycle = false,
    bool notifications = false,
    bool methodChannel = false,
  }) async {
    if (lifecycle) {
      Logger.info("Waiting for LifecycleService...");
      await GetIt.I.isReady<LifecycleService>();
    }
    if (notifications) {
      Logger.info("Waiting for NotificationsService...");
      await GetIt.I.isReady<NotificationsService>();
      Logger.info("NotificationsService ready");
    }
    if (methodChannel) {
      Logger.info("Waiting for MethodChannelService...");
      await GetIt.I.isReady<MethodChannelService>();
      Logger.info("MethodChannelService ready");
    }
  }

  static Future<void> initStartupServices({bool isBubble = false}) async {
    debugPrint("Initializing startup services...");
    await _initCoreServices(headless: false);

    // Check for legacy ObjectBox store before opening Drift (which would create bluebubbles.sqlite).
    if (!kIsWeb && !isBubble) {
      final needsMigration = await ObjectBoxToDriftMigrator.needsMigration(
        FilesystemSvc.appDocDir.path,
        driftMigrationMarkedComplete: PrefsSvc.database.getDriftMigrationComplete(),
      );
      if (needsMigration) {
        Logger.info("Legacy ObjectBox store detected — deferring startup for migration prompt.");
        pendingDatabaseMigration = true;
        return;
      }
    }

    await completeStartupAfterMigration(isBubble: isBubble);
  }

  /// Completes normal service startup after either confirming no ObjectBox migration
  /// is needed, migrating into Drift, or choosing "Start Fresh".
  static Future<void> completeStartupAfterMigration({bool isBubble = false}) async {
    final startupInteropReady = _preRegisterInteropServices(
      headless: false,
      isBubble: isBubble,
    );

    // The next thing we need to do is initialize the database.
    // If the database is not initialized, we cannot do anything.
    await _step("Opening database...");
    await Database.init();
    if (!PrefsSvc.database.getDriftMigrationComplete()) {
      await PrefsSvc.database.setDriftMigrationComplete(true);
    }
    Logger.info("Database initialized");
    startupInteropReady.complete();

    // Register the global isolate
    Logger.info("Registering isolates...");
    GetIt.I.registerSingleton<GlobalIsolate>(GlobalIsolate());
    NetworkTasks.registerIsolate(GetIt.I<GlobalIsolate>());
    GetIt.I.registerSingleton<IncrementalSyncIsolate>(IncrementalSyncIsolate());
    NetworkTasks.registerIsolate(GetIt.I<IncrementalSyncIsolate>());
    PrefsInterface.listenForIsolateSettings(GetIt.I<GlobalIsolate>());
    PrefsInterface.listenForIsolateSettings(GetIt.I<IncrementalSyncIsolate>());

    // Load FCM data into settings from the database
    // We only need to do this for the main startup
    Logger.info("Loading FCM data...");
    await SettingsSvc.loadFcmDataFromDatabase();

    Logger.info("Initializing HttpService...");
    await _initHttpService();
    Logger.info("Waiting on LifecycleService...");
    await _waitForInterop(lifecycle: true);

    Logger.info("Registering IncomingMessageHandler...");
    GetIt.I.registerSingleton<IncomingMessageHandler>(
      IncomingMessageHandler(),
      dispose: (svc) => svc.dispose(),
    );

    // We then have to initialize all the services that the app will use.
    // Order matters here as some services may rely on others. For instance,
    // The MethodChannel service needs the database to be initialized to handle events.
    // The Lifecycle service needs the MethodChannel service to be initialized to send events.

    Logger.info("Waiting on MethodChannelService...");
    await _waitForInterop(methodChannel: true);

    Logger.info("Registering CloudMessagingService...");
    GetIt.I.registerSingleton<CloudMessagingService>(CloudMessagingService());

    Logger.info("Registering ContactServiceV2...");
    GetIt.I.registerSingletonAsync<ContactServiceV2>(() async {
      final contactServiceV2 = ContactServiceV2();
      await contactServiceV2.init();
      return contactServiceV2;
    });

    Logger.info("Registering IntentsService, SyncService, ThemesService, and AppUpdateService...");
    GetIt.I.registerSingleton<IntentsService>(IntentsService());
    GetIt.I.registerSingleton<SyncService>(SyncService());
    GetIt.I.registerSingleton<ThemesService>(ThemesService());
    GetIt.I.registerSingleton<AppUpdateService>(AppUpdateService());

    Logger.info("Registering CacheService...");
    GetIt.I.registerSingleton<CacheService>(
      CacheService()
        ..registerAll(defaultAppCaches())
        ..loadFromSettings(),
    );

    // Parallelize independent services for faster startup
    await _step("Loading themes and contacts...", log: "Waiting for parallel services...");
    await Future.wait([
      ThemeSvc.init(),
      IntentsSvc.init(),
      GetIt.I.isReady<ContactServiceV2>(),
    ]);
    Logger.info("All parallel services ready");

    Logger.info("Registering NavigatorService...");
    GetIt.I.registerSingleton<NavigatorService>(NavigatorService());

    // Do not init here. We will init after authentication
    Logger.info("Registering HandleService...");
    GetIt.I.registerSingleton<HandleService>(HandleService());
    HandleSvc.init();

    await _step("Loading chats...");
    GetIt.I.registerSingleton<ChatsService>(ChatsService());
    GetIt.I.registerSingleton<TypingIndicatorService>(TypingIndicatorService());
    GetIt.I.registerSingleton<NameAndPhotoSharingService>(NameAndPhotoSharingService());
    // Lazy: read nothing from disk until a picker first opens the Genmoji or sticker library.
    GetIt.I.registerLazySingleton<GenmojiLibraryService>(GenmojiLibraryService.new);
    GetIt.I.registerLazySingleton<StickerLibraryService>(StickerLibraryService.new);
    GetIt.I.registerSingleton<SocketService>(SocketService());
    Logger.info("Waiting on NotificationsService...");
    await _waitForInterop(notifications: true);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());
    GetIt.I.registerSingleton<SubscriptionService>(SubscriptionService()..init());
    if (!kIsWeb && !kIsDesktop && !isBubble) unawaited(OpenPigeon.init());

    Logger.info("Registering CustomGroupsService...");
    GetIt.I.registerSingleton<CustomGroupsService>(CustomGroupsService());
    await CustomGroupsSvc.init();

    Logger.info("Registering OutgoingMessageHandler...");
    GetIt.I.registerSingleton<OutgoingMessageHandler>(
      OutgoingMessageHandler(),
      dispose: (svc) => svc.dispose(),
    );

    await setSplashStatus("Finishing up...");
    Logger.info(
        "Startup services initialization complete! Running localhost detection then starting incremental sync...");

    // Release any notification click that started the app. Deferred to the first frame
    // because opening the chat needs a widget tree, which doesn't exist yet here.
    if (kIsDesktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) => DesktopNotifications.markReady());
    }

    // Nothing network-related should run before setup — no server is configured yet.
    // Don't use the global isolate on startup as it'll likely cause a crash
    // if there is no network connection. The cause is not 100% known, but it likely
    // has to do with processing pressure, stale ports, or port binding exhaustion.
    if (SettingsSvc.settings.finishedSetup.value) {
      unawaited(NetworkTasks.detectLocalhost().then((_) async {
        // One-time: relink messages that a link preview save left without a chat (Desktop 2.1.4/2.1.5 only)
        if (kIsDesktop) {
          await _repairChatlessMessages().catchError((e, s) {
            Logger.warn("Failed to repair chatless messages!", error: e, trace: s);
          });
        }
        await SyncSvc.startIncrementalSync();
        // After sync, which would otherwise wait out a request per backfilled message
        await ServerV2Migrations.runOnce().catchError((e, s) {
          Logger.warn("Failed to run v2 server migrations!", error: e, trace: s);
        });
      }));
    }
  }

  static Future<void> initGlobalIsolateServices(
    RootIsolateToken? rootIsolateToken, {
    Object? driftIsolateConnectPort,
  }) async {
    debugPrint("Initializing isolate services...");

    BinaryMessenger? messenger;
    if (rootIsolateToken != null) {
      debugPrint("Initializing Background Isolate Binary Messenger");
      BackgroundIsolateBinaryMessenger.ensureInitialized(rootIsolateToken);
      messenger = BackgroundIsolateBinaryMessenger.instance;
    }

    await _initCoreServices(headless: true);

    final globalInteropReady = _preRegisterInteropServices(
      headless: true,
      isBubble: false,
      binaryMessenger: messenger,
    );

    Logger.info("Initializing database...");
    await Database.init(driftIsolateConnectPort: driftIsolateConnectPort);
    Logger.info("Database initialized");
    globalInteropReady.complete();

    await _initContactHandleChats(headless: true);
    await _initHttpService();
    await _waitForInterop(methodChannel: true);

    Logger.info("Global isolate services initialization complete");
  }

  /// Initialize only the services required for sync operations (lighter than full global isolate)
  static Future<void> initSyncIsolateServices(
    RootIsolateToken? rootIsolateToken, {
    Object? driftIsolateConnectPort,
  }) async {
    debugPrint("Initializing sync isolate services...");

    BinaryMessenger? messenger;
    if (rootIsolateToken != null) {
      debugPrint("Initializing Background Isolate Binary Messenger");
      BackgroundIsolateBinaryMessenger.ensureInitialized(rootIsolateToken);
      messenger = BackgroundIsolateBinaryMessenger.instance;
    }

    await _initCoreServices(headless: true);

    final syncInteropReady = _preRegisterInteropServices(
      headless: true,
      isBubble: false,
      binaryMessenger: messenger,
    );

    Logger.info("Initializing database...");
    await Database.init(driftIsolateConnectPort: driftIsolateConnectPort);
    Logger.info("Database initialized");
    syncInteropReady.complete();

    await _initContactHandleChats(headless: true);
    await _initHttpService();
    Logger.info("HttpService ready");

    Logger.info("Sync isolate services initialization complete");
  }

  static Future<void> initBackgroundIsolate() async {
    debugPrint("Initializing background isolate services...");

    // When the DartWorker spins up the isolate, the Isolate.current.debugName == "main".
    // While this might be the only flutter engine/instance running, it's still not technically the "main" isolate.
    // So we set isIsolateOverride to true to force isIsolate to return true.
    isIsolateOverride = true;
    // Override the log label so entries are identifiable as coming from the DartWorker.
    isolateNameOverride = 'DartWorker';

    await _initCoreServices(headless: true);

    final backgroundInteropReady = _preRegisterInteropServices(
      headless: true,
      isBubble: false,
    );

    Logger.info("Initializing database...");
    await Database.init();
    Logger.info("Database initialized");
    backgroundInteropReady.complete();

    await _initContactHandleChats(headless: true);
    await _waitForInterop(lifecycle: true);
    await _initHttpService();
    await _waitForInterop(notifications: true);

    Logger.info("Registering IncomingMessageHandler...");
    GetIt.I.registerSingleton<IncomingMessageHandler>(
      IncomingMessageHandler(),
      dispose: (svc) => svc.dispose(),
    );

    // Required for any send initiated while the app is killed — notably replying
    // from a notification, which routes through OutgoingMsgHandler.queue(). Without
    // it the send throws "OutgoingMessageHandler is not registered inside GetIt"
    // and the reply is silently lost.
    Logger.info("Registering OutgoingMessageHandler...");
    GetIt.I.registerSingleton<OutgoingMessageHandler>(
      OutgoingMessageHandler(),
      dispose: (svc) => svc.dispose(),
    );

    await _waitForInterop(methodChannel: true);

    Logger.info("Background isolate services initialization complete");
  }

  static Future<void> onStartup() async {
    Logger.info("Running onStartup tasks...");

    if (!SettingsSvc.settings.finishedSetup.value) {
      Logger.info("Setup not finished, skipping onStartup tasks");
      return;
    }

    if (!kIsDesktop) {
      Logger.info("Initializing ChatsService and SocketService...");
      ChatsSvc.init(headless: false);
      SocketSvc.init();
    }

    // Refresh server details in the background via the GlobalIsolate.
    // Error handling is inside refreshServerDetails(); no need to catch here.
    Logger.info("Refreshing server details in background...");
    unawaited(SettingsSvc.refreshServerDetails());

    // Only register FCM device on startup
    // Don't await. Let this happen in background
    Logger.info("Registering FCM device in background...");
    FirebaseSvc.registerDevice().catchError((e, s) {
      Logger.warn("Failed to register FCM device on startup!", error: e, trace: s);
      showToast("Failed to register FCM device!", isError: true);
      return null; // Return null on error
    });

    // We don't need to check for updates immediately, so delay it so other
    // code has a chance to run and we don't block the UI thread.
    Logger.info("Scheduling update checks for 30 seconds from now...");
    Future.delayed(const Duration(seconds: 30), () {
      Logger.info("Running scheduled update checks...");
      try {
        SettingsSvc.checkServerUpdate();
      } catch (ex, stack) {
        Logger.warn("Failed to check for server update!", error: ex, trace: stack);
      }

      try {
        SettingsSvc.checkClientUpdate();
      } catch (ex, stack) {
        Logger.warn("Failed to check for client update!", error: ex, trace: stack);
      }
    });

    Logger.info("Updating share targets...");
    await ChatsSvc.updateShareTargets();
    Logger.info("Share targets updated");

    // Check if we need to request a review
    if (Platform.isAndroid) {
      Logger.info("Scheduling review flow check for 1 minute from now...");
      Future.delayed(const Duration(minutes: 1), () async {
        await reviewFlow();
      });
    }

    Logger.info("onStartup tasks complete");
  }

  /// In Desktop 2.1.4 and 2.1.5, saving a link's preview wrote the message back with no chat. Ask the server which
  /// chat each affected message belongs to and link it back. A failed request retries next launch, unless the server
  /// itself says the message no longer exists.
  static Future<void> _repairChatlessMessages() async {
    if (PrefsSvc.database.getChatlessMessageRepairDone()) return;

    final rows = await AppDb.customSelect(
      "SELECT id FROM messages WHERE chat_id IS NULL AND (metadata_json LIKE '%FetchedAt%' OR metadata_json LIKE '%Md5%')",
    ).get();
    final ids = rows.map((r) => r.read<int>('id')).toList();
    final messages = await MessageRepo.findManyByIds(ids);

    var retry = false;
    for (final message in messages) {
      // Unsent messages have no server record to look up
      final guid = message.guid;
      if (guid == null || guid.startsWith('temp') || guid.startsWith('error')) continue;

      try {
        final response = await HttpSvc.message.fetchOne(guid, withQuery: "chats");
        final chats = (response.data['data']?['chats'] as List?) ?? const [];
        final chatGuid = chats.whereType<Map>().firstOrNull?['guid'] as String?;
        final chat = chatGuid == null ? null : await ChatRepo.findByGuid(chatGuid);
        if (chat?.id == null) continue;
        message.chatId = chat!.id;
        message.chat = chat;
        await MessageRepo.upsertMessage(message);
        Logger.info("Relinked message $guid to chat $chatGuid");
      } catch (e, s) {
        Logger.warn("Failed to look up chat for message $guid", error: e, trace: s);
        // Tunnels and proxies can also return a 404, so only the server's own error means the message is gone.
        // Anything else retries next launch; stop now rather than wait out a timeout per message.
        if (e is! Response || !'${e.data}'.contains('Message does not exist!')) {
          retry = true;
          break;
        }
      }
    }

    if (!retry) await PrefsSvc.database.setChatlessMessageRepairDone();
  }

  static Future<void> onAppResume() async {
    // OpenPigeon may have just been installed, or the server licensed
    unawaited(OpenPigeon.refresh());
    if (GetIt.I.isRegistered<SubscriptionService>()) unawaited(SubscriptionSvc.refresh());
    final LifecycleService? lifecycle =
        (GetIt.I.isRegistered<LifecycleService>() && GetIt.I.isReadySync<LifecycleService>())
            ? GetIt.I<LifecycleService>()
            : null;

    if (GetIt.I.isRegistered<ChatsService>()) {
      // Observer is permanently registered in init() and should never be removed
      if (!kIsDesktop || lifecycle?.wasActiveAliveBefore != false) {
        ChatsSvc.setActiveToAlive();
      }

      final activeChat = ChatsSvc.activeChat;
      if (activeChat != null) {
        // Skip marking the active chat as read when we know a notification-tap
        // is about to redirect us to a *different* chat.  pendingOpenChatGuid is
        // set synchronously in IntentsService.openChat before the first await, so
        // it is always visible here even though we are inside an async callback.
        final pendingGuid = (!kIsWeb && !kIsDesktop && GetIt.I.isRegistered<IntentsService>())
            ? GetIt.I<IntentsService>().pendingOpenChatGuid
            : null;
        final redirectingAway = pendingGuid != null && pendingGuid != activeChat.chat.guid;
        // Settings, Find My or a page over the chat hides it, so it isn't being read and its field mustn't take focus
        final covered = activeChat.isCovered.value;
        if (!redirectingAway && !covered) {
          ChatsSvc.setChatHasUnread(activeChat.chat, false);
        }

        // Another Android engine may have saved messages for this chat while this one was away: a collapsed bubble's
        // are all pushed to the main or worker engine. Desktop runs one engine, and its syncs dispatch what they save.
        if (!kIsDesktop) unawaited(maybeFindMessagesSvc(activeChat.chat.guid)?.addMissedFromDb());

        // On desktop, always restore focus when the app is resumed (window regains focus).
        // On mobile, only refocus if the user has auto-open keyboard enabled AND the
        // conversation view is the active route (not obscured by ConversationDetails etc.).
        ConversationViewController _cvc = cvc(activeChat.chat);
        // The attachment picker closes when the field takes focus, and system pickers it opens resume the app
        if (!covered &&
            !_cvc.showingOverlays &&
            !_cvc.showingSubRoute &&
            _cvc.editing.isEmpty &&
            !_cvc.showAttachmentPicker.value) {
          if (kIsDesktop || SettingsSvc.settings.autoOpenKeyboard.value) {
            _cvc.lastFocusedNode.requestFocus();
          } else if (_cvc.lastFocusedNode.hasFocus) {
            // The field keeps its focus across a background/resume cycle, but
            // the Android engine fails to restore the keyboard on resume: the
            // OS shows it briefly, then the engine's input-connection restart
            // dismisses it without notifying the framework, so focus and
            // viewInsets are left as if the keyboard were still open (blank
            // reserved space). Re-show it once the restart settles so the
            // keyboard comes back exactly as the user left it.
            //
            // Workaround for https://github.com/flutter/flutter/issues/52599 —
            // once the engine fix (https://github.com/flutter/flutter/pull/187778)
            // ships in the Flutter version we build with, this block becomes a
            // no-op and can be removed.
            Future.delayed(const Duration(milliseconds: 200), () {
              if (_cvc.lastFocusedNode.hasFocus && !_cvc.showingOverlays && !_cvc.showingSubRoute) {
                SystemChannels.textInput.invokeMethod('TextInput.show');
              }
            });
          }
        }
      }
    }

    // Get the connection moving before anything that can block.
    //
    // On Android, always restart the socket rather than just reconnecting. Some OEMs
    // (e.g. Samsung One UI) fire lifecycle events that skip `paused`, so
    // `disconnect()` is never called and the socket stays `connected` even though its
    // TCP connection went stale while the app was away. `restartSocket()` rebuilds
    // from scratch, which is reliable regardless of what lifecycle sequence arrived.
    //
    // This used to run *after* detectLocalhost() below, which can take tens of
    // seconds when the server is unreachable — a serverInfo() call that runs to the
    // full apiTimeout, then a 255-address subnet scan — leaving the connection
    // indicator red for that entire window on every resume.
    if (Platform.isAndroid) {
      // Also restore the alive marker early: until it is back, LifecycleService.isAlive
      // reports false for a foreground app, which makes the method-channel handlers
      // treat incoming pushes as belonging to the headless isolate.
      if (!(lifecycle?.isBubble ?? false)) {
        lifecycle?.createFakePort();
      }

      SocketSvc.restartSocket();
    } else if (kIsDesktop && GetIt.I.isRegistered<SocketService>()) {
      SocketSvc.checkConnection();
    }

    if (HttpSvc.originOverride == null && SettingsSvc.settings.localhostPort.value != null) {
      await NetworkTasks.detectLocalhost();
    }

    // Flush any contact sync deferred while the app was backgrounded
    // (contact change events are queued instead of synced while cached).
    if (GetIt.I.isRegistered<ContactServiceV2>() && GetIt.I.isReadySync<ContactServiceV2>()) {
      unawaited(ContactsSvcV2.runPendingContactSync());
      unawaited(ContactsSvcV2.refreshPermissionStatusOnResume());
    }

    // On app resume, use the global isolate so it's ready for other tasks.
    if (GetIt.I.isRegistered<SyncService>()) {
      if (!Platform.isAndroid) {
        unawaited(SyncSvc.startIncrementalSync(useGlobalIsolate: true));
      } else if (lifecycle == null ||
          !lifecycle.hasResumed ||
          // wasBackgrounded (paused/detached, NOT hidden): sync only when the user
          // actually left the app — not when resuming from an in-app overlay like
          // the share sheet, which hides the activity without leaving the app.
          (lifecycle.currentState == AppLifecycleState.resumed && lifecycle.wasBackgrounded)) {
        unawaited(SyncSvc.startIncrementalSync(useGlobalIsolate: true));
      }
    }

    if (kIsDesktop && lifecycle != null) {
      lifecycle.windowFocused = true;
    }

    // No-ops internally unless the check interval has elapsed and auto-check
    // is enabled — safe to call unconditionally on every resume.
    if (Platform.isAndroid) {
      unawaited(UpdateSvc.checkForUpdate());
    }
  }
}

Future<void> reviewFlow() async {
  if (!LifecycleSvc.isAlive) return;
  Logger.info('Checking if we should request a review');

  try {
    DateTime sinceDate = await AppInstallDate().installDate;
    int lastReviewRequest = SettingsSvc.settings.lastReviewRequestTimestamp.value;
    if (lastReviewRequest > 0) {
      sinceDate = DateTime.fromMillisecondsSinceEpoch(lastReviewRequest);
    }

    final DateTime now = DateTime.now();
    final int days = now.difference(sinceDate).inDays;

    // If the app has been installed for 30 days, request a review
    // And if the user has not been asked for a review ever.
    // If the user has already been asked, ask again after 90 days
    if ((lastReviewRequest == 0 && days >= 30) || (lastReviewRequest > 0 && days >= 90)) {
      SettingsSvc.settings.lastReviewRequestTimestamp.value = now.millisecondsSinceEpoch;
      await SettingsSvc.settings.saveOneAsync("lastReviewRequestTimestamp");
      await requestReview();
    } else {
      Logger.info('Not requesting review, days since install/last request: $days');
    }
  } catch (e, st) {
    Logger.warn("Failed to request app review", error: e, trace: st);
  }
}

Future<void> requestReview() async {
  Logger.info('Requesting in app review!');
  final InAppReview inAppReview = InAppReview.instance;
  if (await inAppReview.isAvailable()) {
    await inAppReview.requestReview();
  }
}
