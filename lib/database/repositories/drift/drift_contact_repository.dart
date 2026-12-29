import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/contact_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for querying and persisting [ContactV2] rows and managing
/// their N:M links with handles in `contact_handles`.
class DriftContactRepository implements ContactRepository {
  DriftContactRepository(this._db);

  final AppDatabase _db;

  @override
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

  @override
  Future<int> count() async {
    final countExp = _db.contactsV2Table.id.count();
    final row = await (_db.selectOnly(_db.contactsV2Table)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  @override
  Future<ContactV2?> findById(int id, {bool hydrateHandles = false}) async {
    final row = await (_db.select(_db.contactsV2Table)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final contact = contactV2FromRow(row);
    await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
    return contact;
  }

  @override
  Future<ContactV2?> findByNativeId(String nativeContactId, {bool hydrateHandles = false}) async {
    final row = await (_db.select(
      _db.contactsV2Table,
    )..where((t) => t.nativeContactId.equals(nativeContactId))).getSingleOrNull();
    if (row == null) return null;
    final contact = contactV2FromRow(row);
    await _hydrateHandleLinks([contact], hydrateHandles: hydrateHandles);
    return contact;
  }

  @override
  Future<ContactV2?> findByAddress(String normalizedAddress, {bool hydrateHandles = false}) async {
    final normalized = normalizedAddress.contains('@')
        ? ContactV2.normalizeEmail(normalizedAddress)
        : ContactV2.normalizePhoneNumber(normalizedAddress);
    if (normalized.isEmpty) return null;

    final escaped = escapeSqlLike(normalized);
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

  @override
  Future<Map<int, List<ContactV2>>> getContactsForHandleIds(List<int> handleIds) {
    return hydrateContactsByHandleIds(_db, handleIds);
  }

  @override
  Future<ContactV2> upsertContact(ContactV2 contact) async {
    final row = await _upsertContactRow(contact);
    contact.id = row.id;
    return contactV2FromRow(row, handleIds: List<int>.of(contact.handleIds), handles: List<Handle>.of(contact.handles));
  }

  @override
  Future<List<ContactV2>> bulkUpsertContacts(List<ContactV2> contacts) async {
    if (contacts.isEmpty) return [];

    return _db.transaction(() async {
      for (final chunk in chunkList(contacts)) {
        await _db.batch((b) {
          for (final contact in chunk) {
            final companion = contactV2ToCompanion(contact);
            b.insert(
              _db.contactsV2Table,
              companion,
              onConflict: DoUpdate((_) => companion, target: [_db.contactsV2Table.nativeContactId]),
            );
          }
        });
      }

      final nativeIds = <String>{for (final c in contacts) c.nativeContactId}.toList();
      final rowByNativeId = <String, ContactV2Row>{};
      for (final chunk in chunkList(nativeIds)) {
        final rows = await (_db.select(_db.contactsV2Table)..where((t) => t.nativeContactId.isIn(chunk))).get();
        for (final row in rows) {
          rowByNativeId[row.nativeContactId] = row;
        }
      }

      final results = <ContactV2>[];
      for (final contact in contacts) {
        final row = rowByNativeId[contact.nativeContactId];
        if (row != null) {
          contact.id = row.id;
          results.add(
            contactV2FromRow(row, handleIds: List<int>.of(contact.handleIds), handles: List<Handle>.of(contact.handles)),
          );
        }
      }
      return results;
    });
  }

  @override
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

  @override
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
      for (final chunk in chunkList(contactIds)) {
        await (_db.delete(_db.contactHandlesTable)..where((t) => t.contactId.isIn(chunk))).go();
      }

      if (companions.isEmpty) return;
      await _db.batch((batch) {
        batch.insertAll(_db.contactHandlesTable, companions, mode: InsertMode.insertOrIgnore);
      });
    });
  }

  @override
  Future<int> deleteByIds(List<int> ids) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return 0;

    return _db.transaction(() async {
      var deleted = 0;
      for (final chunk in chunkList(uniqueIds)) {
        deleted += await (_db.delete(_db.contactsV2Table)..where((t) => t.id.isIn(chunk))).go();
      }
      return deleted;
    });
  }

  @override
  Future<int> deleteByNativeIds(List<String> nativeIds) async {
    final uniqueNativeIds = nativeIds.toSet().toList();
    if (uniqueNativeIds.isEmpty) return 0;

    return _db.transaction(() async {
      var deleted = 0;
      for (final chunk in chunkList(uniqueNativeIds)) {
        deleted += await (_db.delete(_db.contactsV2Table)..where((t) => t.nativeContactId.isIn(chunk))).go();
      }
      return deleted;
    });
  }

  @override
  Future<int> deleteNonNative() {
    return (_db.delete(_db.contactsV2Table)..where((t) => t.isNative.equals(false))).go();
  }

  @override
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

    for (final chunk in chunkList(contactIds)) {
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
