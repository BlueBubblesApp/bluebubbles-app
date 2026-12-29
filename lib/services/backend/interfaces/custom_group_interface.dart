import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/custom_group_actions.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:get_it/get_it.dart';

class CustomGroupInterface {
  /// Populates each [CustomGroup.chats] list from [CustomGroup.chatIds],
  /// preferring already-hydrated [ChatsSvc.allChats] and batch-fetching any
  /// remaining IDs from [ChatRepo.findByIds].
  static Future<List<CustomGroup>> hydrateChats(List<CustomGroup> groups) async {
    final neededIds = groups.expand((g) => g.chatIds).toSet();
    if (neededIds.isEmpty) {
      for (final group in groups) {
        group.chats = [];
      }
      return groups;
    }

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

    for (final group in groups) {
      group.chats = [for (final id in group.chatIds) ?chatsById[id]];
    }
    return groups;
  }

  static Future<List<CustomGroup>> getAll() async {
    final groups = await CustomGroupRepo.getAll();
    return hydrateChats(groups);
  }

  static Future<CustomGroup> create({required String name, required List<String> chatGuids}) async {
    final id = await CustomGroupActions.create({'name': name, 'chatGuids': chatGuids});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    final saved = (await CustomGroupRepo.findById(id))!;
    await hydrateChats([saved]);
    return saved;
  }

  static Future<CustomGroup> rename({required int id, required String name}) async {
    final resultId = await CustomGroupActions.rename({'id': id, 'name': name});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    final saved = (await CustomGroupRepo.findById(resultId))!;
    await hydrateChats([saved]);
    return saved;
  }

  static Future<CustomGroup> updateChats({required int id, required List<String> chatGuids}) async {
    final resultId = await CustomGroupActions.updateChats({'id': id, 'chatGuids': chatGuids});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    final saved = (await CustomGroupRepo.findById(resultId))!;
    await hydrateChats([saved]);
    return saved;
  }

  static Future<CustomGroup> setShowUnreadBadge({required int id, required bool value}) async {
    final resultId = await CustomGroupActions.setShowUnreadBadge({'id': id, 'value': value});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    final saved = (await CustomGroupRepo.findById(resultId))!;
    await hydrateChats([saved]);
    return saved;
  }

  static Future<void> reorder({required List<int> ids}) async {
    await CustomGroupRepo.reorder(ids);
    EventDispatcherSvc.emit('custom-groups-updated', null);
  }

  static Future<void> delete({required int id}) async {
    await CustomGroupRepo.deleteById(id);
    EventDispatcherSvc.emit('custom-groups-updated', null);
  }
}
