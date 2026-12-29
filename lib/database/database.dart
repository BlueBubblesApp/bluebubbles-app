import 'dart:async';

import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/migration/objectbox/objectbox_reader.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart';

export 'drift/connection/drift_connection_info.dart' show DriftConnectionMode;
export 'storage_engine.dart';

/// Lifecycle manager for the active local database backend across Android, Desktop, and Web.
///
/// Supports both:
/// - [DatabaseStorageEngine.drift]: unified Drift (SQLite) backend — always used on Web,
///   default on fresh native installs, and target for opt-in upgrades.
/// - [DatabaseStorageEngine.objectbox]: legacy ObjectBox backend — automatically retained
///   on pre-existing native installs until the user opts into upgrading to SQLite (Drift).
class Database {
  static int version = 1;

  /// Bump this whenever preset theme definitions change (colors, font sizes,
  /// etc.) to force existing installs to re-seed preset themes on next launch.
  static int themesVersion = 6;

  static DatabaseStorageEngine activeEngine = DatabaseStorageEngine.drift;

  static AppDatabase? _db;
  static Object? _objectBoxStore;
  static Future<void>? _initInFlight;

  static AppDatabase get db {
    final instance = _db;
    if (instance == null) {
      throw StateError('Drift AppDatabase is not active (activeEngine: ${activeEngine.key})');
    }
    return instance;
  }

  static bool get isInitialized => _db != null || _objectBoxStore != null;

  static String get appDocPath => kIsWeb ? '' : FilesystemSvc.appDocDir.path;

  static String get driftDbPath => kIsWeb ? driftDbFilename : join(FilesystemSvc.appDocDir.path, driftDbFilename);

  static Completer<void> initComplete = _newInitCompleter();

  static Completer<void> _newInitCompleter() {
    final c = Completer<void>();
    // Prevent unhandled-error zone crashes if init fails before any caller awaits waitForInit().
    c.future.ignore();
    return c;
  }

  /// Resolves which storage engine should be activated for this [init] call.
  static Future<DatabaseStorageEngine> _resolveStorageEngine({
    Object? driftIsolateConnectPort,
    AppDatabase? testOverride,
    DatabaseStorageEngine? engineOverride,
  }) async {
    if (kIsWeb) return DatabaseStorageEngine.drift;
    if (testOverride != null) return DatabaseStorageEngine.drift;
    if (engineOverride != null) return engineOverride;
    if (driftIsolateConnectPort != null) return DatabaseStorageEngine.drift;

    final hasPrefs = GetIt.I.isRegistered<SharedPreferencesService>();
    if (!hasPrefs) return DatabaseStorageEngine.drift;

    final persisted = DatabaseStorageEngine.fromKey(PrefsSvc.database.getStorageEngine());
    if (persisted != null) return persisted;

    final hasLegacyObx = await hasLegacyObjectBoxStore(appDocPath);
    final migrationMarkedComplete = PrefsSvc.database.getDriftMigrationComplete();
    final hasDriftDb = await driftDatabaseExists(driftDbPath);

    final DatabaseStorageEngine resolved;
    if (hasLegacyObx && !migrationMarkedComplete && !hasDriftDb) {
      resolved = DatabaseStorageEngine.objectbox;
    } else {
      resolved = DatabaseStorageEngine.drift;
    }

    if (!isIsolate) {
      await PrefsSvc.database.setStorageEngine(resolved.key);
    }
    return resolved;
  }

  /// Initializes the active database engine and registers all repositories + [TaskRunner] in GetIt.
  ///
  /// When [driftIsolateConnectPort] is provided (inside `GlobalIsolate` / `IncrementalSyncIsolate`
  /// while running on Drift), attaches directly to the main isolate's persistent `DriftIsolate`
  /// instead of opening a new pool. When running on ObjectBox, worker isolates attach directly
  /// to the main isolate's open ObjectBox store via `Store.attach`.
  static Future<void> init({
    DriftConnectionMode mode = DriftConnectionMode.sharedIsolate,
    Object? driftIsolateConnectPort,
    AppDatabase? testOverride,
    DatabaseStorageEngine? engineOverride,
    String? objectboxDirOverride,
  }) async {
    if (isInitialized && testOverride == null) {
      if (!initComplete.isCompleted) initComplete.complete();
      return;
    }

    if (_initInFlight != null && testOverride == null) {
      return _initInFlight!;
    }

    final future = _initInternal(
      mode: mode,
      driftIsolateConnectPort: driftIsolateConnectPort,
      testOverride: testOverride,
      engineOverride: engineOverride,
      objectboxDirOverride: objectboxDirOverride,
    );
    if (testOverride == null) {
      _initInFlight = future;
    }
    try {
      await future;
    } finally {
      if (identical(_initInFlight, future)) {
        _initInFlight = null;
      }
    }
  }

  static Future<void> _initInternal({
    DriftConnectionMode mode = DriftConnectionMode.sharedIsolate,
    Object? driftIsolateConnectPort,
    AppDatabase? testOverride,
    DatabaseStorageEngine? engineOverride,
    String? objectboxDirOverride,
  }) async {
    if (initComplete.isCompleted) {
      initComplete = _newInitCompleter();
    }

    try {
      final engine = await _resolveStorageEngine(
        driftIsolateConnectPort: driftIsolateConnectPort,
        testOverride: testOverride,
        engineOverride: engineOverride,
      );

      if (engine == DatabaseStorageEngine.objectbox) {
        final store = await openObjectBoxStore(
          appDocPath: objectboxDirOverride != null ? '' : appDocPath,
          directoryOverride: objectboxDirOverride,
        );
        _objectBoxStore = store;
        _db = null;
        activeEngine = DatabaseStorageEngine.objectbox;
        registerObjectBoxRepositories(store);
        Logger.info("ObjectBox database opened", tag: "Database");
      } else {
        final AppDatabase database;
        if (testOverride != null) {
          database = testOverride;
        } else if (driftIsolateConnectPort != null && !kIsWeb) {
          Logger.info("Attaching to existing DriftIsolate...", tag: "Database");
          database = await AppDatabase.attach(driftIsolateConnectPort);
        } else {
          final path = driftDbPath;
          Logger.info("Opening Drift database ($path)...", tag: "Database");
          final effectiveMode = (mode == DriftConnectionMode.sharedIsolate && !kIsWeb && !isIsolate)
              ? DriftConnectionMode.sharedIsolate
              : DriftConnectionMode.directBackground;
          database = await AppDatabase.open(
            dbPath: path,
            mode: effectiveMode,
          );
        }

        _db = database;
        _objectBoxStore = null;
        activeEngine = DatabaseStorageEngine.drift;
        registerDriftRepositories(database);

        final backend = database.connectionInfo?.backendDescription ?? 'unknown';
        Logger.info("Drift database opened (backend: $backend)", tag: "Database");
        if (database.connectionInfo != null && database.connectionInfo!.missingWebFeatures.isNotEmpty) {
          Logger.warn(
            "Drift web missing features: ${database.connectionInfo!.missingWebFeatures.join(', ')}",
            tag: "Database",
          );
        }
      }

      // Setup only ever runs on main, so only main may clear an unfinished setup DB.
      bool setupFinished = false;
      if (GetIt.I.isRegistered<SettingsService>()) {
        await SettingsSvc.initCompleted.future;
        setupFinished = SettingsSvc.settings.finishedSetup.value;
      }

      final hasPrefs = GetIt.I.isRegistered<SharedPreferencesService>();
      final setupFinished2 = hasPrefs ? PrefsSvc.database.getFinishedSetup() : false;
      Logger.info(
        "Database init (${activeEngine.key}): SettingsSvc.finishedSetup = $setupFinished, "
        "PrefsSvc.finishedSetup = $setupFinished2",
        tag: "Database",
      );

      if (!setupFinished && !isIsolate && testOverride == null && objectboxDirOverride == null) {
        Logger.warn("Clearing messaging data because setup is not finished...", tag: "Database");
        await resetMessagingData();
      }

      if (hasPrefs) {
        await PrefsSvc.database.setDbVersion(version);
      }
      if (!isIsolate && hasPrefs && isSnap && testOverride == null && objectboxDirOverride == null) {
        await _migrateSnapPathsIfNeeded();
      }
      if (!isIsolate && (hasPrefs || (testOverride == null && objectboxDirOverride == null))) {
        await seedThemes();
      }
    } catch (e, s) {
      Logger.error("Failed to initialize database!", error: e, trace: s, tag: "Database");
      if (!initComplete.isCompleted) {
        initComplete.completeError(e, s);
      }
      rethrow;
    }

    if (!initComplete.isCompleted) {
      initComplete.complete();
    }
  }

  static Future<void> waitForInit() async {
    await initComplete.future;
  }

  /// Executes [action] inside an atomic transaction on the active database backend.
  ///
  /// Delegates to the registered [DatabaseTransactionRunner] in GetIt when present,
  /// falling back to the initialized Drift database instance.
  static Future<T> runInTransaction<T>(Future<T> Function() action) {
    if (GetIt.I.isRegistered<DatabaseTransactionRunner>()) {
      return GetIt.I<DatabaseTransactionRunner>().runInTransaction(action);
    }
    final instance = _db;
    if (instance != null) {
      return instance.transaction(action);
    }
    throw StateError('Database.init() has not completed yet');
  }

  /// Updates persisted snap file paths (chat custom avatars + settings paths) after a snap
  /// moves media files from its revisioned app-doc folder to `$SNAP_USER_COMMON` (PR #3592).
  /// Runs once across whichever storage engine (Drift or ObjectBox) is active.
  static Future<void> _migrateSnapPathsIfNeeded() async {
    if (PrefsSvc.admin.get('snapPathsMigrated') == true) return;
    try {
      final chats = await ChatRepo.getAllChats();
      final updatedChats = <Chat>[];
      for (final chat in chats) {
        final currentPath = chat.customAvatarPath;
        if (currentPath == null) continue;
        final moved = FilesystemSvc.movedSnapPath(currentPath);
        if (moved != currentPath) {
          chat.customAvatarPath = moved;
          updatedChats.add(chat);
        }
      }
      if (updatedChats.isNotEmpty) {
        await Database.runInTransaction(() async {
          for (final chat in updatedChats) {
            await ChatRepo.upsertChat(chat, updateFields: {ChatUpdateField.customAvatarPath});
          }
        });
      }

      if (GetIt.I.isRegistered<SettingsService>()) {
        final settings = SettingsSvc.settings;
        for (final (key, path) in [
          ('userAvatarPath', settings.userAvatarPath),
          ('sendSoundPath', settings.sendSoundPath),
          ('receiveSoundPath', settings.receiveSoundPath),
          ('desktopNotificationSoundPath', settings.desktopNotificationSoundPath),
        ]) {
          if (path.value == null) continue;
          final moved = FilesystemSvc.movedSnapPath(path.value!);
          if (moved != path.value) {
            path.value = moved;
            await PrefsSvc.admin.setString(key, moved);
          }
        }
      }

      await PrefsSvc.admin.setBool('snapPathsMigrated', true);
    } catch (e, s) {
      Logger.error("Failed to migrate snap paths!", error: e, trace: s, tag: "Database");
    }
  }

  /// Seeds or refreshes built-in preset themes in the active database.
  static Future<void> seedThemes() async {
    try {
      final isFirstRun = await ThemeRepo.isEmpty();
      final storedThemesVersion = PrefsSvc.database.getThemesVersion();
      final needsReseed = isFirstRun || storedThemesVersion < Database.themesVersion;
      if (isFirstRun) {
        await PrefsSvc.theme.setSelectedThemes(
          darkTheme: "OLED Dark",
          lightTheme: "Bright White",
        );
      }
      if (needsReseed) {
        await ThemeRepo.bulkUpsertThemes(ThemesService.defaultThemes);
        await PrefsSvc.database.setThemesVersion(Database.themesVersion);
      }
    } catch (e, s) {
      Logger.error("Failed to seed themes!", error: e, trace: s, tag: "Database");
    }
  }

  /// Wipes every table/box in the active database, including themes and FCM data.
  static Future<void> reset() async {
    if (activeEngine == DatabaseStorageEngine.objectbox) {
      if (_objectBoxStore == null) return;
      await resetObjectBoxAll(_objectBoxStore!);
      return;
    }
    if (_db == null) return;
    await _db!.resetAll();
  }

  /// Wipes messaging-scoped data (attachments, chats, contactsV2, handles, messages, custom groups),
  /// preserving settings, themes, and FCM data.
  static Future<void> resetMessagingData() async {
    if (activeEngine == DatabaseStorageEngine.objectbox) {
      if (_objectBoxStore == null) return;
      await resetObjectBoxMessagingData(_objectBoxStore!);
      return;
    }
    if (_db == null) return;
    await _db!.resetMessagingData();
  }

  /// Gracefully drains and stops background worker isolates (`GlobalIsolate` and
  /// `IncrementalSyncIsolate`) so they release any open DB handles and respawn
  /// against the new engine on next use.
  static Future<void> stopBackgroundIsolates() async {
    if (GetIt.I.isRegistered<GlobalIsolate>()) {
      await GetIt.I<GlobalIsolate>().drainAndStop(rejectNewRequests: true);
    }
    if (GetIt.I.isRegistered<IncrementalSyncIsolate>()) {
      await GetIt.I<IncrementalSyncIsolate>().drainAndStop(rejectNewRequests: true);
    }
  }

  /// Switches the running app to [targetEngine] after a migration or Start Fresh flow.
  ///
  /// Stops background isolates, closes the current database and unregisters its
  /// repositories, persists [targetEngine] (and marks Drift migration complete when
  /// switching to Drift), and initializes [targetEngine] via [init].
  static Future<void> switchStorageEngine(DatabaseStorageEngine targetEngine) async {
    await stopBackgroundIsolates();
    await close();

    if (GetIt.I.isRegistered<SharedPreferencesService>()) {
      await PrefsSvc.database.setStorageEngine(targetEngine.key);
      if (targetEngine == DatabaseStorageEngine.drift) {
        await PrefsSvc.database.setDriftMigrationComplete(true);
      }
    }

    await init(engineOverride: targetEngine);
  }

  /// Convenience alias for [switchStorageEngine] targeting [DatabaseStorageEngine.drift].
  static Future<void> switchToDriftAfterMigration() => switchStorageEngine(DatabaseStorageEngine.drift);

  /// Closes the active database backend and resets initialization state (used by migration / tests).
  static Future<void> close() async {
    _initInFlight = null;
    if (_objectBoxStore != null) {
      await unregisterObjectBoxRepositories(store: _objectBoxStore, closeStore: true);
      _objectBoxStore = null;
    }
    if (_db != null) {
      await unregisterDriftRepositories(closeDb: true);
      _db = null;
    }
    initComplete = _newInitCompleter();
  }
}
