import 'package:bluebubbles/app/state/message_state.dart';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// A message's time, always shown beside the bubble (Samsung skin). The iOS skin reveals it by dragging instead
/// ([TimestampDrawer]).
class MessageTimestamp extends StatelessWidget {
  const MessageTimestamp({super.key, required this.controller, required this.cvController});

  final MessageState controller;
  final ConversationViewController cvController;

  Message get message => controller.message;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final dateCreated = controller.dateCreated.value;
      return Text(
        "   ${buildTime(dateCreated)}",
        style: context.theme.textTheme.labelSmall!
            .copyWith(color: context.theme.colorScheme.outline, fontWeight: FontWeight.normal),
        overflow: TextOverflow.visible,
        softWrap: false,
        maxLines: 1,
      );
    });
  }
}
