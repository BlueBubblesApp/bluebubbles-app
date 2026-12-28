import 'dart:isolate';
import 'dart:ui';

/// Cross-platform wrapper around [IsolateNameServer] and [ReceivePort] markers.
///
/// On native platforms, registers and queries named isolate ports so background
/// isolates can detect whether the foreground UI engine is alive.
abstract final class NativePortRegistry {
  static final Map<String, ReceivePort> _ports = <String, ReceivePort>{};

  /// Returns `true` if a port is currently registered under [name].
  static bool hasPort(String name) => IsolateNameServer.lookupPortByName(name) != null;

  /// Registers a live [ReceivePort] under [name], replacing any prior mapping.
  static void registerAliveMarker(String name) {
    _ports.remove(name)?.close();
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(name);
    IsolateNameServer.registerPortWithName(port.sendPort, name);
    _ports[name] = port;
  }

  /// Removes the port mapping for [name] and closes any tracked [ReceivePort].
  static void removePort(String name) {
    IsolateNameServer.removePortNameMapping(name);
    _ports.remove(name)?.close();
  }
}
