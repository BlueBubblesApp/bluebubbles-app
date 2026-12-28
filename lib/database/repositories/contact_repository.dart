import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Repository for querying and persisting [ContactV2] rows and managing their
/// N:M links with handles in `contact_handles`.
class ContactRepository {
  ContactRepository(this._db);

  final AppDatabase _db;

  static const int _sqlChunkSize = 500;

  /// Returns all contacts ordered by `display_name ASC, id ASC`.
  ///
  /// Always batch-hydrates `handleIds`; when [hydrateHandles] is `true`, also
  /// batch-hydrates full [Handle] objects onto `contact.handles`.
  Future<List<ContactV2>> getAll({bool hydrateHandles = false}) async {
    final rows = await (_db.select(
      _db.contactsV2Table,
    )..orderBy([(t) => OrderingTerm.asc(t.displayName), (t) => OrderingTerm.asc(t.id)])).get();
    final contacts = rows.map(contactV2FromRow).toList();
    if (contacts.isNotEmpty) {
      await _hydrateHandleLinks(contacts, hydrateHandles: hydrateHandles);
    }
    return contacts;
  }

  /// Returns the total number of persisted contacts.
  Future<int> count() async {
    final countExp = _db.contactsV2Table.id.count();
    final row = await (_db.selectOnly(_db.contactsV2Table)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  /// Finds a contact by primary key [id].
  Future<ContactV2?> findById(int id, {bool hydrateHandles = false}) async {
    final row = await (_db.select(_db.contactsV2Table)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final contact = contactV2FromRow(row);
    await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
    return contact;
  }

  /// Finds a contact by its unique [nativeContactId].
  Future<ContactV2?> findByNativeId(String nativeContactId, {bool hydrateHandles = false}) async {
    final row = await (_db.select(
      _db.contactsV2Table,
    )..where((t) => t.nativeContactId.equals(nativeContactId))).getSingleOrNull();
    if (row == null) return null;
    final contact = contactV2FromRow(row);
    await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
    return contact;
  }

  /// Finds the first contact containing an address matching [normalizedAddress].
  ///
  /// Prefers native contacts (`is_native DESC, id ASC`). Uses a LIKE pre-filter
  /// against `addresses_json` and verifies with [ContactV2.hasMatchingAddress],
  /// falling back to a full scan so unnormalized persisted phone formatting still matches.
  Future<ContactV2?> findByAddress(String normalizedAddress, {bool hydrateHandles = false}) async {
    final normalized = normalizedAddress.contains('@')
        ? ContactV2.normalizeEmail(normalizedAddress)
        : ContactV2.normalizePhoneNumber(normalizedAddress);
    if (normalized.isEmpty) return null;

    final escaped = normalized.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
    final candidateRows = await _db
        .customSelect(
          "SELECT * FROM contacts_v2 WHERE addresses_json LIKE ? ESCAPE '\\' ORDER BY is_native DESC, id ASC",
          variables: [Variable.withString('%$escaped%')],
          readsFrom: {_db.contactsV2Table},
        )
        .map((r) => _db.contactsV2Table.map(r.data))
        .get();

    final checkedIds = <int>{};
    ContactV2? nonNativeMatch;
    for (final row in candidateRows) {
      checkedIds.add(row.id);
      final contact = contactV2FromRow(row);
      if (contact.hasMatchingAddress(normalized)) {
        if (contact.isNative) {
          await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
          return contact;
        }
        nonNativeMatch ??= contact;
      }
    }

    // Fallback scan for stored addresses containing formatting characters (spaces, dashes, etc.).
    // If we already found a non-native match, only check native contacts so native priority holds.
    final fallbackQuery = _db.select(_db.contactsV2Table)
      ..orderBy([(t) => OrderingTerm.desc(t.isNative), (t) => OrderingTerm.asc(t.id)]);
    if (nonNativeMatch != null) {
      fallbackQuery.where((t) => t.isNative.equals(true));
    }
    final fallbackRows = await fallbackQuery.get();
    for (final row in fallbackRows) {
      if (checkedIds.contains(row.id)) continue;
      final contact = contactV2FromRow(row);
      if (contact.hasMatchingAddress(normalized)) {
        await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
        return contact;
      }
    }

    if (nonNativeMatch != null) {
      await _hydrateHandleLinks([nonNativeMatch], hydrateHandles: hydrateHandles);
      return nonNativeMatch;
    }
    return null;
  }

  /// Batch-fetches all linked [ContactV2] records for the given [handleIds],
  /// returning a map keyed by `handleId` (zero N+1).
  Future<Map<int, List<ContactV2>>> getContactsForHandleIds(List<int> handleIds) async {
    final uniqueHandleIds = handleIds.toSet().toList();
    if (uniqueHandleIds.isEmpty) return {};

    final result = <int, List<ContactV2>>{};
    for (var i = 0; i < uniqueHandleIds.length; i += _sqlChunkSize) {
      final chunk = uniqueHandleIds.sublist(
        i,
        i + _sqlChunkSize > uniqueHandleIds.length ? uniqueHandleIds.length : i + _sqlChunkSize,
      );
      final query =
          _db.select(_db.contactHandlesTable).join([
              innerJoin(_db.contactsV2Table, _db.contactsV2Table.id.equalsExp(_db.contactHandlesTable.contactId)),
            ])
            ..where(_db.contactHandlesTable.handleId.isIn(chunk))
            ..orderBy([OrderingTerm.desc(_db.contactsV2Table.isNative), OrderingTerm.asc(_db.contactsV2Table.id)]);

      final joinedRows = await query.get();
      for (final row in joinedRows) {
        final link = row.readTable(_db.contactHandlesTable);
        final contactRow = row.readTable(_db.contactsV2Table);
        result.putIfAbsent(link.handleId, () => []).add(contactV2FromRow(contactRow));
      }
    }
    return result;
  }

  /// Upserts a single [contact], resolving conflicts on `native_contact_id`.
  ///
  /// Preserves the existing primary key `id` on conflict so existing
  /// `contact_handles` links are not cascade-deleted.
  Future<ContactV2> upsertContact(ContactV2 contact) async {
    final row = await _upsertContactRow(contact);
    contact.id = row.id;
    return contactV2FromRow(row, handleIds: List<int>.of(contact.handleIds), handles: List<Handle>.of(contact.handles));
  }

  /// Bulk-upserts [contacts] inside a single transaction, resolving conflicts
  /// on `native_contact_id`.
  Future<List<ContactV2>> bulkUpsertContacts(List<ContactV2> contacts) async {
    if (contacts.isEmpty) return [];

    return _db.transaction(() async {
      final results = <ContactV2>[];
      for (final contact in contacts) {
        final row = await _upsertContactRow(contact);
        contact.id = row.id;
        results.add(
          contactV2FromRow(row, handleIds: List<int>.of(contact.handleIds), handles: List<Handle>.of(contact.handles)),
        );
      }
      return results;
    });
  }

  /// Replaces all `contact_handles` links for [contactId] with [handleIds] atomically.
  Future<void> replaceHandleLinks(int contactId, List<int> handleIds) async {
    final deduped = handleIds.toSet().toList();
    await _db.transaction(() async {
      await (_db.delete(_db.contactHandlesTable)..where((t) => t.contactId.equals(contactId))).go();
      if (deduped.isEmpty) return;
      await _db.batch((batch) {
        batch.insertAll(_db.contactHandlesTable, [
          for (final handleId in deduped) ContactHandlesTableCompanion.insert(contactId: contactId, handleId: handleId),
        ], mode: InsertMode.insertOrIgnore);
      });
    });
  }

  /// Bulk-replaces `contact_handles` links for every `contactId -> handleIds` entry in [links]
  /// within a single transaction.
  Future<void> bulkReplaceContactHandleLinks(Map<int, List<int>> links) async {
    if (links.isEmpty) return;

    final contactIds = links.keys.toList();
    final companions = <ContactHandlesTableCompanion>[];
    for (final entry in links.entries) {
      for (final handleId in entry.value.toSet()) {
        companions.add(ContactHandlesTableCompanion.insert(contactId: entry.key, handleId: handleId));
      }
    }

    await _db.transaction(() async {
      for (var i = 0; i < contactIds.length; i += _sqlChunkSize) {
        final chunk = contactIds.sublist(
          i,
          i + _sqlChunkSize > contactIds.length ? contactIds.length : i + _sqlChunkSize,
        );
        await (_db.delete(_db.contactHandlesTable)..where((t) => t.contactId.isIn(chunk))).go();
      }

      if (companions.isEmpty) return;
      await _db.batch((batch) {
        batch.insertAll(_db.contactHandlesTable, companions, mode: InsertMode.insertOrIgnore);
      });
    });
  }

  /// Deletes contacts matching any primary key in [ids].
  Future<int> deleteByIds(List<int> ids) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return 0;

    return _db.transaction(() async {
      var deleted = 0;
      for (var i = 0; i < uniqueIds.length; i += _sqlChunkSize) {
        final chunk = uniqueIds.sublist(i, i + _sqlChunkSize > uniqueIds.length ? uniqueIds.length : i + _sqlChunkSize);
        deleted += await (_db.delete(_db.contactsV2Table)..where((t) => t.id.isIn(chunk))).go();
      }
      return deleted;
    });
  }

  /// Deletes contacts matching any `native_contact_id` in [nativeIds].
  Future<int> deleteByNativeIds(List<String> nativeIds) async {
    final uniqueNativeIds = nativeIds.toSet().toList();
    if (uniqueNativeIds.isEmpty) return 0;

    return _db.transaction(() async {
      var deleted = 0;
      for (var i = 0; i < uniqueNativeIds.length; i += _sqlChunkSize) {
        final chunk = uniqueNativeIds.sublist(
          i,
          i + _sqlChunkSize > uniqueNativeIds.length ? uniqueNativeIds.length : i + _sqlChunkSize,
        );
        deleted += await (_db.delete(_db.contactsV2Table)..where((t) => t.nativeContactId.isIn(chunk))).go();
      }
      return deleted;
    });
  }

  /// Deletes all server-synced (non-native) contacts (`is_native = 0`).
  Future<int> deleteNonNative() {
    return (_db.delete(_db.contactsV2Table)..where((t) => t.isNative.equals(false))).go();
  }

  /// Deletes all contacts.
  Future<int> deleteAll() {
    return _db.delete(_db.contactsV2Table).go();
  }

  Future<ContactV2Row> _upsertContactRow(ContactV2 contact) {
    final companion = contactV2ToCompanion(contact);
    return _db
        .into(_db.contactsV2Table)
        .insertReturning(
          companion,
          onConflict: DoUpdate((_) => companion, target: [_db.contactsV2Table.nativeContactId]),
        );
  }

  Future<void> _hydrateHandleLinks(List<ContactV2> contacts, {required bool hydrateHandles}) async {
    final contactIds = contacts.map((c) => c.id).where((id) => id > 0).toSet().toList();
    if (contactIds.isEmpty) return;

    final handleIdsByContact = <int, List<int>>{};
    final handlesByContact = <int, List<Handle>>{};

    for (var i = 0; i < contactIds.length; i += _sqlChunkSize) {
      final chunk = contactIds.sublist(
        i,
        i + _sqlChunkSize > contactIds.length ? contactIds.length : i + _sqlChunkSize,
      );

      if (hydrateHandles) {
        final query =
            _db.select(_db.contactHandlesTable).join([
                innerJoin(_db.handlesTable, _db.handlesTable.id.equalsExp(_db.contactHandlesTable.handleId)),
              ])
              ..where(_db.contactHandlesTable.contactId.isIn(chunk))
              ..orderBy([OrderingTerm.asc(_db.handlesTable.id)]);

        final joinedRows = await query.get();
        for (final row in joinedRows) {
          final link = row.readTable(_db.contactHandlesTable);
          final handleRow = row.readTable(_db.handlesTable);
          handleIdsByContact.putIfAbsent(link.contactId, () => []).add(handleRow.id);
          handlesByContact.putIfAbsent(link.contactId, () => []).add(handleFromRow(handleRow));
        }
      } else {
        final linkRows =
            await (_db.select(_db.contactHandlesTable)
                  ..where((t) => t.contactId.isIn(chunk))
                  ..orderBy([(t) => OrderingTerm.asc(t.handleId)]))
                .get();
        for (final link in linkRows) {
          handleIdsByContact.putIfAbsent(link.contactId, () => []).add(link.handleId);
        }
      }
    }

    for (final contact in contacts) {
      contact.handleIds = List<int>.of(handleIdsByContact[contact.id] ?? const []);
      if (hydrateHandles) {
        contact.handles = List<Handle>.of(handlesByContact[contact.id] ?? const []);
      }
    }
  }
}
