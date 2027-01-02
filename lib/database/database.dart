import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/actions/image_actions.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/database/migrations/chat_latest_message_migration.dart';
import 'package:bluebubbles/database/migrations/message_handle_relationship_migration.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:io/io.dart';
import 'package:path/path.dart';
import 'database_abi_stub.dart' if (dart.library.ffi) 'database_abi_ffi.dart' as database_abi;

class Database {
  static int version = 12;

  /// Bump this whenever preset theme definitions change (colors, font sizes,
  /// etc.) to force existing installs to re-seed preset themes on next launch.
  static int themesVersion = 6;

  static late final Store store;
  static late final Box<Attachment> attachments;
  static late final Box<Chat> chats;
  static late final Box<ContactV2> contactsV2;
  static late final Box<CustomGroup> customGroups;
  static late final Box<FCMData> fcmData;
  static late final Box<Handle> handles;
  static late final Box<Message> messages;
  static late final Box<ScheduledMessage> scheduledMessages;
  static late final Box<ThemeStruct> themes;
  static late final Box<ThemeEntry> themeEntries;

  // ignore: deprecated_member_use_from_same_package
  static late final Box<ThemeObject> themeObjects;

  static String get appDocPath => FilesystemSvc.appDocDir.path;

  static final Completer<void> initComplete = Completer();

  /// ObjectBox refuses writes past 1 GB unless told otherwise, which a long message history reaches.
  /// Desktop and 64-bit Android only; 32-bit address spaces cannot support a 16 GB map.
  static const int _largeDbMaxSizeInKB = 16 * 1024 * 1024;

  static bool get _canUseLargeDbSize => kIsDesktop || database_abi.is64BitAndroid;

  static Future<void> init() async {
    // Web doesn't use a database currently, so do not do anything
    if (kIsWeb) return;

    if (!kIsDesktop) {
      await _initDatabaseMobile();
    } else {
      await _initDatabaseDesktop();
    }

    try {
      Database.attachments = store.box<Attachment>();
      Database.chats = store.box<Chat>();
      Database.contactsV2 = store.box<ContactV2>();
      Database.customGroups = store.box<CustomGroup>();
      Database.fcmData = store.box<FCMData>();
      Database.handles = store.box<Handle>();
      Database.messages = store.box<Message>();
      Database.themes = store.box<ThemeStruct>();
      Database.themeEntries = store.box<ThemeEntry>();
      // ignore: deprecated_member_use_from_same_package
      themeObjects = store.box<ThemeObject>();

      // Wait for SettingsService to be fully initialized before accessing settings.
      // This _shouldn't_ be needed, but we're going to do it just in case...
      bool setupFinished = false;
      if (GetIt.I.isRegistered<SettingsService>()) {
        await SettingsSvc.initCompleted.future;
        setupFinished = SettingsSvc.settings.finishedSetup.value;
      }

      bool setupFinished2 = PrefsSvc.database.getFinishedSetup();
      Logger.info(
          "Database init: SettingsSvc.finishedSetup = $setupFinished, PrefsSvc.finishedSetup = $setupFinished2");

      // Setup only ever runs on main, so only main may act on an unfinished one.
      if (!setupFinished && !isIsolate) {
        Logger.warn("Clearing database because setup is not finished...");

        Database.attachments.removeAll();
        Database.chats.removeAll();
        Database.contactsV2.removeAll();
        Database.fcmData.removeAll();
        Database.handles.removeAll();
        Database.messages.removeAll();
        Database.themes.removeAll();
        Database.themeEntries.removeAll();
        themeObjects.removeAll();
      }
    } catch (e, s) {
      Logger.error("Failed to setup ObjectBox boxes!", error: e, trace: s);
    }

    try {
      await _performDatabaseMigrations();
      await PrefsSvc.database.setDbVersion(version);
    } catch (e, s) {
      Logger.error("Failed to perform database migrations!", error: e, trace: s);
    }

    await seedThemes();

    initComplete.complete();
  }

  static Future<void> waitForInit() async {
    await initComplete.future;
  }

  static Future<void> _initDatabaseMobile() async {
    Directory objectBoxDirectory = Directory(join(FilesystemSvc.appDocDir.path, 'objectbox'));
    await _openOrAttachStore(objectBoxDirectory);
  }

  static Future<void> _initDatabaseDesktop() async {
    Directory objectBoxDirectory = Directory(join(FilesystemSvc.appDocDir.path, 'objectbox'));

    try {
      objectBoxDirectory.createSync(recursive: true);
      final customPath = PrefsSvc.database.getCustomPath();
      if (PrefsSvc.database.shouldUseCustomPath() && customPath != null) {
        Directory oldCustom = Directory(join(customPath, 'objectbox'));
        if (oldCustom.existsSync()) {
          Logger.info("Detected prior use of custom path option. Migrating...", tag: "Database");
          await copyPath(oldCustom.path, objectBoxDirectory.path);
        }
        await PrefsSvc.database.clearCustomPathConfig();
      }
    } catch (e, s) {
      Logger.error("Failed to prepare ObjectBox directory!", error: e, trace: s, tag: "Database");
      // Opening here could create an empty store in place of a custom-path copy that failed part way. The custom
      // path config is only cleared after a successful copy, so the next launch retries it.
      return;
    }

    await _openOrAttachStore(objectBoxDirectory);
  }

  static Future<void> _openOrAttachStore(Directory objectBoxDirectory, {bool? storeOpenStatus}) async {
    final isStoreOpen = storeOpenStatus ?? Store.isOpen(objectBoxDirectory.path);

    try {
      if (isStoreOpen) {
        Logger.info("Attempting to attach to an existing ObjectBox store...", tag: "Database");
        store = Store.attach(getObjectBoxModel(), objectBoxDirectory.path);
        Logger.info("Successfully attached to an existing ObjectBox store", tag: "Database");
      } else {
        Logger.info("Opening new ObjectBox store from path: ${objectBoxDirectory.path}", tag: "Database");
        store = await openStore(
            directory: objectBoxDirectory.path,
            maxDBSizeInKB: _canUseLargeDbSize ? _largeDbMaxSizeInKB : null);
      }
    } catch (e, s) {
      Logger.error("Failed to open ObjectBox store!", error: e, trace: s, tag: "Database");

      if (!isStoreOpen && e.toString().contains("another store is still open using the same path")) {
        Logger.info("Retrying to attach to an existing ObjectBox store", tag: "Database");
        await _openOrAttachStore(objectBoxDirectory, storeOpenStatus: true);
      }
    }
  }

  static Future<void> _performDatabaseMigrations({int? versionOverride}) async {
    int version = versionOverride ??
        PrefsSvc.database.getDbVersion() ??
        (SettingsSvc.settings.finishedSetup.value ? 1 : Database.version);
    if (version >= Database.version) return;

    final Stopwatch s = Stopwatch();
    s.start();

    Logger.debug("Performing database migration from version $version to ${Database.version}", tag: "DB-Migration");

    // Migrate one version at a time, starting from current version
    int currentVersion = version;

    while (currentVersion < Database.version) {
      final int nextVersion = currentVersion + 1;
      Logger.info("Migrating from version $currentVersion to $nextVersion...", tag: "DB-Migration");
      await StartupTasks.setSplashStatus("Updating database ($nextVersion of ${Database.version})...");

      switch (nextVersion) {
        // Version 2 changed handleId to match the server side ROWID, rather than client side ROWID
        case 2:
          Logger.info("Fetching all messages and handles...", tag: "DB-Migration");
          final messages = Database.messages.getAll();
          if (messages.isNotEmpty) {
            final handles = Database.handles.getAll();
            Logger.info("Replacing handleIds for messages...", tag: "DB-Migration");
            for (Message m in messages) {
              if (m.isFromMe! || m.handleId == 0 || m.handleId == null) continue;
              m.handleId = handles.firstWhereOrNull((e) => e.id == m.handleId)?.originalROWID ?? m.handleId;
            }
            Logger.info("Final save...", tag: "DB-Migration");
            Database.messages.putMany(messages);
          }
          break;

        // Version 3 modifies chat typing indicators and read receipts values to follow global setting initially
        case 3:
          final chats = Database.chats.getAll();
          final papi = SettingsSvc.settings.enablePrivateAPI.value;
          final typeGlobal = SettingsSvc.settings.privateSendTypingIndicators.value;
          final readGlobal = SettingsSvc.settings.privateMarkChatAsRead.value;
          for (Chat c in chats) {
            if (papi && readGlobal && !(c.autoSendReadReceipts ?? true)) {
              // dont do anything
            } else {
              c.autoSendReadReceipts = null;
            }
            if (papi && typeGlobal && !(c.autoSendTypingIndicators ?? true)) {
              // dont do anything
            } else {
              c.autoSendTypingIndicators = null;
            }
          }
          Database.chats.putMany(chats);
          break;

        // Version 4 saves FCM Data to the shared preferences for use in Tasker integration
        case 4:
          SettingsSvc.loadFcmDataFromDatabase();
          SettingsSvc.fcmData.save();
          break;

        case 5:
          // Find the Bright White theme and reset it back to the default (new colors)
          final brightWhite = Database.themes.query(ThemeStruct_.name.equals("Bright White")).build().findFirst();
          if (brightWhite != null) {
            brightWhite.data = ThemesService.whiteLightTheme;
            Database.themes.put(brightWhite, mode: PutMode.update);
          }

          // Find the OLED theme and reset it back to the default (new colors)
          final oled = Database.themes.query(ThemeStruct_.name.equals("OLED Dark")).build().findFirst();
          if (oled != null) {
            oled.data = ThemesService.oledDarkTheme;
            Database.themes.put(oled, mode: PutMode.update);
          }
          break;

        // Version 6: Migrate Message.handle from embedded object to ToOne relationship (Phase 2)
        case 6:
          Logger.info("Executing Message-Handle relationship migration (Phase 2)...", tag: "DB-Migration");
          await MessageHandleRelationshipMigration.migrate();
          break;

        // Version 7: Remove V1 Contact entity (we don't need to do anything.)
        // We removed the code, so it's unused, but it'll remain in the database.
        case 7:
          break;

        // Version 8: Backfill Chat.dbLatestMessage (ToOne<Message>) and
        // dbOnlyLatestMessageDate from each chat's most recent message.
        case 8:
          Logger.info("Executing chat latest message backfill...", tag: "DB-Migration");
          await ChatLatestMessageMigration.migrate();
          break;

        // Version 9: move legacy Monet overlay users to the new Material You
        // presets so selected theme becomes the single source of truth.
        case 9:
          final monetModeRaw = PrefsSvc.admin.get('monetTheming') as int?;
          if (monetModeRaw == 1 || monetModeRaw == 2) {
            await PrefsSvc.theme.setSelectedThemes(
              lightTheme: ThemesService.materialYouLightName,
              darkTheme: ThemesService.materialYouDarkName,
            );
          }
          await PrefsSvc.admin.remove('monetTheming');
          break;

        // Version 10: favicons cached before convertIcoToPng passed `singleFrame: true` are APNGs that cycle
        // through every .ico resolution, and the cache is never re-fetched, so flatten them in place.
        case 10:
          final query = Database.messages.query(Message_.dbMetadata.contains('previewIconMd5')).build();
          final hashes = query
              .property(Message_.dbMetadata)
              .find()
              .map((json) => (jsonDecode(json) as Map<String, dynamic>)['previewIconMd5'])
              .whereType<String>()
              .toSet();
          query.close();
          for (final hash in hashes) {
            final path = FilesystemSvc.urlPreviewImagePath(hash);
            if (File(path).existsSync()) ImageActions.flattenAnimatedPng(path);
          }
          break;

        // Version 11: every pin has an index. Unordered pins, which showed after the ordered ones by latest
        // message, get indexes in that same order, and unpinned chats drop any index they kept.
        case 11:
          Database.runInTransaction(TxMode.write, () {
            final query = Database.chats.query(Chat_.isPinned.equals(true).or(Chat_.pinIndex.notNull())).build();
            final chats = query.find();
            query.close();
            final indexes = migratePinIndexes([
              for (final c in chats)
                (
                  guid: c.guid,
                  isPinned: c.isPinned ?? false,
                  pinIndex: c.pinIndex,
                  latestMessageDate: c.dbOnlyLatestMessageDate,
                ),
            ]);
            for (final chat in chats) {
              chat.pinIndex = indexes[chat.guid];
            }
            Database.chats.putMany(chats);
          });
          break;

        // Version 12: a snap's files moved to its common folder, so update the saved paths. Contact photos are left
        // out, as each sync saves their paths again.
        case 12:
          if (!isSnap) break;
          Database.runInTransaction(TxMode.write, () {
            final query = Database.chats.query(Chat_.customAvatarPath.notNull()).build();
            final chats = query.find();
            query.close();
            for (final chat in chats) {
              chat.customAvatarPath = FilesystemSvc.movedSnapPath(chat.customAvatarPath!);
            }
            Database.chats.putMany(chats);
          });
          final settings = SettingsSvc.settings;
          for (final (key, path) in [
            ('userAvatarPath', settings.userAvatarPath),
            ('sendSoundPath', settings.sendSoundPath),
            ('receiveSoundPath', settings.receiveSoundPath),
            ('desktopNotificationSoundPath', settings.desktopNotificationSoundPath),
          ]) {
            if (path.value == null) continue;
            path.value = FilesystemSvc.movedSnapPath(path.value!);
            // Settings' own save needs GlobalIsolate, which starts after the database
            await PrefsSvc.admin.setString(key, path.value!);
          }
          break;
      }

      // Back to the spinner
      await StartupTasks.setSplashProgress(-1);

      // Update the current version and save it
      currentVersion = nextVersion;
      await PrefsSvc.database.setDbVersion(currentVersion);
      Logger.info("Successfully migrated to version $currentVersion", tag: "DB-Migration");
    }

    s.stop();
    Logger.info("Completed database migration in ${s.elapsedMilliseconds}ms", tag: "DB-Migration");
  }

  static Future<void> seedThemes() async {
    try {
      final isFirstRun = Database.themes.isEmpty();
      final storedThemesVersion = PrefsSvc.database.getThemesVersion();
      final needsReseed = isFirstRun || storedThemesVersion < Database.themesVersion;
      if (isFirstRun) {
        await PrefsSvc.theme.setSelectedThemes(
          darkTheme: "OLED Dark",
          lightTheme: "Bright White",
        );
      }
      if (needsReseed) {
        for (final preset in ThemesService.defaultThemes) {
          final existing = ThemeStruct.findOne(preset.name);
          if (existing != null) preset.id = existing.id;
          Database.themes.put(preset);
        }
        await PrefsSvc.database.setThemesVersion(Database.themesVersion);
      }
    } catch (e, s) {
      Logger.error("Failed to seed themes!", error: e, trace: s);
    }
  }

  /// Wrapper for store.runInTransaction
  static R runInTransaction<R>(TxMode mode, R Function() fn) {
    return store.runInTransaction(mode, fn);
  }

  /// Wipes every ObjectBox box that's actually populated, including theme entries.
  /// Used for a full app reset — for a messaging-only wipe that preserves
  /// settings/themes/fcmData, use [resetMessagingData].
  ///
  /// Note: scheduled messages are not stored locally — they live server-side and
  /// are fetched via the API (see `ScheduledMessagesMixin`), so there's nothing to
  /// clear here for them.
  static void reset() {
    Database.attachments.removeAll();
    Database.chats.removeAll();
    Database.fcmData.removeAll();
    Database.contactsV2.removeAll();
    Database.handles.removeAll();
    Database.messages.removeAll();
    Database.themes.removeAll();
    Database.themeEntries.removeAll();
    Database.customGroups.removeAll();
  }

  /// Wipes messaging-scoped data: attachments, chats, contactsV2, handles, messages, and custom groups.
  /// Leaves settings, themes, fcmData, and scheduledMessages untouched.
  static void resetMessagingData() {
    Database.runInTransaction(TxMode.write, () {
      Database.attachments.removeAll();
      Database.chats.removeAll();
      Database.contactsV2.removeAll();
      Database.handles.removeAll();
      Database.messages.removeAll();
      Database.customGroups.removeAll();
    });
  }
}
