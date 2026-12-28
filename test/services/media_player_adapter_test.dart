import 'dart:async';

import 'package:bluebubbles/services/media/media_player_adapter.dart';
import 'package:bluebubbles/services/media/media_player_adapter_web.dart' as web_adapter;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

/// In-memory [MediaPlayerAdapter] test double verifying full lifecycle,
/// reactive stream emissions, volume clamping, and idempotent disposal.
class MockMediaPlayerAdapter implements MediaPlayerAdapter {
  MockMediaPlayerAdapter({this.mockDuration = const Duration(seconds: 60), this.mockAspectRatio = 16 / 9});

  final Duration mockDuration;
  final double mockAspectRatio;

  String? initializedSource;
  bool initializedIsNetwork = false;
  bool isLooping = false;
  double volume = 1.0;
  Duration position = Duration.zero;
  int disposeCount = 0;

  bool _isInitialized = false;
  bool _isDisposed = false;
  bool _isPlaying = false;

  final StreamController<bool> _playingController = StreamController<bool>.broadcast();
  final StreamController<Duration> _positionController = StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController = StreamController<Duration>.broadcast();

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  bool get isPlaying => _isPlaying && !_isDisposed;

  @override
  bool get isInitialized => _isInitialized && !_isDisposed;

  @override
  double get aspectRatio => isInitialized ? mockAspectRatio : 1.0;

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

    initializedSource = source;
    initializedIsNetwork = isNetwork;
    isLooping = looping;
    volume = muted ? 0.0 : 1.0;
    position = Duration.zero;
    _isInitialized = true;

    _durationController.add(mockDuration);
    _positionController.add(position);

    if (autoPlay) {
      await play();
    } else {
      _isPlaying = false;
      _playingController.add(false);
    }
  }

  @override
  Future<void> play() async {
    if (_isDisposed || !_isInitialized) return;
    _isPlaying = true;
    _playingController.add(true);
  }

  @override
  Future<void> pause() async {
    if (_isDisposed || !_isInitialized) return;
    _isPlaying = false;
    _playingController.add(false);
  }

  @override
  Future<void> seek(Duration newPosition) async {
    if (_isDisposed || !_isInitialized) return;
    if (newPosition < Duration.zero) {
      position = Duration.zero;
    } else if (newPosition > mockDuration) {
      position = mockDuration;
    } else {
      position = newPosition;
    }
    _positionController.add(position);
  }

  @override
  Future<void> setVolume(double newVolume) async {
    if (_isDisposed || !_isInitialized) return;
    volume = MediaPlayerAdapter.clampVolume(newVolume);
  }

  @override
  Future<void> setLooping(bool loop) async {
    if (_isDisposed || !_isInitialized) return;
    isLooping = loop;
  }

  @override
  Widget buildVideoWidget({BoxFit fit = BoxFit.contain, Widget? controls}) {
    if (_isDisposed || !_isInitialized) {
      return const SizedBox.shrink();
    }
    final placeholder = FittedBox(
      fit: fit,
      child: const SizedBox(key: ValueKey<String>('mock-video-surface'), width: 160, height: 90),
    );
    if (controls == null) return placeholder;
    return Stack(children: <Widget>[placeholder, controls]);
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _isInitialized = false;
    _isPlaying = false;
    disposeCount += 1;

    await _playingController.close();
    await _positionController.close();
    await _durationController.close();
  }
}

/// Fake [VideoPlayerController] to exercise [web_adapter.WebMediaPlayerAdapter]
/// without requiring a browser runtime or platform channel.
class _FakeVideoPlayerController extends ValueNotifier<VideoPlayerValue> implements VideoPlayerController {
  _FakeVideoPlayerController(
    this.uri, {
    this.initialDuration = const Duration(seconds: 42),
    this.initialSize = const Size(1280, 720),
  }) : super(const VideoPlayerValue.uninitialized());

  final Uri uri;
  final Duration initialDuration;
  final Size initialSize;

  final List<double> volumeHistory = <double>[];
  final List<Duration> seekHistory = <Duration>[];
  final List<bool> loopingHistory = <bool>[];
  int playCalls = 0;
  int pauseCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> initialize() async {
    value = value.copyWith(isInitialized: true, duration: initialDuration, size: initialSize, position: Duration.zero);
  }

  @override
  Future<void> play() async {
    playCalls += 1;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seekHistory.add(position);
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumeHistory.add(volume);
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> setLooping(bool looping) async {
    loopingHistory.add(looping);
    value = value.copyWith(isLooping: looping);
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('MediaPlayerAdapter factory and platform contract', () {
    test('createMediaPlayerAdapter returns native adapter on VM with safe defaults', () async {
      final adapter = createMediaPlayerAdapter();

      expect(adapter, isA<MediaPlayerAdapter>());
      expect(adapter, isA<NativeMediaPlayerAdapter>());
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      // Safe no-ops before initialization.
      await adapter.play();
      await adapter.pause();
      await adapter.seek(const Duration(seconds: 5));
      await adapter.setVolume(0.5);
      await adapter.setLooping(true);

      await adapter.dispose();
    });

    test('web factory and ensureMediaPlayerInitialized are clean and functional', () async {
      expect(() => web_adapter.ensureMediaPlayerInitialized(), returnsNormally);

      final adapter = web_adapter.createMediaPlayerAdapter();
      expect(adapter, isA<MediaPlayerAdapter>());
      expect(adapter, isA<web_adapter.WebMediaPlayerAdapter>());
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      await adapter.dispose();
    });
  });

  group('MediaPlayerAdapter.clampVolume', () {
    test('clamps values to [0.0, 1.0] and handles non-finite inputs', () {
      expect(MediaPlayerAdapter.clampVolume(-10.0), equals(0.0));
      expect(MediaPlayerAdapter.clampVolume(-0.001), equals(0.0));
      expect(MediaPlayerAdapter.clampVolume(0.0), equals(0.0));
      expect(MediaPlayerAdapter.clampVolume(0.25), equals(0.25));
      expect(MediaPlayerAdapter.clampVolume(0.75), equals(0.75));
      expect(MediaPlayerAdapter.clampVolume(1.0), equals(1.0));
      expect(MediaPlayerAdapter.clampVolume(1.5), equals(1.0));
      expect(MediaPlayerAdapter.clampVolume(100.0), equals(1.0));
      expect(MediaPlayerAdapter.clampVolume(double.negativeInfinity), equals(0.0));
      expect(MediaPlayerAdapter.clampVolume(double.infinity), equals(1.0));
      expect(MediaPlayerAdapter.clampVolume(double.nan), equals(0.0));
    });
  });

  group('Disposal idempotency', () {
    test('NativeMediaPlayerAdapter dispose is idempotent sequentially and concurrently', () async {
      final adapter = NativeMediaPlayerAdapter();

      final playingDone = adapter.playingStream.drain<void>();
      final positionDone = adapter.positionStream.drain<void>();
      final durationDone = adapter.durationStream.drain<void>();

      await Future.wait<void>(<Future<void>>[adapter.dispose(), adapter.dispose()]);
      await adapter.dispose();

      await expectLater(playingDone, completes);
      await expectLater(positionDone, completes);
      await expectLater(durationDone, completes);

      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      await expectLater(() => adapter.initialize(source: '/tmp/video.mp4'), throwsStateError);

      // Post-dispose playback controls remain safe no-ops.
      await adapter.play();
      await adapter.pause();
      await adapter.seek(const Duration(seconds: 2));
      await adapter.setVolume(0.5);
      await adapter.setLooping(false);
    });

    test('WebMediaPlayerAdapter dispose is idempotent and disposes controller once', () async {
      late _FakeVideoPlayerController fakeController;
      final adapter = web_adapter.WebMediaPlayerAdapter(
        controllerFactory: (uri) {
          fakeController = _FakeVideoPlayerController(uri);
          return fakeController;
        },
      );

      await adapter.initialize(source: 'https://example.com/clip.mp4', isNetwork: true);
      expect(adapter.isInitialized, isTrue);

      await Future.wait<void>(<Future<void>>[adapter.dispose(), adapter.dispose()]);
      await adapter.dispose();

      expect(fakeController.disposeCalls, equals(1));
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      await expectLater(
        () => adapter.initialize(source: 'https://example.com/clip.mp4', isNetwork: true),
        throwsStateError,
      );
    });
  });

  group('WebMediaPlayerAdapter lifecycle', () {
    test('propagates controls, clamping, aspect ratio, and reactive streams', () async {
      late _FakeVideoPlayerController fakeController;
      final adapter = web_adapter.WebMediaPlayerAdapter(
        controllerFactory: (uri) {
          fakeController = _FakeVideoPlayerController(
            uri,
            initialDuration: const Duration(seconds: 90),
            initialSize: const Size(1920, 1080),
          );
          return fakeController;
        },
      );

      final playingEvents = <bool>[];
      final positionEvents = <Duration>[];
      final durationEvents = <Duration>[];

      final playingSub = adapter.playingStream.listen(playingEvents.add);
      final positionSub = adapter.positionStream.listen(positionEvents.add);
      final durationSub = adapter.durationStream.listen(durationEvents.add);

      await adapter.initialize(
        source: 'https://cdn.example.com/video.mp4',
        isNetwork: true,
        autoPlay: true,
        looping: true,
        muted: true,
      );

      expect(fakeController.uri, equals(Uri.parse('https://cdn.example.com/video.mp4')));
      expect(adapter.isInitialized, isTrue);
      expect(adapter.isPlaying, isTrue);
      expect(adapter.aspectRatio, closeTo(16 / 9, 0.001));
      expect(fakeController.loopingHistory, equals(<bool>[true]));
      expect(fakeController.volumeHistory, equals(<double>[0.0]));
      expect(fakeController.playCalls, equals(1));

      await adapter.setVolume(2.5);
      await adapter.setVolume(-0.4);
      await adapter.setVolume(0.6);
      await adapter.setVolume(double.nan);
      expect(fakeController.volumeHistory, equals(<double>[0.0, 1.0, 0.0, 0.6, 0.0]));

      await adapter.seek(const Duration(seconds: -5));
      await adapter.seek(const Duration(seconds: 15));
      expect(fakeController.seekHistory, equals(<Duration>[Duration.zero, const Duration(seconds: 15)]));

      await adapter.setLooping(false);
      expect(fakeController.loopingHistory, equals(<bool>[true, false]));

      await adapter.pause();
      expect(adapter.isPlaying, isFalse);
      expect(fakeController.pauseCalls, equals(1));

      // Verify widget structure with and without controls overlay.
      expect(adapter.buildVideoWidget(fit: BoxFit.cover), isA<ClipRect>());
      expect(adapter.buildVideoWidget(controls: const SizedBox(key: ValueKey<String>('controls'))), isA<Stack>());

      // Flush microtasks for broadcast stream listeners.
      await Future<void>.delayed(Duration.zero);

      expect(durationEvents, equals(<Duration>[const Duration(seconds: 90)]));
      expect(playingEvents, equals(<bool>[true, false]));
      expect(positionEvents, equals(<Duration>[const Duration(seconds: 15)]));

      await playingSub.cancel();
      await positionSub.cancel();
      await durationSub.cancel();
      await adapter.dispose();
    });

    test('rejects empty source', () async {
      final adapter = web_adapter.WebMediaPlayerAdapter();
      await expectLater(() => adapter.initialize(source: '   '), throwsArgumentError);
      await adapter.dispose();
    });
  });

  group('MockMediaPlayerAdapter lifecycle', () {
    test('transitions cleanly across initialize, play, seek, volume, pause, and dispose', () async {
      final adapter = MockMediaPlayerAdapter(mockDuration: const Duration(seconds: 120), mockAspectRatio: 4 / 3);

      final playingEvents = <bool>[];
      final positionEvents = <Duration>[];
      final durationEvents = <Duration>[];

      final playingSub = adapter.playingStream.listen(playingEvents.add);
      final positionSub = adapter.positionStream.listen(positionEvents.add);
      final durationSub = adapter.durationStream.listen(durationEvents.add);

      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      expect(adapter.buildVideoWidget(), isA<SizedBox>());

      await adapter.initialize(
        source: '/recordings/sample.mp4',
        isNetwork: false,
        autoPlay: false,
        looping: true,
        muted: true,
      );

      expect(adapter.isInitialized, isTrue);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.initializedSource, equals('/recordings/sample.mp4'));
      expect(adapter.initializedIsNetwork, isFalse);
      expect(adapter.isLooping, isTrue);
      expect(adapter.volume, equals(0.0));
      expect(adapter.aspectRatio, closeTo(4 / 3, 0.001));

      await adapter.play();
      expect(adapter.isPlaying, isTrue);

      await adapter.setVolume(1.8);
      expect(adapter.volume, equals(1.0));
      await adapter.setVolume(-0.2);
      expect(adapter.volume, equals(0.0));
      await adapter.setVolume(0.45);
      expect(adapter.volume, equals(0.45));

      await adapter.seek(const Duration(seconds: -10));
      expect(adapter.position, equals(Duration.zero));
      await adapter.seek(const Duration(seconds: 35));
      expect(adapter.position, equals(const Duration(seconds: 35)));
      await adapter.seek(const Duration(seconds: 999));
      expect(adapter.position, equals(const Duration(seconds: 120)));

      await adapter.setLooping(false);
      expect(adapter.isLooping, isFalse);

      await adapter.pause();
      expect(adapter.isPlaying, isFalse);

      expect(adapter.buildVideoWidget(fit: BoxFit.contain), isA<FittedBox>());
      expect(adapter.buildVideoWidget(controls: const SizedBox(key: ValueKey<String>('overlay'))), isA<Stack>());

      await Future<void>.delayed(Duration.zero);

      expect(durationEvents, equals(<Duration>[const Duration(seconds: 120)]));
      expect(playingEvents, equals(<bool>[false, true, false]));
      expect(
        positionEvents,
        equals(<Duration>[Duration.zero, Duration.zero, const Duration(seconds: 35), const Duration(seconds: 120)]),
      );

      await playingSub.cancel();
      await positionSub.cancel();
      await durationSub.cancel();

      await adapter.dispose();
      await adapter.dispose();

      expect(adapter.disposeCount, equals(1));
      expect(adapter.isInitialized, isFalse);
      expect(adapter.isPlaying, isFalse);
      expect(adapter.aspectRatio, equals(1.0));
      await expectLater(() => adapter.initialize(source: '/other.mp4'), throwsStateError);
    });
  });
}
