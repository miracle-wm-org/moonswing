// Moonsettings' window: the shell's Settings — the same `SettingsView` the
// overview shows on its Settings tab — under a header with the settings search,
// in the shell's own theme. The pages edit the same files and talk to the same
// services the shell's do, so a change made here is live in a running shell
// and the other way round.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonsettings/settings/settings_highlight.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonsettings/settings/settings_search_bar.dart';
import 'package:moonsettings/settings/settings_view.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/tab_focus_traversal.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';

class MoonsettingsApp extends StatelessWidget {
  const MoonsettingsApp({
    super.key,
    required this.notMiracle,
    this.route,
  });

  /// Whether the compositor is not Miracle WM; see `watchNotMiracle`.
  final ValueListenable<bool> notMiracle;

  /// Where to open, from the command line. Null is the first page.
  final SettingsRoute? route;

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Moonsettings',
    color: const Color(0xFF000000),
    debugShowCheckedModeBanner: false,
    // Inside the app, whose MediaQuery the theme's text scale is applied to.
    builder: (context, _) => ThemeProvider(
      child: MoonsettingsHome(notMiracle: notMiracle, route: route),
    ),
  );
}

/// The header and the settings, in one window.
class MoonsettingsHome extends StatefulWidget {
  const MoonsettingsHome({super.key, required this.notMiracle, this.route});

  final ValueListenable<bool> notMiracle;
  final SettingsRoute? route;

  @override
  State<MoonsettingsHome> createState() => _MoonsettingsHomeState();
}

class _MoonsettingsHomeState extends State<MoonsettingsHome> {
  // Listens for Ctrl+F; never a Tab stop of its own.
  final _focusNode = FocusNode(skipTraversal: true);
  final _searchFocus = FocusNode();
  final _highlight = SettingsHighlightController();

  // The page lives in an Overlay so the controls' dropdowns, colour pickers,
  // tooltips and the search results can float over it — the overview's
  // arrangement. Overlay does not rebuild its initial entries on setState, so
  // the entry is marked when the page changes.
  late final OverlayEntry _entry = OverlayEntry(builder: _buildPage);

  late String _category = initialSettingsCategory(
    widget.route,
    notMiracle: widget.notMiracle.value,
  );

  void _select(String category) {
    _category = category;
    _entry.markNeedsBuild();
  }

  /// A search result, or a link from one page to another: the sidebar moves,
  /// and the highlight takes the Shell or Window Manager pane to its category
  /// and the row.
  void _jumpTo(SettingsField field) {
    _category = field.route.category;
    if (settingsJumpNeedsHighlight(field)) _highlight.jumpTo(field);
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _searchFocus.dispose();
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return TabFocusTraversal(
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 14,
          color: theme.popupForeground,
        ),
        child: KeyboardListener(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: (event) {
            // Ctrl+F, the overview's binding for the same field.
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.keyF &&
                HardwareKeyboard.instance.isControlPressed) {
              _searchFocus.requestFocus();
            }
          },
          child: SettingsHighlightScope(
            controller: _highlight,
            onJump: _jumpTo,
            child: SettingsSession(
              notMiracle: widget.notMiracle,
              // Everything floating over the pages paints opaque, as it does
              // over the overview's panel: dense text under a see-through
              // card leaves neither readable.
              child: OpaquePopupScope(
                child: ColoredBox(
                  color: opaquePopupFill(theme),
                  child: Overlay(initialEntries: [_entry]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Row(
            children: [
              Text(
                'Settings',
                style: TextStyle(
                  fontSize: ShellFontSizes.title,
                  fontWeight: FontWeight.w600,
                  color: theme.popupForeground,
                ),
              ),
              const Spacer(),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: kSettingsSearchFieldMaxWidth,
                ),
                child: SettingsSearchBar(
                  focusNode: _searchFocus,
                  onJump: _jumpTo,
                ),
              ),
            ],
          ),
        ),
        // No rule under the header, as the overview has none under its own:
        // the sidebar's divider and the page's cards set the chrome apart.
        Expanded(
          child: SettingsView(
            category: _category,
            onCategorySelected: _select,
            route: widget.route,
          ),
        ),
      ],
    );
  }
}
