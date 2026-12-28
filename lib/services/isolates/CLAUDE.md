# lib/services/isolates/ — Background Isolate System

## Files
| File | Purpose |
|------|---------|
| `global_isolate.dart` | Conditional export barrel for `GlobalIsolate`, `IsolateEventEmitter`, and shared isolate request/response types |
| `global_isolate_types.dart` | Pure-Dart `IsolateAction`, `IsolateRequestType`, `IsolateRequest`, `IsolateResponse` |
| `global_isolate_native.dart` | Native `dart:isolate` implementation of `GlobalIsolate` |
| `global_isolate_web.dart` | Web implementation of `GlobalIsolate` (inline action execution + local event dispatch, zero `dart:isolate`) |
| `incremental_sync_isolate.dart` | Lightweight sync-only subclass of `GlobalIsolate` |
| `isolate_actions.dart` | `IsolateActons.actions` — the `Map<IsolateRequestType, Function>` routing table |
| `isolate_event.dart` | `IsolateEvent` enum + `IsolateEventMessage` + conditional export of `IsolateEventEmitter` |
| `isolate_event_native.dart` | Native `SendPort`-backed `IsolateEventEmitter` |
| `isolate_event_web.dart` | Web in-process `IsolateEventEmitter` |

## GlobalIsolate
Persistent background Dart isolate for all heavy work (DB reads/writes, sync, bulk processing).
- Spawned once at startup; registered with GetIt as `GetIt.I<GlobalIsolate>()`
- `idleTimeout: 5 minutes` — auto-kills after 5 min idle, restarts on next `send()`
- Communication: `send<T>(IsolateRequestType, input: data)` → returns `Future<T>`
- Fire-and-forget: `broadcast(IsolateRequestType, data)` — no response awaited
- On Flutter Web (`dart.library.js_interop`), `send()` executes inline against `IsolateActons.actions` and `broadcast()` is a no-op

## IncrementalSyncIsolate
Subclass of `GlobalIsolate` with sync-specific service init (`StartupTasks.initSyncIsolateServices`).
- `idleTimeout: Duration.zero` — self-terminates immediately after work completes
- Registered with GetIt as `GetIt.I<IncrementalSyncIsolate>()`

## Adding a New Action
1. Add the method to the appropriate `*_actions.dart` file in `actions/`
2. Add the `IsolateRequestType` enum value in `global_isolate_types.dart`
3. Register it in `IsolateActons.actions` map in `isolate_actions.dart`
4. Call it via the matching `*_interface.dart` — never call `GlobalIsolate.send()` directly from business logic

## isIsolate Flag
Defined in `lib/env.dart` (`env_native.dart` / `env_web.dart`). When `isIsolate == true`, interface methods call the action directly instead of dispatching to `GlobalIsolate` — this prevents isolates from spawning sub-isolates.

## IsolateEvent (isolate → main thread push)
From within an action running in the isolate:
```dart
IsolateEventEmitter.emit(IsolateEvent.socketMessage, data);
```
From the main thread, subscribe:
```dart
GetIt.I<GlobalIsolate>().addEventListener(IsolateEvent.socketMessage, (data) { ... });
```
