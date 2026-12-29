import 'dart:math';

import 'package:bluebubbles/app/components/custom_text_editing_controllers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// What's selected in a bubble's text.
class BubbleSelection {
  const BubbleSelection(this.part, this.text, this.start);

  final MessagePart part;
  final String text;

  /// Where [text] starts in the part's full text, when it's known.
  final int? start;

  void copy() {
    Clipboard.setData(ClipboardData(text: text));
    if (start case final start?) {
      MentionTextEditingController.rememberPartCopy(part, start: start, end: start + text.length);
    }
  }
}

/// Connects the text selected in the popup's copy of the message to the popup's own actions.
class BubbleSelectionScope extends InheritedWidget {
  const BubbleSelectionScope({super.key, required this.onChanged, required this.showsAction, required super.child});

  /// Called with each new selection, null with nothing selected.
  final ValueChanged<BubbleSelection?> onChanged;

  /// Whether the popup already shows its own row for a system menu item, so the system menu can leave it out.
  final bool Function(ContextMenuButtonType type) showsAction;

  static BubbleSelectionScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BubbleSelectionScope>();

  @override
  bool updateShouldNotify(BubbleSelectionScope oldWidget) => false;
}

/// Lets part of a bubble's text be selected, for the popup's copy of the message.
class BubbleTextSelection extends StatefulWidget {
  const BubbleTextSelection({super.key, required this.part, required this.color, required this.builder});

  final MessagePart part;

  /// The bubble's text color, for the highlight and handles: the theme's is the bubble's own color on a sent message
  final Color? color;

  /// Builds the text with the registrar and highlight color to give its [RichText]. `pressed` is true from the first
  /// press on it.
  final Widget Function(SelectionRegistrar? registrar, Color? selectionColor, bool pressed) builder;

  @override
  State<BubbleTextSelection> createState() => _BubbleTextSelectionState();
}

class _BubbleTextSelectionState extends State<BubbleTextSelection> {
  final _listener = SelectionListenerNotifier();
  BubbleSelection? _selection;
  bool _pressed = false;

  void _onSelectionChanged(SelectedContent? content) {
    if (!mounted) return;
    final text = content?.plainText ?? '';
    final range = _listener.registered ? _listener.selection.range : null;
    final start = range == null ? null : min(range.startOffset, range.endOffset);
    final known = start != null && widget.part.fullText.startsWith(text, min(start, widget.part.fullText.length));
    _selection = text.isEmpty ? null : BubbleSelection(widget.part, text, known ? start : null);
    BubbleSelectionScope.maybeOf(context)?.onChanged(_selection);
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final selectionColor = widget.color?.withValues(alpha: 0.3);
    return Actions(
      actions: {CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(onInvoke: (_) => _selection?.copy())},
      child: TextSelectionTheme(
        data: TextSelectionThemeData(selectionColor: selectionColor, selectionHandleColor: widget.color),
        child: SelectionArea(
          onSelectionChanged: _onSelectionChanged,
          // The popup's surface is the received bubble's color, so use its actions menu's colors instead
          contextMenuBuilder: (_, region) {
            final scope = BubbleSelectionScope.maybeOf(this.context);
            final items = [
              for (final item in region.contextMenuButtonItems)
                if (!(scope?.showsAction(item.type) ?? false))
                  if (item.type == ContextMenuButtonType.copy)
                    item.copyWith(
                      onPressed: () {
                        _selection?.copy();
                        item.onPressed?.call();
                      },
                    )
                  else
                    item,
            ];
            if (items.isEmpty) return const SizedBox.shrink();
            return Theme(
              data: theme.copyWith(
                cardColor: theme.colorScheme.surfaceContainerHighest,
                colorScheme: theme.colorScheme.copyWith(
                  surface: theme.colorScheme.surfaceContainerHighest,
                  onSurface: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              child: AdaptiveTextSelectionToolbar.buttonItems(anchors: region.contextMenuAnchors, buttonItems: items),
            );
          },
          child: SelectionListener(
            selectionNotifier: _listener,
            child: Listener(
              onPointerDown: _pressed ? null : (_) => setState(() => _pressed = true),
              child: MouseRegion(
                cursor: SystemMouseCursors.text,
                child: Builder(
                  builder: (context) => widget.builder(SelectionContainer.maybeOf(context), selectionColor, _pressed),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
