import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// Runs a read-only ObjectBox query off the UI isolate using ObjectBox's
/// `Store.runInTransactionAsync` when called on the main/UI isolate, or inline
/// inside a synchronous read transaction when already executing on a background
/// isolate (`GlobalIsolate`, `IncrementalSyncIsolate`, etc.).
///
/// [callback] MUST be a top-level or `static` function so it cannot capture
/// non-sendable repository or `Store` references. Both [param] and [R] must be
/// isolate-sendable (pure domain entities, primitives, records, lists, maps).
Future<R> runObxReadOffMain<P, R>(
  obx.Store store,
  R Function(obx.Store store, P param) callback,
  P param,
) {
  if (isIsolate) {
    return Future<R>.value(store.runInTransaction(obx.TxMode.read, () => callback(store, param)));
  }
  return store.runInTransactionAsync(obx.TxMode.read, callback, param);
}
