import 'package:bluebubbles/database/entities/chat_entity.dart';

/// Typed field selectors for partial updates in [ChatRepository.upsertChat].
enum ChatUpdateField {
  chatIdentifier,
  displayName,
  style,
  isArchived,
  isPinned,
  pinIndex,
  hasUnreadMessage,
  muteType,
  muteArgs,
  autoSendReadReceipts,
  autoSendTypingIndicators,
  textFieldText,
  textFieldAttachments,
  latestMessage,
  dateDeleted,
  lockChatName,
  lockChatIcon,
  lastReadMessageGuid,
  customThemes,
  customAvatarPath,
  customBackgroundPath,
  wallpaperSettings,
  knownGroupPhotoGuid,
}

/// Persistence contract for [Chat] conversations and their participant handles.
abstract interface class ChatRepository {
  /// Returns non-deleted chats ordered by `isPinned DESC, pinIndex ASC NULLS LAST, latestMessageDate DESC`,
  /// batch-hydrated with [Chat.latestMessage], ordered [Chat.handles] (with each handle's [Handle.contacts]),
  /// and [Chat.customGroupIds].
  Future<List<Chat>> getActiveChats({int? limit, int? offset});

  /// Returns all soft-deleted chats ordered by `dateDeleted DESC`, hydrated.
  Future<List<Chat>> getDeletedChats();

  /// Returns every chat (active and soft-deleted), hydrated.
  Future<List<Chat>> getAllChats();

  /// Returns the count of active (non-deleted) chats.
  Future<int> countActiveChats();

  /// Streams the live count of active (non-deleted) chats.
  Stream<int> watchActiveChatCount();

  /// Streams the most recently created active chat (highest `id` where `dateDeleted IS NULL`), hydrated.
  Stream<Chat?> watchNewestActiveChat();

  /// Returns all non-deleted chats with `id > afterId`, ordered by `id ASC`, hydrated.
  Future<List<Chat>> findActiveAfterId(int afterId);

  /// Looks up a single hydrated chat by primary key [id].
  Future<Chat?> findById(int id);

  /// Batch-fetches hydrated chats matching any primary key in [ids], preserving input order.
  Future<List<Chat>> findByIds(List<int> ids);

  /// Lightweight mapping of chat primary key -> unique `guid` for [ids].
  Future<Map<int, String>> findGuidsByIds(List<int> ids);

  /// Returns paginated chat primary keys. When [ids] is non-empty, restricts to matching chats;
  /// otherwise returns active (non-deleted) chat IDs ordered by `latestMessageDate DESC`.
  Future<List<int>> findChatIds({List<int>? ids, int limit = 15, int offset = 0});

  /// Looks up a single hydrated chat by unique [guid].
  Future<Chat?> findByGuid(String guid);

  /// Looks up a single hydrated chat by [chatIdentifier].
  Future<Chat?> findByChatIdentifier(String identifier);

  /// Batch-fetches hydrated chats matching any guid in [guids].
  Future<List<Chat>> findByGuids(List<String> guids);

  /// Returns hydrated chats linked to any handle with [address].
  Future<List<Chat>> findByHandleAddress(String address, {bool includeDeleted = false});

  /// Inserts or updates [chat] by `guid` and returns the saved hydrated [Chat] with its assigned `id`.
  ///
  /// When [updateFields] is provided and an existing row is found, only the specified fields
  /// are updated on the existing row; all other columns are preserved.
  /// When [syncHandles] is `true`, replaces participant handle links with [chat.handles] in order.
  Future<Chat> upsertChat(Chat chat, {Set<ChatUpdateField>? updateFields, bool syncHandles = false});

  /// Upserts [chats] in a single transaction, assigning each chat's persisted `id`.
  Future<List<Chat>> bulkUpsertChats(List<Chat> chats);

  /// Updates the denormalized `latestMessageId` and `latestMessageDate` fields on [chatId].
  Future<void> updateLatestMessage(int chatId, int? messageId, DateTime? latestDate);

  /// Updates `pinIndex` for each entry in [pinIndexesByChatId] within a single transaction.
  Future<void> updatePinOrder(Map<int, int?> pinIndexesByChatId);

  /// Clears `hasUnreadMessage` on every chat in [chatIds].
  Future<void> markAllRead(List<int> chatIds);

  /// Soft-deletes the chat identified by [guid] by setting `dateDeleted`.
  Future<void> softDelete(String guid, DateTime deletedAt);

  /// Soft-deletes the chat identified by [guid], marks it read (`hasUnreadMessage = false`),
  /// and clears any persisted composer draft so it does not reappear if the chat is restored.
  Future<void> softDeleteAndMarkRead(String guid, DateTime deletedAt);

  /// Restores a soft-deleted chat identified by [guid] by clearing `dateDeleted`.
  Future<void> unDelete(String guid);

  /// Permanently deletes [chatId] (cascading messages, attachments, and junction links).
  Future<void> deleteChat(int chatId);

  /// Soft-deletes all non-deleted messages belonging to [chatId].
  Future<void> clearTranscript(int chatId, {DateTime? deletedAt});

  /// Replaces the participant handle links for [chatId] with [handleIds], preserving order.
  Future<void> setHandles(int chatId, List<int> handleIds);

  /// Links [handleId] to any chat whose `chatIdentifier` equals [address] or whose `guid`
  /// ends with `';-;$address'` and currently has no participant handles linked, returning
  /// the number of updated chats.
  Future<int> linkHandleToEmptyChats(int handleId, String address);
}
