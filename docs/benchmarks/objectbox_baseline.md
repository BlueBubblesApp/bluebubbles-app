# ObjectBox Baseline Benchmark

Baseline database performance measurements for BlueBubbles' current ObjectBox persistence layer prior to migrating to Drift/SQLite.

## Environment

| Property | Value |
|---|---|
| **Machine / CPU** | Apple M3 Max (14 cores) |
| **Memory** | 36 GB |
| **OS** | macOS 27.0.1 (Build 26A434) |
| **Flutter SDK** | 3.50.0 (channel `stable`, rev `ab2912035e`) |
| **Dart SDK** | 3.14.0 |
| **ObjectBox Packages** | `objectbox: 5.3.2`, `objectbox_flutter_libs: 5.3.2` |
| **Native Library** | `objectbox-c` v5.3.2 (`libobjectbox.dylib`, macOS universal) |
| **Runner** | `fvm flutter test test/benchmarks/db_benchmark_test.dart` (Dart VM JIT) |
| **Recorded** | 2026-12-28 |

## Synthetic Dataset

Generated deterministically (`Random(42)`) inside a fresh temporary ObjectBox store (`maxDBSizeInKB: 512 * 1024`) per run:

- **Chats**: 200 total (195 active with `dateDeleted == null`, 5 soft-deleted; 8 active chats pinned with `pinIndex` 0–7; mix of 1:1 `style = 45` and group `style = 43` chats).
- **Handles**: 500 handles (`originalROWID` 1–500, iMessage & SMS, phone & email) linked to chats via `Chat.handles` (`ToMany`).
- **Contacts (`ContactV2`)**: 200 contacts linked to 1–3 handles each via `ContactV2.handles` (`ToMany`).
- **Messages**: 25,000 messages distributed across the 200 chats:
  - Chat 0 (target for pagination & stats): 1,000 messages, 6 participants, 200 attachments.
  - Chats 1–19: 400 messages each (7,600 total).
  - Chats 20–79: 200 messages each (12,000 total).
  - Chats 80–199: 36–37 messages each (4,400 total).
  - ~45% `isFromMe`, ~55% incoming with `handleRelation` (`ToOne<Handle>`), ~6% reactions (`associatedMessageGuid` + `associatedMessageType`), ~2% `isBookmarked`, and 899 messages containing `meeting` (mixed case).
- **Attachments**: 5,000 attachments linked via `Attachment.message` (`ToOne<Message>`) across `image/*` (~55%), `video/*` (~18%), `audio/*` (~18%), and `application/pdf` (~9%).
- **Initial full dataset seed time** (single write transaction): **662.9 ms**.

## Results

All timings are wall-clock milliseconds measured with `Stopwatch` after warmup iterations. For Workloads 1a and 1b, only the single `TxMode.write` transaction is timed (store creation, fixture allocation, and cleanup are excluded).

| Workload | Iters | Avg (ms) | Median (ms) | P95 (ms) | Min (ms) | Max (ms) | Notes |
|---|---:|---:|---:|---:|---:|---:|---|
| 1a. Bulk sync upsert (1k msgs + 200 att + 20 handles) | 5 | 19.73 | 18.94 | 24.02 | 14.59 | 24.02 | single write tx, fresh store/iter |
| 1b. Bulk sync upsert (10k msgs) | 5 | 116.86 | 135.77 | 143.03 | 81.45 | 143.03 | single write tx, fresh store/iter |
| 2. Initial chat list load | 30 | 9.91 | 7.41 | 21.39 | 2.53 | 43.40 | 195 active chats + latestMsg + handles + sort |
| 3. Conversation pagination (50 msgs) | 50 | 2.13 | 1.23 | 3.87 | 0.48 | 24.50 | 50 msgs + handleRelation + dbAttachments |
| 4. Message text search ("meeting") | 25 | 9.35 | 6.92 | 17.76 | 4.12 | 40.89 | 899 matches / 25k msgs |
| 5. Chat stats aggregation (1k-msg chat) | 30 | 9.57 | 9.49 | 12.65 | 6.18 | 12.95 | per-sender + image/video/audio counts |
| 6. Single incoming msg write + chat update | 50 | 5.21 | 5.02 | 6.00 | 4.07 | 7.01 | lookup + put msg + update chat latest |

## Workload Notes

1. **Bulk sync upsert (1a & 1b)**: Mirrors `SyncActions.bulkSyncData` — `oneOf` lookup for existing handles/messages/attachments by unique key, relation wiring (`chat`, `handleRelation`, `message`, `chat.handles.applyToDb()`), `putMany`, and updating `chat.dbLatestMessage` / `dbOnlyLatestMessageDate` in one write transaction.
2. **Initial chat list load**: Queries all active chats (`Chat_.dateDeleted.isNull()`) ordered by `dbOnlyLatestMessageDate` descending, hydrates `dbLatestMessage.target` and `handles.toList()` per chat, and sorts via `comparePinOrder` + latest message timestamp.
3. **Conversation pagination**: Fetches the 50 latest non-deleted messages for Chat 0 (1,000 messages) ordered by `dateCreated` descending, then hydrates `handleRelation.target` and `dbAttachments.toList()`.
4. **Message text search**: Case-insensitive substring scan (`Message_.text.contains('meeting', caseSensitive: false)`) across all 25,000 messages ordered by `dateCreated` descending (899 matches).
5. **Chat stats aggregation**: Queries real (non-deleted, non-reaction, `itemType == 0`) messages in Chat 0 to count messages per sender handle (`isFromMe` + `handleRelation.targetId`), then runs prefix-filtered `Attachment_.mimeType.startsWith(...)` count queries for `image/`, `video/`, and `audio/` linked to that chat's attachment-bearing message IDs (matching `ChatStatsQueries`).
6. **Single incoming message write**: Runs a write transaction that checks `Message_.guid`, resolves sender `Handle` by `originalROWID` and `Chat` by `guid`, inserts the new `Message`, and updates `chat.dbLatestMessage` & `chat.dbOnlyLatestMessageDate`.

## Reproducing

On macOS, `flutter test` requires the matching `objectbox-c` v5.3.2 `libobjectbox.dylib` in `lib/` (gitignored):

```bash
mkdir -p /tmp/obx && curl -sSL -o /tmp/obx/obx.zip \
  https://github.com/objectbox/objectbox-c/releases/download/v5.3.2/objectbox-macos-universal.zip && \
  unzip -o /tmp/obx/obx.zip -d /tmp/obx && \
  cp /tmp/obx/lib/libobjectbox.dylib lib/libobjectbox.dylib && \
  rm -rf /tmp/obx
```

Then run:

```bash
fvm flutter test test/benchmarks/db_benchmark_test.dart
```
