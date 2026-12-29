import 'dart:async';
import 'dart:math' as math;

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/interfaces/contact_v2_interface.dart';
import 'package:bluebubbles/services/backend/interfaces/sync_interface.dart';
import 'package:bluebubbles/services/backend/sync/send_later_reconciler.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
SyncService get SyncSvc => GetIt.I<SyncService>();

class SyncService {
  int numberOfMessagesPerPage = 25;
  bool skipEmptyChats = true;
  bool saveToDownloads = false;
  bool syncGroupChatIcons = false;
  int? syncTimeFilter;
  final RxBool isIncrementalSyncing = false.obs;

  static const Duration _incrementalSyncCooldown = Duration(seconds: 30);
  static const int _dispatchChunkSize = 50;
  DateTime? _lastIncrementalSyncTimestamp;

  // Desktop pulls every server contact with avatars, so incremental syncs refresh them at most daily.
  static const Duration _serverContactSyncInterval = Duration(hours: 24);
  DateTime? _lastServerContactSync;

  /// The server that pull came from. Another server's contacts are pulled at once rather than after the day is up.
  String? _lastServerContactSyncAddress;

  FullSyncManager? _manager;
  FullSyncManager? get fullSyncManager => _manager;

  void initFullSync() {
    _manager = FullSyncManager(
      messageCount: numberOfMessagesPerPage.toInt(),
      skipEmptyChats: skipEmptyChats,
      saveLogs: saveToDownloads,
      syncGroupChatIcons: syncGroupChatIcons,
      syncTimeFilter: syncTimeFilter,
    );
  }

  Future<void> startFullSync() async {
    if (_manager == null) {
      initFullSync();
    }

    // Set the last sync date (for incremental, even though this isn't incremental)
    // We won't try an incremental sync until the last (full) sync date is set
    SettingsSvc.settings.lastIncrementalSync.value = DateTime.now().millisecondsSinceEpoch;
    await SettingsSvc.settings.saveOneAsync('lastIncrementalSync');
    await _manager!.start();
  }

  /// [catchUp]: a sync that must not be lost to the cooldown, because something may have been missed since the last
  /// one started (the socket just connected, or a push copy the socket never replaced). If a sync is running or ran
  /// within the cooldown, it runs once that's over instead of being skipped. Requests in the meantime share that one
  /// run, so a burst of them still costs a single sync.
  Future<void> startIncrementalSync({bool useGlobalIsolate = false, bool catchUp = false}) async {
    final now = DateTime.now();
    final sinceLast = _lastIncrementalSyncTimestamp == null ? null : now.difference(_lastIncrementalSyncTimestamp!);
    if (isIncrementalSyncing.value) {
      // The running sync may have queried the server before what this is catching up on got there
      if (catchUp) _scheduleCatchUp(_incrementalSyncCooldown - (sinceLast ?? Duration.zero), useGlobalIsolate);
      return;
    }
    if (sinceLast != null && sinceLast < _incrementalSyncCooldown) {
      Logger.debug(
        'Skipping incremental sync... Last ran ${sinceLast.inSeconds}s ago '
        '(cooldown: ${_incrementalSyncCooldown.inSeconds}s)${catchUp ? ', running it when the cooldown ends' : ''}',
        tag: 'Incremental Chat Sync',
      );
      if (catchUp) _scheduleCatchUp(_incrementalSyncCooldown - sinceLast, useGlobalIsolate);
      return;
    }
    _catchUpTimer?.cancel();
    _catchUpTimer = null;

    _lastIncrementalSyncTimestamp = now;
    isIncrementalSyncing.value = true;
    try {
    bool chatSyncFailed = false;

    // Per-page tracking: record message IDs and chat subtitle message IDs that were
    // already applied by per-page events so the final return can skip redundant work.
    final processedMessageIds = <int>{};
    final processedSubtitleByChat = <String, int>{}; // chatGuid → message DB ID

    // Serialize per-page UI hydration so overlapping events cannot interleave.
    Future<void> pageChain = Future.value();

    // This runs on the UI thread (isolate event listeners are invoked synchronously),
    // so a page of up to `batchSize` messages must never be hydrated in one block.
    void onPageComplete(dynamic data) {
      pageChain = pageChain.then((_) => _applyIncrementalSyncPage(
        data,
        processedMessageIds: processedMessageIds,
        processedSubtitleByChat: processedSubtitleByChat,
      )).catchError((Object e, StackTrace s) {
        Logger.warn('Failed to apply incremental sync page', error: e, trace: s, tag: 'Incremental Chat Sync');
      });
    }

    // Events arrive on the instance that runs the sync, so listen there.
    final GlobalIsolate syncIsolate = useGlobalIsolate ? GetIt.I<GlobalIsolate>() : GetIt.I<IncrementalSyncIsolate>();
    syncIsolate.addEventListener(IsolateEvent.incrementalSyncPageComplete, onPageComplete);

    try {
      Logger.info('Starting incremental chat sync...', tag: 'Incremental Chat Sync');
      final chatStopwatch = Stopwatch()..start();
      final syncedMessages = await SyncInterface.performIncrementalSync(useGlobalIsolate: useGlobalIsolate);
      await pageChain;
      final chatGuidById = <int, String>{};
      if (syncedMessages.isNotEmpty) {
        final chatIds = <int>{for (final m in syncedMessages) ?m.chatId}.toList();
        if (chatIds.isNotEmpty) {
          chatGuidById.addAll(await ChatRepo.findGuidsByIds(chatIds));
        }

        // latestMessageIdPerChat is keyed by chat GUID, so syncedMessages already contains
        // at most one message per chat. Deduplicate defensively by keeping the latest
        // message per chat GUID in case the data ever changes.
        final Map<String, Message> latestPerChat = {};
        for (final message in syncedMessages) {
          final chatGuid = message.chat?.guid ?? (message.chatId != null ? chatGuidById[message.chatId!] : null);
          if (chatGuid == null) continue;
          final existing = latestPerChat[chatGuid];
          if (existing == null ||
              (message.dateCreated != null &&
                  (existing.dateCreated == null || message.dateCreated!.isAfter(existing.dateCreated!)))) {
            latestPerChat[chatGuid] = message;
          }
        }

        // IncrementalSyncManager.complete() already called ChatsSvc.updateChat() for every
        // synced chat. Here we only need to push the subtitle update into ChatState.
        // Skip chats where the per-page event already applied the same (or newer) message.
        for (final entry in latestPerChat.entries) {
          final message = entry.value;
          if (message.id != null && processedSubtitleByChat[entry.key] == message.id) continue;
          ChatsSvc.updateChatLatestMessage(entry.key, message, repositionImmediate: false);
        }

        // Dispatch newly synced messages to any currently active chat view.
        // Skip messages already dispatched by a per-page event.
        // Existing messages need their receipt/edit state refreshed as well.
        for (final message in syncedMessages) {
          if (message.id != null && processedMessageIds.contains(message.id)) continue;
          final chatGuid = message.chat?.guid ?? (message.chatId != null ? chatGuidById[message.chatId!] : null);
          if (chatGuid == null || message.guid == null) continue;
          if (Get.isRegistered<MessagesService>(tag: chatGuid)) {
            final service = Get.find<MessagesService>(tag: chatGuid);
            if (service.struct.getMessage(message.guid!) != null) {
              service.updateMessage(message);
            } else {
              await service.addNewMessage(message);
            }
          }
        }
      }

      chatStopwatch.stop();
      Logger.info(
        'Incremental chat sync completed! Synced ${syncedMessages.length} messages across '
        '${syncedMessages.map((m) => m.chat?.guid ?? (m.chatId != null ? chatGuidById[m.chatId!] : null)).nonNulls.toSet().length} chats '
        'in ${chatStopwatch.elapsedMilliseconds}ms',
        tag: 'Incremental Chat Sync',
      );
    } catch (e, stack) {
      Logger.error('Incremental chat sync failed!', error: e, trace: stack, tag: 'Incremental Chat Sync');
      chatSyncFailed = true;
    } finally {
      syncIsolate.removeEventListener(IsolateEvent.incrementalSyncPageComplete, onPageComplete);
    }

    // A failed chat sync must not consume the cooldown window. Otherwise a sync that
    // fails on launch (e.g. no network yet) blocks the retry triggered by the socket
    // reconnect or app resume that follows, and new messages wait out the cooldown.
    // Only the chat sync resets it: contact sync failures are usually persistent
    // (permissions, unsupported server) and shouldn't defeat the throttle.
    if (chatSyncFailed) {
      _lastIncrementalSyncTimestamp = null;
    } else {
      // Once the sync is in, as it may have brought some of these up to date
      unawaited(SendLaterReconciler.run());
    }

    var contactSyncResult = true;
    if (Capabilities.hasNativeContacts) {
      contactSyncResult = await performContactSyncToHandles();
    } else if (!chatSyncFailed &&
        (_lastServerContactSync == null ||
            _lastServerContactSyncAddress != SettingsSvc.settings.serverAddress.value ||
            now.difference(_lastServerContactSync!) >= _serverContactSyncInterval)) {
      // A failed pull is swallowed in the isolate; a chat sync that reached the server stands in for its success
      final address = SettingsSvc.settings.serverAddress.value;
      contactSyncResult = await performContactSyncToHandles();
      if (contactSyncResult) {
        _lastServerContactSync = now;
        _lastServerContactSyncAddress = address;
      }
    }
    final contactUploadResult = await performContactSyncToServer();

    // The chat sync is the one that matters, so its failure is reported alone and wins over the rest.
    // Contact failures get their own wording: a missing contacts permission returns early without
    // throwing, so a refresh failure is a genuine local error, not something a reconnect fixes.
    if (chatSyncFailed) {
      await showToast("Sync failed. Check your connection.", isError: true);
    } else if (!contactSyncResult) {
      await showToast("Messages synced, but refreshing contacts failed. Check the logs for details.", isError: true);
    } else if (!contactUploadResult) {
      await showToast("Messages synced, but uploading contacts to the server failed.", isError: true);
    } else if (SettingsSvc.settings.showIncrementalSync.value) {
      await showToast('Incremental sync complete');
    }

    } finally {
      isIncrementalSyncing.value = false;
    }
  }

  /// The one pending catch-up sync, if a [startIncrementalSync] `catchUp` request was held off.
  Timer? _catchUpTimer;

  /// Cancels any scheduled catch-up timer and waits until an active incremental sync finishes
  /// (used before closing/hot-swapping the database engine).
  Future<void> quiesceForDatabaseSwitch({Duration timeout = const Duration(seconds: 15)}) async {
    _catchUpTimer?.cancel();
    _catchUpTimer = null;
    final deadline = DateTime.now().add(timeout);
    while (isIncrementalSyncing.value && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  void _scheduleCatchUp(Duration wait, bool useGlobalIsolate) {
    if (_catchUpTimer?.isActive ?? false) return;
    // A sync still running past the cooldown is retried shortly after
    final delay = wait > Duration.zero ? wait : const Duration(seconds: 5);
    _catchUpTimer = Timer(delay, () {
      _catchUpTimer = null;
      unawaited(startIncrementalSync(useGlobalIsolate: useGlobalIsolate, catchUp: true));
    });
  }

  Future<bool> performContactSyncToHandles() async {
    try {
      Logger.info('Starting contact refresh', tag: 'Incremental Contact Sync');
      final contactStopwatch = Stopwatch()..start();
      final refreshedHandleIds = await ContactsSvcV2.syncContactsToHandles();
      contactStopwatch.stop();
      Logger.info(
        'Finished contact refresh, refreshed ${refreshedHandleIds.length} handles in ${contactStopwatch.elapsedMilliseconds}ms',
        tag: 'Incremental Contact Sync',
      );

      if (refreshedHandleIds.isNotEmpty) {
        ContactsSvcV2.notifyHandlesUpdated(refreshedHandleIds);
      }

      return true;
    } catch (ex, stack) {
      Logger.error('Contacts refresh failed!', error: ex, trace: stack, tag: 'Incremental Contact Sync');
      return false;
    }
  }

  Future<bool> performContactSyncToServer() async {
    try {
      // Auto upload contacts if requested
      if (Capabilities.hasNativeContacts && SettingsSvc.settings.syncContactsAutomatically.value) {
        Logger.debug("Starting contact upload to server...", tag: "Contact Upload");
        final contactUploadStopwatch = Stopwatch()..start();
        // Get all contacts from ContactServiceV2
        final contactsV2 = await ContactsSvcV2.getAllContacts();
        final deviceId = await getAndroidId();
        final _contacts = <Map<String, dynamic>>[];
        for (final c in contactsV2) {
          _contacts.add(c.toServerMap(deviceId: deviceId));
        }

        await ContactV2Interface.uploadContacts(_contacts, deviceId: deviceId);
        contactUploadStopwatch.stop();
        Logger.debug(
          "Contact upload complete in ${contactUploadStopwatch.elapsedMilliseconds}ms",
          tag: "Contact Upload",
        );
      }

      return true;
    } catch (e, stack) {
      Logger.error("Failed to upload contacts!", error: e, trace: stack, tag: "Contact Upload");
      return false;
    }
  }

  Future<void> _applyIncrementalSyncPage(
    dynamic data, {
    required Set<int> processedMessageIds,
    required Map<String, int> processedSubtitleByChat,
  }) async {
    if (data is! Map<String, dynamic>) return;
    final messageIdsByChat = (data['messageIdsByChat'] as Map).map(
      (k, v) => MapEntry(k as String, (v as List).cast<int>()),
    );
    final latestPerChat = Map<String, int>.from(data['latestMessageIdPerChat'] as Map);

    // repositionImmediate: false so a page touching many chats rebuilds the list once.
    // Batch-fetch latest messages and any newly created chats in O(1) queries instead of N+1.
    if (latestPerChat.isNotEmpty) {
      final fetchedMessages = await MessageRepo.findManyByIds(latestPerChat.values.toList());
      final messageById = <int, Message>{
        for (final m in fetchedMessages)
          if (m.id != null) m.id!: m,
      };

      final missingChatGuids = [
        for (final entry in latestPerChat.entries)
          if (messageById.containsKey(entry.value) && ChatsSvc.getChatState(entry.key) == null) entry.key,
      ];
      if (missingChatGuids.isNotEmpty) {
        final fetchedChats = await ChatRepo.findByGuids(missingChatGuids);
        for (final chat in fetchedChats) {
          await ChatsSvc.addChat(chat, immediate: true);
        }
      }

      for (final entry in latestPerChat.entries) {
        final msg = messageById[entry.value];
        if (msg == null) continue;
        ChatsSvc.updateChatLatestMessage(entry.key, msg, repositionImmediate: false);
        processedSubtitleByChat[entry.key] = entry.value;
      }
    }

    // Only an open conversation view needs the individual messages — every other
    // chat is served by the subtitle update above.
    for (final entry in messageIdsByChat.entries) {
      if (maybeFindMessagesSvc(entry.key) == null) continue;
      for (int i = 0; i < entry.value.length; i += _dispatchChunkSize) {
        // Re-resolve every chunk: the user can leave this chat between chunks
        final service = maybeFindMessagesSvc(entry.key);
        if (service == null) break;
        final chunk = entry.value.sublist(i, math.min(i + _dispatchChunkSize, entry.value.length));
        final messages = await MessageRepo.findManyByIds(chunk);
        for (final message in messages) {
          if (message.guid == null) continue;
          if (service.struct.getMessage(message.guid!) != null) {
            service.updateMessage(message);
          } else {
            await service.addNewMessage(message);
          }
          if (message.id != null) processedMessageIds.add(message.id!);
        }
      }
    }
  }
}
