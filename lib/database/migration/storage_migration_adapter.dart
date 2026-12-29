import 'dart:async';

import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/storage_engine.dart';

import 'migration_progress.dart';

/// Raw theme payload transferred during migration so malformed theme JSON
/// never breaks or alters persisted theme bytes across engines.
class RawThemeMigrationRecord {
  final int? sourceId;
  final String name;
  final bool gradientBg;
  final String googleFont;
  final String themeDataJson;

  const RawThemeMigrationRecord({
    this.sourceId,
    required this.name,
    required this.gradientBg,
    required this.googleFont,
    required this.themeDataJson,
  });
}

/// Chat record plus ordered participant handle source IDs and optional latest-message source ID.
class ChatMigrationRecord {
  final Chat chat;
  final List<int> orderedHandleSourceIds;
  final int? latestMessageSourceId;

  const ChatMigrationRecord({
    required this.chat,
    required this.orderedHandleSourceIds,
    this.latestMessageSourceId,
  });
}

/// Engine-agnostic streaming reader for exporting persisted data from a storage engine.
///
/// Implement this alongside [StorageMigrationWriter] and [StorageMigrationBackend]
/// to plug any new storage engine into [StorageMigrationPipeline] and automatically
/// gain bidirectional migration to/from every other registered engine.
abstract interface class StorageMigrationReader {
  Future<List<FCMData>> readFcmData();

  Future<List<RawThemeMigrationRecord>> readThemes();

  Future<List<Handle>> readHandles();

  /// Returns contacts with [ContactV2.handleIds] populated with source handle IDs.
  Future<List<ContactV2>> readContacts();

  Future<List<ChatMigrationRecord>> readChats();

  Future<int> countMessages();

  /// Streams messages in bounded chunks ordered by ascending source primary key.
  /// Each message's [Message.id], [Message.chatId], and [Message.handleFk] hold source IDs.
  Stream<List<Message>> streamMessages({int chunkSize = 1000});

  Future<int> countAttachments();

  /// Streams attachments in bounded chunks ordered by ascending source primary key.
  /// Each attachment's [Attachment.id] and [Attachment.messageId] hold source IDs.
  Stream<List<Attachment>> streamAttachments({int chunkSize = 1000});

  /// Returns custom groups with [CustomGroup.chatIds] populated with source chat IDs.
  Future<List<CustomGroup>> readCustomGroups();

  Future<void> close();
}

/// Engine-agnostic streaming writer for importing persisted data into a target storage engine.
///
/// Writers write into an isolated staging location (e.g. `bluebubbles.sqlite.tmp` or
/// `objectbox.tmp`) and only replace the live database on [commit], leaving the previous
/// store intact on [rollback].
abstract interface class StorageMigrationWriter {
  /// Prepares the staging target for bulk throughput (e.g. dropping FTS5 triggers).
  Future<void> prepareForBulkWrite();

  Future<int> writeFcmData(List<FCMData> rows);

  Future<int> writeThemes(List<RawThemeMigrationRecord> rows);

  /// Writes handles and returns `sourceHandleId -> targetHandleId`.
  Future<Map<int, int>> writeHandles(List<Handle> rows);

  /// Writes contacts and their handle links, returning `({int contacts, int links})`.
  Future<({int contacts, int links})> writeContacts(List<ContactV2> rows, Map<int, int> handleIdMap);

  /// Writes chats and ordered participant links, returning ID map + counts.
  Future<({Map<int, int> chatIdMap, int chats, int links})> writeChats(
    List<ChatMigrationRecord> rows,
    Map<int, int> handleIdMap,
  );

  /// Writes a chunk of messages using [chatIdMap] and [handleIdMap], returning
  /// `sourceMessageId -> targetMessageId` for rows actually inserted.
  Future<Map<int, int>> writeMessageChunk(
    List<Message> rows,
    Map<int, int> chatIdMap,
    Map<int, int> handleIdMap,
  );

  /// Writes a chunk of attachments using [messageIdMap], returning count inserted.
  Future<int> writeAttachmentChunk(List<Attachment> rows, Map<int, int> messageIdMap);

  /// Backfills chat `latestMessage` links after all messages have been written.
  Future<void> backfillChatLatestMessages(
    Map<int, int> latestMsgSourceIdByChatSourceId,
    Map<int, int> chatIdMap,
    Map<int, int> messageIdMap,
    Map<int, int?> latestMsgDateMsByTargetMsgId,
  );

  /// Writes custom groups and chat membership links, returning counts.
  Future<({int groups, int links})> writeCustomGroups(List<CustomGroup> rows, Map<int, int> chatIdMap);

  /// Rebuilds secondary/full-text indexes after bulk writes complete.
  Future<void> finalizeIndexes();

  /// Verifies persisted counts against [expectedCounts], throwing [StateError] on mismatch.
  Future<void> verifyCounts(Map<MigrationTable, int> expectedCounts);

  /// Closes the staging target and atomically promotes it to the live store path.
  Future<void> commit();

  /// Closes any open staging handles and removes staging artifacts without touching live data.
  Future<void> rollback();
}

/// Pluggable storage engine backend registered with `StorageMigrationService`.
abstract interface class StorageMigrationBackend {
  DatabaseStorageEngine get engine;

  /// Returns `true` when a non-empty store for [engine] exists under [appDocDirPath].
  Future<bool> exists(String appDocDirPath);

  /// Opens a streaming reader for [engine] under [appDocDirPath].
  Future<StorageMigrationReader> openReader(String appDocDirPath);

  /// Opens a staging writer for [engine] under [appDocDirPath].
  Future<StorageMigrationWriter> openWriter(String appDocDirPath);

  /// Removes any leftover staging artifacts for [engine] under [appDocDirPath].
  ///
  /// Invoked on failure when migration aborts before [openWriter] completes (for
  /// example, if opening the source reader fails while stale staging files exist).
  Future<void> cleanupStaging(String appDocDirPath) async {}

  /// Optional post-commit hook invoked on the **source** backend after a successful
  /// migration away from [engine] (e.g. archiving `objectbox/` -> `objectbox.bak`).
  ///
  /// Failures here are treated as non-fatal by [StorageMigrationPipeline] so a
  /// verified and committed target store is never rolled back.
  Future<void> onMigratedAway(String appDocDirPath) async {}
}

/// Canonical 11-stage streaming migration pipeline shared across all storage engines.
///
/// Orchestrates reading from any [StorageMigrationReader], streaming into any
/// [StorageMigrationWriter] in FK-safe order, remapping/preserving primary keys,
/// finalizing indexes, verifying counts, atomically committing, and rolling back on error.
class StorageMigrationPipeline {
  const StorageMigrationPipeline._();

  static const int defaultChunkSize = 1000;

  static Future<MigrationResult> run({
    required StorageMigrationReader reader,
    required StorageMigrationWriter writer,
    void Function(MigrationProgress)? onProgress,
    Future<void> Function()? onSourceMigratedAway,
    int chunkSize = defaultChunkSize,
  }) async {
    void emit(
      MigrationStage stage,
      String label,
      double overallFraction, {
      int completedItems = 0,
      int totalItems = 0,
    }) {
      onProgress?.call(
        MigrationProgress(
          stage: stage,
          label: label,
          completedItems: completedItems,
          totalItems: totalItems,
          overallFraction: overallFraction.clamp(0.0, 1.0),
        ),
      );
    }

    var readerClosed = false;
    var committed = false;

    try {
      await writer.prepareForBulkWrite();
      final expectedCounts = <MigrationTable, int>{};

      // 1. fcm_data
      emit(MigrationStage.fcmData, 'Migrating push configuration...', 0.05);
      final fcmRows = await reader.readFcmData();
      expectedCounts[MigrationTable.fcmData] = await writer.writeFcmData(fcmRows);

      // 2. themes
      emit(MigrationStage.themes, 'Migrating themes...', 0.08);
      final themeRows = await reader.readThemes();
      expectedCounts[MigrationTable.themes] = await writer.writeThemes(themeRows);

      // 3. handles
      emit(MigrationStage.handles, 'Migrating handles...', 0.12);
      final handleRows = await reader.readHandles();
      final handleIdMap = await writer.writeHandles(handleRows);
      expectedCounts[MigrationTable.handles] = handleIdMap.values.toSet().length;

      // 4. contacts_v2 + contact_handles
      emit(MigrationStage.contacts, 'Migrating contacts...', 0.16);
      final contactRows = await reader.readContacts();
      final contactStats = await writer.writeContacts(contactRows, handleIdMap);
      expectedCounts[MigrationTable.contactsV2] = contactStats.contacts;
      expectedCounts[MigrationTable.contactHandles] = contactStats.links;

      // 5. chats + chat_handles
      emit(MigrationStage.chats, 'Migrating chats...', 0.22);
      final chatRows = await reader.readChats();
      final chatStats = await writer.writeChats(chatRows, handleIdMap);
      expectedCounts[MigrationTable.chats] = chatStats.chats;
      expectedCounts[MigrationTable.chatHandles] = chatStats.links;

      final latestMsgSourceRefs = <int, int>{
        for (final r in chatRows)
          if (r.chat.id != null && r.latestMessageSourceId != null) r.chat.id!: r.latestMessageSourceId!,
      };
      final neededLatestMsgSourceIds = latestMsgSourceRefs.values.toSet();

      // 6. messages (streaming)
      final totalMessages = await reader.countMessages();
      emit(MigrationStage.messages, 'Migrating messages...', 0.25, completedItems: 0, totalItems: totalMessages);
      final messageIdMap = <int, int>{};
      final uniqueTargetMessageIds = <int>{};
      final latestMsgDateMsByTargetMsgId = <int, int?>{};

      await for (final chunk in reader.streamMessages(chunkSize: chunkSize)) {
        if (chunk.isEmpty) continue;
        final chunkMap = await writer.writeMessageChunk(chunk, chatStats.chatIdMap, handleIdMap);
        messageIdMap.addAll(chunkMap);
        uniqueTargetMessageIds.addAll(chunkMap.values);
        for (final msg in chunk) {
          final sourceId = msg.id;
          if (sourceId == null || !neededLatestMsgSourceIds.contains(sourceId)) continue;
          final targetId = chunkMap[sourceId];
          if (targetId != null) {
            latestMsgDateMsByTargetMsgId[targetId] = msg.dateCreated?.millisecondsSinceEpoch;
          }
        }
        final migratedMessages = uniqueTargetMessageIds.length;
        final frac = totalMessages > 0 ? 0.25 + (migratedMessages / totalMessages) * 0.47 : 0.72;
        emit(
          MigrationStage.messages,
          'Migrating messages ($migratedMessages / $totalMessages)...',
          frac,
          completedItems: migratedMessages,
          totalItems: totalMessages,
        );
      }
      expectedCounts[MigrationTable.messages] = uniqueTargetMessageIds.length;

      // 7. attachments (streaming)
      final totalAttachments = await reader.countAttachments();
      emit(
        MigrationStage.attachments,
        'Migrating attachments...',
        0.73,
        completedItems: 0,
        totalItems: totalAttachments,
      );
      var migratedAttachments = 0;

      await for (final chunk in reader.streamAttachments(chunkSize: chunkSize)) {
        if (chunk.isEmpty) continue;
        final inserted = await writer.writeAttachmentChunk(chunk, messageIdMap);
        migratedAttachments += inserted;
        final frac = totalAttachments > 0 ? 0.73 + (migratedAttachments / totalAttachments) * 0.11 : 0.84;
        emit(
          MigrationStage.attachments,
          'Migrating attachments ($migratedAttachments / $totalAttachments)...',
          frac,
          completedItems: migratedAttachments,
          totalItems: totalAttachments,
        );
      }
      expectedCounts[MigrationTable.attachments] = migratedAttachments;

      // 8. Backfill chat latest_message pointers
      emit(MigrationStage.latestMessages, 'Linking latest messages...', 0.86);
      await writer.backfillChatLatestMessages(
        latestMsgSourceRefs,
        chatStats.chatIdMap,
        messageIdMap,
        latestMsgDateMsByTargetMsgId,
      );

      // 9. custom_groups + custom_group_chats
      emit(MigrationStage.customGroups, 'Migrating custom groups...', 0.88);
      final groupRows = await reader.readCustomGroups();
      final groupStats = await writer.writeCustomGroups(groupRows, chatStats.chatIdMap);
      expectedCounts[MigrationTable.customGroups] = groupStats.groups;
      expectedCounts[MigrationTable.customGroupChats] = groupStats.links;

      // 10. Finalize indexes (e.g. FTS5 rebuild)
      emit(MigrationStage.rebuildingSearchIndex, 'Building search index...', 0.91);
      await writer.finalizeIndexes();
      emit(MigrationStage.rebuildingSearchIndex, 'Search index ready', 0.95);

      // 11. Verify counts
      emit(MigrationStage.verifying, 'Verifying migrated records...', 0.96);
      await writer.verifyCounts(expectedCounts);
      emit(MigrationStage.verifying, 'Verification complete', 0.98);

      // 12. Close reader first (releases source handles before target commit/archive), then commit target.
      emit(MigrationStage.finalizing, 'Finalizing database...', 0.99);
      await reader.close();
      readerClosed = true;

      await writer.commit();
      committed = true;

      // Best-effort post-migration cleanup on the source backend (never rolls back committed target).
      if (onSourceMigratedAway != null) {
        try {
          await onSourceMigratedAway();
        } catch (_) {
          // Non-fatal; target database is already verified and promoted.
        }
      }

      emit(MigrationStage.done, 'Migration complete', 1.0);
      return MigrationResult(success: true, migratedCounts: Map<MigrationTable, int>.unmodifiable(expectedCounts));
    } catch (e, st) {
      if (!readerClosed) {
        try {
          await reader.close();
        } catch (_) {}
      }
      if (!committed) {
        try {
          await writer.rollback();
        } catch (_) {}
      }
      emit(MigrationStage.failed, 'Migration failed: $e', 0.0);
      return MigrationResult(success: false, error: e.toString(), stackTrace: st);
    }
  }
}
