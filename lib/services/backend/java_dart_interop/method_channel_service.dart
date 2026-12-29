import 'dart:async';
import 'dart:convert';

import 'package:bluebubbles/services/network/method_channel_actions.dart';
import 'package:bluebubbles/services/backend/java_dart_interop/method_channel_handlers.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
MethodChannelService get MethodChannelSvc => GetIt.I<MethodChannelService>();

class MethodChannelService implements MethodChannelServiceDelegate {
  late final MethodChannel channel;
  late final MethodChannelActions actions;
  late final MethodChannelHandlers _handlers;

  @override
  bool headless = false;
  bool isBubble = false;

  // music theme
  @override
  bool isRunning = false;
  @override
  Uint8List? previousArt;

  /// Whether this isolate should drop a push copy because another consumer owns it.
  ///
  /// Note what this deliberately does *not* check: whether this isolate's socket is
  /// connected. It usually isn't — `LifecycleService.close()` disconnects on
  /// background — because the hand-off here is to the **headless isolate**, which
  /// never ignores (see the `headless` bail-out above), not to our own socket.
  ///
  /// So resist adding a `socket.connected` condition to make this "safer". It would
  /// flip to `false` for essentially every backgrounded push, and then both this
  /// isolate and the headless one would process the same message. They share only
  /// the database — `_processedGuids` and `_inflightByGuid` in
  /// [IncomingMessageHandler] are per-isolate — so both can pass the
  /// `Message.findOne` existence check before either writes, and both reach the
  /// notification dispatch. If this drop is ever wrong, the fix belongs on the
  /// Android side, in which isolate gets handed the push.
  ///
  /// Contrast [MethodChannelHandlers._handleNewMessage], which drops in favour of
  /// *this* isolate's socket and therefore does have to check `connected`.
  @override
  bool get shouldIgnoreMessage {
    if (headless) return false;
    final hasLifecycle = GetIt.I.isRegistered<LifecycleService>();
    final hasSettings = GetIt.I.isRegistered<SettingsService>();
    if (!hasLifecycle || !hasSettings) return false;
    return !LifecycleSvc.isAlive && SettingsSvc.settings.keepAppAlive.value;
  }

  Future<void> init({bool headless = false, bool isBubble = false, BinaryMessenger? binaryMessenger}) async {
    if (!Capabilities.isMobileOs) return;
    if (binaryMessenger == null) {
      WidgetsFlutterBinding.ensureInitialized();
    }
    Logger.debug("Initializing MethodChannelService${headless ? " in headless mode" : ""}");

    this.headless = headless;
    this.isBubble = isBubble;

    channel = MethodChannel('com.bluebubbles.messaging', const StandardMethodCodec(), binaryMessenger);
    actions = MethodChannelActions(this);
    _handlers = MethodChannelHandlers(this);

    // Only set a method call handler on direct-engine connections. Isolates
    // using BackgroundIsolateBinaryMessenger should not own a channel handler.
    if (binaryMessenger == null) {
      channel.setMethodCallHandler(_callHandler);
      unawaited(actions.signalReady());
    }

    if (Capabilities.isMobileOs && !headless) {
      try {
        if (SettingsSvc.settings.colorsFromMedia.value) {
          await actions.startNotificationListener();
        }
        if (!this.isBubble) {
          BackgroundIsolate.initialize();
        }
        // chromeOS = await mcs().invokeMethod("check-chromeos") ?? false;
      } catch (_) {}
    }

    // Only create notification channels when running on the main engine connection.
    // The GlobalIsolate passes a BackgroundIsolateBinaryMessenger whose reply ports are
    // invalidated by concurrent isolate work, causing a fatal SIGABRT. The DartWorker
    // and the main isolate both pass null (direct engine), so they are safe to call this.
    if (binaryMessenger == null && !headless) unawaited(createAllNotificationChannels());

    Logger.debug("MethodChannelService initialized");
  }

  Future<bool> _callHandler(MethodCall call) async {
    final Map<String, dynamic>? arguments = call.arguments is String
        ? jsonDecode(call.arguments)
        : call.arguments?.cast<String, dynamic>();

    // ONLY RETURN Future.value or Future.error
    // Future.value(false) will have the engine retry the call
    // Future.value(true) will have the engine stop trying to call the method

    return _handlers.handle(call, arguments);
  }

  Future<dynamic> invokeMethod(String method, [dynamic arguments]) async {
    if (!Capabilities.isMobileOs) return;
    Logger.info("Sending method $method to Kotlin");
    return await channel.invokeMethod(method, arguments);
  }

  /// Not in the NotificationService to avoid circular dependency.
  /// The method channel service handles kotlin messages, which may
  /// invoke actions that use notifications (i.e. new-message events).
  Future<void> createAllNotificationChannels() async {
    await actions.createNotificationChannel(
      channelId: NotificationsService.NEW_MESSAGE_CHANNEL,
      channelName: "New Messages",
      channelDescription: "Displays all received new messages",
    );
    await actions.createNotificationChannel(
      channelId: NotificationsService.ERROR_CHANNEL,
      channelName: "Errors",
      channelDescription: "Displays message send failures, connection failures, and more",
    );
    await actions.createNotificationChannel(
      channelId: NotificationsService.REMINDER_CHANNEL,
      channelName: "Message Reminders",
      channelDescription: "Displays message reminders set through the app",
    );
    await actions.createNotificationChannel(
      channelId: NotificationsService.FACETIME_CHANNEL,
      channelName: "Incoming FaceTimes",
      channelDescription: "Displays incoming FaceTimes detected by the server",
    );
    await actions.createNotificationChannel(
      channelId: NotificationsService.FOREGROUND_SERVICE_CHANNEL,
      channelName: "Foreground Service",
      channelDescription:
          "Allows BlueBubbles to stay open in the background for notifications if FCM is not being used",
    );
  }
}
