import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/repositories/interfaces/transaction_runner.dart';

/// Drift/SQLite implementation of [DatabaseTransactionRunner].
class DriftTransactionRunner implements DatabaseTransactionRunner {
  const DriftTransactionRunner(this._db);

  final AppDatabase _db;

  @override
  Future<T> runInTransaction<T>(Future<T> Function() action) {
    return _db.transaction(action);
  }
}
