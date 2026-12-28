import 'package:drift/drift.dart';

import 'chats_table.dart';

/// Drift table definition for persisted messages (`messages`).
///
/// Mirrors every persisted field on the domain `Message` entity; all date fields
/// are stored as nullable Unix epoch milliseconds (`IntColumn`) and structured
/// payloads are stored as JSON text columns.
@DataClassName('MessageRow')
class MessagesTable extends Table {
  @override
  String get tableName => 'messages';

  IntColumn get id => integer().autoIncrement()();

  IntColumn get originalRowid => integer().nullable()();

  TextColumn get guid => text().nullable().unique()();

  /// Owning chat foreign key (nullable because orphaned preview messages can briefly exist before chat attach).
  IntColumn get chatId => integer().nullable().references(ChatsTable, #id, onDelete: KeyAction.cascade)();

  /// Server-side sender handle ROWID (legacy fallback).
  IntColumn get handleId => integer().nullable()();

  /// Local foreign key to the sender's handle row; uses a raw SQL constraint to avoid cross-module table imports.
  IntColumn get handleFk => integer().nullable().customConstraint('NULL REFERENCES handles(id) ON DELETE SET NULL')();

  IntColumn get otherHandle => integer().nullable()();

  /// Plain text content of the message (stored in SQL column `text`; Dart getter avoids colliding with `Table.text()`).
  TextColumn get messageText => text().named('text').nullable()();

  TextColumn get subject => text().nullable()();

  TextColumn get country => text().nullable()();

  /// Creation timestamp in Unix epoch milliseconds.
  IntColumn get dateCreated => integer().nullable()();

  /// Read timestamp in Unix epoch milliseconds.
  IntColumn get dateRead => integer().nullable()();

  /// Delivery timestamp in Unix epoch milliseconds.
  IntColumn get dateDelivered => integer().nullable()();

  BoolColumn get isDelivered => boolean().withDefault(const Constant(false))();

  BoolColumn get isFromMe => boolean().withDefault(const Constant(false))();

  BoolColumn get hasDdResults => boolean().withDefault(const Constant(false))();

  /// Played timestamp (audio/video/effects) in Unix epoch milliseconds.
  IntColumn get datePlayed => integer().nullable()();

  BoolColumn get hasEffectPlayed => boolean().withDefault(const Constant(false))();

  IntColumn get itemType => integer().nullable()();

  TextColumn get groupTitle => text().nullable()();

  IntColumn get groupActionType => integer().nullable()();

  TextColumn get balloonBundleId => text().nullable()();

  TextColumn get associatedMessageGuid => text().nullable()();

  IntColumn get associatedMessagePart => integer().nullable()();

  TextColumn get associatedMessageType => text().nullable()();

  TextColumn get associatedMessageEmoji => text().nullable()();

  TextColumn get expressiveSendStyleId => text().nullable()();

  IntColumn get scheduleType => integer().nullable()();

  IntColumn get scheduleState => integer().nullable()();

  BoolColumn get hasAttachments => boolean().withDefault(const Constant(false))();

  BoolColumn get hasReactions => boolean().withDefault(const Constant(false))();

  /// Soft-delete timestamp in Unix epoch milliseconds.
  IntColumn get dateDeleted => integer().nullable()();

  TextColumn get threadOriginatorGuid => text().nullable()();

  TextColumn get threadOriginatorPart => text().nullable()();

  BoolColumn get bigEmoji => boolean().nullable()();

  BoolColumn get hasApplePayloadData => boolean().withDefault(const Constant(false))();

  /// Last edit/retraction timestamp in Unix epoch milliseconds.
  IntColumn get dateEdited => integer().nullable()();

  BoolColumn get wasDeliveredQuietly => boolean().withDefault(const Constant(false))();

  BoolColumn get didNotifyRecipient => boolean().withDefault(const Constant(false))();

  BoolColumn get isBookmarked => boolean().withDefault(const Constant(false))();

  IntColumn get error => integer().withDefault(const Constant(0))();

  TextColumn get errorMessage => text().nullable()();

  TextColumn get attributedBodyJson => text().nullable()();

  TextColumn get messageSummaryInfoJson => text().nullable()();

  TextColumn get payloadDataJson => text().nullable()();

  TextColumn get metadataJson => text().nullable()();
}
