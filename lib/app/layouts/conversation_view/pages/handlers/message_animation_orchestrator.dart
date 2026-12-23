import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_list_animation_config.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter/material.dart';

/// Orchestrates message animations when they're added to the list.
///
/// Responsibilities:
/// - Track which messages are currently animating
/// - Apply appropriate animation based on message type (sent vs received)
/// - Build animated widgets with slide/size/fade transitions
/// - Clear animation flags when animations complete
class MessageAnimationOrchestrator {
  /// Rows currently running their insert animation, by GUID, with whether they fade in (outgoing from this device).
  ///
  /// The kind is decided when the row is inserted and kept for the whole animation: a sent message's GUID and
  /// `isSending` change when the server confirms it, often mid-flight, and the row must not switch animations then.
  final Map<String, bool> _animating = {};

  /// Where each GUID renamed mid-animation went, so [clearAnimating] with the GUID it was marked under still finds it.
  final Map<String, String> _renamed = {};

  /// Whether [message]'s row is running its insert animation.
  bool isMessageAnimating(Message message) => message.guid != null && _animating.containsKey(message.guid!);

  /// Whether [message]'s row is running the outgoing (fading) insert animation.
  bool isSentAnimation(Message message) => message.guid != null && (_animating[message.guid!] ?? false);

  /// Marks [message]'s row as animating in; [sent] picks the outgoing animation, which fades in.
  void markAnimating(Message message, {required bool sent}) {
    if (message.guid != null) _animating[message.guid!] = sent;
  }

  /// Follows a temp → real GUID swap, so the row keeps its animation.
  void renameGuid(String from, String to) {
    final sent = _animating.remove(from);
    if (sent == null) return;
    _animating[to] = sent;
    _renamed[from] = to;
  }

  /// Ends the animation of the row marked under [guid], following any renames since.
  void clearAnimating(String guid) {
    var current = guid;
    while (_renamed.containsKey(current)) {
      current = _renamed.remove(current)!;
    }
    _animating.remove(current);
  }

  /// Build the animated widget for a sent (outgoing) message.
  /// Includes slide + size + fade transitions.
  Widget buildSentMessageAnimation({
    required Widget child,
    required Animation<double> animation,
  }) {
    return SlideTransition(
      position: animation.drive(
        Tween<Offset>(
          begin: MessageListAnimationConfig.slideStartOffset,
          end: Offset.zero,
        ).chain(CurveTween(curve: MessageListAnimationConfig.insertionSlideCurve)),
      ),
      child: SizeTransition(
        sizeFactor: animation.drive(
          Tween<double>(
            begin: MessageListAnimationConfig.sizeTransitionStartRatio,
            end: 1.0,
          ).chain(
            CurveTween(curve: MessageListAnimationConfig.insertionSizeCurve),
          ),
        ),
        axisAlignment: MessageListAnimationConfig.sizeTransitionAxisAlignment,
        child: FadeTransition(
          opacity: animation.drive(
            Tween<double>(begin: 0.0, end: 1.0).chain(
              CurveTween(
                curve: MessageListAnimationConfig.fadeInterval,
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  /// Build the animated widget for a received (incoming) message.
  /// Includes slide + size transitions (no fade).
  Widget buildReceivedMessageAnimation({
    required Widget child,
    required Animation<double> animation,
  }) {
    return SlideTransition(
      position: animation.drive(
        Tween<Offset>(
          begin: MessageListAnimationConfig.slideStartOffset,
          end: Offset.zero,
        ).chain(CurveTween(curve: MessageListAnimationConfig.insertionSlideCurve)),
      ),
      child: SizeTransition(
        sizeFactor: animation.drive(
          Tween<double>(
            begin: MessageListAnimationConfig.sizeTransitionStartRatio,
            end: 1.0,
          ).chain(
            CurveTween(curve: MessageListAnimationConfig.insertionSizeCurve),
          ),
        ),
        axisAlignment: MessageListAnimationConfig.sizeTransitionAxisAlignment,
        child: child,
      ),
    );
  }

  /// Get the insertion duration for new messages
  Duration getInsertionDuration() => MessageListAnimationConfig.insertionDuration;
}
