import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/repositories/interfaces/stats_repository.dart';
import 'package:drift/drift.dart';

/// SQLite-native aggregate and projection queries backing chat statistics,
/// server-management local database stats, and the storage analyzer.
///
/// Every query runs aggregation/filtering inside SQLite without hydrating full
/// domain entity graphs in Dart.
class DriftStatsRepository implements StatsRepository {
  final AppDatabase _db;

  const DriftStatsRepository(this._db);

  /// SQL predicate matching "real" messages (mirrors `ChatStatsQueries`):
  /// excludes soft-deleted messages, undated rows, group events (`item_type != 0`),
  /// and tapbacks/stickers/poll votes (`ReactionTypes.associatedTypes`).
  static const String _realMessageWhereSql = '''
    m.date_deleted IS NULL
    AND m.date_created IS NOT NULL
    AND (m.item_type IS NULL OR m.item_type = 0)
    AND (
      m.associated_message_guid IS NULL
      OR m.associated_message_type IS NULL
      OR m.associated_message_type NOT IN ($reactionAssociatedTypesSqlList)
    )
  ''';

  static const String _activeAttachmentJoinSql =
      'FROM attachments a LEFT JOIN messages m ON a.message_id = m.id '
      'WHERE (m.id IS NULL OR m.date_deleted IS NULL)';

  static String _placeholders(int count) => List.filled(count, '?').join(', ');

  static void _appendChunkedHandleFkFilter(StringBuffer where, List<Variable<Object>> variables, List<int> handleIds) {
    final unique = handleIds.toSet().toList();
    final chunks = <List<int>>[];
    for (var i = 0; i < unique.length; i += 500) {
      final end = (i + 500 < unique.length) ? i + 500 : unique.length;
      chunks.add(unique.sublist(i, end));
    }
    where.write(' AND (');
    for (var i = 0; i < chunks.length; i++) {
      if (i > 0) where.write(' OR ');
      where.write('m.handle_fk IN (${_placeholders(chunks[i].length)})');
      variables.addAll(chunks[i].map(Variable.withInt));
    }
    where.write(')');
  }

  @override
  Future<GlobalDbCounts> getGlobalCounts() async {
    final countsRow = await _db
        .customSelect(
          '''
      SELECT
        (SELECT COUNT(*) FROM messages WHERE date_deleted IS NULL) AS messages,
        (SELECT COUNT(*) FROM chats WHERE date_deleted IS NULL) AS chats,
        (SELECT COUNT(*) FROM handles) AS handles,
        (SELECT COUNT(*) FROM contacts_v2) AS contacts
      ''',
          readsFrom: {_db.messagesTable, _db.chatsTable, _db.handlesTable, _db.contactsV2Table},
        )
        .getSingle();

    final attRow = await _db
        .customSelect(
          '''
      SELECT
        COUNT(*) AS attachments,
        COALESCE(SUM(CASE WHEN a.mime_type LIKE 'image/%' THEN 1 ELSE 0 END), 0) AS images,
        COALESCE(SUM(CASE WHEN a.mime_type LIKE 'video/%' THEN 1 ELSE 0 END), 0) AS videos,
        COALESCE(SUM(CASE WHEN a.mime_type = 'text/x-vlocation' OR a.uti = 'public.vlocation' THEN 1 ELSE 0 END), 0) AS locations
      $_activeAttachmentJoinSql
      ''',
          readsFrom: {_db.attachmentsTable, _db.messagesTable},
        )
        .getSingle();

    return GlobalDbCounts(
      messages: countsRow.read<int>('messages'),
      chats: countsRow.read<int>('chats'),
      attachments: attRow.read<int>('attachments'),
      handles: countsRow.read<int>('handles'),
      contacts: countsRow.read<int>('contacts'),
      images: attRow.read<int>('images'),
      videos: attRow.read<int>('videos'),
      locations: attRow.read<int>('locations'),
    );
  }

  @override
  Future<List<SenderMessageCount>> getChatMessageCountsBySender(int chatId, {int? afterMs, int? beforeMs}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    _appendDateBounds(where, variables, afterMs: afterMs, beforeMs: beforeMs);

    final rows = await _db
        .customSelect(
          '''
      SELECT
        CASE WHEN m.is_from_me = 1 THEN NULL ELSE m.handle_fk END AS handle_fk,
        m.is_from_me AS is_from_me,
        COUNT(*) AS msg_count
      FROM messages m
      WHERE $where
      GROUP BY m.is_from_me, CASE WHEN m.is_from_me = 1 THEN NULL ELSE m.handle_fk END
      ORDER BY msg_count DESC, m.is_from_me DESC, handle_fk ASC
      ''',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => SenderMessageCount(
            handleFk: row.readNullable<int>('handle_fk'),
            isFromMe: row.read<int>('is_from_me') != 0,
            count: row.read<int>('msg_count'),
          ),
        )
        .toList();
  }

  @override
  Future<MimeCategoryStats> getChatAttachmentStats(int chatId, {int? afterMs, int? beforeMs}) async {
    final where = StringBuffer('m.chat_id = ? AND m.date_deleted IS NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    _appendDateBounds(where, variables, afterMs: afterMs, beforeMs: beforeMs);

    final row = await _db
        .customSelect(
          '''
      SELECT
        COALESCE(SUM(CASE WHEN a.mime_type LIKE 'image/%' THEN 1 ELSE 0 END), 0) AS images,
        COALESCE(SUM(CASE WHEN a.mime_type LIKE 'video/%' THEN 1 ELSE 0 END), 0) AS videos,
        COALESCE(SUM(CASE WHEN a.mime_type LIKE 'audio/%' THEN 1 ELSE 0 END), 0) AS audio,
        COALESCE(SUM(CASE
          WHEN a.mime_type IS NULL
            OR (
              a.mime_type NOT LIKE 'image/%'
              AND a.mime_type NOT LIKE 'video/%'
              AND a.mime_type NOT LIKE 'audio/%'
            )
          THEN 1 ELSE 0 END), 0) AS other,
        COALESCE(SUM(COALESCE(a.total_bytes, 0)), 0) AS total_bytes
      FROM attachments a
      INNER JOIN messages m ON a.message_id = m.id
      WHERE $where
      ''',
          variables: variables,
          readsFrom: {_db.attachmentsTable, _db.messagesTable},
        )
        .getSingle();

    return MimeCategoryStats(
      images: row.read<int>('images'),
      videos: row.read<int>('videos'),
      audio: row.read<int>('audio'),
      other: row.read<int>('other'),
      totalBytes: row.read<int>('total_bytes'),
    );
  }

  @override
  Future<List<HourlyBucket>> getChatHourlyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  }) async {
    final tzOffsetMs = timezoneOffset.inMilliseconds;
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql');
    final variables = <Variable<Object>>[Variable.withInt(tzOffsetMs), Variable.withInt(chatId)];
    _appendDateBounds(where, variables, afterMs: afterMs, beforeMs: beforeMs);

    final rows = await _db
        .customSelect(
          '''
      SELECT
        CAST(strftime('%H', (m.date_created + ?) / 1000.0, 'unixepoch') AS INTEGER) AS hour,
        COUNT(*) AS msg_count
      FROM messages m
      WHERE $where
      GROUP BY hour
      ORDER BY hour ASC
      ''',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows.map((row) => HourlyBucket(hour: row.read<int>('hour'), count: row.read<int>('msg_count'))).toList();
  }

  @override
  Future<List<DailyBucket>> getChatDailyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  }) async {
    final tzOffsetMs = timezoneOffset.inMilliseconds;
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql');
    final variables = <Variable<Object>>[
      Variable.withInt(tzOffsetMs),
      Variable.withInt(tzOffsetMs),
      Variable.withInt(chatId),
    ];
    _appendDateBounds(where, variables, afterMs: afterMs, beforeMs: beforeMs);

    final rows = await _db
        .customSelect(
          '''
      SELECT
        (CAST(strftime('%s', date((m.date_created + ?) / 1000.0, 'unixepoch')) AS INTEGER) * 1000 - ?) AS day_epoch_ms,
        COUNT(*) AS msg_count
      FROM messages m
      WHERE $where
      GROUP BY day_epoch_ms
      ORDER BY day_epoch_ms ASC
      ''',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map((row) => DailyBucket(dayEpochMs: row.read<int>('day_epoch_ms'), count: row.read<int>('msg_count')))
        .toList();
  }

  @override
  Future<List<StorageAttachmentRow>> getStorageAttachmentCandidates({int? beforeDateMs, int? chatId}) async {
    final conditions = <String>[];
    final variables = <Variable<Object>>[];

    if (beforeDateMs != null) {
      conditions.add('m.date_created IS NOT NULL AND m.date_created < ?');
      variables.add(Variable.withInt(beforeDateMs));
    }
    if (chatId != null) {
      conditions.add('m.chat_id = ?');
      variables.add(Variable.withInt(chatId));
    }

    final whereClause = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';

    final rows = await _db
        .customSelect(
          '''
      SELECT
        a.id AS id,
        a.guid AS guid,
        a.transfer_name AS transfer_name,
        a.mime_type AS mime_type,
        a.total_bytes AS total_bytes,
        m.date_created AS message_date_created,
        m.chat_id AS chat_id,
        a.is_downloaded AS is_downloaded
      FROM attachments a
      LEFT JOIN messages m ON a.message_id = m.id
      $whereClause
      ORDER BY COALESCE(m.date_created, 0) ASC, a.id ASC
      ''',
          variables: variables,
          readsFrom: {_db.attachmentsTable, _db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => StorageAttachmentRow(
            id: row.read<int>('id'),
            guid: row.readNullable<String>('guid'),
            transferName: row.readNullable<String>('transfer_name'),
            mimeType: row.readNullable<String>('mime_type'),
            totalBytes: row.readNullable<int>('total_bytes'),
            messageDateCreated: row.readNullable<int>('message_date_created'),
            chatId: row.readNullable<int>('chat_id'),
            isDownloaded: row.read<int>('is_downloaded') != 0,
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Chat Stats page projections (backing ChatStatsQueries)
  // ---------------------------------------------------------------------------

  @override
  Future<List<ChatMessageTimestampRow>> getRealMessageTimestamps(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await _db
        .customSelect(
          '''
      SELECT m.is_from_me AS is_from_me, m.handle_fk AS handle_fk, m.date_created AS date_created
      FROM messages m
      WHERE $where
      ORDER BY m.date_created ASC, m.id ASC
      ''',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => (
            isFromMe: row.read<int>('is_from_me') != 0,
            handleFk: row.readNullable<int>('handle_fk'),
            dateCreated: row.read<int>('date_created'),
          ),
        )
        .toList();
  }

  @override
  Future<List<int>> getDistinctIncomingHandleIds(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND m.handle_fk IS NOT NULL AND m.handle_fk > 0',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await _db
        .customSelect(
          'SELECT DISTINCT m.handle_fk AS handle_fk FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();
    return rows.map((r) => r.read<int>('handle_fk')).toList();
  }

  @override
  Future<int> getUnattributedMessageCount(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND (m.handle_fk IS NULL OR m.handle_fk <= 0)',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<List<int>> getReadTimestamps(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 1 AND m.date_read IS NOT NULL',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await _db
        .customSelect(
          'SELECT m.date_read AS date_read FROM messages m WHERE $where ORDER BY m.date_read ASC',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();
    return rows.map((r) => r.read<int>('date_read')).toList();
  }

  @override
  Future<int> getRealMessageCount(int chatId) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<int> getSentMessageCount(int chatId) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 1',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<int> getReceivedMessageCount(int chatId, {List<int>? handleIds}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (handleIds != null) {
      if (handleIds.isEmpty) return 0;
      _appendChunkedHandleFkFilter(where, variables, handleIds);
    }

    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<int> getAttachmentMessageCount(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<int> getEditedMessageCount(int chatId, {bool? fromMe, List<int>? handleIds}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.date_edited IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (fromMe != null) {
      where.write(' AND m.is_from_me = ?');
      variables.add(Variable.withInt(fromMe ? 1 : 0));
    }
    if (fromMe == false && handleIds != null) {
      if (handleIds.isEmpty) return 0;
      _appendChunkedHandleFkFilter(where, variables, handleIds);
    }

    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.read<int>('c');
  }

  @override
  Future<List<ChatRawReactionRow>> getRawReactionRows(int chatId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT m.associated_message_type AS assoc_type, m.is_from_me AS is_from_me, m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ? AND m.date_deleted IS NULL AND m.associated_message_type IS NOT NULL
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => (
            type: row.read<String>('assoc_type'),
            isFromMe: row.read<int>('is_from_me') != 0,
            handleFk: row.readNullable<int>('handle_fk'),
          ),
        )
        .toList();
  }

  @override
  Future<List<String>> getAttachmentMimeTypes(int chatId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT a.mime_type AS mime_type
      FROM attachments a
      INNER JOIN messages m ON a.message_id = m.id
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1 AND a.mime_type IS NOT NULL
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.attachmentsTable, _db.messagesTable},
        )
        .get();

    return rows.map((r) => r.read<String>('mime_type')).toList();
  }

  @override
  Future<double> getTextCoverage(int chatId) async {
    final row = await _db
        .customSelect(
          '''
      SELECT
        COUNT(*) AS total,
        COALESCE(SUM(CASE WHEN m.text IS NOT NULL THEN 1 ELSE 0 END), 0) AS with_text
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();

    final total = row.read<int>('total');
    if (total == 0) return 1.0;
    return row.read<int>('with_text') / total;
  }

  @override
  Future<List<String>> getRecentMessageTexts(
    int chatId, {
    required bool fromMe,
    int? limit,
    List<int>? handleIds,
  }) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = ? AND m.text IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId), Variable.withInt(fromMe ? 1 : 0)];

    if (!fromMe && handleIds != null) {
      if (handleIds.isEmpty) return const [];
      _appendChunkedHandleFkFilter(where, variables, handleIds);
    }

    final limitClause = limit != null ? ' LIMIT ?' : '';
    if (limit != null) {
      variables.add(Variable.withInt(limit));
    }

    final rows = await _db
        .customSelect(
          'SELECT m.text AS msg_text FROM messages m WHERE $where ORDER BY m.date_created DESC, m.id DESC$limitClause',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows.map((r) => r.read<String>('msg_text')).toList();
  }

  @override
  Future<List<ChatMessageTextLengthRow>> getMessageTextLengths(int chatId, {int? sinceMillis}) async {
    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.text IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await _db
        .customSelect(
          '''
      SELECT m.is_from_me AS is_from_me, m.handle_fk AS handle_fk, LENGTH(m.text) AS text_len
      FROM messages m
      WHERE $where
      ORDER BY m.date_created DESC, m.id DESC
      ''',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => (
            isFromMe: row.read<int>('is_from_me') != 0,
            handleFk: row.readNullable<int>('handle_fk'),
            textLength: row.read<int>('text_len'),
          ),
        )
        .toList();
  }

  @override
  Future<List<String>> getExpressiveSendStyleIds(int chatId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT m.expressive_send_style_id AS style_id
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.expressive_send_style_id IS NOT NULL
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows.map((r) => r.read<String>('style_id')).toList();
  }

  @override
  Future<int> getUnsentMessageCount(int chatId, {bool? fromMe, List<int>? handleIds}) async {
    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.date_edited IS NOT NULL AND m.message_summary_info_json IS NOT NULL',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (fromMe != null) {
      where.write(' AND m.is_from_me = ?');
      variables.add(Variable.withInt(fromMe ? 1 : 0));
    }
    if (fromMe == false && handleIds != null) {
      if (handleIds.isEmpty) return 0;
      _appendChunkedHandleFkFilter(where, variables, handleIds);
    }

    final rows = await _db
        .customSelect(
          'SELECT m.message_summary_info_json AS summary_json FROM messages m WHERE $where',
          variables: variables,
          readsFrom: {_db.messagesTable},
        )
        .get();

    var unsent = 0;
    for (final row in rows) {
      final infos = decodeMessageSummaryInfos(row.readNullable<String>('summary_json'));
      if (infos.firstOrNull?.retractedParts.isNotEmpty ?? false) {
        unsent++;
      }
    }
    return unsent;
  }

  @override
  Future<({int sent, int received, double? playedOfReceived})> getAudioStats(int chatId) async {
    final countsRow = await _db
        .customSelect(
          '''
      SELECT
        COALESCE(SUM(CASE WHEN m.is_from_me = 1 THEN 1 ELSE 0 END), 0) AS sent,
        COALESCE(SUM(CASE WHEN m.is_from_me = 0 THEN 1 ELSE 0 END), 0) AS received
      FROM attachments a
      INNER JOIN messages m ON a.message_id = m.id
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1 AND a.mime_type LIKE 'audio%'
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.attachmentsTable, _db.messagesTable},
        )
        .getSingle();

    final playedRow = await _db
        .customSelect(
          '''
      SELECT COUNT(*) AS c
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND m.date_played IS NOT NULL
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();

    final sent = countsRow.read<int>('sent');
    final received = countsRow.read<int>('received');
    final played = playedRow.read<int>('c');
    return (sent: sent, received: received, playedOfReceived: received == 0 ? null : played / received);
  }

  @override
  Future<List<ChatRawGroupEventRow>> getGroupEventRows(int chatId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT
        m.item_type AS item_type,
        m.group_action_type AS group_action_type,
        m.group_title AS group_title,
        m.date_created AS date_created,
        m.is_from_me AS is_from_me,
        m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ?
        AND m.date_deleted IS NULL
        AND m.item_type IS NOT NULL
        AND m.item_type != 0
        AND m.date_created IS NOT NULL
      ORDER BY m.date_created ASC, m.id ASC
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .get();

    return rows
        .map(
          (row) => (
            itemType: row.readNullable<int>('item_type') ?? 0,
            groupActionType: row.readNullable<int>('group_action_type') ?? 0,
            groupTitle: row.readNullable<String>('group_title'),
            dateMillis: row.read<int>('date_created'),
            isFromMe: row.read<int>('is_from_me') != 0,
            handleFk: row.readNullable<int>('handle_fk'),
          ),
        )
        .toList();
  }

  @override
  Future<ChatReactionMatrixRawData> getReactionMatrixRawData(int chatId, {required int sinceMillis}) async {
    final messageRows = await _db
        .customSelect(
          '''
      SELECT m.guid AS guid, m.is_from_me AS is_from_me, m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.date_created > ?
      ''',
          variables: [Variable.withInt(chatId), Variable.withInt(sinceMillis)],
          readsFrom: {_db.messagesTable},
        )
        .get();

    final reactionQueryRows = await _db
        .customSelect(
          '''
      SELECT
        m.associated_message_guid AS assoc_guid,
        m.associated_message_type AS assoc_type,
        m.is_from_me AS is_from_me,
        m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ?
        AND m.date_deleted IS NULL
        AND m.associated_message_type IS NOT NULL
        AND m.date_created > ?
      ''',
          variables: [Variable.withInt(chatId), Variable.withInt(sinceMillis)],
          readsFrom: {_db.messagesTable},
        )
        .get();

    final messages = <({String guid, bool isFromMe, int? handleFk})>[];
    for (final row in messageRows) {
      final guid = row.readNullable<String>('guid');
      if (guid == null) continue;
      messages.add((
        guid: guid,
        isFromMe: row.read<int>('is_from_me') != 0,
        handleFk: row.readNullable<int>('handle_fk'),
      ));
    }

    final reactions = <({String targetGuid, String type, bool isFromMe, int? handleFk})>[];
    for (final row in reactionQueryRows) {
      final targetGuid = row.readNullable<String>('assoc_guid');
      final type = row.readNullable<String>('assoc_type');
      if (targetGuid == null || type == null) continue;
      reactions.add((
        targetGuid: targetGuid,
        type: type,
        isFromMe: row.read<int>('is_from_me') != 0,
        handleFk: row.readNullable<int>('handle_fk'),
      ));
    }

    return (messages: messages, reactions: reactions);
  }

  @override
  Future<int?> getFirstRealMessageMillis(int chatId) async {
    final row = await _db
        .customSelect(
          'SELECT MIN(m.date_created) AS first_ms FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return row.readNullable<int>('first_ms');
  }

  @override
  Future<({int count, int latestMillis})> getChatStatsCacheKey(int chatId) async {
    final row = await _db
        .customSelect(
          '''
      SELECT
        COUNT(*) AS total,
        COALESCE(MAX(m.date_created), 0) AS latest_ms
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql
      ''',
          variables: [Variable.withInt(chatId)],
          readsFrom: {_db.messagesTable},
        )
        .getSingle();
    return (count: row.read<int>('total'), latestMillis: row.read<int>('latest_ms'));
  }

  static void _appendDateBounds(StringBuffer where, List<Variable<Object>> variables, {int? afterMs, int? beforeMs}) {
    if (afterMs != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(afterMs));
    }
    if (beforeMs != null) {
      where.write(' AND m.date_created < ?');
      variables.add(Variable.withInt(beforeMs));
    }
  }
}
