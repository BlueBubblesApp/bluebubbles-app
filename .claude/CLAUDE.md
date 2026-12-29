# Claude Workflow — BlueBubbles

## Rules
Detailed coding standards live in `.claude/rules/`:
- `frontend.md` — widget patterns, state, theming, capabilities/layout, naming
- `api.md` — HTTP calls, interface→action pattern, error handling
- `database.md` — Drift SQLite + legacy ObjectBox dual-engine persistence, repositories, entities, migrations
- `services.md` — service access, event dispatch, execution/media services, method channels, navigation
- `git.md` — commit message format

## Architecture & Design Decisions
- `docs/ARCHITECTURE.md` — how the system's major subsystems work and interact
- `docs/DECISIONS.md` — why key design choices were made (isolate pattern, GetIt vs GetX, ChatState, etc.)
- `docs/COMMON_TASKS.md` — step-by-step recipes for frequent development tasks
- `docs/MESSAGE_RECEIVE_FLOW.md` — end-to-end trace: socket → queue → DB → state → UI
- `docs/MESSAGE_SEND_FLOW.md` — end-to-end trace: send button → tempGuid → HTTP + socket race → real GUID swap
- `docs/models.md` — reference for the DB entity / DTO model landscape (`lib/database/`, `lib/models/`)
- `docs/THEMING_AND_COMPONENTS.md` — reusable `BBScaffold`/`BBAppBar`/`BBChip`/dialog wrappers, skin vs. theme mechanics, color access patterns

## Before Making Changes
- Check for `CLAUDE.md` in the target directory
- Read root `CLAUDE.md` for architecture orientation
- For non-trivial tasks, read `docs/ARCHITECTURE.md` and the relevant section of `docs/DECISIONS.md`
- Load the relevant rule file(s) from `.claude/rules/` before writing code

## Code Generation
After editing Drift table definitions in `lib/database/drift/tables/` or `lib/database/drift/app_database.dart`:
→ `dart run build_runner build --delete-conflicting-outputs`
→ Never edit `lib/database/drift/app_database.g.dart` directly
→ Never edit frozen legacy ObjectBox entities in `lib/database/io/` or `lib/generated/objectbox.g.dart`

## Lint / Style
- `bash scripts/dart-fix-common-issues.sh` — runs `dart fix --apply` for common issues
- Line length: 120 chars

## Testing
UI and platform behavior has no automated coverage: verify by running the target platform.
Pure logic can have unit tests in `test/` (e.g. `test/collections/`): run `flutter test`. The build needs a `.env`
file at the repo root (it's a declared asset and gitignored); an empty one is fine for tests.

## Branches
Branch off `master`; PRs target `master`. PR checks (`.github/workflows/pr-check.yml`) run analyze, then
unsigned Windows/Linux/Android compiles. Release builds come from `desktop-builds.yml` / `android-builds.yml` (tags or manual
runs). Nothing deploys automatically.
