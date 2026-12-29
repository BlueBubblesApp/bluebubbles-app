import 'package:drift/wasm.dart';

/// Web worker entrypoint compiled to `web/drift_worker.js` via `dart compile js`.
///
/// Hosts the Drift SQLite WASM worker (supporting both DedicatedWorker and
/// SharedWorker modes) consumed by [WasmDatabase.open] in `connection_web.dart`.
void main() {
  WasmDatabase.workerMainForOpen();
}
