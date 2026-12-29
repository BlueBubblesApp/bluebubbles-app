/// Logical tables/collections tracked in [MigrationResult.migratedCounts]
/// and verified by `StorageMigrationWriter.verifyCounts`.
enum MigrationTable {
  fcmData('fcm_data'),
  themes('themes'),
  handles('handles'),
  contactsV2('contacts_v2'),
  contactHandles('contact_handles'),
  chats('chats'),
  chatHandles('chat_handles'),
  messages('messages'),
  attachments('attachments'),
  customGroups('custom_groups'),
  customGroupChats('custom_group_chats');

  const MigrationTable(this.tableName);
  final String tableName;
}

/// Ordered stages emitted during an ObjectBox -> Drift database migration.
enum MigrationStage {
  opening,
  fcmData,
  themes,
  handles,
  contacts,
  chats,
  messages,
  attachments,
  latestMessages,
  customGroups,
  rebuildingSearchIndex,
  verifying,
  finalizing,
  done,
  failed,
}

/// Snapshot of progress reported during an ObjectBox -> Drift migration.
class MigrationProgress {
  final MigrationStage stage;
  final String label;
  final int completedItems;
  final int totalItems;

  /// Overall migration completion fraction clamped to `[0.0, 1.0]`.
  final double overallFraction;

  const MigrationProgress({
    required this.stage,
    required this.label,
    this.completedItems = 0,
    this.totalItems = 0,
    required this.overallFraction,
  });

  @override
  String toString() =>
      'MigrationProgress(stage: ${stage.name}, label: "$label", '
      'completed: $completedItems/$totalItems, fraction: ${(overallFraction * 100).toStringAsFixed(1)}%)';
}

/// Final outcome of an ObjectBox -> Drift migration attempt.
class MigrationResult {
  final bool success;

  /// Migrated row counts keyed by [MigrationTable] (empty on failure).
  final Map<MigrationTable, int> migratedCounts;

  /// Human-readable error message when [success] is `false`.
  final String? error;

  /// Stack trace captured when [success] is `false`.
  final StackTrace? stackTrace;

  const MigrationResult({required this.success, this.migratedCounts = const {}, this.error, this.stackTrace});

  @override
  String toString() => success
      ? 'MigrationResult(success: true, migratedCounts: $migratedCounts)'
      : 'MigrationResult(success: false, error: $error)';
}
