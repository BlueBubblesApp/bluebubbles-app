import 'dart:async';
import 'dart:convert';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/typing/typing_indicator.dart';
import 'package:bluebubbles/app/state/chat_state.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/ui/message_run_spans.dart';
import 'package:bluebubbles/app/layouts/conversation_list/pages/conversation_list.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/cupertino_conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/material_conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/samsung_conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/conversation_view.dart';
import 'package:bluebubbles/app/components/avatars/contact_avatar_group_widget.dart';
import 'package:bluebubbles/app/wrappers/theme_switcher.dart';
import 'package:bluebubbles/app/wrappers/stateful_boilerplate.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:universal_html/html.dart' as html;

class ConversationTileController extends StatefulController {
  final RxBool shouldHighlight = false.obs;
  final RxBool shouldPartialHighlight = false.obs;
  final ChatState chatState;
  final ConversationListController listController;
  final Function(bool)? onSelect;
  final bool inSelectMode;
  final Widget? subtitle;

  Chat get chat => chatState.chat;

  bool get isSelected => listController.selectedChats.firstWhereOrNull((e) => e.guid == chat.guid) != null;

  ConversationTileController({
    Key? key,
    required this.chatState,
    required this.listController,
    this.onSelect,
    this.inSelectMode = false,
    this.subtitle,
  });

  /// Returns the cached tile controller for [tag] only if it is still bound to
  /// the live [ChatState] for [chat]. ChatsService.init()/reset() replaces every
  /// ChatState (this happens twice at desktop startup, and after any chat/handle
  /// sync); a permanent controller from before that would otherwise keep the
  /// tile's subtitle and timestamp bound to an orphaned state that never updates.
  static ConversationTileController resolve(
    Chat chat, {
    required String tag,
    required ConversationListController listController,
    Function(bool)? onSelect,
    Widget? subtitle,
  }) {
    final live = ChatsSvc.getOrCreateChatState(chat);
    if (Get.isRegistered<ConversationTileController>(tag: tag)) {
      final existing = Get.find<ConversationTileController>(tag: tag);
      if (identical(existing.chatState, live)) return existing;
      Get.delete<ConversationTileController>(tag: tag, force: true);
    }
    return Get.put(
      ConversationTileController(
        chatState: live,
        listController: listController,
        onSelect: onSelect,
        subtitle: subtitle,
      ),
      tag: tag,
      permanent: kIsDesktop || kIsWeb,
    );
  }

  void onTap(BuildContext context) {
    if (inSelectMode || listController.selectedChats.isNotEmpty) {
      onLongPress();
    } else if ((!kIsDesktop && !kIsWeb) || ChatsSvc.activeChat?.chat.guid != chat.guid) {
      NavigationSvc.pushAndRemoveUntil(
        context,
        ConversationView(
          chat: chat,
        ),
        (route) => route.isFirst,
      );
    } else if (NavigationSvc.isTabletMode(context) && ChatsSvc.activeChat?.isCovered.value == true) {
      // Pops chat details
      NavigationSvc.back();
    } else {
      cvc(chat).lastFocusedNode.requestFocus();
    }
  }

  Future<void> onSecondaryTap(BuildContext context, TapUpDetails details) async {
    if (kIsWeb) {
      (await html.document.onContextMenu.first).preventDefault();
    }
    shouldPartialHighlight.value = true;
    if (!context.mounted) return;
    await showConversationTileMenu(
      context,
      this,
      chat,
      details.globalPosition,
      context.textTheme,
    );
    shouldPartialHighlight.value = false;
  }

  void onLongPress() {
    onSelected();
    HapticFeedback.lightImpact();
  }

  void toggleListSelection() {
    if (isSelected) {
      listController.selectedChats.removeWhere((c) => c.guid == chat.guid);
    } else {
      listController.selectedChats.add(chat);
    }
    listController.updateSelectedChats();
  }

  void onSelected() {
    final select = onSelect;
    if (select != null) {
      select(!isSelected);
    } else {
      // The controller outlives the list that built it (a skin switch keeps the iOS list's, which passes no onSelect),
      // so selecting falls back to the list's own selection.
      toggleListSelection();
    }
    if (SettingsSvc.settings.skin.value == Skins.Material) {
      updateWidgets<MaterialConversationTile>(null);
    }
    if (SettingsSvc.settings.skin.value == Skins.Samsung) {
      updateWidgets<SamsungConversationTile>(null);
    }
  }
}

class ConversationTile extends CustomStateful<ConversationTileController> {
  ConversationTile({
    super.key,
    required Chat chat,
    required ConversationListController controller,
    Function(bool)? onSelect,
    bool inSelectMode = false,
    Widget? subtitle,
  }) : super(
            parentController: inSelectMode
                ? Get.put(
                    ConversationTileController(
                      chatState: ChatsSvc.getOrCreateChatState(chat),
                      listController: controller,
                      onSelect: onSelect,
                      inSelectMode: inSelectMode,
                      subtitle: subtitle,
                    ),
                    tag: randomString(8))
                : ConversationTileController.resolve(
                    chat,
                    tag: chat.guid,
                    listController: controller,
                    onSelect: onSelect,
                    subtitle: subtitle,
                  ));

  @override
  State<ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends CustomState<ConversationTile, void, ConversationTileController>
    with AutomaticKeepAliveClientMixin {
  ConversationListController get listController => controller.listController;
  StreamSubscription? _activeSub;
  bool _isTabletMode = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    tag = controller.chat.guid;
    // keep controller in memory since the widget is part of a list
    // (it will be disposed when scrolled out of view)
    forceDelete = false;

    _activeSub = ChatsSvc.activeChatGuid.listen((guid) {
      Future.microtask(() {
        // don't touch `context` here — by the time this runs the element may be
        // deactivated (e.g. mid list-rebuild), which `mounted` alone doesn't catch
        if (mounted) controller.shouldHighlight.value = _isTabletMode && guid == controller.chat.guid;
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // isTabletMode reads MediaQuery, so it can't run in initState
    _isTabletMode = NavigationSvc.isTabletMode(context);
    controller.shouldHighlight.value = _isTabletMode && ChatsSvc.activeChatGuid.value == controller.chat.guid;
  }

  @override
  void dispose() {
    _activeSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return MouseRegion(
      child: ThemeSwitcher(
        iOSSkin: CupertinoConversationTile(
          parentController: controller,
        ),
        materialSkin: MaterialConversationTile(
          parentController: controller,
        ),
        samsungSkin: SamsungConversationTile(
          parentController: controller,
        ),
      ),
    );
  }
}

class ChatTitle extends CustomStateful<ConversationTileController> {
  const ChatTitle({super.key, required super.parentController, required this.style});

  final TextStyle style;

  @override
  State<StatefulWidget> createState() => _ChatTitleState();
}

class _ChatTitleState extends CustomState<ChatTitle, void, ConversationTileController> {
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
      // Get title from ChatState - it handles all title logic including redacted mode
      final _title = controller.chatState.title.value ?? controller.chat.getTitle();

      return RichText(
        text: TextSpan(
          children: MessageHelper.buildEmojiText(
            _title,
            widget.style,
          ),
        ),
        overflow: TextOverflow.ellipsis,
      );
    });
  }
}

class ChatSubtitle extends CustomStateful<ConversationTileController> {
  const ChatSubtitle({super.key, required super.parentController, required this.style});

  final TextStyle style;

  @override
  State<StatefulWidget> createState() => _ChatSubtitleState();
}

class _ChatSubtitleState extends CustomState<ChatSubtitle, void, ConversationTileController> {
  // previewInlineAttachments can hit the DB, so it runs once per subtitle rather than on every rebuild
  String? _cachedInlineKey;
  List<Attachment?> _cachedInline = const [];

  /// Whether the first of [_cachedInline] is a sticker tapback's sticker, which reads as words until it's downloaded
  bool _cachedLeadingSticker = false;

  List<Attachment?> _inlineAttachments(Message? message, String subtitle) {
    // The attachment count too: a Genmoji linked after the first build doesn't change the subtitle
    final key = "${message?.guid}|${message?.dbAttachments.length}|$subtitle";
    if (_cachedInlineKey != key) {
      _cachedInlineKey = key;
      _cachedInline = message?.previewInlineAttachments ?? const [];
      final sticker = message?.previewSticker;
      _cachedLeadingSticker = sticker != null && _cachedInline.firstOrNull?.guid == sticker.guid;
    }
    return _cachedInline;
  }

  // The draft's runs are decoded once per saved draft, not on every rebuild of the subtitle
  String? _cachedDraftRunsJson;
  List<Run> _cachedDraftRuns = const [];

  List<Run> _draftRuns(String? json) {
    if (json != _cachedDraftRunsJson) {
      _cachedDraftRunsJson = json;
      _cachedDraftRuns = json == null
          ? const []
          : (jsonDecode(json) as List).map((r) => Run.fromMap((r as Map).cast())).toList();
    }
    return _cachedDraftRuns;
  }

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
      final chatState = controller.chatState;
      final latestMessage = chatState.latestMessage.value;
      final isFromMe = latestMessage?.isFromMe ?? false;
      final isDelivered =
          controller.chat.isGroup || !isFromMe || latestMessage?.isDelivered == true || latestMessage?.dateRead != null;

      // subtitle.value is already contact-info-free when redacted mode is on
      // (ChatState.redactContactInfo / updateChatLatestMessage ensure this).
      final String _subtitle = chatState.subtitle.value ?? '';

      // Draft detection — show "Draft: ..." when there is staged text or attachments.
      final draftText = chatState.textFieldText.value ?? '';
      final hasDraftText = draftText.isNotEmpty;
      final hasDraftAttachments = chatState.textFieldAttachments.isNotEmpty;
      final hasDraft = hasDraftText || hasDraftAttachments;

      final maxLines = SettingsSvc.settings.denseChatTiles.value ? 1 : 2;
      final lineHeight = (widget.style.fontSize ?? 14) * (widget.style.height ?? 1.5);

      // For material DMs with a message from me, show a delivery check icon
      // instead of italic styling — mirrors the Google Messages visual pattern.
      // Suppress when showing a draft so the layout stays clean.
      final showDeliveryIcon = material && isFromMe && !controller.chat.isGroup && !hasDraft;
      final isMonet = ThemeSvc.isAnyMaterialYouSelected;
      final iconColor = isMonet ? context.theme.colorScheme.primary : context.theme.colorScheme.outline;

      final TextSpan subtitleSpan;
      if (hasDraft) {
        final draftBody = hasDraftText ? draftText : 'Attachment';
        final draftRunsJson = chatState.textFieldRuns.value;
        final draftRuns = hasDraftText ? _draftRuns(draftRunsJson) : const <Run>[];
        subtitleSpan = TextSpan(children: [
          TextSpan(
            text: 'Draft: ',
            style: widget.style.copyWith(
              color: context.theme.colorScheme.error,
              fontStyle: FontStyle.normal,
            ),
          ),
          ...buildMessageRunSpans(
            text: draftBody,
            runs: draftRuns,
            style: widget.style,
            buildText: (text, style, _) => MessageHelper.buildEmojiText(text, style),
          ),
        ]);
      } else {
        final style = widget.style.copyWith(fontStyle: !iOS && !material && !isDelivered ? FontStyle.italic : null);
        // Runs only line up when the preview is the message text itself (not redacted, a subject, an attachment...)
        final body = latestMessage?.attributedBody.firstOrNull;
        final spans = [
          if (!iOS && isFromMe) ...MessageHelper.buildEmojiText("You: ", style),
          ...buildMessageRunSpans(
            text: _subtitle,
            runs: body != null && body.string == _subtitle ? body.runs : const [],
            style: style,
            buildText: (text, style, _) => MessageHelper.buildEmojiText(text, style),
          ),
        ];
        final inline = _subtitle.contains(objectReplacementChar)
            ? _inlineAttachments(latestMessage, _subtitle)
            : const <Attachment?>[];
        final stickerPlaceholder = inline.isNotEmpty && _cachedLeadingSticker
            ? (latestMessage?.associatedMessageType == ReactionTypes.STICKER ? "with a sticker" : "a sticker")
            : null;
        subtitleSpan = TextSpan(
          children: inline.isEmpty
              ? spans
              : withInlineAttachments(spans, inline, style, leadingPlaceholder: stickerPlaceholder),
        );
      }

      final richText = RichText(
        text: subtitleSpan,
        overflow: TextOverflow.ellipsis,
        maxLines: maxLines,
      );

      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: lineHeight * (material ? 1 : maxLines)),
          child: showDeliveryIcon
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                          right: 4, top: ((widget.style.fontSize ?? 14) * (widget.style.height ?? 1.5) - 14) / 2),
                      child: Opacity(
                        opacity: isDelivered ? 1.0 : 0.35,
                        child: Icon(
                          Icons.check_circle_outline,
                          size: 14,
                          color: iconColor,
                        ),
                      ),
                    ),
                    Expanded(child: richText),
                  ],
                )
              : richText,
        ),
      );
    });
  }
}

class ChatLeading extends StatefulWidget {
  final ConversationTileController controller;
  final Widget? unreadIcon;

  const ChatLeading({super.key, required this.controller, this.unreadIcon});

  @override
  ChatLeadingState createState() => ChatLeadingState();
}

class ChatLeadingState extends State<ChatLeading> with ThemeHelpers {
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.unreadIcon != null && iOS) widget.unreadIcon!,
        Obx(() {
          final showTypingIndicator = cvc(widget.controller.chat).showTypingIndicator.value;
          double height = Theme.of(context).textTheme.labelLarge!.fontSize! * 1.25;
          return Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 2),
                child: widget.controller.isSelected
                    ? Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          color: context.theme.colorScheme.primary,
                        ),
                        width: SettingsSvc.settings.denseChatTiles.value ? 36 : (material ? 50 : 45),
                        height: SettingsSvc.settings.denseChatTiles.value ? 36 : (material ? 50 : 45),
                        child: Center(
                          child: Icon(
                            Icons.check,
                            color: context.theme.colorScheme.onPrimary,
                            size: 26,
                          ),
                        ),
                      )
                    : ContactAvatarGroupWidget(
                        chat: widget.controller.chat,
                        size: SettingsSvc.settings.denseChatTiles.value ? 36 : (material ? 50 : 45),
                        editable: false,
                      ),
              ),
              if (showTypingIndicator)
                Positioned(
                  top: 30,
                  left: 20,
                  height: height,
                  child: const FittedBox(
                    alignment: Alignment.centerLeft,
                    child: TypingIndicator(
                      visible: true,
                    ),
                  ),
                ),
              if (widget.unreadIcon != null && samsung)
                Positioned(
                  top: 0,
                  right: 0,
                  height: height * 0.75,
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    child: widget.unreadIcon,
                  ),
                ),
            ],
          );
        })
      ],
    );
  }
}
