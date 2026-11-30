// The seam the todo board (the `moonkan` package) is embedded through: what
// the board copied from the shell must still match it, and every board glyph
// must name a shell glyph.

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/host/kanban_glyph.dart';
import 'package:moonkan/host/kanban_style.dart';
import 'package:moonswing/icons/shell_glyph.dart';
import 'package:moonswing/kanban/shell_kanban_host.dart';
import 'package:moonswing/theme/theme_config.dart';
import 'package:moonswing/theme/tokens.dart';

void main() {
  test('the board\'s sizes are the shell\'s tokens', () {
    expect(KanbanRadii.control, ShellRadii.control);
    expect(KanbanRadii.card, ShellRadii.card);
    expect(KanbanFontSizes.caption, ShellFontSizes.caption);
    expect(KanbanFontSizes.secondary, ShellFontSizes.secondary);
    expect(KanbanFontSizes.body, ShellFontSizes.body);
    expect(KanbanFontSizes.label, ShellFontSizes.label);
    expect(KanbanFontSizes.title, ShellFontSizes.title);
    expect(KanbanSizes.minTapTarget, ShellSizes.minTapTarget);
    expect(KanbanSizes.iconButton, ShellSizes.iconButton);
    expect(kKanbanErrorColor, kErrorColor);
  });

  test('every board glyph is drawn as the shell glyph of its name', () {
    for (final glyph in KanbanGlyph.values) {
      expect(kShellGlyphOfKanban[glyph], ShellGlyph.values.byName(glyph.name));
    }
  });

  test('the board\'s palette is the theme\'s', () {
    const theme = ThemeConfig(
      accent: Color(0xFF123456),
      popupBackground: Color(0xCC101010),
      fontFamily: 'Inter',
    );
    final style = kanbanStyleOf(theme);
    expect(style.accent, theme.accent);
    expect(style.accentText, theme.accentText);
    expect(style.popupForeground, theme.popupForeground);
    expect(style.fontFamily, 'Inter');
    // A card over dense text is opaque whatever the theme's popup alpha.
    expect(style.opaqueFill, const Color(0xFF101010));
  });
}
