import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:drift/drift.dart';

/// Drift repository for persisted [Message] rows, full-text search (`messages_fts`),
/// and batched hydration of sender handles, attachments, and chats.
class MessageRepository {
  final AppDatabase _db;

  MessageRepository(this._db);

  /// Returns paginated messages for [chatId] ordered by `dateCreated DESC`,
  /// batch-hydrated with sender [Message.handle] and [Message.attachments].
  Future<List<Message>> getMessagesForChat(
    int chatId, {
    int limit = 25,
    int offset = 0,
    bool includeDeleted = false,
    bool includeSendLater = true,
  }) async {
    final query = _db.select(_db.messagesTable)
      ..where((t) {
        Expression<bool> expr = t.chatId.equals(chatId);
        if (!includeDeleted) {
          expr = expr & t.dateDeleted.isNull();
        }
        if (!includeSendLater) {
          expr = expr & (t.scheduleType.isNull() | t.scheduleType.isNotValue(Message.sendLaterType));
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
      ..limit(limit, offset: offset);

    final rows = await query.get();
    return _hydrateMessages(rows);
  }

  /// Looks up a single hydrated message by primary key [id].
  Future<Message?> findById(int id) async {
    final row = await (_db.select(_db.messagesTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateMessages([row]);
    return hydrated.firstOrNull;
  }

  /// Batch-fetches hydrated messages for [ids].
  Future<List<Message>> findManyByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = <MessageRow>[];
    for (final chunk in chunkList(ids)) {
      final chunkRows = await (_db.select(_db.messagesTable)..where((t) => t.id.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    return _hydrateMessages(rows);
  }

  /// Looks up a single hydrated message by unique [guid].
  Future<Message?> findByGuid(String guid) async {
    final row = await (_db.select(_db.messagesTable)..where((t) => t.guid.equals(guid))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateMessages([row]);
    return hydrated.firstOrNull;
  }

  /// Batch-fetches hydrated messages matching any guid in [guids].
  Future<List<Message>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    final rows = <MessageRow>[];
    for (final chunk in chunkList(guids)) {
      final chunkRows = await (_db.select(_db.messagesTable)..where((t) => t.guid.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    return _hydrateMessages(rows);
  }

  /// Returns the subset of [guids] that already exist in the `messages` table (lightweight, no hydration).
  Future<Set<String>> findExistingGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    final existing = <String>{};
    for (final chunk in chunkList(guids)) {
      final query = _db.selectOnly(_db.messagesTable)
        ..addColumns([_db.messagesTable.guid])
        ..where(_db.messagesTable.guid.isIn(chunk));
      final rows = await query.get();
      for (final row in rows) {
        final guid = row.read(_db.messagesTable.guid);
        if (guid != null) existing.add(guid);
      }
    }
    return existing;
  }

  /// Returns the newest non-deleted message for [chatId], excluding Send Later messages when [excludeSendLater] is true.
  Future<Message?> findLatestForChat(int chatId, {bool excludeSendLater = true}) async {
    final query = _db.select(_db.messagesTable)
      ..where((t) {
        Expression<bool> expr = t.chatId.equals(chatId) & t.dateDeleted.isNull();
        if (excludeSendLater) {
          expr = expr & (t.scheduleType.isNull() | t.scheduleType.isNotValue(Message.sendLaterType));
        }
        return expr;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
      ..limit(1);

    final row = await query.getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateMessages([row]);
    return hydrated.firstOrNull;
  }

  /// Returns all hydrated messages whose `associatedMessageGuid` equals [associatedGuid], ordered by `dateCreated ASC`.
  Future<List<Message>> findByAssociatedGuid(String associatedGuid) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where((t) => t.associatedMessageGuid.equals(associatedGuid))
              ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
            .get();
    return _hydrateMessages(rows);
  }

  /// Batch-fetches associated messages (reactions, tapbacks, stickers, app turns) for all [guids],
  /// grouped by `associatedMessageGuid` and ordered by `dateCreated ASC`.
  Future<Map<String, List<Message>>> findAssociatedMessagesForGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    final rows = <MessageRow>[];
    for (final chunk in chunkList(guids)) {
      final chunkRows =
          await (_db.select(_db.messagesTable)
                ..where((t) => t.associatedMessageGuid.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
              .get();
      rows.addAll(chunkRows);
    }

    final hydrated = await _hydrateMessages(rows);
    final grouped = <String, List<Message>>{};
    for (final msg in hydrated) {
      final key = msg.associatedMessageGuid;
      if (key != null) {
        (grouped[key] ??= <Message>[]).add(msg);
      }
    }
    return grouped;
  }

  /// Returns non-deleted messages belonging to the reply or poll thread rooted at [rootGuid],
  /// ordered by `dateCreated ASC`.
  ///
  /// Matches messages with `threadOriginatorGuid == rootGuid` (reply threads) or
  /// `associatedMessageGuid == rootGuid` when [includeAssociated] is true, and optionally includes
  /// the originator message itself when [includeOriginator] is true.
  Future<List<Message>> findByThreadOriginator(
    String rootGuid, {
    bool includeOriginator = false,
    bool includeAssociated = false,
  }) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where((t) {
                Expression<bool> match = t.threadOriginatorGuid.equals(rootGuid);
                if (includeOriginator) {
                  match = match | t.guid.equals(rootGuid);
                }
                if (includeAssociated) {
                  match = match | t.associatedMessageGuid.equals(rootGuid);
                }
                return match & t.dateDeleted.isNull();
              })
              ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
            .get();
    return _hydrateMessages(rows);
  }

  /// Returns non-deleted bookmarked messages, optionally filtered to [chatId], ordered by `dateCreated DESC`.
  Future<List<Message>> findBookmarked({int? chatId}) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where((t) {
                Expression<bool> expr = t.isBookmarked.equals(true) & t.dateDeleted.isNull();
                if (chatId != null) {
                  expr = expr & t.chatId.equals(chatId);
                }
                return expr;
              })
              ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
            .get();
    return _hydrateMessages(rows);
  }

  /// Returns Send Later messages (`scheduleType == Message.sendLaterType`), ordered by due `dateCreated ASC`.
  Future<List<Message>> findSendLaterMessages({bool includeDeleted = false}) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where((t) {
                Expression<bool> expr = t.scheduleType.equals(Message.sendLaterType);
                if (!includeDeleted) {
                  expr = expr & t.dateDeleted.isNull();
                }
                return expr;
              })
              ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
            .get();
    return _hydrateMessages(rows);
  }

  /// Returns non-deleted messages in [chatId] that contain URL previews or detected links,
  /// ordered by `dateCreated DESC`.
  Future<List<Message>> findMessagesWithLinks(int chatId, {int limit = 50, int offset = 0}) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where(
                (t) =>
                    t.chatId.equals(chatId) &
                    t.dateDeleted.isNull() &
                    (t.balloonBundleId.contains('URLBalloonProvider') |
                        (t.hasDdResults.equals(true) &
                            (t.messageText.like('%http://%') | t.messageText.like('%https://%')))),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
              ..limit(limit, offset: offset))
            .get();
    return _hydrateMessages(rows);
  }

  /// Full-text searches non-deleted messages via `messages_fts` + [sanitizeFts5Query],
  /// returning hydrated [Message]s with [Message.chat], [Message.handle], and [Message.attachments].
  Future<List<Message>> searchMessages(String query, {int? chatId, int limit = 50, int offset = 0}) async {
    final ftsQuery = sanitizeFts5Query(query);
    if (ftsQuery.isEmpty) return const [];

    final sql = StringBuffer(
      'SELECT m.* FROM messages_fts f '
      'INNER JOIN messages m ON m.id = f.rowid '
      'WHERE messages_fts MATCH ? AND m.date_deleted IS NULL ',
    );
    final variables = <Variable>[Variable.withString(ftsQuery)];

    if (chatId != null) {
      sql.write('AND m.chat_id = ? ');
      variables.add(Variable.withInt(chatId));
    }

    sql.write('ORDER BY m.date_created DESC LIMIT ? OFFSET ?');
    variables.addAll([Variable.withInt(limit), Variable.withInt(offset)]);

    final queryRows = await _db.customSelect(sql.toString(), variables: variables).get();
    final messageRows = [for (final r in queryRows) _db.messagesTable.map(r.data)];
    return _hydrateMessages(messageRows, includeChat: true);
  }

  /// Inserts or updates [message] (matched by `guid`, or `id` when `guid` is null) and returns
  /// the saved hydrated [Message] with its assigned `id`.
  Future<Message> upsertMessage(Message message) async {
    final savedId = await _db.transaction(() async {
      MessageRow? existing;
      if (message.guid != null) {
        existing = await (_db.select(_db.messagesTable)..where((t) => t.guid.equals(message.guid!))).getSingleOrNull();
      } else if (message.id != null && message.id! > 0) {
        existing = await (_db.select(_db.messagesTable)..where((t) => t.id.equals(message.id!))).getSingleOrNull();
      }

      if (existing != null) {
        final effectiveChatId = message.chatId ?? message.chat?.id ?? existing.chatId;
        final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? existing.handleFk;
        final companion = messageToCompanion(
          message,
          includeId: false,
        ).copyWith(chatId: Value(effectiveChatId), handleFk: Value(effectiveHandleFk));
        await (_db.update(_db.messagesTable)..where((t) => t.id.equals(existing!.id))).write(companion);
        return existing.id;
      }

      return _db.into(_db.messagesTable).insert(messageToCompanion(message, includeId: false));
    });

    message.id = savedId;
    return (await findById(savedId))!;
  }

  /// Upserts [messages] inside a single transaction, preserving existing `chatId`/`handleFk` when omitted
  /// on incoming updates and assigning each message's persisted `id`.
  Future<List<Message>> bulkUpsertMessages(List<Message> messages) async {
    if (messages.isEmpty) return const [];

    await _db.transaction(() async {
      final guids = <String>{for (final m in messages) ?m.guid}.toList();
      final existingByGuid = <String, ({int id, int? chatId, int? handleFk})>{};

      for (final chunk in chunkList(guids)) {
        final query = _db.selectOnly(_db.messagesTable)
          ..addColumns([
            _db.messagesTable.id,
            _db.messagesTable.guid,
            _db.messagesTable.chatId,
            _db.messagesTable.handleFk,
          ])
          ..where(_db.messagesTable.guid.isIn(chunk));
        final rows = await query.get();
        for (final row in rows) {
          final id = row.read(_db.messagesTable.id);
          final guid = row.read(_db.messagesTable.guid);
          if (id != null && guid != null) {
            existingByGuid[guid] = (
              id: id,
              chatId: row.read(_db.messagesTable.chatId),
              handleFk: row.read(_db.messagesTable.handleFk),
            );
          }
        }
      }

      for (final message in messages) {
        final existing = message.guid == null ? null : existingByGuid[message.guid!];
        if (existing != null) {
          final effectiveChatId = message.chatId ?? message.chat?.id ?? existing.chatId;
          final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? existing.handleFk;
          final companion = messageToCompanion(
            message,
            includeId: false,
          ).copyWith(chatId: Value(effectiveChatId), handleFk: Value(effectiveHandleFk));
          await (_db.update(_db.messagesTable)..where((t) => t.id.equals(existing.id))).write(companion);
          message.id = existing.id;
          existingByGuid[message.guid!] = (id: existing.id, chatId: effectiveChatId, handleFk: effectiveHandleFk);
        } else {
          final newId = await _db.into(_db.messagesTable).insert(messageToCompanion(message, includeId: false));
          message.id = newId;
          if (message.guid != null) {
            existingByGuid[message.guid!] = (
              id: newId,
              chatId: message.chatId ?? message.chat?.id,
              handleFk: message.handleFk ?? message.handle?.id,
            );
          }
        }
      }
    });

    return messages;
  }

  /// Replaces the persisted row with [oldGuid] (typically a `temp-...` guid) in-place with [replacement],
  /// preserving its local `id` so attachment and `chats.latest_message_id` foreign keys remain intact.
  ///
  /// If a row with [replacement.guid] already exists under a different `id`, merges into the existing target row,
  /// reparents attachments from the old row, and deletes the stale old row.
  /// Returns `null` if no row with [oldGuid] exists.
  Future<Message?> replaceMessage(String oldGuid, Message replacement) async {
    final targetId = await _db.transaction(() async {
      final existing = await (_db.select(_db.messagesTable)..where((t) => t.guid.equals(oldGuid))).getSingleOrNull();
      if (existing == null) return null;

      MessageRow? conflicting;
      if (replacement.guid != null && replacement.guid != oldGuid) {
        conflicting = await (_db.select(
          _db.messagesTable,
        )..where((t) => t.guid.equals(replacement.guid!))).getSingleOrNull();
      }

      if (conflicting != null && conflicting.id != existing.id) {
        final effectiveChatId = replacement.chatId ?? replacement.chat?.id ?? conflicting.chatId ?? existing.chatId;
        final effectiveHandleFk =
            replacement.handleFk ?? replacement.handle?.id ?? conflicting.handleFk ?? existing.handleFk;
        final stickyEffectPlayed =
            replacement.hasEffectPlayed || conflicting.hasEffectPlayed || existing.hasEffectPlayed;

        final companion = messageToCompanion(replacement, includeId: false).copyWith(
          chatId: Value(effectiveChatId),
          handleFk: Value(effectiveHandleFk),
          hasEffectPlayed: Value(stickyEffectPlayed),
        );
        await (_db.update(_db.messagesTable)..where((t) => t.id.equals(conflicting!.id))).write(companion);

        // Reparent any attachments and chat latestMessage pointers from the stale temp row.
        await (_db.update(_db.attachmentsTable)..where((a) => a.messageId.equals(existing.id))).write(
          AttachmentsTableCompanion(messageId: Value(conflicting.id)),
        );
        await (_db.update(_db.chatsTable)..where((c) => c.latestMessageId.equals(existing.id))).write(
          ChatsTableCompanion(latestMessageId: Value(conflicting.id)),
        );
        await (_db.delete(_db.messagesTable)..where((t) => t.id.equals(existing.id))).go();
        return conflicting.id;
      }

      final effectiveChatId = replacement.chatId ?? replacement.chat?.id ?? existing.chatId;
      final effectiveHandleFk = replacement.handleFk ?? replacement.handle?.id ?? existing.handleFk;
      final stickyEffectPlayed = replacement.hasEffectPlayed || existing.hasEffectPlayed;

      final companion = messageToCompanion(replacement, includeId: false).copyWith(
        chatId: Value(effectiveChatId),
        handleFk: Value(effectiveHandleFk),
        hasEffectPlayed: Value(stickyEffectPlayed),
      );
      await (_db.update(_db.messagesTable)..where((t) => t.id.equals(existing.id))).write(companion);
      return existing.id;
    });

    if (targetId == null) return null;
    replacement.id = targetId;
    return findById(targetId);
  }

  /// Soft-deletes the message identified by [guid] by setting `dateDeleted`.
  Future<void> softDelete(String guid, DateTime deletedAt) async {
    await (_db.update(_db.messagesTable)..where((t) => t.guid.equals(guid))).write(
      MessagesTableCompanion(dateDeleted: Value(dateTimeToEpochMillis(deletedAt))),
    );
  }

  /// Permanently deletes the message identified by [guid] (cascading attachments and updating `messages_fts`).
  Future<void> deleteByGuid(String guid) async {
    await (_db.delete(_db.messagesTable)..where((t) => t.guid.equals(guid))).go();
  }

  /// Permanently deletes all messages with primary keys in [ids].
  Future<void> deleteManyByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    await _db.transaction(() async {
      for (final chunk in chunkList(ids)) {
        await (_db.delete(_db.messagesTable)..where((t) => t.id.isIn(chunk))).go();
      }
    });
  }

  /// Marks `hasEffectPlayed = true` for the message identified by [guid].
  Future<void> setEffectPlayed(String guid) async {
    await (_db.update(
      _db.messagesTable,
    )..where((t) => t.guid.equals(guid))).write(const MessagesTableCompanion(hasEffectPlayed: Value(true)));
  }

  /// Updates `datePlayed` for the message identified by [guid].
  Future<void> setDatePlayed(String guid, DateTime played) async {
    await (_db.update(_db.messagesTable)..where((t) => t.guid.equals(guid))).write(
      MessagesTableCompanion(datePlayed: Value(dateTimeToEpochMillis(played))),
    );
  }

  /// Reassigns `handleFk` from [oldHandleId] to [newHandleId] and returns the number of updated rows.
  Future<int> relinkMessagesToHandle(int oldHandleId, int newHandleId) {
    return (_db.update(
      _db.messagesTable,
    )..where((t) => t.handleFk.equals(oldHandleId))).write(MessagesTableCompanion(handleFk: Value(newHandleId)));
  }

  /// Returns the count of messages for [chatId] (excluding soft-deleted messages by default).
  Future<int> countForChat(int chatId, {bool includeDeleted = false}) async {
    final countExp = _db.messagesTable.id.count();
    final query = _db.selectOnly(_db.messagesTable)
      ..addColumns([countExp])
      ..where(
        includeDeleted
            ? _db.messagesTable.chatId.equals(chatId)
            : _db.messagesTable.chatId.equals(chatId) & _db.messagesTable.dateDeleted.isNull(),
      );
    final row = await query.getSingle();
    return row.read(countExp) ?? 0;
  }

  /// Batch-hydrates [MessageRow]s with sender `handle` (+ contacts), `attachments`, and optionally `chat`
  /// using O(1) batched queries (zero N+1).
  Future<List<Message>> _hydrateMessages(List<MessageRow> rows, {bool includeChat = false}) async {
    if (rows.isEmpty) return const [];

    final messageIds = [for (final r in rows) r.id];
    final handleIdsToLoad = <int>{for (final r in rows) ?r.handleFk};
    final chatIdsToLoad = includeChat ? <int>{for (final r in rows) ?r.chatId}.toList() : const <int>[];

    // 1. Batch-fetch attachments for all messages.
    final attachmentsByMsgId = <int, List<Attachment>>{};
    for (final chunk in chunkList(messageIds)) {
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

    // 2. Optionally batch-fetch owning chats and their participant handles.
    final chatRowsById = <int, ChatRow>{};
    final chatHandleRowsByChatId = <int, List<HandleRow>>{};
    final handleRowById = <int, HandleRow>{};

    if (chatIdsToLoad.isNotEmpty) {
      for (final chunk in chunkList(chatIdsToLoad)) {
        final chatRows = await (_db.select(_db.chatsTable)..where((c) => c.id.isIn(chunk))).get();
        for (final chatRow in chatRows) {
          chatRowsById[chatRow.id] = chatRow;
        }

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
          final hRow = row.readTable(_db.handlesTable);
          (chatHandleRowsByChatId[link.chatId] ??= <HandleRow>[]).add(hRow);
          handleRowById[hRow.id] = hRow;
        }
      }
    }

    // 3. Batch-fetch sender handles not already fetched above.
    final remainingHandleIds = [
      for (final id in handleIdsToLoad)
        if (!handleRowById.containsKey(id)) id,
    ];
    if (remainingHandleIds.isNotEmpty) {
      for (final chunk in chunkList(remainingHandleIds)) {
        final hRows = await (_db.select(_db.handlesTable)..where((h) => h.id.isIn(chunk))).get();
        for (final hRow in hRows) {
          handleRowById[hRow.id] = hRow;
        }
      }
    }

    // 4. Batch-fetch contacts for all loaded handles.
    final contactsByHandleId = <int, List<ContactV2>>{};
    final allHandleIds = handleRowById.keys.toList();
    if (allHandleIds.isNotEmpty) {
      for (final chunk in chunkList(allHandleIds)) {
        final joinQuery =
            _db.select(_db.contactHandlesTable).join([
                innerJoin(_db.contactsV2Table, _db.contactsV2Table.id.equalsExp(_db.contactHandlesTable.contactId)),
              ])
              ..where(_db.contactHandlesTable.handleId.isIn(chunk))
              ..orderBy([OrderingTerm.asc(_db.contactsV2Table.id)]);
        final joined = await joinQuery.get();
        for (final row in joined) {
          final link = row.readTable(_db.contactHandlesTable);
          final contactRow = row.readTable(_db.contactsV2Table);
          (contactsByHandleId[link.handleId] ??= <ContactV2>[]).add(messagingContactFromRow(contactRow));
        }
      }
    }

    Handle buildHandle(HandleRow row) =>
        messagingHandleFromRow(row, contacts: List<ContactV2>.of(contactsByHandleId[row.id] ?? const []));

    Chat? buildChat(int? chatId) {
      if (!includeChat || chatId == null) return null;
      final chatRow = chatRowsById[chatId];
      if (chatRow == null) return null;
      return chatFromRow(
        chatRow,
        handles: [for (final hRow in chatHandleRowsByChatId[chatId] ?? const <HandleRow>[]) buildHandle(hRow)],
      );
    }

    // 5. Assemble hydrated Message entities in original order.
    return [
      for (final row in rows)
        messageFromRow(
          row,
          chat: buildChat(row.chatId),
          handle: row.handleFk == null || !handleRowById.containsKey(row.handleFk)
              ? null
              : buildHandle(handleRowById[row.handleFk!]!),
          attachments: List<Attachment>.of(attachmentsByMsgId[row.id] ?? const []),
        ),
    ];
  }
}
