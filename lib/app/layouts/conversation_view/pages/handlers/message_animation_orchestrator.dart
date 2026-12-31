import 'package:bluebubbles/app/layouts/conversation_view/pages/handlers/message_list_animation_config.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter/material.dart';

/// How a new row animates into the list.
enum MessageInsertion {
  /// Slides up as the list makes room for it.
  received,

  /// The send bubble flies to it: the list makes room for it at once, and it stays invisible until the bubble lands.
  flownTo,

  /// Sent from this device with no bubble flying to it (an attachment): fades in where it belongs while the list
  /// makes room.
  sentInPlace,
}

/// Orchestrates message animations when they're added to the list.
///
/// Responsibilities:
/// - Track which messages are currently animating
/// - Apply appropriate animation based on how the message arrived ([MessageInsertion])
/// - Build animated widgets with slide/size/fade transitions
/// - Clear animation flags when animations complete
class MessageAnimationOrchestrator {
  /// Rows currently running their insert animation, by GUID, with the kind of animation.
  ///
  /// The kind is decided when the row is inserted and kept for the whole animation: a sent message's GUID and
  /// `isSending` change when the server confirms it, often mid-flight, and the row must not switch animations then.
  final Map<String, MessageInsertion> _animating = {};

  /// Where each GUID renamed mid-animation went, so [clearAnimating] with the GUID it was marked under still finds it.
  final Map<String, String> _renamed = {};

  /// Whether [message]'s row is running its insert animation.
  bool isMessageAnimating(Message message) => message.guid != null && _animating.containsKey(message.guid!);

  /// The insert animation [message]'s row is running, or null when it isn't animating.
  MessageInsertion? insertionOf(Message message) => message.guid == null ? null : _animating[message.guid!];

  /// Marks [message]'s row as animating in as [insertion].
  void markAnimating(Message message, MessageInsertion insertion) {
    if (message.guid != null) _animating[message.guid!] = insertion;
  }

  /// Follows a temp → real GUID swap, so the row keeps its animation.
  void renameGuid(String from, String to) {
    final insertion = _animating.remove(from);
    if (insertion == null) return;
    _animating[to] = insertion;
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

  /// Builds [child] animating in as [insertion].
  Widget buildInsertion(
    MessageInsertion insertion, {
    required Widget child,
    required Animation<double> animation,
  }) =>
      switch (insertion) {
        MessageInsertion.received => buildReceivedMessageAnimation(child: child, animation: animation),
        MessageInsertion.flownTo => buildSentMessageAnimation(
            child: child,
            animation: animation,
            fade: MessageListAnimationConfig.flownFadeInterval,
            alignment: MessageListAnimationConfig.sizeTransitionAlignment,
          ),
        // Anchored to the bottom of the room the list makes, where the row ends up, so the row doesn't move as it
        // fades in
        MessageInsertion.sentInPlace => buildSentMessageAnimation(
            child: child,
            animation: animation,
            fade: MessageListAnimationConfig.inPlaceFadeInterval,
            alignment: AlignmentDirectional.bottomStart,
          ),
      };

  /// Build the animated widget for a sent (outgoing) message: the list makes room for it from nothing, and it fades
  /// in over [fade].
  Widget buildSentMessageAnimation({
    required Widget child,
    required Animation<double> animation,
    required Curve fade,
    required AlignmentGeometry alignment,
  }) {
    return SizeTransition(
      sizeFactor: animation.drive(CurveTween(curve: MessageListAnimationConfig.sentSizeInterval)),
      alignment: alignment,
      child: FadeTransition(
        opacity: animation.drive(CurveTween(curve: fade)),
        child: child,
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

  /// How long a row inserted as [insertion] animates for.
  Duration insertionDuration(MessageInsertion insertion) => insertion == MessageInsertion.received
      ? MessageListAnimationConfig.insertionDuration
      : MessageListAnimationConfig.sentInsertionDuration;
}
