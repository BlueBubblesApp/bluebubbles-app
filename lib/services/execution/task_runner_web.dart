import 'dart:async';

import 'task_runner.dart';

/// Web implementation of [TaskRunner].
///
/// Has zero `dart:isolate` dependencies. Cooperatively yields via
/// [yieldIfNeeded] between heavy processing chunks so browser frames stay
/// responsive while SQLite runs in Drift's WASM Web Worker.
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
  Future<T> compute<T>(FutureOr<T> Function() computation) async {
    await yieldIfNeeded();
    return await computation();
  }

  @override
  Future<void> yieldIfNeeded() => Future<void>.delayed(Duration.zero);
}

/// Creates the platform-appropriate [TaskRunner] for web targets.
TaskRunner createPlatformTaskRunner() => const WebTaskRunner();
