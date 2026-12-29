# database/html/ — Non-DB Web Compile Stubs

Minimal web-only stubs for native-only packages that have no Web implementation so shared code compiles cleanly for browsers without `dart:io` or native FFI imports:

| File | Purpose |
|------|---------|
| `launch_at_startup.dart` | No-op stub for desktop `launch_at_startup` package |
| `media_kit.dart` | Type/widget stubs for `media_kit` / `media_kit_video` (Web uses `WebMediaPlayerAdapter` via `video_player` instead) |
| `network_tools.dart` | No-op stub for LAN subnet scanner (`network_tools_flutter`) |

All data persistence on Web uses Drift (`sqlite3.wasm` + `drift_worker.js`) and the shared plain-Dart domain entities in `lib/database/entities/` — do not add database model stubs here.
