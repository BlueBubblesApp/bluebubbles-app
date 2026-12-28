import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Repository for managing user-defined [CustomGroup] filter groups and their
/// N:M membership links in `custom_group_chats`.
class CustomGroupRepository {
  CustomGroupRepository(this._db);

  final AppDatabase _db;

  static const int _sqlChunkSize = 500;

  /// Returns all custom groups ordered by `sort_order ASC, id ASC`, with each
  /// group's `chatIds` batch-hydrated in a single query per chunk (zero N+1).
  Future<List<CustomGroup>> getAll() async {
    final rows = await (_db.select(
      _db.customGroupsTable,
    )..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.id)])).get();
    final groups = rows.map(customGroupFromRow).toList();
    if (groups.isNotEmpty) {
      await _hydrateChatIds(groups);
    }
    return groups;
  }

  /// Finds a custom group by primary key [id], with `chatIds` hydrated.
  Future<CustomGroup?> findById(int id) async {
    final row = await (_db.select(_db.customGroupsTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final group = customGroupFromRow(row);
    await _hydrateChatIds([group]);
    return group;
  }

  /// Finds a custom group by its unique [name], with `chatIds` hydrated.
  Future<CustomGroup?> findByName(String name) async {
    final row = await (_db.select(_db.customGroupsTable)..where((t) => t.name.equals(name))).getSingleOrNull();
    if (row == null) return null;
    final group = customGroupFromRow(row);
    await _hydrateChatIds([group]);
    return group;
  }

  /// Upserts [group] and optionally syncs its `chatIds` links inside a single transaction.
  ///
  /// When [group.id] is set and matches an existing row, updates that row by ID
  /// (supporting group renames). Otherwise upserts with conflict resolution on `name`.
  ///
  /// If [group.chatIds] is non-empty or [replaceChats] is `true`, replaces the group's
  /// `custom_group_chats` links with [group.chatIds]. Existing links are preserved when
  /// [group.chatIds] is empty and [replaceChats] is `false`.
  Future<CustomGroup> upsertGroup(CustomGroup group, {bool replaceChats = false}) {
    return _db.transaction(() async {
      final companion = customGroupToCompanion(group);
      late final CustomGroupRow savedRow;

      if (group.id != null && group.id! > 0) {
        final updatedRows = await (_db.update(
          _db.customGroupsTable,
        )..where((t) => t.id.equals(group.id!))).writeReturning(companion);
        if (updatedRows.isNotEmpty) {
          savedRow = updatedRows.first;
        } else {
          savedRow = await _db
              .into(_db.customGroupsTable)
              .insertReturning(companion, onConflict: DoUpdate((_) => companion, target: [_db.customGroupsTable.name]));
        }
      } else {
        savedRow = await _db
            .into(_db.customGroupsTable)
            .insertReturning(companion, onConflict: DoUpdate((_) => companion, target: [_db.customGroupsTable.name]));
      }

      if (replaceChats || group.chatIds.isNotEmpty) {
        await _replaceChatsInTx(savedRow.id, group.chatIds);
      }

      final result = customGroupFromRow(savedRow);
      await _hydrateChatIds([result]);
      group.id = result.id;
      return result;
    });
  }

  /// Replaces all chat links for [groupId] with [chatIds] atomically.
  Future<void> setChats(int groupId, List<int> chatIds) {
    return _db.transaction(() => _replaceChatsInTx(groupId, chatIds));
  }

  /// Adds [chatId] to [groupId] (idempotent if already linked).
  Future<void> addChat(int groupId, int chatId) async {
    await _db
        .into(_db.customGroupChatsTable)
        .insert(
          CustomGroupChatsTableCompanion.insert(groupId: groupId, chatId: chatId),
          mode: InsertMode.insertOrIgnore,
        );
  }

  /// Removes [chatId] from [groupId].
  Future<int> removeChat(int groupId, int chatId) {
    return (_db.delete(
      _db.customGroupChatsTable,
    )..where((t) => t.groupId.equals(groupId) & t.chatId.equals(chatId))).go();
  }

  /// Persists a new manual ordering by setting `sort_order` to each ID's index
  /// in [orderedGroupIds] within a single transaction.
  Future<void> reorder(List<int> orderedGroupIds) async {
    if (orderedGroupIds.isEmpty) return;

    await _db.transaction(() async {
      for (var i = 0; i < orderedGroupIds.length; i++) {
        await (_db.update(
          _db.customGroupsTable,
        )..where((t) => t.id.equals(orderedGroupIds[i]))).write(CustomGroupsTableCompanion(sortOrder: Value(i)));
      }
    });
  }

  /// Deletes a custom group by [id]. Cascading FKs remove its `custom_group_chats` rows.
  Future<int> deleteById(int id) {
    return (_db.delete(_db.customGroupsTable)..where((t) => t.id.equals(id))).go();
  }

  Future<void> _replaceChatsInTx(int groupId, List<int> chatIds) async {
    final deduped = chatIds.toSet().toList();
    await (_db.delete(_db.customGroupChatsTable)..where((t) => t.groupId.equals(groupId))).go();
    if (deduped.isEmpty) return;

    await _db.batch((batch) {
      batch.insertAll(_db.customGroupChatsTable, [
        for (final chatId in deduped) CustomGroupChatsTableCompanion.insert(groupId: groupId, chatId: chatId),
      ], mode: InsertMode.insertOrIgnore);
    });
  }

  Future<void> _hydrateChatIds(List<CustomGroup> groups) async {
    final groupIds = groups.map((g) => g.id).whereType<int>().toSet().toList();
    if (groupIds.isEmpty) return;

    final chatIdsByGroup = <int, List<int>>{};
    for (var i = 0; i < groupIds.length; i += _sqlChunkSize) {
      final chunk = groupIds.sublist(i, i + _sqlChunkSize > groupIds.length ? groupIds.length : i + _sqlChunkSize);
      final linkRows =
          await (_db.select(_db.customGroupChatsTable)
                ..where((t) => t.groupId.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.chatId)]))
              .get();
      for (final link in linkRows) {
        chatIdsByGroup.putIfAbsent(link.groupId, () => []).add(link.chatId);
      }
    }

    for (final group in groups) {
      final matched = group.id != null ? chatIdsByGroup[group.id!] : null;
      group.chatIds = matched != null ? List<int>.of(matched) : [];
    }
  }
}
