# lib/app/state/ — Reactive State Wrappers

These are the bridge between ObjectBox DB entities and the UI.

## Files
- `chat_state.dart` — `ChatState`: reactive wrapper for a `Chat` entity
- `message_state.dart` — `MessageState`: reactive wrapper for a `Message` entity
- `attachment_state.dart` — `AttachmentState`: reactive wrapper for an `Attachment` entity
- `handle_state.dart` — `HandleState`: reactive wrapper for a `Handle` entity, owned by `HandleService`
- `poll_state.dart` — `PollState`: one poll across all its messages (states and votes) as an `Rxn<Poll>`, owned by `MessagesService` (`getOrCreatePollState`) and updated through `MessagesService.updatePollStateFor`
- `chat_state_scope.dart`, `message_state_scope.dart`, `attachment_state_scope.dart` — `InheritedWidget` scopes exposing the corresponding state via `<X>StateScope.of(context)`

## Purpose
ObjectBox entities are heavy (lazy-loaded relations, DB context required). Re-querying the DB on every UI event would be expensive. Instead, `ChatState`/`MessageState`/`AttachmentState` mirror the UI-relevant fields as `Rx*` observables so widgets can rebuild only the sub-tree that cares about a specific field.

## Key Rules
- **Never write to a state object from UI code.** Only `*Internal()` methods may mutate observables.
- `*Internal()` methods are called exclusively by:
  - `ChatsService` (for `ChatState`)
  - `MessagesService` (for `MessageState` and `PollState`)
  - `MessagesService`, `OutgoingMessageHandler`, and `IncomingMessageHandler` (for `AttachmentState`)
- Each `Rx*` field is independent — a badge update does not trigger a title rebuild.

## ChatState Observable Fields
| Field | Type | Driven by |
|-------|------|-----------|
| `isPinned` | `RxBool` | pin/unpin |
| `hasUnreadMessage` | `RxBool` | mark read/unread |
| `isArchived` | `RxBool` | archive |
| `muteType` / `muteArgs` | `RxnString` | mute settings |
| `title` / `displayName` / `subtitle` | `RxnString` | contact name changes |
| `latestMessage` | `Rxn<Message>` | new message received |
| `textFieldText` / `textFieldAttachments` | reactive | draft persistence; `textFieldRuns` (`RxnString`, JSON) holds the draft's runs: mentions, text styles and effects |
| `isActive` / `isAlive` | `RxBool` | lifecycle (conversation open) |
| `isCovered` | `RxBool` | Settings, Find My or an opaque page over the open conversation (`ChatsSvc.setChatCovered`); `isChatActive` is false while it's true |

## MessageState Observable Fields
Key observables: `guid`, `text`, `dateDelivered`, `dateRead`, `dateEdited`, `error`, `hasReactions`, `associatedMessages`, `isSending`, `isSent`, `hasError`, `isReaction`, `scheduleType`, `scheduleState` (read these two through
`isPendingSendLater` / `isRefusedSendLater`; `isSent` is already true while a Send Later message waits).

Send effects are driven through three of them — `playEffectPart` (bubble animation, per part),
`playScreenEffect` (full-screen animation), and `hasEffectPlayed` (persisted "already seen" flag,
shared by both kinds since a message carries exactly one effect). Call `triggerEffect()` to play
whichever kind the message carries. *When* that happens differs: `BubbleEffects` auto-plays every
unplayed bubble effect itself, while `MessagesService.playPendingScreenEffect()` limits screen
effects to the newest unplayed one. Both skip anything older than `effectMaxAge` (72h); invisible
ink is exempt from all of it, since it renders until swiped rather than playing once.

Also owns `attachmentStates: Map<String, AttachmentState>` keyed by attachment GUID.

**Part helpers** — `parts` holds raw message parts keyed by part id (`MessagePart.part`), not list index. Use
`partById`, `isLeadingMessagePart` / `isTrailingMessagePart` and `hasSubjectAbove` rather than comparing `part.part`
against `parts.length`. All of them treat a collapsed media collection (`MessagePart.collapseMediaCollections`) as
covering every raw id in its span. Tightened corners between a message's parts (Material/Samsung) are `BubbleStyle.tightensTop` /
`.tightensBottom` in `conversation_view/widgets/message/shared/bubble_style.dart`, built on these.

`displayParts` is `parts` as rendered (media runs collapsed into collection bubbles). It is memoized on the raw parts
and the flags that affect collapsing, so it returns the same `MessagePart` instances across rebuilds — read it instead
of calling `collapseMediaCollections` in a widget. `tapbacksForBubble` / `stickersForBubble` use its length to decide
whether the message is a single bubble.

## AttachmentState Observable Fields
| Field | Type | Driven by |
|-------|------|-----------|
| `guid` | `RxnString` | temp→real GUID swap |
| `mimeType` / `transferName` / `totalBytes` | `Rxn*` | attachment metadata updates |
| `width` / `height` | `RxnInt` | image property load |
| `isDownloaded` | `RxBool` | download complete / file confirmed on disk |
| `transferState` | `Rx<AttachmentTransferState>` | upload/download lifecycle (see enum) |
| `uploadProgress` | `RxnDouble` | 0.0–1.0 during upload; null otherwise |
| `downloadProgress` | `RxnDouble` | 0.0–1.0 during download; null otherwise |
| `isSending` | `RxBool` | derived: temp GUID + uploading state |
| `hasError` | `RxBool` | derived: transferState == error |

`MessageState.uploadProgress` combines these into one size-weighted value for the message (null when nothing is
uploading). `uploadStartedAt` (a plain field, set and cleared with `transferState`) is when the upload began;
`MessageState.uploadStartedAt` is the earliest among the message's running uploads. `MessageUploadProgress` waits on
it, so a send that finishes quickly never shows a bar.

### AttachmentTransferState enum
`idle` → `uploading` → *(complete)*  
`idle` → `queued` → `downloading` → `processing` → `complete`  
Any state → `error`

## Updating State (correct pattern)
```dart
// In ChatsService, after DB write:
chatState.updateHasUnreadInternal(true);

// In MessagesService, after DB write:
messageState.updateDateReadInternal(DateTime.now());

// Via MessagesService for attachment state (preferred):
msvc.notifyAttachmentUploadStarted(message, attachment);
msvc.notifyAttachmentUploadProgress(msgGuid, attGuid, 0.5);
msvc.notifyAttachmentDownloadStarted(msgGuid, attGuid, downloadController);
msvc.notifyAttachmentDownloadComplete(msgGuid, attGuid);
msvc.notifyAttachmentTransferError(msgGuid, attGuid);
msvc.renameAttachmentState(msgGuid, oldAttGuid, newAttGuid);
```

## Bulk Update
`updateFromChat(Chat)` and `updateFromMessage(Message)` update all fields at once from a freshly fetched DB object.  `updateFromMessage` also calls `_syncAttachmentStates` to reconcile the attachment map.

## Redaction
Both `ChatState` and `MessageState` support `redactFields()` / `unredactFields()` — called by the service layer when the setting changes.

## Where ChatState lives
`ChatsService` owns a `Map<String, ChatState>` keyed by chat GUID. Access via `ChatsSvc.getChatState(guid)`.

## Where MessageState lives
`MessagesService` owns a `Map<String, MessageState>` keyed by message GUID.

## Where AttachmentState lives
Each `AttachmentState` is owned by its parent `MessageState` inside `MessageState.attachmentStates` (keyed by attachment GUID).  Access via:
```dart
final state = controller.messageState?.getAttachmentState(attachmentGuid);
// or via service:
final state = msvc.getAttachmentState(messageGuid, attachmentGuid);
```

`attributedBodyToMessagePart` preserves runs with offsets relative to each part's text, including edit-history parts. Mentions remain run attributes rather than a separate range list. Skipped standalone attachment placeholders do not shift later text runs.
