import 'dart:async';

import 'package:bluebubbles/services/isolates/global_isolate_types.dart';
import 'package:bluebubbles/services/isolates/isolate_actions.dart';
import 'package:bluebubbles/services/isolates/isolate_event.dart';
import 'package:bluebubbles/services/isolates/isolate_event_web.dart' as web_emitter;
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Web implementation of [GlobalIsolate].
///
/// Has zero `dart:isolate` dependencies. Requests dispatched through [send]
/// execute inline against [getActionMap] on the browser event loop, while
/// isolate-to-main events emitted via [IsolateEventEmitter.emit] are routed
/// directly to local event listeners registered on this instance.
class GlobalIsolate {
  final StreamController<dynamic> _controller = StreamController.broadcast();
  final Map<IsolateEvent, List<Function(dynamic)>> _eventListeners = {};

  /// Timeout duration for individual task requests.
  final Duration taskTimeout;

  /// Timeout duration for isolate startup (unused on web).
  final Duration startupTimeout;

  /// Duration of inactivity before auto-shutdown (unused on web).
  final Duration? idleTimeout;

  /// Stream of outputs from the isolate.
  Stream<dynamic> get outputStream => _controller.stream;

  /// Whether a background isolate is currently running (always `false` on web).
  bool get isRunning => false;

  /// The name used for registering the isolate port.
  String get isolatePortName => 'GlobalIsolate';

  /// The debug name for the isolate.
  String get isolateDebugName => 'GlobalIsolate';

  GlobalIsolate({
    this.taskTimeout = Duration.zero,
    this.startupTimeout = const Duration(seconds: kDebugMode ? 60 : 30),
    this.idleTimeout = const Duration(minutes: 5),
  }) {
    web_emitter.IsolateEventEmitter.registerLocalDispatcher(_dispatchLocalEvent);
  }

  /// No-op on web: there is no separate isolate that restarts.
  void addStartedCallback(Future<void> Function() callback) {}

  /// Stops the isolate stub and optionally clears listeners / closes the output stream.
  void stop({bool clearEventListeners = false, bool closeOutputStream = false}) {
    if (clearEventListeners) {
      _eventListeners.clear();
    }
    if (closeOutputStream && !_controller.isClosed) {
      web_emitter.IsolateEventEmitter.unregisterLocalDispatcher(_dispatchLocalEvent);
      _controller.close();
    }
  }

  /// No-op on web: no background isolate exists to drain.
  Future<void> drainAndStop({bool rejectNewRequests = false}) => Future.value();

  /// No-op on web.
  void cancelDrain() {}

  /// Closes the isolate stub and clears all listeners.
  void close() {
    stop(clearEventListeners: true, closeOutputStream: true);
  }

  /// Register a listener for a specific event type.
  void addEventListener(IsolateEvent event, Function(dynamic) listener) {
    _eventListeners.putIfAbsent(event, () => []).add(listener);
  }

  /// Remove a specific listener for an event type.
  void removeEventListener(IsolateEvent event, Function(dynamic) listener) {
    final listeners = _eventListeners[event];
    if (listeners == null) return;
    listeners.remove(listener);
    if (listeners.isEmpty) {
      _eventListeners.remove(event);
    }
  }

  /// Remove all listeners for a specific event type.
  void removeAllEventListeners(IsolateEvent event) {
    _eventListeners.remove(event);
  }

  /// Clear all event listeners.
  void clearAllEventListeners() {
    _eventListeners.clear();
  }

  /// Executes [type] inline against [getActionMap] on web.
  Future<T> send<T>(IsolateRequestType type, {dynamic input, Duration? customTimeout}) async {
    final IsolateAction? action = getActionMap()[type];
    if (action == null) {
      throw Exception('Unknown request type: $type');
    }

    final effectiveTimeout = customTimeout ?? taskTimeout;
    final Future<dynamic> execution = runZoned(
      () => action(input),
      zoneValues: {web_emitter.IsolateEventEmitter.activeDispatcherZoneKey: _dispatchLocalEvent},
    );
    final dynamic result = effectiveTimeout != Duration.zero
        ? await execution.timeout(
            effectiveTimeout,
            onTimeout: () => throw TimeoutException('Request timeout after $effectiveTimeout'),
          )
        : await execution;
    return result as T;
  }

  /// No-op on web: all state already lives in the single browser isolate.
  void broadcast(IsolateRequestType type, dynamic input) {}

  void _dispatchLocalEvent(IsolateEvent event, dynamic data) {
    final listeners = _eventListeners[event];
    if (listeners == null || listeners.isEmpty) return;
    for (final listener in List<Function(dynamic)>.from(listeners)) {
      try {
        listener(data);
      } catch (e, stack) {
        Logger.error('Error in event listener for ${event.name}: $e', trace: stack);
      }
    }
  }

  /// Entry point stub for subclass compatibility on web.
  Function get getIsolateEntryPoint => _noopEntryPoint;

  /// Get the action map for this isolate.
  Map<IsolateRequestType, IsolateAction> getActionMap() => IsolateActons.actions;

  /// No-op entry point helper for subclass compatibility on web.
  static Future<void> sharedIsolateEntryPoint(
    List<dynamic> args,
    Future<void> Function(
      RootIsolateToken?, {
      Object? driftIsolateConnectPort,
      String? storageEngine,
    })
    initServices,
    Map<IsolateRequestType, IsolateAction> defaultActionMap,
  ) async {}

  static Future<void> _noopEntryPoint(List<dynamic> args) async {}
}
