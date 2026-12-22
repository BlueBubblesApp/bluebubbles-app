# reply/ — Quoted Reply Bubbles & Thread UI

Displays reply threading: the quoted preview above a message and the thread connector lines (iOS only).

## Files

| File | Purpose |
|------|---------|
| `reply_bubble.dart` | Quoted reply preview widget (shows target message's text/attachment snippet) |
| `thread_lines.dart` | `ThreadLines` — which rows form a thread run (pure functions over message data); line measurements are in `shared/transcript_metrics.dart` |
| `thread_line_sliver.dart` | `ThreadLineSliver` (paints every thread line for the list) and `ThreadLineAnchor` (marks a bubble / preview for it) |
| `reply_thread_popup.dart` | Full-screen modal showing all messages in a reply thread |

## How `ReplyBubble` Works

- Resolves the quoted part via `MessageState.partById` (message-part id, not list index).
- Which message is quoted can change while the row stays (with "replies to previous message", a sent reply quotes
  the reply before it, found by date even while it's still sending). `ReplyBubble` follows its `MessageStateScope`
  and `ReplyBubbleSection` keys it by the quoted GUID, so it never shows one message with another's avatar.
- Shows: sender name, content snippet (text or attachment icon), and a mini attachment thumbnail if applicable.
- Tap → opens the reply thread for the resolved part (`showReplyThread`).

## Thread Lines (iOS)

Modelled on native Messages: rows never paint or pad for the line.

- `ThreadLineSliver` wraps the message list's `SliverAnimatedList` in `messages_view.dart` and paints one path per
  run behind the rows: upper bracket / loop / lower bracket hooks toward sent members, a straight line through
  received ones, extended to the edge when the run continues off-screen.
- The line stops `TranscriptMetrics.threadBubbleGap` short of every received bubble (`threadPreviewGap` for a quoted
  preview) it runs into or out of, measured from the bubble's edge where the lane crosses its rounded corner, not
  from the anchor's box (a preview's box has `ReplyBubble.iosPreviewPadding` around its bubble). Bubbles too close
  together for a visible piece of line between them aren't joined, so a quoted preview gets
  `TranscriptMetrics.threadPreviewSpace` of extra room below it to always leave a piece of line to its reply.
- `MessagePartRow` wraps each part's full-width box (inside the avatar inset) and the iOS quoted preview in a
  `ThreadLineAnchor`. Anchors only report geometry + message; outside a `ThreadLineSliver` (popup clones, the
  reply thread view) they do nothing.
- Which rows join is `ThreadLines.joinsAbove(message, older)`: a reply joins the row above when it doesn't show a
  quoted preview (`Message.showUpperMessage`) — the same rule that decides the preview, so they can't disagree.
- A row still fading in (the outgoing insert animation) isn't connected yet: the run ends at the row above until
  the new bubble is visible, so a sent reply's hook doesn't point at empty space while the send bubble is in flight.
- The sliver caches the path between frames: while only scrolling, it shifts the last path instead of rebuilding
  it. Anything that changes the rows in a run (an anchor added, removed, resized, its row moved or resized, a fade
  completing) invalidates it via `_anchorsChanged` or the layout key, so new geometry inputs must be reflected there.
- Sent rows slide aside with the iOS timestamp drawer by a paint-only translation; received rows stay. Anchor
  positions include the slide, so while the drawer moves the path is rebuilt (only while a line is showing) and the
  hooks to sent bubbles stretch with them.
- Rows also move on their own while settling after a scroll (`TranscriptDynamics`). Anchor positions include that
  offset, so while rows settle the path is rebuilt every frame (only while a line is showing) instead of shifted.
- Labels the line passes through (sender name, "N Replies" / "Edited", the delivered / received label) get `TranscriptMetrics.threadLabelInset` via
  `labelInsetAbove` / `labelInsetBelow`. That's the only thing a row decides about the line.

## Thread Popup

`ReplyThreadPopup` is a bottom sheet / modal that shows all messages with the same `threadOriginatorGuid`. Opened from `MessageProperties` when the user taps the reply-count badge.

## Placement in MessagePartRow

`ReplyBubbleSection` (in `message_holder/`) positions the reply bubble:
- **iOS**: above the message bubble
- **Material**: inline as part of the column (slightly indented)
