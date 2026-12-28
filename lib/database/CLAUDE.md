# lib/database/ — Data Persistence

See `docs/models.md` for the consolidated entity/DTO field reference and `.claude/rules/database.md` for coding rules.

## Unified Persistence Architecture (Drift / SQLite)

All platforms (Android, Desktop, and Web) share a single SQLite persistence stack powered by Drift (`AppDatabase`) and plain Dart domain entities:

| Directory | Role |
|-----------|------|
| `entities/` | Plain Dart domain entities (`Chat`, `Message`, `Attachment`, `Handle`, `ContactV2`, `CustomGroup`, `ThemeStruct`, `FCMData`) — zero DB or GetX dependencies |
| `extensions/` | Service-dependent runtime extensions on entities (`entity_extensions.dart`), kept outside `entities/` so DTOs stay pure Dart |
| `drift/` | `AppDatabase` (`app_database.dart`, generated `app_database.g.dart`), 11 table definitions (`tables/`), JSON/epoch converters (`converters/`), FTS5 SQL & query sanitizer (`fts/messages_fts.dart`), and native/web connections (`connection/`) |
| `repositories/` | Backend-agnostic repository interfaces (`interfaces/`), Drift SQLite adapters (`drift/`), row/entity mappers (`mappers/`), and GetIt registration (`repositories.dart`) |
| `global/` | Shared platform-agnostic DTOs (`settings.dart`, `message_part.dart`, `attributed_body.dart`, `payload_data.dart`, `server_payload.dart`, `scheduled_message.dart`, `queue_items.dart`, etc.) → `global/CLAUDE.md` |
| `migration/` | One-time first-launch ObjectBox → Drift migrator (`objectbox_to_drift_migrator.dart`, `migration_progress.dart`, and isolated `objectbox/` reader) |
| `io/` | **Legacy read-only** ObjectBox `@Entity` definitions retained solely for reading pre-existing `objectbox/data.mdb` stores during migration, plus non-entity native helpers (`launch_at_startup.dart`, `klipy.dart`) → `io/CLAUDE.md` |
| `html/` | Minimal non-DB web stubs (`launch_at_startup.dart`, `media_kit.dart`, `network_tools.dart`) → `html/CLAUDE.md` |

## Drift Database (`drift/`)

- **`AppDatabase`** (`drift/app_database.dart`, `schemaVersion = 1`):
  - **11 tables**: 8 entity tables (`chats`, `handles`, `messages`, `attachments`, `contacts_v2`, `custom_groups`, `themes`, `fcm_data`) + 3 junction tables (`chat_handles`, `contact_handles`, `custom_group_chats`).
  - **17 secondary indexes**: 11 messaging indexes (`createMessagingIndexesSql` in `fts/messages_fts.dart`) + 6 people/junction indexes (`createPeopleAndJunctionIndexesSql` in `tables/junction_tables.dart`).
  - **FTS5 full-text search**: external-content virtual table `messages_fts` (`content='messages'`, `content_rowid='id'`, `tokenize='unicode61'`) indexing `text` and `subject`, synced via `messages_fts_ai`, `messages_fts_ad`, and `messages_fts_au` triggers. Use `sanitizeFts5Query()` before querying and `dropFtsTriggers()` / `recreateFtsTriggersAndRebuild()` for massive bulk imports.
- **Native connection** (`connection/connection_native.dart`): SQLite file at `<appDocDir>/bluebubbles.sqlite` with PRAGMAs `journal_mode = WAL`, `synchronous = NORMAL`, `foreign_keys = ON`, `temp_store = MEMORY`, `cache_size = -16000`, and `busy_timeout = 5000`. Runs in a persistent `DriftIsolate` so `GlobalIsolate` and `IncrementalSyncIsolate` attach via `SendPort` (`AppDatabase.attach()`).
- **Web connection** (`connection/connection_web.dart`): `WasmDatabase.open()` using `web/sqlite3.wasm` and `web/drift_worker.js` (compiled from `connection/drift_worker.dart`), automatically choosing OPFS / IndexedDB with best-effort `navigator.storage.persist()`.

## Repositories (`repositories/`)

- **`interfaces/`**: Pure-Dart `abstract interface class` contracts (`ChatRepository`, `MessageRepository`, `AttachmentRepository`, `HandleRepository`, `ContactRepository`, `CustomGroupRepository`, `ThemeRepository`, `FcmRepository`, `StatsRepository`, `DatabaseTransactionRunner`) with zero Drift or SQLite imports.
- **`drift/`**: Concrete `Drift*Repository` and `DriftTransactionRunner` implementations backed by `AppDatabase`.

Registered in GetIt by `registerDriftRepositories()` with shorthand getters exported from `repositories/repositories.dart`:

- `AppDb` (`AppDatabase` — internal to `lib/database/` only; never reference outside `lib/database/`)
- `ChatRepo` (`ChatRepository`)
- `MessageRepo` (`MessageRepository`)
- `AttachmentRepo` (`AttachmentRepository`)
- `HandleRepo` (`HandleRepository`)
- `ContactRepo` (`ContactRepository`)
- `CustomGroupRepo` (`CustomGroupRepository`)
- `ThemeRepo` (`ThemeRepository`)
- `FcmRepo` (`FcmRepository`)
- `StatsRepo` (`StatsRepository`)
- `TaskRunnerSvc` (`TaskRunner`)

Use `Database.runInTransaction(() async { ... })` for multi-repository atomic transactions outside `lib/database/`.

## Code Generation

`drift/app_database.g.dart` is auto-generated from `@DriftDatabase` and `Table` definitions.
After editing tables or `app_database.dart`:
```bash
dart run build_runner build --delete-conflicting-outputs
```
Never edit `drift/app_database.g.dart` by hand.

## Legacy ObjectBox Migration Isolation

`migration/objectbox/objectbox_reader_io.dart` is the **only** production code allowed to import `lib/database/io/` entity files or `lib/generated/objectbox.g.dart`. Do not import `lib/database/io/` from active services, repositories, or UI code — always import domain models from `lib/database/models.dart`.

## Initialization

`database.dart` owns the `AppDatabase` lifecycle:
- `Database.init()` opens (main isolate) or attaches (`driftIsolateConnectPort` in worker isolates) `AppDatabase`, calls `registerDriftRepositories()`, clears unfinished setup messaging data on main, and seeds preset themes (`Database.seedThemes()`, tracked by `Database.themesVersion`).
- `Database.resetMessagingData()` wipes messaging tables while preserving themes and FCM data; `Database.reset()` wipes all 11 tables.
