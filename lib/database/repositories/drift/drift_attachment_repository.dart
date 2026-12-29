import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for persisted [Attachment] rows.
class DriftAttachmentRepository implements AttachmentRepository {
  final AppDatabase _db;

  DriftAttachmentRepository(this._db);

  @override
  Future<Attachment?> findById(int id) async {
    final row = await (_db.select(_db.attachmentsTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : attachmentFromRow(row);
  }

  @override
  Future<Attachment?> findByGuid(String guid) async {
    final row = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.equals(guid))).getSingleOrNull();
    return row == null ? null : attachmentFromRow(row);
  }

  @override
  Future<List<Attachment>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    final results = <Attachment>[];
    for (final chunk in chunkList(guids.toSet().toList())) {
      final rows = await (_db.select(_db.attachmentsTable)..where((t) => t.guid.isIn(chunk))).get();
      for (final row in rows) {
        results.add(attachmentFromRow(row));
      }
    }
    return results;
  }

  @override
  Future<List<Attachment>> findByDescriptor(AttachmentQueryDescriptor? descriptor) async {
    final query = _db.select(_db.attachmentsTable);
    if (descriptor != null) {
      final expr = _buildDescriptorExpression(descriptor, _db.attachmentsTable);
      if (expr != null) {
        query.where((_) => expr);
      }
    }
    final rows = await query.get();
    return [for (final row in rows) attachmentFromRow(row)];
  }

  @override
  Future<List<int>> findIdsByDescriptor(AttachmentQueryDescriptor? descriptor) async {
    final query = _db.selectOnly(_db.attachmentsTable)..addColumns([_db.attachmentsTable.id]);
    if (descriptor != null) {
      final expr = _buildDescriptorExpression(descriptor, _db.attachmentsTable);
      if (expr != null) {
        query.where(expr);
      }
    }
    final rows = await query.get();
    return [for (final row in rows) ?row.read(_db.attachmentsTable.id)];
  }

  @override
  Future<List<Attachment>> findByMessageId(int messageId) async {
    final rows =
        await (_db.select(_db.attachmentsTable)
              ..where((t) => t.messageId.equals(messageId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return [for (final row in rows) attachmentFromRow(row)];
  }

  @override
  Future<Map<int, List<Attachment>>> findByMessageIds(List<int> messageIds) async {
    if (messageIds.isEmpty) return const {};
    final grouped = <int, List<Attachment>>{};
    for (final chunk in chunkList(messageIds.toSet().toList())) {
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

  @override
  Future<List<Attachment>> findForChat(int chatId, {String? mimeTypePrefix, int? limit, int? offset}) async {
    final joinQuery = _db.select(_db.attachmentsTable).join([
      innerJoin(_db.messagesTable, _db.messagesTable.id.equalsExp(_db.attachmentsTable.messageId)),
    ])..where(_db.messagesTable.chatId.equals(chatId) & _db.messagesTable.dateDeleted.isNull());

    if (mimeTypePrefix != null && mimeTypePrefix.isNotEmpty) {
      joinQuery.where(
        _db.attachmentsTable.mimeType.lower().like(
          '${escapeSqlLike(mimeTypePrefix.toLowerCase())}%',
          escapeChar: r'\',
        ),
      );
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

  @override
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

  @override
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

      final updatesById = <int, AttachmentsTableCompanion>{};
      final insertsByGuid = <String, AttachmentsTableCompanion>{};
      final guidlessInserts = <Attachment>[];

      for (final attachment in attachments) {
        final guid = attachment.guid;
        if (guid == null) {
          guidlessInserts.add(attachment);
          continue;
        }

        final existing = existingByGuid[guid];
        if (existing != null) {
          final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? existing.messageId;
          updatesById[existing.id] = attachmentToCompanion(
            attachment,
            includeId: false,
          ).copyWith(messageId: Value(effectiveMessageId));
          attachment.id = existing.id;
          existingByGuid[guid] = (id: existing.id, messageId: effectiveMessageId);
        } else {
          final prevInsert = insertsByGuid[guid];
          final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? prevInsert?.messageId.value;
          insertsByGuid[guid] = attachmentToCompanion(
            attachment,
            includeId: false,
          ).copyWith(messageId: Value(effectiveMessageId));
        }
      }

      if (updatesById.isNotEmpty) {
        final entries = updatesById.entries.toList();
        for (final chunk in chunkList(entries)) {
          await _db.batch((b) {
            for (final entry in chunk) {
              b.update(_db.attachmentsTable, entry.value, where: (t) => t.id.equals(entry.key));
            }
          });
        }
      }

      if (insertsByGuid.isNotEmpty) {
        final companions = insertsByGuid.values.toList();
        for (final chunk in chunkList(companions)) {
          await _db.batch((b) {
            b.insertAll(_db.attachmentsTable, chunk);
          });
        }
        final insertedIdsByGuid = <String, int>{};
        for (final chunk in chunkList(insertsByGuid.keys.toList())) {
          final query = _db.selectOnly(_db.attachmentsTable)
            ..addColumns([_db.attachmentsTable.id, _db.attachmentsTable.guid])
            ..where(_db.attachmentsTable.guid.isIn(chunk));
          final rows = await query.get();
          for (final row in rows) {
            final id = row.read(_db.attachmentsTable.id);
            final guid = row.read(_db.attachmentsTable.guid);
            if (id != null && guid != null) {
              insertedIdsByGuid[guid] = id;
            }
          }
        }
        for (final attachment in attachments) {
          if (attachment.guid != null && insertedIdsByGuid.containsKey(attachment.guid)) {
            attachment.id = insertedIdsByGuid[attachment.guid!];
          }
        }
      }

      for (final attachment in guidlessInserts) {
        if (attachment.id != null && attachment.id! > 0) {
          final existing = await (_db.select(
            _db.attachmentsTable,
          )..where((t) => t.id.equals(attachment.id!))).getSingleOrNull();
          if (existing != null) {
            final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? existing.messageId;
            final companion = attachmentToCompanion(
              attachment,
              includeId: false,
            ).copyWith(messageId: Value(effectiveMessageId));
            await (_db.update(_db.attachmentsTable)..where((t) => t.id.equals(existing.id))).write(companion);
            continue;
          }
        }
        final newId = await _db
            .into(_db.attachmentsTable)
            .insert(attachmentToCompanion(attachment, includeId: false));
        attachment.id = newId;
      }
    });

    return attachments;
  }

  @override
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

  @override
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

  @override
  Future<void> markDownloaded(String guid, bool isDownloaded) async {
    await (_db.update(
      _db.attachmentsTable,
    )..where((t) => t.guid.equals(guid))).write(AttachmentsTableCompanion(isDownloaded: Value(isDownloaded)));
  }

  @override
  Future<void> deleteByGuid(String guid) async {
    await (_db.delete(_db.attachmentsTable)..where((t) => t.guid.equals(guid))).go();
  }

  @override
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

  Expression<bool>? _buildDescriptorExpression(AttachmentQueryDescriptor descriptor, $AttachmentsTableTable t) {
    if (descriptor.conditions.isEmpty) return null;

    Expression<bool> result = _buildConditionExpression(descriptor.conditions.first, t);
    for (int i = 1; i < descriptor.conditions.length; i++) {
      final expr = _buildConditionExpression(descriptor.conditions[i], t);
      result = descriptor.logic == AttachmentQueryLogic.and ? (result & expr) : (result | expr);
    }
    return result;
  }

  Expression<bool> _buildConditionExpression(AttachmentQueryCondition condition, $AttachmentsTableTable t) {
    switch (condition.field) {
      case AttachmentQueryField.id:
        return _buildIntExpression(t.id, condition.operator, condition.value);
      case AttachmentQueryField.originalROWID:
        return _buildIntExpression(t.originalRowid, condition.operator, condition.value);
      case AttachmentQueryField.guid:
        return _buildStringExpression(t.guid, condition.operator, condition.value);
      case AttachmentQueryField.uti:
        return _buildStringExpression(t.uti, condition.operator, condition.value);
      case AttachmentQueryField.mimeType:
        return _buildStringExpression(t.mimeType, condition.operator, condition.value);
      case AttachmentQueryField.isOutgoing:
        return _buildBoolExpression(t.isOutgoing, condition.operator, condition.value);
      case AttachmentQueryField.transferName:
        return _buildStringExpression(t.transferName, condition.operator, condition.value);
      case AttachmentQueryField.totalBytes:
        return _buildIntExpression(t.totalBytes, condition.operator, condition.value);
      case AttachmentQueryField.height:
        return _buildIntExpression(t.height, condition.operator, condition.value);
      case AttachmentQueryField.width:
        return _buildIntExpression(t.width, condition.operator, condition.value);
      case AttachmentQueryField.hasLivePhoto:
        return _buildBoolExpression(t.hasLivePhoto, condition.operator, condition.value);
    }
  }

  Expression<bool> _buildIntExpression(
    GeneratedColumn<int> column,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return column.equals(value as int);
      case AttachmentQueryOperator.notEquals:
        return column.equals(value as int).not();
      case AttachmentQueryOperator.greaterThan:
        return column.isBiggerThanValue(value as int);
      case AttachmentQueryOperator.lessThan:
        return column.isSmallerThanValue(value as int);
      case AttachmentQueryOperator.greaterOrEqual:
        return column.isBiggerOrEqualValue(value as int);
      case AttachmentQueryOperator.lessOrEqual:
        return column.isSmallerOrEqualValue(value as int);
      case AttachmentQueryOperator.between:
        final values = value as List;
        return column.isBetweenValues(values[0] as int, values[1] as int);
      case AttachmentQueryOperator.oneOf:
        final vals = List<int>.from(value as List).toSet().toList();
        if (vals.isEmpty) return const Constant(false);
        return chunkList(vals).map((c) => column.isIn(c)).reduce((a, b) => a | b);
      case AttachmentQueryOperator.notOneOf:
        final vals = List<int>.from(value as List).toSet().toList();
        if (vals.isEmpty) return const Constant(true);
        return chunkList(vals).map((c) => column.isNotIn(c)).reduce((a, b) => a & b);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for int fields');
    }
  }

  Expression<bool> _buildStringExpression(
    GeneratedColumn<String> column,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    final lowered = column.lower();
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return lowered.equals((value as String).toLowerCase());
      case AttachmentQueryOperator.notEquals:
        return lowered.equals((value as String).toLowerCase()).not();
      case AttachmentQueryOperator.contains:
        return lowered.like('%${escapeSqlLike((value as String).toLowerCase())}%', escapeChar: r'\');
      case AttachmentQueryOperator.startsWith:
        return lowered.like('${escapeSqlLike((value as String).toLowerCase())}%', escapeChar: r'\');
      case AttachmentQueryOperator.endsWith:
        return lowered.like('%${escapeSqlLike((value as String).toLowerCase())}', escapeChar: r'\');
      case AttachmentQueryOperator.oneOf:
        final loweredValues = List<String>.from(value as List).map((e) => e.toLowerCase()).toSet().toList();
        if (loweredValues.isEmpty) return const Constant(false);
        return chunkList(loweredValues).map((c) => lowered.isIn(c)).reduce((a, b) => a | b);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for string fields');
    }
  }

  Expression<bool> _buildBoolExpression(
    GeneratedColumn<bool> column,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return column.equals(value as bool);
      case AttachmentQueryOperator.notEquals:
        return column.isNotValue(value as bool);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for bool fields');
    }
  }
}
