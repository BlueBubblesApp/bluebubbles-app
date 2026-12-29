# lib/helpers/ — Cross-Cutting Utilities

Import via barrel: `package:bluebubbles/helpers/helpers.dart` (re-exports most files below — a few are imported directly; see note).

## Platform Helpers (`platform/`)
- `platform_capabilities.dart` — `PlatformCapabilities` (`Capabilities` global getter, overridable via `setCapabilitiesForTesting()`); replaces scattered `kIsDesktop`/`kIsWeb`/`Platform.is*` checks
- `app_layout.dart` — viewport-driven responsive layout (`AppLayout.usesDesktopUi(context)`, compact/wide breakpoints)
- `main_platform_hooks.dart` — conditional native/web startup hooks (`main_platform_hooks_native.dart` / `_web.dart`)
- `web_browser_helpers.dart` — conditional `package:web` browser helpers (`web_browser_helpers_web.dart` / `_stub.dart`)
- `windows_clipboard_helper.dart` — conditional Win32 clipboard helper isolating `package:win32` / `dart:ffi` from Web builds

## UI Helpers (`ui/`) → `ui/CLAUDE.md`
- `ui_helpers.dart` — general UI utilities (back button, safe area, etc.)
- `theme_helpers.dart` — `ThemeHelpers` mixin; mixed into `CustomState`; provides `iOS`, `material`, `samsung` skin booleans
- `message_widget_helpers.dart` — message-specific UI utilities
- `message_effect_helpers.dart` — send effect resolution + which effect in a chat should auto-play
- `reaction_helpers.dart` — tapback emoji display helpers
- `dialog_helpers.dart` — shared dialog builders
- `findmy_helpers.dart` — Find My UI helpers
- `oauth_helpers.dart` — OAuth flow UI (open browser, capture callback)
- `async_task.dart` — `AsyncTask` wrapper for cancellable async work
- `attributed_body_helpers.dart` — renders `AttributedBody` rich text (bold, italic, mention, link) — **not** exported by `helpers.dart`, import directly
- `facetime_helpers.dart` — FaceTime link detection and launch — **not** exported by `helpers.dart`, import directly

## Type Helpers (`types/`)
- `constants.dart` — `effectMap` (iMessage effect name → Apple code), `stringToMessageEffect`
- `extensions/extensions.dart` — extension methods on `String`, `DateTime`, `Color`, `List`, `int`, etc.
- `helpers/` → `helpers/types/helpers/CLAUDE.md` — date, string, message, contact, misc utilities

## Network Helpers (`network/`) → `network/CLAUDE.md`
- `network_helpers.dart` — HTTP utility functions
- `network_tasks.dart` — async network operations
- `network_error_handler.dart` — classifies and surfaces network errors to UI
- `metadata_helper.dart` — public entry point for URL preview metadata
- `metadata/` — the metadata pipeline (parsers, HTTP client, site parsers, caches) → `network/metadata/CLAUDE.md`

## Backend Helpers (`backend/`) → `backend/CLAUDE.md`
- `settings_helpers.dart` — settings read/write shortcuts — **not** exported by `helpers.dart`, import directly
- `foreground_service_helpers.dart` — Android foreground service start/stop control — **not** exported by `helpers.dart`, import directly
- `startup_tasks.dart` — ordered app initialization task runner — **not** exported by `helpers.dart`, import directly
- `sync/sync_helpers.dart` — sync coordination utilities

## Key Routings
- Message effect names → Apple codes: `helpers/types/constants.dart`
- Date/time formatting: `helpers/types/helpers/date_helpers.dart`
- Rich text rendering: `helpers/ui/attributed_body_helpers.dart`
- Notification text: `helpers/types/helpers/message_helper.dart` → `getNotificationText()`
