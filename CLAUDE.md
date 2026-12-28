# BlueBubbles App
iMessage client for Android, Desktop (Windows, Linux), and Web — unified via Flutter/Dart and Drift (SQLite).
iOS and macOS clients are not supported and never will be — do not design for them. (The server component runs on macOS only.)

## Code → `lib/CLAUDE.md`
## Android native → `android/CLAUDE.md`
## iOS native → `ios/CLAUDE.md`
## macOS native → `macos/CLAUDE.md`
## Windows native → `windows/CLAUDE.md`
## Linux native → `linux/CLAUDE.md`
## Dev scripts → `scripts/CLAUDE.md`
## Claude workflow → `.claude/CLAUDE.md`
## Architecture → `docs/ARCHITECTURE.md`
## Design decisions → `docs/DECISIONS.md`
## Data models → `docs/models.md`
## Web deployment → `docs/WEB_DEPLOYMENT.md`

## Key Conventions
- State: GetIt for services (`GetIt.I<T>()`), GetX `Rx*` for reactive UI state only
- Line width: 120 chars (`analysis_options.yaml`)
- Services barrel: `lib/services/services.dart`
- Helpers barrel: `lib/helpers/helpers.dart`
- Data models & persistence:
  - `lib/database/entities/` — plain Dart domain entities (shared across Android, Desktop, Web; re-exported by `lib/database/models.dart`)
  - `lib/database/drift/` — Drift SQLite schema (`AppDatabase`, 11 tables, 17 indexes, `messages_fts` FTS5, native/web connections)
  - `lib/database/repositories/` — async Drift repositories (`ChatRepo`, `MessageRepo`, etc.)
  - `lib/database/global/` — shared DTOs (settings, payloads, message parts)
  - `lib/database/migration/objectbox/` + `lib/database/io/` — legacy read-only ObjectBox migration isolation (do not use in active code)
- Platform gating: use `Capabilities` (`PlatformCapabilities`), `AppLayout`, `MediaStoreSvc`, and `TaskRunnerSvc` rather than raw `kIsWeb` / `kIsDesktop` / `Platform.is*` checks
