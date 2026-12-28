# database/io/ — Legacy ObjectBox Entity Structs

Minimal, read/write data structs kept solely for `lib/generated/objectbox.g.dart` to power:
- the native ObjectBox → Drift migration reader, and
- the ObjectBox baseline benchmark in `test/benchmarks/db_benchmark_test.dart`.

App runtime code uses the plain-Dart Drift entities in `lib/database/entities/` (exported via `lib/database/models.dart`), **not** this directory.

## Entities

| File | Key Fields | Relations |
|------|-----------|-----------|
| `chat.dart` | guid (unique+indexed), chatIdentifier, isArchived, isPinned, muteType, displayName | → dbLatestMessage (ToOne), → messages (ToMany backlink), → handles (ToMany), → customGroups (ToMany backlink) |
| `message.dart` | guid (unique+indexed, nullable), text, dateCreated (indexed), isFromMe, error, hasDdResults | → chat (ToOne), → handleRelation (ToOne), → dbAttachments (ToMany backlink) |
| `attachment.dart` | guid (unique), uti, mimeType, transferName, totalBytes | → message (ToOne; owning side of `Message.dbAttachments` backlink) |
| `handle.dart` | uniqueAddressAndService (unique — synthesized `"$address/$service"`), address, service (iMessage/SMS), country | ↔ contact_v2 (ToMany, `@Backlink('handles')`) |
| `contact_v2.dart` | displayName, nativeContactId (unique), avatarPath, dbPhoneNumbers, dbEmailAddresses | ↔ handles (ToMany N:M) |
| `custom_group.dart` | name (unique+indexed), sortOrder, showUnreadBadge | → chats (ToMany N:M) |
| `theme.dart` (`ThemeStruct`) | name (unique), dbThemeData (raw JSON string), googleFont, gradientBg | — |
| `theme_entry.dart` | style entry (dbColor or font) | → themeObject (ToOne<ThemeObject>) |
| `theme_object.dart` | `@Deprecated('Use ThemeStruct instead')` legacy theme metadata wrapper | → themeEntries (ToMany backlink) |
| `fcm_data.dart` (`FCMData`) | FCM tokens and Firebase auth credentials | — |
| `launch_at_startup.dart` | not an `@Entity` — plain static autostart helper (desktop only), no persisted fields | — |
| `klipy.dart` | placeholder constant for native builds (web overrides in `database/html/klipy.dart`) | — |

## Rules
- Do **not** remove or rename any persisted field, getter/setter, constructor parameter, or `ToOne`/`ToMany` relation referenced by `lib/generated/objectbox.g.dart`.
- Do **not** import `package:bluebubbles/database/models.dart` (which exports the Drift entities) or `services.dart`/`database.dart`. Cross-reference sibling files via relative imports and shared DTOs via `lib/database/global/...`.
