# attachment/ — Attachment Renderers

Renders all non-text media inside message bubbles. Entry point: `AttachmentHolder`, which dispatches to the appropriate renderer based on MIME type.

Multi-attachment **collections** live in `collections/` → [CLAUDE.md](collections/CLAUDE.md).

## Files

| File | Purpose |
|------|---------|
| `attachment_holder.dart` | **Entry point** — MIME type dispatcher; manages download state |
| `image_viewer.dart` | Images with tap-to-fullscreen gesture |
| `video_player.dart` | Video playback with custom controls |
| `audio_player.dart` | Audio playback with progress bar |
| `contact_card.dart` | Contact / vCard display |
| `sticker_holder.dart` | Sticker rendering (full-size emoji-like overlays) |
| `other_file.dart` | Generic file display for docs, archives, APKs, etc. |
| `live_photo_mixin.dart` | Mixin for handling Live Photo metadata |
| `collections/` | Multi-attachment collage / stack / grid → CLAUDE.md |
| `parts/` | Per-transfer-state renderers for a single attachment slot → CLAUDE.md |

## Key Patterns

**Download state**: `AttachmentHolder` holds an `Rx<dynamic> content` that is `null` until downloaded. Observes `AttachmentDownloadController` for progress updates. Auto-download is gated by `AttachmentsSvc.canAutoDownload()`.

**Sending pictures**: a picture being sent is drawn from its upload copy by the same `ResolvedFileContent` /
`ImageViewer` that draws it once sent (`AttachmentHolder._displayFile`), under an `UploadOverlay`. When the send is
confirmed the file moves to the confirmed attachment's folder; `ImageViewer` keeps its last frame up until the moved
file has loaded. See `../CLAUDE.md` → Send Confirmation.

**`fill`**: When true, cover-expands into a parent-fixed frame and skips standalone bubble chrome. Collection parents own clip/shadow — see [collections/CLAUDE.md](collections/CLAUDE.md). Collection-specific behavior (fullscreen paging, gallery button) comes from `MediaCollectionScope`, not from extra params.

**Controller**: Extends `CustomStateful<MessageWidgetController>`. Always set `forceDelete = false` in `initState()` — the message list owns the controller lifecycle.

**Fullscreen**: Tap on `ImageViewer` or `VideoPlayer` pushes `FullscreenMedia` via `NavigationSvc`. See `lib/app/layouts/fullscreen_media/CLAUDE.md`.

## Adding a New Attachment Type

1. Add the MIME type check to `attachment_holder.dart`'s dispatcher.
2. Create `my_type_renderer.dart` in this directory.
3. The renderer receives the `Attachment` object and optionally a download `content` callback.

## Stickers vs Attachments

Stickers (`associatedMessageType == "sticker"`) are **not** routed through `AttachmentHolder`. They are rendered by `StickerObserver` (in `message_holder/`). A sticker whose attachment has a
`stickerPlacement` is drawn where its sender put it, filling the bubble's own Stack (one still sending, i.e. just
dropped through `StickerDropTarget`, plays a press-down-and-shimmer "stick"); one without is drawn in a row
above the bubble. Stickers ignore input and shrink away while the message's details menu is open
(`MessageState.showingPopup`).
