import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/io/chat.dart' as obx;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/message.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart';

/// Native ObjectBox repository for querying and persisting [Handle] rows and hydrating
/// their linked [ContactV2] records.
class ObjectBoxHandleRepository implements HandleRepository {
  final Store _store;

  ObjectBoxHandleRepository(this._store);

  Box<obx.Handle> get _handleBox => _store.box<obx.Handle>();
  Box<obx.ContactV2> get _contactBox => _store.box<obx.ContactV2>();
  Box<obx.Chat> get _chatBox => _store.box<obx.Chat>();
  Box<obx.Message> get _messageBox => _store.box<obx.Message>();

  @override
  Future<List<Handle>> getAll({bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query()..order(Handle_.id);
      final query = builder.build();
      final List<obx.Handle> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<int> count() async {
    return _store.runInTransaction(TxMode.read, () => _handleBox.count());
  }

  @override
  Future<Handle?> findById(int id, {bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _handleBox.get(id);
      if (row == null) return null;
      return hydrateObxHandle(row, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<List<Handle>> findManyByIds(List<int> ids, {bool hydrateContacts = true}) async {
    final uniqueIds = ids.toSet().toList();
    if (uniqueIds.isEmpty) return [];
    return _store.runInTransaction(TxMode.read, () {
      final rows = _handleBox.getMany(uniqueIds).whereType<obx.Handle>().toList()
        ..sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<Handle?> findByAddress(String address, {bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.address.equals(address))..order(Handle_.id);
      final query = builder.build();
      final obx.Handle? row;
      try {
        query.limit = 1;
        row = query.findFirst();
      } finally {
        query.close();
      }
      if (row == null) return null;
      return hydrateObxHandle(row, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<List<Handle>> findByAddresses(List<String> addresses, {bool hydrateContacts = true}) async {
    final uniqueAddresses = addresses.toSet().toList();
    if (uniqueAddresses.isEmpty) return [];
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.address.oneOf(uniqueAddresses))..order(Handle_.id);
      final query = builder.build();
      final List<obx.Handle> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<Handle?> findByUniqueKey(String uniqueAddressAndService, {bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final row = _findRawByUniqueKey(uniqueAddressAndService);
      if (row == null) return null;
      return hydrateObxHandle(row, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<List<Handle>> findManyByUniqueKeys(List<String> uniqueKeys, {bool hydrateContacts = true}) async {
    final deduped = uniqueKeys.toSet().toList();
    if (deduped.isEmpty) return [];
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.uniqueAddressAndService.oneOf(deduped))..order(Handle_.id);
      final query = builder.build();
      final List<obx.Handle> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<Handle?> findByOriginalRowId(int rowId, {bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.originalROWID.equals(rowId))..order(Handle_.id);
      final query = builder.build();
      final obx.Handle? row;
      try {
        query.limit = 1;
        row = query.findFirst();
      } finally {
        query.close();
      }
      if (row == null) return null;
      return hydrateObxHandle(row, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<List<Handle>> findManyByOriginalRowIds(List<int> rowIds, {bool hydrateContacts = true}) async {
    final deduped = rowIds.toSet().toList();
    if (deduped.isEmpty) return [];
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.originalROWID.oneOf(deduped))..order(Handle_.id);
      final query = builder.build();
      final List<obx.Handle> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<List<Handle>> findMissingOriginalRowId({bool hydrateContacts = true}) async {
    return _store.runInTransaction(TxMode.read, () {
      final builder = _handleBox.query(Handle_.originalROWID.isNull())..order(Handle_.id);
      final query = builder.build();
      final List<obx.Handle> rows;
      try {
        rows = query.find();
      } finally {
        query.close();
      }
      return hydrateObxHandles(rows, hydrateContacts: hydrateContacts);
    });
  }

  @override
  Future<Handle> upsertHandle(Handle handle) async {
    return _store.runInTransaction(TxMode.write, () {
      final saved = _upsertHandleInTx(handle);
      handle.id = saved.id;
      return handleFromObx(saved, contacts: List<ContactV2>.of(handle.contacts));
    });
  }

  @override
  Future<List<Handle>> bulkUpsertHandles(List<Handle> handles) async {
    if (handles.isEmpty) return [];
    return _store.runInTransaction(TxMode.write, () {
      final results = <Handle>[];
      for (final handle in handles) {
        final saved = _upsertHandleInTx(handle);
        handle.id = saved.id;
        results.add(handleFromObx(saved, contacts: List<ContactV2>.of(handle.contacts)));
      }
      return results;
    });
  }

  @override
  Future<void> updateColor(int handleId, String? color) async {
    _store.runInTransaction(TxMode.write, () {
      final existing = _handleBox.get(handleId);
      if (existing == null) return;
      existing.color = color;
      _handleBox.put(existing);
    });
  }

  @override
  Future<void> updateDefaults(int handleId, {String? defaultEmail, String? defaultPhone}) async {
    if (defaultEmail == null && defaultPhone == null) return;
    _store.runInTransaction(TxMode.write, () {
      final existing = _handleBox.get(handleId);
      if (existing == null) return;
      if (defaultEmail != null) {
        existing.defaultEmail = defaultEmail;
      }
      if (defaultPhone != null) {
        existing.defaultPhone = defaultPhone;
      }
      _handleBox.put(existing);
    });
  }

  @override
  Future<int> deleteById(int id) async {
    return _store.runInTransaction(TxMode.write, () {
      final existing = _handleBox.get(id);
      if (existing == null) return 0;

      // Remove this handle from linked contacts while keeping contacts intact.
      final linkedContacts = existing.contactsV2.toList();
      for (final contact in linkedContacts) {
        contact.handles.removeWhere((h) => h.id == id);
        _contactBox.put(contact);
      }

      // Remove this handle from linked chats.
      final chatBuilder = _chatBox.query();
      chatBuilder.linkMany(Chat_.handles, Handle_.id.equals(id));
      final chatQuery = chatBuilder.build();
      final List<obx.Chat> linkedChats;
      try {
        linkedChats = chatQuery.find();
      } finally {
        chatQuery.close();
      }
      for (final chat in linkedChats) {
        chat.handles.removeWhere((h) => h.id == id);
        _chatBox.put(chat);
      }

      // Clear handleRelation on any messages pointing to this handle.
      final msgQuery = _messageBox.query(Message_.handleRelation.equals(id)).build();
      final List<obx.Message> linkedMessages;
      try {
        linkedMessages = msgQuery.find();
      } finally {
        msgQuery.close();
      }
      if (linkedMessages.isNotEmpty) {
        for (final msg in linkedMessages) {
          msg.handleRelation.targetId = 0;
        }
        _messageBox.putMany(linkedMessages);
      }

      return _handleBox.remove(id) ? 1 : 0;
    });
  }

  @override
  Future<int> deleteAll() async {
    return _store.runInTransaction(TxMode.write, () {
      final contacts = _contactBox.getAll();
      final modifiedContacts = <obx.ContactV2>[];
      for (final contact in contacts) {
        if (contact.handles.isNotEmpty) {
          contact.handles.clear();
          modifiedContacts.add(contact);
        }
      }
      if (modifiedContacts.isNotEmpty) {
        _contactBox.putMany(modifiedContacts);
      }

      final chats = _chatBox.getAll();
      final modifiedChats = <obx.Chat>[];
      for (final chat in chats) {
        if (chat.handles.isNotEmpty) {
          chat.handles.clear();
          modifiedChats.add(chat);
        }
      }
      if (modifiedChats.isNotEmpty) {
        _chatBox.putMany(modifiedChats);
      }

      final msgQuery = _messageBox.query(Message_.handleRelation.notEquals(0)).build();
      final List<obx.Message> linkedMessages;
      try {
        linkedMessages = msgQuery.find();
      } finally {
        msgQuery.close();
      }
      if (linkedMessages.isNotEmpty) {
        for (final msg in linkedMessages) {
          msg.handleRelation.targetId = 0;
        }
        _messageBox.putMany(linkedMessages);
      }

      return _handleBox.removeAll();
    });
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

    final contactsByHandleId = _store.runInTransaction(TxMode.read, () {
      final rows = _handleBox.getMany(handleIds).whereType<obx.Handle>();
      return <int, List<ContactV2>>{
        for (final row in rows)
          if (row.id != null) row.id!: contactsForObxHandle(row),
      };
    });

    for (final handle in handles) {
      final matched = handle.id != null ? contactsByHandleId[handle.id!] : null;
      handle.contacts = matched != null ? List<ContactV2>.of(matched) : [];
    }
    return handles;
  }

  obx.Handle? _findRawByUniqueKey(String uniqueAddressAndService) {
    final query = _handleBox.query(Handle_.uniqueAddressAndService.equals(uniqueAddressAndService)).build();
    try {
      query.limit = 1;
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  obx.Handle _upsertHandleInTx(Handle handle) {
    final service = handle.service.isEmpty ? 'iMessage' : handle.service;
    final uniqueKey = handle.uniqueAddressAndService.isEmpty
        ? '${handle.address}/$service'
        : handle.uniqueAddressAndService;

    final existing = _findRawByUniqueKey(uniqueKey);
    if (existing != null) {
      existing
        ..address = handle.address
        ..service = service
        ..uniqueAddressAndService = uniqueKey
        ..originalROWID = handle.originalROWID ?? existing.originalROWID
        ..formattedAddress = handle.formattedAddress ?? existing.formattedAddress
        ..country = handle.country ?? existing.country
        ..defaultEmail = handle.defaultEmail ?? existing.defaultEmail
        ..defaultPhone = handle.defaultPhone ?? existing.defaultPhone
        ..color = handle.color ?? existing.color;
      _handleBox.put(existing);
      return existing;
    }

    final created = handleToObx(handle, id: 0);
    final newId = _handleBox.put(created);
    created.id = newId;
    return created;
  }
}
