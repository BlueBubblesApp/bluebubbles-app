import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:universal_html/html.dart' as html;

class MessagePopupHolder extends StatefulWidget {
  const MessagePopupHolder({
    super.key,
    required this.child,
    required this.part,
    required this.controller,
    required this.cvController,
    required this.isEditing,
    this.enableGestures = true,
  });

  final Widget child;
  final MessagePart part;
  final MessageState controller;
  final ConversationViewController cvController;
  final bool isEditing;

  /// When false, the [GestureDetector] registers no callbacks, so gestures fall through to descendants (e.g.
  /// collection cards). The widget tree is the same either way, so toggling this never remounts [child].
  final bool enableGestures;

  @override
  State<StatefulWidget> createState() => _MessagePopupHolderState();

  /// Opens the details popup of the message part around [context], or null when there is none or its gestures are
  /// off (e.g. while editing, or inside the popup itself). For descendants that take the right-click themselves.
  static VoidCallback? popupOpenerOf(BuildContext context) {
    final state = context.findAncestorStateOfType<_MessagePopupHolderState>();
    if (state == null) return null;
    // Checked when called: editing can start after the caller built
    return () {
      if (state.mounted && state.widget.enableGestures && !state.widget.isEditing) state.openPopup();
    };
  }
}

class _MessagePopupHolderState extends State<MessagePopupHolder> with ThemeHelpers {
  final GlobalKey globalKey = GlobalKey();
  late final ContextMenuController _attachmentMenu = ContextMenuController(onRemove: _stopFollowingScroll);
  ScrollPosition? _menuScroll;

  Message get message => widget.controller.message;

  void openPopup() async {
    HapticFeedback.lightImpact();
    final size = globalKey.currentContext?.size;
    Offset? childPos = (globalKey.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero);
    widget.cvController.focusNode.unfocus();
    widget.cvController.subjectFocusNode.unfocus();
    if (size == null || childPos == null) return;
    childPos = Offset(
        childPos.dx -
            MediaQueryData.fromView(View.of(context)).padding.left -
            (iOS ? 0 : NavigationSvc.widthChatListLeft(context)),
        childPos.dy);
    final serverDetails = SettingsSvc.serverDetails;
    final minSierra = serverDetails.isMinSierra;
    final minBigSur = serverDetails.isMinBigSur;
    if (!iOS) {
      widget.cvController.selected.add(message);
    }

    if (kIsDesktop || kIsWeb) {
      widget.cvController.showingOverlays = true;
    }
    final chatState = ChatStateScope.of(context);
    // Capture the conversation's theme before pushing the route — if adaptive
    // theming is active, context.theme is already the per-chat theme.
    final capturedTheme = context.theme;
    final capturedIsM3 = ThemeSvc.isMaterialYouActive(context);
    final capturedBubbleExt = capturedTheme.extensions[BubbleColors] as BubbleColors?;
    widget.controller.showingPopup.value = true;
    final result = await Navigator.push(
      iOS ? Get.context! : context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 150),
        pageBuilder: (ctx, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: Theme(
              data: capturedTheme.copyWith(
                // in case some components still use legacy theming
                primaryColor: capturedBubbleExt?.iMessageBubbleColor ?? capturedTheme.colorScheme.primary,
                colorScheme: capturedTheme.colorScheme.copyWith(
                  primary: capturedBubbleExt?.iMessageBubbleColor ?? capturedTheme.colorScheme.primary,
                  onPrimary: capturedBubbleExt?.oniMessageBubbleColor ?? capturedTheme.colorScheme.onPrimary,
                  surface: capturedIsM3 ? null : capturedBubbleExt?.receivedBubbleColor,
                  onSurface: capturedIsM3 ? null : capturedBubbleExt?.onReceivedBubbleColor,
                ),
              ),
              child: ChatStateScope(
                chatState: chatState,
                child: PopupScope(
                  child: MessagePopup(
                    childPosition: childPos!,
                    size: size,
                    part: widget.part,
                    controller: widget.controller,
                    cvController: widget.cvController,
                    serverDetails: MessagePopupServerDetails(
                        minSierra: minSierra, minBigSur: minBigSur, supportsOriginalDownload: serverDetails.supportsOriginalDownload),
                    sendTapback: sendTapback,
                    widthContext: () => mounted ? context : null,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          );
        },
        fullscreenDialog: true,
        opaque: false,
        barrierDismissible: true,
      ),
    );
    widget.controller.showingPopup.value = false;
    if (result != false) {
      widget.cvController.selected.clear();
    }
    if (kIsDesktop || kIsWeb) {
      widget.cvController.showingOverlays = false;
      if (widget.cvController.editing.isEmpty) {
        widget.cvController.focusNode.requestFocus();
      } else {
        // This delay is necessary because there is a second instance of the focus node in the popup which gets focused otherwise
        // The autofocus doesn't seem to work on desktop
        Future.delayed(const Duration(milliseconds: 500),
            () => widget.cvController.editing.last.controller.focusNode?.requestFocus());
      }
    }
  }

  @override
  void dispose() {
    _attachmentMenu.remove();
    super.dispose();
  }

  void _stopFollowingScroll() {
    _menuScroll?.removeListener(_attachmentMenu.remove);
    _menuScroll = null;
  }

  /// Desktop right-click on an attachment: the platform's normal menu with Copy, and More Options for the popup.
  void _showAttachmentMenu(Offset position) {
    // The menu sits where the click was, so it closes when the conversation scrolls away from under it
    _menuScroll = Scrollable.maybeOf(context)?.position?..addListener(_attachmentMenu.remove);
    _attachmentMenu.show(
      context: context,
      contextMenuBuilder: (menuContext) => TapRegion(
        onTapOutside: (_) => _attachmentMenu.remove(),
        child: AdaptiveTextSelectionToolbar.buttonItems(
          anchors: TextSelectionToolbarAnchors(primaryAnchor: position),
          buttonItems: [
            ContextMenuButtonItem(
              type: ContextMenuButtonType.copy,
              onPressed: () {
                _attachmentMenu.remove();
                copyAttachmentsToClipboard(widget.part.attachments);
              },
            ),
            ContextMenuButtonItem(
              label: 'More Options',
              onPressed: () {
                _attachmentMenu.remove();
                openPopup();
              },
            ),
          ],
        ),
      ),
    );
  }

  void sendTapback([String? type, int? part, String? emoji]) {
    HapticFeedback.lightImpact();
    final quick = SettingsSvc.settings.quickTapbackType.value;
    // The quick tapback setting holds the emoji itself for an emoji tapback
    final quickEmoji = type == null && !ReactionTypes.toList().contains(quick);
    final reaction = type ?? (quickEmoji ? ReactionTypes.EMOJI : quick);
    if (quickEmoji) emoji = quick;
    Logger.info("Sending reaction type: $reaction");

    final tempMessage = Message(
      associatedMessageGuid: message.guid,
      associatedMessageType: reaction,
      associatedMessageEmoji: emoji,
      associatedMessagePart: part,
      dateCreated: DateTime.now(),
      hasAttachments: false,
      isFromMe: true,
      handleId: 0,
    );

    Logger.debug("[sendTapback] Creating temp reaction: type=$reaction, parent=${message.guid}",
        tag: "MessageReactivity");

    OutgoingMsgHandler.queue(
      OutgoingReaction(
        chat: message.chat.target ?? ChatStateScope.chatOf(context),
        message: tempMessage,
        selectedMessage: message,
        reaction: reaction,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Same tree whether or not gestures are enabled: collection cards flip enableGestures as they move to and
    // from the front of the fan, and returning the bare child here would remount the media under it each time.
    final disabled = !widget.enableGestures || widget.isEditing;
    return Obx(() {
      final isTempMessage = widget.controller.isSending.value;
      return GestureDetector(
        key: globalKey,
        onDoubleTap: disabled
            ? null
            : SettingsSvc.settings.doubleTapForDetails.value || isTempMessage
                ? () => openPopup()
                : SettingsSvc.settings.enableQuickTapback.value && widget.cvController.chat.isIMessage
                    ? () => sendTapback(null, widget.part.part)
                    : null,
        onLongPress: disabled
            ? null
            : SettingsSvc.settings.doubleTapForDetails.value &&
                    SettingsSvc.settings.enableQuickTapback.value &&
                    widget.cvController.chat.isIMessage &&
                    !isTempMessage
                ? () => sendTapback(null, widget.part.part)
                : () => openPopup(),
        onSecondaryTapUp: disabled
            ? null
            : (details) async {
                if (!kIsWeb && !kIsDesktop) return;
                if (kIsWeb) {
                  (await html.document.onContextMenu.first).preventDefault();
                }
                if (kIsDesktop && widget.part.attachments.isNotEmpty && isNullOrEmpty(widget.part.text)) {
                  _showAttachmentMenu(details.globalPosition);
                  return;
                }
                openPopup();
              },
        child: widget.child,
      );
    });
  }
}

class PopupScope extends InheritedWidget {
  const PopupScope({
    super.key,
    required super.child,
  });

  static PopupScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PopupScope>();
  }

  static PopupScope of(BuildContext context) {
    final PopupScope? result = maybeOf(context);
    assert(result != null, 'No PopupScope found in context');
    return result!;
  }

  @override
  bool updateShouldNotify(PopupScope oldWidget) => true;
}
