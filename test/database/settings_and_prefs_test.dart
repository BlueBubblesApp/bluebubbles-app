import 'dart:convert';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/buttons/text_field_button.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/ui/reaction_helpers.dart';
import 'package:bluebubbles/services/backend/settings/actions/shared_preferences_messaging_actions.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/backend/settings/shared_preferences_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart' show Level;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Builds a fresh [SharedPreferencesService] backed purely by in-memory mocks.
Future<SharedPreferencesService> _initMockPrefs({Map<String, Object> legacyInitialValues = const {}}) async {
  SharedPreferences.setMockInitialValues(legacyInitialValues);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Use macOS capabilities so SharedPreferencesService.init() uses the in-memory
    // platform store instead of DesktopSharedPreferencesStore's filesystem lock or Android DataStore.
    setCapabilitiesForTesting(PlatformCapabilities.macOS());
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
  });

  tearDown(() {
    setCapabilitiesForTesting(null);
    if (GetIt.I.isRegistered<SharedPreferencesService>()) {
      GetIt.I.unregister<SharedPreferencesService>();
    }
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('Settings serialization, defaults & migrations', () {
    test('toMap/fromMap round-trips diverse bool, int, double, String, enum, Map, and List fields', () {
      final original = Settings();
      original.serverAddress.value = 'https://my-server.example.com';
      original.guidAuthKey.value = 'secret-pass';
      original.iCloudAccount.value = 'me@icloud.com';
      original.customHeaders.value = {'X-Token': 'abc', 'X-Env': 'test'};
      original.finishedSetup.value = true;
      original.autoDownload.value = false;
      original.maxConcurrentDownloads.value = 5;
      original.previewImageQuality.value = 0.5;
      original.scrollVelocity.value = 1.75;
      original.avatarScale.value = 1.25;
      original.apiTimeout.value = 45000;
      original.sendDelay.value = 3;
      original.soundVolume.value = 65;
      original.localhostPort.value = '1234';
      original.sendSoundPath.value = '/sounds/send.wav';
      original.contactSyncAccountName.value = 'user@gmail.com';
      original.contactSyncAccountType.value = 'com.google';
      original.userName.value = 'Zach';
      original.iMessageStatsSource.value = 'local';
      original.savedChatFilters.value = {'read': 'unread', 'type': 'group'};
      original.linkPreviewPolicy.value = LinkPreviewPolicy.always;
      original.updateChannel.value = AppUpdateChannel.beta;
      original.updateCheckInterval.value = AppUpdateCheckInterval.weekly;
      original.materialRightAction.value = MaterialSwipeAction.delete;
      original.materialLeftAction.value = MaterialSwipeAction.mark_read;
      original.securityLevel.value = SecurityLevel.locked_and_secured;
      original.skin.value = Skins.Material;
      original.theme.value = ThemeMode.dark;
      original.fullscreenViewerSwipeDir.value = SwipeDirection.LEFT;
      original.mediaCollectionLayoutSmall.value = MediaCollectionLayout.grid;
      original.mediaCollectionLayoutLarge.value = MediaCollectionLayout.stack;
      original.titleBarStyle.value = BBTitleBarStyle.hidden;
      original.logLevel.value = Level.debug;
      original.pinRowsPortrait.value = 4;
      original.pinColumnsLandscape.value = 6;
      original.actionList.value = ['Mark Read', ReactionTypes.LAUGH, '🔥'];
      original.selectedActionIndices.value = [0, 1, 2];
      original.textFieldButtons.value = [TextFieldButton.Emoji, TextFieldButton.Poll];
      original.hoverActions.value = [DetailsMenuAction.Forward, DetailsMenuAction.Reply];
      original.hoverTapbacks.value = false;
      original.hoverBar.value = false;
      original.enableFcm.value = false;
      original.redactedMode.value = true;
      original.hideMessageContent.value = true;
      original.useDesktopAccent.value = true;

      final map = original.toMap();
      final restored = Settings.fromMap(map);

      expect(restored.serverAddress.value, 'https://my-server.example.com');
      expect(restored.guidAuthKey.value, 'secret-pass');
      expect(restored.iCloudAccount.value, 'me@icloud.com');
      expect(restored.customHeaders.value, {'X-Token': 'abc', 'X-Env': 'test'});
      expect(restored.finishedSetup.value, isTrue);
      expect(restored.autoDownload.value, isFalse);
      expect(restored.maxConcurrentDownloads.value, 5);
      expect(restored.previewImageQuality.value, 0.5);
      expect(restored.scrollVelocity.value, 1.75);
      expect(restored.avatarScale.value, 1.25);
      expect(restored.apiTimeout.value, 45000);
      expect(restored.sendDelay.value, 3);
      expect(restored.soundVolume.value, 65);
      expect(restored.localhostPort.value, '1234');
      expect(restored.sendSoundPath.value, '/sounds/send.wav');
      expect(restored.contactSyncAccountName.value, 'user@gmail.com');
      expect(restored.contactSyncAccountType.value, 'com.google');
      expect(restored.userName.value, 'Zach');
      expect(restored.iMessageStatsSource.value, 'local');
      expect(restored.savedChatFilters.value, {'read': 'unread', 'type': 'group'});
      expect(restored.linkPreviewPolicy.value, LinkPreviewPolicy.always);
      expect(restored.updateChannel.value, AppUpdateChannel.beta);
      expect(restored.updateCheckInterval.value, AppUpdateCheckInterval.weekly);
      expect(restored.materialRightAction.value, MaterialSwipeAction.delete);
      expect(restored.materialLeftAction.value, MaterialSwipeAction.mark_read);
      expect(restored.securityLevel.value, SecurityLevel.locked_and_secured);
      expect(restored.skin.value, Skins.Material);
      expect(restored.theme.value, ThemeMode.dark);
      expect(restored.fullscreenViewerSwipeDir.value, SwipeDirection.LEFT);
      expect(restored.mediaCollectionLayoutSmall.value, MediaCollectionLayout.grid);
      expect(restored.mediaCollectionLayoutLarge.value, MediaCollectionLayout.stack);
      expect(restored.titleBarStyle.value, BBTitleBarStyle.hidden);
      expect(restored.logLevel.value, Level.debug);
      expect(restored.pinRowsPortrait.value, 4);
      expect(restored.pinColumnsLandscape.value, 6);
      expect(restored.actionList, ['Mark Read', ReactionTypes.LAUGH, '🔥']);
      expect(restored.selectedActionIndices, [0, 1, 2]);
      expect(restored.textFieldButtons, [TextFieldButton.Emoji, TextFieldButton.Poll]);
      // hoverActions keeps saved order first, then appends remaining choices
      expect(restored.hoverActions.take(2).toList(), [DetailsMenuAction.Forward, DetailsMenuAction.Reply]);
      expect(restored.hoverActions.toSet(), containsAll(hoverActionChoices));
      expect(restored.hoverTapbacks.value, isFalse);
      expect(restored.hoverBar.value, isFalse);
      expect(restored.enableFcm.value, isFalse);
      expect(restored.redactedMode.value, isTrue);
      expect(restored.hideMessageContent.value, isTrue);
      expect(restored.useDesktopAccent.value, isTrue);
    });

    test('toMap(includeAll: false) omits all deviceLocalKeys while keeping backup-safe keys', () {
      final s = Settings();
      s.serverAddress.value = 'https://private.local';
      s.guidAuthKey.value = 'super-secret';
      s.customHeaders.value = {'Authorization': 'Bearer xyz'};
      s.userName.value = 'Backed Up User';

      final backupMap = s.toMap(includeAll: false);
      for (final key in Settings.deviceLocalKeys) {
        expect(backupMap.containsKey(key), isFalse, reason: 'device-local key $key must be excluded from backups');
      }
      expect(backupMap['userName'], 'Backed Up User');
      expect(backupMap.containsKey('skin'), isTrue);
    });

    test('fromMap handles legacy migrations for linkPreviewPolicy, titleBarStyle, hideMessageContent, and useDesktopAccent', () {
      // linkPreviewPolicy: legacy fetchUrlPreviews boolean migration
      expect(Settings.fromMap({'fetchUrlPreviews': false}).linkPreviewPolicy.value, LinkPreviewPolicy.never);
      expect(Settings.fromMap({'fetchUrlPreviews': true}).linkPreviewPolicy.value, LinkPreviewPolicy.contactsOnly);
      expect(Settings.fromMap({}).linkPreviewPolicy.value, LinkPreviewPolicy.contactsOnly);
      // Out-of-range or wrong-type linkPreviewPolicy falls back to legacy flag / default
      expect(
        Settings.fromMap({'linkPreviewPolicy': 999, 'fetchUrlPreviews': false}).linkPreviewPolicy.value,
        LinkPreviewPolicy.never,
      );
      expect(Settings.fromMap({'linkPreviewPolicy': -1}).linkPreviewPolicy.value, LinkPreviewPolicy.contactsOnly);
      expect(Settings.fromMap({'linkPreviewPolicy': 'always'}).linkPreviewPolicy.value, LinkPreviewPolicy.contactsOnly);
      // Valid linkPreviewPolicy overrides legacy flag
      expect(
        Settings.fromMap({'linkPreviewPolicy': LinkPreviewPolicy.always.index, 'fetchUrlPreviews': false})
            .linkPreviewPolicy
            .value,
        LinkPreviewPolicy.always,
      );

      // titleBarStyle: legacy useCustomTitleBar == false -> native
      expect(Settings.fromMap({'useCustomTitleBar': false}).titleBarStyle.value, BBTitleBarStyle.native);
      expect(Settings.fromMap({'useCustomTitleBar': true}).titleBarStyle.value, BBTitleBarStyle.custom);
      expect(
        Settings.fromMap({'titleBarStyle': BBTitleBarStyle.hidden.index, 'useCustomTitleBar': false})
            .titleBarStyle
            .value,
        BBTitleBarStyle.hidden,
      );

      // hideMessageContent: legacy generateFakeMessageContent fallback
      expect(Settings.fromMap({'generateFakeMessageContent': true}).hideMessageContent.value, isTrue);
      expect(
        Settings.fromMap({'hideMessageContent': false, 'generateFakeMessageContent': true}).hideMessageContent.value,
        isFalse,
      );

      // useDesktopAccent: legacy useWindowsAccent fallback
      expect(Settings.fromMap({'useWindowsAccent': true}).useDesktopAccent.value, isTrue);
      expect(
        Settings.fromMap({'useDesktopAccent': false, 'useWindowsAccent': true}).useDesktopAccent.value,
        isFalse,
      );

      // iMessageStatsSource only allows 'local' or defaults to 'server'
      expect(Settings.fromMap({'iMessageStatsSource': 'local'}).iMessageStatsSource.value, 'local');
      expect(Settings.fromMap({'iMessageStatsSource': 'invalid'}).iMessageStatsSource.value, 'server');
    });

    test('fromMap parses JSON-encoded disk prefs and recovers safely from corrupt or unknown fields', () {
      final fromJsonStrings = Settings.fromMap({
        'customHeaders': jsonEncode({'X-Custom': '1'}),
        'savedChatFilters': jsonEncode({'read': 'unread'}),
        'imageQuality': 1, // int coerced via toDouble()
        'scrollVelocity': 2,
        'avatarScale': 2,
        'textFieldButtons': jsonEncode(['Emoji', 'RemovedButtonName', 'Poll']),
        'hoverActions': jsonEncode(['Forward', 'UnknownHoverAction']),
        'detailsMenuActions': jsonEncode(['Delete', 'Reply', 'DeletedAction']),
        'actionList': jsonEncode(['Mark Read', 'Emoji', 'love', 'like', 'love']),
        'selectedActionIndices': jsonEncode([4, 0, 1, 99, -1, 2]),
        'unknownFutureSetting': 'should-be-ignored',
      });

      expect(fromJsonStrings.customHeaders.value, {'X-Custom': '1'});
      expect(fromJsonStrings.savedChatFilters.value, {'read': 'unread'});
      expect(fromJsonStrings.previewImageQuality.value, 1.0);
      expect(fromJsonStrings.scrollVelocity.value, 2.0);
      expect(fromJsonStrings.avatarScale.value, 2.0);
      expect(fromJsonStrings.textFieldButtons, [TextFieldButton.Emoji, TextFieldButton.Poll]);
      expect(fromJsonStrings.hoverActions.first, DetailsMenuAction.Forward);
      expect(fromJsonStrings.hoverActions.toSet(), containsAll(hoverActionChoices));
      // actionList strips "Emoji", drops out-of-bounds indices (-1, 99), sorts indices ascending, deduplicates
      expect(fromJsonStrings.actionList, ['Mark Read', 'love']);
      expect(fromJsonStrings.selectedActionIndices, [0, 1]);
      // detailsMenuActions swaps Reply and Delete into each other's original slots, keeping all other actions intact
      expect(fromJsonStrings.detailsMenuActions.length, DetailsMenuAction.values.length);
      expect(fromJsonStrings.detailsMenuActions.first, DetailsMenuAction.Delete);
      expect(fromJsonStrings.detailsMenuActions[DetailsMenuAction.Delete.index], DetailsMenuAction.Reply);

      // Explicit empty textFieldButtons list (all buttons hidden) is preserved, NOT reset to defaults
      expect(Settings.fromMap({'textFieldButtons': <String>[]}).textFieldButtons, isEmpty);

      // Corrupt JSON / non-string map values / invalid types fall back cleanly and remain serializable
      final corrupt = Settings.fromMap({
        'customHeaders': '{"Authorization": 12345}',
        'savedChatFilters': '{not-valid-json',
        'textFieldButtons': 42,
        'hoverActions': 'corrupt-json',
        'detailsMenuActions': 'corrupt-json',
        'actionList': jsonEncode(['Mark Read', 'love']),
        'selectedActionIndices': '["not-an-int"]', // corrupt indices ignored -> keeps valid actions
      });

      expect(corrupt.customHeaders.value, isEmpty);
      expect(corrupt.savedChatFilters.value, isEmpty);
      expect(corrupt.textFieldButtons, defaultTextFieldButtons);
      expect(corrupt.hoverActions, hoverActionChoices);
      expect(corrupt.detailsMenuActions, DetailsMenuAction.values);
      expect(corrupt.actionList, ['Mark Read', 'love']);
      // Must not throw a lazy CastMap TypeError when serializing back to map
      expect(() => corrupt.toMap(), returnsNormally);
    });

    test('updateFromMap applies partial updates without clobbering omitted keys and honors includeAll: false', () {
      final settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      settingsSvc.settings.serverAddress.value = 'https://original.example.com';
      settingsSvc.settings.guidAuthKey.value = 'keep-me';
      settingsSvc.settings.iMessageStatsSource.value = 'local';
      settingsSvc.settings.linkPreviewPolicy.value = LinkPreviewPolicy.always;
      settingsSvc.settings.autoDownload.value = true;

      // Partial update omitting iMessageStatsSource & linkPreviewPolicy preserves both
      Settings.updateFromMap({'autoDownload': false, 'userName': 'Updated'}, save: false);
      expect(settingsSvc.settings.autoDownload.value, isFalse);
      expect(settingsSvc.settings.userName.value, 'Updated');
      expect(settingsSvc.settings.iMessageStatsSource.value, 'local');
      expect(settingsSvc.settings.linkPreviewPolicy.value, LinkPreviewPolicy.always);

      // includeAll: false prevents overwriting device-local keys from a restored backup
      Settings.updateFromMap(
        {
          'serverAddress': 'https://attacker.example.com',
          'guidAuthKey': 'overwritten',
          'iMessageStatsSource': 'server',
          'fetchUrlPreviews': false,
        },
        save: false,
        includeAll: false,
      );
      expect(settingsSvc.settings.serverAddress.value, 'https://original.example.com');
      expect(settingsSvc.settings.guidAuthKey.value, 'keep-me');
      expect(settingsSvc.settings.iMessageStatsSource.value, 'server');
      expect(settingsSvc.settings.linkPreviewPolicy.value, LinkPreviewPolicy.never);
    });

    test('Settings.getSettings reconstructs persisted prefs written via PrefsSvc.admin', () async {
      final prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      // Empty prefs returns defaults
      expect(Settings.getSettings().userName.value, 'You');

      await prefsSvc.admin.setString('userName', 'Disk User');
      await prefsSvc.admin.setBool('autoDownload', false);
      await prefsSvc.admin.setInt('skin', Skins.Samsung.index);
      await prefsSvc.admin.setDouble('avatarScale', 1.5);
      await prefsSvc.admin.setString('customHeaders', jsonEncode({'X-Key': 'Val'}));
      await prefsSvc.admin.setString('textFieldButtons', jsonEncode(['Gif', 'Poll']));

      final loaded = Settings.getSettings();
      expect(loaded.userName.value, 'Disk User');
      expect(loaded.autoDownload.value, isFalse);
      expect(loaded.skin.value, Skins.Samsung);
      expect(loaded.avatarScale.value, 1.5);
      expect(loaded.customHeaders.value, {'X-Key': 'Val'});
      expect(loaded.textFieldButtons, [TextFieldButton.Gif, TextFieldButton.Poll]);
    });
  });

  group('SharedPreferencesService & typed action facades', () {
    test('init migrates legacy SharedPreferences values into async/cached store', () async {
      final svc = await _initMockPrefs(
        legacyInitialValues: {
          'finishedSetup': true,
          'dbVersion': 9,
          'selected-light': 'Nord Light',
        },
      );

      expect(svc.database.getFinishedSetup(), isTrue);
      expect(svc.database.getDbVersion(), 9);
      expect(svc.theme.getSelectedLightTheme(), 'Nord Light');
      expect(await svc.platform.getBool('migrationCompleted'), isTrue);
    });

    test('SharedPreferencesDatabaseActions manages versions, flags, custom path, and nullable removals', () async {
      final svc = await _initMockPrefs();
      final db = svc.database;

      expect(db.getFinishedSetup(), isFalse);
      expect(db.getDbVersion(), isNull);
      expect(db.getThemesVersion(), 0);
      expect(db.getChatlessMessageRepairDone(), isFalse);
      expect(db.shouldUseCustomPath(), isFalse);
      expect(db.getCustomPath(), isNull);
      expect(db.getServerV2MigrationsVersion(), 0);
      expect(db.getDriftMigrationComplete(), isFalse);
      expect(db.getStorageEngine(), isNull);
      expect(db.getStartFreshResyncOnly(), isFalse);

      await db.setDbVersion(12);
      await db.setThemesVersion(4);
      await db.setChatlessMessageRepairDone();
      await db.setServerV2MigrationsVersion(3);
      await db.setDriftMigrationComplete(true);
      await db.setStorageEngine('drift');
      await db.setStartFreshResyncOnly(true);
      await svc.admin.setBool('use-custom-path', true);
      await svc.admin.setString('custom-path', '/data/custom');

      expect(db.getDbVersion(), 12);
      expect(db.getThemesVersion(), 4);
      expect(db.getChatlessMessageRepairDone(), isTrue);
      expect(db.getServerV2MigrationsVersion(), 3);
      expect(db.getDriftMigrationComplete(), isTrue);
      expect(db.getStorageEngine(), 'drift');
      expect(db.getStartFreshResyncOnly(), isTrue);
      expect(db.shouldUseCustomPath(), isTrue);
      expect(db.getCustomPath(), '/data/custom');

      // Setting storageEngine to null and startFreshResyncOnly to false removes keys
      await db.setStorageEngine(null);
      await db.setStartFreshResyncOnly(false);
      await db.clearCustomPathConfig();

      expect(db.getStorageEngine(), isNull);
      expect(db.getStartFreshResyncOnly(), isFalse);
      expect(db.shouldUseCustomPath(), isFalse);
      expect(db.getCustomPath(), isNull);
      expect(svc.admin.getKeys(), isNot(contains('databaseStorageEngine')));
      expect(svc.admin.getKeys(), isNot(contains('startFreshResyncOnly')));
    });

    test('SharedPreferencesMessagingActions handles reply states, recent replies, and seen shared photos', () async {
      final svc = await _initMockPrefs();
      final msg = svc.messaging;

      // Last opened chat
      expect(msg.getLastOpenedChat(), isNull);
      await msg.setLastOpenedChat('chat-1');
      expect(msg.getLastOpenedChat(), 'chat-1');
      await msg.clearLastOpenedChat();
      expect(msg.getLastOpenedChat(), isNull);

      // Seen shared photos are scoped per address
      await msg.setSeenSharedPhoto('+15551111111', 'hash-a');
      await msg.setSeenSharedPhoto('+15552222222', 'hash-b');
      expect(msg.getSeenSharedPhoto('+15551111111'), 'hash-a');
      expect(msg.getSeenSharedPhoto('+15552222222'), 'hash-b');
      await msg.clearSeenSharedPhoto('+15551111111');
      expect(msg.getSeenSharedPhoto('+15551111111'), isNull);
      expect(msg.getSeenSharedPhoto('+15552222222'), 'hash-b');

      // Reply-to-message state
      expect(msg.loadReplyToMessageState('chat-1'), isNull);
      await msg.saveReplyToMessageState(chatGuid: 'chat-1', messageGuid: 'msg-1', messagePart: 2);
      await msg.saveReplyToMessageState(chatGuid: 'chat-2', messageGuid: 'msg-2', messagePart: 0);
      final loaded = msg.loadReplyToMessageState('chat-1');
      expect(loaded?.messageGuid, 'msg-1');
      expect(loaded?.messagePart, 2);

      // Passing null messageGuid or null messagePart clears that chat's reply state
      await msg.saveReplyToMessageState(chatGuid: 'chat-1', messageGuid: 'msg-1', messagePart: null);
      expect(msg.loadReplyToMessageState('chat-1'), isNull);
      expect(msg.loadReplyToMessageState('chat-2')?.messageGuid, 'msg-2');

      // clearAllReplyToMessageStates removes remaining reply keys without touching other prefs
      await msg.setLastOpenedChat('chat-2');
      await msg.clearAllReplyToMessageStates();
      expect(msg.loadReplyToMessageState('chat-2'), isNull);
      expect(msg.getLastOpenedChat(), 'chat-2');

      // Recent reply parsing (including text containing '/') and malformed rejections
      expect(msg.getRecentReply(), isNull);
      await msg.setRecentReply(messageGuid: 'guid-123', text: 'check https://a/b/c');
      expect(msg.getRecentReplyRaw(), 'guid-123/check https://a/b/c');
      final recent = msg.getRecentReply();
      expect(recent?.messageGuid, 'guid-123');
      expect(recent?.text, 'check https://a/b/c');

      for (final malformed in ['', 'no-divider', '/missing-guid', 'missing-text/']) {
        await svc.admin.setString('recent-reply', malformed);
        expect(msg.getRecentReply(), isNull, reason: 'expected null for "$malformed"');
      }
    });

    test('SharedPreferencesMessagingActions ranks tapbacks, enforces limits, prunes stickers, and clears chats', () async {
      final svc = await _initMockPrefs();
      final msg = svc.messaging;

      // Count usage across two chats: chat-a uses 🔥 x2 and 🎉 x1; chat-b uses 😎 x3
      await msg.addRecentTapbackEmoji('🎉', chatGuid: 'chat-a');
      await msg.addRecentTapbackEmoji('🔥', chatGuid: 'chat-a');
      await msg.addRecentTapbackEmoji('🔥', chatGuid: 'chat-a');
      await msg.addRecentTapbackEmoji('😎', chatGuid: 'chat-b');
      await msg.addRecentTapbackEmoji('😎', chatGuid: 'chat-b');
      await msg.addRecentTapbackEmoji('😎', chatGuid: 'chat-b');
      // Named tapbacks count ONLY in chat list, never in getRecentTapbackEmojis or global list
      await msg.addNamedTapback(ReactionTypes.LOVE, chatGuid: 'chat-a');
      await msg.addNamedTapback(ReactionTypes.LOVE, chatGuid: 'chat-a');
      await msg.addNamedTapback(ReactionTypes.LOVE, chatGuid: 'chat-a');

      // getChatTapbacks includes named tapbacks sorted by count descending
      expect(msg.getChatTapbacks(chatGuid: 'chat-a'), [ReactionTypes.LOVE, '🔥', '🎉']);
      // getRecentTapbackEmojis puts chat-a's emojis first (excluding named tapbacks), then global-only ones
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-a'), ['🔥', '🎉', '😎']);
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-b'), ['😎', '🔥', '🎉']);

      // Sticker tapbacks can be pruned across both global and per-chat keys
      final keepSticker = SharedPreferencesMessagingActions.stickerTapbackKey('stk-keep');
      final dropSticker = SharedPreferencesMessagingActions.stickerTapbackKey('stk-drop');
      await msg.addRecentTapbackEmoji(keepSticker, chatGuid: 'chat-a');
      await msg.addRecentTapbackEmoji(dropSticker, chatGuid: 'chat-a');
      expect(msg.getChatTapbacks(chatGuid: 'chat-a'), containsAll([keepSticker, dropSticker]));

      await msg.pruneStickerTapbacks({'stk-keep'});
      expect(msg.getChatTapbacks(chatGuid: 'chat-a'), contains(keepSticker));
      expect(msg.getChatTapbacks(chatGuid: 'chat-a'), isNot(contains(dropSticker)));
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-b'), contains(keepSticker));
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-b'), isNot(contains(dropSticker)));

      // Per-chat limit (14) keeps newly added emoji and drops the least-used overflow
      for (int i = 0; i < 16; i++) {
        await msg.addRecentTapbackEmoji('e$i', chatGuid: 'chat-limit');
      }
      final capped = msg.getChatTapbacks(chatGuid: 'chat-limit');
      expect(capped, hasLength(14));
      expect(capped, contains('e15'), reason: 'newly used emoji must not be evicted when list is full');

      // clearChat only removes that chat's tapbacks and clears lastOpenedChat only if it matches
      await msg.setLastOpenedChat('chat-a');
      await msg.clearChat('chat-b');
      expect(msg.getChatTapbacks(chatGuid: 'chat-b'), isEmpty);
      expect(msg.getLastOpenedChat(), 'chat-a');
      await msg.clearChat('chat-a');
      expect(msg.getChatTapbacks(chatGuid: 'chat-a'), isEmpty);
      expect(msg.getLastOpenedChat(), isNull);
      // Global list still retains previously counted emojis
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-new'), isNotEmpty);

      // clearAllChats wipes every remaining chat tapback key and lastOpenedChat
      await msg.setLastOpenedChat('chat-limit');
      await msg.clearAllChats();
      expect(msg.getChatTapbacks(chatGuid: 'chat-limit'), isEmpty);
      expect(msg.getLastOpenedChat(), isNull);

      // Corrupt JSON in tapback-emoji-usage degrades to empty list without throwing
      await svc.admin.setString('tapback-emoji-usage', '{corrupt');
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-new'), isEmpty);
      await svc.admin.setString('tapback-emoji-usage', jsonEncode([{'e': 123, 'n': 'bad', 't': null}]));
      expect(msg.getRecentTapbackEmojis(chatGuid: 'chat-new'), isEmpty);
    });

    test('SharedPreferencesThemeActions handles selected and previous light/dark themes independently', () async {
      final svc = await _initMockPrefs();
      final theme = svc.theme;

      expect(theme.getSelectedLightTheme(), isNull);
      expect(theme.getSelectedDarkTheme(), isNull);

      await theme.setSelectedThemes(lightTheme: 'Nord Light', darkTheme: 'OLED Dark');
      expect(theme.getSelectedLightTheme(), 'Nord Light');
      expect(theme.getSelectedDarkTheme(), 'OLED Dark');

      // Partial update touches only the provided side
      await theme.setSelectedThemes(lightTheme: 'Solarized Light');
      expect(theme.getSelectedLightTheme(), 'Solarized Light');
      expect(theme.getSelectedDarkTheme(), 'OLED Dark');

      await theme.setSelectedDarkTheme('Dracula');
      expect(theme.getSelectedDarkTheme(), 'Dracula');

      await theme.setPreviousThemes(lightTheme: 'Old Light', darkTheme: 'Old Dark');
      expect(theme.getPreviousLightTheme(), 'Old Light');
      expect(theme.getPreviousDarkTheme(), 'Old Dark');

      await theme.clearPreviousLightTheme();
      expect(theme.getPreviousLightTheme(), isNull);
      expect(theme.getPreviousDarkTheme(), 'Old Dark');

      await theme.clearPreviousDarkTheme();
      expect(theme.getPreviousDarkTheme(), isNull);
    });

    test('SharedPreferencesServerActions parses apiVersions, clears empty buildVersion, and preserves partial updates', () async {
      final svc = await _initMockPrefs();
      final server = svc.server;

      expect(server.getMacOSVersion(), isNull);
      expect(server.getApiVersions(), isNull);
      expect(server.getServerBuildVersion(), isNull);
      expect(server.hasSeenPrivateApiEnableTip(), isFalse);

      await server.setServerDetails(
        macOSVersion: 26,
        macOSMinorVersion: 1,
        serverVersion: '2.0.0',
        serverVersionCode: 300,
        apiVersions: [1, 2],
        serverBuildVersion: '2.0.0-beta.5',
      );
      expect(server.getMacOSVersion(), 26);
      expect(server.getMacOSMinorVersion(), 1);
      expect(server.getServerVersion(), '2.0.0');
      expect(server.getServerVersionCode(), 300);
      expect(server.getApiVersions(), [1, 2]);
      expect(server.getServerBuildVersion(), '2.0.0-beta.5');

      // Switching to a server without buildVersion saves "" and reads back as null, preserving other fields
      await server.setServerDetails(serverBuildVersion: '');
      expect(server.getServerBuildVersion(), isNull);
      expect(server.getServerVersion(), '2.0.0');

      // Non-integer entries in stored apiVersions list are skipped cleanly
      await svc.i.setStringList('server-api-versions', ['1', 'bad', '2', '']);
      expect(server.getApiVersions(), [1, 2]);

      await server.markPrivateApiEnableTipShown();
      expect(server.hasSeenPrivateApiEnableTip(), isTrue);

      await server.setServerUpdateCheckVersion('2.1.0');
      expect(server.getServerUpdateCheckVersion(), '2.1.0');

      await server.setClientUpdateCheckCode('96');
      expect(server.getClientUpdateCheckCode(), '96');
    });

    test('SharedPreferencesNetworkActions and SharedPreferencesAdminActions manage raw values and clearAll', () async {
      final svc = await _initMockPrefs();

      expect(svc.network.getCustomHeadersJson(), isNull);
      await svc.network.setCustomHeadersJson('{"X-Api":"1"}');
      expect(svc.network.getCustomHeadersJson(), '{"X-Api":"1"}');

      await svc.admin.setBool('kBool', true);
      await svc.admin.setInt('kInt', 42);
      await svc.admin.setDouble('kDouble', 3.14);
      await svc.admin.setString('kStr', 'hello');

      expect(svc.admin.get('kBool'), isTrue);
      expect(svc.admin.get('kInt'), 42);
      expect(svc.admin.get('kDouble'), 3.14);
      expect(svc.admin.get('kStr'), 'hello');
      expect(svc.admin.getKeys(), containsAll(['kBool', 'kInt', 'kDouble', 'kStr', 'customHeaders']));

      await svc.admin.remove('kInt');
      expect(svc.admin.get('kInt'), isNull);

      await svc.admin.clearAll();
      expect(svc.admin.getKeys(), isEmpty);
    });
  });
}
