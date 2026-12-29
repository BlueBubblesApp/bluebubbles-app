/// Pure-Dart collection chunking extension safe for repositories, isolates, and UI.
extension ListChunkExtension<T> on List<T> {
  /// Splits this list into contiguous sublists of at most [chunkSize] elements
  /// (defaults to `500` to stay safely below SQLite's bind-parameter limit).
  Iterable<List<T>> chunked([int chunkSize = 500]) sync* {
    if (chunkSize <= 0) {
      throw RangeError.value(chunkSize, 'chunkSize', 'Must be positive');
    }
    for (var i = 0; i < length; i += chunkSize) {
      final end = (i + chunkSize < length) ? i + chunkSize : length;
      yield sublist(i, end);
    }
  }
}
