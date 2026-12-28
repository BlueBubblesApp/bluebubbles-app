import 'package:bluebubbles/database/models.dart';

/// The reply-thread model behind the thread lines: which rows of the message list belong to the same run, decided
/// from message data alone. [ThreadLineSliver] paints from this; rows only ask it whether a label needs
/// [TranscriptMetrics.threadLabelInset]. The line's measurements are in [TranscriptMetrics].
///
/// A run is a contiguous block of rows in one thread part: either the originator's replied-to part followed by its
/// replies, or a reply whose quoted preview is shown followed by the replies after it. Rows join when the newer one is
/// a reply that doesn't show a quoted preview, which is the same rule ([Message.showUpperMessage]) that decides
/// whether the preview is drawn, so the line and the preview can't disagree.
abstract final class ThreadLines {
  /// Identifies the thread part [message] replies to, or null when it isn't a reply.
  static String? replyKey(Message message) =>
      message.threadOriginatorGuid == null || message.isGroupEvent
          ? null
          : '${message.threadOriginatorGuid}:${message.normalizedThreadPart}';

  /// Whether [message]'s row continues the run of the row above it ([older]): it is a reply, and the row above is
  /// either its originator's adjacent part or another reply to the same part.
  static bool joinsAbove(Message message, Message? older) =>
      older != null && replyKey(message) != null && !message.showUpperMessage(older);

  /// Whether the row below ([newer]) continues a run through [message]'s row.
  static bool joinsBelow(Message message, Message? newer) => newer != null && joinsAbove(newer, message);

  /// Whether a label shown above [message]'s first bubble (the sender name) sits inside a run.
  static bool labelInsetAbove(Message message, Message? older, {required bool showsReplyPreview}) =>
      replyKey(message) != null && (showsReplyPreview || joinsAbove(message, older));

  /// Whether a label shown below [part] of [message] (the properties row) sits inside a run.
  static bool labelInsetBelow(Message message, Message? newer, {required MessagePart part, required bool isLastPart}) {
    final isReply = replyKey(message) != null;
    if (!joinsBelow(message, newer)) return isReply && !isLastPart;
    // A reply's whole row is in the run; an originator only has the replied-to part in it
    return isReply || part.coversPartId(newer!.normalizedThreadPart);
  }
}
