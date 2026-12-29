import 'package:bluebubbles/database/entities/contact_v2_entity.dart';

/// Persistence contract for [ContactV2] records and managing their N:M links with handles.
abstract interface class ContactRepository {
  /// Returns all contacts ordered by `displayName ASC, id ASC`.
  ///
  /// Always batch-hydrates `handleIds`; when [hydrateHandles] is `true`, also
  /// batch-hydrates full [Handle] objects onto `contact.handles`.
  Future<List<ContactV2>> getAll({bool hydrateHandles = false});

  /// Returns the total number of persisted contacts.
  Future<int> count();

  /// Finds a contact by primary key [id].
  Future<ContactV2?> findById(int id, {bool hydrateHandles = false});

  /// Finds a contact by its unique [nativeContactId].
  Future<ContactV2?> findByNativeId(String nativeContactId, {bool hydrateHandles = false});

  /// Finds the first contact containing an address matching [normalizedAddress],
  /// preferring native contacts (`isNative DESC, id ASC`).
  Future<ContactV2?> findByAddress(String normalizedAddress, {bool hydrateHandles = false});

  /// Batch-fetches all linked [ContactV2] records for the given [handleIds],
  /// returning a map keyed by `handleId`.
  Future<Map<int, List<ContactV2>>> getContactsForHandleIds(List<int> handleIds);

  /// Upserts a single [contact], resolving conflicts on `nativeContactId`.
  Future<ContactV2> upsertContact(ContactV2 contact);

  /// Bulk-upserts [contacts] inside a single transaction, resolving conflicts on `nativeContactId`.
  Future<List<ContactV2>> bulkUpsertContacts(List<ContactV2> contacts);

  /// Replaces all handle links for [contactId] with [handleIds] atomically.
  Future<void> replaceHandleLinks(int contactId, List<int> handleIds);

  /// Bulk-replaces handle links for every `contactId -> handleIds` entry in [links]
  /// within a single transaction.
  Future<void> bulkReplaceContactHandleLinks(Map<int, List<int>> links);

  /// Deletes contacts matching any primary key in [ids].
  Future<int> deleteByIds(List<int> ids);

  /// Deletes contacts matching any `nativeContactId` in [nativeIds].
  Future<int> deleteByNativeIds(List<String> nativeIds);

  /// Deletes all server-synced (non-native) contacts (`isNative == false`).
  Future<int> deleteNonNative();

  /// Deletes all contacts.
  Future<int> deleteAll();
}
