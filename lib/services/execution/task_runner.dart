import 'dart:async';

export 'task_runner_native.dart' if (dart.library.js_interop) 'task_runner_web.dart';

/// Platform execution helper for stateless CPU-bound [compute], cooperative
/// main-thread yielding ([yieldIfNeeded]) on Web, and sharing the native
/// `DriftIsolate` [driftIsolateConnectPort] with `GlobalIsolate` /
/// `IncrementalSyncIsolate`.
///
/// Stateful background pipelines (sync, contacts, sends, storage, image ops)
/// dispatch directly through `GlobalIsolate` / `IncrementalSyncIsolate`
/// (which already run inline on Web via `global_isolate_web.dart`).
abstract class TaskRunner {
  /// Whether this platform runs background Dart isolates.
  bool get usesBackgroundIsolates;

  /// Runs a stateless CPU-bound [computation] off the UI thread on native
  /// platforms (via `Isolate.run`), or inline after yielding on Web.
  Future<T> compute<T>(FutureOr<T> Function() computation);

  /// Yields back to the browser event loop (`Future.delayed(Duration.zero)`) on
  /// Web between heavy processing chunks so frames stay smooth.
  ///
  /// On native platforms (where work runs inside a background isolate), this is
  /// a fast no-op.
  Future<void> yieldIfNeeded();

  /// The `DriftIsolate` `SendPort` exposed by the main `AppDatabase` on native
  /// platforms so spawned isolates can attach to the same database isolate.
  ///
  /// Always `null` on Web.
  Object? get driftIsolateConnectPort;

  /// Updates the `DriftIsolate` `SendPort` shared with background isolates.
  ///
  /// No-op on Web.
  set driftIsolateConnectPort(Object? port);
}
