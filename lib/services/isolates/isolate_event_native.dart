import 'dart:isolate';

import 'package:bluebubbles/services/isolates/isolate_event.dart';
import 'package:bluebubbles/utils/logger/logger.dart';

/// Helper class to emit events from within the isolate to the main thread.
class IsolateEventEmitter {
  static SendPort? _sendPort;

  /// Internal method to set the send port (called from isolate entry point).
  /// This method is public so it can be used by specialized isolate implementations.
  static void setSendPort(SendPort port) {
    _sendPort = port;
  }

  /// Emit an event from the isolate to the main thread.
  static void emit(IsolateEvent event, dynamic data) {
    if (_sendPort == null) {
      Logger.warn('Cannot emit event ${event.name}: SendPort not initialized');
      return;
    }

    final eventMessage = IsolateEventMessage(type: event, data: data);
    _sendPort!.send(eventMessage.toMap());
  }
}
