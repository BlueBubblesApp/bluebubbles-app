import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:drift/drift.dart';

/// Aggregate row counts across the primary local Drift database tables.
class GlobalDbCounts {
  /// Non-deleted message rows in `messages`.
  final int messages;

  /// Non-deleted chat rows in `chats`.
  final int chats;

  /// Total attachment rows in `attachments`.
  final int attachments;

  /// Total handle rows in `handles`.
  final int handles;

  /// Total contact rows in `contacts_v2`.
  final int contacts;

  /// Attachment rows with an `image/*` MIME type.
  final int images;

  /// Attachment rows with a `video/*` MIME type.
  final int videos;

  /// Attachment rows representing shared locations (`text/x-vlocation` or `public.vlocation`).
  final int locations;

  const GlobalDbCounts({
    required this.messages,
    required this.chats,
    required this.attachments,
    required this.handles,
    required this.contacts,
    this.images = 0,
    this.videos = 0,
    this.locations = 0,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlobalDbCounts &&
          messages == other.messages &&
          chats == other.chats &&
          attachments == other.attachments &&
          handles == other.handles &&
          contacts == other.contacts &&
          images == other.images &&
          videos == other.videos &&
          locations == other.locations;

  @override
  int get hashCode => Object.hash(messages, chats, attachments, handles, contacts, images, videos, locations);

  @override
  String toString() =>
      'GlobalDbCounts(messages: $messages, chats: $chats, attachments: $attachments, '
      'handles: $handles, contacts: $contacts, images: $images, videos: $videos, locations: $locations)';
}

/// Aggregated message count for a single sender within a chat.
///
/// Outgoing messages (`isFromMe == true`) are grouped together with `handleFk == null`.
/// Incoming messages (`isFromMe == false`) are grouped by `handleFk` (with `null` for
/// unattributed incoming messages).
class SenderMessageCount {
  final int? handleFk;
  final bool isFromMe;
  final int count;

  const SenderMessageCount({required this.handleFk, required this.isFromMe, required this.count});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SenderMessageCount && handleFk == other.handleFk && isFromMe == other.isFromMe && count == other.count;

  @override
  int get hashCode => Object.hash(handleFk, isFromMe, count);

  @override
  String toString() => 'SenderMessageCount(handleFk: $handleFk, isFromMe: $isFromMe, count: $count)';
}

/// Aggregated attachment MIME-type breakdown and byte total for a chat.
class MimeCategoryStats {
  final int images;
  final int videos;
  final int audio;
  final int other;
  final int totalBytes;

  const MimeCategoryStats({
    required this.images,
    required this.videos,
    required this.audio,
    required this.other,
    required this.totalBytes,
  });

  /// Total number of attachments across all categories.
  int get totalCount => images + videos + audio + other;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MimeCategoryStats &&
          images == other.images &&
          videos == other.videos &&
          audio == other.audio &&
          this.other == other.other &&
          totalBytes == other.totalBytes;

  @override
  int get hashCode => Object.hash(images, videos, audio, other, totalBytes);

  @override
  String toString() =>
      'MimeCategoryStats(images: $images, videos: $videos, audio: $audio, '
      'other: $other, totalBytes: $totalBytes)';
}

/// Message activity count for an hour-of-day bucket (`0` through `23`).
class HourlyBucket {
  final int hour;
  final int count;

  const HourlyBucket({required this.hour, required this.count});

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is HourlyBucket && hour == other.hour && count == other.count;

  @override
  int get hashCode => Object.hash(hour, count);

  @override
  String toString() => 'HourlyBucket(hour: $hour, count: $count)';
}

/// Message activity count for a calendar day, keyed by midnight epoch milliseconds.
class DailyBucket {
  final int dayEpochMs;
  final int count;

  const DailyBucket({required this.dayEpochMs, required this.count});

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is DailyBucket && dayEpochMs == other.dayEpochMs && count == other.count;

  @override
  int get hashCode => Object.hash(dayEpochMs, count);

  @override
  String toString() => 'DailyBucket(dayEpochMs: $dayEpochMs, count: $count)';
}

/// Lightweight projection of an attachment and its owning message metadata for storage analysis.
class StorageAttachmentRow {
  final int id;
  final String? guid;
  final String? transferName;
  final String? mimeType;
  final int? totalBytes;
  final int? messageDateCreated;
  final int? chatId;
  final bool isDownloaded;

  const StorageAttachmentRow({
    required this.id,
    required this.guid,
    required this.transferName,
    required this.mimeType,
    required this.totalBytes,
    required this.messageDateCreated,
    required this.chatId,
    required this.isDownloaded,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StorageAttachmentRow &&
          id == other.id &&
          guid == other.guid &&
          transferName == other.transferName &&
          mimeType == other.mimeType &&
          totalBytes == other.totalBytes &&
          messageDateCreated == other.messageDateCreated &&
          chatId == other.chatId &&
          isDownloaded == other.isDownloaded;

  @override
  int get hashCode =>
      Object.hash(id, guid, transferName, mimeType, totalBytes, messageDateCreated, chatId, isDownloaded);

  @override
  String toString() =>
      'StorageAttachmentRow(id: $id, guid: $guid, transferName: $transferName, '
      'mimeType: $mimeType, totalBytes: $totalBytes, messageDateCreated: $messageDateCreated, '
      'chatId: $chatId, isDownloaded: $isDownloaded)';
}

/// SQLite-native aggregate and projection queries backing chat statistics,
/// server-management local database stats, and the storage analyzer.
///
/// Every query runs aggregation/filtering inside SQLite without hydrating full
/// domain entity graphs in Dart.
class StatsRepository {
  final AppDatabase _db;

  const StatsRepository(this._db);

  /// SQL predicate matching "real" messages (mirrors `ChatStatsQueries.realMessages`):
  /// excludes soft-deleted messages, undated rows, group events (`item_type != 0`),
  /// and tapbacks/stickers/poll votes (`ReactionTypes.associatedTypes`).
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

  /// Fetches global counts across messages, chats, attachments, handles, and contacts
  /// in a single SQL query.
  Future<GlobalDbCounts> getGlobalCounts() async {
    final row = await _db
        .customSelect(
          '''
      SELECT
        (SELECT COUNT(*) FROM messages WHERE date_deleted IS NULL) AS messages,
        (SELECT COUNT(*) FROM chats WHERE date_deleted IS NULL) AS chats,
        (SELECT COUNT(*) FROM attachments) AS attachments,
        (SELECT COUNT(*) FROM handles) AS handles,
        (SELECT COUNT(*) FROM contacts_v2) AS contacts,
        (SELECT COUNT(*) FROM attachments WHERE mime_type LIKE 'image/%') AS images,
        (SELECT COUNT(*) FROM attachments WHERE mime_type LIKE 'video/%') AS videos,
        (SELECT COUNT(*) FROM attachments WHERE mime_type = 'text/x-vlocation' OR uti = 'public.vlocation') AS locations
      ''',
          readsFrom: {_db.messagesTable, _db.chatsTable, _db.attachmentsTable, _db.handlesTable, _db.contactsV2Table},
        )
        .getSingle();

    return GlobalDbCounts(
      messages: row.read<int>('messages'),
      chats: row.read<int>('chats'),
      attachments: row.read<int>('attachments'),
      handles: row.read<int>('handles'),
      contacts: row.read<int>('contacts'),
      images: row.read<int>('images'),
      videos: row.read<int>('videos'),
      locations: row.read<int>('locations'),
    );
  }

  /// Counts real messages in [chatId] grouped by sender, ordered by descending count.
  ///
  /// When provided, [afterMs] is inclusive (`date_created >= afterMs`) and
  /// [beforeMs] is exclusive (`date_created < beforeMs`).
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

  /// Aggregates attachment MIME categories (`images`, `videos`, `audio`, `other`)
  /// and `totalBytes` for non-deleted messages in [chatId].
  ///
  /// When provided, [afterMs] is inclusive (`date_created >= afterMs`) and
  /// [beforeMs] is exclusive (`date_created < beforeMs`).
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

  /// Aggregates real messages in [chatId] into non-empty hourly buckets (`0..23`),
  /// ordered ascending by `hour`.
  ///
  /// [timezoneOffset] shifts timestamps before extracting the hour (defaults to UTC).
  /// When provided, [afterMs] is inclusive and [beforeMs] is exclusive.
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

  /// Aggregates real messages in [chatId] into non-empty daily buckets keyed by
  /// midnight epoch milliseconds, ordered ascending by `dayEpochMs`.
  ///
  /// [timezoneOffset] shifts timestamps into the target timezone before bucketing
  /// and converts the resulting midnight key back to Unix epoch ms (defaults to UTC).
  /// When provided, [afterMs] is inclusive and [beforeMs] is exclusive.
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

  /// Returns lightweight attachment projections for the storage analyzer, optionally
  /// filtered to attachments whose owning message was created strictly before
  /// [beforeDateMs] and/or belongs to [chatId].
  ///
  /// Results are ordered oldest-first by message creation timestamp, then `attachments.id`.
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
