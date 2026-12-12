import 'package:flutter/material.dart';

/// Width classes for tablets, foldables and landscape phones.
///
/// Thresholds are logical pixels read from [MediaQuery.sizeOf]:
/// - [LunaBreakpoint.compact]  `< 600`
/// - [LunaBreakpoint.medium]   `600 – 839` (foldables, small tablets)
/// - [LunaBreakpoint.expanded] `840 – 1199` (tablets, landscape windows)
/// - [LunaBreakpoint.large]    `>= 1200` (large tablets / desktop windows)
enum LunaBreakpoint { compact, medium, expanded, large }

/// Pure functional responsive helpers.
///
/// Everything reads [MediaQuery] at the call site (no `InheritedWidget`, no
/// state object, no rebuild bookkeeping), so widgets can opt in with a single
/// function call and nothing is cached across window resizes.
abstract final class LunaResponsive {
  /// Width of the widest [LunaBreakpoint.compact] viewport (exclusive).
  static const double compactMax = 600.0;

  /// Width of the widest [LunaBreakpoint.medium] viewport (exclusive).
  static const double mediumMax = 840.0;

  /// Width of the widest [LunaBreakpoint.expanded] viewport (exclusive).
  static const double expandedMax = 1200.0;

  /// Maximum width of the centered conversation column in a wide chat.
  static const double feedMaxWidth = 720.0;

  /// Maximum width of the floating navigation dock.
  static const double dockMaxWidth = 520.0;

  /// Maximum width of a centered modal / popup surface.
  static const double popupMaxWidth = 420.0;

  /// Viewports shorter than this are treated as landscape / split-screen.
  static const double shortViewportHeight = 520.0;

  static const double _compactGutter = 16.0;
  static const double _mediumGutter = 20.0;
  static const double _expandedGutter = 28.0;
  static const double _largeGutter = 32.0;

  static const double _compactContentMax = 720.0;
  static const double _mediumContentMax = 720.0;
  static const double _expandedContentMax = 840.0;
  static const double _largeContentMax = 960.0;

  /// The current width class of [context].
  static LunaBreakpoint of(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    if (width < compactMax) return LunaBreakpoint.compact;
    if (width < mediumMax) return LunaBreakpoint.medium;
    if (width < expandedMax) return LunaBreakpoint.expanded;
    return LunaBreakpoint.large;
  }

  /// True once content starts being constrained and centered as a wide layout
  /// (`expanded` and `large`, i.e. `>= 840dp`).
  ///
  /// `medium` intentionally stays single-column full-width so that the common
  /// `800x600` test viewport (and 600–839dp foldables) keeps the phone layout.
  static bool isWide(BuildContext context) =>
      of(context).index >= LunaBreakpoint.expanded.index;

  /// Maximum width of a page's content column.
  ///
  /// On phones the value is wider than the screen, so wrapping a page in
  /// `ConstrainedBox(maxWidth: contentMaxWidth)` is a no-op there.
  static double contentMaxWidth(BuildContext context) => switch (of(context)) {
    LunaBreakpoint.compact => _compactContentMax,
    LunaBreakpoint.medium => _mediumContentMax,
    LunaBreakpoint.expanded => _expandedContentMax,
    LunaBreakpoint.large => _largeContentMax,
  };

  /// Outer horizontal page margin for the current width class.
  static double gutter(BuildContext context) => switch (of(context)) {
    LunaBreakpoint.compact => _compactGutter,
    LunaBreakpoint.medium => _mediumGutter,
    LunaBreakpoint.expanded => _expandedGutter,
    LunaBreakpoint.large => _largeGutter,
  };

  /// Horizontal page inset: side gutter plus the safe-area insets.
  ///
  /// Vertical padding stays page specific (headers, keyboard, dock insets).
  static EdgeInsets pagePadding(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final double side = gutter(context);
    return EdgeInsets.fromLTRB(side + safe.left, 0.0, side + safe.right, 0.0);
  }

  /// Landscape phones and short split-screen windows need tighter chrome.
  static bool isShortViewport(BuildContext context) =>
      MediaQuery.sizeOf(context).height < shortViewportHeight;

  /// Feed top inset that clears the floating chat controls.
  static double chatTopClearance(BuildContext context) =>
      isShortViewport(context) ? 72.0 : 104.0;

  /// Feed bottom inset that clears the composer.
  static double chatBottomClearance(BuildContext context) =>
      isShortViewport(context) ? 24.0 : 34.0;
}
