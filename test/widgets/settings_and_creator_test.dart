import 'dart:io';

import 'package:bluebubbles/app/components/m3e/m3e_section.dart';
import 'package:bluebubbles/app/layouts/chat_creator/chat_creator.dart' show SelectedContact;
import 'package:bluebubbles/app/layouts/chat_creator/chat_creator_controller.dart';
import 'package:bluebubbles/app/layouts/chat_creator/chat_creator_utils.dart';
import 'package:bluebubbles/app/layouts/chat_creator/widgets/message_type_toggle.dart';
import 'package:bluebubbles/app/layouts/chat_creator/widgets/recipient_chips_row.dart';
import 'package:bluebubbles/app/layouts/chat_creator/widgets/search_contact_tile.dart';
import 'package:bluebubbles/app/layouts/chat_creator/widgets/selected_contact_chip.dart';
import 'package:bluebubbles/app/layouts/chat_creator/widgets/service_type_picker.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_dropdown.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_leading_icon.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_slider.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_subtitle.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_switch.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_tile.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/layout/settings_divider.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/layout/settings_header.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/layout/settings_section.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/search/searchable_setting_item.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/search/settings_search_bar.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/search/settings_search_breadcrumb_tile.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/search/settings_search_empty_result.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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
      data: MediaQueryData(size: size ?? const Size(500, 800)),
      child: Scaffold(body: home),
    ),
  );
}

ContactV2 _makeContact({
  required int id,
  required String name,
  String? nickname,
  List<ContactPhone> phones = const [],
  List<ContactEmail> emails = const [],
}) {
  final parts = name.split(' ');
  return ContactV2(
    id: id,
    nativeContactId: 'native-$id',
    displayName: name,
    firstName: parts.first,
    lastName: parts.length > 1 ? parts.sublist(1).join(' ') : null,
    nickname: nickname,
    isNative: true,
    phoneNumbers: phones,
    emailAddresses: emails,
  );
}

Chat _makeChat({
  required int id,
  required String guid,
  String? displayName,
  bool isGroup = false,
  required List<Handle> handles,
}) {
  return Chat(
    id: id,
    guid: guid,
    chatIdentifier: guid.split(';').last,
    displayName: displayName,
    style: isGroup ? 43 : 45,
    handles: handles,
  );
}

class _FakeSettingsPage extends StatelessWidget {
  const _FakeSettingsPage();
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late SettingsService settingsSvc;
  late HandleService handleSvc;
  late ChatsService chatsSvc;
  late EventDispatcher eventDispatcher;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bb_settings_creator_');
    setCapabilitiesForTesting(PlatformCapabilities.macOS());
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();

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
    chatsSvc.loadedAllChats.complete();
    GetIt.I.registerSingleton<ChatsService>(chatsSvc);

    GetIt.I.registerSingleton<ContactServiceV2>(ContactServiceV2());

    await Database.init(testOverride: AppDatabase.inMemory());
  });

  tearDown(() async {
    handleSvc.close();
    await Database.close();
    await GetIt.I.reset();
    Get.reset();
    setCapabilitiesForTesting(null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  // ===========================================================================
  // Part 1: Reusable Settings Widgets
  // ===========================================================================

  group('Reusable settings widgets', () {
    testWidgets('SettingsSwitch renders skin-appropriate switch and toggles via both tile tap and switch tap',
        (tester) async {
      bool value = false;
      final calls = <bool>[];

      Widget buildWidget() => StatefulBuilder(
            builder: (context, setState) => SettingsSwitch(
              initialVal: value,
              title: 'Send Read Receipts',
              subtitle: 'Let others know when you read messages',
              onChanged: (next) {
                calls.add(next);
                setState(() => value = next);
              },
            ),
          );

      // iOS skin uses CupertinoSwitch
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(_wrapApp(buildWidget()));
      expect(find.byType(CupertinoSwitch), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Send Read Receipts'), findsOneWidget);
      expect(find.text('Let others know when you read messages'), findsOneWidget);

      // Tap tile text -> flips false -> true
      await tester.tap(find.text('Send Read Receipts'));
      await tester.pump();
      expect(calls, [true]);

      // Tap switch directly -> flips true -> false
      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pump();
      expect(calls, [true, false]);

      // Material skin uses Material Switch
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(_wrapApp(buildWidget()));
      expect(find.byType(Switch), findsOneWidget);
      expect(find.byType(CupertinoSwitch), findsNothing);
    });

    testWidgets('SettingsTile handles tap, long-press, null callbacks, and activePage tablet highlight', (tester) async {
      int taps = 0;
      int longPresses = 0;

      // Wide viewport + tabletMode enabled so activePage highlighting activates
      settingsSvc.settings.tabletMode.value = true;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              SettingsTile(
                title: 'Appearance',
                subtitle: 'Themes & skins',
                trailing: const Icon(Icons.chevron_right),
                activePage: _FakeSettingsPage,
                onTap: () => taps++,
                onLongPress: () => longPresses++,
              ),
              const SettingsTile(title: 'Read-only Info', subtitle: 'No callbacks'),
            ],
          ),
          size: const Size(1100, 800),
        ),
      );

      await tester.tap(find.text('Appearance'));
      await tester.longPress(find.text('Appearance'));
      await tester.pump();
      expect(taps, 1);
      expect(longPresses, 1);

      // Tapping tile with null callbacks is a safe no-op
      await tester.tap(find.text('Read-only Info'));
      await tester.pump();

      // Inactive initially -> ColoredBox is transparent
      ColoredBox findTileBox() => tester.widgetList<ColoredBox>(
            find.descendant(of: find.byType(SettingsTile).first, matching: find.byType(ColoredBox)),
          ).first;
      expect(findTileBox().color, Colors.transparent);

      // Activate matching settings page -> ColoredBox switches to primary color & wraps trailing in ColorFiltered
      NavigationSvc.activeSettingsPage.value = _FakeSettingsPage;
      await tester.pump();
      expect(findTileBox().color, isNot(Colors.transparent));
      expect(
        find.descendant(of: find.byType(SettingsTile).first, matching: find.byType(ColorFiltered)),
        findsOneWidget,
      );

      NavigationSvc.activeSettingsPage.value = null;
      await tester.pump();
      expect(findTileBox().color, Colors.transparent);
    });

    testWidgets('SettingsSlider formats value, swaps CupertinoSlider vs Material Slider by skin, and disables when update is null',
        (tester) async {
      double current = 2.0;
      double? ended;

      // iOS skin -> CupertinoSlider
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => SettingsSlider(
              startingVal: current,
              min: 0,
              max: 10,
              divisions: 10,
              formatValue: (v) => '${v.toInt()}px',
              update: (v) => setState(() => current = v),
              onChangeEnd: (v) => ended = v,
            ),
          ),
        ),
      );
      expect(find.byType(CupertinoSlider), findsOneWidget);
      expect(find.text('2px'), findsOneWidget);

      // Material skin -> Material Slider + drag updates value
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) => SettingsSlider(
              startingVal: current,
              min: 0,
              max: 10,
              divisions: 10,
              formatValue: (v) => '${v.toInt()}px',
              update: (v) => setState(() => current = v),
              onChangeEnd: (v) => ended = v,
            ),
          ),
        ),
      );
      expect(find.byType(Slider), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(150, 0));
      await tester.pump();
      expect(current, greaterThan(2.0));
      expect(ended, current);

      // Disabled slider (update == null) and default toString() formatting
      await tester.pumpWidget(
        _wrapApp(
          const SettingsSlider(
            startingVal: 5.0,
            min: 0,
            max: 10,
            divisions: 10,
          ),
        ),
      );
      expect(find.text('5.0'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    });

    testWidgets('SettingsOptions renders CupertinoSegmentedControl on iOS, DropdownButton and modern menu on Material',
        (tester) async {
      String selected = 'auto';

      // iOS skin with useCupertino: true
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(
          SettingsOptions<String>(
            title: 'Theme Mode',
            options: const ['auto', 'light', 'dark'],
            initial: selected,
            onChanged: (v) => selected = v ?? selected,
          ),
        ),
      );
      expect(find.byType(CupertinoSlidingSegmentedControl<String>), findsOneWidget);
      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(selected, 'dark');

      // Material skin with standard DropdownButton and empty title omitted
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          SettingsOptions<String>(
            title: '',
            options: const ['auto', 'light', 'dark'],
            initial: selected,
            capitalize: false,
            onChanged: (v) => selected = v ?? selected,
          ),
        ),
      );
      expect(find.byType(DropdownButton<String>), findsOneWidget);
      expect(find.text('dark'), findsOneWidget);

      // Material skin with useModernMenu: true -> opens popup menu and updates on tap
      int materialTaps = 0;
      await tester.pumpWidget(
        _wrapApp(
          SettingsOptions<String>(
            title: 'Log Level',
            subtitle: 'Verbosity',
            options: const ['info', 'error'],
            initial: 'info',
            useModernMenu: true,
            onMaterialTap: () => materialTaps++,
            onChanged: (v) => selected = v ?? selected,
          ),
        ),
      );
      expect(find.text('Log Level'), findsOneWidget);
      expect(find.text('Verbosity'), findsOneWidget);

      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();
      expect(materialTaps, 1);
      expect(find.text('Error'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);

      await tester.tap(find.text('Error'));
      await tester.pumpAndSettle();
      expect(selected, 'error');
    });

    testWidgets('SettingsHeader, SettingsDivider, SettingsSubtitle, SettingsLeadingIcon, and SettingsSection adapt to iOS / Material / Samsung skins',
        (tester) async {
      final items = [
        const SearchableSettingItem(title: 'First', child: SettingsTile(title: 'First')),
        const SearchableSettingItem(title: 'Second', child: SettingsTile(title: 'Second')),
      ];

      Widget buildLayout() => Column(
            key: ValueKey(settingsSvc.settings.skin.value),
            children: [
              const SettingsHeader(
                iosSubtitle: TextStyle(fontSize: 13),
                materialSubtitle: TextStyle(fontSize: 14),
                text: 'General',
              ),
              SettingsSection(backgroundColor: Colors.white, searchableSettingsItems: items),
              const SettingsSection(backgroundColor: Colors.white, children: []),
              const SettingsDivider(),
              const SettingsSubtitle(subtitle: 'Helpful explanation', unlimitedSpace: true),
              const SettingsLeadingIcon(iosIcon: CupertinoIcons.bell, materialIcon: Icons.notifications),
            ],
          );

      // iOS: shows header text, interleaves SettingsDivider (renders Divider), uses iosIcon
      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(_wrapApp(buildLayout()));
      expect(find.text('GENERAL'), findsOneWidget);
      expect(find.byType(Divider), findsNWidgets(2));
      expect(find.byType(M3ESection), findsNothing);
      expect(find.byIcon(CupertinoIcons.bell), findsOneWidget);
      expect(tester.widget<Text>(find.text('Helpful explanation')).maxLines, 100);

      // Material: shows header text, strips SettingsDivider into M3ESection, uses materialIcon
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(_wrapApp(buildLayout()));
      expect(find.text('General'), findsOneWidget);
      expect(find.byType(Divider), findsNothing);
      expect(find.byType(M3ESection), findsOneWidget);
      expect(find.byIcon(Icons.notifications), findsOneWidget);

      // Samsung: SettingsHeader hides text (renders spacer), SettingsLeadingIcon uses SquircleBorder
      settingsSvc.settings.skin.value = Skins.Samsung;
      await tester.pumpWidget(_wrapApp(buildLayout()));
      expect(find.text('General'), findsNothing);
      expect(find.text('GENERAL'), findsNothing);
      final leadingMaterials = tester.widgetList<Material>(
        find.descendant(of: find.byType(SettingsLeadingIcon), matching: find.byType(Material)),
      );
      expect(leadingMaterials.any((m) => m.shape is SquircleBorder), isTrue);
    });

    testWidgets('SettingsSearchBar debounces >=3 char queries, preserves casing/cursor across parent rebuilds, clears cleanly, and disposes safely on iOS',
        (tester) async {
      final emitted = <String>[];
      int rebuildCounter = 0;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        _wrapApp(
          StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return Column(
                children: [
                  Text('rebuilds: $rebuildCounter'),
                  SettingsSearchBar(
                    iOS: false,
                    onChanged: (q) {
                      emitted.add(q);
                      setState(() => rebuildCounter++);
                    },
                  ),
                ],
              );
            },
          ),
        ),
      );

      // Short query (< 3 chars) does not emit even after debounce window
      await tester.enterText(find.byType(SearchBar), 'th');
      await tester.pump(const Duration(milliseconds: 600));
      expect(emitted, isEmpty);

      // Mixed-case query >= 3 chars emits lowercased query after 500ms debounce
      await tester.enterText(find.byType(SearchBar), 'Theme');
      await tester.pump(const Duration(milliseconds: 200));
      expect(emitted, isEmpty); // still debouncing
      await tester.pump(const Duration(milliseconds: 350));
      expect(emitted, ['theme']);

      // Parent rebuild triggered by onChanged MUST NOT clobber user's typed casing or cursor in the text field
      outerSetState(() => rebuildCounter++);
      await tester.pump();
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.controller.text, 'Theme');

      // Tapping Clear button emits empty string immediately and clears text
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pump();
      expect(emitted.last, '');
      expect(editable.controller.text, '');

      // iOS variant: unmounting mid-frame after typing must not invoke onChanged on disposed widget
      final iosEmitted = <String>[];
      await tester.pumpWidget(_wrapApp(SettingsSearchBar(iOS: true, onChanged: iosEmitted.add)));
      await tester.enterText(find.byType(CupertinoSearchTextField), 'notif');
      // Immediately unmount before post-frame callback runs
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump(const Duration(milliseconds: 600));
      expect(iosEmitted, isEmpty);
    });

    testWidgets('EmptySearchResult & SearchBreadcrumbTile render content and handle tap', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              const EmptySearchResult(searchQuery: 'foobar'),
              SearchBreadcrumbTile(
                origin: 'Appearance',
                destination: 'Theme Settings',
                onTap: () => tapped = true,
              ),
            ],
          ),
        ),
      );

      expect(find.text('No Results for "foobar"'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Theme Settings'), findsOneWidget);

      await tester.tap(find.text('Theme Settings'));
      await tester.pump();
      expect(tapped, isTrue);
    });
  });

  // ===========================================================================
  // Part 2: Chat Creator Logic & Widgets
  // ===========================================================================

  group('ChatCreatorUtils matching & filtering', () {
    test('addressesMatch is symmetric across phone formats, case-insensitive for emails, and rejects mismatches', () {
      // Exact & formatted phone matching in both directions
      expect(ChatCreatorUtils.addressesMatch('+15551234567', '5551234567'), isTrue);
      expect(ChatCreatorUtils.addressesMatch('5551234567', '+15551234567'), isTrue);
      expect(ChatCreatorUtils.addressesMatch('+1 (555) 123-4567', '555-123-4567'), isTrue);
      expect(ChatCreatorUtils.addressesMatch('555-123-4567', '+1 (555) 123-4567'), isTrue);

      // Email matching is case-insensitive
      expect(ChatCreatorUtils.addressesMatch('Alice@Example.com', 'alice@example.com'), isTrue);
      expect(ChatCreatorUtils.addressesMatch('alice@example.com', 'bob@example.com'), isFalse);

      // Cross-type email vs phone rejected in BOTH directions
      expect(ChatCreatorUtils.addressesMatch('1234567', 'user1234567@example.com'), isFalse);
      expect(ChatCreatorUtils.addressesMatch('user1234567@example.com', '1234567'), isFalse);

      // Short code must not suffix-match a full phone number, and empty strings never match
      expect(ChatCreatorUtils.addressesMatch('12345', '+155512345'), isFalse);
      expect(ChatCreatorUtils.addressesMatch('', ''), isFalse);
    });

    test('chatMatchesSelectedContacts requires 1-to-1 bijection so duplicate addresses cannot falsely match a group chat', () {
      final alice = Handle(id: 1, address: '+15551234567');
      final bob = Handle(id: 2, address: '+15559998888');
      final groupChat = _makeChat(
        id: 1,
        guid: 'iMessage;+;group-1',
        isGroup: true,
        handles: [alice, bob],
      );

      // Order-independent & format-tolerant match succeeds
      expect(
        ChatCreatorUtils.chatMatchesSelectedContacts(groupChat, ['555-999-8888', '+1 (555) 123-4567']),
        isTrue,
      );

      // Duplicate representations of Alice MUST NOT match a 2-person chat containing [Alice, Bob]
      expect(
        ChatCreatorUtils.chatMatchesSelectedContacts(groupChat, ['5551234567', '+15551234567']),
        isFalse,
      );

      // Mismatched participant count fails immediately
      expect(ChatCreatorUtils.chatMatchesSelectedContacts(groupChat, ['+15551234567']), isFalse);
    });

    test('filterContacts and filterChats handle mixed-case queries, nicknames, formatted phones, emails, and service filtering', () {
      final alice = _makeContact(
        id: 1,
        name: 'Alice Wonder',
        nickname: 'Ali',
        phones: const [ContactPhone(number: '+1 (555) 123-4567', label: 'mobile')],
        emails: const [ContactEmail(address: 'Alice@Example.com', label: 'work')],
      );
      final bob = _makeContact(
        id: 2,
        name: 'Bob Builder',
        phones: const [ContactPhone(number: '+1 555-999-0000', label: 'home')],
      );

      // Mixed-case display name, nickname, formatted phone, and email
      expect(ChatCreatorUtils.filterContacts([alice, bob], 'ALICE'), [alice]);
      expect(ChatCreatorUtils.filterContacts([alice, bob], 'Ali'), [alice]);
      expect(ChatCreatorUtils.filterContacts([alice, bob], '(555) 123'), [alice]);
      expect(ChatCreatorUtils.filterContacts([alice, bob], 'EXAMPLE.COM'), [alice]);
      expect(ChatCreatorUtils.filterContacts([alice, bob], '9990000'), [bob]);

      final imsgChat = _makeChat(
        id: 1,
        guid: 'iMessage;-;Alice@Example.com',
        handles: [Handle(id: 1, address: 'Alice@Example.com', contacts: [alice])],
      );
      final smsChat = _makeChat(
        id: 2,
        guid: 'SMS;-;+15559990000',
        handles: [Handle(id: 2, address: '+15559990000', contacts: [bob])],
      );

      expect(ChatCreatorUtils.filterChats([imsgChat, smsChat], 'ALICE', ChatServiceType.iMessage), [imsgChat]);
      expect(ChatCreatorUtils.filterChats([imsgChat, smsChat], 'alice@example', ChatServiceType.iMessage), [imsgChat]);
      expect(ChatCreatorUtils.filterChats([imsgChat, smsChat], 'ALICE', ChatServiceType.sms), isEmpty);
      expect(ChatCreatorUtils.filterChats([imsgChat, smsChat], 'BOB', ChatServiceType.sms), [smsChat]);
      expect(ChatCreatorUtils.filterChats([imsgChat, smsChat], '', ChatServiceType.rcs), isEmpty);
    });
  });

  group('ChatCreatorController logic & guards', () {
    test('normalizeToE164 normalizes structurally possible US 555 numbers, preserves + prefix, and falls back on short codes', () {
      final controller = ChatCreatorController()..onInit();
      addTearDown(controller.onClose);

      expect(controller.normalizeToE164('5551234567'), '+15551234567');
      expect(controller.normalizeToE164('(555) 123-4567'), '+15551234567');
      expect(controller.normalizeToE164('+447911123456'), '+447911123456');
      expect(controller.normalizeToE164('12345'), '12345');
    });

    testWidgets('deduplicates recipients across formats, enforces group chat guard on 2nd contact, and auto-submits single valid SMS address',
        (tester) async {
      // Seed a contact with both phone & email into in-memory Drift so _loadData() populates it.
      await ContactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'native-dual',
          displayName: 'Dual User',
          firstName: 'Dual',
          isNative: true,
          phoneNumbers: const [ContactPhone(number: '+15552223333', label: 'mobile')],
          emailAddresses: const [ContactEmail(address: 'dual@example.com', label: 'work')],
        ),
      );

      // Default serverDetails is Catalina-or-earlier (canCreateGroupChats == true)
      final controller = ChatCreatorController();
      controller.onInit();
      addTearDown(controller.onClose);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();

      // Add recipient then attempt duplicate with different formatting & case -> deduplicated
      await controller.addSelected(SelectedContact(displayName: 'Alice', address: '+15551234567'));
      await controller.addSelected(SelectedContact(displayName: 'Alice', address: '(555) 123-4567'));
      expect(controller.selectedContacts, hasLength(1));

      await controller.addSelected(SelectedContact(displayName: 'Email', address: 'Alice@Example.com'));
      await controller.addSelected(SelectedContact(displayName: 'Email', address: 'alice@example.com'));
      expect(controller.selectedContacts, hasLength(2));

      // addSelectedFromChat also deduplicates across differing phone formats
      await controller.addSelectedFromChat([
        SelectedContact(displayName: 'Alice', address: '555-123-4567'),
        SelectedContact(displayName: 'Charlie', address: '+15554445555'),
      ]);
      expect(controller.selectedContacts, hasLength(3));

      // Switching service to SMS clears selection and filters valid addresses for SMS
      await controller.onServiceChanged(ChatServiceType.sms);
      expect(controller.selectedService.value, ChatServiceType.sms);
      expect(controller.selectedContacts, isEmpty);
      expect(controller.filteredContacts, hasLength(1));

      // Pressing Enter with 1 filtered contact that has 1 phone + 1 email in SMS mode
      // MUST auto-select the single valid SMS phone number!
      controller.addressController.text = 'Dual';
      controller.addressOnSubmitted();
      await tester.pump();
      expect(controller.selectedContacts, hasLength(1));
      expect(controller.selectedContacts.first.address, '+15552223333');

      // When server cannot create group chats (Big Sur+, Private API disabled),
      // adding a SECOND contact must be blocked (not allowed until 3rd!).
      // Use web capabilities so showSnackbar doesn't touch native bitsdojo_window FFI.
      setCapabilitiesForTesting(PlatformCapabilities.web());
      await PrefsSvc.server.setServerDetails(macOSVersion: 13, serverVersion: '1.9.0', serverVersionCode: 100009);
      final freshSettings = SettingsService();
      GetIt.I.unregister<SettingsService>();
      GetIt.I.registerSingleton<SettingsService>(freshSettings);
      await freshSettings.init(headless: true);
      freshSettings.settings.enablePrivateAPI.value = false;
      expect(controller.canCreateGroupChats, isFalse);

      await controller.addSelected(SelectedContact(displayName: 'Blocked Second', address: '+15558887777'));
      // Flush GetX snackbar 4s display timer & dismiss animation cleanly (fake async)
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(controller.selectedContacts, hasLength(1));
    });
  });

  group('Chat Creator widgets', () {
    testWidgets('SelectedContactChip formats phone numbers, updates color reactively on serviceType, and calls onRemove',
        (tester) async {
      bool removed = false;
      final contact = SelectedContact(displayName: '+15551234567', address: '+15551234567');

      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(
          SelectedContactChip(
            contact: contact,
            onRemove: () => removed = true,
          ),
        ),
      );
      expect(find.byIcon(CupertinoIcons.xmark), findsOneWidget);
      // Phone number displayName is formatted
      expect(find.textContaining('555'), findsOneWidget);

      // Update serviceType reactively (iMessage -> SMS)
      contact.serviceType.value = ChatServiceType.iMessage;
      await tester.pump();
      contact.serviceType.value = ChatServiceType.sms;
      await tester.pump();

      await tester.tap(find.byType(SelectedContactChip));
      await tester.pump();
      expect(removed, isTrue);

      // Material skin uses Icons.close
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          SelectedContactChip(
            contact: SelectedContact(displayName: 'Alice', address: 'alice@example.com'),
            onRemove: () {},
          ),
        ),
      );
      expect(find.text('Alice'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('MessageTypeToggle and ServiceTypePicker reflect active service and hide RCS', (tester) async {
      int? toggledIndex;
      await tester.pumpWidget(
        _wrapApp(
          MessageTypeToggle(
            selectedService: ChatServiceType.iMessage,
            onToggle: (i) => toggledIndex = i,
          ),
        ),
      );
      expect(find.text('iMessage'), findsOneWidget);
      expect(find.text('SMS Forwarding'), findsOneWidget);
      await tester.tap(find.text('SMS Forwarding'));
      await tester.pump();
      expect(toggledIndex, 1);

      final controller = ChatCreatorController();
      controller.onInit();
      addTearDown(controller.onClose);

      await tester.pumpWidget(_wrapApp(ServiceTypePicker(controller: controller)));
      await tester.pump();
      expect(find.text('iMessage'), findsOneWidget);
      expect(find.text('SMS'), findsOneWidget);
      expect(find.text('RCS'), findsNothing);

      await tester.tap(find.text('SMS'));
      await tester.pump();
      expect(controller.selectedService.value, ChatServiceType.sms);
    });

    testWidgets('SearchContactTile deduplicates phones/emails, hides emails in SMS mode, masks redacted info, and avoids duplicate selection',
        (tester) async {
      final controller = ChatCreatorController();
      controller.onInit();
      addTearDown(controller.onClose);

      final contact = _makeContact(
        id: 50,
        name: 'Jane Doe',
        phones: const [
          ContactPhone(number: '+1 (555) 111-2222', label: 'mobile'),
          ContactPhone(number: '+15551112222', label: 'work'), // duplicate by digits
        ],
        emails: const [
          ContactEmail(address: 'Jane@Example.com', label: 'work'),
          ContactEmail(address: 'jane@example.com ', label: 'home'), // duplicate case-insensitively
        ],
      );

      await tester.pumpWidget(_wrapApp(SearchContactTile(contact: contact, controller: controller)));
      await tester.pump();

      // Deduplicated to 1 phone row + 1 email row
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('Jane Doe'), findsNWidgets(2));

      // Switch to SMS -> email row hidden
      controller.selectedService.value = ChatServiceType.sms;
      await tester.pump();
      expect(find.byType(ListTile), findsOneWidget);

      // Switch back to iMessage and enable redacted mode -> name & address masked
      controller.selectedService.value = ChatServiceType.iMessage;
      settingsSvc.settings.hideContactInfo.value = true;
      settingsSvc.settings.redactedMode.value = true;
      await tester.pump();
      expect(find.text('Jane Doe'), findsNothing);
      expect(find.text('Contact'), findsNWidgets(2));
      settingsSvc.settings.redactedMode.value = false;
      await tester.pump();

      // Pre-select normalized phone; tapping formatted phone row must NOT add duplicate
      controller.selectedContacts.add(SelectedContact(displayName: 'Jane Doe', address: '5551112222'));
      await tester.tap(find.byType(ListTile).first);
      await tester.pump();
      expect(controller.selectedContacts, hasLength(1));
    });

    testWidgets('RecipientChipsRow removes last chip on Backspace when empty/collapsed at 0, but preserves chips when deleting selected text',
        (tester) async {
      final controller = ChatCreatorController(
        initialSelected: [
          SelectedContact(displayName: 'Alice', address: '+15551110000'),
          SelectedContact(displayName: 'Bob', address: '+15552220000'),
        ],
      );
      controller.onInit();
      addTearDown(controller.onClose);

      await tester.pumpWidget(_wrapApp(RecipientChipsRow(controller: controller)));
      await tester.pump();
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('Bob'), findsOneWidget);

      // Focus address field, type text, select ALL text (selection.start == 0, selection.end == 5)
      await tester.tap(find.byType(CupertinoTextField));
      await tester.pump();
      controller.addressController.value = const TextEditingValue(
        text: 'hello',
        selection: TextSelection(baseOffset: 0, extentOffset: 5),
      );
      await tester.pump();

      // Backspace with non-collapsed selection starting at 0 MUST NOT delete Bob chip
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller.selectedContacts, hasLength(2));

      // Empty text field -> Backspace removes last chip (Bob)
      controller.addressController.clear();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(controller.selectedContacts, hasLength(1));
      expect(controller.selectedContacts.first.displayName, 'Alice');

      // Flush any debounce timer from addressController mutations cleanly
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
