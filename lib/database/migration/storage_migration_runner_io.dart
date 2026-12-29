import 'dart:async';
import 'dart:isolate';

import 'package:bluebubbles/database/migration/backends/drift_migration_backend.dart';
import 'package:bluebubbles/database/migration/backends/objectbox_migration_backend.dart';
import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:flutter/services.dart';

/// Builds the built-in [StorageMigrationBackend] for [engine] on native platforms.
///
/// Used both by [StorageMigrationService] on the main isolate and inside the
/// background worker isolate spawned by [runBuiltInStorageMigration].
StorageMigrationBackend? createBuiltInMigrationBackend(DatabaseStorageEngine engine) {
  return switch (engine) {
    DatabaseStorageEngine.drift => const DriftMigrationBackend(),
    DatabaseStorageEngine.objectbox => createObjectBoxMigrationBackend(),
  };
}

/// Runs a migration between two built-in storage engines inside a dedicated
/// background [Isolate] so the Flutter UI stays at 60fps throughout.
Future<MigrationResult> runBuiltInStorageMigration({
  required DatabaseStorageEngine from,
  required DatabaseStorageEngine to,
  required String appDocDirPath,
  void Function(MigrationProgress)? onProgress,
  int chunkSize = StorageMigrationPipeline.defaultChunkSize,
}) async {
  final receivePort = ReceivePort();
  final errorPort = ReceivePort();
  final exitPort = ReceivePort();
  final completer = Completer<MigrationResult>();

  receivePort.listen((message) {
    if (message is MigrationProgress) {
      onProgress?.call(message);
    } else if (message is MigrationResult) {
      if (!completer.isCompleted) {
        completer.complete(message);
      }
    }
  });

  errorPort.listen((message) {
    if (!completer.isCompleted) {
      final errStr = message is List && message.isNotEmpty ? '${message.first}' : '$message';
      final stack = message is List && message.length > 1 && message[1] is String
          ? StackTrace.fromString(message[1] as String)
          : null;
      onProgress?.call(
        MigrationProgress(stage: MigrationStage.failed, label: 'Migration failed: $errStr', overallFraction: 0.0),
      );
      completer.complete(MigrationResult(success: false, error: errStr, stackTrace: stack));
    }
  });

  exitPort.listen((_) {
    if (!completer.isCompleted) {
      const msg = 'Storage migration worker isolate exited unexpectedly';
      onProgress?.call(const MigrationProgress(stage: MigrationStage.failed, label: msg, overallFraction: 0.0));
      completer.complete(const MigrationResult(success: false, error: msg));
    }
  });

  try {
    final rootToken = RootIsolateToken.instance;
    await Isolate.spawn(
      _migrationIsolateEntry,
      (from.key, to.key, appDocDirPath, chunkSize, receivePort.sendPort, rootToken),
      debugName: 'StorageMigrator_${from.key}_to_${to.key}',
      onError: errorPort.sendPort,
      onExit: exitPort.sendPort,
    );
    return await completer.future;
  } catch (e, st) {
    onProgress?.call(
      MigrationProgress(stage: MigrationStage.failed, label: 'Migration failed: $e', overallFraction: 0.0),
    );
    return MigrationResult(success: false, error: e.toString(), stackTrace: st);
  } finally {
    receivePort.close();
    errorPort.close();
    exitPort.close();
  }
}

Future<void> _migrationIsolateEntry((String, String, String, int, SendPort, RootIsolateToken?) args) async {
  final (fromKey, toKey, appDocDirPath, chunkSize, sendPort, rootToken) = args;
  if (rootToken != null) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(rootToken);
  }
  final from = DatabaseStorageEngine.fromKey(fromKey);
  final to = DatabaseStorageEngine.fromKey(toKey);
  if (from == null || to == null) {
    sendPort.send(MigrationResult(success: false, error: 'Unknown storage engine ($fromKey -> $toKey)'));
    return;
  }
  if (from == to) {
    sendPort.send(MigrationResult(success: false, error: 'Source and target storage engines are identical ($fromKey)'));
    return;
  }

  final sourceBackend = createBuiltInMigrationBackend(from);
  final targetBackend = createBuiltInMigrationBackend(to);
  if (sourceBackend == null || targetBackend == null) {
    sendPort.send(MigrationResult(success: false, error: 'Unsupported storage engine ($fromKey -> $toKey)'));
    return;
  }

  void emitProgress(MigrationProgress progress) => sendPort.send(progress);

  StorageMigrationReader? reader;
  StorageMigrationWriter? writer;
  try {
    emitProgress(
      const MigrationProgress(stage: MigrationStage.opening, label: 'Opening databases...', overallFraction: 0.01),
    );
    reader = await sourceBackend.openReader(appDocDirPath);
    writer = await targetBackend.openWriter(appDocDirPath);
    emitProgress(
      const MigrationProgress(stage: MigrationStage.opening, label: 'Databases opened', overallFraction: 0.04),
    );

    final result = await StorageMigrationPipeline.run(
      reader: reader,
      writer: writer,
      onProgress: emitProgress,
      onSourceMigratedAway: () => sourceBackend.onMigratedAway(appDocDirPath),
      chunkSize: chunkSize,
    );
    final sendableResult = result.stackTrace == null
        ? result
        : MigrationResult(
            success: result.success,
            migratedCounts: result.migratedCounts,
            error: result.error,
            stackTrace: StackTrace.fromString(result.stackTrace.toString()),
          );
    sendPort.send(sendableResult);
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
    emitProgress(MigrationProgress(stage: MigrationStage.failed, label: 'Migration failed: $e', overallFraction: 0.0));
    sendPort.send(
      MigrationResult(success: false, error: e.toString(), stackTrace: StackTrace.fromString(st.toString())),
    );
  }
}
