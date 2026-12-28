/// Active local persistence backend selected by `Database`.
enum DatabaseStorageEngine {
  /// Unified Drift (SQLite) backend — default on Web and fresh native installs,
  /// and available via opt-in migration for legacy ObjectBox installs.
  drift('drift', 'SQLite (Drift)'),

  /// Legacy ObjectBox backend — kept for pre-existing native installs until
  /// the user opts into upgrading to SQLite (Drift).
  objectbox('objectbox', 'ObjectBox (Legacy)');

  const DatabaseStorageEngine(this.key, this.displayName);

  /// Stable persistence key stored in `SharedPreferences` and passed across isolates.
  final String key;

  /// Human-readable engine name displayed in Settings / Developer Tools.
  final String displayName;

  /// Parses a persisted storage engine [key], returning `null` if unset or unrecognized.
  static DatabaseStorageEngine? fromKey(String? key) {
    return switch (key) {
      'drift' => DatabaseStorageEngine.drift,
      'objectbox' => DatabaseStorageEngine.objectbox,
      _ => null,
    };
  }
}
