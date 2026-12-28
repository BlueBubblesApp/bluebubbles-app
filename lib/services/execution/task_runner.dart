import 'dart:async';

export 'task_runner_native.dart' if (dart.library.js_interop) 'task_runner_web.dart';

/// Platform execution abstraction for heavy Dart-side orchestration pipelines
/// (sync, contact matching, image/EXIF processing, storage analysis, and
/// background-resilient outgoing sends on Android).
///
/// On native platforms (`NativeTaskRunner`), heavy tasks can be dispatched to
/// background isolates that attach to the main `AppDatabase` via
/// [driftIsolateConnectPort].
///
/// On Web (`WebTaskRunner`), Dart isolates do not exist, so pipelines execute
/// inline on the browser event loop (backed by Drift's WASM Web Worker) and call
/// [yieldIfNeeded] between chunks to keep UI rendering at 60fps.
abstract class TaskRunner {
  /// Whether this platform dispatches heavy pipelines to background Dart isolates.
  bool get usesBackgroundIsolates;

  /// Runs a heavy orchestration task using [onNativeIsolate] when background
  /// isolates are enabled and provided, falling back to [inlineWork] otherwise
  /// (and always on Web).
  Future<T> runHeavy<T>(String taskName, Future<T> Function() inlineWork, {Future<T> Function()? onNativeIsolate});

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
