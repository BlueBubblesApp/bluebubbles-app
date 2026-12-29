import 'dart:convert';
import 'dart:io';

import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/connection/connection.dart';
import 'package:bluebubbles/database/entities/attachment_entity.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/custom_group.dart' as obx_io;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/database/migration/backends/objectbox_migration_backend_io.dart';
import 'package:bluebubbles/database/migration/storage_migration_runner_io.dart';
import 'package:bluebubbles/database/migration/storage_migration_service.dart';
import 'package:bluebubbles/database/repositories/drift/drift_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_chat_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_contact_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_fcm_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_handle_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_message_repository.dart';
import 'package:bluebubbles/database/repositories/drift/drift_theme_repository.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:bluebubbles/services/backend/settings/desktop_shared_preferences_store_native.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // ── 1. DesktopSharedPreferencesStore ────────────────────────────────────────
  group('DesktopSharedPreferencesStore', () {
    const options = SharedPreferencesOptions();

    late Directory tempDir;
    late SharedPreferencesStorePlatform previousLegacyInstance;
    late SharedPreferencesAsyncPlatform? previousAsyncInstance;

    File prefsFile() => File(p.join(tempDir.path, 'shared_preferences.json'));
    File backupFile() => File(p.join(tempDir.path, 'shared_preferences.json.bak'));
    File tmpFile() => File(p.join(tempDir.path, 'shared_preferences.json.tmp'));
    File lockFile() => File(p.join(tempDir.path, 'shared_preferences.json.lock'));

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_desktop_prefs_test_');
      previousLegacyInstance = SharedPreferencesStorePlatform.instance;
      previousAsyncInstance = SharedPreferencesAsyncPlatform.instance;

      await GetIt.I.reset();
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);

      await DesktopSharedPreferencesStore.register();
    });

    tearDown(() async {
      SharedPreferencesStorePlatform.instance = previousLegacyInstance;
      SharedPreferencesAsyncPlatform.instance = previousAsyncInstance ?? InMemorySharedPreferencesAsync.empty();
      await GetIt.I.reset();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists all typed values across reload/re-instantiation with clean atomic writes', () async {
      final asyncStore = SharedPreferencesAsyncPlatform.instance!;
      await asyncStore.setString('str', 'hello world', options);
      await asyncStore.setBool('flag_t', true, options);
      await asyncStore.setBool('flag_f', false, options);
      await asyncStore.setDouble('pi', 3.14159, options);
      await asyncStore.setDouble('whole_d', 5.0, options);
      await asyncStore.setInt('count', 42, options);
      await asyncStore.setStringList('tags', ['alpha', 'beta', 'gamma'], options);

      // Atomic write invariants: primary and backup exist, no leftover .tmp or .lock.
      expect(prefsFile().existsSync(), isTrue);
      expect(backupFile().existsSync(), isTrue);
      expect(tmpFile().existsSync(), isFalse);
      expect(lockFile().existsSync(), isFalse);
      expect(prefsFile().readAsStringSync(), backupFile().readAsStringSync());

      // Re-register a brand new DesktopSharedPreferencesStore instance against the same dir.
      await DesktopSharedPreferencesStore.register();
      final reloaded = SharedPreferencesAsyncPlatform.instance!;

      expect(await reloaded.getString('str', options), 'hello world');
      expect(await reloaded.getBool('flag_t', options), isTrue);
      expect(await reloaded.getBool('flag_f', options), isFalse);
      expect(await reloaded.getDouble('pi', options), closeTo(3.14159, 1e-9));
      expect(await reloaded.getDouble('whole_d', options), 5.0);
      expect(await reloaded.getInt('count', options), 42);
      expect(await reloaded.getStringList('tags', options), ['alpha', 'beta', 'gamma']);
      expect(await reloaded.getString('missing', options), isNull);

      // getPreferences & getKeys with and without allowList.
      final allKeys = await reloaded.getKeys(
        const GetPreferencesParameters(filter: PreferencesFilters()),
        options,
      );
      expect(allKeys, {'str', 'flag_t', 'flag_f', 'pi', 'whole_d', 'count', 'tags'});

      final subset = await reloaded.getPreferences(
        const GetPreferencesParameters(filter: PreferencesFilters(allowList: {'str', 'count'})),
        options,
      );
      expect(subset, {'str': 'hello world', 'count': 42});

      // Async clear with allowList removes only listed keys; clear with null removes all.
      await reloaded.clear(
        const ClearPreferencesParameters(filter: PreferencesFilters(allowList: {'str', 'flag_f'})),
        options,
      );
      expect(await reloaded.getString('str', options), isNull);
      expect(await reloaded.getInt('count', options), 42);

      await reloaded.clear(
        const ClearPreferencesParameters(filter: PreferencesFilters()),
        options,
      );
      expect(
        await reloaded.getKeys(const GetPreferencesParameters(filter: PreferencesFilters()), options),
        isEmpty,
      );
    });

    test('serializes concurrent write bursts without losing keys or leaving lock/tmp files', () async {
      final asyncStore = SharedPreferencesAsyncPlatform.instance!;
      const burstSize = 30;

      await Future.wait([
        for (var i = 0; i < burstSize; i++) asyncStore.setInt('k_$i', i, options),
      ]);

      expect(tmpFile().existsSync(), isFalse);
      expect(lockFile().existsSync(), isFalse);

      final all = await asyncStore.getPreferences(
        const GetPreferencesParameters(filter: PreferencesFilters()),
        options,
      );
      expect(all, hasLength(burstSize));
      for (var i = 0; i < burstSize; i++) {
        expect(all['k_$i'], i);
      }
    });

    test('recovers from truncated, empty, and non-Map JSON via .bak and quarantines corrupt files on register()', () async {
      final asyncStore = SharedPreferencesAsyncPlatform.instance!;
      await asyncStore.setString('saved', 'good-value', options);
      await asyncStore.setInt('ver', 7, options);

      // 1. Truncated JSON -> mid-session read falls back to .bak cleanly.
      await prefsFile().writeAsString('{"saved": "trun');
      expect(await asyncStore.getString('saved', options), 'good-value');
      expect(await asyncStore.getInt('ver', options), 7);

      // 2. Empty file -> mid-session read falls back to .bak cleanly.
      await prefsFile().writeAsString('');
      expect(await asyncStore.getString('saved', options), 'good-value');

      // 3. Non-Map JSON root -> mid-session read falls back to .bak cleanly.
      await prefsFile().writeAsString('[1, 2, 3]');
      expect(await asyncStore.getString('saved', options), 'good-value');

      // 4. Re-register quarantines corrupt primary file and restores valid .bak into primary.
      await DesktopSharedPreferencesStore.register();
      final quarantined = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith('shared_preferences.json.corrupt-'))
          .toList();
      expect(quarantined, hasLength(1));
      expect(jsonDecode(prefsFile().readAsStringSync()), {'saved': 'good-value', 'ver': 7});

      // 5. Corrupt primary WITHOUT .bak -> returns empty safely, quarantines on register, allows new writes.
      await backupFile().delete();
      await prefsFile().writeAsString('{corrupt-no-backup');
      expect(await SharedPreferencesAsyncPlatform.instance!.getString('saved', options), isNull);

      await DesktopSharedPreferencesStore.register();
      await SharedPreferencesAsyncPlatform.instance!.setString('fresh', 'ok', options);
      expect(await SharedPreferencesAsyncPlatform.instance!.getString('fresh', options), 'ok');
    });

    test('breaks stale lock file older than 10 seconds so writes succeed', () async {
      await lockFile().create(recursive: true);
      await lockFile().setLastModified(DateTime.now().subtract(const Duration(seconds: 20)));

      await SharedPreferencesAsyncPlatform.instance!.setString('after_stale_lock', 'yes', options);
      expect(await SharedPreferencesAsyncPlatform.instance!.getString('after_stale_lock', options), 'yes');
      expect(lockFile().existsSync(), isFalse);
    });

    test('legacy store supports setValue, remove, clear, clearWithPrefix, clearWithParameters, and prefix-scoped getAll', () async {
      final legacy = SharedPreferencesStorePlatform.instance;
      expect(await legacy.setValue('String', 'flutter.a', 'va'), isTrue);
      expect(await legacy.setValue('String', 'flutter.b', 'vb'), isTrue);
      expect(await legacy.setValue('String', 'custom.x', 'vx'), isTrue);
      expect(await legacy.setValue('String', 'custom.y', 'vy'), isTrue);
      expect(await legacy.setValue('Int', 'plain_key', 99), isTrue);

      // Default getAll() is scoped to 'flutter.' prefix.
      expect(await legacy.getAll(), {'flutter.a': 'va', 'flutter.b': 'vb'});
      // ignore: deprecated_member_use
      expect(await legacy.getAllWithPrefix('custom.'), {'custom.x': 'vx', 'custom.y': 'vy'});

      // remove deletes a single key.
      expect(await legacy.remove('flutter.a'), isTrue);
      expect(await legacy.getAll(), {'flutter.b': 'vb'});

      // clear() clears only 'flutter.' keys, preserving custom.* and plain_key.
      expect(await legacy.clear(), isTrue);
      expect(await legacy.getAll(), isEmpty);
      // ignore: deprecated_member_use
      expect(await legacy.getAllWithPrefix('custom.'), {'custom.x': 'vx', 'custom.y': 'vy'});

      // clearWithParameters with allowList removes only matching keys.
      expect(
        await legacy.clearWithParameters(
          ClearParameters(filter: PreferencesFilter(prefix: 'custom.', allowList: {'custom.x'})),
        ),
        isTrue,
      );
      // ignore: deprecated_member_use
      expect(await legacy.getAllWithPrefix('custom.'), {'custom.y': 'vy'});

      // clearWithPrefix removes remaining custom.* keys while leaving plain_key intact.
      // ignore: deprecated_member_use
      expect(await legacy.clearWithPrefix('custom.'), isTrue);
      // ignore: deprecated_member_use
      expect(await legacy.getAllWithPrefix('custom.'), isEmpty);
      // ignore: deprecated_member_use
      expect(await legacy.getAllWithPrefix(''), {'plain_key': 99});
    });
  });

  // ── 2. runBuiltInStorageMigration & ObjectBoxMigrationBackend ───────────────
  group('runBuiltInStorageMigration & ObjectBoxMigrationBackend', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_migration_runner_test_');
    });

    tearDown(() async {
      StorageMigrationService.unregisterBackend(DatabaseStorageEngine.drift);
      StorageMigrationService.unregisterBackend(DatabaseStorageEngine.objectbox);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('StorageMigrationService.migrate guards source == target and emits failed progress', () async {
      final events = <MigrationProgress>[];
      final res = await StorageMigrationService.migrate(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: tempDir.path,
        onProgress: events.add,
      );

      expect(res.success, isFalse);
      expect(res.error, contains('identical'));
      expect(events, hasLength(1));
      expect(events.single.stage, MigrationStage.failed);
    });

    test('runBuiltInStorageMigration cleans up stale staging and returns failure when source store is missing', () async {
      // Seed stale staging files for both targets to verify cleanupStaging runs on openReader failure.
      final staleObxTmp = Directory(p.join(tempDir.path, 'objectbox.tmp'))..createSync(recursive: true);
      File(p.join(staleObxTmp.path, 'stale.txt')).writeAsStringSync('stale');

      final events1 = <MigrationProgress>[];
      final res1 = await runBuiltInStorageMigration(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
        onProgress: events1.add,
      );
      expect(res1.success, isFalse);
      expect(res1.error, contains('not found'));
      expect(events1.last.stage, MigrationStage.failed);
      expect(staleObxTmp.existsSync(), isFalse);

      final staleDriftTmp = File(p.join(tempDir.path, driftDbTempFilename))..writeAsStringSync('stale');
      final events2 = <MigrationProgress>[];
      final res2 = await runBuiltInStorageMigration(
        from: DatabaseStorageEngine.objectbox,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: tempDir.path,
        onProgress: events2.add,
      );
      expect(res2.success, isFalse);
      expect(res2.error, contains('not found'));
      expect(events2.last.stage, MigrationStage.failed);
      expect(staleDriftTmp.existsSync(), isFalse);
    });

    test('runBuiltInStorageMigration ObjectBox -> Drift migrates full dataset in background isolate and emits progress', () async {
      // Seed a real ObjectBox store on disk.
      final obDir = Directory(p.join(tempDir.path, 'objectbox'))..createSync(recursive: true);
      final store = await obx.openStore(directory: obDir.path);
      try {
        store.box<obx_io.FCMData>().put(
          obx_io.FCMData(
            projectID: 'obx-proj',
            storageBucket: 'obx-bucket',
            apiKey: 'obx-key',
            firebaseURL: 'https://obx.example.com',
            clientID: 'obx-client',
            applicationID: 'obx-app',
          ),
        );
        store.box<obx_io.ThemeStruct>().put(
          obx_io.ThemeStruct(name: 'ObxDark', gradientBg: true, googleFont: 'Inter', dbThemeData: '{"a":1}'),
        );

        final h1 = obx_io.Handle(originalROWID: 10, address: '+15550001', service: 'iMessage');
        final h2 = obx_io.Handle(originalROWID: 11, address: 'bob@example.com', service: 'iMessage');
        store.box<obx_io.Handle>().putMany([h1, h2]);

        final c1 = obx_io.ContactV2(
          nativeContactId: 'obx-c1',
          displayName: 'Alice',
          addresses: ['+15550001'],
        )..handles.add(h1);
        store.box<obx_io.ContactV2>().put(c1);

        final chat = obx_io.Chat(
          guid: 'iMessage;+;obx-group',
          chatIdentifier: 'obx-group',
          displayName: 'OBX Group',
          style: 43,
          isPinned: true,
        )..handles.addAll([h1, h2]);
        store.box<obx_io.Chat>().put(chat);

        final t1 = DateTime.utc(2026, 4, 1, 10, 0);
        final t2 = DateTime.utc(2026, 4, 1, 11, 0);
        final m1 = obx_io.Message(
          guid: 'obx-m1',
          text: 'First obx message',
          isFromMe: false,
          dateCreated: t1,
          metadata: {'origin': 'obx'},
          attributedBody: [AttributedBody(string: 'First obx message', runs: const [])],
        )
          ..chat.target = chat
          ..handleRelation.target = h1;
        final m2 = obx_io.Message(
          guid: 'obx-m2',
          text: 'Second obx message with roadmap',
          isFromMe: true,
          dateCreated: t2,
          hasAttachments: true,
        )..chat.target = chat;
        store.box<obx_io.Message>().putMany([m1, m2]);

        chat.dbLatestMessage.target = m2;
        chat.dbOnlyLatestMessageDate = t2;
        store.box<obx_io.Chat>().put(chat);

        final att = obx_io.Attachment(
          guid: 'obx-att-1',
          transferName: 'deck.png',
          mimeType: 'image/png',
          totalBytes: 2048,
          metadata: {'w': 100},
        )..message.target = m2;
        store.box<obx_io.Attachment>().put(att);

        final grp = obx_io.CustomGroup(name: 'Priority', sortOrder: 1)..chats.add(chat);
        store.box<obx_io.CustomGroup>().put(grp);
      } finally {
        store.close();
      }

      final progress = <MigrationProgress>[];
      final result = await runBuiltInStorageMigration(
        from: DatabaseStorageEngine.objectbox,
        to: DatabaseStorageEngine.drift,
        appDocDirPath: tempDir.path,
        chunkSize: 1,
        onProgress: progress.add,
      );

      expect(result.success, isTrue, reason: result.error);
      expect(progress.first.stage, MigrationStage.opening);
      expect(progress.last.stage, MigrationStage.done);
      expect(progress.last.overallFraction, 1.0);
      expect(result.migratedCounts[MigrationTable.fcmData], 1);
      expect(result.migratedCounts[MigrationTable.themes], 1);
      expect(result.migratedCounts[MigrationTable.handles], 2);
      expect(result.migratedCounts[MigrationTable.contactsV2], 1);
      expect(result.migratedCounts[MigrationTable.chats], 1);
      expect(result.migratedCounts[MigrationTable.messages], 2);
      expect(result.migratedCounts[MigrationTable.attachments], 1);
      expect(result.migratedCounts[MigrationTable.customGroups], 1);

      // Source ObjectBox archived to objectbox.bak; target Drift DB verified on disk.
      expect(Directory(p.join(tempDir.path, 'objectbox')).existsSync(), isFalse);
      expect(Directory(p.join(tempDir.path, 'objectbox.bak')).existsSync(), isTrue);

      final driftDb = await AppDatabase.open(
        dbPath: p.join(tempDir.path, driftDbFilename),
        mode: DriftConnectionMode.directBackground,
      );
      try {
        final chatRepo = DriftChatRepository(driftDb);
        final msgRepo = DriftMessageRepository(driftDb);
        final groupRepo = DriftCustomGroupRepository(driftDb);
        final fcmRepo = DriftFcmRepository(driftDb);

        expect((await fcmRepo.getFcmData())?.projectID, 'obx-proj');
        final migratedChat = (await chatRepo.findByGuid('iMessage;+;obx-group'))!;
        expect(migratedChat.handles.map((h) => h.address).toList(), ['+15550001', 'bob@example.com']);
        expect(migratedChat.latestMessage?.guid, 'obx-m2');

        final m1Migrated = (await msgRepo.findByGuid('obx-m1'))!;
        expect(m1Migrated.metadata, {'origin': 'obx'});
        expect(m1Migrated.attributedBody.single.string, 'First obx message');

        final m2Migrated = (await msgRepo.findByGuid('obx-m2'))!;
        expect(m2Migrated.attachments.single.guid, 'obx-att-1');
        expect(m2Migrated.attachments.single.metadata, {'w': 100});

        // FTS5 index rebuilt by migration.
        final hits = await msgRepo.searchMessages('roadmap');
        expect(hits.map((m) => m.guid), ['obx-m2']);

        final groups = await groupRepo.getAll();
        expect(groups.single.name, 'Priority');
        expect(groups.single.chatIds, [migratedChat.id]);
      } finally {
        await driftDb.close();
      }
    });

    test('runBuiltInStorageMigration Drift -> ObjectBox migrates full dataset with ID remapping and preserves Drift file', () async {
      // Seed a real Drift DB with non-contiguous IDs.
      final driftPath = p.join(tempDir.path, driftDbFilename);
      final driftDb = await AppDatabase.open(dbPath: driftPath, mode: DriftConnectionMode.directBackground);
      try {
        final fcmRepo = DriftFcmRepository(driftDb);
        final themeRepo = DriftThemeRepository(driftDb);
        final handleRepo = DriftHandleRepository(driftDb);
        final contactRepo = DriftContactRepository(driftDb);
        final chatRepo = DriftChatRepository(driftDb);
        final msgRepo = DriftMessageRepository(driftDb);
        final attRepo = DriftAttachmentRepository(driftDb);
        final groupRepo = DriftCustomGroupRepository(driftDb);

        // Introduce ID gaps.
        final gapH = await handleRepo.upsertHandle(Handle(address: '+1999', service: 'SMS'));
        await handleRepo.deleteById(gapH.id!);

        await fcmRepo.saveFcmData(FCMData(projectID: 'drift-proj', apiKey: 'drift-key'));
        await themeRepo.upsertTheme(ThemeStruct(name: 'DriftOcean', gradientBg: false, googleFont: 'Roboto'));

        final h = await handleRepo.upsertHandle(Handle(originalROWID: 30, address: '+15553030', service: 'iMessage'));
        final contact = await contactRepo.upsertContact(
          ContactV2(nativeContactId: 'drift-c1', displayName: 'Carol', addresses: ['+15553030']),
        );
        await contactRepo.replaceHandleLinks(contact.id, [h.id!]);

        final chat = await chatRepo.upsertChat(
          Chat(guid: 'iMessage;-;+15553030', chatIdentifier: '+15553030', displayName: 'Carol Chat'),
        );
        await chatRepo.setHandles(chat.id!, [h.id!]);

        final t1 = DateTime.utc(2026, 6, 1, 9, 0);
        final msg = await msgRepo.upsertMessage(
          Message(
            guid: 'drift-m1',
            chatId: chat.id,
            handleFk: h.id,
            text: 'From Drift',
            metadata: {'src': 'drift'},
            dateCreated: t1,
          ),
        );
        await chatRepo.updateLatestMessage(chat.id!, msg.id, t1);
        await attRepo.upsertAttachment(
          Attachment(guid: 'drift-att-1', messageId: msg.id, transferName: 'note.txt', mimeType: 'text/plain'),
        );
        await groupRepo.upsertGroup(
          CustomGroup(name: 'PinnedGroup', sortOrder: 0, chatIds: [chat.id!]),
          replaceChats: true,
        );
      } finally {
        await driftDb.close();
      }

      final progress = <MigrationProgress>[];
      final result = await runBuiltInStorageMigration(
        from: DatabaseStorageEngine.drift,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
        chunkSize: 1,
        onProgress: progress.add,
      );

      expect(result.success, isTrue, reason: result.error);
      expect(progress.first.stage, MigrationStage.opening);
      expect(progress.last.stage, MigrationStage.done);
      expect(File(driftPath).existsSync(), isTrue); // Drift file kept intact

      final obStore = await obx.openStore(directory: p.join(tempDir.path, 'objectbox'));
      try {
        expect(obStore.box<obx_io.FCMData>().getAll().single.projectID, 'drift-proj');
        expect(obStore.box<obx_io.ThemeStruct>().getAll().single.name, 'DriftOcean');
        final handles = obStore.box<obx_io.Handle>().getAll();
        expect(handles.single.address, '+15553030');

        final contacts = obStore.box<obx_io.ContactV2>().getAll();
        expect(contacts.single.displayName, 'Carol');
        expect(contacts.single.handles.single.id, handles.single.id);

        final chats = obStore.box<obx_io.Chat>().getAll();
        expect(chats.single.guid, 'iMessage;-;+15553030');
        expect(chats.single.handles.single.id, handles.single.id);
        expect(chats.single.dbLatestMessage.target?.guid, 'drift-m1');

        final msgs = obStore.box<obx_io.Message>().getAll();
        expect(msgs.single.guid, 'drift-m1');
        expect(msgs.single.metadata, {'src': 'drift'});
        expect(msgs.single.chat.targetId, chats.single.id);

        final atts = obStore.box<obx_io.Attachment>().getAll();
        expect(atts.single.guid, 'drift-att-1');
        expect(atts.single.message.targetId, msgs.single.id);

        final groups = obStore.box<obx_io.CustomGroup>().getAll();
        expect(groups.single.name, 'PinnedGroup');
        expect(groups.single.chats.single.id, chats.single.id);
      } finally {
        obStore.close();
      }
    });

    test('runBuiltInStorageMigration rejects direct source==target without archiving ObjectBox', () async {
      final obDir = Directory(p.join(tempDir.path, 'objectbox'))..createSync(recursive: true);
      final store = await obx.openStore(directory: obDir.path);
      try {
        store.box<obx_io.Handle>().put(obx_io.Handle(address: '+15550000', service: 'iMessage'));
      } finally {
        store.close();
      }

      final result = await runBuiltInStorageMigration(
        from: DatabaseStorageEngine.objectbox,
        to: DatabaseStorageEngine.objectbox,
        appDocDirPath: tempDir.path,
      );
      expect(result.success, isFalse);
      expect(result.error, contains('identical'));
      expect(obDir.existsSync(), isTrue);
      expect(Directory(p.join(tempDir.path, 'objectbox.bak')).existsSync(), isFalse);
    });

    test('ObjectBoxMigrationBackend handles exists, missing reader, rollback, verifyCounts mismatch, and commit replacement', () async {
      const backend = ObjectBoxMigrationBackend();

      // Empty dir -> exists is false, openReader throws.
      expect(await backend.exists(tempDir.path), isFalse);
      await expectLater(backend.openReader(tempDir.path), throwsStateError);

      // 0-byte data.mdb -> exists is false.
      final obDir = Directory(p.join(tempDir.path, 'objectbox'))..createSync(recursive: true);
      File(p.join(obDir.path, 'data.mdb')).createSync();
      expect(await backend.exists(tempDir.path), isFalse);
      await obDir.delete(recursive: true);

      // Open staging writer -> write -> verifyCounts mismatch throws -> rollback removes objectbox.tmp.
      final writer1 = await backend.openWriter(tempDir.path);
      expect(Directory(p.join(tempDir.path, 'objectbox.tmp')).existsSync(), isTrue);
      await writer1.writeHandles([Handle(id: 1, address: '+1555', service: 'iMessage')]);
      await expectLater(
        writer1.verifyCounts({MigrationTable.handles: 99}),
        throwsStateError,
      );
      await writer1.rollback();
      expect(Directory(p.join(tempDir.path, 'objectbox.tmp')).existsSync(), isFalse);
      expect(await backend.exists(tempDir.path), isFalse);

      // Commit creates live objectbox/ store; second commit atomically replaces it without leaving displaced dir.
      final writer2 = await backend.openWriter(tempDir.path);
      await writer2.writeHandles([Handle(id: 1, address: '+15551111', service: 'iMessage')]);
      await writer2.commit();
      expect(await backend.exists(tempDir.path), isTrue);

      final writer3 = await backend.openWriter(tempDir.path);
      await writer3.writeHandles([Handle(id: 1, address: '+15552222', service: 'iMessage')]);
      await writer3.commit();

      final displacedDirs = tempDir
          .listSync()
          .whereType<Directory>()
          .where((d) => p.basename(d.path).startsWith('objectbox.prev.'))
          .toList();
      expect(displacedDirs, isEmpty);

      final reader = await backend.openReader(tempDir.path);
      try {
        final handles = await reader.readHandles();
        expect(handles.single.address, '+15552222');
      } finally {
        await reader.close();
      }
    });
  });

  // ── 3. ObjectBox lazy-JSON mutation round-trips ─────────────────────────────
  group('ObjectBox lazy-JSON round-trips on obx.Message and obx.Attachment', () {
    late Directory tempDir;
    late obx.Store store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_obx_lazy_json_test_');
      store = await obx.openStore(directory: tempDir.path);
    });

    tearDown(() async {
      if (!store.isClosed()) {
        store.close();
      }
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('round-trips metadata, attributedBody, messageSummaryInfo, and payloadData through ObjectBox', () {
      final msgBox = store.box<obx_io.Message>();
      final attBox = store.box<obx_io.Attachment>();

      final msg = obx_io.Message(
        guid: 'lazy-rt-1',
        text: 'Hello',
        metadata: {'key': 'val', 'num': 42},
        attributedBody: [
          AttributedBody(
            string: 'Hello',
            runs: [Run(range: [0, 5], attributes: Attributes(messagePart: 0))],
          ),
        ],
        messageSummaryInfo: [
          MessageSummaryInfo(
            retractedParts: [1],
            editedContent: {},
            originalTextRange: {'0': [0, 5]},
            editedParts: [0],
          ),
        ],
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [UrlPreviewData(title: 'Example', siteName: 'example.com')],
        ),
      );
      final msgId = msgBox.put(msg);

      final att = obx_io.Attachment(
        guid: 'lazy-att-1',
        transferName: 'img.jpg',
        metadata: {'width': 800, 'nested': {'ok': true}},
      );
      final attId = attBox.put(att);

      final reloadedMsg = msgBox.get(msgId)!;
      expect(reloadedMsg.metadata, {'key': 'val', 'num': 42});
      expect(reloadedMsg.attributedBody.single.string, 'Hello');
      expect(reloadedMsg.attributedBody.single.runs.single.range, [0, 5]);
      expect(reloadedMsg.messageSummaryInfo.single.retractedParts, [1]);
      expect(reloadedMsg.messageSummaryInfo.single.editedParts, [0]);
      expect(reloadedMsg.payloadData?.type, PayloadType.url);
      expect(reloadedMsg.payloadData?.urlData?.single.title, 'Example');

      final reloadedAtt = attBox.get(attId)!;
      expect(reloadedAtt.metadata, {'width': 800, 'nested': {'ok': true}});
    });

    test('read-without-accessing-getter -> re-put -> reload preserves exact raw JSON bytes intact', () {
      final msgBox = store.box<obx_io.Message>();
      final attBox = store.box<obx_io.Attachment>();

      // Intentionally non-canonical spacing & key order so jsonEncode would produce different bytes if re-encoded.
      const rawMeta = '{ "z" :  1 ,  "a" : "keep-exact" }';
      const rawAb = '[ { "string" : "Raw" ,  "runs" : [ ] } ]';
      const rawSummary = '[ { "retractedParts" : [ 2 ] , "editedContent" : {} , "originalTextRange" : {} , "editedParts" : [] } ]';
      const rawPayload = '{ "type" : 0 ,  "urlData" : [ { "title" : "Exact" } ] , "appData" : null }';
      const rawAttMeta = '{ "b" : 2 ,  "a" : 1 }';

      final msg = obx_io.Message(guid: 'raw-preserve-1')
        ..dbMetadata = rawMeta
        ..dbAttributedBody = rawAb
        ..dbMessageSummaryInfo = rawSummary
        ..dbPayloadData = rawPayload;
      final msgId = msgBox.put(msg);

      final att = obx_io.Attachment(guid: 'raw-att-preserve-1')..dbMetadata = rawAttMeta;
      final attId = attBox.put(att);

      // Reload, mutate unrelated scalar field WITHOUT touching any lazy getter, and re-put.
      final loadedMsg = msgBox.get(msgId)!;
      loadedMsg.text = 'updated scalar only';
      msgBox.put(loadedMsg);

      final loadedAtt = attBox.get(attId)!;
      loadedAtt.isDownloaded = true;
      attBox.put(loadedAtt);

      // Reload again and verify raw db* strings are byte-for-byte identical.
      final finalMsg = msgBox.get(msgId)!;
      expect(finalMsg.text, 'updated scalar only');
      expect(finalMsg.dbMetadata, rawMeta);
      expect(finalMsg.dbAttributedBody, rawAb);
      expect(finalMsg.dbMessageSummaryInfo, rawSummary);
      expect(finalMsg.dbPayloadData, rawPayload);

      final finalAtt = attBox.get(attId)!;
      expect(finalAtt.isDownloaded, isTrue);
      expect(finalAtt.dbMetadata, rawAttMeta);
    });

    test('in-place mutation after lazy decode persists across box.put and reload for all JSON fields', () {
      final msgBox = store.box<obx_io.Message>();
      final attBox = store.box<obx_io.Attachment>();

      final msgId = msgBox.put(
        obx_io.Message(
          guid: 'mutate-in-place-1',
          metadata: {'initial': true},
          attributedBody: [AttributedBody(string: 'part0', runs: const [])],
          messageSummaryInfo: [
            MessageSummaryInfo(
              retractedParts: [],
              editedContent: {},
              originalTextRange: {},
              editedParts: [0],
            ),
          ],
          payloadData: PayloadData(
            type: PayloadType.url,
            urlData: [UrlPreviewData(title: 'First')],
          ),
        ),
      );
      final attId = attBox.put(obx_io.Attachment(guid: 'mutate-att-1', metadata: {'orig': 1}));

      // Reload -> trigger lazy decode via getters -> mutate returned Map/List IN PLACE -> re-put.
      final loadedMsg = msgBox.get(msgId)!;
      loadedMsg.metadata!['extra'] = 123;
      loadedMsg.attributedBody.add(AttributedBody(string: 'part1', runs: const []));
      loadedMsg.messageSummaryInfo.add(
        MessageSummaryInfo(retractedParts: [1], editedContent: {}, originalTextRange: {}, editedParts: []),
      );
      loadedMsg.payloadData!.urlData!.add(UrlPreviewData(title: 'Second'));
      msgBox.put(loadedMsg);

      final loadedAtt = attBox.get(attId)!;
      loadedAtt.metadata!['k'] = 'v';
      attBox.put(loadedAtt);

      // Reload fresh from ObjectBox and verify every in-place mutation survived.
      final afterMsg = msgBox.get(msgId)!;
      expect(afterMsg.metadata, {'initial': true, 'extra': 123});
      expect(afterMsg.attributedBody.map((b) => b.string).toList(), ['part0', 'part1']);
      expect(afterMsg.messageSummaryInfo, hasLength(2));
      expect(afterMsg.messageSummaryInfo[1].retractedParts, [1]);
      expect(afterMsg.payloadData!.urlData!.map((u) => u.title).toList(), ['First', 'Second']);

      final afterAtt = attBox.get(attId)!;
      expect(afterAtt.metadata, {'orig': 1, 'k': 'v'});
    });

    test('empty list "[]" fast-path returns mutable empty lists and persists subsequent in-place additions', () {
      final msgBox = store.box<obx_io.Message>();
      final msgId = msgBox.put(obx_io.Message(guid: 'empty-fastpath-1'));

      final loaded = msgBox.get(msgId)!;
      expect(loaded.dbAttributedBody, '[]');
      expect(loaded.dbMessageSummaryInfo, '[]');
      expect(loaded.attributedBody, isEmpty);
      expect(loaded.messageSummaryInfo, isEmpty);

      // Fast-path empty lists must be growable so callers can add in place and persist.
      loaded.attributedBody.add(AttributedBody(string: 'added', runs: const []));
      loaded.messageSummaryInfo.add(
        MessageSummaryInfo(retractedParts: [0], editedContent: {}, originalTextRange: {}, editedParts: []),
      );
      msgBox.put(loaded);

      final reloaded = msgBox.get(msgId)!;
      expect(reloaded.attributedBody.single.string, 'added');
      expect(reloaded.messageSummaryInfo.single.retractedParts, [0]);
    });

    test('corrupt/malformed raw JSON degrades safely on lazy decode and box.put()', () {
      final msgBox = store.box<obx_io.Message>();
      final attBox = store.box<obx_io.Attachment>();

      final msg = obx_io.Message(guid: 'corrupt-json-1')
        ..dbAttributedBody = '[broken'
        ..dbMessageSummaryInfo = '{"wrong":"root"}'
        ..dbPayloadData = 'not-json';
      final msgId = msgBox.put(msg);

      final untouchedMsg = msgBox.get(msgId)!..text = 'still writable';
      expect(() => msgBox.put(untouchedMsg), returnsNormally);
      final reloadedUntouched = msgBox.get(msgId)!;
      expect(reloadedUntouched.dbAttributedBody, '[broken');
      expect(reloadedUntouched.dbMessageSummaryInfo, '{"wrong":"root"}');
      expect(reloadedUntouched.dbPayloadData, 'not-json');

      expect(reloadedUntouched.attributedBody, isEmpty);
      expect(reloadedUntouched.messageSummaryInfo, isEmpty);
      expect(reloadedUntouched.payloadData, isNull);

      final badMetaMsg = obx_io.Message(guid: 'corrupt-meta-msg')..dbMetadata = '{not valid json';
      expect(() => msgBox.put(badMetaMsg), returnsNormally);
      expect(badMetaMsg.metadata, isNull);

      final badMetaAtt = obx_io.Attachment(guid: 'corrupt-meta-att')..dbMetadata = '[1, 2, 3]';
      expect(() => attBox.put(badMetaAtt), returnsNormally);
      expect(badMetaAtt.metadata, isNull);
    });
  });
}
