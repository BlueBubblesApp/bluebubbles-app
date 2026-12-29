# services/backend/interfaces/ — Backend Interface Layer

Interfaces provide the public API for backend operations. Routine CRUD interfaces (`attachment_interface.dart`, `chat_interface.dart`, `custom_group_interface.dart`, `handle_interface.dart`, `message_interface.dart`) delegate directly to the active repository layer (`ChatRepo`, `MessageRepo`, etc., backed by Drift SQLite or legacy ObjectBox). Heavy stateful Dart orchestration pipelines (`sync_interface.dart`, `contact_v2_interface.dart`, `send_message_interface.dart`, `storage_interface.dart`, `image_interface.dart`, `ChatInterface.bulkSyncChats`) dispatch directly through `GlobalIsolate` / `IncrementalSyncIsolate` (which execute inline on Web via `global_isolate_web.dart`).

## File → Resource Mapping
| File | Resource |
|------|----------|
| `app_interface.dart` | App update check, FCM data |
| `attachment_interface.dart` | Save / find / delete / replace attachments via `AttachmentRepo` |
| `chat_interface.dart` | Save / delete / mark-read chats via `ChatRepo`, bulk sync via `GlobalIsolate` |
| `contact_v2_interface.dart` | Contact CRUD via `ContactRepo`, heavy sync/matching via `GlobalIsolate` |
| `custom_group_interface.dart` | Custom chat group CRUD via `CustomGroupRepo` |
| `handle_interface.dart` | Save / find phone number handles via `HandleRepo` |
| `image_interface.dart` | PNG conversion, EXIF, GIF dimensions |
| `log_interface.dart` | Log write/export calls |
| `message_interface.dart` | Save / find / delete messages via `MessageRepo` |
| `prefs_interface.dart` | Settings sync, reply state persistence |
| `send_message_interface.dart` | Outgoing message send pipeline entry point |
| `server_interface.dart` | Server version check, server details |
| `sync_interface.dart` | Bulk & incremental sync via `GlobalIsolate` / `IncrementalSyncIsolate` |
| `test_interface.dart` | Dev/debug test calls |

## Routing Patterns
- **Routine CRUD**: Call repositories (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`) directly — no ID-only round-trip or `GlobalIsolate` hop required.
- **Heavy pipelines**: Check `isIsolate` — invoke the `*Actions` helper directly when inside an isolate, otherwise dispatch via `GetIt.I<GlobalIsolate>().send(...)` (or `IncrementalSyncIsolate` for incremental sync). Use `TaskRunnerSvc.yieldIfNeeded()` inside tight sync/contact loops to keep Web responsive.

## Rules
- Always check `isIsolate` before dispatching to `GlobalIsolate` / `IncrementalSyncIsolate`
- Input parameters are named and typed — never expose raw `Map<String, dynamic>` in the public signature
- Keep `GlobalIsolate` payloads primitive/JSON-serializable when crossing the isolate boundary

## Callers
Service layer (`ChatsService`, `MessagesService`, `ContactServiceV2`, `SyncService`, etc.) and backend handlers.
UI code should go through services rather than calling interfaces directly.
