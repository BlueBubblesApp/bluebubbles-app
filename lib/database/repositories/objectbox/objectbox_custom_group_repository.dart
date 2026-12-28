import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/custom_group.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_people_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox repository for managing user-defined [CustomGroup] filter groups
/// and their `ToMany<Chat>` membership links.
class ObjectBoxCustomGroupRepository implements CustomGroupRepository {
  ObjectBoxCustomGroupRepository(this._store);

  final obx.Store _store;

  @override
  Future<List<CustomGroup>> getAll() async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final rows = _store.box<obx.CustomGroup>().getAll();
      rows.sort((a, b) {
        final orderCmp = a.sortOrder.compareTo(b.sortOrder);
        return orderCmp != 0 ? orderCmp : (a.id ?? 0).compareTo(b.id ?? 0);
      });
      return [for (final row in rows) _hydrateGroup(row)];
    });
  }

  @override
  Future<CustomGroup?> findById(int id) async {
    if (id <= 0) return null;
    return _store.runInTransaction(obx.TxMode.read, () {
      final row = _store.box<obx.CustomGroup>().get(id);
      return row == null ? null : _hydrateGroup(row);
    });
  }

  @override
  Future<CustomGroup?> findByName(String name) async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final row = _findByNameInTx(_store.box<obx.CustomGroup>(), name);
      return row == null ? null : _hydrateGroup(row);
    });
  }

  @override
  Future<CustomGroup> upsertGroup(CustomGroup group, {bool replaceChats = false}) async {
    return _store.runInTransaction(obx.TxMode.write, () {
      final groupBox = _store.box<obx.CustomGroup>();
      obx.CustomGroup? target;

      if (group.id != null && group.id! > 0) {
        final existingById = groupBox.get(group.id!);
        if (existingById != null) {
          existingById.name = group.name;
          existingById.sortOrder = group.sortOrder;
          existingById.showUnreadBadge = group.showUnreadBadge;
          groupBox.put(existingById);
          target = existingById;
        }
      }

      if (target == null) {
        final existingByName = _findByNameInTx(groupBox, group.name);
        if (existingByName != null) {
          existingByName.sortOrder = group.sortOrder;
          existingByName.showUnreadBadge = group.showUnreadBadge;
          groupBox.put(existingByName);
          target = existingByName;
        } else {
          final created = customGroupToObx(group, overrideId: 0);
          final savedId = groupBox.put(created);
          // Re-fetch so ObjectBox attaches `RelInfo` to `target.chats`.
          target = groupBox.get(savedId) ?? (created..id = savedId);
        }
      }

      if (replaceChats || group.chatIds.isNotEmpty) {
        _replaceChatsInTx(target, group.chatIds);
      }

      final result = _hydrateGroup(target);
      group.id = result.id;
      return result;
    });
  }

  @override
  Future<void> setChats(int groupId, List<int> chatIds) async {
    if (groupId <= 0) return;
    _store.runInTransaction(obx.TxMode.write, () {
      final target = _store.box<obx.CustomGroup>().get(groupId);
      if (target == null) return;
      _replaceChatsInTx(target, chatIds);
    });
  }

  @override
  Future<void> addChat(int groupId, int chatId) async {
    if (groupId <= 0 || chatId <= 0) return;
    _store.runInTransaction(obx.TxMode.write, () {
      final group = _store.box<obx.CustomGroup>().get(groupId);
      final chat = _store.box<obx.Chat>().get(chatId);
      if (group == null || chat == null) return;
      if (!group.chats.any((c) => c.id == chatId)) {
        group.chats.add(chat);
        group.chats.applyToDb();
      }
    });
  }

  @override
  Future<int> removeChat(int groupId, int chatId) async {
    if (groupId <= 0 || chatId <= 0) return 0;
    return _store.runInTransaction(obx.TxMode.write, () {
      final group = _store.box<obx.CustomGroup>().get(groupId);
      if (group == null) return 0;
      final before = group.chats.length;
      group.chats.removeWhere((c) => c.id == chatId);
      final removed = before - group.chats.length;
      if (removed > 0) {
        group.chats.applyToDb();
      }
      return removed;
    });
  }

  @override
  Future<void> reorder(List<int> orderedGroupIds) async {
    if (orderedGroupIds.isEmpty) return;
    _store.runInTransaction(obx.TxMode.write, () {
      final groupBox = _store.box<obx.CustomGroup>();
      for (var i = 0; i < orderedGroupIds.length; i++) {
        final id = orderedGroupIds[i];
        if (id <= 0) continue;
        final group = groupBox.get(id);
        if (group == null) continue;
        group.sortOrder = i;
        groupBox.put(group);
      }
    });
  }

  @override
  Future<int> deleteById(int id) async {
    if (id <= 0) return 0;
    return _store.runInTransaction(obx.TxMode.write, () {
      final groupBox = _store.box<obx.CustomGroup>();
      final existing = groupBox.get(id);
      if (existing == null) return 0;
      if (existing.chats.isNotEmpty) {
        existing.chats.clear();
        existing.chats.applyToDb();
      }
      return groupBox.remove(id) ? 1 : 0;
    });
  }

  obx.CustomGroup? _findByNameInTx(obx.Box<obx.CustomGroup> box, String name) {
    final query = box.query(obx.CustomGroup_.name.equals(name, caseSensitive: true)).build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  void _replaceChatsInTx(obx.CustomGroup group, List<int> chatIds) {
    final deduped = chatIds.where((id) => id > 0).toSet().toList();
    group.chats.clear();
    if (deduped.isNotEmpty) {
      final chats = _store.box<obx.Chat>().getMany(deduped).whereType<obx.Chat>();
      group.chats.addAll(chats);
    }
    group.chats.applyToDb();
  }

  CustomGroup _hydrateGroup(obx.CustomGroup row) {
    final chatIds = row.chats.map((c) => c.id).whereType<int>().where((id) => id > 0).toSet().toList()..sort();
    return customGroupFromObx(row, chatIds: chatIds);
  }
}
