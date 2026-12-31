import 'dart:math';

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// The motion of a sent bubble from the composer to its row in the list, as in native Messages.
///
/// The composer's field fills with the bubble's colour and its leading edge sweeps toward the trailing one, the text
/// riding that edge, until the box is as wide as the bubble. The bubble then leaves the field, shrinking as it goes,
/// and springs up to its row and back to full size. It passes the row slightly before it settles on it. Meanwhile the
/// list makes room for the row, starting at full speed and easing out.
///
/// Big emoji move the same way without a fill.
///
/// Every function takes the time since the send, in seconds.
abstract final class SendFlight {
  /// How long the bubble takes to come to rest on its row.
  static const Duration duration = Duration(milliseconds: 700);

  /// How long the list takes to make room for the row.
  static const Duration listShift = Duration(milliseconds: 390);

  /// The curve the list makes room along.
  static const Curve listShiftCurve = Curves.easeOutQuart;

  /// The fill's opacity as the field takes the bubble's colour. What's in the field shows through it at first.
  static const double startFillOpacity = 0.67;

  /// The smallest a single-line bubble gets as it leaves the field.
  static const double minScale = 0.77;

  static const double _sweepStart = 0.025;
  static const double _sweepEnd = 0.18;
  static const double _fillStart = 0.04;
  static const double _fillEnd = 0.185;
  static const double _travelStart = 0.047;
  static const double _shrinkStart = 0.085;
  static const double _shrinkEnd = 0.187;
  static final double _end = duration.inMicroseconds / Duration.microsecondsPerSecond;

  /// Carries the bubble to its row and back to full size: slightly underdamped, so both overshoot once.
  static final SpringSimulation _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 154, ratio: 0.74),
    0,
    1,
    0,
  );

  /// How far the field's leading edge has swept toward its trailing edge: 0 is the field's full width, 1 is nothing
  /// left of it. The sweep is linear, so a wide bubble reaches its width sooner than a narrow one.
  static double sweep(double t) => ((t - _sweepStart) / (_sweepEnd - _sweepStart)).clamp(0.0, 1.0);

  /// The width the sweep leaves of a field [fieldWidth] wide. The bubble is never narrower than its own width.
  static double sweptWidth(double t, double fieldWidth) => fieldWidth * (1 - sweep(t));

  /// The fill's opacity, from [startFillOpacity] to opaque.
  static double fillOpacity(double t) {
    final progress = ((t - _fillStart) / (_fillEnd - _fillStart)).clamp(0.0, 1.0);
    return startFillOpacity + (1 - startFillOpacity) * progress;
  }

  /// How far the bubble's centre is from the field's (0) to its row's (1). Goes a little past 1 before settling, and
  /// is exactly 1 once the flight is over.
  static double travel(double t) {
    if (t <= _travelStart) return 0;
    if (t >= _end) return 1;
    return _spring.x(t - _travelStart);
  }

  /// The smallest a bubble [height] tall gets. Taller bubbles shrink less.
  static double minScaleFor(double height) => min(1, minScale + max(0, height - 47) * 0.00065);

  /// The scale of a bubble [height] tall, about the middle of its trailing edge. Exactly 1 once the flight is over.
  static double scale(double t, double height) {
    if (t <= _shrinkStart || t >= _end) return 1;
    final smallest = minScaleFor(height);
    if (t < _shrinkEnd) {
      final progress = (t - _shrinkStart) / (_shrinkEnd - _shrinkStart);
      return 1 - (1 - smallest) * Curves.easeOutQuad.transform(progress);
    }
    return smallest + (1 - smallest) * _spring.x(t - _shrinkEnd);
  }
}
