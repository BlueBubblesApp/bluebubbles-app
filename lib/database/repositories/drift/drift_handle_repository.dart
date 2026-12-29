import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/handle_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for querying and persisting [Handle] rows and hydrating
/// their linked [ContactV2] records from `contact_handles` + `contacts_v2`.
class DriftHandleRepository implements HandleRepository {
  DriftHandleRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<Handle>> getAll({bool hydrateContacts = true}) async {
    final rows = await (_db.select(_db.handlesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final handles = rows.map(handleFromRow).toList();
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<int> count() async {
    final countExp = _db.handlesTable.id.count();
    final row = await (_db.selectOnly(_db.handlesTable)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  @override
  Future<Handle?> findById(int id, {bool hydrateContacts = true}) async {
    final row = await (_db.select(_db.handlesTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final handle = handleFromRow(row);
    if (hydrateContacts) {
      await hydrateContactsForHandles([handle]);
    }
    return handle;
  }

  @override
  Future<List<Handle>> findManyByIds(List<int> ids, {bool hydrateContacts = true}) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return [];

    final handles = <Handle>[];
    for (final chunk in chunkList(uniqueIds)) {
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.id.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    handles.sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<Handle?> findByAddress(String address, {bool hydrateContacts = true}) async {
    final row =
        await (_db.select(_db.handlesTable)
              ..where((t) => t.address.equals(address))
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final handle = handleFromRow(row);
    if (hydrateContacts) {
      await hydrateContactsForHandles([handle]);
    }
    return handle;
  }

  @override
  Future<List<Handle>> findByAddresses(List<String> addresses, {bool hydrateContacts = true}) async {
    final uniqueAddresses = addresses.toSet().toList();
    if (uniqueAddresses.isEmpty) return [];

    final handles = <Handle>[];
    for (final chunk in chunkList(uniqueAddresses)) {
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.address.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    handles.sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<Handle?> findByUniqueKey(String uniqueAddressAndService, {bool hydrateContacts = true}) async {
    final row = await (_db.select(
      _db.handlesTable,
    )..where((t) => t.uniqueAddressAndService.equals(uniqueAddressAndService))).getSingleOrNull();
    if (row == null) return null;
    final handle = handleFromRow(row);
    if (hydrateContacts) {
      await hydrateContactsForHandles([handle]);
    }
    return handle;
  }

  @override
  Future<List<Handle>> findManyByUniqueKeys(List<String> uniqueKeys, {bool hydrateContacts = true}) async {
    final deduped = uniqueKeys.toSet().toList();
    if (deduped.isEmpty) return [];

    final handles = <Handle>[];
    for (final chunk in chunkList(deduped)) {
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.uniqueAddressAndService.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    handles.sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<Handle?> findByOriginalRowId(int rowId, {bool hydrateContacts = true}) async {
    final row =
        await (_db.select(_db.handlesTable)
              ..where((t) => t.originalRowid.equals(rowId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final handle = handleFromRow(row);
    if (hydrateContacts) {
      await hydrateContactsForHandles([handle]);
    }
    return handle;
  }

  @override
  Future<List<Handle>> findManyByOriginalRowIds(List<int> rowIds, {bool hydrateContacts = true}) async {
    final deduped = rowIds.toSet().toList();
    if (deduped.isEmpty) return [];

    final handles = <Handle>[];
    for (final chunk in chunkList(deduped)) {
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.originalRowid.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    handles.sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<List<Handle>> findMissingOriginalRowId({bool hydrateContacts = true}) async {
    final rows =
        await (_db.select(_db.handlesTable)
              ..where((t) => t.originalRowid.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    final handles = rows.map(handleFromRow).toList();
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  @override
  Future<Handle> upsertHandle(Handle handle) async {
    final row = await _upsertHandleRow(handle);
    handle.id = row.id;
    return handleFromRow(row, contacts: List<ContactV2>.of(handle.contacts));
  }

  @override
  Future<List<Handle>> bulkUpsertHandles(List<Handle> handles) async {
    if (handles.isEmpty) return [];

    return _db.transaction(() async {
      for (final chunk in chunkList(handles)) {
        await _db.batch((b) {
          for (final handle in chunk) {
            final (insertCompanion, conflictUpdateCompanion) = _handleUpsertCompanions(handle);
            b.insert(
              _db.handlesTable,
              insertCompanion,
              onConflict: DoUpdate((_) => conflictUpdateCompanion, target: [_db.handlesTable.uniqueAddressAndService]),
            );
          }
        });
      }

      final keys = <String>{for (final h in handles) _normalizedUniqueKey(h)}.toList();
      final rowByKey = <String, HandleRow>{};
      for (final chunk in chunkList(keys)) {
        final rows = await (_db.select(_db.handlesTable)..where((t) => t.uniqueAddressAndService.isIn(chunk))).get();
        for (final row in rows) {
          rowByKey[row.uniqueAddressAndService] = row;
        }
      }

      final results = <Handle>[];
      for (final handle in handles) {
        final row = rowByKey[_normalizedUniqueKey(handle)];
        if (row != null) {
          handle.id = row.id;
          results.add(handleFromRow(row, contacts: List<ContactV2>.of(handle.contacts)));
        }
      }
      return results;
    });
  }

  @override
  Future<void> updateColor(int handleId, String? color) async {
    await (_db.update(
      _db.handlesTable,
    )..where((t) => t.id.equals(handleId))).write(HandlesTableCompanion(color: Value(color)));
  }

  @override
  Future<void> updateDefaults(int handleId, {String? defaultEmail, String? defaultPhone}) async {
    if (defaultEmail == null && defaultPhone == null) return;
    await (_db.update(_db.handlesTable)..where((t) => t.id.equals(handleId))).write(
      HandlesTableCompanion(
        defaultEmail: defaultEmail != null ? Value(defaultEmail) : const Value.absent(),
        defaultPhone: defaultPhone != null ? Value(defaultPhone) : const Value.absent(),
      ),
    );
  }

  @override
  Future<int> deleteById(int id) {
    return (_db.delete(_db.handlesTable)..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<int> deleteAll() {
    return _db.delete(_db.handlesTable).go();
  }

  @override
  Future<List<Handle>> hydrateContactsForHandles(List<Handle> handles) async {
    final handleIds = handles.map((h) => h.id).whereType<int>().toSet().toList();
    if (handleIds.isEmpty) {
      for (final handle in handles) {
        handle.contacts = [];
      }
      return handles;
    }

    final contactsByHandleId = await hydrateContactsByHandleIds(_db, handleIds);

    for (final handle in handles) {
      final matched = handle.id != null ? contactsByHandleId[handle.id!] : null;
      handle.contacts = matched != null ? List<ContactV2>.of(matched) : [];
    }
    return handles;
  }

  static String _normalizedUniqueKey(Handle handle) {
    final service = handle.service.isEmpty ? 'iMessage' : handle.service;
    return handle.uniqueAddressAndService.isEmpty ? '${handle.address}/$service' : handle.uniqueAddressAndService;
  }

  (HandlesTableCompanion, HandlesTableCompanion) _handleUpsertCompanions(Handle handle) {
    final insertCompanion = handleToCompanion(handle);
    final service = handle.service.isEmpty ? 'iMessage' : handle.service;
    final conflictUpdateCompanion = HandlesTableCompanion(
      address: Value(handle.address),
      service: Value(service),
      originalRowid: handle.originalROWID != null ? Value(handle.originalROWID) : const Value.absent(),
      formattedAddress: handle.formattedAddress != null ? Value(handle.formattedAddress) : const Value.absent(),
      country: handle.country != null ? Value(handle.country) : const Value.absent(),
      defaultEmail: handle.defaultEmail != null ? Value(handle.defaultEmail) : const Value.absent(),
      defaultPhone: handle.defaultPhone != null ? Value(handle.defaultPhone) : const Value.absent(),
      color: handle.color != null ? Value(handle.color) : const Value.absent(),
    );
    return (insertCompanion, conflictUpdateCompanion);
  }

  Future<HandleRow> _upsertHandleRow(Handle handle) {
    final (insertCompanion, conflictUpdateCompanion) = _handleUpsertCompanions(handle);
    return _db
        .into(_db.handlesTable)
        .insertReturning(
          insertCompanion,
          onConflict: DoUpdate((_) => conflictUpdateCompanion, target: [_db.handlesTable.uniqueAddressAndService]),
        );
  }
}
