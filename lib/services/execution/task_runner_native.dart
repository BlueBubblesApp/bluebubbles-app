import 'dart:async';
import 'dart:isolate';

import 'task_runner.dart';

/// Native (Android, Desktop, VM) implementation of [TaskRunner].
///
/// Routes heavy pipelines to background isolates when an [onNativeIsolate]
/// callback is supplied, runs stateless CPU work via [Isolate.run], and holds
/// the `DriftIsolate` [SendPort] so spawned isolates can attach to the shared
/// `AppDatabase`.
class NativeTaskRunner implements TaskRunner {
  @override
  final bool usesBackgroundIsolates;
  SendPort? _driftIsolateConnectPort;

  NativeTaskRunner({this.usesBackgroundIsolates = true, Object? driftIsolateConnectPort}) {
    if (driftIsolateConnectPort != null) {
      this.driftIsolateConnectPort = driftIsolateConnectPort;
    }
  }

  /// Typed accessor for the registered `DriftIsolate` [SendPort].
  SendPort? get sendPort => _driftIsolateConnectPort;

  @override
  Object? get driftIsolateConnectPort => _driftIsolateConnectPort;

  @override
  set driftIsolateConnectPort(Object? port) {
    if (port != null && port is! SendPort) {
      throw ArgumentError.value(port, 'port', 'Expected a SendPort from DriftConnectionResult.isolateConnectPort');
    }
    _driftIsolateConnectPort = port as SendPort?;
  }

  @override
  Future<T> runHeavy<T>(String taskName, Future<T> Function() inlineWork, {Future<T> Function()? onNativeIsolate}) {
    if (usesBackgroundIsolates && onNativeIsolate != null) {
      return onNativeIsolate();
    }
    return inlineWork();
  }

  @override
  Future<T> compute<T>(FutureOr<T> Function() computation) {
    if (usesBackgroundIsolates) {
      return Isolate.run(computation);
    }
    return Future<T>.sync(computation);
  }

  @override
  Future<void> yieldIfNeeded() => Future<void>.value();
}

/// Creates the platform-appropriate [TaskRunner] for native targets.
TaskRunner createPlatformTaskRunner() => NativeTaskRunner();
