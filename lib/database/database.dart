import 'dart:async';

import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart';

/// Lifecycle manager for the unified Drift (SQLite) database across Android, Desktop, and Web.
class Database {
  static int version = 1;

  /// Bump this whenever preset theme definitions change (colors, font sizes,
  /// etc.) to force existing installs to re-seed preset themes on next launch.
  static int themesVersion = 6;

  static AppDatabase? _db;
  static AppDatabase get db {
    final instance = _db;
    if (instance == null) {
      throw StateError('Database.init() has not completed yet');
    }
    return instance;
  }

  static bool get isInitialized => _db != null;

  static String get appDocPath => kIsWeb ? '' : FilesystemSvc.appDocDir.path;

  static String get driftDbPath => kIsWeb ? driftDbFilename : join(FilesystemSvc.appDocDir.path, driftDbFilename);

  static Completer<void> initComplete = Completer<void>();

  /// Initializes the unified Drift database and registers all repositories + [TaskRunner] in GetIt.
  ///
  /// When [driftIsolateConnectPort] is provided (inside `GlobalIsolate` / `IncrementalSyncIsolate`),
  /// attaches directly to the main isolate's persistent `DriftIsolate` instead of opening a new pool.
  static Future<void> init({
    bool enableIsolateSharing = true,
    Object? driftIsolateConnectPort,
    AppDatabase? testOverride,
  }) async {
    if (_db != null && testOverride == null) {
      if (!initComplete.isCompleted) initComplete.complete();
      return;
    }

    try {
      final AppDatabase database;
      if (testOverride != null) {
        database = testOverride;
      } else if (driftIsolateConnectPort != null && !kIsWeb) {
        Logger.info("Attaching to existing DriftIsolate...", tag: "Database");
        database = await AppDatabase.attach(driftIsolateConnectPort);
      } else {
        final path = driftDbPath;
        Logger.info("Opening Drift database ($path)...", tag: "Database");
        database = await AppDatabase.open(
          dbPath: path,
          enableIsolateSharing: enableIsolateSharing && !kIsWeb && !isIsolate,
        );
      }

      _db = database;
      registerDriftRepositories(database);

      final backend = database.connectionInfo?.backendDescription ?? 'unknown';
      Logger.info("Drift database opened (backend: $backend)", tag: "Database");
      if (database.connectionInfo != null && database.connectionInfo!.missingWebFeatures.isNotEmpty) {
        Logger.warn(
          "Drift web missing features: ${database.connectionInfo!.missingWebFeatures.join(', ')}",
          tag: "Database",
        );
      }

      // Setup only ever runs on main, so only main may clear an unfinished setup DB.
      bool setupFinished = false;
      if (GetIt.I.isRegistered<SettingsService>()) {
        await SettingsSvc.initCompleted.future;
        setupFinished = SettingsSvc.settings.finishedSetup.value;
      }

      final setupFinished2 = PrefsSvc.database.getFinishedSetup();
      Logger.info(
        "Database init: SettingsSvc.finishedSetup = $setupFinished, PrefsSvc.finishedSetup = $setupFinished2",
        tag: "Database",
      );

      if (!setupFinished && !isIsolate && testOverride == null) {
        Logger.warn("Clearing messaging data because setup is not finished...", tag: "Database");
        await database.resetMessagingData();
      }

      await PrefsSvc.database.setDbVersion(version);
      if (!isIsolate) {
        await seedThemes();
      }
    } catch (e, s) {
      Logger.error("Failed to initialize Drift database!", error: e, trace: s, tag: "Database");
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

  /// Seeds or refreshes built-in preset themes in Drift.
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

  /// Wipes every Drift table, including themes and FCM data.
  static Future<void> reset() async {
    if (_db == null) return;
    await _db!.resetAll();
  }

  /// Wipes messaging-scoped data (attachments, chats, contactsV2, handles, messages, custom groups),
  /// preserving settings, themes, and FCM data.
  static Future<void> resetMessagingData() async {
    if (_db == null) return;
    await _db!.resetMessagingData();
  }

  /// Closes the current Drift database and resets initialization state (used by migration / tests).
  static Future<void> close() async {
    if (_db == null) return;
    await unregisterDriftRepositories(closeDb: true);
    _db = null;
    initComplete = Completer<void>();
  }
}
