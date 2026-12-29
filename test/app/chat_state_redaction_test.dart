import 'dart:io';

import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/ui/handle_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  late Directory tempDir;
  late SettingsService settingsService;
  late HandleService handleService;
  late FilesystemService filesystemService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bb_chat_state_redaction_');
    await GetIt.I.reset();

    settingsService = SettingsService()..settings = Settings();
    filesystemService = FilesystemService()..appDocDir = tempDir;
    handleService = HandleService();

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    GetIt.I.registerSingleton<SettingsService>(settingsService);
    GetIt.I.registerSingleton<FilesystemService>(filesystemService);
    GetIt.I.registerSingleton<HandleService>(handleService);

    handleService.init();
  });

  tearDown(() async {
    handleService.close();
    await GetIt.I.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ({Chat chat, Handle mom, Handle john}) createUnnamedGroup() {
    final mom = Handle(
      id: 1,
      address: '+15550001111',
      formattedAddress: '+1 (555) 000-1111',
      contacts: [ContactV2(id: 10, nativeContactId: 'c-mom', displayName: 'Mom', firstName: 'Mom', isNative: true)],
    );
    final john = Handle(
      id: 2,
      address: '+15550002222',
      formattedAddress: '+1 (555) 000-2222',
      contacts: [
        ContactV2(
          id: 11,
          nativeContactId: 'c-john',
          displayName: 'John Smith',
          firstName: 'John',
          lastName: 'Smith',
          isNative: true,
        ),
      ],
    );
    final chat = Chat(
      id: 100,
      guid: 'iMessage;+;group-mom-john',
      chatIdentifier: 'group-mom-john',
      style: 43, // group chat
      displayName: null,
      handles: [mom, john],
    );
    return (chat: chat, mom: mom, john: john);
  }

  test('unnamed group title restores cleanly after redacted mode ON -> OFF (HandleService before ChatState)', () async {
    // Seed John into HandleService BEFORE Mom so Mom is iterated last during unredaction —
    // the exact ordering that previously left Mom stuck on her fake name.
    final data = createUnnamedGroup();
    handleService.getOrCreateHandleState(data.john);
    handleService.getOrCreateHandleState(data.mom);

    final chatState = ChatState(data.chat);
    // Simulate ChatsService's redactedMode listener registered AFTER HandleService.
    final chatSub = settingsService.settings.redactedMode.listen((enabled) {
      if (enabled) {
        chatState.redactFields();
      } else {
        chatState.unredactFields();
      }
    });

    try {
      expect(chatState.title.value, 'Mom & John');
      expect(chatState.chatCreatorSubtitle.value, 'Mom & John');

      // Enable redacted mode with hideContactInfo.
      settingsService.settings.hideContactInfo.value = true;
      settingsService.settings.redactedMode.value = true;
      await Future<void>.delayed(Duration.zero);

      // Group title should be the chat's single fake name, NOT clobbered into "FakeA & FakeB".
      expect(chatState.title.value, data.chat.fakeName);
      expect(chatState.chatCreatorSubtitle.value, '');

      // Disable redacted mode.
      settingsService.settings.redactedMode.value = false;
      await Future<void>.delayed(Duration.zero);

      expect(chatState.chatCreatorSubtitle.value, 'Mom & John');
      expect(chatState.title.value, 'Mom & John');
    } finally {
      await chatSub.cancel();
      chatState.dispose();
    }
  });

  test('unnamed group title restores cleanly when ChatsService unredacts BEFORE HandleService', () async {
    // Re-register HandleService AFTER setting up the chat listener so ChatsService fires first.
    handleService.close();
    GetIt.I.unregister<HandleService>();

    final freshHandleService = HandleService();
    GetIt.I.registerSingleton<HandleService>(freshHandleService);

    final data = createUnnamedGroup();
    freshHandleService.getOrCreateHandleState(data.john);
    freshHandleService.getOrCreateHandleState(data.mom);

    final chatState = ChatState(data.chat);
    final chatSub = settingsService.settings.redactedMode.listen((enabled) {
      if (enabled) {
        chatState.redactFields();
      } else {
        chatState.unredactFields();
      }
    });

    // Now initialize HandleService so its redactedMode listener fires AFTER chatSub.
    freshHandleService.init();

    try {
      settingsService.settings.hideContactInfo.value = true;
      settingsService.settings.redactedMode.value = true;
      await Future<void>.delayed(Duration.zero);

      expect(chatState.title.value, data.chat.fakeName);
      expect(chatState.chatCreatorSubtitle.value, '');

      settingsService.settings.redactedMode.value = false;
      await Future<void>.delayed(Duration.zero);

      expect(chatState.chatCreatorSubtitle.value, 'Mom & John');
      expect(chatState.title.value, 'Mom & John');
    } finally {
      await chatSub.cancel();
      chatState.dispose();
      freshHandleService.close();
      // Restore handleService for tearDown
      handleService = HandleService();
      GetIt.I.unregister<HandleService>();
      GetIt.I.registerSingleton<HandleService>(handleService);
    }
  });

  test('hideNamesForReactions does not blank out unnamed group chat titles', () async {
    final data = createUnnamedGroup();
    final chatState = ChatState(data.chat);

    try {
      expect(chatState.title.value, 'Mom & John');

      settingsService.settings.hideNamesForReactions.value = true;
      await Future<void>.delayed(Duration.zero);

      // Reaction display names are hidden, but group chat title stays intact.
      expect(handleService.getHandleState(data.mom.id!)?.reactionDisplayName.value, isNull);
      expect(chatState.title.value, 'Mom & John');
      expect(chatState.chatCreatorSubtitle.value, 'Mom & John');
    } finally {
      chatState.dispose();
    }
  });

  test('participant contact name updates still refresh title after updateFromChat replaces participants', () async {
    final data = createUnnamedGroup();
    final chatState = ChatState(data.chat);

    try {
      final third = Handle(
        id: 3,
        address: '+15550003333',
        formattedAddress: '+1 (555) 000-3333',
      );
      final updatedChat = Chat(
        id: data.chat.id,
        guid: data.chat.guid,
        chatIdentifier: data.chat.chatIdentifier,
        style: 43,
        handles: [data.mom, data.john, third],
      );
      chatState.updateFromChat(updatedChat);
      expect(chatState.title.value, 'Mom, John & +1 (555) 000-3333');

      // Contact sync resolves a name for the third participant.
      handleService.updateHandleStates([
        Handle(
          id: 3,
          address: '+15550003333',
          formattedAddress: '+1 (555) 000-3333',
          contacts: [
            ContactV2(id: 12, nativeContactId: 'c-alex', displayName: 'Alex Rivera', firstName: 'Alex', isNative: true),
          ],
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(chatState.chatCreatorSubtitle.value, 'Mom, John & Alex');
      expect(chatState.title.value, 'Mom, John & Alex');
    } finally {
      chatState.dispose();
    }
  });
}
