# Drift Unified Web Migration — Callsite & Plugin Audit Inventory

> Generated from `lib/` (excluding `lib/generated/` — **801** Dart source files scanned) in worktree `drift-unified-web`.
> Structured by phase so downstream subagents (Phases 1–6) can read only their target section.

## Executive Summary

| Audit Area | Target Phase | Key Totals |
|---|---|---|
| `lib/database/io/` entities & helpers | Phase 1 | **12** files (**10** `@Entity()`, **2** non-entity helpers); **9** residual `Rx*`/`.obs` fields (Chat: 4, Message: 5) |
| ObjectBox relation ops (`.target`, `.targetId`, `.applyToDb()`) | Phase 1 | **54** files (**151** `.target`, **11** `.targetId`, **6** `.applyToDb()`); plus **7** files / **24** `.hasValue` |
| `Database.*` callsites | Phase 3 | **53** files, **370** references across 8 subsystem groups |
| `IsolateRequestType` enum entries | Phase 3 | **85** total (**61** Retire → Drift repo / direct async, **24** Keep in TaskRunner; **5** have 0 callers) |
| `kIsWeb` & `kIsDesktop` distribution | Phase 5 | `kIsWeb`: **164** files (**559** refs); `kIsDesktop`: **145** files (**504** refs) |
| Web compilation blockers | Phase 6 | **151** unique files importing VM-only stdlib, native DB, desktop, mobile, or legacy web packages; plus **11** broken `models/html/*` conditional exports in `lib/database/models.dart` |

---

## 1. Entity & State Coupling (Phase 1)

### 1.1 `lib/database/io/` Entity Inventory (12 files)

| File | Class(es) & Type | Persisted Fields | Relations (`ToOne` / `ToMany` / `@Backlink`) | Residual `Rx*`/`.obs` | ActiveRecord (`Database.*` / `*Interface`) Methods |
|---|---|---|---|---|---|
| `lib/database/io/attachment.dart` | `Attachment` (`@Entity`) | `id`, `originalROWID`, `guid` (`@Unique` `@Index`), `uti`, `mimeType`, `isOutgoing`, `transferName`, `totalBytes`, `height`, `width`, `webUrl`, `hasLivePhoto`, `isDownloaded`, `dbMetadata` (JSON→`metadata`), `exif` (ObjectBox Flex `Map`), `stickerPlacement` (`@Property`, ObjectBox Flex `Map`). `@Transient`: `bytes`, `originalGuid`, `_pkPass`, `_pkPassParsed`. | `ToOne<Message> message` | None (0) | `AttachmentInterface`: `saveAsync`, `bulkSaveAsync`, `replaceAttachmentAsync` (+ FS rename), `findOneAsync`, `findAsync`, `deleteAsync`. (`Database.*`: 0) |
| `lib/database/io/chat.dart` | `Chat` (`@Entity`) | `id`, `guid` (`@Unique` `@Index`), `chatIdentifier`, `isArchived`, `muteType`, `muteArgs`, `isPinned`, `hasUnreadMessage`, `displayName`, `autoSendReadReceipts`, `autoSendTypingIndicators`, `textFieldText`, `textFieldRuns`, `textFieldAttachments`, `dbOnlyLatestMessageDate`, `dateDeleted`, `style`, `lockChatName`, `lockChatIcon`, `lastReadMessageGuid`, `customThemeLight`, `customThemeDark`, `wallpaperType`, `dynamicWallpaperId`, `dynamicWallpaperConfig`, `knownGroupPhotoGuid`, `customAvatarPath` (via `_customAvatarPath`), `customBackgroundPath` (via `_customBackgroundPath`), `pinIndex` (via `_pinIndex`). `@Transient`: `serverGroupPhotoGuid`, `sendProgress`, `participants`, `_fakeName`. | `ToOne<Message> dbLatestMessage`; `ToMany<Handle> handles`; `@Backlink('chat') ToMany<Message> messages`; `@Backlink('chats') ToMany<CustomGroup> customGroups` | **4**: `_customAvatarPath` (`RxnString`), `_customBackgroundPath` (`RxnString`), `_pinIndex` (`RxnInt`), `sendProgress` (`RxDouble = 0.0.obs`, `@Transient`) | `Database.*` (10): `findLatestMessage`, `getAttachmentsAsync`, `getMessages`, `findOne`, `clearTranscript`. `ChatInterface`: `saveAsync`, `clearNotificationsForPartialRead`, `toggleHasUnreadAsync`, `addMessage`, `serverSyncParticipantsAsync`, `getMessagesAsync`, `toggleAutoTypeAsync`, `getChatsAsync`, `bulkSyncChats`, `clearTranscriptAsync`. Also `setLatestMessage`, `settleLatestMessage`, `changeNameAsync`, `togglePinAsync`, `toggleMuteAsync`, `toggleArchivedAsync`, `toggleAutoReadAsync`, `getIcon`. |
| `lib/database/io/contact_v2.dart` | `ContactV2` (`@Entity`), `ContactPhone`, `ContactEmail` | `id` (`@Id`), `displayName`, `nativeContactId` (`@Unique` `@Index`), `avatarPath`, `addresses`, `nickname`, `firstName`, `lastName`, `middleName`, `namePrefix`, `nameSuffix`, `company`, `isNative`, `dbPhoneNumbers` (JSON→`phoneNumbers`), `dbEmailAddresses` (JSON→`emailAddresses`). `@Transient`: `phoneNumbers`, `emailAddresses`, `_fakeAvatar`. | `ToMany<Handle> handles` | None (0) | None (pure data entity; 0 `Database.*`, 0 `*Interface`) |
| `lib/database/io/custom_group.dart` | `CustomGroup` (`@Entity`) | `id`, `name` (`@Unique` `@Index`), `sortOrder`, `showUnreadBadge`. | `ToMany<Chat> chats` | None (0) | None (pure data entity; 0 `Database.*`, 0 `*Interface`) |
| `lib/database/io/fcm_data.dart` | `FCMData` (`@Entity`) | `id`, `projectID`, `storageBucket`, `apiKey`, `firebaseURL`, `clientID`, `applicationID`. | None | None (0) | `Database.*` (5): `save`, `deleteFcmData`, `getFCM` (also mirrors to `PrefsSvc.firebase` & `SettingsSvc.fcmData`) |
| `lib/database/io/handle.dart` | `Handle` (`@Entity`) | `id`, `originalROWID`, `uniqueAddressAndService` (`@Unique`), `address`, `formattedAddress`, `service`, `country`, `defaultEmail`, `defaultPhone`, `color`. `@Transient`: `_fakeAvatar`. | `@Backlink('handles') ToMany<ContactV2> contactsV2` | None (0) | `Database.*` (10): `save`, `bulkSave`, `delete`, `findOne`, `find`. `HandleInterface`: `saveAsync`, `bulkSaveAsync`, `findOneAsync`, `findAsync`. Wrappers: `updateColor`, `updateDefaultPhone`, `updateDefaultEmail`. |
| `lib/database/io/klipy.dart` | *(non-entity)* `const KLIPY_API_KEY` | None (compile placeholder for native builds) | None | None (0) | None |
| `lib/database/io/launch_at_startup.dart` | `LaunchAtStartup` *(non-entity desktop helper)* | Static `_minimized` only (no persisted fields) | None | None (0) | None (wraps `package:launch_at_startup` & Linux Flatpak `gdbus` / Windows `reg`) |
| `lib/database/io/message.dart` | `Message` (`@Entity`), `enum ScheduleUpdate` | `id`, `originalROWID`, `guid` (`@Unique` `@Index`), `handleId`, `otherHandle`, `text`, `subject`, `country`, `dateCreated` (`@Index`), `isFromMe`, `hasDdResults`, `datePlayed`, `hasEffectPlayed`, `itemType`, `groupTitle`, `groupActionType`, `balloonBundleId`, `associatedMessageGuid` (`@Index`), `associatedMessagePart`, `associatedMessageType`, `associatedMessageEmoji`, `expressiveSendStyleId`, `scheduleType`, `scheduleState`, `hasAttachments`, `hasReactions`, `dateDeleted`, `threadOriginatorGuid`, `threadOriginatorPart`, `bigEmoji`, `hasApplePayloadData`, `wasDeliveredQuietly`, `didNotifyRecipient`, `isBookmarked`, `errorMessage`, `error`/`dateRead`/`dateDelivered`/`isDelivered`/`dateEdited` (via `Rx*` getters/setters), `dbAttributedBody`, `dbMessageSummaryInfo`, `dbPayloadData`, `dbMetadata`. Non-DB/plain: `handle`, `associatedMessages`, `metadata`, `attributedBody`, `messageSummaryInfo`, `payloadData`. | `ToOne<Handle> handleRelation`; `ToOne<Chat> chat`; `@Backlink('message') ToMany<Attachment> dbAttachments` | **5**: `_error` (`RxInt`), `_dateRead` (`Rxn<DateTime>`), `_dateDelivered` (`Rxn<DateTime>`), `_isDelivered` (`RxBool`), `_dateEdited` (`Rxn<DateTime>`) | `Database.*` (9): `save`, `setEffectPlayed`, `findOne`, `findRemovedStickerTapback`, `find`. `MessageInterface`: `saveAsync`, `replaceMessage`, `fetchAssociatedMessages`, `findOneAsync`, `findAsync`, `delete`, `softDelete`, `relinkMessagesToHandle`. Also `setPlayedDate`, `getHandle`, `countForChat` (via `chat.messages.length`), `buildGroupEventText` (calls `Handle.findOne`). |
| `lib/database/io/theme.dart` | `ThemeStruct` (`@Entity`) | `id`, `name` (`@Unique`), `gradientBg`, `googleFont`, `dbThemeData` (JSON→`data: ThemeData`). | None | None (0) | `Database.*` (12): `save`, `delete`, `getLightTheme`, `getDarkTheme`, `findOne`, `resolveByName`, `getThemes`. |
| `lib/database/io/theme_entry.dart` | `ThemeEntry` (`@Entity`, legacy) | `id`, `themeId`, `name`, `isFont`, `fontSize`, `fontWeight`, `dbColor` (hex→`color`). | `ToOne<ThemeObject> themeObject` | None (0) | None |
| `lib/database/io/theme_object.dart` | `ThemeObject` (`@Deprecated`, `@Entity`) | `id`, `name` (`@Unique`), `selectedLightTheme`, `selectedDarkTheme`, `gradientBg`, `previousLightTheme`, `previousDarkTheme`. Non-DB: `data`, `entries`. | `@Backlink('themeObject') ToMany<ThemeEntry> themeEntries` | None (0) | `Database.*` (1): `getThemes` (also `fetchData` reads `this.themeEntries`) |

> **Phase 1 Coupling Note:** `lib/database/io/message.dart` also imports `flutter/material.dart`, `get/get.dart`, and `transcript_metrics.dart` (`getBubbleSize(BuildContext)`). `lib/database/io/handle.dart` and `contact_v2.dart` import `flutter/material.dart` and `dice_bear` for `fakeAvatar` (`Widget`). `lib/database/io/attachment.dart` imports `passkit` and `universal_io` (`File(path)`).

### 1.2 ObjectBox Relation Usage Across `lib/` (excluding `lib/database/html/`)

Total: **54 files** — **151** `.target`, **11** `.targetId`, **6** `.applyToDb()`.

| File | `.target` | `.targetId` | `.applyToDb()` |
|---|---:|---:|---:|
| `lib/app/components/attachment_preview.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_details/attachment_section_type.dart` | 4 | 0 | 0 |
| `lib/app/layouts/conversation_details/widgets/attachments_loader.dart` | 10 | 0 | 0 |
| `lib/app/layouts/conversation_details/widgets/media_gallery_card.dart` | 4 | 0 | 0 |
| `lib/app/layouts/conversation_details/widgets/sections/documents/documents_search_helper.dart` | 2 | 0 | 0 |
| `lib/app/layouts/conversation_details/widgets/sections/locations/locations_section.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_list/pages/search/search_query_helper.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_list/widgets/pin_drag/chat_drag_feedback.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_list/widgets/tile/pinned_conversation_tile.dart` | 2 | 0 | 0 |
| `lib/app/layouts/conversation_list/widgets/tile/pinned_tile_text_bubble.dart` | 4 | 0 | 0 |
| `lib/app/layouts/conversation_view/pages/handlers/smart_replies_manager.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/interactive/open_pigeon_view.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/interactive/poll_bubble.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/interactive/url_preview_controller.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/message_part_row.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/popup/actions/message_actions.dart` | 2 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/popup/actions/navigation_actions.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/popup/message_popup.dart` | 3 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/popup/widgets/reaction_details.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/reaction/reaction.dart` | 3 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart` | 1 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart` | 2 | 0 | 0 |
| `lib/app/layouts/conversation_view/widgets/text_field/reply_holder.dart` | 2 | 0 | 0 |
| `lib/app/layouts/fullscreen_media/fullscreen_image.dart` | 2 | 0 | 0 |
| `lib/app/state/chat_state.dart` | 5 | 0 | 0 |
| `lib/app/state/message_state.dart` | 4 | 0 | 0 |
| `lib/app/wrappers/titlebar_wrapper.dart` | 1 | 0 | 0 |
| `lib/database/io/attachment.dart` | 3 | 0 | 0 |
| `lib/database/io/chat.dart` | 8 | 2 | 0 |
| `lib/database/io/message.dart` | 16 | 1 | 1 |
| `lib/database/migrations/chat_latest_message_migration.dart` | 1 | 0 | 0 |
| `lib/database/migrations/message_handle_relationship_migration.dart` | 1 | 0 | 0 |
| `lib/helpers/backend/sync/sync_helpers.dart` | 1 | 0 | 0 |
| `lib/helpers/network/metadata_helper.dart` | 1 | 0 | 0 |
| `lib/helpers/types/extensions/extensions.dart` | 4 | 0 | 0 |
| `lib/helpers/ui/message_widget_helpers.dart` | 2 | 0 | 0 |
| `lib/models/poll.dart` | 1 | 0 | 0 |
| `lib/services/backend/actions/attachment_actions.dart` | 7 | 0 | 0 |
| `lib/services/backend/actions/chat_actions.dart` | 5 | 1 | 2 |
| `lib/services/backend/actions/custom_group_actions.dart` | 0 | 0 | 1 |
| `lib/services/backend/actions/message_actions.dart` | 6 | 4 | 0 |
| `lib/services/backend/actions/sync_actions.dart` | 4 | 0 | 1 |
| `lib/services/backend/java_dart_interop/method_channel_handlers.dart` | 1 | 0 | 0 |
| `lib/services/backend/notifications/notifications_service.dart` | 2 | 0 | 0 |
| `lib/services/backend/sync/handle_sync_manager.dart` | 0 | 0 | 1 |
| `lib/services/backend/sync/send_later_reconciler.dart` | 1 | 0 | 0 |
| `lib/services/backend/sync/server_v2_migrations.dart` | 2 | 0 | 0 |
| `lib/services/backend/sync/sync_service.dart` | 4 | 0 | 0 |
| `lib/services/network/downloads_service.dart` | 9 | 0 | 0 |
| `lib/services/ui/attachments_service.dart` | 6 | 0 | 0 |
| `lib/services/ui/chat/chat_stats/chat_stats_queries.dart` | 0 | 3 | 0 |
| `lib/services/ui/chat/chats_service.dart` | 1 | 0 | 0 |
| `lib/services/ui/message/messages_service.dart` | 2 | 0 | 0 |
| **Total (54 files)** | **151** | **11** | **6** |

**Excluded non-ObjectBox `.target` hits (verified):**
- `lib/app/animations/fireworks_classes.dart:247` — `required this.target,`
- `lib/services/backend/filesystem/filesystem_service.dart:195` — `final db = (e.target as idb.OpenDBRequest).result;`

**Companion `ToOne.hasValue` checks (7 files, 24 occurrences, excl `database/html/`):**
- `lib/app/layouts/conversation_details/widgets/media_gallery_card.dart` (1)
- `lib/database/io/attachment.dart` (1)
- `lib/database/io/message.dart` (8)
- `lib/services/backend/actions/attachment_actions.dart` (5)
- `lib/services/backend/actions/message_actions.dart` (5)
- `lib/services/backend/actions/sync_actions.dart` (2)
- `lib/services/backend/notifications/notifications_service.dart` (2)

---

## 2. `Database.*` Callsites & Isolate Audit (Phase 3)

### 2.1 Complete `Database.*` Callsites (53 files, 370 references)

| Group | Files | Refs |
|---|---:|---:|
| `lib/services/ui/` | 3 | 10 |
| `lib/services/backend/actions/` | 8 | 139 |
| `lib/services/backend/interfaces/` | 7 | 31 |
| `lib/services/backend/sync/` | 5 | 23 |
| `lib/services/backend/other` | 3 | 13 |
| `lib/app/layouts/ & lib/app/components/` | 16 | 29 |
| `lib/helpers/` | 2 | 14 |
| `lib/database/` | 9 | 111 |
| **Total** | **53** | **370** |

#### `lib/services/ui/` (3 files, 10 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/services/ui/chat/chat_stats/chat_stats_queries.dart` | 5 | `attachments`, `handles`, `messages` |
| `lib/services/ui/chat/chats_service.dart` | 3 | `chats`, `resetMessagingData` |
| `lib/services/ui/contact_service_v2.dart` | 2 | `chats`, `handles` |

#### `lib/services/backend/actions/` (8 files, 139 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/services/backend/actions/attachment_actions.dart` | 21 | `attachments`, `runInTransaction` |
| `lib/services/backend/actions/chat_actions.dart` | 39 | `attachments`, `chats`, `contactsV2`, `handles`, `messages`, `runInTransaction` |
| `lib/services/backend/actions/contact_v2_actions.dart` | 17 | `chats`, `contactsV2`, `handles`, `runInTransaction` |
| `lib/services/backend/actions/custom_group_actions.dart` | 19 | `chats`, `customGroups`, `runInTransaction` |
| `lib/services/backend/actions/handle_actions.dart` | 8 | `handles`, `runInTransaction` |
| `lib/services/backend/actions/message_actions.dart` | 23 | `handles`, `messages`, `runInTransaction` |
| `lib/services/backend/actions/storage_actions.dart` | 4 | `attachments`, `runInTransaction` |
| `lib/services/backend/actions/sync_actions.dart` | 8 | `attachments`, `chats`, `handles`, `messages`, `runInTransaction` |

#### `lib/services/backend/interfaces/` (7 files, 31 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/services/backend/interfaces/attachment_interface.dart` | 4 | `attachments` |
| `lib/services/backend/interfaces/chat_interface.dart` | 6 | `chats`, `handles`, `messages` |
| `lib/services/backend/interfaces/contact_v2_interface.dart` | 4 | `contactsV2` |
| `lib/services/backend/interfaces/custom_group_interface.dart` | 5 | `customGroups` |
| `lib/services/backend/interfaces/handle_interface.dart` | 4 | `handles` |
| `lib/services/backend/interfaces/message_interface.dart` | 5 | `messages` |
| `lib/services/backend/interfaces/sync_interface.dart` | 3 | `chats`, `messages` |

#### `lib/services/backend/sync/` (5 files, 23 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/services/backend/sync/handle_sync_manager.dart` | 3 | `chats`, `handles` |
| `lib/services/backend/sync/incremental_sync_manager.dart` | 2 | `messages`, `runInTransaction` |
| `lib/services/backend/sync/send_later_reconciler.dart` | 1 | `messages` |
| `lib/services/backend/sync/server_v2_migrations.dart` | 15 | `attachments`, `messages`, `runInTransaction` |
| `lib/services/backend/sync/sync_service.dart` | 2 | `messages` |

#### `lib/services/backend/other` (3 files, 13 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/services/backend/filesystem/filesystem_service.dart` | 1 | `reset` |
| `lib/services/backend/java_dart_interop/method_channel_handlers.dart` | 11 | `waitForInit` |
| `lib/services/backend/lifecycle/lifecycle_service.dart` | 1 | `waitForInit` |

#### `lib/app/layouts/ & lib/app/components/` (16 files, 29 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/app/components/attachment_preview.dart` | 2 | `attachments` |
| `lib/app/layouts/chat_creator/chat_creator.dart` | 1 | `chats` |
| `lib/app/layouts/conversation_details/pages/chat_stats/chat_stats_controller.dart` | 1 | `handles` |
| `lib/app/layouts/conversation_details/pages/chat_stats/tabs/chat_stats_content_tab.dart` | 1 | `handles` |
| `lib/app/layouts/conversation_details/pages/chat_stats/tabs/chat_stats_engagement_tab.dart` | 1 | `handles` |
| `lib/app/layouts/conversation_details/pages/chat_stats/tabs/chat_stats_overview_tab.dart` | 1 | `handles` |
| `lib/app/layouts/conversation_details/widgets/sections/links/links_section.dart` | 1 | `messages` |
| `lib/app/layouts/conversation_list/pages/search/search_query_helper.dart` | 2 | `chats`, `messages` |
| `lib/app/layouts/conversation_view/pages/messages_view.dart` | 1 | `messages` |
| `lib/app/layouts/conversation_view/widgets/message/reply/reply_thread_popup.dart` | 1 | `messages` |
| `lib/app/layouts/handle_selector_view/handle_selector_view.dart` | 1 | `handles` |
| `lib/app/layouts/settings/dialogs/old_themes_dialog.dart` | 2 | `themeEntries`, `themeObjects` |
| `lib/app/layouts/settings/pages/misc/handle_audit_panel.dart` | 2 | `handles` |
| `lib/app/layouts/settings/pages/misc/soft_deleted_chats_panel.dart` | 1 | `chats` |
| `lib/app/layouts/settings/pages/server/server_management_panel.dart` | 9 | `attachments`, `chats`, `handles`, `messages`, `runInTransaction`, `waitForInit` |
| `lib/app/layouts/settings/widgets/search/settings_items_actions.dart` | 2 | `reset`, `themes` |

#### `lib/helpers/` (2 files, 14 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/helpers/backend/startup_tasks.dart` | 5 | `init`, `messages` |
| `lib/helpers/backend/sync/sync_helpers.dart` | 9 | `attachments`, `messages` |

#### `lib/database/` (9 files, 111 refs)

| File | Refs | Accessed `Database.*` Members |
|---|---:|---|
| `lib/database/database.dart` | 55 | `attachments`, `chats`, `contactsV2`, `customGroups`, `fcmData`, `handles`, `messages`, `runInTransaction`, `themeEntries`, `themes`, `themesVersion`, `version` |
| `lib/database/io/chat.dart` | 10 | `attachments`, `chats`, `messages`, `runInTransaction` |
| `lib/database/io/fcm_data.dart` | 5 | `fcmData` |
| `lib/database/io/handle.dart` | 10 | `handles`, `runInTransaction` |
| `lib/database/io/message.dart` | 9 | `messages`, `runInTransaction` |
| `lib/database/io/theme.dart` | 12 | `runInTransaction`, `themes` |
| `lib/database/io/theme_object.dart` | 1 | `themeObjects` |
| `lib/database/migrations/chat_latest_message_migration.dart` | 2 | `chats`, `messages` |
| `lib/database/migrations/message_handle_relationship_migration.dart` | 7 | `handles`, `messages` |

### 2.2 `IsolateRequestType` Enum Classification (85 entries)

Source: `lib/services/isolates/global_isolate.dart` (dispatch map: `lib/services/isolates/isolate_actions.dart`).
- **Retire (routine DB CRUD → direct Drift repo / direct async):** **61** entries (includes 5 dead/0-caller entries: `testPrintInput`, `testThrowError`, `getFcmData`, `syncLatestMessages`, `fetchNetworkContacts`)
- **Keep in TaskRunner (heavy Dart orchestration / native-only):** **24** entries

| # | `IsolateRequestType` | Domain | Registered | Callers | Classification | Rationale |
|---:|---|---|:---:|---:|---|---|
| 1 | `testReturnInput` | Test | Yes | 1 | **Retire** | Legacy GlobalIsolate echo test; replace with TaskRunner unit tests |
| 2 | `testPrintInput` | Test | Yes | 0 | **Retire** | Dead (0 callers); legacy GlobalIsolate test |
| 3 | `testThrowError` | Test | Yes | 0 | **Retire** | Dead (0 callers); legacy GlobalIsolate test |
| 4 | `checkForUpdate` | App | Yes | 1 | **Retire** | Single async GitHub HTTP check (`SettingsSvc.getAppUpdateDict`); no isolate needed |
| 5 | `getFcmData` | App | **No** | 0 | **Retire** | Dead / unregistered (0 callers) |
| 6 | `checkForServerUpdate` | Server | Yes | 1 | **Retire** | Single async HTTP check (`SettingsSvc.getServerUpdateDict`) |
| 7 | `getServerDetails` | Server | Yes | 1 | **Retire** | Single async HTTP check (`SettingsSvc.getServerDetailsDict`) |
| 8 | `convertImageToPng` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound image decode/encode + filesystem I/O |
| 9 | `convertIcoToPng` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound ICO decode & single-frame PNG encode |
| 10 | `readExifData` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound EXIF parsing + file I/O |
| 11 | `getGifDimensions` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound binary/image dimension decode + file I/O |
| 12 | `readExifOrientation` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound EXIF orientation parse + file I/O |
| 13 | `generatePreview` | Image | Yes | 1 | **Keep in TaskRunner** | CPU-bound image downsample/JPEG encode + disk write |
| 14 | `saveReplyToMessageState` | Prefs | Yes | 1 | **Retire** | Routine SharedPreferences write |
| 15 | `loadReplyToMessageState` | Prefs | Yes | 1 | **Retire** | Routine SharedPreferences read |
| 16 | `clearAllReplyToMessageStates` | Prefs | Yes | 1 | **Retire** | Routine SharedPreferences clear |
| 17 | `syncAllSettings` | Prefs | Yes | 1 | **Retire** | Isolate state-mirroring plumbing; obsolete without persistent DB isolate |
| 18 | `syncSettings` | Prefs | Yes | 1 | **Retire** | Isolate state-mirroring plumbing; obsolete without persistent DB isolate |
| 19 | `getMessages` | Messages | Yes | 2 | **Retire** | Routine DB query → direct Drift repo |
| 20 | `loadPollThread` | Messages | Yes | 1 | **Retire** | Routine DB query for poll root + votes → direct Drift repo |
| 21 | `clearNotificationForChat` | Chat | Yes | 1 | **Keep in TaskRunner** | Native-only Android MethodChannel notification clear (can also run directly on main) |
| 22 | `markAllChatsRead` | Chat | Yes | 1 | **Retire** | DB batch update + async HTTP mark-read → Drift repo + HttpSvc |
| 23 | `markChatReadUnread` | Chat | Yes | 1 | **Retire** | Single async HTTP mark read/unread call |
| 24 | `startTyping` | Chat | Yes | 1 | **Retire** | Single async HTTP typing indicator call |
| 25 | `stopTyping` | Chat | Yes | 1 | **Retire** | Single async HTTP typing indicator call |
| 26 | `saveChat` | Chat | Yes | 1 | **Retire** | Routine DB upsert with flag mask → direct Drift repo |
| 27 | `deleteChat` | Chat | Yes | 1 | **Retire** | Routine DB CRUD → direct Drift repo |
| 28 | `softDeleteChat` | Chat | Yes | 1 | **Retire** | Routine DB CRUD → direct Drift repo |
| 29 | `unDeleteChat` | Chat | Yes | 1 | **Retire** | Routine DB CRUD → direct Drift repo |
| 30 | `addMessageToChat` | Chat | Yes | 1 | **Retire** | Routine transactional DB upsert (message + attachments + latestMessage) → direct Drift repo |
| 31 | `loadSupplementalData` | Chat | Yes | 1 | **Retire** | Routine DB query for reaction IDs → direct Drift repo |
| 32 | `syncLatestMessages` | Chat | Yes | 0 | **Retire** | Dead (0 callers); routine DB latest-message backfill |
| 33 | `bulkSyncChats` | Chat | Yes | 1 | **Keep in TaskRunner** | Heavy multi-entity sync orchestration (dedupe handles, phone formatting, chat/handle link, contact match) |
| 34 | `getMessagesAsync` | Chat | Yes | 1 | **Retire** | Routine paginated DB query → direct Drift repo |
| 35 | `getParticipantsAsync` | Chat | Yes | 1 | **Retire** | Routine DB join query → direct Drift repo |
| 36 | `clearTranscriptAsync` | Chat | Yes | 1 | **Retire** | Routine DB batch soft-delete → direct Drift repo |
| 37 | `getChatsAsync` | Chat | Yes | 1 | **Retire** | Routine paginated DB query → direct Drift repo |
| 38 | `saveHandleAsync` | Handle | Yes | 1 | **Retire** | Routine DB upsert → direct Drift repo |
| 39 | `bulkSaveHandlesAsync` | Handle | Yes | 1 | **Retire** | Routine DB batch upsert → direct Drift repo |
| 40 | `findOneHandleAsync` | Handle | Yes | 1 | **Retire** | Routine DB single-row lookup → direct Drift repo |
| 41 | `findHandlesAsync` | Handle | Yes | 1 | **Retire** | Routine DB list query → direct Drift repo |
| 42 | `syncContactsToHandles` | ContactV2 | Yes | 1 | **Keep in TaskRunner** | Heavy orchestration: native `flutter_contacts`/server fetch, phone normalization, avatar disk write, N:M handle matching |
| 43 | `syncContactsToHandlesWithStats` | ContactV2 | Yes | 1 | **Keep in TaskRunner** | Same heavy contact sync orchestration returning stats |
| 44 | `getStoredContactIds` | ContactV2 | Yes | 1 | **Retire** | Routine DB ID query → direct Drift repo |
| 45 | `findOneContact` | ContactV2 | Yes | 1 | **Retire** | Routine DB lookup → direct Drift repo |
| 46 | `getContactsForHandles` | ContactV2 | Yes | 1 | **Retire** | Routine DB N:M join query → direct Drift repo |
| 47 | `getContactByAddress` | ContactV2 | Yes | 1 | **Retire** | Routine DB lookup → direct Drift repo |
| 48 | `getAllContacts` | ContactV2 | Yes | 1 | **Retire** | Routine DB list query → direct Drift repo |
| 49 | `fetchNetworkContacts` | ContactV2 | **No** | 0 | **Retire** | Dead / unregistered (0 callers) |
| 50 | `getContactAvatar` | ContactV2 | Yes | 1 | **Keep in TaskRunner** | Native-only `flutter_contacts` photo fetch + disk caching |
| 51 | `uploadContactsV2` | ContactV2 | Yes | 1 | **Keep in TaskRunner** | Native-only `flutter_contacts` bulk scan + HTTP upload |
| 52 | `getAccountContactCounts` | ContactV2 | Yes | 1 | **Keep in TaskRunner** | Native-only `flutter_contacts` per-account scan |
| 53 | `saveAttachmentAsync` | Attachment | Yes | 1 | **Retire** | Routine DB upsert → direct Drift repo |
| 54 | `bulkSaveAttachmentsAsync` | Attachment | Yes | 1 | **Retire** | Routine DB batch upsert → direct Drift repo |
| 55 | `replaceAttachmentAsync` | Attachment | Yes | 1 | **Retire** | Routine DB GUID swap → direct Drift repo |
| 56 | `findOneAttachmentAsync` | Attachment | Yes | 1 | **Retire** | Routine DB single-row lookup → direct Drift repo |
| 57 | `findAttachmentsAsync` | Attachment | Yes | 1 | **Retire** | Routine DB query → direct Drift repo |
| 58 | `deleteAttachmentAsync` | Attachment | Yes | 1 | **Retire** | Routine DB delete → direct Drift repo |
| 59 | `setOriginOverride` | Network | Yes | 1 | **Retire** | Isolate state-mirroring plumbing (`HttpSvc.originOverride`); obsolete without DB isolate |
| 60 | `performIncrementalSync` | Sync | Yes | 1 | **Keep in TaskRunner** | Heavy multi-page HTTP + DB incremental sync orchestration (`IncrementalSyncManager`) |
| 61 | `bulkSyncData` | Sync | Yes | 1 | **Keep in TaskRunner** | Heavy bulk sync orchestration (phone formatting + multi-table upsert + latest message update) |
| 62 | `getLogs` | Log | Yes | 1 | **Keep in TaskRunner** | Native disk log file read + multi-line entry parsing |
| 63 | `sendTextMessage` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival HTTP send orchestration (main thread on web) |
| 64 | `sendTapback` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival HTTP send orchestration (main thread on web) |
| 65 | `sendMultipartMessage` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival HTTP send orchestration (main thread on web) |
| 66 | `sendAttachmentMessage` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival file read + chunked HTTP upload + progress events |
| 67 | `sendMultiAttachmentMessage` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival multi-file upload + multipart HTTP send |
| 68 | `sendAppMessage` | SendMessage | Yes | 1 | **Keep in TaskRunner** | Native background-survival file read/base64 + HTTP send |
| 69 | `replaceMessage` | Messages | Yes | 1 | **Retire** | Routine DB CRUD (temp→real GUID swap) → direct Drift repo |
| 70 | `deleteMessage` | Messages | Yes | 1 | **Retire** | Routine DB CRUD → direct Drift repo |
| 71 | `softDeleteMessage` | Messages | Yes | 1 | **Retire** | Routine DB CRUD → direct Drift repo |
| 72 | `fetchAssociatedMessagesAsync` | Messages | Yes | 1 | **Retire** | Routine DB query for reactions/originator → direct Drift repo |
| 73 | `saveMessageAsync` | Messages | Yes | 1 | **Retire** | Routine DB upsert → direct Drift repo |
| 74 | `findOneAsync` | Messages | Yes | 1 | **Retire** | Routine DB single-row lookup → direct Drift repo |
| 75 | `findAsync` | Messages | Yes | 1 | **Retire** | Routine DB list query → direct Drift repo |
| 76 | `relinkMessagesToHandle` | Messages | Yes | 1 | **Retire** | Routine DB bulk FK update → direct Drift repo |
| 77 | `getAllCustomGroups` | CustomGroup | Yes | 1 | **Retire** | Routine DB list query → direct Drift repo |
| 78 | `createCustomGroup` | CustomGroup | Yes | 1 | **Retire** | Routine DB insert → direct Drift repo |
| 79 | `renameCustomGroup` | CustomGroup | Yes | 1 | **Retire** | Routine DB update → direct Drift repo |
| 80 | `updateCustomGroupChats` | CustomGroup | Yes | 1 | **Retire** | Routine DB N:M join update → direct Drift repo |
| 81 | `setCustomGroupShowUnreadBadge` | CustomGroup | Yes | 1 | **Retire** | Routine DB flag update → direct Drift repo |
| 82 | `deleteCustomGroup` | CustomGroup | Yes | 1 | **Retire** | Routine DB delete → direct Drift repo |
| 83 | `reorderCustomGroups` | CustomGroup | Yes | 1 | **Retire** | Routine DB sortOrder update → direct Drift repo |
| 84 | `analyzeStorage` | Storage | Yes | 1 | **Keep in TaskRunner** | Heavy native recursive filesystem walk + DB attachment indexing |
| 85 | `deleteStorageAttachments` | Storage | Yes | 1 | **Keep in TaskRunner** | Heavy native disk deletion + DB `isDownloaded` updates |

---

## 3. `kIsWeb` & `kIsDesktop` Distribution (Phase 5)

Totals across `lib/` (excl `lib/generated/`): **`kIsWeb` = 164 files (559 refs)**, **`kIsDesktop` = 145 files (504 refs)**.

### 3.1 Distribution by Directory Subtree

| Directory Subtree | `kIsWeb` Files | `kIsWeb` Refs | `kIsDesktop` Files | `kIsDesktop` Refs |
|---|---:|---:|---:|---:|
| `app/components` | 2 | 9 | 2 | 9 |
| `app/layouts/camera` | 1 | 1 | 0 | 0 |
| `app/layouts/chat_creator` | 2 | 3 | 2 | 3 |
| `app/layouts/chat_selector_view` | 0 | 0 | 1 | 1 |
| `app/layouts/contact_selector_view` | 0 | 0 | 1 | 1 |
| `app/layouts/conversation_details` | 11 | 46 | 8 | 21 |
| `app/layouts/conversation_list` | 13 | 35 | 13 | 40 |
| `app/layouts/conversation_view` | 33 | 80 | 33 | 91 |
| `app/layouts/findmy` | 2 | 6 | 2 | 7 |
| `app/layouts/fullscreen_media` | 3 | 14 | 3 | 14 |
| `app/layouts/handle_selector_view` | 0 | 0 | 1 | 1 |
| `app/layouts/settings` | 33 | 141 | 34 | 162 |
| `app/layouts/setup` | 4 | 12 | 2 | 9 |
| `app/state` | 2 | 3 | 0 | 0 |
| `app/wrappers` | 1 | 1 | 6 | 7 |
| `database` | 1 | 1 | 1 | 1 |
| `database/global` | 0 | 0 | 1 | 4 |
| `database/html` | 1 | 1 | 0 | 0 |
| `database/io` | 7 | 44 | 1 | 2 |
| `helpers/backend` | 1 | 2 | 1 | 12 |
| `helpers/network` | 6 | 12 | 1 | 1 |
| `helpers/types` | 2 | 5 | 1 | 1 |
| `helpers/ui` | 4 | 15 | 3 | 11 |
| `root (lib/)` | 1 | 7 | 1 | 13 |
| `services/backend` | 17 | 53 | 14 | 53 |
| `services/network` | 6 | 20 | 4 | 9 |
| `services/ui` | 9 | 44 | 7 | 23 |
| `utils` | 2 | 4 | 2 | 8 |
| **Total** | **164** | **559** | **145** | **504** |

### 3.2 `kIsWeb` Cause Breakdown (file tags; files may span multiple causes)

| Cause Category | Tagged Files | Migration Meaning (Phase 5) |
|---|---:|---|
| `db/sync` | 90 | Remove/unify once Drift + SQLite/WASM is active on web |
| `filesystem/media` | 60 | Adapt to browser Blob/OPFS/Cache or unified media abstraction |
| `layout` | 72 | Keep (responsive desktop/web UX, hover, keyboard shortcuts, click copy) |
| `native-os-feature` | 77 | Keep guarded (Android/iOS/Desktop OS APIs: FCM, MLKit, Contacts, Window/Tray) |
| `network` | 21 | Keep or adapt (HTTPS enforcement, browser OAuth clientId, no raw sockets/mDNS) |

### 3.3 Complete `kIsWeb` File Inventory (164 files)

#### `app/components` (2 files, 9 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/components/attachment_preview.dart` | 3 | `db/sync`, `filesystem/media` |
| `lib/app/components/custom_text_editing_controllers.dart` | 6 | `db/sync`, `layout` |

#### `app/layouts/camera` (1 files, 1 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/camera/camera_screen.dart` | 1 | `filesystem/media`, `native-os-feature` |

#### `app/layouts/chat_creator` (2 files, 3 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/chat_creator/chat_creator.dart` | 2 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/chat_creator/chat_creator_controller.dart` | 1 | `db/sync` |

#### `app/layouts/conversation_details` (11 files, 46 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/conversation_details/material/material_chat_header.dart` | 3 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_details/material/material_chat_options.dart` | 15 | `db/sync`, `native-os-feature` |
| `lib/app/layouts/conversation_details/widgets/attachments_loader.dart` | 1 | `db/sync`, `filesystem/media` |
| `lib/app/layouts/conversation_details/widgets/chat_info.dart` | 3 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_details/widgets/chat_options.dart` | 15 | `db/sync`, `native-os-feature` |
| `lib/app/layouts/conversation_details/widgets/contact_tile.dart` | 2 | `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_details/widgets/media_gallery_card.dart` | 1 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_details/widgets/sections/documents/documents_section.dart` | 1 | `db/sync` |
| `lib/app/layouts/conversation_details/widgets/sections/links/links_section.dart` | 3 | `db/sync` |
| `lib/app/layouts/conversation_details/widgets/sections/locations/locations_section.dart` | 1 | `db/sync`, `native-os-feature` |
| `lib/app/layouts/conversation_details/widgets/sections/media/media_grid_section.dart` | 1 | `db/sync` |

#### `app/layouts/conversation_list` (13 files, 35 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/conversation_list/dialogs/conversation_peek_view.dart` | 7 | `layout` |
| `lib/app/layouts/conversation_list/pages/conversation_list.dart` | 6 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_list/pages/samsung_conversation_list.dart` | 1 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_list/pages/search/search_view.dart` | 1 | `db/sync`, `layout` |
| `lib/app/layouts/conversation_list/widgets/conversation_list_fab.dart` | 4 | `filesystem/media`, `native-os-feature` |
| `lib/app/layouts/conversation_list/widgets/header/cupertino_header.dart` | 4 | `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_list/widgets/header/header_widgets.dart` | 2 | `layout` |
| `lib/app/layouts/conversation_list/widgets/pinned_chats_grid.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_list/widgets/tile/conversation_tile.dart` | 3 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_list/widgets/tile/cupertino_conversation_tile.dart` | 2 | `db/sync`, `layout` |
| `lib/app/layouts/conversation_list/widgets/tile/list_item.dart` | 2 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_list/widgets/tile/pinned_conversation_tile.dart` | 1 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_list/widgets/tile/pinned_tile_text_bubble.dart` | 1 | `db/sync`, `filesystem/media` |

#### `app/layouts/conversation_view` (33 files, 80 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/conversation_view/pages/handlers/smart_replies_manager.dart` | 1 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/pages/messages_view.dart` | 4 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/header/cupertino_header.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_view/widgets/media_picker/attachment_actions.dart` | 4 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/media_picker/text_field_attachment_picker.dart` | 3 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/attachment/contact_card.dart` | 3 | `db/sync`, `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_view/widgets/message/attachment/image_viewer.dart` | 3 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_view/widgets/message/attachment/other_file.dart` | 1 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_view/widgets/message/attachment/video_player.dart` | 10 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/interactive/photo_slideshow.dart` | 1 | `db/sync`, `filesystem/media` |
| `lib/app/layouts/conversation_view/widgets/message/interactive/url_preview_controller.dart` | 4 | `db/sync`, `filesystem/media`, `native-os-feature`, `network` |
| `lib/app/layouts/conversation_view/widgets/message/message_holder/message_holder_wrappers.dart` | 1 | `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/message_part_row.dart` | 1 | `filesystem/media` |
| `lib/app/layouts/conversation_view/widgets/message/misc/message_edit_field.dart` | 3 | `layout` |
| `lib/app/layouts/conversation_view/widgets/message/misc/slide_to_reply.dart` | 1 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/parts/message_part_wrapper.dart` | 2 | `layout` |
| `lib/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart` | 1 | `filesystem/media`, `network` |
| `lib/app/layouts/conversation_view/widgets/message/popup/actions/message_actions.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart` | 2 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/popup/message_popup.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart` | 4 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/message/reply/reply_thread_popup.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_view/widgets/message/shared/message_error_helper.dart` | 1 | `filesystem/media`, `native-os-feature`, `network` |
| `lib/app/layouts/conversation_view/widgets/text_field/buttons/camera_button.dart` | 1 | `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/text_field/buttons/text_field_button.dart` | 1 | `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/text_field/conversation_text_field.dart` | 2 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/handlers/keyboard_shortcut_handler.dart` | 4 | `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/picked_attachment.dart` | 1 | `filesystem/media`, `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/picked_attachments_holder.dart` | 2 | `db/sync`, `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/reply_holder.dart` | 3 | `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/text_field_component.dart` | 10 | `layout`, `native-os-feature` |
| `lib/app/layouts/conversation_view/widgets/text_field/text_field_icon_bar.dart` | 1 | `layout` |
| `lib/app/layouts/conversation_view/widgets/text_field/text_field_suffix.dart` | 1 | `filesystem/media` |

#### `app/layouts/findmy` (2 files, 6 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/findmy/findmy_controller.dart` | 2 | `native-os-feature` |
| `lib/app/layouts/findmy/findmy_page.dart` | 4 | `layout`, `native-os-feature` |

#### `app/layouts/fullscreen_media` (3 files, 14 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/fullscreen_media/conversation_fullscreen_holder.dart` | 3 | `filesystem/media`, `layout` |
| `lib/app/layouts/fullscreen_media/fullscreen_image.dart` | 4 | `db/sync`, `filesystem/media`, `layout` |
| `lib/app/layouts/fullscreen_media/fullscreen_video.dart` | 7 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |

#### `app/layouts/settings` (33 files, 141 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/settings/pages/advanced/firebase_panel.dart` | 6 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature`, `network` |
| `lib/app/layouts/settings/pages/advanced/private_api_panel.dart` | 2 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/contacts/contacts_management_controller.dart` | 2 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/contacts/cupertino_contacts_management_panel.dart` | 1 | `db/sync`, `native-os-feature` |
| `lib/app/layouts/settings/pages/contacts/widgets/contacts_expressive_body.dart` | 1 | `layout` |
| `lib/app/layouts/settings/pages/conversation_list/chat_list_panel.dart` | 11 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/custom_groups/custom_groups_panel.dart` | 1 | `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/message_view/attachment_panel.dart` | 10 | `filesystem/media`, `native-os-feature` |
| `lib/app/layouts/settings/pages/message_view/conversation_panel.dart` | 24 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/misc/about_panel.dart` | 2 | `layout` |
| `lib/app/layouts/settings/pages/misc/cache_tuning_panel.dart` | 1 | `native-os-feature` |
| `lib/app/layouts/settings/pages/misc/handle_audit_panel.dart` | 1 | `db/sync` |
| `lib/app/layouts/settings/pages/misc/misc_panel.dart` | 6 | `db/sync`, `filesystem/media`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/misc/soft_deleted_chats_panel.dart` | 1 | `db/sync` |
| `lib/app/layouts/settings/pages/misc/troubleshoot_panel.dart` | 1 | `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/scheduling/cupertino_create_scheduled_panel.dart` | 2 | `layout` |
| `lib/app/layouts/settings/pages/scheduling/material_create_scheduled_panel.dart` | 2 | `layout` |
| `lib/app/layouts/settings/pages/scheduling/samsung_create_scheduled_panel.dart` | 2 | `layout` |
| `lib/app/layouts/settings/pages/server/backup_restore_actions.dart` | 1 | `native-os-feature` |
| `lib/app/layouts/settings/pages/server/backup_restore_panel.dart` | 2 | `filesystem/media` |
| `lib/app/layouts/settings/pages/server/connection_panel/connection_panel_helpers.dart` | 13 | `layout`, `native-os-feature`, `network` |
| `lib/app/layouts/settings/pages/server/imessage_stats/cupertino_imessage_stats_page.dart` | 3 | `db/sync` |
| `lib/app/layouts/settings/pages/server/imessage_stats/material_imessage_stats_page.dart` | 2 | `db/sync` |
| `lib/app/layouts/settings/pages/server/imessage_stats/samsung_imessage_stats_page.dart` | 2 | `db/sync` |
| `lib/app/layouts/settings/pages/server/oauth_panel.dart` | 1 | `network` |
| `lib/app/layouts/settings/pages/server/server_management_panel.dart` | 1 | `db/sync` |
| `lib/app/layouts/settings/pages/system/notification_panel.dart` | 8 | `layout`, `native-os-feature` |
| `lib/app/layouts/settings/pages/theming/avatar/avatar_crop.dart` | 1 | `db/sync`, `filesystem/media`, `layout` |
| `lib/app/layouts/settings/pages/theming/theming_panel.dart` | 20 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/app/layouts/settings/settings_page.dart` | 2 | `layout`, `native-os-feature` |
| `lib/app/layouts/settings/widgets/content/settings_tile.dart` | 1 | `db/sync`, `layout`, `native-os-feature` |
| `lib/app/layouts/settings/widgets/layout/settings_scaffold.dart` | 2 | `layout`, `native-os-feature` |
| `lib/app/layouts/settings/widgets/search/settings_items_list.dart` | 6 | `filesystem/media`, `layout`, `native-os-feature` |

#### `app/layouts/setup` (4 files, 12 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/layouts/setup/dialogs/manual_entry_dialog.dart` | 1 | `network` |
| `lib/app/layouts/setup/pages/sync/server_credentials.dart` | 4 | `layout`, `network` |
| `lib/app/layouts/setup/pages/sync/sync_settings.dart` | 1 | `db/sync`, `layout` |
| `lib/app/layouts/setup/setup_view.dart` | 6 | `db/sync`, `layout`, `native-os-feature` |

#### `app/state` (2 files, 3 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/state/handle_state.dart` | 1 | `db/sync`, `filesystem/media` |
| `lib/app/state/message_state.dart` | 2 | `db/sync` |

#### `app/wrappers` (1 files, 1 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/app/wrappers/scrollbar_wrapper.dart` | 1 | `layout` |

#### `database` (1 files, 1 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/database/database.dart` | 1 | `db/sync` |

#### `database/html` (1 files, 1 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/database/html/chat.dart` | 1 | `db/sync` |

#### `database/io` (7 files, 44 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/database/io/attachment.dart` | 5 | `db/sync` |
| `lib/database/io/chat.dart` | 10 | `db/sync` |
| `lib/database/io/fcm_data.dart` | 1 | `db/sync` |
| `lib/database/io/handle.dart` | 10 | `db/sync` |
| `lib/database/io/message.dart` | 14 | `db/sync` |
| `lib/database/io/theme.dart` | 3 | `db/sync` |
| `lib/database/io/theme_object.dart` | 1 | `db/sync` |

#### `helpers/backend` (1 files, 2 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/helpers/backend/startup_tasks.dart` | 2 | `db/sync`, `native-os-feature` |

#### `helpers/network` (6 files, 12 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/helpers/network/metadata/cache/message_metadata_store.dart` | 1 | `db/sync`, `native-os-feature` |
| `lib/helpers/network/metadata/network/preview_image_downloader.dart` | 1 | `filesystem/media` |
| `lib/helpers/network/metadata/network/url_safety_guard.dart` | 1 | `db/sync` |
| `lib/helpers/network/metadata_helper.dart` | 2 | `db/sync`, `filesystem/media` |
| `lib/helpers/network/network_helpers.dart` | 2 | `db/sync`, `native-os-feature`, `network` |
| `lib/helpers/network/network_tasks.dart` | 5 | `db/sync`, `native-os-feature`, `network` |

#### `helpers/types` (2 files, 5 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/helpers/types/extensions/extensions.dart` | 1 | `network` |
| `lib/helpers/types/helpers/misc_helpers.dart` | 4 | `native-os-feature` |

#### `helpers/ui` (4 files, 15 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/helpers/ui/message_widget_helpers.dart` | 2 | `db/sync`, `native-os-feature` |
| `lib/helpers/ui/oauth_helpers.dart` | 7 | `db/sync`, `native-os-feature`, `network` |
| `lib/helpers/ui/reaction_helpers.dart` | 2 | `db/sync`, `filesystem/media` |
| `lib/helpers/ui/ui_helpers.dart` | 4 | `layout` |

#### `root (lib/)` (1 files, 7 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/main.dart` | 7 | `db/sync`, `filesystem/media`, `native-os-feature` |

#### `services/backend` (17 files, 53 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/services/backend/actions/chat_actions.dart` | 3 | `db/sync`, `native-os-feature` |
| `lib/services/backend/actions/contact_v2_actions.dart` | 2 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/backend/actions/image_actions.dart` | 4 | `db/sync`, `filesystem/media` |
| `lib/services/backend/actions/sync_actions.dart` | 1 | `db/sync` |
| `lib/services/backend/filesystem/filesystem_service.dart` | 9 | `filesystem/media`, `native-os-feature` |
| `lib/services/backend/incoming_message_handler.dart` | 1 | `filesystem/media` |
| `lib/services/backend/interfaces/chat_interface.dart` | 2 | `db/sync` |
| `lib/services/backend/java_dart_interop/intents_service.dart` | 3 | `db/sync`, `native-os-feature` |
| `lib/services/backend/java_dart_interop/method_channel_service.dart` | 3 | `db/sync`, `native-os-feature` |
| `lib/services/backend/java_dart_interop/open_pigeon_service.dart` | 2 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/backend/lifecycle/lifecycle_service.dart` | 3 | `filesystem/media`, `native-os-feature`, `network` |
| `lib/services/backend/notifications/notifications_service.dart` | 4 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/backend/outgoing_message_handler.dart` | 8 | `db/sync`, `filesystem/media`, `network` |
| `lib/services/backend/settings/settings_service.dart` | 2 | `db/sync`, `native-os-feature` |
| `lib/services/backend/settings/shared_preferences_service.dart` | 3 | `db/sync`, `native-os-feature` |
| `lib/services/backend/sync/full_sync_manager.dart` | 2 | `db/sync` |
| `lib/services/backend/sync/send_later_reconciler.dart` | 1 | `db/sync` |

#### `services/network` (6 files, 20 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/services/network/api/message_api.dart` | 1 | `network` |
| `lib/services/network/downloads_service.dart` | 9 | `filesystem/media`, `network` |
| `lib/services/network/firebase/cloud_messaging_service.dart` | 3 | `native-os-feature`, `network` |
| `lib/services/network/firebase/firebase_database_service.dart` | 5 | `native-os-feature`, `network` |
| `lib/services/network/http_service.dart` | 1 | `native-os-feature`, `network` |
| `lib/services/network/socket_service.dart` | 1 | `network` |

#### `services/ui` (9 files, 44 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/services/ui/attachments_service.dart` | 12 | `db/sync`, `filesystem/media`, `native-os-feature`, `network` |
| `lib/services/ui/cache/app_caches.dart` | 1 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/ui/chat/chats_service.dart` | 8 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/ui/contact_service_v2.dart` | 7 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/ui/message/messages_service.dart` | 8 | `db/sync`, `filesystem/media`, `native-os-feature` |
| `lib/services/ui/navigator/navigator_service.dart` | 1 | `filesystem/media`, `layout` |
| `lib/services/ui/remote_library_cache.dart` | 3 | `db/sync`, `filesystem/media` |
| `lib/services/ui/sticker_library_service.dart` | 2 | `db/sync`, `filesystem/media` |
| `lib/services/ui/theme/themes_service.dart` | 2 | `db/sync` |

#### `utils` (2 files, 4 refs)

| File | Refs | Causes |
|---|---:|---|
| `lib/utils/logger/logger.dart` | 2 | `filesystem/media` |
| `lib/utils/share.dart` | 2 | `layout` |

---

## 4. Web Compilation Blockers (Phase 6)

Across `lib/` (excl `lib/generated/`), **151 unique files** import one or more VM-only, desktop-only, mobile-only, or legacy web-shim packages.

> **Critical Broken Conditional Exports (`lib/database/models.dart`):**
> Lines 1–24 use `if (dart.library.html) 'package:bluebubbles/models/html/...'` (11 exports) pointing to the **deleted** `lib/models/html/` path instead of `lib/database/html/`, and line 6 exports `lib/database/io/custom_group.dart` unconditionally (pulls in `package:objectbox`). Phase 1/6 replaces these with unified Drift models + conditional media/platform stubs.

### 4.0 Summary Table

| Category | Import / Package | Files | Conditional? |
|---|---|---:|---|
| Core Dart VM / FFI / IO Libraries | `dart:io` | 38 | No |
| Core Dart VM / FFI / IO Libraries | `dart:isolate` | 9 | No |
| Core Dart VM / FFI / IO Libraries | `dart:ffi` | 3 | No |
| Core Dart VM / FFI / IO Libraries | `package:ffi` | 2 | No |
| Core Dart VM / FFI / IO Libraries | `package:io` | 2 | No |
| Core Dart VM / FFI / IO Libraries | `package:archive/archive_io.dart` | 1 | No |
| Core Dart VM / FFI / IO Libraries | `package:async_task` | 9 | No |
| Networking, Storage & Legacy Web Shims | `package:dio/io.dart` | 1 | No |
| Networking, Storage & Legacy Web Shims | `package:network_tools` | 1 | All |
| Networking, Storage & Legacy Web Shims | `package:firebase_dart` | 2 | No |
| Networking, Storage & Legacy Web Shims | `package:objectbox` | 11 | No |
| Networking, Storage & Legacy Web Shims | `package:universal_html` | 14 | No |
| Networking, Storage & Legacy Web Shims | `package:idb_shim` | 2 | No |
| Media & Native Codec Plugins | `package:media_kit / media_kit_video` | 3 | 1/3 |
| Media & Native Codec Plugins | `package:ffmpeg_kit_flutter_new_min` | 1 | No |
| Media & Native Codec Plugins | `package:audio_waveforms` | 11 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:flutter_acrylic` | 25 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:window_manager` | 5 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:bitsdojo_window` | 4 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:windows_taskbar` | 4 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:tray_manager` | 1 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:screen_retriever` | 1 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:launch_at_startup` | 1 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:win32` | 2 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:dbus` | 1 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:desktop_drop` | 2 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:desktop_webview_auth` | 1 | No |
| Desktop Window, Tray, Acrylic & OS Plugins | `package:flutter_local_notifications_windows` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:permission_handler` | 17 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_contacts` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:google_mlkit_entity_extraction` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:google_mlkit_smart_reply` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:local_auth` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:receive_intent` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_user_certificates_android` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:photo_manager` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_displaymode` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_local_notifications` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:path_provider` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:open_filex` | 4 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_image_compress` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:saver_gallery` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:in_app_update` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:in_app_review` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:store_checker` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:mobile_scanner` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:secure_application` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:shared_preferences_android` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:app_install_date` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:dynamic_color` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:flutter_timezone` | 1 | No |
| Mobile-Only & Non-Web Plugins | `package:geocoding` | 2 | No |
| Mobile-Only & Non-Web Plugins | `package:maps_launcher` | 3 | No |
| Mobile-Only & Non-Web Plugins | `package:pasteboard` | 3 | No |

### 4.1 Core Dart VM / FFI / IO Libraries

#### `dart:io` (38 files)
- `lib/app/components/image_blur_canvas.dart`
- `lib/app/layouts/conversation_view/pages/handlers/drop_zone_manager.dart`
- `lib/app/layouts/conversation_view/widgets/media_picker/attachment_picker_file.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/audio_player.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/image_viewer.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/live_photo_mixin.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/actions/navigation_actions.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/buttons/text_field_button.dart`
- `lib/app/layouts/fullscreen_media/fullscreen_image.dart`
- `lib/app/layouts/settings/pages/advanced/firebase_panel.dart`
- `lib/app/layouts/settings/pages/advanced/notification_providers_panel.dart`
- `lib/app/layouts/settings/pages/desktop/desktop_panel.dart`
- `lib/app/layouts/settings/pages/desktop/widgets/add_notification_action.dart`
- `lib/app/layouts/settings/pages/desktop/widgets/notification_action_button.dart`
- `lib/app/layouts/settings/pages/theming/theme_studio/widgets/theme_management_section.dart`
- `lib/app/wrappers/titlebar_wrapper.dart`
- `lib/app/wrappers/trackpad_bug_wrapper.dart`
- `lib/database/database.dart`
- `lib/helpers/backend/foreground_service_helpers.dart`
- `lib/helpers/backend/startup_tasks.dart`
- `lib/services/backend/actions/contact_v2_actions.dart`
- `lib/services/backend/actions/storage_actions.dart`
- `lib/services/backend/incoming_message_handler.dart`
- `lib/services/backend/lifecycle/lifecycle_service.dart`
- `lib/services/backend/settings/desktop_shared_preferences_store.dart`
- `lib/services/backend/settings/shared_preferences_service.dart`
- `lib/services/backend/sync/sync_manager_impl.dart`
- `lib/services/network/api/message_api.dart`
- `lib/services/network/firebase/firebase_database_service.dart`
- `lib/services/network/socket_service.dart`
- `lib/services/network/user_certificates.dart`
- `lib/services/network/websocket_adapter.dart`
- `lib/services/ui/cache/app_caches.dart`
- `lib/services/ui/message/messages_service.dart`
- `lib/utils/logger/outputs/rotating_file_output.dart`
- `lib/utils/media_kit_hot_restart_fix.dart`
- `lib/utils/window_effects.dart`

#### `dart:isolate` (9 files)
- `lib/app/layouts/conversation_details/pages/chat_stats/chat_stats_controller.dart`
- `lib/app/layouts/settings/pages/theming/background/background_crop.dart`
- `lib/database/global/isolate.dart`
- `lib/env.dart`
- `lib/helpers/network/network_tasks.dart`
- `lib/main.dart`
- `lib/services/backend/lifecycle/lifecycle_service.dart`
- `lib/services/isolates/global_isolate.dart`
- `lib/utils/logger/logger.dart`

#### `dart:ffi` (3 files)
- `lib/app/components/custom_text_editing_controllers.dart`
- `lib/app/layouts/settings/pages/desktop/widgets/toast_preview_theme.dart`
- `lib/utils/media_kit_hot_restart_fix.dart`

#### `package:ffi` (2 files)
- `lib/app/components/custom_text_editing_controllers.dart`
- `lib/app/layouts/settings/pages/desktop/widgets/toast_preview_theme.dart`

#### `package:io` (2 files)
- `lib/database/database.dart`
- `lib/services/backend/filesystem/filesystem_service.dart`

#### `package:archive/archive_io.dart` (1 file)
- `lib/utils/logger/logger.dart`

#### `package:async_task` (9 files)
- `lib/app/layouts/conversation_view/widgets/message/send_animation.dart`
- `lib/database/global/settings.dart`
- `lib/helpers/types/helpers/misc_helpers.dart`
- `lib/main.dart`
- `lib/services/backend/sync/chat_sync_manager.dart`
- `lib/services/backend/sync/full_sync_manager.dart`
- `lib/services/backend/sync/handle_sync_manager.dart`
- `lib/services/backend/sync/incremental_sync_manager.dart`
- `lib/utils/logger/task_logger.dart`

### 4.2 Networking, Storage & Legacy Web Shims

#### `package:dio/io.dart` (1 file)
- `lib/services/network/http_service.dart`

#### `package:network_tools` (1 file)
- `lib/helpers/network/network_tasks.dart` *(conditional export)*

#### `package:firebase_dart` (2 files)
- `lib/app/layouts/settings/pages/server/connection_panel/connection_panel_helpers.dart`
- `lib/services/network/firebase/firebase_database_service.dart`

#### `package:objectbox` (11 files)
- `lib/app/layouts/conversation_list/pages/search/search_query_helper.dart`
- `lib/database/io/attachment.dart`
- `lib/database/io/chat.dart`
- `lib/database/io/contact_v2.dart`
- `lib/database/io/custom_group.dart`
- `lib/database/io/fcm_data.dart`
- `lib/database/io/handle.dart`
- `lib/database/io/message.dart`
- `lib/database/io/theme.dart`
- `lib/database/io/theme_entry.dart`
- `lib/database/io/theme_object.dart`

#### `package:universal_html` (14 files)
- `lib/app/layouts/conversation_list/widgets/tile/conversation_tile.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/contact_card.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/other_file.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/video_player.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart`
- `lib/app/layouts/fullscreen_media/fullscreen_video.dart`
- `lib/app/layouts/settings/pages/server/backup_restore_panel.dart`
- `lib/app/layouts/settings/pages/server/connection_panel/connection_panel_helpers.dart`
- `lib/app/layouts/settings/pages/system/notification_panel.dart`
- `lib/app/layouts/settings/widgets/content/settings_tile.dart`
- `lib/main.dart`
- `lib/services/backend/lifecycle/lifecycle_service.dart`
- `lib/services/backend/notifications/notifications_service.dart`
- `lib/services/ui/attachments_service.dart`

#### `package:idb_shim` (2 files)
- `lib/app/layouts/settings/pages/theming/theming_panel.dart`
- `lib/services/backend/filesystem/filesystem_service.dart`

### 4.3 Media & Native Codec Plugins

#### `package:media_kit / media_kit_video` (3 files)
- `lib/app/layouts/fullscreen_media/fullscreen_video.dart`
- `lib/database/models.dart` *(conditional export)*
- `lib/utils/media_kit_hot_restart_fix.dart`

#### `package:ffmpeg_kit_flutter_new_min` (1 file)
- `lib/services/ui/attachments_service.dart`

#### `package:audio_waveforms` (11 files)
- `lib/app/layouts/conversation_view/pages/messages_view.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/audio_player.dart`
- `lib/app/layouts/conversation_view/widgets/message/send_animation.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/conversation_text_field.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/text_field_component.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/text_field_recording_overlay.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/text_field_suffix.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/voice_message_recorder.dart`
- `lib/app/layouts/settings/pages/message_view/conversation_panel.dart`
- `lib/services/backend/incoming_message_handler.dart`
- `lib/services/ui/chat/conversation_view_controller.dart`

### 4.4 Desktop Window, Tray, Acrylic & OS Plugins

#### `package:flutter_acrylic` (25 files)
- `lib/app/components/animated_dropdown_menu.dart`
- `lib/app/layouts/conversation_details/material/chat_detail_theme.dart`
- `lib/app/layouts/conversation_list/pages/cupertino_conversation_list.dart`
- `lib/app/layouts/conversation_list/pages/material_conversation_list.dart`
- `lib/app/layouts/conversation_list/pages/samsung_conversation_list.dart`
- `lib/app/layouts/conversation_list/pages/search/search_view.dart`
- `lib/app/layouts/conversation_list/widgets/header/material_header.dart`
- `lib/app/layouts/conversation_list/widgets/header/samsung_header.dart`
- `lib/app/layouts/conversation_list/widgets/initial_widget_right.dart`
- `lib/app/layouts/conversation_list/widgets/pin_drag/chat_drag_feedback.dart`
- `lib/app/layouts/conversation_view/pages/conversation_view.dart`
- `lib/app/layouts/conversation_view/widgets/effects/send_effect_picker.dart`
- `lib/app/layouts/conversation_view/widgets/header/material_header.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/message_popup.dart`
- `lib/app/layouts/conversation_view/widgets/message/reply/reply_thread_popup.dart`
- `lib/app/layouts/settings/pages/misc/live_logging_panel.dart`
- `lib/app/layouts/settings/pages/misc/logging_panel.dart`
- `lib/app/layouts/settings/pages/theming/theming_panel.dart`
- `lib/app/layouts/setup/setup_view.dart`
- `lib/app/wrappers/bb_scaffold.dart`
- `lib/app/wrappers/theme_switcher.dart`
- `lib/database/global/settings.dart`
- `lib/helpers/ui/theme_helpers.dart`
- `lib/main.dart`
- `lib/utils/window_effects.dart`

#### `package:window_manager` (5 files)
- `lib/app/layouts/settings/pages/desktop/desktop_panel.dart`
- `lib/app/wrappers/titlebar_wrapper.dart`
- `lib/helpers/ui/oauth_helpers.dart`
- `lib/helpers/ui/ui_helpers.dart`
- `lib/main.dart`

#### `package:bitsdojo_window` (4 files)
- `lib/app/layouts/findmy/findmy_page.dart`
- `lib/app/wrappers/titlebar_wrapper.dart`
- `lib/helpers/ui/ui_helpers.dart`
- `lib/main.dart`

#### `package:windows_taskbar` (4 files)
- `lib/main.dart`
- `lib/services/backend/sync/chat_sync_manager.dart`
- `lib/services/backend/sync/full_sync_manager.dart`
- `lib/services/backend/sync/handle_sync_manager.dart`

#### `package:tray_manager` (1 file)
- `lib/main.dart`

#### `package:screen_retriever` (1 file)
- `lib/main.dart`

#### `package:launch_at_startup` (1 file)
- `lib/database/io/launch_at_startup.dart`

#### `package:win32` (2 files)
- `lib/app/components/custom_text_editing_controllers.dart`
- `lib/app/layouts/settings/pages/desktop/widgets/toast_preview_theme.dart`

#### `package:dbus` (1 file)
- `lib/utils/linux_launcher_badge.dart`

#### `package:desktop_drop` (2 files)
- `lib/app/layouts/conversation_view/pages/handlers/drop_zone_manager.dart`
- `lib/app/layouts/conversation_view/pages/messages_view.dart`

#### `package:desktop_webview_auth` (1 file)
- `lib/helpers/ui/oauth_helpers.dart`

#### `package:flutter_local_notifications_windows` (1 file)
- `lib/services/backend/notifications/desktop_notification.dart`

### 4.5 Mobile-Only & Non-Web Plugins

#### `package:permission_handler` (17 files)
- `lib/app/layouts/conversation_details/dialogs/address_picker.dart`
- `lib/app/layouts/conversation_list/pages/conversation_list.dart`
- `lib/app/layouts/conversation_view/widgets/media_picker/text_field_attachment_picker.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/actions/message_actions.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/buttons/camera_button.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/conversation_text_field.dart`
- `lib/app/layouts/settings/pages/contacts/contacts_management_controller.dart`
- `lib/app/layouts/settings/pages/contacts/contacts_management_helpers.dart`
- `lib/app/layouts/settings/pages/contacts/cupertino_contacts_management_panel.dart`
- `lib/app/layouts/settings/pages/contacts/widgets/contacts_expressive_body.dart`
- `lib/app/layouts/settings/pages/misc/troubleshoot_panel.dart`
- `lib/app/layouts/setup/pages/permissions/request_permissions.dart`
- `lib/app/layouts/setup/pages/sync/server_credentials.dart`
- `lib/helpers/backend/settings_helpers.dart`
- `lib/main.dart`
- `lib/services/ui/attachments_service.dart`
- `lib/services/ui/contact_service_v2.dart`

#### `package:flutter_contacts` (3 files)
- `lib/services/backend/actions/contact_v2_actions.dart`
- `lib/services/backend/interfaces/contact_v2_interface.dart`
- `lib/services/ui/contact_service_v2.dart`

#### `package:google_mlkit_entity_extraction` (3 files)
- `lib/helpers/ui/message_widget_helpers.dart`
- `lib/main.dart`
- `lib/services/ui/chat/conversation_view_controller.dart`

#### `package:google_mlkit_smart_reply` (1 file)
- `lib/app/layouts/conversation_view/pages/handlers/smart_replies_manager.dart`

#### `package:local_auth` (3 files)
- `lib/app/layouts/settings/pages/misc/misc_panel.dart`
- `lib/main.dart`
- `lib/services/backend/settings/settings_service.dart`

#### `package:receive_intent` (1 file)
- `lib/services/backend/java_dart_interop/intents_service.dart`

#### `package:flutter_user_certificates_android` (1 file)
- `lib/services/network/user_certificates.dart`

#### `package:photo_manager` (2 files)
- `lib/app/layouts/conversation_view/widgets/media_picker/attachment_picker_file.dart`
- `lib/app/layouts/conversation_view/widgets/media_picker/text_field_attachment_picker.dart`

#### `package:flutter_displaymode` (3 files)
- `lib/app/layouts/settings/pages/theming/theming_panel.dart`
- `lib/database/global/settings.dart`
- `lib/services/backend/settings/settings_service.dart`

#### `package:flutter_local_notifications` (3 files)
- `lib/app/layouts/settings/pages/scheduling/message_reminders_panel.dart`
- `lib/services/backend/notifications/desktop_notification.dart`
- `lib/services/backend/notifications/notifications_service.dart`

#### `package:path_provider` (3 files)
- `lib/app/layouts/settings/pages/theming/theme_studio/widgets/theme_management_section.dart`
- `lib/services/backend/filesystem/filesystem_service.dart`
- `lib/services/backend/update/app_update_service.dart`

#### `package:open_filex` (4 files)
- `lib/app/layouts/conversation_view/widgets/message/attachment/contact_card.dart`
- `lib/app/layouts/conversation_view/widgets/message/attachment/other_file.dart`
- `lib/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart`
- `lib/services/backend/update/app_update_service.dart`

#### `package:flutter_image_compress` (2 files)
- `lib/services/backend/java_dart_interop/open_pigeon_service.dart`
- `lib/services/ui/attachments_service.dart`

#### `package:saver_gallery` (1 file)
- `lib/services/ui/attachments_service.dart`

#### `package:in_app_update` (1 file)
- `lib/services/backend/settings/settings_service.dart`

#### `package:in_app_review` (2 files)
- `lib/app/layouts/settings/widgets/search/settings_items_actions.dart`
- `lib/helpers/backend/startup_tasks.dart`

#### `package:store_checker` (1 file)
- `lib/services/backend/settings/settings_service.dart`

#### `package:mobile_scanner` (1 file)
- `lib/app/layouts/setup/pages/sync/qr_code_scanner.dart`

#### `package:secure_application` (2 files)
- `lib/app/layouts/settings/pages/misc/misc_panel.dart`
- `lib/main.dart`

#### `package:shared_preferences_android` (1 file)
- `lib/services/backend/settings/shared_preferences_service.dart`

#### `package:app_install_date` (1 file)
- `lib/helpers/backend/startup_tasks.dart`

#### `package:dynamic_color` (2 files)
- `lib/helpers/ui/ui_helpers.dart`
- `lib/services/ui/theme/themes_service.dart`

#### `package:flutter_timezone` (1 file)
- `lib/main.dart`

#### `package:geocoding` (2 files)
- `lib/app/layouts/findmy/findmy_controller.dart`
- `lib/helpers/ui/findmy_helpers.dart`

#### `package:maps_launcher` (3 files)
- `lib/app/layouts/findmy/widgets/findmy_device_list_tile.dart`
- `lib/app/layouts/findmy/widgets/findmy_friend_list_tile.dart`
- `lib/helpers/ui/message_widget_helpers.dart`

#### `package:pasteboard` (3 files)
- `lib/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart`
- `lib/app/layouts/conversation_view/widgets/text_field/handlers/clipboard_paste_handler.dart`
- `lib/helpers/ui/html_runs.dart`
