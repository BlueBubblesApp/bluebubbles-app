import 'dart:async';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
CustomGroupsService get CustomGroupsSvc => GetIt.I<CustomGroupsService>();

/// Lightweight read-only reactive cache of all custom groups, used by the
/// Chat Filters sheet so it doesn't hit the DB every time it opens.
class CustomGroupsService {
  final RxList<CustomGroup> groups = <CustomGroup>[].obs;

  StreamSubscription? _eventSub;

  Future<void> init() async {
    await _eventSub?.cancel();
    await refresh();
    _eventSub = EventDispatcherSvc.stream.listen((event) {
      if (event.type == 'custom-groups-updated') refresh();
    });
  }

  Future<void> refresh() async {
    final fetched = await CustomGroupRepo.getAll();
    final neededIds = fetched.expand((g) => g.chatIds).toSet();
    if (neededIds.isNotEmpty) {
      final chatsById = <int, Chat>{};
      if (GetIt.I.isRegistered<ChatsService>()) {
        for (final chat in ChatsSvc.allChats) {
          if (chat.id != null && neededIds.contains(chat.id)) {
            chatsById[chat.id!] = chat;
          }
        }
      }
      if (chatsById.length < neededIds.length) {
        final missingIds = neededIds.where((id) => !chatsById.containsKey(id)).toList();
        final dbChats = await ChatRepo.findByIds(missingIds);
        for (final chat in dbChats) {
          if (chat.id != null) {
            chatsById[chat.id!] = chat;
          }
        }
      }
      for (final group in fetched) {
        group.chats = [for (final id in group.chatIds) ?chatsById[id]];
      }
    }
    groups.value = fetched;
    // Drop any filter selection pointing at a group that no longer exists
    // (e.g. just got deleted). ChatsSvc is guaranteed to be registered by the
    // time this runs — it initializes earlier in the startup sequence.
    if (GetIt.I.isRegistered<ChatsService>()) {
      ChatsSvc.pruneStaleCustomGroupIds();
    }
  }

  void dispose() {
    _eventSub?.cancel();
    _eventSub = null;
  }
}
