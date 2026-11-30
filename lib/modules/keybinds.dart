// The keyboard button that opens the overview on its Shortcuts tab — the
// keybind cheat sheet.
//
// It creates no window of its own: it pokes [SettingsController], exactly as
// `launcher.dart` pokes its own — the root owns every window, and that is what
// keeps a shell with four bars from opening four sheets.

import 'package:flutter/widgets.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The bar's keyboard icon.
class KeybindsButton extends StatelessWidget {
  const KeybindsButton({super.key, this.controller});

  /// The controller this pokes. Defaults to the singleton the root listens to;
  /// a widget test passes its own.
  final SettingsController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return BarButton(
      // Tap-*down*, like every other button in the bar that opens a surface:
      // `PopupDismissArea`'s ancestor `Listener` fires before any descendant
      // recognizer, and the coordinator's reopen guard is armed and consumed
      // inside that one pointer-down — so a sheet opened from `onTap` would be
      // dismissed by the very press that opened it.
      // On this bar's output, the todo button's way: the sheet is a tab of the
      // overview now, and the overview is opened where it was pointed at.
      onTapDown: (_) => (controller ?? SettingsController.instance).toggle(
        OverviewTab.shortcuts,
        output: DisplayScope.of(context)?.name,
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
