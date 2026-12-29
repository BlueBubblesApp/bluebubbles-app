import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_people_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox repository for querying and persisting [ContactV2] records and
/// managing their N:M `ToMany<Handle>` links.
class ObjectBoxContactRepository implements ContactRepository {
  ObjectBoxContactRepository(this._store);

  final obx.Store _store;

  @override
  Future<List<ContactV2>> getAll({bool hydrateHandles = false}) async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final rows = _store.box<obx.ContactV2>().getAll();
      rows.sort((a, b) {
        final nameCmp = a.displayName.compareTo(b.displayName);
        return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
      });
      return [for (final row in rows) _mapAndHydrateContact(row, hydrateHandles: hydrateHandles)];
    });
  }

  @override
  Future<int> count() async {
    return _store.box<obx.ContactV2>().count();
  }

  @override
  Future<ContactV2?> findById(int id, {bool hydrateHandles = false}) async {
    if (id <= 0) return null;
    return _store.runInTransaction(obx.TxMode.read, () {
      final row = _store.box<obx.ContactV2>().get(id);
      if (row == null) return null;
      return _mapAndHydrateContact(row, hydrateHandles: hydrateHandles);
    });
  }

  @override
  Future<ContactV2?> findByNativeId(String nativeContactId, {bool hydrateHandles = false}) async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final row = _findByNativeIdInTx(_store.box<obx.ContactV2>(), nativeContactId);
      if (row == null) return null;
      return _mapAndHydrateContact(row, hydrateHandles: hydrateHandles);
    });
  }

  @override
  Future<ContactV2?> findByAddress(String normalizedAddress, {bool hydrateHandles = false}) async {
    final isEmail = normalizedAddress.contains('@');
    final normalized = isEmail
        ? ContactV2.normalizeEmail(normalizedAddress)
        : ContactV2.normalizePhoneNumber(normalizedAddress);
    if (normalized.isEmpty) return null;

    return _store.runInTransaction(obx.TxMode.read, () {
      final rows = _store.box<obx.ContactV2>().getAll();
      rows.sort(_compareNativePriority);
      for (final row in rows) {
        if (_addressesMatch(row.addresses, normalized)) {
          return _mapAndHydrateContact(row, hydrateHandles: hydrateHandles);
        }
      }
      return null;
    });
  }

  @override
  Future<Map<int, List<ContactV2>>> getContactsForHandleIds(List<int> handleIds) async {
    final uniqueHandleIds = handleIds.where((id) => id > 0).toSet().toList();
    if (uniqueHandleIds.isEmpty) return {};

    return _store.runInTransaction(obx.TxMode.read, () {
      final handleBox = _store.box<obx.Handle>();
      final handles = handleBox.getMany(uniqueHandleIds);
      final result = <int, List<ContactV2>>{};

      for (final handle in handles) {
        if (handle == null) continue;
        final handleId = handle.id;
        if (handleId == null || handleId <= 0) continue;

        final seenContactIds = <int>{};
        final linked = <obx.ContactV2>[];
        for (final contact in handle.contactsV2) {
          if (contact.id > 0 && seenContactIds.add(contact.id)) {
            linked.add(contact);
          }
        }
        if (linked.isEmpty) continue;

        linked.sort(_compareNativePriority);
        result[handleId] = [for (final c in linked) contactV2FromObx(c)];
      }
      return result;
    });
  }

  @override
  Future<ContactV2> upsertContact(ContactV2 contact) async {
    return _store.runInTransaction(obx.TxMode.write, () {
      return _upsertContactInTx(_store.box<obx.ContactV2>(), contact);
    });
  }

  @override
  Future<List<ContactV2>> bulkUpsertContacts(List<ContactV2> contacts) async {
    if (contacts.isEmpty) return [];
    return _store.runInTransaction(obx.TxMode.write, () {
      final box = _store.box<obx.ContactV2>();
      return [for (final contact in contacts) _upsertContactInTx(box, contact)];
    });
  }

  @override
  Future<void> replaceHandleLinks(int contactId, List<int> handleIds) async {
    if (contactId <= 0) return;
    final deduped = handleIds.where((id) => id > 0).toSet().toList();

    _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      final handleBox = _store.box<obx.Handle>();
      final contact = contactBox.get(contactId);
      if (contact == null) return;

      contact.handles.clear();
      if (deduped.isNotEmpty) {
        contact.handles.addAll(handleBox.getMany(deduped).whereType<obx.Handle>());
      }
      contact.handles.applyToDb();
    });
  }

  @override
  Future<void> bulkReplaceContactHandleLinks(Map<int, List<int>> links) async {
    if (links.isEmpty) return;

    final contactIds = [
      for (final id in links.keys)
        if (id > 0) id,
    ];
    if (contactIds.isEmpty) return;

    final allHandleIds = <int>{};
    for (final ids in links.values) {
      for (final id in ids) {
        if (id > 0) allHandleIds.add(id);
      }
    }

    _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      final handleBox = _store.box<obx.Handle>();

      final handlesById = <int, obx.Handle>{};
      if (allHandleIds.isNotEmpty) {
        for (final handle in handleBox.getMany(allHandleIds.toList())) {
          if (handle != null && handle.id != null && handle.id! > 0) {
            handlesById[handle.id!] = handle;
          }
        }
      }

      for (final contact in contactBox.getMany(contactIds)) {
        if (contact == null) continue;
        final targetIds = links[contact.id];
        if (targetIds == null) continue;

        contact.handles.clear();
        for (final handleId in targetIds.toSet()) {
          final handle = handlesById[handleId];
          if (handle != null) {
            contact.handles.add(handle);
          }
        }
        contact.handles.applyToDb();
      }
    });
  }

  @override
  Future<int> deleteByIds(List<int> ids) async {
    final uniqueIds = ids.where((id) => id > 0).toSet().toList();
    if (uniqueIds.isEmpty) return 0;

    return _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      for (final contact in contactBox.getMany(uniqueIds)) {
        if (contact != null && contact.handles.isNotEmpty) {
          contact.handles.clear();
          contact.handles.applyToDb();
        }
      }
      return contactBox.removeMany(uniqueIds);
    });
  }

  @override
  Future<int> deleteByNativeIds(List<String> nativeIds) async {
    final uniqueNativeIds = nativeIds.toSet().toList();
    if (uniqueNativeIds.isEmpty) return 0;

    return _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      final query = contactBox.query(obx.ContactV2_.nativeContactId.oneOf(uniqueNativeIds, caseSensitive: true)).build();
      try {
        final matched = query.find();
        if (matched.isEmpty) return 0;
        final ids = <int>[];
        for (final contact in matched) {
          if (contact.handles.isNotEmpty) {
            contact.handles.clear();
            contact.handles.applyToDb();
          }
          if (contact.id > 0) ids.add(contact.id);
        }
        return ids.isEmpty ? 0 : contactBox.removeMany(ids);
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<int> deleteNonNative() async {
    return _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      final query = contactBox.query(obx.ContactV2_.isNative.equals(false)).build();
      try {
        final matched = query.find();
        if (matched.isEmpty) return 0;
        final ids = <int>[];
        for (final contact in matched) {
          if (contact.handles.isNotEmpty) {
            contact.handles.clear();
            contact.handles.applyToDb();
          }
          if (contact.id > 0) ids.add(contact.id);
        }
        return ids.isEmpty ? 0 : contactBox.removeMany(ids);
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<int> deleteAll() async {
    return _store.runInTransaction(obx.TxMode.write, () {
      final contactBox = _store.box<obx.ContactV2>();
      for (final contact in contactBox.getAll()) {
        if (contact.handles.isNotEmpty) {
          contact.handles.clear();
          contact.handles.applyToDb();
        }
      }
      return contactBox.removeAll();
    });
  }

  ContactV2 _upsertContactInTx(obx.Box<obx.ContactV2> box, ContactV2 contact) {
    final existing = _findByNativeIdInTx(box, contact.nativeContactId);
    late final obx.ContactV2 saved;
    if (existing != null) {
      applyContactV2FieldsToObx(existing, contact);
      final savedId = box.put(existing);
      existing.id = savedId;
      saved = existing;
    } else {
      final created = contactV2ToObx(contact, overrideId: 0);
      final savedId = box.put(created);
      created.id = savedId;
      saved = created;
    }
    contact.id = saved.id;
    return contactV2FromObx(
      saved,
      handleIds: List<int>.of(contact.handleIds),
      handles: List<Handle>.of(contact.handles),
    );
  }

  obx.ContactV2? _findByNativeIdInTx(obx.Box<obx.ContactV2> box, String nativeContactId) {
    final query = box.query(obx.ContactV2_.nativeContactId.equals(nativeContactId, caseSensitive: true)).build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  ContactV2 _mapAndHydrateContact(obx.ContactV2 row, {required bool hydrateHandles}) {
    final seenHandleIds = <int>{};
    final linkedHandles = <obx.Handle>[];
    for (final handle in row.handles) {
      final handleId = handle.id;
      if (handleId != null && handleId > 0 && seenHandleIds.add(handleId)) {
        linkedHandles.add(handle);
      }
    }
    linkedHandles.sort((a, b) => a.id!.compareTo(b.id!));

    final handleIds = [for (final h in linkedHandles) h.id!];
    final handles = hydrateHandles ? [for (final h in linkedHandles) handleFromObx(h)] : null;
    return contactV2FromObx(row, handleIds: handleIds, handles: handles);
  }

  static int _compareNativePriority(obx.ContactV2 a, obx.ContactV2 b) {
    if (a.isNative != b.isNative) return a.isNative ? -1 : 1;
    return a.id.compareTo(b.id);
  }

  static bool _addressesMatch(List<String> addresses, String normalizedTarget) {
    for (final contactAddress in addresses) {
      final contactNormalized = contactAddress.contains('@')
          ? ContactV2.normalizeEmail(contactAddress)
          : ContactV2.normalizePhoneNumber(contactAddress);
      if (contactNormalized == normalizedTarget) return true;
    }
    return false;
  }
}
