// The keyboard button that opens the keybind cheat sheet — Moonsettings'
// Shortcuts page.
//
// It opens nothing itself: it pokes [SettingsController], which the shell
// answers by starting Moonsettings on that page (`moonswing_apps.dart`).

import 'package:flutter/widgets.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The bar's keyboard icon.
class KeybindsButton extends StatelessWidget {
  const KeybindsButton({super.key, this.controller});

  /// The controller this pokes. Defaults to the singleton the shell listens to;
  /// a widget test passes its own.
  final SettingsController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return BarButton(
      onTap: () => (controller ?? SettingsController.instance).open(
        SettingsRoute.shortcuts,
      ),
      child: ShellIcon(
        ShellGlyph.keyboard,
        size: ShellFontSizes.label,
        color: theme.foreground,
      ),
    );
  }
}

final Module keybindsModule = Module.plain(
  configKey: 'keybinds',
  builder: (context) => const KeybindsButton(),
);
