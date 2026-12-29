import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

/// Permanently disables the browser's default right-click context menu.
///
/// No-op on non-web platforms.
void disableWebContextMenu() {}

/// Suppresses the next browser `contextmenu` event triggered by a secondary tap
/// so Flutter's custom context menu renders without the native browser menu.
///
/// No-op on non-web platforms.
void suppressNextContextMenu() {}

/// Registers browser `visibilitychange` listeners on `document`.
///
/// No-op on non-web platforms.
void registerWebVisibilityListeners({required VoidCallback onVisible, required VoidCallback onHidden}) {}

/// Returns whether the browser tab is currently hidden (`document.hidden`).
///
/// Always `false` on non-web platforms.
bool get isWebDocumentHidden => false;

/// Prevents the browser's built-in Find shortcut (`Ctrl+F` / `F3`) so the app's
/// own search shortcut handles it instead.
///
/// No-op on non-web platforms.
void registerWebFindShortcutBlocker() {}

/// Requests permission to display Browser Notification API alerts.
///
/// Returns `'denied'` on non-web platforms.
Future<String> requestWebNotificationPermission() async => 'denied';

/// Returns the current Browser Notification API permission state
/// (`'granted'`, `'denied'`, or `'default'`).
///
/// Returns `'denied'` on non-web platforms.
String getWebNotificationPermission() => 'denied';

/// Displays a Browser Notification API alert when running on web.
///
/// No-op on non-web platforms.
void showWebNotification({
  required String title,
  required String body,
  String? tag,
  String? iconUrl,
  VoidCallback? onClick,
}) {}

/// Creates an object (`blob:`) URL for [bytes] with the given [mimeType].
///
/// Returns an empty string on non-web platforms.
String createBlobUrl(Uint8List bytes, String mimeType) => '';

/// Releases a previously created object (`blob:`) URL.
///
/// No-op on non-web platforms.
void revokeBlobUrl(String url) {}

/// Updates the browser tab title (`document.title`).
///
/// No-op on non-web platforms.
void setWebDocumentTitle(String title) {}

/// Whether the current page is loaded in a secure browser context (HTTPS or localhost).
///
/// Always `false` on non-web platforms.
bool get isWebSecureContext => false;
