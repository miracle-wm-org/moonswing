import 'package:flutter/widgets.dart';

import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_catalog.dart';
import 'package:moonswing_core/app_icon_theme/app_icon_theme_store.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';
import 'package:moonswing_core/app_info.dart' show IconFileImage;
import 'package:moonswing_core/icons/shell_glyph.dart';

/// The dropdown's value for "no `icon_theme`": the desktop's own choice. A
/// theme's id is a directory name and is never empty.
const String _kSystem = '';

/// The size a theme's sample icons are drawn at in the list — one line of a
/// dropdown row high.
const int _kPreviewIconSize = 18;

/// A few of [theme]'s own icons, so a theme can be told apart before it is
/// picked rather than after — what `_IconPackPreview` does for the icon
/// packs.
///
/// Drawn from the files the scan found, not looked up by name: a lookup
/// answers in the theme *in effect*, and asking GTK for one icon in another
/// theme builds that whole theme to answer.
class _IconThemePreview extends StatelessWidget {
  const _IconThemePreview({required this.theme});

  final InstalledIconTheme theme;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final path in theme.previews)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: IconFileImage(
            path: path,
            size: _kPreviewIconSize,
            // A sample that will not decode keeps its place and draws
            // nothing: the row is a picture of the theme, not a list of
            // what failed.
            fallback: () =>
                SizedBox.square(dimension: _kPreviewIconSize.toDouble()),
          ),
        ),
    ],
  );
}

/// The row that picks `icon_theme`: every icon theme installed on this
/// machine, and the desktop's own choice first.
///
/// Follows [AppIconThemeStore], which follows `config.toml` — so the trigger
/// shows a pick made in another process, and a pick here is live in the
/// running shell. The list is scanned when the row is first shown and again
/// from the button beside it, for a theme installed while the page was open.
class AppIconThemeRow extends StatefulWidget {
  const AppIconThemeRow({super.key, this.icons});

  /// The store picked through; [AppIconThemeStore.instance] unless a test
  /// passes one.
  @visibleForTesting
  final AppIconThemeStore? icons;

  @override
  State<AppIconThemeRow> createState() => _AppIconThemeRowState();
}

class _AppIconThemeRowState extends State<AppIconThemeRow> {
  late final AppIconThemeStore _icons =
      widget.icons ?? AppIconThemeStore.instance;

  @override
  void initState() {
    super.initState();
    _icons.ensureScanned();
  }

  List<SettingsDropdownItem<String>> _items() {
    final themes = _icons.themes ?? const <InstalledIconTheme>[];
    final selected = _icons.selected;
    final system = _icons.systemName;

    InstalledIconTheme? named(String? id) {
      for (final theme in themes) {
        if (theme.id == id) return theme;
      }
      return null;
    }

    final systemTheme = named(system);
    return [
      SettingsDropdownItem<String>(
        value: _kSystem,
        label: 'System default',
        // Which theme that is here, where GTK could say.
        detail: systemTheme?.name ?? system,
        preview: systemTheme == null
            ? null
            : _IconThemePreview(theme: systemTheme),
      ),
      for (final theme in themes)
        SettingsDropdownItem<String>(
          value: theme.id,
          label: theme.name,
          // The directory name is what `icon_theme` takes, so it is shown
          // (and searched) wherever the theme calls itself something else —
          // but not where the two differ only in case, which is the name
          // twice, at the cost of the room the first is read in.
          detail: theme.name.toLowerCase() == theme.id.toLowerCase()
              ? null
              : theme.id,
          preview: _IconThemePreview(theme: theme),
        ),
      // What the config names stays in the list, and stays the selected row,
      // when the scan did not offer it: a theme that is not installed, a
      // hidden one named by hand, or a scan that has not landed yet.
      if (selected != null && named(selected) == null)
        SettingsDropdownItem<String>(
          value: selected,
          label: selected,
          detail: _icons.selectedMissing ? 'not installed' : null,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => SettingsRow.field(
    SettingsCatalog.appIconTheme,
    info:
        '${SettingsCatalog.appIconTheme.description} Themes are read from '
        '~/.local/share/icons, ~/.icons and the system\'s icon folders: '
        'unpack one there and scan again to pick it.',
    // Rebuilt whole on a notify: the store notifies only when the pick, or
    // the list of installed themes, has moved.
    control: ListenableBuilder(
      listenable: _icons,
      builder: (context, _) {
        final selected = _icons.selected;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsDropdown<String>(
                  key: const ValueKey('icon_theme'),
                  items: _items(),
                  selected: selected ?? _kSystem,
                  // A width of its own: the rows carry pictures, which a
                  // card sized to its labels would leave no room for.
                  cardWidth: 380,
                  onSelected: (id) => _icons.select(id == _kSystem ? null : id),
                ),
                const SizedBox(width: 6),
                SettingsIconButton(
                  icon: ShellGlyph.refresh,
                  tooltip: 'Scan for installed icon themes',
                  onTap: _icons.refresh,
                ),
              ],
            ),
            // A failure is a visible state: the icons on screen are not the
            // ones this row names, and this is why.
            if (_icons.selectedMissing)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                // Bounded: the row lays its control out at the control's
                // own width, and a sentence has none.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: SettingsHint(
                    '$selected is not installed, so the system default is '
                    'drawn instead.',
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
