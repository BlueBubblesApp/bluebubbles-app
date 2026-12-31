import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The bar under a sent message while its attachments upload, tucked in beside the bubble's tail like native Messages.
///
/// It appears once the upload has run for [delay], so a send that finishes sooner never shows one. It fades in and out
/// as the space for it opens and closes.
///
/// iOS skin only: Material and Samsung show a ring on the attachment instead (`UploadProgressContent`). There's one bar
/// per message, however many attachments it has.
class MessageUploadProgress extends StatelessWidget {
  const MessageUploadProgress({super.key});

  /// How long an upload runs before its bar appears.
  static const Duration delay = Duration(seconds: 5);

  static const double _width = 48;
  static const double _height = 5;

  /// Space between the bubble and the bar.
  static const double _gap = 4;

  /// Space between the bubble's edge and the bar's end, which keeps it clear of the tail.
  static const double _edgeInset = 6;

  @override
  Widget build(BuildContext context) {
    final state = MessageStateScope.of(context);
    // The bubble above builds during layout, and an attachment in it can move to uploading as it does. Building this
    // during layout too puts it after the bubble, so that change never marks it dirty in the middle of a build.
    return LayoutBuilder(
      builder: (context, _) => Obx(() {
        final progress = state.uploadProgress;
        return _ShownFrom(
          time: progress == null ? null : state.uploadStartedAt?.add(delay),
          child: progress == null
              ? null
              : Padding(
                  padding: EdgeInsets.only(top: _gap, right: TranscriptMetrics.current.tailGutter + _edgeInset),
                  child: SizedBox(
                    width: _width,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: progress),
                      duration: const Duration(milliseconds: 200),
                      builder: (context, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: _height,
                        borderRadius: BorderRadius.circular(_height / 2),
                        color: BubbleFill.sentColor(context, iMessage: state.message.chat.target?.isIMessage ?? true),
                        backgroundColor: BubbleFill.receivedColor(context),
                      ),
                    ),
                  ),
                ),
        );
      }),
    );
  }
}

/// Shows [child] from [time] on. It fades in as its space opens, and fades out as that closes once there's no [child]
/// to show, drawn as it last was.
class _ShownFrom extends StatefulWidget {
  const _ShownFrom({required this.time, required this.child});

  final DateTime? time;
  final Widget? child;

  @override
  State<_ShownFrom> createState() => _ShownFromState();
}

class _ShownFromState extends State<_ShownFrom> {
  static const Duration _transition = Duration(milliseconds: 250);

  Timer? _timer;
  bool _due = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_ShownFrom oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.time != widget.time) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final wait = widget.time?.difference(clock.now());
    _due = wait != null && wait <= Duration.zero;
    if (wait != null && !_due) _timer = Timer(wait, () => setState(() => _due = true));
  }

  @override
  Widget build(BuildContext context) {
    final child = _due ? widget.child : null;
    return AnimatedSwitcher(
      duration: _transition,
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.topRight, children: [...previous, ?current]),
      // As wide as the child throughout, so the row places it the same at every height
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ClipRect(
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Align(
              alignment: Alignment.topRight,
              widthFactor: 1,
              heightFactor: animation.value,
              child: child,
            ),
            child: child,
          ),
        ),
      ),
      // One key for every progress value, so the bar is the same child for as long as it shows.
      child: child == null ? const SizedBox.shrink() : KeyedSubtree(key: const ValueKey('bar'), child: child),
    );
  }
}
