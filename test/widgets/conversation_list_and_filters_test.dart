import 'dart:io';

import 'package:bluebubbles/app/components/bb_chip.dart';
import 'package:bluebubbles/app/layouts/conversation_list/pages/conversation_list.dart';
import 'package:bluebubbles/app/layouts/conversation_list/pages/search/conversation_search_field.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters_sheet.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/custom_group_filter_chip_row.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/header/header_widgets.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/server_v2_migration_banner.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/pinned_conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/typing/typing_indicator.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Builds a fresh [SharedPreferencesService] backed purely by in-memory mocks.
Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

Widget _wrapApp(Widget home, {Size? size}) {
  return GetMaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.light(useMaterial3: true),
    home: MediaQuery(
      data: MediaQueryData(size: size ?? const Size(420, 800)),
      child: Scaffold(body: home),
    ),
  );
}

Handle _makeHandle(int id, String address, {String? displayName, String? firstName, String? nickname}) {
  return Handle(
    id: id,
    address: address,
    formattedAddress: address,
    contacts: displayName == null
        ? const []
        : [
            ContactV2(
              id: id + 100,
              nativeContactId: 'native-$id',
              displayName: displayName,
              firstName: firstName ?? displayName.split(' ').first,
              nickname: nickname,
              isNative: true,
            ),
          ],
  );
}

Chat _makeChat({
  int id = 1,
  required String guid,
  String? displayName,
  bool isGroup = false,
  List<Handle>? handles,
  bool hasUnread = false,
  String? muteType,
  bool isPinned = false,
  Message? latestMessage,
  String? textFieldText,
}) {
  return Chat(
    id: id,
    guid: guid,
    chatIdentifier: guid.split(';').last,
    displayName: displayName,
    style: isGroup ? 43 : 45,
    handles: handles ?? [_makeHandle(id, '+1555000000$id', displayName: 'Alice Smith')],
    hasUnreadMessage: hasUnread,
    muteType: muteType,
    isPinned: isPinned,
    latestMessage: latestMessage,
    textFieldText: textFieldText,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late HandleService handleSvc;
  late ChatsService chatsSvc;
  late CustomGroupsService customGroupsSvc;
  late EventDispatcher eventDispatcher;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bb_conv_list_widgets_');
    setCapabilitiesForTesting(PlatformCapabilities.macOS());
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    ServerV2Migrations.progress.value = null;

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    final prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.skin.value = Skins.iOS;
    settingsSvc.settings.tabletMode.value = false;
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    GetIt.I.registerSingleton<FilesystemService>(FilesystemService()..appDocDir = tempDir);
    GetIt.I.registerSingleton<ThemesService>(ThemesService());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    eventDispatcher = EventDispatcher();
    GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

    chatsSvc = ChatsService();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    customGroupsSvc = CustomGroupsService();
    GetIt.I.registerSingleton<CustomGroupsService>(customGroupsSvc);

    await Database.init(testOverride: AppDatabase.inMemory());
  });

  tearDown(() async {
    ServerV2Migrations.progress.value = null;
    customGroupsSvc.dispose();
    handleSvc.close();
    await Database.close();
    await GetIt.I.reset();
    Get.reset();
    setCapabilitiesForTesting(null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ChatListFilters edge cases', () {
    test('fromSettingsMap degrades gracefully on malformed customGroupIds and unknown enums', () {
      final decoded = ChatListFilters.fromSettingsMap({
        'read': 'unread',
        'sender': 'nonexistent',
        'type': 'group',
        'mute': 'muted',
        'service': 'iMessage',
        'customGroupIds': '1, invalid, , 42, -',
        'showUngrouped': '0',
      });

      expect(decoded.readFilter, ChatReadFilter.unread);
      expect(decoded.senderFilter, ChatSenderFilter.all);
      expect(decoded.typeFilter, ChatTypeFilter.group);
      expect(decoded.muteFilter, ChatMuteFilter.muted);
      expect(decoded.serviceFilter, ChatServiceFilter.iMessage);
      expect(decoded.customGroupIds, {1, 42});
      expect(decoded.showUngroupedOnly, isFalse);
      expect(decoded.hasActiveFilter, isTrue);

      // Unordered set equality & hashCode stability
      final reordered = decoded.copyWith(customGroupIds: {42, 1});
      expect(reordered, equals(decoded));
      expect(reordered.hashCode, decoded.hashCode);
    });
  });

  group('CustomGroupFilterChipRow', () {
    testWidgets('hides when setting disabled or no groups exist', (tester) async {
      settingsSvc.settings.showCustomGroupFilterChips.value = false;
      await tester.pumpWidget(_wrapApp(const CustomGroupFilterChipRow()));
      expect(find.byType(BBChip), findsNothing);

      // Enable setting with empty groups -> still hidden
      settingsSvc.settings.showCustomGroupFilterChips.value = true;
      await tester.pump();
      expect(find.byType(BBChip), findsNothing);
    });

    testWidgets('renders group chips with unread badges, toggles groups, long-press singles out, and ungrouped stashes/restores',
        (tester) async {
      settingsSvc.settings.showCustomGroupFilterChips.value = true;

      final workChat = _makeChat(id: 1, guid: 'iMessage;-;work@test.com', hasUnread: true);
      final famChat = _makeChat(id: 2, guid: 'iMessage;-;fam@test.com', hasUnread: true);
      final otherChat = _makeChat(id: 3, guid: 'iMessage;-;other@test.com', hasUnread: true);

      chatsSvc.getOrCreateChatState(workChat);
      chatsSvc.getOrCreateChatState(famChat);
      chatsSvc.getOrCreateChatState(otherChat);

      final workGroup = CustomGroup(id: 10, name: 'Work', showUnreadBadge: true, chats: [workChat]);
      final familyGroup = CustomGroup(id: 20, name: 'Family', showUnreadBadge: false, chats: [famChat]);
      customGroupsSvc.groups.assignAll([workGroup, familyGroup]);

      await tester.pumpWidget(_wrapApp(const CustomGroupFilterChipRow()));
      await tester.pump();

      expect(find.text('Work'), findsOneWidget);
      expect(find.text('Family'), findsOneWidget);
      // Work has showUnreadBadge=true & 1 unread; Family has showUnreadBadge=false.
      expect(find.text('1'), findsOneWidget);
      // Ungrouped chip is hidden while no custom group is selected.
      expect(find.byKey(const ValueKey('ungrouped-chip')), findsNothing);

      // Tap Work -> selects group 10 and reveals ungrouped chip with unread count 1 (otherChat).
      await tester.tap(find.text('Work'));
      await tester.pumpAndSettle();
      expect(chatsSvc.chatListFilters.value.customGroupIds, {10});
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isFalse);
      expect(find.byKey(const ValueKey('ungrouped-chip')), findsOneWidget);

      // Tap Family -> multi-selects {10, 20}.
      await tester.tap(find.text('Family'));
      await tester.pumpAndSettle();
      expect(chatsSvc.chatListFilters.value.customGroupIds, {10, 20});

      // Tap ungrouped chip -> stashes {10, 20} and activates showUngroupedOnly.
      await tester.tap(find.byKey(const ValueKey('ungrouped-chip')));
      await tester.pumpAndSettle();
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isTrue);
      expect(chatsSvc.chatListFilters.value.customGroupIds, isEmpty);

      // Tap ungrouped chip again -> restores stashed {10, 20}.
      await tester.tap(find.byKey(const ValueKey('ungrouped-chip')));
      await tester.pumpAndSettle();
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isFalse);
      expect(chatsSvc.chatListFilters.value.customGroupIds, {10, 20});

      // Long-press Family -> singles out {20} and clears any others.
      await tester.longPress(find.text('Family'));
      await tester.pump();
      expect(chatsSvc.chatListFilters.value.customGroupIds, {20});
      expect(chatsSvc.chatListFilters.value.showUngroupedOnly, isFalse);

      // Unmount cleanly without lingering animation timers.
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  group('showChatListFilterSheet', () {
    testWidgets('toggles filter dimensions, resets Sender on Group Chats, and clears showUngroupedOnly when toggling a group',
        (tester) async {
      settingsSvc.settings.skin.value = Skins.Material;
      final group1 = CustomGroup(id: 101, name: 'VIP', chats: const []);
      customGroupsSvc.groups.assignAll([group1]);

      ChatListFilters latest = const ChatListFilters(showUngroupedOnly: true);

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showChatListFilterSheet(
                context,
                current: latest,
                onChanged: (next) {
                  latest = next;
                  chatsSvc.chatListFilters.value = next;
                },
              ),
              child: const Text('Open Filters'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Filters'));
      await tester.pumpAndSettle();
      expect(find.text('Chat Filters'), findsOneWidget);

      // Selecting a custom group while showUngroupedOnly was true MUST clear showUngroupedOnly
      // so the two mutually exclusive modes are never active at the same time.
      await tester.tap(find.text('VIP'));
      await tester.pump();
      expect(latest.customGroupIds, {101});
      expect(latest.showUngroupedOnly, isFalse);

      // Toggle Unread + Known Senders + Muted + iMessage
      await tester.tap(find.text('Unread Messages'));
      await tester.pump();
      await tester.tap(find.text('Known Senders'));
      await tester.pump();
      await tester.ensureVisible(find.text('Muted'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Muted'));
      await tester.pump();
      await tester.ensureVisible(find.text('iMessage'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('iMessage'));
      await tester.pump();

      expect(latest.readFilter, ChatReadFilter.unread);
      expect(latest.senderFilter, ChatSenderFilter.known);
      expect(latest.muteFilter, ChatMuteFilter.muted);
      expect(latest.serviceFilter, ChatServiceFilter.iMessage);

      // Switching Chat Type to Group Chats automatically resets Sender to All & disables Sender chips.
      await tester.ensureVisible(find.text('Group Chats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Group Chats'));
      await tester.pump();
      expect(latest.typeFilter, ChatTypeFilter.group);
      expect(latest.senderFilter, ChatSenderFilter.all);

      // Tapping disabled Unknown Senders chip must be a no-op.
      await tester.ensureVisible(find.text('Unknown Senders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unknown Senders'));
      await tester.pump();
      expect(latest.senderFilter, ChatSenderFilter.all);

      // Open Material Reset Filters menu and tap Clear All Filters.
      await tester.ensureVisible(find.byTooltip('Reset Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reset Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear All Filters'));
      await tester.pumpAndSettle();
      expect(latest, const ChatListFilters());
      expect(latest.hasActiveFilter, isFalse);
    });

    testWidgets('normalizes stale sender filter on open when legacy filterUnknownSenders is enabled and shows empty custom groups state',
        (tester) async {
      settingsSvc.settings.skin.value = Skins.Material;
      settingsSvc.settings.filterUnknownSenders.value = true;
      customGroupsSvc.groups.clear();

      ChatListFilters latest = const ChatListFilters(senderFilter: ChatSenderFilter.unknown);
      final emissions = <ChatListFilters>[];

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showChatListFilterSheet(
                context,
                current: latest,
                onChanged: (next) {
                  latest = next;
                  emissions.add(next);
                },
              ),
              child: const Text('Open Filters'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Filters'));
      await tester.pumpAndSettle();

      // Normalized immediately on open
      expect(emissions, hasLength(1));
      expect(latest.senderFilter, ChatSenderFilter.all);
      expect(find.textContaining('Filter Unknown Senders'), findsOneWidget);
      expect(find.text('No custom groups created'), findsOneWidget);
      expect(find.text('Create one'), findsOneWidget);

      // Disabled sender chip ignores taps
      await tester.tap(find.text('Known Senders'));
      await tester.pump();
      expect(latest.senderFilter, ChatSenderFilter.all);
    });
  });

  group('Header, Search Field & Migration Banner widgets', () {
    testWidgets('HeaderText renders Messages, Archive, and Unknown Senders titles', (tester) async {
      final regularCtrl = ConversationListController(showArchivedChats: false, showUnknownSenders: false);
      final archiveCtrl = ConversationListController(showArchivedChats: true, showUnknownSenders: false);
      final unknownCtrl = ConversationListController(showArchivedChats: false, showUnknownSenders: true);
      addTearDown(() {
        regularCtrl.onClose();
        archiveCtrl.onClose();
        unknownCtrl.onClose();
      });

      await tester.pumpWidget(_wrapApp(HeaderText(controller: regularCtrl)));
      expect(find.text('Messages'), findsOneWidget);

      await tester.pumpWidget(_wrapApp(HeaderText(controller: archiveCtrl)));
      expect(find.text('Archive'), findsOneWidget);

      await tester.pumpWidget(_wrapApp(HeaderText(controller: unknownCtrl)));
      expect(find.text('Unknown Senders'), findsOneWidget);
    });

    testWidgets('ChatListFilterButton & CupertinoChatListFilterButton track showFiltersInHeader and active filter state',
        (tester) async {
      settingsSvc.settings.showFiltersInHeader.value = false;

      await tester.pumpWidget(
        _wrapApp(
          const Row(
            children: [
              ChatListFilterButton(),
              CupertinoChatListFilterButton(),
            ],
          ),
        ),
      );
      expect(find.byIcon(Icons.filter_list_outlined), findsNothing);
      expect(find.byIcon(CupertinoIcons.line_horizontal_3_decrease_circle), findsNothing);

      // Enable header filter buttons -> inactive icons appear
      settingsSvc.settings.showFiltersInHeader.value = true;
      await tester.pump();
      expect(find.byIcon(Icons.filter_list_outlined), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.line_horizontal_3_decrease_circle), findsOneWidget);

      // Activate filter -> active filled icons appear
      chatsSvc.chatListFilters.value = const ChatListFilters(readFilter: ChatReadFilter.unread);
      await tester.pump();
      expect(find.byIcon(Icons.filter_list), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.line_horizontal_3_decrease_circle_fill), findsOneWidget);
    });

    testWidgets('ConversationSearchField emits onChanged/onSubmitted, switches to spinner when searching, and respects external controller ownership',
        (tester) async {
      final externalController = TextEditingController();
      addTearDown(externalController.dispose);

      String? changed;
      String? submitted;

      await tester.pumpWidget(
        _wrapApp(
          ConversationSearchField(
            controller: externalController,
            onChanged: (v) => changed = v,
            onSubmitted: (v) => submitted = v,
          ),
        ),
      );
      expect(find.byIcon(CupertinoIcons.search), findsOneWidget);

      await tester.enterText(find.byType(CupertinoTextField), 'dinner');
      await tester.pump();
      expect(changed, 'dinner');

      // Suffix arrow submits current query
      await tester.tap(find.byIcon(Icons.arrow_forward));
      await tester.pump();
      expect(submitted, 'dinner');

      // Searching state replaces arrow with activity indicator
      await tester.pumpWidget(
        _wrapApp(
          ConversationSearchField(
            controller: externalController,
            isSearching: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);

      // Unmounting must NOT dispose the externally-owned TextEditingController
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      expect(() => externalController.text = 'still usable', returnsNormally);
    });

    testWidgets('ServerV2MigrationBanner hides when idle and renders formatted counts & progress reactively',
        (tester) async {
      await tester.pumpWidget(_wrapApp(const ServerV2MigrationBanner()));
      expect(find.text('Updating messages for new v2 features'), findsNothing);

      ServerV2Migrations.progress.value = (
        step: 'Indexing attributed text',
        stepNumber: 1,
        progress: 0.5,
        steps: [0.5],
        completed: 1250,
        total: 2500,
      );
      await tester.pump();
      expect(find.text('Updating messages for new v2 features'), findsOneWidget);
      expect(find.textContaining('1,250 / 2,500 messages'), findsOneWidget);
      expect(find.text('Indexing attributed text'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      ServerV2Migrations.progress.value = null;
      await tester.pump();
      expect(find.text('Updating messages for new v2 features'), findsNothing);
    });
  });

  group('ConversationTile reactive rendering across skins & lifecycle', () {
    testWidgets('iOS tile reacts to title, subtitle, draft, unread dot, mute icon, error, typing indicator (without CVC), and redacted mode',
        (tester) async {
      settingsSvc.settings.skin.value = Skins.iOS;
      settingsSvc.settings.statusIndicatorsOnChats.value = true;

      final listController = ConversationListController(showArchivedChats: false, showUnknownSenders: false);
      addTearDown(listController.onClose);

      final msg = Message(
        guid: 'msg-1',
        text: 'Hello there!',
        isFromMe: false,
        dateCreated: DateTime.now(),
      );
      final chat = _makeChat(
        id: 1,
        guid: 'iMessage;-;+15551112222',
        handles: [_makeHandle(1, '+15551112222', displayName: 'Alice Smith')],
        hasUnread: false,
        muteType: null,
        latestMessage: msg,
      );
      final chatState = chatsSvc.getOrCreateChatState(chat);

      await tester.pumpWidget(_wrapApp(ConversationTile(chat: chat, controller: listController)));
      await tester.pump();

      expect(find.textContaining('Alice Smith', findRichText: true), findsOneWidget);
      expect(find.textContaining('Hello there!', findRichText: true), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.bell_slash_fill), findsNothing);
      expect(find.byType(TypingIndicator), findsNothing);

      // Reactive mute toggle
      chatState.muteType.value = ChatMuteType.mute.key;
      await tester.pump();
      expect(find.byIcon(CupertinoIcons.bell_slash_fill), findsOneWidget);

      // Reactive typing indicator driven purely by ChatState (no ConversationViewController allocated)
      expect(chatState.controller, isNull);
      chatState.showTypingIndicator.value = true;
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(TypingIndicator), findsOneWidget);
      expect(chatState.controller, isNull);

      chatState.showTypingIndicator.value = false;
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(TypingIndicator), findsNothing);

      // Reactive draft overrides subtitle preview
      chatState.textFieldText.value = 'Unsent reply';
      await tester.pump();
      expect(find.textContaining('Draft: ', findRichText: true), findsOneWidget);
      expect(find.textContaining('Unsent reply', findRichText: true), findsOneWidget);

      // Clear draft -> original preview returns
      chatState.textFieldText.value = '';
      await tester.pump();
      expect(find.textContaining('Hello there!', findRichText: true), findsOneWidget);

      // Failed outgoing message shows "Error" in trailing
      chatState.latestMessage.value = Message(
        guid: 'msg-err',
        text: 'Failed msg',
        isFromMe: true,
        error: 4,
        dateCreated: DateTime.now(),
      );
      await tester.pump();
      expect(find.text('Error'), findsOneWidget);

      // Redacted mode masks both title and subtitle preview
      settingsSvc.settings.hideContactInfo.value = true;
      settingsSvc.settings.hideMessageContent.value = true;
      settingsSvc.settings.redactedMode.value = true;
      chatState.redactFields();
      await tester.pump();
      expect(find.textContaining('Alice Smith', findRichText: true), findsNothing);
      expect(find.textContaining('Hello there!', findRichText: true), findsNothing);

      // Restore from redacted mode
      settingsSvc.settings.redactedMode.value = false;
      chatState.unredactFields();
      await tester.pump();
      expect(find.textContaining('Alice Smith', findRichText: true), findsOneWidget);

      // Clean disposal: unmounting cancels activeChatGuid listener with zero errors on subsequent emissions
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      chatsSvc.activeChatGuid.value = chat.guid;
      await tester.pump();
    });

    testWidgets('Material tile shows "You: " prefix, delivery check icon, mute/pin icons, and unread indicator',
        (tester) async {
      settingsSvc.settings.skin.value = Skins.Material;

      final listController = ConversationListController(showArchivedChats: false, showUnknownSenders: false);
      addTearDown(listController.onClose);

      final chat = _makeChat(
        id: 2,
        guid: 'iMessage;-;+15553334444',
        handles: [_makeHandle(2, '+15553334444', displayName: 'Bob Jones')],
        hasUnread: true,
        isPinned: true,
        latestMessage: Message(
          guid: 'msg-out',
          text: 'On my way',
          isFromMe: true,
          dateCreated: DateTime.now(),
          dateDelivered: DateTime.now(),
        ),
      );
      final chatState = chatsSvc.getOrCreateChatState(chat);

      await tester.pumpWidget(_wrapApp(ConversationTile(chat: chat, controller: listController)));
      await tester.pump();

      expect(find.textContaining('Bob Jones', findRichText: true), findsOneWidget);
      expect(find.textContaining('You: ', findRichText: true), findsOneWidget);
      expect(find.textContaining('On my way', findRichText: true), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
      expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);

      // Mute hides unread badge dot and shows notifications_off_outlined
      chatState.muteType.value = ChatMuteType.mute.key;
      await tester.pump();
      expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
    });

    testWidgets('Samsung tile renders star pin, mute icon, and unread dot reactively', (tester) async {
      settingsSvc.settings.skin.value = Skins.Samsung;

      final listController = ConversationListController(showArchivedChats: false, showUnknownSenders: false);
      addTearDown(listController.onClose);

      final chat = _makeChat(
        id: 3,
        guid: 'SMS;-;+15556667777',
        handles: [_makeHandle(3, '+15556667777', displayName: 'Cara Lee')],
        hasUnread: false,
        isPinned: true,
        muteType: ChatMuteType.mute.key,
        latestMessage: Message(
          guid: 'msg-s',
          text: 'See you soon',
          isFromMe: false,
          dateCreated: DateTime.now(),
        ),
      );
      final chatState = chatsSvc.getOrCreateChatState(chat);

      await tester.pumpWidget(_wrapApp(ConversationTile(chat: chat, controller: listController)));
      await tester.pump();

      expect(find.textContaining('Cara Lee', findRichText: true), findsOneWidget);
      expect(find.textContaining('See you soon', findRichText: true), findsOneWidget);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.notifications_off), findsOneWidget);

      // Unpin + unmute reactively removes icons
      chatState.isPinned.value = false;
      chatState.muteType.value = null;
      await tester.pump();
      expect(find.byIcon(Icons.star), findsNothing);
      expect(find.byIcon(Icons.notifications_off), findsNothing);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
    });

    testWidgets('pinnedChatTitle uses DM first name / nickname and PinnedConversationTile disposes safely on activeChatGuid change',
        (tester) async {
      final dm = _makeChat(
        id: 10,
        guid: 'iMessage;-;+15558889999',
        handles: [_makeHandle(10, '+15558889999', displayName: 'Robert Brown', firstName: 'Robert', nickname: 'Rob')],
      );
      chatsSvc.getOrCreateChatState(dm);
      expect(pinnedChatTitle(dm), anyOf('Rob', 'Robert'));

      final namedGroup = _makeChat(
        id: 11,
        guid: 'iMessage;+;group-11',
        displayName: 'Weekend Crew',
        isGroup: true,
        handles: [
          _makeHandle(11, '+15550001111', displayName: 'A'),
          _makeHandle(12, '+15550002222', displayName: 'B'),
        ],
      );
      chatsSvc.getOrCreateChatState(namedGroup);
      expect(pinnedChatTitle(namedGroup), 'Weekend Crew');

      // Mount PinnedConversationTile, trigger activeChatGuid change right before unmount -> must not touch deactivated context
      final listController = ConversationListController(showArchivedChats: false, showUnknownSenders: false);
      addTearDown(listController.onClose);

      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 120,
            height: 150,
            child: PinnedConversationTile(
              chat: dm,
              controller: listController,
              avatarSize: 72,
            ),
          ),
        ),
      );
      await tester.pump();

      chatsSvc.activeChatGuid.value = dm.guid;
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
    });
  });
}
