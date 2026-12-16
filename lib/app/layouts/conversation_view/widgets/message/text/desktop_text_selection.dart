import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Desktop: lets the mouse select part of a bubble's text.
///
/// Drag selects, Ctrl+C copies, and a right-click on the selection opens the platform's normal text menu (Copy,
/// Select All) plus "More Options", which opens the message popup. A right-click anywhere else, or with nothing
/// selected, opens the message popup straight away, as it does without selection.
///
/// [SelectionArea] wins the right-click over the popup holder's own `onSecondaryTapUp`, so the popup is opened
/// from here through [onSecondaryClick].
class DesktopTextSelection extends StatefulWidget {
  const DesktopTextSelection({super.key, required this.builder, this.onSecondaryClick, this.selectionColor});

  /// Builds the text. Pass [registrar] and [selectionColor] on to the `RichText`.
  final Widget Function(BuildContext context, SelectionRegistrar? registrar, Color? selectionColor) builder;

  /// Opens the message popup; null where there is none (e.g. inside the popup itself).
  final VoidCallback? onSecondaryClick;

  final Color? selectionColor;

  @override
  State<DesktopTextSelection> createState() => DesktopTextSelectionState();
}

@visibleForTesting
class DesktopTextSelectionState extends State<DesktopTextSelection> {
  final FocusNode _focus = FocusNode(debugLabel: 'DesktopTextSelection');
  String _selected = '';
  bool _secondaryDown = false;

  @visibleForTesting
  String get selectedText => _selected;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    _secondaryDown = event.kind == PointerDeviceKind.mouse && event.buttons & kSecondaryMouseButton != 0;
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_secondaryDown) return;
    _secondaryDown = false;
    // The SelectionArea handles the click once the gesture arena resolves, after this: a click outside the selection
    // clears it there. So decide after the frame whether the text menu is showing or the popup should open.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selected.isEmpty) widget.onSecondaryClick?.call();
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  Widget _contextMenu(BuildContext context, SelectableRegionState state) {
    if (_selected.isEmpty) return const SizedBox.shrink();
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        ...state.contextMenuButtonItems,
        if (widget.onSecondaryClick != null)
          ContextMenuButtonItem(
            label: 'More Options',
            onPressed: () {
              state.hideToolbar();
              _focus.unfocus();
              widget.onSecondaryClick!();
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Off web, Flutter keeps a selection when you click outside it, so drop focus here to clear it.
    return TapRegion(
      onTapOutside: (_) {
        if (_focus.hasFocus) _focus.unfocus();
      },
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: SelectionArea(
          focusNode: _focus,
          onSelectionChanged: (content) => _selected = content?.plainText ?? '',
          contextMenuBuilder: _contextMenu,
          // I-beam over the text; link spans still show their own pointer cursor
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: Builder(
              builder: (context) => widget.builder(
                context,
                SelectionContainer.maybeOf(context),
                widget.selectionColor ?? DefaultSelectionStyle.of(context).selectionColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
