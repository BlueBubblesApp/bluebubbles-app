import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/drift/fts/messages_fts.dart';
import 'package:bluebubbles/database/drift/tables/attachments_table.dart';
import 'package:bluebubbles/database/drift/tables/chats_table.dart';
import 'package:bluebubbles/database/drift/tables/contacts_v2_table.dart';
import 'package:bluebubbles/database/drift/tables/custom_groups_table.dart';
import 'package:bluebubbles/database/drift/tables/fcm_data_table.dart';
import 'package:bluebubbles/database/drift/tables/handles_table.dart';
import 'package:bluebubbles/database/drift/tables/junction_tables.dart';
import 'package:bluebubbles/database/drift/tables/messages_table.dart';
import 'package:bluebubbles/database/drift/tables/themes_table.dart';
import 'package:drift/drift.dart';

export 'connection/drift_connection_info.dart' show DriftConnectionMode;

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    ChatsTable,
    HandlesTable,
    MessagesTable,
    AttachmentsTable,
    ContactsV2Table,
    CustomGroupsTable,
    ThemesTable,
    FcmDataTable,
    ChatHandlesTable,
    ContactHandlesTable,
    CustomGroupChatsTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {this.connectionInfo});

  /// Metadata about the active connection (backend description, isolate connect port, missing web features).
  final DriftConnectionResult? connectionInfo;

  /// Creates an in-memory SQLite database for tests and benchmarks.
  factory AppDatabase.inMemory({bool logStatements = false}) {
    final conn = openInMemoryDriftConnection(logStatements: logStatements);
    return AppDatabase(conn.executor, connectionInfo: conn);
  }

  /// Opens the platform-appropriate persistent Drift database (native SQLite WAL or Web WASM OPFS/IndexedDB).
  static Future<AppDatabase> open({
    required String dbPath,
    DriftConnectionMode mode = DriftConnectionMode.sharedIsolate,
    bool logStatements = false,
  }) async {
    final conn = await openDriftConnection(
      dbPath: dbPath,
      mode: mode,
      logStatements: logStatements,
    );
    return AppDatabase(conn.executor, connectionInfo: conn);
  }

  /// Attaches a secondary isolate (`GlobalIsolate` / `IncrementalSyncIsolate`) to the main `DriftIsolate`.
  static Future<AppDatabase> attach(Object connectPort) async {
    final conn = await attachToDriftIsolate(connectPort);
    return AppDatabase(conn.executor, connectionInfo: conn);
  }

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          for (final sql in createMessagingIndexesSql) {
            await customStatement(sql);
          }
          for (final sql in createPeopleAndJunctionIndexesSql) {
            await customStatement(sql);
          }
          for (final sql in createMessagesFtsSql) {
            await customStatement(sql);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          if (!details.wasCreated) {
            // Ensure newly added indexes exist on pre-existing Drift databases.
            for (final sql in createMessagingIndexesSql) {
              await customStatement(sql);
            }
          }
        },
      );

  /// Drops FTS5 sync triggers prior to massive bulk imports (e.g. ObjectBox -> Drift migration)
  /// so rows can be inserted at maximum throughput before a single [recreateFtsTriggersAndRebuild].
  Future<void> dropFtsTriggers() async {
    for (final sql in dropMessagesFtsTriggersSql) {
      await customStatement(sql);
    }
  }

  /// Recreates FTS5 sync triggers and performs a single-pass FTS5 index rebuild over `messages`.
  Future<void> recreateFtsTriggersAndRebuild() async {
    for (final sql in createMessagesFtsTriggersSql) {
      await customStatement(sql);
    }
    await customStatement(rebuildMessagesFtsSql);
  }

  /// Wipes every table including themes and FCM data (full app reset).
  Future<void> resetAll() async {
    await transaction(() async {
      await _deleteMessagingTablesInTx();
      await delete(themesTable).go();
      await delete(fcmDataTable).go();
    });
  }

  /// Wipes messaging-scoped data while preserving themes and FCM configuration.
  Future<void> resetMessagingData() async {
    await transaction(() async {
      await _deleteMessagingTablesInTx();
    });
  }

  Future<void> _deleteMessagingTablesInTx() async {
    // Clear circular FK before deleting messages so SQLite does not perform
    // per-row ON DELETE SET NULL updates on chats, and drop FTS5 triggers so
    // bulk deletion does not fire per-row FTS5 delete triggers.
    await update(chatsTable).write(const ChatsTableCompanion(latestMessageId: Value(null)));
    await dropFtsTriggers();
    await delete(customGroupChatsTable).go();
    await delete(customGroupsTable).go();
    await delete(contactHandlesTable).go();
    await delete(chatHandlesTable).go();
    await delete(attachmentsTable).go();
    await delete(messagesTable).go();
    await delete(chatsTable).go();
    await delete(contactsV2Table).go();
    await delete(handlesTable).go();
    await customStatement(deleteAllMessagesFtsSql);
    for (final sql in createMessagesFtsTriggersSql) {
      await customStatement(sql);
    }
  }
}
