import 'dart:async';

import 'task_runner.dart';

/// Web implementation of [TaskRunner].
///
/// Has zero `dart:isolate` or `GlobalIsolate` dependencies. All heavy pipelines
/// run inline on the browser event loop (with SQLite operations offloaded to
/// Drift's WASM Web Worker) and cooperatively yield via [yieldIfNeeded] between
/// chunks so UI rendering stays responsive.
class WebTaskRunner implements TaskRunner {
  const WebTaskRunner();

  @override
  bool get usesBackgroundIsolates => false;

  @override
  Object? get driftIsolateConnectPort => null;

  @override
  set driftIsolateConnectPort(Object? port) {
    // No-op on web: Drift manages cross-tab/worker database access automatically.
  }

  @override
  Future<T> runHeavy<T>(String taskName, Future<T> Function() inlineWork, {Future<T> Function()? onNativeIsolate}) {
    return inlineWork();
  }

  @override
  Future<T> compute<T>(FutureOr<T> Function() computation) async {
    await yieldIfNeeded();
    return await computation();
  }

  @override
  Future<void> yieldIfNeeded() => Future<void>.delayed(Duration.zero);
}

/// Creates the platform-appropriate [TaskRunner] for web targets.
TaskRunner createPlatformTaskRunner() => const WebTaskRunner();
