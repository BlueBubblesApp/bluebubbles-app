import 'package:bluebubbles/database/entities/handle_entity.dart';

/// Persistence contract for [Handle] records and hydrating their linked [ContactV2] records.
abstract interface class HandleRepository {
  /// Returns all handles ordered by ID ascending.
  Future<List<Handle>> getAll({bool hydrateContacts = true});

  /// Returns the total number of persisted handle rows.
  Future<int> count();

  /// Finds a handle by primary key [id].
  Future<Handle?> findById(int id, {bool hydrateContacts = true});

  /// Finds all handles matching any ID in [ids].
  Future<List<Handle>> findManyByIds(List<int> ids, {bool hydrateContacts = true});

  /// Finds the first handle matching [address] (ordered by ID ascending).
  Future<Handle?> findByAddress(String address, {bool hydrateContacts = true});

  /// Finds all handles whose `address` is in [addresses].
  Future<List<Handle>> findByAddresses(List<String> addresses, {bool hydrateContacts = true});

  /// Finds a handle by its unique composite key `address/service`.
  Future<Handle?> findByUniqueKey(String uniqueAddressAndService, {bool hydrateContacts = true});

  /// Finds all handles whose `uniqueAddressAndService` is in [uniqueKeys].
  Future<List<Handle>> findManyByUniqueKeys(List<String> uniqueKeys, {bool hydrateContacts = true});

  /// Finds a handle by its macOS server `original_rowid`.
  Future<Handle?> findByOriginalRowId(int rowId, {bool hydrateContacts = true});

  /// Finds all handles whose `original_rowid` is in [rowIds].
  Future<List<Handle>> findManyByOriginalRowIds(List<int> rowIds, {bool hydrateContacts = true});

  /// Returns handles missing a server `original_rowid` (used by the Handle Audit panel).
  Future<List<Handle>> findMissingOriginalRowId({bool hydrateContacts = true});

  /// Upserts a single [handle], resolving conflicts on `uniqueAddressAndService`.
  Future<Handle> upsertHandle(Handle handle);

  /// Bulk-upserts [handles] inside a single transaction, resolving conflicts on `uniqueAddressAndService`.
  Future<List<Handle>> bulkUpsertHandles(List<Handle> handles);

  /// Updates (or clears when [color] is `null`) the avatar color for [handleId].
  Future<void> updateColor(int handleId, String? color);

  /// Updates [defaultEmail] and/or [defaultPhone] for [handleId].
  Future<void> updateDefaults(int handleId, {String? defaultEmail, String? defaultPhone});

  /// Deletes a single handle by [id].
  Future<int> deleteById(int id);

  /// Deletes all handle rows.
  Future<int> deleteAll();

  /// Batch-hydrates `handle.contacts` for every handle in [handles].
  Future<List<Handle>> hydrateContactsForHandles(List<Handle> handles);
}
