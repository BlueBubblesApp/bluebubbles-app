import 'dart:convert';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:universal_io/io.dart';
import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';
import 'package:bluebubbles/database/repositories/mappers/messaging_mappers.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

/// [StorageMigrationBackend] implementation for Drift (SQLite).
class DriftMigrationBackend implements StorageMigrationBackend {
  const DriftMigrationBackend();

  @override
  DatabaseStorageEngine get engine => DatabaseStorageEngine.drift;

  @override
  Future<bool> exists(String appDocDirPath) {
    return driftDatabaseExists(p.join(appDocDirPath, driftDbFilename));
  }

  @override
  Future<StorageMigrationReader> openReader(String appDocDirPath) async {
    final dbPath = p.join(appDocDirPath, driftDbFilename);
    if (!await driftDatabaseExists(dbPath)) {
      throw StateError('SQLite (Drift) database not found at $dbPath');
    }
    final db = await AppDatabase.open(dbPath: dbPath, mode: DriftConnectionMode.directBackground);
    return _DriftMigrationReader(db);
  }

  @override
  Future<StorageMigrationWriter> openWriter(String appDocDirPath) async {
    final finalDbPath = p.join(appDocDirPath, driftDbFilename);
    final tmpDbPath = '$finalDbPath.tmp';
    await deleteDriftDatabaseFiles(tmpDbPath);
    final tempDb = await AppDatabase.open(dbPath: tmpDbPath, mode: DriftConnectionMode.directBackground);
    return _DriftMigrationWriter(tempDb: tempDb, tmpDbPath: tmpDbPath, finalDbPath: finalDbPath);
  }

  @override
  Future<void> cleanupStaging(String appDocDirPath) async {
    await deleteDriftDatabaseFiles(p.join(appDocDirPath, driftDbTempFilename));
  }

  @override
  Future<void> onMigratedAway(String appDocDirPath) async {
    // Keep bluebubbles.sqlite intact as a safe fallback until overwritten by a future migration.
  }
}

class _DriftMigrationReader implements StorageMigrationReader {
  _DriftMigrationReader(this._db);

  final AppDatabase _db;

  @override
  Future<List<FCMData>> readFcmData() async {
    final rows = await (_db.select(_db.fcmDataTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    return [for (final r in rows) fcmDataFromRow(r)];
  }

  @override
  Future<List<RawThemeMigrationRecord>> readThemes() async {
    final rows = await (_db.select(_db.themesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    return [
      for (final r in rows)
        RawThemeMigrationRecord(
          sourceId: r.id,
          name: r.name,
          gradientBg: r.gradientBg,
          googleFont: r.googleFont ?? 'Default',
          themeDataJson: r.themeDataJson,
        ),
    ];
  }

  @override
  Future<List<Handle>> readHandles() async {
    final rows = await (_db.select(_db.handlesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    return [for (final r in rows) handleFromRow(r)];
  }

  @override
  Future<List<ContactV2>> readContacts() async {
    final rows = await (_db.select(_db.contactsV2Table)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final links = await _db.select(_db.contactHandlesTable).get();
    final handleIdsByContact = <int, List<int>>{};
    for (final link in links) {
      (handleIdsByContact[link.contactId] ??= <int>[]).add(link.handleId);
    }
    return [
      for (final r in rows) contactV2FromRow(r, handleIds: handleIdsByContact[r.id] ?? const <int>[]),
    ];
  }

  @override
  Future<List<ChatMigrationRecord>> readChats() async {
    final rows = await (_db.select(_db.chatsTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final links =
        await (_db.select(_db.chatHandlesTable)
              ..orderBy([(t) => OrderingTerm.asc(t.chatId), (t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    final handlesByChat = <int, List<int>>{};
    for (final link in links) {
      (handlesByChat[link.chatId] ??= <int>[]).add(link.handleId);
    }
    return [
      for (final r in rows)
        ChatMigrationRecord(
          chat: chatFromRow(r),
          orderedHandleSourceIds: handlesByChat[r.id] ?? const <int>[],
          latestMessageSourceId: r.latestMessageId,
        ),
    ];
  }

  @override
  Future<int> countMessages() async {
    final countExp = _db.messagesTable.id.count();
    final row = await (_db.selectOnly(_db.messagesTable)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  @override
  Stream<List<Message>> streamMessages({int chunkSize = 1000}) async* {
    var lastId = 0;
    while (true) {
      final rows =
          await (_db.select(_db.messagesTable)
                ..where((t) => t.id.isBiggerThanValue(lastId))
                ..orderBy([(t) => OrderingTerm.asc(t.id)])
                ..limit(chunkSize))
              .get();
      if (rows.isEmpty) break;
      lastId = rows.last.id;
      yield [for (final r in rows) messageFromRow(r)];
    }
  }

  @override
  Future<int> countAttachments() async {
    final countExp = _db.attachmentsTable.id.count();
    final row = await (_db.selectOnly(_db.attachmentsTable)..addColumns([countExp])).getSingle();
    return row.read(countExp) ?? 0;
  }

  @override
  Stream<List<Attachment>> streamAttachments({int chunkSize = 1000}) async* {
    var lastId = 0;
    while (true) {
      final rows =
          await (_db.select(_db.attachmentsTable)
                ..where((t) => t.id.isBiggerThanValue(lastId))
                ..orderBy([(t) => OrderingTerm.asc(t.id)])
                ..limit(chunkSize))
              .get();
      if (rows.isEmpty) break;
      lastId = rows.last.id;
      yield [for (final r in rows) attachmentFromRow(r)];
    }
  }

  @override
  Future<List<CustomGroup>> readCustomGroups() async {
    final rows = await (_db.select(_db.customGroupsTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final links = await _db.select(_db.customGroupChatsTable).get();
    final chatsByGroup = <int, List<int>>{};
    for (final link in links) {
      (chatsByGroup[link.groupId] ??= <int>[]).add(link.chatId);
    }
    return [for (final r in rows) customGroupFromRow(r, chatIds: chatsByGroup[r.id] ?? const <int>[])];
  }

  @override
  Future<void> close() => _db.close();
}

class _DriftMigrationWriter implements StorageMigrationWriter {
  _DriftMigrationWriter({
    required AppDatabase tempDb,
    required this.tmpDbPath,
    required this.finalDbPath,
  }) : _db = tempDb;

  AppDatabase? _db;
  final String tmpDbPath;
  final String finalDbPath;

  static const int _batchChunkSize = 1000;

  final Map<String, int> _seenMessageGuidToTargetId = <String, int>{};
  final Set<String> _seenAttachmentGuids = <String>{};

  AppDatabase get _openDb {
    final db = _db;
    if (db == null) throw StateError('Drift staging writer is closed');
    return db;
  }

  @override
  Future<void> prepareForBulkWrite() => _openDb.dropFtsTriggers();

  @override
  Future<int> writeFcmData(List<FCMData> rows) async {
    if (rows.isEmpty) return 0;
    // Prefer the newest non-null FCM row (matching FcmRepository singleton semantics).
    FCMData chosen = rows.last;
    for (final candidate in rows.reversed) {
      if (!candidate.isNull) {
        chosen = candidate;
        break;
      }
    }
    final companion = fcmDataToCompanion(chosen, includeId: true);
    await _openDb.into(_openDb.fcmDataTable).insert(companion);
    return 1;
  }

  @override
  Future<int> writeThemes(List<RawThemeMigrationRecord> rows) async {
    if (rows.isEmpty) return 0;
    final seenNames = <String>{};
    final companions = <ThemesTableCompanion>[];
    for (final row in rows) {
      if (!seenNames.add(row.name)) continue;
      companions.add(
        ThemesTableCompanion(
          id: (row.sourceId != null && row.sourceId! > 0) ? Value(row.sourceId!) : const Value.absent(),
          name: Value(row.name),
          gradientBg: Value(row.gradientBg),
          googleFont: Value(row.googleFont.isEmpty ? 'Default' : row.googleFont),
          themeDataJson: Value(row.themeDataJson),
        ),
      );
    }
    await _insertInChunks(_openDb.themesTable, companions);
    return companions.length;
  }

  @override
  Future<Map<int, int>> writeHandles(List<Handle> rows) async {
    if (rows.isEmpty) return const {};
    final keyToTargetId = <String, int>{};
    final idMap = <int, int>{};
    final companions = <HandlesTableCompanion>[];

    for (final h in rows) {
      final sourceId = h.id;
      if (sourceId == null || sourceId <= 0) continue;
      final service = h.service.isEmpty ? 'iMessage' : h.service;
      final uniqueKey = h.uniqueAddressAndService.isEmpty ? '${h.address}/$service' : h.uniqueAddressAndService;
      final existingTargetId = keyToTargetId[uniqueKey];
      if (existingTargetId != null) {
        // Alias skipped duplicate sourceId to the surviving target row so FKs aren't orphaned.
        idMap[sourceId] = existingTargetId;
        continue;
      }

      keyToTargetId[uniqueKey] = sourceId;
      idMap[sourceId] = sourceId;
      companions.add(
        HandlesTableCompanion(
          id: Value(sourceId),
          originalRowid: Value(h.originalROWID),
          uniqueAddressAndService: Value(uniqueKey),
          address: Value(h.address),
          formattedAddress: Value(h.formattedAddress),
          service: Value(service),
          country: Value(h.country),
          defaultEmail: Value(h.defaultEmail),
          defaultPhone: Value(h.defaultPhone),
          color: Value(h.color),
        ),
      );
    }

    await _insertInChunks(_openDb.handlesTable, companions);
    return idMap;
  }

  @override
  Future<({int contacts, int links})> writeContacts(List<ContactV2> rows, Map<int, int> handleIdMap) async {
    if (rows.isEmpty) return (contacts: 0, links: 0);
    final seenNativeIds = <String>{};
    final companions = <ContactsV2TableCompanion>[];
    final linkCompanions = <ContactHandlesTableCompanion>[];
    final seenLinks = <String>{};

    for (final c in rows) {
      if (c.id <= 0) continue;
      if (!seenNativeIds.add(c.nativeContactId)) continue;
      companions.add(contactV2ToCompanion(c, includeId: true));

      for (final sourceHandleId in c.handleIds) {
        final targetHandleId = handleIdMap[sourceHandleId];
        if (targetHandleId != null && seenLinks.add('${c.id}:$targetHandleId')) {
          linkCompanions.add(ContactHandlesTableCompanion.insert(contactId: c.id, handleId: targetHandleId));
        }
      }
    }

    await _insertInChunks(_openDb.contactsV2Table, companions);
    await _insertInChunks(_openDb.contactHandlesTable, linkCompanions);
    return (contacts: companions.length, links: linkCompanions.length);
  }

  @override
  Future<({Map<int, int> chatIdMap, int chats, int links})> writeChats(
    List<ChatMigrationRecord> rows,
    Map<int, int> handleIdMap,
  ) async {
    if (rows.isEmpty) return (chatIdMap: const <int, int>{}, chats: 0, links: 0);
    final guidToTargetId = <String, int>{};
    final chatIdMap = <int, int>{};
    final companions = <ChatsTableCompanion>[];
    final linkCompanions = <ChatHandlesTableCompanion>[];

    for (final record in rows) {
      final chat = record.chat;
      final sourceId = chat.id;
      if (sourceId == null || sourceId <= 0) continue;
      final existingTargetId = guidToTargetId[chat.guid];
      if (existingTargetId != null) {
        chatIdMap[sourceId] = existingTargetId;
        continue;
      }

      guidToTargetId[chat.guid] = sourceId;
      chatIdMap[sourceId] = sourceId;
      // Leave latestMessageId null until messages are inserted to satisfy FK constraints.
      companions.add(
        chatToCompanion(chat, includeId: true).copyWith(latestMessageId: const Value(null)),
      );

      final seenHandleIds = <int>{};
      var sortOrder = 0;
      for (final sourceHandleId in record.orderedHandleSourceIds) {
        final targetHandleId = handleIdMap[sourceHandleId];
        if (targetHandleId != null && seenHandleIds.add(targetHandleId)) {
          linkCompanions.add(
            ChatHandlesTableCompanion.insert(
              chatId: sourceId,
              handleId: targetHandleId,
              sortOrder: Value(sortOrder++),
            ),
          );
        }
      }
    }

    await _insertInChunks(_openDb.chatsTable, companions);
    await _insertInChunks(_openDb.chatHandlesTable, linkCompanions);
    return (chatIdMap: chatIdMap, chats: companions.length, links: linkCompanions.length);
  }

  @override
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  ) async {
    final chunkMap = <int, int>{};
    final companions = <MessagesTableCompanion>[];

    for (final m in rows) {
      final sourceId = m.id;
      if (sourceId == null || sourceId <= 0) continue;
      if (m.guid != null) {
        final existingTargetId = _seenMessageGuidToTargetId[m.guid!];
        if (existingTargetId != null) {
          chunkMap[sourceId] = existingTargetId;
          continue;
        }
        _seenMessageGuidToTargetId[m.guid!] = sourceId;
      }

      final targetChatId = m.chatId == null ? null : chatIdMap[m.chatId!];
      final targetHandleFk = m.handleFk == null ? null : handleIdMap[m.handleFk!];

      chunkMap[sourceId] = sourceId;
      companions.add(
        messageToCompanion(m, includeId: true).copyWith(
          chatId: Value(targetChatId),
          handleFk: Value(targetHandleFk),
          metadataJson: Value(_safeEncodeJsonMap(m.metadata)),
        ),
      );
    }

    if (companions.isNotEmpty) {
      await _openDb.transaction(() async {
        await _openDb.batch((b) {
          b.insertAll(_openDb.messagesTable, companions);
        });
      });
    }
    return chunkMap;
  }

  @override
  Future<int> writeAttachmentChunk(List<Attachment> rows, Map<int, int> messageIdMap) async {
    final companions = <AttachmentsTableCompanion>[];

    for (final a in rows) {
      final sourceId = a.id;
      if (sourceId == null || sourceId <= 0) continue;
      if (a.guid != null && !_seenAttachmentGuids.add(a.guid!)) continue;

      final targetMsgId = a.messageId == null ? null : messageIdMap[a.messageId!];
      companions.add(
        attachmentToCompanion(a, includeId: true).copyWith(
          messageId: Value(targetMsgId),
          metadataJson: Value(_safeEncodeJsonMap(a.metadata)),
          exifJson: Value(_safeEncodeJsonMap(a.exif)),
          stickerPlacementJson: Value(_safeEncodeJsonMap(a.stickerPlacement)),
        ),
      );
    }

    if (companions.isNotEmpty) {
      await _openDb.transaction(() async {
        await _openDb.batch((b) {
          b.insertAll(_openDb.attachmentsTable, companions);
        });
      });
    }
    return companions.length;
  }

  @override
  Future<void> backfillChatLatestMessages(
    Map<int, int> latestMsgSourceIdByChatSourceId,
    Map<int, int> chatIdMap,
    Map<int, int> messageIdMap,
    Map<int, int?> latestMsgDateMsByTargetMsgId,
  ) async {
    final updates = <(int chatId, int msgId, int? msgDateMs)>[];
    for (final entry in latestMsgSourceIdByChatSourceId.entries) {
      final targetChatId = chatIdMap[entry.key];
      final targetMsgId = messageIdMap[entry.value];
      if (targetChatId != null && targetMsgId != null) {
        updates.add((targetChatId, targetMsgId, latestMsgDateMsByTargetMsgId[targetMsgId]));
      }
    }
    if (updates.isEmpty) return;

    for (final chunk in chunkList(updates, chunkSize: _batchChunkSize)) {
      await _openDb.transaction(() async {
        await _openDb.batch((b) {
          for (final (chatId, msgId, msgDateMs) in chunk) {
            b.update(
              _openDb.chatsTable,
              ChatsTableCompanion(
                latestMessageId: Value(msgId),
                latestMessageDate: msgDateMs != null ? Value(msgDateMs) : const Value.absent(),
              ),
              where: (t) => t.id.equals(chatId),
            );
          }
        });
      });
    }
  }

  @override
  Future<({int groups, int links})> writeCustomGroups(List<CustomGroup> rows, Map<int, int> chatIdMap) async {
    if (rows.isEmpty) return (groups: 0, links: 0);
    final seenNames = <String>{};
    final companions = <CustomGroupsTableCompanion>[];
    final linkCompanions = <CustomGroupChatsTableCompanion>[];
    final seenLinks = <String>{};

    for (final g in rows) {
      final sourceId = g.id;
      if (sourceId == null || sourceId <= 0) continue;
      if (!seenNames.add(g.name)) continue;

      companions.add(customGroupToCompanion(g, includeId: true));
      for (final sourceChatId in g.chatIds) {
        final targetChatId = chatIdMap[sourceChatId];
        if (targetChatId != null && seenLinks.add('$sourceId:$targetChatId')) {
          linkCompanions.add(CustomGroupChatsTableCompanion.insert(groupId: sourceId, chatId: targetChatId));
        }
      }
    }

    await _insertInChunks(_openDb.customGroupsTable, companions);
    await _insertInChunks(_openDb.customGroupChatsTable, linkCompanions);
    return (groups: companions.length, links: linkCompanions.length);
  }

  @override
  Future<void> finalizeIndexes() => _openDb.recreateFtsTriggersAndRebuild();

  @override
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts) async {
    for (final entry in expectedCounts.entries) {
      final tableName = entry.key.tableName;
      final row = await _openDb.customSelect('SELECT COUNT(*) AS c FROM $tableName').getSingle();
      final actual = row.read<int>('c');
      if (actual != entry.value) {
        throw StateError('Migration verification mismatch on $tableName: expected ${entry.value}, got $actual');
      }
    }
  }

  @override
  Future<void> commit() async {
    final db = _openDb;
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
    await db.close();
    _db = null;

    await _deleteSidecars(tmpDbPath);

    // Atomically displace any pre-existing final DB (+ its WAL/SHM sidecars) to `.prev`
    // before promoting `tmpDbPath`, so a rename failure can restore the previous DB intact.
    final prevPath = '$finalDbPath.prev';
    await _deleteFileAndSidecars(prevPath);

    final displacedFiles = <(File prev, File orig)>[];
    try {
      for (final suffix in const ['', '-wal', '-shm']) {
        final orig = File('$finalDbPath$suffix');
        if (await orig.exists()) {
          final prev = File('$prevPath$suffix');
          await orig.rename(prev.path);
          displacedFiles.add((prev, orig));
        }
      }

      await File(tmpDbPath).rename(finalDbPath);
    } catch (_) {
      for (final (prev, orig) in displacedFiles) {
        if (await prev.exists() && !await orig.exists()) {
          try {
            await prev.rename(orig.path);
          } catch (_) {}
        }
      }
      rethrow;
    }

    await _deleteFileAndSidecars(prevPath);
  }

  static Future<void> _deleteFileAndSidecars(String basePath) async {
    for (final suffix in const ['', '-wal', '-shm']) {
      final file = File('$basePath$suffix');
      if (await file.exists()) {
        try {
          await file.delete();
        } on PathNotFoundException {
          // Already removed.
        }
      }
    }
  }

  @override
  Future<void> rollback() async {
    if (_db != null) {
      try {
        await _db!.close();
      } catch (_) {}
      _db = null;
    }
    await deleteDriftDatabaseFiles(tmpDbPath);
  }

  Future<void> _insertInChunks<T extends Table, D>(TableInfo<T, D> table, List<Insertable<D>> companions) async {
    for (final chunk in chunkList(companions, chunkSize: _batchChunkSize)) {
      await _openDb.transaction(() async {
        await _openDb.batch((b) {
          b.insertAll(table, chunk);
        });
      });
    }
  }

  static Future<void> _deleteSidecars(String dbPath) async {
    for (final suffix in const ['-wal', '-shm']) {
      final file = File('$dbPath$suffix');
      if (await file.exists()) {
        try {
          await file.delete();
        } on PathNotFoundException {
          // Already removed.
        }
      }
    }
  }

  static String? _safeEncodeJsonMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    try {
      return encodeJsonMap(map);
    } catch (_) {
      return jsonEncode(_sanitizeForJson(map));
    }
  }

  static dynamic _sanitizeForJson(dynamic value) {
    if (value == null || value is bool || value is num || value is String) return value;
    if (value is Map) {
      return <String, dynamic>{for (final e in value.entries) e.key.toString(): _sanitizeForJson(e.value)};
    }
    if (value is Iterable) return [for (final item in value) _sanitizeForJson(item)];
    return value.toString();
  }
}
