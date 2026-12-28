# services/network/ — Network Communication

## HTTP (`http_service.dart`)
Dio-based REST client. `HttpService` is the entrypoint — it holds core boilerplate and named
sub-service instances. Each sub-service lives in `api/` and handles one domain area → `api/CLAUDE.md`

**Sub-services (accessed via `HttpSvc.<sub-service>.<method>()`):**
| Property | Class | File | Key Methods |
|---|---|---|---|
| `server` | `ServerApi` | `api/server_api.dart` | `ping`, `subscription`, `lockMac`, `restartImessage`, `serverInfo`, `softRestart`, `hardRestart`, `checkUpdate`, `installUpdate`, `getTotalStats`, `getMediaStats`, `getLogs`, `landingPage` |
| `fcm` | `FcmApi` | `api/fcm_api.dart` | `addDevice`, `getServiceAccount` |
| `attachment` | `AttachmentApi` | `api/attachment_api.dart` | `fetch`, `download`, `downloadLivePhoto`, `downloadBlurhash`, `upload`, `getCount` |
| `chat` | `ChatApi` | `api/chat_api.dart` | `query`, `getMessages`, `modifyParticipant`, `leave`, `setDisplayName`, `create`, `getCount`, `fetchOne`, `markRead`, `markUnread`, `shouldShareContact`, `shareContact`, `getIcon`, `setIcon`, `removeIcon`, `delete`, `deleteMessage` |
| `message` | `MessageApi` | `api/message_api.dart` | `getCount`, `query`, `fetchOne`, `downloadEmbeddedMedia`, `sendText`, `sendAttachment`, `sendAttachmentChunked` (**v2 only**, files over 20 MB), `sendMultipart`, `getAppMessage`, `sendAppMessage`, `sendTapback`, `unsend`, `edit`, `notify`, `getScheduled`, `createScheduled`, `updateScheduled`, `deleteScheduled`, `createPoll` / `votePoll` / `addPollOption` (**v2 only**, gate on `ServerDetails.supportsPolls`) |
| `handle` | `HandleApi` | `api/handle_api.dart` | `handleCount`, `handles`, `handle`, `handleFocusState`, `handleiMessageState`, `handleFaceTimeState` |
| `contact` | `ContactApi` | `api/contact_api.dart` | `fetchAll`, `fetchAllPages` (pages by 1,000 on v2; throws rather than return a partial list), `query`, `create`, `update` / `delete` (batch, by server `id`) |
| `backup` | `BackupApi` | `api/backup_api.dart` | `getTheme`, `setTheme`, `deleteTheme`, `getSettings`, `setSettings`, `deleteSettings` |
| `faceTime` | `FaceTimeApi` | `api/facetime_api.dart` | `answer`, `leave`, `call` (outgoing, **v2 only** — gate on `ServerDetails.supportsFaceTimeCalls`; throws `FaceTimeException`) |
| `icloud` | `iCloudApi` | `api/icloud_api.dart` | `getDevices`, `refreshDevices`, `getFriends`, `refreshFriends`, `getAccountInfo`, `getAccountContact`, `setAccountAlias` |
| `firebase` | `FirebaseApi` | `api/firebase_api.dart` | `getFirebaseProjects`, `getGoogleInfo`, `getServerUrlRTDB`, `getServerUrlCF`, `setRestartDateCF` |
| `genmoji` | `GenmojiApi` | `api/genmoji_api.dart` | `status`, `create`, `library` (ETag → null on 304), `libraryImages` (≤50, ≤320px), `libraryImage`, `deleteFromLibrary` — **v2 only**, gate on `ServerDetails.supportsGenmoji`; UI goes through `GenmojiLibrarySvc` for the library |
| `sticker` | `StickerApi` | `api/sticker_api.dart` | `library` (all pages), `image` (`size` picks and scales a rendition, converted to PNG/GIF/JPEG unless `original`: never draw `original` bytes, they're HEIC), `send` (`message/sticker`, optional `tapback`/`remove`). **v2 only**; sticker tapbacks gate on `ServerDetails.supportsStickerTapbacks` |

**Refusals:** `server_refusal.dart` (`ServerRefusal.from`) reads the server's error envelope (message, reason, `purchase_url`, status) from a `Response`, `DioException` or bare body, bytes included. `stickerRefusal()`, `GenmojiApi`'s `GenmojiException` and `SubscriptionSvc.refused` all use it.

**Core utilities (on `HttpService` directly):**
- `runApiGuarded()` — wraps every call; handles retries on 502, propagates errors
- `buildQueryParams(map)` — injects auth GUID; call this on every request
- `returnSuccessOrError(response)` — validates status code
- `dio`, `origin`, `apiRoot`, `apiRootV2`, `headers`, `originOverride` — request infrastructure
- `apiRootV2` (`/api/v2`) is served only by the Swift server; gate on `ServerDetails.isV2Server` (from `server/info`'s `api_versions`)
- `downloadFromUrl()`, `downloadAppleEmojiFont()` — utility downloads
- Timeouts configured globally from settings (`apiTimeout`); don't override per-request, except where a request
  can't fit in it:
  - routes that answer only once iMessage has acted (sends, tapbacks, edits, unsends, `chat/new`) wait
    `MessageApi.awaitsIMessageTimeout` (5m15s) to receive, via `_awaitsIMessage` in `message_api.dart`
  - uploads (`sendAttachment`, every `sendAttachmentChunked` slice, `attachment.upload`) take `sendTimeout * 12`;
    large downloads (attachments, icons, contacts, iCloud) take `receiveTimeout * 12`

**Adding a new endpoint:**
1. Find the right sub-service in `api/` (or add a new file for a new domain)
2. Add the method there, accepting `BaseApi _svc` calls for `dio`, `apiRoot`, etc.
3. Never add request methods directly to `HttpService`

See `.claude/rules/api.md` for full HTTP conventions.

## Subscription (`subscription_service.dart`)
`SubscriptionSvc`: whether the server holds Pro, which games, stickers and Genmoji need. Asks `server.subscription()` at startup, on resume and on every server change; `runApiGuarded` reports any `402` to it (`refused`), which covers tokens without `server:admin` that can't ask. Gate an entry point on `locked` (the server said no, it can't be reached to ask (`offline`, rechecked when the socket reconnects), or Developer Tools' "Disable Subscription Features", `debugDisabled`) and show `showSubscriptionRequired` (`app/components/subscription_required.dart`), which says "Server Offline" with Retry while `offline`; gate offering something on `hasPro` (known yes). Unknown is neither, so the `402` path still decides.

## WebSocket (`socket_service.dart`)
socket_io_client connection to the BlueBubbles server. Don't create additional
`Socket` instances — one connection is managed here.

- State: `Rx<SocketState>` — `connected / disconnected / error / connecting / reconnecting`.
  `state` is the single source of truth; `handleStatusUpdate()` compares against it,
  so anything that changes the connection must write to it.
- **Three separate concerns, one owner each** (see ADR-014 in `docs/DECISIONS.md`):
  1. Retrying a transient failure → socket.io's own reconnect (unlimited attempts,
     backoff capped at 60s). **Never call `setReconnectionAttempts()`** — a finite cap
     makes socket.io stop permanently.
  2. Rebuilding the connection → `restartSocket()`, driven by `_runUrlDiscovery()`,
     a connectivity change, or an explicit config change. Only for things a `Manager`
     can't re-read at runtime: the URL, auth guid, headers.
  3. Staying down while backgrounded → `connectionDesired`, via
     `disconnect()` / `resumeConnection()`. Write it through `_setConnectionDesired()`.
- `enableForceNew()` is **required**. Without it `io()` returns the same cached
  `Socket`/`Manager`, pinned to the auth query and headers it was first built with.
- Restarts must clear Manager-level listeners (`onError`, `onReconnect*`) by hand —
  `Socket.dispose()` only clears socket-level ones. `_eventUnsubscribers` handles this.
- Every await in a discovery round is bounded by `_urlDiscoveryTimeout`, and the
  rebuild runs after the `finally`. Rediscovery is the only recovery from
  `_socketGaveUp`, so a wedged `_urlDiscoveryInProgress` disables it for the process.
- Connectivity changes (`Connectivity()` stream) drop a stale localhost origin
  override **and** rebuild (debounced) when the network returns — socket.io's backoff
  can be a minute out and `Socket.connect()` can't shorten it. Subscribed once, not per
  rebuild. On Android, with no network at all the socket is closed and reports "No network
  connection"; `startSocket()` refuses to run until a network event arrives. Desktop ignores
  `none`: Windows reports it whenever NCSI finds no internet, even with the server on the LAN.
- The 1.x server's engine.io heartbeat takes up to ~3 min to notice a dead connection
  (pingInterval 60s + pingTimeout 120s); v2 uses engine.io's defaults (25s + 20s, ~45s).
  Either way the client runs its own over the socket, on every server version:
  `get-fcm-client` with an ack, every 30s, 5s to answer, a miss retries immediately,
  rebuild after 2 misses. v2 acks it with a fixed pong (the only client-sent event it
  answers). `checkConnection()` sends one now — called on desktop resume and (debounced)
  on connectivity changes.
  There's no separate HTTP internet probe; it flagged working sockets on slow replies.
  Never use `get-server-config`: the server deletes the password from its live config.
- The socket follows the origin it dials (`_dialedOrigin`): anything that changes the
  LAN override calls `followOrigin()` once the value settles (`detectLocalhost()` does
  this itself), which rebuilds only if the origin actually moved.
- Connection errors and two missed heartbeats clear a LAN override before rebuilding onto the remote URL.
  Resume preserves the override until a failure; explicit "Fetch Latest URL" clears it immediately.
  `saveNewServerUrl()` only clears it when the configured remote address changes.
- Error logs are throttled per signature (`_errorLog`); a single-slot throttle would
  alternate between the differing payloads socket.io emits per failed attempt.
- On resume, `StartupTasks.onAppResume()` rebuilds the socket **before**
  `detectLocalhost()`, then again only if the resolved origin actually moved.

## TLS / Certificates & HTTP Adapter
- `http_client_adapter_factory.dart` (`_native.dart` / `_web.dart`) — conditional `HttpClientAdapter` factory (`IOHttpClientAdapter` with self-signed & Android user certs on native, `BrowserHttpClientAdapter` on web)
- `websocket_adapter.dart` (`_native.dart` / `_web.dart`) — custom `HttpClientAdapter` for self-signed cert support on native (bypassed on web)
- `http_overrides.dart` — global `HttpOverrides` for certificate validation
- `user_certificates.dart` (`_native.dart` / `_web.dart`) — user-added certificate management (Android native injection; null on web)

## Downloads (`downloads_service.dart`)
Attachment download state machine:
`queued → downloading → processing → complete / error`
- Concurrent download management
- EXIF extraction and format conversion post-download

## Firebase (`firebase/`) → `firebase/CLAUDE.md`
- `cloud_messaging_service.dart` — FCM device token registration (Android + Desktop)
- `firebase_database_service.dart` — Firebase Dart client setup for Desktop/Web; config fetching with fallback URLs
