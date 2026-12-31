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
| `shared/` | Shared utilities across message widgets | |

## Message Rows

Like native Messages' per-balloon chat items, the conversation list (`pages/messages_view.dart`) has one row per
displayed part: a `MessagePartRow` (`message_part_row.dart`) keyed `guid#partId`, so a long multi-attachment message
is virtualized part by part and a part can be inserted or removed on its own. Pieces that aren't bubbles ride on a
part row: the date separator on the first part, the delivered label on the last. Message-wide controls (select
checkbox, error indicator) belong to the last part; the other parts lay out an invisible copy
(`Visibility` with `maintainSize`) so every part gets the same width.

`MessageHolder` stacks a message's part rows in one widget. It's used where the list is one row per message (the
reply thread view, the conversation peek) and, in the conversation list, for messages that draw as one piece
(`MessageHolder.drawsWhole`: kept audio, an earlier game turn or poll state). A message can start drawing whole
while it's on screen, when a newer turn supersedes it. Part rows also watch `MessageState.associatedMessageType`, so
the list rebuilds that message's rows as one.

On the iOS skin, dragging the list sideways shows each message's time beside its last part
(`timestamp/timestamp_drawer.dart`). Sent rows slide aside to make room; received rows stay put and their time comes
in over the trailing edge. Rows and labels move with a paint-only translation driven by one animation the list owns
(`ConversationViewController.timestampDrawer`), so a drag repaints rows instead of laying them out again, as native
Messages' transcript drawer only moves its label. `ThreadLineSliver` rebuilds its lines as the sent rows move.

Also on the iOS skin, rows have some give while the list scrolls, as in native Messages ("transcript dynamics",
`shared/transcript_dynamics.dart`): scroll deltas accumulate per display frame, and each message eases toward a lag
behind the scroll that grows with its distance from the finger in logical pixels (none under the thumb, no further
growth past 560 px). The lag is proportional to the scroll speed, capped at 120 px, and never overshoots. Only
multi-part rows of the same message move locked together; consecutive bubbles from one sender stretch individually, as
in native Messages. After the finger lifts, the point the rows give around stays with the content it let go of.
Adjacent runs never close their gap past 2 px (`TranscriptDynamicsItem.gapAbove` is the room they have), and a newly
scrolled-in row takes its nearest live neighbour's offset before its first paint. `MessagesView` wraps each row in a
`TranscriptDynamicsItem` and feeds it scroll steps. A row moves by its layer's transform
(`markNeedsCompositedLayerUpdate`, as `FadeTransition` changes opacity), so settling never rebuilds, lays out or
repaints rows, and the ticker stops once they're at rest. It's off with reduced motion (the app's setting or the
system's), high performance mode and desktop, and it isn't used outside the conversation list.

All rows of a message share its `MessageState`. A part row checks the message's displayed part ids against the ones
the list built it for when it mounts and whenever `MessageState.parts` changes (a GetX `ever` worker, not from
`build`); when they differ (an edit adds a part, an unsend removes one) it asks the list, after the frame, to rebuild
the message's rows once. Rows set `MessageState.built` in `initState`. Keep `build` free of side effects.

## Row Spacing

The gap between messages is decided by `shared/transcript_spacing.dart` (`TranscriptSpacing.above(message,
older)`) from both messages at once, and applied by each list as top padding on the message's top row
(`messages_view.dart`, `reply_thread_popup.dart`, `conversation_peek_view.dart`). Rows must not pad themselves against
their neighbours. Lists that paint thread lines pass `threadLines: true` for the extra room hooks need. Spacing
between a message's parts (and around the sender name, properties, delivered label) lives in `MessagePartRow`.

Gaps only go above a row, never below: the send animation's landing target (`send_animation.dart`,
`_animationBottomOffset`) is measured from the composer to the bottom edge of the list, which is the bottom of the
newest row, plus `TranscriptMetrics.partSpacing` below the bubble inside it; change that spacing through the metric so
the landing follows.

## Send Animation

A sent text message's bubble flies from the composer to its row (`send_animation.dart`), moving as in native Messages
(`shared/send_flight.dart`, `SendFlight`: every function takes the time since the send). The field fills with the
bubble's colour, translucent at first, and its leading edge sweeps toward the trailing one at a steady rate with the
text riding it, until the box is the bubble's width. The bubble then leaves the field, shrinking to about 0.77 of its
size (taller bubbles shrink less), and one slightly underdamped spring carries it to its row and back to full size:
it passes the row by a few percent once, and is at rest 700 ms after the send. Big emoji move the same way with no
fill. The flying bubble is laid out with the same limits and padding as the `TextBubble` it lands on, so its text wraps
the same way throughout.

The row it lands on is in the list from the start (`MessageInsertion.flownTo`,
`pages/handlers/message_animation_orchestrator.dart`): the list makes room for it at once, starting at full speed and
easing out over 390 ms, while `SendLanding` (`services/ui/chat/send_landing.dart`) keeps the row invisible via
`FlownRowVisibility` until the flying bubble reports it has landed. The row then paints visible on the next frame and
reports back in a post-frame callback so the landed bubble is taken down on the following frame with zero gap and no
timed delay. `ThreadLineAnchor` observes `FlownRowVisibility`'s `FadeTransition`, so a thread hook doesn't appear
before the bubble it points at. A sent attachment, or any other message sent from this device with no bubble flying to
it (`SendLanding.isTracking` is false — e.g. Reduce Motion, scrolled up, or a retry), gets
`MessageInsertion.sentInPlace`: its row fades in over the first quarter second where it ends up, anchored to the bottom
of the room the list is making, so a text message sent with it pushes it up as it lands. With Send Later messages in
view nothing flies, and the row slides in like a received one.

## Send Confirmation

When the server confirms a message this device sent, the message keeps its rows: the list renames their keys from the
temp GUID to the real one (`../../pages/CLAUDE.md`) and `MessageState.isSending` turns false. Whatever a row draws
differently while sending has to be a reactive property of widgets that stay mounted, never a different widget or a
wrapper that comes and goes: anything below a change of tree shape is built again from scratch on that frame, and a
picture would blank while it reloads. So:

- the text bubble's darker fill comes from `BubbleFill`, and `TextBubble` eases from one fill to the next;
- `SwipeToReplyWrapper` keeps its detector while swiping is off, with nothing to recognise;
- an attachment's dimming (`SendingOpacityWrapper`, `UploadOverlay`) wraps the same child before and after, and fades
  out;
- a picture is drawn from its upload copy by the viewer that draws it once sent, and that viewer keeps its last frame
  while the file, moved to the confirmed attachment's folder, loads again (`attachment/CLAUDE.md`).

Video and other files still have a stand-in while they upload (`UploadProgressContent`), which their viewer replaces
when the send is confirmed.

A send that fails keeps its rows the same way, whether or not Messages wrote a row for it (the message takes that
row's GUID). The error button (`ErrorIndicatorObserver`) opens its room over a quarter second, so the bubble slides
aside for it. If the bubble is still flying to its row, the failure reaches the row when the message list gate opens,
after the bubble has landed (`OutgoingMessageHandler._finalizeOutgoingFailure`).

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
`tightensBottom`). `MessagePartRow` computes one for its part and hands it to every clip and effect for that part.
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

A Send Later message that hasn't been sent has a light fill and a dashed edge (`ScheduledBubbleOutline`), both from
`BubbleFill.scheduledOutline`, in the error colour if it was refused. It can't be replied or reacted to, edited or
unsent.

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
