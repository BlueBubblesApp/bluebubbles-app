import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:flutter/material.dart';

/// Centralizes all animation configuration for the message list.
/// This makes animation timing and curves easy to tune without touching the orchestrator logic.
class MessageListAnimationConfig {
  /// Duration for received message insertion animations (slide + size).
  static const Duration insertionDuration = Duration(milliseconds: 475);

  /// Curve for insertion slide animation
  static const Curve insertionSlideCurve = Curves.easeOut;

  /// Curve for insertion size animation
  static const Curve insertionSizeCurve = Curves.easeOut;

  /// Size transition start ratio (messages start at 30% height)
  static const double sizeTransitionStartRatio = 0.3;

  /// Slide transition start offset (messages slide up from bottom)
  static const Offset slideStartOffset = Offset(0.0, 1.0);

  /// Size transition axis alignment (-1.0 = top aligned, 1.0 = bottom aligned)
  static const double sizeTransitionAxisAlignment = -1.0;

  /// Size transition alignment (top-start aligned during vertical growth)
  static const AlignmentDirectional sizeTransitionAlignment = AlignmentDirectional.topStart;

  /// Duration of a sent row's insertion. The list makes room for the row over the first [SendFlight.listShift] of it.
  static const Duration sentInsertionDuration = Duration(milliseconds: 600);

  /// The part of [sentInsertionDuration] in which the list makes room for a sent row, from nothing.
  static final Interval sentSizeInterval = Interval(
    0,
    SendFlight.listShift.inMicroseconds / sentInsertionDuration.inMicroseconds,
    curve: SendFlight.listShiftCurve,
  );

  /// When a row the send bubble flies to becomes visible: once the bubble has all but settled over it.
  static const Interval flownFadeInterval = Interval(0.94, 1.0);

  /// When a sent row no bubble flies to (an attachment) fades in: at once, in place, while the list makes room.
  static const Interval inPlaceFadeInterval = Interval(0.045, 0.47, curve: Curves.easeOutCubic);
}
