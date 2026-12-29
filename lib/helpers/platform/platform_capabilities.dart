import 'package:flutter/foundation.dart';
import 'package:universal_io/io.dart';

/// Orthogonal capability matrix describing what the current runtime platform supports.
///
/// Use [Capabilities] throughout the app instead of scattering raw `kIsWeb` / `kIsDesktop` /
/// `Platform.is*` checks so features gate on actual capabilities and can be overridden cleanly in
/// unit and widget tests via [setCapabilitiesForTesting].
@immutable
class PlatformCapabilities {
  // Platform identity
  final bool isWeb;
  final bool isDesktopOs;
  final bool isMobileOs;
  final bool isAndroid;
  final bool isWindows;
  final bool isLinux;
  final bool isMacOS;

  // Desktop OS chrome/shell
  final bool hasWindowControls;
  final bool hasSystemTray;
  final bool hasDesktopAcrylic;
  final bool hasLaunchAtStartup;

  // Storage & media
  final bool hasLocalFileSystem;
  final bool hasDownloadFolder;
  final bool hasNativeMediaKit;
  final bool hasFfmpeg;

  // Execution & networking
  final bool hasBackgroundIsolates;
  final bool hasCustomCertificates;
  final bool hasLocalNetworkScan;

  // OS integrations
  final bool hasNativeContacts;
  final bool hasFcmPush;
  final bool hasLocalNotifications;
  final bool hasWebNotifications;
  final bool hasNativeShare;
  final bool hasDragAndDrop;
  final bool hasClipboardImages;
  final bool hasBiometricLock;
  final bool hasSmsAndMobilePermissions;
  final bool hasNativeCameraScanner;

  // UX interaction model
  final bool prefersDesktopInteractions;

  /// Creates an explicit capability matrix with full control over every flag.
  const PlatformCapabilities({
    required this.isWeb,
    required this.isDesktopOs,
    required this.isMobileOs,
    required this.isAndroid,
    required this.isWindows,
    required this.isLinux,
    required this.isMacOS,
    required this.hasWindowControls,
    required this.hasSystemTray,
    required this.hasDesktopAcrylic,
    required this.hasLaunchAtStartup,
    required this.hasLocalFileSystem,
    required this.hasDownloadFolder,
    required this.hasNativeMediaKit,
    required this.hasFfmpeg,
    required this.hasBackgroundIsolates,
    required this.hasCustomCertificates,
    required this.hasLocalNetworkScan,
    required this.hasNativeContacts,
    required this.hasFcmPush,
    required this.hasLocalNotifications,
    required this.hasWebNotifications,
    required this.hasNativeShare,
    required this.hasDragAndDrop,
    required this.hasClipboardImages,
    required this.hasBiometricLock,
    required this.hasSmsAndMobilePermissions,
    required this.hasNativeCameraScanner,
    required this.prefersDesktopInteractions,
  });

  /// Derives the standard capability matrix for a target platform identity.
  ///
  /// When [isWeb] is `true`, native OS identity flags are forced to `false` so browser builds
  /// never inherit host-OS flags.
  factory PlatformCapabilities.forPlatform({
    bool isWeb = false,
    bool isAndroid = false,
    bool isIOS = false,
    bool isWindows = false,
    bool isLinux = false,
    bool isMacOS = false,
  }) {
    final android = !isWeb && isAndroid;
    final ios = !isWeb && isIOS;
    final windows = !isWeb && isWindows;
    final linux = !isWeb && isLinux;
    final macOS = !isWeb && isMacOS;
    final desktopOs = !isWeb && (windows || linux || macOS);
    final mobileOs = !isWeb && (android || ios);

    return PlatformCapabilities(
      // Platform identity
      isWeb: isWeb,
      isDesktopOs: desktopOs,
      isMobileOs: mobileOs,
      isAndroid: android,
      isWindows: windows,
      isLinux: linux,
      isMacOS: macOS,

      // Desktop OS chrome/shell
      hasWindowControls: desktopOs,
      hasSystemTray: desktopOs,
      hasDesktopAcrylic: windows,
      hasLaunchAtStartup: desktopOs,

      // Storage & media
      hasLocalFileSystem: !isWeb,
      hasDownloadFolder: !isWeb,
      hasNativeMediaKit: !isWeb,
      hasFfmpeg: !isWeb,

      // Execution & networking
      hasBackgroundIsolates: !isWeb,
      hasCustomCertificates: !isWeb,
      hasLocalNetworkScan: !isWeb,

      // OS integrations
      hasNativeContacts: mobileOs,
      hasFcmPush: android,
      hasLocalNotifications: !isWeb,
      hasWebNotifications: isWeb,
      hasNativeShare: mobileOs,
      hasDragAndDrop: desktopOs || isWeb,
      hasClipboardImages: desktopOs,
      hasBiometricLock: android || ios || windows || macOS,
      hasSmsAndMobilePermissions: android,
      hasNativeCameraScanner: mobileOs,

      // UX interaction model (unified hover bars, keyboard shortcuts, context menus)
      prefersDesktopInteractions: desktopOs || isWeb,
    );
  }

  /// Detects capabilities for the actual runtime platform using [kIsWeb] and `universal_io`.
  factory PlatformCapabilities.current() {
    if (kIsWeb) {
      return PlatformCapabilities.web();
    }
    return PlatformCapabilities.forPlatform(
      isWeb: false,
      isAndroid: Platform.isAndroid,
      isIOS: Platform.isIOS,
      isWindows: Platform.isWindows,
      isLinux: Platform.isLinux,
      isMacOS: Platform.isMacOS,
    );
  }

  /// Standard capability matrix for Android.
  factory PlatformCapabilities.android() => PlatformCapabilities.forPlatform(isAndroid: true);

  /// Standard capability matrix for Windows desktop.
  factory PlatformCapabilities.windows() => PlatformCapabilities.forPlatform(isWindows: true);

  /// Standard capability matrix for Linux desktop.
  factory PlatformCapabilities.linux() => PlatformCapabilities.forPlatform(isLinux: true);

  /// Standard capability matrix for macOS desktop.
  factory PlatformCapabilities.macOS() => PlatformCapabilities.forPlatform(isMacOS: true);

  /// Standard capability matrix for Web browsers.
  factory PlatformCapabilities.web() => PlatformCapabilities.forPlatform(isWeb: true);

  /// Returns a copy with individual capability flags overridden.
  PlatformCapabilities copyWith({
    bool? isWeb,
    bool? isDesktopOs,
    bool? isMobileOs,
    bool? isAndroid,
    bool? isWindows,
    bool? isLinux,
    bool? isMacOS,
    bool? hasWindowControls,
    bool? hasSystemTray,
    bool? hasDesktopAcrylic,
    bool? hasLaunchAtStartup,
    bool? hasLocalFileSystem,
    bool? hasDownloadFolder,
    bool? hasNativeMediaKit,
    bool? hasFfmpeg,
    bool? hasBackgroundIsolates,
    bool? hasCustomCertificates,
    bool? hasLocalNetworkScan,
    bool? hasNativeContacts,
    bool? hasFcmPush,
    bool? hasLocalNotifications,
    bool? hasWebNotifications,
    bool? hasNativeShare,
    bool? hasDragAndDrop,
    bool? hasClipboardImages,
    bool? hasBiometricLock,
    bool? hasSmsAndMobilePermissions,
    bool? hasNativeCameraScanner,
    bool? prefersDesktopInteractions,
  }) {
    return PlatformCapabilities(
      isWeb: isWeb ?? this.isWeb,
      isDesktopOs: isDesktopOs ?? this.isDesktopOs,
      isMobileOs: isMobileOs ?? this.isMobileOs,
      isAndroid: isAndroid ?? this.isAndroid,
      isWindows: isWindows ?? this.isWindows,
      isLinux: isLinux ?? this.isLinux,
      isMacOS: isMacOS ?? this.isMacOS,
      hasWindowControls: hasWindowControls ?? this.hasWindowControls,
      hasSystemTray: hasSystemTray ?? this.hasSystemTray,
      hasDesktopAcrylic: hasDesktopAcrylic ?? this.hasDesktopAcrylic,
      hasLaunchAtStartup: hasLaunchAtStartup ?? this.hasLaunchAtStartup,
      hasLocalFileSystem: hasLocalFileSystem ?? this.hasLocalFileSystem,
      hasDownloadFolder: hasDownloadFolder ?? this.hasDownloadFolder,
      hasNativeMediaKit: hasNativeMediaKit ?? this.hasNativeMediaKit,
      hasFfmpeg: hasFfmpeg ?? this.hasFfmpeg,
      hasBackgroundIsolates: hasBackgroundIsolates ?? this.hasBackgroundIsolates,
      hasCustomCertificates: hasCustomCertificates ?? this.hasCustomCertificates,
      hasLocalNetworkScan: hasLocalNetworkScan ?? this.hasLocalNetworkScan,
      hasNativeContacts: hasNativeContacts ?? this.hasNativeContacts,
      hasFcmPush: hasFcmPush ?? this.hasFcmPush,
      hasLocalNotifications: hasLocalNotifications ?? this.hasLocalNotifications,
      hasWebNotifications: hasWebNotifications ?? this.hasWebNotifications,
      hasNativeShare: hasNativeShare ?? this.hasNativeShare,
      hasDragAndDrop: hasDragAndDrop ?? this.hasDragAndDrop,
      hasClipboardImages: hasClipboardImages ?? this.hasClipboardImages,
      hasBiometricLock: hasBiometricLock ?? this.hasBiometricLock,
      hasSmsAndMobilePermissions: hasSmsAndMobilePermissions ?? this.hasSmsAndMobilePermissions,
      hasNativeCameraScanner: hasNativeCameraScanner ?? this.hasNativeCameraScanner,
      prefersDesktopInteractions: prefersDesktopInteractions ?? this.prefersDesktopInteractions,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlatformCapabilities &&
        other.isWeb == isWeb &&
        other.isDesktopOs == isDesktopOs &&
        other.isMobileOs == isMobileOs &&
        other.isAndroid == isAndroid &&
        other.isWindows == isWindows &&
        other.isLinux == isLinux &&
        other.isMacOS == isMacOS &&
        other.hasWindowControls == hasWindowControls &&
        other.hasSystemTray == hasSystemTray &&
        other.hasDesktopAcrylic == hasDesktopAcrylic &&
        other.hasLaunchAtStartup == hasLaunchAtStartup &&
        other.hasLocalFileSystem == hasLocalFileSystem &&
        other.hasDownloadFolder == hasDownloadFolder &&
        other.hasNativeMediaKit == hasNativeMediaKit &&
        other.hasFfmpeg == hasFfmpeg &&
        other.hasBackgroundIsolates == hasBackgroundIsolates &&
        other.hasCustomCertificates == hasCustomCertificates &&
        other.hasLocalNetworkScan == hasLocalNetworkScan &&
        other.hasNativeContacts == hasNativeContacts &&
        other.hasFcmPush == hasFcmPush &&
        other.hasLocalNotifications == hasLocalNotifications &&
        other.hasWebNotifications == hasWebNotifications &&
        other.hasNativeShare == hasNativeShare &&
        other.hasDragAndDrop == hasDragAndDrop &&
        other.hasClipboardImages == hasClipboardImages &&
        other.hasBiometricLock == hasBiometricLock &&
        other.hasSmsAndMobilePermissions == hasSmsAndMobilePermissions &&
        other.hasNativeCameraScanner == hasNativeCameraScanner &&
        other.prefersDesktopInteractions == prefersDesktopInteractions;
  }

  @override
  int get hashCode => Object.hashAll([
    isWeb,
    isDesktopOs,
    isMobileOs,
    isAndroid,
    isWindows,
    isLinux,
    isMacOS,
    hasWindowControls,
    hasSystemTray,
    hasDesktopAcrylic,
    hasLaunchAtStartup,
    hasLocalFileSystem,
    hasDownloadFolder,
    hasNativeMediaKit,
    hasFfmpeg,
    hasBackgroundIsolates,
    hasCustomCertificates,
    hasLocalNetworkScan,
    hasNativeContacts,
    hasFcmPush,
    hasLocalNotifications,
    hasWebNotifications,
    hasNativeShare,
    hasDragAndDrop,
    hasClipboardImages,
    hasBiometricLock,
    hasSmsAndMobilePermissions,
    hasNativeCameraScanner,
    prefersDesktopInteractions,
  ]);

  @override
  String toString() =>
      'PlatformCapabilities(isWeb: $isWeb, isDesktopOs: $isDesktopOs, isMobileOs: $isMobileOs, '
      'isAndroid: $isAndroid, isWindows: $isWindows, isLinux: $isLinux, isMacOS: $isMacOS, '
      'prefersDesktopInteractions: $prefersDesktopInteractions)';
}

final PlatformCapabilities _defaultCapabilities = PlatformCapabilities.current();
PlatformCapabilities? _capabilitiesOverride;

/// Global runtime capability matrix accessor.
///
/// Returns the override installed via [setCapabilitiesForTesting] when present,
/// otherwise the auto-detected [PlatformCapabilities.current] instance.
// ignore: non_constant_identifier_names
PlatformCapabilities get Capabilities => _capabilitiesOverride ?? _defaultCapabilities;

/// Overrides [Capabilities] for tests. Pass `null` in `tearDown` to restore actual detection.
@visibleForTesting
void setCapabilitiesForTesting(PlatformCapabilities? override) {
  _capabilitiesOverride = override;
}
