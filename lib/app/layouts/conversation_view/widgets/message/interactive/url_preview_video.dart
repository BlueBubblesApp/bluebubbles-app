import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/url_preview_controller.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The media header for an Apple rich-link payload carrying `videoMetadata`.
///
/// The poster stays visible until the user taps play; the video is then
/// resolved to a locally cached file through [UrlPreviewController] (guarded
/// download — the player never talks to a remote host itself) and plays muted
/// on a loop. Any failure leaves the poster in place.
class UrlPreviewVideo extends StatefulWidget {
  const UrlPreviewVideo({
    super.key,
    required this.controller,
    required this.poster,
    required this.borderRadius,
    required this.aspectRatio,
    this.foreground,
  });

  final UrlPreviewController controller;
  final Widget? poster;
  final BorderRadius borderRadius;
  final double aspectRatio;
  final Color? foreground;

  @override
  State<UrlPreviewVideo> createState() => _UrlPreviewVideoState();
}

class _UrlPreviewVideoState extends State<UrlPreviewVideo> {
  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _playingSub;
  bool _loading = false;
  bool _failed = false;
  bool _playing = false;
  bool _muted = true;

  @override
  void dispose() {
    _playingSub?.cancel();
    _disposePlayer();
    super.dispose();
  }

  void _disposePlayer() {
    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) unawaited(player.dispose());
  }

  Future<void> _togglePlayback() async {
    if (kIsWeb || _loading || MessageCloneScope.of(context)) return;
    final player = _player;
    if (player != null) {
      if (player.state.playing) {
        await player.pause();
      } else {
        await player.play();
      }
      return;
    }
    if (_failed || !widget.controller.videoAllowed.value) return;

    setState(() => _loading = true);
    final path = await widget.controller.loadPreviewVideo();
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _loading = false;
        _failed = true;
      });
      return;
    }

    Player? newPlayer;
    try {
      newPlayer = Player();
      final newController = VideoController(newPlayer);
      await newPlayer.setPlaylistMode(PlaylistMode.loop);
      await newPlayer.setVolume(0);
      await newPlayer.open(Media(path), play: true);
      if (!mounted) {
        await newPlayer.dispose();
        return;
      }
      final sub = newPlayer.stream.playing.listen((playing) {
        if (mounted && _playing != playing) setState(() => _playing = playing);
      });
      setState(() {
        _player = newPlayer;
        _videoController = newController;
        _playingSub = sub;
        _loading = false;
        _playing = true;
      });
    } catch (ex, stack) {
      Logger.debug('Failed to start URL preview video: $ex', error: ex, trace: stack, tag: 'UrlPreviewVideo');
      if (newPlayer != null) unawaited(newPlayer.dispose());
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _toggleMute() async {
    final player = _player;
    if (player == null) return;
    final next = !_muted;
    await player.setVolume(next ? 0 : 100);
    if (mounted) setState(() => _muted = next);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final canPlay = widget.controller.videoAllowed.value && !MessageCloneScope.of(context) && !_failed && !kIsWeb;
      final started = _videoController != null;

      return AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canPlay ? _togglePlayback : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (started)
                  Video(controller: _videoController!, controls: null, fit: BoxFit.cover)
                else
                  widget.poster ?? _buildPlaceholder(context),
                if (!started)
                  IgnorePointer(
                    child: Center(
                      child: _loading
                          ? const SizedBox(
                              width: 32,
                              height: 32,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                            )
                          : canPlay
                          ? const _PlayBadge()
                          : const SizedBox.shrink(),
                    ),
                  ),
                if (started && !_playing) const IgnorePointer(child: Center(child: _PlayBadge())),
                if (started)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: _MuteButton(onTap: _toggleMute, muted: _muted),
                  ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildPlaceholder(BuildContext context) {
    return ColoredBox(
      color: widget.foreground?.withValues(alpha: 0.16) ?? context.theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.movie_outlined,
          color: widget.foreground?.withValues(alpha: 0.85) ?? context.theme.colorScheme.onSurfaceVariant,
          size: 32,
        ),
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: const BoxDecoration(color: Color(0x80000000), shape: BoxShape.circle),
      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
    );
  }
}

class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.onTap, required this.muted});

  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x80000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            color: Colors.white,
            size: 16,
            semanticLabel: muted ? 'Unmute video preview' : 'Mute video preview',
          ),
        ),
      ),
    );
  }
}
