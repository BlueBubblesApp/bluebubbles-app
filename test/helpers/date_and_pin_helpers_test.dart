import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/helpers/types/helpers/date_helpers.dart';
import 'package:bluebubbles/helpers/types/helpers/pin_order_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  group('PinOrderHelpers', () {
    test('comparePinOrder orders pinned before unpinned and indexed before unindexed', () {
      expect(comparePinOrder(aPinned: true, aIndex: 0, bPinned: false, bIndex: null), lessThan(0));
      expect(comparePinOrder(aPinned: false, aIndex: null, bPinned: true, bIndex: 0), greaterThan(0));
      expect(comparePinOrder(aPinned: false, aIndex: 0, bPinned: false, bIndex: 5), 0);
      expect(comparePinOrder(aPinned: true, aIndex: 1, bPinned: true, bIndex: 2), lessThan(0));
      expect(comparePinOrder(aPinned: true, aIndex: 5, bPinned: true, bIndex: null), lessThan(0));
      expect(comparePinOrder(aPinned: true, aIndex: null, bPinned: true, bIndex: null), 0);
    });

    test('mergePinOrder preserves hidden pin positions while applying visible reorder', () {
      final fullOrder = ['a', 'b', 'c', 'd', 'e'];
      // User sees filtered subset [a, c, e] and drags e to front -> [e, c, a]
      final merged = mergePinOrder(fullOrder, ['e', 'c', 'a', 'not-a-pin', 'e']);
      expect(merged, ['e', 'b', 'c', 'd', 'a']);
    });

    test('migratePinIndexes assigns dense indexes to pins and null to unpinned chats', () {
      final t1 = DateTime.utc(2025, 1, 1);
      final t2 = DateTime.utc(2025, 1, 5);
      final result = migratePinIndexes([
        (guid: 'unpinned', isPinned: false, pinIndex: 0, latestMessageDate: t2),
        (guid: 'p-unindexed-old', isPinned: true, pinIndex: null, latestMessageDate: t1),
        (guid: 'p-idx-5', isPinned: true, pinIndex: 5, latestMessageDate: t1),
        (guid: 'p-unindexed-new', isPinned: true, pinIndex: null, latestMessageDate: t2),
        (guid: 'p-idx-1', isPinned: true, pinIndex: 1, latestMessageDate: t1),
      ]);

      expect(result['p-idx-1'], 0);
      expect(result['p-idx-5'], 1);
      expect(result['p-unindexed-new'], 2);
      expect(result['p-unindexed-old'], 3);
      expect(result['unpinned'], isNull);
    });
  });

  group('DateHelpers', () {
    setUp(() {
      if (!GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
      }
      SettingsSvc.settings.use24HrFormat.value = false;
      SettingsSvc.settings.skin.value = Skins.iOS;
    });

    tearDown(() {
      if (GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.unregister<SettingsService>();
      }
    });

    test('parseDate handles int epoch ms, ISO strings, DateTime, and invalid inputs', () {
      final dt = DateTime.utc(2025, 6, 15, 10, 30);
      expect(parseDate(null), isNull);
      expect(parseDate(dt), dt);
      expect(parseDate(dt.millisecondsSinceEpoch)?.millisecondsSinceEpoch, dt.millisecondsSinceEpoch);
      expect(parseDate('2025-06-15T10:30:00.000Z'), dt);
      expect(parseDate('not-a-date'), isNull);
      expect(parseDate(true), isNull);
    });

    test('scheduledDay returns null for today, weekday within 6 days, and date beyond', () {
      final now = DateTime(2025, 6, 10, 9, 0); // Tuesday
      expect(scheduledDay(DateTime(2025, 6, 10, 18, 0), now: now), isNull);
      expect(scheduledDay(DateTime(2025, 6, 12, 14, 0), now: now), 'Thu');
      expect(scheduledDay(DateTime(2025, 6, 20, 14, 0), now: now), contains('Jun'));
      expect(scheduledDay(DateTime(2026, 1, 5, 14, 0), now: now), contains('2026'));
    });

    test('buildTime and buildFullDate respect 12h vs 24h and epoch-0 sentinel', () {
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      expect(buildTime(null), '');
      expect(buildTime(epoch), '');
      expect(buildDate(null), '');
      expect(buildDate(epoch), '');
      expect(buildFullDate(epoch), '');

      final afternoon = DateTime(2025, 3, 15, 14, 5);
      SettingsSvc.settings.use24HrFormat.value = true;
      expect(buildTime(afternoon), '14:05');
      expect(buildFullDate(afternoon, includeTime: true, useTodayYesterday: false), contains('14:05'));
      expect(buildFullDate(afternoon, includeTime: false, useTodayYesterday: false), isNot(contains('14:05')));

      SettingsSvc.settings.use24HrFormat.value = false;
      expect(buildTime(afternoon), contains('2:05'));
    });

    test('buildDate formats recent timestamps by skin (iOS vs Material)', () {
      final justNow = DateTime.now().subtract(const Duration(seconds: 10));
      SettingsSvc.settings.skin.value = Skins.Material;
      expect(buildDate(justNow), 'Just Now');

      final tenMinAgo = DateTime.now().subtract(const Duration(minutes: 10));
      expect(buildDate(tenMinAgo), '10 min');

      SettingsSvc.settings.skin.value = Skins.iOS;
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      expect(buildDate(yesterday), 'Yesterday');
    });
  });
}
