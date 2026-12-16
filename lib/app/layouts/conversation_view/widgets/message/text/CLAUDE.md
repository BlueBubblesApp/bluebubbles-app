# widgets/message/text/ — Text Bubble Renderer

## Files
| File | Purpose |
|------|---------|
| `desktop_text_selection.dart` | Desktop mouse selection of a bubble's text, its right-click menu, and the hand-off to the message popup |
| `run_text_effects.dart` | Paints Big (5), Small (11), Shake (9), Nod (8, faux bold while moving), and Jitter (10) per line fragment, and Ripple (4), Bloom (6, faux-bold wave), Explode (12, squeeze-and-shake, per-glyph ballistic fly-out, blank, fade back in) per grapheme from paragraph selection boxes without changing layout, semantics, or link hit regions |
| `text_bubble.dart` | Renders the text content for a single message part; handles plain text, rich text (attributed body), mentions, and edit-unsent styling |

## How Text is Rendered
`TextBubble` uses `buildMessageSpans()` immediately, then `buildEnrichedMessageSpans()` for detected entities.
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

## Desktop Text Selection
On desktop `TextBubble` wraps its text in `DesktopTextSelection` (a `SelectionArea`): mouse drag selects, Ctrl+C
copies, and a click outside clears it (Flutter only does that on web, so a `TapRegion` unfocuses the area).
A right-click on the selection shows the platform text menu (Copy, Select All) plus "More Options"; a right-click with
nothing selected, or outside the selection, opens the message popup. The `SelectionArea` wins the right-click gesture
over `MessagePopupHolder`, so the popup is opened through `MessagePopupHolder.popupOpenerOf`. Double-click stays the
holder's (quick tapback or popup), so it doesn't select a word. Swipe-to-reply in `MessagePartWrapper` ignores the
mouse on desktop so it doesn't take the drag. Inside the popup the text is selectable too, with no "More Options".
