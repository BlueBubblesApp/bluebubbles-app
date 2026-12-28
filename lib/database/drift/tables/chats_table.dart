import 'package:drift/drift.dart';

/// Drift table definition for persisted chat conversations (`chats`).
///
/// Mirrors every persisted field on the domain `Chat` entity; timestamps are stored
/// as nullable Unix epoch milliseconds (`IntColumn`) for lossless cross-platform fidelity.
@DataClassName('ChatRow')
class ChatsTable extends Table {
  @override
  String get tableName => 'chats';

  IntColumn get id => integer().autoIncrement()();

  TextColumn get guid => text().unique()();

  TextColumn get chatIdentifier => text().nullable()();

  TextColumn get displayName => text().nullable()();

  IntColumn get style => integer().nullable()();

  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();

  IntColumn get pinIndex => integer().nullable()();

  BoolColumn get hasUnreadMessage => boolean().withDefault(const Constant(false))();

  TextColumn get muteType => text().nullable()();

  TextColumn get muteArgs => text().nullable()();

  BoolColumn get autoSendReadReceipts => boolean().nullable()();

  BoolColumn get autoSendTypingIndicators => boolean().nullable()();

  TextColumn get textFieldText => text().nullable()();

  TextColumn get textFieldRuns => text().nullable()();

  TextColumn get textFieldAttachmentsJson => text().withDefault(const Constant('[]'))();

  /// Foreign key to the latest message row; uses a raw SQL constraint to break
  /// the cyclic Dart import between `ChatsTable` and `MessagesTable`.
  IntColumn get latestMessageId =>
      integer().nullable().customConstraint('NULL REFERENCES messages(id) ON DELETE SET NULL')();

  /// Sort-key timestamp of the latest message in Unix epoch milliseconds.
  IntColumn get latestMessageDate => integer().nullable()();

  /// Soft-delete timestamp in Unix epoch milliseconds.
  IntColumn get dateDeleted => integer().nullable()();

  BoolColumn get lockChatName => boolean().withDefault(const Constant(false))();

  BoolColumn get lockChatIcon => boolean().withDefault(const Constant(false))();

  TextColumn get lastReadMessageGuid => text().nullable()();

  TextColumn get customThemeLight => text().nullable()();

  TextColumn get customThemeDark => text().nullable()();

  TextColumn get customAvatarPath => text().nullable()();

  TextColumn get customBackgroundPath => text().nullable()();

  TextColumn get wallpaperType => text().nullable()();

  TextColumn get dynamicWallpaperId => text().nullable()();

  TextColumn get dynamicWallpaperConfig => text().nullable()();

  TextColumn get knownGroupPhotoGuid => text().nullable()();
}
