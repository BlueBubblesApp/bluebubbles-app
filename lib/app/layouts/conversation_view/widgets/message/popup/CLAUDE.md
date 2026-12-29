# popup/ — Long-Press Context Menu

Handles the action sheet / context menu shown when the user long-presses (or right-clicks on desktop) a message bubble.

## Files

| File | Purpose |
|------|---------|
| `message_popup_holder.dart` | `GestureDetector` wrapper inside message bubbles; triggers popup presentation |
| `message_popup.dart` | Core popup composition: which actions show, and in what order |
| `message_hover_bar.dart` | `MessageHoverBar`: desktop bar of quick actions beside a message while the mouse is on its bubble (after Discord's). Runs `actions/*.dart` with a `popDetails` that does nothing. Hidden while scrolling; `Settings.hoverActions` is the order: the first 3 show (6 without quick tapbacks; Edit in Reply's place), Shift shows the rest; `Settings.hoverBar` turns it off. Delete and Undo Send ask first |
| `message_action_rules.dart` | `MessageActionRules`: when a message can be tapped back, replied to, saved, edited or unsent. Used outside the popup too, so these rules go here, not in `message_popup.dart` |
| `part_tapbacks.dart` | `PartTapbacks`: the tapbacks on one part, which is yours, and sending or taking one back |
| `popup_layout.dart` | `IosPopupLayout` — places the iOS popup's pieces in one layout pass; `splitMenuActions` — which actions a menu shows and which go behind "More..." |
| `message_popup_action_context.dart` | Shared typed context passed to extracted action functions |
| `details_menu_action.dart` | Individual menu action row widget |
| `reaction_picker_clipper.dart` | `CustomClipper` for tapback picker shape |
| `actions/media_actions.dart` | Attachment/media actions (save/open/share/copy/redownload) |
| `actions/text_actions.dart` | Text/link actions (copy text, copy selection, open link) |
| `actions/navigation_actions.dart` | Navigation actions (reply/thread/DM/forward/new conversation) |
| `actions/message_actions.dart` | Message lifecycle actions (edit/unsend/delete/bookmark/remind/info/etc.) |
| `widgets/reaction_details.dart` | Reactions preview widget rendered at top of popup |
| `widgets/hover_bar_parts.dart` | The hover bar's background and buttons, and what fits in it (`HoverBarFit.items`), shared by `message_hover_bar.dart` and its previews in settings |
| `widgets/emoji_tapback_picker.dart` | The tapback row's `+`: an emoji picker, with a Stickers tab (`StickerLibraryView`) where sticker tapbacks are supported. Resolves to a `TapbackPick`; a sticker goes out through `OutgoingMsgHandler.queueStickerTapback`, and your own sticker tapback shows in the tapback row, where tapping it takes it back |

## MessagePopupActionContext Contract

`MessagePopupActionContext` carries the data/dependencies needed by reusable action handlers:
- UI context: `context`, `widthContext`, `popDetails`, `showSnack`
- Message scope: `messageState`, `message`, `part`, `chat`, `service`
- Controller scope: `cvController`
- Capability flags: `serverDetails`, `isEmbeddedMedia`
- Related entities: `dmChat`
- Action metadata: `action`

## How It Works

1. `MessagePopupHolder` triggers `showMessagePopup(...)` from a message bubble.
2. `MessagePopup` computes action availability and ordering in `_allActions`.
3. Each menu action callback builds a `MessagePopupActionContext` and dispatches into `actions/*.dart`.
4. Action functions own behavior; `message_popup.dart` owns layout and the conditions only it needs; the rest are in
   `message_action_rules.dart`.

## Layout (iOS skin)

`IosPopupLayout` (a `MultiChildLayoutDelegate`) places the popup in one layout pass from the pieces' real sizes, like
UIKit's context menu: reaction details at the top, the actions menu at the bottom, the preview just above the menu
(lifted there from the bubble's spot in the list as `_lift` runs) and the tapback picker just above the preview. The
menu is laid out with whatever height the others leave and picks its rows from that (`LayoutBuilder`), all rows one
height (`_menuRowHeight`, which grows with the text size), at most `_maxMenuRows`, the rest behind "More...".

Don't position these pieces from measurements taken after a frame (`GlobalKey` sizes, post-frame `setState`): give the
delegate what it needs instead. Entrance animations are paint-only (`Transform.scale`, fades), so they don't change the
layout. Material / Samsung show the first actions as app bar icons (`_appBarActions`) and the rest in an overflow menu,
split by the same `splitMenuActions`.

## Adding a New Popup Action

1. Add/confirm enum + icon entry in `details_menu_action.dart`.
2. Add a reusable function in the appropriate `actions/*.dart` file (or add a new category file if needed).
3. Wire the callback in `message_popup.dart` using `_buildActionContext(...)`.
4. Add action visibility condition in `_allActions` (in `message_action_rules.dart` if anything outside the popup
   offers the action too) and ensure ordering via `SettingsSvc.settings.detailsMenuActions`.
5. Verify desktop and mobile behavior (availability + navigation/pop semantics).

## Desktop Behavior

On desktop, right-click opens this popup (instead of long-press). `MessagePopupHolder` handles gesture differences for desktop vs mobile.
