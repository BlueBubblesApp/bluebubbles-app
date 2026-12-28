import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:drift/drift.dart';

/// Drift repository for persisted [Attachment] rows.
class AttachmentRepository {
  final AppDatabase _db;

  AttachmentRepository(this._db);

  /// Looks up an attachment by primary key [id].
  Future<Attachment?> findById(int id) async {
    final row = await (_db.select(_db.attachmentsTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : attachmentFromRow(row);
  }

  /// Looks up an attachment by unique [guid].
  Future<Attachment?> findByGuid(String guid) async {
    final row = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.equals(guid))).getSingleOrNull();
    return row == null ? null : attachmentFromRow(row);
  }

  /// Batch-fetches attachments matching any guid in [guids].
  Future<List<Attachment>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    final results = <Attachment>[];
    for (final chunk in chunkList(guids)) {
      final rows = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.isIn(chunk))).get();
      for (final row in rows) {
        results.add(attachmentFromRow(row));
      }
    }
    return results;
  }

  /// Returns all attachments belonging to [messageId], ordered by `id ASC`.
  Future<List<Attachment>> findByMessageId(int messageId) async {
    final rows =
        await (_db.select(_db.attachmentsTable)
              ..where((t) => t.messageId.equals(messageId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return [for (final row in rows) attachmentFromRow(row)];
  }

  /// Batch-fetches attachments for [messageIds], grouped by `messageId` and ordered by `id ASC`.
  Future<Map<int, List<Attachment>>> findByMessageIds(List<int> messageIds) async {
    if (messageIds.isEmpty) return const {};
    final grouped = <int, List<Attachment>>{};
    for (final chunk in chunkList(messageIds)) {
      final rows =
          await (_db.select(_db.attachmentsTable)
                ..where((t) => t.messageId.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      for (final row in rows) {
        final mid = row.messageId;
        if (mid != null) {
          (grouped[mid] ??= <Attachment>[]).add(attachmentFromRow(row));
        }
      }
    }
    return grouped;
  }

  /// Returns attachments belonging to non-deleted messages in [chatId], optionally filtered by
  /// [mimeTypePrefix] (e.g. `'image/'`, `'video/'`), ordered newest message first, with parent [Attachment.message] hydrated.
  Future<List<Attachment>> findForChat(int chatId, {String? mimeTypePrefix, int? limit, int? offset}) async {
    final joinQuery = _db.select(_db.attachmentsTable).join([
      innerJoin(_db.messagesTable, _db.messagesTable.id.equalsExp(_db.attachmentsTable.messageId)),
    ])..where(_db.messagesTable.chatId.equals(chatId) & _db.messagesTable.dateDeleted.isNull());

    if (mimeTypePrefix != null && mimeTypePrefix.isNotEmpty) {
      joinQuery.where(_db.attachmentsTable.mimeType.like('$mimeTypePrefix%'));
    }

    joinQuery.orderBy([OrderingTerm.desc(_db.messagesTable.dateCreated), OrderingTerm.desc(_db.attachmentsTable.id)]);

    if (limit != null || offset != null) {
      joinQuery.limit(limit ?? -1, offset: offset);
    }

    final joinedRows = await joinQuery.get();
    return [
      for (final row in joinedRows)
        attachmentFromRow(
          row.readTable(_db.attachmentsTable),
          message: messageFromRow(row.readTable(_db.messagesTable)),
        ),
    ];
  }

  /// Inserts or updates [attachment] (matched by `guid`, or `id` when `guid` is null) and returns
  /// the saved [Attachment] with its assigned `id`.
  Future<Attachment> upsertAttachment(Attachment attachment) async {
    final savedId = await _db.transaction(() async {
      AttachmentRow? existing;
      if (attachment.guid != null) {
        existing = await (_db.select(
          _db.attachmentsTable,
        )..where((t) => t.guid.equals(attachment.guid!))).getSingleOrNull();
      } else if (attachment.id != null && attachment.id! > 0) {
        existing = await (_db.select(
          _db.attachmentsTable,
        )..where((t) => t.id.equals(attachment.id!))).getSingleOrNull();
      }

      if (existing != null) {
        final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? existing.messageId;
        final companion = attachmentToCompanion(
          attachment,
          includeId: false,
        ).copyWith(messageId: Value(effectiveMessageId));
        await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(existing!.id))).write(companion);
        return existing.id;
      }

      return _db.into(_db.attachmentsTable).insert(attachmentToCompanion(attachment, includeId: false));
    });

    attachment.id = savedId;
    return (await findById(savedId))!;
  }

  /// Upserts [attachments] inside a single transaction, preserving existing `messageId` links when omitted
  /// on incoming updates and assigning each attachment's persisted `id`.
  Future<List<Attachment>> bulkUpsertAttachments(List<Attachment> attachments) async {
    if (attachments.isEmpty) return const [];

    await _db.transaction(() async {
      final guids = <String>{for (final a in attachments) ?a.guid}.toList();
      final existingByGuid = <String, ({int id, int? messageId})>{};

      for (final chunk in chunkList(guids)) {
        final query = _db.selectOnly(_db.attachmentsTable)
          ..addColumns([_db.attachmentsTable.id, _db.attachmentsTable.guid, _db.attachmentsTable.messageId])
          ..where(_db.attachmentsTable.guid.isIn(chunk));
        final rows = await query.get();
        for (final row in rows) {
          final id = row.read(_db.attachmentsTable.id);
          final guid = row.read(_db.attachmentsTable.guid);
          if (id != null && guid != null) {
            existingByGuid[guid] = (id: id, messageId: row.read(_db.attachmentsTable.messageId));
          }
        }
      }

      for (final attachment in attachments) {
        final existing = attachment.guid == null ? null : existingByGuid[attachment.guid!];
        if (existing != null) {
          final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? existing.messageId;
          final companion = attachmentToCompanion(
            attachment,
            includeId: false,
          ).copyWith(messageId: Value(effectiveMessageId));
          await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(existing.id))).write(companion);
          attachment.id = existing.id;
          existingByGuid[attachment.guid!] = (id: existing.id, messageId: effectiveMessageId);
        } else {
          final newId = await _db
              .into(_db.attachmentsTable)
              .insert(attachmentToCompanion(attachment, includeId: false));
          attachment.id = newId;
          if (attachment.guid != null) {
            existingByGuid[attachment.guid!] = (id: newId, messageId: attachment.messageId ?? attachment.message?.id);
          }
        }
      }
    });

    return attachments;
  }

  /// Replaces the persisted attachment row with [oldGuid] (e.g. a `temp-...` guid) in-place with [replacement],
  /// preserving `id`, `messageId`, local dimensions/metadata, and sticky flags (`hasLivePhoto`, `isOutgoing`, `isDownloaded`).
  ///
  /// Handles race conditions where [replacement.guid] was already persisted under another row by merging into
  /// the existing target row and removing the stale [oldGuid] row.
  /// Returns `null` if no row with [oldGuid] exists.
  Future<Attachment?> replaceAttachment(String oldGuid, Attachment replacement) async {
    final targetId = await _db.transaction(() async {
      final existing = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.equals(oldGuid))).getSingleOrNull();
      if (existing == null) return null;

      AttachmentRow? conflicting;
      if (replacement.guid != null && replacement.guid != oldGuid) {
        conflicting = await (_db.select(
          _db.attachmentsTable,
        )..where((t) => t.guid.equals(replacement.guid!))).getSingleOrNull();
      }

      if (conflicting != null && conflicting.id != existing.id) {
        final companion = _mergedReplacementCompanion(base: conflicting, fallback: existing, replacement: replacement);
        await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(conflicting!.id))).write(companion);
        await (_db.delete(_db.attachmentsTable)..where((t) => t.id.equals(existing.id))).go();
        return conflicting.id;
      }

      final companion = _mergedReplacementCompanion(base: existing, fallback: existing, replacement: replacement);
      await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(existing.id))).write(companion);
      return existing.id;
    });

    if (targetId == null) return null;
    replacement.id = targetId;
    return findById(targetId);
  }

  /// Renames persisted attachment rows still stored under an old guid in [oldToNewGuid] to their new guid.
  ///
  /// When a row already exists under the new guid, transfers missing `messageId`/downloaded state from the stale
  /// row and removes the duplicate stale row.
  /// Returns a map of `oldGuid -> newGuid` entries that were actually adopted in the database.
  Future<Map<String, String>> adoptRekeyedGuids(Map<String, String> oldToNewGuid) async {
    final renamed = <String, String>{
      for (final entry in oldToNewGuid.entries)
        if (entry.key.isNotEmpty && entry.value.isNotEmpty && entry.key != entry.value) entry.key: entry.value,
    };
    if (renamed.isEmpty) return const {};

    return _db.transaction(() async {
      final staleRows = <AttachmentRow>[];
      for (final chunk in chunkList(renamed.keys.toList())) {
        final rows = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.isIn(chunk))).get();
        staleRows.addAll(rows);
      }
      if (staleRows.isEmpty) return const <String, String>{};

      final existingTargets = <String, AttachmentRow>{};
      final targetGuids = staleRows.map((r) => renamed[r.guid]!).toSet().toList();
      for (final chunk in chunkList(targetGuids)) {
        final rows = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.isIn(chunk))).get();
        for (final row in rows) {
          if (row.guid != null) {
            existingTargets[row.guid!] = row;
          }
        }
      }

      final adopted = <String, String>{};
      for (final stale in staleRows) {
        final oldGuid = stale.guid!;
        final newGuid = renamed[oldGuid]!;
        final current = existingTargets[newGuid];

        if (current != null && current.id != stale.id) {
          final needsMessage = current.messageId == null && stale.messageId != null;
          final needsDownloaded = !current.isDownloaded && stale.isDownloaded;
          if (needsMessage || needsDownloaded) {
            await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(current.id))).write(
              AttachmentsTableCompanion(
                messageId: needsMessage ? Value(stale.messageId) : const Value.absent(),
                isDownloaded: needsDownloaded ? const Value(true) : const Value.absent(),
              ),
            );
          }
          await (_db.delete(_db.attachmentsTable)..where((t) => t.id.equals(stale.id))).go();
          adopted[oldGuid] = newGuid;
          continue;
        }

        await (_db.update(
          _db.attachmentsTable,
        )..where((t) => t.id.equals(stale.id))).write(AttachmentsTableCompanion(guid: Value(newGuid)));
        existingTargets[newGuid] = stale.copyWith(guid: Value(newGuid));
        adopted[oldGuid] = newGuid;
      }

      return adopted;
    });
  }

  /// Marks the attachment identified by [guid] as downloaded or not downloaded.
  Future<void> markDownloaded(String guid, bool isDownloaded) async {
    await (_db.update(
      _db.attachmentsTable,
    )..where((t) => t.guid.equals(guid))).write(AttachmentsTableCompanion(isDownloaded: Value(isDownloaded)));
  }

  /// Permanently deletes the attachment identified by [guid].
  Future<void> deleteByGuid(String guid) async {
    await (_db.delete(_db.attachmentsTable)..where((t) => t.guid.equals(guid))).go();
  }

  /// Permanently deletes all attachments with primary keys in [ids].
  Future<void> deleteByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    await _db.transaction(() async {
      for (final chunk in chunkList(ids)) {
        await (_db.delete(_db.attachmentsTable)..where((t) => t.id.isIn(chunk))).go();
      }
    });
  }

  AttachmentsTableCompanion _mergedReplacementCompanion({
    required AttachmentRow base,
    required AttachmentRow fallback,
    required Attachment replacement,
  }) {
    final effectiveMessageId = replacement.messageId ?? replacement.message?.id ?? base.messageId ?? fallback.messageId;
    final effectiveWidth = (replacement.width != null && replacement.width! > 0)
        ? replacement.width
        : (base.width ?? fallback.width);
    final effectiveHeight = (replacement.height != null && replacement.height! > 0)
        ? replacement.height
        : (base.height ?? fallback.height);
    final effectiveMetadataJson = encodeJsonMap(replacement.metadata) ?? base.metadataJson ?? fallback.metadataJson;
    final effectiveExifJson = encodeJsonMap(replacement.exif) ?? base.exifJson ?? fallback.exifJson;
    final effectiveStickerJson =
        encodeJsonMap(replacement.stickerPlacement) ?? base.stickerPlacementJson ?? fallback.stickerPlacementJson;

    return AttachmentsTableCompanion(
      guid: Value(replacement.guid ?? base.guid),
      originalRowid: Value(replacement.originalROWID ?? base.originalRowid),
      messageId: Value(effectiveMessageId),
      uti: Value(replacement.uti ?? base.uti),
      mimeType: Value(replacement.mimeType ?? base.mimeType),
      isOutgoing: Value(replacement.isOutgoing == true || base.isOutgoing == true || fallback.isOutgoing == true),
      transferName: Value(replacement.transferName ?? base.transferName),
      totalBytes: Value(replacement.totalBytes ?? base.totalBytes),
      height: Value(effectiveHeight),
      width: Value(effectiveWidth),
      webUrl: Value(replacement.webUrl ?? base.webUrl),
      hasLivePhoto: Value(replacement.hasLivePhoto || base.hasLivePhoto || fallback.hasLivePhoto),
      isDownloaded: Value(replacement.isDownloaded || base.isDownloaded || fallback.isDownloaded),
      metadataJson: Value(effectiveMetadataJson),
      exifJson: Value(effectiveExifJson),
      stickerPlacementJson: Value(effectiveStickerJson),
    );
  }
}
