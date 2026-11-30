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
import 'package:moonsettings/settings/network.dart';
import 'package:moonsettings/settings/power.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonsettings/settings/settings_session.dart';
import 'package:moonsettings/settings/shell.dart';
import 'package:moonswing_core/config.dart' show ThemeConfig;
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/miracle_session.dart' show kNotMiracleMessage;
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/tokens.dart';

export 'package:moonsettings/settings/settings_session.dart';

/// The sidebar category a settings surface opens on for [route]: the route's,
/// or Network — except the Window Manager pane on another compositor, which
/// lands where a route naming nothing would.
String initialSettingsCategory(SettingsRoute? route, {bool notMiracle = false}) {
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
  final ShellGlyph icon;
}

/// The sidebar's pages, in its order — the one list of them: the sidebar
/// draws it, [SettingsView] has a page for each, and Moonsettings' command
/// line takes its ids.
const List<SettingsPage> kSettingsPages = [
  SettingsPage('network', 'Network', ShellGlyph.wifi),
  SettingsPage('bluetooth', 'Bluetooth', ShellGlyph.bluetooth),
  SettingsPage('display', 'Display', ShellGlyph.display),
  SettingsPage('audio', 'Audio', ShellGlyph.volumeHigh),
  SettingsPage('keyboard', 'Keyboard', ShellGlyph.keyboard),
  SettingsPage('power', 'Power', ShellGlyph.gauge),
  SettingsPage('default_apps', 'Default Apps', ShellGlyph.externalLink),
  SettingsPage('accounts', 'Accounts', ShellGlyph.user),
  SettingsPage('shell', 'Shell', ShellGlyph.settings),
  SettingsPage('miracle', 'Window Manager', ShellGlyph.magic),
];

/// The sidebar and the page it has selected.
///
/// [category] is the embedder's state: the sidebar reports a click through
/// [onCategorySelected], and a search result moves it the same way. [route]
/// seeds the pages that have places of their own — the Audio tab, the Shell
/// and Window Manager categories, a module's page, a panel's tab.
class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.category,
    required this.onCategorySelected,
    this.route,
  });

  final String category;
  final ValueChanged<String> onCategorySelected;
  final SettingsRoute? route;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSidebar(
          selectedCategory: category,
          onCategorySelected: onCategorySelected,
        ),
        Container(width: 1, color: theme.divider),
        Expanded(child: _buildCategoryContent(context, category)),
      ],
    );
  }

  Widget _buildCategoryContent(BuildContext context, String category) {
    switch (category) {
      case 'network':
        return const NetworkSettingsPage();
      case 'bluetooth':
        return const BluetoothSettingsPage();
      case 'display':
        return const DisplaySettingsPage();
      case 'audio':
        return AudioSettingsPage(initialTab: route?.audioTab);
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
          child: MiracleSettingsPage(initialCategory: route?.miracleCategory),
        );
      case 'default_apps':
        return const DefaultAppsSettingsPage();
      case 'accounts':
        return const AccountsSettingsPage();
      case 'shell':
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

/// The category list down the left of [SettingsView].
class SettingsSidebar extends StatelessWidget {
  const SettingsSidebar({
    super.key,
    required this.selectedCategory,
    required this.onCategorySelected,
  });

  final String selectedCategory;
  final ValueChanged<String> onCategorySelected;

  @override
  Widget build(BuildContext context) {
    // Whether the compositor is Miracle can be settled after the settings
    // opened, so the sidebar listens for it.
    final notMiracle = SettingsSession.notMiracleOf(context);
    return ValueListenableBuilder<bool>(
      valueListenable: notMiracle,
      builder: (context, notMiracle, _) => _build(notMiracle: notMiracle),
    );
  }

  Widget _build({required bool notMiracle}) {
    return SizedBox(
      width: 180,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final page in kSettingsPages)
              _SidebarItem(
                icon: page.icon,
                label: page.label,
                selected: selectedCategory == page.id,
                onTap: () => onCategorySelected(page.id),
                disabledReason: page.id == 'miracle' && notMiracle
                    ? kWindowManagerUnavailable
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}

/// Why the Window Manager row is greyed out, shown when the pointer rests on it.
const String kWindowManagerUnavailable =
    '$kNotMiracleMessage These settings edit Miracle WM\'s own configuration, '
    'so they are only available in a Miracle WM session.';

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.disabledReason,
  });

  final ShellGlyph icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Non-null greys the row out, makes it inert and shows this as a tooltip.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final enabled = disabledReason == null;
    final foregroundAlpha = enabled ? 0.8 : 0.35;
    return SettingsTooltip(
      message: disabledReason,
      child: HoverRegion(
        onTap: onTap,
        enabled: enabled,
        builder: (context, hovered) => _buildRow(
          theme,
          hovered: enabled && hovered,
          foregroundAlpha: foregroundAlpha,
        ),
      ),
    );
  }

  Widget _buildRow(
    ThemeConfig theme, {
    required bool hovered,
    required double foregroundAlpha,
  }) {
    final Color bg;
    if (selected) {
      bg = theme.accent.withValues(alpha: 0.25);
    } else if (hovered) {
      bg = theme.surfaceHover;
    } else {
      bg = const Color(0x00000000);
    }
    final foreground = selected
        ? theme.accentText
        : theme.popupForeground.withValues(alpha: foregroundAlpha);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ShellRadii.control),
      ),
      child: Row(
        children: [
          ShellIcon(icon, size: ShellFontSizes.body, color: foreground),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(
              fontSize: ShellFontSizes.body,
              fontFamily: theme.fontFamily,
              color: foreground,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}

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
