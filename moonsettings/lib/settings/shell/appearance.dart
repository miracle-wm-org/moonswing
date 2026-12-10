import 'package:flutter/widgets.dart';

import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_catalog.dart';
import 'package:moonsettings/settings/settings_search.dart' show SettingsField;
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/panel_background.dart' show panelRoundedCorners;
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/font_catalog.dart';
import 'package:moonswing_core/theme/icon_pack.dart';
import 'package:moonswing_core/theme/overlay_effect.dart';
import 'package:moonswing_core/theme/panel_gradient.dart';
import 'package:moonswing_core/decor/material_textures.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/surface_material.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/theme_store.dart';

/// A few of the shell's own icons drawn in [pack], so a pack can be told apart
/// before it is picked rather than after.
///
/// The same glyphs in every row, chosen to span what a pack differs in: a
/// stroke (close), a closed shape (search), a filled state (folder), a
/// detailed outline (bell, settings) and arcs (volume, wifi).
class _IconPackPreview extends StatelessWidget {
  const _IconPackPreview({required this.pack});

  final IconPack pack;

  static const List<ShellGlyph> _glyphs = [
    ShellGlyph.close,
    ShellGlyph.search,
    ShellGlyph.folderFilled,
    ShellGlyph.bell,
    ShellGlyph.settings,
    ShellGlyph.volumeHigh,
    ShellGlyph.wifi,
  ];

  @override
  Widget build(BuildContext context) {
    final color = ThemeScope.of(context).popupForeground.withValues(alpha: 0.7);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final glyph in _glyphs)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ShellIcon(glyph, size: 11, color: color, pack: pack),
          ),
      ],
    );
  }
}

/// Theme picker + editor.
///
/// The palette no longer lives in `config.toml` — [ThemeStore] owns a file per
/// theme and `config.toml` only names the active one. So this section talks to
/// [ThemeStore], not [store]; the parameter stays because every category builder
/// takes one.
class AppearanceSection extends StatefulWidget {
  const AppearanceSection({super.key, required this.store, this.themes});

  final ConfigStore store;

  /// The theme store edited; [ThemeStore.instance] unless a test passes one.
  @visibleForTesting
  final ThemeStore? themes;

  @override
  State<AppearanceSection> createState() => _AppearanceSectionState();
}

class _AppearanceSectionState extends State<AppearanceSection> {
  late final ThemeStore _themes = widget.themes ?? ThemeStore.instance;
  bool _naming = false;

  /// Started once, here rather than in `build`: this section rebuilds on every
  /// ThemeStore notify, which includes every frame of a colour-picker drag.
  final Future<List<String>> _fonts = FontCatalog.instance.list();

  void _duplicate() => setState(() => _themes.duplicateActive());

  String _activeDisplayName() => _themes.themes
      .firstWhere(
        (t) => t.slug == _themes.activeName,
        orElse: () => _themes.themes.first,
      )
      .displayName;

  @override
  Widget build(BuildContext context) {
    // A sliver group rather than a Column: this section *is* the Appearance
    // page, and the page's scroller is a `CustomScrollView`. See
    // [SliverSettingsSection].
    return SliverMainAxisGroup(
      slivers: [
        SliverSettingsSection(
          label: 'Theme',
          info:
              'Themes are files in ${_themes.directory}. '
              'Drop one in to add it by hand.',
          // On the section's heading rather than under the swatch grid: the
          // grid is a Wrap that grows a row per handful of themes, so the one
          // control that adds another was drifting down the pane as it filled.
          trailing: SettingsAddButton(
            label: 'New theme…',
            onTap: () => setState(() => _naming = !_naming),
          ),
          children: [
            // Revealed above the grid, so the field stays put as the grid
            // grows under it.
            if (_naming) ...[
              _NewThemeRow(
                onCancel: () => setState(() => _naming = false),
                onSubmit: (name) {
                  final slug = _themes.create(name);
                  if (slug != null) setState(() => _naming = false);
                },
              ),
              const SizedBox(height: 12),
            ],
            // Rebuilt on every ThemeStore change: the cards preview the
            // palettes themselves, so a colour edit — including every frame of
            // a picker drag — has to repaint the active card's swatches, and a
            // switch made from anywhere has to move the tick.
            ListenableBuilder(
              listenable: _themes,
              builder: (context, _) {
                final active = _themes.activeName;
                return Padding(
                  // Breathing room the rows' own padding gives them inside the
                  // section card.
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final summary in _themes.themes)
                        _ThemeCard(
                          summary: summary,
                          selected: summary.slug == active,
                          onTap: () => _themes.select(summary.slug),
                          onDelete: summary.builtIn
                              ? null
                              : () => _themes.delete(summary.slug),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
        const SliverSettingsSectionGap(),
        // The editor's structure — which rows exist, their keys, the read-only
        // state, the seed values of the self-managing fields — depends only on
        // *which* theme is active, not on the palette's current values. So it
        // rebuilds on a switch, duplicate or create and never on the per-frame
        // notifies of a colour-picker drag.
        StoreSelector<(String, bool, String)>(
          listenable: _themes,
          selector: () => (
            _themes.activeName,
            _themes.activeIsBuiltIn,
            _activeDisplayName(),
          ),
          builder: (context, selection) {
            final (active, builtIn, displayName) = selection;
            // Read straight off the resolved theme rather than the file, so a
            // key the file omits shows the value actually in use.
            final current = _themes.theme.toMap();
            final margin = _themes.theme.panelMargin;
            final radii = _themes.theme.panelRadius;
            // One section per thing a key paints, so somebody after the bar's
            // corners or a menu's shadow reads one card rather than the whole
            // theme. The palette joins each section from the catalogue by its
            // [ThemeGroup], so no colour can be left out of every section.
            final rows = <ThemeGroup, List<Widget>>{
              ThemeGroup.general: [
                // A notice rather than a hint: this is not an explanation of a
                // setting but the reason none of them below will take, and the
                // way out of it is the button on the same strip.
                if (builtIn)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SettingsNotice(
                      icon: ShellGlyph.lock,
                      title: 'Read-only theme',
                      message:
                          'This theme ships with the shell — the next update '
                          'would overwrite your changes. Duplicate it to make '
                          'it yours.',
                      action: SettingsOptionButton(
                        label: 'Duplicate to edit',
                        selected: false,
                        onTap: _duplicate,
                      ),
                    ),
                  ),
                SettingsRow.field(
                  SettingsCatalog.themeName,
                  control: SettingsCommitField(
                    // Keyed on the theme so switching starts a fresh edit
                    // rather than carrying one across themes.
                    key: ValueKey('name-$active'),
                    width: 180,
                    initial: displayName,
                    accepts: (v) => v.trim().isNotEmpty,
                    onCommitted: _themes.rename,
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.font,
                  // Unlike the keyed fields below, the font control renders
                  // its current value on every build, so it follows the store
                  // itself — one row, cheap — or a pick would not show.
                  control: StoreSelector<String>(
                    listenable: _themes,
                    // The field, not `toMap()['font']`: this selector runs on
                    // *every* ThemeStore notify, and `toMap` builds a thirty-key
                    // map — twice per frame of a colour-picker drag, between
                    // this row and the bar's gradient one.
                    selector: () => _themes.theme.fontFamily,
                    builder: (context, font) => FutureBuilder<List<String>>(
                      future: _fonts,
                      builder: (context, snapshot) {
                        final fonts = snapshot.data;
                        final value = font;
                        if (fonts == null || fonts.isEmpty) {
                          // Still loading, or no fontconfig on this machine.
                          // The key stays editable by hand either way.
                          return SettingsCommitField(
                            // Keyed on the theme so switching starts a fresh
                            // edit rather than carrying one across themes.
                            key: ValueKey('font-$active'),
                            width: 180,
                            initial: value,
                            onCommitted: (v) => _themes.edit('font', v.trim()),
                          );
                        }
                        return SettingsFontField(
                          value: value,
                          // A theme naming a family this machine does not have
                          // still shows, and stays the selected row, rather
                          // than reading as somebody else's font.
                          fonts: fonts.contains(value)
                              ? fonts
                              : <String>[value, ...fonts],
                          locked: builtIn,
                          onLockedTap: _duplicate,
                          onChanged: (v) => _themes.edit('font', v),
                        );
                      },
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.iconPack,
                  // Follows the store, as the font row does, so a pick shows
                  // in the trigger at once; a one-field selector, so nothing
                  // else in the editor moves with it.
                  control: StoreSelector<IconPack>(
                    listenable: _themes,
                    selector: () => _themes.theme.iconPack,
                    builder: (context, pack) => SettingsDropdown<IconPack>(
                      key: ValueKey('icon_pack-$active'),
                      items: [
                        for (final option in IconPack.values)
                          SettingsDropdownItem<IconPack>(
                            value: option,
                            label: option.label,
                            description: option.description,
                            preview: _IconPackPreview(pack: option),
                          ),
                      ],
                      selected: pack,
                      // Straight to `edit`, like the effects below: it forks a
                      // built-in itself.
                      onSelected: (v) => _themes.edit('icon_pack', v.slug),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.fontSize,
                  info:
                      "The size of the shell's body text, and with it every "
                      'other size — labels, captions and headings keep their '
                      'proportions either side of it, in the panels and in '
                      'everything they open. Bar thickness is its own setting, '
                      'under Panels & Layout: a much larger font wants a '
                      'taller bar to sit in.',
                  control: SettingsNumberField(
                    key: ValueKey('font_size-$active'),
                    value: current['font_size'] as num? ?? ShellFontSizes.body,
                    isInt: false,
                    // Straight to `edit`, like the bar and popup numbers rather
                    // than like the gradient toggle: `edit` forks a built-in
                    // itself, and answering a typed digit with a duplicate
                    // would throw the digit away.
                    onChanged: (v) => _themes.edit(
                      'font_size',
                      v.toDouble().clamp(6.0, 32.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.themeWallpaper,
                  info:
                      '${SettingsCatalog.themeWallpaper.description} '
                      'While Theme default is selected under Background, '
                      'switching to this theme switches the desktop to this '
                      'picture. Empty means the theme has none, and the tile '
                      'is left blank.',
                  control: SettingsCommitField(
                    key: ValueKey('wallpaper-$active'),
                    width: 260,
                    initial: current['wallpaper'] as String? ?? '',
                    hint: 'None',
                    // `edit` forks a built-in itself, as for the font size.
                    onCommitted: (v) => _themes.edit('wallpaper', v.trim()),
                  ),
                ),
              ],
              ThemeGroup.bar: [
                const SettingsSubLabel('Shape'),
                SettingsRow.field(
                  SettingsCatalog.panelMargin,
                  alignTop: true,
                  info:
                      'Floats the bars off the screen edges, each side its '
                      'own. The sides are the bar\'s: on a side bar Right is '
                      'its top end and Left its bottom end, Top the side '
                      "towards the screen's left edge and Bottom the side "
                      'towards its right — so Right always moves the far end '
                      'of a bar. Two bars join only where both are flush in '
                      'that corner — unless Join panels is on, when the sides '
                      "are the screen's and each moves that edge of the frame "
                      'alone. The gap is real — windows will not tile into '
                      'it, and clicks that land there reach the desktop.',
                  control: SettingsSidesField(
                    fieldKey: 'panel_margin-$active',
                    top: margin.top,
                    right: margin.right,
                    bottom: margin.bottom,
                    left: margin.left,
                    onChanged: (side, v) => _themes.edit(
                      'panel_margin',
                      _themes.theme.panelMargin.withEdge(side, v).encode(),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelRadius,
                  alignTop: true,
                  info:
                      "How far each of the bar's corners is rounded, at the "
                      'corners chosen under Rounded corners. Corners are named '
                      'as the margins are, in the bar\'s own frame: on a side '
                      'bar Top right is the corner at its top end, on the side '
                      "towards the screen's left edge. With Join panels on "
                      "they are the screen's: one radius for each corner of "
                      'the frame.',
                  control: SettingsCornersField(
                    fieldKey: 'panel_radius-$active',
                    topLeft: radii.topLeft,
                    topRight: radii.topRight,
                    bottomRight: radii.bottomRight,
                    bottomLeft: radii.bottomLeft,
                    onChanged: (slug, v) => _themes.edit(
                      'panel_radius',
                      _themes.theme.panelRadius
                          .withCorner(PanelCorner.fromSlug(slug)!, v)
                          .encode(),
                    ),
                  ),
                ),
                // Follows the store itself, as the dropdowns do: whether the
                // corner toggles show at all is the value, and the section is
                // rebuilt only when the active theme changes.
                StoreSelector<PanelCornerChoice>(
                  key: ValueKey('panel_corners_choice-$active'),
                  listenable: _themes,
                  selector: () => _themes.theme.panelCorners,
                  builder: (context, corners) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsRow.field(
                        SettingsCatalog.panelCorners,
                        info:
                            'Automatic rounds the two corners facing the '
                            'middle of the screen, and a corner against the '
                            'screen edge only where the bar is off the '
                            "display's own corner — so a bar floating on every "
                            'side rounds all four, and one floating at one end '
                            'rounds that end. Chosen rounds the corners picked '
                            'below on every bar, named as the margins are — on '
                            'a side bar, Top right is at its top end. Where '
                            'two bars meet in a join, the inside corner stays '
                            'square either way.',
                        control: SettingsChoice<bool>(
                          options: const [true, false],
                          value: corners.isAuto,
                          labelOf: (auto) => auto ? 'Automatic' : 'Chosen',
                          onChanged: (auto) {
                            if (auto == corners.isAuto) return;
                            _themes.edit(
                              'panel_corners',
                              (auto
                                      ? PanelCornerChoice.auto
                                      // Starts from what automatic rounds on
                                      // a top bar now, so picking Chosen
                                      // moves nothing until a corner is
                                      // toggled.
                                      : PanelCornerChoice.only(
                                          panelRoundedCorners(
                                            theme: _themes.theme,
                                          ),
                                        ))
                                  .encode(),
                            );
                          },
                        ),
                      ),
                      if (corners.corners case final chosen?)
                        SettingsRow(
                          label: 'Rounded',
                          control: SettingsChipToggles<PanelCorner>(
                            key: ValueKey('panel_corners-$active'),
                            options: PanelCorner.values,
                            selected: chosen,
                            labelOf: (c) => c.label,
                            onChanged: (set) => _themes.edit(
                              'panel_corners',
                              PanelCornerChoice.only(set).encode(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelJoinRadius,
                  info:
                      'Where a top or bottom bar meets a side one, rounds the '
                      "inside of the corner between them in the bar's own "
                      'colour, so the two read as one frame round the screen. '
                      'Bars meet only in a corner where both are flush, with '
                      'no margin there, or everywhere with Join panels on; '
                      'zero leaves the corner square.',
                  control: SettingsNumberField(
                    key: ValueKey('panel_join_radius-$active'),
                    value: current['panel_join_radius'] as num? ?? 0,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'panel_join_radius',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelJoin,
                  info:
                      'Makes the bars one frame round the screen. Wherever a '
                      'top or bottom bar and a side bar both exist they meet '
                      'in the corner, whatever the margins: the margins are '
                      "then the screen's, each moving its edge of the frame — "
                      'a Bottom margin lifts the bottom bar, and the side '
                      "bars' ends come up with it. The top and bottom bars "
                      'run across the corners, the rim between two joined '
                      'bars is left out, and the corners they meet in stay '
                      'square. Two bars on one edge never join.',
                  // Follows the store, as the corner choice does: the
                  // section rebuilds only when the active theme changes.
                  control: StoreSelector<bool>(
                    key: ValueKey('panel_join-$active'),
                    listenable: _themes,
                    selector: () => _themes.theme.panelJoin,
                    builder: (context, on) => SettingsToggle(
                      value: on,
                      onChanged: (v) => _themes.edit('panel_join', v),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelSquareFlushCorners,
                  info:
                      'Leaves a corner square wherever it lies on a screen '
                      'edge the bar touches, whatever Rounded corners picks. '
                      'A bar touches an edge only where no margin separates '
                      'it from it: a bar flush against the top of the screen '
                      'squares its two top corners, and one whose end runs to '
                      "the screen's side squares both corners at that end.",
                  // Follows the store, as the corner choice does: the
                  // section rebuilds only when the active theme changes.
                  control: StoreSelector<bool>(
                    key: ValueKey('panel_square_flush_corners-$active'),
                    listenable: _themes,
                    selector: () => _themes.theme.panelSquareFlushCorners,
                    builder: (context, on) => SettingsToggle(
                      value: on,
                      onChanged: (v) => _themes.edit('panel_square_flush_corners', v),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelBorderWidth,
                  control: SettingsNumberField(
                    key: ValueKey('panel_border_width-$active'),
                    value: current['panel_border_width'] as num? ?? 0,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'panel_border_width',
                      v.toDouble().clamp(0.0, 16.0),
                    ),
                  ),
                ),
                const SettingsSubLabel('Sections'),
                SettingsRow.field(
                  SettingsCatalog.panelSections,
                  info:
                      'Draws each section of the bar — its left, centre and '
                      'right groups of modules — on an island of its own, '
                      'as long as what it holds plus the padding at either '
                      'end, and the bar’s depth across. A section with '
                      'nothing to show draws no island. The bar is still '
                      'drawn beneath them: give Panel background an alpha '
                      'of zero, and Panel gradient Flat, to show the islands '
                      'alone.',
                  // Follows the store, as Join panels does: the section
                  // rebuilds only when the active theme changes.
                  control: StoreSelector<bool>(
                    key: ValueKey('panel_sections-$active'),
                    listenable: _themes,
                    selector: () => _themes.theme.panelSections,
                    builder: (context, on) => SettingsToggle(
                      value: on,
                      onChanged: (v) => _themes.edit('panel_sections', v),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.panelSectionGradient,
                  info:
                      'Flat paints each island as the section background. '
                      'Accent fade runs from the accent across to that '
                      'colour, at its alpha. Four corners blends the four '
                      'Panel corner colours across each island.',
                  control: _themeDropdown<PanelGradient>(
                    key: ValueKey('panel_section_gradient-$active'),
                    items: [
                      for (final g in PanelGradient.values)
                        SettingsDropdownItem<PanelGradient>(
                          value: g,
                          label: g.label,
                          description: g.description,
                        ),
                    ],
                    read: (t) => t.panelSectionGradient,
                    onSelected: (v) =>
                        _themes.edit('panel_section_gradient', v.slug),
                  ),
                ),
                _numberRow(SettingsCatalog.panelSectionRadius,
                    'panel_section_radius', current, active, max: 64),
                _numberRow(SettingsCatalog.panelSectionPadding,
                    'panel_section_padding', current, active, max: 64),
                _numberRow(SettingsCatalog.panelSectionBorderWidth,
                    'panel_section_border_width', current, active, max: 16),
                const SettingsSubLabel('Surface'),
                SettingsRow.field(
                  SettingsCatalog.panelGradient,
                  info:
                      'Flat paints the bar as the panel background. Accent '
                      'fade runs from the accent across to that colour, every '
                      "stop at the panel background's alpha, so the bar has one "
                      'opacity. Four corners blends the four Panel corner '
                      'colours under Bar across the whole bar — two corners '
                      'alike along one edge make a straight fade, opposite '
                      'ones a diagonal.',
                  control: _themeDropdown<PanelGradient>(
                    key: ValueKey('panel_gradient-$active'),
                    items: [
                      for (final g in PanelGradient.values)
                        SettingsDropdownItem<PanelGradient>(
                          value: g,
                          label: g.label,
                          description: g.description,
                        ),
                    ],
                    read: (t) => t.panelGradient,
                    // Straight to `edit`, which forks a built-in itself, for
                    // the reason the popup animation row gives.
                    onSelected: (v) => _themes.edit('panel_gradient', v.slug),
                  ),
                ),
                // What the bar is made of. Every one of these, and the popups'
                // own, is off at its default, so a theme that names none of
                // them is drawn exactly as it always was.
                _materialRow(
                  SettingsCatalog.panelTexture,
                  'panel_texture',
                  (t) => t.panelTexture,
                  active,
                ),
                _materialRow(
                  SettingsCatalog.panelEndTexture,
                  'panel_end_texture',
                  (t) => t.panelEndTexture,
                  active,
                ),
                _numberRow(SettingsCatalog.panelEndLength, 'panel_end_length',
                    current, active, max: 256),
                _numberRow(
                    SettingsCatalog.panelBevel, 'panel_bevel', current, active,
                    max: 1),
                _pictureRow(
                    SettingsCatalog.panelImage, 'panel_image', current, active),
                const SettingsSubLabel('Foliage'),
                SettingsRow.field(
                  SettingsCatalog.panelFoliage,
                  control: _themeDropdown<FoliageStyle>(
                    key: ValueKey('panel_foliage-$active'),
                    items: [
                      for (final style in FoliageStyle.values)
                        SettingsDropdownItem<FoliageStyle>(
                          value: style,
                          label: style.label,
                          description: style.description,
                        ),
                    ],
                    read: (t) => t.panelFoliage,
                    onSelected: (v) => _themes.edit('panel_foliage', v.slug),
                  ),
                ),
                _numberRow(SettingsCatalog.foliageDensity, 'foliage_density',
                    current, active, max: 3),
                SettingsRow.field(
                  SettingsCatalog.panelOverhang,
                  info:
                      'The bar’s surface grows by this much to hold what '
                      'hangs off it, and the strip is handed back to the '
                      'windows underneath: a click on a leaf reaches the '
                      'window behind it, and windows still tile right up to '
                      'the bar.',
                  control: SettingsNumberField(
                    key: ValueKey('panel_overhang-$active'),
                    value: current['panel_overhang'] as num? ?? 0,
                    isInt: true,
                    onChanged: (v) => _themes.edit(
                        'panel_overhang', v.toInt().clamp(0, 160)),
                  ),
                ),
              ],
              ThemeGroup.popup: [
                const SettingsSubLabel('Shape'),
                SettingsRow.field(
                  SettingsCatalog.popupRadius,
                  control: SettingsNumberField(
                    key: ValueKey('popup_radius-$active'),
                    // The fallbacks are the ThemeConfig defaults, not 0: a
                    // theme file written before these keys existed has neither,
                    // and a field reading 0 while the shell paints 8 would be
                    // an edit the user never made.
                    value: current['popup_radius'] as num? ?? 8,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'popup_radius',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupGap,
                  control: SettingsNumberField(
                    key: ValueKey('popup_gap-$active'),
                    value: current['popup_gap'] as num? ?? 0,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'popup_gap',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupAttachRadius,
                  control: SettingsNumberField(
                    key: ValueKey('popup_attach_radius-$active'),
                    value: current['popup_attach_radius'] as num? ?? 0,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'popup_attach_radius',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupBorderWidth,
                  control: SettingsNumberField(
                    key: ValueKey('popup_border_width-$active'),
                    value: current['popup_border_width'] as num? ?? 1,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'popup_border_width',
                      v.toDouble().clamp(0.0, 16.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.dockedPanelPadding,
                  info:
                      'The notification panel and the clipboard history are '
                      'drawn in the popups\' colours, transparency and '
                      'material; this is the gap above and below them, '
                      'measured from the bars.',
                  control: SettingsNumberField(
                    key: ValueKey('docked_panel_padding-$active'),
                    value: current['docked_panel_padding'] as num? ?? 0,
                    isInt: true,
                    // The ceiling `ThemeConfig` clamps the key to.
                    onChanged: (v) => _themes.edit(
                      'docked_panel_padding',
                      v.toInt().clamp(0, 256),
                    ),
                  ),
                ),
                const SettingsSubLabel('Shadow'),
                SettingsRow.field(
                  SettingsCatalog.popupShadowBlur,
                  control: SettingsNumberField(
                    key: ValueKey('popup_shadow_blur-$active'),
                    value: current['popup_shadow_blur'] as num? ?? 16,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'popup_shadow_blur',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupShadowSpread,
                  control: SettingsNumberField(
                    key: ValueKey('popup_shadow_spread-$active'),
                    value: current['popup_shadow_spread'] as num? ?? 0,
                    isInt: false,
                    allowNegative: true,
                    onChanged: (v) => _themes.edit(
                      'popup_shadow_spread',
                      v.toDouble().clamp(-32.0, 32.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupShadowOffsetX,
                  control: SettingsNumberField(
                    key: ValueKey('popup_shadow_offset_x-$active'),
                    value: current['popup_shadow_offset_x'] as num? ?? 0,
                    isInt: false,
                    allowNegative: true,
                    onChanged: (v) => _themes.edit(
                      'popup_shadow_offset_x',
                      v.toDouble().clamp(-64.0, 64.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupShadowOffsetY,
                  control: SettingsNumberField(
                    key: ValueKey('popup_shadow_offset_y-$active'),
                    value: current['popup_shadow_offset_y'] as num? ?? 6,
                    isInt: false,
                    allowNegative: true,
                    onChanged: (v) => _themes.edit(
                      'popup_shadow_offset_y',
                      v.toDouble().clamp(-64.0, 64.0),
                    ),
                  ),
                ),
                const SettingsSubLabel('Animation'),
                SettingsRow.field(
                  SettingsCatalog.popupAnimation,
                  control: _themeDropdown<PopupEffect>(
                    key: ValueKey('popup_animation-$active'),
                    // `description`, not `detail`: a sentence in the tag slot is
                    // laid out unflexed beside the label, so it took the whole
                    // row, ellipsised the name to nothing and was clipped by a
                    // card sized to a trigger reading "Fade". A description
                    // wraps, and gives the card a width of its own.
                    items: [
                      for (final effect in PopupEffect.values)
                        SettingsDropdownItem<PopupEffect>(
                          value: effect,
                          label: effect.label,
                          description: effect.description,
                        ),
                    ],
                    // The resolved theme's, so a file written before this key
                    // existed shows the effect actually being played rather
                    // than an empty row.
                    read: (t) => t.popupEffect,
                    // Straight to `edit`, like the numbers above: it forks a
                    // built-in itself, and answering a pick with a duplicate
                    // would throw the pick away.
                    onSelected: (v) => _themes.edit('popup_animation', v.slug),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.popupAnimationDuration,
                  control: SettingsNumberField(
                    key: ValueKey('popup_animation_duration-$active'),
                    value: current['popup_animation_duration'] as num? ?? 140,
                    isInt: true,
                    // The same ceiling `ThemeConfig` clamps the key to: past a
                    // couple of seconds a menu is something the user waits out
                    // rather than opens.
                    onChanged: (v) => _themes.edit(
                      'popup_animation_duration',
                      v.toInt().clamp(0, 2000),
                    ),
                  ),
                ),
                const SettingsSubLabel('Surface'),
                _materialRow(
                  SettingsCatalog.popupTexture,
                  'popup_texture',
                  (t) => t.popupTexture,
                  active,
                ),
                _materialRow(
                  SettingsCatalog.popupBorderTexture,
                  'popup_border_texture',
                  (t) => t.popupBorderTexture,
                  active,
                ),
                _pictureRow(
                    SettingsCatalog.popupImage, 'popup_image', current, active),
                _numberRow(
                    SettingsCatalog.popupRoots, 'popup_roots', current, active,
                    max: 96),
              ],
              ThemeGroup.overlay: [
                const SettingsSubLabel('Shape'),
                SettingsRow.field(
                  SettingsCatalog.overlayRadius,
                  info:
                      'The settings panel, the todo board, the launcher, the '
                      'emoji picker and the screen-share picker. The power '
                      'menu, the window switcher, the cheat sheet and the '
                      'prompts are drawn as popups, and follow the popup '
                      'radius above.',
                  control: SettingsNumberField(
                    key: ValueKey('overlay_radius-$active'),
                    value: current['overlay_radius'] as num? ?? 12,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'overlay_radius',
                      v.toDouble().clamp(0.0, 64.0),
                    ),
                  ),
                ),
                const SettingsSubLabel('Animation'),
                SettingsRow.field(
                  SettingsCatalog.overlayAnimation,
                  info:
                      'How a full-screen overlay arrives — the settings panel, '
                      'the launcher, the emoji picker, the power menu and the '
                      'prompts — and, played backwards, how it leaves. The '
                      'effect and the curve multiply out: a rise on an elastic '
                      'and a flip on a linear are both sentences these two '
                      'rows can say.',
                  control: _themeDropdown<OverlayEffect>(
                    key: ValueKey('overlay_animation-$active'),
                    // `description` rather than `detail`, for the reason the
                    // popup row above spells out: a sentence in the tag slot is
                    // laid out unflexed beside the label and takes the whole row.
                    items: [
                      for (final effect in OverlayEffect.values)
                        SettingsDropdownItem<OverlayEffect>(
                          value: effect,
                          label: effect.label,
                          description: effect.description,
                        ),
                    ],
                    read: (t) => t.overlayEffect,
                    onSelected: (v) =>
                        _themes.edit('overlay_animation', v.slug),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.overlayAnimationCurve,
                  control: _themeDropdown<OverlayCurve>(
                    key: ValueKey('overlay_animation_curve-$active'),
                    items: [
                      for (final curve in OverlayCurve.values)
                        SettingsDropdownItem<OverlayCurve>(
                          value: curve,
                          label: curve.label,
                          description: curve.description,
                        ),
                    ],
                    read: (t) => t.overlayCurve,
                    onSelected: (v) =>
                        _themes.edit('overlay_animation_curve', v.slug),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.overlayAnimationDuration,
                  control: SettingsNumberField(
                    key: ValueKey('overlay_animation_duration-$active'),
                    value: current['overlay_animation_duration'] as num? ?? 160,
                    isInt: true,
                    // The ceiling ThemeConfig clamps the key to, and a wider one
                    // than a popup's: an overlay is a surface the user asked
                    // for, not one they are already reaching past.
                    onChanged: (v) => _themes.edit(
                      'overlay_animation_duration',
                      v.toInt().clamp(0, 4000),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.overlayAnimationExitRatio,
                  control: SettingsNumberField(
                    key: ValueKey('overlay_animation_exit_ratio-$active'),
                    value: current['overlay_animation_exit_ratio'] as num? ?? 1,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'overlay_animation_exit_ratio',
                      v.toDouble().clamp(0.0, 2.0),
                    ),
                  ),
                ),
              ],
              // What the theme draws on other programs' windows. Off at its
              // default, and Miracle WM's alone: its tree is the one thing
              // that says where a window is.
              ThemeGroup.windows: [
                SettingsRow.field(
                  SettingsCatalog.windowDecor,
                  info:
                      'Drawn on a click-through surface over each screen, at '
                      'the places Miracle WM says the windows are. On any '
                      'other compositor nothing is drawn. A window that '
                      'floats is watched a few times a second while it is on '
                      'screen, since the compositor does not report it '
                      'being dragged.',
                  control: _themeDropdown<WindowDecor>(
                    key: ValueKey('window_decor-$active'),
                    items: [
                      for (final decor in WindowDecor.values)
                        SettingsDropdownItem<WindowDecor>(
                          value: decor,
                          label: decor.label,
                          description: decor.description,
                        ),
                    ],
                    read: (t) => t.windowDecor,
                    onSelected: (v) => _themes.edit('window_decor', v.slug),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.windowDecorReach,
                  control: SettingsNumberField(
                    key: ValueKey('window_decor_reach-$active'),
                    // The ThemeConfig defaults, not 0 — see popup_radius.
                    value: current['window_decor_reach'] as num? ?? 56,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'window_decor_reach',
                      v.toDouble().clamp(0.0, 160.0),
                    ),
                  ),
                ),
                SettingsRow.field(
                  SettingsCatalog.windowDecorGrowth,
                  control: SettingsNumberField(
                    key: ValueKey('window_decor_growth-$active'),
                    value: current['window_decor_growth'] as num? ?? 45,
                    isInt: false,
                    onChanged: (v) => _themes.edit(
                      'window_decor_growth',
                      v.toDouble().clamp(1.0, 600.0),
                    ),
                  ),
                ),
              ],
            };
            return SliverMainAxisGroup(
              slivers: [
                for (final group in ThemeGroup.values) ...[
                  if (group != ThemeGroup.general)
                    const SliverSettingsSectionGap(),
                  SliverSettingsSection(
                    // The first section carries the theme's name, so every
                    // card under it reads as that theme's.
                    label: group == ThemeGroup.general
                        ? 'Edit $displayName'
                        : group.label,
                    children: [
                      ...?rows[group],
                      ..._colourRows(
                        group,
                        current,
                        active,
                        builtIn,
                        // A heading only where there are rows to set the
                        // colours apart from: Controls and Notifications are
                        // nothing but colours.
                        labelled: rows[group] != null,
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  /// The palette's rows for [group], under a "Colours" heading if [labelled].
  ///
  /// The labels live in [SettingsCatalog] rather than in a map here, so the
  /// search index and these rows are the same list read twice — see
  /// [ThemeColorSetting].
  List<Widget> _colourRows(
    ThemeGroup group,
    Map<String, dynamic> current,
    String active,
    bool builtIn, {
    required bool labelled,
  }) => [
    if (labelled) const SettingsSubLabel('Colours'),
    for (final colour in SettingsCatalog.themeColors)
      if (colour.group == group)
        SettingsRow.field(
          colour.field,
          // The one colour row with more to say than its catalogue line: why a
          // translucent overlay has no blur to go with it.
          info: colour.key == 'scrim'
              ? '${colour.field.description} There is no blur control: a shell '
                    'surface is transparent and the compositor owns what is '
                    'under it, so translucency comes from the alpha channel of '
                    'the colours.'
              : null,
          control: SettingsColorField(
            key: ValueKey('${colour.key}-$active'),
            initial: current[colour.key] as String? ?? '#000000',
            locked: builtIn,
            onLockedTap: _duplicate,
            onChanged: (v) => _themes.edit(colour.key, v),
          ),
        ),
  ];

  /// A dropdown over one theme key, showing what [read] finds on the resolved
  /// theme.
  ///
  /// It renders its value, so — like the font and gradient rows — it follows
  /// the store itself. The section's `current` is read only when the *active
  /// theme* changes, so a dropdown seeded from it showed its old value after a
  /// pick on a theme of the user's own until the page was left and reopened; a
  /// pick on a built-in looked fine only because forking it switches theme.
  Widget _themeDropdown<T>({
    required Key key,
    required List<SettingsDropdownItem<T>> items,
    required T Function(ThemeConfig theme) read,
    required ValueChanged<T> onSelected,
  }) =>
      StoreSelector<T>(
        key: key,
        listenable: _themes,
        selector: () => read(_themes.theme),
        builder: (context, value) => SettingsDropdown<T>(
          items: items,
          selected: value,
          onSelected: onSelected,
        ),
      );

  /// A row choosing one [SurfaceMaterial] for [key], read off the resolved
  /// theme by [read].
  Widget _materialRow(SettingsField field, String key,
          SurfaceMaterial Function(ThemeConfig theme) read, String active) =>
      SettingsRow.field(
        field,
        control: _themeDropdown<SurfaceMaterial>(
          key: ValueKey('$key-$active'),
          items: [
            for (final m in SurfaceMaterial.values)
              SettingsDropdownItem<SurfaceMaterial>(
                value: m,
                label: m.label,
                description: m.description,
              ),
          ],
          read: read,
          onSelected: (v) => _themes.edit(key, v.slug),
        ),
      );

  /// A row editing a non-negative number [key], clamped to [max] as
  /// `ThemeConfig` clamps it.
  Widget _numberRow(SettingsField field, String key,
          Map<String, dynamic> current, String active,
          {required double max}) =>
      SettingsRow.field(
        field,
        control: SettingsNumberField(
          key: ValueKey('$key-$active'),
          value: current[key] as num? ?? 0,
          isInt: false,
          onChanged: (v) => _themes.edit(key, v.toDouble().clamp(0.0, max)),
        ),
      );

  /// A row naming a picture file for [key], and saying so when it will not
  /// load — a failure is a visible state, with a retry.
  Widget _pictureRow(SettingsField field, String key,
          Map<String, dynamic> current, String active) =>
      SettingsRow.field(
        field,
        control: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsCommitField(
              key: ValueKey('$key-$active'),
              width: 260,
              initial: current[key] as String? ?? '',
              hint: 'None',
              onCommitted: (v) => _themes.edit(key, v.trim()),
            ),
            ListenableBuilder(
              listenable: MaterialTextures.instance,
              builder: (context, _) {
                final failure = MaterialTextures.instance
                    .failureFor(_themes.theme.toMap()[key] as String? ?? '');
                if (failure == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: SettingsHint(failure)),
                      const SizedBox(width: 8),
                      SettingsOptionButton(
                        label: 'Retry',
                        selected: false,
                        onTap: MaterialTextures.instance.retryFailed,
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      );
}

/// One theme in the picker: a strip of its own colours, its name, and a tick
/// when it is the active one. Drawn in the theme it represents, so the grid
/// previews rather than describes.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.summary,
    required this.selected,
    required this.onTap,
    this.onDelete,
  });

  final ThemeSummary summary;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final preview = summary.config;
    // The swatch strip, the name and the slug depend on the palette and on
    // `selected`, never on `hovered`, so they are built once here and captured.
    // See [SettingsRow] for why the builder is kept down to a decoration.
    final swatches = Container(
      height: 34,
      decoration: BoxDecoration(
        color: preview.workspaceBackground,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: preview.divider),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          for (final c in [
            preview.accent,
            preview.surfacePressed,
            preview.popupBackground,
            preview.foreground,
          ])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: preview.divider),
                ),
              ),
            ),
        ],
      ),
    );
    final name = Expanded(
      child: Text(
        summary.displayName,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: ShellFontSizes.body,
          fontFamily: theme.fontFamily,
          color: theme.popupForeground,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
    final slug = Text(
      summary.builtIn ? 'Built-in' : summary.slug,
      style: TextStyle(
        fontSize: ShellFontSizes.caption,
        fontFamily: theme.fontFamily,
        color: theme.muted,
      ),
    );
    // Not inside a [SettingsRow], so it carries its own — see that class for
    // the rule.
    return RepaintBoundary(
      child: HoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          width: 168,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover : theme.controlSurface,
            borderRadius: BorderRadius.circular(ShellRadii.card),
            border: Border.all(
              color: selected ? theme.accent : theme.divider,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The swatches sit on the preview's own background, or a
              // translucent theme would be judged against the wrong surface.
              swatches,
              const SizedBox(height: 8),
              Row(
                children: [
                  name,
                  // The slot is occupied whether or not either glyph is in it. A
                  // tick is 11px and a [SettingsIconButton] is 26 square, so
                  // swapping one for the other on hover marked the card needing
                  // *layout* — and a RepaintBoundary contains a repaint but never
                  // a relayout, so the mark walked past it and re-laid the whole
                  // Wrap under the pointer.
                  SizedBox.square(
                    dimension: ShellSizes.iconButtonDense,
                    child: Center(
                      child: selected
                          ? ShellIcon(
                              ShellGlyph.check,
                              size: ShellFontSizes.caption,
                              color: theme.accentText,
                            )
                          : (hovered && onDelete != null)
                          ? SettingsIconButton(
                              icon: ShellGlyph.trash,
                              size: ShellFontSizes.caption,
                              box: ShellSizes.iconButtonDense,
                              onTap: onDelete!,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
              slug,
            ],
          ),
        ),
      ),
    );
  }
}

/// Name entry for "New theme…". The name is slugified into a filename, so an
/// empty or punctuation-only name is refused rather than written.
class _NewThemeRow extends StatefulWidget {
  const _NewThemeRow({required this.onSubmit, required this.onCancel});

  final ValueChanged<String> onSubmit;
  final VoidCallback onCancel;

  @override
  State<_NewThemeRow> createState() => _NewThemeRowState();
}

class _NewThemeRowState extends State<_NewThemeRow> {
  String _name = '';

  bool get _valid =>
      _name.trim().replaceAll(RegExp(r'[^A-Za-z0-9]'), '').isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SettingsTextField(
          width: 200,
          initial: '',
          onChanged: (v) => setState(() => _name = v),
        ),
        const SizedBox(width: 8),
        SettingsOptionButton(
          label: 'Create',
          selected: _valid,
          onTap: () {
            if (_valid) widget.onSubmit(_name);
          },
        ),
        const SizedBox(width: 6),
        SettingsIconButton(
          icon: ShellGlyph.close,
          size: 12,
          onTap: widget.onCancel,
        ),
      ],
    );
  }
}
