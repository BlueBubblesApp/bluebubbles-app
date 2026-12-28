# Database Rules — Drift (SQLite)

All platforms (Android, Desktop, and Web) persist to a unified Drift SQLite database (`AppDatabase`).

## Layering & Imports

- **Domain entities** live in `lib/database/entities/` as plain Dart classes with no DB annotations and no GetX `Rx*` fields.
- Always import entities and shared DTOs through `lib/database/models.dart` (or `lib/database/entities/entities.dart`).
- **Never** import legacy ObjectBox entities from `lib/database/io/` or `lib/generated/objectbox.g.dart` in active app, service, or repository code. Those are isolated strictly for first-launch migration inside `lib/database/migration/objectbox/objectbox_reader_io.dart`.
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

## Schema Migrations & Legacy ObjectBox Migration

- **Drift schema changes**: bump `AppDatabase.schemaVersion`, add an `onUpgrade` step in `MigrationStrategy` (`drift/app_database.dart`), and regenerate `app_database.g.dart`.
- **Legacy ObjectBox migration**: handled once on first native launch by `ObjectBoxToDriftMigrator` (`lib/database/migration/objectbox_to_drift_migrator.dart`) and `objectbox_reader_io.dart`, which streams `objectbox/data.mdb` into `bluebubbles.sqlite.tmp`, verifies row counts, atomically renames to `bluebubbles.sqlite`, and archives `objectbox/` → `objectbox.bak`. Never add new entities or fields to `lib/database/io/`.
