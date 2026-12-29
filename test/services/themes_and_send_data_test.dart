import 'dart:convert';

import 'package:bluebubbles/app/components/custom/custom_bouncing_scroll_physics.dart';
import 'package:bluebubbles/app/components/wallpaper/chat_wallpaper_type.dart';
import 'package:bluebubbles/app/components/wallpaper/dynamic_wallpaper_definition.dart';
import 'package:bluebubbles/app/components/wallpaper/wallpaper_config_codec.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/ui/theme_helpers.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/services/backend/settings/shared_preferences_service.dart';
import 'package:bluebubbles/services/ui/chat/send_data.dart';
import 'package:bluebubbles/services/ui/theme/themes_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_color_utilities/material_color_utilities.dart' as mui_utils;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const MethodChannel _dynamicColorChannel = MethodChannel('io.material.plugins/dynamic_color');

Future<SharedPreferencesService> _initMockPrefs({Map<String, Object> legacyInitialValues = const {}}) async {
  SharedPreferences.setMockInitialValues(legacyInitialValues);
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

ThemeStruct _makeCustomTheme(
  String name, {
  Color seed = Colors.teal,
  Brightness brightness = Brightness.light,
  bool gradientBg = false,
  String? googleFont = 'Default',
}) {
  final base = brightness == Brightness.dark ? ThemesService.oledDarkTheme : ThemesService.whiteLightTheme;
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return ThemeStruct(
    name: name,
    gradientBg: gradientBg,
    googleFont: googleFont,
    themeData: base.copyWith(colorScheme: scheme),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ThemesService (with in-memory Drift)', () {
    late ThemesService themesService;
    late SharedPreferencesService prefsService;

    setUp(() async {
      // macOS capabilities let SharedPreferencesService use the in-memory mock store
      // without touching desktop lock files or Android DataStore.
      setCapabilitiesForTesting(PlatformCapabilities.macOS());

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _dynamicColorChannel,
        (call) async => null,
      );

      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      final settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      prefsService = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsService);

      await Database.init(testOverride: AppDatabase.inMemory());

      themesService = ThemesService();
      GetIt.I.registerSingleton<ThemesService>(themesService);
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _dynamicColorChannel,
        null,
      );
      ThemesService.clearAllAdaptiveThemeCaches();
      await Database.close();
      if (GetIt.I.isRegistered<ThemesService>()) GetIt.I.unregister<ThemesService>();
      if (GetIt.I.isRegistered<SharedPreferencesService>()) GetIt.I.unregister<SharedPreferencesService>();
      if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      if (GetIt.I.isRegistered<BaseLogger>()) GetIt.I.unregister<BaseLogger>();
      setCapabilitiesForTesting(null);
    });

    test('falls back to default presets before init() and persists all presets on init()', () async {
      // Before init(), cache is empty so _effectiveThemes clones defaultThemes.
      final preInitLight = themesService.findByName('Bright White');
      expect(preInitLight, isNotNull);
      expect(preInitLight!.id, isNull);
      expect(themesService.getThemes().length, ThemesService.defaultThemes.length);

      await themesService.init();

      final postInitLight = themesService.findByName('Bright White');
      final postInitDark = themesService.findByName('OLED Dark');
      expect(postInitLight, isNotNull);
      expect(postInitLight!.id, isNotNull);
      expect(postInitDark, isNotNull);
      expect(postInitDark!.id, isNotNull);

      final dbThemes = await ThemeRepo.getAll();
      expect(dbThemes.length, ThemesService.defaultThemes.length);
      expect(themesService.getThemes().length, dbThemes.length);
    });

    test('saves, updates, respects updateIfNotAbsent, deletes custom themes, and protects presets', () async {
      await themesService.init();

      // Save a brand new custom theme
      final created = await themesService.saveTheme(
        _makeCustomTheme('Ocean Breeze', seed: Colors.cyan, gradientBg: true),
      );
      expect(created.id, isNotNull);
      expect(created.gradientBg, isTrue);
      expect(themesService.findByName('Ocean Breeze')?.id, created.id);
      expect((await ThemeRepo.findByName('Ocean Breeze'))?.gradientBg, isTrue);

      // updateIfNotAbsent: false preserves existing cached theme without overwriting
      final skipped = await themesService.saveTheme(
        _makeCustomTheme('Ocean Breeze', seed: Colors.red, gradientBg: false),
        updateIfNotAbsent: false,
      );
      expect(skipped.gradientBg, isTrue);
      expect((await ThemeRepo.findByName('Ocean Breeze'))?.gradientBg, isTrue);

      // updateIfNotAbsent: true overwrites both DB and cache
      final updated = await themesService.saveTheme(
        _makeCustomTheme('Ocean Breeze', seed: Colors.purple, gradientBg: false),
        updateIfNotAbsent: true,
      );
      expect(updated.gradientBg, isFalse);
      expect(themesService.findByName('Ocean Breeze')?.gradientBg, isFalse);
      expect((await ThemeRepo.findByName('Ocean Breeze'))?.gradientBg, isFalse);

      // Cold-cache updateIfNotAbsent: false still discovers existing DB theme and populates cache
      final freshService = ThemesService();
      final dbExisting = await freshService.saveTheme(
        _makeCustomTheme('Ocean Breeze', seed: Colors.orange, gradientBg: true),
        updateIfNotAbsent: false,
      );
      expect(dbExisting.gradientBg, isFalse);
      expect(dbExisting.id, updated.id);

      // Delete custom theme removes from both cache and DB
      await themesService.deleteTheme('Ocean Breeze');
      expect(themesService.findByName('Ocean Breeze'), isNull);
      expect(await ThemeRepo.findByName('Ocean Breeze'), isNull);

      // Preset and adaptive background themes cannot be deleted via deleteTheme
      await themesService.deleteTheme('Bright White');
      await themesService.deleteTheme('OLED Dark');
      expect(themesService.findByName('Bright White'), isNotNull);
      expect(await ThemeRepo.findByName('Bright White'), isNotNull);

      final adaptiveName = ThemesService.adaptiveBackgroundThemeName(
        'chat-1',
        variant: MaterialYouVariant.vibrant,
        brightness: Brightness.dark,
      );
      await themesService.saveTheme(_makeCustomTheme(adaptiveName, brightness: Brightness.dark));
      await themesService.deleteTheme(adaptiveName);
      expect(themesService.findByName(adaptiveName), isNotNull);
      expect(await ThemeRepo.findByName(adaptiveName), isNotNull);
    });

    test('re-init() clears stale in-memory themes that were removed from the database', () async {
      await themesService.init();
      await themesService.saveTheme(_makeCustomTheme('Ephemeral Custom'));
      await themesService.saveTheme(_makeCustomTheme('Persistent Custom'));

      expect(themesService.findByName('Ephemeral Custom'), isNotNull);
      expect(themesService.findByName('Persistent Custom'), isNotNull);

      // Simulate external DB removal (e.g. DB reset or restore) without going through ThemesService.deleteTheme
      await ThemeRepo.deleteByName('Ephemeral Custom');

      // Re-init must drop stale cached entries while keeping what still exists in DB + presets
      await themesService.init();

      expect(themesService.findByName('Ephemeral Custom'), isNull);
      expect(themesService.findByName('Persistent Custom'), isNotNull);
      expect(themesService.findByName('Bright White'), isNotNull);
      expect(themesService.findByName('OLED Dark'), isNotNull);
    });

    test('resolves light/dark themes, falls back safely on missing names, and reverts previous themes', () async {
      await themesService.init();

      // Default selections before prefs are written
      expect(themesService.getLightTheme().name, 'Bright White');
      expect(themesService.getDarkTheme().name, 'OLED Dark');
      expect(themesService.isAnyMaterialYouSelected, isFalse);

      // Selecting Material You light & Nord dark updates getters and Material You flags
      final muLight = ThemesService.materialYouThemeName(MaterialYouVariant.vibrant, Brightness.light);
      await prefsService.theme.setSelectedThemes(lightTheme: muLight, darkTheme: 'Nord Theme');
      expect(themesService.getLightTheme().name, muLight);
      expect(themesService.getDarkTheme().name, 'Nord Theme');
      expect(themesService.isMaterialYouSelectedLight, isTrue);
      expect(themesService.isMaterialYouSelectedDark, isFalse);
      expect(themesService.isAnyMaterialYouSelected, isTrue);

      // Missing/deleted selected theme falls back to Bright White / OLED Dark
      await prefsService.theme.setSelectedThemes(lightTheme: 'Deleted Light', darkTheme: 'Deleted Dark');
      expect(themesService.getLightTheme().name, 'Bright White');
      expect(themesService.getDarkTheme().name, 'OLED Dark');

      // resolveByName behavior for null, empty, unknown, and exact match
      expect(themesService.resolveByName(null, Brightness.light).name, 'Bright White');
      expect(themesService.resolveByName('', Brightness.dark).name, 'OLED Dark');
      expect(themesService.resolveByName('Nonexistent', Brightness.dark).name, 'OLED Dark');
      expect(themesService.resolveByName('Nord Theme', Brightness.light).name, 'Nord Theme');

      // revertToPrevious*Theme returns stored previous theme and clears the preference
      await themesService.saveTheme(_makeCustomTheme('My Saved Light'));
      await prefsService.theme.setPreviousThemes(lightTheme: 'My Saved Light', darkTheme: 'Nord Theme');

      final revertedLight = await themesService.revertToPreviousLightTheme();
      expect(revertedLight.name, 'My Saved Light');
      expect(prefsService.theme.getPreviousLightTheme(), isNull);

      final revertedDark = await themesService.revertToPreviousDarkTheme();
      expect(revertedDark.name, 'Nord Theme');
      expect(prefsService.theme.getPreviousDarkTheme(), isNull);

      // Reverting again with no stored previous falls back to defaults
      expect((await themesService.revertToPreviousLightTheme()).name, 'Bright White');
      expect((await themesService.revertToPreviousDarkTheme()).name, 'OLED Dark');
    });

    test('Material You naming, sorting, adaptive theme helpers, and variant generation', () {
      final sortOrders = <int>{};
      for (final variant in MaterialYouVariant.values) {
        final lightName = ThemesService.materialYouThemeName(variant, Brightness.light);
        final darkName = ThemesService.materialYouThemeName(variant, Brightness.dark);

        expect(ThemesService.isMaterialYouThemeName(lightName), isTrue);
        expect(ThemesService.isMaterialYouThemeName(darkName), isTrue);
        expect(ThemesService.isGeneratedMaterialThemeName(lightName), isTrue);
        expect(ThemesService.isPresetThemeName(lightName), isTrue);

        // Light and dark of the same variant share display name and sort order
        expect(
          ThemesService.materialYouDisplayName(lightName),
          ThemesService.materialYouDisplayName(darkName),
        );
        final order = ThemesService.materialYouSortOrder(lightName);
        expect(order, ThemesService.materialYouSortOrder(darkName));
        sortOrders.add(order);
      }
      expect(sortOrders, equals({0, 1, 2, 3, 4, 5, 6, 7, 8}));
      expect(ThemesService.materialYouSortOrder('Some Custom Theme'), 99);
      expect(ThemesService.materialYouDisplayName('Some Custom Theme'), 'Some Custom Theme');
      expect(ThemesService.isMaterialYouThemeName('Bright White'), isFalse);

      // Adaptive background theme names
      final adaptive = ThemesService.adaptiveBackgroundThemeName(
        'iMessage;-;+15551234567',
        variant: MaterialYouVariant.expressive,
        brightness: Brightness.dark,
      );
      expect(ThemesService.isAdaptiveBackgroundThemeName(adaptive), isTrue);
      expect(ThemesService.isGeneratedMaterialThemeName(adaptive), isTrue);
      expect(ThemesService.isPresetThemeName(adaptive), isTrue);
      expect(ThemesService.adaptiveBackgroundThemeDisplayName(adaptive), 'Expressive');
      expect(ThemesService.adaptiveBackgroundThemeDisplayName('__adaptive_background_theme__::bad'), 'Default');
      expect(
        ThemesService.adaptiveBackgroundThemeDisplayName('__adaptive_background_theme__::k::dark::unknown'),
        'Default',
      );
      expect(ThemesService.adaptiveBackgroundThemeDisplayName('Not Adaptive'), 'Not Adaptive');

      // materialYouTheme with null palette falls back to whiteLightTheme / oledDarkTheme
      expect(
        ThemesService.materialYouTheme(Brightness.light, palette: null).colorScheme.surface,
        ThemesService.whiteLightTheme.colorScheme.surface,
      );
      expect(
        ThemesService.materialYouTheme(Brightness.dark, palette: null).colorScheme.surface,
        ThemesService.oledDarkTheme.colorScheme.surface,
      );

      // materialYouTheme with a real CorePalette generates valid themes for all 9 variants
      // ignore: deprecated_member_use
      final palette = mui_utils.CorePalette.of(const Color(0xFF1982FC).toARGB32());
      for (final variant in MaterialYouVariant.values) {
        for (final brightness in [Brightness.light, Brightness.dark]) {
          final theme = ThemesService.materialYouTheme(brightness, palette: palette, variant: variant);
          expect(theme.colorScheme.brightness, brightness);
          final bubbleColors = theme.extensions[BubbleColors] as BubbleColors?;
          final bubbleText = theme.extensions[BubbleText] as BubbleText?;
          expect(bubbleColors, isNotNull);
          expect(bubbleColors!.iMessageBubbleColor, theme.colorScheme.primary);
          expect(bubbleText, isNotNull);
        }
      }

      // Vibrant should have higher primary saturation than Neutral
      final vibrant = ThemesService.materialYouTheme(
        Brightness.light,
        palette: palette,
        variant: MaterialYouVariant.vibrant,
      );
      final neutral = ThemesService.materialYouTheme(
        Brightness.light,
        palette: palette,
        variant: MaterialYouVariant.neutral,
      );
      expect(
        HSLColor.fromColor(vibrant.colorScheme.primary).saturation,
        greaterThan(HSLColor.fromColor(neutral.colorScheme.primary).saturation),
      );
    });

    test('applies Windows desktop accent only when on Windows with setting enabled, and chooses skin scroll physics', () {
      final light = ThemesService.whiteLightTheme;
      final dark = ThemesService.oledDarkTheme;
      themesService.desktopAccentColor = const Color(0xFFD32F2F);

      // On macOS, getStructsFromData leaves themes unmodified
      SettingsSvc.settings.useDesktopAccent.value = true;
      final macPair = themesService.getStructsFromData(light, dark);
      expect(macPair.light.colorScheme.primary, light.colorScheme.primary);
      expect(macPair.dark.colorScheme.primary, dark.colorScheme.primary);

      // On Windows with useDesktopAccent enabled, primary switches to the desktop accent palette
      setCapabilitiesForTesting(PlatformCapabilities.windows());
      final winPair = themesService.getStructsFromData(light, dark);
      expect(winPair.light.colorScheme.primary, isNot(equals(light.colorScheme.primary)));
      expect(winPair.dark.colorScheme.primary, isNot(equals(dark.colorScheme.primary)));

      // On Windows with useDesktopAccent disabled, themes stay unchanged
      SettingsSvc.settings.useDesktopAccent.value = false;
      final winDisabled = themesService.getStructsFromData(light, dark);
      expect(winDisabled.light.colorScheme.primary, light.colorScheme.primary);

      // ScrollPhysics per skin
      SettingsSvc.settings.skin.value = Skins.iOS;
      expect(themesService.scrollPhysics.parent, isA<CustomBouncingScrollPhysics>());
      SettingsSvc.settings.skin.value = Skins.Material;
      expect(themesService.scrollPhysics.parent, isA<ClampingScrollPhysics>());
      SettingsSvc.settings.skin.value = Skins.Samsung;
      expect(themesService.scrollPhysics.parent, isA<ClampingScrollPhysics>());
    });
  });

  group('ThemeStruct serialization', () {
    test('round-trips colors, bubble extensions, gradientBg, and googleFont normalization', () {
      final original = ThemeStruct(
        id: 42,
        name: 'Custom Roundtrip',
        gradientBg: true,
        googleFont: '',
        themeData: ThemesService.oledDarkTheme,
      );
      // Empty googleFont normalizes to 'Default'
      expect(original.googleFont, 'Default');

      final map = original.toMap();
      final decoded = ThemeStruct.fromMap(map);

      expect(decoded.id, 42);
      expect(decoded.name, 'Custom Roundtrip');
      expect(decoded.gradientBg, isTrue);
      expect(decoded.googleFont, 'Default');
      expect(decoded.data.colorScheme.brightness, Brightness.dark);
      expect(decoded.data.colorScheme.surface.toARGB32(), ThemesService.oledDarkTheme.colorScheme.surface.toARGB32());
      expect(
        decoded.data.colorScheme.surfaceContainerHighest.toARGB32(),
        ThemesService.oledDarkTheme.colorScheme.surfaceContainerHighest.toARGB32(),
      );

      final origBubbles = original.data.extensions[BubbleColors] as BubbleColors;
      final decodedBubbles = decoded.data.extensions[BubbleColors] as BubbleColors;
      expect(decodedBubbles.iMessageBubbleColor?.toARGB32(), origBubbles.iMessageBubbleColor?.toARGB32());
      expect(decodedBubbles.smsBubbleColor?.toARGB32(), origBubbles.smsBubbleColor?.toARGB32());
      expect(decodedBubbles.receivedBubbleColor?.toARGB32(), origBubbles.receivedBubbleColor?.toARGB32());

      // Legacy JSON with only background/onBackground (no surface/onSurface) still decodes
      final rawJson = jsonDecode(original.dbThemeData) as Map<String, dynamic>;
      final cs = rawJson['colorScheme'] as Map<String, dynamic>;
      cs.remove('surface');
      cs.remove('onSurface');
      cs.remove('surfaceContainerHighest');
      (rawJson['textTheme'] as Map<String, dynamic>).remove('bubbleText');

      final legacyData = ThemeStruct.themeDataFromJson(jsonEncode(rawJson));
      expect(legacyData.colorScheme.surface.toARGB32(), ThemesService.oledDarkTheme.colorScheme.surface.toARGB32());
      expect((legacyData.extensions[BubbleText] as BubbleText).bubbleText.fontSize, 15);
    });
  });

  group('SendData', () {
    test('constructs with defaults and preserves attachments, runs, reply, effect, and audio flag', () {
      const minimal = SendData(attachments: [], text: 'hello', subject: '');
      expect(minimal.attachments, isEmpty);
      expect(minimal.text, 'hello');
      expect(minimal.subject, '');
      expect(minimal.runs, isEmpty);
      expect(minimal.replyGuid, isNull);
      expect(minimal.replyPart, isNull);
      expect(minimal.effectId, isNull);
      expect(minimal.isAudioMessage, isFalse);

      final file = PlatformFile(name: 'voice.m4a', size: 128, bytes: Uint8List.fromList([1, 2, 3]));
      final run = Run(range: [0, 5], attributes: Attributes(mention: '+15551234567'));
      final full = SendData(
        attachments: [file],
        text: 'hello world',
        runs: [run],
        subject: 'Urgent',
        replyGuid: 'msg-guid-1',
        replyPart: 2,
        effectId: 'com.apple.MobileSMS.expressivesend.confetti',
        isAudioMessage: true,
      );

      expect(full.attachments, hasLength(1));
      expect(full.attachments.single.name, 'voice.m4a');
      expect(full.runs, hasLength(1));
      expect(full.runs.single.attributes?.mention, '+15551234567');
      expect(full.subject, 'Urgent');
      expect(full.replyGuid, 'msg-guid-1');
      expect(full.replyPart, 2);
      expect(full.effectId, 'com.apple.MobileSMS.expressivesend.confetti');
      expect(full.isAudioMessage, isTrue);
    });
  });

  group('Wallpaper config codec, type resolution, and registry', () {
    test('WallpaperConfigCodec encodes/decodes valid maps and rejects malformed or non-object JSON', () {
      final config = <String, dynamic>{
        'amplitude': 24.5,
        'layerCount': 3,
        'enablePulse': true,
        'shape': 'heart',
        'colors': [0xFF1982FC, 0xFF43CC47],
      };

      final encoded = WallpaperConfigCodec.encode(config);
      expect(WallpaperConfigCodec.decode(encoded), equals(config));

      expect(WallpaperConfigCodec.decode(null), isNull);
      expect(WallpaperConfigCodec.decode(''), isNull);
      expect(WallpaperConfigCodec.decode('{not valid json'), isNull);
      expect(WallpaperConfigCodec.decode('[1, 2, 3]'), isNull);
      expect(WallpaperConfigCodec.decode('"just a string"'), isNull);
      expect(WallpaperConfigCodec.decode('42'), isNull);
      expect(WallpaperConfigCodec.decode('true'), isNull);
    });

    test('ChatWallpaperType resolves legacy image backgrounds and respects explicit types', () {
      expect(ChatWallpaperType.fromName('none'), ChatWallpaperType.none);
      expect(ChatWallpaperType.fromName('image'), ChatWallpaperType.image);
      expect(ChatWallpaperType.fromName('dynamic'), ChatWallpaperType.dynamic);
      expect(ChatWallpaperType.fromName(null), ChatWallpaperType.none);
      expect(ChatWallpaperType.fromName('future_type'), ChatWallpaperType.none);

      // Legacy chats: storedType null/none with existing imagePath resolves to image
      expect(ChatWallpaperType.resolve(null, '/backgrounds/chat1.jpg'), ChatWallpaperType.image);
      expect(ChatWallpaperType.resolve('none', '/backgrounds/chat1.jpg'), ChatWallpaperType.image);
      expect(ChatWallpaperType.resolve('unknown', '/backgrounds/chat1.jpg'), ChatWallpaperType.image);

      // Empty or null imagePath stays none
      expect(ChatWallpaperType.resolve(null, null), ChatWallpaperType.none);
      expect(ChatWallpaperType.resolve('none', ''), ChatWallpaperType.none);

      // Explicit dynamic wins even if a stale imagePath is still stored
      expect(ChatWallpaperType.resolve('dynamic', '/backgrounds/old.jpg'), ChatWallpaperType.dynamic);
      expect(ChatWallpaperType.resolve('image', null), ChatWallpaperType.image);
    });

    test('DynamicWallpaperRegistry exposes unique built-in definitions and looks up by id', () {
      final all = DynamicWallpaperRegistry.all;
      expect(all.map((d) => d.id).toSet(), {'wave', 'floating', 'moving_background', 'particles'});
      expect(all.length, 4);
      expect(() => all.add(all.first), throwsUnsupportedError);

      for (final def in all) {
        expect(DynamicWallpaperRegistry.byId(def.id), same(def));
      }
      expect(DynamicWallpaperRegistry.byId(null), isNull);
      expect(DynamicWallpaperRegistry.byId('nonexistent'), isNull);
    });
  });
}
