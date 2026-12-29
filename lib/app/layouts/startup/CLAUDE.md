# lib/app/layouts/startup/ — App Boot & Migration Screens

Screens shown during app boot, fatal startup errors, or storage engine migration.

## Files

| File | Purpose |
|------|---------|
| `splash_screen.dart` | Initial loading screen shown while services initialize; transitions to either setup or conversation list |
| `failure_to_start.dart` | Error screen shown if a fatal startup failure occurs (DB init failed, etc.) |
| `database_migration_screen.dart` | Progress & recovery UI for bidirectional storage engine migrations (`ObjectBox ⇄ SQLite (Drift)`) via `StorageMigrationService`, plus "Start Fresh" resync |

## Flow
`SplashScreen` → checks server connection + DB init → routes to `SetupView` (first launch) or `ConversationList` (returning user).
`FailureToStart` → terminal state; shows error message and a "retry" or "reset" action.

## Related
- Server connection setup: `lib/app/layouts/setup/` → `CLAUDE.md` inside
- Backend init sequence: `lib/helpers/backend/startup_tasks.dart`
