import 'dart:async';
import 'dart:js_interop';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:web/web.dart' as web;

import 'drift_connection_info.dart';

const String _webDatabaseName = 'bluebubbles';
final Uri _sqlite3Uri = Uri.parse('sqlite3.wasm');
final Uri _driftWorkerUri = Uri.parse('drift_worker.js');

/// Opens a Drift WASM SQLite database connection on the web.
///
/// Uses [WasmDatabase.open] with `sqlite3.wasm` and `drift_worker.js` served from the app's
/// `web/` root. Requests persistent browser storage on a best-effort basis to reduce the risk
/// of browser storage eviction.
///
/// The [dbPath], [mode], and [logStatements] parameters are accepted for
/// cross-platform API parity with the native connection factory; on web, Drift selects the
/// best available browser storage backend (OPFS / IndexedDB / in-memory) using the fixed
/// database name `'bluebubbles'`.
Future<DriftConnectionResult> openDriftConnection({
  required String dbPath,
  DriftConnectionMode mode = DriftConnectionMode.sharedIsolate,
  bool logStatements = false,
}) async {
  try {
    // Best-effort and intentionally unawaited: Firefox may display a permission prompt for
    // storage.persist() that would otherwise block database startup indefinitely.
    unawaited(web.window.navigator.storage.persist().toDart.catchError((_) => false.toJS));
  } catch (_) {
    // Best-effort: storage.persist() may be unavailable in insecure contexts, private mode, or workers.
  }

  final result = await WasmDatabase.open(
    databaseName: _webDatabaseName,
    sqlite3Uri: _sqlite3Uri,
    driftWorkerUri: _driftWorkerUri,
  );

  final QueryExecutor executor = result.resolvedExecutor;
  return DriftConnectionResult(
    executor: executor,
    backendDescription: 'web-${result.chosenImplementation.name}',
    missingWebFeatures: result.missingFeatures.map((f) => f.name).toList(),
  );
}

/// Not supported on web because `DriftIsolate` is a Dart VM API; browser tabs share storage
/// via Drift's web worker automatically.
Future<DriftConnectionResult> attachToDriftIsolate(Object connectPort) {
  throw UnsupportedError('DriftIsolate is not used on web');
}

/// Not supported on web; use [openDriftConnection] instead.
DriftConnectionResult openInMemoryDriftConnection({bool logStatements = false}) {
  throw UnsupportedError('Use openDriftConnection on web');
}

/// Probes browser storage (OPFS and IndexedDB) for an existing `'bluebubbles'` Drift database.
///
/// The [dbPath] parameter is ignored on web; returns `false` if probing fails or no database exists.
Future<bool> driftDatabaseExists(String dbPath) async {
  try {
    final probed = await WasmDatabase.probe(
      sqlite3Uri: _sqlite3Uri,
      driftWorkerUri: _driftWorkerUri,
      databaseName: _webDatabaseName,
    );
    return probed.existingDatabases.any((db) => db.$2 == _webDatabaseName);
  } catch (_) {
    return false;
  }
}

/// Deletes any existing `'bluebubbles'` Drift database found in browser storage (OPFS or IndexedDB).
///
/// The [dbPath] parameter is ignored on web. Should only be called when no connection to the
/// database is open. Best-effort: ignores errors if storage or worker probing is unavailable.
Future<void> deleteDriftDatabaseFiles(String dbPath) async {
  try {
    final probed = await WasmDatabase.probe(
      sqlite3Uri: _sqlite3Uri,
      driftWorkerUri: _driftWorkerUri,
      databaseName: _webDatabaseName,
    );
    for (final existing in probed.existingDatabases) {
      if (existing.$2 == _webDatabaseName) {
        await probed.deleteDatabase(existing);
      }
    }
  } catch (_) {
    // Best-effort cleanup on web.
  }
}
