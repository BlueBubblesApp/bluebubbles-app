import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';
import 'package:bluebubbles/database/migration/storage_migration_runner.dart';
import 'package:bluebubbles/database/storage_engine.dart';

export 'migration_progress.dart';
export 'storage_migration_adapter.dart';

/// Central extensible registry and orchestrator for migrating persisted data
/// between any two [DatabaseStorageEngine] backends.
///
/// Each storage engine registers a single [StorageMigrationBackend] (a streaming
/// reader + staging writer over pure-Dart domain entities). Once registered, the
/// engine can migrate to and from **every** other registered engine through the
/// shared [StorageMigrationPipeline] — no N×(N−1) pairwise migrators required.
class StorageMigrationService {
  StorageMigrationService._();

  static final Map<DatabaseStorageEngine, StorageMigrationBackend> _customBackends =
      <DatabaseStorageEngine, StorageMigrationBackend>{};

  static Future<MigrationResult>? _inFlightMigration;

  /// Registers a custom [StorageMigrationBackend] (e.g. a future storage engine
  /// or an in-memory backend in tests), overriding any built-in backend for
  /// `backend.engine`.
  static void registerBackend(StorageMigrationBackend backend) {
    _customBackends[backend.engine] = backend;
  }

  /// Removes a previously registered custom backend for [engine].
  static void unregisterBackend(DatabaseStorageEngine engine) {
    _customBackends.remove(engine);
  }

  /// Resolves the active [StorageMigrationBackend] for [engine] on this platform,
  /// or `null` if [engine] is unsupported on the current platform (e.g. ObjectBox on Web).
  static StorageMigrationBackend? backendFor(DatabaseStorageEngine engine) {
    return _customBackends[engine] ?? createBuiltInMigrationBackend(engine);
  }

  /// All storage engines supported for persistence/migration on the current platform.
  static List<DatabaseStorageEngine> get supportedEngines => [
    for (final engine in DatabaseStorageEngine.values)
      if (backendFor(engine) != null) engine,
  ];

  /// All storage engines that [current] can migrate to on this platform.
  static List<DatabaseStorageEngine> migrationTargetsFrom(DatabaseStorageEngine current) => [
    for (final engine in supportedEngines)
      if (engine != current) engine,
  ];

  /// Returns `true` if migrating from [from] to [to] is supported on this platform.
  static bool canMigrate({required DatabaseStorageEngine from, required DatabaseStorageEngine to}) {
    return from != to && backendFor(from) != null && backendFor(to) != null;
  }

  /// Migrates all persisted data from [from] to [to] under [appDocDirPath].
  ///
  /// When both [from] and [to] use built-in backends on native platforms, runs
  /// inside a dedicated background isolate so the Flutter UI stays responsive.
  /// When custom backends are registered (e.g. tests or runtime plugins), runs
  /// [StorageMigrationPipeline.run] directly against those backends.
  static Future<MigrationResult> migrate({
    required DatabaseStorageEngine from,
    required DatabaseStorageEngine to,
    required String appDocDirPath,
    void Function(MigrationProgress)? onProgress,
    int chunkSize = StorageMigrationPipeline.defaultChunkSize,
  }) async {
    if (_inFlightMigration != null) {
      const msg = 'A storage migration is already in progress.';
      onProgress?.call(const MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
      return const MigrationResult(success: false, error: msg);
    }

    final future = _migrateInternal(
      from: from,
      to: to,
      appDocDirPath: appDocDirPath,
      onProgress: onProgress,
      chunkSize: chunkSize,
    );
    _inFlightMigration = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightMigration, future)) {
        _inFlightMigration = null;
      }
    }
  }

  static Future<MigrationResult> _migrateInternal({
    required DatabaseStorageEngine from,
    required DatabaseStorageEngine to,
    required String appDocDirPath,
    void Function(MigrationProgress)? onProgress,
    int chunkSize = StorageMigrationPipeline.defaultChunkSize,
  }) async {
    if (from == to) {
      final msg = 'Source and target storage engines are identical (${from.displayName}).';
      onProgress?.call(MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
      return MigrationResult(success: false, error: msg);
    }

    final sourceBackend = backendFor(from);
    final targetBackend = backendFor(to);
    if (sourceBackend == null || targetBackend == null) {
      final msg = 'Migration from ${from.displayName} to ${to.displayName} is not supported on this platform.';
      onProgress?.call(MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
      return MigrationResult(success: false, error: msg);
    }

    if (!await sourceBackend.exists(appDocDirPath)) {
      final msg = '${from.displayName} store not found under $appDocDirPath';
      onProgress?.call(MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
      return MigrationResult(success: false, error: msg);
    }

    final usesCustomBackend = _customBackends.containsKey(from) || _customBackends.containsKey(to);
    if (!usesCustomBackend) {
      return runBuiltInStorageMigration(
        from: from,
        to: to,
        appDocDirPath: appDocDirPath,
        onProgress: onProgress,
        chunkSize: chunkSize,
      );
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
}
