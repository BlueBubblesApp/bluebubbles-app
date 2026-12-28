import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/widgets.dart';

/// How one bubble is shaped, decided once and handed to everything that draws it, like native Messages'
/// `CKBalloonDescriptor_t`: [TailClipper] and [TailPainter] draw [outline] from it and read nothing global.
///
/// Message bubbles get theirs from [BubbleStyle.forPart], which holds the rules (tail at the end of a sender's group,
/// tightened corners between parts on Material / Samsung, no tail on wallet passes). Previews and pickers build one
/// with [BubbleStyle.current].
///
/// Equal styles draw the same shape, so a clipper only reclips when its style changes.
@immutable
class BubbleStyle {
  const BubbleStyle({
    required this.isFromMe,
    required this.skin,
    this.hasTail = false,
    this.tightenTop = false,
    this.tightenBottom = false,
  });

  /// A style for the active skin.
  factory BubbleStyle.current({
    required bool isFromMe,
    bool hasTail = false,
    bool tightenTop = false,
    bool tightenBottom = false,
  }) =>
      BubbleStyle(
        isFromMe: isFromMe,
        skin: CurrentSkin.value,
        hasTail: hasTail,
        tightenTop: tightenTop,
        tightenBottom: tightenBottom,
      );

  /// The bubble of [part] of [state]'s message, where [newer] is the message in the row below it.
  factory BubbleStyle.forPart(MessageState state, MessagePart part, {required Message? newer}) => BubbleStyle(
        isFromMe: state.message.isFromMe!,
        skin: CurrentSkin.value,
        hasTail: !part.isPkPass && endsGroup(state, part, newer: newer),
        tightenTop: tightensTop(state, part),
        tightenBottom: tightensBottom(state, part),
      );

  /// Whether [part] is the last bubble of a run from one sender: where the tail and the sender's avatar go.
  static bool endsGroup(MessageState state, MessagePart part, {required Message? newer}) =>
      state.message.showTail(newer) && state.isTrailingMessagePart(part);

  /// Whether [part]'s bubble tightens its top corner on the author's side, against the part above it: Material and
  /// Samsung draw a message's parts as one stack this way; iOS never does. Position comes from
  /// [MessageState.isLeadingMessagePart], so a collapsed media collection counts as covering its whole span.
  static bool tightensTop(MessageState state, MessagePart part) =>
      !CurrentSkin.iOS && !state.isLeadingMessagePart(part);

  /// Whether [part]'s bubble tightens its bottom corner on the author's side, against the part below it (see
  /// [tightensTop]).
  static bool tightensBottom(MessageState state, MessagePart part) =>
      !CurrentSkin.iOS && !state.isTrailingMessagePart(part);

  final bool isFromMe;
  final Skins skin;

  /// Whether this bubble ends its group. Only the iOS skin draws a tail for it ([drawsTail]).
  final bool hasTail;

  /// The top corner on the author's side is small, against the part above (ignored on iOS).
  final bool tightenTop;

  /// The bottom corner on the author's side is small, against the part below.
  final bool tightenBottom;

  bool get _ios => skin == Skins.iOS;

  /// Whether [outline] includes a tail.
  bool get drawsTail => hasTail && _ios;

  BubbleStyle copyWith({bool? isFromMe, bool? hasTail, bool? tightenTop, bool? tightenBottom}) => BubbleStyle(
        isFromMe: isFromMe ?? this.isFromMe,
        skin: skin,
        hasTail: hasTail ?? this.hasTail,
        tightenTop: tightenTop ?? this.tightenTop,
        tightenBottom: tightenBottom ?? this.tightenBottom,
      );

  /// The bubble's outline in a box of [size]. The box includes the tail gutter on the author's side, which only the
  /// tail draws into.
  Path outline(Size size) {
    const double tight = 5;
    final path = Path();
    final double r = min(size.height / 2, TranscriptMetrics.ios.bubbleCornerRadius);
    final double gutter = (_ios ? TranscriptMetrics.ios : TranscriptMetrics.material).tailGutter;
    final double start = isFromMe ? 0 : gutter;
    final double end = isFromMe ? size.width - gutter : size.width;
    path.moveTo(start, r);

    // Bottom left
    if (!isFromMe && drawsTail) {
      path.lineTo(start, size.height - 10);
      path.arcToPoint(Offset(0, size.height), radius: const Radius.circular(10));
      // intersect slightly more than 45 deg on the arc
      path.arcToPoint(Offset(start + 6.547, size.height - 5.201), radius: const Radius.circular(20), clockwise: false);
      path.arcToPoint(Offset(start + 20, size.height), radius: const Radius.circular(20), clockwise: false);
    } else if (!isFromMe && tightenBottom) {
      path.lineTo(start, size.height - tight);
      path.arcToPoint(Offset(start + tight, size.height), radius: const Radius.circular(tight), clockwise: false);
    } else {
      path.lineTo(start, size.height - r);
      path.arcToPoint(Offset(start + r, size.height), radius: Radius.circular(r), clockwise: false);
    }

    // Bottom right
    if (isFromMe && drawsTail) {
      path.lineTo(end - 20, size.height);
      // intersect slightly more than 45 deg on the arc
      path.arcToPoint(Offset(end - 6.547, size.height - 5.201), radius: const Radius.circular(20), clockwise: false);
      path.arcToPoint(Offset(size.width, size.height + 1), radius: const Radius.circular(20), clockwise: false);
      path.arcToPoint(Offset(end, size.height - 10), radius: const Radius.circular(10));
    } else if (isFromMe && tightenBottom) {
      path.lineTo(end - tight, size.height);
      path.arcToPoint(Offset(end, size.height - tight), radius: const Radius.circular(tight), clockwise: false);
    } else {
      path.lineTo(end - r, size.height);
      path.arcToPoint(Offset(end, size.height - r), radius: Radius.circular(r), clockwise: false);
    }

    // Top right, then top left
    final upperRight = tightenTop && !_ios && isFromMe ? tight : r;
    final upperLeft = tightenTop && !_ios && !isFromMe ? tight : r;
    path.lineTo(end, upperRight);
    path.arcToPoint(Offset(end - upperRight, 0), radius: Radius.circular(upperRight), clockwise: false);
    path.lineTo(start + upperLeft, 0);
    path.arcToPoint(Offset(start, upperLeft), radius: Radius.circular(upperLeft), clockwise: false);
    path.close();
    return path;
  }

  @override
  bool operator ==(Object other) =>
      other is BubbleStyle &&
      other.isFromMe == isFromMe &&
      other.skin == skin &&
      other.hasTail == hasTail &&
      other.tightenTop == tightenTop &&
      other.tightenBottom == tightenBottom;

  @override
  int get hashCode => Object.hash(isFromMe, skin, hasTail, tightenTop, tightenBottom);

  @override
  String toString() => 'BubbleStyle(fromMe: $isFromMe, $skin, tail: $hasTail, '
      'tighten: ${tightenTop ? 'top' : ''}${tightenBottom ? 'bottom' : ''})';
}
