// The bar's todo button: opens the overview on its Todo tab, on the output it
// was clicked on.
//
// Like `keybinds.dart` it creates no window of its own — it pokes
// [SettingsController] and the root owns the overview, which is what keeps a
// shell with four bars from opening four boards.

import 'package:flutter/widgets.dart';

import 'package:moonswing/bar_button.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonkan/todo/todo_store.dart';

/// The bar's checklist icon, with a count of what is due today or overdue.
class TodoButton extends StatelessWidget {
  const TodoButton({super.key, this.controller, this.store});

  /// Defaults to the singletons the root listens to; a widget test passes its
  /// own.
  final SettingsController? controller;
  final TodoStore? store;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final store = this.store ?? TodoStore.instance;
    return BarButton(
      // Tap-*down*, for the reason `KeybindsButton` gives: the coordinator's
      // reopen guard is armed and consumed inside the one pointer-down.
      onTapDown: (_) => (controller ?? SettingsController.instance).toggle(
        OverviewTab.todo,
        // The connector, which is also the root's key for this output's
        // surfaces. Null while outputs are still being enumerated, and the
        // root then lets the compositor pick — the focused output, which is
        // where a click just happened.
        output: DisplayScope.of(context)?.name,
      ),
      // The count beside the icon on a top bar, under it on a side one.
      child: BarFlex(
        children: [
          ShellIcon(
            ShellGlyph.listCheck,
            size: ShellFontSizes.label,
            color: theme.foreground,
          ),
          // The store notifies on every drag on the board; the bar redraws
          // only when the number it shows moves.
          StoreSelector<int>(
            listenable: store,
            selector: () => store.dueCount,
            builder: (context, due) => due == 0
                ? const SizedBox.shrink()
                : Padding(
                    padding: BarScope.isVerticalOf(context)
                        ? const EdgeInsets.only(top: 2)
                        : const EdgeInsets.only(left: 5),
                    child: BarText(
                      '$due',
                      style: TextStyle(
                        fontSize: ShellFontSizes.secondary,
                        color: theme.foreground,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

final Module todoModule = Module.plain(
  configKey: 'todo',
  builder: (context) => const TodoButton(),
);
