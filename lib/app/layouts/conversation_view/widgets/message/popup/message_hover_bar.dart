import 'dart:async';
import 'dart:math';

import 'package:bluebubbles/app/layouts/conversation_view/pages/messages_view.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart'
    as media_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/message_actions.dart'
    as message_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/navigation_actions.dart'
    as navigation_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/text_actions.dart'
    as text_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_action_rules.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_action_context.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_holder.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/part_tapbacks.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/hover_bar_parts.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/sticker_tapback_image.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Shows a bar of quick actions beside a message while the mouse is on its bubble (desktop only), modeled on
/// Discord's: a few tapbacks, the first actions in the order set in settings, and the full popup. Holding Shift shows
/// the others.
class MessageHoverBar extends StatefulWidget {
  const MessageHoverBar({
    super.key,
    required this.messageState,
    required this.part,
    required this.cvController,
    required this.popupKey,
    required this.child,
  });

  final MessageState messageState;
  final MessagePart part;
  final ConversationViewController cvController;

  /// The bubble's popup, for `More` and for sending tapbacks.
  final GlobalKey<MessagePopupHolderState> popupKey;

  /// The bubble.
  final Widget child;

  @override
  State<MessageHoverBar> createState() => _MessageHoverBarState();
}

class _MessageHoverBarState extends State<MessageHoverBar> with ThemeHelpers {
  static const double _buttonSize = HoverBarSurface.buttonSize;
  static const double _padding = HoverBarSurface.padding;

  /// Between the bubble and the bar, with more room past a tapback, which hangs off the bubble's inner corner.
  static const double _gap = HoverBarFit.gap;
  static const double _tapbackGap = 26;

  /// How far the mouse can stray from straight out of the bubble on its way to the bar.
  static const double _drift = 16;

  /// How far above and below the bar the mouse can miss it, as long as it's still beside the bubble.
  static const double _verticalSlack = 48;

  /// The one bar showing, so moving to another message never shows two.
  static _MessageHoverBarState? _current;

  /// The one the mouse is on, which may be waiting for [_current] to let go.
  static _MessageHoverBarState? _hovered;

  /// The bar, while it's showing. Not an [OverlayPortal]: that ties every bubble into the accessibility tree, which the
  /// Windows engine floods with errors, and stalls on, when they scroll.
  OverlayEntry? _entry;

  /// The bar, its gap and the slack above and below.
  final _barKey = GlobalKey();
  Timer? _hideTimer;
  Timer? _showTimer;
  Timer? _aimTimer;
  ScrollPosition? _scroll;

  /// Where the bubble was when the bar was last placed beside it.
  Rect? _placedBeside;

  /// The bar's width before Shift or Add Tapback changed its buttons.
  double _fullWidth = 0;
  bool _hovering = false;

  /// Where the mouse last was on the bubble.
  Offset _pointer = Offset.zero;

  /// The mouse left the bubble towards the bar.
  bool _aiming = false;
  bool _shift = false;
  bool _pickingTapback = false;
  late PartTapbacks _tapbacks;
  bool _matching = false;

  MessageState get _state => widget.messageState;
  Message get _message => _state.message;
  Chat get _chat => widget.cvController.chat;
  bool get _isFromMe => _message.isFromMe!;

  /// Not left to [dispose], which is after the bar could rebuild without its bubble.
  @override
  void deactivate() {
    _hide();
    super.deactivate();
  }

  @override
  void dispose() {
    if (_hovered == this) _hovered = null;
    _hovering = false;
    _hide();
    super.dispose();
  }

  void _onEnter(PointerEvent event) {
    _hideTimer?.cancel();
    _stopAiming();
    _hovered = this;
    _hovering = true;
    _pointer = event.position;
    if (_scroll == null) {
      _scroll = Scrollable.maybeOf(context)?.position;
      _scroll?.isScrollingNotifier.addListener(_onScroll);
    }
    _show();
  }

  /// Hides the bar while the messages scroll, and shows it once they stop with the mouse still on this one.
  void _onScroll() {
    if (_scroll?.isScrollingNotifier.value ?? false) {
      _hide();
    } else if (_hovering) {
      // Each step of the wheel is its own scroll, and the bar would flash between them
      _showTimer?.cancel();
      _showTimer = Timer(const Duration(milliseconds: 150), _show);
    }
  }

  void _onExit(PointerEvent event) {
    _hovering = false;
    if (_hovered == this) _hovered = null;
    // Something covering the bubble (the popup) is an exit too, but the mouse hasn't moved then
    if (_current == this && event.position != _pointer && _headsForBar(event.position)) {
      _aiming = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onAim);
      _onAim(event);
    } else {
      _hideSoon();
    }
  }

  void _hideSoon() {
    // Moving onto the bar leaves the bubble first, then cancels this right away
    _hideTimer?.cancel();
    _hideTimer = Timer(Duration.zero, _hide);
  }

  /// Follows the mouse on its way to the bar, over whatever is in between.
  void _onAim(PointerEvent event) {
    _aimTimer?.cancel();
    if (_headsForBar(event.position)) {
      _aimTimer = Timer(const Duration(milliseconds: 300), _giveUp);
    } else {
      _giveUp();
    }
  }

  void _giveUp() {
    _hide();
    _hovered?._show();
  }

  void _stopAiming() {
    _aimTimer?.cancel();
    if (!_aiming) return;
    _aiming = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAim);
  }

  /// Whether [position] is on the bar, or between it and where the mouse left the bubble. The outer edge is an arc,
  /// like a hand moves the mouse: straight out of the bubble, then bending to the bar's far end.
  bool _headsForBar(Offset position) {
    final bar = _barKey.currentContext?.findRenderObject() as RenderBox?;
    if (bar == null || !bar.hasSize) return false;
    final rect = (bar.localToGlobal(Offset.zero) & bar.size).inflate(4);
    if (rect.contains(position)) return true;
    final (near, far) = _isFromMe ? (rect.right, rect.left) : (rect.left, rect.right);
    // The bar's side facing the mouse, and the other one
    final (facing, other) = _pointer.dy < rect.center.dy ? (rect.top, rect.bottom) : (rect.bottom, rect.top);
    final bubble = context.findRenderObject() as RenderBox;
    final edge = bubble.localToGlobal(Offset(_isFromMe ? 1 : bubble.size.width - 1, 0)).dx;
    // Room to drift while leaving, only beside the bubble, so moving up or down still goes to the next message
    final start = _pointer.dy + (facing < other ? -_drift : _drift);
    final approach = Path()
      ..moveTo(_pointer.dx, _pointer.dy)
      ..lineTo(edge, _pointer.dy)
      ..lineTo(edge, start)
      ..quadraticBezierTo(far, start, far, facing)
      ..lineTo(far, other)
      ..lineTo(near, other)
      ..close();
    return approach.contains(position);
  }

  bool _barContains(Offset pointer) {
    final bar = _barKey.currentContext?.findRenderObject() as RenderBox?;
    return bar != null && bar.hasSize && (Offset.zero & bar.size).contains(bar.globalToLocal(pointer));
  }

  void _show({bool matched = false}) {
    if (_matching) return;
    // The gap lets the mouse through to the message behind it
    final current = _current;
    if (current != null && current != this && (current._aiming || current._barContains(_pointer))) return;
    if (!SettingsSvc.settings.hoverBar.value) return;
    if (_entry != null || widget.cvController.showingOverlays || widget.cvController.inSelectMode.value) return;
    if (widget.cvController.isEditing(_message.guid!, widget.part.part)) return;
    if (_scroll?.isScrollingNotifier.value ?? false) return;
    final messages = context.findAncestorStateOfType<MessagesViewState>();
    final overlay = messages?.hoverBarOverlay.currentState;
    if (messages == null || overlay == null) return;
    if (!matched) {
      _tapbacks = PartTapbacks(
        state: _state,
        part: widget.part.part,
        chat: _chat,
        send: ([type, part, emoji]) => widget.popupKey.currentState?.sendTapback(type, part, emoji),
      );
      _tapbacks.load(onStickerMatched: () => _entry?.markNeedsBuild());
      // Which sticker yours is decides where it goes, so it's known first rather than moving once the bar is up
      if (_tapbacks.matching case final matching?) {
        _matching = true;
        unawaited(
          matching.timeout(const Duration(milliseconds: 150), onTimeout: () {}).then((_) {
            _matching = false;
            if (mounted && _hovering) _show(matched: true);
          }),
        );
        return;
      }
    }
    if (_current != this) _current?._hide();
    _current = this;
    _pickingTapback = false;
    _fullWidth = 0;
    _shift = HardwareKeyboard.instance.isShiftPressed;
    HardwareKeyboard.instance.addHandler(_onKey);
    final themes = InheritedTheme.capture(from: context, to: messages.context);
    _entry = OverlayEntry(builder: (_) => themes.wrap(Builder(builder: (context) => _bar(context, overlay))));
    overlay.insert(_entry!);
    _follow(_entry!, overlay);
    // Recent sticker tapbacks draw from it
    if (_canSendStickers && !StickerLibrarySvc.loaded.value) {
      StickerLibrarySvc.load().then((_) => _entry?.markNeedsBuild());
    }
  }

  /// Keeps the bar beside the bubble as it moves or changes size, like when its image loads. Only checks on frames drawn
  /// anyway.
  void _follow(OverlayEntry entry, OverlayState overlay) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_entry != entry || !mounted) return;
      if (_bubbleRect(overlay) != _placedBeside) entry.markNeedsBuild();
      _follow(entry, overlay);
    });
  }

  Rect _bubbleRect(OverlayState overlay) {
    final box = context.findRenderObject() as RenderBox;
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    return overlayBox.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
  }

  void _hide() {
    _hideTimer?.cancel();
    _showTimer?.cancel();
    _stopAiming();
    if (!_hovering) {
      _scroll?.isScrollingNotifier.removeListener(_onScroll);
      _scroll = null;
    }
    if (_current != this) return;
    _current = null;
    HardwareKeyboard.instance.removeHandler(_onKey);
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  bool _onKey(KeyEvent event) {
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shift != _shift) {
      _shift = shift;
      _entry?.markNeedsBuild();
    }
    return false;
  }

  bool _canSend(String tapback) =>
      ReactionTypes.toList().contains(tapback) ||
      (PartTapbacks.isStickerKey(tapback)
          // Not one whose image isn't here to draw yet
          ? StickerLibrarySvc.cachedThumbnails.contains(PartTapbacks.recentSticker(tapback)?.identifier)
          : SettingsSvc.serverDetails.supportsEmojiTapbacks);

  /// Up to [count] of the tapbacks used most in this chat, with yours always among them.
  List<String> _quickTapbacks(int count) {
    final most = {
      ...PrefsSvc.messaging.getChatTapbacks(chatGuid: _chat.guid).where(_canSend),
      ReactionTypes.LOVE,
      ReactionTypes.LIKE,
      ReactionTypes.LAUGH,
    }.take(count).toList();
    final own = _tapbacks.own;
    if (own != null && most.isNotEmpty && !most.any(_tapbacks.isOwn)) most.last = own;
    return most;
  }

  /// The named tapbacks, yours, then emoji and stickers used here or in other chats, with the [shown] ones last.
  List<String> _moreTapbacks(List<String> shown) => {
    ...{
      ...ReactionTypes.toList(),
      if (!shown.any(_tapbacks.isOwn)) ?_tapbacks.own,
      ...PrefsSvc.messaging
          .getRecentTapbackEmojis(chatGuid: _chat.guid)
          .where((e) => _canSend(e) && !_tapbacks.isOwn(e)),
    }.difference(shown.toSet()),
    ...shown,
  }.toList();

  void _react(String tapback) => unawaited(_tapbacks.toggle(tapback, context: context, close: _hide));

  Widget? _stickerImage(String tapback) {
    if (tapback == PartTapbacks.ownStickerItem) {
      return StickerTapbackImage(attachment: _tapbacks.sticker?.attachments.firstOrNull);
    }
    if (!Capabilities.hasLocalFileSystem) return null;
    final sticker = PartTapbacks.recentSticker(tapback);
    return sticker == null
        ? null
        : Image.file(StickerLibrarySvc.thumbnailFile(sticker.identifier), fit: BoxFit.contain);
  }

  /// Returns to the text field last typed in, unless it still has the focus. Runs before the button's own action.
  void _focusTextField() {
    final controller = widget.cvController;
    final editing = controller.editing.map((e) => e.controller.focusNode).nonNulls;
    if ([...editing, controller.focusNode, controller.subjectFocusNode].any((node) => node.hasFocus)) return;
    (editing.lastOrNull ?? controller.lastFocusedNode).requestFocus();
  }

  void _openPopup() {
    _hide();
    widget.popupKey.currentState?.openPopup();
  }

  bool get _canSendStickers => SettingsSvc.serverDetails.supportsStickerTapbacks;

  void _pickTapback() {
    _hide();
    unawaited(_tapbacks.pick(context, close: _hide));
  }

  bool get _hasText => _state.canCopyText(widget.part);

  bool get _hasFile => !_message.isInteractive && _state.canSave(widget.part);

  /// What [action] runs, or null when it doesn't apply to this message.
  void Function(MessagePopupActionContext)? _handler(DetailsMenuAction action) => switch (action) {
    DetailsMenuAction.Edit when _state.isEditable(_chat, widget.part) && _state.isRecentEnoughToEdit => _edit,
    DetailsMenuAction.Reply when _state.canReply(_chat) => navigation_actions.reply,
    DetailsMenuAction.Forward when _state.canForward => navigation_actions.forward,
    DetailsMenuAction.CopyText when _hasText => text_actions.copyText,
    DetailsMenuAction.CopyText when _hasFile => media_actions.copyAttachment,
    DetailsMenuAction.Save when _hasFile => media_actions.downloadAttachment,
    DetailsMenuAction.Bookmark => message_actions.toggleBookmark,
    DetailsMenuAction.RemindLater => message_actions.remindLater,
    DetailsMenuAction.SelectMultiple => (ctx) {
      // The popup selects its message as it opens, except on iOS, where the action does
      if (!iOS) widget.cvController.selected.add(_message);
      message_actions.selectMultiple(ctx);
    },
    DetailsMenuAction.UndoSend when _state.isUnsendable(_chat, widget.part) && _state.isRecentEnoughToUnsend => (ctx) => _confirm(
      'Undo sending this message?',
      yesText: action.text,
      onYes: () => message_actions.unsend(ctx),
    ),
    DetailsMenuAction.Delete => (ctx) => _confirm(
      'Delete this message?',
      yesText: action.text,
      onYes: () => message_actions.delete(ctx),
    ),
    _ => null,
  };

  /// Asks first, as these can't be undone and are one click away here, where Shift swaps the buttons under the mouse.
  void _confirm(String title, {required String yesText, required VoidCallback onYes}) {
    final navigator = Navigator.of(context, rootNavigator: true);
    showAreYouSure(
      context,
      title: title,
      noText: 'Cancel',
      yesText: yesText,
      yesIsDestructive: true,
      yesColor: context.theme.colorScheme.error,
      onNo: navigator.pop,
      onYes: () {
        navigator.pop();
        onYes();
      },
    );
  }

  void _edit(MessagePopupActionContext ctx) {
    message_actions.edit(ctx);
    // The popup does this as it closes
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.cvController.editing.lastOrNull?.controller.focusNode?.requestFocus(),
    );
  }

  void _run(DetailsMenuAction action) {
    _hide();
    // It may be too late to edit or unsend by now
    final handler = _handler(action);
    if (handler == null) return;
    final server = SettingsSvc.serverDetails;
    handler(
      MessagePopupActionContext(
        context: context,
        widthContext: context,
        cvController: widget.cvController,
        messageState: _state,
        message: _message,
        part: widget.part,
        chat: _chat,
        service: MessagesSvc(_chat.guid),
        serverDetails: MessagePopupServerDetails(
          supportsOriginalDownload: server.supportsOriginalDownload,
          supportsStickerTapbacks: server.supportsStickerTapbacks,
        ),
        action: action,
        // No popup to close
        popDetails: ({bool returnVal = true}) {},
        showSnack: showSnackbar,
        dmChat: null,
        isEmbeddedMedia: false,
      ),
    );
  }

  /// At most [limit] buttons, dropping quick tapbacks before the last action, or none when that's too few. With Shift,
  /// the actions left out, up to [shiftLimit] buttons.
  List<Widget> _buttons(BuildContext context, int limit, int shiftLimit) {
    final canTapback = _state.canTapback(_chat);
    _tapbacks.load(onStickerMatched: () => _entry?.markNeedsBuild());
    Widget tapback(String e) => HoverBarTapback(
      e,
      sticker: _stickerImage(e),
      selectedColor: _tapbacks.isOwn(e) ? context.theme.colorScheme.bubble(context, _chat.isIMessage) : null,
      onTap: () => _react(e),
    );
    final picking = _pickingTapback && canTapback;
    final items = HoverBarFit.items(
      HoverBarFit.offered(SettingsSvc.settings.hoverActions, (e) => _handler(e) != null),
      limit: limit,
      shiftLimit: shiftLimit,
      canTapback: canTapback,
      shift: _shift && !picking,
    );
    if (items == null) return [];
    if (picking) {
      // In the space the bar already has
      final quickTapbacks = _quickTapbacks(items.tapbacks ?? 0);
      final more = _moreTapbacks(quickTapbacks);
      final room = quickTapbacks.length + items.actions.length + 1;
      return [
        for (final e in more.take(room)) tapback(e),
        if (SettingsSvc.serverDetails.supportsEmojiTapbacks)
          HoverBarButton.icon(
            Icons.add,
            tooltip: _canSendStickers ? 'Emoji & Stickers' : 'More Emoji',
            onTap: _pickTapback,
          )
        else if (more.length > room)
          HoverBarButton.icon(Icons.add, tooltip: 'More Tapbacks', onTap: _openPopup),
      ];
    }
    return hoverBarButtons(
      items,
      tapbacks: (count) => _quickTapbacks(count).map(tapback),
      onAddTapback: () {
        _pickingTapback = true;
        _entry?.markNeedsBuild();
      },
      action: (action) => HoverBarButton.action(
        context,
        action,
        tooltip: switch (action) {
          DetailsMenuAction.Bookmark => _message.isBookmarked ? 'Remove Bookmark' : 'Add Bookmark',
          DetailsMenuAction.CopyText when !_hasText => DetailsMenuAction.CopyAttachment.text,
          _ => null,
        },
        onTap: () => _run(action),
      ),
      onMore: _openPopup,
    );
  }

  /// Scrolls the messages with the wheel over the bar, which is on top of them.
  void _onPointerSignal(PointerSignalEvent event) {
    final scroll = _scroll;
    if (event is! PointerScrollEvent || scroll == null) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final delta = (event as PointerScrollEvent).scrollDelta.dy;
      scroll.pointerScroll(axisDirectionIsReversed(scroll.axisDirection) ? -delta : delta);
    });
  }

  /// [child] popping in from the bubble's side as the bar shows.
  Widget _popIn(BuildContext context, Widget child) {
    final still = SettingsSvc.settings.reduceMotion.value || MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: still ? Duration.zero : const Duration(milliseconds: 70),
      curve: Curves.easeOutCubic,
      builder: (context, shown, child) => Opacity(
        opacity: shown,
        child: Transform.scale(
          scale: 0.9 + 0.1 * shown,
          alignment: _isFromMe ? Alignment.centerRight : Alignment.centerLeft,
          // Scales the bar as an image. Drawn at each size instead, icons this small jitter
          filterQuality: shown < 1 ? FilterQuality.medium : null,
          child: child,
        ),
      ),
      child: child,
    );
  }

  Widget _bar(BuildContext context, OverlayState overlay) {
    // Read here so the bar follows tapbacks and sending while it's up
    return Obx(() {
      final overlayBox = overlay.context.findRenderObject() as RenderBox;
      final bubble = _placedBeside = _bubbleRect(overlay);
      final gap = _state.tapbacksForPartId(widget.part.part).isEmpty ? _gap : _tapbackGap;
      final edge = _isFromMe ? bubble.right : overlayBox.size.width - bubble.left;
      final fit = HoverBarFit.beside(bubble.width, room: edge, gap: gap);
      if (fit < 1) return const SizedBox.shrink();
      final widest = HoverBarFit.besideWidest(NavigationSvc.width(this.context), room: edge);
      final buttons = _buttons(context, min(fit, widest), HoverBarFit.across(overlayBox.size.width));
      if (buttons.isEmpty) return const SizedBox.shrink();
      final width = buttons.length * _buttonSize + 2 * _padding;
      if (!_shift && !_pickingTapback) _fullWidth = width;
      // A shorter bar keeps the space, or the mouse could end up off it
      final space = max(width, _fullWidth);
      const height = _buttonSize + 2 * _padding;
      // Centered on what shows of the bubble. The messages go on behind the header, whose height is in the top padding
      final header = MediaQuery.paddingOf(context).top;
      final visibleTop = max(bubble.top, header);
      final visibleBottom = min(bubble.bottom, overlayBox.size.height);
      final top = ((visibleTop + visibleBottom - height) / 2).clamp(
        header,
        max(header, overlayBox.size.height - height),
      );
      final slack = max(0.0, min(_verticalSlack, (visibleBottom - visibleTop - height) / 2));
      return Stack(
        children: [
          Positioned(
            // Only the actions for Shift can need more room than there is, and go over the message
            left: _isFromMe
                ? max(HoverBarFit.margin, bubble.left - gap - space)
                : min(bubble.right, overlayBox.size.width - HoverBarFit.margin - space - gap),
            top: top - slack,
            width: space + gap,
            child: Listener(
              onPointerSignal: _onPointerSignal,
              // The gap and slack count as the bar, so crossing them doesn't hide it, but clicks go through them
              child: MouseRegion(
                key: _barKey,
                opaque: false,
                hitTestBehavior: HitTestBehavior.translucent,
                onEnter: (_) {
                  _hideTimer?.cancel();
                  _stopAiming();
                },
                onExit: (_) {
                  // Still on the bubble when a bar over it shrinks as Shift is let go
                  if (!_hovering) _hideSoon();
                },
                child: Padding(
                  padding: EdgeInsets.fromLTRB(_isFromMe ? 0 : gap, slack, _isFromMe ? gap : 0, slack),
                  child: Align(
                    // The tapbacks open where the mouse is, on Add Tapback
                    alignment: _isFromMe && !_pickingTapback ? Alignment.centerRight : Alignment.centerLeft,
                    heightFactor: 1,
                    // Clicks count as in the text field, so it keeps the focus, or gets it back once a dialog closes
                    child: TextFieldTapRegion(
                      child: Listener(
                        onPointerUp: (_) => _focusTextField(),
                        child: _popIn(context, HoverBarSurface(buttons: buttons)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: _onEnter,
      onHover: (event) {
        _pointer = event.position;
        if (_hovering) _show();
      },
      onExit: _onExit,
      child: widget.child,
    );
  }
}
