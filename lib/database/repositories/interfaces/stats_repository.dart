/// Aggregate row counts across the primary local database stores.
class GlobalDbCounts {
  /// Non-deleted message rows.
  final int messages;

  /// Non-deleted chat rows.
  final int chats;

  /// Total attachment rows.
  final int attachments;

  /// Total handle rows.
  final int handles;

  /// Total contact rows.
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

/// Raw message timestamp projection used by `ChatStatsQueries.timestampsByParticipant`.
typedef ChatMessageTimestampRow = ({bool isFromMe, int? handleFk, int dateCreated});

/// Raw reaction row projection used by `ChatStatsQueries.reactions`.
typedef ChatRawReactionRow = ({String type, bool isFromMe, int? handleFk});

/// Raw text length projection used by `ChatStatsQueries.textLengthsByParticipant`.
typedef ChatMessageTextLengthRow = ({bool isFromMe, int? handleFk, int textLength});

/// Raw group-event projection used by `ChatStatsQueries.groupEvents`.
typedef ChatRawGroupEventRow = ({
  int itemType,
  int groupActionType,
  String? groupTitle,
  int dateMillis,
  bool isFromMe,
  int? handleFk,
});

/// Raw message & reaction projections used by `ChatStatsQueries.reactionMatrixData`.
typedef ChatReactionMatrixRawData = ({
  List<({String guid, bool isFromMe, int? handleFk})> messages,
  List<({String targetGuid, String type, bool isFromMe, int? handleFk})> reactions,
});

/// Persistence contract for aggregate and projection queries backing chat statistics,
/// server-management local database stats, and the storage analyzer.
abstract interface class StatsRepository {
  /// Fetches global counts across messages, chats, attachments, handles, and contacts.
  Future<GlobalDbCounts> getGlobalCounts();

  /// Counts real messages in [chatId] grouped by sender, ordered by descending count.
  ///
  /// When provided, [afterMs] is inclusive (`date_created >= afterMs`) and
  /// [beforeMs] is exclusive (`date_created < beforeMs`).
  Future<List<SenderMessageCount>> getChatMessageCountsBySender(int chatId, {int? afterMs, int? beforeMs});

  /// Aggregates attachment MIME categories (`images`, `videos`, `audio`, `other`)
  /// and `totalBytes` for non-deleted messages in [chatId].
  Future<MimeCategoryStats> getChatAttachmentStats(int chatId, {int? afterMs, int? beforeMs});

  /// Aggregates real messages in [chatId] into non-empty hourly buckets (`0..23`),
  /// ordered ascending by `hour`.
  Future<List<HourlyBucket>> getChatHourlyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  });

  /// Aggregates real messages in [chatId] into non-empty daily buckets keyed by
  /// midnight epoch milliseconds, ordered ascending by `dayEpochMs`.
  Future<List<DailyBucket>> getChatDailyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  });

  /// Returns lightweight attachment projections for the storage analyzer, optionally
  /// filtered to attachments whose owning message was created strictly before
  /// [beforeDateMs] and/or belongs to [chatId].
  Future<List<StorageAttachmentRow>> getStorageAttachmentCandidates({int? beforeDateMs, int? chatId});

  // ---------------------------------------------------------------------------
  // Chat Stats page projections (backing ChatStatsQueries)
  // ---------------------------------------------------------------------------

  /// Ascending timestamp projections for all real messages in [chatId].
  Future<List<ChatMessageTimestampRow>> getRealMessageTimestamps(int chatId, {int? sinceMillis});

  /// Distinct positive `handleFk` values for incoming real messages in [chatId].
  Future<List<int>> getDistinctIncomingHandleIds(int chatId, {int? sinceMillis});

  /// Count of incoming real messages in [chatId] whose sender handle is missing/unattributed.
  Future<int> getUnattributedMessageCount(int chatId, {int? sinceMillis});

  /// Ascending `dateRead` epoch millis for outgoing real messages in [chatId] that were read.
  Future<List<int>> getReadTimestamps(int chatId, {int? sinceMillis});

  /// Total count of real messages in [chatId].
  Future<int> getRealMessageCount(int chatId);

  /// Count of outgoing (`isFromMe == true`) real messages in [chatId].
  Future<int> getSentMessageCount(int chatId);

  /// Count of incoming (`isFromMe == false`) real messages in [chatId],
  /// optionally filtered to senders in [handleIds].
  Future<int> getReceivedMessageCount(int chatId, {List<int>? handleIds});

  /// Count of real messages with attachments in [chatId].
  Future<int> getAttachmentMessageCount(int chatId, {int? sinceMillis});

  /// Count of edited real messages in [chatId], optionally filtered by [fromMe] and/or [handleIds].
  Future<int> getEditedMessageCount(int chatId, {bool? fromMe, List<int>? handleIds});

  /// Raw reaction rows (including removals) in [chatId].
  Future<List<ChatRawReactionRow>> getRawReactionRows(int chatId);

  /// Non-null MIME types of attachments belonging to real messages in [chatId].
  Future<List<String>> getAttachmentMimeTypes(int chatId);

  /// Share (`0.0..1.0`) of real messages in [chatId] with non-null `text` (returns `1.0` when empty).
  Future<double> getTextCoverage(int chatId);

  /// Most recent non-null message texts for one side of [chatId], ordered newest first.
  Future<List<String>> getRecentMessageTexts(
    int chatId, {
    required bool fromMe,
    int? limit,
    List<int>? handleIds,
  });

  /// Character lengths for non-null texts of real messages in [chatId], ordered newest first.
  Future<List<ChatMessageTextLengthRow>> getMessageTextLengths(int chatId, {int? sinceMillis});

  /// Non-null `expressiveSendStyleId` values for real messages in [chatId].
  Future<List<String>> getExpressiveSendStyleIds(int chatId);

  /// Count of edited real messages in [chatId] that have at least one retracted (unsent) part.
  Future<int> getUnsentMessageCount(int chatId, {bool? fromMe, List<int>? handleIds});

  /// Sent/received audio-attachment counts and played ratio of received audio in [chatId].
  Future<({int sent, int received, double? playedOfReceived})> getAudioStats(int chatId);

  /// Group-membership/name/photo events (`itemType != 0`) in [chatId], ascending by timestamp.
  Future<List<ChatRawGroupEventRow>> getGroupEventRows(int chatId);

  /// Raw message senders and reactions strictly after [sinceMillis] for the reaction matrix.
  Future<ChatReactionMatrixRawData> getReactionMatrixRawData(int chatId, {required int sinceMillis});

  /// Earliest `dateCreated` millis among real messages in [chatId], or `null` if none.
  Future<int?> getFirstRealMessageMillis(int chatId);

  /// Total real message count and latest `dateCreated` millis (`0` when empty) for cache invalidation.
  Future<({int count, int latestMillis})> getChatStatsCacheKey(int chatId);
}
