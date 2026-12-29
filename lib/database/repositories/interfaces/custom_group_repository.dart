import 'package:bluebubbles/database/entities/custom_group_entity.dart';

/// Persistence contract for user-defined [CustomGroup] filter groups and their chat membership links.
abstract interface class CustomGroupRepository {
  /// Returns all custom groups ordered by `sortOrder ASC, id ASC`, with each group's `chatIds` hydrated.
  Future<List<CustomGroup>> getAll();

  /// Finds a custom group by primary key [id], with `chatIds` hydrated.
  Future<CustomGroup?> findById(int id);

  /// Finds a custom group by its unique [name], with `chatIds` hydrated.
  Future<CustomGroup?> findByName(String name);

  /// Upserts [group] and optionally syncs its `chatIds` links inside a single transaction.
  Future<CustomGroup> upsertGroup(CustomGroup group, {bool replaceChats = false});

  /// Replaces all chat links for [groupId] with [chatIds] atomically.
  Future<void> setChats(int groupId, List<int> chatIds);

  /// Adds [chatId] to [groupId] (idempotent if already linked).
  Future<void> addChat(int groupId, int chatId);

  /// Removes [chatId] from [groupId].
  Future<int> removeChat(int groupId, int chatId);

  /// Persists a new manual ordering by setting `sortOrder` to each ID's index in [orderedGroupIds].
  Future<void> reorder(List<int> orderedGroupIds);

  /// Deletes a custom group by [id].
  Future<int> deleteById(int id);
}
