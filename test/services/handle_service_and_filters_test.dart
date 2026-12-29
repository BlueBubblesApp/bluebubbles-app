import 'package:bluebubbles/app/layouts/conversation_list/widgets/filters/chat_list_filters.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  group('HandleService', () {
    late HandleService service;

    setUp(() {
      if (!GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
      }
      if (!GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
      }
      SettingsSvc.settings.redactedMode.value = false;
      SettingsSvc.settings.hideContactInfo.value = false;
      SettingsSvc.settings.generateFakeAvatars.value = false;
      SettingsSvc.settings.hideNamesForReactions.value = false;
      service = HandleService()..init();
    });

    tearDown(() {
      service.close();
      if (GetIt.I.isRegistered<SettingsService>()) {
        GetIt.I.unregister<SettingsService>();
      }
      if (GetIt.I.isRegistered<BaseLogger>()) {
        GetIt.I.unregister<BaseLogger>();
      }
    });

    test('caches by ID, leaves null-ID handles ephemeral, and upgrades unhydrated states when contacts arrive', () {
      final transient = service.getOrCreateHandleState(Handle(address: '+15550001111'));
      expect(transient.handle.id, isNull);

      final unhydrated = Handle(id: 7, address: '+15551112222');
      final s1 = service.getOrCreateHandleState(unhydrated);
      final s2 = service.getOrCreateHandleState(Handle(id: 7, address: '+15551112222'));
      expect(identical(s1, s2), isTrue);
      expect(s1.displayName.value, unhydrated.displayName);

      // Hydrated copy arrives -> upgrades existing cached state in place!
      final hydrated = Handle(
        id: 7,
        address: '+15551112222',
        contacts: [ContactV2(id: 1, nativeContactId: 'c1', displayName: 'Jane Doe', firstName: 'Jane', lastName: 'Doe')],
      );
      final s3 = service.getOrCreateHandleState(hydrated);
      expect(identical(s1, s3), isTrue);
      expect(s1.displayName.value, 'Jane Doe');

      // removeHandleStates evicts cleanly
      service.removeHandleStates([7]);
      expect(service.getHandleState(7), isNull);
    });

    test('propagates redactedMode and hideNamesForReactions across live states and clears on reset', () async {
      final state = service.getOrCreateHandleState(
        Handle(
          id: 9,
          address: '+15553334444',
          contacts: [ContactV2(id: 2, nativeContactId: 'c2', displayName: 'John Smith', firstName: 'John', lastName: 'Smith')],
        ),
      );
      expect(state.displayName.value, 'John Smith');

      SettingsSvc.settings.hideContactInfo.value = true;
      SettingsSvc.settings.redactedMode.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(state.displayName.value, state.fakeName);

      SettingsSvc.settings.hideNamesForReactions.value = true;
      await Future<void>.delayed(Duration.zero);
      expect(state.reactionDisplayName.value, isNull);

      SettingsSvc.settings.redactedMode.value = false;
      SettingsSvc.settings.hideNamesForReactions.value = false;
      await Future<void>.delayed(Duration.zero);
      expect(state.displayName.value, 'John Smith');

      service.reset();
      expect(service.getHandleState(9), isNull);
    });
  });

  group('ChatListFilters', () {
    test('round-trips through toSettingsMap/fromSettingsMap and degrades cleanly on unknown enum values', () {
      const defaults = ChatListFilters();
      expect(defaults.hasActiveFilter, isFalse);

      final custom = defaults.copyWith(
        readFilter: ChatReadFilter.unread,
        senderFilter: ChatSenderFilter.known,
        typeFilter: ChatTypeFilter.group,
        muteFilter: ChatMuteFilter.unmuted,
        serviceFilter: ChatServiceFilter.iMessage,
        customGroupIds: {3, 7},
        showUngroupedOnly: false,
      );
      expect(custom.hasActiveFilter, isTrue);

      final decoded = ChatListFilters.fromSettingsMap(custom.toSettingsMap());
      expect(decoded, equals(custom));
      expect(decoded.hashCode, custom.hashCode);

      // Unknown / missing values from older/newer versions fall back to defaults
      final unknown = ChatListFilters.fromSettingsMap({
        'read': 'future_value',
        'type': 'unknown_type',
        'showUngrouped': '1',
      });
      expect(unknown.readFilter, ChatReadFilter.all);
      expect(unknown.typeFilter, ChatTypeFilter.all);
      expect(unknown.showUngroupedOnly, isTrue);
      expect(unknown.hasActiveFilter, isTrue);
    });
  });
}
