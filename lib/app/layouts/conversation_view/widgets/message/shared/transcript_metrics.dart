import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/widgets.dart';

/// Every measurement of the conversation transcript, in one place per skin, like native Messages' `CKUIBehavior`.
///
/// Widgets that have to line up with each other (bubbles, avatars, labels, thread lines, row gaps) read their numbers
/// from here instead of repeating literals, so changing one can't leave the others behind. Use [current] for the
/// active skin.
@immutable
class TranscriptMetrics {
  const TranscriptMetrics._({required this.avatarSize});

  static const TranscriptMetrics ios = TranscriptMetrics._(avatarSize: 30);
  static const TranscriptMetrics material = TranscriptMetrics._(avatarSize: 35);

  /// The metrics for the active skin. Samsung shares Material's.
  static TranscriptMetrics get current => CurrentSkin.iOS ? ios : material;

  // List

  /// Horizontal inset of every row from the list's edges.
  final double listEdgeInset = 5;

  // Avatars

  /// Diameter of a sender's avatar beside received bubbles.
  final double avatarSize;

  /// Space between the row's leading edge and the avatar.
  final double avatarLeading = 5;

  /// Width reserved for the avatar column at avatar scale 1.
  final double avatarColumnWidth = 35;

  /// How far received content is pushed in for the avatar column: zero when avatars aren't shown.
  double avatarInset({required bool showAvatars, required double avatarScale}) =>
      showAvatars ? avatarColumnWidth * avatarScale : 0;

  // Bubbles

  /// Space a bubble reserves on its tail side for the tail ([TailClipper]); content and the bubble body start after
  /// it.
  final double tailGutter = 10;

  /// Widest a bubble may be, as a fraction of the conversation's width.
  final double maxBubbleWidthFactor = 0.75;

  /// Widest a bubble may be in this conversation.
  double maxBubbleWidth(BuildContext context) => NavigationSvc.width(context) * maxBubbleWidthFactor;

  /// Vertical padding around each part of a message.
  final double partSpacing = 3;

  /// Padding below a media collection part, in place of [partSpacing].
  final double collectionBottomSpacing = 5;

  // Labels

  /// Leading inset of a sender name above received bubbles.
  final double senderLabelInset = 25;

  /// Leading / trailing inset of the small labels under a bubble (reply count, edited, delivered) and of earlier game
  /// turns.
  final double labelInset = 15;

  /// Padding around the timestamp shown between messages far apart in time.
  final double timestampSeparatorPadding = 14;

  /// How far a drag pulls rows aside to show each message's time ([TimestampDrawer]), like native Messages'
  /// transcript drawer.
  final double timestampDrawerWidth = 70;

  // Row gaps (TranscriptSpacing)

  /// Between rows from different senders.
  final double senderChangeSpace = 12;

  /// Above a sent reply that continues a thread run from another sent row, so the hooks toward them don't merge.
  /// Native uses a dedicated, larger tier for this (`selfReplyTranscriptSpace`).
  final double selfReplySpace = 14;

  // Thread lines (ThreadLineSliver)

  /// Line thickness.
  final double threadLineWidth = 3;

  /// Horizontal distance of the line from a row's leading edge: past the tail gutter and 12 into received bubbles,
  /// so it disappears under them.
  double get threadLaneInset => tailGutter + 12;

  /// Corner radius of the hooks toward sent members, clamped to half the member's height.
  final double threadBracketRadius = 19;

  /// How far a hook reaches toward a sent member.
  final double threadHookWidth = 30;

  /// Clear space between the line's end and a received bubble it runs into or out of, measured from the bubble's
  /// edge where the lane crosses it (inside the rounded corner) to the end of the line's round cap. Native leaves a
  /// line padding of 5 between the line and a balloon; a little more reads better here.
  final double threadBubbleGap = 8;

  /// [threadBubbleGap] for the end of the line at a quoted preview: native's line padding, since the preview sits
  /// close above its reply.
  final double threadPreviewGap = 5;

  /// Extra room below a quoted preview while thread lines are shown, so a piece of line always shows between it and
  /// the reply. Without it the preview's own padding is too short for one, and the line only appeared when a sender
  /// name or tapback room happened to sit between them.
  final double threadPreviewSpace = 10;

  /// Largest corner radius of a bubble ([BubbleStyle.outline]); the line's ends follow the corner it crosses.
  final double bubbleCornerRadius = 22;

  /// Extra leading padding for a label (sender name, reply count) that the line passes through.
  final double threadLabelInset = 16;

  /// Minimum gap above a sent member that follows a received row, so its hook's curve starts clear of the row above.
  /// Native puts the curve two line paddings (2 × 5) below the item above (`needsAdditionalBracketPaddingForChatItem`).
  final double threadBracketClearance = 10;
}
