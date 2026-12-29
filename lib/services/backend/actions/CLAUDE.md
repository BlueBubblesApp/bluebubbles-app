# services/backend/actions/ — Backend Action Implementations

Actions perform Drift repository reads/writes and heavy backend processing (sync pipelines, contact matching, storage analysis, image/attachment handling). Routine CRUD operations can be called directly via Drift repositories or entity-returning action helpers; heavy isolate-routed pipelines (`sync_actions.dart`, `contact_v2_actions.dart`, `send_message_actions.dart`, `storage_actions.dart`, `image_actions.dart`) accept serializable `Map<String, dynamic>` inputs and return primitive/JSON-serializable values when invoked across `GlobalIsolate` / `IncrementalSyncIsolate`.

## File → Resource Mapping
| File | Resource |
|------|----------|
| `app_actions.dart` | App update check, FCM data |
| `attachment_actions.dart` | Save / find / delete / rekey attachments via `AttachmentRepo` |
| `chat_actions.dart` | Save / delete / mark-read chats, bulk sync via `ChatRepo` / `MessageRepo` |
| `contact_v2_actions.dart` | Contact sync, handle matching (v2) via `ContactRepo` / `HandleRepo` |
| `custom_group_actions.dart` | Custom chat group CRUD via `CustomGroupRepo` |
| `handle_actions.dart` | Save / find phone number handles via `HandleRepo` |
| `image_actions.dart` | PNG conversion, EXIF, GIF dimensions |
| `log_actions.dart` | Log write/export actions |
| `message_actions.dart` | Save / find / delete messages, bulk operations via `MessageRepo` |
| `prefs_actions.dart` | Settings sync, reply state persistence |
| `send_message_actions.dart` | Outgoing message send pipeline actions |
| `server_actions.dart` | Server version check, server details |
| `storage_actions.dart` | Attachment storage analysis (filesystem walk + `StatsRepo` join), deletion |
| `sync_actions.dart` | Incremental sync, bulk sync, contact upload |
| `test_actions.dart` | Dev/debug test actions |

## Rules
- Isolate-dispatched actions accept a single `Map<String, dynamic> data` parameter (serializable across isolate boundary)
- Isolate-dispatched return types must be primitive or JSON-serializable: `int?`, `bool`, `Map`, `List<int>`, etc.
- All DB reads/writes use repository interfaces (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`, `StatsRepo`) and `Database.runInTransaction(() async { ... })`
- Actions are registered in `isolate_actions.dart` → `IsolateActons.actions`

## Adding a New Action
1. Add a `static Future<ReturnType> myAction(Map<String, dynamic> data)` method here
2. Add the `IsolateRequestType.myAction` enum value in `global_isolate.dart`
3. Register in `IsolateActons.actions` in `isolate_actions.dart`
4. Add the corresponding interface method in `interfaces/`

## Do NOT call from here
- `GlobalIsolate.send()` — you're already inside the isolate
- `GetIt.I<SomeService>()` for services not registered in the isolate's init sequence
