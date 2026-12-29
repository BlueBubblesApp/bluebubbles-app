# scripts/ — Developer Scripts

## dart-fix-common-issues.sh
Runs `dart fix --apply` across the project to automatically resolve common lint issues (unused imports, deprecated APIs, etc.).

```bash
bash scripts/dart-fix-common-issues.sh
```

Run this after making broad changes or before committing if the linter is reporting auto-fixable issues.

## bump_desktop_versions.dart
Sets the 4-digit desktop version in every spot it's hardcoded:

| File | What |
|---|---|
| `windows/runner/Runner.rc` | `VERSION_AS_NUMBER` (comma form) + `VERSION_AS_STRING` |
| `windows/bluebubbles_installer_script.iss` | `MyAppVersion` |
| `pubspec.yaml` | `msix_version` |
| `snap/snapcraft.yaml` | `version` |
| `linux/build.sh` | the `jq '.version = ...'` injection |
| `flatpak/…metainfo.xml` | prepends a `<release>` entry dated today + repoints the tag-pinned screenshot URLs |

Everything but the flatpak entry is a straight substitution; the flatpak entry differs by release type.

```bash
dart run scripts/bump_desktop_versions.dart --beta 2.1.0.0   # flatpak entry gets type="development"
dart run scripts/bump_desktop_versions.dart 2.1.0.0          # full release; warns you to write the changelog
dart run scripts/bump_desktop_versions.dart --tag 2.1.0+91 2.1.0.0   # desktop-only release tag
```

`--test <X.Y.Z.N>` is for CI: `desktop-builds.yml` stamps every manual run with a test version so
it installs over the previous one. It allows any 4th digit and skips `msix_version` (the store msix must
stay `.0`; `build.ps1` versions the sideload msix itself) and the flatpak entry.

`--tag` (also `--tag=…`) overrides the release tag the flatpak
`<url>` and screenshots point at — use it when the desktop build gets its own tag instead of riding the pubspec one.
A leading `v` and any `+` are normalized for you.

Dart rather than shell so there's one implementation for both PowerShell and bash. It runs from any
cwd and preserves each file's existing line endings (the working tree is CRLF under `core.autocrlf`
even though the repo blobs are LF, which trips up `$`-anchored shell regexes).

With `--beta` the flatpak entry is a bare `type="development"` one-liner. Without it, you get a full
release entry pre-filled with a `<url>` (derived from pubspec's `version: X.Y.Z+build`, which is what
the git tag keys off) and a `<description>` skeleton in the usual Big Stuff / Small Stuff shape. The
script warns you to replace its `TODO` items — Flathub ships a blank changelog otherwise.

Idempotent — re-running with the same version won't add a duplicate flatpak release entry, though it
does repoint that entry's `<url>` if the tag changed, so a corrected `--tag` can be applied by just
re-running. Exits 1 if any expected line stops matching, so a renamed field fails loudly instead of
silently skipping.

`pubspec.yaml`'s `version:` (Flutter version+build) is bumped separately, by hand. The flatpak
`<url>` and screenshots key off *that* value, not the 4-digit desktop version, so bump
pubspec first and this script will pick it up — or pass `--tag` when the desktop release has its own.

## run_db_benchmark.sh & generate_benchmark_report.py
Standardized runner and SVG/Markdown report generator for comparing the Drift (SQLite WAL) and ObjectBox (LMDB) database backends across BlueBubbles' real repository workloads (`25k`, `100k`, and `1,000,000` message archives).

```bash
./scripts/run_db_benchmark.sh --native                  # Host Drift vs ObjectBox (25k, 100k, 1M)
./scripts/run_db_benchmark.sh --android <device-id>     # Real Android arm64-v8a AOT Profile (25k)
./scripts/run_db_benchmark.sh --web                     # Real Browser Release WASM opfsLocks (25k)
./scripts/run_db_benchmark.sh --report-only             # Re-render report & SVGs from existing JSON
```

Raw machine-readable results are written to `build/benchmarks/{native,android,web}_results.json` (gitignored). `generate_benchmark_report.py` + `benchmark_html_template.py` (zero third-party Python dependencies) ingest those JSON files and emit `docs/benchmarks/drift_vs_objectbox_report.md`, the self-contained interactive dashboard `docs/benchmarks/drift_vs_objectbox_report.html` (with 3D scaling landscape, human-perceptibility threshold slider, and explicit `↓`/`↑` directionality badges), and 6 SVG charts in `docs/benchmarks/charts/`.
