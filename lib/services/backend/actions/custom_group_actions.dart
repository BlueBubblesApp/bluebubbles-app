import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';

class CustomGroupActions {
  static Future<int> create(dynamic data) async {
    final name = data['name'] as String;
    final chatGuids = (data['chatGuids'] as List).cast<String>().toSet().toList();

    final existing = await CustomGroupRepo.findByName(name);
    if (existing != null) {
      Logger.warn('Duplicate custom group name — skipping', tag: 'CustomGroupActions');
      throw StateError('A custom group named "$name" already exists');
    }

    final matchedChats = await ChatRepo.findByGuids(chatGuids);
    final chatIds = [for (final c in matchedChats) ?c.id];
    final saved = await CustomGroupRepo.upsertGroup(CustomGroup(name: name, chatIds: chatIds), replaceChats: true);
    return saved.id!;
  }

  static Future<int> rename(dynamic data) async {
    final id = data['id'] as int;
    final name = data['name'] as String;

    final existing = await CustomGroupRepo.findByName(name);
    if (existing != null && existing.id != id) {
      Logger.warn('Duplicate custom group name — skipping', tag: 'CustomGroupActions');
      throw StateError('A custom group named "$name" already exists');
    }

    final group = await CustomGroupRepo.findById(id);
    if (group == null) {
      throw StateError('Custom group $id not found');
    }
    group.name = name;
    final saved = await CustomGroupRepo.upsertGroup(group);
    return saved.id!;
  }

  static Future<int> updateChats(dynamic data) async {
    final id = data['id'] as int;
    final chatGuids = (data['chatGuids'] as List).cast<String>().toSet().toList();

    final matchedChats = await ChatRepo.findByGuids(chatGuids);
    final chatIds = [for (final c in matchedChats) ?c.id];
    await CustomGroupRepo.setChats(id, chatIds);
    return id;
  }

  static Future<int> setShowUnreadBadge(dynamic data) async {
    final id = data['id'] as int;
    final value = data['value'] as bool;

    final group = await CustomGroupRepo.findById(id);
    if (group == null) {
      throw StateError('Custom group $id not found');
    }
    group.showUnreadBadge = value;
    final saved = await CustomGroupRepo.upsertGroup(group);
    return saved.id!;
  }

  static Future<List<int>> getAllIds(dynamic data) async {
    final groups = await CustomGroupRepo.getAll();
    return [for (final g in groups) ?g.id];
  }

  static Future<void> reorder(dynamic data) async {
    final ids = (data['ids'] as List).cast<int>();
    await CustomGroupRepo.reorder(ids);
  }

  static Future<void> delete(dynamic data) async {
    final id = data['id'] as int;
    await CustomGroupRepo.deleteById(id);
  }
}
