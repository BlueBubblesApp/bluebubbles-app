import 'package:async_task/async_task_extension.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/interfaces/chat_interface.dart';
import 'package:bluebubbles/services/backend/sync/sync_manager_impl.dart';
import 'package:bluebubbles/services/backend/sync/message_sync_deduplicator.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/backend/interfaces/sync_interface.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:dio/dio.dart' as dio;
import 'package:get_it/get_it.dart';

class IncrementalSyncManager extends SyncManager {
  final tag = 'IncrementalSyncManager';
  final _messageDeduplicator = MessageSyncDeduplicator();
  bool _syncingV2 = false;
  int? _v2EndTimestamp;
  final _latestMessageDatePerChat = <String, DateTime>{};

  // When the sync started
  late int syncStartedAt;

  // The start timestamp for the sync range
  int? startTimestamp;

  // The end timestamp for the sync range
  int? endTimestamp;

  // The start row ID for the sync range
  int? startRowId;

  // The end row ID for the sync range
  int? endRowId;

  // The last row ID we synced
  int? lastSyncedRowId;

  // The last timestamp we synced
  int? lastSyncedTimestamp;

  // The size for each page to fetch from the API
  int batchSize;

  // The total number of messages we synced
  int messagesSynced = 0;

  // A cache of all the chats we've synced
  Map<String, Chat> syncedChats = {};

  // Tracks the DB ID of the latest (highest dateCreated) message synced per chat.
  // Used by SyncActions to return message IDs instead of chat IDs so the interface
  // can hydrate Message objects and update ChatState subtitles.
  Map<String, int> latestMessageIdPerChat = {};

  // Tracks the latest group-photo-change message per chat across all sync pages.
  // isGroupPhotoChanged (groupActionType == 1) → photo changed.
  // isGroupPhotoRemoved (groupActionType == 2) → photo removed.
  // We keep only the latest (highest dateCreated) so that if multiple photo
  // changes arrive in the same sync the most-recent action wins.
  Map<String, ({DateTime? dateCreated, int groupActionType})> latestPhotoChangePerChat = {};

  // A flag telling the "complete" function to save the timestamp/row ID markers.
  bool saveMarker;

  /// False for the one-time v2 change backfill, which must not fetch creation history.
  final bool includeNewMessages;

  /// Restricts historical changes to snapshots of locally stored message GUIDs.
  final List<String>? changeMessageGuids;
  final void Function(String step, double progress, {int? completed, int? total})? onProgress;

  // A callback to call when the sync is complete
  Function? onComplete;

  // The default extra fields to fetch with the messages
  List<String> defaultWithQuery = [
    "chats",
    "chats.participants",
    "attachments",
    "handle",
    "attributedBody",
    "messageSummaryInfo",
    "payloadData",
    if (SettingsSvc.serverDetails.isV2Server) "appPayload",
  ];

  IncrementalSyncManager({
    this.startRowId,
    this.endRowId,
    this.startTimestamp,
    this.endTimestamp,
    this.batchSize = 1000,
    this.saveMarker = false,
    this.includeNewMessages = true,
    this.changeMessageGuids,
    this.onProgress,
    this.onComplete,
    bool saveLogs = false,
  }) : super("Incremental", saveLogs: saveLogs) {
    if (startRowId == null && startTimestamp == null) {
      throw Exception("Must provide either a startRowId or startTimestamp");
    }
  }

  @override
  Future<void> start() async {
    if (completer != null && !completer!.isCompleted) {
      return completer!.future;
    } else {
      completer = Completer<void>();
    }

    syncStartedAt = DateTime.now().millisecondsSinceEpoch;
    _messageDeduplicator.clear();
    super.start();
    addToOutput(
      "Starting incremental sync (startTimestamp: $startTimestamp; endTimestamp: $endTimestamp; startRowId: $startRowId; endRowId: $endRowId)",
    );

    // General flow of the sync:
    // 0: Hit API endpoint to check for updated messages
    // 1: If no new updated messages, complete the sync
    // 2: If there are new messages, fetch them by page
    // 3: Enumerate the chats into cache
    // 4: Sync the chats
    // 5: Merge synced chats back into cache
    // 6: For each chat, bulk sync the messages

    // Check the server version and sync differently based on the version.
    // This is due to bugs in certain server versions as well as new features
    // in server versions to make the sync more efficient.
    var serverDetails = SettingsSvc.serverDetails;
    // The GlobalIsolate only loads these from its own prefs cache at isolate start, so they're
    // still empty in the first session after setup and every sync would take the slow path.
    if (serverDetails.serverVersionCode == 0) {
      await SettingsSvc.refreshServerDetails();
      serverDetails = SettingsSvc.serverDetails;
    }

    try {
      _syncingV2 = serverDetails.isV2Server;
      // If we've don't have a startRowId (null or 0), then sync using timestamps
      if (_syncingV2) {
        await startV2();
      } else if (serverDetails.supportsRowIdSync && (startRowId ?? 0) > 0) {
        addToOutput("Syncing with server version >= 1.6.0");
        await startMin_1_6_0();
      } else if (serverDetails.supportsImprovedSync) {
        addToOutput("Syncing with server version >= 1.2.0");
        await startMin_1_2_0();
      } else {
        addToOutput("Syncing with server version < 1.2.0");
        await startPre_1_2_0();
      }

      await complete();
    } catch (ex) {
      completeWithError(ex.toString());
    } finally {
      _messageDeduplicator.clear();
    }

    return completer!.future;
  }

  Future<void> startV2() async {
    // A later receipt/edit pass may return ROWIDs older than the creation marker.
    // Never let those move the creation marker backwards.
    lastSyncedRowId = (startRowId ?? 0) > 0 ? startRowId : null;
    _v2EndTimestamp = endTimestamp != null && endTimestamp! < syncStartedAt ? endTimestamp : syncStartedAt;
    final after = startTimestamp ?? SettingsSvc.settings.lastIncrementalSync.value;

    if (includeNewMessages) {
      await syncV2MessagePages(after: (startRowId ?? 0) > 0 ? null : after, useRowId: (startRowId ?? 0) > 0);
    }
    final guids = changeMessageGuids;
    if (guids != null) {
      // No date mode: those skip rows whose date is zero (never delivered, read, edited, or unsent), and older clients
      // also dropped attributes on those. Message.merge applies every kind of change from the same rows.
      final size = batchSize.clamp(1, 1000);
      for (var offset = 0; offset < guids.length; offset += size) {
        final end = (offset + size).clamp(0, guids.length);
        await syncV2MessagePages(
          after: null,
          guids: guids.sublist(offset, end),
          guidOffset: offset,
          guidTotal: guids.length,
          progressStart: offset / guids.length,
          progressSpan: (end - offset) / guids.length,
        );
      }
      return;
    }
    // `updated` is the union of delivered/read dates. Edits and unsends have
    // their own modes. The server does not accept a played-date mode.
    for (final (index, field) in ['updated', 'edited', 'retracted'].indexed) {
      await syncV2MessagePages(after: after, dateField: field, progressStart: index / 3, progressSpan: 1 / 3);
    }
  }

  Future<void> syncV2MessagePages({
    required int? after,
    String? dateField,
    bool useRowId = false,
    double progressStart = 0,
    double progressSpan = 1,
    List<String>? guids,
    int? guidOffset,
    int? guidTotal,
  }) async {
    final step = switch (dateField) {
      'updated' => 'Updating read and delivery status',
      'edited' => 'Updating edited messages',
      'retracted' => 'Updating unsent messages',
      _ => 'Updating messages',
    };
    onProgress?.call(step, progressStart, completed: guidOffset, total: guidTotal);
    final limit = batchSize.clamp(1, 1000);
    var offset = 0;
    int? total;
    final previouslySynced = messagesSynced;
    do {
      final response = await HttpSvc.message.query(
        after: after,
        before: useRowId ? null : _v2EndTimestamp,
        dateField: dateField,
        where: useRowId
            ? buildRowIdWhereArgs(startRowId!, endRowId)
            : guids != null
            ? [
                {
                  'statement': 'message.guid IN (:guids)',
                  'args': {'guids': guids},
                },
              ]
            : const [],
        sort: 'ASC',
        offset: offset,
        limit: limit,
        withQuery: defaultWithQuery,
      );
      total ??= response.data['metadata']['total'] as int;
      final messages = response.data['data'] as List;
      addToOutput('Fetched ${messages.length} ${dateField ?? "created"} message(s) at offset $offset');
      if (messages.isEmpty) {
        onProgress?.call(
          step,
          progressStart + progressSpan,
          completed: guidOffset != null ? guidOffset + guids!.length : offset,
          total: guidTotal ?? total,
        );
        break;
      }
      await syncMessages(messages, previouslySynced + total);
      // Advance by the raw response size, even when every message was a duplicate.
      offset += messages.length;
      final fraction = total == 0 ? 1.0 : (offset / total).clamp(0.0, 1.0);
      onProgress?.call(
        step,
        progressStart + progressSpan * fraction,
        completed: guidOffset != null ? guidOffset + (fraction * guids!.length).floor() : offset,
        total: guidTotal ?? total,
      );
    } while (offset < total);
  }

  Future<void> startMin_1_6_0() async {
    if (startRowId == null) {
      throw Exception("startRowId cannot be null for server versions >= 1.6.0");
    }

    // Query the API for messages.
    // This endpoint will return the total messages that match the query in v1.6.0+
    addToOutput('Fetching messages...');
    dio.Response<dynamic> messagesRes = await HttpSvc.message.query(
      where: buildRowIdWhereArgs(startRowId!, endRowId),
      limit: batchSize,
      offset: 0,
      withQuery: defaultWithQuery,
    );

    // If no new updated messages, complete the sync
    int total = messagesRes.data['metadata']['total'];
    addToOutput('Found $total message(s) to sync...');
    if (total == 0) return;

    // Sync the page we just fetched
    await syncMessages(messagesRes.data['data'], total);

    // Sync subsequent pages
    if (total > batchSize) {
      await syncMessagePages(total, startPage: 1, useRowId: true);
    }
  }

  Future<void> startMin_1_2_0() async {
    if (startTimestamp == null) {
      throw Exception("startTimestamp cannot be null for server versions >= 1.2.0 and < 1.6.0");
    }

    // Hit API endpoint to check for updated messages
    dio.Response<dynamic> uMessageCountRes = await HttpSvc.message.getCount(
      after: DateTime.fromMillisecondsSinceEpoch(startTimestamp!),
    );

    // If no new updated messages, complete the sync
    int total = uMessageCountRes.data['data']['total'];
    addToOutput('Found $total message(s) to sync...');
    await syncMessagePages(total);
  }

  @Deprecated('v1 servers before 1.2.0 only; remove with v1 support')
  Future<void> startPre_1_2_0() async {
    if (startTimestamp == null) {
      throw Exception("startTimestamp cannot be null for server versions < 1.2.0");
    }

    // In < 1.2.0, the message query API endpoint was a bit broken.
    // It would not include messages with the text being null. As such,
    // the count can be slightly lower than the real count. To account
    // for this, we just multiple the count by 2. This way, even if all
    // the messages have a null text, we can still account for them when we fetch.

    // Hit API endpoint to check for updated messages
    dio.Response<dynamic> uMessageCountRes = await HttpSvc.message.getCount(
      after: DateTime.fromMillisecondsSinceEpoch(startTimestamp!),
    );

    // If no new updated messages, complete the sync
    int count = uMessageCountRes.data['data']['total'];

    // Manually set/modify the count if we are on a bugged server
    // If count is 0, fetch 1 page.
    // If > 0, fetch count * 2 to account for any possible null texts
    if (count == 0) {
      count = batchSize;
    } else {
      count = count * 2;
    }

    addToOutput('Found $count message(s) to sync...');
    await syncMessagePages(count);
  }

  Future<void> syncMessagePages(
    int total, {
    int startPage = 0,
    bool useRowId = false,
    double progressStart = 0,
    double progressSpan = 1,
    List<String>? guids,
    int? guidOffset,
    int? guidTotal,
  }) async {
    if (total == 0) return;

    int pages = (total / batchSize).ceil();

    // If there are new messages, fetch them by page
    for (var i = startPage; i < pages; i++) {
      addToOutput('Fetching page ${i + 1} of $pages...');
      dio.Response<dynamic> messagesResponse;

      // Fetch the pages differently depending on the parameters.
      if (useRowId) {
        messagesResponse = await HttpSvc.message.query(
          where: buildRowIdWhereArgs(startRowId!, endRowId),
          offset: i * batchSize,
          limit: batchSize,
          withQuery: defaultWithQuery,
        );
      } else {
        messagesResponse = await HttpSvc.message.query(
          after: startTimestamp,
          before: endTimestamp,
          offset: i * batchSize,
          limit: batchSize,
          withQuery: defaultWithQuery,
        );
      }

      int messageCount = messagesResponse.data['data'].length;
      addToOutput('Page ${i + 1} returned $messageCount message(s)...', level: LogLevel.DEBUG);

      if (messageCount == 0) break;
      await syncMessages(messagesResponse.data['data'], total);
    }
  }

  /// Which of the GUIDs in [messages] (a server page) are stored locally, in one query rather than one per message.
  Future<Set<String>> _storedGuids(List<dynamic> messages) {
    final guids = messages.map((m) => m['guid']).whereType<String>().toList();
    if (guids.isEmpty) return Future.value(const {});
    return MessageRepo.findExistingGuids(guids);
  }

  Future<void> syncMessages(List<dynamic> messages, int total) async {
    // If we don't get any messages return false (no more messages)
    if (messages.isEmpty) return;

    // Enumerate the chats into cache
    Map<String, Chat> chatCache = {};
    Map<String, List<Map<String, dynamic>>> messagesToSync = {};

    // Tracks the latest group-name-change per chat, keyed by chat GUID.
    // We keep only the latest (highest dateCreated) so that if multiple name
    // changes arrive in the same batch the most-recent one wins.
    final Map<String, ({DateTime? dateCreated, String? groupTitle})> latestNameChangePerChat = {};

    // A historical changes-only replay must not import previously unsynced history
    final stored = includeNewMessages ? null : await _storedGuids(messages);
    // A GUID replay queries disjoint GUID batches, so no row comes back twice; snapshotting every row would only hold
    // a copy of the whole replay in memory
    final dedupe = _syncingV2 && changeMessageGuids == null;

    for (var msgData in messages) {
      if (stored != null && !stored.contains(msgData['guid'])) continue;
      for (var chat in msgData['chats']) {
        if (dedupe && !_messageDeduplicator.shouldSync(chat['guid'] as String, msgData as Map<String, dynamic>)) {
          continue;
        }
        if (!chatCache.containsKey(chat['guid'])) {
          chatCache[chat['guid']] = Chat.fromMap(chat);
        }

        if (!messagesToSync.containsKey(chat['guid'])) {
          messagesToSync[chat['guid']] = [];
        }

        // Create a Message object temporarily for local tracking and group event detection.
        // The raw msgData map (not the Message object) is passed to the sync action so
        // that attachment data from the server is preserved.
        Message msg = Message.fromMap(msgData);
        if (msg.error > 0) msg.errorMessage = serverErrorMessage(msg.error);
        messagesToSync[chat['guid']]!.add(msgData as Map<String, dynamic>);

        // Save the last synced ROWID
        if (msg.originalROWID != null && (lastSyncedRowId == null || msg.originalROWID! > lastSyncedRowId!)) {
          lastSyncedRowId = msg.originalROWID;
        }

        // Save the last synced timestamp. A Send Later message's is when it's due, and starting the next sync from
        // then would miss everything before it.
        if (msg.dateCreated != null &&
            !msg.isSendLater &&
            (lastSyncedTimestamp == null || msg.dateCreated!.millisecondsSinceEpoch > lastSyncedTimestamp!)) {
          lastSyncedTimestamp = msg.dateCreated!.millisecondsSinceEpoch;
        }

        // Track the latest group-name-change message per chat.
        if (msg.isNameChange) {
          final chatGuid = chat['guid'] as String;
          final existing = latestNameChangePerChat[chatGuid];
          final msgDate = msg.dateCreated;
          if (existing == null ||
              (msgDate != null && existing.dateCreated != null && msgDate.isAfter(existing.dateCreated!))) {
            latestNameChangePerChat[chatGuid] = (dateCreated: msgDate, groupTitle: msg.groupTitle);
          }
        }

        // Track the latest group-photo-change message per chat.
        if (msg.isGroupPhotoEvent) {
          final chatGuid = chat['guid'] as String;
          final existing = latestPhotoChangePerChat[chatGuid];
          final msgDate = msg.dateCreated;
          if (existing == null ||
              (msgDate != null && existing.dateCreated != null && msgDate.isAfter(existing.dateCreated!))) {
            latestPhotoChangePerChat[chatGuid] = (dateCreated: msgDate, groupActionType: msg.groupActionType ?? 0);
          }
        }
      }
    }

    // Check which chats need full participant data from the server
    // This is needed because message API responses don't include participants for efficiency
    List<String> chatsNeedingParticipants = [];
    final existingChatsList = await ChatRepo.findByGuids(chatCache.keys.toList());
    final existingChatsByGuid = {for (final c in existingChatsList) c.guid: c};
    for (var chatGuid in chatCache.keys) {
      final existingChat = existingChatsByGuid[chatGuid];
      // If chat doesn't exist or has no handles, we need to fetch participants
      if (existingChat == null || existingChat.handles.isEmpty) {
        chatsNeedingParticipants.add(chatGuid);
      }
    }

    // Fetch full chat data with participants for chats that need it
    if (chatsNeedingParticipants.isNotEmpty) {
      addToOutput('Fetching participant data for ${chatsNeedingParticipants.length} chat(s)...', level: LogLevel.DEBUG);
      for (var chatGuid in chatsNeedingParticipants) {
        try {
          final response = await HttpSvc.chat.fetchOne(chatGuid, withQuery: "participants");
          if (response.statusCode == 200 && response.data["data"] != null) {
            final chatData = response.data["data"];
            // Update the cache with the full chat data from the server
            chatCache[chatGuid] = Chat.fromMap(chatData);
          }
        } catch (ex) {
          Logger.warn("Failed to fetch participants for chat $chatGuid", error: ex, tag: tag);
        }
      }
    }

    // Apply the authoritative group name from group-name-change messages.
    // groupTitle on the message IS the name the chat was changed to, so it is
    // more reliable than whatever displayName happened to be embedded in the
    // first message's chat object.  We apply it here (after any participant
    // fetches that may have replaced chatCache entries) so that bulkSyncChats
    // receives the correct displayName and writes it to the DB.
    for (final entry in latestNameChangePerChat.entries) {
      final chat = chatCache[entry.key];
      if (chat != null) {
        chat.displayName = entry.value.groupTitle;
      }
    }

    // Sync the chats
    List<Chat> theChats = chatCache.isEmpty
        ? <Chat>[]
        : (await ChatInterface.bulkSyncChats(chatsData: chatCache.values.map((e) => e.toMap()).toList())).chats;

    // Merge synced chats back into cache
    for (var chat in theChats) {
      if (!chatCache.containsKey(chat.guid)) continue;
      chatCache[chat.guid] = chat;
    }

    // Add everything to the global cache
    syncedChats.addAll(chatCache);

    // For each chat, bulk sync the messages
    final pageMessageIdsByChat = <String, List<int>>{};
    final pageLatestMessageIdPerChat = <String, int>{};

    var chatIndex = 0;
    for (var item in messagesToSync.entries) {
      if (chatIndex > 0 && chatIndex % 5 == 0 && GetIt.I.isRegistered<TaskRunner>()) {
        await TaskRunnerSvc.yieldIfNeeded();
      }
      chatIndex++;
      Chat? theChat = chatCache[item.key];
      if (theChat == null || item.value.isEmpty) continue;

      // Group photos resent: a 3/3 row repeating the photo this app already showed is not a change. `theChat` is
      // built on the stored record, so its known photo is the one from before this sync.
      final photos = dropKnownGroupPhotoResends(item.value, theChat.knownGroupPhotoGuid);
      if (photos.known != theChat.knownGroupPhotoGuid) {
        theChat.knownGroupPhotoGuid = photos.known;
        await ChatRepo.upsertChat(theChat, updateFields: const {ChatUpdateField.knownGroupPhotoGuid});
      }
      if (photos.kept.isEmpty) continue;

      final syncResult = await SyncInterface.bulkSyncData(chatData: theChat.toMap(), messagesData: photos.kept);
      messagesSynced += syncResult.messages.length;
      setProgress(messagesSynced, total);

      // Backfills may run directly on the main isolate without SyncService's
      // per-page listener. Refresh already visible messages there as well.
      if (_syncingV2 && !isIsolate) {
        final service = maybeFindMessagesSvc(item.key);
        if (service != null) {
          for (final message in syncResult.messages) {
            if (message.guid != null && service.struct.getMessage(message.guid!) != null) {
              service.updateMessage(message);
            }
          }
        }
      }

      // Track the latest message per chat (highest dateCreated with a valid DB id)
      // so the action layer can return message IDs instead of chat IDs.
      final latest = syncResult.messages
          .where((m) => m.id != null && m.dateCreated != null && m.dateDeleted == null && !m.isSendLater)
          .fold<Message?>(null, (prev, m) => prev == null || m.dateCreated!.isAfter(prev.dateCreated!) ? m : prev);
      if (latest != null &&
          (_latestMessageDatePerChat[item.key] == null ||
              !latest.dateCreated!.isBefore(_latestMessageDatePerChat[item.key]!))) {
        latestMessageIdPerChat[item.key] = latest.id!;
        _latestMessageDatePerChat[item.key] = latest.dateCreated!;
      }

      // Grouped by chat so the main thread can skip hydrating messages for closed chats.
      final ids = syncResult.messages.where((m) => m.id != null).map((m) => m.id!).toList();
      if (ids.isNotEmpty) {
        pageMessageIdsByChat[item.key] = ids;
      }
      if (latestMessageIdPerChat[item.key] != null) {
        pageLatestMessageIdPerChat[item.key] = latestMessageIdPerChat[item.key]!;
      }
    }

    // Emit a per-page event so the main thread can update the UI incrementally
    // without waiting for all pages to finish (on both native isolates and Web).
    if ((isIsolate || Capabilities.isWeb) && pageMessageIdsByChat.isNotEmpty) {
      IsolateEventEmitter.emit(IsolateEvent.incrementalSyncPageComplete, {
        'messageIdsByChat': pageMessageIdsByChat,
        'latestMessageIdPerChat': pageLatestMessageIdPerChat,
      });
    }
  }

  List<Map<String, dynamic>> buildRowIdWhereArgs(int startRowId, int? endRowId) {
    List<Map<String, dynamic>> whereArgs = [
      {
        'statement': 'message.ROWID > :startRowId',
        'args': {'startRowId': startRowId},
      },
    ];

    if (endRowId != null && endRowId > startRowId) {
      whereArgs.add({
        'statement': 'message.ROWID <= :endRowId',
        'args': {'endRowId': endRowId},
      });
    }

    return whereArgs;
  }

  @override
  Future<void> complete() async {
    // Once we have added everything, save the last sync date
    if (saveMarker) {
      addToOutput("Saving last sync markers...");

      // If we have a start timestamp, use the time that our sync started.
      // Otherwise, use the last timestamp we got from the API
      final toSave = ['lastIncrementalSync'];
      if (_syncingV2) {
        SettingsSvc.settings.lastIncrementalSync.value = _v2EndTimestamp!;
      } else if (startTimestamp != null) {
        SettingsSvc.settings.lastIncrementalSync.value = syncStartedAt;
      } else if (lastSyncedTimestamp != null) {
        SettingsSvc.settings.lastIncrementalSync.value = lastSyncedTimestamp!;
      }

      // The lastRowId should always get set, even when sycing using timestamps
      if (lastSyncedRowId != null) {
        SettingsSvc.settings.lastIncrementalSyncRowId.value = lastSyncedRowId!;
        toSave.add('lastIncrementalSyncRowId');
      }

      await SettingsSvc.settings.saveManyAsync(toSave);
    }

    // Re-hydrate synced chats from Drift so `latestMessage` / `latestMessageDate`
    // written during `bulkSyncData` are immediately pushed into live ChatStates.
    final List<Chat> chatsToNotify = !isIsolate && syncedChats.isNotEmpty
        ? await ChatRepo.findByGuids(syncedChats.keys.toList())
        : syncedChats.values.toList();

    // Update the chat service with the latest chats.
    // Use addChat for chats we haven't seen locally yet — updateChat is a no-op
    // when no ChatState exists, which leaves brand-new chats invisible in the
    // list (and their latestMessage unset) until the app restarts.
    for (var chat in chatsToNotify) {
      syncedChats[chat.guid] = chat;
      if (ChatsSvc.getChatState(chat.guid) == null) {
        await ChatsSvc.addChat(chat, immediate: true);
      } else {
        ChatsSvc.updateChat(chat, override: true);
      }
    }

    // Apply group photo changes detected during the sync.
    // Each entry holds the most-recent photo-event action for that chat; we
    // re-fetch the icon from the server for changes, or clear it for removals.
    for (final entry in latestPhotoChangePerChat.entries) {
      final chat = syncedChats[entry.key];
      if (chat == null) continue;
      if (entry.value.groupActionType == 2) {
        // Photo explicitly removed — clear without an HTTP round-trip.
        await ChatsSvc.setChatCustomAvatarPath(chat, null);
      } else {
        // Photo added/changed — pull latest icon from server, then refresh state.
        await ChatInterface.getIcon(chat, force: true);
        ChatsSvc.updateChat(chat, override: true);
      }
    }

    // Call this first so listeners can react before any
    // "heavier" calls are made
    await super.complete();

    if (onComplete != null) {
      onComplete!();
    }
  }
}
