import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'media_player_adapter.dart';

/// Signature for creating a [VideoPlayerController] from a parsed media [Uri].
typedef WebVideoControllerFactory = VideoPlayerController Function(Uri url);

/// No-op on Web: HTML5 `<video>` / `<audio>` playback via `video_player`
/// requires no upfront engine initialization.
void ensureMediaPlayerInitialized() {}

/// Creates the Web (`video_player`) implementation of [MediaPlayerAdapter].
MediaPlayerAdapter createMediaPlayerAdapter() => WebMediaPlayerAdapter();

/// Web [MediaPlayerAdapter] backed by `package:video_player` for browser HTML5
/// video and audio playback.
///
/// Contains zero `media_kit` or `dart:io` imports.
class WebMediaPlayerAdapter implements MediaPlayerAdapter {
  WebMediaPlayerAdapter({WebVideoControllerFactory? controllerFactory})
    : _controllerFactory = controllerFactory ?? _defaultControllerFactory;

  static VideoPlayerController _defaultControllerFactory(Uri url) => VideoPlayerController.networkUrl(url);

  final WebVideoControllerFactory _controllerFactory;
  VideoPlayerController? _controller;

  bool _isInitialized = false;
  bool _isDisposed = false;
  int _initEpoch = 0;
  bool _lastIsPlaying = false;
  Duration _lastPosition = Duration.zero;
  Duration _lastDuration = Duration.zero;
  Future<void>? _disposeFuture;

  final StreamController<bool> _playingController = StreamController<bool>.broadcast();
  final StreamController<Duration> _positionController = StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController = StreamController<Duration>.broadcast();

  /// Exposes the underlying [VideoPlayerController] when initialized.
  VideoPlayerController? get controller => _isDisposed ? null : _controller;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  bool get isPlaying => !_isDisposed && (_controller?.value.isPlaying ?? false);

  @override
  bool get isInitialized => _isInitialized && !_isDisposed && (_controller?.value.isInitialized ?? false);

  @override
  double get aspectRatio {
    if (_isDisposed || _controller == null || !_controller!.value.isInitialized) {
      return 1.0;
    }
    final ratio = _controller!.value.aspectRatio;
    return (ratio.isFinite && ratio > 0) ? ratio : 1.0;
  }

  @override
  Future<void> initialize({
    required String source,
    bool isNetwork = false,
    bool autoPlay = false,
    bool looping = false,
    bool muted = false,
  }) async {
    if (_isDisposed) {
      throw StateError('Cannot initialize a disposed MediaPlayerAdapter.');
    }
    if (source.trim().isEmpty) {
      throw ArgumentError.value(source, 'source', 'Media source must not be empty.');
    }

    final epoch = ++_initEpoch;
    await _teardownController();
    if (_isDisposed || epoch != _initEpoch) return;

    final controller = _controllerFactory(Uri.parse(source));
    try {
      await controller.initialize();
      if (_isDisposed || epoch != _initEpoch) {
        await controller.dispose();
        return;
      }

      await controller.setLooping(looping);
      if (_isDisposed || epoch != _initEpoch) {
        await controller.dispose();
        return;
      }

      await controller.setVolume(muted ? 0.0 : 1.0);
      if (_isDisposed || epoch != _initEpoch) {
        await controller.dispose();
        return;
      }
    } catch (_) {
      // If createWithOptions() threw before completing VideoPlayerController's
      // internal _creatingCompleter, controller.dispose() can hang indefinitely.
      // Bound teardown so initialization failures always surface promptly.
      try {
        await controller.dispose().timeout(const Duration(seconds: 2), onTimeout: () {});
      } catch (_) {}
      rethrow;
    }

    _controller = controller;
    _isInitialized = true;

    final initialValue = controller.value;
    _lastIsPlaying = initialValue.isPlaying;
    _lastPosition = initialValue.position;
    _lastDuration = initialValue.duration;

    if (_lastDuration > Duration.zero && !_durationController.isClosed) {
      _durationController.add(_lastDuration);
    }

    controller.addListener(_onControllerUpdate);

    if (autoPlay) {
      await controller.play();
    }
  }

  void _onControllerUpdate() {
    final controller = _controller;
    if (_isDisposed || controller == null) return;

    final value = controller.value;
    if (value.isPlaying != _lastIsPlaying) {
      _lastIsPlaying = value.isPlaying;
      if (!_playingController.isClosed) {
        _playingController.add(value.isPlaying);
      }
    }
    if (value.position != _lastPosition) {
      _lastPosition = value.position;
      if (!_positionController.isClosed) {
        _positionController.add(value.position);
      }
    }
    if (value.duration != _lastDuration) {
      _lastDuration = value.duration;
      if (!_durationController.isClosed) {
        _durationController.add(value.duration);
      }
    }
  }

  @override
  Future<void> play() async {
    if (_isDisposed || !_isInitialized || _controller == null) return;
    await _controller!.play();
  }

  @override
  Future<void> pause() async {
    if (_isDisposed || !_isInitialized || _controller == null) return;
    await _controller!.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_isDisposed || !_isInitialized || _controller == null) return;
    final target = position < Duration.zero ? Duration.zero : position;
    await _controller!.seekTo(target);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_isDisposed || !_isInitialized || _controller == null) return;
    final clamped = MediaPlayerAdapter.clampVolume(volume);
    await _controller!.setVolume(clamped);
  }

  @override
  Future<void> setLooping(bool loop) async {
    if (_isDisposed || !_isInitialized || _controller == null) return;
    await _controller!.setLooping(loop);
  }

  @override
  Widget buildVideoWidget({BoxFit fit = BoxFit.contain, Widget? controls}) {
    if (_isDisposed || !_isInitialized || _controller == null) {
      return const SizedBox.shrink();
    }

    final size = _controller!.value.size;
    final videoWidth = size.width > 0 ? size.width : 16.0;
    final videoHeight = size.height > 0 ? size.height : 9.0;

    final Widget video = ClipRect(
      child: FittedBox(
        fit: fit,
        child: SizedBox(width: videoWidth, height: videoHeight, child: VideoPlayer(_controller!)),
      ),
    );

    if (controls == null) {
      return video;
    }

    return Stack(fit: StackFit.passthrough, alignment: Alignment.center, children: <Widget>[video, controls]);
  }

  @override
  Future<void> dispose() {
    return _disposeFuture ??= _performDispose();
  }

  Future<void> _performDispose() async {
    _isDisposed = true;
    _initEpoch++;
    _isInitialized = false;
    _lastIsPlaying = false;

    await _teardownController();

    if (!_playingController.isClosed) await _playingController.close();
    if (!_positionController.isClosed) await _positionController.close();
    if (!_durationController.isClosed) await _durationController.close();
  }

  Future<void> _teardownController() async {
    _isInitialized = false;
    _lastIsPlaying = false;
    _lastPosition = Duration.zero;
    _lastDuration = Duration.zero;

    final controller = _controller;
    _controller = null;

    if (controller != null) {
      controller.removeListener(_onControllerUpdate);
      await controller.dispose();
    }
  }
}
