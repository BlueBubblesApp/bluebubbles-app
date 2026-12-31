import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// The give native iOS Messages' transcript has while it scrolls ("transcript dynamics"): a bubble trails the scroll
/// by an amount that grows with its distance from the finger, so the gaps behind a drag open up like an accordion and
/// close again as it slows.
///
/// - Each message is a run of rows ([TranscriptDynamicsItem.continuesAbove]) with one offset `x` from where it's laid
///   out. While the list scrolls at velocity `v`, `x` eases toward `-v * lag(d)` with time constant `tau(d)`:
///   `dx/dt = -(x + v * lag(d)) / tau(d)`, where `d` is the run's distance from the anchor ([_settleTime],
///   [_lagTime]). Both grow with `d`: the run under the finger tracks it, one 300 px away trails a 1000 px/s drag by
///   17 px, and one 560 px away by 36 px. It's first order, so a run never overshoots where it rests.
/// - Runs trailing the anchor move freely, so every gap behind it opens. Runs ahead of it never close on their
///   neighbour nearer the anchor by more than their gap allows ([TranscriptDynamicsItem.gapAbove], [_minGap]): bubbles
///   from one sender stay a rigid block there, and only the space between senders gives.
/// - Past [_maxDistance] every run trails alike, so rows far from the anchor move as one. That's all of them once a
///   fling has carried the anchor off screen.
/// - Scroll deltas accumulate ([scrolled]) and apply once per frame in [_step], integrated exactly over the frame's
///   real duration, so the motion is the same at any refresh rate.
/// - A row that scrolls in takes its nearest neighbour's offset before it first paints ([_seedNewItem]).
///
/// Rows move purely by their composited layer's transform ([TranscriptDynamicsItem]), so settling never rebuilds,
/// lays out, or repaints a row. The ticker stops once every run is at rest.
class TranscriptDynamics extends ChangeNotifier {
  TranscriptDynamics({required TickerProvider vsync}) {
    _ticker = vsync.createTicker((_) => _scheduleStep());
  }

  /// A run's time constant (seconds) at the anchor, and how fast it grows with distance from it: the give spreads out
  /// from the finger at [_spreadSpeed] logical px/s.
  static const double _baseSettleTime = 0.0026;
  static const double _spreadSpeed = 13660;

  /// The distance from the anchor (logical px) past which runs stop trailing any further.
  static const double _maxDistance = 560;

  /// [_lagTime] is what blending a run toward its place once per frame of this length (seconds) leaves it trailing by.
  static const double _referenceFrame = 1 / 60;

  /// The furthest a run is drawn from where it's laid out (logical px): within the list's cache extent, so the rows
  /// that fill the trailing edge of the viewport during a fast fling are already built.
  static const double _maxOffset = 120;

  /// The offset (logical px) below which a run snaps to rest once the list stops.
  static const double _restOffsetThreshold = 0.05;

  /// The least gap left between two runs, however much the scroll squeezes them.
  static const double _minGap = 2;

  static const double _defaultDt = 1 / 60;
  static const double _minDt = 1 / 240;
  static const double _maxDt = 1 / 20;

  /// How long a run [distance] from the anchor takes to close most (63%) of the way to where it's headed.
  static double _settleTime(double distance) => _baseSettleTime + min(distance, _maxDistance) / _spreadSpeed;

  /// How long a run with time constant [settleTime] trails behind a steady scroll: the scroll's velocity times this
  /// is how far behind it sits. A little under [settleTime], and well under it close to the anchor.
  static double _lagTime(double settleTime) => _referenceFrame / (exp(_referenceFrame / settleTime) - 1);

  late final Ticker _ticker;
  final Set<RenderTranscriptDynamicsItem> _items = {};
  final List<_Row> _rowsBuffer = [];
  final List<_Run> _runsBuffer = [];

  double _anchorY = 0;
  double _pendingDelta = 0;
  bool _stepScheduled = false;
  Duration? _lastStep;
  double _lastDt = _defaultDt;

  /// Off for reduced motion, high performance mode and skins / platforms without it; turning it off puts every row
  /// back at once.
  bool get enabled => _enabled;
  bool _enabled = false;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (!value) _settle();
  }

  /// Every row is at rest.
  bool get isSettled => !_ticker.isActive;

  /// The list scrolled by [delta] on screen (positive moves its content down). [anchorY] is the point the rows give
  /// around, in global coordinates: the finger, or where the content it let go of has since scrolled to.
  ///
  /// Deltas are accumulated in O(1) and applied once per vsync in [_step], avoiding redundant per-touch-event work.
  void scrolled(double delta, {required double anchorY}) {
    if (!_enabled || delta == 0) return;
    _pendingDelta += delta;
    _anchorY = anchorY;
    if (!_ticker.isActive) {
      _lastStep = null;
      _ticker.start();
      // A step from a running scroll animation happens during this frame's tickers: step it in this frame too
      if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.transientCallbacks) _scheduleStep();
    }
  }

  void _register(RenderTranscriptDynamicsItem item) => _items.add(item);

  void _unregister(RenderTranscriptDynamicsItem item) => _items.remove(item);

  /// Gives a newly scrolled-in row the offset of its nearest live sibling in the same sliver before first paint.
  void _seedNewItem(RenderTranscriptDynamicsItem target) {
    target._isNew = false;
    if (!_enabled || !_ticker.isActive) return;
    final targetSliver = target._sliver;
    final targetRow = target._row;
    if (targetSliver == null || targetRow == null) return;
    final targetData = targetRow.parentData;
    if (targetData is! SliverMultiBoxAdaptorParentData || targetData.layoutOffset == null) return;
    final targetPos = targetData.layoutOffset!;

    RenderTranscriptDynamicsItem? nearest;
    var bestDist = double.infinity;
    for (final other in _items) {
      if (identical(other, target) || other._isNew || !other._isLive) continue;
      if (!identical(other._sliver, targetSliver)) continue;
      final otherData = other._row?.parentData;
      if (otherData is! SliverMultiBoxAdaptorParentData || otherData.layoutOffset == null) continue;
      final dist = (otherData.layoutOffset! - targetPos).abs();
      if (dist < bestDist) {
        bestDist = dist;
        nearest = other;
      }
    }
    if (nearest != null) target._offset = nearest._offset;
  }

  /// Steps once the frame's tickers have run, so a scroll animation's step in this frame is stepped with the rest.
  void _scheduleStep() {
    if (_stepScheduled) return;
    _stepScheduled = true;
    scheduleMicrotask(_step);
  }

  void _step() {
    _stepScheduled = false;
    if (!_ticker.isActive) return;

    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _lastStep;
    _lastStep = now;
    final double dt;
    if (last == null) {
      dt = _lastDt;
    } else {
      dt = ((now - last).inMicroseconds / 1e6).clamp(_minDt, _maxDt);
      _lastDt = dt;
    }

    final delta = _pendingDelta;
    _pendingDelta = 0;
    final scrollVelocity = delta / dt;

    final rows = _rowsBuffer..clear();
    // Compute one row's global Y and derive every sibling row's global Y in O(1) from its sliver main-axis position,
    // avoiding N ancestor Matrix4 walks per frame.
    RenderSliverMultiBoxAdaptor? refSliver;
    var refReversed = false;
    var refOrigin = 0.0;

    for (final item in _items) {
      if (!item._isLive) continue;
      final sliver = item._sliver;
      final row = item._row;
      final double top;
      if (sliver != null && row != null && identical(sliver, refSliver) && item.size.height == row.size.height) {
        final pos = sliver.childMainAxisPosition(row);
        top = refReversed ? refOrigin - pos - row.size.height : refOrigin + pos;
      } else {
        top = item.localToGlobal(Offset.zero).dy;
        if (refSliver == null && sliver != null && row != null && item.size.height == row.size.height) {
          final pos = sliver.childMainAxisPosition(row);
          refSliver = sliver;
          refReversed = sliver.constraints.axisDirection == AxisDirection.up;
          refOrigin = refReversed ? top + pos + row.size.height : top - pos;
        }
      }
      // The list hasn't laid out this frame's scroll yet: the row is [delta] past where it last was
      rows.add(_Row(item, top + delta, item.size.height));
    }

    if (rows.isEmpty) {
      _ticker.stop();
      notifyListeners();
      return;
    }

    rows.sort((a, b) => a.top.compareTo(b.top));
    _placeNewRows(rows);

    // Group rows that belong to the same message (continuesAbove == true) so multi-part messages move as one block
    // while separate messages each move on their own.
    final runs = _runsBuffer..clear();
    var start = 0;
    for (var i = 1; i <= rows.length; i++) {
      if (i < rows.length && rows[i].item.continuesAbove) continue;
      var minDist = double.infinity;
      for (var j = start; j < i; j++) {
        final d = (rows[j].center - _anchorY).abs();
        if (d < minDist) minDist = d;
      }
      final leader = rows[start].item;
      runs.add(_Run(
        start: start,
        end: i,
        top: rows[start].top,
        bottom: rows[i - 1].bottom,
        squeezable: leader._squeezable,
        minDistToAnchor: minDist,
        offset: leader._offset,
      ));
      start = i;
    }

    for (var r = 0; r < runs.length; r++) {
      final run = runs[r];
      // Exact integral over the frame of dx/dt = -(x + v * lag) / tau, with v steady across it
      final settleTime = _settleTime(run.minDistToAnchor);
      final decay = exp(-dt / settleTime);
      final next = run.offset * decay - scrollVelocity * _lagTime(settleTime) * (1 - decay);
      run.offset = delta == 0 && next.abs() < _restOffsetThreshold ? 0.0 : next.clamp(-_maxOffset, _maxOffset);
    }

    _keepRunGaps(runs);

    var moving = _pendingDelta != 0;
    for (var r = 0; r < runs.length; r++) {
      final run = runs[r];
      if (run.offset != 0) moving = true;
      for (var j = run.start; j < run.end; j++) {
        rows[j].item.offset = run.offset;
      }
    }

    if (!moving) _ticker.stop();
    notifyListeners();
  }

  /// Rows that came on screen without painting yet take the offset of the nearest already-tracked row.
  void _placeNewRows(List<_Row> rows) {
    final len = rows.length;
    for (var i = 0; i < len; i++) {
      final item = rows[i].item;
      if (!item._isNew) continue;
      item._isNew = false;
      for (var d = 1; d < len; d++) {
        final prev = i - d;
        if (prev >= 0 && !rows[prev].item._isNew) {
          item.offset = rows[prev].item._offset;
          break;
        }
        final next = i + d;
        if (next < len && !rows[next].item._isNew) {
          item.offset = rows[next].item._offset;
          break;
        }
      }
    }
  }

  /// Working outward from the run nearest the anchor, holds back any run that would close the gap to its neighbour
  /// nearer the anchor past [_minGap].
  void _keepRunGaps(List<_Run> runs) {
    if (runs.length < 2) return;
    var k = 0;
    for (var i = 1; i < runs.length; i++) {
      if (runs[i].minDistToAnchor < runs[k].minDistToAnchor) k = i;
    }
    // Runs above: their bottom stays above the next run's top, less the room its gap allows
    for (var i = k - 1; i >= 0; i--) {
      final below = runs[i + 1];
      final limit = below.offset + (below.top - runs[i].bottom) + below.squeezable;
      if (runs[i].offset > limit) runs[i].offset = limit;
    }
    // Runs below: their top stays below the previous run's bottom, less the room its own gap allows
    for (var i = k + 1; i < runs.length; i++) {
      final above = runs[i - 1];
      final limit = above.offset - (runs[i].top - above.bottom) - runs[i].squeezable;
      if (runs[i].offset < limit) runs[i].offset = limit;
    }
  }

  void _settle() {
    _pendingDelta = 0;
    for (final item in _items) {
      item.offset = 0;
    }
    if (_ticker.isActive) {
      _ticker.stop();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// A live row as one step sees it: where it's laid out on screen, before its offset.
class _Row {
  _Row(this.item, this.top, double height) : bottom = top + height;

  final RenderTranscriptDynamicsItem item;
  final double top;
  final double bottom;

  double get center => (top + bottom) / 2;
}

/// A row or multi-part message that shares one offset and gap boundary.
class _Run {
  _Run({
    required this.start,
    required this.end,
    required this.top,
    required this.bottom,
    required this.squeezable,
    required this.minDistToAnchor,
    required this.offset,
  });

  final int start;
  final int end;
  final double top;
  final double bottom;
  final double squeezable;
  final double minDistToAnchor;
  double offset;
}

/// A message list row that [TranscriptDynamics] moves. Wrap the whole row the list builds, so the row's own layer
/// moves and its contents aren't repainted.
class TranscriptDynamicsItem extends SingleChildRenderObjectWidget {
  const TranscriptDynamicsItem({
    super.key,
    required this.dynamics,
    required this.continuesAbove,
    required this.gapAbove,
    required Widget super.child,
  });

  final TranscriptDynamics dynamics;

  /// The row is a later part of the same message as the row above, so its parts move together as one unit.
  final bool continuesAbove;

  /// Empty space at the top of the row, between it and the row above: how far the rows may squeeze together.
  final double gapAbove;

  @override
  RenderTranscriptDynamicsItem createRenderObject(BuildContext context) =>
      RenderTranscriptDynamicsItem(dynamics: dynamics, continuesAbove: continuesAbove, gapAbove: gapAbove);

  @override
  void updateRenderObject(BuildContext context, RenderTranscriptDynamicsItem renderObject) {
    renderObject
      ..dynamics = dynamics
      ..continuesAbove = continuesAbove
      ..gapAbove = gapAbove;
  }
}

class RenderTranscriptDynamicsItem extends RenderProxyBox {
  RenderTranscriptDynamicsItem({required this._dynamics, required this.continuesAbove, required this.gapAbove});

  TranscriptDynamics _dynamics;
  set dynamics(TranscriptDynamics value) {
    if (identical(value, _dynamics)) return;
    if (attached) {
      _dynamics._unregister(this);
      value._register(this);
    }
    _dynamics = value;
    offset = 0;
  }

  bool continuesAbove;
  double gapAbove;

  /// How far the row above may close in on this one
  double get _squeezable => max(0, gapAbove - TranscriptDynamics._minGap);

  /// Came on screen since the last step, so it takes its neighbour's offset before first paint.
  bool _isNew = true;

  /// The list row this item sits in: the direct child of the list's sliver.
  RenderBox? _row;
  RenderSliverMultiBoxAdaptor? _sliver;

  /// Where the row is drawn, relative to where it's laid out.
  double get offset => _offset;
  double _offset = 0;

  set offset(double value) {
    if (value == _offset) return;
    _offset = value;
    // Only the layer's transform changes: no repaint
    markNeedsCompositedLayerUpdate();
  }

  /// In a row the list is showing; kept-alive rows scrolled far away stay attached.
  bool get _isLive {
    if (!attached || !hasSize) return false;
    final parentData = _row?.parentData;
    return parentData is! SliverMultiBoxAdaptorParentData || !parentData.keptAlive;
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({required covariant TransformLayer? oldLayer}) {
    if (_isNew) _dynamics._seedNewItem(this);
    return (oldLayer ?? TransformLayer())..transform = Matrix4.translationValues(0, _offset, 0);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.translateByDouble(0, _offset, 0, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: Offset(0, _offset),
      position: position,
      hitTest: (result, transformed) => child.hitTest(result, position: transformed),
    );
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject node = this;
    for (RenderObject? ancestor = parent; ancestor != null; node = ancestor, ancestor = ancestor.parent) {
      if (ancestor is RenderSliverMultiBoxAdaptor) {
        if (node is RenderBox) {
          _row = node;
          _sliver = ancestor;
        }
        break;
      }
    }
    // A row coming back (scrolled in again, kept alive) seeds from its neighbour before first paint.
    _offset = 0;
    _isNew = true;
    _dynamics._register(this);
  }

  @override
  void detach() {
    _dynamics._unregister(this);
    _row = null;
    _sliver = null;
    super.detach();
  }
}
