# services/backend/ — Server Interaction

## Request Pattern
Each resource has an interface and a concrete action file → `interfaces/CLAUDE.md` + `actions/CLAUDE.md`
- `interfaces/chat_interface.dart` → `actions/chat_actions.dart`
- `interfaces/message_interface.dart` → `actions/message_actions.dart`
- (same for: app, attachment, contact_v2, handle, image, log, prefs, send_message, server, sync, test)

## Sync System (`sync/`) → `sync/CLAUDE.md`
- `sync_service.dart` — coordinator
- `full_sync_manager.dart` — initial full data sync
- `incremental_sync_manager.dart` — delta updates
- `handle_sync_manager.dart` — contact handle sync

## Outgoing Message Handler
- `outgoing_message_handler.dart` — `OutgoingMessageHandler` / `OutgoingMsgHandler` GetIt getter
- Owns the complete outbound send pipeline: per-chat serial queues, `_buildOutgoingMessages` / `_persistOutgoingMessages` / `prepAttachments`, HTTP + socket race via `_sendWithRace()`, send-progress trackers, GUID swap (`_matchMessageWithExisting()`), error marking, and recognising a row the server announces without a `tempGuid` as one of its sends (`claimSend()`), so a send only ever has one message

## Incoming Message Handler
- `incoming_message_handler.dart` — `IncomingMessageHandler` / `IncomingMsgHandler` GetIt getter
- Owns the inbound message pipeline: FIFO queue, configurable concurrency, per-GUID serialization, deduplication, chat hydration, DB write, notification dispatch, and UI reactivity

## Other Key Files
- `settings/` — `SettingsService` + `SharedPreferencesService` → `settings/CLAUDE.md`
- `notifications/notifications_service.dart` — local notification dispatch
- `java_dart_interop/` — Android method channel bridge → `java_dart_interop/CLAUDE.md`
- `update/app_update_service.dart` (`UpdateSvc`) — Android updates from GitHub releases, for installs that didn't come from Play: scheduled and manual checks, download and install. Finding the release is `SettingsService.getAppUpdateDict(channel:)`; `SettingsService.checkClientUpdate()` picks between this, Play, the Microsoft Store and the desktop check
- `lifecycle/` — foreground/background lifecycle → `lifecycle/CLAUDE.md`
- `filesystem/` — file I/O, attachment path resolution → `filesystem/CLAUDE.md`
- `setup/` — first-run server connection orchestration → `setup/CLAUDE.md`
- `web/listeners.dart` — web-platform socket listeners (exported from `services.dart`)
- `descriptors/attachment_query_descriptor.dart` — typed query descriptor for attachment lookups
