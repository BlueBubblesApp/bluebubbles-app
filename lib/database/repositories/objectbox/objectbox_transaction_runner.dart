import 'dart:async';

import 'package:bluebubbles/database/repositories/interfaces/transaction_runner.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox implementation of [DatabaseTransactionRunner].
///
/// ObjectBox's native `Store.runInTransaction` only supports synchronous callbacks,
/// so async multi-repository transactions are serialized via a re-entrant
/// [Zone]-aware mutex that avoids deadlocking on nested calls.
class ObjectBoxTransactionRunner implements DatabaseTransactionRunner {
  ObjectBoxTransactionRunner(this._store);

  final obx.Store _store;

  static final Object _txZoneKey = Object();

  Future<void> _tail = Future<void>.value();

  @override
  Future<T> runInTransaction<T>(Future<T> Function() action) {
    if (_store.isClosed()) {
      return Future<T>.error(StateError('ObjectBox store is closed'));
    }

    if (identical(Zone.current[_txZoneKey], this)) {
      return action();
    }

    final previous = _tail;
    final gate = Completer<void>();
    _tail = gate.future;

    return _runSerialized(previous, gate, action);
  }

  Future<T> _runSerialized<T>(
    Future<void> previous,
    Completer<void> gate,
    Future<T> Function() action,
  ) async {
    await previous;
    try {
      return await runZoned(action, zoneValues: {_txZoneKey: this});
    } finally {
      gate.complete();
    }
  }
}
