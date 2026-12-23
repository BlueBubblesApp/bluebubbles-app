import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/media_actions.dart'
    as popup_media_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/message_actions.dart'
    as popup_message_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/navigation_actions.dart'
    as popup_navigation_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/actions/text_actions.dart'
    as popup_text_actions;
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/details_menu_action.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_action_context.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/part_tapbacks.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/popup_layout.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/reaction_picker_clipper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/emoji_tapback_picker.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/widgets/reaction_details.dart';
import 'package:bluebubbles/app/layouts/findmy/findmy_pin_clipper.dart';
import 'package:bluebubbles/app/wrappers/bb_app_bar.dart';
import 'package:bluebubbles/app/wrappers/bb_scaffold.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_action_rules.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/text/bubble_text_selection.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';
import 'package:flutter/cupertino.dart' as cupertino;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide BackButton;
import 'package:bluebubbles/database/models.dart' hide PayloadType;
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/tapback_icon.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reaction/sticker_tapback_image.dart';
import 'package:bluebubbles/models/library_sticker.dart';
import 'package:get/get.dart';
import 'package:sprung/sprung.dart';
import 'package:universal_io/io.dart';

export 'package:bluebubbles/app/layouts/conversation_view/widgets/message/popup/message_popup_action_context.dart'
    show MessagePopupServerDetails;

class MessagePopup extends StatefulWidget {
  final Offset childPosition;
  final Size size;
  final Widget child;
  final MessagePart part;
  final MessageState controller;
  final ConversationViewController cvController;
  final MessagePopupServerDetails serverDetails;
  final Function([String? type, int? part, String? emoji]) sendTapback;
  final BuildContext? Function() widthContext;

  const MessagePopup({
    super.key,
    required this.childPosition,
    required this.size,
    required this.child,
    required this.part,
    required this.controller,
    required this.cvController,
    required this.serverDetails,
    required this.sendTapback,
    required this.widthContext,
  });

  @override
  State<StatefulWidget> createState() => _MessagePopupState();
}

class _MessagePopupState extends State<MessagePopup> with TickerProviderStateMixin, ThemeHelpers {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    animationBehavior: AnimationBehavior.preserve,
  );

  /// The iOS menu fading in as the popup opens.
  late final Animation<double> _menuFade = CurvedAnimation(
    parent: controller,
    curve: const Interval(0.0, .9, curve: Curves.ease),
    reverseCurve: Curves.easeInCubic,
  );

  /// The iOS preview lifting from where the bubble sat in the list to above the menu ([IosPopupLayout.lift]).
  late final AnimationController _liftController =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
  late final Animation<double> _lift = CurvedAnimation(parent: _liftController, curve: Curves.easeOutBack);

  /// Most actions the iOS menu shows, "More..." included; the rest are behind "More...".
  static const int _maxMenuRows = 5;

  /// Actions the Material / Samsung app bar shows as icons, the overflow menu included.
  static const int _appBarActions = 5;

  /// The shortest a menu row is; rows grow with the text size ([_menuRowHeight]).
  static double get _minMenuRowHeight => kIsDesktop || kIsWeb ? 56 : 48;

  /// The text selected in the iOS preview, which Copy and Share act on instead of the whole message.
  BubbleSelection? _selection;

  /// The actions the iOS menu shows as rows, not behind "More...".
  Set<DetailsMenuAction> _shownActions = {};

  /// Tapbacks on this part.
  List<Message> get reactions => _tapbacks.all;
  late double materialOffset = widget.childPosition.dy +
      EdgeInsets.fromViewPadding(
        View.of(context).viewInsets,
        View.of(context).devicePixelRatio,
      ).bottom;
  late Chat? dmChat = ChatsSvc.allChats.firstWhereOrNull((chat) =>
      !chat.isGroup &&
      chat.handles.firstWhereOrNull((handle) => handle.address == message.handleRelation.target?.address) != null);

  late final PartTapbacks _tapbacks = PartTapbacks(
    state: widget.controller,
    part: part.part,
    chat: chat,
    send: widget.sendTapback,
  );

  // Emoji you've reacted with, newest first (not the pickers' typed-emoji recents)
  late final List<String> recentEmojis = PrefsSvc.messaging.getRecentTapbackEmojis(chatGuid: chat.guid);

  ConversationViewController get cvController => widget.cvController;

  MessagesService get service => MessagesSvc(chat.guid);

  Chat get chat => widget.cvController.chat;

  MessagePart get part => widget.part;

  Message get message => widget.controller.message;

  bool get isSent {
    final isSending = widget.controller.isSending.value;
    final hasError = widget.controller.hasError.value;
    // Send Later messages aren't sent yet, whatever the server says: there's nothing to reply or react to
    return !isSending && !hasError && !message.isSendLater;
  }

  // A Genmoji part is a text bubble, so attachment actions don't apply to it
  bool get showDownload =>
      (isSent &&
          part.attachments.isNotEmpty &&
          !part.hasInlineAttachments &&
          part.attachments.where((element) => AttachmentsSvc.hasLocalFile(element)).isNotEmpty) ||
      isEmbeddedMedia;

  /// Whether the preview's text can be selected in place: only iOS draws a preview, and only text bubbles allow it.
  bool get _selectsInPreview =>
      iOS &&
      !part.shouldRedact &&
      !message.hasApplePayloadData &&
      !message.isLegacyUrlPreview &&
      !message.isInteractive &&
      (part.attachments.isEmpty || part.hasInlineAttachments);

  bool get showRefreshPreview =>
      message.isLegacyUrlPreview || message.payloadData?.type == PayloadType.url || message.isPhotoSlideshow;

  bool get canOpenInImageViewer =>
      part.attachments.length == 1 && !part.hasInlineAttachments && part.attachments.first.mimeStart == "image";

  late bool isEmbeddedMedia = (message.balloonBundleId == "com.apple.Handwriting.HandwritingProvider" ||
          message.balloonBundleId == "com.apple.DigitalTouchBalloonProvider") &&
      File(message.interactiveMediaPath!).existsSync();

  bool get minSierra => widget.serverDetails.minSierra;

  bool get minBigSur => widget.serverDetails.minBigSur;

  bool get supportsOriginalDownload => widget.serverDetails.supportsOriginalDownload;

  BuildContext get widthContext => widget.widthContext.call() ?? context;

  bool get _canReply => widget.controller.canReply(chat);

  bool get _showTapbackPicker => widget.controller.canTapback(chat);

  @override
  void initState() {
    super.initState();
    controller.forward();
    _liftController.forward();
    // Recent sticker tapbacks draw from, and send, the library's copies
    if (widget.serverDetails.supportsStickerTapbacks) {
      StickerLibrarySvc.load().then((_) {
        if (mounted) setState(() {});
      });
    }
    _tapbacks.load(
      onStickerMatched: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _liftController.dispose();
    controller.dispose();
    super.dispose();
  }

  /// A menu row's height: [_minMenuRowHeight], or the text's line plus the row's padding when the text is larger.
  /// Rows are all this tall, so the iOS menu knows how many fit.
  double _menuRowHeight(BuildContext context) {
    final style = context.theme.textTheme.bodyLarge!;
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) * (style.height ?? 1.2);
    return max(_minMenuRowHeight, line + 16);
  }

  Future<void> _pickEmojiTapback() async {
    final picked = await showEmojiTapbackPicker(context, stickers: widget.serverDetails.supportsStickerTapbacks);
    if (!mounted) return;
    switch (picked) {
      case EmojiTapbackPick(:final emoji):
        await _tapbacks.toggle(emoji, context: context, close: popDetails);
      case StickerTapbackPick(:final sticker):
        await _tapbacks.sendSticker(sticker, close: popDetails);
      case null:
        break;
    }
  }

  /// Recent emoji, and recent stickers the library still has, apart from your current sticker tapback, which the row
  /// already shows first
  bool _showRecent(String recent) =>
      !PartTapbacks.isStickerKey(recent) || (PartTapbacks.recentSticker(recent) != null && !_tapbacks.isOwn(recent));

  // The size emoji draw at in the row (_emojiTapbackGlyph)
  Widget _recentStickerGlyph(LibrarySticker sticker) => SizedBox.square(
        dimension: 26,
        child: Obx(
          () => StickerLibrarySvc.cachedThumbnails.contains(sticker.identifier)
              ? Image.file(StickerLibrarySvc.thumbnailFile(sticker.identifier), fit: BoxFit.contain)
              : Icon(Icons.sticky_note_2_outlined, size: 20, color: context.theme.colorScheme.outline),
        ),
      );

  // Drawn like ReactionWidget._customGlyph, which centres emoji correctly. 26, not the icons' 22, so they read the same
  Widget _emojiTapbackGlyph(String emoji) => SizedBox.square(
        dimension: 26,
        child: FittedBox(
          child: Text(emoji,
              style: const TextStyle(
                  height: 1, leadingDistribution: TextLeadingDistribution.even, fontFamily: 'Apple Color Emoji')),
        ),
      );

  /// Fades the row's edges, so an item scrolled half out of view fades rather than being cut.
  Widget _fadeScrollEdges(Widget child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final edge = min(12 / max(bounds.width, 1), 0.5);
          return LinearGradient(
            colors: const [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
            stops: [0, edge, 1 - edge, 1],
          ).createShader(bounds);
        },
        child: child,
      );

  static const double _addEmojiCircleSize = 45;
  static const double _addEmojiCircleGap = 6;
  static const double _addEmojiCircleRoom = _addEmojiCircleSize + _addEmojiCircleGap;

  /// The tapback panel with the add-emoji circle beside it, on the side away from the screen edge it's pinned to.
  Widget _withAddEmojiCircle(Widget panel) {
    if (!SettingsSvc.serverDetails.supportsEmojiTapbacks) return panel;
    // Centered on the panel's pill (its items plus 5 around them; ReactionPickerClipper keeps the bottom 15 for the
    // thought-bubble dots). Only iOS pads the items vertically, so the pill is 55 tall there and 44 elsewhere.
    final circle = Padding(
      padding: EdgeInsets.only(top: max(0, ((iOS ? 55 : 44) - _addEmojiCircleSize) / 2)),
      child: _addEmojiCircle(context),
    );
    const gap = SizedBox(width: _addEmojiCircleGap);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: message.isFromMe! ? [circle, gap, panel] : [panel, gap, circle],
    );
  }

  Color _tapbackPanelColor(BuildContext context) =>
      context.theme.colorScheme.surfaceContainerHighest.withAlpha(iOS ? 150 : 255).lightenOrDarken(iOS ? 0 : 10);

  // On iOS this "shadow" is the panel's own colour laid under it, which gives it its density
  Shadow _tapbackPanelShadow(BuildContext context) => iOS
      ? BoxShadow(color: _tapbackPanelColor(context))
      : BoxShadow(color: context.theme.colorScheme.shadow, blurRadius: 2);

  /// Opens the full emoji picker. Drawn exactly like the tapback panel, so the two read as a set.
  Widget _addEmojiCircle(BuildContext context) {
    return ClipShadowPath(
      shadow: _tapbackPanelShadow(context),
      clipper: const _CircleClipper(),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
        child: Material(
          color: _tapbackPanelColor(context),
          child: InkWell(
            onTap: _pickEmojiTapback,
            child: SizedBox.square(
              dimension: _addEmojiCircleSize,
              child: Icon(iOS ? cupertino.CupertinoIcons.add : Icons.add,
                  size: 24, color: context.theme.colorScheme.outline),
            ),
          ),
        ),
      ),
    );
  }

  void popDetails({bool returnVal = true}) {
    Navigator.popUntil(context, (route) => route is! DialogRoute);
    Navigator.of(context).pop(returnVal);
  }

  static const double _edgeMargin = IosPopupLayout.edgeMargin;

  /// The tapback row's items and how it fits in [availableWidth]: wrapped onto two rows of three ([wraps]) when it
  /// doesn't fit and can't scroll, scrolling within [scrollWidth] when emoji tapbacks are on (they need a v2 server and
  /// macOS 15). [width] is the panel's.
  _TapbackRow _tapbackRow(double availableWidth) {
    final emojiTapbacks = SettingsSvc.serverDetails.supportsEmojiTapbacks;
    final ownEmoji = _tapbacks.type == ReactionTypes.EMOJI ? _tapbacks.emoji : null;
    // As in Messages: one scrolling row of tapbacks, yours, then recents. Sticker tapbacks need the same server and
    // macOS as emoji ones; a recent sticker shows only while the library still has it.
    final items = [
      ...ReactionTypes.toList(),
      if (emojiTapbacks && _tapbacks.sticker != null) PartTapbacks.ownStickerItem,
      if (emojiTapbacks) ...{?ownEmoji, ...recentEmojis.where(_showRecent)},
    ];
    final contentWidth = _tapbackItemWidth * items.length + 10;
    final wraps = !emojiTapbacks && contentWidth > availableWidth;
    // At most about 7.5 items, so the half item shows the row scrolls
    final scrollWidth = max(min(availableWidth - 10 - _addEmojiCircleRoom, _tapbackItemWidth * 7.5), 0.0);
    final width = wraps
        ? _tapbackItemWidth * 3 + 10
        : emojiTapbacks
            ? min(contentWidth, scrollWidth + 10) + _addEmojiCircleRoom
            : contentWidth;
    return (items: items, wraps: wraps, scrollWidth: scrollWidth, width: width);
  }

  /// A tapback item's width: its icon / emoji plus padding ([_tapbackItem]).
  double get _tapbackItemWidth => iOS ? 45.0 : 44.0;

  @override
  Widget build(BuildContext context) {
    final paneWidth = NavigationSvc.width(widthContext);
    // childPosition is relative to the whole window on iOS and to the conversation pane elsewhere
    final popupWidth = iOS ? context.width : paneWidth;
    final isFromMe = message.isFromMe!;
    // The real room at the picker's anchor; childPosition.dx already allows for an avatar
    final pickerAvailableWidth = isFromMe
        ? paneWidth - _edgeMargin - _edgeMargin
        : popupWidth - (widget.childPosition.dx + IosPopupLayout.overlayIndent) - _edgeMargin;
    final tapbackRow = _tapbackRow(pickerAvailableWidth);
    final picker = _showTapbackPicker ? _tapbackPicker(context, tapbackRow) : null;

    return Theme(
      data: context.theme.copyWith(
        // in case some components still use legacy theming
        primaryColor: context.theme.colorScheme.bubble(context, chat.isIMessage),
        colorScheme: context.theme.colorScheme.copyWith(
          primary: context.theme.colorScheme.bubble(context, chat.isIMessage),
          onPrimary: context.theme.colorScheme.onBubble(context, chat.isIMessage),
          surface: ThemeSvc.isMaterialYouActive(context)
              ? null
              : (context.theme.extensions[BubbleColors] as BubbleColors?)?.receivedBubbleColor,
          onSurface: ThemeSvc.isMaterialYouActive(context)
              ? null
              : (context.theme.extensions[BubbleColors] as BubbleColors?)?.onReceivedBubbleColor,
        ),
      ),
      child: TitleBarWrapper(
        child: BBScaffold(
          extendBodyBehindAppBar: true,
          safeAreaLeft: false,
          safeAreaRight: false,
          // The popup opens over a still-collapsing keyboard. Keep the body full-screen and its bottom edge fixed so
          // positions are screen-anchored and don't ride the inset animation down.
          resizeToAvoidBottomInset: false,
          safeAreaMaintainBottomViewPadding: true,
          backgroundColor: kIsDesktop && iOS && SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
              ? context.theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6)
              : Colors.transparent,
          appBar: iOS
              ? null
              : BBAppBar(
                  backgroundColor: context.theme.colorScheme.surface.oppositeLightenOrDarken(5),
                  automaticallyImplyLeading: false,
                  leadingWidth: 40,
                  toolbarHeight: kIsDesktop ? 80 : 50,
                  leading: Padding(
                    padding: EdgeInsets.only(top: kIsDesktop ? 20 : 0, left: 10.0),
                    child: BackButton(
                      color: context.theme.colorScheme.onSurface,
                      onPressed: () {
                        popDetails();
                        return true;
                      },
                    ),
                  ),
                  actions: buildMaterialDetailsMenu(context),
                ),
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(onTap: popDetails, child: iOS ? _iosBackground(context) : null),
              if (iOS)
                _iosLayout(context, picker: picker, paneWidth: paneWidth)
              else ...[
                if (picker != null)
                  Positioned(
                    bottom: (context.height - materialOffset).clamp(0, context.height - (tapbackRow.wraps ? 200 : 125)),
                    right: isFromMe ? _edgeMargin : null,
                    left: isFromMe ? null : _materialPickerLeft(popupWidth, tapbackRow.width),
                    child: picker,
                  ),
                if (_canReply) _materialReplyButton(context),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The blurred (or, in high performance mode, dimmed) backdrop behind the iOS popup.
  Widget _iosBackground(BuildContext context) {
    if (SettingsSvc.settings.highPerfMode.value) {
      return Container(color: context.theme.colorScheme.surface.withValues(alpha: 0.5));
    }
    final sigma = kIsDesktop && SettingsSvc.settings.windowEffect.value != WindowEffect.disabled ? 10.0 : 30.0;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: Container(color: Colors.transparent.withValues(alpha: 0.1)),
    );
  }

  /// The iOS popup's pieces, placed by [IosPopupLayout] in one layout pass.
  Widget _iosLayout(BuildContext context, {required Widget? picker, required double paneWidth}) {
    final rowHeight = _menuRowHeight(context);
    return CustomMultiChildLayout(
      delegate: IosPopupLayout(
        lift: _lift,
        bubble: widget.childPosition & widget.size,
        startBottom: MediaQuery.sizeOf(context).height - widget.childPosition.dy - widget.size.height,
        isFromMe: message.isFromMe!,
        topInset: max(MediaQuery.paddingOf(context).top + 8, 40),
        minMenuHeight: rowHeight,
      ),
      // In paint order
      children: [
        LayoutId(id: PopupSlot.preview, child: _iosPreview(paneWidth)),
        if (reactions.isNotEmpty)
          LayoutId(
            id: PopupSlot.details,
            child: _popIn(
              ReactionDetails(reactions: reactions),
              alignment: Alignment.topCenter,
              duration: const Duration(milliseconds: 500),
              curve: Sprung.underDamped,
            ),
          ),
        if (picker != null) LayoutId(id: PopupSlot.picker, child: picker),
        LayoutId(id: PopupSlot.menu, child: _iosMenu(context, paneWidth: paneWidth, rowHeight: rowHeight)),
      ],
    );
  }

  /// The message re-rendered above the menu, with a small pop as it lands.
  Widget _iosPreview(double paneWidth) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.8, end: 1),
      curve: Curves.easeOutBack,
      duration: const Duration(milliseconds: 500),
      // Only the curve's overshoot past 1 shows
      builder: (context, scale, child) => Transform.scale(
        scale: max(scale, 1),
        alignment: message.isFromMe! ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: max(widget.size.width, paneWidth * 0.5)),
        // Marked as a clone so anything inside that reacts to shared state by doing work (URL preview refreshes, say)
        // knows not to: this copy and the real bubble both see every signal.
        child: MessageCloneScope(
          child: BubbleSelectionScope(
            onChanged: (selection) {
              if (mounted) setState(() => _selection = selection);
            },
            showsAction: (type) => switch (type) {
              ContextMenuButtonType.copy => _shownActions.contains(DetailsMenuAction.CopyText),
              ContextMenuButtonType.share => _shownActions.contains(DetailsMenuAction.Share),
              _ => false,
            },
            child: MessageStateScope(messageState: widget.controller, child: widget.child),
          ),
        ),
      ),
    );
  }

  /// [child] growing in from [alignment] as the popup opens. Paint-only, so it doesn't change the layout.
  Widget _popIn(Widget child, {required Alignment alignment, required Duration duration, required Curve curve}) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: curve,
      builder: (context, scale, child) => Transform.scale(scale: scale, alignment: alignment, child: child),
      child: child,
    );
  }

  /// A received message's picker, clamped on-screen (Material / Samsung; [IosPopupLayout] does this on iOS).
  double _materialPickerLeft(double popupWidth, double pickerWidth) {
    final preferred = widget.childPosition.dx + IosPopupLayout.overlayIndent;
    return preferred.clamp(_edgeMargin, max(_edgeMargin, popupWidth - pickerWidth - _edgeMargin));
  }

  /// The tapback panel, with the add-emoji circle when emoji tapbacks are on, growing in from the message's side.
  Widget _tapbackPicker(BuildContext context, _TapbackRow row) {
    final isFromMe = message.isFromMe!;
    final emojiTapbacks = SettingsSvc.serverDetails.supportsEmojiTapbacks;
    final lines = row.wraps ? [row.items.slice(0, 3), row.items.slice(3)] : [row.items];
    return _popIn(
      _withAddEmojiCircle(
        ClipShadowPath(
          shadow: _tapbackPanelShadow(context),
          clipper: ReactionPickerClipper(messageSize: widget.size, isFromMe: isFromMe),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              // The bottom 15 is the thought-bubble dots' (ReactionPickerClipper)
              padding: const EdgeInsets.all(5).add(const EdgeInsets.only(bottom: 15)),
              color: _tapbackPanelColor(context),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: isFromMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  for (final line in lines)
                    if (emojiTapbacks)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: row.scrollWidth),
                        child: _fadeScrollEdges(
                          SingleChildScrollView(scrollDirection: Axis.horizontal, child: _tapbackLine(line)),
                        ),
                      )
                    else
                      _tapbackLine(line),
                ],
              ),
            ),
          ),
        ),
      ),
      alignment: isFromMe ? Alignment.bottomRight : Alignment.bottomLeft,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,
    );
  }

  Widget _tapbackLine(List<String> items) =>
      Row(mainAxisSize: MainAxisSize.min, children: [for (final item in items) _tapbackItem(item)]);

  /// One item in the tapback row: a tapback type, your sticker tapback, a recent sticker, or an emoji. Highlighted
  /// when it's yours (or picked); tapping it sends it, or takes it back when it's already yours.
  Widget _tapbackItem(String item) {
    final isSticker = item == PartTapbacks.ownStickerItem;
    final recentSticker = PartTapbacks.recentSticker(item);
    final isEmoji = !isSticker && recentSticker == null && !ReactionTypes.toList().contains(item);
    final selected = _tapbacks.isOwn(item);
    final Widget glyph = isSticker
        ? Center(
            child: SizedBox.square(
              dimension: 26,
              child: StickerTapbackImage(attachment: _tapbacks.sticker!.dbAttachments.firstOrNull),
            ),
          )
        : recentSticker != null
            ? Center(child: _recentStickerGlyph(recentSticker))
            : isEmoji
                ? Center(child: _emojiTapbackGlyph(item))
                : TapbackIcon(item);
    return Padding(
      padding: iOS ? const EdgeInsets.all(5.0) : const EdgeInsets.symmetric(horizontal: 5),
      child: Material(
        color: selected ? context.theme.colorScheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        // _tapbackItemWidth less the padding above
        child: SizedBox.square(
          dimension: _tapbackItemWidth - 10,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _tapbacks.toggle(item, context: context, close: popDetails),
            child: Padding(
              // Emoji ink covers less of its box than the tapback icons do
              padding: EdgeInsets.all(isEmoji || isSticker || recentSticker != null ? 4.5 : 6.5),
              child: glyph,
            ),
          ),
        ),
      ),
    );
  }

  /// Material / Samsung: a reply button beside the message.
  Widget _materialReplyButton(BuildContext context) {
    return Positioned(
      left: !message.isFromMe!
          ? widget.childPosition.dx + widget.size.width + (reactions.isNotEmpty ? 20 : 5)
          : widget.childPosition.dx - 55,
      top: materialOffset,
      child: Material(
        color: context.theme.colorScheme.primary,
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: 35,
          height: 35,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => popup_navigation_actions.reply(_buildActionContext(DetailsMenuAction.Reply)),
            child: const Center(child: Icon(Icons.reply, size: 20)),
          ),
        ),
      ),
    );
  }

  MessagePopupActionContext _buildActionContext(DetailsMenuAction action) {
    return MessagePopupActionContext(
      context: context,
      widthContext: widthContext,
      cvController: cvController,
      messageState: widget.controller,
      message: message,
      part: part,
      chat: chat,
      service: service,
      serverDetails: widget.serverDetails,
      action: action,
      popDetails: ({bool returnVal = true}) => popDetails(returnVal: returnVal),
      showSnack: showSnackbar,
      dmChat: dmChat,
      isEmbeddedMedia: isEmbeddedMedia,
    );
  }

  List<DetailsMenuActionWidget> get _allActions {
    // Held by the rows, since opening "More..." clears the selection
    final selection = _selection;
    final canEdit = widget.controller.isRecentEnoughToEdit;
    final canUnsend = widget.controller.isRecentEnoughToUnsend;
    return [
      if (_canReply)
        DetailsMenuActionWidget(
          onTap: () => popup_navigation_actions.reply(_buildActionContext(DetailsMenuAction.Reply)),
          action: DetailsMenuAction.Reply,
        ),
      if (showDownload)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.downloadAttachment(_buildActionContext(DetailsMenuAction.Save)),
          action: DetailsMenuAction.Save,
        ),
      if (canOpenInImageViewer)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.openInImageViewer(_buildActionContext(DetailsMenuAction.OpenInImageViewer)),
          action: DetailsMenuAction.OpenInImageViewer,
        ),
      if ((part.text?.hasUrl ?? false) && !LifecycleSvc.isBubble)
        DetailsMenuActionWidget(
          onTap: () => popup_text_actions.openLink(_buildActionContext(DetailsMenuAction.OpenInBrowser)),
          action: DetailsMenuAction.OpenInBrowser,
        ),
      if (showDownload && part.attachments.firstOrNull?.webUrl != null)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.openAttachmentWeb(_buildActionContext(DetailsMenuAction.OpenInNewTab)),
          action: DetailsMenuAction.OpenInNewTab,
        ),
      if (!isNullOrEmptyString(part.fullText))
        DetailsMenuActionWidget(
          onTap: () {
            final ctx = _buildActionContext(DetailsMenuAction.CopyText);
            selection == null ? popup_text_actions.copyText(ctx) : popup_text_actions.copySelected(ctx, selection);
          },
          action: DetailsMenuAction.CopyText,
          customTitle: selection == null ? null : 'Copy Selection',
        ),
      if (showDownload)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.copyAttachment(_buildActionContext(DetailsMenuAction.CopyAttachment)),
          action: DetailsMenuAction.CopyAttachment,
        ),
      if (showDownload &&
          supportsOriginalDownload &&
          part.attachments
              .where((element) =>
                  (element.uti?.contains("heic") ?? false) ||
                  (element.uti?.contains("heif") ?? false) ||
                  (element.uti?.contains("quicktime") ?? false) ||
                  (element.uti?.contains("coreaudio") ?? false) ||
                  (element.uti?.contains("tiff") ?? false))
              .isNotEmpty)
        DetailsMenuActionWidget(
          onTap: () =>
              popup_media_actions.downloadOriginalAttachments(_buildActionContext(DetailsMenuAction.SaveOriginal)),
          action: DetailsMenuAction.SaveOriginal,
        ),
      if (showDownload && part.attachments.where((e) => e.hasLivePhoto).isNotEmpty)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.downloadLivePhoto(_buildActionContext(DetailsMenuAction.SaveLivePhoto)),
          action: DetailsMenuAction.SaveLivePhoto,
        ),
      if (chat.isGroup && !message.isFromMe! && dmChat != null && !LifecycleSvc.isBubble)
        DetailsMenuActionWidget(
          onTap: () => popup_navigation_actions.openDm(_buildActionContext(DetailsMenuAction.OpenDirectMessage)),
          action: DetailsMenuAction.OpenDirectMessage,
        ),
      if (message.threadOriginatorGuid != null ||
          service.struct.threads(message.guid!, part.part, returnOriginator: false).isNotEmpty)
        DetailsMenuActionWidget(
          onTap: () => popup_navigation_actions.showThread(_buildActionContext(DetailsMenuAction.ViewThread)),
          action: DetailsMenuAction.ViewThread,
        ),
      if (part.attachments.isNotEmpty || !isNullOrEmpty(part.text))
        DetailsMenuActionWidget(
          onTap: () {
            final ctx = _buildActionContext(DetailsMenuAction.Share);
            selection == null ? popup_media_actions.sharePart(ctx) : popup_text_actions.shareSelected(ctx, selection);
          },
          action: DetailsMenuAction.Share,
          customTitle: selection == null ? null : 'Share Selection',
        ),
      if (showDownload)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.redownload(_buildActionContext(DetailsMenuAction.ReDownloadFromServer)),
          action: DetailsMenuAction.ReDownloadFromServer,
        ),
      DetailsMenuActionWidget(
        onTap: () => popup_message_actions.remindLater(_buildActionContext(DetailsMenuAction.RemindLater)),
        action: DetailsMenuAction.RemindLater,
      ),
      if (!message.isFromMe! &&
          message.handleRelation.target != null &&
          message.handleRelation.target!.contactsV2.isEmpty)
        DetailsMenuActionWidget(
          onTap: () => popup_message_actions.createContact(_buildActionContext(DetailsMenuAction.CreateContact)),
          action: DetailsMenuAction.CreateContact,
        ),
      if (widget.controller.isUnsendable)
        DetailsMenuActionWidget(
          onTap: () => popup_message_actions.unsend(_buildActionContext(DetailsMenuAction.UndoSend)),
          customTitle: canUnsend ? 'Undo Send' : 'Undo Send (too old)',
          shouldDisableBtn: !canUnsend,
          action: DetailsMenuAction.UndoSend,
        ),
      if (message.isFromMe! && widget.controller.isSending.value && OutgoingMsgHandler.hasPendingMessage(message.guid!))
        DetailsMenuActionWidget(
          onTap: () => popup_message_actions.cancelSend(_buildActionContext(DetailsMenuAction.CancelSend)),
          action: DetailsMenuAction.CancelSend,
        ),
      if (widget.controller.isEditable(part))
        DetailsMenuActionWidget(
          onTap: () => popup_message_actions.edit(_buildActionContext(DetailsMenuAction.Edit)),
          customTitle: canEdit ? 'Edit' : 'Edit (too old)',
          shouldDisableBtn: !canEdit,
          action: DetailsMenuAction.Edit,
        ),
      if (!LifecycleSvc.isBubble && !message.isInteractive)
        DetailsMenuActionWidget(
          onTap: () => popup_navigation_actions.forward(_buildActionContext(DetailsMenuAction.Forward)),
          action: DetailsMenuAction.Forward,
        ),
      if (chat.isGroup && !message.isFromMe! && dmChat == null && !LifecycleSvc.isBubble)
        DetailsMenuActionWidget(
          onTap: () => popup_navigation_actions.newConvo(_buildActionContext(DetailsMenuAction.StartConversation)),
          action: DetailsMenuAction.StartConversation,
        ),
      if (!isNullOrEmptyString(part.fullText) && !_selectsInPreview)
        DetailsMenuActionWidget(
          onTap: () => popup_text_actions.copySelection(_buildActionContext(DetailsMenuAction.CopySelection)),
          action: DetailsMenuAction.CopySelection,
        ),
      DetailsMenuActionWidget(
        onTap: () => popup_message_actions.delete(_buildActionContext(DetailsMenuAction.Delete)),
        action: DetailsMenuAction.Delete,
      ),
      DetailsMenuActionWidget(
        onTap: () => popup_message_actions.toggleBookmark(_buildActionContext(DetailsMenuAction.Bookmark)),
        action: DetailsMenuAction.Bookmark,
        customTitle: message.isBookmarked ? "Remove Bookmark" : "Add Bookmark",
      ),
      DetailsMenuActionWidget(
        onTap: () => popup_message_actions.selectMultiple(_buildActionContext(DetailsMenuAction.SelectMultiple)),
        action: DetailsMenuAction.SelectMultiple,
      ),
      DetailsMenuActionWidget(
        onTap: () => popup_message_actions.messageInfo(_buildActionContext(DetailsMenuAction.MessageInfo)),
        action: DetailsMenuAction.MessageInfo,
      ),
      if (showRefreshPreview)
        DetailsMenuActionWidget(
          onTap: () => popup_media_actions.refreshPreview(_buildActionContext(DetailsMenuAction.RefreshPreview)),
          action: DetailsMenuAction.RefreshPreview,
        ),
    ].where((a) => a.action.isPlatformSupported).sorted((a, b) => SettingsSvc.settings.detailsMenuActions
        .indexOf(a.action)
        .compareTo(SettingsSvc.settings.detailsMenuActions.indexOf(b.action)));
  }

  /// The iOS actions menu. It shows as many rows as fit the height [IosPopupLayout] leaves it (at most
  /// [_maxMenuRows]), the rest behind "More...".
  Widget _iosMenu(BuildContext context, {required double paneWidth, required double rowHeight}) {
    final width = min(max(paneWidth * 3 / 5, 200.0), paneWidth * 4 / 5);
    final actions = _allActions;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.8, end: 1),
      curve: Curves.easeOutBack,
      duration: const Duration(milliseconds: 400),
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: FadeTransition(
        opacity: _menuFade,
        child: LayoutBuilder(builder: (context, constraints) {
          final rows = (constraints.maxHeight / rowHeight).floor().clamp(1, _maxMenuRows);
          final (:shown, :more) = splitMenuActions(actions, rows);
          _shownActions = {for (final action in shown) action.action};
          return ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
              child: Container(
                color: context.theme.colorScheme.surfaceContainerHighest.withAlpha(150),
                width: width,
                // Every row exactly rowHeight, so the count above is what fits
                child: ListTileTheme.merge(
                  minTileHeight: rowHeight,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in shown) SizedBox(height: rowHeight, child: action),
                      if (more.isNotEmpty)
                        SizedBox(
                          height: rowHeight,
                          child: CustomDetailsMenuActionWidget(
                            onTap: () => _showMoreActions(more),
                            title: 'More...',
                            iosIcon: cupertino.CupertinoIcons.ellipsis,
                            nonIosIcon: Icons.more_vert,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  void _showMoreActions(List<Widget> actions) {
    showBBDialog(
      useRootNavigator: false,
      context: context,
      content: Column(mainAxisSize: MainAxisSize.min, children: actions),
    );
  }

  /// Material / Samsung: the first actions as app bar icons, the rest in an overflow menu.
  List<Widget> buildMaterialDetailsMenu(BuildContext context) {
    final (:shown, :more) = splitMenuActions(_allActions, _appBarActions);
    final topPadding = EdgeInsets.only(top: kIsDesktop ? 20 : 0);
    return [
      for (final action in shown)
        Padding(
          padding: topPadding,
          child: IconButton(
            icon: Icon(
              action.nonIosIcon,
              color: action.isDisabled
                  ? context.theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                  : context.theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: action.isDisabled ? null : action.onTap,
            tooltip: action.title,
          ),
        ),
      if (more.isNotEmpty)
        Padding(
          padding: topPadding,
          child: PopupMenuButton<DetailsMenuActionWidget>(
            color: context.theme.colorScheme.surfaceContainerHighest,
            shape: SettingsSvc.settings.skin.value != Skins.Material
                ? const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20.0)))
                : null,
            onSelected: (action) => action.onTap?.call(),
            itemBuilder: (context) => [
              for (final action in more)
                PopupMenuItem(
                  value: action,
                  enabled: !action.isDisabled,
                  child: Text(
                    action.title,
                    style: context.textTheme.bodyLarge!.apply(color: context.theme.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
    ];
  }
}

/// The tapback row's items, and how it fits ([_MessagePopupState._tapbackRow]).
typedef _TapbackRow = ({List<String> items, bool wraps, double scrollWidth, double width});


class _CircleClipper extends CustomClipper<Path> {
  const _CircleClipper();

  @override
  Path getClip(Size size) => Path()..addOval(Offset.zero & size);

  @override
  bool shouldReclip(_CircleClipper oldClipper) => false;
}
