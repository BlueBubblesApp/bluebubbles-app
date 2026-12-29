import 'package:bluebubbles/database/io/attachment.dart' as obx;
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_worker.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox implementation of [StatsRepository] matching `DriftStatsRepository`
/// filtering, bucketing, and projection semantics.
///
/// Every aggregation/projection executes off the UI isolate via [runObxReadOffMain]
/// (or inline when already executing on a background isolate).
class ObjectBoxStatsRepository implements StatsRepository {
  ObjectBoxStatsRepository(this._store);

  final obx.Store _store;

  /// Associated message types excluded from "real" message statistics
  /// (mirrors `DriftStatsRepository._realMessageWhereSql` / `ReactionTypes.associatedTypes`).
  static const Set<String> _nonRealAssociatedTypes = {
    'love',
    'like',
    'dislike',
    'laugh',
    'emphasize',
    'question',
    '-love',
    '-like',
    '-dislike',
    '-laugh',
    '-emphasize',
    '-question',
    '2000',
    '2001',
    '2002',
    '2003',
    '2004',
    '2005',
    '2006',
    '2007',
    '3000',
    '3001',
    '3002',
    '3003',
    '3004',
    '3005',
    '3006',
    '3007',
    'sticker',
    '1000',
    '4000',
    '4001',
  };

  @override
  Future<GlobalDbCounts> getGlobalCounts() {
    return runObxReadOffMain(_store, _getGlobalCountsTx, null);
  }

  static GlobalDbCounts _getGlobalCountsTx(obx.Store store, void _) {
    // Single scan for deleted message IDs gives the live message count via
    // O(1) box.count() - deleted.length, and lets us count attachments in C++
    // (zero Dart Attachment deserialization) subtracting only deleted-message
    // attachments via the indexed @Backlink('message') B-tree.
    final deletedMsgQuery = store.box<obx.Message>().query(obx.Message_.dateDeleted.notNull()).build();
    final List<int> deletedMsgIdList;
    try {
      deletedMsgIdList = deletedMsgQuery.findIds();
    } finally {
      deletedMsgQuery.close();
    }

    final totalMessages = store.box<obx.Message>().count();
    final messages = totalMessages - deletedMsgIdList.length;
    final chats = _countQuery(store.box<obx.Chat>().query(obx.Chat_.dateDeleted.isNull()));
    final handles = store.box<obx.Handle>().count();
    final contacts = store.box<obx.ContactV2>().count();

    final attBox = store.box<obx.Attachment>();
    var attachments = attBox.count();
    var images = 0;
    var videos = 0;
    var locations = 0;

    if (attachments > 0) {
      if (deletedMsgIdList.length <= 2000) {
        images = _countQuery(attBox.query(obx.Attachment_.mimeType.startsWith('image/', caseSensitive: false)));
        videos = _countQuery(attBox.query(obx.Attachment_.mimeType.startsWith('video/', caseSensitive: false)));
        locations = _countQuery(
          attBox.query(
            obx.Attachment_.mimeType
                .equals('text/x-vlocation', caseSensitive: true)
                .or(obx.Attachment_.uti.equals('public.vlocation', caseSensitive: true)),
          ),
        );
        if (deletedMsgIdList.isNotEmpty) {
          for (final m in store.box<obx.Message>().getMany(deletedMsgIdList).whereType<obx.Message>()) {
            for (final a in m.dbAttachments) {
              attachments--;
              final mime = a.mimeType;
              if (_isImageMime(mime)) {
                images--;
              } else if (_isVideoMime(mime)) {
                videos--;
              }
              if (mime == 'text/x-vlocation' || a.uti == 'public.vlocation') {
                locations--;
              }
            }
          }
        }
      } else {
        // Fallback when a huge fraction of messages are soft-deleted.
        final deletedMsgIds = deletedMsgIdList.toSet();
        attachments = 0;
        for (final a in attBox.getAll()) {
          final parentId = a.message.targetId;
          if (parentId > 0 && deletedMsgIds.contains(parentId)) continue;
          attachments++;
          final mime = a.mimeType;
          if (_isImageMime(mime)) {
            images++;
          } else if (_isVideoMime(mime)) {
            videos++;
          }
          if (mime == 'text/x-vlocation' || a.uti == 'public.vlocation') {
            locations++;
          }
        }
      }
    }

    return GlobalDbCounts(
      messages: messages,
      chats: chats,
      attachments: attachments,
      handles: handles,
      contacts: contacts,
      images: images,
      videos: videos,
      locations: locations,
    );
  }

  @override
  Future<List<SenderMessageCount>> getChatMessageCountsBySender(int chatId, {int? afterMs, int? beforeMs}) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(
      _store,
      _getChatMessageCountsBySenderTx,
      (chatId: chatId, afterMs: afterMs, beforeMs: beforeMs),
    );
  }

  static List<SenderMessageCount> _getChatMessageCountsBySenderTx(
    obx.Store store,
    ({int chatId, int? afterMs, int? beforeMs}) args,
  ) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.afterMs, beforeMs: args.beforeMs);
    final counts = <(bool, int?), int>{};

    for (final m in messages) {
      final fromMe = _isFromMe(m);
      final key = (fromMe, fromMe ? null : _handleFkOf(m));
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final result = [
      for (final entry in counts.entries)
        SenderMessageCount(handleFk: entry.key.$2, isFromMe: entry.key.$1, count: entry.value),
    ];

    result.sort((a, b) {
      final countCmp = b.count.compareTo(a.count);
      if (countCmp != 0) return countCmp;
      if (a.isFromMe != b.isFromMe) return a.isFromMe ? -1 : 1;
      final aFk = a.handleFk;
      final bFk = b.handleFk;
      if (aFk == null && bFk == null) return 0;
      if (aFk == null) return -1;
      if (bFk == null) return 1;
      return aFk.compareTo(bFk);
    });

    return result;
  }

  @override
  Future<MimeCategoryStats> getChatAttachmentStats(int chatId, {int? afterMs, int? beforeMs}) {
    if (chatId <= 0) {
      return Future.value(const MimeCategoryStats(images: 0, videos: 0, audio: 0, other: 0, totalBytes: 0));
    }
    return runObxReadOffMain(
      _store,
      _getChatAttachmentStatsTx,
      (chatId: chatId, afterMs: afterMs, beforeMs: beforeMs),
    );
  }

  static MimeCategoryStats _getChatAttachmentStatsTx(
    obx.Store store,
    ({int chatId, int? afterMs, int? beforeMs}) args,
  ) {
    // Use the indexed @Backlink('message') per chat message rather than
    // QueryBuilder.link(), which performs an O(total_attachments) full scan.
    obx.Condition<obx.Message> cond = obx.Message_.chat.equals(args.chatId).and(obx.Message_.dateDeleted.isNull());
    if (args.afterMs != null || args.beforeMs != null) {
      cond = cond.and(obx.Message_.dateCreated.notNull());
    }
    if (args.afterMs != null) {
      cond = cond.and(obx.Message_.dateCreated.greaterOrEqual(args.afterMs!));
    }
    if (args.beforeMs != null) {
      cond = cond.and(obx.Message_.dateCreated.lessThan(args.beforeMs!));
    }
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> messages;
    try {
      messages = query.find();
    } finally {
      query.close();
    }

    var images = 0;
    var videos = 0;
    var audio = 0;
    var other = 0;
    var totalBytes = 0;

    for (final m in messages) {
      for (final a in m.dbAttachments) {
        final mime = a.mimeType;
        if (_isImageMime(mime)) {
          images++;
        } else if (_isVideoMime(mime)) {
          videos++;
        } else if (_isAudioMimeSlash(mime)) {
          audio++;
        } else {
          other++;
        }
        totalBytes += a.totalBytes ?? 0;
      }
    }

    return MimeCategoryStats(images: images, videos: videos, audio: audio, other: other, totalBytes: totalBytes);
  }

  @override
  Future<List<HourlyBucket>> getChatHourlyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  }) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(
      _store,
      _getChatHourlyActivityTx,
      (chatId: chatId, afterMs: afterMs, beforeMs: beforeMs, tzOffsetMs: timezoneOffset.inMilliseconds),
    );
  }

  static List<HourlyBucket> _getChatHourlyActivityTx(
    obx.Store store,
    ({int chatId, int? afterMs, int? beforeMs, int tzOffsetMs}) args,
  ) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.afterMs, beforeMs: args.beforeMs);
    final buckets = <int, int>{};

    for (final m in messages) {
      final ms = m.dateCreated!.millisecondsSinceEpoch;
      final hour = DateTime.fromMillisecondsSinceEpoch(ms + args.tzOffsetMs, isUtc: true).hour;
      buckets[hour] = (buckets[hour] ?? 0) + 1;
    }

    final hours = buckets.keys.toList()..sort();
    return [for (final hour in hours) HourlyBucket(hour: hour, count: buckets[hour]!)];
  }

  @override
  Future<List<DailyBucket>> getChatDailyActivity(
    int chatId, {
    int? afterMs,
    int? beforeMs,
    Duration timezoneOffset = Duration.zero,
  }) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(
      _store,
      _getChatDailyActivityTx,
      (chatId: chatId, afterMs: afterMs, beforeMs: beforeMs, tzOffsetMs: timezoneOffset.inMilliseconds),
    );
  }

  static List<DailyBucket> _getChatDailyActivityTx(
    obx.Store store,
    ({int chatId, int? afterMs, int? beforeMs, int tzOffsetMs}) args,
  ) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.afterMs, beforeMs: args.beforeMs);
    final buckets = <int, int>{};

    for (final m in messages) {
      final ms = m.dateCreated!.millisecondsSinceEpoch;
      final shifted = DateTime.fromMillisecondsSinceEpoch(ms + args.tzOffsetMs, isUtc: true);
      final dayEpochMs = DateTime.utc(shifted.year, shifted.month, shifted.day).millisecondsSinceEpoch - args.tzOffsetMs;
      buckets[dayEpochMs] = (buckets[dayEpochMs] ?? 0) + 1;
    }

    final days = buckets.keys.toList()..sort();
    return [for (final day in days) DailyBucket(dayEpochMs: day, count: buckets[day]!)];
  }

  @override
  Future<List<StorageAttachmentRow>> getStorageAttachmentCandidates({int? beforeDateMs, int? chatId}) {
    if (chatId != null && chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getStorageAttachmentCandidatesTx, (beforeDateMs: beforeDateMs, chatId: chatId));
  }

  static List<StorageAttachmentRow> _getStorageAttachmentCandidatesTx(
    obx.Store store,
    ({int? beforeDateMs, int? chatId}) args,
  ) {
    final rows = <StorageAttachmentRow>[];

    if (args.chatId != null) {
      obx.Condition<obx.Message> cond = obx.Message_.chat.equals(args.chatId!);
      if (args.beforeDateMs != null) {
        cond = cond.and(obx.Message_.dateCreated.lessThan(args.beforeDateMs!));
      }
      final query = store.box<obx.Message>().query(cond).build();
      final List<obx.Message> messages;
      try {
        messages = query.find();
      } finally {
        query.close();
      }

      for (final m in messages) {
        final msgDateMs = m.dateCreated?.millisecondsSinceEpoch;
        if (args.beforeDateMs != null && (msgDateMs == null || msgDateMs >= args.beforeDateMs!)) continue;
        final msgChatId = m.chat.targetId > 0 ? m.chat.targetId : null;
        for (final a in m.dbAttachments) {
          final attId = a.id;
          if (attId == null || attId <= 0) continue;
          rows.add(
            StorageAttachmentRow(
              id: attId,
              guid: a.guid,
              transferName: a.transferName,
              mimeType: a.mimeType,
              totalBytes: a.totalBytes,
              messageDateCreated: msgDateMs,
              chatId: msgChatId,
              isDownloaded: a.isDownloaded,
            ),
          );
        }
      }
    } else {
      final allAttachments = store.box<obx.Attachment>().getAll();
      final msgIds = <int>{
        for (final a in allAttachments)
          if (a.message.targetId > 0) a.message.targetId,
      }.toList();
      final msgById = <int, obx.Message>{};
      if (msgIds.isNotEmpty) {
        for (final m in store.box<obx.Message>().getMany(msgIds).whereType<obx.Message>()) {
          if (m.id != null) msgById[m.id!] = m;
        }
      }
      for (final a in allAttachments) {
        final attId = a.id;
        if (attId == null || attId <= 0) continue;
        final msg = a.message.targetId > 0 ? msgById[a.message.targetId] : null;
        final msgDateMs = msg?.dateCreated?.millisecondsSinceEpoch;
        if (args.beforeDateMs != null && (msgDateMs == null || msgDateMs >= args.beforeDateMs!)) continue;
        final msgChatId = (msg != null && msg.chat.targetId > 0) ? msg.chat.targetId : null;
        rows.add(
          StorageAttachmentRow(
            id: attId,
            guid: a.guid,
            transferName: a.transferName,
            mimeType: a.mimeType,
            totalBytes: a.totalBytes,
            messageDateCreated: msgDateMs,
            chatId: msgChatId,
            isDownloaded: a.isDownloaded,
          ),
        );
      }
    }

    rows.sort((a, b) {
      final dateCmp = (a.messageDateCreated ?? 0).compareTo(b.messageDateCreated ?? 0);
      return dateCmp != 0 ? dateCmp : a.id.compareTo(b.id);
    });
    return rows;
  }

  // ---------------------------------------------------------------------------
  // Chat Stats page projections (backing ChatStatsQueries)
  // ---------------------------------------------------------------------------

  @override
  Future<List<ChatMessageTimestampRow>> getRealMessageTimestamps(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getRealMessageTimestampsTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static List<ChatMessageTimestampRow> _getRealMessageTimestampsTx(
    obx.Store store,
    ({int chatId, int? sinceMillis}) args,
  ) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.sinceMillis, orderByDateAsc: true);
    return [
      for (final m in messages)
        (isFromMe: _isFromMe(m), handleFk: _handleFkOf(m), dateCreated: m.dateCreated!.millisecondsSinceEpoch),
    ];
  }

  @override
  Future<List<int>> getDistinctIncomingHandleIds(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getDistinctIncomingHandleIdsTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static List<int> _getDistinctIncomingHandleIdsTx(obx.Store store, ({int chatId, int? sinceMillis}) args) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.sinceMillis);
    final ids = <int>{};
    for (final m in messages) {
      if (_isFromMe(m)) continue;
      final handleFk = _handleFkOf(m);
      if (handleFk != null && handleFk > 0) {
        ids.add(handleFk);
      }
    }
    return ids.toList();
  }

  @override
  Future<int> getUnattributedMessageCount(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(0);
    return runObxReadOffMain(_store, _getUnattributedMessageCountTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static int _getUnattributedMessageCountTx(obx.Store store, ({int chatId, int? sinceMillis}) args) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.sinceMillis);
    var count = 0;
    for (final m in messages) {
      if (_isFromMe(m)) continue;
      if (_handleFkOf(m) == null) count++;
    }
    return count;
  }

  @override
  Future<List<int>> getReadTimestamps(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getReadTimestampsTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static List<int> _getReadTimestampsTx(obx.Store store, ({int chatId, int? sinceMillis}) args) {
    final messages = _findRealMessagesInChat(store, args.chatId, afterMs: args.sinceMillis);
    final timestamps = <int>[];
    for (final m in messages) {
      if (!_isFromMe(m)) continue;
      final readAt = m.dateRead;
      if (readAt != null) {
        timestamps.add(readAt.millisecondsSinceEpoch);
      }
    }
    timestamps.sort();
    return timestamps;
  }

  @override
  Future<int> getRealMessageCount(int chatId) {
    if (chatId <= 0) return Future.value(0);
    return runObxReadOffMain(_store, _getRealMessageCountTx, chatId);
  }

  static int _getRealMessageCountTx(obx.Store store, int chatId) {
    return _findRealMessagesInChat(store, chatId).length;
  }

  @override
  Future<int> getSentMessageCount(int chatId) {
    if (chatId <= 0) return Future.value(0);
    return runObxReadOffMain(_store, _getSentMessageCountTx, chatId);
  }

  static int _getSentMessageCountTx(obx.Store store, int chatId) {
    var count = 0;
    for (final m in _findRealMessagesInChat(store, chatId)) {
      if (_isFromMe(m)) count++;
    }
    return count;
  }

  @override
  Future<int> getReceivedMessageCount(int chatId, {List<int>? handleIds}) {
    if (chatId <= 0) return Future.value(0);
    if (handleIds != null && handleIds.isEmpty) return Future.value(0);
    return runObxReadOffMain(_store, _getReceivedMessageCountTx, (chatId: chatId, handleIds: handleIds));
  }

  static int _getReceivedMessageCountTx(obx.Store store, ({int chatId, List<int>? handleIds}) args) {
    final allowedHandles = args.handleIds?.toSet();
    var count = 0;
    for (final m in _findRealMessagesInChat(store, args.chatId)) {
      if (_isFromMe(m)) continue;
      if (allowedHandles != null) {
        final fk = _handleFkOf(m);
        if (fk == null || !allowedHandles.contains(fk)) continue;
      }
      count++;
    }
    return count;
  }

  @override
  Future<int> getAttachmentMessageCount(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(0);
    return runObxReadOffMain(_store, _getAttachmentMessageCountTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static int _getAttachmentMessageCountTx(obx.Store store, ({int chatId, int? sinceMillis}) args) {
    var count = 0;
    for (final m in _findRealMessagesInChat(store, args.chatId, afterMs: args.sinceMillis)) {
      if (m.hasAttachments) count++;
    }
    return count;
  }

  @override
  Future<int> getEditedMessageCount(int chatId, {bool? fromMe, List<int>? handleIds}) {
    if (chatId <= 0) return Future.value(0);
    if (fromMe == false && handleIds != null && handleIds.isEmpty) return Future.value(0);
    return runObxReadOffMain(_store, _getEditedMessageCountTx, (chatId: chatId, fromMe: fromMe, handleIds: handleIds));
  }

  static int _getEditedMessageCountTx(obx.Store store, ({int chatId, bool? fromMe, List<int>? handleIds}) args) {
    final allowedHandles = (args.fromMe == false && args.handleIds != null) ? args.handleIds!.toSet() : null;
    final cond = obx.Message_.chat
        .equals(args.chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.dateEdited.notNull());
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> candidates;
    try {
      candidates = query.find();
    } finally {
      query.close();
    }

    var count = 0;
    for (final m in candidates) {
      if (!_isRealMessage(m)) continue;
      if (args.fromMe != null && _isFromMe(m) != args.fromMe) continue;
      if (allowedHandles != null) {
        final fk = _handleFkOf(m);
        if (fk == null || !allowedHandles.contains(fk)) continue;
      }
      count++;
    }
    return count;
  }

  @override
  Future<List<ChatRawReactionRow>> getRawReactionRows(int chatId) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getRawReactionRowsTx, chatId);
  }

  static List<ChatRawReactionRow> _getRawReactionRowsTx(obx.Store store, int chatId) {
    final cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.associatedMessageType.notNull());
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }

    return [
      for (final m in rows)
        if (m.associatedMessageType != null)
          (type: m.associatedMessageType!, isFromMe: _isFromMe(m), handleFk: _handleFkOf(m)),
    ];
  }

  @override
  Future<List<String>> getAttachmentMimeTypes(int chatId) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getAttachmentMimeTypesTx, chatId);
  }

  static List<String> _getAttachmentMimeTypesTx(obx.Store store, int chatId) {
    final cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.hasAttachments.equals(true));
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> messages;
    try {
      messages = query.find();
    } finally {
      query.close();
    }

    final mimeTypes = <String>[];
    for (final m in messages) {
      if (!_isRealMessage(m)) continue;
      for (final a in m.dbAttachments) {
        final mime = a.mimeType;
        if (mime != null) mimeTypes.add(mime);
      }
    }
    return mimeTypes;
  }

  @override
  Future<double> getTextCoverage(int chatId) {
    if (chatId <= 0) return Future.value(1.0);
    return runObxReadOffMain(_store, _getTextCoverageTx, chatId);
  }

  static double _getTextCoverageTx(obx.Store store, int chatId) {
    final messages = _findRealMessagesInChat(store, chatId);
    if (messages.isEmpty) return 1.0;
    var withText = 0;
    for (final m in messages) {
      if (m.text != null) withText++;
    }
    return withText / messages.length;
  }

  @override
  Future<List<String>> getRecentMessageTexts(
    int chatId, {
    required bool fromMe,
    int? limit,
    List<int>? handleIds,
  }) {
    if (chatId <= 0) return Future.value(const []);
    if (limit != null && limit <= 0) return Future.value(const []);
    if (!fromMe && handleIds != null && handleIds.isEmpty) return Future.value(const []);
    return runObxReadOffMain(
      _store,
      _getRecentMessageTextsTx,
      (chatId: chatId, fromMe: fromMe, limit: limit, handleIds: handleIds),
    );
  }

  static List<String> _getRecentMessageTextsTx(
    obx.Store store,
    ({int chatId, bool fromMe, int? limit, List<int>? handleIds}) args,
  ) {
    final allowedHandles = (!args.fromMe && args.handleIds != null) ? args.handleIds!.toSet() : null;
    final cond = obx.Message_.chat
        .equals(args.chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.text.notNull());
    final query = (store.box<obx.Message>().query(cond)
          ..order(obx.Message_.dateCreated, flags: obx.Order.descending)
          ..order(obx.Message_.id, flags: obx.Order.descending))
        .build();
    final List<obx.Message> candidates;
    try {
      candidates = query.find();
    } finally {
      query.close();
    }

    final texts = <String>[];
    for (final m in candidates) {
      if (!_isRealMessage(m)) continue;
      if (_isFromMe(m) != args.fromMe) continue;
      if (allowedHandles != null) {
        final fk = _handleFkOf(m);
        if (fk == null || !allowedHandles.contains(fk)) continue;
      }
      final text = m.text;
      if (text == null) continue;
      texts.add(text);
      if (args.limit != null && texts.length >= args.limit!) break;
    }
    return texts;
  }

  @override
  Future<List<ChatMessageTextLengthRow>> getMessageTextLengths(int chatId, {int? sinceMillis}) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getMessageTextLengthsTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static List<ChatMessageTextLengthRow> _getMessageTextLengthsTx(
    obx.Store store,
    ({int chatId, int? sinceMillis}) args,
  ) {
    obx.Condition<obx.Message> cond = obx.Message_.chat
        .equals(args.chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.text.notNull());
    if (args.sinceMillis != null) {
      cond = cond.and(obx.Message_.dateCreated.greaterOrEqual(args.sinceMillis!));
    }
    final query = (store.box<obx.Message>().query(cond)
          ..order(obx.Message_.dateCreated, flags: obx.Order.descending)
          ..order(obx.Message_.id, flags: obx.Order.descending))
        .build();
    final List<obx.Message> candidates;
    try {
      candidates = query.find();
    } finally {
      query.close();
    }

    return [
      for (final m in candidates)
        if (_isRealMessage(m) && m.text != null)
          (isFromMe: _isFromMe(m), handleFk: _handleFkOf(m), textLength: m.text!.length),
    ];
  }

  @override
  Future<List<String>> getExpressiveSendStyleIds(int chatId) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getExpressiveSendStyleIdsTx, chatId);
  }

  static List<String> _getExpressiveSendStyleIdsTx(obx.Store store, int chatId) {
    final cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.expressiveSendStyleId.notNull());
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> candidates;
    try {
      candidates = query.find();
    } finally {
      query.close();
    }

    return [
      for (final m in candidates)
        if (_isRealMessage(m) && m.expressiveSendStyleId != null) m.expressiveSendStyleId!,
    ];
  }

  @override
  Future<int> getUnsentMessageCount(int chatId, {bool? fromMe, List<int>? handleIds}) {
    if (chatId <= 0) return Future.value(0);
    if (fromMe == false && handleIds != null && handleIds.isEmpty) return Future.value(0);
    return runObxReadOffMain(_store, _getUnsentMessageCountTx, (chatId: chatId, fromMe: fromMe, handleIds: handleIds));
  }

  static int _getUnsentMessageCountTx(obx.Store store, ({int chatId, bool? fromMe, List<int>? handleIds}) args) {
    final allowedHandles = (args.fromMe == false && args.handleIds != null) ? args.handleIds!.toSet() : null;
    final cond = obx.Message_.chat
        .equals(args.chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.dateEdited.notNull());
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> candidates;
    try {
      candidates = query.find();
    } finally {
      query.close();
    }

    var unsent = 0;
    for (final m in candidates) {
      if (!_isRealMessage(m)) continue;
      if (args.fromMe != null && _isFromMe(m) != args.fromMe) continue;
      if (allowedHandles != null) {
        final fk = _handleFkOf(m);
        if (fk == null || !allowedHandles.contains(fk)) continue;
      }
      if (m.messageSummaryInfo.isNotEmpty && m.messageSummaryInfo.first.retractedParts.isNotEmpty) {
        unsent++;
      }
    }
    return unsent;
  }

  @override
  Future<({int sent, int received, double? playedOfReceived})> getAudioStats(int chatId) {
    if (chatId <= 0) return Future.value((sent: 0, received: 0, playedOfReceived: null));
    return runObxReadOffMain(_store, _getAudioStatsTx, chatId);
  }

  static ({int sent, int received, double? playedOfReceived}) _getAudioStatsTx(obx.Store store, int chatId) {
    final messages = _findRealMessagesInChat(store, chatId);
    var sent = 0;
    var received = 0;
    var played = 0;

    for (final m in messages) {
      final fromMe = _isFromMe(m);
      if (!fromMe && m.datePlayed != null) {
        played++;
      }
      if (!m.hasAttachments) continue;
      for (final a in m.dbAttachments) {
        if (_isAudioMimePrefix(a.mimeType)) {
          if (fromMe) {
            sent++;
          } else {
            received++;
          }
        }
      }
    }

    return (sent: sent, received: received, playedOfReceived: received == 0 ? null : played / received);
  }

  @override
  Future<List<ChatRawGroupEventRow>> getGroupEventRows(int chatId) {
    if (chatId <= 0) return Future.value(const []);
    return runObxReadOffMain(_store, _getGroupEventRowsTx, chatId);
  }

  static List<ChatRawGroupEventRow> _getGroupEventRowsTx(obx.Store store, int chatId) {
    final cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull())
        .and(obx.Message_.itemType.notNull())
        .and(obx.Message_.itemType.notEquals(0));
    final query = (store.box<obx.Message>().query(cond)
          ..order(obx.Message_.dateCreated)
          ..order(obx.Message_.id))
        .build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }

    return [
      for (final m in rows)
        (
          itemType: m.itemType ?? 0,
          groupActionType: m.groupActionType ?? 0,
          groupTitle: m.groupTitle,
          dateMillis: m.dateCreated!.millisecondsSinceEpoch,
          isFromMe: _isFromMe(m),
          handleFk: _handleFkOf(m),
        ),
    ];
  }

  @override
  Future<ChatReactionMatrixRawData> getReactionMatrixRawData(int chatId, {required int sinceMillis}) {
    if (chatId <= 0) {
      return Future.value((
        messages: const <({String guid, bool isFromMe, int? handleFk})>[],
        reactions: const <({String targetGuid, String type, bool isFromMe, int? handleFk})>[],
      ));
    }
    return runObxReadOffMain(_store, _getReactionMatrixRawDataTx, (chatId: chatId, sinceMillis: sinceMillis));
  }

  static ChatReactionMatrixRawData _getReactionMatrixRawDataTx(
    obx.Store store,
    ({int chatId, int sinceMillis}) args,
  ) {
    final cond = obx.Message_.chat
        .equals(args.chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.greaterThan(args.sinceMillis));
    final query = store.box<obx.Message>().query(cond).build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }

    final messages = <({String guid, bool isFromMe, int? handleFk})>[];
    final reactions = <({String targetGuid, String type, bool isFromMe, int? handleFk})>[];

    for (final m in rows) {
      final dateMs = m.dateCreated?.millisecondsSinceEpoch;
      if (dateMs == null || dateMs <= args.sinceMillis) continue;
      final fromMe = _isFromMe(m);
      final handleFk = _handleFkOf(m);

      if (_isRealMessage(m) && m.guid != null) {
        messages.add((guid: m.guid!, isFromMe: fromMe, handleFk: handleFk));
      }

      final targetGuid = m.associatedMessageGuid;
      final type = m.associatedMessageType;
      if (targetGuid != null && type != null) {
        reactions.add((targetGuid: targetGuid, type: type, isFromMe: fromMe, handleFk: handleFk));
      }
    }

    return (messages: messages, reactions: reactions);
  }

  @override
  Future<int?> getFirstRealMessageMillis(int chatId) {
    if (chatId <= 0) return Future.value(null);
    return runObxReadOffMain(_store, _getFirstRealMessageMillisTx, chatId);
  }

  static int? _getFirstRealMessageMillisTx(obx.Store store, int chatId) {
    final cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull());
    final query = (store.box<obx.Message>().query(cond)
          ..order(obx.Message_.dateCreated)
          ..order(obx.Message_.id))
        .build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }

    for (final m in rows) {
      if (_isRealMessage(m)) {
        return m.dateCreated!.millisecondsSinceEpoch;
      }
    }
    return null;
  }

  @override
  Future<({int count, int latestMillis})> getChatStatsCacheKey(int chatId) {
    if (chatId <= 0) return Future.value((count: 0, latestMillis: 0));
    return runObxReadOffMain(_store, _getChatStatsCacheKeyTx, chatId);
  }

  static ({int count, int latestMillis}) _getChatStatsCacheKeyTx(obx.Store store, int chatId) {
    final messages = _findRealMessagesInChat(store, chatId);
    var count = 0;
    int? maxMs;
    for (final m in messages) {
      count++;
      final ms = m.dateCreated!.millisecondsSinceEpoch;
      if (maxMs == null || ms > maxMs) {
        maxMs = ms;
      }
    }
    return (count: count, latestMillis: maxMs ?? 0);
  }

  static List<obx.Message> _findRealMessagesInChat(
    obx.Store store,
    int chatId, {
    int? afterMs,
    int? beforeMs,
    bool orderByDateAsc = false,
  }) {
    obx.Condition<obx.Message> cond = obx.Message_.chat
        .equals(chatId)
        .and(obx.Message_.dateDeleted.isNull())
        .and(obx.Message_.dateCreated.notNull());
    if (afterMs != null) {
      cond = cond.and(obx.Message_.dateCreated.greaterOrEqual(afterMs));
    }
    if (beforeMs != null) {
      cond = cond.and(obx.Message_.dateCreated.lessThan(beforeMs));
    }

    final builder = store.box<obx.Message>().query(cond);
    if (orderByDateAsc) {
      builder
        ..order(obx.Message_.dateCreated)
        ..order(obx.Message_.id);
    }
    final query = builder.build();
    final List<obx.Message> rows;
    try {
      rows = query.find();
    } finally {
      query.close();
    }

    return [
      for (final m in rows)
        if (_isRealMessage(m) && _inDateWindow(m.dateCreated, afterMs: afterMs, beforeMs: beforeMs)) m,
    ];
  }

  static int _countQuery<T>(obx.QueryBuilder<T> builder) {
    final query = builder.build();
    try {
      return query.count();
    } finally {
      query.close();
    }
  }

  static bool _isRealMessage(obx.Message m) {
    if (m.dateDeleted != null) return false;
    if (m.dateCreated == null) return false;
    if (m.itemType != null && m.itemType != 0) return false;
    if (m.associatedMessageGuid != null &&
        m.associatedMessageType != null &&
        _nonRealAssociatedTypes.contains(m.associatedMessageType)) {
      return false;
    }
    return true;
  }

  static bool _inDateWindow(DateTime? date, {int? afterMs, int? beforeMs}) {
    if (afterMs == null && beforeMs == null) return true;
    final ms = date?.millisecondsSinceEpoch;
    if (ms == null) return false;
    if (afterMs != null && ms < afterMs) return false;
    if (beforeMs != null && ms >= beforeMs) return false;
    return true;
  }

  static bool _isFromMe(obx.Message m) => m.isFromMe ?? false;

  static int? _handleFkOf(obx.Message m) {
    final targetId = m.handleRelation.targetId;
    return targetId > 0 ? targetId : null;
  }

  static bool _isImageMime(String? mime) => mime != null && mime.toLowerCase().startsWith('image/');

  static bool _isVideoMime(String? mime) => mime != null && mime.toLowerCase().startsWith('video/');

  static bool _isAudioMimeSlash(String? mime) => mime != null && mime.toLowerCase().startsWith('audio/');

  static bool _isAudioMimePrefix(String? mime) => mime != null && mime.toLowerCase().startsWith('audio');
}
