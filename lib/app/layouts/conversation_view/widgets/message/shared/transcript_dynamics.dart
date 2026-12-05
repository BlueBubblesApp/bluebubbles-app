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
/// (`updateAttributesForAnchorYChangeWithAttributes:`). A message's later parts take its first part's rate instead
/// (native: a "contiguous type middle/end" chat item inherits "target easing" from the one before), so a message's
/// bubbles move as one block. Fast scroll steps are skipped, as native turns it off above a scroll velocity, and it
/// comes back as the scroll slows.
///
/// Rows move by their layer's transform ([TranscriptDynamicsItem]), so settling never rebuilds, lays out or repaints
/// a row. The ticker runs only while some row is off its rest position.
class TranscriptDynamics extends ChangeNotifier {
  TranscriptDynamics({required TickerProvider vsync}) {
    _ticker = vsync.createTicker((_) => _scheduleStep());
  }

  /// Below this, an offset is gone.
  static const double _restThreshold = 0.1;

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
        if (item._isLive) (item: item, y: item.localToGlobal(Offset(0, item.size.height / 2)).dy),
    ]..sort((a, b) => a.y.compareTo(b.y));

    final lagPerScreen = TranscriptDynamicsTuning.lagPerScreen.value;
    final maxLag = TranscriptDynamicsTuning.maxLag.value;
    var moving = false;
    double? groupRetain;
    for (final (:item, :y) in rows) {
      // How much of the offset stays this frame. Keeping r per frame trails a steady scroll by r / (1 - r) frames'
      // worth, so r = lag / (1 + lag)
      final double retain;
      if (item.continuesAbove && groupRetain != null) {
        retain = groupRetain;
      } else {
        final lag = min((y - _anchorY).abs() / _span * lagPerScreen, maxLag);
        retain = pow(lag / (1 + lag), frames).toDouble();
      }
      groupRetain = retain;
      final offset = item.offset * retain;
      item.offset = offset.abs() < _restThreshold ? 0 : offset;
      if (item.offset != 0) moving = true;
    }
    if (!moving) _ticker.stop();
    notifyListeners();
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
    required Widget super.child,
  });

  final TranscriptDynamics dynamics;

  /// The row is one of a message's later parts, so it moves with the row above.
  final bool continuesAbove;

  @override
  RenderTranscriptDynamicsItem createRenderObject(BuildContext context) =>
      RenderTranscriptDynamicsItem(dynamics: dynamics, continuesAbove: continuesAbove);

  @override
  void updateRenderObject(BuildContext context, RenderTranscriptDynamicsItem renderObject) {
    renderObject
      ..dynamics = dynamics
      ..continuesAbove = continuesAbove;
  }
}

class RenderTranscriptDynamicsItem extends RenderProxyBox {
  RenderTranscriptDynamicsItem({required this._dynamics, required this.continuesAbove});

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
    // A row coming back (scrolled in again, kept alive) starts at rest
    offset = 0;
    _dynamics._register(this);
  }

  @override
  void detach() {
    _dynamics._unregister(this);
    _row = null;
    super.detach();
  }
}
