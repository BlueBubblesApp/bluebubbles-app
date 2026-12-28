import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/cupertino_url_preview.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/expressive_url_preview.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/interactive/url_preview_controller.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_bubble.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/bubble_fill.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/message_clone_scope.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/material.dart';

/// Link preview card.
///
/// Owns the [UrlPreviewController] — all fetch, cache and policy wiring — and
/// dispatches rendering to a skin.
///
/// The dispatch is a plain branch rather than a `ThemeSwitcher`. `ThemeSwitcher`
/// takes already-constructed widgets for every skin, so it would allocate both
/// variants on each build and throw one away — acceptable for a settings page
/// built once, wasteful for a widget that exists per message in a scrolling
/// list. Its `Obx` is also redundant here: changing the app skin runs
/// `ChatsSvc.setAllInactive()` first, which tears down open conversation views
/// so they rebuild against the new skin. That is why nothing else under
/// `widgets/message/` uses `ThemeSwitcher` either.
class UrlPreview extends StatefulWidget {
  final UrlPreviewData data;
  final PlatformFile? file;

  /// Rendered as a footer inside a [TextBubble] rather than as its own bubble.
  final bool embedded;

  const UrlPreview({
    super.key,
    required this.data,
    this.file,
    this.embedded = false,
  });

  @override
  State<StatefulWidget> createState() => _UrlPreviewState();
}

class _UrlPreviewState extends State<UrlPreview>
    with AutomaticKeepAliveClientMixin, TickerProviderStateMixin, ThemeHelpers {
  late final UrlPreviewController controller;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    controller = UrlPreviewController(data: widget.data, file: widget.file, vsync: this);

    // UrlPreview is also used outside a message context (the links and
    // locations sections of conversation details), so both scopes are looked up
    // defensively rather than asserted.
    //
    // getInheritedWidgetOfExactType throughout: dependOnInheritedWidgetOfExactType
    // is illegal in initState, and neither scope changes for a given subtree so
    // there is no dependency worth registering. Both of these are inherited
    // widgets, so this is also an O(1) lookup — findAncestorWidgetOfExactType
    // would walk the ancestor chain once per message bubble for the same answer.
    controller.attach(
      messageState: context.getInheritedWidgetOfExactType<MessageStateScope>()?.messageState,
      inReply: context.getInheritedWidgetOfExactType<ReplyScope>() != null,
      isClone: MessageCloneScope.of(context),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final foreground = BubbleForegroundScope.maybeOf(context);
    final card = iOS
        ? CupertinoUrlPreview(controller: controller, embedded: widget.embedded, foreground: foreground)
        : ExpressiveUrlPreview(controller: controller, embedded: widget.embedded, foreground: foreground);

    // Reply bubbles are laid out compactly and carry no image or affordance, so
    // they keep shrink-wrapping.
    if (controller.inReply) return card;

    // Take the full width offered, rather than the width the current content
    // happens to want. Without this the card is sized by whatever it holds at
    // the moment: it starts narrow around a bare title, widens when the
    // tap-to-load affordance appears, changes again when the label switches to
    // "Loading Preview…", and jumps to full width when the image lands. Fixing
    // the width up front leaves height — the image growing in — as the only
    // thing that animates.
    //
    // Via LayoutBuilder rather than `width: double.infinity` because this widget
    // is also rendered in the conversation-details link and location lists,
    // where an unbounded width is possible and infinity would throw.
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.hasBoundedWidth ? SizedBox(width: constraints.maxWidth, child: card) : card,
    );
  }
}
