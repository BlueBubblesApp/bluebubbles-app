import 'dart:convert';
import 'dart:io';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/custom_group.dart' as obx_io;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../migration_progress.dart';

const String _objectBoxDirName = 'objectbox';
const String _objectBoxBackupDirName = 'objectbox.bak';
const String _objectBoxDataFileName = 'data.mdb';
const int _streamChunkSize = 1000;

/// Returns `true` if a non-empty legacy ObjectBox store (`objectbox/data.mdb`) exists under [appDocDirPath].
Future<bool> hasLegacyObjectBoxStore(String appDocDirPath) async {
  final dataFile = File(p.join(appDocDirPath, _objectBoxDirName, _objectBoxDataFileName));
  if (!await dataFile.exists()) return false;
  try {
    return await dataFile.length() > 0;
  } on FileSystemException {
    return false;
  }
}

/// Returns the total recursive size in bytes of `objectbox.bak` under [appDocDirPath], or `0` if absent.
Future<int> getLegacyObjectBoxBackupSizeBytes(String appDocDirPath) async {
  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (!await backupDir.exists()) return 0;

  var totalBytes = 0;
  try {
    await for (final entity in backupDir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          totalBytes += await entity.length();
        } on FileSystemException {
          // Ignore files that disappear or cannot be stat'd concurrently.
        }
      }
    }
  } on FileSystemException {
    return totalBytes;
  }
  return totalBytes;
}

/// Returns `true` if the archived `objectbox.bak` directory exists under [appDocDirPath].
Future<bool> hasLegacyObjectBoxBackup(String appDocDirPath) async {
  return Directory(p.join(appDocDirPath, _objectBoxBackupDirName)).exists();
}

/// Recursively deletes the archived `objectbox.bak` directory under [appDocDirPath] if present.
Future<void> deleteLegacyObjectBoxBackup(String appDocDirPath) async {
  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (!await backupDir.exists()) return;
  try {
    await backupDir.delete(recursive: true);
  } on PathNotFoundException {
    // Already removed.
  }
}

/// Renames `objectbox/` to `objectbox.bak` under [appDocDirPath].
///
/// If an existing `objectbox.bak` directory is present, deletes it first; if removing the prior
/// backup fails (e.g. file lock), falls back to a timestamped `objectbox.bak.<epochMs>` name.
Future<void> archiveLegacyObjectBoxStore(String appDocDirPath) async {
  final obDir = Directory(p.join(appDocDirPath, _objectBoxDirName));
  if (!await obDir.exists()) return;

  final backupDir = Directory(p.join(appDocDirPath, _objectBoxBackupDirName));
  if (await backupDir.exists()) {
    try {
      await backupDir.delete(recursive: true);
    } on FileSystemException {
      final fallbackPath = p.join(appDocDirPath, '$_objectBoxBackupDirName.${DateTime.now().millisecondsSinceEpoch}');
      await obDir.rename(fallbackPath);
      return;
    }
  }

  await obDir.rename(backupDir.path);
}

/// Runs the full streaming native ObjectBox -> Drift SQLite migration under [appDocDirPath].
///
/// Writes into `bluebubbles.sqlite.tmp`, drops FTS5 triggers for bulk throughput, streams all
/// 8 active entity types (skipping deprecated `ThemeObject` / `ThemeEntry`) and 3 join tables
/// in deterministic FK order while preserving original primary keys, backfills chat latest-message
/// links, rebuilds the FTS5 index, verifies every table's row count, checkpoints WAL, atomically
/// renames `bluebubbles.sqlite.tmp` -> `bluebubbles.sqlite`, and archives `objectbox/` -> `objectbox.bak`.
///
/// On any failure, closes open handles, removes temp SQLite files, leaves `objectbox/` untouched,
/// and returns a failed [MigrationResult].
Future<MigrationResult> runObjectBoxToDriftMigration({
  required String appDocDirPath,
  void Function(MigrationProgress)? onProgress,
}) async {
  var highWaterFraction = 0.0;
  void emit(MigrationStage stage, String label, double overallFraction, {int completedItems = 0, int totalItems = 0}) {
    var clamped = overallFraction.clamp(0.0, 1.0);
    if (stage != MigrationStage.failed) {
      if (clamped < highWaterFraction) {
        clamped = highWaterFraction;
      } else {
        highWaterFraction = clamped;
      }
    }
    onProgress?.call(
      MigrationProgress(
        stage: stage,
        label: label,
        completedItems: completedItems,
        totalItems: totalItems,
        overallFraction: clamped,
      ),
    );
  }

  final obPath = p.join(appDocDirPath, _objectBoxDirName);
  final finalDbPath = p.join(appDocDirPath, driftDbFilename);
  final tmpDbPath = p.join(appDocDirPath, driftDbTempFilename);

  if (!await hasLegacyObjectBoxStore(appDocDirPath)) {
    final msg = 'Legacy ObjectBox store not found at $obPath';
    emit(MigrationStage.failed, msg, 0.0);
    return MigrationResult(success: false, error: msg);
  }

  obx.Store? store;
  AppDatabase? tempDb;
  var renamedToFinal = false;

  try {
    emit(MigrationStage.opening, 'Opening legacy database...', 0.01);

    // Clean up any leftover staging files from a prior interrupted migration.
    await deleteDriftDatabaseFiles(tmpDbPath);

    tempDb = await AppDatabase.open(dbPath: tmpDbPath, enableIsolateSharing: false);
    // Triggers onCreate + PRAGMA foreign_keys = ON and drops FTS5 sync triggers for bulk import.
    await tempDb.dropFtsTriggers();

    store = await _openOrAttachLegacyStore(obPath);
    emit(MigrationStage.opening, 'Opened databases', 0.02);

    final expectedCounts = <String, int>{};

    // 1. fcm_data
    final fcmCount = await _migrateFcmData(store, tempDb, emit);
    expectedCounts['fcm_data'] = fcmCount;

    // 2. themes (ThemeStruct only; deprecated ThemeObject / ThemeEntry are intentionally skipped)
    final themeCount = await _migrateThemes(store, tempDb, emit);
    expectedCounts['themes'] = themeCount;

    // 3. handles
    final migratedHandleIds = await _migrateHandles(store, tempDb, emit);
    expectedCounts['handles'] = migratedHandleIds.length;

    // 4. contacts_v2 + contact_handles
    final contactStats = await _migrateContacts(store, tempDb, migratedHandleIds, emit);
    expectedCounts['contacts_v2'] = contactStats.contactsCount;
    expectedCounts['contact_handles'] = contactStats.linksCount;

    // 5. chats (initially latestMessageId = null) + chat_handles
    final chatStats = await _migrateChats(store, tempDb, migratedHandleIds, emit);
    expectedCounts['chats'] = chatStats.migratedChatIds.length;
    expectedCounts['chat_handles'] = chatStats.linksCount;

    // 6. messages (1,000-row streaming chunks)
    final neededLatestMessageIds = <int>{
      for (final ref in chatStats.latestMessageRefs)
        if (ref.targetMessageId > 0) ref.targetMessageId,
    };
    final messageStats = await _migrateMessages(
      store,
      tempDb,
      chatStats.migratedChatIds,
      migratedHandleIds,
      neededLatestMessageIds,
      emit,
    );
    expectedCounts['messages'] = messageStats.migratedMessageIds.length;

    // 7. attachments (1,000-row streaming chunks)
    final attachmentCount = await _migrateAttachments(store, tempDb, messageStats.migratedMessageIds, emit);
    expectedCounts['attachments'] = attachmentCount;

    // 8. Backfill chats.latest_message_id & chats.latest_message_date
    await _backfillChatLatestMessages(
      tempDb,
      chatStats.latestMessageRefs,
      messageStats.migratedMessageIds,
      messageStats.latestMessageDatesById,
      emit,
    );

    // 9. custom_groups + custom_group_chats
    final groupStats = await _migrateCustomGroups(store, tempDb, chatStats.migratedChatIds, emit);
    expectedCounts['custom_groups'] = groupStats.groupsCount;
    expectedCounts['custom_group_chats'] = groupStats.linksCount;

    // 10. Recreate FTS5 triggers & rebuild search index
    emit(MigrationStage.rebuildingSearchIndex, 'Building message search index...', 0.90);
    await tempDb.recreateFtsTriggersAndRebuild();
    emit(MigrationStage.rebuildingSearchIndex, 'Search index rebuilt', 0.95);

    // 11. Verify migrated row counts for every table
    emit(MigrationStage.verifying, 'Verifying migrated records...', 0.96);
    await _verifyRowCounts(tempDb, expectedCounts);
    emit(MigrationStage.verifying, 'Verification complete', 0.98);

    // 12. Checkpoint WAL, close both DBs, atomically swap temp -> final, archive ObjectBox
    emit(MigrationStage.finalizing, 'Finalizing database...', 0.99);
    await tempDb.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
    await tempDb.close();
    tempDb = null;

    store.close();
    store = null;

    // Remove staging WAL/SHM sidecars and any stale final sidecars before atomic rename.
    await _deleteSidecars(tmpDbPath);
    await _deleteSidecars(finalDbPath);

    await File(tmpDbPath).rename(finalDbPath);
    renamedToFinal = true;

    await archiveLegacyObjectBoxStore(appDocDirPath);

    emit(MigrationStage.done, 'Migration complete', 1.0);
    return MigrationResult(success: true, migratedCounts: Map<String, int>.unmodifiable(expectedCounts));
  } catch (e, st) {
    if (tempDb != null) {
      try {
        await tempDb.close();
      } catch (_) {}
    }
    if (store != null) {
      try {
        store.close();
      } catch (_) {}
    }

    await deleteDriftDatabaseFiles(tmpDbPath);
    if (renamedToFinal) {
      await deleteDriftDatabaseFiles(finalDbPath);
    }

    emit(MigrationStage.failed, 'Migration failed: $e', 0.0);
    return MigrationResult(success: false, error: e.toString(), stackTrace: st);
  }
}

typedef _ProgressEmitter =
    void Function(MigrationStage stage, String label, double overallFraction, {int completedItems, int totalItems});

Future<obx.Store> _openOrAttachLegacyStore(String obPath) async {
  final isOpen = obx.Store.isOpen(obPath);
  if (isOpen) {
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

Future<int> _migrateFcmData(obx.Store store, AppDatabase db, _ProgressEmitter emit) async {
  final rows = store.box<obx_io.FCMData>().getAll();
  final total = rows.length;
  emit(MigrationStage.fcmData, 'Migrating push notification config...', 0.02, completedItems: 0, totalItems: total);

  if (rows.isNotEmpty) {
    final companions = [
      for (final fcm in rows)
        FcmDataTableCompanion(
          id: (fcm.id != null && fcm.id! > 0) ? Value(fcm.id!) : const Value.absent(),
          projectId: Value(fcm.projectID),
          storageBucket: Value(fcm.storageBucket),
          apiKey: Value(fcm.apiKey),
          firebaseUrl: Value(fcm.firebaseURL),
          clientId: Value(fcm.clientID),
          applicationId: Value(fcm.applicationID),
        ),
    ];
    await _insertInChunks(db, db.fcmDataTable, companions);
  }

  emit(MigrationStage.fcmData, 'Migrated push notification config', 0.04, completedItems: total, totalItems: total);
  return total;
}

Future<int> _migrateThemes(obx.Store store, AppDatabase db, _ProgressEmitter emit) async {
  // Only migrate active ThemeStruct rows; deprecated ThemeObject & ThemeEntry are skipped.
  final rows = store.box<obx_io.ThemeStruct>().getAll();
  final total = rows.length;
  emit(MigrationStage.themes, 'Migrating themes...', 0.04, completedItems: 0, totalItems: total);

  if (rows.isNotEmpty) {
    final companions = [
      for (final theme in rows)
        ThemesTableCompanion(
          id: (theme.id != null && theme.id! > 0) ? Value(theme.id!) : const Value.absent(),
          name: Value(theme.name),
          gradientBg: Value(theme.gradientBg),
          googleFont: Value(theme.googleFont),
          themeDataJson: Value(theme.dbThemeData),
        ),
    ];
    await _insertInChunks(db, db.themesTable, companions);
  }

  emit(MigrationStage.themes, 'Migrated themes', 0.06, completedItems: total, totalItems: total);
  return total;
}

Future<Set<int>> _migrateHandles(obx.Store store, AppDatabase db, _ProgressEmitter emit) async {
  final handleBox = store.box<obx_io.Handle>();
  final ids = _queryAllIdsOrdered(handleBox, obx.Handle_.id);
  final total = ids.length;
  final migratedIds = <int>{};

  emit(MigrationStage.handles, 'Migrating handles...', 0.06, completedItems: 0, totalItems: total);

  var processed = 0;
  for (final idChunk in _chunkIds(ids, _streamChunkSize)) {
    final handles = handleBox.getMany(idChunk).whereType<obx_io.Handle>().toList();
    final companions = <HandlesTableCompanion>[];
    for (final h in handles) {
      if (h.id == null || h.id! <= 0) continue;
      final service = h.service.isEmpty ? 'iMessage' : h.service;
      final uniqueKey = h.uniqueAddressAndService.isEmpty ? '${h.address}/$service' : h.uniqueAddressAndService;
      companions.add(
        HandlesTableCompanion(
          id: Value(h.id!),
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
      migratedIds.add(h.id!);
    }

    if (companions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          batch.insertAll(db.handlesTable, companions);
        });
      });
    }

    processed += idChunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.10 : 0.06 + (0.04 * (processed / total));
    emit(MigrationStage.handles, 'Migrating handles...', fraction, completedItems: processed, totalItems: total);
  }

  if (total == 0) {
    emit(MigrationStage.handles, 'Migrated handles', 0.10, completedItems: 0, totalItems: 0);
  }
  return migratedIds;
}

Future<({int contactsCount, int linksCount})> _migrateContacts(
  obx.Store store,
  AppDatabase db,
  Set<int> migratedHandleIds,
  _ProgressEmitter emit,
) async {
  final contactBox = store.box<obx_io.ContactV2>();
  final ids = _queryAllIdsOrdered(contactBox, obx.ContactV2_.id);
  final total = ids.length;
  var migratedContacts = 0;
  var migratedLinks = 0;

  emit(MigrationStage.contacts, 'Migrating contacts...', 0.10, completedItems: 0, totalItems: total);

  var processed = 0;
  for (final idChunk in _chunkIds(ids, _streamChunkSize)) {
    final contacts = contactBox.getMany(idChunk).whereType<obx_io.ContactV2>().toList();
    final contactCompanions = <ContactsV2TableCompanion>[];
    final linkCompanions = <ContactHandlesTableCompanion>[];

    for (final c in contacts) {
      if (c.id <= 0) continue;
      contactCompanions.add(
        ContactsV2TableCompanion(
          id: Value(c.id),
          nativeContactId: Value(c.nativeContactId),
          displayName: Value(c.displayName),
          avatarPath: Value(c.avatarPath),
          addressesJson: Value(encodeStringList(c.addresses)),
          isNative: Value(c.isNative),
          nickname: Value(c.nickname),
          firstName: Value(c.firstName),
          lastName: Value(c.lastName),
          middleName: Value(c.middleName),
          namePrefix: Value(c.namePrefix),
          nameSuffix: Value(c.nameSuffix),
          company: Value(c.company),
          phoneNumbersJson: Value(c.dbPhoneNumbers),
          emailAddressesJson: Value(c.dbEmailAddresses),
        ),
      );
      migratedContacts++;

      final seenHandles = <int>{};
      for (final h in c.handles) {
        final handleId = h.id;
        if (handleId != null && migratedHandleIds.contains(handleId) && seenHandles.add(handleId)) {
          linkCompanions.add(ContactHandlesTableCompanion.insert(contactId: c.id, handleId: handleId));
          migratedLinks++;
        }
      }
    }

    if (contactCompanions.isNotEmpty || linkCompanions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          if (contactCompanions.isNotEmpty) {
            batch.insertAll(db.contactsV2Table, contactCompanions);
          }
          if (linkCompanions.isNotEmpty) {
            batch.insertAll(db.contactHandlesTable, linkCompanions, mode: InsertMode.insertOrIgnore);
          }
        });
      });
    }

    processed += idChunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.15 : 0.10 + (0.05 * (processed / total));
    emit(MigrationStage.contacts, 'Migrating contacts...', fraction, completedItems: processed, totalItems: total);
  }

  if (total == 0) {
    emit(MigrationStage.contacts, 'Migrated contacts', 0.15, completedItems: 0, totalItems: 0);
  }
  return (contactsCount: migratedContacts, linksCount: migratedLinks);
}

class _ChatLatestMessageRef {
  final int chatId;
  final int targetMessageId;
  final int? latestMessageDateMs;

  const _ChatLatestMessageRef({required this.chatId, required this.targetMessageId, required this.latestMessageDateMs});
}

Future<({Set<int> migratedChatIds, int linksCount, List<_ChatLatestMessageRef> latestMessageRefs})> _migrateChats(
  obx.Store store,
  AppDatabase db,
  Set<int> migratedHandleIds,
  _ProgressEmitter emit,
) async {
  final chatBox = store.box<obx_io.Chat>();
  final ids = _queryAllIdsOrdered(chatBox, obx.Chat_.id);
  final total = ids.length;
  final migratedChatIds = <int>{};
  final latestMessageRefs = <_ChatLatestMessageRef>[];
  var migratedLinks = 0;

  emit(MigrationStage.chats, 'Migrating chats...', 0.15, completedItems: 0, totalItems: total);

  var processed = 0;
  for (final idChunk in _chunkIds(ids, _streamChunkSize)) {
    final chats = chatBox.getMany(idChunk).whereType<obx_io.Chat>().toList();
    final chatCompanions = <ChatsTableCompanion>[];
    final linkCompanions = <ChatHandlesTableCompanion>[];

    for (final chat in chats) {
      final chatId = chat.id;
      if (chatId == null || chatId <= 0) continue;

      final latestDateMs = dateTimeToEpochMillis(chat.dbOnlyLatestMessageDate);
      chatCompanions.add(
        ChatsTableCompanion(
          id: Value(chatId),
          guid: Value(chat.guid),
          chatIdentifier: Value(chat.chatIdentifier),
          displayName: Value(chat.displayName),
          style: Value(chat.style),
          isArchived: Value(chat.isArchived ?? false),
          isPinned: Value(chat.isPinned ?? false),
          pinIndex: Value(chat.pinIndex),
          hasUnreadMessage: Value(chat.hasUnreadMessage ?? false),
          muteType: Value(chat.muteType),
          muteArgs: Value(chat.muteArgs),
          autoSendReadReceipts: Value(chat.autoSendReadReceipts),
          autoSendTypingIndicators: Value(chat.autoSendTypingIndicators),
          textFieldText: Value(chat.textFieldText),
          textFieldRuns: Value(chat.textFieldRuns),
          textFieldAttachmentsJson: Value(encodeStringList(chat.textFieldAttachments)),
          // Initially null to satisfy FK constraint before messages are inserted.
          latestMessageId: const Value(null),
          latestMessageDate: Value(latestDateMs),
          dateDeleted: Value(dateTimeToEpochMillis(chat.dateDeleted)),
          lockChatName: Value(chat.lockChatName),
          lockChatIcon: Value(chat.lockChatIcon),
          lastReadMessageGuid: Value(chat.lastReadMessageGuid),
          customThemeLight: Value(chat.customThemeLight),
          customThemeDark: Value(chat.customThemeDark),
          customAvatarPath: Value(chat.customAvatarPath),
          customBackgroundPath: Value(chat.customBackgroundPath),
          wallpaperType: Value(chat.wallpaperType),
          dynamicWallpaperId: Value(chat.dynamicWallpaperId),
          dynamicWallpaperConfig: Value(chat.dynamicWallpaperConfig),
          knownGroupPhotoGuid: Value(chat.knownGroupPhotoGuid),
        ),
      );
      migratedChatIds.add(chatId);

      final latestTargetId = chat.dbLatestMessage.targetId;
      if (latestTargetId > 0) {
        latestMessageRefs.add(
          _ChatLatestMessageRef(chatId: chatId, targetMessageId: latestTargetId, latestMessageDateMs: latestDateMs),
        );
      }

      // Preserve participant sort order 0..n-1, skipping dangling or duplicate handle references.
      var sortOrder = 0;
      final seenHandles = <int>{};
      for (final h in chat.handles) {
        final handleId = h.id;
        if (handleId != null && migratedHandleIds.contains(handleId) && seenHandles.add(handleId)) {
          linkCompanions.add(
            ChatHandlesTableCompanion.insert(chatId: chatId, handleId: handleId, sortOrder: Value(sortOrder++)),
          );
          migratedLinks++;
        }
      }
    }

    if (chatCompanions.isNotEmpty || linkCompanions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          if (chatCompanions.isNotEmpty) {
            batch.insertAll(db.chatsTable, chatCompanions);
          }
          if (linkCompanions.isNotEmpty) {
            batch.insertAll(db.chatHandlesTable, linkCompanions, mode: InsertMode.insertOrIgnore);
          }
        });
      });
    }

    processed += idChunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.22 : 0.15 + (0.07 * (processed / total));
    emit(MigrationStage.chats, 'Migrating chats...', fraction, completedItems: processed, totalItems: total);
  }

  if (total == 0) {
    emit(MigrationStage.chats, 'Migrated chats', 0.22, completedItems: 0, totalItems: 0);
  }
  return (migratedChatIds: migratedChatIds, linksCount: migratedLinks, latestMessageRefs: latestMessageRefs);
}

Future<({Set<int> migratedMessageIds, Map<int, int?> latestMessageDatesById})> _migrateMessages(
  obx.Store store,
  AppDatabase db,
  Set<int> migratedChatIds,
  Set<int> migratedHandleIds,
  Set<int> neededLatestMessageIds,
  _ProgressEmitter emit,
) async {
  final messageBox = store.box<obx_io.Message>();
  final ids = _queryAllIdsOrdered(messageBox, obx.Message_.id);
  final total = ids.length;
  final migratedMessageIds = <int>{};
  final latestMessageDatesById = <int, int?>{};

  emit(MigrationStage.messages, 'Migrating messages...', 0.22, completedItems: 0, totalItems: total);

  var processed = 0;
  for (final idChunk in _chunkIds(ids, _streamChunkSize)) {
    final messages = messageBox.getMany(idChunk).whereType<obx_io.Message>().toList();
    final companions = <MessagesTableCompanion>[];

    for (final m in messages) {
      final msgId = m.id;
      if (msgId == null || msgId <= 0) continue;

      final rawChatId = m.chat.targetId;
      final validChatId = (rawChatId > 0 && migratedChatIds.contains(rawChatId)) ? rawChatId : null;

      final rawHandleId = m.handleRelation.targetId;
      final validHandleFk = (rawHandleId > 0 && migratedHandleIds.contains(rawHandleId)) ? rawHandleId : null;

      final dateCreatedMs = dateTimeToEpochMillis(m.dateCreated);

      companions.add(
        MessagesTableCompanion(
          id: Value(msgId),
          originalRowid: Value(m.originalROWID),
          guid: Value(m.guid),
          chatId: Value(validChatId),
          handleId: Value(m.handleId),
          handleFk: Value(validHandleFk),
          otherHandle: Value(m.otherHandle),
          messageText: Value(m.text),
          subject: Value(m.subject),
          country: Value(m.country),
          dateCreated: Value(dateCreatedMs),
          dateRead: Value(dateTimeToEpochMillis(m.dateRead)),
          dateDelivered: Value(dateTimeToEpochMillis(m.dateDelivered)),
          isDelivered: Value(m.isDelivered),
          isFromMe: Value(m.isFromMe ?? false),
          hasDdResults: Value(m.hasDdResults ?? false),
          datePlayed: Value(dateTimeToEpochMillis(m.datePlayed)),
          hasEffectPlayed: Value(m.hasEffectPlayed),
          itemType: Value(m.itemType),
          groupTitle: Value(m.groupTitle),
          groupActionType: Value(m.groupActionType),
          balloonBundleId: Value(m.balloonBundleId),
          associatedMessageGuid: Value(m.associatedMessageGuid),
          associatedMessagePart: Value(m.associatedMessagePart),
          associatedMessageType: Value(m.associatedMessageType),
          associatedMessageEmoji: Value(m.associatedMessageEmoji),
          expressiveSendStyleId: Value(m.expressiveSendStyleId),
          scheduleType: Value(m.scheduleType),
          scheduleState: Value(m.scheduleState),
          hasAttachments: Value(m.hasAttachments),
          hasReactions: Value(m.hasReactions),
          dateDeleted: Value(dateTimeToEpochMillis(m.dateDeleted)),
          threadOriginatorGuid: Value(m.threadOriginatorGuid),
          threadOriginatorPart: Value(m.threadOriginatorPart),
          bigEmoji: Value(m.bigEmoji),
          hasApplePayloadData: Value(m.hasApplePayloadData),
          dateEdited: Value(dateTimeToEpochMillis(m.dateEdited)),
          wasDeliveredQuietly: Value(m.wasDeliveredQuietly),
          didNotifyRecipient: Value(m.didNotifyRecipient),
          isBookmarked: Value(m.isBookmarked),
          error: Value(m.error),
          errorMessage: Value(m.errorMessage),
          attributedBodyJson: Value(encodeAttributedBodies(m.attributedBody)),
          messageSummaryInfoJson: Value(encodeMessageSummaryInfos(m.messageSummaryInfo)),
          payloadDataJson: Value(encodePayloadData(m.payloadData)),
          metadataJson: Value(_safeEncodeJsonMap(m.metadata)),
        ),
      );

      migratedMessageIds.add(msgId);
      if (neededLatestMessageIds.contains(msgId)) {
        latestMessageDatesById[msgId] = dateCreatedMs;
      }
    }

    if (companions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          batch.insertAll(db.messagesTable, companions);
        });
      });
    }

    processed += idChunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.67 : 0.22 + (0.45 * (processed / total));
    emit(MigrationStage.messages, 'Migrating messages...', fraction, completedItems: processed, totalItems: total);
  }

  if (total == 0) {
    emit(MigrationStage.messages, 'Migrated messages', 0.67, completedItems: 0, totalItems: 0);
  }
  return (migratedMessageIds: migratedMessageIds, latestMessageDatesById: latestMessageDatesById);
}

Future<int> _migrateAttachments(
  obx.Store store,
  AppDatabase db,
  Set<int> migratedMessageIds,
  _ProgressEmitter emit,
) async {
  final attachmentBox = store.box<obx_io.Attachment>();
  final ids = _queryAllIdsOrdered(attachmentBox, obx.Attachment_.id);
  final total = ids.length;
  var migratedCount = 0;

  emit(MigrationStage.attachments, 'Migrating attachments...', 0.67, completedItems: 0, totalItems: total);

  var processed = 0;
  for (final idChunk in _chunkIds(ids, _streamChunkSize)) {
    final attachments = attachmentBox.getMany(idChunk).whereType<obx_io.Attachment>().toList();
    final companions = <AttachmentsTableCompanion>[];

    for (final a in attachments) {
      final attId = a.id;
      if (attId == null || attId <= 0) continue;

      final rawMsgId = a.message.targetId;
      final validMsgId = (rawMsgId > 0 && migratedMessageIds.contains(rawMsgId)) ? rawMsgId : null;

      companions.add(
        AttachmentsTableCompanion(
          id: Value(attId),
          originalRowid: Value(a.originalROWID),
          guid: Value(a.guid),
          messageId: Value(validMsgId),
          uti: Value(a.uti),
          mimeType: Value(a.mimeType),
          isOutgoing: Value(a.isOutgoing),
          transferName: Value(a.transferName),
          totalBytes: Value(a.totalBytes),
          height: Value(a.height),
          width: Value(a.width),
          webUrl: Value(a.webUrl),
          hasLivePhoto: Value(a.hasLivePhoto),
          isDownloaded: Value(a.isDownloaded),
          metadataJson: Value(_safeEncodeJsonMap(a.metadata)),
          exifJson: Value(_safeEncodeJsonMap(a.exif)),
          stickerPlacementJson: Value(_safeEncodeJsonMap(a.stickerPlacement)),
        ),
      );
      migratedCount++;
    }

    if (companions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          batch.insertAll(db.attachmentsTable, companions);
        });
      });
    }

    processed += idChunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.82 : 0.67 + (0.15 * (processed / total));
    emit(
      MigrationStage.attachments,
      'Migrating attachments...',
      fraction,
      completedItems: processed,
      totalItems: total,
    );
  }

  if (total == 0) {
    emit(MigrationStage.attachments, 'Migrated attachments', 0.82, completedItems: 0, totalItems: 0);
  }
  return migratedCount;
}

Future<void> _backfillChatLatestMessages(
  AppDatabase db,
  List<_ChatLatestMessageRef> latestMessageRefs,
  Set<int> migratedMessageIds,
  Map<int, int?> latestMessageDatesById,
  _ProgressEmitter emit,
) async {
  final validRefs = <_ChatLatestMessageRef>[
    for (final ref in latestMessageRefs)
      if (migratedMessageIds.contains(ref.targetMessageId)) ref,
  ];
  final total = validRefs.length;

  emit(MigrationStage.latestMessages, 'Linking latest messages...', 0.82, completedItems: 0, totalItems: total);

  var processed = 0;
  for (var i = 0; i < validRefs.length; i += _streamChunkSize) {
    final end = (i + _streamChunkSize < validRefs.length) ? i + _streamChunkSize : validRefs.length;
    final chunk = validRefs.sublist(i, end);

    await db.transaction(() async {
      await db.batch((batch) {
        for (final ref in chunk) {
          final effectiveDateMs = ref.latestMessageDateMs ?? latestMessageDatesById[ref.targetMessageId];
          batch.update(
            db.chatsTable,
            ChatsTableCompanion(latestMessageId: Value(ref.targetMessageId), latestMessageDate: Value(effectiveDateMs)),
            where: (t) => t.id.equals(ref.chatId),
          );
        }
      });
    });

    processed += chunk.length;
    final fraction = (total == 0 || processed >= total) ? 0.86 : 0.82 + (0.04 * (processed / total));
    emit(
      MigrationStage.latestMessages,
      'Linking latest messages...',
      fraction,
      completedItems: processed,
      totalItems: total,
    );
  }

  if (total == 0) {
    emit(MigrationStage.latestMessages, 'Linked latest messages', 0.86, completedItems: 0, totalItems: 0);
  }
}

Future<({int groupsCount, int linksCount})> _migrateCustomGroups(
  obx.Store store,
  AppDatabase db,
  Set<int> migratedChatIds,
  _ProgressEmitter emit,
) async {
  final groupBox = store.box<obx_io.CustomGroup>();
  final groups = groupBox.getAll();
  final total = groups.length;
  var migratedGroups = 0;
  var migratedLinks = 0;

  emit(MigrationStage.customGroups, 'Migrating custom groups...', 0.86, completedItems: 0, totalItems: total);

  if (groups.isNotEmpty) {
    final groupCompanions = <CustomGroupsTableCompanion>[];
    final linkCompanions = <CustomGroupChatsTableCompanion>[];

    for (final g in groups) {
      final groupId = g.id;
      if (groupId == null || groupId <= 0) continue;

      groupCompanions.add(
        CustomGroupsTableCompanion(
          id: Value(groupId),
          name: Value(g.name),
          sortOrder: Value(g.sortOrder),
          showUnreadBadge: Value(g.showUnreadBadge),
        ),
      );
      migratedGroups++;

      final seenChats = <int>{};
      for (final chat in g.chats) {
        final chatId = chat.id;
        if (chatId != null && migratedChatIds.contains(chatId) && seenChats.add(chatId)) {
          linkCompanions.add(CustomGroupChatsTableCompanion.insert(groupId: groupId, chatId: chatId));
          migratedLinks++;
        }
      }
    }

    if (groupCompanions.isNotEmpty || linkCompanions.isNotEmpty) {
      await db.transaction(() async {
        await db.batch((batch) {
          if (groupCompanions.isNotEmpty) {
            batch.insertAll(db.customGroupsTable, groupCompanions);
          }
          if (linkCompanions.isNotEmpty) {
            batch.insertAll(db.customGroupChatsTable, linkCompanions, mode: InsertMode.insertOrIgnore);
          }
        });
      });
    }
  }

  emit(MigrationStage.customGroups, 'Migrated custom groups', 0.89, completedItems: total, totalItems: total);
  return (groupsCount: migratedGroups, linksCount: migratedLinks);
}

Future<void> _verifyRowCounts(AppDatabase db, Map<String, int> expectedCounts) async {
  for (final entry in expectedCounts.entries) {
    final tableName = entry.key;
    final expected = entry.value;
    final row = await db.customSelect('SELECT COUNT(*) AS c FROM $tableName').getSingle();
    final actual = row.read<int>('c');
    if (actual != expected) {
      throw StateError('Migration verification failed for table "$tableName": expected $expected rows, found $actual');
    }
  }
}

List<int> _queryAllIdsOrdered<T>(obx.Box<T> box, obx.QueryProperty<T, dynamic> idProperty) {
  final query = (box.query()..order(idProperty)).build();
  try {
    return query.findIds();
  } finally {
    query.close();
  }
}

Iterable<List<int>> _chunkIds(List<int> ids, int chunkSize) sync* {
  for (var i = 0; i < ids.length; i += chunkSize) {
    final end = (i + chunkSize < ids.length) ? i + chunkSize : ids.length;
    yield ids.sublist(i, end);
  }
}

Future<void> _insertInChunks<T extends Table, D>(
  AppDatabase db,
  TableInfo<T, D> table,
  List<Insertable<D>> companions,
) async {
  for (var i = 0; i < companions.length; i += _streamChunkSize) {
    final end = (i + _streamChunkSize < companions.length) ? i + _streamChunkSize : companions.length;
    final chunk = companions.sublist(i, end);
    await db.transaction(() async {
      await db.batch((batch) {
        batch.insertAll(table, chunk);
      });
    });
  }
}

Future<void> _deleteSidecars(String dbPath) async {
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

String? _safeEncodeJsonMap(Map<String, dynamic>? map) {
  if (map == null) return null;
  try {
    return encodeJsonMap(map);
  } catch (_) {
    return jsonEncode(_sanitizeForJson(map));
  }
}

dynamic _sanitizeForJson(dynamic value) {
  if (value == null || value is bool || value is num || value is String) {
    return value;
  }
  if (value is Map) {
    return <String, dynamic>{for (final entry in value.entries) entry.key.toString(): _sanitizeForJson(entry.value)};
  }
  if (value is Iterable) {
    return [for (final item in value) _sanitizeForJson(item)];
  }
  return value.toString();
}
