import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/services/backend/actions/sync_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:get_it/get_it.dart';

class SyncInterface {
  /// Unified sync: persists handles, chats, messages, and attachments from raw
  /// API maps. Replaces the three older bulk-sync entry points.
  static Future<({List<Message> messages, List<Chat> chats})> bulkSyncData({
    Map<String, dynamic>? chatData,
    required List<Map<String, dynamic>> messagesData,
  }) async {
    final data = {'chatData': chatData, 'messagesData': messagesData};

    final result = await TaskRunnerSvc.runHeavy(
      'bulkSyncData',
      () => SyncActions.bulkSyncData(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<Map<String, dynamic>>(IsolateRequestType.bulkSyncData, input: data),
    );

    final messageIds = (result['messageIds'] as List).cast<int>();
    final chatIds = (result['chatIds'] as List).cast<int>();

    final messages = messageIds.isEmpty ? const <Message>[] : await MessageRepo.findManyByIds(messageIds);
    final chats = await _hydrateChatsByIds(chatIds);

    return (messages: messages, chats: chats);
  }

  /// Performs an incremental sync in the isolate (or inline on web).
  /// Returns the latest [Message] object per synced chat, hydrated from the local DB.
  /// Callers use these messages to update [ChatState] subtitles via [ChatsService].
  static Future<List<Message>> performIncrementalSync({bool useGlobalIsolate = false}) async {
    final messageIds = await TaskRunnerSvc.runHeavy(
      'performIncrementalSync',
      () => SyncActions.performIncrementalSync({}),
      onNativeIsolate: isIsolate
          ? null
          : () => useGlobalIsolate
                ? GetIt.I<GlobalIsolate>().send<List<int>>(IsolateRequestType.performIncrementalSync, input: {})
                : GetIt.I<IncrementalSyncIsolate>().send<List<int>>(
                    IsolateRequestType.performIncrementalSync,
                    input: {},
                  ),
    );

    if (messageIds.isEmpty) return const [];
    return MessageRepo.findManyByIds(messageIds);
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
