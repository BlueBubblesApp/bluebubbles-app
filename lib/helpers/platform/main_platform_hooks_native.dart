import 'dart:async';
import 'dart:math';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/network/http_overrides.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/linux_launcher_badge.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/utils/media_kit_hot_restart_fix.dart';
import 'package:bluebubbles/utils/window_effects.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_debounce.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:google_mlkit_entity_extraction/google_mlkit_entity_extraction.dart';
import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:secure_application/secure_application.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:tray_manager/tray_manager.dart'
    show
        ContextMenuTrigger,
        ImageAsset,
        Menu,
        MenuItem,
        MenuItemClickedEvent,
        MenuItemType,
        TrayIcon,
        TrayIconClickedEvent;
import 'package:universal_io/io.dart';
import 'package:window_manager/window_manager.dart';
import 'package:windows_taskbar/windows_taskbar.dart';

bool _isAuthing = false;

bool get isWaylandSession =>
    Capabilities.isLinux &&
    (Platform.environment['XDG_SESSION_TYPE'] == 'wayland' || Platform.environment.containsKey('WAYLAND_DISPLAY'));

/// Pushes startup status to the desktop native splash; returns a detach callback.
void Function()? attachDesktopSplashStatus({required bool bubble, required List<String> arguments}) {
  if (!Capabilities.isDesktopOs || bubble || arguments.firstOrNull == "minimized") return null;

  const splashChannel = MethodChannel('bluebubbles/splash');
  bool titleBarApplied = false;
  void pushStatus() {
    splashChannel.invokeMethod('setStatus', StartupTasks.status.value).catchError((_) => null);

    // Keyed on the service being ready rather than on a status string, so
    // adding or renaming startup steps can't make this fire too early.
    if (Capabilities.isLinux && !titleBarApplied && GetIt.I.isRegistered<SettingsService>()) {
      titleBarApplied = true;
      unawaited(() async {
        await windowManager.ensureInitialized();
        await windowManager.setTitleBarStyle(
          SettingsSvc.settings.titleBarStyle.value == BBTitleBarStyle.native
              ? TitleBarStyle.normal
              : TitleBarStyle.hidden,
        );
      }());
    }
  }

  void pushProgress() {
    splashChannel.invokeMethod('setProgress', StartupTasks.progress.value).catchError((_) => null);
  }

  StartupTasks.status.addListener(pushStatus);
  StartupTasks.progress.addListener(pushProgress);
  pushStatus();
  return () {
    StartupTasks.status.removeListener(pushStatus);
    StartupTasks.progress.removeListener(pushProgress);
  };
}

/// Shows the desktop window and dismisses the native splash before displaying
/// the ObjectBox -> Drift migration screen.
Future<void> showDesktopMigrationWindow(void Function()? detachSplashStatus) async {
  if (!Capabilities.isDesktopOs) return;
  await windowManager.ensureInitialized();
  await windowManager.setTitle('BlueBubbles');
  await windowManager.show();
  try {
    await const MethodChannel('bluebubbles/splash').invokeMethod('closeSplash');
  } catch (_) {}
  detachSplashStatus?.call();
}

void initNativeHttpOverrides() {
  HttpOverrides.global = CustomHttpContext();
}

void initNativeMediaKit() {
  clearLeakedMpvWakeupCallbacks(); // must run first — see media_kit_hot_restart_fix.dart
  MediaKit.ensureInitialized();
}

Future<void> initNativeTimeZone() async {
  tz.initializeTimeZones();
  try {
    tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
  } catch (_) {}
}

void initMobileMlKit() {
  if (Capabilities.isDesktopOs) return;
  // Defer MLKit model check - not critical for startup
  Future.microtask(() async {
    if (!await EntityExtractorModelManager().isModelDownloaded(EntityExtractorLanguage.english.name)) {
      EntityExtractorModelManager().downloadModel(EntityExtractorLanguage.english.name, isWifiRequired: false);
    }
  });
}

Future<void> initDesktopWindowAndServices({
  required List<String> arguments,
  required void Function()? detachSplashStatus,
}) async {
  if (!Capabilities.isDesktopOs) return;

  /* ----- WINDOW INITIALIZATION ----- */
  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(SettingsSvc.settings.closeToTray.value);
  await windowManager.setTitle('BlueBubbles');
  await Window.initialize();
  if (Capabilities.isWindows) {
    await Window.hideWindowControls();
  } else if (Capabilities.isLinux) {
    await windowManager.setTitleBarStyle(
      SettingsSvc.settings.titleBarStyle.value == BBTitleBarStyle.native ? TitleBarStyle.normal : TitleBarStyle.hidden,
    );
  }
  windowManager.addListener(DesktopWindowListener.instance);
  doWhenWindowReady(() async {
    await windowManager.setMinimumSize(const Size(300, 300));
    Display primary = await ScreenRetriever.instance.getPrimaryDisplay();

    double width = PrefsSvc.desktop.getWindowWidth() ?? 1280;
    double height = PrefsSvc.desktop.getWindowHeight() ?? 720;

    width = width.clamp(300, max(300, primary.size.width));
    height = height.clamp(300, max(300, primary.size.height));

    if (isWaylandSession) {
      // Wayland forbids a client from positioning itself, so only restore
      // the size and leave placement to the compositor.
      await windowManager.setSize(Size(width, height));
    } else {
      // Restore position otherwise
      final centered = await calcWindowPosition(Size(width, height), Alignment.center);
      double posX = PrefsSvc.desktop.getWindowX() ?? centered.dx;
      double posY = PrefsSvc.desktop.getWindowY() ?? centered.dy;
      posX = posX.clamp(0, max(0, primary.size.width - width));
      posY = posY.clamp(0, max(0, primary.size.height - height));
      await windowManager.setBounds(Rect.fromLTWH(posX, posY, width, height));
      await PrefsSvc.desktop.setWindowOffsets(x: posX, y: posY);
    }
    await PrefsSvc.desktop.setWindowDimensions(width: width, height: height);

    await windowManager.setTitle('BlueBubbles');
    if (arguments.firstOrNull != "minimized") {
      await windowManager.show();
    } else {
      await windowManager.hide();
    }
    try {
      await const MethodChannel('bluebubbles/splash').invokeMethod('closeSplash');
    } catch (_) {}
    detachSplashStatus?.call();
    unawaited(ThemeSvc.initDynamicColorsDeferred()); // Linux: deferred past splash
    bool shouldAuthenticate =
        !Capabilities.isLinux && SettingsSvc.canAuthenticate && SettingsSvc.settings.shouldSecure.value;
    if (!shouldAuthenticate) {
      ChatsSvc.init();
      SocketSvc.init();
    }
  });

  await dotenv.load();
}

/// Wraps [child] with [TitleBarWrapper] and (on platforms supporting biometric
/// lock) [SecureApplication] / [SecureGate].
Widget buildSecureAppWrapper({required BuildContext context, required Widget child}) {
  // secure_application has no Linux implementation; mounting it (and the
  // SecureGate below) throws MissingPluginException on every lifecycle
  // event, which breaks window close/hide once the app is past setup.
  // Bypass the secure wrapper entirely on Linux.
  if (Capabilities.isLinux) {
    return TitleBarWrapper(child: child);
  }
  return SecureApplication(
    child: Builder(
      builder: (context) {
        if (SettingsSvc.canAuthenticate && (!LifecycleSvc.isAlive || !StartupTasks.uiReady.isCompleted)) {
          if (SettingsSvc.settings.shouldSecure.value) {
            SecureApplicationProvider.of(context, listen: false)!.lock();
            if (SettingsSvc.settings.securityLevel.value == SecurityLevel.locked_and_secured) {
              SecureApplicationProvider.of(context, listen: false)!.secure();
            }
          }
        }
        return TitleBarWrapper(
          child: SecureGate(
            blurr: 5,
            opacity: 0,
            lockedBuilder: (context, controller) {
              final localAuth = LocalAuthentication();
              if (!_isAuthing) {
                _isAuthing = true;
                localAuth
                    .authenticate(
                      localizedReason: 'Please authenticate to unlock BlueBubbles',
                      persistAcrossBackgrounding: true,
                    )
                    .then((result) {
                      _isAuthing = false;
                      if (result) {
                        if (!context.mounted) return;
                        SecureApplicationProvider.of(context, listen: false)!.authSuccess(unlock: true);
                        if (Capabilities.isDesktopOs) {
                          Future.delayed(Duration.zero, () {
                            ChatsSvc.init();
                            SocketSvc.init();
                          });
                        }
                      }
                    });
              }
              return Container(
                color: context.theme.colorScheme.surface,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20.0),
                        child: Text(
                          "BlueBubbles is currently locked. Please unlock to access your messages.",
                          style: context.theme.textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Container(height: 20.0),
                      ClipOval(
                        child: Material(
                          color: context.theme.colorScheme.primary, // button color
                          child: InkWell(
                            child: SizedBox(
                              width: 60,
                              height: 60,
                              child: Icon(Icons.lock_open, color: context.theme.colorScheme.onPrimary),
                            ),
                            onTap: () async {
                              final localAuth = LocalAuthentication();
                              bool didAuthenticate = await localAuth.authenticate(
                                localizedReason: 'Please authenticate to unlock BlueBubbles',
                                persistAcrossBackgrounding: true,
                              );
                              if (didAuthenticate) {
                                controller!.authSuccess(unlock: true);
                                if (Capabilities.isDesktopOs) {
                                  Future.delayed(Duration.zero, () {
                                    ChatsSvc.init();
                                    SocketSvc.init();
                                  });
                                }
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
            child: child,
          ),
        );
      },
    ),
  );
}

Future<void> initDesktopPostFrameServices({
  required BuildContext Function() getContext,
  required bool Function() isMounted,
}) async {
  if (!Capabilities.isDesktopOs) return;

  if (Capabilities.isLinux) {
    /* ----- BADGE ICON LISTENER ----- */
    Future<void> updateBadge(int count) =>
        LinuxLauncherBadge.update(SettingsSvc.settings.windowsTaskbarBadge.value ? count : 0);

    unawaited(updateBadge(ChatsSvc.unreadCount.value));
    // Syncs and mark-all-read change the count in bursts; each change is a D-Bus signal.
    debounce<int>(ChatsSvc.unreadCount, updateBadge, time: const Duration(milliseconds: 250));
  }

  if (Capabilities.isWindows) {
    /* ----- CONTACT IMAGE CACHE DELETION ----- */
    Directory temp = FilesystemSvc.appTemp;
    if (await temp.exists()) await temp.delete(recursive: true);

    /* ----- BADGE ICON LISTENER ----- */
    Future<void> updateBadge(int count) async {
      try {
        if (count == 0 || !SettingsSvc.settings.windowsTaskbarBadge.value) {
          await WindowsTaskbar.resetOverlayIcon();
        } else if (count <= 9) {
          await WindowsTaskbar.setOverlayIcon(ThumbnailToolbarAssetIcon('assets/badges/badge-$count.ico'));
        } else {
          await WindowsTaskbar.setOverlayIcon(ThumbnailToolbarAssetIcon('assets/badges/badge-10.ico'));
        }
      } catch (_) {}
    }

    unawaited(updateBadge(ChatsSvc.unreadCount.value));
    // Each update is a shell COM call on the platform thread; syncs and mark-all-read change the count in bursts.
    debounce<int>(ChatsSvc.unreadCount, updateBadge, time: const Duration(milliseconds: 250));

    /* ----- WINDOW EFFECT INITIALIZATION ----- */
    EventDispatcherSvc.stream.listen((event) async {
      if (event.type == 'theme-update') {
        EasyDebounce.debounce('window-effect', const Duration(milliseconds: 500), () async {
          if (isMounted()) {
            await WindowEffects.setEffect(color: getContext().theme.colorScheme.surface);
          }
        });
      }
    });

    Future(() => EventDispatcherSvc.emit("theme-update", null));
  }

  /* ----- SYSTEM TRAY INITIALIZATION ----- */
  initSystemTray();
}

void requestAndroidNotificationPermissionIfNeeded() {
  if ((FilesystemSvc.androidInfo?.version.sdkInt ?? 0) >= 33) {
    Permission.notification.request();
  }
}

void disposeDesktopWindowListener() {
  if (Capabilities.isDesktopOs) {
    windowManager.removeListener(DesktopWindowListener.instance);
  }
}

class DesktopWindowListener extends WindowListener {
  DesktopWindowListener._();

  static final DesktopWindowListener instance = DesktopWindowListener._();

  @override
  void onWindowFocus() {
    LifecycleSvc.open();
  }

  @override
  void onWindowBlur() {
    LifecycleSvc.close();
  }

  // A drag fires these dozens of times a second; only the final geometry needs saving.
  @override
  void onWindowResized() {
    EasyDebounce.debounce('save-window-size', const Duration(milliseconds: 500), () async {
      Size size = await windowManager.getSize();
      await PrefsSvc.desktop.setWindowDimensions(width: size.width, height: size.height);
    });
  }

  @override
  void onWindowMoved() {
    EasyDebounce.debounce('save-window-position', const Duration(milliseconds: 500), () async {
      Offset offset = await windowManager.getPosition();
      await PrefsSvc.desktop.setWindowOffsets(x: offset.dx, y: offset.dy);
    });
  }

  @override
  void onWindowEvent(String eventName) async {
    switch (eventName) {
      case "hide":
        updateSystemTrayToggle(windowHidden: true);
        break;
      case "show":
        updateSystemTrayToggle(windowHidden: false);
        break;
    }
  }

  @override
  void onWindowClose() async {
    if (await windowManager.isPreventClose()) {
      await windowManager.hide();
    } else if (Capabilities.isLinux) {
      // Dart-side quits exit the process directly: the runner has no quit channel, and window_manager can't quit
      // the GtkApplication. The desktop shell's "Quit" goes through the runner's app.quit action instead
      // (linux/my_application.cc). Neither path runs Dart cleanup.
      exit(0);
    }
  }
}

// Kept for the app's lifetime: a garbage-collected TrayIcon removes the icon, and a collected MenuItem drops its
// click listener.
final List<Object> _trayHandles = [];
MenuItem? _trayToggleItem;
bool _trayWindowHidden = false;

void initSystemTray() {
  // Each call creates another icon, so a second one (Home's state rebuilt) would show two. Set only on success, so a
  // failed attempt can be retried.
  if (_trayToggleItem != null) return;

  final trayIcon = TrayIcon.create();
  final menu = Menu.create();
  final toggleItem = MenuItem.createWithLabelAndType('Hide App', MenuItemType.normal);
  final closeItem = MenuItem.createWithLabelAndType('Close App', MenuItemType.normal);
  if (trayIcon == null || menu == null || toggleItem == null || closeItem == null) {
    Logger.error("Failed to create the system tray icon", tag: "SystemTray");
    return;
  }

  // The icon reaches the panel as pixel data, so a path inside the flatpak or snap sandbox works.
  trayIcon.icon = ImageAsset.fromAsset(Capabilities.isWindows ? 'assets/icon/icon.ico' : 'assets/icon/icon.png');
  trayIcon.setTooltip("BlueBubbles");
  trayIcon.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
  trayIcon.addListener((event) async {
    if (event is TrayIconClickedEvent) await showAndFocusWindow();
  });

  toggleItem.addListener((event) async {
    if (event is! MenuItemClickedEvent) return;
    if (_trayWindowHidden) {
      await showAndFocusWindow();
    } else {
      await windowManager.hide();
    }
  });
  closeItem.addListener((event) async {
    if (event is! MenuItemClickedEvent) return;
    // windowManager.close() doesn't fire onWindowClose for a hidden GTK window on Wayland, so exit directly
    // (see onWindowClose for why this isn't the runner's app.quit).
    if (Capabilities.isLinux) exit(0);
    await windowManager.setPreventClose(false);
    await windowManager.close();
  });

  menu
    ..addItem(toggleItem)
    ..addSeparator()
    ..addItem(closeItem);
  trayIcon.setContextMenu(menu);
  trayIcon.setVisible(true);

  _trayHandles.addAll([trayIcon, menu, closeItem]);
  _trayToggleItem = toggleItem;
  updateSystemTrayToggle(windowHidden: !appWindow.isVisible);
}

void updateSystemTrayToggle({required bool windowHidden}) {
  _trayWindowHidden = windowHidden;
  _trayToggleItem?.label = windowHidden ? 'Show App' : 'Hide App';
}
