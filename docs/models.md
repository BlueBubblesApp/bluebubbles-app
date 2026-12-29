# BlueBubbles App -- Data Models

> Canonical model reference. Consolidates entity and DTO documentation across the unified Drift database and cross-cutting model directories.

---

## Import Rule

Always import domain entities and shared DTOs through `lib/database/models.dart` (which re-exports `lib/database/entities/entities.dart`, `lib/database/extensions/entity_extensions.dart`, platform-conditional non-entity helpers, and `lib/database/global/*`).
Never import legacy ObjectBox entities from `lib/database/io/` — that directory is frozen and read-only for first-launch migration inside `lib/database/migration/objectbox/objectbox_reader_io.dart`.

---

## Domain Entities (`lib/database/entities/`)

Plain Dart classes shared across **Android, Desktop (Windows, Linux), and Web**. They carry **no** ORM/DB annotations and **no** GetX `Rx*` fields. Relations are represented via explicit foreign-key IDs and optional hydrated fields rather than lazy ORM proxies (`ToOne`/`ToMany`).

Persisted in Drift (`lib/database/drift/app_database.dart` — 11 tables, 17 secondary indexes, `messages_fts` FTS5) and accessed exclusively through async repositories in `lib/database/repositories/`.

### Chat (`chat_entity.dart`)

Backed by `chats` table + `chat_handles` and `custom_group_chats` junction tables.

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK -- nullable until inserted |
| `guid` | `String` | Unique server-assigned identifier |
| `chatIdentifier` | `String?` | Indexed iMessage/SMS chat address |
| `isArchived` | `bool?` | -- |
| `muteType` | `String?` | e.g. `mute`, `mute_individuals`, `temporary_mute`, `text_detection` |
| `muteArgs` | `String?` | Args for the mute type (comma-separated individuals/text, or a mute-until timestamp) |
| `isPinned` | `bool?` | -- |
| `pinIndex` | `int?` | Explicit pin order; a pinned chat always has a `pinIndex` and unpinning clears it |
| `hasUnreadMessage` | `bool?` | -- |
| `displayName` | `String?` | Group chat name |
| `autoSendReadReceipts` | `bool?` | Per-chat override of the global setting |
| `autoSendTypingIndicators` | `bool?` | Per-chat override of the global setting |
| `textFieldText` | `String?` | Persisted draft text for the compose field |
| `textFieldRuns` | `String?` | JSON list of the draft's `Run`s over `textFieldText` -- mentions, text styles and effects; null when none |
| `textFieldAttachments` | `List<String>` | Persisted draft attachment paths (JSON-encoded in `chats`) |
| `latestMessageId` / `latestMessage` | `int?` / `Message?` | Explicit FK + optional hydrated latest message |
| `latestMessageDate` | `DateTime?` | Sort-key timestamp for O(1) chat-list ordering (`idx_chats_active_order`) |
| `dateDeleted` | `DateTime?` | -- |
| `style` | `int?` | `43` = group chat, `45` = one-to-one (see `isGroup`) |
| `lockChatName` / `lockChatIcon` | `bool` | -- |
| `lastReadMessageGuid` | `String?` | -- |
| `customThemeLight` / `customThemeDark` | `String?` | -- |
| `customAvatarPath` / `customBackgroundPath` | `String?` | Plain fields (UI reactivity lives in `ChatState`) |
| `wallpaperType` | `String?` | `ChatWallpaperType.name` -- `"none"`, `"image"`, or `"dynamic"` |
| `dynamicWallpaperId` / `dynamicWallpaperConfig` | `String?` | Selected dynamic wallpaper ID and JSON-encoded config map |
| `knownGroupPhotoGuid` | `String?` | Group photo (`groupPhotoGuid`) this app last showed an event for; written only when a group-photo message is kept |
| `serverGroupPhotoGuid` | `String?` | Transient (not persisted): current group photo from server chat `properties` for comparison |

Explicit relation fields:
- `latestMessageId` / `latestMessage` (`int?` / `Message?`)
- `handles` (`List<Handle>`) -- ordered via `chat_handles.sort_order`; `participants` is a getter/setter alias for `handles`, and `people` deduplicates `handles` to one per address
- `customGroupIds` (`List<int>`) -- IDs of `CustomGroup`s containing this chat (`custom_group_chats`)

### Message (`message_entity.dart`)

Backed by `messages` table + `messages_fts` external-content FTS5 virtual table (`text`, `subject`).

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK |
| `originalROWID` | `int?` | Server-side ROWID, preserved across GUID swaps (`idx_messages_original_rowid`) |
| `guid` | `String?` | Unique server GUID (temp outgoing GUIDs start with `temp-`) |
| `chatId` / `chat` | `int?` / `Chat?` | Explicit FK (`chat_id`) + optional hydrated owning chat |
| `handleFk` / `handle` | `int?` / `Handle?` | Explicit local FK (`handle_fk`, indexed) + optional hydrated sender handle |
| `handleId` | `int?` | Server-side sender handle ROWID |
| `otherHandle` | `int?` | Secondary handle for participant-add/remove group events |
| `text` | `String?` | Plain text body (indexed in `messages_fts`) |
| `subject` | `String?` | Message subject (indexed in `messages_fts`) |
| `country` | `String?` | -- |
| `dateCreated` | `DateTime?` | Indexed via `idx_messages_chat_timeline` |
| `isFromMe` | `bool?` | -- |
| `hasDdResults` | `bool?` | Has data detector results (links, phone numbers) |
| `datePlayed` | `DateTime?` | Audio message played timestamp |
| `hasEffectPlayed` | `bool` | Sticky flag so send effects play at most once |
| `itemType` | `int?` | Group-event type (name change, photo change, participant add/remove, location, kept-audio, FaceTime, ...) |
| `groupTitle` | `String?` | -- |
| `groupActionType` | `int?` | -- |
| `balloonBundleId` | `String?` | iMessage app / interactive-message identifier |
| `associatedMessageGuid` / `associatedMessagePart` / `associatedMessageType` | `String?` / `int?` / `String?` | Reaction/reply/app-session linkage (`idx_messages_associated_guid`) |
| `associatedMessageEmoji` | `String?` | Emoji of an emoji tapback (type 2006/3006) |
| `expressiveSendStyleId` | `String?` | -- |
| `scheduleType` / `scheduleState` | `int?` | Apple's Send Later (`idx_messages_schedule_type`): `scheduleType == 2` while unsent; `scheduleState` 1 accepted, 2 waiting, 3 going out, 4 refused. Null on ordinary and sent messages. While set, `dateCreated` is when it is due. Read through `isSendLater` / `isPendingSendLater` / `isRefusedSendLater` and merged via `scheduleUpdateFrom()` (`ScheduleUpdate`) |
| `hasAttachments` / `hasReactions` | `bool` | -- |
| `dateDeleted` | `DateTime?` | -- |
| `metadata` | `Map<String, dynamic>?` | JSON-encoded in `messages.metadata_json` via Drift mappers |
| `threadOriginatorGuid` / `threadOriginatorPart` | `String?` | Reply-thread linkage (`idx_messages_thread_originator`) |
| `bigEmoji` | `bool?` | -- |
| `attributedBody` | `List<AttributedBody>` | JSON-encoded in `messages.attributed_body_json` |
| `messageSummaryInfo` | `List<MessageSummaryInfo>` | JSON-encoded in `messages.message_summary_info_json` |
| `payloadData` | `PayloadData?` | JSON-encoded in `messages.payload_data_json` |
| `hasApplePayloadData` | `bool` | -- |
| `wasDeliveredQuietly` / `didNotifyRecipient` | `bool` | -- |
| `isBookmarked` | `bool` | Partial index `idx_messages_bookmarked` |
| `error` / `errorMessage` | `int` / `String?` | Plain fields (`0` = no error; UI reactivity lives in `MessageState`) |
| `dateRead` / `dateDelivered` / `dateEdited` | `DateTime?` | Plain fields (UI reactivity lives in `MessageState`) |
| `isDelivered` | `bool` | Getter returns `true` when `dateDelivered != null` or flag is set |

Explicit relation fields:
- `chatId` / `chat` (`int?` / `Chat?`)
- `handleFk` / `handle` (`int?` / `Handle?`)
- `attachments` (`List<Attachment>`) -- hydrated by `MessageRepo` / `AttachmentRepo`
- `associatedMessages` (`List<Message>`) -- reactions/stickers/associated messages hydrated on demand

### Attachment (`attachment_entity.dart`)

Backed by `attachments` table (`idx_attachments_message`, partial `idx_attachments_mime`).

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK |
| `originalROWID` | `int?` | Server-side ROWID |
| `guid` | `String?` | Unique server GUID |
| `messageId` / `message` | `int?` / `Message?` | Explicit FK (`message_id`, `ON DELETE CASCADE`) + optional hydrated parent message |
| `uti` | `String?` | Uniform Type Identifier (e.g. `public.jpeg`) |
| `mimeType` | `String?` | MIME type |
| `isOutgoing` | `bool?` | -- |
| `transferName` | `String?` | Original filename |
| `totalBytes` | `int?` | File size |
| `height` / `width` | `int?` | Pixel dimensions (see `displayWidth`/`displayHeight` for EXIF-orientation-aware size) |
| `bytes` | `Uint8List?` | Transient in-memory payload (never persisted) |
| `webUrl` | `String?` | -- |
| `hasLivePhoto` / `isDownloaded` | `bool` | -- |
| `metadata` | `Map<String, dynamic>?` | JSON-encoded in `attachments.metadata_json` |
| `exif` | `Map<String, dynamic>?` | JSON-encoded in `attachments.exif_json`; `null` = never loaded, `{}` = loaded with no EXIF data |
| `originalGuid` | `String?` | Transient: initial GUID before Apple re-keys an attachment row |
| `stickerPlacement` | `Map<String, dynamic>?` | JSON-encoded in `attachments.sticker_placement_json`; read through `parsedStickerPlacement` (`StickerPlacement.tryParse`) |

### Handle (`handle_entity.dart`)

Backed by `handles` table (`idx_handles_address`, `idx_handles_original_rowid`) + `chat_handles` / `contact_handles` junction tables.

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK |
| `originalROWID` | `int?` | Server-side ROWID |
| `uniqueAddressAndService` | `String` | Unique key synthesized as `"$address/$service"` |
| `address` | `String` | Phone/email -- not unique on its own |
| `formattedAddress` | `String?` | Display-formatted phone number |
| `service` | `String` | `iMessage` or `SMS` |
| `country` | `String?` | ISO country code |
| `defaultEmail` / `defaultPhone` | `String?` | User-chosen default address for a multi-address contact |
| `color` | `String?` | Custom avatar color override |

Explicit relation fields:
- `contacts` (`List<ContactV2>`) -- hydrated from `contact_handles`

### ContactV2 (`contact_v2_entity.dart`)

Backed by `contacts_v2` table + `contact_handles` N:M junction table.

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int` | SQLite PK (`0` until inserted) |
| `displayName` | `String` | Required, non-nullable |
| `nativeContactId` | `String` | Unique device contact ID (or synthesized ID for server-only contacts) |
| `avatarPath` | `String?` | Cached avatar path/key |
| `addresses` | `List<String>` | Normalized (digits-only phone / lowercased email) addresses for matching |
| `isNative` | `bool` | `true` for device native address book; `false` for server-synced contacts |
| `nickname` / `firstName` / `lastName` / `middleName` / `namePrefix` / `nameSuffix` | `String?` | Structured name fields |
| `company` | `String?` | -- |
| `phoneNumbers` | `List<ContactPhone>` | Labeled `{number, label}` value objects (JSON-encoded in `contacts_v2`) |
| `emailAddresses` | `List<ContactEmail>` | Labeled `{address, label}` value objects (JSON-encoded in `contacts_v2`) |

Explicit relation fields:
- `handleIds` (`List<int>`) and `handles` (`List<Handle>`) -- N:M via `contact_handles`

### CustomGroup (`custom_group_entity.dart`)

Backed by `custom_groups` table + `custom_group_chats` N:M junction table.

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK |
| `name` | `String` | User-defined filter group name |
| `sortOrder` | `int` | Manual display order in settings/tabs (lowest first) |
| `showUnreadBadge` | `bool` | Whether the group filter chip displays an unread count badge (default `true`) |
| `chatIds` / `chats` | `List<int>` / `List<Chat>` | Explicit FK IDs and optional hydrated chats via `custom_group_chats` |

### ThemeStruct (`theme_entity.dart`)

Backed by `themes` table (`name` unique).

| Field | Type | Notes |
|-------|------|-------|
| `id` | `int?` | SQLite PK |
| `name` | `String` | Unique theme name |
| `gradientBg` | `bool` | -- |
| `googleFont` | `String?` | Font family name (defaults to `'Default'`) |
| `data` | `ThemeData` | Persisted as JSON via `dbThemeData` (`themeDataToJson` / `themeDataFromJson`) |

> **Deprecated theme classes removed:** Legacy ObjectBox classes `ThemeObject` and `ThemeEntry` are not part of `lib/database/entities/` or the Drift schema and are skipped during ObjectBox → Drift migration. They exist only inside the frozen read-only `lib/database/io/` directory for legacy store reading.

### FCMData (`fcm_data_entity.dart`)

Backed by `fcm_data` table. Stores Firebase project/API config (`id`, `projectID`, `storageBucket`, `apiKey`, `firebaseURL`, `clientID`, `applicationID`) persisted per device.

### Entity Runtime Extensions & Non-Entity Helpers

| File | Purpose |
|------|---------|
| `lib/database/extensions/entity_extensions.dart` | Service-dependent helpers kept out of `entities/` so domain models stay pure Dart (`AttachmentRuntimeExtensions`, `MessageRuntimeExtensions`, `ChatRuntimeExtensions`) |
| `lib/database/io/launch_at_startup.dart` / `html/launch_at_startup.dart` | Not a data model -- desktop autostart wrapper (no-op stub on Web) |
| `lib/database/io/klipy.dart` | Not a data model -- placeholder `KLIPY_API_KEY` |

---

## Drift & Repository Conventions

- **Tables**: defined in `lib/database/drift/tables/` and registered on `@DriftDatabase` in `lib/database/drift/app_database.dart`. After any table edit, run `dart run build_runner build --delete-conflicting-outputs`.
- **Mappers**: convert between generated Drift `*Row`/`*Companion` classes and plain entities in `lib/database/repositories/mappers/` (`messaging_mappers.dart`, `people_config_mappers.dart`) using the JSON/epoch codecs in `lib/database/drift/converters/json_converters.dart`.
- **Repositories**: all DB reads/writes go through the 9 async GetIt singletons (`ChatRepo`, `MessageRepo`, `AttachmentRepo`, `HandleRepo`, `ContactRepo`, `CustomGroupRepo`, `ThemeRepo`, `FcmRepo`, `StatsRepo`).
- **Transactions & FTS5**: wrap multi-table mutations in `db.transaction(() async { ... })`, batch bulk writes with `batch(...)`, and sanitize user search strings with `sanitizeFts5Query()` before querying `messages_fts`.

---

## Global DTOs (`lib/database/global/`)

Plain Dart classes safe on all platforms. All implement `fromMap`/`toMap`.

### Settings (`settings.dart`)

50+ `Rx*` fields representing every user-configurable preference. Single source of truth for all app settings.

Read: `SettingsSvc.settings.someFlag.value`
Write: set value then `await SettingsSvc.saveSettings()`

Adding a new setting: add an `Rx*` field to `settings.dart`, persist in `toMap()`/`fromMap()`, then add a UI tile in `lib/app/layouts/settings/`.

### Message Content

| File | Purpose |
|------|---------|
| `message_part.dart` | One content chunk in a multi-part message (text, attachment, mention) |
| `attributed_body.dart` | Rich text metadata: bold, italic, mention, link, inline attachment |
| `message_summary_info.dart` | Reply/thread preview metadata shown in message bubbles |
| `chat_messages.dart` | In-memory chat to message list mapping used by MessagesService |

### Server Communication

| File | Purpose |
|------|---------|
| `payload_data.dart` | URL preview + iMessage app data wrapper |
| `server_payload.dart` | Server event envelope -- wraps action payloads from socket |
| `queue_items.dart` | Typed outgoing message queue models (`OutgoingQueueItem`, `OutgoingMessage`, `OutgoingReaction`, `OutgoingAttachment`, `OutgoingMultipartMessage`) |
| `scheduled_message.dart` | Scheduled send DTO -- nested Payload + Schedule objects |

### Contact & Location

| File | Purpose |
|------|---------|
| `apple_location.dart` | Apple Maps coordinate + label model |
| `findmy_friend.dart` | Find My friend location and status model |
| `findmy_device.dart` | Find My device location and battery model |

### Media & Files

| File | Purpose |
|------|---------|
| `platform_file.dart` | Cross-platform file abstraction for attachment send/receive |
| `async_image_input.dart` | Async image loading input wrapper for lazy avatar loading |

### Theme & Misc

| File | Purpose |
|------|---------|
| `theme_colors.dart` | Color palette DTO for custom theme storage |
| `isolate.dart` | Isolate communication marker type (used for request routing) |

---

## Cross-Cutting Models (`lib/models/`)

Pure data classes used across multiple layers. Safe across isolate boundaries and all platforms.

Barrel: `lib/models/models.dart`

| File | Purpose |
|------|---------|
| `app_update_info.dart` | App version check result (latest version, download URL) |
| `attachment_upload_progress.dart` | Upload progress tracking state for an attachment send |
| `chat_sync_page.dart` | Pagination cursor for chat sync requests |
| `contact_search_result.dart` | A single result from a contact search query |
| `dispatched_event.dart` | Event envelope used by EventDispatcherSvc |
| `facetime.dart` | FaceTime call metadata DTO |
| `fcm_data_info.dart` | Firebase Cloud Messaging token + device info DTO |
| `genmoji.dart` | Genmoji asset metadata DTO |
| `handle_audit_result.dart` | Handle consistency audit result DTO |
| `handle_lookup_key.dart` | Composite key (address + service) for handle deduplication |
| `handle_sync_page.dart` | Pagination cursor for handle sync requests |
| `library_sticker.dart` | Sticker library entry DTO |
| `location_attachment_data.dart` | Parsed location payload from a location message |
| `message_receipt_info.dart` | Delivered/read receipt metadata for a message |
| `message_reply_context.dart` | Context for a reply thread entry (parent GUID, part index) |
| `message_save_result.dart` | Result returned by message save action (id, status) |
| `message_update_event.dart` | Carries field diffs for a message update notification |
| `parsed_log_entry.dart` | Parsed structure of a single log file line |
| `poll.dart` | iMessage poll DTO |
| `server_details.dart` | Server version, OS, build info from `/server/info` endpoint |
| `server_update_info.dart` | Server update availability info |
| `shared_name_and_photo.dart` | Shared Name & Photo profile payload DTO |
| `sticker_placement.dart` | Parsed sticker placement coordinates (`xScalar`, `yScalar`, `scale`, `rotation`, `parentPreviewWidth`) |
| `storage_analysis.dart` | Storage usage breakdown DTO returned by storage analysis |
| `text_entity_match.dart` | A matched text entity (phone, email, URL) from ML Kit |
| `theme_pair.dart` | Light + dark `ThemeData` pair for a named theme |

Rules: no `Rx*` fields, no DB annotations, no GetX.
