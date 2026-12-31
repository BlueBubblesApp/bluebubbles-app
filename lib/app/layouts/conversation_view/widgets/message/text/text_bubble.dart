import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/bubble_text_selection.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/run_text_effects.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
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
  static const _fillChange = Duration(milliseconds: 200);

  late MessageState _ms;
  MessageState get controller => _ms;

  MessagePart get part => widget.message;
  Message get message => controller.message;
  MessageEffect get effect => effectOf(message);

  late MovieTween tween;
  final rxAnim = Rx<Control>(Control.stop);
  Worker? _effectWorker;
  late final AnimationController _runAnimation;
  ScrollPosition? _scrollPosition;
  bool _visibilityCheckScheduled = false;
  bool _wasRunVisible = false;

  // Inline Genmoji make RenderRunTextEffects paint the text statically, so animating would repaint every frame for
  // nothing
  bool get _hasRunEffects => !part.shouldRedact && !widget.subjectOnly && !part.hasInlineAttachments &&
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

  Widget _richText(List<InlineSpan> spans, Color? foreground) {
    if (!MessageCloneScope.of(context) || part.shouldRedact) return _paragraph(spans);
    return BubbleTextSelection(
      part: part,
      color: foreground,
      // Effects paint the text several times a frame, and a selection's handles can only be painted once
      builder: (registrar, selectionColor, pressed) =>
          _paragraph(spans, effects: !pressed, registrar: registrar, selectionColor: selectionColor),
    );
  }

  Widget _paragraph(
    List<InlineSpan> spans, {
    bool effects = true,
    SelectionRegistrar? registrar,
    Color? selectionColor,
  }) =>
      RunTextEffects(
        runs: _hasRunEffects && effects ? part.runs : const [],
        animation: _runAnimation,
        textOffset: isNullOrEmpty(part.subject) ? 0 : part.displaySubject!.length + 1,
        child: RichText(
          text: TextSpan(children: spans),
          textWidthBasis: TextWidthBasis.longestLine,
          selectionRegistrar: registrar,
          selectionColor: selectionColor,
        ),
      );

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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      // Observe selection state and temp message state
      final selected = !iOS && (controller.cvController?.selected.any((m) => m.guid == message.guid) ?? false);
      // Use MessageState observables for proper reactivity
      final isFromMe = controller.isFromMe.value;
      // Reads isFromMe, isSending, the sender's colour and the colorful-bubbles setting
      final fill = BubbleFill.forPart(context, controller, selected: selected);
      final spans =
          messageSpansFor(context, part, message, colorOverride: fill.foreground, hideBodyText: widget.subjectOnly);
      final foreground = messageTextStyle(context, message, colorOverride: fill.foreground).color;

      return ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: message.isBigEmoji
              ? NavigationSvc.width(context)
              : TranscriptMetrics.current.maxBubbleWidth(context) - 40,
          minHeight: 36,
        ),
        // The fill eases from one colour to the next (sending to sent, selected), where the layout never animates
        child: AnimatedContainer(
          duration: _fillChange,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15).add(EdgeInsets.only(
              left: isFromMe || message.isBigEmoji ? 0 : 10, right: isFromMe && !message.isBigEmoji ? 10 : 0)),
          decoration: fill.decoration ?? const BoxDecoration(),
          // Its own Obx, so the enriched spans arriving rebuilds only the text
          child: Obx(() {
            final current = spans.value;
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
                    child: _richText(current, foreground),
                  ));
            }
            return Center(
              widthFactor: 1,
              child: Padding(
                  padding: message.fullText.length == 1 ? const EdgeInsets.only(left: 3, right: 3) : EdgeInsets.zero,
                  child: _richText(current, foreground)),
            );
          }),
        ),
      );
    });
  }
}
