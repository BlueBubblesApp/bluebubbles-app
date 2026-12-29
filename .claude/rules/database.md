---
paths:
  - "lib/database/**"
  - "lib/services/backend/actions/**"
---

# Database Rules — Dual-Engine Persistence (Drift SQLite + Legacy ObjectBox)

All platforms (Android, Desktop, and Web) share plain Dart domain entities (`lib/database/entities/`) and 9 backend-agnostic async repository contracts (`lib/database/repositories/interfaces/`), backed by:
- **Drift (SQLite)** (`DatabaseStorageEngine.drift`): always active on Web and default on fresh native installs.
- **ObjectBox (Legacy)** (`DatabaseStorageEngine.objectbox`): automatically retained on pre-existing native installs until the user opts into switching engines from Settings → Developer Tools (`StorageMigrationService`).

## Layering & Imports

- **Domain entities** live in `lib/database/entities/` as plain Dart classes with no DB annotations and no GetX `Rx*` fields.
- Always import entities and shared DTOs through `lib/database/models.dart` (or `lib/database/entities/entities.dart`).
- **Never** import legacy ObjectBox entities from `lib/database/io/` or `lib/generated/objectbox.g.dart` in active app, service, or Drift repository code. Those are strictly isolated behind `lib/database/repositories/objectbox/` and `lib/database/migration/backends/objectbox_migration_backend_io.dart` (and `migration/objectbox/objectbox_reader_io.dart`).
- **Never** reference `AppDb` (`AppDatabase`) or ObjectBox `Store` outside `lib/database/`. Use the 9 repository getters (`ChatRepo`, `MessageRepo`, etc.) and `Database.runInTransaction(...)`.
- **Do not** guard DB calls with `if (kIsWeb) return;` — Drift runs identically on Android, Desktop, and Web.

## Schema & Tables (`lib/database/drift/`)

`AppDatabase` (`lib/database/drift/app_database.dart`) defines **11 tables**, **17 secondary indexes**, and the **`messages_fts`** FTS5 virtual table:

- **8 entity tables**: `chats`, `handles`, `messages`, `attachments`, `contacts_v2`, `custom_groups`, `themes`, `fcm_data`
- **3 junction tables**: `chat_handles` (ordered via `sort_order`), `contact_handles`, `custom_group_chats`
- **17 secondary indexes**: 11 messaging indexes (`createMessagingIndexesSql` in `drift/fts/messages_fts.dart`) + 6 people/junction indexes (`createPeopleAndJunctionIndexesSql` in `drift/tables/junction_tables.dart`)
- **FTS5**: `messages_fts` external-content virtual table (`content='messages'`, `content_rowid='id'`, `tokenize='unicode61'`) over `messages(text, subject)` kept in sync by `messages_fts_ai`, `messages_fts_ad`, and `messages_fts_au` triggers.

Table conventions:
- Store `DateTime` columns as nullable `IntColumn` epoch milliseconds; convert via `epochMillisToDateTime` / `dateTimeToEpochMillis` in `lib/database/drift/converters/json_converters.dart`.
- Store structured lists/maps (e.g., `attributed_body_json`, `metadata_json`, `phone_numbers_json`) as nullable JSON `TextColumn`s using the defensive codecs in `json_converters.dart`.
- Enforce referential integrity with `ON DELETE CASCADE` / `ON DELETE SET NULL` foreign keys (`PRAGMA foreign_keys = ON;` is always set in `beforeOpen`).

After editing any table definition or `app_database.dart`:
```bash
dart run build_runner build --delete-conflicting-outputs
```
Never edit `lib/database/drift/app_database.g.dart` directly.

## Connections & PRAGMAs

- **Native** (`drift/connection/connection_native.dart`): opens `<appDocDir>/bluebubbles.sqlite` inside a persistent `DriftIsolate` with:
  - `PRAGMA journal_mode = WAL;`
  - `PRAGMA synchronous = NORMAL;`
  - `PRAGMA foreign_keys = ON;`
  - `PRAGMA temp_store = MEMORY;`
  - `PRAGMA cache_size = -16000;`
  - `PRAGMA busy_timeout = 5000;`
  Background isolates (`GlobalIsolate`, `IncrementalSyncIsolate`) attach to the same `DriftIsolate` via `Database.init(driftIsolateConnectPort: port)` instead of opening a second pool.
- **Web** (`drift/connection/connection_web.dart`): opens `'bluebubbles'` via `WasmDatabase.open()` using `web/sqlite3.wasm` and `web/drift_worker.js` (OPFS / IndexedDB with best-effort `navigator.storage.persist()`).
- **Tests**: use `AppDatabase.inMemory()` (`NativeDatabase.memory` with `PRAGMA foreign_keys = ON;`) and pass it to `Database.init(testOverride: db)` or directly into repositories.

## Repositories (`lib/database/repositories/`)

All data access goes through the 9 async repositories registered in GetIt (`repositories/repositories.dart`):

| Shorthand | Class | Scope |
|-----------|-------|-------|
| `ChatRepo` | `ChatRepository` | Chats, chat-handle links, pin ordering, latest message updates |
| `MessageRepo` | `MessageRepository` | Messages, timelines, reactions/threads, FTS5 search, bookmarks, Send Later |
| `AttachmentRepo` | `AttachmentRepository` | Attachments, GUID lookups, message-attachment links |
| `HandleRepo` | `HandleRepository` | Handles, address/service deduplication, ROWID lookups |
| `ContactRepo` | `ContactRepository` | `ContactV2` CRUD and contact-handle N:M links |
| `CustomGroupRepo` | `CustomGroupRepository` | Custom chat filter groups and group-chat links |
| `ThemeRepo` | `ThemeRepository` | `ThemeStruct` persistence and preset seeding |
| `FcmRepo` | `FcmRepository` | Firebase/FCM configuration storage |
| `StatsRepo` | `StatsRepository` | Aggregate SQL queries for chat stats and storage analysis |

Repository rules:
- Return plain Dart domain entities from `lib/database/entities/` (mapped via `repositories/mappers/messaging_mappers.dart` and `people_config_mappers.dart`), never leak generated Drift `*Row` / `*Companion` types into services or UI.
- Wrap multi-step writes and bulk upserts in `db.transaction(() async { ... })` and use Drift `batch((b) { ... })` for bulk inserts/updates.
- Always pass user search input through `sanitizeFts5Query()` (`drift/fts/messages_fts.dart`) before querying `messages_fts` so FTS5 operators (`AND`, `OR`, `NOT`, `NEAR`, `:`, quotes) can never throw syntax errors.
- For massive bulk imports (such as migration), call `db.dropFtsTriggers()` before inserting and `db.recreateFtsTriggersAndRebuild()` once finished.
- Keep `app_database.dart` / repositories free of GetX and UI imports.

## Domain Entities & Hydration (`lib/database/entities/`)

- Entities are pure Dart classes with explicit foreign-key IDs and optional hydrated relation fields (e.g., `Message.chatId` + `Message.chat`, `Message.handleFk` + `Message.handle`, `Chat.handles`, `Message.attachments`).
- Do **not** add `Rx*` fields or DB annotations to entities. Reactive UI state belongs exclusively in `lib/app/state/`.
- Every entity implements `fromMap`, `toMap`, and `copyWith`. Service-dependent runtime helpers belong in `lib/database/extensions/entity_extensions.dart`, not on the entity class.

## Schema Migrations & Pluggable Storage Migration

- **Drift schema changes**: bump `AppDatabase.schemaVersion`, add an `onUpgrade` step in `MigrationStrategy` (`drift/app_database.dart`), and regenerate `app_database.g.dart`.
- **Dual-engine repository parity**: when adding a new repository method to `lib/database/repositories/interfaces/`, implement it in **both** `repositories/drift/` and `repositories/objectbox/` (unless explicitly Drift-only) and cover it in `test/database/dual_adapter_contract_test.dart`.
- **Bidirectional engine migration**: handled by `StorageMigrationService` (`lib/database/migration/storage_migration_service.dart`) and the 11-stage streaming `StorageMigrationPipeline` (`ObjectBox ⇄ Drift`), run on a background isolate on native and accessible from Settings → Developer Tools (`DatabaseMigrationScreen`). Never add new fields to frozen `lib/database/io/` entities.
