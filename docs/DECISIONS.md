# Architectural Decisions — BlueBubbles App

Each entry documents a significant design choice: what was decided, why, and what the consequences are. See `docs/ARCHITECTURE.md` for how these decisions fit together.

---

## ADR-001: Heavy Processing Runs in a Persistent Background Isolate

**Decision:** All database writes and reads that aren't trivially fast run inside `GlobalIsolate`, a dedicated Dart isolate that is spawned once at app startup and kept alive.

**Context:** ObjectBox operations — especially bulk inserts during sync, message hydration, and contact lookups — can take tens to hundreds of milliseconds. Running them on the main thread stalls the Flutter rendering pipeline and causes dropped frames.

**Rationale:**
- A persistent isolate avoids the cold-start cost of spawning a new isolate per task (isolate spawn overhead is non-trivial).
- The isolate registers its own copies of the services it needs (`ContactServiceV2`, `ChatsService`, `HttpService`) so it can operate independently without calling back to the main thread for dependencies.
- The 5-minute idle timeout auto-kills the isolate when not in use, recovering memory on mobile.

**Consequences:**
- All database-heavy paths must go through the Interface layer, not call Actions directly from UI code.
- Services registered inside the isolate are separate instances from those on the main thread — do not assume shared mutable state between the two.
- A second lighter isolate (`IncrementalSyncIsolate`) exists for sync-only work; it terminates immediately after completing (`idleTimeout: Duration.zero`) to avoid holding resources between syncs.

**Key files:** `lib/services/isolates/global_isolate.dart`, `lib/helpers/backend/startup_tasks.dart`

---

## ADR-002: (Superseded) Actions Return IDs; Interfaces Hydrate

**Status:** Superseded by [ADR-014](#adr-014-unified-persistence-on-drift-sqlite-wal-on-native-sqlite3wasm-opfsindexeddb-on-web-with-plain-dart-domain-entities) and [ADR-015](#adr-015-hybrid-execution-model--direct-async-drift-repositories--taskrunner-for-heavy-dart-orchestration).

With the migration off ObjectBox to Drift and plain Dart domain entities (`lib/database/entities/`), entities no longer carry ORM-managed lazy `ToOne`/`ToMany` proxies tied to a native store context. Standard CRUD and queries run directly through async Drift repositories (`ChatRepo`, `MessageRepo`, etc.) — off the UI thread via `DriftIsolate` (native) or `drift_worker.js` (Web) — and return hydrated domain entities directly. Legacy actions that remain for heavy native orchestration via `TaskRunner` no longer require an ObjectBox `get(id)` hydration roundtrip. Kept below for historical context.

**Original decision:** Action methods (inside the isolate) return only primitive IDs. Interface methods (on the main thread) convert those IDs back into full model objects via ObjectBox's O(1) `get(id)` lookup.

**Context:** Dart isolates communicate via message passing. Complex objects with circular references, ObjectBox-managed lazy relations, or non-serializable fields cannot be sent across isolate boundaries.

**Rationale:**
- Integers are trivially serializable across isolate ports.
- ObjectBox entity `get(id)` is an O(1) indexed lookup — hydrating one or many objects after the fact is cheap.
- This keeps Action logic pure (just DB operations, returns a plain ID) and Interface logic responsible for producing the final typed result.
- Avoids duplicating serialization/deserialization logic for every model.

**Pattern:**
```dart
// Action (inside isolate)
static Future<int> saveChat(Map<String, dynamic> data) {
  return Database.runInTransaction(TxMode.write, () {
    Database.chats.put(chat);
    return chat.id!; // return only the ID
  });
}

// Interface (main thread)
final id = await GlobalIsolate.send<int>(IsolateRequestType.saveChat, input: data);
final chat = Database.chats.get(id)!; // hydrate
return chat;
```

**Consequences:**
- New action types must return IDs (or `List<int>` for bulk), never full model objects.
- For operations returning multiple pieces of data, use `Map<String, dynamic>` with ID keys (e.g., `{'messageId': 5, 'isNewer': true}`).
- The interface method is always responsible for null-safety after hydration.

**Key files:** `lib/services/backend/actions/`, `lib/services/backend/interfaces/`

---

## ADR-003: Same Code Runs on Main Thread and Inside Isolate via `isIsolate` Flag

**Decision:** Every Interface method checks the `isIsolate` boolean at runtime. If the caller is already inside an isolate, the Interface calls the Action directly. If the caller is on the main thread, it dispatches to `GlobalIsolate`.

**Context:** The purpose of this flag is to prevent an isolate from spawning sub-isolates. Without it, code running inside `GlobalIsolate` that calls an Interface would cause `GlobalIsolate.send()` to be invoked again — spinning up another isolate from within an isolate. This is both wasteful and a potential source of deadlocks.

**Rationale:**
- Any code running inside an isolate can detect its context via `isIsolate` (`Isolate.current.debugName != 'main'`) and short-circuit to a direct Action call.
- The same Interface method is correct in both execution contexts without any code duplication: main thread → route through `GlobalIsolate`; already in an isolate → execute the action directly.
- The flag also eliminates an entire class of dual-maintenance bugs where a "main thread version" and an "isolate version" of the same logic diverge over time.

**Consequences:**
- `isIsolate` must be checked before every `GlobalIsolate.send()` call — never skip it.
- The `isIsolateOverride` flag in `env.dart` allows forcing direct execution in tests without actually spawning an isolate.
- Adding a new interface method requires the routing check, the isolate request type, and the corresponding action implementation.

**Key file:** `lib/env.dart`, every `*_interface.dart` file

---

## ADR-004: GetIt for Services, GetX Only for Observable Variables

**Decision:** `GetIt` is the dependency injection container for all singleton services. `GetX` observables (`Rx*`) are used only for reactive fields inside state classes and service properties that drive `Obx()` widget rebuilds.

**Context:** Both packages were available. Using GetX's `Get.put()`/`Get.find()` for everything is a common Flutter pattern, but it couples service lifetimes to navigation and makes non-UI services harder to manage.

**Rationale:**
- GetIt is navigation-agnostic. Services survive route changes without needing `permanent: true` workarounds.
- GetIt's `registerSingletonAsync` cleanly handles services that need async initialization (database, HTTP client, method channels) with proper dependency ordering.
- GetX's `Rx*` types and `Obx()` are excellent for granular reactive UI updates — this is their strength and that's all they do here.
- Clear separation: if you see `GetIt.I<T>()`, it's a service access. If you see `.obs` or `Obx()`, it's reactive UI state.

**Consequences:**
- Never use `Get.put()` or `Get.find()` for backend/network services.
- Controllers scoped to individual widgets use `Get.put(tag: id)` / `Get.find(tag: id)` — this is acceptable because they are UI-layer objects with a navigational scope.
- Shorthand getters for the most common services live in `lib/services/services.dart` (e.g., `ChatsSvc`, `SettingsSvc`).

**Key file:** `lib/services/services.dart`, `lib/helpers/backend/startup_tasks.dart`

---

## ADR-005: ChatState, MessageState, HandleState, and AttachmentState Decouple DB Entities from UI Reactivity

**Decision:** `ChatState`, `MessageState`, `HandleState`, and `AttachmentState` are thin reactive wrapper classes that mirror the fields of `Chat`, `Message`, `Handle`, and `Attachment` as individually observable `Rx*` variables. The UI reads from state objects, never directly from DB entities.

**Context:** These are ObjectBox entities. They carry lazy-loaded relations and cannot be observed for field-level changes without re-querying. Passing entities directly to `Obx()` widgets would cause the entire widget to rebuild on any field change.

**Rationale:**
- `Obx()` rebuilds only the sub-tree that reads a specific `Rx*` field. If only `isPinned` changes, only the widget reading `chatState.isPinned` rebuilds — not the avatar, title, or subtitle.
- The DB entity lives in the isolate context; the reactive wrapper lives on the main thread. This is a clean boundary.
- Computed convenience fields (`hasError`, `isSending`, `isSent`) can be derived and kept in sync inside the state class without polluting the DB entity.

**Ownership varies by state class:**
- `ChatState` / `MessageState` are the primary per-entity wrappers, generally held by the UI-facing services (`ChatsService`, `MessagesService`).
- `HandleState` is owned by `HandleService` and kept in a per-handle registry keyed by `Handle.id`; fetch it via `HandleService.getOrCreateHandleState()`, never construct it directly. It also owns all redacted-mode logic (fake names/addresses/avatars) — the underlying `Handle` DB object always returns raw, non-redacted data.
- `AttachmentState` is owned by its parent `MessageState` and stored in `MessageState.attachmentStates`, keyed by attachment GUID, accessed via `MessageState.getAttachmentState()`. It additionally tracks upload/download lifecycle via an `AttachmentTransferState` enum (`idle` → `uploading`/`queued` → `downloading` → `processing` → `complete`/`error`).

**Consequences:**
- Every field that a widget renders must exist as an `Rx*` in the corresponding state class.
- Adding a new displayable property means adding it to the plain entity (`lib/database/entities/`), the Drift table/mapper (`lib/database/drift/` & `lib/database/repositories/mappers/`), and the state class (`lib/app/state/`).
- `*Internal` methods are the only write path to state fields — UI widgets must never assign to `chatState.someField.value` (or the `handleState`/`attachmentState` equivalent) directly.
- Services are responsible for calling `updateXxxInternal()` after confirmed DB writes: `HandleState` mutations must go through `HandleService`; `AttachmentState` mutations go through `MessagesService`, `OutgoingMessageHandler`, or `IncomingMessageHandler`.

**Key files:** `lib/app/state/chat_state.dart`, `lib/app/state/message_state.dart`, `lib/app/state/handle_state.dart`, `lib/app/state/attachment_state.dart`

---

## ADR-006: Update Only the Smallest Possible Widget Sub-Tree

**Decision:** Wrap only the widget that actually reads a reactive value in `Obx()`. Nest multiple `Obx()` instances to isolate different reactive scopes within a single build tree.

**Context:** A naïve implementation wraps an entire screen in a single `Obx()`. Every time any observable in that screen changes, the full widget tree rebuilds. At 60 fps with live message streams, this is unacceptable.

**Rationale:**
- Each `Obx()` tracks only the observables read during its builder function's last execution.
- Splitting large widget trees into small `Obx()` scopes means a timestamp update doesn't rebuild the avatar or message text.
- This also means `GetBuilder` (manual `update()` call) is almost never needed — fine-grained `Rx*` with `Obx()` is sufficient.

**Pattern:**
```dart
// ✅ Correct — each Obx scopes to its own observables
Obx(() => Text(chatState.title.value)),
Obx(() => Badge(count: chatState.unreadCount.value)),

// ❌ Wrong — one Obx causes both to rebuild on any change
Obx(() => Column(children: [
  Text(chatState.title.value),
  Badge(count: chatState.unreadCount.value),
]))
```

**Consequences:**
- Complex widgets end up with multiple nested `Obx()` calls, which is intentional.
- Avoid reading multiple unrelated observables inside one `Obx()` unless they always change together.

---

## ADR-007: `*Internal` Methods Are the Sole Write Path to State

**Decision:** `ChatState`, `MessageState`, `HandleState`, and `AttachmentState` expose only `update*Internal()` methods for mutation. No public setters. Services call these after confirming a DB write; widgets never do.

**Context:** If both services and widgets can write state, it's impossible to guarantee that the DB and in-memory state agree. Race conditions and stale reads become inevitable.

**Rationale:**
- Enforces a unidirectional data flow: DB → service → state → UI.
- Any widget that appears to "need" to set state directly is a signal that a service method is missing.
- Equality checks inside `updateXxxInternal()` (`if (field.value != value) field.value = value`) prevent spurious reactive updates.

**Consequences:**
- When adding a new observable field, always add a corresponding `updateXxxInternal()` method.
- The method must include the equality check before assigning.
- If a derived field (like `hasError`) depends on the changed field, update it in the same method call.

---

## ADR-008: (Superseded) Platform DB Abstraction via `io/` and `html/` Directories

**Status:** Superseded by [ADR-014](#adr-014-unified-persistence-on-drift-sqlite-wal-on-native-sqlite3wasm-opfsindexeddb-on-web-with-plain-dart-domain-entities).

Drift runs SQLite natively on Android/Desktop and via `sqlite3.wasm` (OPFS/IndexedDB) on Web, eliminating the need to maintain duplicated entity classes in `io/` and stub classes in `html/`. All platforms now share a single set of plain Dart domain entities in `lib/database/entities/` and async repositories in `lib/database/repositories/`. `lib/database/io/` is frozen as a read-only legacy store definition used exclusively by `lib/database/migration/objectbox/objectbox_reader_io.dart`, and `lib/database/html/` holds only minimal non-DB stubs (`launch_at_startup.dart`, `media_kit.dart`, `network_tools.dart`). Kept below for historical context.

**Original decision:** ObjectBox entity classes are duplicated into `lib/database/io/` (native/desktop) and `lib/database/html/` (web stub). Conditional imports in `lib/database/models.dart` select the right one at compile time.

**Context:** ObjectBox does not support web. The web platform needs some form of the same API surface so service and UI code can compile without `#if` scattered everywhere.

**Rationale:**
- Service and UI code imports from a single barrel file and is unaware of the platform split.
- Web stubs return empty lists and no-ops, which is acceptable since BlueBubbles web is a limited-feature target.
- The `global/` directory holds genuine shared models (DTOs, server payloads, settings) that don't touch ObjectBox at all and can safely be used on any platform.

**Consequences:**
- Adding a new entity requires creating the file in both `io/` and `html/`.
- All service-layer code must guard DB calls with `if (kIsWeb) return;` or equivalent.
- Never import directly from `io/` or `html/` — always go through `database/models.dart`.

**Key files:** `lib/database/models.dart`, `lib/database/io/`, `lib/database/html/`, `lib/database/global/`

---

## ADR-009: Three-Skin UI System (iOS / Material / Samsung)

**Decision:** Features that differ visually between platforms are implemented as three separate widget variants. `ThemeSwitcher` selects the correct one at runtime based on the user's skin setting.

**Context:** The app runs on Android and iOS (and desktop) and users may prefer a native-looking UI for their platform, or switch to a different aesthetic. Mixing skin logic inside shared widgets becomes unmaintainable.

**Rationale:**
- Each skin variant is a self-contained widget; changes to one skin don't risk breaking another.
- All variants receive the same controller, so business logic is never triplicated.
- `ThemeSwitcher` is the single switching point — no `if (skin == Skins.iOS)` in shared code.

**Consequences:**
- New skin-dependent UI requires creating three variants.
- Shared behavior belongs in the controller or a shared widget, not inside any skin variant.
- The skin is a user preference, not a platform detection — a user on Android can choose the iOS skin.

---

## ADR-010: (Superseded) Frame-Aware `setState` via `OptimizedState`

**Status:** Superseded — `OptimizedState` was removed from `lib/app/wrappers/stateful_boilerplate.dart` in April 2024 ("Remove unused boilerplate code") because it was dead code by that point. Nothing replaced its scheduler-phase deferral; `CustomState.updateWidget()` calls `setState()` directly with no frame-aware gating. Kept here for history — do not reference `OptimizedState` in new code or docs.

**Original decision:** `OptimizedState` overrode `setState` to defer updates until the current animation frame completed, using a `SchedulerBinding.instance.schedulerPhase` check plus an `endOfFrame` Future, to avoid layout jank when real-time updates (e.g., new messages) arrived mid-scroll-animation.

**Current state:** Widgets with controllers use `CustomStateful` + `CustomState` (see "Widget Base Classes" in `docs/ARCHITECTURE.md`); widgets without one use plain `StatelessWidget`. Neither performs frame-aware deferral. If jank from real-time updates during animation resurfaces as a problem, that mitigation needs to be reintroduced deliberately rather than assumed present.

---

## ADR-011: Prefer `Obx()` Over `setState`; Use `setState` Only as a Last Resort

**Decision:** `setState` must not be used to drive reactive UI updates. All reactive state that drives widget rebuilds belongs in `Rx*` observables wrapped by `Obx()`. `setState` is acceptable only for cases where GetX observables are structurally impractical (e.g., animation controllers, `FocusNode` listeners, or one-time layout measurements that have no persistent state).

**Context:** `setState` rebuilds the entire `State` subtree rooted at the widget that calls it. In a deeply nested widget tree with real-time message streams, this is equivalent to throwing away and re-rendering a large chunk of the screen on every incoming event. The more widgets below the `setState` call, the worse the performance impact.

**Rationale:**
- `Obx()` rebuilds only the widget(s) that read the changed `Rx*` observable — this is O(observers) not O(subtree depth).
- An `Rx*` field on a controller or state class can be observed from multiple independent `Obx()` scopes simultaneously, without duplicating state or coupling widgets together.
- `setState` forces synchronous layout recalculation for the entire subtree. `Obx()` schedules only the minimal rebuild needed.
- Keeping reactive state in `Rx*` fields also makes it easier to share state between sibling or ancestor widgets without prop-drilling.

**When `setState` is acceptable:**
- Driving a `TickerProvider` / `AnimationController` where the animation itself is the state
- Responding to `FocusNode` or `ScrollController` listeners where storing the value in an `Rx*` field would require significant wiring for a trivial one-off effect
- One-time post-frame measurements (`WidgetsBinding.instance.addPostFrameCallback`) that only affect local layout

**Consequences:**
- New widgets that need dynamic state must expose that state as `Rx*` fields on a controller or state class, then wrap the reading widget in `Obx()`.
- Auditing for `setState` calls in code review is a valid signal that a widget's state design should be reconsidered.
- The rare legitimate `setState` should be accompanied by a comment explaining why `Obx()` was not suitable.

---

## ADR-012: (Superseded) Web Platform Is Deprecated; Target Android and Desktop Only

**Status:** Superseded by [ADR-014](#adr-014-unified-persistence-on-drift-sqlite-wal-on-native-sqlite3wasm-opfsindexeddb-on-web-with-plain-dart-domain-entities), [ADR-015](#adr-015-hybrid-execution-model--direct-async-drift-repositories--taskrunner-for-heavy-dart-orchestration), and [ADR-017](#adr-017-orthogonal-platformcapabilities-responsive-applayout-and-cross-platform-mediastore).

Web is now a first-class unified target alongside Android and Desktop (Windows, Linux). Moving persistence to Drift (`sqlite3.wasm` OPFS/IndexedDB), abstracting heavy execution via `TaskRunner`, replacing platform checks with `PlatformCapabilities` + responsive `AppLayout`, and abstracting media storage behind `MediaStore` removed the original maintenance compromises that forced web deprecation. (iOS and macOS clients remain unsupported because BlueBubbles Server runs on macOS.) Kept below for historical context.

**Original decision:** The app officially targets Android, macOS, Windows, and Linux. iOS support exists but is secondary (the server-side component does not run on iOS). Web support exists in the codebase but is actively being deprecated and must not be a design constraint for new features.

**Context:** The web platform required significant compromises: ObjectBox is unavailable (replaced by stub implementations in `database/html/`), many native APIs are inaccessible, and the real-time WebSocket + notification stack behaves differently in a browser context. Maintaining full parity is not worth the ongoing cost.

**Rationale:**
- All meaningful BlueBubbles use cases require a persistent background connection and local database — neither works well in a web browser.
- The `html/` stub layer adds maintenance overhead every time a new database entity is added.
- Desktop (macOS, Windows, Linux) covers the non-mobile use case that web was intended to serve, with full feature parity.

**Consequences:**
- New features do not need `html/` stub implementations. Do not block a feature on web compatibility.
- New `@Entity` classes in `database/io/` require a matching stub in `database/html/` only if it is needed to keep the project compiling on web — otherwise leave it absent and document the web build as broken for that feature.
- `if (kIsWeb)` guards in existing code should be left in place but treated as legacy dead branches — do not add new ones.
- Do not optimize, test, or debug for the web target. If a bug only reproduces on web, it is low priority.
- iOS is not deprecated but is lower priority than Android and Desktop; the server component (BlueBubbles Server) runs on macOS, so iOS clients require the server to be on a separate machine.

---

## ADR-013: Keep Widgets Small and Single-Purpose

**Decision:** Every widget should do one thing. If a widget's `build` method is growing large, or if it manages more than one distinct piece of state, it must be split into smaller named sub-widgets. There is no fixed line-count rule, but if a widget's file is approaching 300 lines or its `build` method exceeds ~60 lines, that is a strong signal to decompose.

**Context:** Large monolithic widgets have caused recurring problems in this codebase:
- A single `setState` or `Obx()` update anywhere in the widget forces the entire massive subtree to re-render.
- The file becomes too large for a human or an LLM to hold in working memory, making reasoning about behavior and side effects unreliable.
- Bugs become harder to isolate because state is spread across a large surface area.
- Adding a feature requires reading and understanding far more code than the feature itself touches.

**Rationale:**
- A small, focused widget has a narrow, predictable rebuild scope. When its one piece of state changes, only that widget re-renders — not its siblings, parents, or unrelated children.
- Small widgets can be read and understood in isolation. This matters both for human reviewers and for LLM-assisted development where context windows are finite.
- Decomposed widgets are naturally more reusable. A widget that renders "a single message's timestamp and delivery status" is useful anywhere that information needs to appear; a widget that renders "an entire message row including bubble, text, reaction strip, and timestamp" is not.
- Each sub-widget can independently manage its own `Obx()` scope, controller tag, and lifecycle — enabling the granular update patterns described in ADR-006 and ADR-011.

**How to decompose:**
- Extract any visually distinct section into its own `StatelessWidget` or `CustomStateful` subclass with a descriptive name.
- Extract any section that reads a different set of observables into its own `Obx()` scope — and if that scope is large, extract it into a named widget.
- Controllers shared between sub-widgets should be passed down via `parentController`, not re-fetched from GetIt inside each child (see `frontend.md`).
- Name extracted widgets after what they render, not where they appear: `MessageTimestamp`, not `ConversationViewBottomRow`.

**Signals that a widget needs splitting:**
- The `build` method has deeply nested conditionals spanning 30+ lines
- Two unrelated pieces of state (e.g., avatar color and typing indicator) live in the same `Obx()`
- A file contains more than one "primary" widget — helper builders that have grown large enough to have their own state
- Adding a new feature requires scrolling through hundreds of lines to find the right insertion point
- An LLM assistant asks for clarification about which part of the file to modify

**Consequences:**
- New UI features must be built as small composable widgets from the start — retrofitting decomposition is expensive.
- Prefer creating a new file per logical widget over adding private classes to an existing large file.
- The `lib/app/layouts/conversation_view/widgets/message/` directory is the canonical example of correct decomposition: 54+ files, each handling one narrow responsibility.

---

## ADR-014: Dual-Engine Persistence (Drift SQLite + Legacy ObjectBox) with Plain Dart Domain Entities

**Decision:** Introduce Drift (`AppDatabase`) backed by SQLite across all platforms — native SQLite in WAL mode (`busy_timeout = 5000`) on Android and Desktop, and `sqlite3.wasm` + `drift_worker.js` (OPFS/IndexedDB) on Web — while retaining a side-by-side native ObjectBox adapter behind the same 9 repository contracts (`lib/database/repositories/interfaces/`) and plain Dart domain entities (`lib/database/entities/`).

**Context:** ObjectBox lacked Web support and tied callers to synchronous, ORM-coupled lazy `ToOne`/`ToMany` proxies. At the same time, existing native installs benefit from keeping their existing ObjectBox database working with zero forced startup migration until users opt in to upgrade to SQLite (Drift).

**Rationale:**
- One SQLite schema (`AppDatabase`: 11 tables, 17 secondary indexes, and external-content `messages_fts` FTS5 virtual table with sync triggers + parameterized `LIKE` substring fallback) runs identically across Android, Windows, Linux, and Web.
- Plain Dart entities in `lib/database/entities/` have zero DB annotations, zero `Rx*` fields, and explicit hydrated relation fields, making them trivial to pass across isolate boundaries, test in isolation, and swap cleanly between Drift and ObjectBox adapters.
- Native WAL mode inside a persistent `DriftIsolate` lets background isolates (`GlobalIsolate`, `IncrementalSyncIsolate`) share one database isolate via `SendPort` without blocking the UI thread; on the ObjectBox adapter, heavy read/search/stats queries offload off the UI thread via `runObxReadOffMain` (`Store.runInTransactionAsync`).

**Consequences:**
- All active data access goes through the 9 async repositories in `lib/database/repositories/` (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`, `ThemeRepo`, `FcmRepo`, `StatsRepo`). Neither `AppDatabase` nor ObjectBox `Store` is ever referenced outside `lib/database/`.
- Schema changes require updating `lib/database/drift/tables/` + `app_database.dart` (`schemaVersion` / `MigrationStrategy`) and running `dart run build_runner build --delete-conflicting-outputs`.
- Deprecated `ThemeObject` and `ThemeEntry` are dropped from Drift and `lib/database/entities/`.
- Legacy ObjectBox entity definitions in `lib/database/io/` are frozen and read-only, imported solely by `lib/database/repositories/objectbox/` and `lib/database/migration/objectbox/objectbox_reader_io.dart`.

**Key files:** `lib/database/drift/app_database.dart`, `lib/database/drift/connection/`, `lib/database/drift/fts/messages_fts.dart`, `lib/database/entities/`, `lib/database/repositories/`

---

## ADR-015: Hybrid Execution Model — Direct Async Repositories + `GlobalIsolate` / `TaskRunner`

**Decision:** Execute standard database reads and writes directly through async repositories on every platform, route stateful multi-step Dart orchestration (sync, contact matching, outgoing sends, image/EXIF processing, storage analysis) directly through `GlobalIsolate` / `IncrementalSyncIsolate` (inline on Web via `global_isolate_web.dart`), and use `TaskRunner` (`NativeTaskRunner` / `WebTaskRunner`) for stateless `compute()`, cooperative Web event-loop yielding (`yieldIfNeeded()`), and sharing `driftIsolateConnectPort`.

**Context:** Under legacy ObjectBox, even simple queries were synchronous and had to be wrapped in `GlobalIsolate` actions returning primitive IDs (ADR-002). With async Drift repositories (`DriftIsolate` / `drift_worker.js`) and off-main ObjectBox reads (`runObxReadOffMain`), direct repository calls are non-blocking everywhere without needing a separate `TaskRunner.runHeavy` wrapper around `GlobalIsolate`.

**Rationale:**
- Drift executes SQLite statements off the UI thread on both native (`DriftIsolate`) and Web (`drift_worker.js` Web Worker), and ObjectBox offloads heavy reads via `Store.runInTransactionAsync`.
- Stateful pipelines dispatch directly to `GlobalIsolate` / `IncrementalSyncIsolate` on native (while `global_isolate_web.dart` executes the exact same action table inline on Web) and call `TaskRunnerSvc.yieldIfNeeded()` inside tight sync/contact loops so browser frames stay smooth.
- `NativeTaskRunner` shares `driftIsolateConnectPort` so spawned native isolates attach to the main `DriftIsolate` rather than opening competing connections.

**Consequences:**
- New CRUD and query logic should be added to repository interfaces (implemented in both Drift and ObjectBox adapters) and called directly from services — do not invent new ID-only `GlobalIsolate` actions for ordinary DB access.
- Heavy multi-step pipelines dispatch via `GlobalIsolate` / `IncrementalSyncIsolate` (checking `isIsolate` first) and call `TaskRunnerSvc.yieldIfNeeded()` inside tight loops.

**Key files:** `lib/services/execution/task_runner.dart`, `task_runner_native.dart`, `task_runner_web.dart`, `lib/services/isolates/`

---

## ADR-016: Pluggable Storage Migration System & Live Engine Switching

**Decision:** Build a backend-agnostic streaming migration framework (`StorageMigrationService`, `StorageMigrationBackend`, `StorageMigrationReader`, `StorageMigrationWriter`, `StorageMigrationPipeline`) that supports bidirectional migration between any pair of registered `DatabaseStorageEngine` backends, wired into Settings → Developer Tools (`DatabaseMigrationScreen`) alongside the "Start Fresh" server resync option.

**Context:** Existing Android and Desktop installs hold gigabytes of chat history, custom themes, and settings in ObjectBox, while developers and testers also need to switch back and forth (`ObjectBox ⇄ SQLite (Drift)`) to benchmark performance and future storage engines must plug into migration without writing N×(N−1) pairwise migrators.

**Rationale:**
- Each storage engine implements a single `StorageMigrationBackend` (`exists`, `openReader`, `openWriter`, `cleanupStaging`, `onMigratedAway`) speaking plain Dart domain entities (`lib/database/entities/`). `StorageMigrationPipeline` owns the shared 11-stage streaming transfer (FCM, Themes, Handles, Contacts + links, Chats + links, chunked Messages, chunked Attachments, `latestMessage` backfill, CustomGroups + links, index finalization, count verification, atomic commit / rollback).
- Built-in migrations run inside a dedicated background `Isolate.spawn` worker on native (`storage_migration_runner_io.dart`) or inline on Web (`storage_migration_runner_web.dart`), streaming `MigrationProgress` updates without blocking the UI thread.
- Live hot-swap (`Database.switchStorageEngine(target)`) quiesces `IncomingMessageHandler`, `OutgoingMessageHandler`, and `SyncService`, closes the source database, runs `StorageMigrationService.migrate(from:, to:)`, swaps the active engine, clears stale in-memory service caches, reloads chats/handles/groups/themes, and resumes live traffic + catch-up sync.
- Any failure cleans up target staging artifacts (`writer.rollback()` or `targetBackend.cleanupStaging()`), re-opens the original source engine, and leaves the original store untouched so users can retry or choose "Start Fresh".

**Consequences:**
- Adding a new storage engine only requires implementing one `StorageMigrationBackend` and registering it — it immediately gains bidirectional migration to/from every existing engine and appears automatically as a target in Developer Tools (`StorageMigrationService.migrationTargetsFrom(currentEngine)`).
- Migrating away from ObjectBox archives `objectbox/` → `objectbox.bak` as a safety net until the user explicitly deletes it via Settings (`ObjectBoxToDriftMigrator.deleteLegacyBackup()`).
- ObjectBox dependencies remain strictly isolated behind conditional native-only files (`lib/database/repositories/objectbox/`, `lib/database/migration/backends/objectbox_migration_backend_io.dart`, and `lib/database/migration/objectbox/objectbox_reader_io.dart`).

**Key files:** `lib/database/migration/storage_migration_service.dart`, `lib/database/migration/storage_migration_adapter.dart`, `lib/database/migration/backends/`, `lib/database/migration/objectbox_to_drift_migrator.dart`, `lib/app/layouts/startup/database_migration_screen.dart`, `lib/app/layouts/settings/pages/misc/troubleshoot_panel.dart`

---

## ADR-017: Orthogonal `PlatformCapabilities`, Responsive `AppLayout`, and Cross-Platform `MediaStore`

**Decision:** Replace scattered `kIsWeb` / `kIsDesktop` / `Platform.is*` checks with three orthogonal abstractions: `PlatformCapabilities` (feature capability flags), `AppLayout` (viewport-driven responsive layout), and `MediaStore` (cross-platform attachment resolution, small-asset caching, and downloads).

**Context:** Historically, `kIsDesktop` conflated OS capabilities (window controls, system tray, local filesystem, FFmpeg) with UI form factor (split-pane layout, hover bars, keyboard shortcuts), while attachment widgets assumed `dart:io` `File` paths on disk. Supporting Web alongside Desktop and Android required untangling OS features from viewport geometry and file storage.

**Rationale:**
- `PlatformCapabilities` (`Capabilities` global getter, overridable via `setCapabilitiesForTesting()`) gates each feature on what the runtime actually supports (e.g., `hasWindowControls`, `hasLocalFileSystem`, `hasDragAndDrop`, `prefersDesktopInteractions`) instead of platform identity.
- `AppLayout` (`compactBreakpoint = 600`, `wideBreakpoint = 900`, `usesDesktopUi()`) gives desktop browsers the unified Desktop UI while automatically adapting narrow Web viewports (such as portrait mobile browsers) to the compact single-pane layout.
- `MediaStore` (`MediaStoreSvc`, backed by `NativeMediaStore` and `WebMediaStore`) provides a single API for resolving `AttachmentSource` / `ImageProvider`, caching small assets (local disk on native; browser Cache API + bounded in-memory LRU fallback on Web), and saving/downloading files.

**Consequences:**
- New feature gating should check `Capabilities.has*`, layout decisions should use `AppLayout.*`, and attachment/asset I/O should go through `MediaStoreSvc` rather than `dart:io` `File` or raw `kIsWeb` / `kIsDesktop` checks.
- Platform behavior is unit- and widget-testable on any host OS by calling `setCapabilitiesForTesting()` with synthetic capability matrices.

**Key files:** `lib/helpers/platform/platform_capabilities.dart`, `lib/helpers/platform/app_layout.dart`, `lib/services/media/media_store.dart`, `media_store_native.dart`, `media_store_web.dart`
