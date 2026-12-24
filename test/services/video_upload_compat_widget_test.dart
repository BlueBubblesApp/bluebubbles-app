import 'package:bluebubbles/app/components/bb_switch.dart';
import 'package:bluebubbles/app/layouts/settings/pages/desktop/widgets/catalina_video_compatibility_tile.dart';
import 'package:bluebubbles/database/global/settings.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/services/backend/settings/settings_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

void main() {
  setUp(() {
    GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
  });
  tearDown(() async => GetIt.I.reset());

  for (final skin in [Skins.Material, Skins.iOS, Skins.Samsung]) {
    for (final width in [390.0, 800.0]) {
      testWidgets('compatibility control toggles without overflow: $skin at $width', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SettingsSvc.settings.skin.value = skin;
        var enabled = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return CatalinaVideoCompatibilityTile(
                    value: enabled,
                    onChanged: (value) => setState(() => enabled = value),
                  );
                },
              ),
            ),
          ),
        );
        expect(find.text('Catalina Video Color Compatibility'), findsOneWidget);
        expect(tester.widget<BBSwitch>(find.byType(BBSwitch)).value, isFalse);
        await tester.tap(find.text('Catalina Video Color Compatibility'));
        await tester.pumpAndSettle();
        expect(enabled, isTrue);
        expect(tester.widget<BBSwitch>(find.byType(BBSwitch)).value, isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
