import 'dart:convert';

import 'package:bluebubbles/app/components/wallpaper/chat_wallpaper_type.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

Handle _makeHandle(
  int id,
  String address, {
  String? formatted,
  String? firstName,
  String? lastName,
  String? displayName,
  String service = 'iMessage',
}) {
  final contacts = (displayName != null || firstName != null)
      ? [
          ContactV2(
            id: id * 10,
            nativeContactId: 'native-$id',
            displayName: displayName ?? '$firstName ${lastName ?? ''}'.trim(),
            firstName: firstName,
            lastName: lastName,
            isNative: true,
          ),
        ]
      : <ContactV2>[];
  return Handle(
    id: id,
    address: address,
    formattedAddress: formatted,
    service: service,
    contacts: contacts,
  );
}

void main() {
  late SettingsService settingsSvc;
  late HandleService handleSvc;

  setUp(() async {
    await GetIt.I.reset();
    setCapabilitiesForTesting(PlatformCapabilities.web());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    handleSvc = HandleService();

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    handleSvc.init();
  });

  tearDown(() async {
    handleSvc.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  group('ChatState initial state & getters', () {
    test('hydrates all observables from Chat model including wallpaper, theme, drafts, and deduplicated people', () {
      final t1 = DateTime.utc(2026, 2, 1, 10, 0);
      final tDelivered = DateTime.utc(2026, 2, 1, 10, 1);
      final aliceIm = _makeHandle(1, '+15551112222', formatted: '+1 (555) 111-2222', firstName: 'Alice', lastName: 'Ng');
      // Merged SMS handle with the same address should collapse to 1 person
      final aliceSms = _makeHandle(2, '+15551112222', formatted: '+1 (555) 111-2222', firstName: 'Alice', lastName: 'Ng', service: 'SMS');

      final latest = Message(
        id: 50,
        guid: 'msg-50',
        text: 'On my way',
        isFromMe: true,
        dateCreated: t1,
        dateDelivered: tDelivered,
      );

      final chat = Chat(
        id: 9,
        guid: 'iMessage;-;+15551112222',
        chatIdentifier: '+15551112222',
        style: 45,
        isPinned: true,
        pinIndex: 2,
        isArchived: true,
        hasUnreadMessage: true,
        muteType: ChatMuteType.mute.key,
        muteArgs: null,
        displayName: null,
        customAvatarPath: '/avatars/chat9.jpg',
        customBackgroundPath: '/bg/old.png',
        customThemeLight: 'Nord Light',
        customThemeDark: 'OLED Dark',
        wallpaperType: ChatWallpaperType.dynamic.name,
        dynamicWallpaperId: 'aurora',
        dynamicWallpaperConfig: jsonEncode({'speed': 1.5, 'palette': 'night'}),
        textFieldText: 'Half typed draft',
        textFieldRuns: '[{"start":0,"end":4}]',
        textFieldAttachments: ['/tmp/a.png'],
        autoSendReadReceipts: true,
        autoSendTypingIndicators: false,
        lockChatName: true,
        lockChatIcon: true,
        lastReadMessageGuid: 'msg-49',
        dateDeleted: DateTime.utc(2026, 2, 2),
        latestMessage: latest,
        handles: [aliceIm, aliceSms],
      );

      settingsSvc.settings.redactedMode.value = false;
      settingsSvc.settings.hideAttachments.value = true;

      final state = ChatState(chat, resolvedBackgroundPath: '/bg/resolved.png');
      addTearDown(state.dispose);

      expect(state.isPinned.value, isTrue);
      expect(state.pinIndex.value, 2);
      expect(state.isArchived.value, isTrue);
      expect(state.hasUnreadMessage.value, isTrue);
      expect(state.muteType.value, 'mute');
      expect(state.isMuted, isTrue);
      expect(state.customAvatarPath.value, '/avatars/chat9.jpg');
      expect(state.customBackgroundPath.value, '/bg/resolved.png');
      expect(state.customThemeLight.value, 'Nord Light');
      expect(state.customThemeDark.value, 'OLED Dark');
      expect(state.themeVersion.value, 0);
      expect(state.wallpaperType.value, ChatWallpaperType.dynamic);
      expect(state.dynamicWallpaperId.value, 'aurora');
      expect(state.dynamicWallpaperConfig.value, {'speed': 1.5, 'palette': 'night'});
      expect(state.hasCustomWallpaper, isTrue);
      expect(state.textFieldText.value, 'Half typed draft');
      expect(state.textFieldRuns.value, '[{"start":0,"end":4}]');
      expect(state.textFieldAttachments, ['/tmp/a.png']);
      expect(state.autoSendReadReceipts.value, isTrue);
      expect(state.autoSendTypingIndicators.value, isFalse);
      expect(state.lockChatName.value, isTrue);
      expect(state.lockChatIcon.value, isTrue);
      expect(state.lastReadMessageGuid.value, 'msg-49');
      expect(state.dateDeleted.value, DateTime.utc(2026, 2, 2));
      expect(state.latestMessage.value?.guid, 'msg-50');
      expect(state.latestMessageStatus.value, MessageStatusIndicator.DELIVERED);
      expect(state.subtitle.value, 'On my way');
      expect(state.participants.length, 1);
      expect(state.title.value, 'Alice Ng');
      expect(state.chatCreatorSubtitle.value, '+1 (555) 111-2222');
      expect(state.shouldHideAttachments.value, isFalse);
      expect(state.showTypingIndicator.value, isFalse);
      expect(state.isChatActive, isFalse);
    });

    test('latestMessageStatus is NONE for incoming messages and updates on receipt changes for same GUID', () {
      final incoming = Message(
        id: 1,
        guid: 'm-in',
        text: 'Hello',
        isFromMe: false,
        dateCreated: DateTime.utc(2026, 2, 1, 10, 0),
        dateRead: DateTime.utc(2026, 2, 1, 10, 1),
      );
      final chat = Chat(guid: 'iMessage;-;+15550001111', style: 45, latestMessage: incoming);
      final state = ChatState(chat);
      addTearDown(state.dispose);

      expect(state.latestMessageStatus.value, MessageStatusIndicator.NONE);

      final sent = Message(
        id: 2,
        guid: 'm-out',
        text: 'Hi back',
        isFromMe: true,
        dateCreated: DateTime.utc(2026, 2, 1, 10, 2),
      );
      state.updateLatestMessageInternal(sent);
      expect(state.latestMessageStatus.value, MessageStatusIndicator.SENT);

      // Same GUID receives read receipt -> status transitions without GUID change
      final read = sent.copyWith(dateRead: DateTime.utc(2026, 2, 1, 10, 3));
      state.updateLatestMessageInternal(read);
      expect(state.latestMessageStatus.value, MessageStatusIndicator.READ);
    });
  });

  group('ChatState title computation', () {
    test('computes titles for 1:1 DMs, business chats, custom displayName, and groups of 0..5+ participants', () {
      // 1:1 without contact falls back to formatted address
      final rawHandle = _makeHandle(10, '+15559990000', formatted: '+1 (555) 999-0000');
      final dmRaw = ChatState(Chat(guid: 'iMessage;-;+15559990000', style: 45, handles: [rawHandle]));
      addTearDown(dmRaw.dispose);
      expect(dmRaw.title.value, '+1 (555) 999-0000');

      // Custom displayName overrides participant names
      final namedGroup = ChatState(
        Chat(
          guid: 'iMessage;+;grp-named',
          style: 43,
          displayName: 'Weekend Trip',
          handles: [
            _makeHandle(11, '+1111', firstName: 'Amy'),
            _makeHandle(12, '+2222', firstName: 'Ben'),
          ],
        ),
      );
      addTearDown(namedGroup.dispose);
      expect(namedGroup.title.value, 'Weekend Trip');
      expect(namedGroup.chatCreatorSubtitle.value, 'Amy & Ben');

      // Business chat with 0 participants
      final biz = ChatState(Chat(guid: 'iMessage;-;urn:biz:1234', chatIdentifier: 'urn:biz:1234', style: 43));
      addTearDown(biz.dispose);
      expect(biz.title.value, 'Business Chat');

      // Group with 0 participants falls back to chatIdentifier
      final emptyGrp = ChatState(Chat(guid: 'iMessage;+;empty', chatIdentifier: 'chat12345', style: 43));
      addTearDown(emptyGrp.dispose);
      expect(emptyGrp.title.value, 'chat12345');

      // Group with 4 participants
      final g4 = ChatState(
        Chat(
          guid: 'iMessage;+;g4',
          style: 43,
          handles: [
            _makeHandle(21, '+1', firstName: 'Ann'),
            _makeHandle(22, '+2', firstName: 'Bob'),
            _makeHandle(23, '+3', firstName: 'Cal'),
            _makeHandle(24, '+4', firstName: 'Dan'),
          ],
        ),
      );
      addTearDown(g4.dispose);
      expect(g4.title.value, 'Ann, Bob, Cal & Dan');

      // Group with 5 participants truncates to "A, B, C & 2 others"
      final g5 = ChatState(
        Chat(
          guid: 'iMessage;+;g5',
          style: 43,
          handles: [
            _makeHandle(31, '+11', firstName: 'Ann'),
            _makeHandle(32, '+12', firstName: 'Bob'),
            _makeHandle(33, '+13', firstName: 'Cal'),
            _makeHandle(34, '+14', firstName: 'Dan'),
            _makeHandle(35, '+15', firstName: 'Eve'),
          ],
        ),
      );
      addTearDown(g5.dispose);
      expect(g5.title.value, 'Ann, Bob, Cal & 2 others');
    });
  });

  group('ChatState updateFromChat & draft/participant preservation', () {
    test('updates observables and merges into Chat while preserving drafts, latestMessage, and participants when omitted', () {
      final h1 = _makeHandle(41, '+15551110001', firstName: 'Maya', lastName: 'Lin');
      final m1 = Message(
        id: 100,
        guid: 'm-100',
        text: 'Existing preview',
        isFromMe: false,
        dateCreated: DateTime.utc(2026, 3, 1, 9, 0),
      );
      final chat = Chat(
        id: 1,
        guid: 'iMessage;-;+15551110001',
        style: 45,
        handles: [h1],
        latestMessage: m1,
        textFieldText: 'Unsaved user draft',
        textFieldRuns: '[{"r":1}]',
        textFieldAttachments: ['/local/pic.jpg'],
        customBackgroundPath: '/bg/keep.jpg',
      );

      final state = ChatState(chat);
      addTearDown(state.dispose);

      var participantListEvents = 0;
      final sub = state.participants.listen((_) => participantListEvents++);
      addTearDown(sub.cancel);

      // Bare DB update: no latestMessage, no handles, empty draft fields on incoming model
      final bareUpdate = Chat(
        id: 1,
        guid: chat.guid,
        style: 45,
        isPinned: true,
        pinIndex: 0,
        hasUnreadMessage: true,
        isArchived: true,
        muteType: ChatMuteType.temporaryMute.key,
        muteArgs: '2099-01-01T00:00:00.000',
        customThemeLight: 'Solarized',
        customThemeDark: 'Dracula',
        lockChatName: true,
        lockChatIcon: true,
        autoSendReadReceipts: false,
        autoSendTypingIndicators: true,
        lastReadMessageGuid: 'm-100',
        handles: const [],
        latestMessage: null,
        textFieldText: null,
        textFieldAttachments: const [],
      );

      state.updateFromChat(bareUpdate);

      // Updated observables + underlying chat merge
      expect(state.isPinned.value, isTrue);
      expect(state.pinIndex.value, 0);
      expect(state.hasUnreadMessage.value, isTrue);
      expect(state.isArchived.value, isTrue);
      expect(state.muteType.value, ChatMuteType.temporaryMute.key);
      expect(state.muteArgs.value, '2099-01-01T00:00:00.000');
      expect(state.customThemeLight.value, 'Solarized');
      expect(state.customThemeDark.value, 'Dracula');
      expect(state.themeVersion.value, 2);
      expect(state.lockChatName.value, isTrue);
      expect(state.lockChatIcon.value, isTrue);
      expect(state.autoSendReadReceipts.value, isFalse);
      expect(state.autoSendTypingIndicators.value, isTrue);
      expect(state.lastReadMessageGuid.value, 'm-100');
      expect(state.chat.isPinned, isTrue);
      expect(state.chat.customBackgroundPath, '/bg/keep.jpg');
      expect(state.customBackgroundPath.value, '/bg/keep.jpg');

      // Preserved: existing latestMessage, subtitle, drafts, and participants!
      expect(state.latestMessage.value?.guid, 'm-100');
      expect(state.subtitle.value, 'Existing preview');
      expect(state.textFieldText.value, 'Unsaved user draft');
      expect(state.textFieldRuns.value, '[{"r":1}]');
      expect(state.textFieldAttachments, ['/local/pic.jpg']);
      expect(state.participants.length, 1);
      expect(state.title.value, 'Maya Lin');
      expect(participantListEvents, 0, reason: 'Unchanged participants must not trigger RxList rebuild storm');

      // Now incoming update carries a newer latestMessage
      final m2 = Message(
        id: 101,
        guid: 'm-101',
        text: 'Fresh message',
        isFromMe: true,
        dateCreated: DateTime.utc(2026, 3, 1, 9, 5),
      );
      state.updateFromChat(Chat(id: 1, guid: chat.guid, style: 45, handles: [h1], latestMessage: m2));
      expect(state.latestMessage.value?.guid, 'm-101');
      expect(state.latestMessageStatus.value, MessageStatusIndicator.SENT);
      expect(state.subtitle.value, 'Fresh message');
      expect(state.chat.latestMessageId, 101);
      expect(state.chat.latestMessageDate, DateTime.utc(2026, 3, 1, 9, 5));
    });

    test('zero unredacted PII flash occurs during updateFromChat while redacted mode is active', () {
      settingsSvc.settings.redactedMode.value = true;
      settingsSvc.settings.hideContactInfo.value = true;
      settingsSvc.settings.hideMessageContent.value = true;
      settingsSvc.settings.generateFakeAvatars.value = true;
      settingsSvc.settings.hideAttachments.value = true;

      final h1 = _makeHandle(51, '+15557778888', firstName: 'Secret', lastName: 'Person');
      final initialMsg = Message(
        id: 1,
        guid: 'm1',
        text: 'Top secret bank pin 1234',
        isFromMe: false,
        dateCreated: DateTime.utc(2026, 3, 1, 10, 0),
      );
      final chat = Chat(
        id: 10,
        guid: 'iMessage;+;secret-group',
        style: 43,
        displayName: 'Confidential Board',
        customAvatarPath: '/avatars/secret.jpg',
        handles: [h1],
        latestMessage: initialMsg,
      );

      final state = ChatState(chat);
      addTearDown(state.dispose);

      expect(state.title.value, chat.fakeName);
      expect(state.displayName.value, chat.fakeName);
      expect(state.chatCreatorSubtitle.value, '');
      expect(state.customAvatarPath.value, isNull);
      expect(state.shouldHideAttachments.value, isTrue);
      expect(state.subtitle.value, isNot(contains('1234')));

      // Record EVERY emission on every sensitive Rx field during updateFromChat
      final seenTitles = <String?>[];
      final seenDisplayNames = <String?>[];
      final seenCreatorSubtitles = <String?>[];
      final seenSubtitles = <String?>[];
      final seenAvatars = <String?>[];

      final subs = [
        state.title.listen(seenTitles.add),
        state.displayName.listen(seenDisplayNames.add),
        state.chatCreatorSubtitle.listen(seenCreatorSubtitles.add),
        state.subtitle.listen(seenSubtitles.add),
        state.customAvatarPath.listen(seenAvatars.add),
      ];
      addTearDown(() async {
        for (final s in subs) {
          await s.cancel();
        }
      });

      final h2 = _makeHandle(52, '+15556667777', firstName: 'Another', lastName: 'VIP');
      final newMsg = Message(
        id: 2,
        guid: 'm2',
        text: 'SSN is 999-00-1111',
        isFromMe: false,
        dateCreated: DateTime.utc(2026, 3, 1, 10, 5),
      );

      state.updateFromChat(
        Chat(
          id: 10,
          guid: chat.guid,
          style: 43,
          displayName: 'Private Merger',
          customAvatarPath: '/avatars/merger.jpg',
          handles: [h1, h2],
          latestMessage: newMsg,
        ),
      );

      // Zero unredacted flashes!
      expect(seenTitles.any((v) => v != null && (v.contains('Private Merger') || v.contains('Secret') || v.contains('VIP'))), isFalse);
      expect(seenDisplayNames.any((v) => v == 'Private Merger'), isFalse);
      expect(seenCreatorSubtitles.any((v) => v != null && (v.contains('Secret') || v.contains('Another'))), isFalse);
      expect(seenSubtitles.any((v) => v != null && v.contains('999-00-1111')), isFalse);
      expect(seenAvatars.any((v) => v == '/avatars/merger.jpg'), isFalse);

      // Underlying chat has the new real values, so turning redaction OFF restores them cleanly
      settingsSvc.settings.redactedMode.value = false;
      state.unredactFields();

      expect(state.displayName.value, 'Private Merger');
      expect(state.title.value, 'Private Merger');
      expect(state.customAvatarPath.value, '/avatars/merger.jpg');
      expect(state.subtitle.value, 'SSN is 999-00-1111');
      expect(state.shouldHideAttachments.value, isFalse);

      // Re-enabling redaction reuses the exact same cached fake name
      settingsSvc.settings.redactedMode.value = true;
      state.redactFields();
      expect(state.title.value, chat.fakeName);
    });
  });

  group('ChatState reactive controls, drafts, and lifecycle', () {
    test('showTypingIndicator, active/alive/covered, sendProgress, and draft setters update reactively', () {
      final state = ChatState(Chat(guid: 'iMessage;-;+15550009999', style: 45));
      addTearDown(state.dispose);

      final typingHistory = <bool>[];
      final typingSub = state.showTypingIndicator.listen(typingHistory.add);
      addTearDown(typingSub.cancel);

      state.updateShowTypingIndicatorInternal(true);
      state.updateShowTypingIndicatorInternal(true); // duplicate suppressed by setIfChanged
      state.updateShowTypingIndicatorInternal(false);
      expect(typingHistory, [true, false]);

      // Active lifecycle requires active && alive && !covered
      state.updateActiveAndAliveInternal(true);
      expect(state.isChatActive, isTrue);
      state.updateCoveredInternal(true);
      expect(state.isChatActive, isFalse);
      state.updateCoveredInternal(false);
      expect(state.isChatActive, isTrue);
      state.updateAliveInternal(false);
      expect(state.isChatActive, isFalse);
      state.updateAliveInternal(true);
      state.updateActiveInternal(false);
      expect(state.isChatActive, isFalse);

      // Send progress
      state.updateSendProgressInternal(0.5);
      expect(state.sendProgress.value, 0.5);

      // Draft updates & attachment equality guard
      var attEvents = 0;
      final attSub = state.textFieldAttachments.listen((_) => attEvents++);
      addTearDown(attSub.cancel);

      state.updateTextFieldTextInternal('Hello world', '[{"bold":true}]');
      expect(state.textFieldText.value, 'Hello world');
      expect(state.textFieldRuns.value, '[{"bold":true}]');

      state.updateTextFieldAttachmentsInternal(['/a.jpg', '/b.jpg']);
      state.updateTextFieldAttachmentsInternal(['/a.jpg', '/b.jpg']); // identical list ignored
      state.updateTextFieldAttachmentsInternal(['/a.jpg']);
      expect(attEvents, 2);
      expect(state.textFieldAttachments, ['/a.jpg']);
    });

    test('dispose() detaches participant ever() workers so later handle updates no longer mutate ChatState', () async {
      final h = _makeHandle(70, '+15551234567', formatted: '+1 (555) 123-4567');
      final chat = Chat(guid: 'iMessage;-;+15551234567', style: 45, handles: [h]);
      final state = ChatState(chat);

      expect(state.title.value, '+1 (555) 123-4567');

      // Before dispose: updating handle contact refreshes ChatState.title
      handleSvc.updateHandleStates([
        _makeHandle(70, '+15551234567', formatted: '+1 (555) 123-4567', firstName: 'Grace', lastName: 'Hopper'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(state.title.value, 'Grace Hopper');

      // After dispose: worker is torn down so subsequent handle updates do not fire on this ChatState
      state.dispose();
      handleSvc.updateHandleStates([
        _makeHandle(70, '+15551234567', formatted: '+1 (555) 123-4567', firstName: 'Ada', lastName: 'Lovelace'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(state.title.value, 'Grace Hopper');
    });
  });

  group('Mute predicates on ChatState and Chat', () {
    test('ChatState.isMuted is true only for full mute, not temporary/individual/textDetection', () {
      final state = ChatState(Chat(guid: 'iMessage;-;+1555', style: 45));
      addTearDown(state.dispose);

      expect(state.isMuted, isFalse);

      state.updateMutedInternal(ChatMuteType.mute.key, null);
      expect(state.isMuted, isTrue);

      state.updateMutedInternal(ChatMuteType.temporaryMute.key, DateTime.now().add(const Duration(hours: 1)).toIso8601String());
      expect(state.isMuted, isFalse);

      state.updateMutedInternal(ChatMuteType.muteIndividuals.key, '+15551112222');
      expect(state.isMuted, isFalse);

      state.updateMutedInternal(ChatMuteType.textDetection.key, 'urgent');
      expect(state.isMuted, isFalse);

      state.updateMutedInternal(null, null);
      expect(state.isMuted, isFalse);
    });

    test('Chat.shouldMuteNotification enforces mute, temporaryMute, muteIndividuals, textDetection, and globalTextDetection', () {
      final alice = Handle(address: '+15551111111');
      final bob = Handle(address: '+15552222222');
      final msgFromAlice = Message(text: 'Hey team, URGENT deploy', handle: alice);
      final msgFromBob = Message(text: 'Lunch plans?', handle: bob);

      // Unmuted
      final unmuted = Chat(guid: 'c1');
      expect(unmuted.shouldMuteNotification(msgFromAlice), isFalse);

      // Full mute
      final fullMute = Chat(guid: 'c2', muteType: ChatMuteType.mute.key);
      expect(fullMute.shouldMuteNotification(msgFromAlice), isTrue);

      // Temporary mute: future timestamp mutes, past or malformed does not
      final tempFuture = Chat(
        guid: 'c3',
        muteType: ChatMuteType.temporaryMute.key,
        muteArgs: DateTime.now().toLocal().add(const Duration(hours: 2)).toIso8601String(),
      );
      expect(tempFuture.shouldMuteNotification(msgFromAlice), isTrue);

      final tempPast = Chat(
        guid: 'c4',
        muteType: ChatMuteType.temporaryMute.key,
        muteArgs: DateTime.now().toLocal().subtract(const Duration(minutes: 5)).toIso8601String(),
      );
      expect(tempPast.shouldMuteNotification(msgFromAlice), isFalse);

      final tempInvalid = Chat(guid: 'c5', muteType: ChatMuteType.temporaryMute.key, muteArgs: 'not-a-date');
      expect(tempInvalid.shouldMuteNotification(msgFromAlice), isFalse);

      // Mute individuals: only mutes messages from listed addresses
      final muteIndiv = Chat(
        guid: 'c6',
        muteType: ChatMuteType.muteIndividuals.key,
        muteArgs: '+15551111111,+15553333333',
      );
      expect(muteIndiv.shouldMuteNotification(msgFromAlice), isTrue);
      expect(muteIndiv.shouldMuteNotification(msgFromBob), isFalse);

      // Text detection: mutes UNLESS a keyword matches (case-insensitive, trimmed)
      final textDetect = Chat(
        guid: 'c7',
        muteType: ChatMuteType.textDetection.key,
        muteArgs: ' urgent , alert ',
      );
      expect(textDetect.shouldMuteNotification(msgFromAlice), isFalse);
      expect(textDetect.shouldMuteNotification(msgFromBob), isTrue);

      // Global text detection takes precedence even over unmuted chats
      settingsSvc.settings.globalTextDetection.value = 'deploy, pager';
      expect(unmuted.shouldMuteNotification(msgFromAlice), isFalse);
      expect(unmuted.shouldMuteNotification(msgFromBob), isTrue);
    });
  });
}
