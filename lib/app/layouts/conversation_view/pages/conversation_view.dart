import 'package:bluebubbles/app/components/wallpaper/wallpaper.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/header/cupertino_header.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/header/material_header.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/shared_contact_banner.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/messages_view_components.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/text_field/conversation_text_field.dart';
import 'package:bluebubbles/app/state/chat_state_scope.dart';
import 'package:bluebubbles/app/wrappers/bb_scaffold.dart';
import 'package:bluebubbles/app/wrappers/gradient_background_wrapper.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/layouts/conversation_view/pages/messages_view.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/effects/screen_effects_widget.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/window_effect.dart';
import 'package:get/get.dart';

class ConversationView extends StatefulWidget {
  const ConversationView({
    super.key,
    required this.chat,
    this.customService,
    this.initialScrollToGuid,
    this.fromChatCreator = false,
  });

  final Chat chat;
  final MessagesService? customService;
  final String? initialScrollToGuid;
  final bool fromChatCreator;

  @override
  ConversationViewState createState() => ConversationViewState();
}

class ConversationViewState extends State<ConversationView> with ThemeHelpers<ConversationView>, RouteAware {
  late final ConversationViewController controller = cvc(chat, tag: widget.customService?.tag);

  // Cache actions map to avoid rebuilding on every frame
  late final Map<Type, Action<Intent>> _actionsMap;

  // Cached stable widget subtrees. ConversationView.build() runs on every keyboard
  // animation frame because Scaffold/SafeArea subscribe to MediaQuery. Flutter
  // checks widget identity (child.widget == newWidget) before calling update() on
  // a child element — passing the same object instance skips the State rebuild
  // entirely, so MessagesView, GradientBackground, ConversationTextField, and the
  // header widgets will not rebuild on keyboard frames.
  late Widget _bodyContent;
  late PreferredSizeWidget _appBar;

  Chat get chat => widget.chat;

  void _onPanUpdate(DragUpdateDetails details) {
    if (!mounted) return;
    if (SettingsSvc.settings.swipeToCloseKeyboard.value && details.delta.dy > 0 && controller.keyboardOpen) {
      controller.focusNode.unfocus();
      controller.subjectFocusNode.unfocus();
    } else if (SettingsSvc.settings.swipeToOpenKeyboard.value && details.delta.dy < 0 && !controller.keyboardOpen) {
      controller.focusNode.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    controller.viewOwner = this;
    controller.fromChatCreator = widget.fromChatCreator;
    controller.fromSearchResult = widget.initialScrollToGuid != null;
    ChatsSvc.setActiveChatSync(chat);
    _sectionWorker = ever(NavigationSvc.openSection, (_) => _updateCovered());
    _updateCovered();
    ChatsSvc.activeChat?.controller = controller;
    Logger.debug("Conversation View initialized for ${chat.guid}");

    controller.loadReplyToMessageState(); // P224b

    // Build actions map once
    _buildActionsMap();

    _buildCachedWidgets();
    // Settings opens over the chat, so the skin can change while it's open
    _skinWorker = ever(SettingsSvc.settings.skin, (_) => setState(_buildCachedWidgets));

    // Warm the image cache for the custom background so it's ready on first paint.
    final bgPath = ChatsSvc.getChatState(chat.guid)?.customBackgroundPath.value;
    if (bgPath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Same resize parameters as GradientBackgroundWrapper, or this warms a
        // cache entry the wrapper never reads and the file decodes twice. The
        // entry is deliberately left in the cache on close so reopening the chat
        // paints the background on its first frame; the LRU cap and the
        // on-background purge decide when it goes.
        precacheImage(chatBackgroundImageProvider(bgPath, context), context);
      });
    }
  }

  /// Builds the stable appBar and body subtrees. See field comments above.
  void _buildCachedWidgets() {
    _appBar = _buildAppBar();
    _bodyContent = _buildBodyContent();
  }

  PreferredSizeWidget _buildAppBar() {
    return PreferredSize(
      preferredSize: Size(
        double.infinity, // width is ignored by Scaffold
        (kIsDesktop ? (!iOS ? 25 : 5) : 0) +
            90 * (iOS ? SettingsSvc.settings.avatarScale.value : 0) +
            (!iOS ? kToolbarHeight : 0),
      ),
      child: iOS ? CupertinoHeader(controller: controller) : MaterialHeader(controller: controller),
    );
  }

  Widget _buildBodyContent() {
    // Built once so keyboard animation frames only rebuild the padding
    final messages = Expanded(
      child: Stack(
        children: [
          MessagesView(
            key: Key(chat.guid),
            customService: widget.customService,
            initialScrollToGuid: widget.initialScrollToGuid,
            controller: controller,
          ),
          ScrollDownButton(controller: controller),
        ],
      ),
    );
    final composer = GestureDetector(
      onPanUpdate: _onPanUpdate,
      child: ConversationTextField(
        parentController: controller,
      ),
    );
    return GradientBackground(
      controller: controller,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned.fill(child: ScreenEffectsWidget()),
          Builder(
            builder: (context) {
              final bottomInset = MediaQuery.paddingOf(context).bottom;
              if (bottomInset <= 0) return const SizedBox.shrink();
              return Obx(() => Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: bottomInset,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: controller.showAttachmentPicker.value || controller.showGamePicker.value
                            ? context.theme.colorScheme.surface
                            : Colors.transparent,
                      ),
                    ),
                  ));
            },
          ),
          Builder(
            builder: (context) {
              // padding.bottom reads 0 while the keyboard covers the nav bar
              final bottomInset = MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;
              final column = Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [messages, composer],
              );
              // The formatting panel takes the keyboard's whole height (nav bar included) and pads its own content
              // above the nav bar, as it must in the chat creator, so here it reaches the screen's bottom edge too
              return Obx(() => Padding(
                    padding: EdgeInsets.only(bottom: controller.showTextFormattingPanel.value ? 0 : bottomInset),
                    child: column,
                  ));
            },
          ),
          // The body extends behind the header, whose height is in the top padding
          Builder(
            builder: (context) => Positioned(
              top: MediaQuery.paddingOf(context).top,
              left: 0,
              right: 0,
              child: SharedContactBanner(chat: chat),
            ),
          ),
        ],
      ),
    );
  }

  void _buildActionsMap() {
    _actionsMap = {
      if (SettingsSvc.settings.enablePrivateAPI.value) ReplyRecentIntent: ReplyRecentAction(widget.chat.guid),
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) NavigationSvc.paneRouteObserver.subscribe(this, route);
  }

  bool _pageOver = false;
  late final Worker _sectionWorker;
  late final Worker _skinWorker;

  void _updateCovered() => ChatsSvc.setChatCovered(chat, _pageOver || NavigationSvc.openSection.value != null);

  @override
  void didPushNext() {
    // A route was pushed on top of the conversation view (e.g. ConversationDetails).
    controller.showingSubRoute = true;
    _pageOver = true;
    _updateCovered();
  }

  @override
  void didPopNext() {
    // The route above was popped — conversation view is visible again.
    controller.showingSubRoute = false;
    _pageOver = false;
    _updateCovered();
  }

  @override
  void dispose() {
    _sectionWorker.dispose();
    _skinWorker.dispose();
    NavigationSvc.paneRouteObserver.unsubscribe(this);
    controller.saveReplyToMessageState(); // P8bda
    // A replacement view may already have taken this controller over; deleting it would dispose the focus nodes
    // and text controllers its composer is using
    if (identical(controller.viewOwner, this)) {
      controller.deleteIfCurrent();
      if (controller.isClosed) controller.disposeComposer();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final windowEffect = SettingsSvc.settings.windowEffect.value;
    final chatState = ChatsSvc.getOrCreateChatState(chat);
    return ChatStateScope(
      chatState: chatState,
      child: Obx(() {
        final isDark = ThemeSvc.inDarkMode(context);
        chatState.themeVersion.value;
        final themeName = isDark ? chatState.customThemeDark.value : chatState.customThemeLight.value;
        final baseTheme = ThemeStruct.resolveByName(themeName, isDark ? Brightness.dark : Brightness.light).data;

        final colorScheme = baseTheme.colorScheme;
        final bubbleColors = baseTheme.extensions[BubbleColors] as BubbleColors?;
        final bubbleColor = bubbleColors != null
            ? (chat.isIMessage
                ? bubbleColors.iMessageBubbleColor ?? colorScheme.iMessageBubble
                : bubbleColors.smsBubbleColor ?? colorScheme.smsBubble)
            : colorScheme.bubble(context, chat.isIMessage);
        final onBubbleColor = bubbleColors != null
            ? (chat.isIMessage
                ? bubbleColors.oniMessageBubbleColor ?? colorScheme.oniMessageBubble
                : bubbleColors.onSmsBubbleColor ?? colorScheme.onSmsBubble)
            : colorScheme.onBubble(context, chat.isIMessage);

        return Theme(
          data: baseTheme.withEmojiFallback.copyWith(
            // Override primary color with our custom bubble color.
            primaryColor: bubbleColor,
            colorScheme: colorScheme.copyWith(
              primary: bubbleColor,
              onPrimary: onBubbleColor,
            ),
          ),
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: <T>(bool didPop, T? result) async {
              if (didPop) return;
              if (controller.inSelectMode.value) {
                controller.inSelectMode.value = false;
                controller.selected.clear();
                return;
              }
              // Back from the picker's Genmoji or sticker library goes to its photos first.
              if (controller.showAttachmentPicker.value &&
                  (controller.showGenmojiLibrary.value || controller.showStickerLibrary.value)) {
                controller.showGenmojiLibrary.value = false;
                controller.showStickerLibrary.value = false;
                return;
              }
              if (controller.showAttachmentPicker.value) {
                controller.showAttachmentPicker.value = false;
                controller.updateWidgets<ConversationTextField>(null);
                return;
              }
              if (controller.showGamePicker.value) {
                controller.showGamePicker.value = false;
                return;
              }
              if (controller.showTextFormattingPanel.value) {
                // Unfocused first, or the field taking input again brings the keyboard up in the panel's place
                controller.focusNode.unfocus();
                controller.showTextFormattingPanel.value = false;
                return;
              }
              if (LifecycleSvc.isBubble) {
                SystemNavigator.pop();
              }
              controller.close();
              if (LifecycleSvc.isBubble) return;
              return Navigator.of(context).pop();
            },
            child: BBScaffold(
              backgroundColor: windowEffect != WindowEffect.disabled ? Colors.transparent : colorScheme.surface,
              extendBodyBehindAppBar: true,
              resizeToAvoidBottomInset: false,
              appBar: _appBar,
              body: Actions(
                actions: _actionsMap,
                child: _bodyContent,
              ),
            ),
          ),
        );
      }),
    );
  }
}
