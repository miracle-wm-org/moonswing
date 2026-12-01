// What a client is drawn in: the colours and the one font it reads, and the
// sizes it lays itself out by.
//
// A client never names a theme. The environment hands it a [MoonswingStyle]
// through its [MoonswingHost] — the shell's is built from the active theme, so
// an embedded client follows a theme switch like any other surface; the
// standalone host reads the same theme file the shell does.

import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// The palette and font a client is drawn in.
///
/// The names are the shell theme's own (`popup_foreground` is
/// [popupForeground], and so on): a client is a card on the theme's popup
/// surface wherever it runs, and a palette mapped field for field is one
/// nobody has to think about translating. A key a client needs and this
/// lacks is added here, to `moonswingStyleOf` in the shell and to the
/// standalone reader — never read from a theme file by the client itself.
@immutable
class MoonswingStyle {
  const MoonswingStyle({
    required this.accent,
    required this.accentText,
    required this.popupBackground,
    required this.popupForeground,
    required this.controlSurface,
    required this.sliderTrack,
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

  /// The unfilled part of a bar or slider — a meter's track.
  final Color sliderTrack;
  final Color divider;
  final Color surfaceHover;
  final Color popupShadowColor;
  final Color scrim;
  final String fontFamily;

  /// [popupBackground] made opaque: what a card or panel over dense text is
  /// filled with, whatever the theme's popup alpha.
  Color get opaqueFill => popupBackground.withValues(alpha: 1.0);

  /// The embedding's style, through its [MoonswingHost].
  static MoonswingStyle of(BuildContext context) =>
      MoonswingHost.of(context).style(context);

  @override
  bool operator ==(Object other) =>
      other is MoonswingStyle &&
      other.accent == accent &&
      other.accentText == accentText &&
      other.popupBackground == popupBackground &&
      other.popupForeground == popupForeground &&
      other.controlSurface == controlSurface &&
      other.sliderTrack == sliderTrack &&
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
    sliderTrack,
    divider,
    surfaceHover,
    popupShadowColor,
    scrim,
    fontFamily,
  );
}

// The sizes below are the shell's tokens (`lib/theme/tokens.dart` in the
// shell). They are copies on purpose — this package cannot import the shell —
// and `test/shell_host_test.dart` in the shell pins each one to its original,
// so an embedded client cannot drift from the surfaces around it.

/// Corner radii.
abstract final class MoonswingRadii {
  static const double control = 6;
  static const double card = 8;
  static const double pill = 20;
}

/// The type scale, relative to [body]. A theme's font size is a `TextScaler`
/// on the `MediaQuery` above, never a different number here.
abstract final class MoonswingFontSizes {
  static const double caption = 11;
  static const double secondary = 12;
  static const double body = 13;
  static const double label = 14;
  static const double title = 16;
  static const double heading = 20;
}

/// Pointer-target boxes.
abstract final class MoonswingSizes {
  static const double minTapTarget = 24;
  static const double iconButton = 26;
}

/// What a failure is drawn in, on every palette.
const Color kMoonswingErrorColor = Color(0xFFE06C75);

/// The one amber: something gone stale rather than broken.
const Color kMoonswingWarningColor = Color(0xFFE5C07B);

extension MoonswingColorAlpha on Color {
  /// This colour with its alpha capped at [alpha] — a tint that a theme with
  /// an opaque colour must not turn into a solid block.
  Color atMostAlpha(double alpha) =>
      a <= alpha ? this : withValues(alpha: alpha);
}
