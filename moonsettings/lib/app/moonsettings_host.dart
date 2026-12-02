// Moonsettings as a Moonswing environment. It is the standalone host — links
// open with `xdg-open`, notifications go over D-Bus, the controls are the
// standalone ones — except for the two things a window drawn in the shell's own
// theme has to answer as the shell does: the palette is the active theme
// (`ThemeScope`, which `ThemeProvider` publishes and follows), and a glyph is
// drawn through the theme's icon pack. Without them the layout Settings shares
// with every app (`MoonswingAppScaffold`, the sidebar, the page header) would be
// drawn in the default theme here and in the user's in the overview.

import 'package:flutter/widgets.dart';

import 'package:moonswing_core/host_bridge.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

class MoonsettingsHost extends StandaloneMoonswingHost {
  const MoonsettingsHost();

  @override
  MoonswingStyle style(BuildContext context) =>
      moonswingStyleOf(ThemeScope.of(context));

  @override
  Widget icon(
    BuildContext context,
    MoonswingGlyph glyph, {
    required double size,
    Color? color,
  }) => ShellIcon(kShellGlyphOf[glyph]!, size: size, color: color);
}
