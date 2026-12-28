/// Web no-op stub for [NativePortRegistry].
///
/// Web runs in a single UI isolate (with database work in a web worker), so
/// named Dart VM isolate ports are unused.
abstract final class NativePortRegistry {
  static bool hasPort(String name) => false;

  static void registerAliveMarker(String name) {}

  static void removePort(String name) {}
}
