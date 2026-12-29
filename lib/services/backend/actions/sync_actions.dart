import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/actions/attachment_actions.dart';
import 'package:bluebubbles/services/backend/actions/message_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:get_it/get_it.dart';

class SyncActions {
  // ---------------------------------------------------------------------------
  // Unified sync entrypoint
  // ---------------------------------------------------------------------------

  /// Syncs handles, chats, messages, and attachments from raw API maps in one
  /// atomic write transaction.
  ///
  /// [data] keys:
  ///   - `chatData`: `Map<String, dynamic>?` — top-level chat (optional)
  ///   - `messagesData`: `List<Map<String, dynamic>>` — raw server message maps
  ///
  /// Returns a map with `messageIds` (`List<int>`) and `chatIds` (`List<int>`) of updated chats.
  static Future<Map<String, dynamic>> bulkSyncData(dynamic data) async {
    final chatData = data['chatData'] as Map<String, dynamic>?;
    final messagesData = (data['messagesData'] as List).cast<Map<String, dynamic>>();

    // -------------------------------------------------------------------------
    // Pre-transaction: collect all unique handle maps and format addresses.
    // -------------------------------------------------------------------------
    final Map<String, Map<String, dynamic>> uniqueHandleMapsByKey = {};

    void collectParticipants(List<dynamic>? participants) {
      for (final raw in (participants ?? const []).whereType<Map>()) {
        final h = raw.cast<String, dynamic>();
        final key = _handleKey(h);
        uniqueHandleMapsByKey[key] ??= h;
      }
    }

    if (chatData != null) {
      collectParticipants(chatData['participants'] as List?);
    }

    for (int i = 0; i < messagesData.length; i++) {
      if (i > 0 && i % 100 == 0 && GetIt.I.isRegistered<TaskRunner>()) {
        await TaskRunnerSvc.yieldIfNeeded();
      }
      final msgData = messagesData[i];
      collectParticipants([msgData['handle']]);
      for (final chat in (msgData['chats'] as List? ?? const []).whereType<Map>()) {
        collectParticipants(chat.cast<String, dynamic>()['participants'] as List?);
      }
    }

    final Map<String, Map<String, dynamic>> chatDataByGuid = {};
    if (chatData != null) {
      chatDataByGuid[chatData['guid'] as String] = chatData;
    }
    for (final msgData in messagesData) {
      for (final raw in (msgData['chats'] as List? ?? const []).whereType<Map>()) {
        final c = raw.cast<String, dynamic>();
        final guid = c['guid'] as String?;
        if (guid != null) chatDataByGuid[guid] ??= c;
      }
    }

    // Sync handles (format addresses before transaction).
    final handlesMap = await _syncHandles(uniqueHandleMapsByKey.values.toList());

    // -------------------------------------------------------------------------
    // Single write transaction
    // -------------------------------------------------------------------------
    final moves = <RekeyedFileMove>[];
    final result = await Database.runInTransaction(() async {
      // Build lookup for message→handle wiring (by originalROWID).
      final allHandles = await HandleRepo.getAll(hydrateContacts: false);
      final handlesByRowId = <int, Handle>{};
      for (final h in allHandles) {
        if (h.originalROWID != null) handlesByRowId[h.originalROWID!] = h;
      }

      // Step 1 – Sync chats → Map<chatGuid, Chat>
      final chatsMap = await _syncChatsInTx(chatDataByGuid, handlesMap);

      // Step 2 – Sync messages → (savedMessages, messagesByGuid)
      final (savedMessages, messagesByGuid) = await _syncMessagesInTx(messagesData, chatData, chatsMap, handlesByRowId);

      // Step 3 – Sync attachments
      moves.addAll(await _syncAttachmentsInTx(messagesData, messagesByGuid));

      // Step 4 – Update each chat's latestMessage
      final updatedChatIds = await _updateLatestMessages(chatsMap);

      return {
        'messageIds': [for (final m in savedMessages) ?m.id],
        'chatIds': updatedChatIds,
      };
    });
    AttachmentActions.moveRekeyedFiles(moves);
    return result;
  }

  // ---------------------------------------------------------------------------
  // Private helpers (run inside the transaction)
  // ---------------------------------------------------------------------------

  static String _handleKey(Map<String, dynamic> h) {
    final addr = (h['address'] as String?) ?? '';
    final svc = (h['service'] as String?) ?? 'iMessage';
    return '$addr/$svc';
  }

  /// Upsert handles. Returns a map keyed by `uniqueAddressAndService`.
  static Future<Map<String, Handle>> _syncHandles(List<Map<String, dynamic>> rawHandleMaps) async {
    if (rawHandleMaps.isEmpty) return {};

    final inputHandles = rawHandleMaps.map((h) => Handle.fromMap(h)).toList();
    for (int i = 0; i < inputHandles.length; i++) {
      await inputHandles[i].updateFormattedAddress();
      if (i > 0 && i % 25 == 0 && GetIt.I.isRegistered<TaskRunner>()) {
        await TaskRunnerSvc.yieldIfNeeded();
      }
    }

    final saved = await HandleRepo.bulkUpsertHandles(inputHandles);
    return {for (final h in saved) h.uniqueAddressAndService: h};
  }

  /// Upsert chats and link their participants. Returns a map keyed by chat GUID.
  static Future<Map<String, Chat>> _syncChatsInTx(
    Map<String, Map<String, dynamic>> chatDataByGuid,
    Map<String, Handle> handlesMap,
  ) async {
    if (chatDataByGuid.isEmpty) return {};

    final inputChats = chatDataByGuid.values.map((c) => Chat.fromMap(c)).toList();
    final inputGuids = inputChats.map((c) => c.guid).toList();

    final existingChats = await ChatRepo.findByGuids(inputGuids);
    final existingMap = <String, Chat>{for (final c in existingChats) c.guid: c};

    final chatsToSave = <Chat>[];
    final chatHandleIdsMap = <String, List<int>>{};

    for (final inputChat in inputChats) {
      final existing = existingMap[inputChat.guid];
      final chatToSave = existing ?? inputChat;

      if (existing != null) {
        if (!chatToSave.lockChatName && inputChat.displayName != null && inputChat.displayName!.isNotEmpty) {
          chatToSave.displayName = inputChat.displayName;
        }
        chatToSave.chatIdentifier ??= inputChat.chatIdentifier;
        chatToSave.style ??= inputChat.style;
        if (inputChat.isArchived == true) chatToSave.isArchived = true;
      }

      final rawChat = chatDataByGuid[inputChat.guid]!;
      final participantMaps = ((rawChat['participants'] as List?) ?? const []).whereType<Map>().map(
        (p) => p.cast<String, dynamic>(),
      );
      final handleIdsToLink = <int>[];
      for (final pm in participantMaps) {
        final h = handlesMap[_handleKey(pm)];
        if (h?.id != null) handleIdsToLink.add(h!.id!);
      }

      chatHandleIdsMap[inputChat.guid] = handleIdsToLink;
      chatsToSave.add(chatToSave);
    }

    await ChatRepo.bulkUpsertChats(chatsToSave);

    for (final chat in chatsToSave) {
      final handleIds = chatHandleIdsMap[chat.guid];
      if (chat.id != null && handleIds != null && handleIds.isNotEmpty) {
        await ChatRepo.setHandles(chat.id!, handleIds);
      }
    }

    return {for (final c in chatsToSave) c.guid: c};
  }

  /// Upsert messages, wire them to chats and handles, and update hasReactions.
  /// Returns the saved message list and a guid→Message map.
  static Future<(List<Message>, Map<String, Message>)> _syncMessagesInTx(
    List<Map<String, dynamic>> messagesData,
    Map<String, dynamic>? topLevelChatData,
    Map<String, Chat> chatsMap,
    Map<int, Handle> handlesByRowId,
  ) async {
    if (messagesData.isEmpty) return (<Message>[], <String, Message>{});

    final inputMessages = messagesData.map((m) {
      final msg = Message.fromMap(m);
      if (msg.error > 0) msg.errorMessage = serverErrorMessage(msg.error);
      return msg;
    }).toList();

    final inputGuids = [for (final m in inputMessages) ?m.guid];
    final existingMessages = await MessageRepo.findByGuids(inputGuids);
    final existingMap = <String, Message>{
      for (final m in existingMessages)
        if (m.guid != null) m.guid!: m,
    };

    final singleChat = topLevelChatData != null ? chatsMap[topLevelChatData['guid'] as String?] : null;

    final messagesToSave = <Message>[];
    for (int i = 0; i < inputMessages.length; i++) {
      final inputMsg = inputMessages[i];
      final msgData = messagesData[i];
      final existing = existingMap[inputMsg.guid];
      inputMsg.isBookmarked = existing?.isBookmarked ?? inputMsg.isBookmarked;
      final msgToSave = existing != null ? Message.merge(existing, inputMsg) : inputMsg;

      // Wire to chat.
      Chat? chat = singleChat;
      if (chat == null) {
        final embeddedChats = (msgData['chats'] as List? ?? const []).whereType<Map>();
        for (final raw in embeddedChats) {
          final guid = raw.cast<String, dynamic>()['guid'] as String?;
          if (guid != null) {
            chat = chatsMap[guid];
            if (chat != null) break;
          }
        }
      }
      if (chat != null) {
        msgToSave.chat = chat;
        msgToSave.chatId = chat.id;
      }

      // Wire to handle (by server originalROWID).
      if (msgToSave.handleFk == null && msgToSave.handleId != null && msgToSave.handleId! > 0) {
        final handle = handlesByRowId[msgToSave.handleId];
        if (handle != null) {
          msgToSave.handle = handle;
          msgToSave.handleFk = handle.id;
        }
      }

      messagesToSave.add(msgToSave);
    }

    await MessageRepo.bulkUpsertMessages(messagesToSave);

    final messagesByGuid = <String, Message>{
      for (final m in messagesToSave)
        if (m.guid != null) m.guid!: m,
    };

    // Update hasReactions on associated messages.
    final missingAssociatedGuids = <String>{};
    for (final msg in messagesToSave) {
      final associatedGuid = msg.associatedMessageGuid;
      if ((associatedGuid ?? '').isEmpty || !msg.isReaction) continue;
      if (!messagesByGuid.containsKey(associatedGuid)) {
        missingAssociatedGuids.add(associatedGuid!);
      }
    }

    final fetchedAssociated = missingAssociatedGuids.isEmpty
        ? const <Message>[]
        : await MessageRepo.findByGuids(missingAssociatedGuids.toList());
    final associatedByGuid = <String, Message>{
      for (final m in fetchedAssociated)
        if (m.guid != null) m.guid!: m,
    };

    final reactionsUpdate = <String, Message>{};
    for (final msg in messagesToSave) {
      final associatedGuid = msg.associatedMessageGuid;
      if ((associatedGuid ?? '').isEmpty || !msg.isReaction) continue;

      final associated = messagesByGuid[associatedGuid] ?? associatedByGuid[associatedGuid];
      if (associated != null && !associated.hasReactions) {
        associated.hasReactions = true;
        if (associated.guid != null) {
          reactionsUpdate[associated.guid!] = associated;
        }
      }
    }

    // Reverse direction: if a reaction arrived on an earlier sync page before its
    // target message, mark the newly saved target as having reactions.
    final candidateTargetGuids = <String>[
      for (final msg in messagesToSave)
        if (!msg.hasReactions && !msg.isReaction && msg.guid != null && msg.guid!.isNotEmpty) msg.guid!,
    ];
    if (candidateTargetGuids.isNotEmpty) {
      final existingAssociated = await MessageRepo.findAssociatedMessagesForGuids(candidateTargetGuids);
      for (final entry in existingAssociated.entries) {
        if (!entry.value.any((m) => m.isReaction)) continue;
        final target = messagesByGuid[entry.key];
        if (target != null && !target.hasReactions) {
          target.hasReactions = true;
          reactionsUpdate[entry.key] = target;
        }
      }
    }

    if (reactionsUpdate.isNotEmpty) {
      try {
        await MessageRepo.bulkUpsertMessages(reactionsUpdate.values.toList());
      } catch (ex) {
        Logger.warn('Failed to update hasReactions: $ex', tag: 'SyncActions');
      }
    }

    // Last, so no later put in this batch writes back a turn it replaced.
    for (final turn in messagesToSave) {
      for (final retired in await MessageActions.retireEarlierTurns(turn)) {
        messagesByGuid[retired.guid]
          ?..associatedMessageType = retired.associatedMessageType
          ..associatedMessageGuid = retired.associatedMessageGuid;
      }
    }

    return (messagesToSave, messagesByGuid);
  }

  /// Upsert attachments and link them to their owner message via `messageId`.
  /// Also ensures [Message.hasAttachments] is set to `true` on any owner message
  /// that received at least one attachment in this sync.
  static Future<List<RekeyedFileMove>> _syncAttachmentsInTx(
    List<Map<String, dynamic>> messagesData,
    Map<String, Message> messagesByGuid,
  ) async {
    final attachmentMaps = <Map<String, dynamic>>[];
    final ownerGuidByAttachmentGuid = <String, String>{};

    for (final msgData in messagesData) {
      final msgGuid = msgData['guid'] as String?;
      if (msgGuid == null) continue;
      for (final raw in (msgData['attachments'] as List? ?? const []).whereType<Map>()) {
        final a = raw.cast<String, dynamic>();
        final aGuid = a['guid'] as String?;
        if (aGuid == null || ownerGuidByAttachmentGuid.containsKey(aGuid)) continue;
        attachmentMaps.add(a);
        ownerGuidByAttachmentGuid[aGuid] = msgGuid;
      }
    }

    if (attachmentMaps.isEmpty) return const [];

    final inputAttachments = attachmentMaps.map((a) => Attachment.fromMap(a)).toList();
    final moves = await AttachmentActions.adoptRekeyedGuids(inputAttachments);
    final inputGuids = [for (final a in inputAttachments) ?a.guid];

    final existingAttachments = await AttachmentRepo.findByGuids(inputGuids);
    final existingMap = <String, Attachment>{
      for (final a in existingAttachments)
        if (a.guid != null) a.guid!: a,
    };

    final attachmentsToSave = <Attachment>[];
    final messagesNeedingFlagUpdate = <Message>{};
    for (final inputA in inputAttachments) {
      final existing = existingMap[inputA.guid];
      existing?.stickerPlacement ??= inputA.stickerPlacement;
      existing?.takeFlagsFrom(inputA);
      final toSave = existing ?? inputA;
      final ownerGuid = ownerGuidByAttachmentGuid[inputA.guid];
      if (ownerGuid != null) {
        final msg = messagesByGuid[ownerGuid];
        if (msg?.id != null) {
          toSave.message = msg;
          toSave.messageId = msg!.id;
          if (!msg.hasAttachments) {
            msg.hasAttachments = true;
            messagesNeedingFlagUpdate.add(msg);
          }
        }
      }
      attachmentsToSave.add(toSave);
    }

    await AttachmentRepo.bulkUpsertAttachments(attachmentsToSave);

    if (messagesNeedingFlagUpdate.isNotEmpty) {
      await MessageRepo.bulkUpsertMessages(messagesNeedingFlagUpdate.toList());
    }
    return moves;
  }

  /// Query the DB for each chat's true latest message and persist it.
  /// Returns the IDs of updated chats.
  static Future<List<int>> _updateLatestMessages(Map<String, Chat> chatsMap) async {
    final updatedChatIds = <int>[];

    for (final chat in chatsMap.values) {
      if (chat.id == null) continue;
      final latest = await MessageRepo.findLatestForChat(chat.id!, excludeSendLater: true);
      if (latest != null) {
        await ChatRepo.updateLatestMessage(chat.id!, latest.id, latest.dateCreated);
        updatedChatIds.add(chat.id!);
      }
    }

    return updatedChatIds;
  }

  // ---------------------------------------------------------------------------
  // Existing actions
  // ---------------------------------------------------------------------------

  /// Performs an incremental sync of chats
  static Future<List<int>> performIncrementalSync(dynamic data) async {
    try {
      int syncStart = SettingsSvc.settings.lastIncrementalSync.value;
      int startRowId = SettingsSvc.settings.lastIncrementalSyncRowId.value;

      final incrementalSyncManager = IncrementalSyncManager(
        startTimestamp: syncStart,
        startRowId: startRowId,
        saveMarker: true,
      );

      await incrementalSyncManager.start();
      return incrementalSyncManager.latestMessageIdPerChat.values.toList();
    } catch (ex, s) {
      Logger.error('Incremental sync failed!', error: ex, trace: s);
      rethrow;
    }
  }
}
