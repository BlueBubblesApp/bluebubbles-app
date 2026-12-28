import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:path/path.dart' as p;

import 'migration_progress.dart';
import 'objectbox/objectbox_reader.dart';

export 'migration_progress.dart';
export 'objectbox/objectbox_reader.dart'
    show
        archiveLegacyObjectBoxStore,
        deleteLegacyObjectBoxBackup,
        getLegacyObjectBoxBackupSizeBytes,
        hasLegacyObjectBoxBackup,
        hasLegacyObjectBoxStore;

/// Platform-agnostic facade for detecting and executing the one-time legacy
/// ObjectBox -> Drift SQLite migration and managing the archived `objectbox.bak` backup.
class ObjectBoxToDriftMigrator {
  const ObjectBoxToDriftMigrator._();

  /// Returns `true` when migration has not yet been marked complete, no Drift SQLite database
  /// exists yet at `<appDocDirPath>/bluebubbles.sqlite`, and a non-empty legacy ObjectBox store
  /// exists at `<appDocDirPath>/objectbox/data.mdb`.
  static Future<bool> needsMigration(String appDocDirPath, {required bool driftMigrationMarkedComplete}) async {
    if (driftMigrationMarkedComplete) return false;
    final driftDbPath = p.join(appDocDirPath, driftDbFilename);
    if (await driftDatabaseExists(driftDbPath)) return false;
    return hasLegacyObjectBoxStore(appDocDirPath);
  }

  /// Executes the legacy ObjectBox -> Drift SQLite migration under [appDocDirPath].
  ///
  /// Streams progress updates to [onProgress] when provided. On web, returns a failed
  /// [MigrationResult] without touching any native APIs.
  static Future<MigrationResult> migrate({
    required String appDocDirPath,
    void Function(MigrationProgress)? onProgress,
  }) {
    return runObjectBoxToDriftMigration(appDocDirPath: appDocDirPath, onProgress: onProgress);
  }

  /// Returns `true` if a non-empty legacy ObjectBox store exists under [appDocDirPath].
  static Future<bool> hasLegacyStore(String appDocDirPath) => hasLegacyObjectBoxStore(appDocDirPath);

  /// Returns `true` if the archived `objectbox.bak` directory exists under [appDocDirPath].
  static Future<bool> hasLegacyBackup(String appDocDirPath) => hasLegacyObjectBoxBackup(appDocDirPath);

  /// Returns the recursive disk usage in bytes of `objectbox.bak` under [appDocDirPath], or `0` if absent.
  static Future<int> getLegacyBackupSizeBytes(String appDocDirPath) => getLegacyObjectBoxBackupSizeBytes(appDocDirPath);

  /// Permanently deletes `objectbox.bak` under [appDocDirPath] to reclaim storage after migration.
  static Future<void> deleteLegacyBackup(String appDocDirPath) => deleteLegacyObjectBoxBackup(appDocDirPath);

  /// Archives `objectbox/` -> `objectbox.bak` under [appDocDirPath].
  static Future<void> archiveLegacyStore(String appDocDirPath) => archiveLegacyObjectBoxStore(appDocDirPath);
}
