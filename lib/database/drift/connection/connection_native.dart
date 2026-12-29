import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';

import 'drift_connection_info.dart';

/// Applies optimal SQLite PRAGMAs for native WAL-mode workloads.
void applyNativePragmas(Database db) {
  db.execute('PRAGMA journal_mode = WAL;');
  db.execute('PRAGMA synchronous = NORMAL;');
  db.execute('PRAGMA foreign_keys = ON;');
  db.execute('PRAGMA temp_store = MEMORY;');
  db.execute('PRAGMA cache_size = -16000;');
  db.execute('PRAGMA busy_timeout = 5000;');
}

/// Builds an isolate-safe database opener callback capturing only sendable primitives.
QueryExecutor Function() _createNativeOpener(String dbPath, bool logStatements) {
  return () => NativeDatabase(File(dbPath), setup: applyNativePragmas, logStatements: logStatements);
}

/// Opens a Drift SQLite database connection on native platforms (Android, iOS, macOS, Windows, Linux).
///
/// Ensures the parent directory of [dbPath] exists before opening.
/// When [mode] is [DriftConnectionMode.sharedIsolate], spawns a persistent [DriftIsolate] and exposes its
/// [SendPort] via [DriftConnectionResult.isolateConnectPort] so background isolates
/// (e.g. `GlobalIsolate` / `IncrementalSyncIsolate`) can attach to the same DB isolate via
/// [attachToDriftIsolate].
Future<DriftConnectionResult> openDriftConnection({
  required String dbPath,
  DriftConnectionMode mode = DriftConnectionMode.sharedIsolate,
  bool logStatements = false,
}) async {
  final file = File(dbPath);
  final parent = file.parent;
  if (!await parent.exists()) {
    await parent.create(recursive: true);
  }

  if (mode == DriftConnectionMode.sharedIsolate) {
    final isolate = await DriftIsolate.spawn(_createNativeOpener(dbPath, logStatements));
    final QueryExecutor executor = await isolate.connect(singleClientMode: false);
    return DriftConnectionResult(
      executor: executor,
      backendDescription: 'native-sqlite-wal',
      isolateConnectPort: isolate.connectPort,
      shutdown: () => isolate.shutdownAll(),
      dbPath: dbPath,
    );
  }

  final QueryExecutor executor = NativeDatabase.createInBackground(
    file,
    setup: applyNativePragmas,
    logStatements: logStatements,
  );
  return DriftConnectionResult(executor: executor, backendDescription: 'native-sqlite-wal', dbPath: dbPath);
}

/// Attaches a background isolate (such as `GlobalIsolate` or `IncrementalSyncIsolate`)
/// to an existing persistent [DriftIsolate] using the [connectPort] returned by
/// [openDriftConnection].
Future<DriftConnectionResult> attachToDriftIsolate(Object connectPort) async {
  if (connectPort is! SendPort) {
    throw ArgumentError.value(
      connectPort,
      'connectPort',
      'Expected a SendPort from DriftConnectionResult.isolateConnectPort',
    );
  }
  final isolate = DriftIsolate.fromConnectPort(connectPort);
  final QueryExecutor executor = await isolate.connect(singleClientMode: false);
  return DriftConnectionResult(
    executor: executor,
    backendDescription: 'native-sqlite-wal',
    isolateConnectPort: connectPort,
  );
}

/// Opens an in-memory SQLite database connection for unit tests and benchmarks.
DriftConnectionResult openInMemoryDriftConnection({bool logStatements = false}) {
  final QueryExecutor executor = NativeDatabase.memory(
    setup: (db) {
      db.execute('PRAGMA foreign_keys = ON;');
    },
    logStatements: logStatements,
  );
  return DriftConnectionResult(executor: executor, backendDescription: 'memory');
}

/// Returns whether the SQLite database file at [dbPath] exists on disk.
Future<bool> driftDatabaseExists(String dbPath) {
  return File(dbPath).exists();
}

/// Deletes the SQLite database file at [dbPath] along with its WAL (`-wal`) and SHM (`-shm`) sidecars.
Future<void> deleteDriftDatabaseFiles(String dbPath) async {
  final paths = <String>[dbPath, '$dbPath-wal', '$dbPath-shm'];
  for (final path in paths) {
    final file = File(path);
    if (await file.exists()) {
      try {
        await file.delete();
      } on PathNotFoundException {
        // Ignore if removed concurrently between exists() and delete().
      }
    }
  }
}
