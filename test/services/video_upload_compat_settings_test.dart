import 'package:bluebubbles/database/global/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('video compatibility remains off for new and existing settings', () {
    expect(Settings().catalinaVideoCompatibility.value, isFalse);
    expect(Settings.fromMap({}).catalinaVideoCompatibility.value, isFalse);
  });

  test('explicit opt-in and opt-out survive settings serialization', () {
    final enabled = Settings.fromMap({'catalinaVideoCompatibility': true});
    expect(enabled.catalinaVideoCompatibility.value, isTrue);
    final restored = Settings.fromMap(enabled.toMap());
    expect(restored.catalinaVideoCompatibility.value, isTrue);
    restored.catalinaVideoCompatibility.value = false;
    expect(Settings.fromMap(restored.toMap()).catalinaVideoCompatibility.value, isFalse);
  });
}
