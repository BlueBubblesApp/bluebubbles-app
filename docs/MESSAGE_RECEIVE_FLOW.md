# Message Receive Flow

End-to-end flow for an inbound message: from the server socket through the database to the reactive UI state.

For the outgoing half (user sends a message), see `docs/MESSAGE_SEND_FLOW.md`.

---

## High-Level Overview

```
Server WebSocket event: "new-message" / "updated-message"
  → SocketService
  → MessageHandlerSvc.handleEvent()  (action_handler.dart)
  → IncomingMsgHandler.handle()  (FIFO queue, configurable concurrency,
      per-GUID serialization via _inflightByGuid, front:true for priority)
  → IncomingMessageHandler._processNewMessage() or _processUpdatedMessage()
      (out-of-order updates for a not-yet-saved message are parked and
      flushed once the matching new-message lands)
  → chat.addMessage() → ChatInterface.addMessageToChat() → GlobalIsolate → ChatActions (ObjectBox write)
  → hydrate ID → Message object
  → ChatsSvc.updateChat() / addChat()  → ChatState.*Internal()     → Obx() rebuild
  → MessagesSvc.updateMessage() / addNewMessage() → MessageState.*Internal()  → Obx() rebuild
```

---

## Step-by-Step Detail

### Step 1 — Socket Receives Event (`socket_service.dart`)

The WebSocket connection maintained by `SocketService` registers listeners at startup:
```dart
socket?.on("new-message",     (data) => MessageHandlerSvc.handleEvent("new-message",     data, 'DartSocket'));
socket?.on("updated-message", (data) => MessageHandlerSvc.handleEvent("updated-message", data, 'DartSocket'));
```

No parsing or routing logic lives here — raw JSON is passed directly to `MessageHandlerSvc`. Firebase push and the Android method channel use the same `handleEvent()` entry point with a different `source` string.

**Key file:** `lib/services/network/socket_service.dart`

---

### Step 2 — Event Dispatch (`action_handler.dart`)

`MessageHandlerSvc` is a top-level `ActionHandler` instance (`Get.find`/`Get.put` singleton, not a GetX service getter). All incoming socket event routing lives in `ActionHandler.handleEvent()`.

**`handleEvent(event, data, source, {useQueue = true})`** parses the raw payload into a typed `ServerPayload`, extracts the `Chat`/`Message`/attachments, then builds an `IncomingPayload` and hands off to `IncomingMsgHandler.handle(payload, front: !useQueue)`.

For `"new-message"` events where `message.isFromMe == true` and the payload has **no** `tempGuid`, the handler asks `OutgoingMsgHandler.claimSend()` whether the row is one of this device's sends, and if so processes it with that send's `tempGuid`, so it updates the message being sent in place. If it isn't recognised, it records the real GUID in `outOfOrderTempGuids` and waits 500ms for the paired `updated-message` to arrive and remove it, and for the server to answer any send this device has in flight to that chat; if nothing removes it in that window, the `new-message` is processed as-is. See `docs/MESSAGE_SEND_FLOW.md` for the full tempGuid → realGuid swap.

**Key file:** `lib/services/backend/action_handler.dart`

---

### Step 3 — IncomingMessageHandler (`incoming_message_handler.dart`)

`IncomingMessageHandler` (accessed via the `IncomingMsgHandler` GetIt getter) owns all inbound message queuing and dispatch. It is a GetIt singleton registered at startup.

Internally it maintains a `Queue<_QueueEntry>` and processes entries up to `maxConcurrency` (default `5`) at a time. Same-GUID payloads are additionally chained through an `_inflightByGuid` map so that two transports racing each other (socket + FCM) can never interleave DB writes for the same message.

Calling `handle(payload, {front})` enqueues the payload. Passing `front: true` jumps ahead of waiting items — used when `useQueue` was `false` in Step 2, and internally when flushing/retrying buffered updates.

Routing by `MessageEventType`:
- `MessageEventType.newMessage` → `_processNewMessage(payload)`
- `MessageEventType.updatedMessage` → `_processUpdatedMessage(payload)`

**Key file:** `lib/services/backend/incoming_message_handler.dart`

**Push copies and catch-up.** A push (FCM / UnifiedPush, `MessageSource.methodChannel`) is handed in as soon as it arrives, whether or not a socket is connected, so its notification isn't held up. Its copy is lighter than the socket's: the server trims it to fit FCM's 4KB limit (no `attributedBody`, `messageSummaryInfo`, `payloadData`/`appPayload`, `threadOriginatorPart`, `datePlayed`, `country`, nor attachments' `hasLivePhoto`/`isOutgoing`). So:
- A copy saved from a push is remembered in `_pushCopies`. The socket's copy of it gets past dedupe and replaces it (`Message.fillsGapsIn` lets an equally recent copy replace one that lacks fields), and merges keep what a lighter copy leaves out (`Message.takeOmittableFieldsFrom`, `Attachment.takeFlagsFrom`).
- If the socket hasn't replaced it within 5s, or a message was lost on the way (an update push with no stored message, or a parked update that expired), one catch-up incremental sync is asked for (`requestCatchUp`). Everything within those 5s shares it, and the sync fetches in pages from its own isolate, so a burst of pushes costs one sync, never a request per message. It only runs with the socket connected: otherwise the sync on reconnecting covers them. A headless isolate's push copies are filled in by the app's next sync.
- `startIncrementalSync(catchUp: true)` (the catch-up, and the sync on socket connect on a device without pushes) isn't dropped by the 30s cooldown: it runs once the cooldown is over, so a sync that started before the socket connected can't leave a gap. A device that gets pushes skips that one: the server pushes every message whether or not a socket is up, so the message arrives as a push and its push copy asks for a catch-up itself. Every connected device costs the server, so none syncs again on every resume for nothing.

---

### Step 4 — Handle New Message (`incoming_message_handler.dart`)

**`_processNewMessage(IncomingPayload)`:**

1. **Deduplication** — checks `_processedGuids` (a 100-entry ring buffer). If the real GUID was already processed (e.g. delivered by both socket and Firebase), returns early, unless it's a fuller copy of one saved from a push (see Step 3).

2. **Existing record check** — looks up the message by `tempGuid` and by real GUID. If either already exists in the DB (HTTP response saved it before the socket event, or duplicate delivery), redirects to `_processUpdatedMessage()` for a clean GUID swap or field refresh. There, a group photo state row (`itemType` 3, `groupActionType` 3) arriving again under its stored GUID is ignored, so a resent photo does not move the stored event to now.

   **Group photo resends** — for a 3/3 row that is new to the DB, the photo it carries (its attachment, else the chat's `properties`, else a `GET /chat/:guid` for a push payload that has neither) is compared with `Chat.knownGroupPhotoGuid`. The same photo means Messages resent it rather than anyone changing it, and the row is not added. Otherwise it is kept and its photo becomes the known one; a person changing the photo (3/1) is always kept and updates it too. The incremental and full syncs apply the same rule to each chat's batch. See `lib/helpers/types/helpers/group_photo_helpers.dart`.

3. **Chat hydration** — calls `_hydrateChat()` to ensure the chat has valid participants and a DB ID before insertion. If not running in an isolate and hydration resolved new contact links, fires `ContactsSvcV2.notifyHandlesUpdated()`.

4. **Save message to DB** — calls `chat.addMessage(message, clearNotificationsIfFromMe: ..., attachments: ...)`. This is the DB write entry point (see Step 5). `clearNotificationsIfFromMe` is only suppressed for reactions, so a notification-triggered reaction doesn't lose its source notification.

5. **Mark as processed** — adds the saved GUID to `_processedGuids` before any async I/O so a duplicate delivery that races in while playing a sound or sending a notification is skipped.

6. **Complete send-progress tracker** — if `tempGuid` is set (and `OutgoingMessageHandler` is registered), calls `OutgoingMsgHandler.completeSendProgressIfExists(tempGuid, Origin.incomingMessageHandler)`.

7. **Audible receive feedback** — plays a receive sound unless the saved message is from this device.

8. **Drive UI reactivity — gated on `!isIsolate`** (skipped entirely when running in a background isolate):
   - Fires `_dispatchNewMessage()` (see below) without awaiting.
   - If this chat is currently the active/open chat, clears `hasUnreadMessage` on the in-memory `Chat` immediately (so the badge never flashes) and persists that via `ChatsSvc.setChatHasUnread(c, false, force: true)`.
   - If a `ChatState` already exists for this chat, calls `ChatsSvc.updateChat(c, override: true)`; otherwise (brand-new chat) calls `ChatsSvc.addChat(c, immediate: true)` — `updateChat()` is a no-op when no `ChatState` exists yet, so this branch is required for a chat's very first message.
   - Calls `ChatsSvc.updateChatLatestMessage(c.guid, saved)`.
   - Re-fires `ContactsSvcV2.notifyHandlesUpdated()` after the `ChatState` is guaranteed to exist (covers the brand-new-chat case).

9. **Push / in-app notification** — awaited (not fire-and-forget): posts a MethodChannel call to Android, and if not awaited the DartWorker engine can be destroyed mid-call, silently dropping the notification. Calls `NotificationsSvc.tryCreateNewMessageNotification(saved, c)` once `NotificationsService` is registered and ready; logs a warning and skips if it isn't registered yet.

10. **Group photo events** — runs regardless of isolate mode (DB persistence happens either way; only the UI state push is isolate-guarded). If `saved.isGroupPhotoEvent`: photo removal clears `customAvatarPath` (via `ChatsSvc.setChatCustomAvatarPath` off-isolate, or a direct save on-isolate); otherwise fetches the new icon from the server via `Chat.getIcon(c, force: true)` and refreshes the chat state.

11. **Flush out-of-order updates** — calls `_flushPendingUpdate()` to re-enqueue (via `handle(..., front: true)`) any `updated-message` that was parked because it arrived before this `new-message`.

**`_processUpdatedMessage(IncomingPayload)`:**

1. **Complete send-progress tracker** — if `tempGuid` is set (same as new-message step 6).

2. **Locate existing DB record** — tries `tempGuid` first (outgoing echo), then the real GUID.

3. **Out-of-order buffering** — if no DB record exists yet, parks the payload via `_parkPendingUpdate()` (which re-checks the DB once more for a race, replaces any existing pending entry for the same GUID, evicts the oldest entry past a 500-item cap, and drops it for a catch-up sync after a 10s timeout, since its new-message was lost) and returns. `_flushPendingUpdate()` replays it once the matching `new-message` is processed.

4. **Chat hydration** — calls `_hydrateChat()`, same as new-message step 3.

5. **Persist GUID swap / field update** — calls `_replaceMessage()`, which resolves to `Message.replaceMessage()` (`lib/database/io/message.dart`) → `MessageInterface.replaceMessage()`, handling the case where the real GUID is already present due to a parallel delivery (see `docs/MESSAGE_SEND_FLOW.md`).

6. **Persist attachment GUID swaps** — calls `_replaceAttachments()`, which resolves the correct local attachment slot by `temp-` prefix or by index, handles parallel-delivery collisions, and (after all swaps) reloads the message from the DB and calls `MessagesSvc(chat.guid).updateMessage()` once for the whole batch.

7. **Drive UI reactivity — gated on `!isIsolate`:**
   - Calls `_dispatchUpdatedMessage()` → `MessagesSvc(chat.guid).updateMessage(message, oldGuid: tempGuid)` + `EventDispatcherSvc.emit('updated-message', ...)`. If the open view wasn't showing the message, it calls `addMissedMessage(message)`, which adds it unless it's deleted or older than everything loaded. On Android another engine can save a message first (a push is saved by the main or worker engine, never a bubble's), so this engine's socket copy arrives as an update. On resume, Android also calls `refreshFromDb()` for the active chat, which compares everything saved since the oldest message showing (`ChatInterface.getMessageIds(since:)`, in `GlobalIsolate`) with what's showing, and takes in new messages, changes and deletions. A bubble also does this whenever a message is saved, by watching the database, so it stays current while it's collapsed.
   - Calls `ChatsSvc.updateChat(c, override: true)` to refresh chat-list ordering, or `ChatsSvc.addChat(c, immediate: true)` when this engine has no `ChatState` for the chat. That happens when another engine (a bubble, or the DartWorker handling a push) saved the message and its new chat first, so this engine's copy arrives here as an update.
   - Only calls `ChatsSvc.updateChatLatestMessage(c.guid, m)` if this chat's current `ChatState.latestMessage` already points at the same message GUID — i.e. it re-syncs the latest-message pointer rather than blindly overwriting it.

**Send Later messages** (scheduled with Apple's Send Later: `scheduleType` 2; not the server's own `/message/schedule`) use the same events and keep one GUID throughout, but break two assumptions ordinary updates rely on: a change may move no date forward, and `dateCreated` (when it's due) can move back. `Message.scheduleUpdateFrom(incoming)`, asked of the stored message, decides instead, and every write path honors it (`_replaceMessage`, `MessageActions.replaceMessage`, `Message.merge` / `mergeOnto`, `MessagesService.updateMessage`):
- `none` — neither copy is a Send Later message. The usual rules apply, so older servers see no change.
- `apply` — take the schedule fields, date, text and `dateDeleted` as they are. A copy without schedule fields means the message was sent.
- `stale` — a pending copy that arrived after the message was sent or canceled. Nothing of it is used.

A cancel is an `updated-message` with `dateDeleted` that otherwise still looks pending; `MessagesService.updateMessage` takes the bubble out. A changed date reaches the view as `updateFunc`'s `moved`, which re-sorts the row. An unsent one is never its chat's latest message (`Message.notSendLaterCondition`): `Chat.settleLatestMessage()` moves the chat up once it's sent. A `message-send-error` is handled only for these, as an update. Changes missed while disconnected are found by `SendLaterReconciler` after each incremental sync.

**`_dispatchNewMessage(chat, message, {tempGuid})` — three-way branch:**
- If a local `MessagesService` is registered for the chat and the `tempGuid` is a message already known to it, calls `svc.updateMessage(message, oldGuid: tempGuid)` — the classic outgoing-echo swap.
- Else if the real GUID is already known locally, calls `svc.updateMessage(message)` (in-place refresh, no duplication).
- Else calls `svc.addNewMessage(message)` — covers both genuinely new incoming messages *and* an outgoing echo whose `tempGuid` isn't recognized locally (e.g. sent from a different device), which is pushed in as a new message rather than swapped.
- In all cases, fires `EventDispatcherSvc.emit('new-message', {chatGuid, message})`.

---

### Step 5 — Database Write (via Interface + GlobalIsolate)

**Entry point:** `chat.addMessage(message, {clearNotificationsIfFromMe, attachments})` in `lib/database/io/chat.dart`. This method is documented as a "pure DB operation" — UI-service updates (Steps 7-9) are driven separately by `IncomingMessageHandler`, not by `addMessage()` itself.

**`ChatInterface.addMessageToChat()`** (`lib/services/backend/interfaces/chat_interface.dart`):

- Packs arguments into a `Map<String, dynamic>` (all values must be primitive — no ObjectBox entities cross the isolate boundary)
- **If already inside an isolate** (`isIsolate == true`): calls `ChatActions.addMessageToChat(data)` directly
- **If on the main thread:** dispatches to `GlobalIsolate.send(IsolateRequestType.addMessageToChat, data)` and awaits the response
- After the isolate returns `{ messageId: int?, isNewer: bool }`, hydrates the result: `Database.messages.get(messageId)` → full `Message` object. If that lookup fails (ID null/stale), falls back to `Message.findOne(guid: ...)`, and as a last resort constructs a `Message.fromMap()` directly rather than crashing on a null unwrap.

**`ChatActions.addMessageToChat()`** (`lib/services/backend/actions/chat_actions.dart`) runs inside the isolate:
- Upserts the `Message` record into ObjectBox
- Updates `Chat.latestMessage` pointer if the new message is newer
- Returns a plain map — never ObjectBox entities

Back in `Chat.addMessage()` on the calling side (still a "pure DB" step, not gated on isolate):
- If `isNewer`, links the hydrated message via `setLatestMessage()`, clears `dateDeleted` if set, and — only if the message isn't from this device and `SettingsSvc.settings.unarchiveOnNewMessage` is enabled — unarchives the chat.
- Calls `chat.saveAsync()` unconditionally to persist chat-level field mirroring.
- If `isNewer`, toggles unread status: `toggleHasUnreadAsync(false, ...)` if the message is from this device, `toggleHasUnreadAsync(true, ...)` otherwise.
- If the message is a participant-add/remove event, kicks off `serverSyncParticipantsAsync()` to re-fetch authoritative participant data from the server.

For a temp → real GUID swap, `Message.replaceMessage()` → `MessageInterface.replaceMessage()` follows the same isolate routing pattern and atomically updates the GUID on the existing record.

**Key files:**
- `lib/database/io/chat.dart` — `addMessage()`
- `lib/services/backend/interfaces/chat_interface.dart` — `addMessageToChat()`
- `lib/services/backend/actions/chat_actions.dart` — `addMessageToChat()` (runs in isolate)
- `lib/database/io/message.dart` — `replaceMessage()`
- `lib/services/backend/interfaces/message_interface.dart` — `replaceMessage()`

---

### Step 6 — Unread / Archive State Update

This happens inside `Chat.addMessage()` (see Step 5), not as a separate call from `IncomingMessageHandler`:
- If the new message is **newer** and **not from this device**, and the chat was archived, and `SettingsSvc.settings.unarchiveOnNewMessage` is enabled: `chat.toggleArchivedAsync(false)` — unarchives it automatically. (If that setting is off, an archived chat stays archived even on a new incoming message.)
- If the new message is **newer** and **from this device**: `chat.toggleHasUnreadAsync(false, ...)` — clears the unread badge.
- If the new message is **newer** and **not from this device**: `chat.toggleHasUnreadAsync(true, ...)` — marks the chat as having an unread message. (`IncomingMessageHandler` then immediately clears this back to `false` in-memory if the chat happens to be the currently-active/open chat — see Step 4, new-message step 8.)

These go through `ChatInterface`/`saveAsync()` → ObjectBox in the isolate, same as the message write.

---

### Step 7 — Chat Service State Update (`chats_service.dart`)

**`ChatsSvc.updateChat(Chat updated, {bool override = false, bool immediate = true})`** returns `false` (a no-op) if the app is `headless` or if no `ChatState` exists yet for this chat's GUID — which is why `IncomingMessageHandler` branches to `ChatsSvc.addChat()` for a chat's first-ever message (see Step 4).

When a `ChatState` does exist:
1. Calls `state.updateFromChat(updated)` — updates every changed `Rx*` field via `*Internal()` methods — but only if the chat object actually changed or `override: true` was passed. Each `Obx()` widget watching a field rebuilds independently — a `latestMessage` change does not force the chat title to rebuild.
2. Recomputes whether sort-order-relevant fields changed (`latestMessage` GUID/date, `pinIndex`, `isPinned`). If so, or if `override: true`, calls `_repositionChat()` to re-sort the chat list.

**Key file:** `lib/services/ui/chat/chats_service.dart`

---

### Step 8 — Message Service State Update (`messages_service.dart`)

**`MessagesSvc(chatGuid).updateMessage(Message updated, {String? oldGuid})`:**

1. Finds the existing `Message` in the in-memory `MessageStruct` by `oldGuid` (if swapping) or by `updated.guid`
2. Merges the updated message with the existing one (`updated.mergeWith(existing)`)
3. Finds or creates the `MessageState` for this message
4. Calls `messageState.updateFromMessage(updated)` — pushes new values into all `Rx*` fields
5. **If `oldGuid != null`** (tempGuid → realGuid swap): removes `messageStates[oldGuid]` and inserts `messageStates[realGuid]` pointing to the same state object
6. Sets `messageUpdateTrigger[realGuid]` to the current timestamp — widgets that observe the trigger rather than individual fields are notified to rebuild

**`MessagesSvc(chatGuid).addNewMessage(Message message)`** is the counterpart used for genuinely new messages (see Step 4's `_dispatchNewMessage` three-way branch) — it's a no-op if the GUID is already known to the struct. It funnels into `_handleNewMessage()`, which updates the struct and `MessageState` map and then calls `newFunc` — the callback `MessagesView` registered as `handleNewMessage` (see Step 8b).

**Polls.** `addNewMessage`, `updateMessage` and `removeMessage` also pass each message to `updatePollStateFor`, which applies a poll's states and votes to its `PollState` if the poll is shown in this chat (reading the payload once, there). Votes on any of a poll's states, and a payload a push copy left out, reach the poll this way; nothing watches the database.

**Key file:** `lib/services/ui/message/messages_service.dart`

---

### Step 8b — Message List Gate (`message_list_gate.dart`)

`MessagesView.handleNewMessage` does not insert into the list directly. It submits the insertion to `ConversationViewController.messageListGate`, a per-conversation FIFO gate that `SendAnimation` holds while its bubble is in flight.

The send animation flies a bubble from the text field to the bottom of the message list, and computes its landing target (`_animationBottomOffset`) from the live layout of everything below the list — text field, typing indicator row, smart reply row. A message landing mid-flight inserts into the `SliverAnimatedList`, can trigger smart reply generation, and can shift the typing indicator; each of those moves the target while `AnimatedPositioned` is still animating toward the old one, so the bubble lands short and snaps.

**Gate semantics:**

- **Open (the normal case):** work runs inline, synchronously — identical to not having a gate.
- **Held:** work is queued and replayed in submission order the instant the gate opens. Nothing ever blocks or awaits on it; it cannot delay a send.
- **Held by:** `SendAnimation.send()`, from just before the outgoing text message is queued until `SendLanding` completes the handoff to the painted row (700ms flight + one frame after the row paints visible). Also released by `SendAnimation.dispose()`, and by a watchdog timer (which also calls `SendLanding.abandon()`) if a release is ever lost.

**Bypasses the gate:**

- **Messages this device is sending** (`Message.isSending` — outgoing with a `temp-` GUID). The animation lands *on* the real bubble, so it must already be in the list when the flight ends, and a second send fired mid-animation must never be deferred. Insertion is order-independent — `_applyNewMessage` merges the message in at its sorted position and the list diff derives `insertIndex` — so a bypassing insert and a deferred one produce the same final list regardless of arrival order.
- **`handleUpdatedMessage`** — swaps the row's message object (and, on a tempGuid → realGuid swap, its row key) in place without changing list structure or rebuilding anything, and deferring it would delay the swap that ends the sending state.
- **`handleDeletedMessage`** — deliberately ungated. `retryFailedMessage` calls `removeFunc` immediately followed by `newFunc` on the same message, which by then carries a temp GUID and bypasses; deferring only the removal would invert that pair and drop the retried message from the list.

Also gated: the `typing-indicator` socket event in `action_handler.dart`, and the "Attach recent photo" quick action chip (`quickActions['attach-recent']`) added/removed in `messages_view.dart`, since both live in rows that sit between the list and the text field and feed the same offset calculation.

**Frozen target (the other half of the fix).** The gate stops new events from starting a layout transition mid-flight, but it can't rewind one that was already running when the user hit send — `TypingIndicator` takes ~480ms to settle on hide (280ms paint-only `ScaleTransition`, *then* a 200ms `AnimatedSize` height collapse), so an event landing shortly before the send is still moving the row during the flight. `SendAnimation` therefore snapshots everything below the newest bubble in the list into `_frozenListOffset` when the animation starts and clears it on teardown. The composer's part of the target is `_composerHeight`, the height it's settling at rather than its animating one, read on every frame. Relatedly, `_typingIndicatorOffset` resolves a hidden indicator from `showTypingIndicator` rather than the RenderBox — measuring during the settle tail returns the stale pre-collapse height and would freeze the target ~55px too high.

**With Send Later messages at the bottom.** A message sent now belongs above them, so the bubble would fly over them. Like native Messages, a send first scrolls them out of view below the newest message (`ConversationViewController.scrollForSend()`), and the bubble lands at the bottom as usual. If they're still in view (`scheduledInView`: the chat is too short to scroll that far, or "Scroll to Bottom When Sending Messages" is off), there's no flight and no hold; the new row animates in where it belongs. When one of the hidden ones is sent, canceled or moved, `_keepingNewestInPlace` scrolls so the newest message stays at the bottom.

**Applying the change.** Whatever the event, `MessagesView` works out the rows it wants and hands them to `_setRows`, which diffs them against the current rows by GUID (`pages/handlers/message_list_diff.dart`, like ChatKit's `ChatItemDiff`) and makes only the resulting `insertItem` / `removeItem` calls. Live inserts animate, bulk loads (pagination, search) apply instantly, deletes close the row's gap. Rows that stay get no edit; their content updates reach them through `MessageState`.

**Key files:** `lib/services/ui/chat/message_list_gate.dart`, `lib/app/layouts/conversation_view/pages/messages_view.dart`, `lib/app/layouts/conversation_view/pages/handlers/message_list_diff.dart`, `lib/app/layouts/conversation_view/widgets/message/send_animation.dart`

---

### Step 9 — UI Reactivity (`lib/app/state/`)

`ChatState` and `MessageState` are never written to directly by UI code. The only write path is `*Internal()` methods called by the service layer.

**ChatState observables** that drive UI rebuilds: `isPinned`, `hasUnreadMessage`, `isArchived`, `muteType`, `title`, `displayName`, `subtitle`, `latestMessage`, `textFieldText`, `isActive`, `isAlive`, and others. Each is a separate `Rx*` field.

**MessageState observables**: `guid`, `text`, `dateDelivered`, `dateRead`, `dateEdited`, `error`, `hasReactions`, `associatedMessages`, `isSending`, `isSent`, `hasError`, `isReaction`, and others.

Because each field is its own observable, `Obx()` rebuilds only the widget that reads that specific field. An unread badge update does not re-render the chat title. A delivery timestamp update does not re-render the message bubble text.

---

## Key Files at a Glance

| Step | File | Key Method |
|------|------|-----------|
| Socket | `lib/services/network/socket_service.dart` | `socket.on("new-message", ...)` |
| Event dispatch | `lib/services/backend/action_handler.dart` | `handleEvent()` |
| Queue & dispatch | `lib/services/backend/incoming_message_handler.dart` | `handle()`, `_processNewMessage()`, `_processUpdatedMessage()` |
| Chat DB entry | `lib/database/io/chat.dart` | `addMessage()` |
| Interface (chat) | `lib/services/backend/interfaces/chat_interface.dart` | `addMessageToChat()` |
| Interface (message) | `lib/services/backend/interfaces/message_interface.dart` | `replaceMessage()` |
| Isolate actions | `lib/services/backend/actions/chat_actions.dart` | `addMessageToChat()` (runs in isolate) |
| Chat state update | `lib/services/ui/chat/chats_service.dart` | `updateChat()`, `addChat()`, `updateChatLatestMessage()` |
| Message state update | `lib/services/ui/message/messages_service.dart` | `updateMessage()`, `addNewMessage()` |
| Message list gate | `lib/services/ui/chat/message_list_gate.dart` | `hold()`, `run()`, `release()` |
| List insertion | `lib/app/layouts/conversation_view/pages/messages_view.dart` | `handleNewMessage()` → `_applyNewMessage()` |
| Reactive state | `lib/app/state/chat_state.dart` | `updateFromChat()`, `update*Internal()` |
| Reactive state | `lib/app/state/message_state.dart` | `updateFromMessage()`, `update*Internal()` |
