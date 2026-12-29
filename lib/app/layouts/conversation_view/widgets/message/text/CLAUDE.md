# widgets/message/text/ — Text Bubble Renderer

## Files
| File | Purpose |
|------|---------|
| `run_text_effects.dart` | Paints Big (5), Small (11), Shake (9), Nod (8, faux bold while moving), and Jitter (10) per line fragment, and Ripple (4), Bloom (6, faux-bold wave), Explode (12, squeeze-and-shake, per-glyph ballistic fly-out, blank, fade back in) per grapheme from paragraph selection boxes without changing layout, semantics, or link hit regions |
| `text_bubble.dart` | Renders the text content for a single message part; handles plain text, rich text (attributed body), mentions, and edit-unsent styling |

## How Text is Rendered
`TextBubble` (and the iOS quoted preview) read `messageSpansFor()` in an `Obx`: an `Rx` of the part's spans, built
once per part and style and cached on the part (like native Messages caches a chat item's transcript text). It holds
the pattern-matched spans at once and the enriched ones (ML Kit entities) when extraction finishes. A rebuild with the
same inputs gets the same observable back; one-off renders (send animation, effect picker) still call
`buildMessageSpans()` directly.
Both share `message_run_spans.dart`: split part text at attributed-run and entity boundaries, combine bold,
italic, underline, and strikethrough, and read mentions directly from runs. URL detection remains a fallback.
Emoji fonts are applied per segment; inline Genmoji placeholders are substituted afterward.
Redacted content skips source runs and actions; subject-only rendering omits the body.

## Edit / Unsent States
- Edited messages show strikethrough on the original text part
- Unsent parts show "Unsent" label in muted style

## Related
- Attributed body helper: `lib/helpers/ui/message_run_spans.dart`
- Message part model: `lib/database/global/message_part.dart`
- Parent dispatcher: `../message_holder.dart` → `MessagePartContent`

## Text Selection
Text is selectable only in the iOS popup's copy of the bubble (`MessageCloneScope`), never in the chat, where a drag
swipes to reply. `SwipeToReplyWrapper` turns that swipe off in the copy. Pressing the text stops its effects.
`BubbleTextSelection` gives each `BubbleSelection` to the popup through `BubbleSelectionScope`, and the popup's Copy and
Share rows act on it. The system menu only has its own Copy and Share when those rows are behind "More...". Part of a
message too tall for the popup is out of reach, so on desktop its menu keeps the "Copy Selection" dialog. A copy keeps
its runs through `MentionTextEditingController.rememberPartCopy`.

## Inline Text Effects
`TextBubble` owns one animation controller for supported effect runs. Runs start in text order within each cycle;
cycles repeat while the bubble overlaps its scroll viewport. Scrolling offscreen, disabled tickers, reduced motion,
and redaction stop painting animated text. The controller is disposed with the bubble. These are approximations
of Apple's transforms; IDs come from issue #3447; unknown IDs stay static. Explode scatter is bounded by the bubble clip. Paragraphs with inline widget attachments
(Genmoji) stay static to avoid reparenting their composited layers during repeated paragraph painting.
Emoji glyphs still animate. Echo is a separate screen effect.

Timing reference: Tech Life Unity's native iPhone effect-picker footage
https://www.youtube.com/watch?v=7Om3ktMJcjc, 52–64 seconds. Text size/position traces repeat at about
49 frames / 24 fps (~2.04 seconds). The implementation uses a 2.05-second cycle, a size hold/return,
and a shorter motion burst followed by rest. Received-message timing on current iOS is not independently verified.
Ripple, Bloom, Jitter, and Explode were matched to https://www.youtube.com/shorts/-BWjuKBMEr8 (16–24 s).
Faux bold is shifted overdraw, since a real weight change would re-lay out the paragraph.
