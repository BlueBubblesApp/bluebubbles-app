import 'package:bluebubbles/database/entities/message_entity.dart';

/// Persistence contract for [Message] rows, full-text search, and batched hydration.
abstract interface class MessageRepository {
  /// Returns paginated messages for [chatId] ordered by `dateCreated DESC`,
  /// batch-hydrated with sender [Message.handle] and [Message.attachments].
  Future<List<Message>> getMessagesForChat(
    int chatId, {
    int limit = 25,
    int offset = 0,
    bool includeDeleted = false,
    bool includeSendLater = true,
  });

  /// Returns paginated or window-bounded message IDs for [chatId].
  ///
  /// When [searchAround] is null, returns IDs ordered by `dateCreated DESC` (optionally
  /// filtered by `dateCreated >= since`). When [searchAround] is provided, returns up to
  /// [limit] IDs strictly before [searchAround] (`dateCreated DESC`) followed by up to
  /// [limit] IDs strictly after [searchAround] (`dateCreated ASC`).
  Future<List<int>> findIdsForChat(
    int chatId, {
    int offset = 0,
    int limit = 25,
    bool includeDeleted = false,
    int? since,
    int? searchAround,
  });

  /// Returns hydrated non-deleted messages in [chatId] surrounding [target]:
  /// up to [before] messages strictly older (`dateCreated < target`) and up to
  /// [after] messages strictly newer (`dateCreated > target`).
  Future<List<Message>> findAroundTimestamp(int chatId, DateTime target, {int before = 25, int after = 25});

  /// Returns the count of non-deleted messages in [chatId] with `dateCreated > after`.
  Future<int> countNewerInChat(int chatId, DateTime after);

  /// Returns all persisted message primary keys.
  Future<List<int>> findAllIds();

  /// Returns all non-null persisted message GUIDs.
  Future<List<String>> findAllNonNullGuids();

  /// Returns hydrated messages with `dateCreated > after`.
  Future<List<Message>> findCreatedAfter(DateTime after);

  /// Returns IDs of chatless messages (`chatId == null`) whose serialized metadata
  /// contains `'FetchedAt'` or `'Md5'` (used for legacy Desktop 2.1.4/2.1.5 repair).
  Future<List<int>> findChatlessMetadataMessageIds();

  /// Returns IDs of messages whose `balloonBundleId` contains [substring],
  /// optionally filtered by [associatedMessageType] and non-null `guid`.
  Future<List<int>> findIdsByBalloonBundleSubstring(
    String substring, {
    String? associatedMessageType,
    bool requireGuid = false,
  });

  /// Returns IDs of placed sticker messages (`associatedMessageType == 'sticker'` with non-null `guid`).
  Future<List<int>> findPlacedStickerIds();

  /// Returns IDs of emoji tapback/removal messages missing `associatedMessageEmoji` (with non-null `guid`).
  Future<List<int>> findEmojiReactionIdsMissingEmoji();

  /// Looks up a single hydrated message by primary key [id].
  Future<Message?> findById(int id);

  /// Batch-fetches hydrated messages for [ids].
  Future<List<Message>> findManyByIds(List<int> ids);

  /// Looks up a single hydrated message by unique [guid].
  Future<Message?> findByGuid(String guid);

  /// Batch-fetches hydrated messages matching any guid in [guids].
  Future<List<Message>> findByGuids(List<String> guids);

  /// Returns the subset of [guids] that already exist in storage (lightweight, no hydration).
  Future<Set<String>> findExistingGuids(List<String> guids);

  /// Returns the newest non-deleted message for [chatId], excluding Send Later messages when [excludeSendLater] is true.
  Future<Message?> findLatestForChat(int chatId, {bool excludeSendLater = true});

  /// Returns all hydrated messages whose `associatedMessageGuid` equals [associatedGuid], ordered by `dateCreated ASC`.
  Future<List<Message>> findByAssociatedGuid(String associatedGuid);

  /// Batch-fetches associated messages (reactions, tapbacks, stickers, app turns) for all [guids],
  /// grouped by `associatedMessageGuid` and ordered by `dateCreated ASC`.
  Future<Map<String, List<Message>>> findAssociatedMessagesForGuids(List<String> guids);

  /// Returns non-deleted messages belonging to the reply or poll thread rooted at [rootGuid],
  /// ordered by `dateCreated ASC`.
  Future<List<Message>> findByThreadOriginator(
    String rootGuid, {
    bool includeOriginator = false,
    bool includeAssociated = false,
  });

  /// Returns non-deleted bookmarked messages, optionally filtered to [chatId], ordered by `dateCreated DESC`.
  Future<List<Message>> findBookmarked({int? chatId});

  /// Returns Send Later messages (`scheduleType == Message.sendLaterType`), ordered by due `dateCreated ASC`.
  Future<List<Message>> findSendLaterMessages({bool includeDeleted = false});

  /// Returns non-deleted messages in [chatId] that contain URL previews or detected links,
  /// ordered by `dateCreated DESC`.
  Future<List<Message>> findMessagesWithLinks(int chatId, {int limit = 50, int offset = 0});

  /// Searches non-deleted messages matching all whitespace-separated tokens in [query]
  /// (case-insensitive across `text` and `subject`), returning hydrated [Message]s with
  /// [Message.chat], [Message.handle], and [Message.attachments] ordered newest-first.
  ///
  /// Optional filters ([chatId], [excludeReactions], [isFromMe], [handleFk], [handleId],
  /// [sinceMs]) are evaluated in the storage query before applying [limit] and [offset].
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
  });

  /// Inserts or updates [message] (matched by `guid`, or `id` when `guid` is null) and returns
  /// the saved hydrated [Message] with its assigned `id`.
  Future<Message> upsertMessage(Message message);

  /// Upserts [messages] inside a single transaction, preserving existing `chatId`/`handleFk` when omitted
  /// on incoming updates and assigning each message's persisted `id`.
  Future<List<Message>> bulkUpsertMessages(List<Message> messages);

  /// Replaces the persisted row with [oldGuid] (typically a `temp-...` guid) in-place with [replacement],
  /// preserving its local `id` so attachment and chat pointers remain intact.
  Future<Message?> replaceMessage(String oldGuid, Message replacement);

  /// Soft-deletes the message identified by [guid] by setting `dateDeleted`.
  Future<void> softDelete(String guid, DateTime deletedAt);

  /// Permanently deletes the message identified by [guid].
  Future<void> deleteByGuid(String guid);

  /// Permanently deletes all messages with primary keys in [ids].
  Future<void> deleteManyByIds(List<int> ids);

  /// Marks `hasEffectPlayed = true` for the message identified by [guid].
  Future<void> setEffectPlayed(String guid);

  /// Updates `datePlayed` for the message identified by [guid].
  Future<void> setDatePlayed(String guid, DateTime played);

  /// Reassigns `handleFk` from [oldHandleId] to [newHandleId] and returns the number of updated rows.
  Future<int> relinkMessagesToHandle(int oldHandleId, int newHandleId);

  /// Links messages whose server `handleId` equals [originalRowId] to local [handleId].
  ///
  /// When [onlyUnlinked] is true (default), updates only messages with `handleFk IS NULL`.
  /// When [onlyUnlinked] is false, updates messages where `handleFk IS NULL` or `handleFk != handleId`.
  /// When [incomingOnly] is true, restricts updates to incoming messages (`isFromMe == false`).
  Future<int> relinkHandleByRowId(
    int handleId,
    int originalRowId, {
    bool onlyUnlinked = true,
    bool incomingOnly = false,
  });

  /// Returns the count of messages for [chatId] (excluding soft-deleted messages by default).
  Future<int> countForChat(int chatId, {bool includeDeleted = false});

  /// Emits whenever persisted messages change (used by Android bubbles to refresh when
  /// another engine writes to the shared store).
  Stream<void> watchMessageChanges();
}
