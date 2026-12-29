import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// The drifting dots over an invisible ink message, filling the space given.
class InvisibleInk extends StatefulWidget {
  const InvisibleInk({super.key});

  @override
  State<InvisibleInk> createState() => _InvisibleInkState();
}

class _InvisibleInkState extends State<InvisibleInk> {
  final _dots = _Dots();

  @override
  void dispose() {
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.infinite, painter: _InkPainter(_dots)),
  );
}

/// Each paint asks for the next one, so the dots stop where they aren't painted: a list keeps rows alive, tickers and
/// all, after they've scrolled away.
class _Dots extends ChangeNotifier {
  _Dots() {
    if (_image == null) unawaited(_drawImage());
  }

  static const _areaPerDot = 25;
  static const _max = 6000;

  /// The most a dot moves in a second.
  static const _speed = 10.0;

  /// Drawn as copies of one image: thousands of circles or points take Skia many times longer.
  static ui.Image? _image;
  static const _imageRadius = 4.0;

  final _random = Random();

  /// Each dot's place (as a share of the size), velocity and radius (as a share of the largest): x, y, dx, dy, r.
  Float32List _dots = Float32List(0);
  Float32List _transforms = Float32List(0);
  Float32List _rects = Float32List(0);
  int? _nextFrame;
  bool _disposed = false;

  Future<void> _drawImage() async {
    final recorder = ui.PictureRecorder();
    Canvas(
      recorder,
    ).drawCircle(const Offset(_imageRadius, _imageRadius), _imageRadius, Paint()..color = Colors.white.withAlpha(150));
    _image = await recorder.endRecording().toImage(_imageRadius.toInt() * 2, _imageRadius.toInt() * 2);
    if (!_disposed) notifyListeners();
  }

  void _fill(int count) {
    _dots = Float32List(count * 5);
    _transforms = Float32List(count * 4);
    _rects = Float32List(count * 4);
    for (int i = 0; i < count; i++) {
      _dots[i * 5] = _random.nextDouble();
      _dots[i * 5 + 1] = _random.nextDouble();
      _dots[i * 5 + 2] = _random.nextDouble() * _speed;
      _dots[i * 5 + 3] = _random.nextDouble() * _speed;
      _dots[i * 5 + 4] = _random.nextDouble();
      _rects[i * 4 + 2] = _rects[i * 4 + 3] = _imageRadius * 2;
    }
  }

  void paint(Canvas canvas, Size size) {
    final image = _image;
    if (image == null || size.isEmpty) return;
    final count = min(size.width * size.height ~/ _areaPerDot, _max);
    if (count * 5 != _dots.length) _fill(count);
    final seconds = SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds / Duration.microsecondsPerSecond;
    final maxRadius = (size.height / 75).clamp(0.5, 1.0);
    for (int i = 0; i < count; i++) {
      final d = i * 5, t = i * 4;
      final radius = _dots[d + 4] * maxRadius;
      _transforms[t] = radius / _imageRadius;
      _transforms[t + 2] = (_dots[d] * size.width + _dots[d + 2] * seconds) % size.width - radius;
      _transforms[t + 3] = (_dots[d + 1] * size.height + _dots[d + 3] * seconds) % size.height - radius;
    }
    canvas.drawRawAtlas(image, _transforms, _rects, null, null, null, Paint()..filterQuality = FilterQuality.low);
    _nextFrame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _nextFrame = null;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    if (_nextFrame case final id?) SchedulerBinding.instance.cancelFrameCallbackWithId(id);
    super.dispose();
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.dots) : super(repaint: dots);

  final _Dots dots;

  @override
  void paint(Canvas canvas, Size size) => dots.paint(canvas, size);

  @override
  bool shouldRepaint(_InkPainter oldDelegate) => oldDelegate.dots != dots;
}
