# lib/ — Dart Source Code

## Architecture Layers
| Directory | Role |
|-----------|------|
| `app/` | UI widgets, layouts, screens → `app/CLAUDE.md` |
| `services/` | Business logic, state, network → `services/CLAUDE.md` |
| `database/` | Plain Dart domain entities, Drift SQLite + legacy ObjectBox dual-engine repositories, storage migration → `database/CLAUDE.md` |
| `helpers/` | Cross-cutting utilities (`platform/` capabilities & layout, UI, network, types) → `helpers/CLAUDE.md` |
| `models/` | Cross-cutting DTOs and view models → `models/CLAUDE.md` |
| `utils/` | Low-level pure utilities (logger, color engine, parsers) → `utils/CLAUDE.md` |
| `generated/` | Auto-generated legacy ObjectBox bindings — frozen, do not edit (Drift codegen lives in `database/drift/app_database.g.dart`) |

## Entry Points
- `main.dart` — app init, theme, routing
- `env.dart` — environment config

## Helpers & Utils Routing
- Platform capabilities & layout: `helpers/platform/` (`PlatformCapabilities`, `AppLayout`, `main_platform_hooks`, `windows_clipboard_helper`)
- UI utilities: `helpers/ui/`
- Type extensions: `helpers/types/extensions/extensions.dart`
- Constants: `helpers/types/constants.dart`
- Logging: `utils/logger/logger.dart`
- Color engine: `utils/color_engine/`
- Parsers: `utils/parsers/`
