import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  const devicePath = '/storage/emulated/0/Download/Documents';
  const oldDevicePath = '/storage/ABCD-1234/Download/Documents';

  test('portable backups omit the document folder but keep the photo folder', () {
    final settings = Settings();
    settings.autoSaveDocsLocation.value = devicePath;
    settings.autoSavePicsLocation.value = 'Pictures/BlueBubbles';

    final backup = settings.toMap(includeAll: false);
    expect(backup, isNot(contains('autoSaveDocsLocation')));
    expect(backup['autoSavePicsLocation'], 'Pictures/BlueBubbles');
    expect(settings.toMap()['autoSaveDocsLocation'], devicePath);
  });

  test('restoring an older portable backup keeps this device\'s document folder', () async {
    final settings = Settings();
    settings.autoSaveDocsLocation.value = devicePath;
    GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = settings);
    addTearDown(() => GetIt.I.unregister<SettingsService>());

    Settings.updateFromMap(
      {'autoSaveDocsLocation': oldDevicePath, 'autoSavePicsLocation': 'Pictures/Restored'},
      includeAll: false,
      save: false,
    );

    expect(settings.autoSaveDocsLocation.value, devicePath);
    expect(settings.autoSavePicsLocation.value, 'Pictures/Restored');
  });
}
