/// Backend-agnostic transaction executor registered in GetIt alongside repositories.
abstract interface class DatabaseTransactionRunner {
  /// Executes [action] inside an atomic database transaction.
  Future<T> runInTransaction<T>(Future<T> Function() action);
}
