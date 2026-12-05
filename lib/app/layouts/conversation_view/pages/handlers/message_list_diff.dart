import 'package:flutter/foundation.dart';

/// The edits that turn one list of rows into another, compared by row key, like native Messages' `ChatItemDiff`.
///
/// Apply [removals] first, in the order given (highest index first, so earlier removals don't shift later ones), then
/// [insertions] in the order given (lowest index first). A row whose key is in both lists but whose position relative
/// to the other kept rows changed (a move) comes out as a removal plus an insertion.
///
/// Rows whose key is unchanged produce no edit at all, however much the data behind them changed: content updates are
/// [MessageState]'s job, not the list's.
@immutable
class MessageListDiff {
  const MessageListDiff._(this.removals, this.insertions);

  static const MessageListDiff empty = MessageListDiff._([], []);

  /// Indices into the old list, highest first.
  final List<int> removals;

  /// Indices into the new list, lowest first.
  final List<int> insertions;

  bool get isEmpty => removals.isEmpty && insertions.isEmpty;

  int get length => removals.length + insertions.length;

  /// Compares [oldKeys] to [newKeys]. Keys must be unique within each list.
  static MessageListDiff between(List<String> oldKeys, List<String> newKeys) {
    if (listEquals(oldKeys, newKeys)) return empty;

    final oldIndexOf = <String, int>{for (int i = 0; i < oldKeys.length; i++) oldKeys[i]: i};

    // Rows present in both lists, in new order, with their old positions
    final sharedNew = <int>[];
    final sharedOld = <int>[];
    for (int j = 0; j < newKeys.length; j++) {
      final i = oldIndexOf[newKeys[j]];
      if (i != null) {
        sharedNew.add(j);
        sharedOld.add(i);
      }
    }

    // The largest set of shared rows already in the right relative order stays put; everything else is a move
    final kept = _longestIncreasing(sharedOld);
    final keptOld = <int>{for (final k in kept) sharedOld[k]};
    final keptNew = <int>{for (final k in kept) sharedNew[k]};

    final removals = <int>[
      for (int i = oldKeys.length - 1; i >= 0; i--)
        if (!keptOld.contains(i)) i,
    ];
    final insertions = <int>[
      for (int j = 0; j < newKeys.length; j++)
        if (!keptNew.contains(j)) j,
    ];
    return MessageListDiff._(removals, insertions);
  }

  /// Positions in [values] of one longest strictly increasing subsequence (patience sorting, O(n log n)).
  static List<int> _longestIncreasing(List<int> values) {
    if (values.isEmpty) return const [];
    // tails[k]: position in values of the smallest tail of an increasing run of length k + 1
    final tails = <int>[];
    final previous = List<int>.filled(values.length, -1);
    for (int p = 0; p < values.length; p++) {
      int lo = 0;
      int hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (values[tails[mid]] < values[p]) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) previous[p] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(p);
      } else {
        tails[lo] = p;
      }
    }
    final result = List<int>.filled(tails.length, 0);
    for (int p = tails.last, k = tails.length - 1; k >= 0; p = previous[p], k--) {
      result[k] = p;
    }
    return result;
  }
}
