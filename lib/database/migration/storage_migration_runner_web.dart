import 'package:bluebubbles/database/migration/backends/drift_migration_backend.dart';
import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';
import 'package:bluebubbles/database/storage_engine.dart';

/// Builds the built-in [StorageMigrationBackend] for [engine] on Web.
///
/// Only Drift is available on Web.
StorageMigrationBackend? createBuiltInMigrationBackend(DatabaseStorageEngine engine) {
  return switch (engine) {
    DatabaseStorageEngine.drift => const DriftMigrationBackend(),
    DatabaseStorageEngine.objectbox => null,
  };
}

/// Runs a migration inline on Web (where `dart:isolate` is unavailable).
Future<MigrationResult> runBuiltInStorageMigration({
  required DatabaseStorageEngine from,
  required DatabaseStorageEngine to,
  required String appDocDirPath,
  void Function(MigrationProgress)? onProgress,
  int chunkSize = StorageMigrationPipeline.defaultChunkSize,
}) async {
  final sourceBackend = createBuiltInMigrationBackend(from);
  final targetBackend = createBuiltInMigrationBackend(to);
  if (sourceBackend == null || targetBackend == null) {
    final msg = 'Storage migration from ${from.displayName} to ${to.displayName} is not supported on web.';
    onProgress?.call(MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
    return MigrationResult(success: false, error: msg);
  }

  StorageMigrationReader? reader;
  StorageMigrationWriter? writer;
  try {
    onProgress?.call(
      const MigrationProgress(stage: MigrationStage.opening, label: 'Opening databases...', overallFraction: 0.01),
    );
    reader = await sourceBackend.openReader(appDocDirPath);
    writer = await targetBackend.openWriter(appDocDirPath);
    return await StorageMigrationPipeline.run(
      reader: reader,
      writer: writer,
      onProgress: onProgress,
      onSourceMigratedAway: () => sourceBackend.onMigratedAway(appDocDirPath),
      chunkSize: chunkSize,
    );
  } catch (e, st) {
    if (reader != null) {
      try {
        await reader.close();
      } catch (_) {}
    }
    if (writer != null) {
      try {
        await writer.rollback();
      } catch (_) {}
    } else {
      try {
        await targetBackend.cleanupStaging(appDocDirPath);
      } catch (_) {}
    }
    onProgress?.call(
      MigrationProgress(stage: MigrationStage.failed, label: 'Migration failed: $e', overallFraction: 0.0),
    );
    return MigrationResult(success: false, error: e.toString(), stackTrace: st);
  }
}
