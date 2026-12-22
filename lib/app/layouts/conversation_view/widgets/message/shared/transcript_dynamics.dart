import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// The give native Messages' transcript has while it scrolls ("transcript dynamics"): rows lag behind the scroll and
/// catch up, the ones far from the finger more slowly, so the list stretches and settles like jelly.
///
/// Modelled on `CKTranscriptCompositionalLayout`: each scroll step is added to every row's offset, so for that frame
/// the row holds its place on screen (`applyDynamicScrollResistanceToItemsForScrollDeltaY:`), and once per frame each
/// offset eases back to zero at a rate set by the row's distance from an anchor, the finger while dragging
/// (`updateAttributesForAnchorYChangeWithAttributes:`). A run of bubbles from one sender moves as one block, at the
/// rate of its row nearest the anchor (native: a "contiguous type middle/end" chat item inherits "target easing" from
/// the one before). Fast scroll steps are skipped, as native turns it off above a scroll velocity, and it comes back as
/// the scroll slows.
///
/// Rows never move into each other: working out from the anchor, a row can close the gap to the one nearer the anchor
/// only as far as [_minGap] ([TranscriptDynamicsItem.gapAbove]), so gaps stretch freely but bubbles don't overlap. A
/// row that comes on screen starts where its neighbour is, not at rest, so it doesn't open a seam.
///
/// Rows move by their layer's transform ([TranscriptDynamicsItem]), so settling never rebuilds, lays out or repaints
/// a row. The ticker runs only while some row is off its rest position.
class TranscriptDynamics extends ChangeNotifier {
  TranscriptDynamics({required TickerProvider vsync}) {
    _ticker = vsync.createTicker((_) => _scheduleStep());
  }

  /// Below this, an offset is gone.
  static const double _restThreshold = 0.1;

  /// The least gap left between two runs, however much the scroll squeezes them.
  static const double _minGap = 2;

  late final Ticker _ticker;
  final Set<RenderTranscriptDynamicsItem> _items = {};

  double _anchorY = 0;
  double _span = 1;
  final Stopwatch _sinceScroll = Stopwatch();
  bool _stepScheduled = false;
  Duration? _lastStep;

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

  /// The list scrolled by [delta] on screen (positive moves its content down). [anchorY] is the finger, or where the
  /// last one was, in global coordinates; [span] is the viewport's height.
  void scrolled(double delta, {required double anchorY, required double span}) {
    if (!_enabled || delta == 0) return;
    _anchorY = anchorY;
    _span = max(span, 1);
    // Several steps can come in one frame (touch sampled faster than the display): don't read those as a burst
    final seconds = _sinceScroll.isRunning ? max(_sinceScroll.elapsedMicroseconds / 1e6, 1 / 120) : 1 / 60;
    _sinceScroll
      ..reset()
      ..start();
    if (delta.abs() / seconds > TranscriptDynamicsTuning.fastVelocity.value) return;
    final maxOffset = TranscriptDynamicsTuning.maxOffset.value;
    for (final item in _items) {
      if (item._isLive) item.offset = (item.offset - delta).clamp(-maxOffset, maxOffset);
    }
    if (!_ticker.isActive) {
      _lastStep = null;
      _ticker.start();
      // A step from a running scroll animation happens during this frame's tickers: ease it in this frame too
      if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.transientCallbacks) _scheduleStep();
    }
  }

  void _register(RenderTranscriptDynamicsItem item) => _items.add(item);

  void _unregister(RenderTranscriptDynamicsItem item) => _items.remove(item);

  /// Steps once the frame's tickers have run, so a scroll animation's step in this frame is eased with the rest.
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
    // In 60 Hz frames, so the rates don't depend on the refresh rate
    final frames = last == null ? 1.0 : ((now - last).inMicroseconds / 1e6 * 60).clamp(0.0, 3.0);

    final rows = [
      for (final item in _items)
        if (item._isLive) _Row(item, item.localToGlobal(Offset.zero).dy, item.size.height),
    ]..sort((a, b) => a.top.compareTo(b.top));

    _placeNewRows(rows);

    final lagPerScreen = TranscriptDynamicsTuning.lagPerScreen.value;
    final maxLag = TranscriptDynamicsTuning.maxLag.value;
    // Each run of rows moves as one: same offset, eased at the rate of its row nearest the anchor
    var start = 0;
    for (var i = 1; i <= rows.length; i++) {
      if (i < rows.length && rows[i].item.continuesAbove) continue;
      var lag = maxLag;
      for (var j = start; j < i; j++) {
        lag = min(lag, (rows[j].center - _anchorY).abs() / _span * lagPerScreen);
      }
      // How much of the offset stays this frame. Keeping r per frame trails a steady scroll by r / (1 - r) frames'
      // worth, so r = lag / (1 + lag)
      final retain = pow(lag / (1 + lag), frames).toDouble();
      final eased = rows[start].item.offset * retain;
      final offset = eased.abs() < _restThreshold ? 0.0 : eased;
      for (var j = start; j < i; j++) {
        rows[j].item.offset = offset;
      }
      start = i;
    }

    _keepGaps(rows);
    final moving = rows.any((row) => row.item.offset != 0);
    if (!moving) _ticker.stop();
    notifyListeners();
  }

  /// Rows that came on screen since the last step take the offset of the nearest row that was already there.
  void _placeNewRows(List<_Row> rows) {
    for (var i = 0; i < rows.length; i++) {
      final item = rows[i].item;
      if (!item._isNew) continue;
      item._isNew = false;
      for (var d = 1; d < rows.length; d++) {
        final neighbour = [i - d, i + d]
            .where((j) => j >= 0 && j < rows.length && !rows[j].item._isNew)
            .map((j) => rows[j].item)
            .firstOrNull;
        if (neighbour != null) {
          item.offset = neighbour.offset;
          break;
        }
      }
    }
  }

  /// Working out from the row at the anchor, holds back any row that would close the gap to its neighbour nearer the
  /// anchor past [_minGap].
  void _keepGaps(List<_Row> rows) {
    if (rows.length < 2) return;
    var k = 0;
    for (var i = 1; i < rows.length; i++) {
      if ((rows[i].center - _anchorY).abs() < (rows[k].center - _anchorY).abs()) k = i;
    }
    // Rows above: their bottom stays above the next row's top, less the room its gap allows
    for (var i = k - 1; i >= 0; i--) {
      final below = rows[i + 1];
      final limit = below.item.offset + (below.top - rows[i].bottom) + below.item._squeezable;
      if (rows[i].item.offset > limit) rows[i].item.offset = limit;
    }
    // Rows below: their top stays below the previous row's bottom, less the room its own gap allows
    for (var i = k + 1; i < rows.length; i++) {
      final above = rows[i - 1];
      final limit = above.item.offset - (rows[i].top - above.bottom) - rows[i].item._squeezable;
      if (rows[i].item.offset < limit) rows[i].item.offset = limit;
    }
  }

  void _settle() {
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

/// TEMPORARY: [TranscriptDynamics]'s feel, adjustable on a device from Developer Tools → Scroll Jiggle
/// (`settings/pages/misc/transcript_dynamics_tuning_panel.dart`) while the right values are found. Not saved: back to
/// the defaults on restart. Once settled, fold the values into constants on [TranscriptDynamics] and delete this and
/// the panel.
abstract final class TranscriptDynamicsTuning {
  static const bool defaultEnabled = true;
  static const double defaultLagPerScreen = 3.5;
  static const double defaultMaxLag = 3;
  static const double defaultMaxOffset = 40;
  static const double defaultFastVelocity = 4000;

  /// On / off, to compare against no give at all.
  static final RxBool enabled = defaultEnabled.obs;

  /// How far a row trails a steady scroll, in scroll steps (per 60 Hz frame), for each screen it is from the anchor:
  /// a row half a screen from the finger trails a drag by half this many frames' worth of movement. Growing in
  /// proportion to the distance, so the list stretches evenly between the finger and the rows far from it.
  static final RxDouble lagPerScreen = defaultLagPerScreen.obs;

  /// Rows further than this many frames behind don't lag more.
  static final RxDouble maxLag = defaultMaxLag.obs;

  /// No row lags further than this many pixels, however fast the scroll.
  static final RxDouble maxOffset = defaultMaxOffset.obs;

  /// Scroll steps faster than this (pixels per second) don't lag rows; rows keep settling, and lag again once the
  /// scroll slows.
  static final RxDouble fastVelocity = defaultFastVelocity.obs;

  static void reset() {
    enabled.value = defaultEnabled;
    lagPerScreen.value = defaultLagPerScreen;
    maxLag.value = defaultMaxLag;
    maxOffset.value = defaultMaxOffset;
    fastVelocity.value = defaultFastVelocity;
  }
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

  /// The row carries on the run of bubbles from one sender in the row above (a later part of a message, or the next
  /// message before a tail), so it moves with it.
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

  /// Came on screen since the last step, so it takes its neighbour's offset
  bool _isNew = true;

  /// The list row this item sits in: the direct child of the list's sliver.
  RenderBox? _row;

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
        if (node is RenderBox) _row = node;
        break;
      }
    }
    // A row coming back (scrolled in again, kept alive) starts where its neighbour is, at the next step
    offset = 0;
    _isNew = true;
    _dynamics._register(this);
  }

  @override
  void detach() {
    _dynamics._unregister(this);
    _row = null;
    super.detach();
  }
}
