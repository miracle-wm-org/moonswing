// The Kanban tab's search, drawn in the overview's header where the Settings
// tab has the settings search, rather than heading the board.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonkan/todo/todo_board.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_search_bar.dart'
    show kSettingsSearchFieldMaxWidth;
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The board's search field, the same control as the settings search beside
/// the same tab strip: a magnifier, the query, and — while something is
/// searched — how many cards it left showing and a clear button.
///
/// Everything the field does is the board's, through [controller]: an edit
/// filters the board, and the keys the field declines (Escape, Ctrl+F) are the
/// board's handler's, so Escape clears the search before it closes the
/// overview, as it did with the field on the board. The field takes the width
/// its slot gives it, up to the settings search's.
class TodoHeaderSearch extends StatelessWidget {
  const TodoHeaderSearch({super.key, required this.controller});

  final TodoSearchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Focus(
      // The field below is the Tab stop; this only hears what it declines.
      skipTraversal: true,
      onKeyEvent: controller.handleKey,
      child: LayoutBuilder(
        builder: (context, constraints) => SettingsTextField(
          controller: controller.text,
          focusNode: controller.focusNode,
          width: math.min(constraints.maxWidth, kSettingsSearchFieldMaxWidth),
          hint: 'Search todos (Ctrl+F)',
          onChanged: controller.changed,
          leading: ShellIcon(
            ShellGlyph.search,
            size: 12,
            color: theme.popupForeground.withValues(alpha: 0.45),
          ),
          // One widget always, rebuilding inside itself: swapping `trailing`
          // between null and a button restructures the field around its
          // `EditableText`, which drops the focus the user is typing into.
          trailing: _Trailing(controller: controller),
        ),
      ),
    );
  }
}

/// The match count and the clear button, or the clear button's room.
class _Trailing extends StatelessWidget {
  const _Trailing({required this.controller});

  final TodoSearchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return ValueListenableBuilder<int?>(
      valueListenable: controller.matches,
      builder: (context, matches, _) => ValueListenableBuilder(
        valueListenable: controller.text,
        builder: (context, value, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (matches != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  describeTodoMatches(matches),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: ShellFontSizes.secondary,
                    color: theme.popupForeground.withValues(alpha: 0.6),
                  ),
                ),
              ),
            if (value.text.isEmpty)
              const SizedBox.square(dimension: ShellSizes.iconButtonDense)
            else
              SettingsIconButton(
                icon: ShellGlyph.close,
                size: 10,
                box: ShellSizes.iconButtonDense,
                tooltip: 'Clear the search',
                onTap: controller.clear,
              ),
          ],
        ),
      ),
    );
  }
}
