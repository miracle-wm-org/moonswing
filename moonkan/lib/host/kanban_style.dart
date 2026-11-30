// What the board is drawn in: the colours and the one font it reads, and the
// sizes it lays itself out by.
//
// The board never names a theme. The embedding hands it a [KanbanStyle]
// through its [KanbanHost] — the shell's is built from the active theme, so
// the overview's Kanban tab follows a theme switch like any other surface;
// the standalone app reads the same theme file the shell does.

import 'package:flutter/widgets.dart';

import 'package:moonkan/host/kanban_host.dart';

/// The palette and font the board is drawn in.
///
/// The names are the shell theme's own (`popup_foreground` is
/// [popupForeground], and so on), because the board is a card on the theme's
/// popup surface wherever it runs, and a palette mapped field for field is one
/// nobody has to think about translating.
@immutable
class KanbanStyle {
  const KanbanStyle({
    required this.accent,
    required this.accentText,
    required this.popupBackground,
    required this.popupForeground,
    required this.controlSurface,
    required this.divider,
    required this.surfaceHover,
    required this.popupShadowColor,
    required this.scrim,
    required this.fontFamily,
  });

  final Color accent;

  /// [accent] as it reads as text on [popupBackground] — moved along its own
  /// lightness ramp where the accent itself would not read.
  final Color accentText;
  final Color popupBackground;
  final Color popupForeground;
  final Color controlSurface;
  final Color divider;
  final Color surfaceHover;
  final Color popupShadowColor;
  final Color scrim;
  final String fontFamily;

  /// [popupBackground] made opaque: what a card or panel over dense text is
  /// filled with, whatever the theme's popup alpha.
  Color get opaqueFill => popupBackground.withValues(alpha: 1.0);

  /// The embedding's style, through its [KanbanHost].
  static KanbanStyle of(BuildContext context) =>
      KanbanHost.of(context).style(context);

  @override
  bool operator ==(Object other) =>
      other is KanbanStyle &&
      other.accent == accent &&
      other.accentText == accentText &&
      other.popupBackground == popupBackground &&
      other.popupForeground == popupForeground &&
      other.controlSurface == controlSurface &&
      other.divider == divider &&
      other.surfaceHover == surfaceHover &&
      other.popupShadowColor == popupShadowColor &&
      other.scrim == scrim &&
      other.fontFamily == fontFamily;

  @override
  int get hashCode => Object.hash(
    accent,
    accentText,
    popupBackground,
    popupForeground,
    controlSurface,
    divider,
    surfaceHover,
    popupShadowColor,
    scrim,
    fontFamily,
  );
}

// The sizes below are the shell's tokens (`lib/theme/tokens.dart` in the
// shell), named for the board. They are copies on purpose — the board cannot
// import the shell — and `test/kanban_tokens_test.dart` in the shell pins each
// one to its original, so the embedded board cannot drift from the overview it
// sits in.

/// Corner radii.
abstract final class KanbanRadii {
  static const double control = 6;
  static const double card = 8;
}

/// The type scale, relative to [body]. A theme's font size is a `TextScaler`
/// on the `MediaQuery` above, never a different number here.
abstract final class KanbanFontSizes {
  static const double caption = 11;
  static const double secondary = 12;
  static const double body = 13;
  static const double label = 14;
  static const double title = 16;
}

/// Pointer-target boxes.
abstract final class KanbanSizes {
  static const double minTapTarget = 24;
  static const double iconButton = 26;
}

/// What a failure is drawn in, on every palette.
const Color kKanbanErrorColor = Color(0xFFE06C75);

extension KanbanColorAlpha on Color {
  /// This colour with its alpha capped at [alpha] — a tint that a theme with
  /// an opaque colour must not turn into a solid block.
  Color atMostAlpha(double alpha) =>
      a <= alpha ? this : withValues(alpha: alpha);
}
