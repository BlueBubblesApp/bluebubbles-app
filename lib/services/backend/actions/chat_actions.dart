import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/actions/attachment_actions.dart';
import 'package:bluebubbles/services/backend/actions/message_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:get_it/get_it.dart';

class ChatActions {
  static Future<void> clearNotificationForChat(dynamic data) async {
    if (!Capabilities.isAndroid) return;
    final chatId = data['chatId'] as int;

    await MethodChannelSvc.actions.deleteNotification(
      notificationId: chatId,
      tag: 'new_message',
      readBefore: data['readBefore'] as int?,
      keepBubble: true,
    );
  }

  static Future<void> markAllChatsRead(dynamic data) async {
    final chatIds = (data['chatIds'] as List).cast<int>();
    final shouldMarkOnServer = data['shouldMarkOnServer'] as bool;

    await ChatRepo.markAllRead(chatIds);

    if (shouldMarkOnServer &&
        SettingsSvc.settings.enablePrivateAPI.value &&
        SettingsSvc.settings.privateMarkChatAsRead.value &&
        chatIds.isNotEmpty) {
      final guidsById = await ChatRepo.findGuidsByIds(chatIds);
      for (final guid in guidsById.values) {
        await HttpSvc.chat.markRead(guid);
      }
    }
  }

  static Future<void> markChatReadUnread(dynamic data) async {
    final chatGuid = data['chatGuid'] as String;
    final markAsRead = data['markAsRead'] as bool;
    final shouldMarkOnServer = data['shouldMarkOnServer'] as bool;

    if (shouldMarkOnServer && SettingsSvc.settings.enablePrivateAPI.value) {
      if (markAsRead) {
        await HttpSvc.chat.markRead(chatGuid);
      } else {
        await HttpSvc.chat.markUnread(chatGuid);
      }
    }
  }

  static Future<void> startTyping(dynamic data) async {
    final chatGuid = data['chatGuid'] as String;
    await HttpSvc.chat.startTyping(chatGuid);
  }

  static Future<void> stopTyping(dynamic data) async {
    final chatGuid = data['chatGuid'] as String;
    await HttpSvc.chat.stopTyping(chatGuid);
  }

  static Future<int?> saveChat(dynamic data) async {
    final updateFields = (data['updateFields'] as Iterable).cast<ChatUpdateField>().toSet();
    final chatData = data['chatData'] as Map<String, dynamic>;

    final inputChat = Chat.fromMap(chatData);
    final saved = await ChatRepo.upsertChat(inputChat, updateFields: updateFields);
    return saved.id;
  }

  static Future<void> deleteChat(dynamic data) async {
    final chatId = data['chatId'] as int;
    final messageIds = (data['messageIds'] as List).cast<int>();
    final handleIds = (data['handleIds'] as List? ?? []).cast<int>();

    await Database.runInTransaction(() async {
      await ChatRepo.deleteChat(chatId);
      if (messageIds.isNotEmpty) {
        await MessageRepo.deleteManyByIds(messageIds);
      }
      for (final handleId in handleIds) {
        await HandleRepo.deleteById(handleId);
      }
    });
  }

  static Future<void> softDeleteChat(dynamic data) async {
    final chatData = data['chatData'] as Map<String, dynamic>;
    final inputChat = Chat.fromMap(chatData);

    await ChatRepo.softDeleteAndMarkRead(inputChat.guid, DateTime.now().toUtc());
  }

  static Future<void> unDeleteChat(dynamic data) async {
    final chatData = data['chatData'] as Map<String, dynamic>;
    final inputChat = Chat.fromMap(chatData);
    await ChatRepo.unDelete(inputChat.guid);
  }

  static Future<Map<String, dynamic>> addMessageToChat(dynamic data) async {
    final messageData = data['messageData'] as Map<String, dynamic>;
    final attachmentsData = ((data['attachmentsData'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final chatData = data['chatData'] as Map<String, dynamic>;
    final latestMessageData = data['latestMessageData'] as Map<String, dynamic>;
    final checkForMessageText = data['checkForMessageText'] as bool;

    final inputMessage = Message.fromMap(messageData);
    final inputAttachments = attachmentsData.map(Attachment.fromMap).toList();
    final inputChat = Chat.fromMap(chatData);
    final inputLatest = Message.fromMap(latestMessageData);

    final result = await addMessageToChatEntity(
      inputMessage: inputMessage,
      inputAttachments: inputAttachments,
      inputChat: inputChat,
      inputLatest: inputLatest,
      checkForMessageText: checkForMessageText,
    );

    return <String, dynamic>{'messageId': result.message?.id, 'isNewer': result.isNewer};
  }

  /// Direct Drift implementation of transactional message + attachment insert for a chat.
  static Future<({Message? message, bool isNewer})> addMessageToChatEntity({
    required Message inputMessage,
    required List<Attachment> inputAttachments,
    required Chat inputChat,
    required Message inputLatest,
    required bool checkForMessageText,
  }) async {
    final moves = <RekeyedFileMove>[];
    final result = await Database.runInTransaction(() async {
      final existing = inputMessage.guid != null ? await MessageRepo.findByGuid(inputMessage.guid!) : null;

      // Saved by another engine meanwhile, and since sent or canceled
      if (existing != null && existing.scheduleUpdateFrom(inputMessage) == ScheduleUpdate.stale) {
        return (message: existing, isNewer: false);
      }

      if (existing != null) {
        inputMessage.id = existing.id;
        inputMessage.text ??= existing.text;
        inputMessage.handleFk ??= existing.handleFk;
        inputMessage.handle ??= existing.handle;
        inputMessage.chatId ??= existing.chatId;
        inputMessage.isBookmarked = inputMessage.isBookmarked || existing.isBookmarked;
        inputMessage.hasEffectPlayed = inputMessage.hasEffectPlayed || existing.hasEffectPlayed;
        inputMessage.datePlayed ??= existing.datePlayed;
        inputMessage.dateEdited ??= existing.dateEdited;
        if (existing.metadata != null) {
          final merged = Map<String, dynamic>.from(existing.metadata!);
          if (inputMessage.metadata != null) {
            merged.addAll(inputMessage.metadata!);
          }
          inputMessage.metadata = merged;
        }
      }

      final dbChat = await ChatRepo.findByGuid(inputChat.guid);

      // Prepare handle reference (find or create handle).
      // From-me messages have no sender handle to resolve: handleId 0 is Apple's
      // "from me" marker (and fromMap defaults absent handleIds to 0).
      final bool hasSenderHandle = !(inputMessage.isFromMe ?? false) && (inputMessage.handleId ?? 0) != 0;
      Handle? handleToLink = inputMessage.handle;
      if (handleToLink == null && hasSenderHandle) {
        handleToLink = await HandleRepo.findByOriginalRowId(inputMessage.handleId!, hydrateContacts: false);

        // Fallback for brand-new chats: bulkSyncChats may have persisted the
        // sender handle without an originalROWID (older payloads). If the chat
        // is a 1:1, we can safely link the message to the sole non-me participant.
        if (handleToLink == null) {
          final chatHandles = dbChat?.handles ?? const <Handle>[];
          if (chatHandles.length == 1) {
            handleToLink = chatHandles.first;
            Logger.warn(
              'Linked message ${inputMessage.guid} to sole participant ${handleToLink.address} '
              '(originalROWID lookup for handleId=${inputMessage.handleId} failed)',
              tag: 'ChatActions',
            );
          } else {
            Logger.error(
              'Could not resolve handle for message ${inputMessage.guid} in chat ${inputChat.guid} '
              '(handleId=${inputMessage.handleId}, chatHandles=${chatHandles.length}) — '
              'notification will be skipped',
              tag: 'ChatActions',
            );
          }
        }
      } else if (handleToLink != null) {
        final existingHandle = await HandleRepo.findByUniqueKey(
          handleToLink.uniqueAddressAndService,
          hydrateContacts: false,
        );
        if (existingHandle != null) {
          handleToLink = existingHandle;
        } else {
          handleToLink = await HandleRepo.upsertHandle(handleToLink);
        }
      }

      if (handleToLink != null) {
        inputMessage.handle = handleToLink;
        inputMessage.handleFk = handleToLink.id;
      }

      // Handle associated messages (reactions)
      if (inputMessage.associatedMessageType != null && inputMessage.isReaction) {
        final associatedMessage = await MessageRepo.findByGuid(inputMessage.associatedMessageGuid!);
        if (associatedMessage != null && !associatedMessage.hasReactions) {
          associatedMessage.hasReactions = true;
          await MessageRepo.upsertMessage(associatedMessage);
        }
      } else if (!inputMessage.hasReactions && inputMessage.guid != null) {
        final reactions = await MessageRepo.findByAssociatedGuid(inputMessage.guid!);
        if (reactions.any((m) => m.isReaction)) {
          inputMessage.hasReactions = true;
        }
      }

      // Link chat to message
      if (dbChat != null) {
        inputMessage.chat = dbChat;
        inputMessage.chatId = dbChat.id;
      }

      // Save the message
      Message? savedMessage;
      try {
        savedMessage = await MessageRepo.upsertMessage(inputMessage);
        await MessageActions.retireEarlierTurns(savedMessage);
      } catch (e, s) {
        Logger.error('[addMessageToChat] Failed to save message!', error: e, trace: s);
        if (inputMessage.guid != null) {
          savedMessage = await MessageRepo.findByGuid(inputMessage.guid!);
        }
      }

      // Process and link attachments if present
      if (savedMessage?.id != null && inputAttachments.isNotEmpty) {
        moves.addAll(await AttachmentActions.adoptRekeyedGuids(inputAttachments));
        for (final attachment in inputAttachments) {
          attachment.messageId = savedMessage!.id;
          attachment.message = savedMessage;
        }
        try {
          await AttachmentRepo.bulkUpsertAttachments(inputAttachments);
          savedMessage = await MessageRepo.findById(savedMessage!.id!);
        } catch (e, s) {
          Logger.error('[addMessageToChat] Failed to save attachments!', error: e, trace: s);
        }
      }

      // Calculate if message is newer
      bool isNewer = false;
      // A Send Later message leaves the chat as it is until it's sent
      if (savedMessage?.id != null &&
          checkForMessageText &&
          !inputMessage.isSendLater &&
          inputMessage.dateCreated != null &&
          inputLatest.dateCreated != null) {
        isNewer =
            inputMessage.dateCreated!.isAfter(inputLatest.dateCreated!) ||
            (inputMessage.guid != inputLatest.guid && inputMessage.dateCreated == inputLatest.dateCreated);
      }

      return (message: savedMessage, isNewer: isNewer);
    });

    AttachmentActions.moveRekeyedFiles(moves);
    return result;
  }

  static Future<List<int>> loadSupplementalData(dynamic data) async {
    final messageGuids = (data['messageGuids'] as List).cast<String>();
    final reactions = await loadSupplementalDataEntities(messageGuids);
    return [for (final m in reactions) ?m.id];
  }

  /// Direct Drift implementation returning hydrated reactions for [messageGuids].
  static Future<List<Message>> loadSupplementalDataEntities(List<String> messageGuids) async {
    if (messageGuids.isEmpty) return const [];
    final grouped = await MessageRepo.findAssociatedMessagesForGuids(messageGuids);
    final reactions = <Message>[
      for (final list in grouped.values)
        for (final m in list)
          if (m.isReaction) m,
    ];
    reactions.sort((a, b) => (a.originalROWID ?? 0).compareTo(b.originalROWID ?? 0));
    return reactions;
  }

  static Future<List<int>> syncLatestMessages(dynamic data) async {
    final chatGuids = (data['chatGuids'] as List).cast<String>();
    final toggleUnread = data['toggleUnread'] as bool;

    final existingChats = await ChatRepo.findByGuids(chatGuids);
    if (existingChats.isEmpty) return <int>[];

    for (final current in existingChats) {
      if (current.id == null) continue;
      final latestMessage = await MessageRepo.findLatestForChat(current.id!, excludeSendLater: true);
      if (latestMessage == null || latestMessage.dateCreated == null) continue;

      bool didUpdate = false;
      bool checkMessageText = false;

      final currentMs = current.latestMessageDate?.millisecondsSinceEpoch ?? 0;
      final lastMs = latestMessage.dateCreated!.millisecondsSinceEpoch;
      if (currentMs <= lastMs) {
        didUpdate = true;
        if (currentMs == lastMs) {
          checkMessageText = true;
        }
      }

      if (didUpdate && checkMessageText) {
        if ((current.latestMessage?.getNotificationText() ?? '') == latestMessage.getNotificationText()) {
          didUpdate = false;
        }
      }

      if (didUpdate) {
        await ChatRepo.updateLatestMessage(current.id!, latestMessage.id, latestMessage.dateCreated);
        if (toggleUnread && !(latestMessage.isFromMe ?? false)) {
          current.hasUnreadMessage = true;
          await ChatRepo.upsertChat(current, updateFields: const {ChatUpdateField.hasUnreadMessage});
        }
      }
    }

    return [for (final c in existingChats) ?c.id];
  }

  static Future<Map<String, dynamic>> bulkSyncChats(dynamic data) async {
    final chatsData = (data['chatsData'] as List).cast<Map<String, dynamic>>();
    final inputChats = chatsData.map((e) => Chat.fromMap(e)).toList();

    final List<Handle> brandNewHandles = [];

    // 1. Extract all unique handles from the input chats
    final Map<String, Handle> inputHandlesMap = {};
    final Set<String> fallbackAddresses = {};
    for (final chat in inputChats) {
      if (chat.participants.isNotEmpty) {
        for (final participant in chat.participants) {
          inputHandlesMap.putIfAbsent(participant.uniqueAddressAndService, () => participant);
        }
      } else if (chat.guid.contains(';-;')) {
        final address = chat.guid.split(';-;').lastOrNull;
        if (address != null && address.isNotEmpty) {
          fallbackAddresses.add(address);
        }
      }
    }
    if (fallbackAddresses.isNotEmpty) {
      final matched = await HandleRepo.findByAddresses(fallbackAddresses.toList(), hydrateContacts: false);
      final firstByAddress = <String, Handle>{};
      for (final handle in matched) {
        firstByAddress.putIfAbsent(handle.address, () => handle);
      }
      for (final handle in firstByAddress.values) {
        inputHandlesMap[handle.uniqueAddressAndService] = handle;
      }
    }

    // 2. Update formatted addresses for all handles
    for (final handle in inputHandlesMap.values) {
      await handle.updateFormattedAddress();
    }

    final chatIds = await Database.runInTransaction(() async {
      // 3. Sync Handles
      final existingHandles = await HandleRepo.getAll(hydrateContacts: false);
      final Map<String, Handle> existingHandlesMap = {for (final h in existingHandles) h.uniqueAddressAndService: h};

      final List<Handle> handlesToSave = [];
      for (final inputHandle in inputHandlesMap.values) {
        final existing = existingHandlesMap[inputHandle.uniqueAddressAndService];
        if (existing != null) {
          inputHandle.id = existing.id;
          inputHandle.originalROWID ??= existing.originalROWID;
          handlesToSave.add(inputHandle);
        } else {
          brandNewHandles.add(inputHandle);
          handlesToSave.add(inputHandle);
        }
      }

      final savedHandles = await HandleRepo.bulkUpsertHandles(handlesToSave);
      final Map<String, Handle> validHandles = {for (final h in savedHandles) h.uniqueAddressAndService: h};

      // Update brandNewHandles with their newly persisted IDs
      for (final newHandle in brandNewHandles) {
        newHandle.id = validHandles[newHandle.uniqueAddressAndService]?.id ?? newHandle.id;
      }

      // 4. Sync Chats
      final inputChatGuids = inputChats.map((e) => e.guid).toList();
      final existingChats = await ChatRepo.findByGuids(inputChatGuids);
      final Map<String, Chat> existingChatsMap = {for (final c in existingChats) c.guid: c};

      final List<Chat> chatsToSave = [];
      final Map<String, List<int>> chatHandleIdsMap = {};

      for (final inputChat in inputChats) {
        final existing = existingChatsMap[inputChat.guid];
        final Chat chatToSave = existing ?? inputChat;

        if (existing != null) {
          if (!chatToSave.lockChatName) {
            chatToSave.displayName = inputChat.displayName;
          }
        }

        final handleIdsToLink = <int>[];
        for (final participant in inputChat.participants) {
          final validHandle = validHandles[participant.uniqueAddressAndService];
          if (validHandle?.id != null) {
            handleIdsToLink.add(validHandle!.id!);
          }
        }

        chatHandleIdsMap[inputChat.guid] = handleIdsToLink;
        chatsToSave.add(chatToSave);
      }

      await ChatRepo.bulkUpsertChats(chatsToSave);

      for (final chatToSave in chatsToSave) {
        final handleIds = chatHandleIdsMap[chatToSave.guid];
        if (chatToSave.id != null && handleIds != null && handleIds.isNotEmpty) {
          await ChatRepo.setHandles(chatToSave.id!, handleIds);
        }
      }

      return [for (final c in chatsToSave) ?c.id];
    });

    // 5. For any brand-new handles, attempt to find and link a matching ContactV2.
    final List<int> affectedHandleIds = [];
    if (brandNewHandles.isNotEmpty) {
      for (int i = 0; i < brandNewHandles.length; i++) {
        if (i > 0 && i % 25 == 0 && GetIt.I.isRegistered<TaskRunner>()) {
          await TaskRunnerSvc.yieldIfNeeded();
        }
        final handle = brandNewHandles[i];
        if (handle.id == null) continue;
        final contact = await ContactRepo.findByAddress(handle.address, hydrateHandles: false);
        if (contact == null || contact.id <= 0) continue;

        final updatedHandleIds = {...contact.handleIds, handle.id!}.toList();
        await ContactRepo.replaceHandleLinks(contact.id, updatedHandleIds);

        affectedHandleIds.add(handle.id!);
        Logger.info(
          'Linked new handle ${handle.address} to contact ${contact.computedDisplayName}',
          tag: 'ChatActions',
        );
      }
    }

    return {'chatIds': chatIds, 'affectedHandleIds': affectedHandleIds};
  }

  static Future<List<int>> getMessagesAsync(dynamic data) async {
    final chatId = data['chatId'] as int;
    final participantsData = (data['participantsData'] as List).cast<Map<String, dynamic>>();
    final offset = data['offset'] as int? ?? 0;
    final limit = data['limit'] as int? ?? 25;
    final includeDeleted = data['includeDeleted'] as bool? ?? false;
    final searchAround = data['searchAround'] as int?;
    final since = data['since'] as int?;

    final participants = participantsData.map((e) => Handle.fromMap(e)).toList();
    final messages = await getMessagesForChatEntities(
      chatId: chatId,
      participants: participants,
      offset: offset,
      limit: limit,
      includeDeleted: includeDeleted,
      searchAround: searchAround,
      since: since,
    );
    return [for (final m in messages) ?m.id];
  }

  /// Direct Drift implementation for paginated/bounded chat message loading.
  static Future<List<Message>> getMessagesForChatEntities({
    required int chatId,
    required List<Handle> participants,
    int offset = 0,
    int limit = 25,
    bool includeDeleted = false,
    int? searchAround,
    int? since,
  }) async {
    final messageIds = await MessageRepo.findIdsForChat(
      chatId,
      offset: offset,
      limit: limit,
      includeDeleted: includeDeleted,
      since: since,
      searchAround: searchAround,
    );

    if (messageIds.isEmpty) return const [];

    final hydrated = await MessageRepo.findManyByIds(messageIds);
    final byId = {
      for (final m in hydrated)
        if (m.id != null) m.id!: m,
    };
    final ordered = <Message>[
      for (final id in messageIds)
        if (byId.containsKey(id)) byId[id]!,
    ];

    // Handle matching - filter out messages that don't match participant requirements
    for (int i = 0; i < ordered.length; i++) {
      final message = ordered[i];
      if (participants.isNotEmpty &&
          !(message.isFromMe ?? false) &&
          message.handleId != null &&
          message.handleId != 0) {
        final handle = participants.firstWhereOrNull((e) => e.originalROWID == message.handleId) ?? message.getHandle();
        if (handle == null && message.originalROWID != null) {
          ordered.removeAt(i);
          i--;
        }
      }
    }

    return ordered;
  }

  static Future<List<int>> getParticipantsAsync(dynamic data) async {
    final chatId = data['chatId'] as int;
    final chat = await ChatRepo.findById(chatId);
    if (chat == null) return <int>[];
    return [for (final h in chat.handles) ?h.id];
  }

  static Future<void> clearTranscriptAsync(dynamic data) async {
    final chatId = data['chatId'] as int;
    await ChatRepo.clearTranscript(chatId);
  }

  static Future<List<int>> getChatsAsync(dynamic data) async {
    final limit = data['limit'] as int? ?? 15;
    final offset = data['offset'] as int? ?? 0;
    final ids = (data['ids'] as List?)?.cast<int>() ?? const <int>[];

    return ChatRepo.findChatIds(ids: ids.isNotEmpty ? ids : null, limit: limit, offset: offset);
  }
}
