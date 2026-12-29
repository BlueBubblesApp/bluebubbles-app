import 'package:bluebubbles/services/backend/settings/shared_preferences_service.dart';

class SharedPreferencesDatabaseActions {
  static const String _finishedSetupKey = 'finishedSetup';
  static const String _dbVersionKey = 'dbVersion';
  static const String _themesVersionKey = 'themesVersion';
  static const String _useCustomPathKey = 'use-custom-path';
  static const String _customPathKey = 'custom-path';
  static const String _chatlessMessageRepairKey = 'chatlessMessageRepairDone';

  final SharedPreferencesService service;

  SharedPreferencesDatabaseActions(this.service);

  bool getFinishedSetup() => service.i.getBool(_finishedSetupKey) ?? false;

  int? getDbVersion() => service.i.getInt(_dbVersionKey);

  Future<void> setDbVersion(int version) => service.i.setInt(_dbVersionKey, version);

  int getThemesVersion() => service.i.getInt(_themesVersionKey) ?? 0;

  Future<void> setThemesVersion(int version) => service.i.setInt(_themesVersionKey, version);

  bool getChatlessMessageRepairDone() => service.i.getBool(_chatlessMessageRepairKey) ?? false;

  Future<void> setChatlessMessageRepairDone() => service.i.setBool(_chatlessMessageRepairKey, true);

  bool shouldUseCustomPath() => service.i.getBool(_useCustomPathKey) == true;

  String? getCustomPath() => service.i.getString(_customPathKey);

  Future<void> clearCustomPathConfig() async {
    await service.i.remove(_useCustomPathKey);
    await service.i.remove(_customPathKey);
  }

  static const String _serverV2MigrationsKey = 'serverV2MigrationsVersion';
  int getServerV2MigrationsVersion() => service.i.getInt(_serverV2MigrationsKey) ?? 0;

  Future<void> setServerV2MigrationsVersion(int version) => service.i.setInt(_serverV2MigrationsKey, version);

  static const String _driftMigrationCompleteKey = 'driftMigrationComplete';
  bool getDriftMigrationComplete() => service.i.getBool(_driftMigrationCompleteKey) ?? false;

  Future<void> setDriftMigrationComplete(bool value) => service.i.setBool(_driftMigrationCompleteKey, value);

  static const String _storageEngineKey = 'databaseStorageEngine';
  String? getStorageEngine() => service.i.getString(_storageEngineKey);

  Future<void> setStorageEngine(String? engine) =>
      engine == null ? service.i.remove(_storageEngineKey) : service.i.setString(_storageEngineKey, engine);

  static const String _startFreshResyncOnlyKey = 'startFreshResyncOnly';
  bool getStartFreshResyncOnly() => service.i.getBool(_startFreshResyncOnlyKey) ?? false;

  Future<void> setStartFreshResyncOnly(bool value) =>
      value ? service.i.setBool(_startFreshResyncOnlyKey, true) : service.i.remove(_startFreshResyncOnlyKey);
}
