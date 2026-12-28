import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart' show MessageSaveResult;
import 'package:bluebubbles/services/backend/actions/chat_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:universal_io/io.dart';

class ChatInterface {
  static Future<void> clearNotificationForChat({required int chatId, required String chatGuid, int? readBefore}) async {
    final data = {'chatId': chatId, 'chatGuid': chatGuid, 'readBefore': readBefore};

    if (isIsolate) {
      return await ChatActions.clearNotificationForChat(data);
    } else if (!LifecycleSvc.isBubble) {
      return await TaskRunnerSvc.runHeavy(
        'clearNotificationForChat',
        () => ChatActions.clearNotificationForChat(data),
        onNativeIsolate: () =>
            GetIt.I<GlobalIsolate>().send<void>(IsolateRequestType.clearNotificationForChat, input: data),
      );
    }
  }

  static Future<void> markAllChatsRead({required List<int> chatIds, required bool shouldMarkOnServer}) {
    return ChatActions.markAllChatsRead({'chatIds': chatIds, 'shouldMarkOnServer': shouldMarkOnServer});
  }

  static Future<void> markChatReadUnread({
    required String chatGuid,
    required bool markAsRead,
    required bool shouldMarkOnServer,
  }) {
    return ChatActions.markChatReadUnread({
      'chatGuid': chatGuid,
      'markAsRead': markAsRead,
      'shouldMarkOnServer': shouldMarkOnServer,
    });
  }

  static Future<void> startTyping({required String chatGuid}) {
    return ChatActions.startTyping({'chatGuid': chatGuid});
  }

  static Future<void> stopTyping({required String chatGuid}) {
    return ChatActions.stopTyping({'chatGuid': chatGuid});
  }

  static Future<int?> saveChat({
    required String guid,
    required Map<String, dynamic> chatData,
    required Map<String, bool> updateFlags,
  }) {
    return ChatActions.saveChat({'guid': guid, 'chatData': chatData, 'updateFlags': updateFlags});
  }

  static Future<void> deleteChat({required int chatId, required List<int> messageIds, List<int> handleIds = const []}) {
    return ChatActions.deleteChat({'chatId': chatId, 'messageIds': messageIds, 'handleIds': handleIds});
  }

  static Future<void> softDeleteChat({required Map<String, dynamic> chatData}) {
    return ChatActions.softDeleteChat({'chatData': chatData});
  }

  static Future<void> unDeleteChat({required Map<String, dynamic> chatData}) {
    return ChatActions.unDeleteChat({'chatData': chatData});
  }

  static Future<MessageSaveResult> addMessageToChat({
    required Map<String, dynamic> messageData,
    List<Map<String, dynamic>> attachmentsData = const [],
    required Map<String, dynamic> chatData,
    required Map<String, dynamic> latestMessageData,
    required bool checkForMessageText,
  }) async {
    final result = await ChatActions.addMessageToChatEntity(
      inputMessage: Message.fromMap(messageData),
      inputAttachments: attachmentsData.map(Attachment.fromMap).toList(),
      inputChat: Chat.fromMap(chatData),
      inputLatest: Message.fromMap(latestMessageData),
      checkForMessageText: checkForMessageText,
    );

    Message? message = result.message;
    if (message == null) {
      Logger.warn('[addMessageToChat] Message was null after save, attempting to resolve by GUID');
      final guid = messageData['guid'] as String?;
      if (guid != null) {
        message = await MessageRepo.findByGuid(guid);
        if (message != null) {
          Logger.info('[addMessageToChat] Successfully resolved message by GUID');
        } else {
          Logger.error('[addMessageToChat] Failed to resolve message by GUID: $guid');
        }
      }
    }

    message ??= Message.fromMap(messageData);
    return MessageSaveResult(message, result.isNewer);
  }

  static Future<List<Message>> loadSupplementalData({required List<String> messageGuids}) {
    return ChatActions.loadSupplementalDataEntities(messageGuids);
  }

  static Future<({List<Chat> chats, List<int> affectedHandleIds})> bulkSyncChats({
    required List<Map<String, dynamic>> chatsData,
  }) async {
    final data = {'chatsData': chatsData};

    final result = await TaskRunnerSvc.runHeavy(
      'bulkSyncChats',
      () => ChatActions.bulkSyncChats(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<Map<String, dynamic>>(IsolateRequestType.bulkSyncChats, input: data),
    );

    final chatIds = (result['chatIds'] as List).cast<int>();
    final affectedHandleIds = (result['affectedHandleIds'] as List).cast<int>();
    final chats = await _hydrateChatsByIds(chatIds);
    return (chats: chats, affectedHandleIds: affectedHandleIds);
  }

  /// The chat's messages: a page at [offset], newest first; [limit] either side of [searchAround]; or, with [since]
  /// (milliseconds since epoch), every message created at or after it, newest first.
  static Future<List<Message>> getMessagesAsync({
    required int chatId,
    required String chatGuid,
    required List<Map<String, dynamic>> participantsData,
    int offset = 0,
    int limit = 25,
    bool includeDeleted = false,
    int? searchAround,
    int? since,
    bool hydrateAttachments = true,
  }) {
    final participants = participantsData.map(Handle.fromMap).toList();
    return ChatActions.getMessagesForChatEntities(
      chatId: chatId,
      participants: participants,
      offset: offset,
      limit: limit,
      includeDeleted: includeDeleted,
      searchAround: searchAround,
      since: since,
    );
  }

  static Future<List<Handle>> getParticipantsAsync({required int chatId, required String chatGuid}) async {
    final chat = await ChatRepo.findById(chatId);
    return chat?.handles ?? const [];
  }

  static Future<void> clearTranscriptAsync({required int chatId, required String chatGuid}) {
    return ChatRepo.clearTranscript(chatId);
  }

  static Future<List<Chat>> getChatsAsync({int limit = 15, int offset = 0, List<int> ids = const []}) async {
    if (ids.isNotEmpty) {
      final sliced = ids.skip(offset).take(limit).toList();
      return _hydrateChatsByIds(sliced);
    }
    return ChatRepo.getActiveChats(limit: limit, offset: offset);
  }

  /// Fetches the group chat icon from the server, caches it on disk, and persists `customAvatarPath`.
  static Future<void> getIcon(Chat c, {bool force = false}) async {
    if (kIsWeb) return;
    if (!force && c.lockChatIcon) return;
    final response = await HttpSvc.chat.getIcon(c.guid).catchError((err, stack) async {
      Logger.error("Failed to get chat icon for chat ${c.getTitle()}", error: err, trace: stack);
      return Response(statusCode: 500, requestOptions: RequestOptions(path: ""));
    });
    if (response.statusCode != 200 || isNullOrEmpty(response.data)) {
      if (c.customAvatarPath != null) {
        final existingFile = File(c.customAvatarPath!);
        if (await existingFile.exists()) {
          await existingFile.delete(recursive: true);
        }
        c.customAvatarPath = null;
        await ChatRepo.upsertChat(c, updateFlags: const {'updateCustomAvatarPath': true});
      }
    } else {
      Logger.debug("Got chat icon for chat ${c.getTitle()}");
      final file = File(FilesystemSvc.chatAvatarPath(c.guid));
      await file.create(recursive: true);
      await file.writeAsBytes(response.data);
      c.customAvatarPath = file.path;
      await ChatRepo.upsertChat(c, updateFlags: const {'updateCustomAvatarPath': true});
    }
  }

  /// Toggle unread status on [chat] and persist via Drift, clearing local notifications
  /// and sending private-API read/unread updates when requested.
  static Future<Chat> toggleHasUnreadAsync(
    Chat chat,
    bool hasUnread, {
    bool force = false,
    bool clearLocalNotifications = true,
    bool privateMark = true,
    int? readBefore,
  }) async {
    if (kIsDesktop && !hasUnread) {
      NotificationsSvc.clearDesktopNotificationsForChat(chat.guid, readBefore: readBefore);
    }

    if (chat.hasUnreadMessage == hasUnread && !force) return chat;
    chat.hasUnreadMessage = hasUnread;
    await ChatRepo.upsertChat(chat, updateFlags: const {'updateHasUnreadMessage': true});

    try {
      if (clearLocalNotifications && !hasUnread && chat.id != null) {
        await clearNotificationForChat(chatId: chat.id!, chatGuid: chat.guid, readBefore: readBefore);
      }
      if (privateMark && (chat.autoSendReadReceipts ?? SettingsSvc.settings.privateMarkChatAsRead.value)) {
        await markChatReadUnread(chatGuid: chat.guid, markAsRead: !hasUnread, shouldMarkOnServer: true);
      }
    } catch (e, s) {
      Logger.warn("Failed to mark chat as read", error: e, trace: s, tag: 'ChatInterface');
    }

    return chat;
  }

  /// A remote read through [readBefore] (epoch ms) that missed a newer incoming message leaves the chat unread, so
  /// this only clears the read messages' notifications. Returns false when the read covers the latest message.
  static Future<bool> clearNotificationsForPartialRead(Chat chat, int? readBefore) async {
    final latest = chat.latestMessage ?? (chat.id != null ? await MessageRepo.findLatestForChat(chat.id!) : null);
    if (readBefore == null || latest == null || (latest.isFromMe ?? false)) return false;
    if ((latest.dateCreated?.millisecondsSinceEpoch ?? 0) <= readBefore) return false;

    if (kIsDesktop) {
      await NotificationsSvc.clearDesktopNotificationsForChat(chat.guid, readBefore: readBefore);
    } else if (chat.id != null) {
      await clearNotificationForChat(chatId: chat.id!, chatGuid: chat.guid, readBefore: readBefore);
    }
    return true;
  }

  /// Corrects the latest message after the stored Send Later message [guid] was changed, sent, or canceled.
  static Future<Message?> settleLatestMessage(Chat chat, String guid) async {
    final changed = await MessageRepo.findByGuid(guid);
    if (changed?.id == null || chat.id == null) return null;
    final isLatest = (chat.latestMessageId ?? chat.latestMessage?.id) == changed!.id;
    if (changed.isSendLater || changed.dateDeleted != null) {
      final latest = isLatest ? await MessageRepo.findLatestForChat(chat.id!, excludeSendLater: true) : null;
      if (latest != null) {
        chat.latestMessage = latest;
        chat.latestMessageId = latest.id;
        chat.latestMessageDate = latest.dateCreated;
        await ChatRepo.updateLatestMessage(chat.id!, latest.id, latest.dateCreated);
      }
      return latest;
    }
    final latestDate = chat.latestMessageDate;
    final sentDate = changed.dateCreated;
    if (!isLatest && latestDate != null && (sentDate == null || sentDate.isBefore(latestDate))) return null;
    chat.latestMessage = changed;
    chat.latestMessageId = changed.id;
    chat.latestMessageDate = changed.dateCreated;
    if (chat.dateDeleted != null) {
      chat.dateDeleted = null;
      await ChatRepo.upsertChat(chat, updateFlags: const {'updateLatestMessage': true, 'updateDateDeleted': true});
    } else {
      await ChatRepo.updateLatestMessage(chat.id!, changed.id, changed.dateCreated);
    }
    return changed;
  }

  /// Persists [message] (and [attachments]) into [chat], updates latest message, unarchive,
  /// unread state, local notifications, and participant sync when needed.
  static Future<MessageSaveResult> addMessageToChatFull(
    Chat chat,
    Message message, {
    bool changeUnreadStatus = true,
    bool checkForMessageText = true,
    bool clearNotificationsIfFromMe = true,
    List<Attachment> attachments = const [],
  }) async {
    final latest = chat.latestMessage ?? (chat.id != null ? await MessageRepo.findLatestForChat(chat.id!) : null);
    Message? newMessage;
    bool isNewer = false;

    try {
      final result = await addMessageToChat(
        messageData: message.toMap(),
        attachmentsData: attachments.map((e) => e.toMap()).toList(),
        chatData: chat.toMap(),
        latestMessageData: (latest ?? Message(dateCreated: DateTime.fromMillisecondsSinceEpoch(0), guid: chat.guid))
            .toMap(),
        checkForMessageText: checkForMessageText,
      );
      newMessage = result.message;
      isNewer = result.isNewer;
    } catch (ex, stacktrace) {
      newMessage = message.guid != null ? await MessageRepo.findByGuid(message.guid!) : null;
      if (newMessage == null) {
        Logger.error(
          "Failed to add message (GUID: ${message.guid}) to chat (GUID: ${chat.guid})",
          error: ex,
          trace: stacktrace,
        );
      }
    }

    final savedMessage = newMessage ?? message;
    final updateFlags = <String, bool>{};

    if (isNewer) {
      chat.latestMessage = savedMessage;
      chat.latestMessageId = savedMessage.id;
      chat.latestMessageDate = savedMessage.dateCreated;
      updateFlags['updateLatestMessage'] = true;
      if (chat.dateDeleted != null) {
        chat.dateDeleted = null;
        updateFlags['updateDateDeleted'] = true;
      }
      if ((chat.isArchived ?? false) &&
          !(message.isFromMe ?? false) &&
          SettingsSvc.settings.unarchiveOnNewMessage.value) {
        chat.isArchived = false;
        updateFlags['updateIsArchived'] = true;
      }
    }

    if (checkForMessageText && changeUnreadStatus && isNewer) {
      final wantUnread = !(message.isFromMe ?? false);
      if (chat.hasUnreadMessage != wantUnread) {
        chat.hasUnreadMessage = wantUnread;
        updateFlags['updateHasUnreadMessage'] = true;
      }
      if (!wantUnread && clearNotificationsIfFromMe) {
        if (kIsDesktop) {
          NotificationsSvc.clearDesktopNotificationsForChat(chat.guid);
        } else if (chat.id != null) {
          try {
            await clearNotificationForChat(chatId: chat.id!, chatGuid: chat.guid);
          } catch (e, s) {
            Logger.warn("Failed to clear notification on message add", error: e, trace: s, tag: 'ChatInterface');
          }
        }
      }
    }

    if (updateFlags.isNotEmpty) {
      await ChatRepo.upsertChat(chat, updateFlags: updateFlags);
    }

    if (message.isParticipantEvent && checkForMessageText) {
      _serverSyncParticipants(chat.guid);
    }

    return MessageSaveResult(savedMessage, isNewer);
  }

  static Future<void> _serverSyncParticipants(String chatGuid) async {
    try {
      final response = await HttpSvc.chat.fetchOne(chatGuid, withQuery: "participants");
      if (response.statusCode == 200 && response.data["data"] != null) {
        final chatData = response.data["data"];
        await bulkSyncChats(chatsData: [Map<String, dynamic>.from(chatData as Map)]);
      }
    } catch (ex, stacktrace) {
      Logger.error("Failed to sync participants", error: ex, trace: stacktrace);
    }
  }

  static Future<List<Chat>> _hydrateChatsByIds(List<int> chatIds) async {
    if (chatIds.isEmpty) return const [];
    final rows =
        await (AppDb.selectOnly(AppDb.chatsTable)
              ..addColumns([AppDb.chatsTable.id, AppDb.chatsTable.guid])
              ..where(AppDb.chatsTable.id.isIn(chatIds)))
            .get();
    final guids = [for (final r in rows) ?r.read(AppDb.chatsTable.guid)];
    if (guids.isEmpty) return const [];
    final hydrated = await ChatRepo.findByGuids(guids);
    final byId = {
      for (final c in hydrated)
        if (c.id != null) c.id!: c,
    };
    return [
      for (final id in chatIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }
}
