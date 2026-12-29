import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import 'package:web/web.dart' as web;

bool _contextMenuDisabled = false;
bool _findShortcutBlocked = false;
JSFunction? _pendingContextMenuListener;
Timer? _pendingContextMenuTimer;
JSFunction? _visibilityChangeListener;

/// Permanently disables the browser's default right-click context menu.
void disableWebContextMenu() {
  if (_contextMenuDisabled) return;
  _contextMenuDisabled = true;
  web.document.addEventListener(
    'contextmenu',
    ((web.Event event) {
      event.preventDefault();
    }).toJS,
  );
}

/// Suppresses the next browser `contextmenu` event triggered by a secondary tap
/// so Flutter's custom context menu renders without the native browser menu.
void suppressNextContextMenu() {
  if (_contextMenuDisabled) return;

  _clearPendingContextMenuSuppression();

  late final JSFunction listener;
  listener = ((web.Event event) {
    event.preventDefault();
    _clearPendingContextMenuSuppression();
  }).toJS;

  _pendingContextMenuListener = listener;
  web.document.addEventListener('contextmenu', listener);
  // Auto-clear if the platform already fired `contextmenu` before `pointerup`
  // (e.g. macOS) so a subsequent unrelated right-click is not swallowed.
  _pendingContextMenuTimer = Timer(const Duration(milliseconds: 250), _clearPendingContextMenuSuppression);
}

void _clearPendingContextMenuSuppression() {
  _pendingContextMenuTimer?.cancel();
  _pendingContextMenuTimer = null;
  final listener = _pendingContextMenuListener;
  if (listener != null) {
    web.document.removeEventListener('contextmenu', listener);
    _pendingContextMenuListener = null;
  }
}

/// Registers browser `visibilitychange` listeners on `document`.
/// Calling this again replaces any previously registered listener.
void registerWebVisibilityListeners({required VoidCallback onVisible, required VoidCallback onHidden}) {
  final previous = _visibilityChangeListener;
  if (previous != null) {
    web.document.removeEventListener('visibilitychange', previous);
  }
  final listener = ((web.Event _) {
    if (web.document.hidden) {
      onHidden();
    } else {
      onVisible();
    }
  }).toJS;
  _visibilityChangeListener = listener;
  web.document.addEventListener('visibilitychange', listener);
}

/// Returns whether the browser tab is currently hidden (`document.hidden`).
bool get isWebDocumentHidden => web.document.hidden;

/// Prevents the browser's built-in Find shortcut (`Ctrl+F` / `Cmd+F` / `F3`) so the app's
/// own search shortcut handles it instead.
void registerWebFindShortcutBlocker() {
  if (_findShortcutBlocked) return;
  _findShortcutBlocked = true;
  web.document.addEventListener(
    'keydown',
    ((web.Event event) {
      final keyEvent = event as web.KeyboardEvent;
      final key = keyEvent.key;
      if (key == 'F3' || ((keyEvent.ctrlKey || keyEvent.metaKey) && (key == 'f' || key == 'F'))) {
        keyEvent.preventDefault();
      }
    }).toJS,
  );
}

/// Requests permission to display Browser Notification API alerts.
Future<String> requestWebNotificationPermission() async {
  try {
    final permission = await web.Notification.requestPermission().toDart;
    return permission.toDart;
  } catch (_) {
    return 'denied';
  }
}

/// Returns the current Browser Notification API permission state
/// (`'granted'`, `'denied'`, or `'default'`).
String getWebNotificationPermission() {
  try {
    return web.Notification.permission;
  } catch (_) {
    return 'denied';
  }
}

/// Displays a Browser Notification API alert.
void showWebNotification({
  required String title,
  required String body,
  String? tag,
  String? iconUrl,
  VoidCallback? onClick,
}) {
  try {
    final options = web.NotificationOptions(body: body);
    if (tag != null) options.tag = tag;
    if (iconUrl != null) options.icon = iconUrl;

    final notification = web.Notification(title, options);
    if (onClick != null) {
      notification.onclick = ((web.Event _) {
        try {
          web.window.focus();
        } catch (_) {}
        onClick();
      }).toJS;
    }
  } catch (_) {
    // Browser notifications may be unavailable or blocked in insecure contexts.
  }
}

/// Creates an object (`blob:`) URL for [bytes] with the given [mimeType].
String createBlobUrl(Uint8List bytes, String mimeType) {
  final blob = web.Blob(<web.BlobPart>[bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  return web.URL.createObjectURL(blob);
}

/// Releases a previously created object (`blob:`) URL.
void revokeBlobUrl(String url) {
  if (url.isEmpty) return;
  web.URL.revokeObjectURL(url);
}

/// Updates the browser tab title (`document.title`).
void setWebDocumentTitle(String title) {
  web.document.title = title;
}

/// Whether the current page is loaded in a secure browser context (HTTPS or localhost).
bool get isWebSecureContext => web.window.isSecureContext;
