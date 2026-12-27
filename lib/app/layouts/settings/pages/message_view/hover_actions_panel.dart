import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_action_rules.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/hover_bar_parts.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/misc/tail_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_style.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart' show WindowEffect;
import 'package:get/get.dart';

/// Turns the desktop hover bar on or off, and sets the order of its actions.
class HoverActionsPanel extends StatefulWidget {
  const HoverActionsPanel({super.key});

  @override
  State<StatefulWidget> createState() => _HoverActionsPanelState();
}

class _HoverActionsPanelState extends State<HoverActionsPanel> with ThemeHelpers {
  final RxBool _shift = false.obs;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    _shift.value = HardwareKeyboard.instance.isShiftPressed;
    return false;
  }

  /// Not the ones the server can't do, though those keep a place in the order.
  List<DetailsMenuAction> get _available => SettingsSvc.settings.hoverActions.where(canEverDo).toList();

  void _setTapbacks(bool show) {
    SettingsSvc.settings.hoverTapbacks.value = show;
    unawaited(SettingsSvc.settings.saveOneAsync('hoverTapbacks'));
  }

  @override
  Widget build(BuildContext context) {
    // Pinned, to see the previews change, unless that leaves little of the list, or it would show through them
    final pinPreviews =
        MediaQuery.sizeOf(context).height >= 650 && SettingsSvc.settings.windowEffect.value == WindowEffect.disabled;
    return SettingsScaffold(
      title: "Hover Actions",
      initialHeader: "Customization",
      iosSubtitle: iosSubtitle,
      materialSubtitle: materialSubtitle,
      tileColor: tileColor,
      headerColor: headerColor,
      bodySlivers: [
        SliverToBoxAdapter(
          child: Obx(
            () => SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsSwitch(
                  initialVal: SettingsSvc.settings.hoverBar.value,
                  onChanged: (show) {
                    SettingsSvc.settings.hoverBar.value = show;
                    unawaited(SettingsSvc.settings.saveOneAsync('hoverBar'));
                  },
                  title: "Show Hover Actions",
                  subtitle: "Adds a row of buttons next to messages when hovering",
                  backgroundColor: tileColor,
                ),
                if (SettingsSvc.settings.hoverBar.value && SettingsSvc.settings.enablePrivateAPI.value) ...[
                  const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                  SettingsSwitch(
                    initialVal: SettingsSvc.settings.hoverTapbacks.value,
                    onChanged: _setTapbacks,
                    title: "Quick Tapbacks",
                    subtitle: "Shows your 3 most used tapbacks in each chat",
                    backgroundColor: tileColor,
                  ),
                ],
              ],
            ),
          ),
        ),
        Obx(() {
          if (!SettingsSvc.settings.hoverBar.value) return const SliverToBoxAdapter(child: SizedBox.shrink());
          final previews = ColoredBox(
            color: headerColor,
            child: LayoutBuilder(builder: (context, constraints) => Obx(() => _previews(constraints.maxWidth))),
          );
          return SliverMainAxisGroup(
            slivers: [
              pinPreviews ? PinnedHeaderSliver(child: previews) : SliverToBoxAdapter(child: previews),
              SliverToBoxAdapter(
                child: SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Order"),
              ),
              SliverLayoutBuilder(
                builder: (context, constraints) => Obx(
                  () => SliverSettingsActionOrder(
                    actions: _available,
                    titles: {if (canEverDo(DetailsMenuAction.Edit)) DetailsMenuAction.Reply: "Reply / Edit"},
                    subtitle: "Drag actions to move them. ${_shownText(constraints.crossAxisExtent)}",
                    backgroundColor: tileColor,
                    onReorder: (actions) => SettingsSvc.settings.setHoverActions(
                      {...actions, ...SettingsSvc.settings.hoverActions}.toList(),
                    ),
                    onReset: () {
                      _setTapbacks(true);
                      SettingsSvc.settings.setHoverActions(hoverActionChoices);
                    },
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }

  /// Buttons that fit in a chat, which is as wide as this page ([width]): they share the split.
  int _limit(double width) => HoverBarFit.besideWidest(width, room: width - TranscriptMetrics.current.listEdgeInset);

  String _shownText(double width) {
    final split = HoverBarFit.split(
      _limit(width),
      canTapback: SettingsSvc.settings.enablePrivateAPI.value,
      actions: _available.length,
    );
    return switch (split?.actions) {
      null => "",
      1 => "Hold Shift to show more than the first.",
      final count => "Hold Shift to show more than the first $count.",
    };
  }

  /// The bar beside a received message and one of yours just sent, with what fits in a chat.
  Widget _previews(double width) {
    final canTapback = SettingsSvc.settings.enablePrivateAPI.value;
    final limit = _limit(width);
    final more = HoverBarButton.icon(Icons.more_horiz, tooltip: 'More');

    /// The bar's buttons, or null when there's no room for it
    List<Widget>? bar({required bool isFromMe}) {
      final offered = HoverBarFit.offered(
        SettingsSvc.settings.hoverActions,
        (e) =>
            canEverDo(e) &&
            // The previews are of texts
            e != DetailsMenuAction.Save &&
            (isFromMe || (e != DetailsMenuAction.Edit && e != DetailsMenuAction.UndoSend)),
      );
      final actions = HoverBarFit.withoutShift(offered);
      final split = HoverBarFit.split(limit, canTapback: canTapback, actions: actions.length);
      if (split == null) return null;
      final shown = actions.take(split.actions).toList();
      final rest = offered.where((e) => !shown.contains(e)).take(HoverBarFit.across(width) - 1);
      if (_shift.value && rest.isNotEmpty) return [for (final e in rest) HoverBarButton.action(context, e), more];
      return [
        if (canTapback) ...[
          for (final e in const [ReactionTypes.LOVE, ReactionTypes.LIKE, ReactionTypes.LAUGH].take(split.tapbacks))
            HoverBarTapback(e),
          HoverBarButton.icon(
            Icons.add_reaction_outlined,
            tooltip: split.tapbacks == 0 ? 'Add Tapback' : 'More Tapbacks',
          ),
        ],
        for (final e in shown) HoverBarButton.action(context, e),
        more,
      ];
    }

    final received = bar(isFromMe: false);
    final sent = bar(isFromMe: true);
    // The tapbacks and Add Tapback, the actions, and More
    final all =
        (!canTapback ? 0 : (SettingsSvc.settings.hoverTapbacks.value ? 4 : 1)) +
        HoverBarFit.maxActions(canTapback: canTapback) +
        1;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (received != null) _preview(received, isFromMe: false),
          if (sent != null) _preview(sent, isFromMe: true),
          if (sent == null || limit < all)
            Padding(
              // In line with the headers
              padding: EdgeInsets.fromLTRB(iOS ? 14 : 0, 12, iOS ? 14 : 0, 0),
              child: SettingsSubtitle(
                subtitle: sent == null
                    ? "Note: The window is too small to show hover actions"
                    : "Note: Only $limit buttons fit at the current window size",
                unlimitedSpace: true,
                bottomPadding: false,
              ),
            ),
        ],
      ),
    );
  }

  Widget _preview(List<Widget> buttons, {required bool isFromMe}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
    child: Row(
      mainAxisAlignment: isFromMe ? MainAxisAlignment.end : MainAxisAlignment.start,
      spacing: HoverBarFit.gap,
      children: [
        Flexible(child: HoverBarSurface(buttons: buttons)),
        _bubble(isFromMe: isFromMe),
      ].conditionalReverse(isFromMe),
    ),
  );

  Widget _bubble({required bool isFromMe}) => ClipPath(
    clipper: TailClipper(BubbleStyle.current(isFromMe: isFromMe, hasTail: true)),
    child: Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15).add(
        EdgeInsets.only(
          left: isFromMe ? 0 : TranscriptMetrics.current.tailGutter,
          right: isFromMe ? TranscriptMetrics.current.tailGutter : 0,
        ),
      ),
      color: isFromMe ? context.theme.colorScheme.bubble(context, true) : BubbleFill.receivedColor(context),
      child: Text(
        isFromMe ? 'Sent' : 'Received',
        style: context.theme.textTheme.bodyMedium!.copyWith(
          color: BubbleFill.defaultTextColor(context, isFromMe: isFromMe, iMessage: true),
        ),
      ),
    ),
  );
}
