import 'package:bluebubbles/helpers/platform/platform_capabilities.dart';
import 'package:flutter/widgets.dart';

/// Responsive form-factor helper unifying Desktop and Web UI while supporting narrow/mobile
/// Web viewports (for example iOS Safari and compact split-screen windows).
class AppLayout {
  const AppLayout._();

  /// Width threshold separating compact (single-pane) from wide (split-pane) layouts.
  static const double compactBreakpoint = 600;

  /// Width threshold for spacious desktop / large-tablet layouts.
  static const double wideBreakpoint = 900;

  /// Whether [width] is narrower than [compactBreakpoint] (single-pane mobile form factor).
  static bool isCompactWidth(double width) => width < compactBreakpoint;

  /// Whether [width] is at least [compactBreakpoint] (split-pane tablet/desktop form factor).
  static bool isWideWidth(double width) => width >= compactBreakpoint;

  /// Whether [context] should render the wide (multi-pane / tablet) layout.
  ///
  /// Returns `false` when [tabletModeEnabled] is disabled or the viewport width is below
  /// [compactBreakpoint].
  static bool isWideLayout(BuildContext context, {bool tabletModeEnabled = true}) {
    if (!tabletModeEnabled) return false;
    return isWideWidth(MediaQuery.sizeOf(context).width);
  }

  /// Whether [context] should render the compact (single-pane) layout.
  static bool isCompactLayout(BuildContext context, {bool tabletModeEnabled = true}) {
    return !isWideLayout(context, tabletModeEnabled: tabletModeEnabled);
  }

  /// Whether [context] should use the unified Desktop UI.
  ///
  /// True on native Desktop OSes (Windows, Linux, macOS) and on wide Web viewports
  /// (desktop browsers, tablets in wide viewports). False on mobile OSes and on narrow
  /// mobile Web viewports such as iOS Safari in portrait.
  static bool usesDesktopUi(BuildContext context, {bool tabletModeEnabled = true}) {
    if (Capabilities.isDesktopOs) return true;
    if (Capabilities.isWeb) return isWideLayout(context, tabletModeEnabled: tabletModeEnabled);
    return false;
  }

  /// Whether pointer/keyboard-first desktop interactions (hover bars, keyboard shortcuts,
  /// context menus) should be enabled on the active platform.
  static bool get prefersDesktopInteractions => Capabilities.prefersDesktopInteractions;
}

/// Convenience [BuildContext] shortcuts mirroring [AppLayout] static helpers.
extension AppLayoutContext on BuildContext {
  /// Whether this context should render the compact (single-pane) layout.
  bool get isCompactLayout => AppLayout.isCompactLayout(this);

  /// Whether this context should render the wide (multi-pane / tablet) layout.
  bool get isWideLayout => AppLayout.isWideLayout(this);

  /// Whether this context should render the unified Desktop UI.
  bool get usesDesktopUi => AppLayout.usesDesktopUi(this);
}
