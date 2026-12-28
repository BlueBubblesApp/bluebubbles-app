# BlueBubbles Web Deployment Guide

This guide covers building, hosting, and configuring the BlueBubbles Flutter Web client with its Drift SQLite WASM storage backend (`web/drift_worker.js` and `web/sqlite3.wasm`).

## Prerequisites

- **Flutter SDK** matching the repo's FVM version (Flutter 3.50.0 / Dart 3.14.0).
- **Web SQLite assets** present in `web/`:
  - `web/drift_worker.js` — compiled from `lib/database/drift/connection/drift_worker.dart`
  - `web/sqlite3.wasm` — compiled SQLite3 WASM module matching the pinned `sqlite3` version in `pubspec.lock`

Both assets are checked into `web/`. Whenever `drift` or `sqlite3` is upgraded in `pubspec.yaml` / `pubspec.lock`, regenerate them in one command:

```bash
./scripts/build-web-sqlite-assets.sh
```

## Building for Production

Build the release bundle from the repository root:

```bash
fvm flutter build web --release
```

If serving from a sub-path rather than the root of a domain (for example, `https://example.com/web/`), pass `--base-href` with leading and trailing slashes:

```bash
fvm flutter build web --release --base-href /web/
```

The production output is written to `build/web/` and automatically includes `drift_worker.js`, `sqlite3.wasm`, `flutter_bootstrap.js`, and `manifest.json`.

## Deploying to GitHub Pages

1. Build the release bundle with the appropriate `--base-href`:
   - Custom domain / root subdomain (e.g. `https://web.bluebubbles.app/`):
     ```bash
     fvm flutter build web --release --base-href /
     ```
   - Repository subpath (e.g. `https://<org>.github.io/<repo>/`):
     ```bash
     fvm flutter build web --release --base-href /<repo>/
     ```
2. Publish the contents of `build/web/` to your `gh-pages` branch (or via GitHub Actions using `actions/upload-pages-artifact` + `actions/deploy-pages`).
3. If using a custom domain (such as `web.bluebubbles.app`), include a `CNAME` file containing the hostname in the published root and enable **Enforce HTTPS** in the repository's Pages settings.

## Enabling OPFS via Cloudflare Transform Rules

Drift's `WasmDatabase.open()` automatically probes the browser and selects the fastest available SQLite persistence backend:

| Backend | Requirements | Characteristics |
| --- | --- | --- |
| **OPFS** (`opfsShared` / `opfsSimple`) | Secure context (HTTPS) + Cross-Origin Isolation (`SharedArrayBuffer` enabled) | Fastest read/write performance; native-like synchronous file access inside a Web Worker; shared across tabs via `SharedWorker` when supported. |
| **`sharedIndexedDb`** (automatic fallback) | Secure context (HTTPS) + IndexedDB | Works without cross-origin isolation headers (e.g. plain GitHub Pages without Cloudflare); slightly slower commits than OPFS but fully persistent and shared across tabs. |
| **In-memory** (last-resort fallback) | Restricted/private browsing modes where IndexedDB & OPFS are blocked | Non-persistent; cleared on reload. |

GitHub Pages does not allow setting custom HTTP response headers directly. When serving the web app behind Cloudflare (e.g. `web.bluebubbles.app`), configure a **Cloudflare Response Header Transform Rule** to enable Cross-Origin Isolation so modern browsers unlock OPFS:

1. Open the Cloudflare Dashboard for your zone and go to **Rules → Transform Rules → Modify Response Header**.
2. Create a new rule (for example, `BlueBubbles Web Cross-Origin Isolation`).
3. **Scope the rule strictly to the web client subdomain** so other subdomains, docs, or embeds on the apex domain are unaffected:
   - Expression: `(http.host eq "web.bluebubbles.app")`
4. Add the following two **Set static** response headers:
   - `Cross-Origin-Opener-Policy`: `same-origin`
   - `Cross-Origin-Embedder-Policy`: `credentialless`
5. Deploy the rule and verify in browser DevTools console on the deployed page:
   - `window.crossOriginIsolated === true`
   - `typeof SharedArrayBuffer !== 'undefined'`

> **Why `credentialless` instead of `require-corp`?**
> `Cross-Origin-Embedder-Policy: credentialless` enables `SharedArrayBuffer` and OPFS while still allowing cross-origin media, link previews, avatars, and BlueBubbles server attachments to load without requiring every remote server to send `Cross-Origin-Resource-Policy: cross-origin`.
>
> **Note on Safari:** Safari does not yet support `COEP: credentialless` for cross-origin isolation; Drift detects the missing feature automatically and falls back cleanly to `sharedIndexedDb` with no user intervention.

## BlueBubbles Server HTTPS & CORS Requirements

Because the web app runs inside a browser sandbox over HTTPS:

1. **HTTPS Server URL Required (No Mixed Content):**
   - Browsers block HTTP API (`fetch` / XHR) and `ws://` WebSocket connections from an `https://` origin.
   - Your BlueBubbles macOS server must be reachable over `https://` with a browser-trusted TLS certificate (for example via Cloudflare Tunnel, Zrok, Ngrok, or a reverse proxy with Let's Encrypt). Self-signed certificates cannot be bypassed from JavaScript in a browser.
2. **CORS Configuration:**
   - The BlueBubbles Server must allow requests from the web client's origin (e.g. `https://web.bluebubbles.app`) via `Access-Control-Allow-Origin` and permit Socket.IO WebSocket upgrades.
   - If using a reverse proxy in front of BlueBubbles Server, ensure `OPTIONS` preflight requests, WebSocket `Upgrade` / `Connection` headers, and `Range` headers (for video/audio streaming) are forwarded cleanly.
3. **Browser Notifications & Persistent Storage:**
   - The Browser Notification API and `navigator.storage.persist()` require a secure context (`https://` or `http://localhost`).
   - BlueBubbles requests `navigator.storage.persist()` automatically on database open on a best-effort basis to reduce browser storage eviction risk.
