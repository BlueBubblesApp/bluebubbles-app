import 'package:bluebubbles/helpers/platform/app_layout.dart';
import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<BuildContext> _pumpContextWithSize(WidgetTester tester, Size size) async {
  late BuildContext capturedContext;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size),
      child: Builder(
        builder: (context) {
          capturedContext = context;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return capturedContext;
}

void main() {
  tearDown(() => setCapabilitiesForTesting(null));

  group('PlatformCapabilities matrices', () {
    test('Android capability matrix', () {
      final caps = PlatformCapabilities.android();

      // Platform identity
      expect(caps.isWeb, isFalse);
      expect(caps.isDesktopOs, isFalse);
      expect(caps.isMobileOs, isTrue);
      expect(caps.isAndroid, isTrue);
      expect(caps.isWindows, isFalse);
      expect(caps.isLinux, isFalse);
      expect(caps.isMacOS, isFalse);

      // Desktop OS chrome/shell
      expect(caps.hasWindowControls, isFalse);
      expect(caps.hasSystemTray, isFalse);
      expect(caps.hasDesktopAcrylic, isFalse);
      expect(caps.hasLaunchAtStartup, isFalse);

      // Storage & media
      expect(caps.hasLocalFileSystem, isTrue);
      expect(caps.hasDownloadFolder, isTrue);
      expect(caps.hasNativeMediaKit, isTrue);
      expect(caps.hasFfmpeg, isTrue);

      // Execution & networking
      expect(caps.hasBackgroundIsolates, isTrue);
      expect(caps.hasCustomCertificates, isTrue);
      expect(caps.hasLocalNetworkScan, isTrue);

      // OS integrations
      expect(caps.hasNativeContacts, isTrue);
      expect(caps.hasFcmPush, isTrue);
      expect(caps.hasLocalNotifications, isTrue);
      expect(caps.hasWebNotifications, isFalse);
      expect(caps.hasNativeShare, isTrue);
      expect(caps.hasDragAndDrop, isFalse);
      expect(caps.hasClipboardImages, isFalse);
      expect(caps.hasBiometricLock, isTrue);
      expect(caps.hasSmsAndMobilePermissions, isTrue);
      expect(caps.hasNativeCameraScanner, isTrue);

      // UX interaction model
      expect(caps.prefersDesktopInteractions, isFalse);
    });

    test('Windows capability matrix', () {
      final caps = PlatformCapabilities.windows();

      // Platform identity
      expect(caps.isWeb, isFalse);
      expect(caps.isDesktopOs, isTrue);
      expect(caps.isMobileOs, isFalse);
      expect(caps.isAndroid, isFalse);
      expect(caps.isWindows, isTrue);
      expect(caps.isLinux, isFalse);
      expect(caps.isMacOS, isFalse);

      // Desktop OS chrome/shell
      expect(caps.hasWindowControls, isTrue);
      expect(caps.hasSystemTray, isTrue);
      expect(caps.hasDesktopAcrylic, isTrue);
      expect(caps.hasLaunchAtStartup, isTrue);

      // Storage & media
      expect(caps.hasLocalFileSystem, isTrue);
      expect(caps.hasDownloadFolder, isTrue);
      expect(caps.hasNativeMediaKit, isTrue);
      expect(caps.hasFfmpeg, isTrue);

      // Execution & networking
      expect(caps.hasBackgroundIsolates, isTrue);
      expect(caps.hasCustomCertificates, isTrue);
      expect(caps.hasLocalNetworkScan, isTrue);

      // OS integrations
      expect(caps.hasNativeContacts, isFalse);
      expect(caps.hasFcmPush, isFalse);
      expect(caps.hasLocalNotifications, isTrue);
      expect(caps.hasWebNotifications, isFalse);
      expect(caps.hasNativeShare, isFalse);
      expect(caps.hasDragAndDrop, isTrue);
      expect(caps.hasClipboardImages, isTrue);
      expect(caps.hasBiometricLock, isTrue);
      expect(caps.hasSmsAndMobilePermissions, isFalse);
      expect(caps.hasNativeCameraScanner, isFalse);

      // UX interaction model
      expect(caps.prefersDesktopInteractions, isTrue);
    });

    test('Linux capability matrix', () {
      final caps = PlatformCapabilities.linux();

      // Platform identity
      expect(caps.isWeb, isFalse);
      expect(caps.isDesktopOs, isTrue);
      expect(caps.isMobileOs, isFalse);
      expect(caps.isAndroid, isFalse);
      expect(caps.isWindows, isFalse);
      expect(caps.isLinux, isTrue);
      expect(caps.isMacOS, isFalse);

      // Desktop OS chrome/shell
      expect(caps.hasWindowControls, isTrue);
      expect(caps.hasSystemTray, isTrue);
      expect(caps.hasDesktopAcrylic, isFalse);
      expect(caps.hasLaunchAtStartup, isTrue);

      // Storage & media
      expect(caps.hasLocalFileSystem, isTrue);
      expect(caps.hasDownloadFolder, isTrue);
      expect(caps.hasNativeMediaKit, isTrue);
      expect(caps.hasFfmpeg, isTrue);

      // Execution & networking
      expect(caps.hasBackgroundIsolates, isTrue);
      expect(caps.hasCustomCertificates, isTrue);
      expect(caps.hasLocalNetworkScan, isTrue);

      // OS integrations
      expect(caps.hasNativeContacts, isFalse);
      expect(caps.hasFcmPush, isFalse);
      expect(caps.hasLocalNotifications, isTrue);
      expect(caps.hasWebNotifications, isFalse);
      expect(caps.hasNativeShare, isFalse);
      expect(caps.hasDragAndDrop, isTrue);
      expect(caps.hasClipboardImages, isTrue);
      expect(caps.hasBiometricLock, isFalse);
      expect(caps.hasSmsAndMobilePermissions, isFalse);
      expect(caps.hasNativeCameraScanner, isFalse);

      // UX interaction model
      expect(caps.prefersDesktopInteractions, isTrue);
    });

    test('macOS capability matrix', () {
      final caps = PlatformCapabilities.macOS();

      expect(caps.isWeb, isFalse);
      expect(caps.isDesktopOs, isTrue);
      expect(caps.isMobileOs, isFalse);
      expect(caps.isMacOS, isTrue);
      expect(caps.hasWindowControls, isTrue);
      expect(caps.hasSystemTray, isTrue);
      expect(caps.hasDesktopAcrylic, isFalse);
      expect(caps.hasLaunchAtStartup, isTrue);
      expect(caps.hasBiometricLock, isTrue);
      expect(caps.prefersDesktopInteractions, isTrue);
    });

    test('Web capability matrix', () {
      final caps = PlatformCapabilities.web();

      // Platform identity
      expect(caps.isWeb, isTrue);
      expect(caps.isDesktopOs, isFalse);
      expect(caps.isMobileOs, isFalse);
      expect(caps.isAndroid, isFalse);
      expect(caps.isWindows, isFalse);
      expect(caps.isLinux, isFalse);
      expect(caps.isMacOS, isFalse);

      // Desktop OS chrome/shell
      expect(caps.hasWindowControls, isFalse);
      expect(caps.hasSystemTray, isFalse);
      expect(caps.hasDesktopAcrylic, isFalse);
      expect(caps.hasLaunchAtStartup, isFalse);

      // Storage & media
      expect(caps.hasLocalFileSystem, isFalse);
      expect(caps.hasDownloadFolder, isFalse);
      expect(caps.hasNativeMediaKit, isFalse);
      expect(caps.hasFfmpeg, isFalse);

      // Execution & networking
      expect(caps.hasBackgroundIsolates, isFalse);
      expect(caps.hasCustomCertificates, isFalse);
      expect(caps.hasLocalNetworkScan, isFalse);

      // OS integrations
      expect(caps.hasNativeContacts, isFalse);
      expect(caps.hasFcmPush, isFalse);
      expect(caps.hasLocalNotifications, isFalse);
      expect(caps.hasWebNotifications, isTrue);
      expect(caps.hasNativeShare, isFalse);
      expect(caps.hasDragAndDrop, isTrue);
      expect(caps.hasClipboardImages, isFalse);
      expect(caps.hasBiometricLock, isFalse);
      expect(caps.hasSmsAndMobilePermissions, isFalse);
      expect(caps.hasNativeCameraScanner, isFalse);

      // UX interaction model
      expect(caps.prefersDesktopInteractions, isTrue);
    });

    test('forPlatform ignores host OS flags when isWeb is true', () {
      final caps = PlatformCapabilities.forPlatform(isWeb: true, isWindows: true, isAndroid: true);
      expect(caps, PlatformCapabilities.web());
    });

    test('setCapabilitiesForTesting overrides and restores global Capabilities', () {
      final initial = Capabilities;

      final webCaps = PlatformCapabilities.web();
      setCapabilitiesForTesting(webCaps);
      expect(Capabilities, same(webCaps));
      expect(Capabilities.isWeb, isTrue);

      final customCaps = webCaps.copyWith(hasWebNotifications: false, hasClipboardImages: true);
      setCapabilitiesForTesting(customCaps);
      expect(Capabilities.hasWebNotifications, isFalse);
      expect(Capabilities.hasClipboardImages, isTrue);
      expect(Capabilities.isWeb, isTrue);

      setCapabilitiesForTesting(null);
      expect(Capabilities, same(initial));
    });
  });

  group('AppLayout width breakpoints', () {
    test('compactBreakpoint and wideBreakpoint boundaries', () {
      expect(AppLayout.compactBreakpoint, 600);
      expect(AppLayout.wideBreakpoint, 900);

      expect(AppLayout.isCompactWidth(0), isTrue);
      expect(AppLayout.isCompactWidth(390), isTrue);
      expect(AppLayout.isCompactWidth(599.9), isTrue);
      expect(AppLayout.isCompactWidth(600), isFalse);
      expect(AppLayout.isCompactWidth(900), isFalse);

      expect(AppLayout.isWideWidth(599.9), isFalse);
      expect(AppLayout.isWideWidth(600), isTrue);
      expect(AppLayout.isWideWidth(900), isTrue);
      expect(AppLayout.isWideWidth(1440), isTrue);
    });
  });

  group('AppLayout responsive form factors', () {
    testWidgets('compact mobile Web viewport (e.g. iOS Safari) uses mobile UI', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.web());
      final context = await _pumpContextWithSize(tester, const Size(390, 844));

      expect(AppLayout.isCompactLayout(context), isTrue);
      expect(AppLayout.isWideLayout(context), isFalse);
      expect(AppLayout.usesDesktopUi(context), isFalse);
      expect(AppLayout.prefersDesktopInteractions, isTrue);
    });

    testWidgets('wide Web viewport (desktop browser / iPad) uses desktop UI', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.web());

      final tabletWebContext = await _pumpContextWithSize(tester, const Size(820, 1180));
      expect(AppLayout.isWideLayout(tabletWebContext), isTrue);
      expect(AppLayout.isCompactLayout(tabletWebContext), isFalse);
      expect(AppLayout.usesDesktopUi(tabletWebContext), isTrue);
      expect(AppLayout.prefersDesktopInteractions, isTrue);

      final desktopWebContext = await _pumpContextWithSize(tester, const Size(1280, 800));
      expect(AppLayout.isWideLayout(desktopWebContext), isTrue);
      expect(AppLayout.usesDesktopUi(desktopWebContext), isTrue);

      // Disabling tabletMode collapses Web back to compact/non-desktop layout
      expect(AppLayout.isWideLayout(desktopWebContext, tabletModeEnabled: false), isFalse);
      expect(AppLayout.isCompactLayout(desktopWebContext, tabletModeEnabled: false), isTrue);
      expect(AppLayout.usesDesktopUi(desktopWebContext, tabletModeEnabled: false), isFalse);
    });

    testWidgets('Desktop OS uses desktop UI across both wide and narrow windows', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.windows());

      final wideContext = await _pumpContextWithSize(tester, const Size(1280, 800));
      expect(AppLayout.isWideLayout(wideContext), isTrue);
      expect(AppLayout.isCompactLayout(wideContext), isFalse);
      expect(AppLayout.usesDesktopUi(wideContext), isTrue);
      expect(AppLayout.prefersDesktopInteractions, isTrue);

      final narrowContext = await _pumpContextWithSize(tester, const Size(500, 720));
      expect(AppLayout.isWideLayout(narrowContext), isFalse);
      expect(AppLayout.isCompactLayout(narrowContext), isTrue);
      expect(AppLayout.usesDesktopUi(narrowContext), isTrue);

      // Even when tabletMode is disabled, Desktop OS still uses desktop UI
      expect(AppLayout.isWideLayout(wideContext, tabletModeEnabled: false), isFalse);
      expect(AppLayout.usesDesktopUi(wideContext, tabletModeEnabled: false), isTrue);
    });

    testWidgets('Android never uses desktop UI, while still supporting wide tablet layout', (tester) async {
      setCapabilitiesForTesting(PlatformCapabilities.android());

      final phoneContext = await _pumpContextWithSize(tester, const Size(412, 915));
      expect(AppLayout.isCompactLayout(phoneContext), isTrue);
      expect(AppLayout.isWideLayout(phoneContext), isFalse);
      expect(AppLayout.usesDesktopUi(phoneContext), isFalse);
      expect(AppLayout.prefersDesktopInteractions, isFalse);

      final tabletContext = await _pumpContextWithSize(tester, const Size(900, 1200));
      expect(AppLayout.isWideLayout(tabletContext), isTrue);
      expect(AppLayout.isCompactLayout(tabletContext), isFalse);
      expect(AppLayout.usesDesktopUi(tabletContext), isFalse);
      expect(AppLayout.isWideLayout(tabletContext, tabletModeEnabled: false), isFalse);
    });
  });
}
