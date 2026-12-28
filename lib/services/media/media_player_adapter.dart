import 'dart:async';

import 'package:flutter/widgets.dart';

export 'media_player_adapter_native.dart' if (dart.library.js_interop) 'media_player_adapter_web.dart';

/// Platform-agnostic media playback interface.
///
/// Isolates native `media_kit` (`NativeMediaPlayerAdapter`) from browser HTML5
/// `video_player` (`WebMediaPlayerAdapter`) behind a single contract so UI
/// widgets and services can play video/audio without importing platform-specific
/// player packages directly.
abstract class MediaPlayerAdapter {
  /// Clamps a normalized playback [volume] into the valid `[0.0, 1.0]` range,
  /// treating `NaN` as muted (`0.0`).
  static double clampVolume(double volume) {
    if (volume.isNaN) return 0.0;
    return volume.clamp(0.0, 1.0).toDouble();
  }

  /// Opens and initializes the media [source] (local file path or network/blob
  /// URL when [isNetwork] is `true`).
  ///
  /// Throws a [StateError] if called after [dispose], or an [ArgumentError] if
  /// [source] is empty.
  Future<void> initialize({
    required String source,
    bool isNetwork = false,
    bool autoPlay = false,
    bool looping = false,
    bool muted = false,
  });

  /// Starts or resumes playback. Safe no-op if uninitialized or disposed.
  Future<void> play();

  /// Pauses playback. Safe no-op if uninitialized or disposed.
  Future<void> pause();

  /// Seeks to [position] (negative durations are clamped to [Duration.zero]).
  /// Safe no-op if uninitialized or disposed.
  Future<void> seek(Duration position);

  /// Sets output volume normalized to `[0.0, 1.0]`. Values outside this range
  /// are clamped via [clampVolume]. Safe no-op if uninitialized or disposed.
  Future<void> setVolume(double volume);

  /// Enables or disables single-item looping. Safe no-op if uninitialized or
  /// disposed.
  Future<void> setLooping(bool loop);

  /// Broadcast stream emitting playback state changes (`true` when playing).
  Stream<bool> get playingStream;

  /// Broadcast stream emitting current playback position updates.
  Stream<Duration> get positionStream;

  /// Broadcast stream emitting total media duration updates.
  Stream<Duration> get durationStream;

  /// Whether the media is currently playing.
  bool get isPlaying;

  /// Whether the adapter has completed initialization and has not been disposed.
  bool get isInitialized;

  /// The natural width-to-height aspect ratio of the loaded video, or `1.0`
  /// when unavailable or uninitialized.
  double get aspectRatio;

  /// Builds the platform video rendering widget using [fit], optionally
  /// overlaying [controls].
  ///
  /// Returns an empty [SizedBox] if uninitialized or disposed.
  Widget buildVideoWidget({BoxFit fit = BoxFit.contain, Widget? controls});

  /// Releases underlying player resources and closes reactive streams.
  ///
  /// Safe to call multiple times (idempotent).
  Future<void> dispose();
}
