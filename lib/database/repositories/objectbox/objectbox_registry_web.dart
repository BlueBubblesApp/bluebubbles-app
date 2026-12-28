import 'package:bluebubbles/services/execution/task_runner.dart';

/// Web stub: ObjectBox is native-only and never opened on Flutter Web.
Future<Object> openObjectBoxStore({required String appDocPath, String? directoryOverride}) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}

/// Web stub: ObjectBox is native-only and never registered on Flutter Web.
void registerObjectBoxRepositories(Object store, {TaskRunner? taskRunner}) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}

/// Web stub: ObjectBox is native-only and never unregistered on Flutter Web.
Future<void> unregisterObjectBoxRepositories({Object? store, bool closeStore = false}) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}

/// Web stub: ObjectBox is native-only and cannot be reset on Flutter Web.
Future<void> resetObjectBoxMessagingData(Object store) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}

/// Web stub: ObjectBox is native-only and cannot be reset on Flutter Web.
Future<void> resetObjectBoxAll(Object store) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}

/// Web stub: ObjectBox is native-only and cannot be closed on Flutter Web.
Future<void> closeObjectBoxStore(Object store) {
  throw UnsupportedError('ObjectBox is not supported on Web');
}
