import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// The pieces of the iOS-skin message popup, as [IosPopupLayout] places them.
enum PopupSlot { details, picker, preview, menu }

/// The actions a menu with room for [rows] rows shows, and the ones behind its "More..." row: all of them when they
/// fit, otherwise one row fewer, so "More..." gets the last row.
({List<T> shown, List<T> more}) splitMenuActions<T>(List<T> actions, int rows) {
  if (actions.length <= rows) return (shown: actions, more: <T>[]);
  final shown = max(rows - 1, 0);
  return (shown: actions.sublist(0, shown), more: actions.sublist(shown));
}

/// Lays out the iOS-skin message popup in one pass from the pieces' real sizes, like UIKit's context menu:
///
/// - the reaction details ([PopupSlot.details]) at the top,
/// - the actions menu ([PopupSlot.menu]) at the bottom, given whatever height the other pieces leave (it decides
///   from that how many actions to show),
/// - the message preview ([PopupSlot.preview]) just above the menu, lifted there from where the bubble sat in the
///   list as [lift] runs,
/// - the tapback picker ([PopupSlot.picker]) just above the preview, its tail overlapping the preview's top.
///
/// The details and picker are optional. Received messages line up on the bubble's left edge; the picker and menu
/// shift left together (taking the preview with them) when they'd run off the right edge. Sent messages line up on
/// the right.
class IosPopupLayout extends MultiChildLayoutDelegate {
  IosPopupLayout({
    required this.lift,
    required this.bubble,
    required this.startBottom,
    required this.isFromMe,
    required this.topInset,
    required this.minMenuHeight,
  }) : super(relayout: lift);

  /// Gap kept between the popup's pieces and the screen's sides.
  static const double edgeMargin = 15;

  /// Space between the menu's bottom and the bottom of the screen.
  static const double bottomMargin = 30;

  /// Space between the reaction details and what's below them, and between the preview and the menu.
  static const double gap = 10;

  /// How far the picker's tail (the thought-bubble dots) reaches down over the preview.
  static const double pickerOverlap = 5;

  /// How far a received message's picker and menu sit right of its bubble's left edge.
  static const double overlayIndent = 10;

  /// 0 with the preview where the bubble sat in the list, 1 with it above the menu.
  final Animation<double> lift;

  /// The bubble's rect in the list, in window coordinates.
  final Rect bubble;

  /// Where the preview starts its lift: the bubble's bottom, as a distance from the bottom of the screen.
  final double startBottom;

  final bool isFromMe;

  /// Nothing goes above this (the status bar).
  final double topInset;

  /// The menu's height with a single row, which it gets even when nothing's left over.
  final double minMenuHeight;

  @override
  void performLayout(Size size) {
    final hasDetails = hasChild(PopupSlot.details);
    final hasPicker = hasChild(PopupSlot.picker);
    final details = hasDetails
        ? layoutChild(PopupSlot.details, BoxConstraints.tightFor(width: size.width - 2 * edgeMargin))
        : Size.zero;
    // Unbounded height: a bubble sizes to its content, but some fill whatever height they're allowed
    final free = BoxConstraints(maxWidth: size.width);
    final preview = layoutChild(PopupSlot.preview, free);
    final picker = hasPicker ? layoutChild(PopupSlot.picker, free) : Size.zero;

    // The menu gets what's left once the details, picker and preview have their room
    final contentTop = hasDetails ? topInset + details.height + gap : topInset;
    final pickerRoom = hasPicker ? picker.height - pickerOverlap : 0.0;
    final menuBottom = size.height - bottomMargin;
    final menuRoom = menuBottom - gap - preview.height - pickerRoom - contentTop;
    final menu = layoutChild(
      PopupSlot.menu,
      BoxConstraints(maxWidth: size.width - 2 * edgeMargin, maxHeight: max(menuRoom, minMenuHeight)),
    );
    final menuTop = menuBottom - menu.height;

    // Lifted from its place in the list to just above the menu, but never under the status bar
    final startTop = size.height - startBottom - preview.height;
    final endTop = max(menuTop - gap - preview.height, topInset);
    final previewTop = lerpDouble(startTop, endTop, lift.value)!;

    final double previewLeft;
    final double Function(Size child) overlayLeft;
    if (isFromMe) {
      previewLeft = size.width - max(edgeMargin, size.width - bubble.right) - preview.width;
      overlayLeft = (child) => size.width - edgeMargin - child.width;
    } else {
      final preferred = bubble.left + overlayIndent;
      final overlayWidth = max(picker.width, menu.width);
      final left = preferred.clamp(edgeMargin, max(edgeMargin, size.width - overlayWidth - edgeMargin)).toDouble();
      overlayLeft = (_) => left;
      final shifted = max(edgeMargin, bubble.left - (preferred - left));
      previewLeft = shifted.clamp(edgeMargin, max(edgeMargin, size.width - preview.width - edgeMargin)).toDouble();
    }

    if (hasDetails) positionChild(PopupSlot.details, Offset(edgeMargin, topInset));
    positionChild(PopupSlot.preview, Offset(previewLeft, previewTop));
    if (hasPicker) {
      // Rides on the preview as it lifts
      final pickerTop = max(previewTop + pickerOverlap - picker.height, topInset);
      positionChild(PopupSlot.picker, Offset(overlayLeft(picker), pickerTop));
    }
    positionChild(PopupSlot.menu, Offset(overlayLeft(menu), menuTop));
  }

  @override
  bool shouldRelayout(IosPopupLayout oldDelegate) =>
      lift != oldDelegate.lift ||
      bubble != oldDelegate.bubble ||
      startBottom != oldDelegate.startBottom ||
      isFromMe != oldDelegate.isFromMe ||
      topInset != oldDelegate.topInset ||
      minMenuHeight != oldDelegate.minMenuHeight;
}
