import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:photo_view/photo_view.dart';

/// Anchors zoom to the tapped detail or the midpoint of a pinch.
class GalleryPhotoController extends PhotoViewController {
  final _contacts = <int, Offset>{};
  double? _initialSpan;
  Offset? _pinchImagePoint;

  Offset _tap = Offset.zero;
  bool _tryingCover = false;
  ({Offset tap, Offset imagePoint, double scale})? _focus;
  double? _lastScale;

  Widget trackTouches(Widget child, {bool filterDrift = true}) {
    return Builder(
      builder: (context) => Listener(
        onPointerDown: (event) {
          _tryingCover = false;
          _tap = event.localPosition - context.size!.center(Offset.zero);
          _contacts[event.pointer] = _tap;
          _resetPinchAnchor(filterDrift);
        },
        onPointerMove: (event) {
          if (!_contacts.containsKey(event.pointer)) return;
          _contacts[event.pointer] = event.localPosition - context.size!.center(Offset.zero);
          if (_initialSpan != null && (_span - _initialSpan!).abs() >= kTouchSlop / 2) {
            _initialSpan = null;
          }
        },
        onPointerUp: _endTouch,
        onPointerCancel: _endTouch,
        child: child,
      ),
    );
  }

  PhotoViewScaleState nextScale(PhotoViewScaleState current) {
    // When fit and cover coincide, PhotoView asks again during the same
    // double-tap. Only use original size as a fallback for that first zoom.
    if (current == PhotoViewScaleState.covering && _tryingCover) {
      return PhotoViewScaleState.originalSize;
    }
    _focus = null;
    if (current != PhotoViewScaleState.initial) return PhotoViewScaleState.initial;

    _tryingCover = true;
    final start = scale;
    if (start != null && start > 0) {
      _focus = (tap: _tap, imagePoint: (_tap - position) / start, scale: start);
      _lastScale = start;
    }
    return PhotoViewScaleState.covering;
  }

  @override
  set position(Offset next) {
    // PhotoView animates scale first, then position toward the center. Replace
    // that translation once per zoom-in tick, leaving its edge clamps intact.
    final focus = _focus;
    final zoom = scale;
    if (focus != null && zoom != null && zoom > focus.scale && zoom != _lastScale) {
      _lastScale = zoom;
      next = focus.tap - focus.imagePoint * zoom;
    }
    super.position = next;
  }

  double get _span => (_contacts.values.first - _contacts.values.last).distance;

  Offset get _midpoint => (_contacts.values.first + _contacts.values.last) / 2;

  void _resetPinchAnchor(bool filterDrift) {
    final start = scale;
    _initialSpan = filterDrift && _contacts.length == 2 ? _span : null;
    _pinchImagePoint = _contacts.length == 2 && start != null && start > 0 ? (_midpoint - position) / start : null;
  }

  void _endTouch(PointerEvent event) {
    _contacts.remove(event.pointer);
    _resetPinchAnchor(false);
  }

  @override
  void updateMultiple({Offset? position, double? scale, double? rotation, Offset? rotationFocusPoint}) {
    _focus = null;
    // Ignore tiny changes in finger spacing without blocking a two-finger pan.
    if (_initialSpan != null) scale = this.scale;

    // Scale only the image coordinates. Multiplying finger travel by the
    // pinch ratio makes even a small translation jump at high magnification.
    final anchor = _pinchImagePoint;
    if (anchor != null && scale != null) {
      position = _midpoint - anchor * scale;
    }
    super.updateMultiple(position: position, scale: scale, rotation: rotation, rotationFocusPoint: rotationFocusPoint);
  }
}
