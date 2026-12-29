import 'package:bluebubbles/app/components/m3e/m3e_shapes.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_subtitle.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/settings_tile.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/layout/settings_divider.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/layout/settings_section.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Message actions to drag into order, then a tile to reset them. A sliver, drawn like a `SettingsSection` row by row,
/// so the page scrolls when one is dragged to its edge.
class SliverSettingsActionOrder extends StatelessWidget {
  const SliverSettingsActionOrder({
    super.key,
    required this.actions,
    required this.onReorder,
    required this.onReset,
    required this.subtitle,
    required this.backgroundColor,
    this.titles = const {},
  });

  final List<DetailsMenuAction> actions;

  /// Gets all of [actions] in their new order.
  final ValueChanged<List<DetailsMenuAction>> onReorder;
  final VoidCallback onReset;
  final String subtitle;
  final Color backgroundColor;

  /// Shown instead of an action's own name.
  final Map<DetailsMenuAction, String> titles;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: CurrentSkin.iOS ? 14 : 0),
          child: SettingsSubtitle(subtitle: subtitle, unlimitedSpace: true),
        ),
      ),
      // One background behind iOS's joined rows: with one each, a seam shows wherever they meet between pixels
      if (CurrentSkin.iOS)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: DecoratedSliver(
            decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(10)),
            sliver: _list(),
          ),
        )
      else
        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: _list()),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: SettingsSection(
            backgroundColor: backgroundColor,
            children: [SettingsTile(title: "Reset to Defaults", onTap: onReset)],
          ),
        ),
      ),
    ],
  );

  Widget _list() => SliverReorderableList(
    itemCount: actions.length,
    onReorder: (from, to) {
      final moved = [...actions];
      moved.insert(to > from ? to - 1 : to, moved.removeAt(from));
      onReorder(moved);
    },
    proxyDecorator: (child, _, _) =>
        Material(color: CurrentSkin.iOS ? backgroundColor : Colors.transparent, child: child),
    itemBuilder: _row,
  );

  Widget _row(BuildContext context, int index) {
    final action = actions[index];
    final isLast = index == actions.length - 1;
    final row = SettingsTile(
      leading: Icon(
        CurrentSkin.iOS ? action.iosIcon : action.nonIosIcon,
        color: context.theme.colorScheme.onSurfaceVariant,
      ),
      title: titles[action] ?? action.text,
      trailing: ReorderableDragStartListener(
        index: index,
        child: Icon(Icons.drag_handle, color: context.theme.colorScheme.outline),
      ),
    );
    final tile = _RowDragListener(index: index, child: row);
    if (CurrentSkin.iOS) {
      return Column(key: ValueKey(action), children: [tile, if (!isLast) const SettingsDivider()]);
    }
    return Padding(
      key: ValueKey(action),
      padding: EdgeInsets.only(bottom: isLast ? 0 : 2),
      child: ClipRRect(
        borderRadius: M3EShapes.grouped(index, actions.length),
        child: Material(color: backgroundColor, child: tile),
      ),
    );
  }
}

/// Drags a row from anywhere on it: at once with a mouse, and after a hold with anything else, as dragging scrolls. The
/// gesture follows the pointer, not the platform, since desktop has both.
class _RowDragListener extends StatelessWidget {
  const _RowDragListener({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      final MultiDragGestureRecognizer recognizer = event.kind == PointerDeviceKind.mouse
          ? ImmediateMultiDragGestureRecognizer(debugOwner: this)
          : DelayedMultiDragGestureRecognizer(debugOwner: this);
      SliverReorderableList.maybeOf(context)?.startItemDragReorder(
        index: index,
        event: event,
        recognizer: recognizer..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
      );
    },
    child: child,
  );
}
