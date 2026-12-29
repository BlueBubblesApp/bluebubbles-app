import 'package:drift/drift.dart';

import 'messages_table.dart';

/// Drift table definition for persisted message attachments (`attachments`).
///
/// Mirrors every persisted field on the domain `Attachment` entity; transient
/// fields (`bytes`, `originalGuid`, hydrated `message`) are excluded.
@DataClassName('AttachmentRow')
class AttachmentsTable extends Table {
  @override
  String get tableName => 'attachments';

  IntColumn get id => integer().autoIncrement()();

  IntColumn get originalRowid => integer().nullable()();

  TextColumn get guid => text().nullable().unique()();

  IntColumn get messageId => integer().nullable().references(MessagesTable, #id, onDelete: KeyAction.cascade)();

  TextColumn get uti => text().nullable()();

  TextColumn get mimeType => text().nullable()();

  BoolColumn get isOutgoing => boolean().nullable()();

  TextColumn get transferName => text().nullable()();

  IntColumn get totalBytes => integer().nullable()();

  IntColumn get height => integer().nullable()();

  IntColumn get width => integer().nullable()();

  TextColumn get webUrl => text().nullable()();

  BoolColumn get hasLivePhoto => boolean().withDefault(const Constant(false))();

  BoolColumn get isDownloaded => boolean().withDefault(const Constant(false))();

  TextColumn get metadataJson => text().nullable()();

  TextColumn get exifJson => text().nullable()();

  TextColumn get stickerPlacementJson => text().nullable()();
}
