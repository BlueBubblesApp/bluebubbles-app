import 'package:bluebubbles/helpers/platform/app_layout.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    setCapabilitiesForTesting(null);
  });

  group('AppLayout breakpoints & platform interaction helpers', () {
    test('isCompactWidth and isWideWidth partition widths cleanly at compactBreakpoint (600)', () {
      expect(AppLayout.compactBreakpoint, 600);
      expect(AppLayout.wideBreakpoint, 900);

      expect(AppLayout.isCompactWidth(0), isTrue);
      expect(AppLayout.isCompactWidth(390), isTrue);
      expect(AppLayout.isCompactWidth(599.9), isTrue);
      expect(AppLayout.isCompactWidth(600), isFalse);

      expect(AppLayout.isWideWidth(599.9), isFalse);
      expect(AppLayout.isWideWidth(600), isTrue);
      expect(AppLayout.isWideWidth(1280), isTrue);
    });

    test('prefersDesktopInteractions reflects active PlatformCapabilities', () {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      expect(AppLayout.prefersDesktopInteractions, isTrue);

      setCapabilitiesForTesting(PlatformCapabilities.android());
      expect(AppLayout.prefersDesktopInteractions, isFalse);

      setCapabilitiesForTesting(PlatformCapabilities.macOS());
      expect(AppLayout.prefersDesktopInteractions, isTrue);
    });
  });
}
