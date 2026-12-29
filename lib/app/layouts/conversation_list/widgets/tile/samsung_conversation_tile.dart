import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/trailing_state_mixin.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/wrappers/stateful_boilerplate.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SamsungConversationTile extends CustomStateful<ConversationTileController> {
  const SamsungConversationTile({super.key, required super.parentController});

  @override
  State<StatefulWidget> createState() => _SamsungConversationTileState();
}

class _SamsungConversationTileState extends CustomState<SamsungConversationTile, void, ConversationTileController> {
  bool get shouldPartialHighlight => controller.shouldPartialHighlight.value;

  bool get shouldHighlight => controller.shouldHighlight.value;

  @override
  void initState() {
    super.initState();
    tag = controller.chat.guid;
    // keep controller in memory since the widget is part of a list
    // (it will be disposed when scrolled out of view)
    forceDelete = false;
  }

  @override
  Widget build(BuildContext context) {
    final leading = ChatLeading(controller: controller, unreadIcon: UnreadIcon(parentController: controller));
    final child = Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: MouseCursor.defer,
        onTap: () => controller.onTap(context),
        onSecondaryTapDown: controller.onSecondaryTapDown,
        onSecondaryTapUp: (details) => controller.onSecondaryTap(Get.context!, details),
        onLongPress: controller.onLongPress,
        child: Obx(() => ListTile(
              mouseCursor: MouseCursor.defer,
              dense: SettingsSvc.settings.denseChatTiles.value,
              visualDensity: SettingsSvc.settings.denseChatTiles.value ? VisualDensity.compact : null,
              minVerticalPadding: SettingsSvc.settings.denseChatTiles.value ? 7.5 : 10,
              title: Obx(() => ChatTitle(
                    parentController: controller,
                    style: context.theme.textTheme.bodyLarge!.copyWith(
                      fontWeight: controller.shouldHighlight.value ? FontWeight.w600 : null,
                    ),
                  )),
              subtitle: controller.subtitle ??
                  Obx(() => ChatSubtitle(
                        parentController: controller,
                        style: context.theme.textTheme.bodyMedium!.copyWith(
                          color: controller.shouldHighlight.value
                              ? context.theme.colorScheme.onSurface
                              : context.theme.colorScheme.outline,
                          height: 1.5,
                        ),
                      )),
              leading: leading,
              trailing: SamsungTrailing(parentController: controller),
            )),
      ),
    );

    return ChatStateScope(
      chatState: controller.chatState,
      child: Obx(() {
        NavigationSvc.listener.value;
        return AnimatedContainer(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: controller.isSelected
                ? context.theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
                : shouldPartialHighlight
                    ? context.theme.colorScheme.surfaceContainerHighest
                    : shouldHighlight
                        ? context.theme.colorScheme.primaryContainer
                        : Colors.transparent,
          ),
          duration: const Duration(milliseconds: 100),
          child: NavigationSvc.isAvatarOnly(context)
              ? InkWell(
                  mouseCursor: MouseCursor.defer,
                  onTap: () => controller.onTap(context),
                  onSecondaryTapDown: controller.onSecondaryTapDown,
                  onSecondaryTapUp: (details) => controller.onSecondaryTap(Get.context!, details),
                  onLongPress: controller.onLongPress,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 6.0),
                    child: Center(
                      child: FittedBox(fit: BoxFit.scaleDown, child: leading),
                    ),
                  ),
                )
              : child,
        );
      }),
    );
  }
}

class SamsungTrailing extends CustomStateful<ConversationTileController> {
  const SamsungTrailing({super.key, required super.parentController});

  @override
  State<StatefulWidget> createState() => _SamsungTrailingState();
}

class _SamsungTrailingState extends CustomState<SamsungTrailing, void, ConversationTileController>
    with TrailingStateMixin<SamsungTrailing> {
  @override
  Widget build(BuildContext context) {
    final chatState = ChatStateScope.of(context);
    return Obx(() {
      final message = chatState.latestMessage.value;
      final indicator = computeIndicatorText(chatState.latestMessageStatus.value, controller.chat.isGroup);
      final hasError = message?.isFailed ?? false;
      final unread = chatState.hasUnreadMessage.value;
      final muteType = chatState.muteType.value;
      final isPinned = chatState.isPinned.value;
      return Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  hasError
                      ? "Error"
                      : "${indicator.isNotEmpty ? "$indicator\n" : ""}${buildDate(message?.dateCreated)}",
                  textAlign: TextAlign.right,
                  style: context.theme.textTheme.bodySmall!.copyWith(
                    color: hasError
                        ? context.theme.colorScheme.error
                        : controller.shouldHighlight.value || unread
                            ? context.theme.colorScheme.onSurface
                            : context.theme.colorScheme.outline,
                    fontWeight: controller.shouldHighlight.value ? FontWeight.w500 : null,
                  ),
                  overflow: TextOverflow.clip,
                )),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isPinned) const SizedBox(width: 5.0),
                if (ChatMuteType.fromKey(muteType) == ChatMuteType.mute)
                  Icon(
                    Icons.notifications_off,
                    color: controller.shouldHighlight.value || unread
                        ? context.theme.colorScheme.onSurface
                        : context.theme.colorScheme.outline,
                    size: 16,
                  ),
                if (ChatMuteType.fromKey(muteType) == ChatMuteType.mute) const SizedBox(width: 2.0),
                if (isPinned) Icon(Icons.star, size: 16, color: context.theme.colorScheme.tertiary),
              ],
            ),
          ],
        ),
      );
    });
  }
}

class UnreadIcon extends CustomStateful<ConversationTileController> {
  const UnreadIcon({super.key, required super.parentController});

  @override
  State<StatefulWidget> createState() => _UnreadIconState();
}

class _UnreadIconState extends CustomState<UnreadIcon, void, ConversationTileController> {
  @override
  void initState() {
    super.initState();
    tag = controller.chat.guid;
    // keep controller in memory since the widget is part of a list
    // (it will be disposed when scrolled out of view)
    forceDelete = false;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final unread = controller.chatState.hasUnreadMessage.value;
      return (unread)
          ? Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.theme.colorScheme.primary,
              ),
              width: 15,
              height: 15,
            )
          : const SizedBox(width: 10, height: 10);
    });
  }
}
