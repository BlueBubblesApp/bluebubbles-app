import 'dart:async';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/native_port_registry.dart';
import 'package:bluebubbles/helpers/platform/web_browser_helpers.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
LifecycleService get LifecycleSvc => GetIt.I<LifecycleService>();

class LifecycleService with WidgetsBindingObserver {
  bool isBubble = false;
  bool headless = false;
  bool windowFocused = true;
  bool? wasActiveAliveBefore;
  bool _webDocumentVisible = true;
  bool _webVisibilityRegistered = false;

  bool get isAlive {
    if (Capabilities.isWeb) return !isWebDocumentHidden;
    if (Capabilities.isDesktopOs) return windowFocused;
    // Headless isolates may not have a widgets binding (e.g. the GlobalIsolate),
    // where touching WidgetsBinding.instance throws — rely on the port marker only.
    if (headless) return NativePortRegistry.hasPort('bg_isolate');
    return WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
        NativePortRegistry.hasPort('bg_isolate');
  }

  /// Whether *this* isolate's UI is actually in the foreground right now.
  ///
  /// Unlike [isAlive], never consults the process-global `bg_isolate` port marker,
  /// which goes stale whenever Android backgrounds the app without delivering
  /// `paused` and leaves [isAlive] reporting true after the user has left.
  ///
  /// Use this for decisions that must not be wrong in the "app is still up"
  /// direction, e.g. dropping a push notification because the UI is expected to
  /// receive the message over the socket instead.
  bool get isForeground {
    if (Capabilities.isWeb) return !isWebDocumentHidden;
    if (Capabilities.isDesktopOs) return windowFocused;
    if (headless) return false;
    return WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  AppLifecycleState? get currentState => WidgetsBinding.instance.lifecycleState;

  List<AppLifecycleState> statesSinceLastResume = [];

  bool get wasPaused => statesSinceLastResume.contains(AppLifecycleState.paused);
  bool get wasHidden =>
      statesSinceLastResume.contains(AppLifecycleState.inactive) ||
      statesSinceLastResume.contains(AppLifecycleState.detached);
  bool get hasResumed => statesSinceLastResume.contains(AppLifecycleState.resumed);

  /// Whether the app was genuinely backgrounded since the last resume — sent to
  /// the app switcher or home screen (`paused`), or the activity was destroyed
  /// (`detached`). Deliberately does NOT count `hidden`: overlays launched from
  /// within the app (share sheet, file picker, etc.) hide the activity without
  /// the user ever leaving it, and resuming from those should not be treated as
  /// a return from the background.
  bool get wasBackgrounded =>
      statesSinceLastResume.contains(AppLifecycleState.paused) ||
      statesSinceLastResume.contains(AppLifecycleState.detached);

  Future<void> init({bool headless = false, bool isBubble = false}) async {
    Logger.debug("Initializing LifecycleService${headless ? " in headless mode" : ""}");

    if (!headless) {
      WidgetsFlutterBinding.ensureInitialized();
      WidgetsBinding.instance.addObserver(this);
    }

    this.headless = headless;
    this.isBubble = isBubble;

    if (Capabilities.isWeb && !headless && !_webVisibilityRegistered) {
      _webVisibilityRegistered = true;
      _webDocumentVisible = !isWebDocumentHidden;
      registerWebVisibilityListeners(
        onVisible: () {
          if (_webDocumentVisible) return;
          _webDocumentVisible = true;
          if (GetIt.I.isRegistered<ChatsService>()) {
            ChatsSvc.setActiveToAlive();
          }
          open();
        },
        onHidden: () {
          if (!_webDocumentVisible) return;
          _webDocumentVisible = false;
          unawaited(close(triggerState: AppLifecycleState.hidden));
        },
      );
    }

    unawaited(handleForegroundService(AppLifecycleState.resumed));
    Logger.debug("LifecycleService initialized");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (headless) return;
    Logger.debug("App State changed to $state");

    // If the current state is resume, and we've already had a resume, clear states from before the last resume
    if (state == AppLifecycleState.resumed && statesSinceLastResume.contains(AppLifecycleState.resumed)) {
      // Remove all states up to and including the last resume
      final lastResumeIndex = statesSinceLastResume.lastIndexOf(AppLifecycleState.resumed);
      statesSinceLastResume.removeRange(0, lastResumeIndex + 1);
    }

    // Add the new state
    statesSinceLastResume.add(state);

    if (state == AppLifecycleState.resumed) {
      if (Capabilities.isWeb) _webDocumentVisible = true;
      // If we resumed before the pause-initiated isolate drain finished, cancel
      // it so foreground sends/receives aren't rejected (Android-only drain).
      if (Capabilities.isAndroid && Capabilities.hasBackgroundIsolates && GetIt.I.isRegistered<GlobalIsolate>()) {
        GetIt.I<GlobalIsolate>().cancelDrain();
      }

      // Restore active-chat liveness immediately to avoid a race where
      // incoming messages are processed while lifecycle is already resumed
      // but chat state is still marked dead from the previous close().
      // This also happens in the `open -> StartupTasks.onAppResume` flow.
      // We still want to do it here to avoid any race conditions.
      if (GetIt.I.isRegistered<ChatsService>()) {
        if (!Capabilities.isDesktopOs || wasActiveAliveBefore != false) {
          ChatsSvc.setActiveToAlive();
        }
      }

      await Database.waitForInit();

      if (GetIt.I.isRegistered<SocketService>()) {
        // Undo the background disconnect before StartupTasks.onAppResume() tries to
        // start the socket — startSocket() refuses to run while the connection is
        // marked as unwanted. Also clears any URL-rediscovery backoff so a returning
        // user isn't left waiting out a timer that grew while they were away.
        GetIt.I<SocketService>().resumeConnection();
      }

      open();
    } else if (state != AppLifecycleState.inactive) {
      if (Capabilities.isWeb) _webDocumentVisible = false;
      if (isBubble) {
        closeBubble(state);
        if (state == AppLifecycleState.detached && GetIt.I.isRegistered<IntentsService>()) {
          GetIt.I<IntentsService>().leaveBubbleChat();
        }
      } else {
        unawaited(close(triggerState: state));
      }
    }

    unawaited(handleForegroundService(state));
  }

  /// Flutter forwards the OS low-memory signal here (on Android, every trim at
  /// TRIM_MEMORY_RUNNING_LOW or worse, which includes going to the background).
  /// Flutter has already emptied its image cache by this point; this releases
  /// everything else we can.
  @override
  void didHaveMemoryPressure() {
    if (headless || !GetIt.I.isRegistered<CacheService>()) return;
    unawaited(CacheSvc.onMemoryPressure());
  }

  Future<void> handleForegroundService(AppLifecycleState state) async {
    // If an isolate is invoking this, we don't want to start/stop the foreground service.
    // It should already be running. We don't need to stop it because the socket service
    // is not started when in headless mode.
    if (headless) return;

    // Don't handle foreground service for inactive/hidden states
    if ([AppLifecycleState.inactive, AppLifecycleState.hidden].contains(state)) return;

    // Read live from the reactive settings value so toggling the setting during
    // a session takes effect immediately without requiring an app restart.
    if (Capabilities.isAndroid && SettingsSvc.settings.keepAppAlive.value) {
      // We only want the foreground service to run when the app is not active
      if (state == AppLifecycleState.resumed) {
        Logger.info(tag: "LifecycleService", "Stopping foreground service");
        if (GetIt.I.isRegistered<MethodChannelService>()) {
          await GetIt.I.isReady<MethodChannelService>();
          unawaited(GetIt.I<MethodChannelService>().actions.stopForegroundService());
        }
      } else if ([AppLifecycleState.paused, AppLifecycleState.detached].contains(state)) {
        Logger.info(tag: "LifecycleService", "Starting foreground service");
        if (GetIt.I.isRegistered<MethodChannelService>()) {
          await GetIt.I.isReady<MethodChannelService>();
          unawaited(GetIt.I<MethodChannelService>().actions.startForegroundService());
        }
      }
    }
  }

  void open() {
    // If we haven't finished setup, don't do anything
    if (!SettingsSvc.settings.finishedSetup.value) return;
    StartupTasks.onAppResume();
  }

  // clever trick so we can see if the app is active in an isolate or not
  void createFakePort() {
    NativePortRegistry.registerAliveMarker('bg_isolate');
  }

  /// [triggerState] is the lifecycle state that caused this close. Cleanup
  /// decisions must use it rather than the live [currentState]: by the time the
  /// awaits below complete, the state may have moved on (e.g. paused → detached
  /// when the activity is destroyed), which previously skipped cleanup entirely
  /// and left the app permanently reporting isAlive == true.
  Future<void> close({AppLifecycleState? triggerState}) async {
    // DO NOT remove observer here, it needs to stay registered to receive resumed events.
    // Leaving this commented out as a reminder.
    // WidgetsBinding.instance.removeObserver(this);

    // Flip liveness state FIRST and synchronously — everything below can await
    // (or fail), and isAlive must not report "alive" while we're backgrounded.
    if (Capabilities.isDesktopOs) {
      windowFocused = false;
    }

    // `hidden` is deliberately NOT treated as backgrounded: in-app overlays
    // (share sheet, file picker) hide the activity without the user leaving
    // the app, and we don't want liveness or sync behavior to change for those.
    final backgrounded = triggerState == AppLifecycleState.paused || triggerState == AppLifecycleState.detached;
    if (Capabilities.isAndroid && Capabilities.hasBackgroundIsolates && backgrounded) {
      NativePortRegistry.removePort('bg_isolate');
    }

    if (Capabilities.isDesktopOs && GetIt.I.isRegistered<ChatsService>()) {
      wasActiveAliveBefore = ChatsSvc.activeChat?.isAlive.value;
    }

    if ((!Capabilities.isDesktopOs || wasActiveAliveBefore != false) && GetIt.I.isRegistered<ChatsService>()) {
      ChatsSvc.setActiveToDead();
    }

    // Stop any active typing indicators before draining the isolate so the
    // HTTP request completes and the recipient's typing indicator is cleared.
    // Never let a failed network call abort the rest of the teardown — this
    // previously leaked the alive-marker port and left the socket connected
    // in the background.
    if (GetIt.I.isRegistered<TypingIndicatorService>()) {
      try {
        await TypingIndicatorSvc.stopAllTyping();
      } catch (e, stack) {
        Logger.warn("Failed to stop typing indicators during close", error: e, trace: stack, tag: "LifecycleService");
      }
    }

    // Release rebuildable memory while cached. The low memory killer evicts the
    // largest cached process first, and decoded images, inline video players and
    // GPU textures are the bulk of what this app holds in the background. Mobile
    // only: a hidden desktop window is never cached and killed.
    if (Capabilities.isMobileOs && backgrounded && GetIt.I.isRegistered<CacheService>()) {
      if (currentState == AppLifecycleState.resumed) {
        Logger.info(tag: "LifecycleService", "App resumed during close() — skipping cache purge");
      } else {
        unawaited(CacheSvc.onAppBackgrounded());
      }
    }

    // Only stop the isolate and disconnect if the app is actually backgrounded
    // (paused, or detached when the activity is destroyed). If it's inactive or
    // hidden, the app may still technically be in the foreground, just obscured.
    if (Capabilities.isAndroid &&
        (triggerState == AppLifecycleState.paused || triggerState == AppLifecycleState.detached)) {
      // The awaits above can span an entire background → foreground bounce (a slow
      // or hanging stopAllTyping() request is enough). Tearing the socket and the
      // isolate down now would kill them out from under a foreground app, so bail
      // if the user already came back — the resume handler has re-armed everything.
      if (currentState == AppLifecycleState.resumed) {
        Logger.info(tag: "LifecycleService", "App resumed during close() — skipping socket and isolate teardown");
        return;
      }

      if (GetIt.I.isRegistered<SocketService>()) {
        GetIt.I<SocketService>().disconnect();
      }

      // Request graceful isolate shutdown. Do not force-kill on timeout:
      // in-flight MethodChannel handlers may still need to post their reply,
      // and killing early can trigger a fatal platform reply-port abort.
      if (GetIt.I.isRegistered<GlobalIsolate>()) {
        unawaited(GetIt.I<GlobalIsolate>().drainAndStop());
      }
    }
  }

  void closeBubble(AppLifecycleState state) {
    if (GetIt.I.isRegistered<ChatsService>()) {
      GetIt.I<ChatsService>().setActiveToDead();
    }

    if (GetIt.I.isRegistered<SocketService>()) {
      GetIt.I<SocketService>().disconnect();
    }

    // The bubble's engine is kept idle for the next bubble (android/CLAUDE.md), holding its caches until then.
    final backgrounded = state == AppLifecycleState.paused || state == AppLifecycleState.detached;
    if (backgrounded && GetIt.I.isRegistered<CacheService>()) {
      unawaited(CacheSvc.onAppBackgrounded());
    }
  }
}
