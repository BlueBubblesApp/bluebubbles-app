import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/send_flight.dart';
import 'package:bluebubbles/helpers/helpers.dart';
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

  /// Duration of a sent row's insertion — how long the list takes to make room for it.
  static const Duration sentInsertionDuration = SendFlight.listShift;

  /// Curve along which the list makes room for a sent row, from nothing.
  static const Curve sentSizeCurve = SendFlight.listShiftCurve;

  /// The same for a row a bubble flies to, which moves with the bubble on desktop.
  static final Duration flownInsertionDuration = kIsDesktop ? SendFlight.desktopDuration : sentInsertionDuration;
  static final Curve flownSizeCurve = kIsDesktop ? SendFlight.desktopListShiftCurve : sentSizeCurve;

  /// When a sent row with no bubble flying to it (an attachment) fades in: over ~27..282 ms, in place, while the
  /// list makes room.
  static final Interval inPlaceFadeInterval = Interval(
    27 / sentInsertionDuration.inMilliseconds,
    282 / sentInsertionDuration.inMilliseconds,
    curve: Curves.easeOutCubic,
  );
}
