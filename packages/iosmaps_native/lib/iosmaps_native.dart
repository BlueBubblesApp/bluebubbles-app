import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// Purpose: retain the host's actual marker widgets over the native map.
/// Invocation: BlueBubbles Find My passes its redacted coordinates and avatars.
/// Contract: IDs unique per view; coordinates are geographic degrees, dimensions
/// logical pixels. Native projection owns bearing/pitch/wrapping calculations.
/// Visual: the existing marker child, with the supplied anchor and popup.
/// Verification: protocol host tests; Android surface synchronization pending.
class IosMapMarker {
  const IosMapMarker({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.width,
    required this.height,
    required this.child,
    this.anchor = Alignment.center,
  });
  final String id;
  final double latitude, longitude, width, height;
  final Widget child;
  final Alignment anchor;
}

/// Purpose: provider-independent camera command used by Find My list selection.
/// Invocation: the host receives this controller after native map readiness.
/// Contract: scope is a single view; a disposed controller rejects further calls.
/// Verification: static analysis; real platform channel acceptance pending.
class IosMapController {
  IosMapController._(this._channel);
  final MethodChannel _channel;
  bool _disposed = false;
  Future<void> move(double latitude, double longitude, double zoom) {
    if (_disposed) return Future.error(StateError('Map view has closed'));
    return _channel.invokeMethod<void>('move', {'latitude': latitude, 'longitude': longitude, 'zoom': zoom});
  }
}

/// Purpose: validate native projection messages before they affect Flutter layout.
/// Invocation: one acknowledged camera publication, or pure protocol unit tests.
/// Contract: stale revisions are ignored; physical pixels divide by the actual
/// Flutter view pixel ratio. Invalid rows never create non-finite layout offsets.
/// Verification: revision, invalid input and pixel conversion host tests.
Map<String, Offset>? decodeIosMapProjection(Object? message, int revision, double pixelRatio) {
  if (message is! Map || message['revision'] != revision || !pixelRatio.isFinite || pixelRatio <= 0) return null;
  final points = message['points'];
  if (points is! List) return null;
  final result = <String, Offset>{};
  for (final row in points) {
    if (row is! List || row.length != 3 || row[0] is! String || row[1] is! num || row[2] is! num) return null;
    final x = (row[1] as num).toDouble() / pixelRatio;
    final y = (row[2] as num).toDouble() / pixelRatio;
    if (!x.isFinite || !y.isFinite || result.containsKey(row[0])) return null;
    result[row[0] as String] = Offset(x, y);
  }
  return result;
}

/// Purpose: preserve FlutterMap's relative marker alignment exactly.
/// Invocation: projected marker placement and pure boundary tests.
/// Contract: topCenter puts the entire child above the point; the anchor is the
/// opposite alignment, matching the pinned FlutterMap MarkerLayer implementation.
/// Visual: avatar/device pin attachment remains at the original geographic point.
/// Verification: center/top/bottom alignment host tests.
Offset iosMapMarkerTopLeft(Offset point, Size size, Alignment alignment) =>
    point - Offset((1 - alignment.x) * size.width / 2, (1 - alignment.y) * size.height / 2);

/// Purpose: compose the pinned GLSurfaceView with ordinary Flutter marker widgets.
/// Invocation: Android Find My map area in both split and sliding-panel layouts.
/// Contract: explicit hybrid composition supports SurfaceView. Per-view channels,
/// revision checks and an acknowledgment after Flutter paint bound pending work.
/// Native coordinates describe camera publication, not proof of GPU presentation;
/// visual synchronization and gesture arbitration require real Android acceptance.
/// Visual: native map, host markers/popups, and a visible rendering error banner.
/// Error appearance is supplied by the host, without a Material theme dependency.
/// Verification: host protocol tests/static analysis; Android execution pending.
class IosMapsView extends StatefulWidget {
  const IosMapsView({
    super.key,
    required this.markers,
    required this.onReady,
    required this.onClosed,
    required this.onMapTap,
    required this.errorBuilder,
    this.latitude = 0,
    this.longitude = 0,
    this.zoom = 5,
  });
  final List<IosMapMarker> markers;
  final ValueChanged<IosMapController> onReady, onClosed;
  final VoidCallback onMapTap;
  final Widget Function(BuildContext, String) errorBuilder;
  final double latitude, longitude, zoom;
  @override
  State<IosMapsView> createState() => _IosMapsViewState();
}

class _IosMapsViewState extends State<IosMapsView> {
  IosMapController? _controller;
  Map<String, Offset> _positions = {};
  String? _error;
  String? _tileError;
  int _revision = 0;
  bool _ready = false;

  @override
  void didUpdateWidget(IosMapsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Popup/avatar changes alone do not resend coordinates or wait for a frame.
    if (!_samePoints(oldWidget.markers, widget.markers)) {
      _revision++;
      _positions = {};
      unawaited(_sendPoints());
    }
  }

  bool _samePoints(List<IosMapMarker> a, List<IosMapMarker> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].latitude != b[i].latitude || a[i].longitude != b[i].longitude) return false;
    }
    return true;
  }

  Future<void> _sendPoints() async {
    final controller = _controller;
    if (controller == null) return;
    await _command('set-points', {
      'revision': _revision,
      'points': [
        for (final marker in widget.markers)
          {'id': marker.id, 'latitude': marker.latitude, 'longitude': marker.longitude},
      ],
    });
  }

  Future<void> _command(String method, [Object? arguments]) async {
    try {
      await _controller?._channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'Native map plugin is unavailable in this build');
    }
  }

  Future<void> _created(int id) async {
    final controller = IosMapController._(MethodChannel('iosmaps_native/map/$id'));
    _controller = controller;
    controller._channel.setMethodCallHandler((call) async {
      if (!mounted || controller != _controller) return;
      switch (call.method) {
        case 'frame':
          final positions = decodeIosMapProjection(call.arguments, _revision, View.of(context).devicePixelRatio);
          if (positions != null) {
            setState(() => _positions = positions);
            if (!_ready) {
              _ready = true;
              widget.onReady(controller);
            }
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && controller == _controller) unawaited(_command('ack'));
          });
          // A stale revision does not call setState, but it still must release
          // native backpressure. addPostFrameCallback alone requests no frame.
          WidgetsBinding.instance.ensureVisualUpdate();
        case 'tap':
          widget.onMapTap();
        case 'error':
          setState(() => _error = call.arguments?.toString() ?? 'Native map rendering failed');
        case 'status':
          // Purpose: surface the existing tile owner's failure/recovery status.
          // Invocation: native TileStore.changed. Contract: tile recovery clears
          // only tile errors; it never hides a graphics/platform failure.
          // Visual: map-top error banner. Verification: source protocol review.
          final status = call.arguments?.toString();
          setState(() => _tileError = status != null && status.startsWith('Tile unavailable:') ? status : null);
      }
    });
    await _sendPoints();
    if (mounted && controller == _controller) await _command('listen');
  }

  @override
  void dispose() {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller._disposed = true;
      controller._channel.setMethodCallHandler(null);
      widget.onClosed(controller);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      children: [
        Positioned.fill(
          child: PlatformViewLink(
            viewType: 'iosmaps_native/map',
            surfaceFactory: (context, controller) => AndroidViewSurface(
              controller: controller as AndroidViewController,
              hitTestBehavior: PlatformViewHitTestBehavior.opaque,
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{},
            ),
            onCreatePlatformView: (params) =>
                PlatformViewsService.initExpensiveAndroidView(
                    id: params.id,
                    viewType: 'iosmaps_native/map',
                    layoutDirection: Directionality.of(context),
                    creationParams: {'latitude': widget.latitude, 'longitude': widget.longitude, 'zoom': widget.zoom},
                    creationParamsCodec: const StandardMessageCodec(),
                    onFocus: () => params.onFocusChanged(true),
                  )
                  ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
                  ..addOnPlatformViewCreatedListener((id) => unawaited(_created(id)))
                  ..create(),
          ),
        ),
        for (final marker in widget.markers)
          if (_positions[marker.id] case final Offset position)
            Positioned(
              key: ValueKey(marker.id),
              left: iosMapMarkerTopLeft(position, Size(marker.width, marker.height), marker.anchor).dx,
              top: iosMapMarkerTopLeft(position, Size(marker.width, marker.height), marker.anchor).dy,
              width: marker.width,
              height: marker.height,
              child: marker.child,
            ),
        if ((_error ?? _tileError) != null)
          Positioned(top: 0, left: 0, right: 0, child: widget.errorBuilder(context, (_error ?? _tileError)!)),
      ],
    ),
  );
}
