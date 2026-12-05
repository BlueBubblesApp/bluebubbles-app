import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Isolated wrapper for select mode to minimize Obx scope
class SelectModeWrapper extends StatelessWidget {
  const SelectModeWrapper({
    super.key,
    required this.cvController,
    required this.child,
  });

  final ConversationViewController cvController;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final message = MessageStateScope.messageOf(context);
    return Obx(() => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: cvController.inSelectMode.value
              ? () {
                  if (cvController.isSelected(message.guid!)) {
                    cvController.selected.remove(message);
                  } else {
                    cvController.selected.add(message);
                  }
                }
              : kIsDesktop ||
                      kIsWeb ||
                      SettingsSvc.settings.skin.value == Skins.iOS ||
                      SettingsSvc.settings.skin.value == Skins.Material
                  ? () => cvController.toggleReceiptShown(message.guid!)
                  : null,
          child: IgnorePointer(
            ignoring: cvController.inSelectMode.value,
            child: child,
          ),
        ));
  }
}
