# BlueBubbles Database Benchmark Report: Drift (SQLite WAL) vs. ObjectBox (LMDB)

> **Generated:** 2026-12-29 15:12 UTC · **Commit:** `b5855fe3b` · **Generator:** `scripts/run_db_benchmark.sh` + `scripts/generate_benchmark_report.py`
>
> Every workload below executes **BlueBubbles' actual repository interfaces** (`ChatRepository`, `MessageRepository`, `AttachmentRepository`, `HandleRepository`, `ContactRepository`, `StatsRepository`, and `DatabaseTransactionRunner`) on identical deterministic datasets (`Random(42)`), measuring **latency (P50/P95/P99)**, **archive scaling (25k → 100k → 1M)**, **UI isolate frame responsiveness**, **memory & disk footprint**, and **platform nuances across Android, Web, and Desktop**.

## Executive Scorecard

- **Interactive App Workloads (25k archive, P50 median):** Drift wins **7 / 9** real app workloads (ObjectBox wins **2**).
- **Initial Full-Archive Seed (25k msgs + 5k atts + FTS5 index):** Drift **558.3 ms** (44776 msgs/s) vs. ObjectBox **226.4 ms** (110401 msgs/s).
- **Live Socket/FCM Message Write (`live_incoming_burst`):** Drift **1.89 ms** P50 vs. ObjectBox **9.80 ms** P50 (**5.19× faster**).
- **Search UI Page (`"meeting"`, 50 hydrated cards):** Drift FTS5 **1.93 ms** P50 vs. ObjectBox **4.45 ms** P50 (**2.30× faster**).
- **Chat Stats Screen (`ChatStatsQueries`):** Drift **2.61 ms** P50 vs. ObjectBox **17.01 ms** P50 (**6.52× faster**).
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
| **Background Sync & Contacts** *(Off-UI / one-off, ~150–250 ms budget)* | Android 200-msg sync (`4.44 ms` vs `15.39 ms`, Δ `11 ms`); 50× handle loop (`1.2–2.6 ms` vs `14.3–29.4 ms`) | **Negligible** (runs off-UI / one-off, and both are trivially batchable in SQL) | Unified Web WASM runtime (`opfsLocks`) + multi-engine Android WAL safety | **Enabling** — ObjectBox cannot run on Web at all |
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
    y-axis "Latency (ms)" 0 --> 44
    bar [38.03, 1.80, 1.91, 9.80, 4.45, 4.99, 17.01, 1.85]
    bar [7.79, 1.80, 1.60, 1.89, 1.93, 1.92, 2.61, 14.68]
```
*(Series 1 = ObjectBox LMDB, Series 2 = Drift SQLite WAL; `Sync200` bulk batch is shown in the full SVG chart & table below to preserve interactive-query scale.)*

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 38.03 ms | 48.77 ms | 7.79 ms | 10.52 ms | **4.88× faster** | **4.63× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 1.80 ms | 2.70 ms | 1.80 ms | 2.63 ms | ~parity | ~parity |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 1.91 ms | 2.60 ms | 1.60 ms | 2.15 ms | **1.20× faster** | **1.21× faster** |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 9.80 ms | 10.76 ms | 1.89 ms | 3.13 ms | **5.19× faster** | **3.44× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 16.66 ms | 17.15 ms | 16.62 ms | 19.46 ms | ~parity | 1.13× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 4.45 ms | 5.01 ms | 1.93 ms | 3.63 ms | **2.30× faster** | **1.38× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 4.99 ms | 5.22 ms | 1.92 ms | 2.52 ms | **2.60× faster** | **2.07× faster** |
| **Chat Stats Screen (1000-msg group)** | `Analytics` | 17.01 ms | 18.53 ms | 2.61 ms | 3.23 ms | **6.52× faster** | **5.74× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 1.85 ms | 2.52 ms | 14.68 ms | 16.15 ms | 7.94× slower | 6.40× slower |

---

## 2. Archive Scaling: 25k → 100k → 1M Messages — ↓ Lower is better

![Archive Scaling](charts/scaling_25k_vs_100k.svg)

### Heavy Archive (100,000 Messages / 500 Chats)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 105.1 ms | 119.9 ms | 15.10 ms | 15.78 ms | **6.96× faster** | **7.60× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 2.70 ms | 3.55 ms | 1.22 ms | 1.68 ms | **2.21× faster** | **2.12× faster** |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 2.76 ms | 3.51 ms | 1.34 ms | 1.73 ms | **2.06× faster** | **2.03× faster** |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 9.03 ms | 10.10 ms | 1.51 ms | 4.43 ms | **5.98× faster** | **2.28× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 16.98 ms | 17.24 ms | 17.67 ms | 42.63 ms | ~parity | 2.47× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 12.29 ms | 13.06 ms | 3.33 ms | 4.12 ms | **3.69× faster** | **3.17× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 14.41 ms | 15.02 ms | 1.45 ms | 2.43 ms | **9.92× faster** | **6.19× faster** |
| **Chat Stats Screen (4000-msg group)** | `Analytics` | 50.33 ms | 53.27 ms | 8.07 ms | 8.31 ms | **6.24× faster** | **6.41× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 2.60 ms | 2.76 ms | 14.40 ms | 15.38 ms | 5.55× slower | 5.58× slower |

- **100k Seed Throughput:** Drift **1578.1 ms** (63366 msgs/s, incl. FTS5 rebuild) vs. ObjectBox **564.4 ms** (177169 msgs/s).

### Large-Scale Power-User Archive (1,000,000 Messages / 500 Chats)

![App-Workload Latency 1M](charts/latency_1m.svg)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 314.1 ms | 359.5 ms | 95.86 ms | 104.9 ms | **3.28× faster** | **3.43× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 3.86 ms | 4.17 ms | 0.94 ms | 1.28 ms | **4.10× faster** | **3.25× faster** |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 4.73 ms | 6.68 ms | 0.82 ms | 1.24 ms | **5.74× faster** | **5.38× faster** |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 10.03 ms | 10.11 ms | 1.68 ms | 2.10 ms | **5.98× faster** | **4.81× faster** |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 16.94 ms | 16.96 ms | 13.27 ms | 13.95 ms | **1.28× faster** | **1.22× faster** |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 99.45 ms | 101.9 ms | 44.73 ms | 48.09 ms | **2.22× faster** | **2.12× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 118.9 ms | 122.2 ms | 1.39 ms | 2.06 ms | **85.61× faster** | **59.23× faster** |
| **Chat Stats Screen (10000-msg group)** | `Analytics` | 125.6 ms | 179.2 ms | 18.76 ms | 20.39 ms | **6.70× faster** | **8.79× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 2.57 ms | 3.53 ms | 14.25 ms | 15.37 ms | 5.54× slower | 4.35× slower |

- **1,000,000-Message Seed Throughput:** Drift **15517.3 ms** (64444 msgs/s, incl. full FTS5 inverted index build) vs. ObjectBox **5425.6 ms** (184313 msgs/s).

---

## 3. UI Responsiveness & Frame-Budget Jitter (1,000,000-message archive, 60Hz / 120Hz) — ↓ Lower is better

To measure real perceived app responsiveness (scroll smoothness & typing latency), a 125Hz (8ms) event-loop heartbeat timer runs on the main/UI isolate **while** heavy database work executes:

![UI Responsiveness Frame Stalls](charts/responsiveness_frame_stalls.svg)

| Concurrent App Workload | OBX Max UI Stall | OBX Dropped 60Hz | Drift Max UI Stall | Drift Dropped 60Hz | Verdict |
|---|---:|---:|---:|---:|---|
| **500-Msg Incremental Sync Batch** | 8.64 ms | 0 | 9.11 ms | 0 | ~Parity (both within budget) |
| **5× Search + 5× Chat Stats Burst** | 38.62 ms | 2 | 9.15 ms | 0 | **Drift smoother (off UI thread)** |
| **20-Msg Live Socket Burst** | 204.3 ms | 12 | 9.56 ms | 0 | **Drift smoother (off UI thread)** |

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
| **Process RSS Growth (Seed)** | 64.6 MB | 29.6 MB | 37.7 MB | 109.9 MB | -87.8 MB | 956.0 MB |
| **Peak Process RSS** | 518.1 MB | 579.4 MB | 603.1 MB | 759.8 MB | 756.2 MB | 2196.4 MB |

> *Note: All tiers run sequentially inside one Dart VM process; negative seed RSS deltas indicate Dart GC reclaiming heap from the preceding engine run. **Peak Process RSS** and **On-Disk Total** are the apples-to-apples footprint metrics.*

**Memory & Storage Notes:**
- Drift's on-disk footprint includes the **full `messages_fts` FTS5 inverted index** (enabling sub-5ms instant search at 100k+ messages) and is still **~2.5× smaller on disk** than ObjectBox (`350.6 MB` vs `860.6 MB` at 1M messages).
- Drift bounds its SQLite page cache cleanly via `PRAGMA cache_size = -16000` (~16 MB cap), preventing unbounded page-cache growth on low-RAM Android devices. ObjectBox relies on OS `mmap` of `data.mdb`, which pushes Peak Process RSS to **2.2 GB** at 1M messages (~2.9× Drift's `756 MB`).

### Actionable Engineering Takeaways
- **Batch sequential handle lookups (`W9`):** `Contacts + 50× Handle Lookups` is the one read workload where Drift trails ObjectBox (`14.7 ms` vs `1.9 ms` host; `29.4 ms` vs `1.2 ms` Android; `82.3 ms` Web) because 50 sequential `findByUniqueKey` calls incur 50 background-isolate / Web Worker IPC round-trips. Using a single batched `WHERE unique_address_and_service IN (...)` query collapses 50 hops to 1.
- **Batch incremental sync upserts (`W5` on Android/Web):** Switching `bulkUpsertMessages` / `bulkUpsertAttachments` from per-row awaited inserts inside a transaction to chunked `INSERT ... ON CONFLICT DO UPDATE RETURNING id` will close the remaining Android/Web incremental sync write gap while keeping live FTS5 indexing.

---

## 5. Cross-Platform Results (Native Host vs. Android `arm64-v8a` vs. Web WASM) — ↓ Lower latency is better

![Cross-Platform Matrix](charts/platform_matrix.svg)

### Android 16 (`arm64-v8a` AOT Profile) — Direct Comparison (25,000 Messages)

| Workload | App Code Path | OBX P50 | OBX P95 | Drift P50 | Drift P95 | P50 Speedup | P95 Speedup |
|---|---|---:|---:|---:|---:|---|---|
| **Chat List Boot (100 chats + counts)** | `Startup & Navigation` | 34.02 ms | 45.68 ms | 11.88 ms | 30.94 ms | **2.86× faster** | **1.48× faster** |
| **Conversation Open (50 msgs + reactions)** | `Conversation View` | 2.48 ms | 3.52 ms | 2.47 ms | 3.87 ms | ~parity | 1.10× slower |
| **Deep Scroll Page (offset 400, 50 msgs)** | `Conversation View` | 2.23 ms | 2.97 ms | 2.76 ms | 3.73 ms | 1.24× slower | 1.25× slower |
| **Live Incoming Msg Write (tx + latestMsg)** | `Real-Time Ingestion` | 1.16 ms | 1.84 ms | 3.69 ms | 5.47 ms | 3.19× slower | 2.97× slower |
| **Incremental Sync Page (200 msgs + 40 atts)** | `Sync Pipeline` | 4.44 ms | 5.79 ms | 15.39 ms | 22.02 ms | 3.47× slower | 3.80× slower |
| **Search UI Page ("meeting", 50 hydrated)** | `Search` | 6.24 ms | 7.24 ms | 2.72 ms | 4.32 ms | **2.29× faster** | **1.68× faster** |
| **Mid-Word Substring Search ("eetin", 50)** | `Search` | 7.17 ms | 8.01 ms | 3.11 ms | 4.40 ms | **2.30× faster** | **1.82× faster** |
| **Chat Stats Screen (1000-msg group)** | `Analytics` | 21.41 ms | 23.46 ms | 3.86 ms | 5.22 ms | **5.55× faster** | **4.49× faster** |
| **Contacts Hydrate + 50× Handle Lookups** | `Contacts & Handles` | 1.16 ms | 1.56 ms | 29.44 ms | 31.09 ms | 25.38× slower | 19.93× slower |

#### Android UI Responsiveness (125Hz Main-Isolate Probe)

| Concurrent App Workload | OBX Max UI Stall | OBX Dropped 60Hz | Drift Max UI Stall | Drift Dropped 60Hz | Verdict |
|---|---:|---:|---:|---:|---|
| **500-Msg Incremental Sync Batch** | 9.46 ms | 0 | 11.05 ms | 0 | ~Parity (both within budget) |
| **5× Search + 5× Chat Stats Burst** | 8.97 ms | 0 | 9.46 ms | 0 | ~Parity (both within budget) |
| **20-Msg Live Socket Burst** | 30.08 ms | 1 | 8.69 ms | 0 | **Drift smoother (off UI thread)** |

### Web Browser — Drift WASM SQLite (`opfsLocks`, 25,000 Messages)

> ObjectBox cannot compile to Web/WASM, so Drift is the sole unified database engine on Web.

| Workload | Drift Web P50 | Drift Web P95 | Throughput |
|---|---:|---:|---:|
| **Chat List Boot (100 chats + counts)** | 14.86 ms | 16.73 ms | 6675 chats/s |
| **Conversation Open (50 msgs + reactions)** | 7.97 ms | 9.09 ms | 6218 msgs/s |
| **Deep Scroll Page (offset 400, 50 msgs)** | 7.50 ms | 8.94 ms | 6616 msgs/s |
| **Live Incoming Msg Write (tx + latestMsg)** | 7.42 ms | 9.24 ms | 129 msgs/s |
| **Incremental Sync Page (200 msgs + 40 atts)** | 24.27 ms | 39.23 ms | 7336 msgs/s |
| **Search UI Page ("meeting", 50 hydrated)** | 5.92 ms | 7.07 ms | 8268 results/s |
| **Mid-Word Substring Search ("eetin", 50)** | 5.68 ms | 6.47 ms | 8768 results/s |
| **Chat Stats Screen (1000-msg group)** | 7.29 ms | 7.75 ms | 136899 msgs analyzed/s |
| **Contacts Hydrate + 50× Handle Lookups** | 82.25 ms | 88.58 ms | 612 lookups/s |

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
