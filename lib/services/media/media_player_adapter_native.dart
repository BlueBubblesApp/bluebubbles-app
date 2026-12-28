import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'media_player_adapter.dart';

/// Initializes the native `media_kit` engine.
///
/// Must be called once during app startup before creating native players.
void ensureMediaPlayerInitialized() {
  MediaKit.ensureInitialized();
}

/// Creates the native (`media_kit`) implementation of [MediaPlayerAdapter].
MediaPlayerAdapter createMediaPlayerAdapter() => NativeMediaPlayerAdapter();

/// Native (Android, iOS, Desktop, VM) [MediaPlayerAdapter] backed by
/// `package:media_kit` and `package:media_kit_video`.
///
/// All `media_kit` imports are isolated to this file so Web builds never pull
/// in native FFI / `libmpv` dependencies.
class NativeMediaPlayerAdapter implements MediaPlayerAdapter {
  NativeMediaPlayerAdapter();

  Player? _player;
  VideoController? _videoController;

  bool _isInitialized = false;
  bool _isDisposed = false;
  bool _isPlaying = false;
  Future<void>? _disposeFuture;

  final StreamController<bool> _playingController = StreamController<bool>.broadcast();
  final StreamController<Duration> _positionController = StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController = StreamController<Duration>.broadcast();

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;

  /// Exposes the underlying `media_kit` [Player] for native-only integrations.
  Player? get player => _isDisposed ? null : _player;

  /// Exposes the underlying `media_kit_video` [VideoController] for native-only
  /// integrations.
  VideoController? get videoController => _isDisposed ? null : _videoController;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  bool get isPlaying => !_isDisposed && (_player?.state.playing ?? _isPlaying);

  @override
  bool get isInitialized => _isInitialized && !_isDisposed;

  @override
  double get aspectRatio {
    if (_isDisposed) return 1.0;

    final rect = _videoController?.rect.value;
    if (rect != null && rect.width > 0 && rect.height > 0) {
      return rect.width / rect.height;
    }

    final width = _player?.state.width;
    final height = _player?.state.height;
    if (width != null && height != null && width > 0 && height > 0) {
      return width / height;
    }

    return 1.0;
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

    await _teardownPlayer();

    final player = Player();
    final controller = VideoController(player);

    _player = player;
    _videoController = controller;

    _playingSub = player.stream.playing.listen((playing) {
      _isPlaying = playing;
      if (!_isDisposed && !_playingController.isClosed) {
        _playingController.add(playing);
      }
    });
    _positionSub = player.stream.position.listen((position) {
      if (!_isDisposed && !_positionController.isClosed) {
        _positionController.add(position);
      }
    });
    _durationSub = player.stream.duration.listen((duration) {
      if (!_isDisposed && !_durationController.isClosed) {
        _durationController.add(duration);
      }
    });

    await player.setPlaylistMode(looping ? PlaylistMode.single : PlaylistMode.none);
    if (_isDisposed) {
      await _teardownPlayer();
      return;
    }

    // media_kit's Media(source) natively accepts both local file paths and
    // HTTP(S) / stream URLs.
    await player.open(Media(source), play: autoPlay);
    if (_isDisposed) {
      await _teardownPlayer();
      return;
    }

    await player.setVolume(muted ? 0.0 : 100.0);
    if (_isDisposed) {
      await _teardownPlayer();
      return;
    }

    _isPlaying = player.state.playing;
    _isInitialized = true;
  }

  @override
  Future<void> play() async {
    if (_isDisposed || !_isInitialized || _player == null) return;
    await _player!.play();
  }

  @override
  Future<void> pause() async {
    if (_isDisposed || !_isInitialized || _player == null) return;
    await _player!.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_isDisposed || !_isInitialized || _player == null) return;
    final target = position < Duration.zero ? Duration.zero : position;
    await _player!.seek(target);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_isDisposed || !_isInitialized || _player == null) return;
    final clamped = MediaPlayerAdapter.clampVolume(volume);
    // media_kit expects volume on a 0.0..100.0 scale.
    await _player!.setVolume(clamped * 100.0);
  }

  @override
  Future<void> setLooping(bool loop) async {
    if (_isDisposed || !_isInitialized || _player == null) return;
    await _player!.setPlaylistMode(loop ? PlaylistMode.single : PlaylistMode.none);
  }

  @override
  Widget buildVideoWidget({BoxFit fit = BoxFit.contain, Widget? controls}) {
    if (_isDisposed || !_isInitialized || _videoController == null) {
      return const SizedBox.shrink();
    }

    return Video(
      controller: _videoController!,
      fit: fit,
      controls: controls != null ? (_) => controls : NoVideoControls,
    );
  }

  @override
  Future<void> dispose() {
    return _disposeFuture ??= _performDispose();
  }

  Future<void> _performDispose() async {
    _isDisposed = true;
    _isInitialized = false;
    _isPlaying = false;

    await _teardownPlayer();

    if (!_playingController.isClosed) await _playingController.close();
    if (!_positionController.isClosed) await _positionController.close();
    if (!_durationController.isClosed) await _durationController.close();
  }

  Future<void> _teardownPlayer() async {
    _isInitialized = false;
    _isPlaying = false;

    await _playingSub?.cancel();
    _playingSub = null;
    await _positionSub?.cancel();
    _positionSub = null;
    await _durationSub?.cancel();
    _durationSub = null;

    final player = _player;
    _player = null;
    _videoController = null;

    if (player != null) {
      await player.dispose();
    }
  }
}
