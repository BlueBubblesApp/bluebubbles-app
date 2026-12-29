import 'dart:io';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/custom_group.dart' as obx_io;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/migration/objectbox/objectbox_reader.dart';
import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_mappers.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:path/path.dart' as p;

const String _objectBoxDirName = 'objectbox';
const String _objectBoxTmpDirName = 'objectbox.tmp';

/// Creates the native [ObjectBoxMigrationBackend].
StorageMigrationBackend? createObjectBoxMigrationBackend() => const ObjectBoxMigrationBackend();

/// Native [StorageMigrationBackend] implementation for ObjectBox.
class ObjectBoxMigrationBackend implements StorageMigrationBackend {
  const ObjectBoxMigrationBackend();

  @override
  DatabaseStorageEngine get engine => DatabaseStorageEngine.objectbox;

  @override
  Future<bool> exists(String appDocDirPath) => hasLegacyObjectBoxStore(appDocDirPath);

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) async {
    final obPath = p.join(appDocDirPath, _objectBoxDirName);
    if (!await hasLegacyObjectBoxStore(appDocDirPath)) {
      throw StateError('Legacy ObjectBox store not found at $obPath');
    }
    final store = await _openOrAttachStore(obPath);
    return _ObjectBoxMigrationReader(store);
  }

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) async {
    final tmpDir = Directory(p.join(appDocDirPath, _objectBoxTmpDirName));
    final finalDir = Directory(p.join(appDocDirPath, _objectBoxDirName));
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
    await tmpDir.create(recursive: true);
    final store = await obx.openStore(directory: tmpDir.path);
    return _ObjectBoxMigrationWriter(
      store: store,
      appDocDirPath: appDocDirPath,
      tmpDir: tmpDir,
      finalDir: finalDir,
    );
  }

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {
    final tmpDir = Directory(p.join(appDocDirPath, _objectBoxTmpDirName));
    if (await tmpDir.exists()) {
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {
    // Archive objectbox/ -> objectbox.bak with brief retries for transient handle locks.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await archiveLegacyObjectBoxStore(appDocDirPath);
        return;
      } on FileSystemException {
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
    }
  }

  static Future<obx.Store> _openOrAttachStore(String obPath) async {
    if (obx.Store.isOpen(obPath)) {
      return obx.Store.attach(obx.getObjectBoxModel(), obPath);
    }
    try {
      return await obx.openStore(directory: obPath);
    } catch (e) {
      if (e.toString().contains('another store is still open using the same path')) {
        return obx.Store.attach(obx.getObjectBoxModel(), obPath);
      }
      rethrow;
    }
  }
}

class _ObjectBoxMigrationReader implements StorageMigrationReader {
  _ObjectBoxMigrationReader(this._store);

  final obx.Store _store;

  @override
  Future<List<FCMData>> readFcmData() async {
    final rows = _store.box<obx_io.FCMData>().getAll();
    return [
      for (final r in rows)
        FCMData(
          id: r.id,
          projectID: r.projectID,
          storageBucket: r.storageBucket,
          apiKey: r.apiKey,
          firebaseURL: r.firebaseURL,
          clientID: r.clientID,
          applicationID: r.applicationID,
        ),
    ];
  }

  @override
  Future<List<RawThemeMigrationRecord>> readThemes() async {
    final rows = _store.box<obx_io.ThemeStruct>().getAll();
    return [
      for (final r in rows)
        RawThemeMigrationRecord(
          sourceId: r.id,
          name: r.name,
          gradientBg: r.gradientBg,
          googleFont: r.googleFont,
          themeDataJson: r.dbThemeData,
        ),
    ];
  }

  @override
  Future<List<Handle>> readHandles() async {
    final rows = _store.box<obx_io.Handle>().getAll();
    return [for (final r in rows) handleFromObx(r)];
  }

  @override
  Future<List<ContactV2>> readContacts() async {
    final rows = _store.box<obx_io.ContactV2>().getAll();
    return [
      for (final r in rows)
        contactV2FromObx(
          r,
          handleIds: [
            for (final h in r.handles)
              if (h.id != null && h.id! > 0) h.id!,
          ],
        ),
    ];
  }

  @override
  Future<List<ChatMigrationRecord>> readChats() async {
    final rows = _store.box<obx_io.Chat>().getAll();
    return [
      for (final r in rows)
        ChatMigrationRecord(
          chat: chatFromObx(r),
          orderedHandleSourceIds: [
            for (final h in r.handles)
              if (h.id != null && h.id! > 0) h.id!,
          ],
          latestMessageSourceId: r.dbLatestMessage.targetId > 0 ? r.dbLatestMessage.targetId : null,
        ),
    ];
  }

  @override
  Future<int> countMessages() async => _store.box<obx_io.Message>().count();

  @override
  Stream<List<Message>> streamMessages({int chunkSize = 1000}) async* {
    final box = _store.box<obx_io.Message>();
    final ids = _queryAllIds(box);
    for (var i = 0; i < ids.length; i += chunkSize) {
      final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
      final rows = box.getMany(ids.sublist(i, end)).whereType<obx_io.Message>();
      yield [for (final r in rows) messageFromObx(r)];
    }
  }

  @override
  Future<int> countAttachments() async => _store.box<obx_io.Attachment>().count();

  @override
  Stream<List<Attachment>> streamAttachments({int chunkSize = 1000}) async* {
    final box = _store.box<obx_io.Attachment>();
    final ids = _queryAllIds(box);
    for (var i = 0; i < ids.length; i += chunkSize) {
      final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
      final rows = box.getMany(ids.sublist(i, end)).whereType<obx_io.Attachment>();
      yield [for (final r in rows) attachmentFromObx(r)];
    }
  }

  @override
  Future<List<CustomGroup>> readCustomGroups() async {
    final rows = _store.box<obx_io.CustomGroup>().getAll();
    return [
      for (final r in rows)
        CustomGroup(
          id: r.id,
          name: r.name,
          sortOrder: r.sortOrder,
          showUnreadBadge: r.showUnreadBadge,
          chatIds: [
            for (final c in r.chats)
              if (c.id != null && c.id! > 0) c.id!,
          ],
        ),
    ];
  }

  @override
  Future<void> close() async {
    if (!_store.isClosed()) {
      _store.close();
    }
  }

  static List<int> _queryAllIds<T>(obx.Box<T> box) {
    final query = box.query().build();
    try {
      return query.findIds();
    } finally {
      query.close();
    }
  }
}

class _ObjectBoxMigrationWriter implements StorageMigrationWriter {
  _ObjectBoxMigrationWriter({
    required obx.Store store,
    required this.appDocDirPath,
    required this.tmpDir,
    required this.finalDir,
  }) {
    _store = store;
  }

  obx.Store? _store;
  final String appDocDirPath;
  final Directory tmpDir;
  final Directory finalDir;

  final Map<int, obx_io.Handle> _obxHandleByTargetId = <int, obx_io.Handle>{};
  final Map<int, obx_io.Chat> _obxChatByTargetId = <int, obx_io.Chat>{};
  final Map<String, int> _seenMessageGuidToTargetId = <String, int>{};
  final Set<String> _seenAttachmentGuids = <String>{};

  obx.Store get _openStore {
    final s = _store;
    if (s == null || s.isClosed()) throw StateError('ObjectBox staging writer is closed');
    return s;
  }

  @override
  Future<void> prepareForBulkWrite() async {}

  @override
  Future<int> writeFcmData(List<FCMData> rows) async {
    if (rows.isEmpty) return 0;
    FCMData chosen = rows.last;
    for (final candidate in rows.reversed) {
      if (!candidate.isNull) {
        chosen = candidate;
        break;
      }
    }
    _openStore.box<obx_io.FCMData>().put(
      obx_io.FCMData(
        projectID: chosen.projectID,
        storageBucket: chosen.storageBucket,
        apiKey: chosen.apiKey,
        firebaseURL: chosen.firebaseURL,
        clientID: chosen.clientID,
        applicationID: chosen.applicationID,
      ),
    );
    return 1;
  }

  @override
  Future<int> writeThemes(List<RawThemeMigrationRecord> rows) async {
    if (rows.isEmpty) return 0;
    final seenNames = <String>{};
    final obxRows = <obx_io.ThemeStruct>[];
    for (final r in rows) {
      if (!seenNames.add(r.name)) continue;
      obxRows.add(
        obx_io.ThemeStruct(
          name: r.name,
          gradientBg: r.gradientBg,
          googleFont: r.googleFont,
          dbThemeData: r.themeDataJson,
        ),
      );
    }
    if (obxRows.isNotEmpty) {
      _openStore.box<obx_io.ThemeStruct>().putMany(obxRows);
    }
    return obxRows.length;
  }

  @override
  Future<Map<int, int>> writeHandles(List<Handle> rows) async {
    if (rows.isEmpty) return const {};
    final keyToIndex = <String, int>{};
    final duplicateSourceToKey = <int, String>{};
    final sourceIds = <int>[];
    final obxRows = <obx_io.Handle>[];

    for (final h in rows) {
      final sourceId = h.id;
      if (sourceId == null || sourceId <= 0) continue;
      final obxRow = handleToObx(h, id: 0);
      if (keyToIndex.containsKey(obxRow.uniqueAddressAndService)) {
        duplicateSourceToKey[sourceId] = obxRow.uniqueAddressAndService;
        continue;
      }
      keyToIndex[obxRow.uniqueAddressAndService] = obxRows.length;
      sourceIds.add(sourceId);
      obxRows.add(obxRow);
    }

    final idMap = <int, int>{};
    if (obxRows.isNotEmpty) {
      final assignedIds = _openStore.box<obx_io.Handle>().putMany(obxRows);
      for (var i = 0; i < obxRows.length; i++) {
        obxRows[i].id = assignedIds[i];
        idMap[sourceIds[i]] = assignedIds[i];
        _obxHandleByTargetId[assignedIds[i]] = obxRows[i];
      }
      for (final entry in duplicateSourceToKey.entries) {
        final idx = keyToIndex[entry.value];
        if (idx != null) {
          idMap[entry.key] = assignedIds[idx];
        }
      }
    }
    return idMap;
  }

  @override
  Future<({int contacts, int links})> writeContacts(List<ContactV2> rows, Map<int, int> handleIdMap) async {
    if (rows.isEmpty) return (contacts: 0, links: 0);
    final seenNativeIds = <String>{};
    final obxRows = <obx_io.ContactV2>[];
    var totalLinks = 0;

    for (final c in rows) {
      if (!seenNativeIds.add(c.nativeContactId)) continue;
      final obxContact = obx_io.ContactV2(
        id: 0,
        displayName: c.displayName,
        nativeContactId: c.nativeContactId,
        isNative: c.isNative,
        avatarPath: c.avatarPath,
        addresses: List<String>.of(c.addresses),
        nickname: c.nickname,
        firstName: c.firstName,
        lastName: c.lastName,
        middleName: c.middleName,
        namePrefix: c.namePrefix,
        nameSuffix: c.nameSuffix,
        company: c.company,
      )
        ..phoneNumbers = [for (final p in c.phoneNumbers) obx_io.ContactPhone(number: p.number, label: p.label)]
        ..emailAddresses = [for (final e in c.emailAddresses) obx_io.ContactEmail(address: e.address, label: e.label)];

      final seenHandleTargets = <int>{};
      for (final sourceHandleId in c.handleIds) {
        final targetId = handleIdMap[sourceHandleId];
        final obxHandle = targetId == null ? null : _obxHandleByTargetId[targetId];
        if (obxHandle != null && seenHandleTargets.add(targetId!)) {
          obxContact.handles.add(obxHandle);
          totalLinks++;
        }
      }
      obxRows.add(obxContact);
    }

    if (obxRows.isNotEmpty) {
      _openStore.box<obx_io.ContactV2>().putMany(obxRows);
    }
    return (contacts: obxRows.length, links: totalLinks);
  }

  @override
  Future<({Map<int, int> chatIdMap, int chats, int links})> writeChats(
    List<ChatMigrationRecord> rows,
    Map<int, int> handleIdMap,
  ) async {
    if (rows.isEmpty) return (chatIdMap: const <int, int>{}, chats: 0, links: 0);
    final guidToIndex = <String, int>{};
    final duplicateSourceToGuid = <int, String>{};
    final sourceIds = <int>[];
    final obxRows = <obx_io.Chat>[];
    var totalLinks = 0;

    for (final record in rows) {
      final chat = record.chat;
      final sourceId = chat.id;
      if (sourceId == null || sourceId <= 0) continue;
      if (guidToIndex.containsKey(chat.guid)) {
        duplicateSourceToGuid[sourceId] = chat.guid;
        continue;
      }

      final obxChat = chatToObx(chat, id: 0)..dbLatestMessage.targetId = 0;
      final seenHandleTargets = <int>{};
      for (final sourceHandleId in record.orderedHandleSourceIds) {
        final targetId = handleIdMap[sourceHandleId];
        final obxHandle = targetId == null ? null : _obxHandleByTargetId[targetId];
        if (obxHandle != null && seenHandleTargets.add(targetId!)) {
          obxChat.handles.add(obxHandle);
          totalLinks++;
        }
      }
      guidToIndex[chat.guid] = obxRows.length;
      sourceIds.add(sourceId);
      obxRows.add(obxChat);
    }

    final chatIdMap = <int, int>{};
    if (obxRows.isNotEmpty) {
      final assignedIds = _openStore.box<obx_io.Chat>().putMany(obxRows);
      for (var i = 0; i < obxRows.length; i++) {
        obxRows[i].id = assignedIds[i];
        chatIdMap[sourceIds[i]] = assignedIds[i];
        _obxChatByTargetId[assignedIds[i]] = obxRows[i];
      }
      for (final entry in duplicateSourceToGuid.entries) {
        final idx = guidToIndex[entry.value];
        if (idx != null) {
          chatIdMap[entry.key] = assignedIds[idx];
        }
      }
    }
    return (chatIdMap: chatIdMap, chats: obxRows.length, links: totalLinks);
  }

  @override
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  ) async {
    final sourceIds = <int>[];
    final guids = <String?>[];
    final obxRows = <obx_io.Message>[];
    final chunkMap = <int, int>{};
    final inChunkGuidToIndex = <String, int>{};
    final inChunkDuplicateSourceToGuid = <int, String>{};

    for (final m in rows) {
      final sourceId = m.id;
      if (sourceId == null || sourceId <= 0) continue;
      if (m.guid != null) {
        final priorTargetId = _seenMessageGuidToTargetId[m.guid!];
        if (priorTargetId != null) {
          chunkMap[sourceId] = priorTargetId;
          continue;
        }
        if (inChunkGuidToIndex.containsKey(m.guid!)) {
          inChunkDuplicateSourceToGuid[sourceId] = m.guid!;
          continue;
        }
        inChunkGuidToIndex[m.guid!] = obxRows.length;
      }

      final targetChatId = m.chatId == null ? null : chatIdMap[m.chatId!];
      final targetHandleId = m.handleFk == null ? null : handleIdMap[m.handleFk!];
      sourceIds.add(sourceId);
      guids.add(m.guid);
      obxRows.add(messageToObx(m, id: 0, chatId: targetChatId, handleFk: targetHandleId));
    }

    if (obxRows.isNotEmpty) {
      final assignedIds = _openStore.box<obx_io.Message>().putMany(obxRows);
      for (var i = 0; i < obxRows.length; i++) {
        chunkMap[sourceIds[i]] = assignedIds[i];
        final g = guids[i];
        if (g != null) {
          _seenMessageGuidToTargetId[g] = assignedIds[i];
        }
      }
      for (final entry in inChunkDuplicateSourceToGuid.entries) {
        final idx = inChunkGuidToIndex[entry.value];
        if (idx != null) {
          chunkMap[entry.key] = assignedIds[idx];
        }
      }
    }
    return chunkMap;
  }

  @override
  Future<int> writeAttachmentChunk(List<Attachment> rows, Map<int, int> messageIdMap) async {
    final obxRows = <obx_io.Attachment>[];
    for (final a in rows) {
      if (a.guid != null && !_seenAttachmentGuids.add(a.guid!)) continue;
      final targetMsgId = a.messageId == null ? null : messageIdMap[a.messageId!];
      obxRows.add(attachmentToObx(a, id: 0, messageId: targetMsgId));
    }
    if (obxRows.isNotEmpty) {
      _openStore.box<obx_io.Attachment>().putMany(obxRows);
    }
    return obxRows.length;
  }

  @override
  Future<void> backfillChatLatestMessages(
    Map<int, int> latestMsgSourceIdByChatSourceId,
    Map<int, int> chatIdMap,
    Map<int, int> messageIdMap,
    Map<int, int?> latestMsgDateMsByTargetMsgId,
  ) async {
    final toUpdate = <obx_io.Chat>[];
    for (final entry in latestMsgSourceIdByChatSourceId.entries) {
      final targetChatId = chatIdMap[entry.key];
      final targetMsgId = messageIdMap[entry.value];
      final obxChat = targetChatId == null ? null : _obxChatByTargetId[targetChatId];
      if (obxChat != null && targetMsgId != null && targetMsgId > 0) {
        obxChat.dbLatestMessage.targetId = targetMsgId;
        final dateMs = latestMsgDateMsByTargetMsgId[targetMsgId];
        if (dateMs != null) {
          obxChat.dbOnlyLatestMessageDate = DateTime.fromMillisecondsSinceEpoch(dateMs);
        }
        toUpdate.add(obxChat);
      }
    }
    if (toUpdate.isNotEmpty) {
      _openStore.box<obx_io.Chat>().putMany(toUpdate);
    }
  }

  @override
  Future<({int groups, int links})> writeCustomGroups(List<CustomGroup> rows, Map<int, int> chatIdMap) async {
    if (rows.isEmpty) return (groups: 0, links: 0);
    final seenNames = <String>{};
    final obxRows = <obx_io.CustomGroup>[];
    var totalLinks = 0;

    for (final g in rows) {
      if (!seenNames.add(g.name)) continue;
      final obxGroup = obx_io.CustomGroup(
        id: 0,
        name: g.name,
        sortOrder: g.sortOrder,
        showUnreadBadge: g.showUnreadBadge,
      );
      final seenChatTargets = <int>{};
      for (final sourceChatId in g.chatIds) {
        final targetChatId = chatIdMap[sourceChatId];
        final obxChat = targetChatId == null ? null : _obxChatByTargetId[targetChatId];
        if (obxChat != null && seenChatTargets.add(targetChatId!)) {
          obxGroup.chats.add(obxChat);
          totalLinks++;
        }
      }
      obxRows.add(obxGroup);
    }

    if (obxRows.isNotEmpty) {
      _openStore.box<obx_io.CustomGroup>().putMany(obxRows);
    }
    return (groups: obxRows.length, links: totalLinks);
  }

  @override
  Future<void> finalizeIndexes() async {}

  @override
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts) async {
    final store = _openStore;
    void check(MigrationTable table, int actual) {
      final expected = expectedCounts[table];
      if (expected != null && actual != expected) {
        throw StateError('Migration verification mismatch on ${table.tableName}: expected $expected, got $actual');
      }
    }

    check(MigrationTable.fcmData, store.box<obx_io.FCMData>().count());
    check(MigrationTable.themes, store.box<obx_io.ThemeStruct>().count());
    check(MigrationTable.handles, store.box<obx_io.Handle>().count());
    check(MigrationTable.contactsV2, store.box<obx_io.ContactV2>().count());
    check(MigrationTable.chats, store.box<obx_io.Chat>().count());
    check(MigrationTable.messages, store.box<obx_io.Message>().count());
    check(MigrationTable.attachments, store.box<obx_io.Attachment>().count());
    check(MigrationTable.customGroups, store.box<obx_io.CustomGroup>().count());

    final contactHandleLinks = store.box<obx_io.ContactV2>().getAll().fold<int>(0, (sum, c) => sum + c.handles.length);
    check(MigrationTable.contactHandles, contactHandleLinks);

    final chatHandleLinks = store.box<obx_io.Chat>().getAll().fold<int>(0, (sum, c) => sum + c.handles.length);
    check(MigrationTable.chatHandles, chatHandleLinks);

    final customGroupChatLinks =
        store.box<obx_io.CustomGroup>().getAll().fold<int>(0, (sum, g) => sum + g.chats.length);
    check(MigrationTable.customGroupChats, customGroupChatLinks);
  }

  @override
  Future<void> commit() async {
    if (_store != null && !_store!.isClosed()) {
      _store!.close();
    }
    _store = null;

    Directory? displaced;
    try {
      if (await finalDir.exists()) {
        displaced = Directory(p.join(appDocDirPath, 'objectbox.prev.${DateTime.now().millisecondsSinceEpoch}'));
        await finalDir.rename(displaced.path);
      }

      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          await tmpDir.rename(finalDir.path);
          break;
        } on FileSystemException {
          if (attempt == 2) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }

      if (displaced != null && await displaced.exists()) {
        try {
          await displaced.delete(recursive: true);
        } catch (_) {
          // Non-fatal cleanup.
        }
      }
    } catch (_) {
      // Restore displaced objectbox/ if promoting tmpDir failed.
      if (displaced != null && await displaced.exists() && !await finalDir.exists()) {
        try {
          await displaced.rename(finalDir.path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> rollback() async {
    if (_store != null && !_store!.isClosed()) {
      try {
        _store!.close();
      } catch (_) {}
    }
    _store = null;
    if (await tmpDir.exists()) {
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}
