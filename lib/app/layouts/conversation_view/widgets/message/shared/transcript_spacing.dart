import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_lines.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';

/// The vertical gap between two message rows, decided from both rows at once and applied by the list, the way native
/// Messages decides spacing in its layout rather than in its cells. [MessageHolder] doesn't pad itself against its
/// neighbours.
///
/// Spacing inside a row (between parts, around the sender name, properties and delivered labels) still belongs to
/// [MessageHolder] while a message renders as a single row.
///
/// Gaps only ever go *above* a row. The newest row has nothing below it, which [SendAnimation] relies on: its
/// landing target is measured up from the composer to the bottom edge of the list, so any space under the newest row
/// would make the flying bubble land below the real one.
///
/// The gaps themselves are [TranscriptMetrics] values.
abstract final class TranscriptSpacing {
  /// The gap above [message]'s row, where [older] is the row above it in the same list.
  ///
  /// [threadLines] adds the room thread hooks need; pass it only for lists that paint thread lines.
  /// [isReplyThread] matches [MessageHolder.isReplyThread]: the reply thread view renders earlier game turns in full.
  static double above(Message message, Message? older, {bool threadLines = false, bool isReplyThread = false}) {
    if (older == null || _rendersCompact(message, isReplyThread: isReplyThread)) return 0;

    final metrics = TranscriptMetrics.current;
    double gap = message.sameSender(older) ? 0 : metrics.senderChangeSpace;
    if (threadLines && message.isFromMe! && ThreadLines.joinsAbove(message, older)) {
      // A sent member gets a hook whose curve starts near the top of its bubble; keep it clear of the row above
      gap = max(gap, older.isFromMe! ? metrics.selfReplySpace : metrics.threadBracketClearance);
    }
    return gap;
  }

  /// Rows [MessageHolder] collapses (a kept audio message, an earlier game turn) take no gap above them.
  static bool _rendersCompact(Message message, {required bool isReplyThread}) =>
      (message.itemType == 5 && message.subject != null) || (!isReplyThread && AppSessionTypes.isEarlierTurn(message));
}
