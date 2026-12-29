#!/usr/bin/env bash
# Standardized Drift vs. ObjectBox App-Workload Benchmark Runner
#
# Usage:
#   ./scripts/run_db_benchmark.sh --native
#   ./scripts/run_db_benchmark.sh --native --android emulator-5554 --web
#   ./scripts/run_db_benchmark.sh --report-only
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -z "${FLUTTER_BIN:-}" ]]; then
  if [[ -x "$ROOT_DIR/.fvm/flutter_sdk/bin/flutter" ]]; then
    FLUTTER_BIN="$ROOT_DIR/.fvm/flutter_sdk/bin/flutter"
  elif [[ -x "/Users/zach.shames/fvm/versions/3.50.0/bin/flutter" ]]; then
    FLUTTER_BIN="/Users/zach.shames/fvm/versions/3.50.0/bin/flutter"
  else
    FLUTTER_BIN="$(command -v flutter)"
  fi
fi
OUT_DIR="build/benchmarks"
mkdir -p "$OUT_DIR"

RUN_NATIVE=false
RUN_ANDROID=false
RUN_WEB=false
ANDROID_DEVICE=""

if [[ $# -eq 0 ]]; then
  RUN_NATIVE=true
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --native) RUN_NATIVE=true; shift ;;
    --android) RUN_ANDROID=true; ANDROID_DEVICE="${2:-}"; shift 2 ;;
    --web) RUN_WEB=true; shift ;;
    --all) RUN_NATIVE=true; RUN_WEB=true; shift ;;
    --report-only) RUN_NATIVE=false; RUN_ANDROID=false; RUN_WEB=false; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

extract_json() {
  local log_file="$1"
  local dest_file="$2"
  python3 - "$log_file" "$dest_file" <<'PY'
import json, re, sys
log_path, out_path = sys.argv[1], sys.argv[2]
text = open(log_path, encoding="utf-8", errors="replace").read()
m = re.search(r"<<<BB_BENCH_JSON_START>>>(.*?)<<<BB_BENCH_JSON_END>>>", text, re.S)
if not m:
    raise SystemExit(f"Could not find benchmark JSON markers in {log_path}")
chunks = re.findall(r"<<<BB_BENCH_CHUNK>>>([^\r\n]+)", m.group(1))
payload = json.loads("".join(chunks))
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
print(f"Extracted {out_path} ({len(payload.get('runs', []))} runs)")
PY
}

if [[ "$RUN_NATIVE" == "true" ]]; then
  echo "==> Running Native Host Dual-Engine Benchmark (25k & 100k)..."
  BB_BENCH_OUT="$OUT_DIR/native_results.json" \
    "$FLUTTER_BIN" test --no-pub --run-skipped --tags benchmark test/benchmarks/app_db_benchmark_test.dart
fi

if [[ "$RUN_ANDROID" == "true" ]]; then
  if [[ -z "$ANDROID_DEVICE" ]]; then
    echo "ERROR: --android requires a device ID (e.g. --android emulator-5554)" >&2
    exit 2
  fi
  echo "==> Running Android AOT Profile Dual-Engine Benchmark on $ANDROID_DEVICE..."
  ANDROID_LOG="$OUT_DIR/android_run.log"
  rm -f "$ANDROID_LOG"
  # Run until <<<BB_BENCH_JSON_END>>> appears, then stop cleanly.
  "$FLUTTER_BIN" run --profile --flavor beta -d "$ANDROID_DEVICE" -t test/benchmarks/android_benchmark_main.dart --no-pub \
    > "$ANDROID_LOG" 2>&1 &
  FLUTTER_PID=$!
  for _ in $(seq 1 300); do
    if grep -q "<<<BB_BENCH_JSON_END>>>" "$ANDROID_LOG" 2>/dev/null; then
      break
    fi
    if grep -q "<<<BB_BENCH_ERROR>>>" "$ANDROID_LOG" 2>/dev/null; then
      kill "$FLUTTER_PID" 2>/dev/null || true
      cat "$ANDROID_LOG"
      exit 1
    fi
    if ! kill -0 "$FLUTTER_PID" 2>/dev/null; then
      break
    fi
    sleep 1
  done
  kill "$FLUTTER_PID" 2>/dev/null || true
  wait "$FLUTTER_PID" 2>/dev/null || true
  extract_json "$ANDROID_LOG" "$OUT_DIR/android_results.json"
fi

if [[ "$RUN_WEB" == "true" ]]; then
  echo "==> Building & running Web WASM Drift Benchmark (release, headless Chromium/Brave)..."
  CHROME_BIN="${CHROME_EXECUTABLE:-}"
  if [[ -z "$CHROME_BIN" ]]; then
    if [[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]]; then
      CHROME_BIN="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    elif [[ -x "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" ]]; then
      CHROME_BIN="/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"
    else
      CHROME_BIN="$(command -v google-chrome || command -v chromium || true)"
    fi
  fi
  if [[ -z "$CHROME_BIN" ]]; then
    echo "ERROR: No Chrome/Chromium/Brave executable found. Set CHROME_EXECUTABLE." >&2
    exit 1
  fi

  "$FLUTTER_BIN" build web --release -t test/benchmarks/web_benchmark_main.dart --no-pub

  python3 - "$CHROME_BIN" "$OUT_DIR/web_results.json" <<'PY'
import functools, http.server, json, os, shutil, socketserver, subprocess, sys, tempfile, threading, time

chrome_bin, out_path = sys.argv[1], sys.argv[2]
done_event = threading.Event()
err_msg = [None]

class BenchHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        # Enable SharedArrayBuffer / OPFS for real production WASM SQLite storage.
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()

    def log_message(self, fmt, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length).decode("utf-8", errors="replace")
        if self.path == "/__bench_result":
            payload = json.loads(body)
            with open(out_path, "w", encoding="utf-8") as f:
                json.dump(payload, f, indent=2)
            self.send_response(200)
            self.end_headers()
            print(f"Captured Web WASM results -> {out_path} ({payload['environment'].get('storageImplementation')})")
            done_event.set()
        elif self.path == "/__bench_error":
            err_msg[0] = body
            self.send_response(200)
            self.end_headers()
            done_event.set()
        else:
            self.send_response(404)
            self.end_headers()

handler = functools.partial(BenchHandler, directory="build/web")
httpd = socketserver.TCPServer(("127.0.0.1", 0), handler)
port = httpd.server_address[1]
server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
server_thread.start()

profile_dir = tempfile.mkdtemp(prefix="bb_web_bench_chrome_")
proc = subprocess.Popen(
    [
        chrome_bin,
        "--headless=new",
        "--disable-gpu",
        "--no-first-run",
        "--no-default-browser-check",
        f"--user-data-dir={profile_dir}",
        f"http://127.0.0.1:{port}/",
    ],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)
try:
    if not done_event.wait(timeout=180):
        raise SystemExit("Timed out waiting 180s for Web WASM benchmark result")
    if err_msg[0]:
        raise SystemExit(f"Web WASM benchmark failed:\n{err_msg[0]}")
finally:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
    httpd.shutdown()
    shutil.rmtree(profile_dir, ignore_errors=True)
PY
fi

echo "==> Generating standardized SVG charts, Markdown report, and interactive HTML dashboard..."
python3 scripts/generate_benchmark_report.py \
  --native "$OUT_DIR/native_results.json" \
  --android "$OUT_DIR/android_results.json" \
  --web "$OUT_DIR/web_results.json" \
  --out-doc docs/benchmarks/drift_vs_objectbox_report.md \
  --out-html docs/benchmarks/drift_vs_objectbox_report.html \
  --charts-dir docs/benchmarks/charts
