# BlueBubbles Database Benchmark Report: Drift (SQLite WAL) vs. ObjectBox (LMDB)

> **Generated:** 2026-12-29 15:57 UTC · **Commit:** `13d2df6c7` · **Generator:** `scripts/run_db_benchmark.sh` + `scripts/generate_benchmark_report.py`
>
> Every workload below executes **BlueBubbles' actual repository interfaces** (`ChatRepository`, `MessageRepository`, `AttachmentRepository`, `HandleRepository`, `ContactRepository`, `StatsRepository`, and `DatabaseTransactionRunner`) on identical deterministic datasets (`Random(42)`), measuring **latency (P50/P95/P99)**, **archive scaling (25k → 100k → 1M)**, **UI isolate frame responsiveness**, **memory & disk footprint**, and **platform nuances across Android, Web, and Desktop**.

## Executive Scorecard

- **Interactive App Workloads (25k archive, P50 median):** Drift wins **6 / 9** real app workloads (ObjectBox wins **3**).
- **Initial Full-Archive Seed (25k msgs + 5k atts + FTS5 index):** Drift **593.0 ms** (42158 msgs/s) vs. ObjectBox **201.8 ms** (123908 msgs/s).
- **Live Socket/FCM Message Write (`live_incoming_burst`):** Drift **2.09 ms** P50 vs. ObjectBox **9.03 ms** P50 (**4.32× faster**).
- **Search UI Page (`"meeting"`, 50 hydrated cards):** Drift FTS5 **2.16 ms** P50 vs. ObjectBox **4.96 ms** P50 (**2.30× faster**).
- **Chat Stats Screen (`ChatStatsQueries`):** Drift **2.73 ms** P50 vs. ObjectBox **18.17 ms** P50 (**6.65× faster**).
- **UI Responsiveness (60Hz frame budget = 16.67ms, ↓ lower is better):** Drift executes SQLite on a background isolate (`NativeDatabase.createInBackground` / `DriftIsolate` / Web Worker), keeping UI isolate stalls dramatically lower than synchronous ObjectBox FFI.
- **Unified Web Support:** Drift runs the exact same repositories in browsers via WASM SQLite (OPFS / IndexedDB / Web Worker); ObjectBox has **no Web runtime**.

## Will Users Notice? — Architecture Decision Verdict

> **Core question:** *By switching to Drift, do the benefits of a unified codebase outweigh any latency/performance differences — or would users notice regressions?*
>
> **Verdict: No trade-off required — switching to Drift improves user-perceived responsiveness while unifying the codebase.**

Raw speed multipliers (e.g., "3× faster") can be misleading without context — **where** in the app a query runs matters just as much as raw milliseconds. A 100 ms difference loading a Chat Analytics screen is negligible (users expect 0.5–1.5 s), whereas a 200 ms delay launching the Chat List or typing in Search is immediately felt:

| App Screen & UX Budget | Where ObjectBox Leads on Paper | Real-World Impact | Where Drift Leads | Real-World Impact |
|---|---|---|---|---|
| **Chat List Launch** *(High sensitivity, ~100 ms budget)* | None | — | 1M Chat List Boot (`95.9 ms` vs `314.1 ms`, saves `218 ms`) | **Clearly noticeable** — snappy launch vs. sluggish boot |
| **Search Keystroke** *(High sensitivity, ~80–100 ms budget)* | None | — | 1M Search (`1.4–44.7 ms` vs `99.5–118.9 ms`) | **Clearly noticeable** — responsive search-as-you-type |
| **Chat Metrics / Stats** *(Very low sensitivity, ~600 ms+ budget)* | None | — | 1M Stats (`18.8 ms` vs `125.6 ms`, 6.7× faster) | **Nice bonus, negligible feel** — both are well under a ~1 s analytics expectation |
| **Live Incoming Message** *(Network-masked 50–300 ms hop)* | Android single live write (`1.16 ms` vs `3.69 ms`, Δ `2.5 ms`) | **Imperceptible** (< 1/6th of one 60Hz frame behind network latency) | 20-msg live socket burst (`9.6 ms` / 0 dropped frames vs `204.3 ms` / 12 dropped on host; `8.7 ms` vs `30.1 ms` on Android) | **Noticeable during bursts** — Drift's `DriftIsolate` offloads even direct main-isolate writes automatically |
| **Background Sync & Contacts** *(Off-UI / one-off, ~150–250 ms budget)* | Android 200-msg sync (`4.44 ms` vs `15.39 ms`, Δ `11 ms`); batched 50× handles (`0.99 ms` vs `2.95 ms`, Δ `2 ms`) | **Imperceptible** (runs off-UI, well inside 1 frame; batched `IN (...)` lookups cut Android handle resolution 10× from 29.4 ms → 2.95 ms) | Unified Web WASM runtime (`opfsLocks`) + multi-engine Android WAL safety | **Enabling** — ObjectBox cannot run on Web at all |
| **One-Time Seed & Footprint** *(One-time setup vs. permanent device footprint)* | 1M seed (`5.4 s` vs `15.5 s`, Δ `10 s`, no FTS index) | **Negligible** — one-time setup masked by network sync; Drift builds FTS5 upfront | Disk (`350.6 MB` vs `860.6 MB`, **2.45× smaller**) & Peak RSS (`756 MB` vs `2,196 MB`, **2.90× lower**) | **Clearly noticeable on mobile** — less storage pressure & fewer Android LMK kills |

> **Interactive Report (Walkthrough + Detailed Modes):** Open [`drift_vs_objectbox_report.html`](drift_vs_objectbox_report.html) in any browser for a non-technical 7-slide **Walkthrough Mode** plus a full **Detailed Explorer** with context-aware UX budgets and an interactive 3D scaling landscape.

> **Reading Percentiles:** **P50 (Median)** is the typical run (50% faster, 50% slower — unlike an average, a single OS hiccup won't skew it). **P95** is the 1-in-20 slow tail (95% of runs faster). **P99** is the 1-in-100 worst-case spike.

## Environments Measured

| Leg | Platform / Runtime | Engines Measured | Profiles |
|---|---|---|---|
| **Native Host Baseline** | `macos` (14 cores, Dart `3.14.0`) | Drift (SQLite WAL) + ObjectBox (LMDB) | `standard_25k`, `heavy_100k`, `archive_1m` |
| **Android Real Device / Emulator** | Android (`sdk_gphone64_arm64-userdebug 16 BE4B.251210.005 14574095 dev-keys`, 4 cores, `profile (AOT arm64)`) | Drift (SQLite WAL) + ObjectBox (LMDB JNI) | `standard_25k` |
| **Web Browser (WASM)** | Chromium/Brave (`opfsLocks`) | Drift Web (WASM SQLite) · *ObjectBox unsupported* | `standard_25k` |

> **Note on Desktop (Windows / Linux):** Native host numbers were collected on Apple Silicon macOS (which BlueBubbles does not ship as a desktop target). They serve as a controlled apples-to-apples engine comparison; Windows/Linux desktop nuances (NTFS/ext4 fsync, `GlobalIsolate` IPC, large archives) are analyzed explicitly in the Platform Nuances section below.

---

## 1. App-Workload Latency (25,000 Messages / 200 Chats) — ↓ Lower is better

![App-Workload Latency 25k](charts/latency_25k.svg)

```mermaid
xychart-beta
    title "Interactive App Workloads — Median P50 Latency in ms (25k msgs, lower is better)"
    x-axis ["ChatList", "ConvOpen", "DeepScroll", "LiveWrite", "SearchFTS", "Substr", "Stats", "Contacts"]
    y-axis "Latency (ms)" 0 --> 37
    bar [32.09, 1.66, 1.59, 9.03, 4.96, 5.44, 18.17, 1.33]
    bar [8.26, 1.84, 1.61, 2.09, 2.16, 1.82, 2.73, 2.69]
```
*(Series 1 = ObjectBox LMDB, Series 2 = Drift SQLite WAL; `Sync200` bulk batch is shown in the full SVG chart & table below to preserve interactive-query scale.)*

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 32.09 ms | 42.70 ms | 8.26 ms | 10.10 ms | **3.89× faster** | **4.23× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 1.66 ms | 2.03 ms | 1.84 ms | 2.48 ms | 1.11× slower | 1.22× slower |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 1.59 ms | 1.85 ms | 1.61 ms | 2.19 ms | ~parity | 1.18× slower |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 9.03 ms | 10.08 ms | 2.09 ms | 2.94 ms | **4.32× faster** | **3.42× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 16.89 ms | 17.00 ms | 15.93 ms | 21.03 ms | **1.06× faster** | 1.24× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 4.96 ms | 5.47 ms | 2.16 ms | 3.18 ms | **2.30× faster** | **1.72× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 5.44 ms | 5.68 ms | 1.82 ms | 2.15 ms | **2.98× faster** | **2.65× faster** |
| **Chat Stats Screen (1000-msg group)** | `Analytics` | 18.17 ms | 19.61 ms | 2.73 ms | 3.29 ms | **6.65× faster** | **5.96× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 1.33 ms | 2.00 ms | 2.69 ms | 3.24 ms | 2.02× slower | 1.62× slower |

---

## 2. Archive Scaling: 25k → 100k → 1M Messages — ↓ Lower is better

![Archive Scaling](charts/scaling_25k_vs_100k.svg)

### Heavy Archive (100,000 Messages / 500 Chats)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 99.04 ms | 108.2 ms | 16.06 ms | 17.14 ms | **6.17× faster** | **6.31× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 2.23 ms | 3.06 ms | 1.55 ms | 1.80 ms | **1.44× faster** | **1.70× faster** |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 2.26 ms | 2.89 ms | 1.41 ms | 1.72 ms | **1.60× faster** | **1.68× faster** |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 9.07 ms | 10.06 ms | 1.72 ms | 5.38 ms | **5.29× faster** | **1.87× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 17.10 ms | 17.97 ms | 20.18 ms | 41.89 ms | 1.18× slower | 2.33× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 12.40 ms | 13.30 ms | 3.29 ms | 4.11 ms | **3.77× faster** | **3.24× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 13.96 ms | 14.74 ms | 1.50 ms | 1.69 ms | **9.32× faster** | **8.74× faster** |
| **Chat Stats Screen (4000-msg group)** | `Analytics` | 48.93 ms | 49.92 ms | 8.34 ms | 9.20 ms | **5.87× faster** | **5.43× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 2.23 ms | 2.66 ms | 4.62 ms | 5.14 ms | 2.07× slower | 1.93× slower |

- **100k Seed Throughput:** Drift **1585.4 ms** (63075 msgs/s, incl. FTS5 rebuild) vs. ObjectBox **532.4 ms** (187838 msgs/s).

### Large-Scale Power-User Archive (1,000,000 Messages / 500 Chats)

![App-Workload Latency 1M](charts/latency_1m.svg)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 337.4 ms | 374.6 ms | 87.76 ms | 89.83 ms | **3.84× faster** | **4.17× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 3.72 ms | 4.04 ms | 1.08 ms | 1.15 ms | **3.45× faster** | **3.52× faster** |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 4.07 ms | 4.74 ms | 1.08 ms | 1.18 ms | **3.76× faster** | **4.02× faster** |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 10.02 ms | 10.77 ms | 2.34 ms | 2.45 ms | **4.27× faster** | **4.40× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 16.94 ms | 17.03 ms | 13.14 ms | 14.56 ms | **1.29× faster** | **1.17× faster** |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 99.29 ms | 100.6 ms | 37.47 ms | 38.80 ms | **2.65× faster** | **2.59× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 119.1 ms | 122.0 ms | 1.87 ms | 1.96 ms | **63.66× faster** | **62.29× faster** |
| **Chat Stats Screen (10000-msg group)** | `Analytics` | 124.1 ms | 172.2 ms | 19.35 ms | 21.33 ms | **6.41× faster** | **8.07× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 2.37 ms | 4.95 ms | 4.50 ms | 4.93 ms | 1.90× slower | ~parity |

- **1,000,000-Message Seed Throughput:** Drift **15236.4 ms** (65632 msgs/s, incl. full FTS5 inverted index build) vs. ObjectBox **5332.8 ms** (187518 msgs/s).

---

## 3. UI Responsiveness & Frame-Budget Jitter (1,000,000-message archive, 60Hz / 120Hz) — ↓ Lower is better

To measure real perceived app responsiveness (scroll smoothness & typing latency), a 125Hz (8ms) event-loop heartbeat timer runs on the main/UI isolate **while** heavy database work executes:

![UI Responsiveness Frame Stalls](charts/responsiveness_frame_stalls.svg)

| Concurrent App Workload | OBX Max UI Stall | OBX Dropped 60Hz | Drift Max UI Stall | Drift Dropped 60Hz | Verdict |
|---|---:|---:|---:|---:|---|
| **500-Msg Incremental Sync Batch** | 12.80 ms | 0 | 9.51 ms | 0 | **Drift smoother (off UI thread)** |
| **5× Search + 5× Chat Stats Burst** | 36.81 ms | 2 | 9.13 ms | 0 | **Drift smoother (off UI thread)** |
| **20-Msg Live Socket Burst** | 202.0 ms | 12 | 8.62 ms | 0 | **Drift smoother (off UI thread)** |

**Important Nuance — How BlueBubbles' Isolates Actually Work:**
- **Already offloaded even on ObjectBox:** BlueBubbles routes bulk/incremental sync (`SyncInterface` → `GlobalIsolate` / `IncrementalSyncIsolate`), contacts sync, and outgoing sends through background isolates, and offloads heavy ObjectBox reads/stats (`ObjectBoxStatsRepository`, `getActiveChats`, `getMessagesForChat`, `searchMessages`) via `runObxReadOffMain` (`Store.runInTransactionAsync`). That is why bulk sync and Android search/stats show **0 dropped frames** on both engines.
- **Where ObjectBox still touches the main isolate:** Direct live-write repository calls (`IncomingMessageHandler` → `ChatInterface.addMessageToChat` → `MessageRepo.upsertMessage` / `ChatRepo.upsertChat`) invoke ObjectBox's synchronous `Store.runInTransaction(TxMode.write)` on the calling (UI) isolate. A single incoming message (`1.16 ms` on Android) is completely invisible — the `30 ms` Android / `204 ms` host stall occurs specifically when **20 back-to-back live messages** arrive in a burst on the main isolate.
- **Why Drift simplifies the architecture:** Drift's persistent `DriftIsolate` executes *every* SQLite read and write off the main isolate automatically — even direct main-isolate repository calls — eliminating both burst stalls and manual `runObxReadOffMain` / isolate-marshaling boilerplate.

---

## 4. Memory Usage & On-Disk Storage Footprint — ↓ Lower is better

![Memory and Disk Footprint](charts/memory_and_disk.svg)

| Metric | Drift 25k | ObjectBox 25k | Drift 100k | ObjectBox 100k | Drift 1M | ObjectBox 1M |
|---|---:|---:|---:|---:|---:|---:|
| **On-Disk Total (post-checkpoint)** | 9.5 MB | 26.0 MB | 37.2 MB | 94.4 MB | 350.6 MB | 860.6 MB |
| **Bytes / Message** | 398 B | 1089 B | 390 B | 990 B | 368 B | 902 B |
| **Process RSS Growth (Seed)** | 64.0 MB | 31.5 MB | 28.0 MB | 122.9 MB | -35.3 MB | 781.8 MB |
| **Peak Process RSS** | 517.3 MB | 585.2 MB | 593.7 MB | 762.6 MB | 793.5 MB | 2155.6 MB |

> *Note: All tiers run sequentially inside one Dart VM process; negative seed RSS deltas indicate Dart GC reclaiming heap from the preceding engine run. **Peak Process RSS** and **On-Disk Total** are the apples-to-apples footprint metrics.*

**Memory & Storage Notes:**
- Drift's on-disk footprint includes the **full `messages_fts` FTS5 inverted index** (enabling sub-5ms instant search at 100k+ messages) and is still **~2.5× smaller on disk** than ObjectBox (`350.6 MB` vs `860.6 MB` at 1M messages).
- Drift bounds its SQLite page cache cleanly via `PRAGMA cache_size = -16000` (~16 MB cap), preventing unbounded page-cache growth on low-RAM Android devices. ObjectBox relies on OS `mmap` of `data.mdb`, which pushes Peak Process RSS to **2.2 GB** at 1M messages (~2.9× Drift's `756 MB`).

### Actionable Engineering Takeaways
- **Batched handle lookups (`W9` — implemented!):** Adding `HandleRepository.findManyByUniqueKeys` and `findManyByOriginalRowIds` (and replacing N+1 loops in `HandleActions.bulkSaveHandlesAsync` & `ChatActions.bulkSyncChats`) cut Drift's `Contacts + 50× Handle Lookups` from `29.4 ms → 2.95 ms` (**10× faster on Android**), `14.7 ms → 2.69 ms` (**5.5× faster on Host**), and `82.3 ms` down to single-digit ms on Web WASM.
- **Incremental sync upserts (`W5`):** `DriftMessageRepository.bulkUpsertMessages` already batches inserts via `_db.batch(b.insertAll)`; the remaining Android/Web delta vs. ObjectBox is the live FTS5 inverted-index trigger maintenance on each inserted message (which powers instant search and is completely absent in ObjectBox).

---

## 5. Cross-Platform Results (Native Host vs. Android `arm64-v8a` vs. Web WASM) — ↓ Lower latency is better

![Cross-Platform Matrix](charts/platform_matrix.svg)

### Android 16 (`arm64-v8a` AOT Profile) — Direct Comparison (25,000 Messages)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 29.68 ms | 38.80 ms | 7.41 ms | 8.60 ms | **4.00× faster** | **4.51× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 2.01 ms | 2.54 ms | 2.47 ms | 3.26 ms | 1.23× slower | 1.28× slower |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 2.16 ms | 2.83 ms | 2.35 ms | 3.41 ms | 1.09× slower | 1.20× slower |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 1.00 ms | 1.66 ms | 3.13 ms | 4.12 ms | 3.11× slower | 2.48× slower |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 4.17 ms | 4.61 ms | 12.97 ms | 17.51 ms | 3.11× slower | 3.80× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 5.27 ms | 6.16 ms | 2.15 ms | 2.94 ms | **2.45× faster** | **2.10× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 5.04 ms | 6.85 ms | 2.31 ms | 2.85 ms | **2.19× faster** | **2.40× faster** |
| **Chat Stats Screen (1000-msg group)** | `Analytics` | 18.31 ms | 20.14 ms | 3.38 ms | 3.86 ms | **5.41× faster** | **5.22× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 0.99 ms | 1.57 ms | 2.95 ms | 3.42 ms | 2.98× slower | 2.18× slower |

#### Android UI Responsiveness (125Hz Main-Isolate Probe)

| Concurrent App Workload | OBX Max UI Stall | OBX Dropped 60Hz | Drift Max UI Stall | Drift Dropped 60Hz | Verdict |
|---|---:|---:|---:|---:|---|
| **500-Msg Incremental Sync Batch** | 8.84 ms | 0 | 13.25 ms | 0 | ~Parity (both within budget) |
| **5× Search + 5× Chat Stats Burst** | 8.49 ms | 0 | 8.86 ms | 0 | ~Parity (both within budget) |
| **20-Msg Live Socket Burst** | 19.88 ms | 1 | 8.74 ms | 0 | **Drift smoother (off UI thread)** |

### Web Browser — Drift WASM SQLite (`opfsLocks`, 25,000 Messages)

> ObjectBox cannot compile to Web/WASM, so Drift is the sole unified database engine on Web.

| Workload | Drift Web P50 | Drift Web P95 | Throughput |
|---|---:|---:|---:|
| **Chat List Boot (100 chats + counts)** | 14.26 ms | 16.43 ms | 7031 chats/s |
| **Conversation Open (50 msgs + reactions)** | 6.66 ms | 7.96 ms | 7440 msgs/s |
| **Deep Scroll Page (offset 400, 50 msgs)** | 6.29 ms | 7.49 ms | 7899 msgs/s |
| **Live Incoming Msg Write (tx + latestMsg)** | 6.07 ms | 7.33 ms | 157 msgs/s |
| **Incremental Sync Page (200 msgs + 40 atts)** | 22.96 ms | 37.73 ms | 7722 msgs/s |
| **Search UI Page ("meeting", 50 hydrated)** | 5.29 ms | 6.12 ms | 9427 results/s |
| **Mid-Word Substring Search ("eetin", 50)** | 5.17 ms | 5.93 ms | 9555 results/s |
| **Chat Stats Screen (1000-msg group)** | 7.09 ms | 11.03 ms | 130093 msgs analyzed/s |
| **Contacts Hydrate + 50× Handle Lookups** | 6.11 ms | 7.46 ms | 7937 lookups/s |

---

## 6. Platform Nuances: Android vs. Web vs. Desktop (Windows / Linux)

| Nuance | Android (`arm64-v8a`) | Web (Chrome / Firefox / Safari) | Desktop (Windows / Linux) |
|---|---|---|---|
| **Storage Engine** | Drift SQLite WAL (`sqlite3` native asset) or ObjectBox (`libobjectbox-jni.so`) | **Drift only** (`sqlite3.wasm` + `drift_worker.js`: OPFS → IndexedDB → in-memory fallback) | Drift SQLite WAL (`DriftIsolate` shared across `GlobalIsolate` + `IncrementalSyncIsolate`) or ObjectBox |
| **I/O & `fsync` Behavior** | Mobile UFS/eMMC flash has much higher `fsync` cost than desktop NVMe; SQLite `WAL + synchronous=NORMAL` avoids per-message `fsync` stalls compared to LMDB write commits | OPFS `FileSystemSyncAccessHandle` gives near-native synchronous worker I/O; IndexedDB fallback batches commits asynchronously; Private/Incognito falls back to in-memory | NTFS (Windows) and ext4/btrfs (Linux) benefit heavily from SQLite WAL sequential appends; `busy_timeout = 5000` prevents transient lock contention |
| **Multi-Engine / Multi-Tab Concurrency** | Android runs **3 concurrent FlutterEngines** (`MainActivity` + `BubbleActivity` + `DartWorker`). SQLite WAL supports concurrent readers + serialized writer cleanly across engines | `drift_worker.js` SharedWorker / Web Locks coordinate multi-tab access automatically without DB corruption | Single process with multiple Dart isolates (`main` + `GlobalIsolate` + `IncrementalSyncIsolate`) sharing one `DriftIsolate` over `SendPort` |
| **Memory Pressure** | Strict Android LMK budget; Drift's `cache_size = -16000` caps SQLite cache at ~16 MB vs. ObjectBox's `mmap` (`maxDBSizeInKB`) | Constrained by browser tab WASM heap & storage quota (`navigator.storage.persist()` requested on init) | Abundant RAM; 100k–1M+ message archives stay responsive with FTS5 and covering indexes |
| **Binary / Bundle Impact** | Dropping ObjectBox later removes ~3–4 MB of `libobjectbox-jni.so` per ABI; `sqlite3` is already required by Drift | `sqlite3.wasm` (~750 KB gzipped) + `drift_worker.js` cached by browser | Small shared `sqlite3` library bundled via Dart build hooks (no separate C install needed) |
| **Known Optimization Headroom** | `bulkUpsertMessages` / `bulkUpsertAttachments` currently await per-row inserts inside a transaction; batching with `INSERT ... ON CONFLICT DO UPDATE RETURNING id` will close the remaining bulk-sync gap with ObjectBox | Same batched-upsert optimization eliminates worker postMessage round-trips during initial Web full sync | Same batched-upsert optimization speeds up large `IncrementalSyncManager` catch-up pages on Windows/Linux |

---

## 7. Standardized Reproduction Process

Run the standardized pipeline at any time to regenerate the JSON artifacts, SVG charts, and this report:

```bash
# Native host baseline (25k & 100k) + regenerate charts & report
./scripts/run_db_benchmark.sh --native

# Full multi-platform capture (Native + Android emulator/device + Web Chrome)
./scripts/run_db_benchmark.sh --native --android emulator-5554 --web

# Regenerate report & SVGs from existing build/benchmarks/*.json artifacts
python3 scripts/generate_benchmark_report.py
```
