import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_error_helper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/timestamp/delivered_indicator.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Isolated widget for delivered indicator
/// Only rebuilds when the message's receipt is tapped open or closed
class DeliveredIndicatorObserver extends StatelessWidget {
  const DeliveredIndicatorObserver({
    super.key,
    required this.cvController,
    this.threadLineInset = false,
  });

  final ConversationViewController cvController;
  final bool threadLineInset;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      // Read per build: a send swaps the message's GUID
      final guid = MessageStateScope.messageOf(context).guid;
      return DeliveredIndicator(
        forceShow: guid != null && cvController.receiptsShown.contains(guid),
        threadLineInset: threadLineInset,
      );
    });
  }
}

/// The error button beside a message that failed to send. Only rebuilds when the error state changes.
///
/// It takes its room over a moment, so a message that fails while it's on screen slides aside for it.
class ErrorIndicatorObserver extends StatelessWidget {
  const ErrorIndicatorObserver({
    super.key,
    required this.chat,
    required this.service,
  });

  final Chat chat;
  final MessagesService service;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: AlignmentDirectional.centerEnd,
      child: _button(context),
    );
  }

  Widget _button(BuildContext context) {
    return Obx(() {
      final ms = MessageStateScope.of(context);
      final message = ms.message;
      // Observe MessageState error field directly instead of boolean toggle
      final hasError = ms.hasError.value;
      final refused = ms.isRefusedSendLater;

      if (hasError || refused) {
        final errorCode = message.error;
        final errorText = refused && !hasError
            ? "This message was scheduled with Send Later, but iMessage refused it. It won't be sent."
            : ErrorHelper.getErrorText(message);

        return IconButton(
          icon: Icon(
            SettingsSvc.settings.skin.value == Skins.iOS ? CupertinoIcons.exclamationmark_circle : Icons.error_outline,
            color: context.theme.colorScheme.error,
          ),
          onPressed: () {
            showDialog(
              context: context,
              builder: (BuildContext context) => MessageErrorDialog(
                errorCode: errorCode,
                errorText: errorText,
                chatId: chat.id!,
                // Retrying sends right away, not when the message was scheduled for
                onRetry: refused
                    ? null
                    : () => retryMessage(
                          message: message,
                          chat: chat,
                          service: service,
                          controller: ms,
                        ),
                onRemove: () async {
                  // Delete the message from DB and remove from service
                  await service.deleteMessage(message);
                  // Get the "new" latest info
                  List<Message> latest = await Chat.getMessagesAsync(chat, limit: 1);
                  ChatsSvc.setChatLatestMessage(chat, latest.first);
                  await chat.saveAsync();
                },
              ),
            );
          },
        );
      }
      return const SizedBox.shrink();
    });
  }
}
