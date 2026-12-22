import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/thread_lines.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_dynamics.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Paints every reply-thread line of the message list it wraps, behind the list's rows.
///
/// Mirrors native Messages: grouping is decided once for the whole list ([ThreadLines]) and one path is drawn per
/// run, so rows never paint or pad for the line. Rows only mark their bubbles with [ThreadLineAnchor] so the line
/// knows where they are.
class ThreadLineSliver extends SingleChildRenderObjectWidget {
  const ThreadLineSliver({
    super.key,
    required this.enabled,
    required this.color,
    required this.metrics,
    this.drawer,
    this.dynamics,
    required Widget sliver,
  }) : super(child: sliver);

  /// Off for skins that don't draw thread lines; the list paints as if this wasn't here.
  final bool enabled;
  final Color color;
  final TranscriptMetrics metrics;

  /// The timestamp drawer ([TimestampDrawer]): rows slide aside by its value, and the lines slide with them.
  final Animation<double>? drawer;

  /// The rows' give while scrolling ([TranscriptDynamics]): the lines follow the rows while they settle.
  final TranscriptDynamics? dynamics;

  @override
  RenderThreadLineSliver createRenderObject(BuildContext context) =>
      RenderThreadLineSliver(enabled: enabled, color: color, metrics: metrics, drawer: drawer, dynamics: dynamics);

  @override
  void updateRenderObject(BuildContext context, RenderThreadLineSliver renderObject) {
    renderObject
      ..enabled = enabled
      ..color = color
      ..metrics = metrics
      ..drawer = drawer
      ..dynamics = dynamics;
  }
}

enum ThreadLineAnchorKind {
  /// A part's bubble row.
  bubble,

  /// The quoted preview of the replied-to message, shown above a reply.
  preview,
}

/// Marks a box in a message row for the [ThreadLineSliver] above it. The anchor knows nothing about threads; it
/// reports its message, which parts it covers, and which side it's on. Outside a [ThreadLineSliver] (message popup
/// clones, the reply thread view) it does nothing.
///
/// Wrap the full-width box inside the avatar inset: its leading edge is where the line's lane is measured from.
class ThreadLineAnchor extends SingleChildRenderObjectWidget {
  const ThreadLineAnchor({
    super.key,
    required this.state,
    required this.kind,
    required this.isFromMe,
    this.partIds = const [],
    required Widget super.child,
  });

  final MessageState state;
  final ThreadLineAnchorKind kind;

  /// Which side the anchored bubble is on. For a preview, the side of the quoted message.
  final bool isFromMe;

  /// The message-part ids the bubble covers. Unused for previews.
  final Iterable<int> partIds;

  @override
  RenderThreadLineAnchor createRenderObject(BuildContext context) =>
      RenderThreadLineAnchor(state: state, kind: kind, isFromMe: isFromMe, partIds: partIds.toSet());

  @override
  void updateRenderObject(BuildContext context, RenderThreadLineAnchor renderObject) {
    renderObject.update(state: state, kind: kind, isFromMe: isFromMe, partIds: partIds.toSet());
  }
}

class RenderThreadLineAnchor extends RenderProxyBox {
  RenderThreadLineAnchor({
    required this._state,
    required this._kind,
    required this._isFromMe,
    required this._partIds,
  });

  MessageState _state;
  ThreadLineAnchorKind _kind;
  bool _isFromMe;
  Set<int> _partIds;

  RenderThreadLineSliver? _host;

  /// The list row this anchor sits in: the direct child of the list's sliver.
  RenderBox? _row;

  /// A fade between this anchor and its row: the outgoing insert animation keeps a sent row invisible while the send
  /// animation's bubble flies to it.
  RenderAnimatedOpacity? _fade;
  Animation<double>? _fadeAnimation;

  void _fadeStatusChanged(AnimationStatus status) {
    if (status.isCompleted) _host?._anchorsChanged();
  }

  void update({
    required MessageState state,
    required ThreadLineAnchorKind kind,
    required bool isFromMe,
    required Set<int> partIds,
  }) {
    if (state == _state && kind == _kind && isFromMe == _isFromMe && _partIds.length == partIds.length &&
        _partIds.containsAll(partIds)) {
      return;
    }
    _state = state;
    _kind = kind;
    _isFromMe = isFromMe;
    _partIds = partIds;
    _host?._anchorsChanged();
  }

  /// Laid out, and in a row the list is currently showing: message rows are kept alive, so rows scrolled far away
  /// stay attached with stale positions.
  bool get _isLive {
    if (!attached || !hasSize) return false;
    final parentData = _row?.parentData;
    return parentData is! SliverMultiBoxAdaptorParentData || !parentData.keptAlive;
  }

  /// Still fading in. The line doesn't reach a member before its bubble is visible, or a sent reply would show a
  /// hook pointing at empty space while the send animation's bubble is still in flight.
  bool get _isHidden {
    final fade = _fade;
    return fade != null && fade.opacity.value < 1;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject node = this;
    RenderBox? row;
    RenderAnimatedOpacity? fade;
    for (RenderObject? ancestor = parent; ancestor != null; node = ancestor, ancestor = ancestor.parent) {
      if (row == null) {
        if (ancestor is RenderAnimatedOpacity) fade ??= ancestor;
        if (ancestor is RenderSliverMultiBoxAdaptor && node is RenderBox) row = node;
      }
      if (ancestor is RenderThreadLineSliver) {
        _row = row;
        _fade = fade;
        // Repaint the line the moment the row is fully visible
        _fadeAnimation = fade?.opacity?..addStatusListener(_fadeStatusChanged);
        _host = ancestor.._register(this);
        return;
      }
    }
  }

  @override
  void detach() {
    _host?._unregister(this);
    _host = null;
    _row = null;
    _fadeAnimation?.removeStatusListener(_fadeStatusChanged);
    _fadeAnimation = null;
    _fade = null;
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    // Rows move and resize without the list relaying out (select mode, the timestamp swipe)
    _host?._anchorsChanged();
  }
}

class RenderThreadLineSliver extends RenderProxySliver {
  RenderThreadLineSliver({
    required this._enabled,
    required Color color,
    required this._metrics,
    this._drawer,
    this._dynamics,
  }) : _paint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = _metrics.threadLineWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;

  final Set<RenderThreadLineAnchor> _anchors = {};
  final Paint _paint;

  /// How far a line that continues off-screen is drawn past the visible edge. The cached path is reused while
  /// scrolling, so it must still reach the edge after moving: a row scrolled out of the cache extent changes the
  /// cache key long before the list moves this far.
  static const double _edgeOvershoot = 10000;

  // Path cache. Scrolling moves every row by the same amount, so the last path stays right, shifted, until a row in
  // a thread run is added, removed, moved within the list, resized or fades in; [_layoutKey] captures exactly that.
  Path? _cachedPath;
  bool _cacheValid = false;
  List<double> _cachedKey = const [];
  RenderThreadLineAnchor? _reference;
  double _referenceY = 0;

  bool _enabled;
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    _cacheValid = false;
    markNeedsPaint();
  }

  TranscriptMetrics _metrics;
  set metrics(TranscriptMetrics value) {
    if (value == _metrics) return;
    _metrics = value;
    _paint.strokeWidth = value.threadLineWidth;
    _cacheValid = false;
    markNeedsPaint();
  }

  set color(Color value) {
    if (value == _paint.color) return;
    _paint.color = value;
    markNeedsPaint();
  }

  // Sent rows slide aside by the drawer with a paint-only translation, which moves their anchors without a layout.
  // Received rows stay, so the hooks to sent bubbles stretch: the path is rebuilt while the drawer moves, while a line
  // is showing.
  Animation<double>? _drawer;
  set drawer(Animation<double>? value) {
    if (identical(value, _drawer)) return;
    if (attached) _drawer?.removeListener(_drawerMoved);
    _drawer = value;
    if (attached) _drawer?.addListener(_drawerMoved);
    _cacheValid = false;
    markNeedsPaint();
  }

  void _drawerMoved() {
    if (_cachedPath != null) _anchorsChanged();
  }

  // Settling rows move by their layer's transform, which anchors' positions include, but each by its own amount, so
  // the cached path can't just be shifted: it's rebuilt every frame until they're at rest, while a line is showing.
  TranscriptDynamics? _dynamics;
  set dynamics(TranscriptDynamics? value) {
    if (identical(value, _dynamics)) return;
    if (attached) _dynamics?.removeListener(_rowsSettling);
    _dynamics = value;
    if (attached) _dynamics?.addListener(_rowsSettling);
    _anchorsChanged();
  }

  void _rowsSettling() {
    if (_cachedPath != null) _anchorsChanged();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _drawer?.addListener(_drawerMoved);
    _dynamics?.addListener(_rowsSettling);
  }

  @override
  void detach() {
    _drawer?.removeListener(_drawerMoved);
    _dynamics?.removeListener(_rowsSettling);
    super.detach();
  }

  void _register(RenderThreadLineAnchor anchor) {
    _anchors.add(anchor);
    _anchorsChanged();
  }

  void _unregister(RenderThreadLineAnchor anchor) {
    if (_anchors.remove(anchor)) _anchorsChanged();
  }

  void _anchorsChanged() {
    _cacheValid = false;
    if (_enabled && attached) markNeedsPaint();
  }

  @override
  void performLayout() {
    super.performLayout();
    // Scrolling and row inserts / size changes move every anchor
    if (_enabled) markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (_enabled && child != null && child.geometry!.visible && _anchors.isNotEmpty) {
      final bounds = Offset.zero & Size(constraints.crossAxisExtent, geometry!.paintExtent);
      final (path, shift) = _currentPath(bounds);
      if (path != null) {
        final canvas = context.canvas;
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
        canvas.clipRect(bounds);
        canvas.translate(0, shift);
        canvas.drawPath(path, _paint);
        canvas.restore();
      }
    }
    super.paint(context, offset);
  }

  /// The path to draw and how far to move it vertically: the cached one when only scrolling happened since it was
  /// built, otherwise a fresh one.
  (Path?, double) _currentPath(Rect bounds) {
    final (key, reference) = _layoutKey();
    if (key.isEmpty) {
      // No live row is in a thread
      _cachedPath = null;
      _cachedKey = key;
      _cacheValid = true;
      _reference = null;
      return (null, 0);
    }
    final settled = _dynamics?.isSettled ?? true;
    if (settled && _cacheValid && _reference == reference && listEquals(key, _cachedKey)) {
      return (_cachedPath, _originY(reference!) - _referenceY);
    }
    _cachedPath = _buildPath(bounds);
    _cachedKey = key;
    _cacheValid = true;
    _reference = reference;
    _referenceY = _originY(reference!);
    return (_cachedPath, 0);
  }

  double _originY(RenderThreadLineAnchor anchor) =>
      MatrixUtils.transformPoint(anchor.getTransformTo(this), Offset.zero).dy;

  /// What the path depends on besides the scroll position, for every live anchor in a row that can be in a thread run
  /// (a reply, or a row with a reply below it): the anchor, its row's offset in the list and height, its own size, and
  /// whether it's still fading in. Row offsets are in scroll space, so scrolling doesn't change them. Also returns the
  /// first such anchor, whose position tells how far the list scrolled.
  (List<double>, RenderThreadLineAnchor?) _layoutKey() {
    final key = <double>[];
    RenderThreadLineAnchor? reference;
    for (final anchor in _anchors) {
      if (!anchor._isLive) continue;
      final state = anchor._state;
      if (state.message.threadOriginatorGuid == null && state.newMessage?.threadOriginatorGuid == null) continue;
      final row = anchor._row;
      final rowData = row?.parentData;
      reference ??= anchor;
      key
        ..add(identityHashCode(anchor).toDouble())
        ..add(rowData is SliverMultiBoxAdaptorParentData ? rowData.layoutOffset ?? -1 : -1)
        ..add(row != null && row.hasSize ? row.size.height : -1)
        ..add(anchor.size.width)
        ..add(anchor.size.height)
        ..add(anchor._isHidden ? 1 : 0);
    }
    return (key, reference);
  }

  /// One sub-path per run that has a live row. [bounds] is the visible part of the list, in local coordinates.
  Path? _buildPath(Rect bounds) {
    final rows = <String, _Row>{};
    for (final anchor in _anchors) {
      if (!anchor._isLive) continue;
      final guid = anchor._state.message.guid;
      if (guid == null) continue;
      final row = rows.putIfAbsent(guid, () => _Row(anchor._state));
      if (anchor._isHidden) {
        row.hidden = true;
      } else if (anchor._kind == ThreadLineAnchorKind.preview) {
        row.preview = anchor;
      } else {
        row.bubbles.add(anchor);
      }
    }
    if (rows.isEmpty) return null;

    Path? path;
    void add(_Run run) {
      if (run.isTrivial) return;
      path ??= Path();
      _addRun(path!, run, bounds);
    }

    for (final row in rows.values) {
      if (row.hidden) continue;
      final message = row.state.message;
      final older = row.state.oldMessage;
      final newer = row.state.newMessage;

      if (ThreadLines.replyKey(message) != null) {
        if (!ThreadLines.joinsAbove(message, older)) {
          // Starts a run; its quoted preview, if shown, is the first member
          add(_follow(_Run(fromTop: false)..add(row.preview), row, rows));
        } else if (!rows.containsKey(older!.guid)) {
          // Continues a run whose start is scrolled off the top
          add(_follow(_Run(fromTop: true), row, rows));
        }
        // Otherwise the live row above already started this run
      } else if (ThreadLines.joinsBelow(message, newer)) {
        // An originator: only its replied-to part is in the run
        final part = newer!.normalizedThreadPart;
        final run = _Run(fromTop: false)..rows = 1;
        for (final bubble in row.bubbles) {
          if (bubble._partIds.contains(part)) run.add(bubble);
        }
        final next = rows[newer.guid];
        if (next == null) {
          add(run..toBottom = true);
        } else if (!next.hidden) {
          add(_follow(run, next, rows));
        }
      }
    }
    return path;
  }

  /// Adds [row] and every live row joined below it to [run].
  _Run _follow(_Run run, _Row row, Map<String, _Row> rows) {
    _Row? current = row;
    // A run can't be longer than the live rows; the bound only guards against inconsistent neighbours
    for (int i = 0; current != null && i < rows.length; i++) {
      run.rows++;
      current.bubbles.forEach(run.add);
      final newer = current.state.newMessage;
      if (!ThreadLines.joinsBelow(current.state.message, newer)) return run;
      current = rows[newer!.guid];
      // The row below is still fading in: the run ends here until it's visible
      if (current != null && current.hidden) return run;
    }
    run.toBottom = current == null;
    return run;
  }

  void _addRun(Path path, _Run run, Rect bounds) {
    final members = run.members
        .map((anchor) {
          final isPreview = anchor._kind == ThreadLineAnchorKind.preview;
          var rect = MatrixUtils.transformRect(anchor.getTransformTo(this), Offset.zero & anchor.size);
          // A preview's bubble sits inside padding in its box
          if (isPreview && rect.height > 2 * ReplyBubble.iosPreviewPadding) {
            rect = Rect.fromLTRB(rect.left, rect.top + ReplyBubble.iosPreviewPadding, rect.right,
                rect.bottom - ReplyBubble.iosPreviewPadding);
          }
          return _Member(rect, anchor._isFromMe, isPreview);
        })
        .toList()
      ..sort((a, b) => a.rect.top.compareTo(b.rect.top));

    // The lane is measured from the rows' leading edge (inside any avatar inset), preferring received rows since
    // select mode pushes only those right. Previews don't sit on that edge.
    final bubbles = members.where((m) => !m.isPreview);
    final received = bubbles.where((m) => !m.isFromMe);
    final leading = received.isNotEmpty
        ? received.map((m) => m.rect.left).reduce(max)
        : bubbles.isNotEmpty
            ? bubbles.map((m) => m.rect.left).reduce(min)
            : members.first.rect.left;
    final lane = leading + _metrics.threadLaneInset;

    // Where the open end of the line is, while it runs down the lane toward the next member
    double? lineY;
    if (run.fromTop) {
      lineY = bounds.top - _edgeOvershoot;
      path.moveTo(lane, lineY);
    }
    for (int i = 0; i < members.length; i++) {
      final member = members[i];
      final rect = member.rect;
      final isFirst = i == 0 && !run.fromTop;
      final isLast = i == members.length - 1 && !run.toBottom;

      if (!member.isFromMe) {
        // Received: the line stops short of the bubble's top and starts again below its bottom
        final clearance = _receivedClearance(rect, lane, isPreview: member.isPreview);
        final endY = rect.top + clearance;
        // Bubbles too close together for a visible piece of line between them aren't joined
        if (!isFirst && lineY != null && endY - lineY > _metrics.threadLineWidth) path.lineTo(lane, endY);
        if (!isLast) {
          lineY = rect.bottom - clearance;
          path.moveTo(lane, lineY);
        }
        continue;
      }

      // Sent: a hook toward the bubble at its vertical middle. Upper bracket when it starts the run, lower bracket
      // when it ends it, both (a loop) in between.
      final mid = rect.center.dy;
      final radius = min(_metrics.threadBracketRadius, rect.height / 2);
      final corner = Radius.circular(radius);
      final hook = lane + max(_metrics.threadHookWidth, radius);
      if (isFirst) {
        path.moveTo(hook, mid);
      } else {
        path.lineTo(lane, mid - radius);
        path.arcToPoint(Offset(lane + radius, mid), radius: corner, clockwise: false);
        path.lineTo(hook, mid);
      }
      if (!isLast) {
        if (!isFirst) path.moveTo(hook, mid);
        path.lineTo(lane + radius, mid);
        path.arcToPoint(Offset(lane, mid + radius), radius: corner, clockwise: false);
        lineY = mid + radius;
      }
    }
    if (run.toBottom) path.lineTo(lane, bounds.bottom + _edgeOvershoot);
  }

  /// How far inside [rect]'s top / bottom edge the line ends for a received bubble: the depth of the bubble's rounded
  /// corner where [lane] crosses it, less [TranscriptMetrics.threadBubbleGap] ([TranscriptMetrics.threadPreviewGap]
  /// for a preview) and the line's round cap. Negative means
  /// the line ends outside the box.
  ///
  /// A preview's bubble is scaled down and its horizontal position varies (avatar or not), so its corner is ignored;
  /// the lane crosses it well past the curve, where the depth is under a point.
  double _receivedClearance(Rect rect, double lane, {required bool isPreview}) {
    final radius = min(rect.height / 2, _metrics.bubbleCornerRadius);
    // The bubble starts past the tail gutter
    final into = lane - rect.left - _metrics.tailGutter;
    final cornerDepth = !isPreview && into >= 0 && into < radius
        ? radius - sqrt(radius * radius - pow(radius - into, 2))
        : 0.0;
    final gap = isPreview ? _metrics.threadPreviewGap : _metrics.threadBubbleGap;
    return cornerDepth - gap - _metrics.threadLineWidth / 2;
  }
}

class _Row {
  _Row(this.state);

  final MessageState state;
  final List<RenderThreadLineAnchor> bubbles = [];
  RenderThreadLineAnchor? preview;

  /// Fading in; treated as not there yet, without continuing the line off-screen.
  bool hidden = false;
}

class _Run {
  _Run({required this.fromTop});

  /// The run continues above the visible rows.
  final bool fromTop;

  /// The run continues below the visible rows.
  bool toBottom = false;

  /// How many rows the run spans.
  int rows = 0;

  final List<RenderThreadLineAnchor> members = [];

  void add(RenderThreadLineAnchor? anchor) {
    if (anchor != null) members.add(anchor);
  }

  /// Nothing to connect: one row on its own (a reply whose preview isn't shown keeps its parts unconnected).
  bool get isTrivial {
    if (fromTop || toBottom) return members.isEmpty;
    if (members.length < 2) return true;
    return rows < 2 && !members.any((m) => m._kind == ThreadLineAnchorKind.preview);
  }
}

class _Member {
  const _Member(this.rect, this.isFromMe, this.isPreview);

  final Rect rect;
  final bool isFromMe;
  final bool isPreview;
}
