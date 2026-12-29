import 'dart:async';

import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/scheduler.dart';
import 'package:bluebubbles/app/layouts/fullscreen_media/dialogs/metadata_dialog.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/platform/web_browser_helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';

// (needed for custom back button)
//ignore: implementation_imports
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video_controls/media_kit_video_controls.dart' as media_kit_video_controls;

class FullscreenVideo extends StatefulWidget {
  const FullscreenVideo({
    super.key,
    required this.file,
    required this.attachment,
    required this.showInteractions,
    this.videoController,
    this.mute,
    this.onOverlayToggle,
    this.onOpenCollectionGallery,
  });

  final PlatformFile file;
  final Attachment attachment;
  final bool showInteractions;

  final VideoController? videoController;
  final RxBool? mute;
  final Function(bool)? onOverlayToggle;
  final VoidCallback? onOpenCollectionGallery;

  @override
  State<StatefulWidget> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<FullscreenVideo> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  Timer? hideOverlayTimer;

  late VideoController videoController;
  MediaPlayerAdapter? _webPlayerAdapter;
  StreamSubscription<bool>? _webPlayingSub;
  String? _webObjectUrl;
  final RxBool _webIsPlaying = false.obs;

  bool hasListener = false;
  bool hasDisposed = false;
  Offset? _pointerDownPosition;
  final RxBool muted = SettingsSvc.settings.startVideosMutedFullscreen.value.obs;
  final RxBool showPlayPauseOverlay = true.obs;
  final RxDouble aspectRatio = 1.0.obs;
  final RxBool _hover = false.obs;

  bool get _isCurrentlyPlaying =>
      Capabilities.hasNativeMediaKit ? videoController.player.state.playing : _webIsPlaying.value;

  @override
  void initState() {
    super.initState();

    if (widget.mute != null) {
      muted.value = widget.mute!.value;
    }

    _setFullscreen(true);
    initControllers();
  }

  void _setFullscreen(bool fullscreen) {
    if (fullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  String? _resolveWebSourceUrl(PlatformFile file) {
    final source = MediaStoreSvc.resolveAttachmentSource(widget.attachment);
    if (source is RemoteStreamAttachmentSource) {
      return source.url.toString();
    }
    final bytes = source is MemoryBytesAttachmentSource ? source.bytes : file.bytes;
    if (bytes != null) {
      if (_webObjectUrl != null) {
        revokeBlobUrl(_webObjectUrl!);
      }
      _webObjectUrl = createBlobUrl(bytes, widget.attachment.mimeType ?? 'video/mp4');
      return _webObjectUrl;
    }
    return file.path;
  }

  Future<void> _initWebAdapter(PlatformFile file) async {
    final url = _resolveWebSourceUrl(file);
    if (url == null || url.isEmpty) return;

    await _webPlayingSub?.cancel();
    _webPlayingSub = null;
    await _webPlayerAdapter?.dispose();

    final adapter = createMediaPlayerAdapter();
    _webPlayerAdapter = adapter;
    try {
      await adapter.initialize(source: url, isNetwork: true, autoPlay: false, looping: false, muted: muted.value);
    } catch (e, s) {
      Logger.warn('Failed to initialize fullscreen web video player', error: e, trace: s, tag: 'FullscreenVideo');
      if (identical(_webPlayerAdapter, adapter)) {
        _webPlayerAdapter = null;
      }
      await adapter.dispose();
      return;
    }
    if (hasDisposed) {
      if (identical(_webPlayerAdapter, adapter)) {
        _webPlayerAdapter = null;
      }
      await adapter.dispose();
      return;
    }

    aspectRatio.value = adapter.aspectRatio;
    _webIsPlaying.value = adapter.isPlaying;
    _webPlayingSub = adapter.playingStream.listen((playing) {
      if (hasDisposed) return;
      _webIsPlaying.value = playing;
    });
    showPlayPauseOverlay.value = true;
    if (mounted) setState(() {});
  }

  void initControllers() async {
    if (!Capabilities.hasNativeMediaKit) {
      await _initWebAdapter(widget.file);
      return;
    }

    if (widget.videoController != null) {
      // Reuse existing controller from in-chat player
      videoController = widget.videoController!;
      // Sync mute state
      await videoController.player.setVolume(muted.value ? 0 : 100);
    } else {
      // Create new controller
      final player = Player();
      videoController = VideoController(player);

      late final Media media;
      if (widget.file.path == null) {
        final bytes = widget.file.bytes;
        final url = bytes != null ? createBlobUrl(bytes, widget.attachment.mimeType ?? 'video/mp4') : '';
        media = Media(url);
      } else {
        media = Media(widget.file.path!);
      }

      await videoController.player.setPlaylistMode(PlaylistMode.none);
      await videoController.player.open(media, play: false);
      await _configureAndroidVideoColorPipeline(videoController.player);
      await videoController.player.setVolume(muted.value ? 0 : 100);
    }

    createListener(videoController);

    if (!Capabilities.prefersDesktopInteractions) {
      // Start with all overlays hidden
      showPlayPauseOverlay.value = false;
      widget.onOverlayToggle?.call(false);
      // Auto-play after a short delay so the viewer is fully visible first
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!hasDisposed) videoController.player.play();
      });
    } else {
      showPlayPauseOverlay.value = true;
    }

    setState(() {});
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
      Logger.error('FullscreenVideo: Failed to apply Android video color pipeline!', error: e, trace: s);
    }
  }

  void createListener(VideoController controller) {
    if (hasListener) return;

    controller.rect.addListener(() {
      aspectRatio.value = controller.aspectRatio;
    });

    controller.player.stream.completed.listen((completed) async {
      // If the status is ended, restart
      if (completed && !hasDisposed) {
        await controller.player.pause();
        await controller.player.seek(Duration.zero);
        await controller.player.pause();
        _cancelHideTimer();
        showPlayPauseOverlay.value = true;
        showPlayPauseOverlay.refresh();
        widget.onOverlayToggle?.call(true);
      }
    });

    controller.player.stream.playing.listen((playing) {
      if (hasDisposed || Capabilities.prefersDesktopInteractions) return;
      if (playing) {
        // Only start the hide timer if the overlays are currently visible
        if (showPlayPauseOverlay.value) {
          _startHideTimer();
        }
      } else {
        // Video paused — always show all overlays
        _cancelHideTimer();
        showPlayPauseOverlay.value = true;
        widget.onOverlayToggle?.call(true);
      }
    });

    hasListener = true;
  }

  void _cancelHideTimer() {
    hideOverlayTimer?.cancel();
    hideOverlayTimer = null;
  }

  void _startHideTimer() {
    _cancelHideTimer();
    hideOverlayTimer = Timer(const Duration(seconds: 3), () {
      if (!hasDisposed) {
        showPlayPauseOverlay.value = false;
        widget.onOverlayToggle?.call(false);
      }
    });
  }

  void _handleTap() {
    // Tap-to-toggle works regardless of `showInteractions` — that flag only gates
    // which action buttons are relevant (download/reply/etc. don't apply to an
    // unsent composer preview), not whether the overlay can be shown/hidden.
    if (Capabilities.prefersDesktopInteractions) return;
    final newVal = !showPlayPauseOverlay.value;
    showPlayPauseOverlay.value = newVal;
    widget.onOverlayToggle?.call(newVal);
    if (newVal && videoController.player.state.playing) {
      _startHideTimer();
    } else {
      _cancelHideTimer();
    }
  }

  @override
  void dispose() {
    hasDisposed = true;
    _cancelHideTimer();
    _setFullscreen(false);

    // Sync mute state back to parent — deferred to avoid mutating an Rx value
    // while the widget tree is locked (causes markNeedsBuild error in Obx).
    if (widget.mute != null) {
      final muteValue = muted.value;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        widget.mute!.value = muteValue;
      });
    }

    // Only dispose the player if one was not passed in (via a controller)
    if (!Capabilities.hasNativeMediaKit) {
      _webPlayingSub?.cancel();
      _webPlayerAdapter?.dispose();
      if (_webObjectUrl != null) {
        revokeBlobUrl(_webObjectUrl!);
        _webObjectUrl = null;
      }
    } else if (widget.videoController == null) {
      videoController.player.dispose();
    }

    super.dispose();
  }

  void refreshAttachment() {
    AttachmentsSvc.redownloadAttachment(
      widget.attachment,
      onComplete: (file) async {
        if (hasDisposed) return;
        if (!Capabilities.hasNativeMediaKit) {
          await _initWebAdapter(file);
          return;
        }
        hasListener = false;
        late final Media media;
        if (file.path == null) {
          final bytes = file.bytes;
          final url = bytes != null ? createBlobUrl(bytes, widget.attachment.mimeType ?? 'video/mp4') : '';
          media = Media(url);
        } else {
          media = Media(file.path!);
        }
        await videoController.player.open(media, play: false);
        await videoController.player.setVolume(muted.value ? 0 : 100);
        createListener(videoController);
        showPlayPauseOverlay.value = !videoController.player.state.playing;
      },
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Container(
      color: Colors.black,
      child: Obx(
        () => MouseRegion(
          onEnter: (event) => showPlayPauseOverlay.value = true,
          onExit: (event) => showPlayPauseOverlay.value = !_isCurrentlyPlaying,
          child: Theme(
            data: context.theme.copyWith(
              platform: iOS ? TargetPlatform.iOS : TargetPlatform.android,
              dialogTheme: context.theme.dialogTheme.copyWith(
                backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
              ),
              iconTheme: context.theme.iconTheme.copyWith(color: context.theme.textTheme.bodyMedium?.color),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                if (!Capabilities.hasNativeMediaKit)
                  _webPlayerAdapter?.buildVideoWidget(fit: BoxFit.contain) ?? const SizedBox.shrink()
                else
                  Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (event) {
                      _pointerDownPosition = event.position;
                    },
                    onPointerUp: (event) {
                      if (_pointerDownPosition != null) {
                        final distance = (_pointerDownPosition! - event.position).distance;
                        if (distance < 20) _handleTap();
                        _pointerDownPosition = null;
                      }
                    },
                    // Disable horizontal-drag-to-seek — its recognizer is always attached
                    // regardless of this flag (only the callback itself is gated), so it still
                    // wins the gesture arena over the fullscreen gallery's own swipe handling.
                    // Setting seekGesture false at least stops it from also seeking the video
                    // as a side effect of a swipe-to-next-attachment gesture.
                    child: media_kit_video_controls.MaterialVideoControlsTheme(
                      normal: media_kit_video_controls.kDefaultMaterialVideoControlsThemeData.copyWith(
                        seekGesture: false,
                      ),
                      fullscreen: media_kit_video_controls.kDefaultMaterialVideoControlsThemeData.copyWith(
                        seekGesture: false,
                      ),
                      child: Video(
                        controller: videoController,
                        controls: (state) => Padding(
                          padding: EdgeInsets.all(!Capabilities.prefersDesktopInteractions ? 0 : 20).copyWith(
                            bottom: !Capabilities.prefersDesktopInteractions
                                ? (iOS && widget.showInteractions ? 100 : 10)
                                : 0,
                          ),
                          child: Capabilities.isDesktopOs
                              ? media_kit_video_controls.MaterialDesktopVideoControls(state)
                              : media_kit_video_controls.MaterialVideoControls(state),
                        ),
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                if (Capabilities.prefersDesktopInteractions)
                  Obx(() {
                    return MouseRegion(
                      onEnter: (event) => _hover.value = true,
                      onExit: (event) => _hover.value = false,
                      child: AbsorbPointer(
                        absorbing: !showPlayPauseOverlay.value && !_hover.value,
                        child: AnimatedOpacity(
                          opacity: _hover.value
                              ? 1
                              : showPlayPauseOverlay.value
                              ? 0.5
                              : 0,
                          duration: const Duration(milliseconds: 100),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(40),
                              onTap: () async {
                                if (!Capabilities.hasNativeMediaKit) {
                                  if (_webIsPlaying.value) {
                                    await _webPlayerAdapter?.pause();
                                    showPlayPauseOverlay.value = true;
                                  } else {
                                    await _webPlayerAdapter?.play();
                                    showPlayPauseOverlay.value = false;
                                  }
                                } else if (videoController.player.state.playing) {
                                  await videoController.player.pause();
                                  showPlayPauseOverlay.value = true;
                                } else {
                                  await videoController.player.play();
                                  showPlayPauseOverlay.value = false;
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
                                    left: SettingsSvc.settings.skin.value == Skins.iOS && !_isCurrentlyPlaying
                                        ? 17
                                        : 10,
                                    top: SettingsSvc.settings.skin.value == Skins.iOS ? 13 : 10,
                                    right: 10,
                                    bottom: 10,
                                  ),
                                  child: Obx(
                                    () => _isCurrentlyPlaying
                                        ? Icon(
                                            SettingsSvc.settings.skin.value == Skins.iOS
                                                ? CupertinoIcons.pause
                                                : Icons.pause,
                                            color: context.iconColor,
                                            size: 45,
                                          )
                                        : Icon(
                                            SettingsSvc.settings.skin.value == Skins.iOS
                                                ? CupertinoIcons.play
                                                : Icons.play_arrow,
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
                    );
                  }),
                // Top close bar (mirrors FullscreenImage's `!iOS` top bar) — gives
                // Android/desktop/web a visible, always-reachable way to dismiss the
                // viewer instead of relying solely on the system back button/gesture.
                // On the iOS skin, closing is handled by whichever holder wraps this
                // widget (ConversationFullscreenHolder's "Done" app bar, or
                // SingleAttachmentFullscreenViewer's own), driven by `onOverlayToggle`.
                if (!iOS)
                  Obx(() {
                    final visible = showPlayPauseOverlay.value || _hover.value;
                    return MouseRegion(
                      onEnter: (event) => _hover.value = true,
                      onExit: (event) => _hover.value = false,
                      child: AbsorbPointer(
                        absorbing: !visible,
                        child: AnimatedOpacity(
                          opacity: visible ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 125),
                          child: Container(
                            height: AppLayout.usesDesktopUi(context) ? 80 : 100.0,
                            width: NavigationSvc.width(context),
                            color: context.theme.colorScheme.shadow.withValues(alpha: samsung ? 1 : 0.65),
                            child: SafeArea(
                              left: false,
                              right: false,
                              bottom: false,
                              child: SizedBox(
                                height: AppLayout.usesDesktopUi(context) ? 80 : 50,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(left: 5),
                                      child: CupertinoButton(
                                        padding: const EdgeInsets.symmetric(horizontal: 5),
                                        onPressed: () => Navigator.of(context).pop(),
                                        child: const Icon(Icons.close, color: Colors.white),
                                      ),
                                    ),
                                    if (widget.showInteractions && widget.onOpenCollectionGallery != null)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 5),
                                        child: CupertinoButton(
                                          padding: const EdgeInsets.symmetric(horizontal: 5),
                                          onPressed: widget.onOpenCollectionGallery,
                                          child: Icon(
                                            iOS ? CupertinoIcons.square_grid_2x2 : Icons.grid_view_outlined,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                // Bottom action bar for iOS
                if (iOS && widget.showInteractions)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      opacity: showPlayPauseOverlay.value ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: SafeArea(
                        top: false,
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: samsung
                                ? Colors.black
                                : context.theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.9),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                icon: Icon(
                                  CupertinoIcons.cloud_download,
                                  color: samsung ? Colors.white : context.theme.colorScheme.primary,
                                ),
                                onPressed: () {
                                  Uri? remoteUrl;
                                  if (!Capabilities.hasLocalFileSystem) {
                                    final source = MediaStoreSvc.resolveAttachmentSource(widget.attachment);
                                    if (source is RemoteStreamAttachmentSource) {
                                      remoteUrl = source.url;
                                    }
                                  }
                                  AttachmentsSvc.saveToDisk(widget.file, remoteUrl: remoteUrl);
                                },
                              ),
                              IconButton(
                                icon: Icon(
                                  CupertinoIcons.info,
                                  color: samsung ? Colors.white : context.theme.colorScheme.primary,
                                ),
                                onPressed: () => showMetadataDialog(widget.attachment, context),
                              ),
                              IconButton(
                                icon: Icon(
                                  CupertinoIcons.refresh,
                                  color: samsung ? Colors.white : context.theme.colorScheme.primary,
                                ),
                                onPressed: () => refreshAttachment(),
                              ),
                              IconButton(
                                icon: Icon(
                                  muted.value ? CupertinoIcons.volume_mute : CupertinoIcons.volume_up,
                                  color: samsung ? Colors.white : context.theme.colorScheme.primary,
                                ),
                                onPressed: () async {
                                  muted.toggle();
                                  if (!Capabilities.hasNativeMediaKit) {
                                    await _webPlayerAdapter?.setVolume(muted.value ? 0.0 : 1.0);
                                  } else {
                                    await videoController.player.setVolume(muted.value ? 0.0 : 100.0);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
