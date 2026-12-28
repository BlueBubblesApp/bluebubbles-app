#!/usr/bin/env bash
set -euo pipefail

# Rebuilds web/drift_worker.js and downloads the matching web/sqlite3.wasm
# for the sqlite3 package version pinned in pubspec.lock.
#
# Usage:
#   ./scripts/build-web-sqlite-assets.sh            # auto-detects sqlite3 version from pubspec.lock
#   ./scripts/build-web-sqlite-assets.sh 3.8.0      # explicit sqlite3 version override

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ $# -ge 1 && -n "${1:-}" ]]; then
  SQLITE3_VERSION="$1"
else
  SQLITE3_VERSION="$(awk '
    /^  sqlite3:$/ { in_block = 1; next }
    in_block && /^    version: / {
      gsub(/"/, "", $2)
      print $2
      exit
    }
    in_block && /^  [a-zA-Z0-9_]+:$/ { in_block = 0 }
  ' pubspec.lock)"
fi

if [[ -z "${SQLITE3_VERSION:-}" ]]; then
  echo "Error: could not determine sqlite3 version from pubspec.lock" >&2
  exit 1
fi

if command -v fvm >/dev/null 2>&1; then
  DART_CMD=(fvm dart)
else
  DART_CMD=(dart)
fi

echo "==> Compiling web/drift_worker.js from lib/database/drift/connection/drift_worker.dart..."
"${DART_CMD[@]}" compile js -O4 --no-source-maps \
  lib/database/drift/connection/drift_worker.dart \
  -o web/drift_worker.js
rm -f web/drift_worker.js.deps web/drift_worker.js.map

SQLITE3_WASM_URL="https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-${SQLITE3_VERSION}/sqlite3.wasm"
TMP_WASM="$(mktemp "${TMPDIR:-/tmp}/sqlite3.wasm.XXXXXX")"
trap 'rm -f "$TMP_WASM"' EXIT

echo "==> Downloading sqlite3.wasm for sqlite3-${SQLITE3_VERSION}..."
curl -fSL "$SQLITE3_WASM_URL" -o "$TMP_WASM"

# Verify WebAssembly binary magic header (\0asm = 00 61 73 6d)
MAGIC_HEX="$(od -An -tx1 -N4 "$TMP_WASM" | tr -d ' \n')"
if [[ "$MAGIC_HEX" != "0061736d" ]]; then
  echo "Error: downloaded file is not a valid WebAssembly binary (magic: $MAGIC_HEX)" >&2
  exit 1
fi

mv "$TMP_WASM" web/sqlite3.wasm
chmod 644 web/sqlite3.wasm

echo "==> Web SQLite assets updated:"
ls -lh web/drift_worker.js web/sqlite3.wasm
if command -v shasum >/dev/null 2>&1; then
  shasum -a 256 web/drift_worker.js web/sqlite3.wasm
elif command -v sha256sum >/dev/null 2>&1; then
  sha256sum web/drift_worker.js web/sqlite3.wasm
fi
