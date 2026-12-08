import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/run_text_effects.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:simple_animations/simple_animations.dart';
import 'package:supercharged/supercharged.dart';

class TextBubble extends StatefulWidget {
  const TextBubble({
    super.key,
    required this.message,
    this.subjectOnly = false,
  });

  final MessagePart message;
  final bool subjectOnly;

  @override
  State<StatefulWidget> createState() => _TextBubbleState();
}

class _TextBubbleState extends State<TextBubble> with SingleTickerProviderStateMixin, ThemeHelpers {
  late MessageState _ms;
  MessageState get controller => _ms;

  MessagePart get part => widget.message;
  Message get message => controller.message;
  String get effectStr =>
      effectMap.entries.firstWhereOrNull((e) => e.value == message.expressiveSendStyleId)?.key ?? "unknown";
  MessageEffect get effect => stringToMessageEffect[effectStr] ?? MessageEffect.none;

  late MovieTween tween;
  final rxAnim = Rx<Control>(Control.stop);
  Worker? _effectWorker;
  late final AnimationController _runAnimation;
  final FocusNode _selectionFocus = FocusNode(debugLabel: 'TextBubbleSelection');
  ScrollPosition? _scrollPosition;
  bool _visibilityCheckScheduled = false;
  bool _wasRunVisible = false;

  bool get _hasRunEffects => !part.shouldRedact && !widget.subjectOnly &&
      part.runs.any((run) => RunTextEffects.supports(run.attributes?.textEffect));

  void _playRunEffects() {
    _scheduleRunVisibilityCheck();
  }

  /// Only a bubble with effects follows scrolling: every other text bubble would run a check per scrolled frame.
  void _syncScrollListener() {
    final position = _hasRunEffects ? Scrollable.maybeOf(context)?.position : null;
    if (position == _scrollPosition) return;
    _scrollPosition?.removeListener(_scheduleRunVisibilityCheck);
    _scrollPosition = position;
    _scrollPosition?.addListener(_scheduleRunVisibilityCheck);
  }

  void _scheduleRunVisibilityCheck() {
    // Nothing to start, and nothing running to stop
    if (!_hasRunEffects && !_runAnimation.isAnimating && _runAnimation.value == 1) return;
    if (_visibilityCheckScheduled) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
      final viewportBox = viewport is RenderBox ? viewport as RenderBox : null;
      var visible = _hasRunEffects && TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
      if (box is RenderBox && box.hasSize && viewportBox != null && viewportBox.hasSize) {
        visible = visible && (box.localToGlobal(Offset.zero) & box.size)
            .overlaps(viewportBox.localToGlobal(Offset.zero) & viewportBox.size);
      }
      if (visible) {
        if (!_wasRunVisible) {
          _runAnimation.duration = RunTextEffects.durationFor(part.runs);
          _runAnimation.repeat();
        }
      } else if (_runAnimation.isAnimating || _runAnimation.value != 1) {
        // Setting the value notifies, which repaints, so it's only reset when it isn't at rest already
        _runAnimation.stop();
        _runAnimation.value = 1;
      }
      _wasRunVisible = visible;
    });
  }

  Widget _richText(List<InlineSpan> spans) {
    Widget text(SelectionRegistrar? registrar) => RunTextEffects(
          runs: _hasRunEffects ? part.runs : const [],
          animation: _runAnimation,
          textOffset: isNullOrEmpty(part.subject) ? 0 : part.displaySubject!.length + 1,
          child: RichText(
            text: TextSpan(children: spans),
            textWidthBasis: TextWidthBasis.longestLine,
            selectionRegistrar: registrar,
            selectionColor: registrar == null ? null : DefaultSelectionStyle.of(context).selectionColor,
          ),
        );
    // Desktop: click-and-drag selects part of the text (e.g. just a 2FA code) and Ctrl+C copies it.
    // Its context menu is suppressed so right-click still opens the message popup.
    if (!kIsDesktop) return text(null);
    // Off web, Flutter keeps a selection when you click outside it, so drop focus here to clear it.
    return TapRegion(
      onTapOutside: (_) {
        if (_selectionFocus.hasFocus) _selectionFocus.unfocus();
      },
      child: SelectionArea(
        focusNode: _selectionFocus,
        contextMenuBuilder: (_, _) => const SizedBox.shrink(),
        // I-beam over the text; link spans still show their own pointer cursor
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: Builder(builder: (context) => text(SelectionContainer.maybeOf(context))),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _runAnimation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600), value: 1);
    _ms = MessageStateScope.readStateOnce(context);
    if (effect == MessageEffect.gentle) {
      tween = MovieTween()
        ..scene(begin: Duration.zero, duration: const Duration(milliseconds: 1), curve: Curves.easeInOut)
            .tween("size", 1.0.tweenTo(1.0))
        ..scene(
                begin: const Duration(milliseconds: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeInOut)
            .tween("size", 0.0.tweenTo(0.5))
        ..scene(
                begin: const Duration(milliseconds: 1000),
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeInOut)
            .tween("size", 0.5.tweenTo(1.0));
    } else {
      tween = MovieTween()
        ..scene(begin: Duration.zero, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut)
            .tween("size", 1.0.tweenTo(1.0));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncScrollListener();
    _scheduleRunVisibilityCheck();
    if (_effectWorker == null) {
      final ms = MessageStateScope.maybeOf(context);
      if (ms != null) {
        _effectWorker = ever(ms.playEffectPart, (int? partIdx) {
          if (partIdx == part.part && mounted) {
            if (effect == MessageEffect.gentle) rxAnim.value = Control.playFromStart;
            _playRunEffects();
          }
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant TextBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message) _wasRunVisible = false;
    _syncScrollListener();
    _scheduleRunVisibilityCheck();
  }

  @override
  void dispose() {
    _effectWorker?.dispose();
    _scrollPosition?.removeListener(_scheduleRunVisibilityCheck);
    _runAnimation.dispose();
    _selectionFocus.dispose();
    super.dispose();
  }

  List<Color> getBubbleColors(bool selected) {
    if (selected && !iOS) {
      return [context.theme.colorScheme.tertiaryContainer, context.theme.colorScheme.tertiaryContainer];
    }
    final receivedColor = (context.theme.extensions[BubbleColors] as BubbleColors?)?.receivedBubbleColor ??
        context.theme.colorScheme.surfaceContainerHighest;
    List<Color> bubbleColors = [receivedColor, receivedColor];
    if (SettingsSvc.settings.colorfulBubbles.value && !message.isFromMe!) {
      // Read from HandleState reactively (called inside Obx so registers dependency).
      final colorStr = controller.sender?.color.value;
      final address = controller.sender?.handle.address;
      if (colorStr == null) {
        bubbleColors = toColorGradient(address);
      } else {
        bubbleColors = [
          HexColor(colorStr),
          HexColor(colorStr).lightenAmount(0.075),
        ];
      }
    }
    return bubbleColors;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      // Observe selection state and temp message state
      final selected = !iOS && (controller.cvController?.selected.any((m) => m.guid == message.guid) ?? false);
      // Use MessageState observables for proper reactivity
      final isTempMessage = controller.isSending.value;
      final isFromMe = controller.isFromMe.value;

      return Container(
        constraints: BoxConstraints(
          maxWidth: message.isBigEmoji
              ? NavigationSvc.width(context)
              : NavigationSvc.width(context) * MessageState.maxBubbleSizeFactor - 40,
          minHeight: 36,
        ),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15).add(EdgeInsets.only(
            left: isFromMe || message.isBigEmoji ? 0 : 10, right: isFromMe && !message.isBigEmoji ? 10 : 0)),
        color: isFromMe && !message.isBigEmoji
            ? (selected
                ? context.theme.colorScheme.tertiaryContainer
                : context.theme.colorScheme
                    .bubble(context, message.chat.target?.isIMessage ?? true)
                    .darkenAmount(isTempMessage ? 0.2 : 0))
            : null,
        decoration: isFromMe || message.isBigEmoji
            ? null
            : BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.bottomCenter,
                  end: AlignmentDirectional.topCenter,
                  colors: getBubbleColors(selected),
                ),
              ),
        // alignment: Alignment.center,
        child: FutureBuilder<List<InlineSpan>>(
            future: buildEnrichedMessageSpans(
              context,
              part,
              message,
              colorOverride: selected
                  ? context.theme.colorScheme.onTertiaryContainer
                  : SettingsSvc.settings.colorfulBubbles.value && !isFromMe
                      ? getBubbleColors(selected).first.oppositeLightenOrDarken(90)
                      : null,
              hideBodyText: widget.subjectOnly,
            ),
            initialData: buildMessageSpans(
              context,
              part,
              message,
              colorOverride: selected
                  ? context.theme.colorScheme.onTertiaryContainer
                  : SettingsSvc.settings.colorfulBubbles.value && !isFromMe
                      ? getBubbleColors(selected).first.oppositeLightenOrDarken(90)
                      : null,
              hideBodyText: widget.subjectOnly,
            ),
            builder: (context, snapshot) {
              if (snapshot.data != null) {
                if (effect == MessageEffect.gentle) {
                  return Obx(() => CustomAnimationBuilder<Movie>(
                        control: rxAnim.value,
                        tween: tween,
                        duration: const Duration(milliseconds: 1800),
                        animationStatusListener: (status) {
                          if (status == AnimationStatus.completed) {
                            rxAnim.value = Control.stop;
                          }
                        },
                        builder: (context, anim, child) {
                          final value1 = anim.get("size");
                          return Transform.scale(scale: value1, alignment: Alignment.center, child: child);
                        },
                        child: _richText(snapshot.data!),
                      ));
                }
                return Center(
                  widthFactor: 1,
                  child: Padding(
                      padding:
                          message.fullText.length == 1 ? const EdgeInsets.only(left: 3, right: 3) : EdgeInsets.zero,
                      child: _richText(snapshot.data!)),
                );
              }
              return const SizedBox.shrink();
            }),
      );
    });
  }
}
