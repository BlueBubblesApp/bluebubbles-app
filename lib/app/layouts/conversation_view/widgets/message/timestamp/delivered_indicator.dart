import 'dart:async';

import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class DeliveredIndicator extends StatefulWidget {
  const DeliveredIndicator({
    super.key,
    required this.forceShow,
    this.threadLineInset = false,
  });

  final bool forceShow;

  /// A thread line passes this label, so it moves out of the line's way ([TranscriptMetrics.threadLabelInset]).
  final bool threadLineInset;

  static const double _verticalPadding = 2;

  static bool _showsSending({required bool isGroup}) => !isGroup && !CurrentSkin.iOS;

  /// The room "Sending..." takes under a message that was just sent, or 0 where it isn't shown.
  static double sendingHeight(BuildContext context, {required bool isGroup}) {
    if (!_showsSending(isGroup: isGroup)) return 0;
    final painter = TextPainter(
      text: TextSpan(text: "Sending...", style: context.theme.textTheme.labelSmall),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final height = painter.height + _verticalPadding * 2;
    painter.dispose();
    return height;
  }

  @override
  State<StatefulWidget> createState() => _DeliveredIndicatorState();
}

class _DeliveredIndicatorState extends State<DeliveredIndicator> with ThemeHelpers {
  late MessageState controller;
  late final bool _isGroup;
  Message get message => controller.message;
  bool get showAvatar => _isGroup;

  // Debounced shadow of isSending. Goes true immediately when sending starts,
  // but stays true for at least _sendingMinDisplayMs after sending ends so the
  // "Sending..." label outlives the send animation (~650 ms total).
  bool _isSendingDisplayed = false;
  Timer? _sendingTimer;
  Worker? _isSendingWorker;
  static const int _sendingMinDisplayMs = 700;

  @override
  void initState() {
    super.initState();
    controller = MessageStateScope.readStateOnce(context);
    final fallbackChat = ChatStateScope.maybeReadChatOnce(context);
    _isGroup = controller.cvController?.chat.isGroup ?? fallbackChat?.isGroup ?? false;
    _isSendingDisplayed = controller.isSending.value;
    _isSendingWorker = ever(controller.isSending, _onIsSendingChange);
  }

  void _onIsSendingChange(bool newVal) {
    if (newVal) {
      _sendingTimer?.cancel();
      if (mounted) setState(() => _isSendingDisplayed = true);
    } else if (_isSendingDisplayed) {
      _sendingTimer = Timer(const Duration(milliseconds: _sendingMinDisplayMs), () {
        if (mounted) setState(() => _isSendingDisplayed = false);
      });
    }
  }

  @override
  void dispose() {
    _isSendingWorker?.dispose();
    _sendingTimer?.cancel();
    super.dispose();
  }

  bool get shouldShow {
    if (controller.isPendingSendLater || controller.isRefusedSendLater) return true;
    if (controller.audioWasKept.value != null) return true;
    if (widget.forceShow || _isSendingDisplayed) return true;
    if ((!message.isFromMe! && iOS) || (controller.parts.lastOrNull?.isUnsent ?? false)) return false;

    // Visibility for "last delivered/read/sent" is computed by
    // MessagesService._recomputeDeliveredIndicators and stored reactively on
    // the MessageState — each tier is independent.
    return controller.showReadIndicator.value || controller.showDeliveredIndicator.value;
  }

  List<InlineSpan> buildTwoPiece(String action, String? date, {Color? color}) {
    color ??= context.theme.colorScheme.outline;
    return [
      TextSpan(
        text: "$action ",
        style: context.theme.textTheme.labelSmall!
            .copyWith(fontWeight: FontWeight.w600, color: color),
      ),
      if (date != null)
        TextSpan(
            text: date,
            style: context.theme.textTheme.labelSmall!
                .copyWith(color: color, fontWeight: FontWeight.normal))
    ];
  }

  List<InlineSpan> getText() {
    // Use reactive MessageState fields for Obx subscription
    final dateRead = controller.dateRead.value ?? message.dateRead;
    final dateDelivered = controller.dateDelivered.value ?? message.dateDelivered;
    final wasDeliveredQuietly = controller.wasDeliveredQuietly.value;
    final didNotifyRecipient = controller.didNotifyRecipient.value;

    // The server reports these as sent, and may report them as delivered
    if (controller.isPendingSendLater) {
      return buildTwoPiece("Scheduled for", buildScheduledDate(controller.dateCreated.value));
    } else if (controller.isRefusedSendLater) {
      return buildTwoPiece("Not sent", null, color: context.theme.colorScheme.error);
    } else if (controller.audioWasKept.value != null) {
      return buildTwoPiece("Kept", buildDate(controller.audioWasKept.value!));
    } else if (!(message.isFromMe ?? false)) {
      return buildTwoPiece("Received", buildDate(message.dateCreated));
    } else if (dateRead != null) {
      return buildTwoPiece("Read", buildDate(dateRead));
    } else if (dateDelivered != null) {
      return buildTwoPiece(
          "Delivered${wasDeliveredQuietly && !didNotifyRecipient ? " Quietly" : ""}",
          SettingsSvc.settings.showDeliveryTimestamps.value || !iOS || widget.forceShow
              ? buildDate(dateDelivered)
              : null);
    } else if (message.isDelivered) {
      return buildTwoPiece("Delivered", null);
    } else if (_isSendingDisplayed &&
        DeliveredIndicator._showsSending(isGroup: controller.cvController?.chat.isGroup ?? _isGroup)) {
      return buildTwoPiece("Sending...", "");
    } else if (widget.forceShow) {
      return buildTwoPiece("Sent", buildDate(message.dateCreated));
    }

    return [];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      curve: Curves.easeInOut,
      alignment: Alignment.bottomCenter,
      duration: const Duration(milliseconds: 250),
      child: Obx(() {
        // Observe the fields that affect both shouldShow and getText.
        // isSending is handled via the debounced _isSendingDisplayed + setState,
        // not subscribed here, so the "Sending..." label outlives the animation.
        controller.showReadIndicator.value;
        controller.showDeliveredIndicator.value;
        controller.audioWasKept.value;
        controller.dateDelivered.value;
        controller.dateRead.value;
        final metrics = TranscriptMetrics.current;
        return shouldShow && getText().isNotEmpty
            ? Padding(
                padding: EdgeInsets.symmetric(horizontal: metrics.labelInset).add(EdgeInsets.only(
                    top: DeliveredIndicator._verticalPadding,
                    bottom: DeliveredIndicator._verticalPadding,
                    left: metrics.avatarInset(
                            showAvatars: showAvatar || SettingsSvc.settings.alwaysShowAvatars.value,
                            avatarScale: SettingsSvc.settings.avatarScale.value) +
                        (widget.threadLineInset ? metrics.threadLabelInset : 0))),
                child: Text.rich(TextSpan(
                  children: getText(),
                )),
              )
            : const SizedBox.shrink();
      }),
    );
  }
}
