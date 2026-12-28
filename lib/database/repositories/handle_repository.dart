import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Repository for querying and persisting [Handle] rows and hydrating their
/// linked [ContactV2] records from `contact_handles` + `contacts_v2`.
class HandleRepository {
  HandleRepository(this._db);

  final AppDatabase _db;

  static const int _sqlChunkSize = 500;

  /// Returns all handles ordered by ID ascending.
  Future<List<Handle>> getAll({bool hydrateContacts = true}) async {
    final rows = await (_db.select(_db.handlesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final handles = rows.map(handleFromRow).toList();
    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  /// Returns the total number of persisted handle rows.
  Future<int> count() async {
    final countExp = _db.handlesTable.id.count();
    final row = await (_db.selectOnly(_db.handlesTable)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  /// Finds a handle by primary key [id].
  Future<Handle?> findById(int id, {bool hydrateContacts = true}) async {
    final row = await (_db.select(_db.handlesTable)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final handle = handleFromRow(row);
    if (hydrateContacts) {
      await hydrateContactsForHandles([handle]);
    }
    return handle;
  }

  /// Finds all handles matching any ID in [ids], batched to stay under SQLite bind limits.
  Future<List<Handle>> findManyByIds(List<int> ids, {bool hydrateContacts = true}) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return [];

    final handles = <Handle>[];
    for (var i = 0; i < uniqueIds.length; i += _sqlChunkSize) {
      final chunk = uniqueIds.sublist(i, i + _sqlChunkSize > uniqueIds.length ? uniqueIds.length : i + _sqlChunkSize);
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.id.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  /// Finds the first handle matching [address] (ordered by ID ascending).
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

  /// Finds all handles whose `address` is in [addresses].
  Future<List<Handle>> findByAddresses(List<String> addresses, {bool hydrateContacts = true}) async {
    final uniqueAddresses = addresses.toSet().toList();
    if (uniqueAddresses.isEmpty) return [];

    final handles = <Handle>[];
    for (var i = 0; i < uniqueAddresses.length; i += _sqlChunkSize) {
      final chunk = uniqueAddresses.sublist(
        i,
        i + _sqlChunkSize > uniqueAddresses.length ? uniqueAddresses.length : i + _sqlChunkSize,
      );
      final rows =
          await (_db.select(_db.handlesTable)
                ..where((t) => t.address.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.asc(t.id)]))
              .get();
      handles.addAll(rows.map(handleFromRow));
    }

    if (hydrateContacts && handles.isNotEmpty) {
      await hydrateContactsForHandles(handles);
    }
    return handles;
  }

  /// Finds a handle by its unique composite key `address/service`.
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

  /// Finds a handle by its macOS server `original_rowid`.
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

  /// Returns handles missing a server `original_rowid` (used by the Handle Audit panel).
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

  /// Upserts a single [handle], resolving conflicts on `unique_address_and_service`.
  ///
  /// Preserves existing non-null metadata (`originalRowid`, `color`, `formattedAddress`,
  /// `country`, `defaultEmail`, `defaultPhone`) when incoming fields are `null`, and
  /// preserves the existing primary key `id` so foreign key links stay intact.
  Future<Handle> upsertHandle(Handle handle) async {
    final row = await _upsertHandleRow(handle);
    handle.id = row.id;
    return handleFromRow(row, contacts: List<ContactV2>.of(handle.contacts));
  }

  /// Bulk-upserts [handles] inside a single transaction, resolving conflicts on
  /// `unique_address_and_service`.
  Future<List<Handle>> bulkUpsertHandles(List<Handle> handles) async {
    if (handles.isEmpty) return [];

    return _db.transaction(() async {
      final results = <Handle>[];
      for (final handle in handles) {
        final row = await _upsertHandleRow(handle);
        handle.id = row.id;
        results.add(handleFromRow(row, contacts: List<ContactV2>.of(handle.contacts)));
      }
      return results;
    });
  }

  /// Updates (or clears when [color] is `null`) the avatar color for [handleId].
  Future<void> updateColor(int handleId, String? color) async {
    await (_db.update(
      _db.handlesTable,
    )..where((t) => t.id.equals(handleId))).write(HandlesTableCompanion(color: Value(color)));
  }

  /// Updates [defaultEmail] and/or [defaultPhone] for [handleId].
  ///
  /// Only non-null arguments are written so updating one default does not clear the other.
  Future<void> updateDefaults(int handleId, {String? defaultEmail, String? defaultPhone}) async {
    if (defaultEmail == null && defaultPhone == null) return;
    await (_db.update(_db.handlesTable)..where((t) => t.id.equals(handleId))).write(
      HandlesTableCompanion(
        defaultEmail: defaultEmail != null ? Value(defaultEmail) : const Value.absent(),
        defaultPhone: defaultPhone != null ? Value(defaultPhone) : const Value.absent(),
      ),
    );
  }

  /// Deletes a single handle by [id]. Cascading FKs remove related junction rows.
  Future<int> deleteById(int id) {
    return (_db.delete(_db.handlesTable)..where((t) => t.id.equals(id))).go();
  }

  /// Deletes all handle rows.
  Future<int> deleteAll() {
    return _db.delete(_db.handlesTable).go();
  }

  /// Batch-hydrates `handle.contacts` for every handle in [handles] using a single
  /// joined query per chunk over `contact_handles` + `contacts_v2` (zero N+1).
  Future<List<Handle>> hydrateContactsForHandles(List<Handle> handles) async {
    final handleIds = handles.map((h) => h.id).whereType<int>().toSet().toList();
    if (handleIds.isEmpty) {
      for (final handle in handles) {
        handle.contacts = [];
      }
      return handles;
    }

    final contactsByHandleId = <int, List<ContactV2>>{};
    for (var i = 0; i < handleIds.length; i += _sqlChunkSize) {
      final chunk = handleIds.sublist(i, i + _sqlChunkSize > handleIds.length ? handleIds.length : i + _sqlChunkSize);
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
        contactsByHandleId.putIfAbsent(link.handleId, () => []).add(contactV2FromRow(contactRow));
      }
    }

    for (final handle in handles) {
      final matched = handle.id != null ? contactsByHandleId[handle.id!] : null;
      handle.contacts = matched != null ? List<ContactV2>.of(matched) : [];
    }
    return handles;
  }

  Future<HandleRow> _upsertHandleRow(Handle handle) {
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

    return _db
        .into(_db.handlesTable)
        .insertReturning(
          insertCompanion,
          onConflict: DoUpdate((_) => conflictUpdateCompanion, target: [_db.handlesTable.uniqueAddressAndService]),
        );
  }
}
