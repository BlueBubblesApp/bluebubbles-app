import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/chat_stats/chat_stats_models.dart';
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite query layer backing the Chat Stats page.
///
/// Runs projections and aggregations directly in SQLite via [AppDb] and resolves
/// merged iMessage/SMS handles via [HandleRepo] — zero ObjectBox dependencies
/// and identical behavior across Android, Desktop, and Web.
class ChatStatsQueries {
  /// SQL predicate matching "real" messages:
  /// - non-deleted (`date_deleted IS NULL`)
  /// - has a timestamp (`date_created IS NOT NULL`)
  /// - excludes group events (`item_type IS NULL OR item_type = 0`)
  /// - excludes reactions, stickers, and poll votes (`associated_message_type`)
  static const String _realMessageWhereSql = '''
    m.date_deleted IS NULL
    AND m.date_created IS NOT NULL
    AND (m.item_type IS NULL OR m.item_type = 0)
    AND (
      m.associated_message_guid IS NULL
      OR m.associated_message_type IS NULL
      OR m.associated_message_type NOT IN (
        'love', 'like', 'dislike', 'laugh', 'emphasize', 'question',
        '-love', '-like', '-dislike', '-laugh', '-emphasize', '-question',
        '2000', '2001', '2002', '2003', '2004', '2005', '2006', '2007',
        '3000', '3001', '3002', '3003', '3004', '3005', '3006', '3007',
        'sticker', '1000', '4000', '4001'
      )
    )
  ''';

  static String _placeholders(int count) => List.filled(count, '?').join(', ');

  static int _senderId(int? handleFk, ParticipantResolver resolver) {
    if (handleFk == null || handleFk <= 0) return kUnattributedParticipantId;
    return resolver.participantOf(handleFk);
  }

  /// Ascending epoch-millis for every participant in the chat.
  ///
  /// Key is a participant id (see [ParticipantResolver]), except the local
  /// user, who is [kMeParticipantId]. A 1:1 chat yields 2 entries; a group
  /// yields N+1. Includes departed historical members automatically because
  /// participants are sourced from the messages themselves.
  static Future<Map<int, List<int>>> timestampsByParticipant(
    Chat chat,
    ParticipantResolver resolver, {
    int? sinceMillis,
  }) async {
    final result = <int, List<int>>{kMeParticipantId: <int>[]};
    final chatId = chat.id;
    if (chatId == null) return result;

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await AppDb.customSelect(
      '''
      SELECT m.is_from_me AS is_from_me, m.handle_fk AS handle_fk, m.date_created AS date_created
      FROM messages m
      WHERE $where
      ORDER BY m.date_created ASC
      ''',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (row.read<int>('is_from_me') == 0) {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) {
          incomingHandleIds.add(handleFk);
        }
      }
    }
    await resolver.resolve(incomingHandleIds);

    for (final row in rows) {
      final ts = row.read<int>('date_created');
      if (row.read<int>('is_from_me') != 0) {
        result[kMeParticipantId]!.add(ts);
      } else {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) {
          final pid = resolver.participantOf(handleFk);
          (result[pid] ??= <int>[]).add(ts);
        }
      }
    }

    return result;
  }

  /// Distinct participant ids (see [ParticipantResolver]) of the senders of
  /// this chat's incoming messages.
  static Future<List<int>> participantIds(Chat chat, ParticipantResolver resolver, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND m.handle_fk IS NOT NULL AND m.handle_fk > 0',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await AppDb.customSelect(
      'SELECT DISTINCT m.handle_fk AS handle_fk FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();

    final rawIds = rows.map((r) => r.read<int>('handle_fk')).toList();
    await resolver.resolve(rawIds);
    return rawIds.map(resolver.participantOf).toSet().toList();
  }

  /// Incoming messages whose sender could not be attributed to a local handle.
  static Future<int> unattributedCount(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND (m.handle_fk IS NULL OR m.handle_fk <= 0)',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  /// Ascending `dateRead` millis for outgoing messages that were read (1:1 only).
  static Future<List<int>> readTimestamps(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 1 AND m.date_read IS NOT NULL',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await AppDb.customSelect(
      'SELECT m.date_read AS date_read FROM messages m WHERE $where ORDER BY m.date_read ASC',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();
    return rows.map((r) => r.read<int>('date_read')).toList();
  }

  static Future<int> totalMessages(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  static Future<int> sentCount(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 1',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  /// Incoming real message count, optionally narrowed to a single [participantId].
  static Future<int> receivedCount(Chat chat, ParticipantResolver resolver, {int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (participantId != null) {
      final handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
      where.write(' AND m.handle_fk IN (${_placeholders(handles.length)})');
      variables.addAll(handles.map(Variable.withInt));
    }

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  static Future<int> attachmentMessageCount(Chat chat, {int? sinceMillis}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  /// Count of edited real messages, optionally scoped to [fromMe] and/or [participantId].
  static Future<int> editedCount(Chat chat, ParticipantResolver resolver, {bool? fromMe, int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.date_edited IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (fromMe != null) {
      where.write(' AND m.is_from_me = ?');
      variables.add(Variable.withInt(fromMe ? 1 : 0));
    }
    if (fromMe == false && participantId != null) {
      final handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
      where.write(' AND m.handle_fk IN (${_placeholders(handles.length)})');
      variables.addAll(handles.map(Variable.withInt));
    }

    final row = await AppDb.customSelect(
      'SELECT COUNT(*) AS c FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.read<int>('c');
  }

  /// Raw reaction rows (deliberately includes removals; normalization happens in the computer).
  static Future<List<({String type, int participantId})>> reactions(Chat chat, ParticipantResolver resolver) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await AppDb.customSelect(
      '''
      SELECT m.associated_message_type AS assoc_type, m.is_from_me AS is_from_me, m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ? AND m.date_deleted IS NULL AND m.associated_message_type IS NOT NULL
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).get();

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (row.read<int>('is_from_me') == 0) {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) incomingHandleIds.add(handleFk);
      }
    }
    await resolver.resolve(incomingHandleIds);

    return rows
        .map(
          (row) => (
            type: row.read<String>('assoc_type'),
            participantId: row.read<int>('is_from_me') != 0
                ? kMeParticipantId
                : _senderId(row.readNullable<int>('handle_fk'), resolver),
          ),
        )
        .toList();
  }

  /// Attachment MIME types — feeds the attachment-mix donut.
  static Future<List<String>> attachmentMimeTypes(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await AppDb.customSelect(
      '''
      SELECT a.mime_type AS mime_type
      FROM attachments a
      INNER JOIN messages m ON a.message_id = m.id
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1 AND a.mime_type IS NOT NULL
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.attachmentsTable, AppDb.messagesTable},
    ).get();

    return rows.map((r) => r.read<String>('mime_type')).toList();
  }

  /// Cheap size probe — drives the adaptive detail tier.
  static Future<int> messageCountForTier(Chat chat) => totalMessages(chat);

  /// Share of real messages that have non-null `text`.
  static Future<double> textCoverage(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return 1.0;

    final row = await AppDb.customSelect(
      '''
      SELECT
        COUNT(*) AS total,
        COALESCE(SUM(CASE WHEN m.text IS NOT NULL THEN 1 ELSE 0 END), 0) AS with_text
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();

    final total = row.read<int>('total');
    if (total == 0) return 1.0;
    return row.read<int>('with_text') / total;
  }

  /// Most recent [limit] message texts for one side of the conversation, newest first.
  static Future<List<String>> recentTexts(
    Chat chat,
    ParticipantResolver resolver, {
    required bool fromMe,
    int? limit,
    int? participantId,
  }) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = ? AND m.text IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId), Variable.withInt(fromMe ? 1 : 0)];

    if (!fromMe && participantId != null) {
      final handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return const [];
      where.write(' AND m.handle_fk IN (${_placeholders(handles.length)})');
      variables.addAll(handles.map(Variable.withInt));
    }

    final limitClause = limit != null ? ' LIMIT ?' : '';
    if (limit != null) {
      variables.add(Variable.withInt(limit));
    }

    final rows = await AppDb.customSelect(
      'SELECT m.text AS msg_text FROM messages m WHERE $where ORDER BY m.date_created DESC$limitClause',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();

    return rows.map((r) => r.read<String>('msg_text')).toList();
  }

  /// Text lengths (characters) for every participant in the chat, newest first
  /// per participant and optionally capped by [limitPerParticipant].
  static Future<Map<int, List<int>>> textLengthsByParticipant(
    Chat chat,
    ParticipantResolver resolver, {
    int? sinceMillis,
    int? limitPerParticipant,
  }) async {
    final result = <int, List<int>>{kMeParticipantId: <int>[]};
    final chatId = chat.id;
    if (chatId == null) return result;

    final where = StringBuffer('m.chat_id = ? AND $_realMessageWhereSql AND m.text IS NOT NULL');
    final variables = <Variable<Object>>[Variable.withInt(chatId)];
    if (sinceMillis != null) {
      where.write(' AND m.date_created >= ?');
      variables.add(Variable.withInt(sinceMillis));
    }

    final rows = await AppDb.customSelect(
      '''
      SELECT m.is_from_me AS is_from_me, m.handle_fk AS handle_fk, LENGTH(m.text) AS text_len
      FROM messages m
      WHERE $where
      ORDER BY m.date_created DESC
      ''',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (row.read<int>('is_from_me') == 0) {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) incomingHandleIds.add(handleFk);
      }
    }
    await resolver.resolve(incomingHandleIds);

    for (final row in rows) {
      final length = row.read<int>('text_len');
      if (row.read<int>('is_from_me') != 0) {
        final list = result[kMeParticipantId]!;
        if (limitPerParticipant == null || list.length < limitPerParticipant) {
          list.add(length);
        }
      } else {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) {
          final pid = resolver.participantOf(handleFk);
          final list = result[pid] ??= <int>[];
          if (limitPerParticipant == null || list.length < limitPerParticipant) {
            list.add(length);
          }
        }
      }
    }

    return result;
  }

  /// Raw `expressiveSendStyleId` values — feeds the effects-used bar.
  static Future<List<String>> expressiveSendStyleIds(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await AppDb.customSelect(
      '''
      SELECT m.expressive_send_style_id AS style_id
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.expressive_send_style_id IS NOT NULL
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).get();

    return rows.map((r) => r.read<String>('style_id')).toList();
  }

  /// Edited messages whose `messageSummaryInfo` reports at least one retracted part.
  static Future<int> unsentCount(Chat chat, ParticipantResolver resolver, {bool? fromMe, int? participantId}) async {
    final chatId = chat.id;
    if (chatId == null) return 0;

    final where = StringBuffer(
      'm.chat_id = ? AND $_realMessageWhereSql AND m.date_edited IS NOT NULL AND m.message_summary_info_json IS NOT NULL',
    );
    final variables = <Variable<Object>>[Variable.withInt(chatId)];

    if (fromMe != null) {
      where.write(' AND m.is_from_me = ?');
      variables.add(Variable.withInt(fromMe ? 1 : 0));
    }
    if (fromMe == false && participantId != null) {
      final handles = await resolver.handlesOfAsync(participantId);
      if (handles.isEmpty) return 0;
      where.write(' AND m.handle_fk IN (${_placeholders(handles.length)})');
      variables.addAll(handles.map(Variable.withInt));
    }

    final rows = await AppDb.customSelect(
      'SELECT m.message_summary_info_json AS summary_json FROM messages m WHERE $where',
      variables: variables,
      readsFrom: {AppDb.messagesTable},
    ).get();

    var unsent = 0;
    for (final row in rows) {
      final infos = decodeMessageSummaryInfos(row.readNullable<String>('summary_json'));
      if (infos.firstOrNull?.retractedParts.isNotEmpty ?? false) {
        unsent++;
      }
    }
    return unsent;
  }

  /// Sent vs. received audio-attachment counts, plus what share of received audio was played.
  static Future<({int sent, int received, double? playedOfReceived})> audioStats(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return (sent: 0, received: 0, playedOfReceived: null);

    final countsRow = await AppDb.customSelect(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN m.is_from_me = 1 THEN 1 ELSE 0 END), 0) AS sent,
        COALESCE(SUM(CASE WHEN m.is_from_me = 0 THEN 1 ELSE 0 END), 0) AS received
      FROM attachments a
      INNER JOIN messages m ON a.message_id = m.id
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.has_attachments = 1 AND a.mime_type LIKE 'audio%'
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.attachmentsTable, AppDb.messagesTable},
    ).getSingle();

    final playedRow = await AppDb.customSelect(
      '''
      SELECT COUNT(*) AS c
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.is_from_me = 0 AND m.date_played IS NOT NULL
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();

    final sent = countsRow.read<int>('sent');
    final received = countsRow.read<int>('received');
    final played = playedRow.read<int>('c');
    return (sent: sent, received: received, playedOfReceived: received == 0 ? null : played / received);
  }

  /// Group-membership/name/photo events (`item_type != 0`), ascending by date.
  static Future<List<GroupEventRecord>> groupEvents(Chat chat, ParticipantResolver resolver) async {
    final chatId = chat.id;
    if (chatId == null) return const [];

    final rows = await AppDb.customSelect(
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
      ORDER BY m.date_created ASC
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).get();

    final incomingHandleIds = <int>{};
    for (final row in rows) {
      if (row.read<int>('is_from_me') == 0) {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) incomingHandleIds.add(handleFk);
      }
    }
    await resolver.resolve(incomingHandleIds);

    return rows
        .map(
          (row) => GroupEventRecord(
            itemType: row.readNullable<int>('item_type') ?? 0,
            groupActionType: row.readNullable<int>('group_action_type') ?? 0,
            groupTitle: row.readNullable<String>('group_title'),
            dateMillis: row.read<int>('date_created'),
            senderId: row.read<int>('is_from_me') != 0
                ? kMeParticipantId
                : _senderId(row.readNullable<int>('handle_fk'), resolver),
          ),
        )
        .toList();
  }

  /// Raw who-reacts-to-whom inputs, windowed strictly after [sinceMillis].
  static Future<({List<ReactionMatrixRow> reactionRows, Map<String, int> guidToSender})> reactionMatrixData(
    Chat chat,
    ParticipantResolver resolver, {
    required int sinceMillis,
  }) async {
    final chatId = chat.id;
    if (chatId == null) {
      return (reactionRows: const <ReactionMatrixRow>[], guidToSender: const <String, int>{});
    }

    final messageRows = await AppDb.customSelect(
      '''
      SELECT m.guid AS guid, m.is_from_me AS is_from_me, m.handle_fk AS handle_fk
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql AND m.date_created > ?
      ''',
      variables: [Variable.withInt(chatId), Variable.withInt(sinceMillis)],
      readsFrom: {AppDb.messagesTable},
    ).get();

    final reactionQueryRows = await AppDb.customSelect(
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
      readsFrom: {AppDb.messagesTable},
    ).get();

    final incomingHandleIds = <int>{};
    for (final row in [...messageRows, ...reactionQueryRows]) {
      if (row.read<int>('is_from_me') == 0) {
        final handleFk = row.readNullable<int>('handle_fk');
        if (handleFk != null && handleFk > 0) incomingHandleIds.add(handleFk);
      }
    }
    await resolver.resolve(incomingHandleIds);

    final guidToSender = <String, int>{};
    for (final row in messageRows) {
      final guid = row.readNullable<String>('guid');
      if (guid == null) continue;
      guidToSender[guid] = row.read<int>('is_from_me') != 0
          ? kMeParticipantId
          : _senderId(row.readNullable<int>('handle_fk'), resolver);
    }

    final reactionRows = <ReactionMatrixRow>[];
    for (final row in reactionQueryRows) {
      final targetGuid = row.readNullable<String>('assoc_guid');
      final type = row.readNullable<String>('assoc_type');
      if (targetGuid == null || type == null) continue;
      reactionRows.add(
        ReactionMatrixRow(
          targetGuid: targetGuid,
          reactorId: row.read<int>('is_from_me') != 0
              ? kMeParticipantId
              : _senderId(row.readNullable<int>('handle_fk'), resolver),
          type: type,
        ),
      );
    }

    return (reactionRows: reactionRows, guidToSender: guidToSender);
  }

  /// Absolute earliest "real" message in the chat across its full history.
  static Future<int?> firstMessageMillis(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return null;

    final row = await AppDb.customSelect(
      'SELECT MIN(m.date_created) AS first_ms FROM messages m WHERE m.chat_id = ? AND $_realMessageWhereSql',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return row.readNullable<int>('first_ms');
  }

  /// Cache key input — changes whenever the chat gains or loses real messages.
  static Future<({int count, int latestMillis})> cacheKey(Chat chat) async {
    final chatId = chat.id;
    if (chatId == null) return (count: 0, latestMillis: 0);

    final row = await AppDb.customSelect(
      '''
      SELECT
        COUNT(*) AS total,
        COALESCE(MAX(m.date_created), 0) AS latest_ms
      FROM messages m
      WHERE m.chat_id = ? AND $_realMessageWhereSql
      ''',
      variables: [Variable.withInt(chatId)],
      readsFrom: {AppDb.messagesTable},
    ).getSingle();
    return (count: row.read<int>('total'), latestMillis: row.read<int>('latest_ms'));
  }
}

/// Who sent what in one chat's stats, by person rather than by handle.
///
/// macOS links a merged iMessage/SMS conversation to both of a person's
/// handles and their messages arrive under either one, so keying by
/// `Handle.id` would show one person as two. A participant id is one of the
/// person's local `Handle.id`s: the lowest among their handles linked to the
/// chat (so a current member's id is always in `chat.handles`), or, for someone
/// who has left, the lowest among every handle with their address.
class ParticipantResolver {
  ParticipantResolver(this.chat);

  final Chat chat;
  final Map<int, int> _participantOfHandle = {};
  final Map<int, List<int>> _handlesOfParticipant = {};

  /// Resolves whichever of [handleIds] are new via [HandleRepo].
  Future<void> resolve(Iterable<int> handleIds) async {
    final unknown = handleIds.where((id) => id > 0 && !_participantOfHandle.containsKey(id)).toSet();
    if (unknown.isEmpty) return;

    final fetched = await HandleRepo.findManyByIds(unknown.toList(), hydrateContacts: false);
    final addresses = fetched.map((h) => h.address).where((a) => a.isNotEmpty).toSet();
    final List<Handle> sameAddress = addresses.isEmpty
        ? const []
        : await HandleRepo.findByAddresses(addresses.toList(), hydrateContacts: false);

    final memberIds = chat.handles.map((h) => h.id).whereType<int>().toSet();
    // A handle linked to this chat beats one that is not; between equals, the lower id wins.
    int better(int a, int b) {
      final aIsMember = memberIds.contains(a);
      final bIsMember = memberIds.contains(b);
      return (aIsMember != bIsMember ? aIsMember : a < b) ? a : b;
    }

    for (final group in groupBy(sameAddress, (Handle h) => h.address).values) {
      final ids = group.map((h) => h.id).whereType<int>().toList();
      if (ids.isEmpty) continue;
      final participantId = ids.reduce(better);
      _handlesOfParticipant[participantId] = ids;
      for (final id in ids) {
        _participantOfHandle[id] = participantId;
      }
    }

    // A handle id with no row left stands for itself, and is not looked up again.
    for (final id in unknown) {
      if (_participantOfHandle.containsKey(id)) continue;
      _participantOfHandle[id] = id;
      _handlesOfParticipant[id] = [id];
    }
  }

  /// The participant id for the local `Handle.id` [handleId] (call [resolve] first).
  int participantOf(int handleId) => _participantOfHandle[handleId] ?? handleId;

  /// Every local `Handle.id` [participantId] stands for (call [resolve] first).
  List<int> handlesOf(int participantId) =>
      _handlesOfParticipant[_participantOfHandle[participantId] ?? participantId] ?? [participantId];

  /// Ensures [participantId] is resolved, then returns every local `Handle.id` it stands for.
  Future<List<int>> handlesOfAsync(int participantId) async {
    await resolve([participantId]);
    return handlesOf(participantId);
  }
}
