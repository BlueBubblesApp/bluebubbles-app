import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Draws [child] at half opacity while its message is sending, reacting only to [isSending] changes so send-progress
/// updates stay isolated from the rest of the card. It fades to full when the message is sent.
class SendingOpacityWrapper extends StatelessWidget {
  const SendingOpacityWrapper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = MessageStateScope.of(context);
    // Only a message from this device is ever sending
    if (state.message.isFromMe != true) return child;
    return Obx(() => AnimatedOpacity(
          opacity: state.isSending.value ? 0.5 : 1.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: child,
        ));
  }
}
