import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class MessageOptionsOrderPanel extends StatefulWidget {
  const MessageOptionsOrderPanel({super.key});

  @override
  State<StatefulWidget> createState() => _MessageOptionsOrderPanelState();
}

class _MessageOptionsOrderPanelState extends State<MessageOptionsOrderPanel> with ThemeHelpers {
  final RxList<DetailsMenuAction> actionList = RxList();

  @override
  void initState() {
    super.initState();

    actionList.value = SettingsSvc.settings.detailsMenuActions.platformSupportedActions;
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: "Message Options Order",
      initialHeader: "Order",
      iosSubtitle: iosSubtitle,
      materialSubtitle: materialSubtitle,
      tileColor: tileColor,
      headerColor: headerColor,
      bodySlivers: [
        Obx(
          () => SliverSettingsActionOrder(
            actions: actionList.toList(),
            subtitle:
                "Drag the handle on the right side of each option to reorder how they appear in the message context "
                "menu.",
            backgroundColor: tileColor,
            onReorder: (actions) {
              actionList.value = actions;
              SettingsSvc.settings.setDetailsMenuActions(actions);
            },
            onReset: () {
              actionList.value = DetailsMenuAction.values.platformSupportedActions;
              SettingsSvc.settings.resetDetailsMenuActions();
            },
          ),
        ),
      ],
    );
  }
}
