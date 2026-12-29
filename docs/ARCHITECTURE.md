# BlueBubbles App — Architecture Overview

## System Layers

```
┌────────────────────────────────────────────────────────────────────┐
│                             UI Layer                               │
│  lib/app/layouts/   lib/app/components/   lib/app/wrappers/        │
│  lib/helpers/platform/ (AppLayout, PlatformCapabilities)           │
│        ↑ reads from                                                │
│  lib/app/state/  (ChatState, MessageState, HandleState,            │
│                   AttachmentState)                                 │
└─────────────────────────────────┬──────────────────────────────────┘
                                  │ updateXxxInternal()
┌─────────────────────────────────▼──────────────────────────────────┐
│                           Service Layer                            │
│  lib/services/ui/       ← UI-facing state & CacheService           │
│  lib/services/backend/  ← business logic, sync, notifications      │
│  lib/services/network/  ← HTTP + WebSocket (native & web adapters) │
│  lib/services/media/    ← MediaStore (files, cache, downloads)     │
│  lib/services/backend_ui_interop/ ← events & method channels       │
└──────────────┬──────────────────────────────────┬──────────────────┘
               │ direct async CRUD/queries        │ heavy orchestration
┌──────────────▼──────────────────┐  ┌────────────▼──────────────────┐
│    Async Drift Repositories     │  │   Execution Layer (TaskRunner)│
│  lib/database/repositories/     │  │  lib/services/execution/      │
│  ChatRepo, MessageRepo,         │  │  Native: GlobalIsolate /      │
│  AttachmentRepo, HandleRepo,    │  │    IncrementalSyncIsolate /   │
│  ContactRepo, CustomGroupRepo,  │  │    Isolate.run                │
│  ThemeRepo, FcmRepo, StatsRepo  │  │  Web: inline + yieldIfNeeded  │
└──────────────┬──────────────────┘  └────────────┬──────────────────┘
               │                                  │ (attaches via SendPort
               │                                  │  to DriftIsolate on native)
┌──────────────▼──────────────────────────────────▼──────────────────┐
│                     Unified Persistence Layer                      │
│  lib/database/entities/  Plain Dart domain entities (no ORM)       │
│  lib/database/drift/     AppDatabase (11 tables, 17 indexes, FTS5) │
│    ├─ Native: SQLite WAL (busy_timeout=5000) in DriftIsolate       │
│    └─ Web:    sqlite3.wasm + drift_worker.js (OPFS / IndexedDB)    │
│  lib/database/global/    Platform-agnostic DTOs (settings, etc.)   │
└────────────────────────────────────────────────────────────────────┘
```

---

## Hybrid Execution Model (Drift Repositories + `TaskRunner`)

Database I/O and heavy Dart-side orchestration are separated into two paths so the UI stays at 60 fps on native platforms while remaining 100% compatible with Flutter Web (where `dart:isolate` does not exist):

### 1. Direct Async Drift Repositories

Drift executes SQLite queries asynchronously off the UI thread on every platform:
- **Native (Android, Desktop):** `AppDatabase.open()` spawns a persistent `DriftIsolate` backed by SQLite in WAL mode (`busy_timeout = 5000`). Queries from the main isolate never block rendering.
- **Web:** `WasmDatabase.open()` runs `sqlite3.wasm` inside a dedicated Web Worker (`web/drift_worker.js`) backed by OPFS or IndexedDB.

Services call async repositories (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`, `ThemeRepo`, `FcmRepo`, `StatsRepo`) directly and receive plain Dart domain entities from `lib/database/entities/` — no ID-only isolate roundtrip or ORM hydration proxy is needed.

### 2. `TaskRunner` & Background Isolates for Heavy Orchestration

Heavy multi-step Dart workloads (sync pipelines, contact matching, image/EXIF processing, storage analysis, and background-resilient Android sends) use `TaskRunner` (`lib/services/execution/task_runner.dart`, shorthand `TaskRunnerSvc`):
- **`NativeTaskRunner`** (`task_runner_native.dart`): dispatches heavy pipelines to `GlobalIsolate` / `IncrementalSyncIsolate` via `runHeavy()`, runs stateless CPU work in `Isolate.run()` via `compute()`, and holds the `DriftIsolate` `SendPort` (`driftIsolateConnectPort`) so spawned isolates attach directly to the main isolate's `AppDatabase` (`AppDatabase.attach()`) instead of opening competing SQLite pools.
- **`WebTaskRunner`** (`task_runner_web.dart`): zero `dart:isolate` imports; runs heavy pipelines inline on the browser event loop (while SQLite I/O stays offloaded in Drift's WASM Web Worker) and calls `yieldIfNeeded()` (`Future.delayed(Duration.zero)`) between chunks so frame rendering stays responsive.

### GlobalIsolate & IncrementalSyncIsolate

- **`GlobalIsolate`** (`lib/services/isolates/global_isolate.dart` → `global_isolate_native.dart` / `global_isolate_web.dart`): persistent background isolate on native (auto-killed after 5 minutes of idle, restarted on demand) with UUID-keyed request/response over `SendPort`/`ReceivePort`. On Web, `send()` executes actions inline against `IsolateActons.actions` and `broadcast()` is a no-op.
- **`IncrementalSyncIsolate`** (`lib/services/isolates/incremental_sync_isolate.dart`): lighter sync-only subclass (`idleTimeout: Duration.zero`) that terminates immediately after completing incremental sync on native.

### The `isIsolate` Flag

`lib/env.dart` (`env_native.dart` / `env_web.dart`) exposes `isIsolate`:
- On native: `isIsolateOverride || (Isolate.current.debugName != null && Isolate.current.debugName != 'main')`
- On Web: always `false`

Interface methods check `isIsolate` before dispatching to `GlobalIsolate.send()` so isolate code calls the action directly instead of spawning sub-isolates or risking deadlocks.

---

## State Management

### GetIt vs GetX

Two dependency injection systems are used deliberately for different purposes:

| System | Used for |
|--------|---------|
| **GetIt** | Singleton services, `AppDatabase`, Drift repositories, `MediaStore`, and `TaskRunner` |
| **GetX** | Reactive observable variables — `Rx*` types that drive `Obx()` widget rebuilds |

Services and repositories are registered with GetIt (`GetIt.I.registerSingleton<T>()` / `registerSingletonAsync<T>()`). Shorthand getters live in `lib/services/services.dart` (e.g., `ChatsSvc`, `SettingsSvc`) and `lib/database/repositories/repositories.dart` (e.g., `ChatRepo`, `MessageRepo`, `TaskRunnerSvc`). GetX is never used for service location.

### Reactive State Wrappers (`lib/app/state/`)

`ChatState`, `MessageState`, `HandleState`, and `AttachmentState` are thin reactive wrappers mirroring the plain Dart entities in `lib/database/entities/` as individually observable `Rx*` fields.

**Why they exist:** Domain entities in `lib/database/entities/` are pure immutable-style/plain Dart DTOs with zero GetX observables. Wrapping displayable fields in `lib/app/state/` keeps entities platform-agnostic and serializable while allowing `Obx()` widgets to rebuild only the exact sub-tree that depends on a changed field (e.g., an unread badge updating without re-rendering the avatar or title).

**Update discipline:** Only `*Internal` methods (e.g., `updateIsPinnedInternal()`) modify a state object's observables. These are called exclusively by service-layer code after a confirmed repository write. UI widgets never mutate state observables directly.

### Update Flows

**Incoming message from server:**
```
IncomingMessageHandler (internal FIFO queue, configurable concurrency)
  → MessageRepo / ChatRepo (async Drift transaction)
  → ChatsService / MessagesService
  → ChatState.updateXxxInternal() / MessageState.updateXxxInternal()
  → Obx() widget rebuilds only affected sub-trees
```

**User action (e.g., mark as read):**
```
UI widget → ChatsService.setChatHasUnread()
  → ChatRepo.setHasUnread() (async Drift write)
  → ChatState.updateHasUnreadInternal()
  → Obx() widget rebuilds badge
```

---

## UI Architecture

### Skin System

The app supports three visual skins: iOS (Cupertino), Material, and Samsung. Every screen that differs between skins uses `ThemeSwitcher` to branch to the correct implementation:
```dart
ThemeSwitcher(
  iOSSkin:      CupertinoMyWidget(parentController: controller),
  materialSkin: MaterialMyWidget(parentController: controller),
  samsungSkin:  SamsungMyWidget(parentController: controller),
)
```
All three variants share the same controller. Skin-specific logic never leaks into shared code.

### Widget Base Classes

`lib/app/wrappers/stateful_boilerplate.dart` provides:

| Base | Use when |
|------|---------|
| `CustomStateful<T>` + `CustomState<T, R, S>` | Widget shares or owns a `StatefulController` (`T extends StatefulController`) |
| Plain `StatelessWidget` | No mutable state |

`CustomState` manages the paired `GetxController`'s lifecycle: it registers an `updateWidget` callback in `initState()` and deletes the controller (`Get.delete<S>(tag: _tag)`) in `dispose()` unless `forceDelete` was set to `false` (see `frontend.md`).

---

## Platform Abstraction

Platform differences across Android, Desktop (Windows, Linux), and Web are isolated behind four explicit abstractions rather than scattered `kIsWeb` / `kIsDesktop` / `Platform.is*` conditionals:

### 1. Orthogonal Capability Matrix (`PlatformCapabilities`)

Defined in `lib/helpers/platform/platform_capabilities.dart` and accessed globally via `Capabilities` (overridable in tests with `setCapabilitiesForTesting()`):
- Separates OS identity (`isWeb`, `isDesktopOs`, `isMobileOs`, `isAndroid`, `isWindows`, `isLinux`) from concrete capabilities: desktop chrome (`hasWindowControls`, `hasSystemTray`, `hasDesktopAcrylic`, `hasLaunchAtStartup`), storage/media (`hasLocalFileSystem`, `hasDownloadFolder`, `hasNativeMediaKit`, `hasFfmpeg`), execution/networking (`hasBackgroundIsolates`, `hasCustomCertificates`, `hasLocalNetworkScan`), OS integrations (`hasNativeContacts`, `hasFcmPush`, `hasLocalNotifications`, `hasWebNotifications`, `hasNativeShare`, `hasDragAndDrop`, `hasClipboardImages`, `hasBiometricLock`, `hasSmsAndMobilePermissions`, `hasNativeCameraScanner`), and UX interaction model (`prefersDesktopInteractions`).

### 2. Responsive Form-Factor Helper (`AppLayout`)

Defined in `lib/helpers/platform/app_layout.dart`:
- Breakpoints: `compactBreakpoint = 600` (single-pane vs. split-pane) and `wideBreakpoint = 900` (spacious desktop/large-tablet).
- `AppLayout.usesDesktopUi(context)` returns `true` on native Desktop OSes and on wide Web viewports (`>= 600px`), and `false` on mobile OSes and narrow mobile Web viewports (e.g., portrait mobile browsers).

### 3. Cross-Platform Media & Asset Storage (`MediaStore`)

Defined in `lib/services/media/media_store.dart` (shorthand `MediaStoreSvc`, backed by `media_store_native.dart` / `media_store_web.dart`):
- Resolves attachments to typed `AttachmentSource` / Flutter `ImageProvider` (`FileImage`, `MemoryImage`, or authenticated `NetworkImage` stream on Web).
- Stores small cached binary assets (avatars, URL previews, stickers, fonts) under the app documents directory on native and in the browser Cache API (with bounded in-memory LRU fallback) on Web.
- Handles file downloads to the native Downloads folder / Android MediaStore or browser download trigger on Web.
- Paired with `MediaPlayerAdapter` (`media_player_adapter_native.dart` / `media_player_adapter_web.dart`) for media playback.

### 4. Unified Persistence & Conditional Platform Adapters

- **Database:** Unified Drift (`AppDatabase`) on all platforms — native SQLite WAL (`bluebubbles.sqlite`) and Web `sqlite3.wasm` + `drift_worker.js` (see `docs/WEB_DEPLOYMENT.md`). Legacy ObjectBox code is strictly isolated under `lib/database/migration/objectbox/` and `lib/database/io/` for one-time native upgrade migration only.
- **Native/Web shims:** Platform-only OS hooks (HTTP overrides, custom certificates, WebSocket transport, LAN scanner, window effects, FFmpeg, log export, `TaskRunner`, `GlobalIsolate`) use Dart conditional imports (`if (dart.library.js_interop)`).

---

## Service Startup Order

`lib/helpers/backend/startup_tasks.dart` registers services in dependency order via `GetIt.registerSingletonAsync()` / `registerSingleton()`. There are four entry points — main app plus three native isolate/background contexts.

### Main app (`StartupTasks.initStartupServices()` → `completeStartupAfterMigration()`)

1. **Core services (`_initCoreServices`)**: `FilesystemService` → `MediaStore` (`createPlatformMediaStore()`) → `SharedPreferencesService` → `SettingsService` → `BaseLogger` (sequential, each awaited before the next starts).
2. **First-launch ObjectBox → Drift migration check (native, non-bubble only)**:
   - Calls `ObjectBoxToDriftMigrator.needsMigration()` *before* `Database.init()` (which would otherwise create an empty `bluebubbles.sqlite`).
   - If a legacy `objectbox/data.mdb` exists and migration is not marked complete, sets `StartupTasks.pendingDatabaseMigration = true` and returns early so `lib/main.dart` presents `DatabaseMigrationScreen`.
   - The user chooses either **Migrate My Data** (streaming ObjectBox → `bluebubbles.sqlite.tmp`, row-count verification, atomic rename, archiving `objectbox/` → `objectbox.bak`) or **Start Fresh** (archiving `objectbox/` → `objectbox.bak`, keeping server connection & settings, setting `startFreshResyncOnly = true` to enter `SetupView(resyncOnly: true)`).
   - Once resolved, `main.dart` calls `StartupTasks.completeStartupAfterMigration()`.
3. **Interop pre-registration**: `LifecycleService`, `NotificationsService`, `MethodChannelService` pre-registered asynchronously (gated on `startupInteropReady`).
4. **Unified Drift database**: `Database.init()` opens `AppDatabase` (native WAL `DriftIsolate` or Web WASM worker), registers all 9 repositories + `TaskRunnerSvc`, seeds preset themes, marks `driftMigrationComplete`, and completes `startupInteropReady`.
5. **Isolate & network wiring**: `GlobalIsolate` and `IncrementalSyncIsolate` registered with GetIt (`NetworkTasks` + `PrefsInterface` listeners attached); FCM data loaded from Drift (`FcmRepo`) into settings.
6. `HttpService` initialized; await `LifecycleService`; `IncomingMessageHandler` registered; await `MethodChannelService`.
7. `CloudMessagingService` registered; `ContactServiceV2` registered asynchronously; `IntentsService`, `SyncService`, `ThemesService`, `AppUpdateService`, and `CacheService` registered.
8. In parallel: `ThemeSvc.init()`, `IntentsSvc.init()`, await `ContactServiceV2`.
9. `NavigatorService`, `HandleService`, `ChatsService`, `TypingIndicatorService`, `NameAndPhotoSharingService`, lazy `GenmojiLibraryService` / `StickerLibraryService`, and `SocketService` registered; await `NotificationsService`.
10. `EventDispatcher`, `SubscriptionService`, `OpenPigeon` (Android non-bubble), `CustomGroupsService`, and `OutgoingMessageHandler` registered.
11. If setup is finished, launches background `NetworkTasks.detectLocalhost()` → `SyncSvc.startIncrementalSync()` → `ServerV2Migrations.runOnce()`.

### Isolate / background contexts (Native only)

`initGlobalIsolateServices()`, `initSyncIsolateServices()`, and `initBackgroundIsolate()` run a lighter sequence: `_initCoreServices(headless: true)` → interop pre-registration → `Database.init(driftIsolateConnectPort: ...)` (attaching to the main `DriftIsolate` when spawned from main, or opening WAL directly in the Android `DartWorker` background isolate) → `_initContactHandleChats()` → `HttpService` (plus `IncomingMessageHandler` and `OutgoingMessageHandler` in `initBackgroundIsolate()`). Each isolate has its own independent GetIt container.

If adding a new service, place it at the correct position in `startup_tasks.dart` rather than trusting this list as exhaustive — it summarizes the shape of the sequence, not a guaranteed line-for-line order.

---

## Sync System

`lib/services/backend/sync/` (`sync/CLAUDE.md`) coordinates bringing the local Drift DB up to date with the server: `SyncService` is the single entry point and picks between a `FullSyncManager` (bulk fetch on first setup, Start Fresh resync, or full resync) and `IncrementalSyncManager` (resumable delta sync since the last run), plus dedicated `ChatSyncManager` and `HandleSyncManager` for narrower syncs. All managers share a `SyncStatus` lifecycle (`IDLE → IN_PROGRESS → COMPLETED_SUCCESS`/`COMPLETED_ERROR`, with a `STOPPING` state for user cancellation) exposed as `Rx` fields for UI progress display. Incremental sync runs inside `IncrementalSyncIsolate` on native platforms and cooperatively inline via `TaskRunnerSvc` on Web.

---

## Event Bus

`lib/services/backend_ui_interop/event_dispatcher.dart` is a broadcast `StreamController<Tuple2<String, dynamic>>`. Backend services emit named events; UI widgets subscribe in `initState()` and cancel in `dispose()`. This decouples the backend from the UI without needing shared observable state for one-off cross-cutting events (e.g., "chat-updated"). Use sparingly, only when absolutely necessary.

---

## Memory & Cache Purging

Android's low memory killer evicts cached (backgrounded) processes largest-first, and most of what this app holds
while backgrounded is rebuildable: Flutter's decoded-image cache, inline video decoders, GPU textures. The
`CacheService` (`lib/services/ui/cache/`, shorthand `CacheSvc`) is a registry of `ClearableCache` implementations
with per-level purge policies:

- `LifecycleService.close()` calls `CacheSvc.onAppBackgrounded()` on mobile when the app is paused or detached
  (`light` level by default: images trimmed to 25%, engine caches purged).
- `LifecycleService.didHaveMemoryPressure()` calls `CacheSvc.onMemoryPressure()` (`moderate` by default), unless
  the signal is the echo of an engine purge the service requested itself.
- Both levels and a per-cache opt-out are persisted settings, editable from Developer Tools → Cache Tuning, so the
  right amount of purging is found on real devices rather than guessed.
- Anything can call `CacheSvc.clear(id)`, `trim(id, bytes)`, `clearMany(ids)` or `purge(level)` on demand.

The `engine` cache crosses to Kotlin (`trim-memory` → `TrimMemoryHandler.kt`), which does what
`FlutterActivityAndFragmentDelegate` does on an OS trim callback and logs process PSS before/after to `native.log`.
See `lib/services/ui/cache/CLAUDE.md` for the cache list, levels, and how to add one.
