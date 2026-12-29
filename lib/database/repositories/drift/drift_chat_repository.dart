import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/chat_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for persisted [Chat] conversations and their participant handles.
class DriftChatRepository implements ChatRepository {
  final AppDatabase _db;

  DriftChatRepository(this._db);

  List<OrderingTerm> _activeOrdering($ChatsTableTable t) => [
    OrderingTerm.desc(t.isPinned),
    OrderingTerm(expression: t.pinIndex, mode: OrderingMode.asc, nulls: NullsOrder.last),
    OrderingTerm(expression: t.latestMessageDate, mode: OrderingMode.desc, nulls: NullsOrder.last),
  ];

  @override
  Future<List<Chat>> getActiveChats({int? limit, int? offset}) async {
    final query = _db.select(_db.chatsTable)
      ..where((t) => t.dateDeleted.isNull())
      ..orderBy([(t) => _activeOrdering(t)[0], (t) => _activeOrdering(t)[1], (t) => _activeOrdering(t)[2]]);
    if (limit != null || offset != null) {
      query.limit(limit ?? -1, offset: offset);
    }
    final rows = await query.get();
    return _hydrateChats(rows);
  }

  @override
  Future<List<Chat>> getDeletedChats() async {
    final rows =
        await (_db.select(_db.chatsTable)
              ..where((t) => t.dateDeleted.isNotNull())
              ..orderBy([(t) => OrderingTerm.desc(t.dateDeleted)]))
            .get();
    return _hydrateChats(rows);
  }

  @override
  Future<List<Chat>> getAllChats() async {
    final rows = await (_db.select(
      _db.chatsTable,
    )..orderBy([(t) => _activeOrdering(t)[0], (t) => _activeOrdering(t)[1], (t) => _activeOrdering(t)[2]])).get();
    return _hydrateChats(rows);
  }

  @override
  Future<int> countActiveChats() async {
    final countExp = _db.chatsTable.id.count();
    final query = _db.selectOnly(_db.chatsTable)
      ..addColumns([countExp])
      ..where(_db.chatsTable.dateDeleted.isNull());
    final row = await query.getSingle();
    return row.read(countExp) ?? 0;
  }

  @override
  Stream<int> watchActiveChatCount() {
    final countExp = _db.chatsTable.id.count();
    final query = _db.selectOnly(_db.chatsTable)
      ..addColumns([countExp])
      ..where(_db.chatsTable.dateDeleted.isNull());
    return query.watchSingle().map((row) => row.read(countExp) ?? 0).distinct();
  }

  @override
  Stream<Chat?> watchNewestActiveChat() {
    final query = _db.select(_db.chatsTable)
      ..where((t) => t.dateDeleted.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.id)])
      ..limit(1);
    return query.watchSingleOrNull().asyncMap((row) async {
      if (row == null) return null;
      final hydrated = await _hydrateChats([row]);
      return hydrated.firstOrNull;
    });
  }

  @override
  Future<List<Chat>> findActiveAfterId(int afterId) async {
    final rows =
        await (_db.select(_db.chatsTable)
              ..where((t) => t.dateDeleted.isNull() & t.id.isBiggerThanValue(afterId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return _hydrateChats(rows);
  }

  @override
  Future<Chat?> findById(int id) async {
    final row = await (_db.select(_db.chatsTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateChats([row]);
    return hydrated.firstOrNull;
  }

  @override
  Future<List<Chat>> findByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = <ChatRow>[];
    for (final chunk in chunkList(ids.toSet().toList())) {
      final chunkRows = await (_db.select(_db.chatsTable)..where((t) => t.id.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    if (rows.isEmpty) return const [];
    final hydrated = await _hydrateChats(rows);
    final byId = {
      for (final c in hydrated)
        if (c.id != null) c.id!: c,
    };
    return [
      for (final id in ids)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  @override
  Future<Map<int, String>> findGuidsByIds(List<int> ids) async {
    if (ids.isEmpty) return const {};
    final guidsById = <int, String>{};
    for (final chunk in chunkList(ids.toSet().toList())) {
      final rows =
          await (_db.selectOnly(_db.chatsTable)
                ..addColumns([_db.chatsTable.id, _db.chatsTable.guid])
                ..where(_db.chatsTable.id.isIn(chunk)))
              .get();
      for (final row in rows) {
        final id = row.read(_db.chatsTable.id);
        final guid = row.read(_db.chatsTable.guid);
        if (id != null && guid != null) {
          guidsById[id] = guid;
        }
      }
    }
    return guidsById;
  }

  @override
  Future<List<int>> findChatIds({List<int>? ids, int limit = 15, int offset = 0}) async {
    if (ids != null && ids.isNotEmpty) {
      final matched = <int>[];
      for (final chunk in chunkList(ids.toSet().toList())) {
        final query = _db.selectOnly(_db.chatsTable)
          ..addColumns([_db.chatsTable.id])
          ..where(_db.chatsTable.id.isIn(chunk));
        final rows = await query.get();
        for (final r in rows) {
          final id = r.read(_db.chatsTable.id);
          if (id != null) matched.add(id);
        }
      }
      matched.sort();
      if (offset >= matched.length) return const [];
      final end = (limit < 0 || offset + limit > matched.length) ? matched.length : offset + limit;
      return matched.sublist(offset, end);
    }

    final query = _db.selectOnly(_db.chatsTable)
      ..addColumns([_db.chatsTable.id])
      ..where(_db.chatsTable.dateDeleted.isNull())
      ..orderBy([OrderingTerm.desc(_db.chatsTable.latestMessageDate)])
      ..limit(limit, offset: offset);
    final rows = await query.get();
    return [for (final r in rows) ?r.read(_db.chatsTable.id)];
  }

  @override
  Future<Chat?> findByGuid(String guid) async {
    final row = await (_db.select(_db.chatsTable)..where((t) => t.guid.equals(guid))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateChats([row]);
    return hydrated.firstOrNull;
  }

  @override
  Future<Chat?> findByChatIdentifier(String identifier) async {
    final row =
        await (_db.select(_db.chatsTable)
              ..where((t) => t.chatIdentifier.equals(identifier))
              ..orderBy([
                (t) => OrderingTerm(expression: t.dateDeleted, mode: OrderingMode.asc, nulls: NullsOrder.first),
                (t) => OrderingTerm.desc(t.isPinned),
                (t) => OrderingTerm(expression: t.latestMessageDate, mode: OrderingMode.desc, nulls: NullsOrder.last),
                (t) => OrderingTerm.asc(t.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateChats([row]);
    return hydrated.firstOrNull;
  }

  @override
  Future<List<Chat>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    final rows = <ChatRow>[];
    for (final chunk in chunkList(guids.toSet().toList())) {
      final chunkRows = await (_db.select(_db.chatsTable)..where((t) => t.guid.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    return _hydrateChats(rows);
  }

  @override
  Future<List<Chat>> findByHandleAddress(String address, {bool includeDeleted = false}) async {
    final joinQuery = _db.select(_db.chatsTable).join([
      innerJoin(_db.chatHandlesTable, _db.chatHandlesTable.chatId.equalsExp(_db.chatsTable.id)),
      innerJoin(_db.handlesTable, _db.handlesTable.id.equalsExp(_db.chatHandlesTable.handleId)),
    ])..where(_db.handlesTable.address.equals(address));

    if (!includeDeleted) {
      joinQuery.where(_db.chatsTable.dateDeleted.isNull());
    }

    joinQuery.orderBy([
      OrderingTerm.desc(_db.chatsTable.isPinned),
      OrderingTerm(expression: _db.chatsTable.pinIndex, mode: OrderingMode.asc, nulls: NullsOrder.last),
      OrderingTerm(expression: _db.chatsTable.latestMessageDate, mode: OrderingMode.desc, nulls: NullsOrder.last),
    ]);

    final joinedRows = await joinQuery.get();
    final seenIds = <int>{};
    final uniqueChats = <ChatRow>[];
    for (final row in joinedRows) {
      final chatRow = row.readTable(_db.chatsTable);
      if (seenIds.add(chatRow.id)) {
        uniqueChats.add(chatRow);
      }
    }
    return _hydrateChats(uniqueChats);
  }

  @override
  Future<Chat> upsertChat(Chat chat, {Set<ChatUpdateField>? updateFields, bool syncHandles = false}) async {
    final savedId = await _db.transaction(() async {
      final existing = await (_db.select(_db.chatsTable)..where((t) => t.guid.equals(chat.guid))).getSingleOrNull();

      late final int chatId;
      if (existing == null) {
        chatId = await _db.into(_db.chatsTable).insert(chatToCompanion(chat, includeId: false));
      } else {
        chatId = existing.id;
        if (updateFields == null) {
          await (_db.update(
            _db.chatsTable,
          )..where((t) => t.id.equals(chatId))).write(chatToCompanion(chat, includeId: false));
        } else {
          final partial = _companionFromUpdateFields(chat, updateFields);
          if (partial != null) {
            await (_db.update(_db.chatsTable)..where((t) => t.id.equals(chatId))).write(partial);
          }
        }
      }

      if (syncHandles) {
        final handleIds = await _resolveOrInsertHandleIds(chat.handles);
        await _replaceHandlesInTx(chatId, handleIds);
      }

      return chatId;
    });

    chat.id = savedId;
    return (await findById(savedId))!;
  }

  @override
  Future<List<Chat>> bulkUpsertChats(List<Chat> chats) async {
    if (chats.isEmpty) return const [];

    await _db.transaction(() async {
      // Deduplicate by guid (last write wins) while keeping every input Chat for ID assignment.
      final dedupedByGuid = <String, Chat>{};
      for (final chat in chats) {
        dedupedByGuid[chat.guid] = chat;
      }

      final guids = dedupedByGuid.keys.toList();
      final existingByGuid = <String, int>{};

      for (final chunk in chunkList(guids)) {
        final query = _db.selectOnly(_db.chatsTable)
          ..addColumns([_db.chatsTable.id, _db.chatsTable.guid])
          ..where(_db.chatsTable.guid.isIn(chunk));
        final rows = await query.get();
        for (final row in rows) {
          final id = row.read(_db.chatsTable.id);
          final guid = row.read(_db.chatsTable.guid);
          if (id != null && guid != null) {
            existingByGuid[guid] = id;
          }
        }
      }

      final toUpdate = <(int, ChatsTableCompanion)>[];
      final toInsert = <ChatsTableCompanion>[];
      final insertedGuids = <String>[];

      for (final entry in dedupedByGuid.entries) {
        final existingId = existingByGuid[entry.key];
        final companion = chatToCompanion(entry.value, includeId: false);
        if (existingId != null) {
          toUpdate.add((existingId, companion));
        } else {
          toInsert.add(companion);
          insertedGuids.add(entry.key);
        }
      }

      if (toUpdate.isNotEmpty) {
        for (final chunk in chunkList(toUpdate)) {
          await _db.batch((b) {
            for (final (id, companion) in chunk) {
              b.update(_db.chatsTable, companion, where: (t) => t.id.equals(id));
            }
          });
        }
      }

      if (toInsert.isNotEmpty) {
        for (final chunk in chunkList(toInsert)) {
          await _db.batch((b) {
            b.insertAll(_db.chatsTable, chunk);
          });
        }
        for (final chunk in chunkList(insertedGuids)) {
          final query = _db.selectOnly(_db.chatsTable)
            ..addColumns([_db.chatsTable.id, _db.chatsTable.guid])
            ..where(_db.chatsTable.guid.isIn(chunk));
          final rows = await query.get();
          for (final row in rows) {
            final id = row.read(_db.chatsTable.id);
            final guid = row.read(_db.chatsTable.guid);
            if (id != null && guid != null) {
              existingByGuid[guid] = id;
            }
          }
        }
      }

      for (final chat in chats) {
        chat.id = existingByGuid[chat.guid];
      }
    });

    return chats;
  }

  @override
  Future<void> updateLatestMessage(int chatId, int? messageId, DateTime? latestDate) async {
    await (_db.update(_db.chatsTable)..where((t) => t.id.equals(chatId))).write(
      ChatsTableCompanion(
        latestMessageId: Value(messageId),
        latestMessageDate: Value(dateTimeToEpochMillis(latestDate)),
      ),
    );
  }

  @override
  Future<void> updatePinOrder(Map<int, int?> pinIndexesByChatId) async {
    if (pinIndexesByChatId.isEmpty) return;
    await _db.transaction(() async {
      for (final entry in pinIndexesByChatId.entries) {
        await (_db.update(
          _db.chatsTable,
        )..where((t) => t.id.equals(entry.key))).write(ChatsTableCompanion(pinIndex: Value(entry.value)));
      }
    });
  }

  @override
  Future<void> markAllRead(List<int> chatIds) async {
    if (chatIds.isEmpty) return;
    await _db.transaction(() async {
      for (final chunk in chunkList(chatIds)) {
        await (_db.update(
          _db.chatsTable,
        )..where((t) => t.id.isIn(chunk))).write(const ChatsTableCompanion(hasUnreadMessage: Value(false)));
      }
    });
  }

  @override
  Future<void> softDelete(String guid, DateTime deletedAt) async {
    await (_db.update(_db.chatsTable)..where((t) => t.guid.equals(guid))).write(
      ChatsTableCompanion(dateDeleted: Value(dateTimeToEpochMillis(deletedAt))),
    );
  }

  @override
  Future<void> softDeleteAndMarkRead(String guid, DateTime deletedAt) async {
    await (_db.update(_db.chatsTable)..where((t) => t.guid.equals(guid))).write(
      ChatsTableCompanion(
        dateDeleted: Value(dateTimeToEpochMillis(deletedAt)),
        hasUnreadMessage: const Value(false),
        // The row stays, so its draft would come back with the chat
        textFieldText: const Value(null),
        textFieldRuns: const Value(null),
        textFieldAttachmentsJson: const Value('[]'),
      ),
    );
  }

  @override
  Future<void> unDelete(String guid) async {
    await (_db.update(
      _db.chatsTable,
    )..where((t) => t.guid.equals(guid))).write(const ChatsTableCompanion(dateDeleted: Value(null)));
  }

  @override
  Future<void> deleteChat(int chatId) async {
    await (_db.delete(_db.chatsTable)..where((t) => t.id.equals(chatId))).go();
  }

  @override
  Future<void> clearTranscript(int chatId, {DateTime? deletedAt}) async {
    final timestamp = dateTimeToEpochMillis(deletedAt ?? DateTime.now().toUtc());
    await (_db.update(_db.messagesTable)..where((m) => m.chatId.equals(chatId) & m.dateDeleted.isNull())).write(
      MessagesTableCompanion(dateDeleted: Value(timestamp)),
    );
  }

  @override
  Future<void> setHandles(int chatId, List<int> handleIds) async {
    await _db.transaction(() => _replaceHandlesInTx(chatId, handleIds));
  }

  @override
  Future<int> linkHandleToEmptyChats(int handleId, String address) async {
    final escapedSuffix = escapeSqlLike(';-;$address');
    final matchingChatRows = await (_db.select(
      _db.chatsTable,
    )..where((t) => t.chatIdentifier.equals(address) | t.guid.like('%$escapedSuffix', escapeChar: r'\'))).get();
    int updatedChatCount = 0;
    for (final row in matchingChatRows) {
      final existingLinks = await (_db.select(
        _db.chatHandlesTable,
      )..where((t) => t.chatId.equals(row.id))).get();
      if (existingLinks.isEmpty) {
        await setHandles(row.id, [handleId]);
        updatedChatCount++;
      }
    }
    return updatedChatCount;
  }

  Future<void> _replaceHandlesInTx(int chatId, List<int> handleIds) async {
    await (_db.delete(_db.chatHandlesTable)..where((t) => t.chatId.equals(chatId))).go();
    if (handleIds.isEmpty) return;

    final seen = <int>{};
    final companions = <ChatHandlesTableCompanion>[];
    int order = 0;
    for (final handleId in handleIds) {
      if (seen.add(handleId)) {
        companions.add(ChatHandlesTableCompanion.insert(chatId: chatId, handleId: handleId, sortOrder: Value(order++)));
      }
    }

    await _db.batch((batch) {
      batch.insertAll(_db.chatHandlesTable, companions);
    });
  }

  Future<List<int>> _resolveOrInsertHandleIds(List<Handle> handles) async {
    if (handles.isEmpty) return const [];

    final candidateIds = <int>{
      for (final h in handles)
        if (h.id != null && h.id! > 0) h.id!,
    }.toList();
    final validExistingIds = <int>{};
    if (candidateIds.isNotEmpty) {
      for (final chunk in chunkList(candidateIds)) {
        final rows = await (_db.selectOnly(_db.handlesTable)
              ..addColumns([_db.handlesTable.id])
              ..where(_db.handlesTable.id.isIn(chunk)))
            .get();
        for (final row in rows) {
          final id = row.read(_db.handlesTable.id);
          if (id != null) validExistingIds.add(id);
        }
      }
    }

    final unresolvedKeys = <String>{
      for (final h in handles)
        if (h.id == null || h.id! <= 0 || !validExistingIds.contains(h.id)) h.uniqueAddressAndService,
    }.toList();

    final existingByKey = <String, int>{};
    if (unresolvedKeys.isNotEmpty) {
      for (final chunk in chunkList(unresolvedKeys)) {
        final rows = await (_db.select(_db.handlesTable)..where((t) => t.uniqueAddressAndService.isIn(chunk))).get();
        for (final row in rows) {
          existingByKey[row.uniqueAddressAndService] = row.id;
        }
      }
    }

    final resolvedIds = <int>[];
    for (final h in handles) {
      if (h.id != null && h.id! > 0 && validExistingIds.contains(h.id)) {
        resolvedIds.add(h.id!);
        continue;
      }
      final existingId = existingByKey[h.uniqueAddressAndService];
      if (existingId != null) {
        h.id = existingId;
        resolvedIds.add(existingId);
        continue;
      }
      final insertedId = await _db
          .into(_db.handlesTable)
          .insert(
            HandlesTableCompanion.insert(
              originalRowid: Value(h.originalROWID),
              uniqueAddressAndService: h.uniqueAddressAndService,
              address: h.address,
              formattedAddress: Value(h.formattedAddress),
              service: Value(h.service),
              country: Value(h.country),
              defaultEmail: Value(h.defaultEmail),
              defaultPhone: Value(h.defaultPhone),
              color: Value(h.color),
            ),
          );
      existingByKey[h.uniqueAddressAndService] = insertedId;
      h.id = insertedId;
      resolvedIds.add(insertedId);
    }

    return resolvedIds;
  }

  ChatsTableCompanion? _companionFromUpdateFields(Chat chat, Set<ChatUpdateField> fields) {
    if (fields.isEmpty) return null;

    Value<T> pick<T>(ChatUpdateField field, T value) =>
        fields.contains(field) ? Value(value) : const Value.absent();

    final updateThemes = fields.contains(ChatUpdateField.customThemes);
    final updateWallpaper = fields.contains(ChatUpdateField.wallpaperSettings);
    final updateText = fields.contains(ChatUpdateField.textFieldText);
    final updateLatest = fields.contains(ChatUpdateField.latestMessage);

    final resolvedLatestMessageId = chat.latestMessageId ?? chat.latestMessage?.id;
    final resolvedLatestDate = chat.latestMessageDate ?? chat.latestMessage?.dateCreated;

    return ChatsTableCompanion(
      chatIdentifier: pick(ChatUpdateField.chatIdentifier, chat.chatIdentifier),
      displayName: pick(ChatUpdateField.displayName, chat.displayName),
      style: pick(ChatUpdateField.style, chat.style),
      isArchived: pick(ChatUpdateField.isArchived, chat.isArchived ?? false),
      isPinned: pick(ChatUpdateField.isPinned, chat.isPinned ?? false),
      pinIndex: pick(ChatUpdateField.pinIndex, chat.pinIndex),
      hasUnreadMessage: pick(ChatUpdateField.hasUnreadMessage, chat.hasUnreadMessage ?? false),
      muteType: pick(ChatUpdateField.muteType, chat.muteType),
      muteArgs: pick(ChatUpdateField.muteArgs, chat.muteArgs),
      autoSendReadReceipts: pick(ChatUpdateField.autoSendReadReceipts, chat.autoSendReadReceipts),
      autoSendTypingIndicators: pick(ChatUpdateField.autoSendTypingIndicators, chat.autoSendTypingIndicators),
      textFieldText: updateText ? Value(chat.textFieldText) : const Value.absent(),
      textFieldRuns: updateText ? Value(chat.textFieldRuns) : const Value.absent(),
      textFieldAttachmentsJson: pick(ChatUpdateField.textFieldAttachments, encodeStringList(chat.textFieldAttachments)),
      latestMessageId: updateLatest ? Value(resolvedLatestMessageId) : const Value.absent(),
      latestMessageDate: updateLatest ? Value(dateTimeToEpochMillis(resolvedLatestDate)) : const Value.absent(),
      dateDeleted: pick(ChatUpdateField.dateDeleted, dateTimeToEpochMillis(chat.dateDeleted)),
      lockChatName: pick(ChatUpdateField.lockChatName, chat.lockChatName),
      lockChatIcon: pick(ChatUpdateField.lockChatIcon, chat.lockChatIcon),
      lastReadMessageGuid: pick(ChatUpdateField.lastReadMessageGuid, chat.lastReadMessageGuid),
      customThemeLight: updateThemes ? Value(chat.customThemeLight) : const Value.absent(),
      customThemeDark: updateThemes ? Value(chat.customThemeDark) : const Value.absent(),
      customAvatarPath: pick(ChatUpdateField.customAvatarPath, chat.customAvatarPath),
      customBackgroundPath: pick(ChatUpdateField.customBackgroundPath, chat.customBackgroundPath),
      wallpaperType: updateWallpaper ? Value(chat.wallpaperType) : const Value.absent(),
      dynamicWallpaperId: updateWallpaper ? Value(chat.dynamicWallpaperId) : const Value.absent(),
      dynamicWallpaperConfig: updateWallpaper ? Value(chat.dynamicWallpaperConfig) : const Value.absent(),
      knownGroupPhotoGuid: pick(ChatUpdateField.knownGroupPhotoGuid, chat.knownGroupPhotoGuid),
    );
  }

  /// Hydrates a batch of [ChatRow]s with `latestMessage`, ordered `handles` (and each handle's `contacts`),
  /// and `customGroupIds` using O(1) batched queries (zero N+1).
  Future<List<Chat>> _hydrateChats(List<ChatRow> rows) async {
    if (rows.isEmpty) return const [];

    final chatIds = [for (final r in rows) r.id];
    final latestMessageIds = <int>{for (final r in rows) ?r.latestMessageId}.toList();

    // 1. Batch-fetch latest messages and their attachments.
    final latestMsgRowsById = <int, MessageRow>{};
    final attachmentsByMsgId = <int, List<Attachment>>{};
    if (latestMessageIds.isNotEmpty) {
      for (final chunk in chunkList(latestMessageIds)) {
        final msgRows = await (_db.select(_db.messagesTable)..where((m) => m.id.isIn(chunk))).get();
        for (final msgRow in msgRows) {
          latestMsgRowsById[msgRow.id] = msgRow;
        }
        final attRows =
            await (_db.select(_db.attachmentsTable)
                  ..where((a) => a.messageId.isIn(chunk))
                  ..orderBy([(a) => OrderingTerm.asc(a.id)]))
                .get();
        for (final attRow in attRows) {
          final mid = attRow.messageId;
          if (mid != null) {
            (attachmentsByMsgId[mid] ??= <Attachment>[]).add(attachmentFromRow(attRow));
          }
        }
      }
    }

    // 2. Batch-fetch ordered chat_handles joined with handles.
    final handleRowsByChatId = <int, List<HandleRow>>{};
    final handleRowById = <int, HandleRow>{};
    for (final chunk in chunkList(chatIds)) {
      final joinQuery =
          _db.select(_db.chatHandlesTable).join([
              innerJoin(_db.handlesTable, _db.handlesTable.id.equalsExp(_db.chatHandlesTable.handleId)),
            ])
            ..where(_db.chatHandlesTable.chatId.isIn(chunk))
            ..orderBy([
              OrderingTerm.asc(_db.chatHandlesTable.chatId),
              OrderingTerm.asc(_db.chatHandlesTable.sortOrder),
            ]);

      final joined = await joinQuery.get();
      for (final row in joined) {
        final link = row.readTable(_db.chatHandlesTable);
        final handleRow = row.readTable(_db.handlesTable);
        (handleRowsByChatId[link.chatId] ??= <HandleRow>[]).add(handleRow);
        handleRowById[handleRow.id] = handleRow;
      }
    }

    // Fetch any latestMessage sender handles not already loaded via chat_handles.
    final missingSenderHandleIds = <int>{
      for (final msgRow in latestMsgRowsById.values)
        if (msgRow.handleFk != null && !handleRowById.containsKey(msgRow.handleFk)) msgRow.handleFk!,
    }.toList();
    if (missingSenderHandleIds.isNotEmpty) {
      for (final chunk in chunkList(missingSenderHandleIds)) {
        final extraHandles = await (_db.select(_db.handlesTable)..where((h) => h.id.isIn(chunk))).get();
        for (final handleRow in extraHandles) {
          handleRowById[handleRow.id] = handleRow;
        }
      }
    }

    // 3. Batch-fetch contact_handles joined with contacts_v2 for all collected handles.
    final contactsByHandleId = await hydrateContactsByHandleIds(_db, handleRowById.keys.toList());

    // 4. Batch-fetch custom_group_chats for all chats.
    final customGroupIdsByChatId = <int, List<int>>{};
    for (final chunk in chunkList(chatIds)) {
      final groupLinks = await (_db.select(_db.customGroupChatsTable)..where((t) => t.chatId.isIn(chunk))).get();
      for (final link in groupLinks) {
        (customGroupIdsByChatId[link.chatId] ??= <int>[]).add(link.groupId);
      }
    }

    Handle buildHandle(HandleRow row) =>
        handleFromRow(row, contacts: List<ContactV2>.of(contactsByHandleId[row.id] ?? const []));

    // 5. Assemble hydrated Chat entities in original query order.
    return [
      for (final row in rows)
        chatFromRow(
          row,
          latestMessage: row.latestMessageId == null || !latestMsgRowsById.containsKey(row.latestMessageId)
              ? null
              : () {
                  final msgRow = latestMsgRowsById[row.latestMessageId!]!;
                  final senderRow = msgRow.handleFk == null ? null : handleRowById[msgRow.handleFk!];
                  final latestMsg = messageFromRow(
                    msgRow,
                    handle: senderRow == null ? null : buildHandle(senderRow),
                    attachments: List<Attachment>.of(attachmentsByMsgId[msgRow.id] ?? const []),
                  );
                  for (final att in latestMsg.attachments) {
                    att.message = latestMsg;
                  }
                  return latestMsg;
                }(),
          handles: [for (final hRow in handleRowsByChatId[row.id] ?? const <HandleRow>[]) buildHandle(hRow)],
          customGroupIds: customGroupIdsByChatId[row.id] ?? const [],
        ),
    ];
  }
}
