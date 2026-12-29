import 'dart:async';

import 'package:bluebubbles/services/isolates/isolate_event.dart';

/// Web implementation of [IsolateEventEmitter].
///
/// Since web runs everything in a single JS/Wasm isolate, emitted events are
/// forwarded directly to the active [GlobalIsolate] dispatcher in the current
/// [Zone] (or all registered dispatchers when emitted outside `send()`).
class IsolateEventEmitter {
  static const Object activeDispatcherZoneKey = #_bbWebIsolateDispatcher;

  static final List<void Function(IsolateEvent, dynamic)> _localDispatchers = [];

  /// Registers a local dispatcher (used by the web [GlobalIsolate] stub).
  static void registerLocalDispatcher(void Function(IsolateEvent, dynamic) dispatcher) {
    if (!_localDispatchers.contains(dispatcher)) {
      _localDispatchers.add(dispatcher);
    }
  }

  /// Unregisters a previously registered local dispatcher.
  static void unregisterLocalDispatcher(void Function(IsolateEvent, dynamic) dispatcher) {
    _localDispatchers.remove(dispatcher);
  }

  /// No-op on web (no `SendPort` exists).
  static void setSendPort(dynamic port) {}

  /// Emits an event directly to the active local dispatcher (or all registered
  /// dispatchers if not running inside a scoped [GlobalIsolate.send] zone).
  static void emit(IsolateEvent event, dynamic data) {
    final scoped = Zone.current[activeDispatcherZoneKey];
    if (scoped is void Function(IsolateEvent, dynamic)) {
      scoped(event, data);
      return;
    }
    for (final dispatcher in List<void Function(IsolateEvent, dynamic)>.from(_localDispatchers)) {
      dispatcher(event, data);
    }
  }
}
