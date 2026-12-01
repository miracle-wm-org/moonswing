// The seam the todo board (`moonkan`), the code dashboard (`moonlab`) and the
// system monitor (`moonmonitor`) are embedded through: what the clients copied from the shell must still match
// it, and every client glyph must name a shell glyph.

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing/shell_host.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/tokens.dart';

void main() {
  test('the board\'s sizes are the shell\'s tokens', () {
    expect(MoonswingRadii.control, ShellRadii.control);
    expect(MoonswingRadii.card, ShellRadii.card);
    expect(MoonswingRadii.pill, ShellRadii.pill);
    expect(MoonswingFontSizes.caption, ShellFontSizes.caption);
    expect(MoonswingFontSizes.secondary, ShellFontSizes.secondary);
    expect(MoonswingFontSizes.body, ShellFontSizes.body);
    expect(MoonswingFontSizes.label, ShellFontSizes.label);
    expect(MoonswingFontSizes.title, ShellFontSizes.title);
    expect(MoonswingFontSizes.heading, ShellFontSizes.heading);
    expect(MoonswingSizes.minTapTarget, ShellSizes.minTapTarget);
    expect(MoonswingSizes.iconButton, ShellSizes.iconButton);
    expect(kMoonswingErrorColor, kErrorColor);
    expect(kMoonswingWarningColor, kWarningColor);
  });

  test('every board glyph is drawn as the shell glyph of its name', () {
    for (final glyph in MoonswingGlyph.values) {
      expect(kShellGlyphOf[glyph], ShellGlyph.values.byName(glyph.name));
    }
  });

  test('the board\'s palette is the theme\'s', () {
    const theme = ThemeConfig(
      accent: Color(0xFF123456),
      popupBackground: Color(0xCC101010),
      fontFamily: 'Inter',
    );
    final style = moonswingStyleOf(theme);
    expect(style.accent, theme.accent);
    expect(style.accentText, theme.accentText);
    expect(style.popupForeground, theme.popupForeground);
    expect(style.fontFamily, 'Inter');
    expect(style.sliderTrack, theme.sliderTrack);
    // A card over dense text is opaque whatever the theme's popup alpha.
    expect(style.opaqueFill, const Color(0xFF101010));
  });

  test('the standalone host falls back to the shell\'s default theme', () {
    final standalone = MoonswingSettings.defaults.style;
    final shell = moonswingStyleOf(const ThemeConfig());
    expect(standalone.sliderTrack, shell.sliderTrack);
    expect(standalone.controlSurface, shell.controlSurface);
  });
}
