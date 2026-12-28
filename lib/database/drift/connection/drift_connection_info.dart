import 'package:drift/drift.dart';

/// Filename of the primary Drift SQLite database on native platforms.
const String driftDbFilename = 'bluebubbles.sqlite';

/// Filename used for staging/temporary Drift SQLite database writes (e.g. during migration).
const String driftDbTempFilename = 'bluebubbles.sqlite.tmp';

/// Metadata and executor returned when opening or attaching to a Drift database connection.
class DriftConnectionResult {
  /// The Drift [QueryExecutor] (or [DatabaseConnection]) ready to pass to the generated database.
  final QueryExecutor executor;

  /// Human-readable description of the active storage backend
  /// (e.g. `'native-sqlite-wal'`, `'web-opfsShared'`, `'web-sharedIndexedDb'`, `'memory'`).
  final String backendDescription;

  /// Names of browser features that were unavailable when probing web storage backends.
  /// Always empty on native platforms.
  final List<String> missingWebFeatures;

  /// On native platforms with isolate sharing enabled, the `SendPort` of the backing
  /// `DriftIsolate` so background isolates can attach to the exact same database isolate.
  /// Always `null` on web or when isolate sharing is disabled.
  final Object? isolateConnectPort;

  const DriftConnectionResult({
    required this.executor,
    required this.backendDescription,
    this.missingWebFeatures = const [],
    this.isolateConnectPort,
  });
}
