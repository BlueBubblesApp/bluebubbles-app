import 'package:bluebubbles/app/state/handle_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  setUp(() {
    if (!GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
    }
    SettingsSvc.settings.redactedMode.value = false;
    SettingsSvc.settings.hideContactInfo.value = false;
    SettingsSvc.settings.generateFakeAvatars.value = false;
    SettingsSvc.settings.hideNamesForReactions.value = false;
  });

  tearDown(() {
    if (GetIt.I.isRegistered<SettingsService>()) {
      GetIt.I.unregister<SettingsService>();
    }
  });

  Handle makeHandle({
    int id = 1,
    String address = '+15551234567',
    String? displayName,
    String? firstName,
    String? avatarPath,
    String? color,
  }) {
    final parts = displayName?.split(' ') ?? const <String>[];
    final contacts = displayName == null
        ? const <ContactV2>[]
        : [
            ContactV2(
              id: 100,
              nativeContactId: 'c-$id',
              displayName: displayName,
              firstName: firstName ?? parts.first,
              lastName: parts.length > 1 ? parts.sublist(1).join(' ') : null,
              avatarPath: avatarPath,
            ),
          ];
    return Handle(
      id: id,
      address: address,
      formattedAddress: '+1 (555) 123-4567',
      color: color,
      contacts: contacts,
    );
  }

  group('HandleState', () {
    test('initializes observables from Handle and preserves local scalar overrides across updateFromHandle', () {
      final initial = makeHandle(displayName: 'Alice Smith', avatarPath: '/avatars/alice.jpg', color: '#FF00AA');
      final state = HandleState(initial);

      expect(state.displayName.value, 'Alice Smith');
      expect(state.shortName.value, 'Alice');
      expect(state.avatarPath.value, '/avatars/alice.jpg');
      expect(state.color.value, '#FF00AA');
      expect(state.formattedAddress.value, '+1 (555) 123-4567');

      // Refreshed handle from contact sync lacks local color override -> must preserve '#FF00AA'
      final refreshed = makeHandle(displayName: 'Alice Jones', avatarPath: '/avatars/alice2.jpg', color: null);
      state.updateFromHandle(refreshed);

      expect(state.displayName.value, 'Alice Jones');
      expect(state.avatarPath.value, '/avatars/alice2.jpg');
      expect(state.color.value, '#FF00AA');
    });

    test('updateFromHandle NEVER emits real PII or real avatarPath while redactedMode is active (no PII flash)', () {
      SettingsSvc.settings.redactedMode.value = true;
      SettingsSvc.settings.hideContactInfo.value = true;
      SettingsSvc.settings.generateFakeAvatars.value = true;

      final state = HandleState(makeHandle(displayName: 'Secret Person', avatarPath: '/secret.jpg'));
      expect(state.displayName.value, state.fakeName);
      expect(state.avatarPath.value, isNull);
      expect(state.initials.value, isNull);

      final seenDisplayNames = <String?>[];
      final seenAvatars = <String?>[];
      final sub1 = state.displayName.listen(seenDisplayNames.add);
      final sub2 = state.avatarPath.listen(seenAvatars.add);
      addTearDown(() {
        sub1.cancel();
        sub2.cancel();
      });

      state.updateFromHandle(makeHandle(displayName: 'Updated Secret', avatarPath: '/secret2.jpg'));

      expect(seenDisplayNames, isNot(contains('Updated Secret')));
      expect(seenAvatars, isNot(contains('/secret2.jpg')));
      expect(state.displayName.value, state.fakeName);
      expect(state.avatarPath.value, isNull);

      // Disabling redacted mode restores the refreshed real data
      SettingsSvc.settings.redactedMode.value = false;
      state.unredactFields();
      expect(state.displayName.value, 'Updated Secret');
      expect(state.avatarPath.value, '/secret2.jpg');
    });

    test('reactionDisplayName honors priority: hideNamesForReactions > redactedMode > real name', () {
      final state = HandleState(makeHandle(displayName: 'Bob Ross'));
      expect(state.reactionDisplayName.value, 'Bob');

      // Redacted mode switches reactionDisplayName to fakeName
      SettingsSvc.settings.redactedMode.value = true;
      SettingsSvc.settings.hideContactInfo.value = true;
      state.redactFields();
      expect(state.reactionDisplayName.value, state.fakeName);

      // hideNamesForReactions overrides redactedMode and clears it to null
      SettingsSvc.settings.hideNamesForReactions.value = true;
      state.hideReactionName();
      expect(state.reactionDisplayName.value, isNull);

      // Showing reaction names while still redacted returns fakeName
      SettingsSvc.settings.hideNamesForReactions.value = false;
      state.showReactionName();
      expect(state.reactionDisplayName.value, state.fakeName);

      // Turning off redacted mode restores real reaction name
      SettingsSvc.settings.redactedMode.value = false;
      state.unredactFields();
      expect(state.reactionDisplayName.value, 'Bob');
    });
  });
}
