import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/tapback_icon.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The hover bar's look, shared by `MessageHoverBar` and its previews in settings: its background around [buttons].
class HoverBarSurface extends StatelessWidget {
  const HoverBarSurface({super.key, required this.buttons});

  static const double buttonSize = 30;
  static const double padding = 3;

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final scheme = context.theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular((buttonSize + 2 * padding) / 2),
        side: BorderSide(color: scheme.outline.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(padding),
        child: Wrap(children: buttons),
      ),
    );
  }
}

/// What the hover bar shows before More: this many quick tapbacks and Add Tapback, or null for neither, then the
/// actions.
typedef HoverBarItems = ({int? tapbacks, List<DetailsMenuAction> actions});

/// The hover bar's buttons for [items], in order. The callbacks are null in the previews.
List<Widget> hoverBarButtons(
  HoverBarItems items, {
  required Iterable<Widget> Function(int count) tapbacks,
  required Widget Function(DetailsMenuAction action) action,
  VoidCallback? onAddTapback,
  VoidCallback? onMore,
}) => [
  if (items.tapbacks case final count?) ...[
    ...tapbacks(count),
    HoverBarButton.icon(
      Icons.add_reaction_outlined,
      tooltip: count == 0 ? 'Add Tapback' : 'More Tapbacks',
      onTap: onAddTapback,
    ),
  ],
  for (final e in items.actions) action(e),
  HoverBarButton.icon(Icons.more_horiz, tooltip: 'More', onTap: onMore),
];

/// What the hover bar has room for.
abstract final class HoverBarFit {
  /// Between the bubble and the bar.
  static const double gap = 8;

  /// The least space between the bar and the conversation's edges.
  static const double margin = 8;

  /// Buttons in a row beside a bubble, given the [room] from its outer side to the conversation's far edge.
  static int beside(double bubbleWidth, {required double room, double gap = gap}) =>
      (room - bubbleWidth - gap - margin - 2 * HoverBarSurface.padding) ~/ HoverBarSurface.buttonSize;

  /// Buttons beside the widest message, so the bar is the same on all of them.
  static int besideWidest(double conversationWidth, {required double room}) =>
      beside(conversationWidth * TranscriptMetrics.current.maxBubbleWidthFactor - 40, room: room);

  /// Buttons across the whole conversation, over the message, for as long as Shift is held.
  static int across(double conversationWidth) =>
      (conversationWidth - 2 * margin - 2 * HoverBarSurface.padding) ~/ HoverBarSurface.buttonSize;

  /// The most actions the bar shows without Shift: 3, and 3 more in the quick tapbacks' place when they're not there.
  static int maxActions({required bool canTapback}) => _quickTapbacks(canTapback) ? 3 : 6;

  static bool _quickTapbacks(bool canTapback) => canTapback && SettingsSvc.settings.hoverTapbacks.value;

  /// The actions in [order] that a message [offers], with Edit just before Reply.
  static List<DetailsMenuAction> offered(
    Iterable<DetailsMenuAction> order,
    bool Function(DetailsMenuAction action) offers,
  ) => [
    for (final action in order)
      ...[if (action == DetailsMenuAction.Reply) DetailsMenuAction.Edit, action].where(offers),
  ];

  /// The [offered] actions for the bar without Shift: Edit stands in for Reply, so it's laid out the same on every
  /// message.
  static List<DetailsMenuAction> _withoutShift(List<DetailsMenuAction> offered) => offered
      .where((action) => action != DetailsMenuAction.Reply || !offered.contains(DetailsMenuAction.Edit))
      .toList();

  /// What the bar shows of the [offered] actions in [limit] buttons, or null when that's too few. With [shift], it's
  /// the ones left out, up to [shiftLimit] buttons.
  static HoverBarItems? items(
    List<DetailsMenuAction> offered, {
    required int limit,
    required int shiftLimit,
    required bool canTapback,
    required bool shift,
  }) {
    final actions = _withoutShift(offered);
    final fit = split(limit, canTapback: canTapback, actions: actions.length);
    if (fit == null) return null;
    final shown = actions.take(fit.actions).toList();
    if (shift) {
      final rest = offered.where((e) => !shown.contains(e)).take(shiftLimit - 1).toList();
      if (rest.isNotEmpty) return (tapbacks: null, actions: rest);
    }
    return (tapbacks: canTapback ? fit.tapbacks : null, actions: shown);
  }

  /// How many quick tapbacks and [actions] go in [limit] buttons with Add Tapback and More, dropping tapbacks before
  /// the last action, or null when that's too few.
  static ({int tapbacks, int actions})? split(int limit, {required bool canTapback, required int actions}) {
    final slots = limit - (canTapback ? 2 : 1);
    final least = min(1, actions);
    if (slots < least) return null;
    final tapbacks = _quickTapbacks(canTapback) ? min(3, slots - least) : 0;
    return (tapbacks: tapbacks, actions: min(min(actions, maxActions(canTapback: canTapback)), slots - tapbacks));
  }
}

class HoverBarButton extends StatelessWidget {
  const HoverBarButton({super.key, required this.tooltip, this.onTap, required this.child});

  HoverBarButton.icon(IconData icon, {super.key, required this.tooltip, this.onTap, Color? color})
    : child = Builder(
        builder: (context) => Icon(icon, size: 18, color: color ?? context.theme.colorScheme.onSurfaceVariant),
      );

  HoverBarButton.action(BuildContext context, DetailsMenuAction action, {super.key, String? tooltip, this.onTap})
    : tooltip = tooltip ?? action.text,
      child = Icon(
        CurrentSkin.iOS ? action.iosIcon : action.nonIosIcon,
        size: 18,
        color: action == DetailsMenuAction.Delete
            ? context.theme.colorScheme.error
            : context.theme.colorScheme.onSurfaceVariant,
      );

  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    // Like the bar, rather than the default: the opposite of the theme
    decoration: BoxDecoration(
      color: context.theme.colorScheme.surfaceContainerHighest,
      border: Border.all(color: context.theme.colorScheme.outline.withValues(alpha: 0.2)),
      borderRadius: BorderRadius.circular(10),
    ),
    textStyle: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
    child: InkWell(
      onTap: onTap,
      // The bar goes away on click, and the composer should still have the focus then
      canRequestFocus: false,
      customBorder: const CircleBorder(),
      child: SizedBox.square(
        dimension: HoverBarSurface.buttonSize,
        child: Center(child: child),
      ),
    ),
  );
}

class HoverBarTapback extends StatelessWidget {
  const HoverBarTapback(this.tapback, {super.key, this.sticker, this.selectedColor, this.onTap});

  /// A [ReactionTypes] value, an emoji, or a sticker, whose image is [sticker].
  final String tapback;
  final Widget? sticker;

  /// Behind it when it's your tapback, else null.
  final Color? selectedColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final named = ReactionTypes.toList().contains(tapback);
    final name = sticker != null ? 'Sticker' : (named ? tapback.capitalizeFirst : tapback);
    return HoverBarButton(
      tooltip: '${selectedColor != null ? 'Remove ' : ''}$name',
      onTap: onTap,
      child: Container(
        width: HoverBarSurface.buttonSize - 4,
        height: HoverBarSurface.buttonSize - 4,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: selectedColor, shape: BoxShape.circle),
        // Sized and centered as in the popup's row, where an emoji is a bit larger than an icon to look the same
        child: SizedBox.square(
          dimension: named ? 18 : 21,
          child: sticker != null
              ? sticker
              : named
              ? TapbackIcon(tapback)
              : FittedBox(
                  child: Text(
                    tapback,
                    style: const TextStyle(
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                      fontFamily: 'Apple Color Emoji',
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
