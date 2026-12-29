# lib/database/ — Data Persistence

See `docs/models.md` for the consolidated entity/DTO field reference and `.claude/rules/database.md` for coding rules.

## Dual-Engine Persistence Architecture (Drift SQLite + Legacy ObjectBox)

All platforms (Android, Desktop, and Web) share plain Dart domain entities and 9 backend-agnostic async repository contracts (`repositories/interfaces/`), backed by either:
- **Drift (SQLite)** (`DatabaseStorageEngine.drift`): always active on Web and default on fresh native installs.
- **ObjectBox (Legacy)** (`DatabaseStorageEngine.objectbox`): automatically retained on pre-existing native installs (`objectbox/data.mdb` present, migration not completed, no `bluebubbles.sqlite`) until the user opts into upgrading to SQLite (Drift) from Settings → Developer Tools.

| Directory / File | Role |
|------------------|------|
| `storage_engine.dart` | `DatabaseStorageEngine` enum (`drift`, `objectbox`) with persistence key & display name helpers |
| `entities/` | Plain Dart domain entities (`Chat`, `Message`, `Attachment`, `Handle`, `ContactV2`, `CustomGroup`, `ThemeStruct`, `FCMData`) — zero DB or GetX dependencies |
| `extensions/` | Service-dependent runtime extensions on entities (`entity_extensions.dart`), kept outside `entities/` so DTOs stay pure Dart |
| `drift/` | `AppDatabase` (`app_database.dart`, generated `app_database.g.dart`), 11 table definitions (`tables/`), JSON/epoch converters (`converters/`), FTS5 SQL & query sanitizer (`fts/messages_fts.dart`), and native/web connections (`connection/`) |
| `repositories/` | Backend-agnostic repository interfaces (`interfaces/`), Drift SQLite adapters (`drift/`), native-only ObjectBox adapters + conditional web/native registry (`objectbox/`), row/entity mappers (`mappers/`), and GetIt registration (`repositories.dart`) |
| `global/` | Shared platform-agnostic DTOs (`settings.dart`, `message_part.dart`, `attributed_body.dart`, `payload_data.dart`, `server_payload.dart`, `scheduled_message.dart`, `queue_items.dart`, etc.) → `global/CLAUDE.md` |
| `migration/` | Extensible engine-to-engine migration system: `StorageMigrationService` registry, `StorageMigrationBackend` (`Reader`/`Writer`) contract, canonical 11-stage `StorageMigrationPipeline`, `backends/` (`DriftMigrationBackend`, `ObjectBoxMigrationBackend`), isolate runner, and `ObjectBoxToDriftMigrator` facade |
| `io/` | Native ObjectBox `@Entity` definitions used by `repositories/objectbox/` and `migration/objectbox/`, plus non-entity native helpers (`launch_at_startup.dart`, `klipy.dart`) → `io/CLAUDE.md` |
| `html/` | Minimal non-DB web stubs (`launch_at_startup.dart`, `media_kit.dart`, `network_tools.dart`) → `html/CLAUDE.md` |

## Drift Database (`drift/`)

- **`AppDatabase`** (`drift/app_database.dart`, `schemaVersion = 1`):
  - **11 tables**: 8 entity tables (`chats`, `handles`, `messages`, `attachments`, `contacts_v2`, `custom_groups`, `themes`, `fcm_data`) + 3 junction tables (`chat_handles`, `contact_handles`, `custom_group_chats`).
  - **17 secondary indexes**: 11 messaging indexes (`createMessagingIndexesSql` in `fts/messages_fts.dart`) + 6 people/junction indexes (`createPeopleAndJunctionIndexesSql` in `tables/junction_tables.dart`).
  - **FTS5 full-text search + LIKE fallback**: external-content virtual table `messages_fts` (`content='messages'`, `content_rowid='id'`, `tokenize='unicode61'`) indexing `text` and `subject`, synced via `messages_fts_ai`, `messages_fts_ad`, and `messages_fts_au` triggers. `DriftMessageRepository.searchMessages` pushes all filters (`chatId`, `excludeReactions`, `isFromMe`, `handleFk`, `handleId`, `sinceMs`) into SQL and automatically falls back to a parameterized multi-token `LIKE ... ESCAPE '\'` query when FTS5 returns fewer than `limit` rows or receives punctuation-only input.
- **Native connection** (`connection/connection_native.dart`): SQLite file at `<appDocDir>/bluebubbles.sqlite` with PRAGMAs `journal_mode = WAL`, `synchronous = NORMAL`, `foreign_keys = ON`, `temp_store = MEMORY`, `cache_size = -16000`, and `busy_timeout = 5000`. Runs in a persistent `DriftIsolate` so `GlobalIsolate` and `IncrementalSyncIsolate` attach via `SendPort` (`AppDatabase.attach()`); closing via `unregisterDriftRepositories(closeDb: true)` invokes `DriftIsolate.shutdownAll()` to cleanly terminate the isolate and release WAL file handles.
- **Web connection** (`connection/connection_web.dart`): `WasmDatabase.open()` using `web/sqlite3.wasm` and `web/drift_worker.js` (compiled from `connection/drift_worker.dart`), automatically choosing OPFS / IndexedDB with best-effort `navigator.storage.persist()`.

## Repositories (`repositories/`)

- **`interfaces/`**: Pure-Dart `abstract interface class` contracts (`ChatRepository`, `MessageRepository`, `AttachmentRepository`, `HandleRepository`, `ContactRepository`, `CustomGroupRepository`, `ThemeRepository`, `FcmRepository`, `StatsRepository`, `DatabaseTransactionRunner`) with zero Drift or ObjectBox imports.
- **`drift/`**: Concrete `Drift*Repository` and `DriftTransactionRunner` implementations backed by `AppDatabase`.
- **`objectbox/`**: Concrete native-only `ObjectBox*Repository` and `ObjectBoxTransactionRunner` implementations, `objectbox_worker.dart` (`runObxReadOffMain` offloading heavy read/search/stats queries via `Store.runInTransactionAsync` on the UI isolate and running inline on background isolates), plus conditional registry (`objectbox_registry.dart` → `objectbox_registry_native.dart` / `objectbox_registry_web.dart`) so Web builds have zero `objectbox` / `dart:io` imports.

Registered in GetIt by `registerDriftRepositories()` or `registerObjectBoxRepositories()` with shorthand getters exported from `repositories/repositories.dart`:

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

## ObjectBox Isolation

Only `repositories/objectbox/` (native files) and `migration/backends/objectbox_migration_backend_io.dart` may import `lib/database/io/` entity files or `lib/generated/objectbox.g.dart`. Do not import `lib/database/io/` from active services or UI code — always import domain models from `lib/database/models.dart`.

## Initialization

`database.dart` owns the active database lifecycle (`Database.activeEngine`):
- `Database.init()` resolves the storage engine (Web/testOverride → Drift; `engineOverride`; `driftIsolateConnectPort` → Drift; persisted `PrefsSvc.database.getStorageEngine()`; or auto-detects legacy `objectbox/data.mdb` vs fresh Drift install), opens/attaches the chosen backend, registers its repositories in GetIt, clears unfinished setup messaging data on main, and seeds preset themes (`Database.seedThemes()`, tracked by `Database.themesVersion`).
- `Database.switchStorageEngine(targetEngine)` (and alias `switchToDriftAfterMigration()`) drains/stops background isolates, closes the active store and unregisters its repositories, persists `targetEngine`, and initializes the target backend.
- `Database.resetMessagingData()` wipes messaging data on the active engine while preserving themes and FCM data; `Database.reset()` wipes everything.
