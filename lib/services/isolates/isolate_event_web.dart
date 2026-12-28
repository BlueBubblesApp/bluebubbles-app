import 'package:bluebubbles/services/isolates/isolate_event.dart';

/// Web implementation of [IsolateEventEmitter].
///
/// Since web runs everything in a single JS/Wasm isolate, emitted events are
/// forwarded directly to local listeners registered by [GlobalIsolate].
class IsolateEventEmitter {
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

  /// Emits an event directly to registered local listeners on web.
  static void emit(IsolateEvent event, dynamic data) {
    for (final dispatcher in List<void Function(IsolateEvent, dynamic)>.from(_localDispatchers)) {
      dispatcher(event, data);
    }
  }
}
