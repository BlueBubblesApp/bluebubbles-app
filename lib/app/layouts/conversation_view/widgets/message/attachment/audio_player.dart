import 'dart:async';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/web_browser_helpers.dart';
// it does actually export (Web only)
// ignore: undefined_hidden_name
import 'package:bluebubbles/database/models.dart' hide PlayerState;
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';

class AudioPlayer extends StatelessWidget {
  final PlatformFile file;
  final Attachment? attachment;
  final String? transcript;
  final ConversationViewController? controller;

  const AudioPlayer({super.key, required this.file, required this.attachment, this.transcript, this.controller});

  @override
  Widget build(BuildContext context) {
    if (!Capabilities.hasNativeMediaKit) {
      return _WebAudioPlayer(file: file, attachment: attachment, transcript: transcript);
    }
    if (Capabilities.isDesktopOs) {
      return _DesktopAudioPlayer(file: file, attachment: attachment, transcript: transcript, controller: controller);
    }
    return _MobileAudioPlayer(file: file, attachment: attachment, transcript: transcript, controller: controller);
  }
}

class _MobileAudioPlayer extends StatefulWidget {
  final PlatformFile file;
  final Attachment? attachment;
  final String? transcript;
  final ConversationViewController? controller;

  const _MobileAudioPlayer({required this.file, required this.attachment, this.transcript, this.controller});

  @override
  State<_MobileAudioPlayer> createState() => _AudioPlayerState();
}

class _AudioPlayerState extends State<_MobileAudioPlayer> with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  Attachment? get attachment => widget.attachment;

  PlatformFile get file => widget.file;

  ConversationViewController? get cvController => widget.controller;

  PlayerController? controller;
  late final animController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    animationBehavior: AnimationBehavior.preserve,
  );
  final playerState = Rx<PlayerState?>(null);
  final maxDuration = 0.obs;

  @override
  void initState() {
    super.initState();
    if (attachment != null) controller = cvController?.audioPlayers[attachment!.guid];
    initBytes();
  }

  @override
  void dispose() {
    if (attachment == null) {
      controller?.dispose();
    }
    animController.dispose();
    super.dispose();
  }

  void initBytes() async {
    if (attachment != null) controller = cvController?.audioPlayers[attachment!.guid];
    if (controller == null) {
      controller = PlayerController()
        ..addListener(() {
          maxDuration.value = controller!.maxDuration;
        });
      controller!.onPlayerStateChanged.listen((event) {
        if ((controller!.playerState == PlayerState.paused || controller!.playerState == PlayerState.stopped) &&
            animController.value > 0) {
          animController.reverse();
        }
        playerState.value = controller!.playerState;
      });
      await controller!.preparePlayer(path: file.path!);
      if (attachment != null) cvController?.audioPlayers[attachment!.guid!] = controller!;
    }
    playerState.value = controller?.playerState;
    maxDuration.value = controller?.maxDuration ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () async {
                  if (controller == null) return;
                  if (playerState.value == PlayerState.playing) {
                    animController.reverse();
                    await controller!.pausePlayer();
                  } else {
                    animController.forward();
                    controller!.setFinishMode(finishMode: FinishMode.pause);
                    await controller!.startPlayer();
                  }
                },
                icon: AnimatedIcon(icon: AnimatedIcons.play_pause, progress: animController),
                color: context.theme.colorScheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
              ),
              Obx(
                () => maxDuration.value == 0
                    ? SizedBox(width: NavigationSvc.width(context) * 0.25)
                    : AudioFileWaveforms(
                        size: Size(NavigationSvc.width(context) * 0.20, 40),
                        playerController: controller!,
                        padding: EdgeInsets.zero,
                        playerWaveStyle: PlayerWaveStyle(
                          fixedWaveColor: context.theme.colorScheme.surfaceContainerHighest.oppositeLightenOrDarken(20),
                          liveWaveColor: context.theme.colorScheme.onSurfaceVariant,
                          waveCap: StrokeCap.square,
                          waveThickness: 2,
                          seekLineThickness: 2,
                          showSeekLine: false,
                        ),
                      ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Center(
                  heightFactor: 1,
                  child: Obx(
                    () => Text(
                      prettyDuration(Duration(milliseconds: maxDuration.value)),
                      style: context.theme.textTheme.labelLarge!,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (widget.transcript != null) _Transcript(widget.transcript!),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _DesktopAudioPlayer extends StatefulWidget {
  final PlatformFile file;
  final Attachment? attachment;
  final String? transcript;
  final ConversationViewController? controller;

  const _DesktopAudioPlayer({required this.file, required this.attachment, this.transcript, this.controller});

  @override
  State<_DesktopAudioPlayer> createState() => _DesktopAudioPlayerState();
}

class _DesktopAudioPlayerState extends State<_DesktopAudioPlayer>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  Attachment? get attachment => widget.attachment;

  PlatformFile get file => widget.file;

  ConversationViewController? get cvController => widget.controller;

  Player? controller;
  late final animController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    animationBehavior: AnimationBehavior.preserve,
  );
  final isPlaying = false.obs;
  final position = Duration.zero.obs;
  final duration = Duration.zero.obs;

  @override
  void initState() {
    super.initState();
    if (attachment != null) controller = cvController?.audioPlayersDesktop[attachment!.guid];
    initBytes();
  }

  @override
  void dispose() {
    if (attachment == null) {
      controller?.dispose();
    }
    animController.dispose();
    super.dispose();
  }

  void initBytes() async {
    if (attachment != null) controller = cvController?.audioPlayersDesktop[attachment!.guid];
    if (controller == null) {
      controller = Player()
        ..stream.position.listen((pos) => position.value = pos)
        ..stream.duration.listen((dur) => duration.value = dur)
        ..stream.playing.listen((playing) => isPlaying.value = playing)
        ..stream.completed.listen((bool completed) async {
          if (completed) {
            await controller!.seek(Duration.zero);
            if (Capabilities.isLinux) {
              await controller!.pause();
            }
            animController.reverse();
          }
        });
      await controller!.setPlaylistMode(PlaylistMode.none);
      await controller!.open(Media(file.path!), play: false);
      if (attachment != null) cvController?.audioPlayersDesktop[attachment!.guid!] = controller!;
    }
    isPlaying.value = controller?.state.playing ?? false;
    position.value = controller?.state.position ?? Duration.zero;
    duration.value = controller?.state.duration ?? Duration.zero;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: const EdgeInsets.all(5),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () async {
                    if (controller == null) return;
                    if (isPlaying.value) {
                      animController.reverse();
                      await controller!.pause();
                    } else {
                      animController.forward();
                      await controller!.play();
                    }
                  },
                  icon: AnimatedIcon(icon: AnimatedIcons.play_pause, progress: animController),
                  color: context.theme.colorScheme.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                ),
                if (controller != null)
                  Obx(
                    () => SizedBox(
                      height: 30,
                      child: Slider(
                        value: position.value.inSeconds.toDouble(),
                        onChanged: (double value) {
                          controller!.seek(Duration(seconds: value.toInt()));
                        },
                        min: 0,
                        max: duration.value.inSeconds.toDouble(),
                      ),
                    ),
                  ),
                Obx(
                  () => Padding(
                    padding: const EdgeInsets.only(left: 10, right: 16),
                    child: Text("${prettyDuration(position.value)} / ${prettyDuration(duration.value)}"),
                  ),
                ),
              ],
            ),
            if (widget.transcript != null) _NoIntrinsicWidth(child: _Transcript(widget.transcript!)),
          ],
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _WebAudioPlayer extends StatefulWidget {
  final PlatformFile file;
  final Attachment? attachment;
  final String? transcript;

  const _WebAudioPlayer({required this.file, required this.attachment, this.transcript});

  @override
  State<_WebAudioPlayer> createState() => _WebAudioPlayerState();
}

class _WebAudioPlayerState extends State<_WebAudioPlayer>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  Attachment? get attachment => widget.attachment;

  PlatformFile get file => widget.file;

  MediaPlayerAdapter? _adapter;
  String? _blobUrl;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  late final animController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    animationBehavior: AnimationBehavior.preserve,
  );
  final isPlaying = false.obs;
  final position = Duration.zero.obs;
  final duration = Duration.zero.obs;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _initAdapter();
  }

  @override
  void dispose() {
    _disposed = true;
    _playingSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _adapter?.dispose();
    if (_blobUrl != null) {
      revokeBlobUrl(_blobUrl!);
      _blobUrl = null;
    }
    animController.dispose();
    super.dispose();
  }

  String? _resolveSourceUrl() {
    if (attachment != null) {
      final source = MediaStoreSvc.resolveAttachmentSource(attachment!);
      if (source is RemoteStreamAttachmentSource) {
        return source.url.toString();
      }
      if (source is MemoryBytesAttachmentSource) {
        _blobUrl = createBlobUrl(source.bytes, attachment!.mimeType ?? 'audio/mpeg');
        return _blobUrl;
      }
    }
    if (file.bytes != null) {
      _blobUrl = createBlobUrl(file.bytes!, attachment?.mimeType ?? 'audio/mpeg');
      return _blobUrl;
    }
    return file.path;
  }

  Future<void> _initAdapter() async {
    final url = _resolveSourceUrl();
    if (url == null || url.isEmpty) return;

    final adapter = createMediaPlayerAdapter();
    _adapter = adapter;
    _playingSub = adapter.playingStream.listen((playing) {
      if (_disposed) return;
      isPlaying.value = playing;
      if (!playing && animController.value > 0) {
        animController.reverse();
      }
    });
    _positionSub = adapter.positionStream.listen((pos) {
      if (!_disposed) position.value = pos;
    });
    _durationSub = adapter.durationStream.listen((dur) {
      if (!_disposed) duration.value = dur;
    });

    try {
      await adapter.initialize(source: url, isNetwork: true, autoPlay: false, looping: false);
    } catch (e, s) {
      Logger.warn('Failed to initialize web audio player', error: e, trace: s, tag: 'AudioPlayer');
      await _playingSub?.cancel();
      await _positionSub?.cancel();
      await _durationSub?.cancel();
      _playingSub = null;
      _positionSub = null;
      _durationSub = null;
      if (identical(_adapter, adapter)) {
        _adapter = null;
      }
      await adapter.dispose();
      return;
    }
    if (_disposed) {
      if (identical(_adapter, adapter)) {
        _adapter = null;
      }
      await adapter.dispose();
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: const EdgeInsets.all(5),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () async {
                    if (_adapter == null) return;
                    if (isPlaying.value) {
                      animController.reverse();
                      await _adapter!.pause();
                    } else {
                      animController.forward();
                      await _adapter!.play();
                    }
                  },
                  icon: AnimatedIcon(icon: AnimatedIcons.play_pause, progress: animController),
                  color: context.theme.colorScheme.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                ),
                if (_adapter != null)
                  Obx(() {
                    final maxSec = duration.value.inSeconds.toDouble();
                    final posSec = position.value.inSeconds.toDouble().clamp(0.0, maxSec > 0 ? maxSec : 0.0);
                    return SizedBox(
                      height: 30,
                      child: Slider(
                        value: posSec,
                        onChanged: (double value) {
                          _adapter!.seek(Duration(seconds: value.toInt()));
                        },
                        min: 0,
                        max: maxSec,
                      ),
                    );
                  }),
                Obx(
                  () => Padding(
                    padding: const EdgeInsets.only(left: 10, right: 16),
                    child: Text("${prettyDuration(position.value)} / ${prettyDuration(duration.value)}"),
                  ),
                ),
              ],
            ),
            if (widget.transcript != null) _NoIntrinsicWidth(child: _Transcript(widget.transcript!)),
          ],
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

/// Reports no intrinsic width, so an [IntrinsicWidth] parent sizes to its other children and this one wraps
/// to fit them. Also keeps the transcript's scroll view out of intrinsic queries, which it doesn't support.
class _NoIntrinsicWidth extends SingleChildRenderObjectWidget {
  const _NoIntrinsicWidth({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNoIntrinsicWidth();
}

class _RenderNoIntrinsicWidth extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// A voice note's transcript. Long ones scroll inside a capped height instead of stretching the bubble.
class _Transcript extends StatefulWidget {
  const _Transcript(this.text);
  final String text;

  static const double maxHeight = 150;

  @override
  State<_Transcript> createState() => _TranscriptState();
}

class _TranscriptState extends State<_Transcript> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 5, left: 10, right: 10, bottom: 5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _Transcript.maxHeight),
        // Scrollbar insets its track by MediaQuery padding, which here is the conversation view's, not this box's
        child: MediaQuery.removePadding(
          context: context,
          removeLeft: true,
          removeTop: true,
          removeRight: true,
          removeBottom: true,
          child: Scrollbar(
            controller: _scrollController,
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Text(widget.text, style: context.theme.textTheme.bodySmall),
            ),
          ),
        ),
      ),
    );
  }
}
