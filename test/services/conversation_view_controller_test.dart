import 'dart:async';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/helpers/text_field_match_helper.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/services/ui/chat/send_data.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FakePlayer extends Fake implements Player {
  int pauseCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _FakeVideoController extends Fake implements VideoController {
  _FakeVideoController(this._player);

  final _FakePlayer _player;

  @override
  Player get player => _player;
}

class _FakePlayerController extends Fake implements PlayerController {
  int pauseCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> pausePlayer() async {
    pauseCalls++;
  }

  @override
  void dispose() {
    disposeCalls++;
  }
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late SettingsService settingsSvc;
  late SharedPreferencesService prefsSvc;
  late ChatsService chatsSvc;
  late HandleService handleSvc;
  late CustomGroupsService customGroupsSvc;
  late FilesystemService filesystemSvc;
  late Chat iMessageChat;
  late Chat smsChat;

  setUp(() async {
    await GetIt.I.reset();
    Get.reset();
    Get.testMode = true;
    MentionTextEditingController.richClipboard = null;
    setCapabilitiesForTesting(PlatformCapabilities.web());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.settings.spellcheck.value = false;
    settingsSvc.settings.replaceEmoticonsWithEmoji.value = false;
    settingsSvc.initCompleted.complete();
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    filesystemSvc = FilesystemService();
    GetIt.I.registerSingleton<FilesystemService>(filesystemSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    GetIt.I.registerSingleton<EventDispatcher>(EventDispatcher());

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    final aliceHandle = await HandleRepo.upsertHandle(
      Handle(
        address: '+15551112222',
        formattedAddress: '+1 (555) 111-2222',
        service: 'iMessage',
        contacts: [ContactV2(nativeContactId: 'c-alice', displayName: 'Alice Smith', firstName: 'Alice')],
      ),
    );
    final bobHandle = await HandleRepo.upsertHandle(
      Handle(
        address: '+15553334444',
        formattedAddress: '+1 (555) 333-4444',
        service: 'iMessage',
        contacts: [ContactV2(nativeContactId: 'c-bob', displayName: 'Bob Jones', firstName: 'Bob')],
      ),
    );

    iMessageChat = await ChatRepo.upsertChat(
      Chat(
        guid: 'iMessage;+;group-chat-1',
        chatIdentifier: 'group-chat-1',
        style: 43,
        handles: [aliceHandle, bobHandle],
      ),
      syncHandles: true,
    );
    iMessageChat.handles = [
      Handle(
        id: aliceHandle.id,
        address: '+15551112222',
        formattedAddress: '+1 (555) 111-2222',
        service: 'iMessage',
        contacts: [ContactV2(id: 1, nativeContactId: 'c-alice', displayName: 'Alice Smith', firstName: 'Alice')],
      ),
      Handle(
        id: bobHandle.id,
        address: '+15553334444',
        formattedAddress: '+1 (555) 333-4444',
        service: 'iMessage',
        contacts: [ContactV2(id: 2, nativeContactId: 'c-bob', displayName: 'Bob Jones', firstName: 'Bob')],
      ),
    ];

    smsChat = await ChatRepo.upsertChat(
      Chat(
        guid: 'SMS;-;+15559998888',
        chatIdentifier: '+15559998888',
        style: 45,
      ),
    );
  });

  tearDown(() async {
    MentionTextEditingController.richClipboard = null;
    Get.reset();
    chatsSvc.close();
    customGroupsSvc.dispose();
    handleSvc.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  group('Registration, cvc() factory, typing indicator init, close() & deleteIfCurrent()', () {
    test('cvc() registers permanent instance by chat.guid, supports custom tags, and deleteIfCurrent guards tag ownership', () {
      final first = cvc(iMessageChat);
      expect(identical(cvc(iMessageChat), first), isTrue);
      expect(first.tag, iMessageChat.guid);

      final custom = cvc(iMessageChat, tag: 'search-context');
      expect(identical(custom, first), isFalse);
      expect(custom.tag, 'search-context');
      expect(identical(cvc(iMessageChat, tag: 'search-context'), custom), isTrue);

      // Replacing the registered tag with a newer instance prevents the older instance from deleting the newer one.
      final replacement = ConversationViewController(iMessageChat);
      Get.delete<ConversationViewController>(tag: iMessageChat.guid, force: true);
      Get.put<ConversationViewController>(replacement, tag: iMessageChat.guid, permanent: true);

      first.deleteIfCurrent();
      expect(Get.isRegistered<ConversationViewController>(tag: iMessageChat.guid), isTrue);
      expect(identical(Get.find<ConversationViewController>(tag: iMessageChat.guid), replacement), isTrue);

      // Deleting the current owner succeeds; calling deleteIfCurrent again is a safe no-op.
      replacement.deleteIfCurrent();
      expect(Get.isRegistered<ConversationViewController>(tag: iMessageChat.guid), isFalse);
      expect(() => replacement.deleteIfCurrent(), returnsNormally);

      custom.deleteIfCurrent();
      expect(Get.isRegistered<ConversationViewController>(tag: 'search-context'), isFalse);
    });

    test('onInit seeds showTypingIndicator from ChatsSvc ChatState and defaults to false when absent', () async {
      await chatsSvc.addChat(iMessageChat, immediate: true);
      chatsSvc.getChatState(iMessageChat.guid)!.showTypingIndicator.value = true;

      final activeTypingCvc = cvc(iMessageChat);
      expect(activeTypingCvc.showTypingIndicator.value, isTrue);

      final noStateCvc = cvc(smsChat);
      expect(noStateCvc.showTypingIndicator.value, isFalse);
    });

    test('close() hides pill row, deactivates active chat in ChatsSvc, and unregisters controller', () async {
      await chatsSvc.addChat(iMessageChat, immediate: true);
      chatsSvc.setActiveChatSync(iMessageChat, clearNotifications: false, save: false);
      expect(chatsSvc.activeChat?.chat.guid, iMessageChat.guid);

      final controller = cvc(iMessageChat);
      controller.updatePillRowLayout(visible: true, height: 48, hasQuickActions: true);
      expect(controller.showPillRow.value, isTrue);
      expect(controller.pillRowHeight.value, 48);
      expect(controller.pillRowHasQuickActions, isTrue);

      controller.close();

      expect(controller.showPillRow.value, isFalse);
      expect(controller.pillRowHeight.value, 0.0);
      expect(controller.pillRowHasQuickActions, isFalse);
      expect(chatsSvc.activeChat, isNull);
      expect(Get.isRegistered<ConversationViewController>(tag: iMessageChat.guid), isFalse);
    });
  });

  group('Draft text, subject, focus tracking & canFormatText', () {
    test('canFormatText requires Private API, iMessage chat, and server supportsTextFormatting (v2 + Sequoia+)', () async {
      final imCvc = cvc(iMessageChat);
      final smsCvc = cvc(smsChat);

      // Default: enablePrivateAPI false, empty server details
      expect(imCvc.canFormatText, isFalse);
      expect(imCvc.textController.allowFormatting, isFalse);

      settingsSvc.settings.enablePrivateAPI.value = true;
      expect(imCvc.canFormatText, isFalse);

      // v1 server on Sequoia -> still false
      await settingsSvc.updateServerDetails(
        const ServerDetails(
          macOSVersion: 15,
          macOSMinorVersion: 0,
          serverVersion: '1.9.9',
          serverVersionCode: 298,
          apiVersions: [1],
        ),
      );
      expect(imCvc.canFormatText, isFalse);

      // v2 server on Sonoma (14.x) -> still false
      await settingsSvc.updateServerDetails(
        const ServerDetails(
          macOSVersion: 14,
          macOSMinorVersion: 6,
          serverVersion: '1.9.9',
          serverVersionCode: 298,
          apiVersions: [1, 2],
        ),
      );
      expect(imCvc.canFormatText, isFalse);

      // v2 server on Sequoia (15.0+) -> true for iMessage, still false for SMS
      await settingsSvc.updateServerDetails(
        const ServerDetails(
          macOSVersion: 15,
          macOSMinorVersion: 1,
          serverVersion: '1.9.9',
          serverVersionCode: 298,
          apiVersions: [1, 2],
        ),
      );
      expect(imCvc.canFormatText, isTrue);
      expect(imCvc.textController.allowFormatting, isTrue);
      expect(smsCvc.canFormatText, isFalse);
      expect(smsCvc.textController.allowFormatting, isFalse);

      // Toggling Private API off dynamically disables allowFormatting on the existing textController
      settingsSvc.settings.enablePrivateAPI.value = false;
      expect(imCvc.canFormatText, isFalse);
      expect(imCvc.textController.allowFormatting, isFalse);
    });

    test('per-chat draft text, runs, and subject stay isolated across chats and persist through ChatsSvc', () async {
      await chatsSvc.addChat(iMessageChat, immediate: true);
      await chatsSvc.addChat(smsChat, immediate: true);

      final c1 = cvc(iMessageChat);
      final c2 = cvc(smsChat);

      c1.textController.text = 'Draft for group';
      c1.subjectTextController.text = 'Group subject';
      c2.textController.text = 'Draft for SMS';
      c2.subjectTextController.text = '';

      await chatsSvc.setChatTextFieldText(iMessageChat, c1.textController.text);
      await chatsSvc.setChatTextFieldText(smsChat, c2.textController.text);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(chatsSvc.getChatState(iMessageChat.guid)!.textFieldText.value, 'Draft for group');
      expect(chatsSvc.getChatState(smsChat.guid)!.textFieldText.value, 'Draft for SMS');
      expect((await ChatRepo.findByGuid(iMessageChat.guid))!.textFieldText, 'Draft for group');
      expect((await ChatRepo.findByGuid(smsChat.guid))!.textFieldText, 'Draft for SMS');
      expect(c1.subjectTextController.text, 'Group subject');
      expect(c2.subjectTextController.text, isEmpty);
    });

    testWidgets('focus listeners switch lastFocusedNode and lastFocusedTextController between body and subject', (
      tester,
    ) async {
      final controller = cvc(iMessageChat);
      addTearDown(controller.disposeComposer);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: controller.subjectFocusNode, controller: controller.subjectTextController),
                TextField(focusNode: controller.focusNode, controller: controller.textController),
              ],
            ),
          ),
        ),
      );

      // Default before focus: body field
      expect(controller.lastFocusedNode, same(controller.focusNode));
      expect(controller.lastFocusedTextController, same(controller.textController));

      controller.subjectFocusNode.requestFocus();
      await tester.pump();
      expect(controller.lastFocusedNode, same(controller.subjectFocusNode));
      expect(controller.lastFocusedTextController, same(controller.subjectTextController));

      // Unfocusing subject still remembers subject was last focused
      controller.subjectFocusNode.unfocus();
      await tester.pump();
      expect(controller.lastFocusedNode, same(controller.subjectFocusNode));

      // Focusing body flips back to body
      controller.focusNode.requestFocus();
      await tester.pump();
      expect(controller.lastFocusedNode, same(controller.focusNode));
      expect(controller.lastFocusedTextController, same(controller.textController));
    });
  });

  group('Reply-to message state & persistence', () {
    testWidgets('setting replyToMessage focuses lastFocusedNode; clearing to null does not re-focus', (tester) async {
      final controller = cvc(iMessageChat);
      addTearDown(controller.disposeComposer);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: controller.subjectFocusNode, controller: controller.subjectTextController),
                TextField(focusNode: controller.focusNode, controller: controller.textController),
              ],
            ),
          ),
        ),
      );

      final msg = Message(guid: 'm-reply-focus', text: 'Hello');

      // Focus subject, then unfocus so we verify replyToMessage restores focus to lastFocusedNode (subject)
      controller.subjectFocusNode.requestFocus();
      await tester.pump();
      controller.subjectFocusNode.unfocus();
      await tester.pump();
      expect(controller.subjectFocusNode.hasFocus, isFalse);

      controller.replyToMessage = MessageReplyContext(msg, 2);
      await tester.pump();
      expect(controller.replyToMessage?.message.guid, 'm-reply-focus');
      expect(controller.replyToMessage?.partIndex, 2);
      expect(controller.subjectFocusNode.hasFocus, isTrue);

      controller.subjectFocusNode.unfocus();
      await tester.pump();
      controller.replyToMessage = null;
      await tester.pump();
      expect(controller.replyToMessage, isNull);
      expect(controller.subjectFocusNode.hasFocus, isFalse);
    });

    test('saveReplyToMessageState and loadReplyToMessageState round-trip per chat, clear on null, and ignore missing DB messages', () async {
      final msg1 = await MessageRepo.upsertMessage(
        Message(guid: 'reply-msg-1', chatId: iMessageChat.id, text: 'First part', dateCreated: DateTime.utc(2026, 1, 1)),
      );
      final msg2 = await MessageRepo.upsertMessage(
        Message(guid: 'reply-msg-2', chatId: smsChat.id, text: 'SMS message', dateCreated: DateTime.utc(2026, 1, 2)),
      );

      final c1 = cvc(iMessageChat);
      final c2 = cvc(smsChat);

      // Save distinct reply targets for two chats
      c1.replyToMessage = MessageReplyContext(msg1, 1);
      c2.replyToMessage = MessageReplyContext(msg2, 0);
      await c1.saveReplyToMessageState();
      await c2.saveReplyToMessageState();

      // Re-create controllers to verify restoration from PrefsSvc + Drift
      c1.deleteIfCurrent();
      c2.deleteIfCurrent();

      final restored1 = cvc(iMessageChat);
      final restored2 = cvc(smsChat);
      await restored1.loadReplyToMessageState();
      await restored2.loadReplyToMessageState();

      expect(restored1.replyToMessage?.message.guid, 'reply-msg-1');
      expect(restored1.replyToMessage?.partIndex, 1);
      expect(restored2.replyToMessage?.message.guid, 'reply-msg-2');
      expect(restored2.replyToMessage?.partIndex, 0);

      // Clearing reply and saving removes persisted state
      restored1.replyToMessage = null;
      await restored1.saveReplyToMessageState();
      expect(prefsSvc.messaging.loadReplyToMessageState(iMessageChat.guid), isNull);
      expect(prefsSvc.messaging.loadReplyToMessageState(smsChat.guid)?.messageGuid, 'reply-msg-2');

      // If persisted message was deleted from DB, loadReplyToMessageState leaves replyToMessage null cleanly
      await MessageRepo.deleteByGuid('reply-msg-2');
      restored2.replyToMessage = null;
      await restored2.loadReplyToMessageState();
      expect(restored2.replyToMessage, isNull);
    });
  });

  group('Picked attachments, scheduled date, selection, editing, receipts & pill row state', () {
    test('pickedAttachments staging supports adding, replacing, removing, clearing, and pendingGame / scheduledDate / picker flags', () {
      final controller = cvc(iMessageChat);
      final f1 = PlatformFile(name: 'a.png', size: 10, bytes: Uint8List.fromList([1, 2, 3]), path: '/tmp/a.png');
      final f2 = PlatformFile(name: 'b.jpg', size: 20, bytes: Uint8List.fromList([4, 5]), path: '/tmp/b.jpg');

      controller.pickedAttachments.addAll([f1, f2]);
      expect(controller.pickedAttachments, hasLength(2));

      controller.pickedAttachments.removeWhere((f) => f.path == '/tmp/a.png');
      expect(controller.pickedAttachments.map((f) => f.name), ['b.jpg']);

      controller.pickedAttachments.clear();
      expect(controller.pickedAttachments, isEmpty);

      // Scheduled / Send Later date toggling
      expect(controller.scheduledDate.value, isNull);
      final sendAt = DateTime.utc(2026, 12, 31, 23, 59);
      controller.scheduledDate.value = sendAt;
      expect(controller.scheduledDate.value, sendAt);
      controller.scheduledDate.value = null;
      expect(controller.scheduledDate.value, isNull);

      // Pending game & picker toggles
      controller.pendingGame.value = {'gameId': '8ball', 'turn': 1};
      expect(controller.pendingGame.value?['gameId'], '8ball');
      controller.pendingGame.value = null;
      expect(controller.pendingGame.value, isNull);

      controller.showAttachmentPicker.value = true;
      controller.showGenmojiLibrary.value = true;
      controller.showStickerLibrary.value = false;
      controller.showGamePicker.value = false;
      controller.showTextFormattingPanel.value = true;
      controller.showRecording.value = true;
      expect(controller.showAttachmentPicker.value, isTrue);
      expect(controller.showGenmojiLibrary.value, isTrue);
      expect(controller.showTextFormattingPanel.value, isTrue);
      expect(controller.showRecording.value, isTrue);
    });

    test('isSelected, isEditing (per-part), draft preservation across edit mode, toggleReceiptShown & updatePillRowLayout', () {
      final controller = cvc(iMessageChat);
      controller.textController.text = 'Unsent composer draft';

      final msg = Message(guid: 'm-1', text: 'Original body');
      expect(controller.isSelected('m-1'), isFalse);
      controller.inSelectMode.value = true;
      controller.selected.add(msg);
      expect(controller.isSelected('m-1'), isTrue);
      controller.selected.clear();
      expect(controller.isSelected('m-1'), isFalse);

      // Editing message part 0 vs part 1 uses its own SpellCheckTextEditingController without clobbering main draft
      final editCtrl = SpellCheckTextEditingController(text: 'Original body', focusNode: FocusNode());
      addTearDown(() {
        editCtrl.focusNode?.dispose();
        editCtrl.dispose();
      });
      final entry = MessageEditEntry(
        message: msg,
        part: MessagePart(part: 0, text: 'Original body'),
        controller: editCtrl,
      );
      controller.editing.add(entry);
      expect(controller.isEditing('m-1', 0), isTrue);
      expect(controller.isEditing('m-1', 1), isFalse);
      expect(controller.isEditing('m-other', 0), isFalse);

      editCtrl.text = 'Edited body';
      controller.editing.remove(entry);
      expect(controller.isEditing('m-1', 0), isFalse);
      expect(controller.textController.text, 'Unsent composer draft');

      // Receipt visibility toggle
      expect(controller.receiptsShown, isEmpty);
      controller.toggleReceiptShown('m-1');
      expect(controller.receiptsShown, contains('m-1'));
      controller.toggleReceiptShown('m-1');
      expect(controller.receiptsShown, isNot(contains('m-1')));

      // Pill row layout state transitions
      controller.updatePillRowLayout(visible: true, height: 44, hasQuickActions: true);
      expect(controller.showPillRow.value, isTrue);
      expect(controller.pillRowHeight.value, 44);
      expect(controller.pillRowHasQuickActions, isTrue);

      // Updating visible=false forces height=0.0 and pillRowHasQuickActions=false regardless of inputs
      controller.updatePillRowLayout(visible: false, height: 99, hasQuickActions: true);
      expect(controller.showPillRow.value, isFalse);
      expect(controller.pillRowHeight.value, 0.0);
      expect(controller.pillRowHasQuickActions, isFalse);
    });
  });

  group('Emoji & mention autocomplete helpers', () {
    test('processEmojiMatches populates emojiMatches, clears mentionMatches, and resets when query closes or clears', () {
      final controller = cvc(iMessageChat);
      controller.mentionMatches.add(controller.mentionables.first);

      controller.textController.value = const TextEditingValue(
        text: 'Hello :smi',
        selection: TextSelection.collapsed(offset: 10),
      );
      TextFieldMatchHelper.processEmojiMatches(controller, controller.textController, false);

      expect(controller.emojiMatches, isNotEmpty);
      expect(controller.emojiSelectedIndex.value, 0);
      expect(controller.mentionMatches, isEmpty);

      // Plain text without ':' clears matches
      controller.textController.value = const TextEditingValue(
        text: 'Hello world',
        selection: TextSelection.collapsed(offset: 11),
      );
      TextFieldMatchHelper.processEmojiMatches(controller, controller.textController, false);
      expect(controller.emojiMatches, isEmpty);
    });

    test('processMentionMatches handles @ all-list, @prefix filter, subject skip, and 3+ char bare match in group chats only', () {
      final groupCvc = cvc(iMessageChat);
      expect(groupCvc.mentionables.map((m) => m.displayName), ['Alice', 'Bob']);

      // Bare '@' returns all mentionables
      groupCvc.textController.value = const TextEditingValue(
        text: 'Hey @',
        selection: TextSelection.collapsed(offset: 5),
      );
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches.length, 2);

      // '@ali' narrows to Alice
      groupCvc.textController.value = const TextEditingValue(
        text: 'Hey @ali',
        selection: TextSelection.collapsed(offset: 8),
      );
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches.map((m) => m.displayName), ['Alice']);

      // Subject field never matches mentions
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, true);
      expect(groupCvc.mentionMatches, isEmpty);

      // Bare 3+ letter name prefix in group chat matches Alice without '@'
      groupCvc.textController.value = const TextEditingValue(
        text: 'Hey Ali',
        selection: TextSelection.collapsed(offset: 7),
      );
      TextFieldMatchHelper.processMentionMatches(groupCvc, groupCvc.textController, false);
      expect(groupCvc.mentionMatches.map((m) => m.displayName), ['Alice']);

      // Same 3+ letter name prefix in 1:1 chat does NOT auto-trigger without '@'
      final directChat = Chat(
        guid: 'iMessage;-;+15551112222',
        chatIdentifier: '+15551112222',
        style: 45,
        handles: [iMessageChat.handles.first],
      );
      final directCvc = cvc(directChat);
      directCvc.textController.value = const TextEditingValue(
        text: 'Hey Ali',
        selection: TextSelection.collapsed(offset: 7),
      );
      TextFieldMatchHelper.processMentionMatches(directCvc, directCvc.textController, false);
      expect(directCvc.mentionMatches, isEmpty);
    });
  });

  group('Scroll helpers, scheduledInView, showScrollDown debounce & keyboard unfocus', () {
    test('scrollToBottom, scrollToNewest, and scheduledInView are safe no-ops when detached', () async {
      final controller = cvc(iMessageChat);
      controller.scheduledRowsHeight = () => 120;

      expect(controller.scheduledInView, isFalse);
      await expectLater(controller.scrollToBottom(), completes);
      await expectLater(controller.scrollToNewest(), completes);
      await expectLater(controller.scrollForSend(), completes);
    });

    testWidgets('tracks scheduledInView, toggles showScrollDown with 3s debounce, hides keyboard on scroll, and animates scroll helpers', (
      tester,
    ) async {
      settingsSvc.settings.hideKeyboardOnScroll.value = true;
      settingsSvc.settings.openKeyboardOnSTB.value = true;

      final controller = cvc(iMessageChat);
      controller.scheduledRowsHeight = () => 120.0;
      addTearDown(controller.disposeComposer);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: controller.focusNode, controller: controller.textController),
                Expanded(
                  child: ListView.builder(
                    controller: controller.scrollController,
                    itemCount: 80,
                    itemExtent: 50,
                    itemBuilder: (_, i) => Text('Item $i'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Initially at pixels == 0 < 120 - 1 -> scheduledInView is true
      expect(controller.scheduledInView, isTrue);

      // Scrolling past scheduledRowsHeight sets scheduledInView to false
      controller.scrollController.jumpTo(150);
      await tester.pump();
      expect(controller.scheduledInView, isFalse);

      // Focus body field and simulate keyboard open, then scroll > _keyboardOffset + 100 -> unfocuses
      controller.focusNode.requestFocus();
      await tester.pump();
      expect(controller.focusNode.hasFocus, isTrue);

      controller.keyboardOpen = true;
      controller.scrollController.jumpTo(260);
      await tester.pump();
      expect(controller.focusNode.hasFocus, isFalse);

      // Jumping past 500 sets showScrollDown = true, then auto-hides after 3 seconds
      controller.scrollController.jumpTo(600);
      await tester.pump();
      expect(controller.showScrollDown.value, isTrue);

      await tester.pump(const Duration(seconds: 3));
      expect(controller.showScrollDown.value, isFalse);

      // Jumping below 500 hides showScrollDown immediately without waiting for timer
      controller.scrollController.jumpTo(700);
      await tester.pump();
      expect(controller.showScrollDown.value, isTrue);

      controller.scrollController.jumpTo(400);
      await tester.pump();
      expect(controller.showScrollDown.value, isFalse);

      // scrollToNewest scrolls to scheduledRowsHeight (120.0)
      final newestFuture = controller.scrollToNewest();
      await tester.pumpAndSettle();
      await newestFuture;
      expect(controller.scrollController.offset, closeTo(120.0, 1.0));

      // scrollToBottom scrolls to 0 and focuses focusNode because openKeyboardOnSTB is true
      final bottomFuture = controller.scrollToBottom();
      await tester.pumpAndSettle();
      await bottomFuture;
      expect(controller.scrollController.offset, closeTo(0.0, 0.5));
      expect(controller.focusNode.hasFocus, isTrue);

      // scrollForSend scrolls back to newest (120.0) and keeps focus
      controller.focusNode.unfocus();
      await tester.pump();
      final sendFuture = controller.scrollForSend();
      await tester.pumpAndSettle();
      await sendFuture;
      expect(controller.scrollController.offset, closeTo(120.0, 1.0));
      expect(controller.focusNode.hasFocus, isTrue);

      // Flush any lingering 3s scroll-down debounce timer left active after scrolling back < 500
      // (ConversationViewController.onInit clears showScrollDown without cancelling _scrollDownDebounce)
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('send(), messagesViewReady, MessageListGate & media player / lifecycle cleanup', () {
    test('send() forwards SendData to sendFunc and is a safe no-op when sendFunc is null', () async {
      final controller = cvc(iMessageChat);
      const payload = SendData(attachments: [], text: 'Hi', subject: 'Subj');

      // No sendFunc registered -> completes cleanly
      await expectLater(controller.send(payload), completes);

      final received = <SendData>[];
      controller.sendFunc = (data) async => received.add(data);
      await controller.send(payload);
      expect(received, [payload]);
    });

    test('messagesViewReady completer is idempotent on mark and resets cleanly after completion', () async {
      final controller = cvc(iMessageChat);

      // Calling reset before completion keeps the same pending future
      final initialFuture = controller.messagesViewReady;
      controller.resetMessagesViewReady();
      expect(identical(controller.messagesViewReady, initialFuture), isTrue);

      controller.markMessagesViewReady();
      controller.markMessagesViewReady(); // idempotent second call
      await expectLater(initialFuture, completes);

      // Reset after completion creates a fresh pending completer
      controller.resetMessagesViewReady();
      final nextFuture = controller.messagesViewReady;
      expect(identical(nextFuture, initialFuture), isFalse);

      var resolved = false;
      unawaited(nextFuture.then((_) => resolved = true));
      await Future<void>.delayed(Duration.zero);
      expect(resolved, isFalse);

      controller.markMessagesViewReady();
      await expectLater(nextFuture, completes);
      expect(resolved, isTrue);
    });

    test('MessageListGate runs inline when open, queues FIFO while held, isolates errors, auto-releases on watchdog, and replays on dispose', () async {
      final gate = MessageListGate(maxHold: const Duration(milliseconds: 40));
      final log = <String>[];

      // Inline when open
      gate.run(() => log.add('inline'));
      expect(log, ['inline']);

      // Deferred while held, preserving FIFO and isolating exceptions
      gate.hold();
      expect(gate.isHeld, isTrue);
      gate.run(() => log.add('first'));
      gate.run(() => throw StateError('boom'));
      gate.run(() {
        log.add('reentrant-outer');
        gate.run(() => log.add('reentrant-inner'));
      });
      expect(gate.deferredCount, 3);
      expect(log, ['inline']);

      gate.release();
      expect(gate.isHeld, isFalse);
      expect(gate.deferredCount, 0);
      expect(log, ['inline', 'first', 'reentrant-outer', 'reentrant-inner']);

      // Watchdog auto-releases if release() is missed
      gate.hold();
      gate.run(() => log.add('watchdog'));
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(gate.isHeld, isFalse);
      expect(log.last, 'watchdog');

      // dispose() replays queued items and prevents subsequent hold()
      gate.hold();
      gate.run(() => log.add('drained-on-dispose'));
      gate.dispose();
      expect(log.last, 'drained-on-dispose');
      expect(gate.isHeld, isFalse);

      gate.hold();
      expect(gate.isHeld, isFalse);
      gate.run(() => log.add('post-dispose-inline'));
      expect(log.last, 'post-dispose-inline');
    });

    test('invalidateVideoPlayer, disposeVideoPlayers, onClose, and disposeComposer clean up resources safely', () {
      final controller = cvc(iMessageChat);
      final p1 = _FakePlayer();
      final p2 = _FakePlayer();
      final p3 = _FakePlayer();
      final desktopAudio = _FakePlayer();
      final mobileAudio = _FakePlayerController();

      controller.videoPlayers['att-1'] = _FakeVideoController(p1);
      controller.videoPlayers['att-2'] = _FakeVideoController(p2);

      // Invalidate single player
      controller.invalidateVideoPlayer('att-1');
      expect(p1.pauseCalls, 1);
      expect(p1.disposeCalls, 1);
      expect(controller.videoPlayers.containsKey('att-1'), isFalse);
      expect(controller.videoPlayers.containsKey('att-2'), isTrue);

      // Unknown GUID is a safe no-op
      expect(() => controller.invalidateVideoPlayer('missing'), returnsNormally);

      // disposeVideoPlayers releases all remaining and clears map
      expect(controller.disposeVideoPlayers(), 1);
      expect(p2.pauseCalls, 1);
      expect(p2.disposeCalls, 1);
      expect(controller.videoPlayers, isEmpty);
      expect(controller.disposeVideoPlayers(), 0);

      // Re-populate video/audio maps + hold messageListGate and trigger onClose via Get.delete
      controller.videoPlayers['att-3'] = _FakeVideoController(p3);
      controller.audioPlayersDesktop['aud-d'] = desktopAudio;
      controller.audioPlayers['aud-m'] = mobileAudio;
      var gateReplayed = false;
      controller.messageListGate.hold();
      controller.messageListGate.run(() => gateReplayed = true);

      controller.deleteIfCurrent();

      expect(gateReplayed, isTrue);
      expect(p3.pauseCalls, 1);
      expect(p3.disposeCalls, 1);
      expect(desktopAudio.disposeCalls, 1);
      expect(mobileAudio.pauseCalls, 1);
      expect(mobileAudio.disposeCalls, 1);

      // View unmount disposes composer controllers & focus nodes cleanly
      expect(() => controller.disposeComposer(), returnsNormally);
    });
  });
}
