// The shell's theme and icon packs as a `MoonswingHost` sees them: the palette
// a host answers `style` with, and the shell glyph each host glyph is drawn
// as. Here rather than in the shell's host so that Moonsettings — the shell's
// settings, drawn in the shell's theme in a window of its own — answers with
// the same palette and glyphs, and the layout it shares with every other app
// (`package:moonswing_host`'s app layout) looks as it does in the overview.

import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/theme/theme_config.dart';

/// A host's palette, from the shell theme it is drawn in.
MoonswingStyle moonswingStyleOf(ThemeConfig theme) => MoonswingStyle(
  accent: theme.accent,
  accentText: theme.accentText,
  popupBackground: theme.popupBackground,
  popupForeground: theme.popupForeground,
  controlSurface: theme.controlSurface,
  sliderTrack: theme.sliderTrack,
  divider: theme.divider,
  surfaceHover: theme.surfaceHover,
  popupShadowColor: theme.popupShadowColor,
  scrim: theme.scrim,
  fontFamily: theme.fontFamily,
);

/// The shell glyph each host glyph is drawn as: the member of the same name.
/// `test/shell_host_test.dart` pins that every host glyph has one.
final Map<MoonswingGlyph, ShellGlyph> kShellGlyphOf = {
  for (final glyph in MoonswingGlyph.values)
    glyph: ShellGlyph.values.byName(glyph.name),
};
