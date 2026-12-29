import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';
import 'package:bluebubbles/services/backend/descriptors/attachment_query_descriptor.dart';

/// Native ObjectBox repository for persisted [Attachment] rows.
class ObjectBoxAttachmentRepository implements AttachmentRepository {
  final Store _store;

  ObjectBoxAttachmentRepository(this._store);

  Box<obx.Attachment> get _attachmentBox => _store.box<obx.Attachment>();
  Box<obx.Message> get _messageBox => _store.box<obx.Message>();

  @override
  Future<Attachment?> findById(int id) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _attachmentBox.get(id);
      return row == null ? null : attachmentFromObx(row);
    });
  }

  @override
  Future<Attachment?> findByGuid(String guid) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _findRawByGuid(guid);
      return row == null ? null : attachmentFromObx(row);
    });
  }

  @override
  Future<List<Attachment>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    return _store.runInTransaction(TxMode.read, () {
      final query = _attachmentBox.query(Attachment_.guid.oneOf(guids.toSet().toList())).build();
      final List<obx.Attachment> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return [for (final row in rows) attachmentFromObx(row)];
    });
  }

  @override
  Future<List<Attachment>> findByDescriptor(AttachmentQueryDescriptor? descriptor) async {
    return _store.runInTransaction(TxMode.read, () {
      final cond = descriptor == null ? null : _buildDescriptorCondition(descriptor);
      final query = _attachmentBox.query(cond).build();
      final List<obx.Attachment> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return [for (final row in rows) attachmentFromObx(row)];
    });
  }

  @override
  Future<List<int>> findIdsByDescriptor(AttachmentQueryDescriptor? descriptor) async {
    return _store.runInTransaction(TxMode.read, () {
      final cond = descriptor == null ? null : _buildDescriptorCondition(descriptor);
      final query = _attachmentBox.query(cond).build();
      try {
        return query.findIds();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<List<Attachment>> findByMessageId(int messageId) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _attachmentBox.query(Attachment_.message.equals(messageId))..order(Attachment_.id);
      final query = builder.build();
      final List<obx.Attachment> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return [for (final row in rows) attachmentFromObx(row)];
    });
  }

  @override
  Future<Map<int, List<Attachment>>> findByMessageIds(List<int> messageIds) async {
    if (messageIds.isEmpty) return const {};
    return _store.runInTransaction(TxMode.read, () {
      final uniqueIds = messageIds.toSet().toList();
      final messages = _messageBox.getMany(uniqueIds).whereType<obx.Message>();
      final grouped = <int, List<Attachment>>{};
      for (final msg in messages) {
        final mid = msg.id;
        if (mid == null) continue;
        final atts = attachmentsForObxMessage(msg);
        if (atts.isNotEmpty) {
          grouped[mid] = atts;
        }
      }
      return grouped;
    });
  }

  @override
  Future<List<Attachment>> findForChat(int chatId, {String? mimeTypePrefix, int? limit, int? offset}) async {
    return _store.runInTransaction(TxMode.read, () {
      final Condition<obx.Attachment>? attCond = (mimeTypePrefix != null && mimeTypePrefix.isNotEmpty)
          ? Attachment_.mimeType.startsWith(mimeTypePrefix, caseSensitive: false)
          : null;

      final builder = _attachmentBox.query(attCond);
      builder.link(Attachment_.message, Message_.chat.equals(chatId).and(Message_.dateDeleted.isNull()));
      final query = builder.build();
      final List<obx.Attachment> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      if (rows.isEmpty) return const [];

      final msgIds = <int>{
        for (final r in rows)
          if (r.message.targetId > 0) r.message.targetId,
      }.toList();
      final msgById = <int, obx.Message>{};
      if (msgIds.isNotEmpty) {
        for (final msg in _messageBox.getMany(msgIds).whereType<obx.Message>()) {
          if (msg.id != null) {
            msgById[msg.id!] = msg;
          }
        }
      }

      rows.sort((a, b) {
        final aDate = msgById[a.message.targetId]?.dateCreated?.millisecondsSinceEpoch;
        final bDate = msgById[b.message.targetId]?.dateCreated?.millisecondsSinceEpoch;
        if (aDate != bDate) {
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          final cmp = bDate.compareTo(aDate);
          if (cmp != 0) return cmp;
        }
        return (b.id ?? 0).compareTo(a.id ?? 0);
      });

      final start = (offset != null && offset > 0) ? offset : 0;
      if (start >= rows.length) return const [];
      final List<obx.Attachment> sliced;
      if (limit == null || limit < 0) {
        sliced = start == 0 ? rows : rows.sublist(start);
      } else {
        final end = (start + limit < rows.length) ? start + limit : rows.length;
        sliced = rows.sublist(start, end);
      }

      return [
        for (final row in sliced)
          attachmentFromObx(
            row,
            message: msgById[row.message.targetId] == null ? null : messageFromObx(msgById[row.message.targetId]!),
          ),
      ];
    });
  }

  @override
  Future<Attachment> upsertAttachment(Attachment attachment) async {
    final savedId = _store.runInTransaction(TxMode.write, () {
      obx.Attachment? existing;
      if (attachment.guid != null) {
        existing = _findRawByGuid(attachment.guid!);
      } else if (attachment.id != null && attachment.id! > 0) {
        existing = _attachmentBox.get(attachment.id!);
      }

      if (existing != null) {
        final effectiveMessageId =
            attachment.messageId ?? attachment.message?.id ?? _targetOrNull(existing.message.targetId);
        final updated = attachmentToObx(attachment, id: existing.id!, messageId: effectiveMessageId);
        return _attachmentBox.put(updated);
      }

      return _attachmentBox.put(attachmentToObx(attachment, id: 0));
    });

    attachment.id = savedId;
    return (await findById(savedId))!;
  }

  @override
  Future<List<Attachment>> bulkUpsertAttachments(List<Attachment> attachments) async {
    if (attachments.isEmpty) return const [];

    _store.runInTransaction(TxMode.write, () {
      final guids = <String>{for (final a in attachments) ?a.guid}.toList();
      final existingByGuid = <String, ({int id, int? messageId})>{};

      if (guids.isNotEmpty) {
        final query = _attachmentBox.query(Attachment_.guid.oneOf(guids)).build();
        try {
          for (final row in query.find()) {
            final id = row.id;
            final guid = row.guid;
            if (id != null && guid != null) {
              existingByGuid[guid] = (id: id, messageId: _targetOrNull(row.message.targetId));
            }
          }
        } finally {
          query.close();
        }
      }

      for (final attachment in attachments) {
        final existing = attachment.guid == null ? null : existingByGuid[attachment.guid!];
        if (existing != null) {
          final effectiveMessageId = attachment.messageId ?? attachment.message?.id ?? existing.messageId;
          _attachmentBox.put(attachmentToObx(attachment, id: existing.id, messageId: effectiveMessageId));
          attachment.id = existing.id;
          existingByGuid[attachment.guid!] = (id: existing.id, messageId: effectiveMessageId);
        } else if (attachment.guid == null && attachment.id != null && attachment.id! > 0) {
          final existingById = _attachmentBox.get(attachment.id!);
          if (existingById != null) {
            final effectiveMessageId =
                attachment.messageId ?? attachment.message?.id ?? _targetOrNull(existingById.message.targetId);
            _attachmentBox.put(attachmentToObx(attachment, id: existingById.id!, messageId: effectiveMessageId));
            attachment.id = existingById.id!;
          } else {
            final newId = _attachmentBox.put(attachmentToObx(attachment, id: 0));
            attachment.id = newId;
          }
        } else {
          final newId = _attachmentBox.put(attachmentToObx(attachment, id: 0));
          attachment.id = newId;
          if (attachment.guid != null) {
            existingByGuid[attachment.guid!] = (
              id: newId,
              messageId: attachment.messageId ?? attachment.message?.id,
            );
          }
        }
      }
    });

    return attachments;
  }

  @override
  Future<Attachment?> replaceAttachment(String oldGuid, Attachment replacement) async {
    final targetId = _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(oldGuid);
      if (existing == null) return null;

      obx.Attachment? conflicting;
      if (replacement.guid != null && replacement.guid != oldGuid) {
        conflicting = _findRawByGuid(replacement.guid!);
      }

      if (conflicting != null && conflicting.id != existing.id) {
        final merged = _buildMergedReplacement(
          id: conflicting.id!,
          base: conflicting,
          fallback: existing,
          replacement: replacement,
        );
        _attachmentBox.put(merged);
        _attachmentBox.remove(existing.id!);
        return conflicting.id!;
      }

      final merged = _buildMergedReplacement(
        id: existing.id!,
        base: existing,
        fallback: existing,
        replacement: replacement,
      );
      _attachmentBox.put(merged);
      return existing.id!;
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

    return _store.runInTransaction(TxMode.write, () {
      final staleQuery = _attachmentBox.query(Attachment_.guid.oneOf(renamed.keys.toList())).build();
      final List<obx.Attachment> staleRows;
      try {
        staleRows = staleQuery.find();
      } finally {
        staleQuery.close();
      }
      if (staleRows.isEmpty) return const <String, String>{};

      final targetGuids = staleRows.map((r) => renamed[r.guid]!).toSet().toList();
      final existingTargets = <String, obx.Attachment>{};
      final targetQuery = _attachmentBox.query(Attachment_.guid.oneOf(targetGuids)).build();
      try {
        for (final row in targetQuery.find()) {
          if (row.guid != null) {
            existingTargets[row.guid!] = row;
          }
        }
      } finally {
        targetQuery.close();
      }

      final adopted = <String, String>{};
      for (final stale in staleRows) {
        final oldGuid = stale.guid!;
        final newGuid = renamed[oldGuid]!;
        final current = existingTargets[newGuid];

        if (current != null && current.id != stale.id) {
          final needsMessage = current.message.targetId <= 0 && stale.message.targetId > 0;
          final needsDownloaded = !current.isDownloaded && stale.isDownloaded;
          if (needsMessage || needsDownloaded) {
            if (needsMessage) {
              current.message.targetId = stale.message.targetId;
            }
            if (needsDownloaded) {
              current.isDownloaded = true;
            }
            _attachmentBox.put(current);
          }
          _attachmentBox.remove(stale.id!);
          adopted[oldGuid] = newGuid;
          continue;
        }

        stale.guid = newGuid;
        _attachmentBox.put(stale);
        existingTargets[newGuid] = stale;
        adopted[oldGuid] = newGuid;
      }

      return adopted;
    });
  }

  @override
  Future<void> markDownloaded(String guid, bool isDownloaded) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null) return;
      existing.isDownloaded = isDownloaded;
      _attachmentBox.put(existing);
    });
  }

  @override
  Future<void> deleteByGuid(String guid) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _findRawByGuid(guid);
      if (existing == null || existing.id == null) return;
      _attachmentBox.remove(existing.id!);
    });
  }

  @override
  Future<void> deleteByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    _store.runInTransaction(TxMode.write, () {
      _attachmentBox.removeMany(ids);
    });
  }

  obx.Attachment? _findRawByGuid(String guid) {
    final query = _attachmentBox.query(Attachment_.guid.equals(guid)).build();
    try {
      query.limit = 1;
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  obx.Attachment _buildMergedReplacement({
    required int id,
    required obx.Attachment base,
    required obx.Attachment fallback,
    required Attachment replacement,
  }) {
    final effectiveMessageId =
        replacement.messageId ??
        replacement.message?.id ??
        _targetOrNull(base.message.targetId) ??
        _targetOrNull(fallback.message.targetId);
    final effectiveWidth = (replacement.width != null && replacement.width! > 0)
        ? replacement.width
        : (base.width ?? fallback.width);
    final effectiveHeight = (replacement.height != null && replacement.height! > 0)
        ? replacement.height
        : (base.height ?? fallback.height);
    final effectiveMetadata = replacement.metadata ?? base.metadata ?? fallback.metadata;
    final effectiveExif = replacement.exif ?? base.exif ?? fallback.exif;
    final effectiveSticker = replacement.stickerPlacement ?? base.stickerPlacement ?? fallback.stickerPlacement;

    final row = obx.Attachment(
      id: id,
      guid: replacement.guid ?? base.guid,
      originalROWID: replacement.originalROWID ?? base.originalROWID,
      uti: replacement.uti ?? base.uti,
      mimeType: replacement.mimeType ?? base.mimeType,
      isOutgoing: replacement.isOutgoing == true || base.isOutgoing == true || fallback.isOutgoing == true,
      transferName: replacement.transferName ?? base.transferName,
      totalBytes: replacement.totalBytes ?? base.totalBytes,
      height: effectiveHeight,
      width: effectiveWidth,
      webUrl: replacement.webUrl ?? base.webUrl,
      hasLivePhoto: replacement.hasLivePhoto || base.hasLivePhoto || fallback.hasLivePhoto,
      isDownloaded: replacement.isDownloaded || base.isDownloaded || fallback.isDownloaded,
      metadata: effectiveMetadata == null ? null : Map<String, dynamic>.from(effectiveMetadata),
      exif: effectiveExif == null ? null : Map<String, dynamic>.from(effectiveExif),
      stickerPlacement: effectiveSticker == null ? null : Map<String, dynamic>.from(effectiveSticker),
    );
    row.message.targetId = (effectiveMessageId != null && effectiveMessageId > 0) ? effectiveMessageId : 0;
    return row;
  }

  Condition<obx.Attachment>? _buildDescriptorCondition(AttachmentQueryDescriptor descriptor) {
    if (descriptor.conditions.isEmpty) return null;

    var result = _buildCondition(descriptor.conditions.first);
    for (int i = 1; i < descriptor.conditions.length; i++) {
      final cond = _buildCondition(descriptor.conditions[i]);
      result = descriptor.logic == AttachmentQueryLogic.and ? result.and(cond) : result.or(cond);
    }
    return result;
  }

  Condition<obx.Attachment> _buildCondition(AttachmentQueryCondition condition) {
    switch (condition.field) {
      case AttachmentQueryField.id:
        return _buildIntCondition(Attachment_.id, condition.operator, condition.value);
      case AttachmentQueryField.originalROWID:
        return _buildIntCondition(Attachment_.originalROWID, condition.operator, condition.value);
      case AttachmentQueryField.guid:
        return _buildStringCondition(Attachment_.guid, condition.operator, condition.value);
      case AttachmentQueryField.uti:
        return _buildStringCondition(Attachment_.uti, condition.operator, condition.value);
      case AttachmentQueryField.mimeType:
        return _buildStringCondition(Attachment_.mimeType, condition.operator, condition.value);
      case AttachmentQueryField.isOutgoing:
        return _buildBoolCondition(Attachment_.isOutgoing, condition.operator, condition.value);
      case AttachmentQueryField.transferName:
        return _buildStringCondition(Attachment_.transferName, condition.operator, condition.value);
      case AttachmentQueryField.totalBytes:
        return _buildIntCondition(Attachment_.totalBytes, condition.operator, condition.value);
      case AttachmentQueryField.height:
        return _buildIntCondition(Attachment_.height, condition.operator, condition.value);
      case AttachmentQueryField.width:
        return _buildIntCondition(Attachment_.width, condition.operator, condition.value);
      case AttachmentQueryField.hasLivePhoto:
        return _buildBoolCondition(Attachment_.hasLivePhoto, condition.operator, condition.value);
    }
  }

  Condition<obx.Attachment> _buildIntCondition(
    QueryIntegerProperty<obx.Attachment> property,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return property.equals(value as int);
      case AttachmentQueryOperator.notEquals:
        return property.notEquals(value as int);
      case AttachmentQueryOperator.greaterThan:
        return property.greaterThan(value as int);
      case AttachmentQueryOperator.lessThan:
        return property.lessThan(value as int);
      case AttachmentQueryOperator.greaterOrEqual:
        return property.greaterOrEqual(value as int);
      case AttachmentQueryOperator.lessOrEqual:
        return property.lessOrEqual(value as int);
      case AttachmentQueryOperator.between:
        final values = value as List;
        return property.between(values[0] as int, values[1] as int);
      case AttachmentQueryOperator.oneOf:
        return property.oneOf(List<int>.from(value as List));
      case AttachmentQueryOperator.notOneOf:
        return property.notOneOf(List<int>.from(value as List));
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for int fields');
    }
  }

  Condition<obx.Attachment> _buildStringCondition(
    QueryStringProperty<obx.Attachment> property,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return property.equals(value as String, caseSensitive: false);
      case AttachmentQueryOperator.notEquals:
        return property.notEquals(value as String, caseSensitive: false);
      case AttachmentQueryOperator.contains:
        return property.contains(value as String, caseSensitive: false);
      case AttachmentQueryOperator.startsWith:
        return property.startsWith(value as String, caseSensitive: false);
      case AttachmentQueryOperator.endsWith:
        return property.endsWith(value as String, caseSensitive: false);
      case AttachmentQueryOperator.oneOf:
        return property.oneOf(List<String>.from(value as List), caseSensitive: false);
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for string fields');
    }
  }

  Condition<obx.Attachment> _buildBoolCondition(
    QueryBooleanProperty<obx.Attachment> property,
    AttachmentQueryOperator operator,
    dynamic value,
  ) {
    switch (operator) {
      case AttachmentQueryOperator.equals:
        return property.equals(value as bool);
      case AttachmentQueryOperator.notEquals:
        return property.equals(!(value as bool)).or(property.isNull());
      default:
        throw UnsupportedError('Operator ${operator.name} not supported for bool fields');
    }
  }

  static int? _targetOrNull(int id) => id > 0 ? id : null;
}
