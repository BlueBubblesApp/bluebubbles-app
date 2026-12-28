import '../migration_progress.dart';

/// Always returns `false` on web since ObjectBox is native-only.
Future<bool> hasLegacyObjectBoxStore(String appDocDirPath) async => false;

/// Always returns `0` on web since ObjectBox backups only exist on native platforms.
Future<int> getLegacyObjectBoxBackupSizeBytes(String appDocDirPath) async => 0;

/// Always returns `false` on web since ObjectBox backups only exist on native platforms.
Future<bool> hasLegacyObjectBoxBackup(String appDocDirPath) async => false;

/// No-op on web since ObjectBox backups only exist on native platforms.
Future<void> deleteLegacyObjectBoxBackup(String appDocDirPath) async {}

/// No-op on web since ObjectBox stores only exist on native platforms.
Future<void> archiveLegacyObjectBoxStore(String appDocDirPath) async {}

/// Web stub for ObjectBox -> Drift migration. Always returns a failed [MigrationResult].
Future<MigrationResult> runObjectBoxToDriftMigration({
  required String appDocDirPath,
  void Function(MigrationProgress)? onProgress,
}) async {
  return const MigrationResult(success: false, error: 'Not supported on web');
}
