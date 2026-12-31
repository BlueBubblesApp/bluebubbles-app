# conversation_view/pages/ — Top-Level Page Widgets

Two entry-point widgets for the conversation screen.

## Files

| File | Purpose |
|------|---------|
| `conversation_view.dart` | Outer container; sets up `ConversationViewController`, handles routing, manages keyboard/layout |
| `messages_view.dart` | Scrollable message list; owns `CustomScrollView`, loads messages in pages, triggers `MessagesService` |

## Handlers (`handlers/`)
Extracted orchestration logic used by `messages_view.dart` / `conversation_view.dart`:
- `drop_zone_manager.dart` — desktop drag-and-drop file target handling
- `message_animation_orchestrator.dart` — coordinates entrance/highlight animations for messages in the list; the kind (`MessageInsertion`: received, flown to by the send bubble, or sent in place) is fixed at insert and follows a GUID swap
- `message_list_diff.dart` — `MessageListDiff`: the removals / insertions that turn one list of row keys into another
- `message_list_animation_config.dart` — animation timing/curve constants for the message list
- `smart_replies_manager.dart` — fetches and manages Smart Reply suggestion state

## Message List Rows

`MessagesView._messages` (newest first) is changed **only** through `_setRows(next, …)`: handlers compute the rows
they want (`_withAdded` merges messages in at their sorted positions; deletes drop one) and the diff decides the
`SliverAnimatedList` edits. Never call `insertItem` / `removeItem` or mutate `_messages` directly, and don't replace
`_listKey` (that tears down the keep-alive cache); `_setRows` does that itself only when filling an empty list
without animation, past `_maxEdits` (100), or if the list isn't mounted.

- There is one row per displayed part (`_rows`, built by `_rowsOf`), keyed `guid#partId`; a message that draws as
  one piece (`MessageHolder.drawsWhole`) gets one row keyed by its GUID. A message's rows are consecutive, its last
  part first (the list is reversed). The gap above a message goes on its top row only. Part ids are cached per
  message (`_partIds`); `_partsChanged` drops the cache and re-derives the rows when a part row reports that its
  message's parts changed.
- Row keys use the GUID as of the last apply (`_messageGuids` / `_rowKeys`), not `message.guid`: sending and retrying
  rewrite a message's GUID in place. A GUID swap (`handleUpdatedMessage` with `oldGuid`) renames all of the
  message's row keys, their `GlobalKey`s and its animation, so the rows keep their state.
- Content updates (reactions, receipts) never touch the list: rows render from `MessageState`. An update points the
  neighbouring messages' `MessageState.oldMessage` / `newMessage` at the new object, and only edits the list when the
  message's part ids changed.
- A Send Later message sorts by when it's due, so it stays below everything sent until then. `handleUpdatedMessage`'s
  `moved` re-sorts it when its date changes. Use `_newestMessage`, not `_messages.first`, for the newest message that
  was actually sent or received.
- Scrolling to a message targets its top row and highlights all of its rows.
- Older messages load when the reader, or where a fling will come to rest, is within a screen of the oldest loaded
  one (`_loadHistoryIfNeeded`), as native Messages checks a drag's target offset. Scroll updates, the list's size
  changing (`ScrollMetricsNotification`, which also covers a chat too short to scroll) and fling starts
  (`_FlingTargetPhysics`) all check; the loader row at the end only shows that a load is pending. Don't start loads
  from an item builder.
- Structural edits run the item builder for every row shown so far, but a row only rebuilds when one of its `inputs`
  (in the builder) changed, such as its `oldMessage` / `newMessage`. Anything a row reads that isn't reactive has to be
  listed there, or the row keeps showing the old value.

## Relationship
`ConversationView` renders `MessagesView` as its body. `MessagesView` does **not** create the controller — it receives it from the parent via `ConversationViewController`.

## Key Controllers
- `ConversationViewController` (from `lib/services/ui/chat/conversation_view_controller.dart`) — owns text field state, reply context, attachment drafts, scroll position
- `MessagesService` (tagged by chat GUID) — owns the message data and `MessageState` map

## Related
- Full widget tree overview: `../CLAUDE.md` (conversation_view)
- Message rendering: `../widgets/message/CLAUDE.md`
- Text field: `../widgets/text_field/CLAUDE.md`
