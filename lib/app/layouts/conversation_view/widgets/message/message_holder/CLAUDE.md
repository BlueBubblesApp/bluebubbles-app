# message_holder/ — Message Row Composition

`MessagePartRow` (`../message_part_row.dart`) renders one displayed part of a message as one list row, composing
every sub-widget into the final bubble. `MessageHolder` (`../message_holder.dart`) stacks a message's part rows for
lists that show one row per message. See `../CLAUDE.md` → Message Rows.

## Files

| File | Purpose |
|------|---------|
| `../message_part_row.dart` | `MessagePartRow` — one part's row; lives one level up in `widgets/message/` |
| `../message_holder.dart` | `MessageHolder` — a whole message (its part rows stacked, or a collapsed earlier game turn) |
| `message_holder_wrappers.dart` | `SelectModeWrapper` — selection tap, and the tap that shows a message's delivered label |
| `message_holder_reactions.dart` | `ReactionObserver`, `StickerObserver` — isolated Obx scopes for reactions and sticker overlays |
| `message_holder_timestamps.dart` | `SamsungTimestampObserver` — Samsung-only always-visible timestamp widget |
| `message_reactions.dart` | Positioned reaction row (renders above top-left or top-right of bubble) |
| `message_upload_progress.dart` | `MessageUploadProgress` — iOS skin: one upload bar per sent message, under its last bubble by the tail, shown once the upload has run for `MessageUploadProgress.delay` |
| `reply_bubble_section.dart` | Quoted-reply bubble shown above the message (iOS & Material) |

## Layout Structure

`MessagePartRow` assembles this tree (simplified). The gap to the message above is not part of it: the list applies
`TranscriptSpacing.above` to the message's top row (see `../CLAUDE.md` → Row Spacing).

```
TimestampSeparator                ← first part only: large date header between days
TimestampDrawer                   ← iOS: slides a sent row aside while the list is dragged; label on the last part
Row
  SelectCheckbox (if not fromMe)  ← last part; invisible placeholder on the others
  Expanded → Column:
    EditHistoryObserver
    ReplyBubbleSection            ← first part; iOS: above bubble; Material: inline
    MessageSender                 ← group chats only, within 30-min window
    ReactionSpacing
    Stack:
      BubbleEffects               ← send effect animation overlay
      MessagePopupHolder          ← long-press menu trigger
      SwipeToReplyWrapper         ← swipe-right gesture
      TailClipper                 ← ClipPath for bubble tail shape
      MessagePartContent          ← text / attachment / interactive dispatcher
      MessageEditField            ← inline edit input (if editing)
      StickerObserver             ← sticker overlays
      MessageReactions            ← tapback row
    MessageUploadProgress         ← last part, iOS, from me: attachment upload bar
    MessageProperties             ← effect label, reply count, edit indicator
    DeliveredIndicator            ← last part only (sent/delivered/read)
  SelectCheckbox (if fromMe), ErrorIndicator  ← last part; placeholders on the others
```

The delivered label a tap reveals is per message (`ConversationViewController.receiptsShown`), so tapping any part
shows it under the last one.

## Reactivity

Each row's main `Obx()` observes `MessageState`: `isSending`, `hasError`, the parts, `associatedMessageType`. Rows
of the same message share one `MessageState`, so a change to it rebuilds each of that message's visible rows.

Smaller inner widgets use their own `Obx()` scopes to avoid rebuilding the whole row on narrow state changes (e.g.,
only reactions changed).

## Widget Pattern

Both are plain `StatefulWidget`s that resolve their `MessageState` from `MessagesService` in the constructor and keep
themselves alive. Per-part UI data (reply offset, popup / properties `GlobalKey`) lives on `_MessagePartRowState`,
not on `MessageState`.

## Skin Branching

No `ThemeSwitcher` here — message widgets branch inline using the `iOS`, `material`, `samsung` boolean getters from `ThemeHelpers`:
- iOS: reply-thread lines are painted by the list (`reply/thread_line_sliver.dart`); the row only wraps bubbles in `ThreadLineAnchor`
- Material: bubble tails via `TailClipper`
- Samsung: always-visible timestamp via `SamsungTimestampObserver`
