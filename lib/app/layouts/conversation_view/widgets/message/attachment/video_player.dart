import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/media_collection.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/parts/media_corner_badge.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/layouts/fullscreen_media/conversation_fullscreen_holder.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/web_browser_helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:collection/collection.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_size_getter/file_input.dart';
import 'package:image_size_getter/image_size_getter.dart' as isg;
import 'package:mime_type/mime_type.dart';
import 'package:universal_io/io.dart';

/// Sizes [child] like [AspectRatio], but never shrinks width to satisfy a
/// height constraint (mirrors how image_viewer.dart sizes images) — a fixed
/// parent height (e.g. a collection stack card) would otherwise force a
/// narrower box for portrait-ish videos than for images in the same slot.
Widget _boundedAspectRatio({required double ratio, required Widget child}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      double width;
      double height;
      if (constraints.maxWidth.isFinite) {
        width = constraints.maxWidth;
        height = width / ratio;
        if (constraints.maxHeight.isFinite && height > constraints.maxHeight) {
          height = constraints.maxHeight;
        }
      } else if (constraints.maxHeight.isFinite) {
        height = constraints.maxHeight;
        width = height * ratio;
      } else {
        width = 0;
        height = 0;
      }
      return SizedBox(width: width, height: height, child: child);
    },
  );
}

class VideoPlayer extends StatefulWidget {
  final PlatformFile file;
  final Attachment attachment;
  final bool isFromMe;

  /// Cover-expand into a parent-fixed frame (collection cards).
  final bool fill;

  const VideoPlayer({
    super.key,
    required this.file,
    required this.attachment,
    required this.controller,
    required this.isFromMe,
    this.fill = false,
  });

  final ConversationViewController? controller;

  @override
  State<StatefulWidget> createState() => _VideoPlayerState();
}

class PlayPauseButton extends StatelessWidget {
  PlayPauseButton({
    super.key,
    required this.showPlayPauseOverlay,
    required this.controller,
    this.customOnTap,
    this.hover,
    this.isPlayingOverride,
    this.onPauseOverride,
  });

  final RxBool showPlayPauseOverlay;
  final VideoController? controller;
  final Function? customOnTap;
  final RxBool? hover;
  final RxBool? isPlayingOverride;
  final Future<void> Function()? onPauseOverride;
  late final RxBool _hover = hover ?? false.obs;

  bool get _isPlaying => isPlayingOverride?.value ?? controller?.player.state.playing ?? false;

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => MouseRegion(
        onEnter: (event) => _hover.value = true,
        onExit: (event) => _hover.value = false,
        child: AbsorbPointer(
          absorbing: !showPlayPauseOverlay.value && !_hover.value,
          child: AnimatedOpacity(
            opacity: _hover.value
                ? 1
                : showPlayPauseOverlay.value && ReplyScope.maybeOf(context) == null
                ? 0.5
                : 0,
            duration: const Duration(milliseconds: 100),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () async {
                  if (_isPlaying) {
                    if (onPauseOverride != null) {
                      await onPauseOverride!.call();
                    } else {
                      await controller!.player.pause();
                    }

                    Future.delayed(const Duration(milliseconds: 500), () {
                      showPlayPauseOverlay.value = true;
                    });
                  } else {
                    if (customOnTap != null) {
                      customOnTap?.call();
                    } else {
                      await controller?.player.play();
                      Future.delayed(const Duration(milliseconds: 500), () {
                        showPlayPauseOverlay.value = false;
                      });
                    }
                  }
                },
                child: Container(
                  height: 75,
                  width: 75,
                  decoration: BoxDecoration(
                    color: context.theme.colorScheme.surface.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(40),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: SettingsSvc.settings.skin.value == Skins.iOS && !_isPlaying ? 17 : 10,
                      top: SettingsSvc.settings.skin.value == Skins.iOS ? 13 : 10,
                      right: 10,
                      bottom: 10,
                    ),
                    child: Obx(
                      () => _isPlaying
                          ? Icon(
                              SettingsSvc.settings.skin.value == Skins.iOS ? CupertinoIcons.pause : Icons.pause,
                              color: context.iconColor,
                              size: 45,
                            )
                          : Icon(
                              SettingsSvc.settings.skin.value == Skins.iOS ? CupertinoIcons.play : Icons.play_arrow,
                              color: context.iconColor,
                              size: 45,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MuteButton extends StatelessWidget {
  const MuteButton({
    super.key,
    required this.showPlayPauseOverlay,
    required this.muted,
    required this.controller,
    required this.isFromMe,
    this.onMuteToggled,
  });

  final RxBool showPlayPauseOverlay;
  final RxBool muted;
  final VideoController? controller;
  final bool isFromMe;
  final Future<void> Function(bool muted)? onMuteToggled;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      bottom: 8,
      right: (isFromMe) ? 15 : 8,
      child: Obx(() {
        return AnimatedOpacity(
          opacity: showPlayPauseOverlay.value && ReplyScope.maybeOf(context) == null ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: AbsorbPointer(
            absorbing: !showPlayPauseOverlay.value,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () async {
                  muted.value = !muted.value;
                  if (onMuteToggled != null) {
                    await onMuteToggled!.call(muted.value);
                  } else {
                    await controller?.player.setVolume(muted.value ? 0.0 : 100.0);
                  }
                },
                child: Container(
                  height: 30,
                  width: 30,
                  decoration: BoxDecoration(
                    color: context.theme.colorScheme.surface.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(40),
                  ),
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    muted.value
                        ? SettingsSvc.settings.skin.value == Skins.iOS
                              ? CupertinoIcons.volume_mute
                              : Icons.volume_mute
                        : SettingsSvc.settings.skin.value == Skins.iOS
                        ? CupertinoIcons.volume_up
                        : Icons.volume_up,
                    color: Colors.white,
                    size: 15,
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _VideoPlayerState extends State<VideoPlayer> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  Attachment get attachment => widget.attachment;

  PlatformFile get file => widget.file;

  bool get isFromMe => widget.isFromMe;

  ConversationViewController? get cvController => widget.controller;

  bool hasListener = false;
  VideoController? videoController;
  MediaPlayerAdapter? _webPlayerAdapter;
  StreamSubscription<bool>? _webPlayingSub;
  String? _webObjectUrl;
  final RxBool _webIsPlaying = false.obs;
  bool _disposed = false;

  final RxBool showPlayPauseOverlay = true.obs;
  final RxBool muted = SettingsSvc.settings.startVideosMuted.value.obs;
  final RxDouble aspectRatio = 1.0.obs;
  final RxBool firstFrameReady = false.obs;
  StreamSubscription? _evictionSubscription;
  // Path to the generated thumbnail file on disk -- deliberately never held as decoded bytes in
  // memory; always rendered via Image.file.
  String? thumbnailPath;
  bool thumbnailFailed = false;

  /// Expand into a parent-fixed gallery frame, or size to aspect ratio for bubble videos.
  Widget _sizeMedia(Widget child) {
    if (widget.fill) return SizedBox.expand(child: child);
    return Obx(() => _boundedAspectRatio(ratio: aspectRatio.value, child: child));
  }

  @override
  void initState() {
    super.initState();

    // Seed layout from the DB dimensions so the box doesn't resize once the video decodes
    aspectRatio.value = attachment.aspectRatio;

    // The cache service may dispose our controller out from under us while the app is
    // backgrounded; drop back to the thumbnail rather than drive a dead player.
    _evictionSubscription = EventDispatcherSvc.stream.listen((event) {
      if (event.type != kVideoPlayersEvictedEvent) return;
      if (cvController != null && event.data != cvController!.chat.guid) return;
      _onControllerEvicted();
    });

    // Check for cached controller first
    VideoController? cachedController = cvController?.videoPlayers[attachment.guid];

    if (cachedController != null) {
      // Reuse existing controller
      videoController = cachedController;
      if (cachedController.rect.value != null && aspectRatio.value != cachedController.aspectRatio) {
        aspectRatio.value = cachedController.aspectRatio;
      }
      // firstFrameReady is set inside createListener via waitUntilFirstFrameRendered --
      // for an already-rendered cached controller that future is already complete, so
      // it resolves on the next microtask rather than staying false.
      createListener(cachedController);
    } else if (Capabilities.prefersDesktopInteractions) {
      // Desktop/web: eager init (no thumbnail support there)
      initializeController();
    }
    // Mobile with no cached controller: stay lazy, the thumbnail renders until the user taps play

    if (!Capabilities.prefersDesktopInteractions) {
      if (file.path != null) {
        thumbnailPath = AttachmentsSvc.getCachedVideoThumbnailSync(file.path!);
      }
      if (thumbnailPath == null) {
        getThumbnail();
      } else {
        _seedAspectRatioFromThumbnail();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _evictionSubscription?.cancel();
    _webPlayingSub?.cancel();
    _webPlayerAdapter?.dispose();
    if (_webObjectUrl != null) {
      revokeBlobUrl(_webObjectUrl!);
      _webObjectUrl = null;
    }
    super.dispose();
  }

  /// Our cached controller was disposed by the cache service. Forget it and return to
  /// the lazy thumbnail state; the next tap builds a fresh player from disk. Desktop has
  /// no thumbnail path, so it rebuilds eagerly, as it does on first mount.
  void _onControllerEvicted() {
    if (videoController == null) return;
    videoController = null;
    hasListener = false;
    firstFrameReady.value = false;
    showPlayPauseOverlay.value = true;
    if (!mounted) return;
    setState(() {});
    if (Capabilities.prefersDesktopInteractions) initializeController();
  }

  Future<void> _playInline() async {
    await initializeController();
    if (!Capabilities.hasNativeMediaKit) {
      await _webPlayerAdapter?.setVolume(muted.value ? 0.0 : 1.0);
      await _webPlayerAdapter?.play();
      showPlayPauseOverlay.value = false;
      return;
    }
    await videoController?.player.setVolume(muted.value ? 0.0 : 100.0);
    await videoController?.player.play();
    showPlayPauseOverlay.value = false;
  }

  /// The thumbnail is generated from the video with orientation applied, so its dimensions are
  /// the ground truth for the box size, DB dimensions can be missing or ignore rotation, and a
  /// mismatch there causes a visible resize when playback starts.
  void _seedAspectRatioFromThumbnail() {
    final path = thumbnailPath;
    if (path == null || thumbnailFailed) return;
    if (firstFrameReady.value) return; // the decoded video's rect is authoritative
    try {
      final size = isg.ImageSizeGetter.getSizeResult(FileInput(File(path))).size;
      final width = size.needRotate ? size.height : size.width;
      final height = size.needRotate ? size.width : size.height;
      if (width > 0 && height > 0) {
        final ratio = width / height;
        if (aspectRatio.value != ratio) aspectRatio.value = ratio;
      }
    } catch (_) {}
  }

  String? _resolveWebSourceUrl() {
    final source = MediaStoreSvc.resolveAttachmentSource(attachment);
    if (source is RemoteStreamAttachmentSource) {
      return source.url.toString();
    }
    final bytes = source is MemoryBytesAttachmentSource ? source.bytes : widget.file.bytes;
    if (bytes != null) {
      if (_webObjectUrl != null) {
        revokeBlobUrl(_webObjectUrl!);
      }
      _webObjectUrl = createBlobUrl(bytes, attachment.mimeType ?? mime(widget.file.name) ?? 'video/mp4');
      return _webObjectUrl;
    }
    return widget.file.path;
  }

  Future<void> initializeController() async {
    if (!Capabilities.hasNativeMediaKit) {
      if (_webPlayerAdapter != null) return;
      final url = _resolveWebSourceUrl();
      if (url == null || url.isEmpty) return;

      final adapter = createMediaPlayerAdapter();
      _webPlayerAdapter = adapter;
      try {
        await adapter.initialize(source: url, isNetwork: true, autoPlay: false, looping: false, muted: muted.value);
      } catch (e, s) {
        Logger.warn('Failed to initialize web video player', error: e, trace: s, tag: 'VideoPlayer');
        if (identical(_webPlayerAdapter, adapter)) {
          _webPlayerAdapter = null;
        }
        await adapter.dispose();
        return;
      }
      if (_disposed) {
        if (identical(_webPlayerAdapter, adapter)) {
          _webPlayerAdapter = null;
        }
        await adapter.dispose();
        return;
      }

      if (adapter.aspectRatio > 0 && aspectRatio.value != adapter.aspectRatio) {
        aspectRatio.value = adapter.aspectRatio;
      }
      _webIsPlaying.value = adapter.isPlaying;
      _webPlayingSub = adapter.playingStream.listen((playing) {
        if (_disposed) return;
        _webIsPlaying.value = playing;
        if (!playing) {
          showPlayPauseOverlay.value = true;
        }
      });
      firstFrameReady.value = true;
      if (mounted) setState(() {});
      return;
    }

    // Don't initialize if we already have a controller
    if (videoController != null) return;

    late final Media media;
    if (widget.file.path == null) {
      final bytes = widget.file.bytes;
      final url = bytes != null
          ? createBlobUrl(bytes, attachment.mimeType ?? mime(widget.file.name) ?? 'video/mp4')
          : '';
      media = Media(url);
    } else {
      media = Media(widget.file.path!);
    }

    final player = Player();
    videoController = VideoController(player);
    await videoController!.player.setPlaylistMode(PlaylistMode.none);
    await videoController!.player.open(media, play: false);
    await _configureAndroidVideoColorPipeline(videoController!.player);
    await videoController!.player.setVolume(muted.value ? 0 : 100);
    createListener(videoController!);

    // Cache the controller for reuse
    if (cvController != null) {
      cvController!.videoPlayers[attachment.guid!] = videoController!;
    }

    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _configureAndroidVideoColorPipeline(Player player) async {
    if (!Capabilities.isAndroid) return;
    final platform = player.platform;
    if (platform is! NativePlayer) return;

    try {
      // Force conservative HDR->SDR conversion for iPhone HDR clips, which can
      // otherwise appear over-bright on some Android GPU + mpv combinations.
      await platform.setProperty('target-colorspace-hint', 'yes');
      await platform.setProperty('target-prim', 'bt.709');
      await platform.setProperty('target-trc', 'srgb');
      await platform.setProperty('tone-mapping', 'hable');
      await platform.setProperty('target-peak', '203');
      await platform.setProperty('hdr-compute-peak', 'no');
    } catch (e, s) {
      Logger.error('VideoPlayer: Failed to apply Android video color pipeline!', error: e, trace: s);
    }
  }

  void createListener(VideoController controller) {
    if (hasListener) return;

    controller.rect.addListener(() {
      // A null rect reports a 1.0 aspect ratio; don't clobber the DB-seeded value with it
      if (controller.rect.value == null) return;
      final ratio = controller.aspectRatio;
      if (aspectRatio.value != ratio) aspectRatio.value = ratio;
    });

    // `waitUntilFirstFrameRendered` sounds like the right signal, but on Android (and
    // desktop) media_kit_video actually completes it from the same native video-geometry
    // ("first frame rendered" / `VideoOutput.Resize`) event that also updates `rect` -- it
    // fires once the decoder reports frame dimensions, not once the platform surface has
    // actually presented a frame. That gap is small but visible as a black flash once the
    // thumbnail fades. There's no more precise "pixel actually on screen" signal exposed by
    // the package, so add a short grace delay before trusting it.
    controller.waitUntilFirstFrameRendered.then((_) async {
      if (Capabilities.hasNativeMediaKit) await Future.delayed(const Duration(milliseconds: 400));
      if (mounted && !firstFrameReady.value) firstFrameReady.value = true;
    });

    controller.player.stream.completed.listen((completed) async {
      // If the status is ended, restart
      if (completed) {
        await controller.player.pause();
        await controller.player.seek(Duration.zero);
        await controller.player.pause();
        showPlayPauseOverlay.value = true;
        showPlayPauseOverlay.refresh();
      }
    });
    hasListener = true;
  }

  /// Renders the current [thumbnail] bytes, or a plain themed background when
  /// thumbnail generation failed — the corresponding [MediaCornerBadge]
  /// communicates the "no preview" state instead of drawing a fallback image.
  Widget _buildThumbnailImage(
    BuildContext context, {
    required BoxFit fit,
    FilterQuality filterQuality = FilterQuality.low,
    Widget Function(BuildContext, Widget, int?, bool)? frameBuilder,
  }) {
    if (thumbnailFailed) {
      return Container(color: context.theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3));
    }

    return Image.file(
      File(thumbnailPath!),
      fit: fit,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      frameBuilder: frameBuilder,
    );
  }

  void getThumbnail() async {
    if (Capabilities.prefersDesktopInteractions) return;

    try {
      // Always retry on mount now; the in-memory `thumbnailFailed`
      // flag still prevents retrying repeatedly within the same widget lifetime.
      thumbnailPath = await AttachmentsSvc.getVideoThumbnail(file.path!);
      _seedAspectRatioFromThumbnail();
      if (mounted) setState(() {});
    } catch (ex, s) {
      Logger.error('VideoPlayer: Failed to generate thumbnail for ${file.name}', error: ex, trace: s);
      thumbnailFailed = true;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final currentChat = widget.controller?.chat ?? ChatStateScope.maybeChatOf(context);
    // Inside a collection card, fullscreen pages through the collection and offers its gallery.
    final collection = MediaCollectionScope.maybeOf(context);
    if (!Capabilities.hasNativeMediaKit && _webPlayerAdapter != null && _webPlayerAdapter!.isInitialized) {
      return MouseRegion(
        onEnter: (event) => showPlayPauseOverlay.value = true,
        onExit: (event) => showPlayPauseOverlay.value = !_webIsPlaying.value,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            if (attachment.id == null) return;
            await NavigationSvc.push(
              context,
              ConversationFullscreenHolder(
                currentChat: currentChat,
                attachment: attachment,
                showInteractions: true,
                mute: muted,
                galleryAttachments: collection?.media,
                onOpenCollectionGallery: collection?.openGallery,
              ),
            );
            showPlayPauseOverlay.value = !_webIsPlaying.value;
          },
          onDoubleTap: () {},
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              _sizeMedia(_webPlayerAdapter!.buildVideoWidget(fit: BoxFit.cover)),
              PlayPauseButton(
                showPlayPauseOverlay: showPlayPauseOverlay,
                controller: null,
                isPlayingOverride: _webIsPlaying,
                customOnTap: _playInline,
                onPauseOverride: () async => await _webPlayerAdapter?.pause(),
              ),
              MuteButton(
                showPlayPauseOverlay: showPlayPauseOverlay,
                muted: muted,
                controller: null,
                isFromMe: widget.isFromMe,
                onMuteToggled: (isMuted) async => await _webPlayerAdapter?.setVolume(isMuted ? 0.0 : 1.0),
              ),
              if (Capabilities.prefersDesktopInteractions)
                FullscreenButton(attachment: attachment, isFromMe: widget.isFromMe, muted: muted),
            ],
          ),
        ),
      );
    }
    if (videoController != null) {
      return MouseRegion(
        onEnter: (event) => showPlayPauseOverlay.value = true,
        onExit: (event) => showPlayPauseOverlay.value = !videoController!.player.state.playing,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: !Capabilities.prefersDesktopInteractions
              ? () async {
                  if (attachment.id == null) return;
                  if (videoController!.player.state.playing) {
                    await videoController!.player.pause();
                    showPlayPauseOverlay.value = true;
                  } else {
                    if (attachment.id == null) return;
                    await NavigationSvc.push(
                      context,
                      ConversationFullscreenHolder(
                        currentChat: currentChat,
                        attachment: attachment,
                        showInteractions: true,
                        videoController: videoController,
                        mute: muted,
                        galleryAttachments: collection?.media,
                        onOpenCollectionGallery: collection?.openGallery,
                      ),
                    );
                    // Sync overlay state with actual playing state when returning from fullscreen
                    showPlayPauseOverlay.value = !videoController!.player.state.playing;
                  }
                }
              : () async {
                  if (attachment.id == null) return;
                  await NavigationSvc.push(
                    context,
                    ConversationFullscreenHolder(
                      currentChat: currentChat,
                      attachment: attachment,
                      showInteractions: true,
                      mute: muted,
                      videoController: videoController,
                      galleryAttachments: collection?.media,
                      onOpenCollectionGallery: collection?.openGallery,
                    ),
                  );
                  // Sync overlay state with actual playing state when returning from fullscreen
                  showPlayPauseOverlay.value = !videoController!.player.state.playing;
                },
          onDoubleTap: () {
            // Stub to prevent doubleTap events on parent from happening
          },
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              _sizeMedia(
                Stack(
                  fit: StackFit.expand,
                  children: [
                    Video(controller: videoController!, controls: null, fit: BoxFit.cover),
                    // Keep the thumbnail painted over the black surface until the first frame decodes
                    if (!Capabilities.prefersDesktopInteractions && thumbnailPath != null)
                      Obx(
                        () => IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: firstFrameReady.value ? 0 : 1,
                            duration: const Duration(milliseconds: 150),
                            child: _buildThumbnailImage(context, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              PlayPauseButton(showPlayPauseOverlay: showPlayPauseOverlay, controller: videoController),
              MuteButton(
                showPlayPauseOverlay: showPlayPauseOverlay,
                muted: muted,
                controller: videoController,
                isFromMe: widget.isFromMe,
              ),
              if (Capabilities.prefersDesktopInteractions)
                FullscreenButton(
                  attachment: attachment,
                  isFromMe: widget.isFromMe,
                  muted: muted,
                  videoController: videoController,
                ),
              if (!Capabilities.prefersDesktopInteractions && thumbnailFailed)
                Obx(
                  () => firstFrameReady.value
                      ? const SizedBox.shrink()
                      : MediaCornerBadge(label: "Preview Unavailable", alignLeft: widget.isFromMe),
                ),
            ],
          ),
        ),
      );
    }
    final RxBool hover = false.obs;
    return Obx(
      () => InkWell(
        hoverColor: hover.value ? Colors.transparent : null,
        focusColor: hover.value ? Colors.transparent : null,
        onTap: () async {
          if (attachment.id == null) return;
          await NavigationSvc.push(
            context,
            ConversationFullscreenHolder(
              currentChat: currentChat,
              attachment: attachment,
              showInteractions: true,
              mute: muted,
              videoController: videoController,
              galleryAttachments: collection?.media,
              onOpenCollectionGallery: collection?.openGallery,
            ),
          );
        },
        // All mobile states (placeholder → thumbnail → playing) share the same
        // Obx(AspectRatio(aspectRatio.value)) geometry so state changes never resize the box
        child: thumbnailPath == null && !thumbnailFailed && !Capabilities.prefersDesktopInteractions
            ? _sizeMedia(
                Center(
                  child: PlayPauseButton(
                    showPlayPauseOverlay: showPlayPauseOverlay,
                    controller: videoController,
                    customOnTap: _playInline,
                  ),
                ),
              )
            : thumbnailPath == null && !thumbnailFailed
            ? Padding(
                padding: const EdgeInsets.all(15.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    PlayPauseButton(
                      showPlayPauseOverlay: showPlayPauseOverlay,
                      controller: videoController,
                      hover: hover,
                      customOnTap: _playInline,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            file.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.theme.textTheme.bodyMedium!.apply(fontWeightDelta: 2),
                          ),
                          const SizedBox(height: 2.5),
                          Text(
                            "${(mime(file.name)?.split("/").lastOrNull ?? mime(file.name) ?? "file").toUpperCase()} • ${file.size.toDouble().getFriendlySize()}",
                            style: context.theme.textTheme.labelMedium!.copyWith(
                              fontWeight: FontWeight.normal,
                              color: context.theme.colorScheme.outline,
                            ),
                            overflow: TextOverflow.clip,
                            maxLines: 1,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : _sizeMedia(
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: _buildThumbnailImage(
                        context,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                        frameBuilder: (context, child, frame, wasSyncLoaded) => wasSyncLoaded
                            ? child
                            : AnimatedOpacity(
                                opacity: frame == null ? 0 : 1,
                                duration: const Duration(milliseconds: 150),
                                child: child,
                              ),
                      ),
                    ),
                    if (thumbnailFailed) MediaCornerBadge(label: "Preview Unavailable", alignLeft: isFromMe),
                    PlayPauseButton(
                      showPlayPauseOverlay: showPlayPauseOverlay,
                      controller: videoController,
                      customOnTap: _playInline,
                    ),
                    MuteButton(
                      showPlayPauseOverlay: showPlayPauseOverlay,
                      muted: muted,
                      controller: videoController,
                      isFromMe: isFromMe,
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class FullscreenButton extends StatelessWidget {
  const FullscreenButton({
    super.key,
    required this.attachment,
    required this.isFromMe,
    this.videoController,
    this.muted,
  });

  final Attachment attachment;
  final bool isFromMe;
  final VideoController? videoController;
  final RxBool? muted;

  @override
  Widget build(BuildContext context) {
    final currentChat = ChatStateScope.maybeChatOf(context);
    final collection = MediaCollectionScope.maybeOf(context);
    return Positioned(
      bottom: 8,
      left: (!isFromMe) ? 15 : 8,
      child: Obx(
        () => Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: () async {
              if (attachment.id == null) return;
              await NavigationSvc.push(
                context,
                ConversationFullscreenHolder(
                  currentChat: currentChat,
                  attachment: attachment,
                  showInteractions: true,
                  videoController: videoController,
                  mute: muted,
                  galleryAttachments: collection?.media,
                  onOpenCollectionGallery: collection?.openGallery,
                ),
              );
            },
            child: Container(
              height: 30,
              width: 30,
              decoration: BoxDecoration(
                color: context.theme.colorScheme.surface.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(40),
              ),
              padding: const EdgeInsets.all(5),
              child: Icon(
                SettingsSvc.settings.skin.value == Skins.iOS ? CupertinoIcons.fullscreen : Icons.fullscreen,
                color: Colors.white,
                size: 15,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
