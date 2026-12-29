import 'package:bluebubbles/app/components/animated_dropdown_menu.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_group_widget.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/app/components/bb_chip.dart';
import 'package:bluebubbles/app/components/bb_slider.dart';
import 'package:bluebubbles/app/components/bb_switch.dart';
import 'package:bluebubbles/app/components/charts/donut_chart.dart';
import 'package:bluebubbles/app/components/charts/legend_grid.dart';
import 'package:bluebubbles/app/components/charts/stat_tile.dart';
import 'package:bluebubbles/app/components/circle_progress_bar.dart';
import 'package:bluebubbles/app/components/custom/custom_error_box.dart';
import 'package:bluebubbles/app/components/m3e/m3e.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/window_effect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues(const {});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

Widget _wrapApp(
  Widget child, {
  Size size = const Size(800, 600),
  ThemeData? theme,
}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: theme ?? ThemeData.light(useMaterial3: true),
      home: Scaffold(body: child),
    ),
  );
}

Handle _makeHandle(
  int id,
  String address, {
  String? firstName,
  String? lastName,
  String? displayName,
  String? color,
}) {
  final contacts = (firstName != null || displayName != null)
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
    color: color,
    contacts: contacts,
  );
}

class _ThrowingToString {
  @override
  String toString() => throw StateError('boom in toString');
}

void main() {
  late SettingsService settingsSvc;
  late HandleService handleSvc;
  late ThemesService themesSvc;
  late SharedPreferencesService prefsSvc;

  setUp(() async {
    Get.reset();
    await GetIt.I.reset();
    setCapabilitiesForTesting(PlatformCapabilities.web());

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    handleSvc = HandleService();
    themesSvc = ThemesService();
    prefsSvc = await _initMockPrefs();

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);
    GetIt.I.registerSingleton<HandleService>(handleSvc);
    GetIt.I.registerSingleton<ThemesService>(themesSvc);
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    handleSvc.init();
  });

  tearDown(() async {
    handleSvc.close();
    Get.reset();
    setCapabilitiesForTesting(null);
    await GetIt.I.reset();
  });

  // ===========================================================================
  // 1. ContactAvatarWidget & ContactAvatarGroupWidget
  // ===========================================================================

  group('ContactAvatarWidget & ContactAvatarGroupWidget', () {
    testWidgets('renders 2-letter initials on iOS, 1-letter on Material, and falls back to person icon when missing', (
      tester,
    ) async {
      settingsSvc.settings.skin.value = Skins.iOS;
      final jane = _makeHandle(1, '+15551112222', firstName: 'Jane', lastName: 'Doe');
      final noContact = _makeHandle(2, '+15553334444');

      await tester.pumpWidget(
        _wrapApp(
          Row(
            children: [
              ContactAvatarWidget(handle: jane, editable: false),
              ContactAvatarWidget(handle: noContact, editable: false),
            ],
          ),
        ),
      );

      expect(find.text('JD'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.person_fill), findsOneWidget);

      // Switching to Material skin truncates initials to 1 letter and switches fallback icon.
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pump();

      expect(find.text('J'), findsOneWidget);
      expect(find.text('JD'), findsNothing);
      expect(find.byIcon(Icons.person), findsOneWidget);
    });

    testWidgets('updates reactively on HandleService updates, avatarScale, and redacted mode toggles', (tester) async {
      settingsSvc.settings.skin.value = Skins.iOS;
      settingsSvc.settings.avatarScale.value = 1.0;

      final handle = _makeHandle(10, '+15550001111');
      await tester.pumpWidget(
        _wrapApp(
          Center(child: ContactAvatarWidget(handle: handle, size: 40, editable: false)),
        ),
      );

      // Initially no contact -> person icon.
      expect(find.byIcon(CupertinoIcons.person_fill), findsOneWidget);

      // Contact sync updates HandleState -> initials appear reactively without widget rebuild.
      handleSvc.updateHandleStates([
        _makeHandle(10, '+15550001111', firstName: 'Ada', lastName: 'Lovelace'),
      ]);
      await tester.pump();
      expect(find.text('AL'), findsOneWidget);

      // Scaling avatarScale updates container dimensions.
      settingsSvc.settings.avatarScale.value = 1.5;
      await tester.pump();
      expect(tester.getSize(find.byKey(const Key('+15550001111-avatar-container'))), const Size(60, 60));

      // Redacted mode with hideContactInfo hides real initials and shows generic icon.
      settingsSvc.settings.redactedMode.value = true;
      settingsSvc.settings.hideContactInfo.value = true;
      settingsSvc.settings.generateFakeAvatars.value = false;
      await tester.pump();
      expect(find.text('AL'), findsNothing);
      expect(find.byIcon(CupertinoIcons.person_fill), findsOneWidget);

      // Disabling redacted mode restores real initials reactively.
      settingsSvc.settings.redactedMode.value = false;
      await tester.pump();
      expect(find.text('AL'), findsOneWidget);

      // Custom handle color updates gradient reactively when colorfulAvatars is enabled.
      settingsSvc.settings.colorfulAvatars.value = true;
      handleSvc.updateHandleStates([
        _makeHandle(10, '+15550001111', firstName: 'Ada', lastName: 'Lovelace', color: 'ff336699'),
      ]);
      await tester.pump();
      final container = tester.widget<Container>(find.byKey(const Key('+15550001111-avatar-container')));
      final gradient = (container.decoration! as BoxDecoration).gradient! as LinearGradient;
      // On iOS, gradient starts at the exact custom color and transitions to a lightened shade.
      expect(gradient.colors.first, HexColor('ff336699'));
    });

    testWidgets('ContactAvatarGroupWidget handles empty, single, multi-participant skins, overflow, and ChatStateScope', (
      tester,
    ) async {
      settingsSvc.settings.skin.value = Skins.iOS;
      settingsSvc.settings.maxAvatarsInGroupWidget.value = 4;

      final h1 = _makeHandle(21, '+111', firstName: 'Ann', lastName: 'Lee');
      final h2 = _makeHandle(22, '+222', firstName: 'Bob', lastName: 'Ray');
      final h3 = _makeHandle(23, '+333', firstName: 'Cal', lastName: 'Kim');
      final h4 = _makeHandle(24, '+444', firstName: 'Dan', lastName: 'Fox');
      final h5 = _makeHandle(25, '+555', firstName: 'Eve', lastName: 'Wu');

      // Empty participants -> single fallback avatar with person icon.
      await tester.pumpWidget(_wrapApp(const ContactAvatarGroupWidget(handles: [])));
      expect(find.byType(ContactAvatarWidget), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.person_fill), findsOneWidget);

      // 5 participants with maxAvatars=4 on iOS -> 3 member avatars + 1 group overflow badge icon.
      await tester.pumpWidget(_wrapApp(ContactAvatarGroupWidget(handles: [h1, h2, h3, h4, h5], size: 50)));
      expect(find.byType(ContactAvatarWidget), findsNWidgets(3));
      expect(find.byIcon(CupertinoIcons.group_solid), findsOneWidget);

      // Material skin renders up to 4 aligned avatars without the iOS overflow badge.
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pump();
      expect(find.byType(ContactAvatarWidget), findsNWidgets(4));
      expect(find.byIcon(CupertinoIcons.group_solid), findsNothing);

      // Reactive path via ChatStateScope rebuilds when chatState.participants changes.
      settingsSvc.settings.skin.value = Skins.iOS;
      final chatState = ChatState(Chat(guid: 'iMessage;+;grp', style: 43, handles: [h1]));
      addTearDown(chatState.dispose);

      await tester.pumpWidget(
        _wrapApp(
          ChatStateScope(
            chatState: chatState,
            child: const ContactAvatarGroupWidget(size: 48),
          ),
        ),
      );
      expect(find.byType(ContactAvatarWidget), findsOneWidget);
      expect(find.text('AL'), findsOneWidget);

      chatState.participants.add(handleSvc.getOrCreateHandleState(h2));
      await tester.pump();
      expect(find.byType(ContactAvatarWidget), findsNWidgets(2));
      expect(find.text('BR'), findsOneWidget);
    });
  });

  // ===========================================================================
  // 2. BBSwitch & BBSlider
  // ===========================================================================

  group('BBSwitch & BBSlider', () {
    testWidgets('BBSwitch selects CupertinoSwitch on iOS, Switch on Material/Samsung, and invokes onChanged', (
      tester,
    ) async {
      bool? lastValue;
      settingsSvc.settings.skin.value = Skins.iOS;

      await tester.pumpWidget(
        _wrapApp(
          BBSwitch(value: false, activeColor: Colors.green, onChanged: (v) => lastValue = v),
        ),
      );
      expect(find.byType(CupertinoSwitch), findsOneWidget);
      expect(find.byType(Switch), findsNothing);

      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pump();
      expect(lastValue, isTrue);

      // Material skin renders Material Switch and respects disabled (onChanged == null).
      settingsSvc.settings.skin.value = Skins.Material;
      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              BBSwitch(key: const ValueKey('enabled'), value: true, onChanged: (v) => lastValue = v),
              const BBSwitch(key: ValueKey('disabled'), value: true, onChanged: null),
            ],
          ),
        ),
      );
      expect(find.byType(CupertinoSwitch), findsNothing);
      expect(find.byType(Switch), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('enabled')));
      await tester.pump();
      expect(lastValue, isFalse);

      // Tapping disabled switch does not fire.
      lastValue = null;
      await tester.tap(find.byKey(const ValueKey('disabled')));
      await tester.pump();
      expect(lastValue, isNull);
    });

    testWidgets('BBSlider renders CupertinoSlider on iOS and M3E Slider on Material, firing drag callbacks', (
      tester,
    ) async {
      double value = 50;
      double? started;
      double? ended;

      settingsSvc.settings.skin.value = Skins.iOS;
      await tester.pumpWidget(
        _wrapApp(
          Center(
            child: SizedBox(
              width: 300,
              child: BBSlider(
                value: value,
                min: 0,
                max: 100,
                divisions: 10,
                onChangeStart: (v) => started = v,
                onChanged: (v) => value = v,
                onChangeEnd: (v) => ended = v,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(CupertinoSlider), findsOneWidget);
      expect(find.byType(Slider), findsNothing);

      // Thumb sits at the center (50/100) so dragging from center hits the CupertinoSlider thumb.
      await tester.drag(find.byType(CupertinoSlider), const Offset(80, 0));
      await tester.pump();
      expect(started, isNotNull);
      expect(value, greaterThan(50));
      expect(ended, isNotNull);

      // Material skin wraps Slider in M3E SliderTheme (trackHeight == 16).
      settingsSvc.settings.skin.value = Skins.Material;
      double matValue = 0.5;
      await tester.pumpWidget(
        _wrapApp(
          Center(
            child: SizedBox(
              width: 300,
              child: BBSlider(
                value: matValue,
                min: 0,
                max: 1,
                divisions: 4,
                label: '50%',
                onChanged: (v) => matValue = v,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Slider), findsOneWidget);
      final sliderTheme = tester.widget<SliderTheme>(find.byType(SliderTheme));
      expect(sliderTheme.data.trackHeight, M3ESlider.trackHeight);

      await tester.tap(find.byType(Slider));
      await tester.pump();
      expect(matValue, closeTo(0.5, 0.25));
    });
  });

  // ===========================================================================
  // 3. BBChip
  // ===========================================================================

  group('BBChip', () {
    testWidgets('supports selectable, deletable, press/longPress, tapEnabled=false, and dark/light themes', (
      tester,
    ) async {
      bool? selectedResult;
      var deletedCount = 0;
      var pressedCount = 0;
      var longPressedCount = 0;

      await tester.pumpWidget(
        _wrapApp(
          Wrap(
            spacing: 8,
            children: [
              BBChip(
                key: const ValueKey('selectable'),
                label: const Text('Unread'),
                selected: true,
                showCheckmark: true,
                selectedColor: Colors.indigo,
                onSelected: (v) => selectedResult = v,
              ),
              BBChip(
                key: const ValueKey('deletable'),
                avatar: const Icon(Icons.person, size: 16),
                label: const Text('Alice Johnson with a very long contact label'),
                onPressed: () => pressedCount++,
                onLongPress: () => longPressedCount++,
                onDeleted: () => deletedCount++,
              ),
              BBChip(
                key: const ValueKey('disabled-tap'),
                label: const Text('Read-only'),
                tapEnabled: false,
                onPressed: () => pressedCount++,
              ),
            ],
          ),
          theme: ThemeData.dark(useMaterial3: true),
        ),
      );

      // Selectable chip passes selectedColor to RawChip border and toggles on tap.
      final selectableRaw = tester.widget<RawChip>(
        find.descendant(of: find.byKey(const ValueKey('selectable')), matching: find.byType(RawChip)),
      );
      expect(selectableRaw.side?.color, Colors.indigo);
      expect(selectableRaw.showCheckmark, isTrue);

      await tester.tap(find.text('Unread'));
      await tester.pump();
      expect(selectedResult, isFalse);

      // Deletable chip renders close icon and handles tap, long-press, and delete independently.
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.tap(find.text('Alice Johnson with a very long contact label'));
      await tester.pump();
      expect(pressedCount, 1);

      await tester.longPress(find.text('Alice Johnson with a very long contact label'));
      await tester.pump();
      expect(longPressedCount, 1);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(deletedCount, 1);

      // tapEnabled: false suppresses taps.
      await tester.tap(find.text('Read-only'));
      await tester.pump();
      expect(pressedCount, 1);
    });
  });

  // ===========================================================================
  // 4. AnimatedDropdownMenu + DropdownMenuCard + MenuItemRow
  // ===========================================================================

  group('AnimatedDropdownMenu', () {
    testWidgets('opens overlay menu, invokes MenuItemRow tap, dismisses on outside tap, and adjusts anchors', (
      tester,
    ) async {
      var itemTapped = 0;
      settingsSvc.settings.windowEffect.value = WindowEffect.disabled;

      Widget buildMenuAt(Alignment alignment) {
        return _wrapApp(
          Align(
            alignment: alignment,
            child: AnimatedDropdownMenu(
              menuWidth: 200,
              trigger: (_, showMenu) => ElevatedButton(
                onPressed: showMenu,
                child: const Text('OPEN_MENU'),
              ),
              menuBuilder: (_, hideMenu) => DropdownMenuCard(
                width: 200,
                children: [
                  MenuItemRow(
                    icon: Icons.settings,
                    label: 'Settings',
                    onTap: () async {
                      itemTapped++;
                      await hideMenu();
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // Trigger at top-right -> grows left (targetAnchor.x == 1.0) and opens below (y == 1.0).
      await tester.pumpWidget(buildMenuAt(Alignment.topRight));
      expect(find.text('Settings'), findsNothing);

      await tester.tap(find.text('OPEN_MENU'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Settings'), findsOneWidget);

      final followerTopRight = tester.widget<CompositedTransformFollower>(find.byType(CompositedTransformFollower));
      expect(followerTopRight.targetAnchor, const Alignment(1.0, 1.0));
      expect(followerTopRight.followerAnchor, const Alignment(1.0, -1.0));

      // Tap MenuItemRow -> callback fires and hideMenu dismisses overlay after reverse animation.
      await tester.tap(find.text('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(itemTapped, 1);
      expect(find.text('Settings'), findsNothing);

      // Trigger at bottom-left -> flips to grow right (x == -1.0) and open above (y == -1.0).
      await tester.pumpWidget(buildMenuAt(Alignment.bottomLeft));
      await tester.tap(find.text('OPEN_MENU'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Settings'), findsOneWidget);

      final followerBottomLeft = tester.widget<CompositedTransformFollower>(find.byType(CompositedTransformFollower));
      expect(followerBottomLeft.targetAnchor, const Alignment(-1.0, -1.0));
      expect(followerBottomLeft.followerAnchor, const Alignment(-1.0, 1.0));

      // Tap outside barrier -> dismisses menu cleanly.
      await tester.tapAt(const Offset(750, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Settings'), findsNothing);
    });

    testWidgets('disposes cleanly both when never opened and while menu overlay is open', (tester) async {
      // Case 1: mount and immediately dispose WITHOUT ever opening (verifies eager AnimationController init).
      await tester.pumpWidget(
        _wrapApp(
          AnimatedDropdownMenu(
            menuWidth: 180,
            trigger: (_, showMenu) => TextButton(onPressed: showMenu, child: const Text('NEVER_OPENED')),
            menuBuilder: (_, _) => const DropdownMenuCard(width: 180, children: [Text('HIDDEN')]),
          ),
        ),
      );
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      expect(tester.takeException(), isNull);

      // Case 2: open menu, then dispose parent while overlay is still visible -> overlay must be removed cleanly.
      await tester.pumpWidget(
        _wrapApp(
          AnimatedDropdownMenu(
            menuWidth: 180,
            trigger: (_, showMenu) => TextButton(onPressed: showMenu, child: const Text('OPEN_THEN_DISPOSE')),
            menuBuilder: (_, _) => const DropdownMenuCard(width: 180, children: [Text('OPEN_ITEM')]),
          ),
        ),
      );
      await tester.tap(find.text('OPEN_THEN_DISPOSE'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('OPEN_ITEM'), findsOneWidget);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await tester.pump();
      expect(find.text('OPEN_ITEM'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // ===========================================================================
  // 5. M3ESection, M3EListTile, M3EButtonGroup, M3ETonalButton, M3EShapes
  // ===========================================================================

  group('M3E components', () {
    testWidgets('M3ESection filters SizedBox.shrink children, applies grouped radii, and supports error tone', (
      tester,
    ) async {
      // All hidden -> collapses to SizedBox.shrink without ClipRRect containers.
      await tester.pumpWidget(
        _wrapApp(
          const M3ESection(
            backgroundColor: Colors.white,
            children: [SizedBox.shrink(), SizedBox(width: 0, height: 0)],
          ),
        ),
      );
      expect(find.byType(ClipRRect), findsNothing);

      // 3 visible children interspersed with SizedBox.shrink -> top/middle/bottom grouped radii.
      await tester.pumpWidget(
        _wrapApp(
          const M3ESection(
            backgroundColor: Colors.white,
            tone: M3ESectionTone.error,
            children: [
              SizedBox.shrink(),
              Text('Row 1'),
              SizedBox.shrink(),
              Text('Row 2'),
              Text('Row 3'),
              SizedBox.shrink(),
            ],
          ),
        ),
      );

      final clips = tester.widgetList<ClipRRect>(find.byType(ClipRRect)).toList();
      expect(clips.length, 3);
      expect(clips[0].borderRadius, M3EShapes.grouped(0, 3));
      expect(clips[1].borderRadius, M3EShapes.grouped(1, 3));
      expect(clips[2].borderRadius, M3EShapes.grouped(2, 3));

      // Error tone blends backgroundColor toward errorContainer.
      final container = tester.widget<Container>(
        find.descendant(of: find.byType(ClipRRect).first, matching: find.byType(Container)),
      );
      expect(container.color, isNot(Colors.white));
    });

    testWidgets('M3EListTile renders supportingText, trailing, nested indent, destructive color, and handles taps', (
      tester,
    ) async {
      var tapped = 0;
      var longPressed = 0;
      final theme = ThemeData.light(useMaterial3: true);

      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              M3EListTile(
                icon: Icons.delete_outline,
                title: 'Delete Conversation',
                supportingText: 'Removes all local messages permanently',
                trailing: const Icon(Icons.chevron_right),
                destructive: true,
                nested: true,
                onTap: () => tapped++,
                onLongPress: () => longPressed++,
              ),
              const M3EListTile(
                icon: Icons.palette,
                title: 'Brand Icon Override',
                iconColor: Colors.purple,
              ),
            ],
          ),
          theme: theme,
        ),
      );

      expect(find.text('Delete Conversation'), findsOneWidget);
      expect(find.text('Removes all local messages permanently'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);

      final destructiveTitle = tester.widget<Text>(find.text('Delete Conversation'));
      expect(destructiveTitle.style?.color, theme.colorScheme.error);
      final brandIcon = tester.widget<Icon>(find.byIcon(Icons.palette));
      expect(brandIcon.color, Colors.purple);

      await tester.tap(find.text('Delete Conversation'));
      await tester.pump();
      expect(tapped, 1);

      await tester.longPress(find.text('Delete Conversation'));
      await tester.pump();
      expect(longPressed, 1);
    });

    testWidgets('M3EButtonGroup wraps responsively and M3ETonalButton enforces enabled/disabled semantics', (
      tester,
    ) async {
      final tapped = <String>[];
      var longPressed = 0;

      // Empty group renders nothing.
      await tester.pumpWidget(_wrapApp(const M3EButtonGroup(items: [])));
      expect(find.byType(M3ETonalButton), findsNothing);

      // 4 items in 400px -> fits in 1 Row (400 / 72 = 5 >= 4).
      final items4 = [
        M3EButtonGroupItem(icon: Icons.call, label: 'Call', onPressed: () => tapped.add('Call')),
        M3EButtonGroupItem(
          icon: Icons.videocam,
          label: 'Video',
          onPressed: () => tapped.add('Video'),
          onLongPress: () => longPressed++,
        ),
        M3EButtonGroupItem(icon: Icons.search, label: 'Search', onPressed: () => tapped.add('Search')),
        M3EButtonGroupItem(icon: Icons.notifications_off, label: 'Mute', onPressed: () => tapped.add('Mute')),
      ];

      await tester.pumpWidget(
        _wrapApp(
          Center(child: SizedBox(width: 400, child: M3EButtonGroup(items: items4))),
        ),
      );
      expect(find.byType(Row), findsOneWidget);
      expect(find.byType(M3ETonalButton), findsNWidgets(4));

      await tester.tap(find.text('Call'));
      await tester.longPress(find.text('Video'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tapped, ['Call']);
      expect(longPressed, 1);

      // Narrow 180px (180 / 72 = 2 per row) -> wraps 4 items into 2 balanced Rows of 2.
      await tester.pumpWidget(
        _wrapApp(
          Center(child: SizedBox(width: 180, child: M3EButtonGroup(items: items4))),
        ),
      );
      expect(find.byType(Row), findsNWidgets(2));

      // Disabled M3ETonalButton suppresses tap & longPress and exposes enabled: false in Semantics.
      var disabledLongPressed = 0;
      await tester.pumpWidget(
        _wrapApp(
          M3ETonalButton(
            icon: Icons.block,
            label: 'Unavailable',
            onPressed: null,
            onLongPress: () => disabledLongPressed++,
          ),
        ),
      );
      final semantics = tester.widget<Semantics>(
        find.descendant(
          of: find.byType(M3ETonalButton),
          matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Unavailable'),
        ),
      );
      expect(semantics.properties.button, isTrue);
      expect(semantics.properties.enabled, isFalse);

      await tester.longPress(find.text('Unavailable'));
      await tester.pump();
      expect(disabledLongPressed, 0);
    });
  });

  // ===========================================================================
  // 6. DonutChart, StatTile, StatTileGrid, LegendGrid
  // ===========================================================================

  group('Charts components (DonutChart, StatTile, StatTileGrid, LegendGrid)', () {
    testWidgets('DonutChart computes percentages, toggles slices on legend tap, handles all-hidden, and resets on data change', (
      tester,
    ) async {
      // Empty slices renders placeholder SizedBox with no PieChart.
      await tester.pumpWidget(_wrapApp(const DonutChart(slices: [], size: 120)));
      expect(find.byType(PieChart), findsNothing);

      const slicesA = [
        DonutSlice(label: 'Alice', value: 60, color: Colors.blue),
        DonutSlice(label: 'Bob', value: 40, color: Colors.orange),
      ];

      await tester.pumpWidget(
        _wrapApp(
          const Padding(
            padding: EdgeInsets.all(16),
            child: DonutChart(slices: slicesA, centerLabel: '100'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(PieChart), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(find.text('40%'), findsOneWidget);

      // Hide Alice -> Alice shows '—' and Bob recalculates to 100%.
      await tester.tap(find.text('Alice'));
      await tester.pump();
      expect(find.text('—'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // Hide Bob too -> visibleTotal == 0 removes PieChart cleanly (no NaN/divide-by-zero).
      await tester.tap(find.text('Bob'));
      await tester.pump();
      expect(find.byType(PieChart), findsNothing);
      expect(find.text('—'), findsNWidgets(2));

      // Tap Alice again -> restores Alice at 100%.
      await tester.tap(find.text('Alice'));
      await tester.pump();
      expect(find.byType(PieChart), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // Passing new slice data resets _hiddenIndices via didUpdateWidget.
      const slicesB = [
        DonutSlice(label: 'Carol', value: 25, color: Colors.green),
        DonutSlice(label: 'Dave', value: 75, color: Colors.purple),
      ];
      await tester.pumpWidget(
        _wrapApp(
          const Padding(
            padding: EdgeInsets.all(16),
            child: DonutChart(slices: slicesB),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('25%'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('StatTileGrid switches column count at 600px and 900px and LegendGrid caps height at 4 rows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final tiles = List.generate(
        6,
        (i) => StatTile(
          value: '${i * 1234}',
          label: 'Metric label number $i with extra text',
          caption: i == 0 ? 'All time' : null,
          icon: i == 0 ? Icons.bar_chart : null,
          shadow: i == 0,
        ),
      );

      int gridColumns() {
        final grid = tester.widget<GridView>(find.byType(GridView));
        return (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount).crossAxisCount;
      }

      await tester.pumpWidget(_wrapApp(SizedBox(width: 500, child: StatTileGrid(tiles: tiles))));
      expect(gridColumns(), 2);
      expect(find.text('All time'), findsOneWidget);
      expect(find.byIcon(Icons.bar_chart), findsOneWidget);

      await tester.pumpWidget(_wrapApp(SizedBox(width: 700, child: StatTileGrid(tiles: tiles))));
      expect(gridColumns(), 3);

      await tester.pumpWidget(_wrapApp(SizedBox(width: 960, child: StatTileGrid(tiles: tiles))));
      expect(gridColumns(), 4);

      // LegendGrid with 12 entries (6 rows) caps rendered height to 4 * 26 = 104px.
      final legendItems = List.generate(
        12,
        (i) => (label: 'Participant $i with a super long name', color: Colors.primaries[i % Colors.primaries.length]),
      );
      await tester.pumpWidget(
        _wrapApp(
          SizedBox(width: 300, child: LegendGrid(items: legendItems)),
        ),
      );
      expect(tester.getSize(find.byType(LegendGrid)).height, 104.0);
    });
  });

  // ===========================================================================
  // 7. CircleProgressBar & CustomErrorWidget
  // ===========================================================================

  group('CircleProgressBar & CustomErrorWidget', () {
    testWidgets('CircleProgressBar animates progress updates, disposes cleanly, and shouldRepaint detects changes', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapApp(
          const Center(
            child: SizedBox(
              width: 60,
              height: 60,
              child: CircleProgressBar(
                animationDuration: Duration(milliseconds: 200),
                backgroundColor: Colors.grey,
                foregroundColor: Colors.blue,
                value: 0.5,
                strokeWidth: 4,
              ),
            ),
          ),
        ),
      );

      CircleProgressBarPainter currentPainter() {
        final customPaint = tester.widget<CustomPaint>(
          find.descendant(of: find.byType(CircleProgressBar), matching: find.byType(CustomPaint)),
        );
        return customPaint.foregroundPainter! as CircleProgressBarPainter;
      }

      // Mid-animation (100ms of 200ms) -> progress is between 0 and 0.5.
      await tester.pump(const Duration(milliseconds: 100));
      final midProgress = currentPainter().percentage;
      expect(midProgress, greaterThan(0.0));
      expect(midProgress, lessThan(0.5));

      // Update value mid-flight to 1.0 -> smoothly continues from midProgress toward 1.0.
      await tester.pumpWidget(
        _wrapApp(
          const Center(
            child: SizedBox(
              width: 60,
              height: 60,
              child: CircleProgressBar(
                animationDuration: Duration(milliseconds: 200),
                backgroundColor: Colors.grey,
                foregroundColor: Colors.green,
                value: 1.0,
                strokeWidth: 4,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(currentPainter().percentage, closeTo(1.0, 0.001));
      expect(currentPainter().foregroundColor, Colors.green);

      // Painter shouldRepaint contract.
      final p1 = CircleProgressBarPainter(
        backgroundColor: Colors.grey,
        foregroundColor: Colors.blue,
        percentage: 0.5,
        strokeWidth: 4,
      );
      final pSame = CircleProgressBarPainter(
        backgroundColor: Colors.grey,
        foregroundColor: Colors.blue,
        percentage: 0.5,
        strokeWidth: 4,
      );
      final pDiffPct = CircleProgressBarPainter(
        backgroundColor: Colors.grey,
        foregroundColor: Colors.blue,
        percentage: 0.8,
        strokeWidth: 4,
      );
      final pDiffColor = CircleProgressBarPainter(
        backgroundColor: Colors.black,
        foregroundColor: Colors.blue,
        percentage: 0.5,
        strokeWidth: 4,
      );
      expect(p1.shouldRepaint(pSame), isFalse);
      expect(p1.shouldRepaint(pDiffPct), isTrue);
      expect(p1.shouldRepaint(pDiffColor), isTrue);

      // Unmount cleanly.
      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('CustomErrorWidget displays fallbacks, toggles stack trace, and copies details to clipboard', (
      tester,
    ) async {
      final copiedTexts = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedTexts.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      // Empty message + null stackTrace -> shows 'Unknown error' and hides stack trace toggle.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CustomErrorWidget.withDetails(message: '   ', stackTrace: null)),
        ),
      );
      expect(find.text('Unknown error'), findsOneWidget);
      expect(find.text('Show Stack Trace'), findsNothing);

      // Throwing toString() exception safely falls back to 'Error'.
      final throwingWidget = CustomErrorWidget(_ThrowingToString());
      expect(throwingWidget.message, 'Error');

      // With message + stackTrace -> toggles stack trace visibility and copies message & full details.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomErrorWidget.withDetails(
                message: 'RangeError: index out of bounds',
                stackTrace: '#0 main (file:///app.dart:42)',
              ),
            ),
          ),
        ),
      );

      expect(find.text('RangeError: index out of bounds'), findsOneWidget);
      expect(find.text('#0 main (file:///app.dart:42)'), findsNothing);

      await tester.tap(find.text('Show Stack Trace'));
      await tester.pump();
      expect(find.text('Hide Stack Trace'), findsOneWidget);
      expect(find.text('#0 main (file:///app.dart:42)'), findsOneWidget);

      await tester.tap(find.text('Copy Message'));
      await tester.pump();
      await tester.tap(find.text('Copy Details'));
      await tester.pump();

      expect(copiedTexts.length, 2);
      expect(copiedTexts[0], 'RangeError: index out of bounds');
      expect(copiedTexts[1], contains('Message:\nRangeError: index out of bounds'));
      expect(copiedTexts[1], contains('Stack trace:\n#0 main (file:///app.dart:42)'));
    });
  });
}
