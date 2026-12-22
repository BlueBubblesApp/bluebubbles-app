# widgets/message/ — Message Rendering (54+ files)

A message renders as a composition of specialized sub-widgets.

## Component Routing
| Directory | Renders | Details |
|-----------|---------|---------|
| `message_holder/` | Outer bubble, alignment, tail, sender name | → CLAUDE.md inside |
| `text/` | Text content inside bubble | |
| `attachment/` | Images, video, audio, stickers, contact cards | → CLAUDE.md inside |
| `reaction/` | Tapback emoji display and picker | → CLAUDE.md inside |
| `reply/` | Quoted reply bubble and reply line | → CLAUDE.md inside |
| `timestamp/` | Delivery status, read receipts, date separators | → CLAUDE.md inside |
| `typing/` | Typing indicator | |
| `popup/` | Long-press context menu / action sheet | → CLAUDE.md inside |
| `interactive/` | Apple Pay, Game Pigeon, URL previews, maps, embedded media | → CLAUDE.md inside |
| `chat_event/` | System messages (member added, subject changed) | |
| `misc/` | Message editing, selection, swipe-to-reply dispatcher, bubble effect overlay (`bubble_effects.dart`) | → CLAUDE.md inside |
| `parts/` | Per-part-type renderers (a message can have multiple parts) | |
| `shared/` | Shared utilities across message widgets | |

## Row Spacing

The gap between message rows is decided by `shared/transcript_spacing.dart` (`TranscriptSpacing.above(message,
older)`) from both rows at once, and applied by each list that renders `MessageHolder` (`messages_view.dart`,
`reply_thread_popup.dart`, `conversation_peek_view.dart`) as top padding on the row. `MessageHolder` must not pad
itself against its neighbours. Lists that paint thread lines pass `threadLines: true` for the extra room hooks need.
Spacing *inside* a row (parts, sender name, properties, delivered label) still lives in `MessageHolder`.

Gaps only go above a row, never below: the send animation's landing target (`send_animation.dart`,
`_animationBottomOffset`) is measured from the composer to the bottom edge of the list, which is the bottom of the
newest row. The outgoing insert animation keeps a sent row at opacity 0 until 90% through; `ThreadLineAnchor` treats a
row as not there yet while it fades in, so a thread hook doesn't appear before the bubble it points at.

## Transcript Metrics

Every measurement that has to line up across message widgets (list edge inset, avatar size / column / inset, tail
gutter, max bubble width, part spacing, label insets, row gaps, thread line geometry) lives in
`shared/transcript_metrics.dart`, one instance per skin (`TranscriptMetrics.current`), like native Messages'
`CKUIBehavior`. Read numbers from it instead of writing literals; the avatar inset in particular is
`metrics.avatarInset(showAvatars:, avatarScale:)` everywhere. Padding internal to one component (inside a bubble, a
chip, a popup) stays local.

## Bubble Shape

A bubble's shape (side, tail, tightened corners between parts, skin) is a `BubbleStyle`
(`shared/bubble_style.dart`), like native Messages' `CKBalloonDescriptor_t`. Message bubbles get it from
`BubbleStyle.forPart(state, part, newer:)`, which holds the rules: tail where a sender's group ends (`endsGroup`, also
where the avatar goes), no tail on wallet passes, tightened corners between parts on Material / Samsung (`tightensTop` /
`tightensBottom`). `MessageHolder` computes one per displayed part and hands it to every clip and effect for that part.
`TailClipper` / `TailPainter` take a style and draw `BubbleStyle.outline`; previews and pickers build one with
`BubbleStyle.current(...)`. Don't re-derive tail or corner rules at a call site.

A bubble's colour is a separate `BubbleFill` (`shared/bubble_fill.dart`), so a colour change repaints without
reclipping. `BubbleFill.forPart(context, state, selected:)` holds the text-bubble rules: sent colour per iMessage /
SMS, darker while sending; the theme's received colour, or the sender's colorful-bubbles gradient (and the text colour
that goes with it); the Material / Samsung selection highlight; no fill for big emoji. Quoted previews, interactive
cards, tapbacks and the span builder use its statics (`receivedColor`, `receivedColorOf`, `senderColors`,
`defaultTextColor`) rather than reading `BubbleColors` themselves. They read reactive settings and contact colours,
so call them inside an `Obx`. Sent tapbacks and quoted previews still use `colorScheme.primary`, which the
conversation view sets to the chat's bubble colour.

## Message Clones

`MessagePopup` re-renders the bubble it was opened from against the **same** `MessageState`, so
while the popup is open there are two complete copies of every widget in that message — each with
its own state and its own listeners on the shared observables. Anything that reacts to a shared
signal by *doing work* (rather than just drawing) must check
`MessageCloneScope.of(context)` in `initState` and skip subscribing, or the work runs twice.
`previewRefreshKey` is the case this was built for: "Refresh Preview" is dispatched before the
popup closes, so both listeners fire.

See `shared/message_clone_scope.dart`.

## Related
- Reactive state: `lib/app/state/message_state.dart`
- DB model: `lib/database/io/message.dart`
- Animations: `lib/app/animations/`
- Full-screen send effect overlay + picker (balloon, confetti, etc.): sibling directory `conversation_view/widgets/effects/` → `CLAUDE.md` inside
- Popup action handlers: `popup/actions/` (menu behavior extracted from `popup/message_popup.dart`)
