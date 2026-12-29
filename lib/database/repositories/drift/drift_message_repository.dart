import 'dart:async';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/message_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';

/// Drift/SQLite repository for persisted [Message] rows, full-text search (`messages_fts`),
/// and batched hydration of sender handles, attachments, and chats.
class DriftMessageRepository implements MessageRepository {
  final AppDatabase _db;

  DriftMessageRepository(this._db);

  @override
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

  @override
  Future<List<int>> findIdsForChat(
    int chatId, {
    int offset = 0,
    int limit = 25,
    bool includeDeleted = false,
    int? since,
    int? searchAround,
  }) async {
    final messageIds = <int>[];

    if (searchAround == null) {
      final query = _db.selectOnly(_db.messagesTable)
        ..addColumns([_db.messagesTable.id])
        ..where(
          _db.messagesTable.chatId.equals(chatId) &
              _db.messagesTable.dateCreated.isNotNull() &
              (includeDeleted ? const Constant(true) : _db.messagesTable.dateDeleted.isNull()) &
              (since != null ? _db.messagesTable.dateCreated.isBiggerOrEqualValue(since) : const Constant(true)),
        )
        ..orderBy([OrderingTerm.desc(_db.messagesTable.dateCreated)]);
      if (since == null) {
        query.limit(limit, offset: offset);
      } else if (offset > 0) {
        query.limit(-1, offset: offset);
      }
      final rows = await query.get();
      for (final row in rows) {
        final id = row.read(_db.messagesTable.id);
        if (id != null) messageIds.add(id);
      }
      return messageIds;
    }

    final beforeQuery = _db.selectOnly(_db.messagesTable)
      ..addColumns([_db.messagesTable.id])
      ..where(
        _db.messagesTable.chatId.equals(chatId) &
            _db.messagesTable.dateCreated.isNotNull() &
            _db.messagesTable.dateCreated.isSmallerThanValue(searchAround) &
            (includeDeleted ? const Constant(true) : _db.messagesTable.dateDeleted.isNull()),
      )
      ..orderBy([OrderingTerm.desc(_db.messagesTable.dateCreated)])
      ..limit(limit);
    final beforeRows = await beforeQuery.get();
    for (final row in beforeRows) {
      final id = row.read(_db.messagesTable.id);
      if (id != null) messageIds.add(id);
    }

    final afterQuery = _db.selectOnly(_db.messagesTable)
      ..addColumns([_db.messagesTable.id])
      ..where(
        _db.messagesTable.chatId.equals(chatId) &
            _db.messagesTable.dateCreated.isNotNull() &
            _db.messagesTable.dateCreated.isBiggerThanValue(searchAround) &
            (includeDeleted ? const Constant(true) : _db.messagesTable.dateDeleted.isNull()),
      )
      ..orderBy([OrderingTerm.asc(_db.messagesTable.dateCreated)])
      ..limit(limit);
    final afterRows = await afterQuery.get();
    for (final row in afterRows) {
      final id = row.read(_db.messagesTable.id);
      if (id != null) messageIds.add(id);
    }

    return messageIds;
  }

  @override
  Future<List<Message>> findAroundTimestamp(int chatId, DateTime target, {int before = 25, int after = 25}) async {
    final targetMs = target.millisecondsSinceEpoch;
    final beforeRows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.id])
              ..where(
                _db.messagesTable.chatId.equals(chatId) &
                    _db.messagesTable.dateDeleted.isNull() &
                    _db.messagesTable.dateCreated.isSmallerThanValue(targetMs),
              )
              ..orderBy([OrderingTerm.desc(_db.messagesTable.dateCreated)])
              ..limit(before))
            .get();
    final afterRows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.id])
              ..where(
                _db.messagesTable.chatId.equals(chatId) &
                    _db.messagesTable.dateDeleted.isNull() &
                    _db.messagesTable.dateCreated.isBiggerThanValue(targetMs),
              )
              ..orderBy([OrderingTerm.asc(_db.messagesTable.dateCreated)])
              ..limit(after))
            .get();

    final ids = <int>[
      for (final r in beforeRows) ?r.read(_db.messagesTable.id),
      for (final r in afterRows) ?r.read(_db.messagesTable.id),
    ];
    if (ids.isEmpty) return const [];
    return findManyByIds(ids);
  }

  @override
  Future<int> countNewerInChat(int chatId, DateTime after) async {
    final countRow = await _db
        .customSelect(
          'SELECT COUNT(*) AS pos FROM messages '
          'WHERE chat_id = ? AND date_deleted IS NULL AND date_created IS NOT NULL AND date_created > ?',
          variables: [Variable.withInt(chatId), Variable.withInt(after.millisecondsSinceEpoch)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return countRow.read<int>('pos');
  }

  @override
  Future<List<int>> findAllIds() async {
    final rows = await (_db.selectOnly(_db.messagesTable)..addColumns([_db.messagesTable.id])).get();
    return [for (final r in rows) ?r.read(_db.messagesTable.id)];
  }

  @override
  Future<List<String>> findAllNonNullGuids() async {
    final rows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.guid])
              ..where(_db.messagesTable.guid.isNotNull()))
            .get();
    return [for (final r in rows) ?r.read(_db.messagesTable.guid)];
  }

  @override
  Future<List<Message>> findCreatedAfter(DateTime after) async {
    final rows = await (_db.select(
      _db.messagesTable,
    )..where((t) => t.dateCreated.isBiggerThanValue(after.millisecondsSinceEpoch))).get();
    if (rows.isEmpty) return const [];
    return _hydrateMessages(rows);
  }

  @override
  Future<List<int>> findChatlessMetadataMessageIds() async {
    final rows = await _db
        .customSelect(
          "SELECT id FROM messages WHERE chat_id IS NULL AND (metadata_json LIKE '%FetchedAt%' OR metadata_json LIKE '%Md5%')",
          readsFrom: {_db.messagesTable},
        )
        .get();
    return rows.map((r) => r.read<int>('id')).toList();
  }

  @override
  Future<List<int>> findIdsByBalloonBundleSubstring(
    String substring, {
    String? associatedMessageType,
    bool requireGuid = false,
  }) async {
    Expression<bool> predicate = _db.messagesTable.balloonBundleId.contains(substring);
    if (associatedMessageType != null) {
      predicate = predicate & _db.messagesTable.associatedMessageType.equals(associatedMessageType);
    }
    if (requireGuid) {
      predicate = predicate & _db.messagesTable.guid.isNotNull();
    }

    final rows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.id])
              ..where(predicate))
            .get();
    return [for (final r in rows) ?r.read(_db.messagesTable.id)];
  }

  @override
  Future<List<int>> findPlacedStickerIds() async {
    // Matches `ReactionTypes.PLACED_STICKER` ('sticker').
    final rows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.id])
              ..where(
                _db.messagesTable.associatedMessageType.equals('sticker') & _db.messagesTable.guid.isNotNull(),
              ))
            .get();
    return [for (final r in rows) ?r.read(_db.messagesTable.id)];
  }

  @override
  Future<List<int>> findEmojiReactionIdsMissingEmoji() async {
    // Matches `ReactionTypes.EMOJI` ('2006') and `ReactionTypes.REMOVED_EMOJI` ('3006').
    final rows =
        await (_db.selectOnly(_db.messagesTable)
              ..addColumns([_db.messagesTable.id])
              ..where(
                _db.messagesTable.associatedMessageType.isIn(const ['2006', '3006']) &
                    _db.messagesTable.associatedMessageEmoji.isNull() &
                    _db.messagesTable.guid.isNotNull(),
              ))
            .get();
    return [for (final r in rows) ?r.read(_db.messagesTable.id)];
  }

  @override
  Future<Message?> findById(int id) async {
    final row = await (_db.select(_db.messagesTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateMessages([row]);
    return hydrated.firstOrNull;
  }

  @override
  Future<List<Message>> findManyByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = <MessageRow>[];
    for (final chunk in chunkList(ids.toSet().toList())) {
      final chunkRows = await (_db.select(_db.messagesTable)..where((t) => t.id.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    if (rows.isEmpty) return const [];
    final hydrated = await _hydrateMessages(rows);
    final byId = {
      for (final m in hydrated)
        if (m.id != null) m.id!: m,
    };
    return [
      for (final id in ids)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  @override
  Future<Message?> findByGuid(String guid) async {
    final row = await (_db.select(_db.messagesTable)..where((t) => t.guid.equals(guid))).getSingleOrNull();
    if (row == null) return null;
    final hydrated = await _hydrateMessages([row]);
    return hydrated.firstOrNull;
  }

  @override
  Future<List<Message>> findByGuids(List<String> guids) async {
    if (guids.isEmpty) return const [];
    final rows = <MessageRow>[];
    for (final chunk in chunkList(guids.toSet().toList())) {
      final chunkRows = await (_db.select(_db.messagesTable)..where((t) => t.guid.isIn(chunk))).get();
      rows.addAll(chunkRows);
    }
    return _hydrateMessages(rows);
  }

  @override
  Future<Set<String>> findExistingGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    final existing = <String>{};
    for (final chunk in chunkList(guids.toSet().toList())) {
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

  @override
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

  @override
  Future<List<Message>> findByAssociatedGuid(String associatedGuid) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where((t) => t.associatedMessageGuid.equals(associatedGuid))
              ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
            .get();
    return _hydrateMessages(rows);
  }

  @override
  Future<Map<String, List<Message>>> findAssociatedMessagesForGuids(List<String> guids) async {
    if (guids.isEmpty) return const {};
    final rows = <MessageRow>[];
    for (final chunk in chunkList(guids.toSet().toList())) {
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

  @override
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

  @override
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

  @override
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

  @override
  Future<List<Message>> findMessagesWithLinks(int chatId, {int limit = 50, int offset = 0}) async {
    final rows =
        await (_db.select(_db.messagesTable)
              ..where(
                (t) =>
                    t.chatId.equals(chatId) &
                    t.dateDeleted.isNull() &
                    (t.balloonBundleId.contains('URLBalloonProvider') |
                        (t.hasDdResults.equals(true) &
                            (t.messageText.lower().like('%http://%') |
                                t.messageText.lower().like('%https://%') |
                                t.messageText.lower().like('%www.%')))),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
              ..limit(limit, offset: offset))
            .get();
    return _hydrateMessages(rows);
  }

  @override
  Future<List<Message>> searchMessages(
    String query, {
    int? chatId,
    bool excludeReactions = false,
    bool? isFromMe,
    int? handleFk,
    int? handleId,
    int? sinceMs,
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit <= 0) return const [];
    final tokens = tokenizeSearchQuery(query);
    if (tokens.isEmpty) return const [];

    void appendSharedFilters(StringBuffer sql, List<Variable> vars) {
      if (chatId != null) {
        sql.write('AND m.chat_id = ? ');
        vars.add(Variable.withInt(chatId));
      }
      if (excludeReactions) {
        sql.write(
          'AND (m.associated_message_guid IS NULL '
          'OR m.associated_message_type IS NULL '
          'OR m.associated_message_type NOT IN ($reactionAssociatedTypesSqlList)) ',
        );
      }
      if (isFromMe != null) {
        sql.write('AND m.is_from_me = ? ');
        vars.add(Variable.withInt(isFromMe ? 1 : 0));
      }
      if (handleFk != null && handleId != null) {
        sql.write('AND (m.handle_fk = ? OR m.handle_id = ?) ');
        vars.addAll([Variable.withInt(handleFk), Variable.withInt(handleId)]);
      } else if (handleFk != null) {
        sql.write('AND m.handle_fk = ? ');
        vars.add(Variable.withInt(handleFk));
      } else if (handleId != null) {
        sql.write('AND m.handle_id = ? ');
        vars.add(Variable.withInt(handleId));
      }
      if (sinceMs != null) {
        sql.write('AND m.date_created IS NOT NULL AND m.date_created >= ? ');
        vars.add(Variable.withInt(sinceMs));
      }
    }

    final ftsQuery = sanitizeFts5Query(query);
    var ftsRows = <MessageRow>[];
    if (ftsQuery.isNotEmpty) {
      try {
        final sql = StringBuffer(
          'SELECT m.* FROM messages_fts f '
          'INNER JOIN messages m ON m.id = f.rowid '
          'WHERE messages_fts MATCH ? AND m.date_deleted IS NULL ',
        );
        final vars = <Variable>[Variable.withString(ftsQuery)];
        appendSharedFilters(sql, vars);
        sql.write('ORDER BY m.date_created DESC LIMIT ? OFFSET ?');
        vars.addAll([Variable.withInt(limit), Variable.withInt(offset)]);

        final queryRows = await _db.customSelect(sql.toString(), variables: vars).get();
        ftsRows = [for (final r in queryRows) _db.messagesTable.map(r.data)];
      } catch (_) {
        // Fall through to parameterized LIKE search if FTS5 rejects unusual punctuation.
        ftsRows = <MessageRow>[];
      }
    }

    // Fast path: FTS5 satisfied the requested page completely without a table scan.
    if (ftsRows.length >= limit) {
      return _hydrateMessages(ftsRows, includeChat: true);
    }

    // Fallback: parameterized multi-token LIKE catches mid-word substrings and punctuation
    // that FTS5's unicode61 prefix index cannot match.
    var excludedIds = <int>[for (final r in ftsRows) r.id];
    var likeOffset = 0;
    if (offset > 0 && ftsQuery.isNotEmpty) {
      try {
        final idSql = StringBuffer(
          'SELECT m.id AS id FROM messages_fts f '
          'INNER JOIN messages m ON m.id = f.rowid '
          'WHERE messages_fts MATCH ? AND m.date_deleted IS NULL ',
        );
        final idVars = <Variable>[Variable.withString(ftsQuery)];
        appendSharedFilters(idSql, idVars);
        final idRows = await _db.customSelect(idSql.toString(), variables: idVars).get();
        excludedIds = [for (final r in idRows) r.read<int>('id')];
        likeOffset = offset > excludedIds.length ? offset - excludedIds.length : 0;
      } catch (_) {
        excludedIds = const [];
        likeOffset = offset;
      }
    } else if (offset > 0) {
      likeOffset = offset;
    }

    final remaining = limit - ftsRows.length;
    final likeSql = StringBuffer('SELECT m.* FROM messages m WHERE m.date_deleted IS NULL ');
    final likeVars = <Variable>[];
    appendSharedFilters(likeSql, likeVars);

    for (final token in tokens) {
      final pattern = '%${escapeSqlLike(token.toLowerCase())}%';
      likeSql.write(
        "AND (LOWER(COALESCE(m.text, '')) LIKE ? ESCAPE '\\' "
        "OR LOWER(COALESCE(m.subject, '')) LIKE ? ESCAPE '\\') ",
      );
      likeVars.addAll([Variable.withString(pattern), Variable.withString(pattern)]);
    }

    // Exclude already-matched FTS5 rows in SQL when small enough; otherwise filter in Dart.
    final filterExcludedInDart = excludedIds.length > 400;
    if (excludedIds.isNotEmpty && !filterExcludedInDart) {
      final placeholders = List.filled(excludedIds.length, '?').join(', ');
      likeSql.write('AND m.id NOT IN ($placeholders) ');
      likeVars.addAll(excludedIds.map(Variable.withInt));
    }

    likeSql.write('ORDER BY m.date_created DESC LIMIT ? OFFSET ?');
    final fetchLimit = filterExcludedInDart ? remaining + likeOffset + excludedIds.length : remaining;
    final sqlOffset = filterExcludedInDart ? 0 : likeOffset;
    likeVars.addAll([Variable.withInt(fetchLimit), Variable.withInt(sqlOffset)]);

    final likeQueryRows = await _db.customSelect(likeSql.toString(), variables: likeVars).get();
    final excludedSet = filterExcludedInDart ? excludedIds.toSet() : const <int>{};
    final likeRows = <MessageRow>[];
    var skipped = 0;
    for (final r in likeQueryRows) {
      final row = _db.messagesTable.map(r.data);
      if (filterExcludedInDart && excludedSet.contains(row.id)) continue;
      if (filterExcludedInDart && skipped < likeOffset) {
        skipped++;
        continue;
      }
      likeRows.add(row);
      if (likeRows.length >= remaining) break;
    }

    final combined = <MessageRow>[...ftsRows, ...likeRows];
    if (ftsRows.isNotEmpty && likeRows.isNotEmpty) {
      combined.sort((a, b) {
        final aDate = a.dateCreated;
        final bDate = b.dateCreated;
        if (aDate == bDate) return 0;
        if (aDate == null) return 1;
        if (bDate == null) return -1;
        return bDate.compareTo(aDate);
      });
    }

    return _hydrateMessages(combined, includeChat: true);
  }

  @override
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

  @override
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

      // Fold duplicates in-memory (preserving non-null chatId/handleFk from existing or earlier entries).
      final updatesById = <int, MessagesTableCompanion>{};
      final insertsByGuid = <String, MessagesTableCompanion>{};
      final guidlessInserts = <Message>[];

      for (final message in messages) {
        final guid = message.guid;
        if (guid == null) {
          guidlessInserts.add(message);
          continue;
        }

        final existing = existingByGuid[guid];
        if (existing != null) {
          final effectiveChatId = message.chatId ?? message.chat?.id ?? existing.chatId;
          final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? existing.handleFk;
          updatesById[existing.id] = messageToCompanion(
            message,
            includeId: false,
          ).copyWith(chatId: Value(effectiveChatId), handleFk: Value(effectiveHandleFk));
          message.id = existing.id;
          existingByGuid[guid] = (id: existing.id, chatId: effectiveChatId, handleFk: effectiveHandleFk);
        } else {
          final prevInsert = insertsByGuid[guid];
          final effectiveChatId = message.chatId ?? message.chat?.id ?? prevInsert?.chatId.value;
          final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? prevInsert?.handleFk.value;
          insertsByGuid[guid] = messageToCompanion(
            message,
            includeId: false,
          ).copyWith(chatId: Value(effectiveChatId), handleFk: Value(effectiveHandleFk));
        }
      }

      if (updatesById.isNotEmpty) {
        final entries = updatesById.entries.toList();
        for (final chunk in chunkList(entries)) {
          await _db.batch((b) {
            for (final entry in chunk) {
              b.update(_db.messagesTable, entry.value, where: (t) => t.id.equals(entry.key));
            }
          });
        }
      }

      if (insertsByGuid.isNotEmpty) {
        final companions = insertsByGuid.values.toList();
        for (final chunk in chunkList(companions)) {
          await _db.batch((b) {
            b.insertAll(_db.messagesTable, chunk);
          });
        }
        final insertedIdsByGuid = <String, int>{};
        for (final chunk in chunkList(insertsByGuid.keys.toList())) {
          final query = _db.selectOnly(_db.messagesTable)
            ..addColumns([_db.messagesTable.id, _db.messagesTable.guid])
            ..where(_db.messagesTable.guid.isIn(chunk));
          final rows = await query.get();
          for (final row in rows) {
            final id = row.read(_db.messagesTable.id);
            final guid = row.read(_db.messagesTable.guid);
            if (id != null && guid != null) {
              insertedIdsByGuid[guid] = id;
            }
          }
        }
        for (final message in messages) {
          if (message.guid != null && insertedIdsByGuid.containsKey(message.guid)) {
            message.id = insertedIdsByGuid[message.guid!];
          }
        }
      }

      for (final message in guidlessInserts) {
        if (message.id != null && message.id! > 0) {
          final existing = await (_db.select(
            _db.messagesTable,
          )..where((t) => t.id.equals(message.id!))).getSingleOrNull();
          if (existing != null) {
            final effectiveChatId = message.chatId ?? message.chat?.id ?? existing.chatId;
            final effectiveHandleFk = message.handleFk ?? message.handle?.id ?? existing.handleFk;
            final companion = messageToCompanion(
              message,
              includeId: false,
            ).copyWith(chatId: Value(effectiveChatId), handleFk: Value(effectiveHandleFk));
            await (_db.update(_db.messagesTable)..where((t) => t.id.equals(existing.id))).write(companion);
            continue;
          }
        }
        final newId = await _db.into(_db.messagesTable).insert(messageToCompanion(message, includeId: false));
        message.id = newId;
      }
    });

    return messages;
  }

  @override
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
        final stickyBookmarked = replacement.isBookmarked || conflicting.isBookmarked || existing.isBookmarked;

        final companion = messageToCompanion(replacement, includeId: false).copyWith(
          chatId: Value(effectiveChatId),
          handleFk: Value(effectiveHandleFk),
          hasEffectPlayed: Value(stickyEffectPlayed),
          isBookmarked: Value(stickyBookmarked),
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
      final stickyBookmarked = replacement.isBookmarked || existing.isBookmarked;

      final companion = messageToCompanion(replacement, includeId: false).copyWith(
        chatId: Value(effectiveChatId),
        handleFk: Value(effectiveHandleFk),
        hasEffectPlayed: Value(stickyEffectPlayed),
        isBookmarked: Value(stickyBookmarked),
      );
      await (_db.update(_db.messagesTable)..where((t) => t.id.equals(existing.id))).write(companion);
      return existing.id;
    });

    if (targetId == null) return null;
    replacement.id = targetId;
    return findById(targetId);
  }

  @override
  Future<void> softDelete(String guid, DateTime deletedAt) async {
    await (_db.update(_db.messagesTable)..where((t) => t.guid.equals(guid))).write(
      MessagesTableCompanion(dateDeleted: Value(dateTimeToEpochMillis(deletedAt))),
    );
  }

  @override
  Future<void> deleteByGuid(String guid) async {
    await (_db.delete(_db.messagesTable)..where((t) => t.guid.equals(guid))).go();
  }

  @override
  Future<void> deleteManyByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    await _db.transaction(() async {
      for (final chunk in chunkList(ids)) {
        await (_db.delete(_db.messagesTable)..where((t) => t.id.isIn(chunk))).go();
      }
    });
  }

  @override
  Future<void> setEffectPlayed(String guid) async {
    await (_db.update(
      _db.messagesTable,
    )..where((t) => t.guid.equals(guid))).write(const MessagesTableCompanion(hasEffectPlayed: Value(true)));
  }

  @override
  Future<void> setDatePlayed(String guid, DateTime played) async {
    await (_db.update(_db.messagesTable)..where((t) => t.guid.equals(guid))).write(
      MessagesTableCompanion(datePlayed: Value(dateTimeToEpochMillis(played))),
    );
  }

  @override
  Future<int> relinkMessagesToHandle(int oldHandleId, int newHandleId) {
    return (_db.update(
      _db.messagesTable,
    )..where((t) => t.handleFk.equals(oldHandleId))).write(MessagesTableCompanion(handleFk: Value(newHandleId)));
  }

  @override
  Future<int> relinkHandleByRowId(
    int handleId,
    int originalRowId, {
    bool onlyUnlinked = true,
    bool incomingOnly = false,
  }) {
    return (_db.update(_db.messagesTable)..where((t) {
          Expression<bool> expr = t.handleId.equals(originalRowId);
          if (incomingOnly) {
            expr = expr & t.isFromMe.equals(false);
          }
          if (onlyUnlinked) {
            expr = expr & t.handleFk.isNull();
          } else {
            expr = expr & (t.handleFk.isNull() | t.handleFk.isNotValue(handleId));
          }
          return expr;
        }))
        .write(MessagesTableCompanion(handleFk: Value(handleId)));
  }

  @override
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
    final contactsByHandleId = await hydrateContactsByHandleIds(_db, handleRowById.keys.toList());

    Handle buildHandle(HandleRow row) =>
        handleFromRow(row, contacts: List<ContactV2>.of(contactsByHandleId[row.id] ?? const []));

    Chat? buildChat(int? chatId) {
      if (!includeChat || chatId == null) return null;
      final chatRow = chatRowsById[chatId];
      if (chatRow == null) return null;
      return chatFromRow(
        chatRow,
        handles: [for (final hRow in chatHandleRowsByChatId[chatId] ?? const <HandleRow>[]) buildHandle(hRow)],
      );
    }

    // 5. Assemble hydrated Message entities in original order and back-link attachment.message.
    return [
      for (final row in rows)
        () {
          final msg = messageFromRow(
            row,
            chat: buildChat(row.chatId),
            handle: row.handleFk == null || !handleRowById.containsKey(row.handleFk)
                ? null
                : buildHandle(handleRowById[row.handleFk!]!),
            attachments: List<Attachment>.of(attachmentsByMsgId[row.id] ?? const []),
          );
          for (final att in msg.attachments) {
            att.message = msg;
          }
          return msg;
        }(),
    ];
  }

  @override
  Stream<void> watchMessageChanges() {
    final localUpdates = _db.tableUpdates(TableUpdateQuery.onTable(_db.messagesTable)).map((_) {});
    final dbPath = _db.connectionInfo?.dbPath;
    if (kIsWeb || dbPath == null || dbPath.isEmpty || dbPath == ':memory:') {
      return localUpdates;
    }

    // Merge local Drift table notifications with OS filesystem notifications on the SQLite
    // DB / WAL sidecars so a separate Android FlutterEngine (e.g. a Bubble) notices writes
    // committed by the main or background worker engine.
    late final StreamController<void> controller;
    StreamSubscription<void>? localSub;
    StreamSubscription<FileSystemEvent>? fsSub;
    final dbFileName = p.basename(dbPath);

    controller = StreamController<void>(
      onListen: () {
        localSub = localUpdates.listen(
          (_) {
            if (!controller.isClosed) controller.add(null);
          },
          onError: (Object e, StackTrace s) {
            if (!controller.isClosed) controller.addError(e, s);
          },
        );
        try {
          final parentDir = Directory(p.dirname(dbPath));
          if (parentDir.existsSync()) {
            fsSub = parentDir
                .watch(events: FileSystemEvent.modify | FileSystemEvent.create)
                .where((event) => p.basename(event.path).startsWith(dbFileName))
                .listen(
                  (_) {
                    if (!controller.isClosed) controller.add(null);
                  },
                  onError: (_) {},
                );
          }
        } catch (_) {
          // Directory watching may be unsupported in restricted environments; localUpdates still fires.
        }
      },
      onPause: () {
        localSub?.pause();
        fsSub?.pause();
      },
      onResume: () {
        localSub?.resume();
        fsSub?.resume();
      },
      onCancel: () async {
        await localSub?.cancel();
        await fsSub?.cancel();
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );
    return controller.stream;
  }
}
