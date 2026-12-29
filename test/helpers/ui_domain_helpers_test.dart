import 'dart:async';
import 'dart:math' as math;

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/ui/async_task.dart';
import 'package:bluebubbles/helpers/ui/findmy_helpers.dart';
import 'package:bluebubbles/helpers/ui/recent_emojis.dart';
import 'package:bluebubbles/helpers/ui/redacted_mode_helpers.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart' as emoji_picker;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:get_it/get_it.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _expectedDecoyCenters = <({double lat, double lng})>[
  (lat: 40.7829, lng: -73.9654),
  (lat: 41.8781, lng: -87.6298),
  (lat: 64.1466, lng: -21.9426),
  (lat: -33.8688, lng: 151.2093),
  (lat: 19.4326, lng: -99.1332),
  (lat: 35.6762, lng: 139.6503),
  (lat: -23.5505, lng: -46.6333),
  (lat: 28.6139, lng: 77.2090),
  (lat: 52.3676, lng: 4.9041),
  (lat: -1.2921, lng: 36.8219),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await emoji_picker.EmojiPickerUtils().clearRecentEmojis(key: GlobalKey<emoji_picker.EmojiPickerState>());
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    }
    if (!GetIt.I.isRegistered<SettingsService>()) {
      final svc = SettingsService()..settings = Settings();
      svc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(svc);
    }
  });

  tearDown(() {
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
    if (GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.unregister<BaseLogger>();
    }
  });

  group('RecentEmojis', () {
    test('add persists emojis with first item frontmost, deduplicates input, and preserves picker names', () async {
      await RecentEmojis.add(['🔥', '🎉', '🔥', '🚀']);

      final recents = await emoji_picker.EmojiPickerUtils().getRecentEmojis();
      final chars = recents.map((r) => r.emoji.emoji).toList();

      expect(chars, ['🔥', '🎉', '🚀']);
      // Known emojis from emojiSetEnglish keep a non-empty searchable name
      expect(recents.first.emoji.name, isNotEmpty);
    });

    test('add with empty iterable is a no-op and unlisted custom emoji falls back to empty name', () async {
      await RecentEmojis.add([]);
      expect(await emoji_picker.EmojiPickerUtils().getRecentEmojis(), isEmpty);

      // Unlisted private/placeholder glyph not in emojiSetEnglish
      await RecentEmojis.add(['\u{1FAFF}']);
      final recents = await emoji_picker.EmojiPickerUtils().getRecentEmojis();
      expect(recents.length, 1);
      expect(recents.single.emoji.emoji, '\u{1FAFF}');
      expect(recents.single.emoji.name, '');
    });

    test('concurrent add calls are serialized by internal queue without dropping entries', () async {
      await Future.wait([
        RecentEmojis.add(['😀', '😎']),
        RecentEmojis.add(['🥳', '🤖']),
      ]);

      final recents = await emoji_picker.EmojiPickerUtils().getRecentEmojis();
      final chars = recents.map((r) => r.emoji.emoji).toSet();
      expect(chars, {'😀', '😎', '🥳', '🤖'});
      // Second call's first emoji should be at the front
      expect(recents.first.emoji.emoji, '🥳');
    });

    test('addFromText extracts emojis from mixed prose and excludes non-emoji text symbols like ™ and ©', () async {
      await RecentEmojis.addFromText('BlueBubbles™ © 2026 ® plain text only');
      expect(await emoji_picker.EmojiPickerUtils().getRecentEmojis(), isEmpty);

      await RecentEmojis.addFromText('Hello 🔥 world™ ❤️ and © 👨‍👩‍👧‍👦!');
      final recents = await emoji_picker.EmojiPickerUtils().getRecentEmojis();
      final chars = recents.map((r) => r.emoji.emoji).toList();

      expect(chars, contains('🔥'));
      expect(chars, contains('👨‍👩‍👧‍👦'));
      expect(chars, isNot(contains('™')));
      expect(chars, isNot(contains('©')));
      expect(chars.first, '🔥');
    });
  });

  group('redacted_mode_helpers', () {
    test('generateFakeName returns a two-word first+last name and varies across calls', () {
      final names = List.generate(10, (_) => generateFakeName());
      for (final name in names) {
        final parts = name.trim().split(RegExp(r'\s+'));
        expect(parts.length, greaterThanOrEqualTo(2), reason: 'Expected "First Last" format, got "$name"');
        expect(parts.every((p) => p.isNotEmpty), isTrue);
      }
      expect(names.toSet().length, greaterThan(1));
    });
  });

  group('findmy_helpers', () {
    test('shouldRedactFindMyContactInfo requires both redactedMode and hideContactInfo', () {
      final s = SettingsSvc.settings;

      s.redactedMode.value = false;
      s.hideContactInfo.value = false;
      expect(shouldRedactFindMyContactInfo(), isFalse);

      s.redactedMode.value = true;
      s.hideContactInfo.value = false;
      expect(shouldRedactFindMyContactInfo(), isFalse);

      s.redactedMode.value = false;
      s.hideContactInfo.value = true;
      expect(shouldRedactFindMyContactInfo(), isFalse);

      s.redactedMode.value = true;
      s.hideContactInfo.value = true;
      expect(shouldRedactFindMyContactInfo(), isTrue);
    });

    test('redactedFindMyPoint is deterministic, bounded within ±0.05° of a preset center, and safe for edge keys', () {
      final p1 = redactedFindMyPoint('friend-alice@icloud.com');
      final p2 = redactedFindMyPoint('friend-alice@icloud.com');
      expect(p1.latitude, p2.latitude);
      expect(p1.longitude, p2.longitude);

      // Edge keys including empty, Unicode/emoji, and very long strings never overflow or produce invalid coords
      final keys = [
        '',
        'a',
        'friend-bob@icloud.com',
        'device-iphone-15-pro',
        '🚀🌟日本語📍',
        'x' * 5000,
      ];
      final points = <LatLng>[];
      for (final key in keys) {
        final pt = redactedFindMyPoint(key);
        points.add(pt);
        expect(pt.latitude, inInclusiveRange(-90.0, 90.0));
        expect(pt.longitude, inInclusiveRange(-180.0, 180.0));

        // Must lie within ±0.05° of at least one decoy center
        final nearPreset = _expectedDecoyCenters.any(
          (c) => (pt.latitude - c.lat).abs() <= 0.050001 && (pt.longitude - c.lng).abs() <= 0.050001,
        );
        expect(nearPreset, isTrue, reason: 'Point $pt for key "$key" not near any preset center');
      }

      // Distinct keys scatter to distinct coordinates
      final uniqueCoords = points.map((p) => '${p.latitude},${p.longitude}').toSet();
      expect(uniqueCoords.length, keys.length);
    });

    test('resolveFindMyMarkerPoint returns real coordinates unless redaction is enabled', () {
      final s = SettingsSvc.settings;
      s.redactedMode.value = false;
      s.hideContactInfo.value = false;

      final real = resolveFindMyMarkerPoint(stableKey: 'alice', latitude: 37.7749, longitude: -122.4194);
      expect(real.latitude, 37.7749);
      expect(real.longitude, -122.4194);

      s.redactedMode.value = true;
      s.hideContactInfo.value = true;
      final redacted = resolveFindMyMarkerPoint(stableKey: 'alice', latitude: 37.7749, longitude: -122.4194);
      final expected = redactedFindMyPoint('alice');
      expect(redacted.latitude, expected.latitude);
      expect(redacted.longitude, expected.longitude);
      // Real coordinates are not leaked (distance from SF is large)
      final dist = math.sqrt(
        math.pow(redacted.latitude - 37.7749, 2) + math.pow(redacted.longitude - (-122.4194), 2),
      );
      expect(dist, greaterThan(1.0));
    });

    test('formatPlacemarkAddress handles full addresses, subLocality fallback, partial fields, and empty placemarks', () {
      // Full address with extra whitespace
      expect(
        formatPlacemarkAddress(
          const Placemark(
            subThoroughfare: ' 1600 ',
            thoroughfare: ' Pennsylvania Ave NW ',
            locality: ' Washington ',
            administrativeArea: ' DC ',
          ),
        ),
        '1600 Pennsylvania Ave NW, Washington, DC',
      );

      // Street without house number + subLocality fallback when locality is empty
      expect(
        formatPlacemarkAddress(
          const Placemark(
            thoroughfare: 'Bedford Ave',
            locality: '   ',
            subLocality: 'Brooklyn',
            administrativeArea: 'NY',
          ),
        ),
        'Bedford Ave, Brooklyn, NY',
      );

      // Street only
      expect(
        formatPlacemarkAddress(const Placemark(subThoroughfare: '42', thoroughfare: 'Wallaby Way')),
        '42 Wallaby Way',
      );

      // City + state only
      expect(
        formatPlacemarkAddress(const Placemark(locality: 'Austin', administrativeArea: 'TX')),
        'Austin, TX',
      );

      // City only / state only
      expect(formatPlacemarkAddress(const Placemark(locality: 'Tokyo')), 'Tokyo');
      expect(formatPlacemarkAddress(const Placemark(administrativeArea: 'California')), 'California');

      // Fallback to name + country when street and cityState are absent
      expect(
        formatPlacemarkAddress(const Placemark(name: 'Central Park', country: 'United States')),
        'Central Park, United States',
      );
      expect(formatPlacemarkAddress(const Placemark(country: 'Iceland')), 'Iceland');

      // Completely empty placemark
      expect(formatPlacemarkAddress(const Placemark()), '');
    });
  });

  group('runAsync (async_task.dart)', () {
    test('executes callbacks asynchronously via SchedulerBinding and returns computed results', () async {
      final executed = <String>[];
      final f1 = runAsync(() {
        executed.add('first');
        return 21 * 2;
      });
      final f2 = runAsync(() {
        executed.add('second');
        return 'done';
      });

      // Scheduled on Flutter's task queue rather than executed synchronously
      expect(executed, isEmpty);
      expect(await f1, 42);
      expect(await f2, 'done');
      expect(executed.toSet(), {'first', 'second'});
    });

    test('reports synchronous callback exceptions through FlutterError.onError', () async {
      final originalHandler = FlutterError.onError;
      final reported = Completer<FlutterErrorDetails>();
      FlutterError.onError = (details) {
        if (!reported.isCompleted) reported.complete(details);
      };
      addTearDown(() => FlutterError.onError = originalHandler);

      // SchedulerBinding.scheduleTask routes sync callback exceptions to FlutterError.reportError
      unawaited(runAsync<int>(() => throw StateError('task boom')));
      final details = await reported.future.timeout(const Duration(seconds: 2));
      expect(details.exception, isA<StateError>());
      expect(details.exceptionAsString(), contains('task boom'));
    });
  });
}
