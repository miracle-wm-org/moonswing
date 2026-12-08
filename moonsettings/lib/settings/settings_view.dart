// The settings themselves, as one widget: the category sidebar beside the page
// it selects. The shell's overview hosts it as its Settings tab, under the
// overview's own header and search; the standalone Moonsettings app hosts it in
// a window of its own. Neither owns a page — they own the category, the route
// they opened at and the highlight a search result publishes.

import 'package:flutter/widgets.dart';

import 'package:moonsettings/settings/accounts.dart';
import 'package:moonsettings/settings/audio.dart';
import 'package:moonsettings/settings/bluetooth.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/default_apps.dart';
import 'package:moonsettings/settings/display.dart';
import 'package:moonsettings/settings/keyboard.dart';
import 'package:moonsettings/settings/miracle.dart';
import 'package:moonsettings/settings/my_computer.dart';
import 'package:moonsettings/settings/network.dart';
import 'package:moonsettings/settings/power.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonsettings/settings/settings_session.dart';
import 'package:moonsettings/settings/shell.dart';
import 'package:moonswing_core/miracle_session.dart' show kNotMiracleMessage;
import 'package:moonswing_host/moonswing_host.dart';

export 'package:moonsettings/settings/settings_session.dart';

/// The sidebar category a settings surface opens on for [route]: the route's,
/// or Network — except the Window Manager pane on another compositor, which
/// lands where a route naming nothing would.
String initialSettingsCategory(
  SettingsRoute? route, {
  bool notMiracle = false,
}) {
  final category = route?.category ?? 'network';
  if (category == 'miracle' && notMiracle) return 'network';
  return category;
}

/// Whether a jump to [field] has to go through the highlight controller — a
/// row to scroll to, or a Shell or Window Manager category to push — rather
/// than being only a change of sidebar category.
bool settingsJumpNeedsHighlight(SettingsField field) =>
    field.highlights ||
    field.route.shellCategory != null ||
    field.route.miracleCategory != null;

/// One sidebar page: its id (`SettingsRoute.category`), label and icon.
@immutable
class SettingsPage {
  const SettingsPage(this.id, this.label, this.icon);

  final String id;
  final String label;
  final MoonswingGlyph icon;
}

/// The sidebar's pages, in its order — the one list of them: the sidebar
/// draws it, [SettingsView] has a page for each, and Moonsettings' command
/// line takes its ids.
const List<SettingsPage> kSettingsPages = [
  SettingsPage('network', 'Network', MoonswingGlyph.wifi),
  SettingsPage('bluetooth', 'Bluetooth', MoonswingGlyph.bluetooth),
  SettingsPage('display', 'Display', MoonswingGlyph.display),
  SettingsPage('audio', 'Audio', MoonswingGlyph.volumeHigh),
  SettingsPage('keyboard', 'Keyboard', MoonswingGlyph.keyboard),
  SettingsPage('power', 'Power', MoonswingGlyph.gauge),
  SettingsPage('default_apps', 'Default Apps', MoonswingGlyph.externalLink),
  SettingsPage('accounts', 'Accounts', MoonswingGlyph.user),
  SettingsPage('shell', 'Shell', MoonswingGlyph.settings),
  SettingsPage('miracle', 'Window Manager', MoonswingGlyph.magic),
  SettingsPage('my_computer', 'My Computer', MoonswingGlyph.microchip),
];

/// The sidebar and the page it has selected, laid out as every Moonswing app
/// is ([MoonswingAppScaffold]): [header] across the top — Moonsettings' title
/// and search; none in the overview, whose own header has both — and the
/// sidebar, which folds to its icons, beside the page.
///
/// [category] is the embedder's state: the sidebar reports a click through
/// [onCategorySelected], and a search result moves it the same way. [route]
/// seeds the pages that have places of their own — the Audio tab, the Shell
/// and Window Manager categories, a module's page, a panel's tab.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.category,
    required this.onCategorySelected,
    this.route,
    this.header,
  });

  final String category;
  final ValueChanged<String> onCategorySelected;
  final SettingsRoute? route;
  final Widget? header;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  /// Whether the sidebar was last left folded, for the rest of the session —
  /// the overview's settings and a reopened one alike.
  static bool _collapsedLast = false;

  late final ValueNotifier<bool> _collapsed = ValueNotifier(_collapsedLast)
    ..addListener(() => _collapsedLast = _collapsed.value);

  @override
  void dispose() {
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MoonswingAppScaffold(
    header: widget.header,
    sidebar: SettingsSidebar(
      selectedCategory: widget.category,
      onCategorySelected: widget.onCategorySelected,
      collapsed: _collapsed,
    ),
    body: _buildCategoryContent(context, widget.category),
  );

  Widget _buildCategoryContent(BuildContext context, String category) {
    switch (category) {
      case 'network':
        return const NetworkSettingsPage();
      case 'bluetooth':
        return const BluetoothSettingsPage();
      case 'display':
        return const DisplaySettingsPage();
      case 'audio':
        return AudioSettingsPage(initialTab: widget.route?.audioTab);
      case 'keyboard':
        return const KeyboardSettingsPage();
      case 'power':
        return const PowerSettingsPage();
      case 'miracle':
        // Reachable on another compositor only when that was settled after
        // the pane was opened — an i3-compatible socket that never answered
        // `GET_KEYBINDS`. The sidebar greys the row out from then on.
        return ValueListenableBuilder<bool>(
          valueListenable: SettingsSession.notMiracleOf(context),
          builder: (context, notMiracle, child) =>
              notMiracle ? const _NotMiraclePane() : child!,
          child: MiracleSettingsPage(
            initialCategory: widget.route?.miracleCategory,
          ),
        );
      case 'default_apps':
        return const DefaultAppsSettingsPage();
      case 'accounts':
        return const AccountsSettingsPage();
      case 'my_computer':
        return const MyComputerSettingsPage();
      case 'shell':
        final route = widget.route;
        return ShellSettingsPage(
          initialCategory: route?.shellCategory,
          initialModule: route?.module,
          initialPanel: route?.panel,
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

// ---------------------------------------------------------------------------
// Sidebar
// ---------------------------------------------------------------------------

/// The category list down the left of [SettingsView]: [kSettingsPages] in the
/// shared app sidebar ([MoonswingSidebar]), Window Manager greyed out off
/// Miracle WM. Given [collapsed], it folds to its icons.
class SettingsSidebar extends StatelessWidget {
  const SettingsSidebar({
    super.key,
    required this.selectedCategory,
    required this.onCategorySelected,
    this.collapsed,
  });

  final String selectedCategory;
  final ValueChanged<String> onCategorySelected;
  final ValueNotifier<bool>? collapsed;

  @override
  Widget build(BuildContext context) {
    // Whether the compositor is Miracle can be settled after the settings
    // opened, so the sidebar listens for it.
    final notMiracle = SettingsSession.notMiracleOf(context);
    return ValueListenableBuilder<bool>(
      valueListenable: notMiracle,
      builder: (context, notMiracle, _) => MoonswingSidebar<String>(
        items: [
          for (final page in kSettingsPages)
            MoonswingSidebarItem(
              id: page.id,
              label: page.label,
              glyph: page.icon,
              disabledReason: page.id == 'miracle' && notMiracle
                  ? kWindowManagerUnavailable
                  : null,
            ),
        ],
        selected: selectedCategory,
        onSelected: onCategorySelected,
        collapsed: collapsed,
      ),
    );
  }
}

/// Why the Window Manager row is greyed out, shown when the pointer rests on it.
const String kWindowManagerUnavailable =
    '$kNotMiracleMessage These settings edit Miracle WM\'s own configuration, '
    'so they are only available in a Miracle WM session.';

/// What the Window Manager pane shows if the compositor is not (or is found
/// not to be, while the pane is open) Miracle WM.
class _NotMiraclePane extends StatelessWidget {
  const _NotMiraclePane();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(24),
    child: SettingsHint(kWindowManagerUnavailable),
  );
}
