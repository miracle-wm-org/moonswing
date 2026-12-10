// Every field the settings search can find, in one table.
//
// Deliberately not a *description* of the settings UI written beside it — this is
// where the labels live. Each row here is built with `SettingsRow.field`, which
// reads its label from the entry, and each module row derives its config path
// from the entry's id, so a rename is one edit and the index cannot fall behind
// the pane. The catalogue is what the pages import; nothing here imports a page,
// which keeps the file widget-free and its invariants a plain unit test.
//
// What belongs here: a control the user can be *sent to*. What does not: a device
// in a list, a wallpaper tile, a theme swatch — those come and go with the
// machine, and the entry that finds them is the page-level one.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:moonswing_core/default_apps/default_app_model.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonsettings/settings/settings_route.dart';

/// What a theme key paints — the groups the Theme page's editor is split into.
///
/// In the order the page draws them. A key belongs to the surface a user would
/// go looking for it under, so `popup_background` is a popup's even though the
/// overlays' cards are filled with it too.
enum ThemeGroup {
  general('General'),
  bar('Bar'),
  popup('Popups'),
  overlay('Overlays'),
  windows('Windows'),
  controls('Controls'),
  notifications('Notifications');

  const ThemeGroup(this.label);

  /// The section heading the group is drawn under.
  final String label;
}

/// One themeable colour: the key it is written under, the group it is drawn
/// in, and its catalogue entry.
///
/// The Theme page renders its colour rows from this list, so the palette is
/// spelled once — it replaced a `Map<String, String>` of key to label that the
/// search index would otherwise have had to copy.
@immutable
class ThemeColorSetting {
  const ThemeColorSetting(this.key, this.group, this.field);

  /// The `ThemeConfig` key, e.g. `surface_hover`.
  final String key;

  /// The section of the editor the row is drawn in.
  final ThemeGroup group;

  final SettingsField field;
}

SettingsField _color(String key, String label, String description) =>
    shellField(
      'theme.$key',
      label,
      section: 'Theme',
      description: description,
      tags: const ['colour', 'color', 'palette', 'theme'],
    );

/// A hardware pane — one of the first six sidebar entries. These are lists of
/// whatever the machine happens to have rather than tables of named fields, so
/// the entry carries no id and the result jumps to the pane itself.
SettingsField _pane(
  String category,
  String paneLabel,
  String label, {
  required String description,
  List<String> tags = const <String>[],
}) => SettingsField(
  id: '',
  label: label,
  section: paneLabel,
  route: SettingsRoute(category: category),
  description: description,
  tags: tags,
);

/// A Shell category with no single row to land on — the collections.
SettingsField _shellPane(
  String section,
  String label, {
  required String description,
  List<String> tags = const <String>[],
}) => shellField(
  '',
  label,
  section: section,
  description: description,
  tags: tags,
);

/// A row of the Power pane.
SettingsField _power(
  String key,
  String label, {
  required String description,
  List<String> tags = const <String>[],
}) => SettingsField(
  id: 'power_profile.$key',
  label: label,
  section: 'Power',
  route: SettingsRoute.power,
  description: description,
  tags: tags,
);

/// A row of the Default Apps pane, built from the pane's own table so the label
/// is spelled once — see [DefaultAppCategory.label].
SettingsField _defaultApp(DefaultAppCategory category) => SettingsField(
  id: 'default_apps.${category.id}',
  label: category.label,
  section: 'Default Apps',
  route: SettingsRoute.defaultApps,
  description: category.description,
  tags: category.tags,
);

/// The index.
abstract final class SettingsCatalog {
  // -------------------------------------------------------------------------
  // Shell › Theme
  // -------------------------------------------------------------------------

  static final themePicker = _shellPane(
    'Theme',
    'Theme',
    description:
        'Pick one of the shipped palettes or one of your own, and duplicate a '
        'shipped one to edit it.',
    tags: const [
      'colour',
      'color',
      'palette',
      'dark',
      'light',
      'dracula',
      'glassy',
      'midnight',
      'carbon',
      'classic95',
      'classic',
      'retro',
      'windows',
      '95',
      'forest',
      'autumn',
      'fall',
      'skin',
      'style',
    ],
  );

  static final themeName = shellField(
    'theme.name',
    'Name',
    section: 'Theme',
    description:
        'What the active theme is called in the picker. Renaming a shipped '
        'theme saves a copy of it under the new name.',
    tags: const ['rename', 'title', 'label', 'theme'],
  );

  static final font = shellField(
    'theme.font',
    'Font',
    section: 'Theme',
    description: 'The font family every panel, popup and overlay is set in.',
    tags: const ['typeface', 'typography', 'family', 'text'],
  );

  static final iconPack = shellField(
    'theme.icon_pack',
    'Icon pack',
    section: 'Theme',
    description:
        'Which set draws the icons in the panels, menus and settings: an '
        'icon font, or Winter’s hand-drawn ones. An icon a pack does not '
        'have is drawn from Font Awesome.',
    tags: const [
      'icons',
      'winter',
      'christmas',
      'glyphs',
      'symbols',
      'font awesome',
      'material',
      'lucide',
      'remix',
    ],
  );

  static final fontSize = shellField(
    'theme.font_size',
    'Font size',
    section: 'Theme',
    description:
        "The size of the shell's body text; every other size keeps its "
        'proportion either side of it.',
    tags: const ['type', 'text', 'scale', 'bigger', 'smaller', 'zoom'],
  );

  static final themeWallpaper = shellField(
    'theme.wallpaper',
    'Theme wallpaper',
    section: 'Theme',
    description:
        'The desktop wallpaper this theme comes with — what the Theme default '
        'tile under Background shows: a path, absolute, under ~/, or beside '
        'the theme file.',
    tags: const ['background', 'desktop', 'picture', 'photo', 'image', 'default'],
  );

  static final panelGradient = shellField(
    'theme.panel_gradient',
    'Panel gradient',
    section: 'Theme',
    description:
        'The shape of the bar’s fill: flat, a fade from the accent across to '
        'the panel background, or a colour of its own in each corner.',
    tags: const [
      'bar',
      'taskbar',
      'fade',
      'flat',
      'gradient',
      'corner',
      'diagonal',
    ],
  );

  static final panelMargin = shellField(
    'theme.panel_margin',
    'Panel margin',
    section: 'Theme',
    description:
        'Floats the bars off the screen edges, every side its own, named as '
        'the bar sits — a side bar’s right is its top end. With joined bars, '
        'each side moves that edge of the frame. The gap is real — windows '
        'will not tile into it.',
    tags: const [
      'bar',
      'taskbar',
      'float',
      'gap',
      'inset',
      'spacing',
      'asymmetric',
      'edge',
    ],
  );

  static final panelRadius = shellField(
    'theme.panel_radius',
    'Panel corner radius',
    section: 'Theme',
    description:
        'How far each of the bar’s corners is rounded, every corner its own.',
    tags: const [
      'bar',
      'taskbar',
      'rounded',
      'corners',
      'top left',
      'top right',
      'bottom left',
      'bottom right',
    ],
  );

  static final panelCorners = shellField(
    'theme.panel_corners',
    'Panel rounded corners',
    section: 'Theme',
    description:
        'Which of the bar’s corners the radius rounds. Automatic rounds the '
        'corners facing the screen, and those against the edge only where the '
        'bar floats.',
    tags: const [
      'bar',
      'taskbar',
      'rounded',
      'corners',
      'top left',
      'top right',
      'bottom left',
      'bottom right',
    ],
  );

  static final panelJoinRadius = shellField(
    'theme.panel_join_radius',
    'Panel join radius',
    section: 'Theme',
    description:
        'Rounds the inside of the corner where two bars meet, so they read as '
        'one frame. Zero leaves it square.',
    tags: const ['bar', 'taskbar', 'rounded', 'corner', 'inner', 'fillet', 'join'],
  );

  static final panelJoin = shellField(
    'theme.panel_join',
    'Join panels',
    section: 'Theme',
    description:
        'Makes the bars one frame round the screen: where a top or bottom bar '
        'and a side bar both exist they meet in the corner whatever the '
        'margins, with no rim between them.',
    tags: const ['bar', 'taskbar', 'frame', 'join', 'connect', 'merge', 'seam'],
  );

  static final panelSquareFlushCorners = shellField(
    'theme.panel_square_flush_corners',
    'Square corners at the screen edge',
    section: 'Theme',
    description:
        'Leaves square every corner on a screen edge the bar touches, with no '
        'margin between them.',
    tags: const ['bar', 'taskbar', 'rounded', 'corners', 'flush', 'edge'],
  );

  static final panelBorderWidth = shellField(
    'theme.panel_border_width',
    'Panel border width',
    section: 'Theme',
    description: 'The rim drawn around the bar. Zero draws none.',
    tags: const ['bar', 'taskbar', 'outline', 'rim', 'stroke'],
  );

  static final panelSections = shellField(
    'theme.panel_sections',
    'Sections as islands',
    section: 'Theme',
    description:
        'Draws each section of the bar — its left, centre and right groups — '
        'on a background of its own, drawn tightly round what it holds.',
    tags: const [
      'bar',
      'taskbar',
      'islands',
      'pills',
      'capsules',
      'groups',
      'sections',
      'floating',
    ],
  );

  static final panelSectionGradient = shellField(
    'theme.panel_section_gradient',
    'Section gradient',
    section: 'Theme',
    description:
        'The shape of each section’s fill: flat, a fade from the accent, or the '
        'four panel corner colours blended across it.',
    tags: const ['bar', 'islands', 'sections', 'fade', 'gradient', 'corner'],
  );

  static final panelSectionRadius = shellField(
    'theme.panel_section_radius',
    'Section corner radius',
    section: 'Theme',
    description:
        'How far each section’s background is rounded. Past half its depth it '
        'is a capsule.',
    tags: const ['bar', 'islands', 'sections', 'rounded', 'corners', 'pill'],
  );

  static final panelSectionPadding = shellField(
    'theme.panel_section_padding',
    'Section padding',
    section: 'Theme',
    description:
        'How far each section’s background reaches past its first and last '
        'module along the bar.',
    tags: const ['bar', 'islands', 'sections', 'spacing', 'room', 'ends'],
  );

  static final panelSectionBorderWidth = shellField(
    'theme.panel_section_border_width',
    'Section border width',
    section: 'Theme',
    description: 'The rim drawn around each section. Zero draws none.',
    tags: const ['bar', 'islands', 'sections', 'outline', 'rim', 'stroke'],
  );

  static final popupRadius = shellField(
    'theme.popup_radius',
    'Popup corner radius',
    section: 'Theme',
    description: 'How far a menu, flyout or on-screen indicator is rounded.',
    tags: const ['menu', 'card', 'rounded', 'corners'],
  );

  static final popupGap = shellField(
    'theme.popup_gap',
    'Popup gap from bar',
    section: 'Theme',
    description:
        'How far a menu sits off the bar it opens from. Zero attaches it flush.',
    tags: const ['menu', 'card', 'attach', 'spacing', 'offset'],
  );

  static final popupAttachRadius = shellField(
    'theme.popup_attach_radius',
    'Popup join flare',
    section: 'Theme',
    description:
        'Sweeps an attached menu’s two joining corners outward into the '
        'bar. Unread at any gap above zero.',
    tags: const ['menu', 'card', 'attach', 'fillet', 'curve'],
  );

  static final popupBorderWidth = shellField(
    'theme.popup_border_width',
    'Popup border width',
    section: 'Theme',
    description: 'The rim around a menu card. Zero draws none.',
    tags: const ['menu', 'card', 'outline', 'rim', 'stroke'],
  );

  static final popupShadowBlur = shellField(
    'theme.popup_shadow_blur',
    'Popup shadow blur',
    section: 'Theme',
    description: 'How soft the shadow under a menu card is.',
    tags: const ['menu', 'card', 'drop shadow', 'elevation', 'depth'],
  );

  static final popupShadowSpread = shellField(
    'theme.popup_shadow_spread',
    'Popup shadow spread',
    section: 'Theme',
    description:
        'How far the shadow under a menu card reaches before blurring.',
    tags: const ['menu', 'card', 'drop shadow', 'elevation', 'depth'],
  );

  static final popupShadowOffsetX = shellField(
    'theme.popup_shadow_offset_x',
    'Popup shadow offset X',
    section: 'Theme',
    description: 'How far sideways a menu card’s shadow is cast.',
    tags: const ['menu', 'card', 'drop shadow', 'horizontal'],
  );

  static final popupShadowOffsetY = shellField(
    'theme.popup_shadow_offset_y',
    'Popup shadow offset Y',
    section: 'Theme',
    description: 'How far down a menu card’s shadow is cast.',
    tags: const ['menu', 'card', 'drop shadow', 'vertical'],
  );

  static final popupAnimation = shellField(
    'theme.popup_animation',
    'Popup animation',
    section: 'Theme',
    description:
        'How a menu card arrives — and, played backwards, how it leaves.',
    tags: const ['menu', 'motion', 'transition', 'slide', 'fade', 'grow'],
  );

  static final popupAnimationDuration = shellField(
    'theme.popup_animation_duration',
    'Popup animation duration',
    section: 'Theme',
    description:
        'How long that animation runs, in milliseconds. The exit is shorter.',
    tags: const ['menu', 'motion', 'transition', 'speed', 'timing', 'ms'],
  );

  static final overlayRadius = shellField(
    'theme.overlay_radius',
    'Overlay corner radius',
    section: 'Theme',
    description:
        'How far the card of a full-screen overlay — the launcher, the emoji '
        'picker — is rounded.',
    tags: const [
      'launcher', 'emoji', 'card', 'rounded', 'corners',
    ],
  );

  static final overlayAnimation = shellField(
    'theme.overlay_animation',
    'Overlay animation',
    section: 'Theme',
    description:
        'How a full-screen overlay arrives — and, played backwards, how it '
        'leaves.',
    tags: const [
      'settings', 'launcher', 'motion', 'transition', 'fade', 'scale', 'rise',
      'flip', 'zoom',
    ],
  );

  static final overlayAnimationCurve = shellField(
    'theme.overlay_animation_curve',
    'Overlay animation curve',
    section: 'Theme',
    description:
        'The easing that animation is paced on, from linear to elastic.',
    tags: const [
      'settings', 'launcher', 'motion', 'easing', 'curve', 'bounce',
      'overshoot', 'elastic',
    ],
  );

  static final overlayAnimationDuration = shellField(
    'theme.overlay_animation_duration',
    'Overlay animation duration',
    section: 'Theme',
    description: 'How long that animation runs, in milliseconds.',
    tags: const [
      'settings', 'launcher', 'motion', 'speed', 'timing', 'ms',
    ],
  );

  static final overlayAnimationExitRatio = shellField(
    'theme.overlay_animation_exit_ratio',
    'Overlay exit ratio',
    section: 'Theme',
    description:
        'What fraction of the entrance the exit takes. Below 1 leaves faster '
        'than it arrived.',
    tags: const [
      'settings', 'launcher', 'motion', 'timing', 'exit', 'close', 'dismiss',
    ],
  );

  // Materials, pictures and foliage — what the bar and its menus are made of.

  static final panelTexture = shellField(
    'theme.panel_texture',
    'Panel material',
    section: 'Theme',
    description:
        'What the bar is made of — wood, stone, bark, moss, fallen leaves or '
        'a green canopy — painted over its colour.',
    tags: const [
      'bar',
      'texture',
      'wood',
      'stone',
      'bark',
      'moss',
      'leaves',
      'canopy',
      'material',
    ],
  );

  static final panelEndTexture = shellField(
    'theme.panel_end_texture',
    'Panel end caps',
    section: 'Theme',
    description: 'A second material capping each end of the bar.',
    tags: const ['bar', 'texture', 'ends', 'caps', 'stone', 'material'],
  );

  static final panelEndLength = shellField(
    'theme.panel_end_length',
    'Panel end cap length',
    section: 'Theme',
    description: 'How far along the bar each end cap reaches. Zero draws none.',
    tags: const ['bar', 'texture', 'ends', 'caps'],
  );

  static final panelBevel = shellField(
    'theme.panel_bevel',
    'Panel bevel',
    section: 'Theme',
    description:
        'How deeply the bar’s edges are carved, from 0 (flat) to 1.',
    tags: const ['bar', 'depth', 'carve', 'emboss', '3d', 'edge'],
  );

  static final panelImage = shellField(
    'theme.panel_image',
    'Panel picture',
    section: 'Theme',
    description:
        'A picture tiled over the bar in place of its material: a path, '
        'absolute, under ~/, or beside the theme file.',
    tags: const ['bar', 'image', 'picture', 'photo', 'texture', 'file'],
  );

  static final panelFoliage = shellField(
    'theme.panel_foliage',
    'Foliage',
    section: 'Theme',
    description:
        'What grows off the bar: ivy, hanging moss, a whole wildwood, or the '
        'harvest — turning leaves, and pumpkins. Or what lies on it: snow, '
        'which falls off where the pointer disturbs it.',
    tags: const [
      'bar',
      'snow',
      'icicles',
      'winter',
      'leaves',
      'plants',
      'vines',
      'ivy',
      'moss',
      'nature',
      'autumn',
      'fall',
      'pumpkin',
    ],
  );

  static final foliageDensity = shellField(
    'theme.foliage_density',
    'Foliage density',
    section: 'Theme',
    description:
        'How much grows, as a multiple of the style’s own amount; for snow, '
        'how deep it lies.',
    tags: const ['bar', 'leaves', 'plants', 'snow', 'amount'],
  );

  static final panelOverhang = shellField(
    'theme.panel_overhang',
    'Foliage overhang',
    section: 'Theme',
    description:
        'How far the foliage may hang past the bar, over the windows below — '
        'for snow, the room it falls through. Clicks on it reach the window '
        'underneath.',
    tags: const ['bar', 'leaves', 'snow', 'hang', 'overhang', 'reach'],
  );

  static final popupTexture = shellField(
    'theme.popup_texture',
    'Popup material',
    section: 'Theme',
    description: 'What a menu card is made of, faintly, under its content.',
    tags: const ['menu', 'card', 'texture', 'wood', 'material'],
  );

  static final popupBorderTexture = shellField(
    'theme.popup_border_texture',
    'Popup rim material',
    section: 'Theme',
    description:
        'What a menu card’s rim is made of. Bark around a dark card is a '
        'trunk.',
    tags: const ['menu', 'card', 'rim', 'border', 'bark', 'texture', 'trunk'],
  );

  static final popupImage = shellField(
    'theme.popup_image',
    'Popup picture',
    section: 'Theme',
    description: 'A picture tiled over a menu card in place of its material.',
    tags: const ['menu', 'card', 'image', 'picture', 'texture', 'file'],
  );

  static final dockedPanelPadding = shellField(
    'theme.docked_panel_padding',
    'Docked panel padding',
    section: 'Theme',
    description:
        'How far the notification panel and the clipboard history stand off '
        'the top and bottom of the screen, in pixels.',
    tags: const [
      'notifications', 'clipboard', 'panel', 'gap', 'margin', 'spacing',
    ],
  );

  static final popupRoots = shellField(
    'theme.popup_roots',
    'Popup roots',
    section: 'Theme',
    description:
        'How far roots spread along the bar from an attached menu, in its rim '
        'material. Zero grows none.',
    tags: const ['menu', 'roots', 'trunk', 'tree', 'attach'],
  );

  static final windowDecor = shellField(
    'theme.window_decor',
    'Window decoration',
    section: 'Theme',
    description:
        'What the theme draws on other programs’ windows. Ice grows in from '
        'a window’s frame while it sits still and shatters when it moves. '
        'Miracle WM only.',
    tags: const [
      'windows', 'ice', 'frost', 'winter', 'overlay', 'decoration', 'miracle',
    ],
  );

  static final windowDecorReach = shellField(
    'theme.window_decor_reach',
    'Window decoration reach',
    section: 'Theme',
    description:
        'How far in from a window’s corners the decoration grows, in pixels. '
        'Zero draws none.',
    tags: const ['windows', 'ice', 'frost', 'size', 'reach'],
  );

  static final windowDecorGrowth = shellField(
    'theme.window_decor_growth',
    'Window decoration growth',
    section: 'Theme',
    description:
        'How many seconds a window sits still before its decoration is fully '
        'grown.',
    tags: const ['windows', 'ice', 'frost', 'time', 'seconds', 'speed'],
  );

  /// The palette. The Theme page draws each [ThemeGroup]'s colours in this
  /// order, after the rest of that group's rows.
  static final List<ThemeColorSetting> themeColors = [
    ThemeColorSetting(
      'accent',
      ThemeGroup.general,
      _color('accent', 'Accent', 'The highlight colour used throughout.'),
    ),
    ThemeColorSetting(
      'muted',
      ThemeGroup.general,
      _color(
        'muted',
        'Muted text',
        'Hints, placeholders and secondary labels.',
      ),
    ),
    ThemeColorSetting(
      'divider',
      ThemeGroup.general,
      _color('divider', 'Divider', 'Hairlines between sections and rows.'),
    ),
    ThemeColorSetting(
      'panel_background',
      ThemeGroup.bar,
      _color(
        'panel_background',
        'Panel background',
        'The bar’s own fill. Its alpha is what makes the bar see-through.',
      ),
    ),
    for (final (key, label, where) in const [
      ('panel_gradient_top_left', 'Panel top-left', 'top-left'),
      ('panel_gradient_top_right', 'Panel top-right', 'top-right'),
      ('panel_gradient_bottom_right', 'Panel bottom-right', 'bottom-right'),
      ('panel_gradient_bottom_left', 'Panel bottom-left', 'bottom-left'),
    ])
      ThemeColorSetting(
        key,
        ThemeGroup.bar,
        _color(
          key,
          label,
          'The bar’s $where corner, as it sits on the screen, when Panel '
              'gradient is Four corners. The four are blended across the '
              'bar, each at its own alpha.',
        ),
      ),
    ThemeColorSetting(
      'panel_border',
      ThemeGroup.bar,
      _color('panel_border', 'Panel border', 'The rim drawn around the bar.'),
    ),
    ThemeColorSetting(
      'panel_section_background',
      ThemeGroup.bar,
      _color(
        'panel_section_background',
        'Section background',
        'Each section’s own fill when Sections as islands is on. Give the '
            'panel background an alpha of zero to show the islands alone.',
      ),
    ),
    ThemeColorSetting(
      'panel_section_border',
      ThemeGroup.bar,
      _color(
        'panel_section_border',
        'Section border',
        'The rim drawn around each section when Sections as islands is on.',
      ),
    ),
    ThemeColorSetting(
      'foreground',
      ThemeGroup.bar,
      _color('foreground', 'Foreground', 'Text and icons on the bar.'),
    ),
    ThemeColorSetting(
      'workspace_background',
      ThemeGroup.bar,
      _color(
        'workspace_background',
        'Workspace background',
        'The pod the workspace dots sit in.',
      ),
    ),
    ThemeColorSetting(
      'panel_texture_color',
      ThemeGroup.bar,
      _color(
        'panel_texture_color',
        'Panel material tint',
        'The colour the bar’s material is drawn in. Its alpha is how strongly '
            'it shows over the bar’s own fill.',
      ),
    ),
    ThemeColorSetting(
      'panel_end_color',
      ThemeGroup.bar,
      _color(
        'panel_end_color',
        'Panel end cap tint',
        'The colour the end caps’ material is drawn in.',
      ),
    ),
    ThemeColorSetting(
      'foliage_color',
      ThemeGroup.bar,
      _color(
        'foliage_color',
        'Foliage',
        'The canopy’s colour. Every leaf is jittered off it; in a harvest, '
            'what is still green; for snow, the snow.',
      ),
    ),
    ThemeColorSetting(
      'foliage_bloom',
      ThemeGroup.bar,
      _color(
        'foliage_bloom',
        'Foliage blooms',
        'Berries and flowers among the leaves; in a harvest, the colour '
            'the leaves turn and the pumpkins are; for snow, its shadow and '
            'the icicles.',
      ),
    ),
    ThemeColorSetting(
      'popup_background',
      ThemeGroup.popup,
      _color(
        'popup_background',
        'Popup background',
        'The fill of a menu, flyout or overlay panel.',
      ),
    ),
    ThemeColorSetting(
      'popup_foreground',
      ThemeGroup.popup,
      _color(
        'popup_foreground',
        'Popup foreground',
        'Text and icons inside a menu or overlay.',
      ),
    ),
    ThemeColorSetting(
      'popup_border',
      ThemeGroup.popup,
      _color(
        'popup_border',
        'Popup border',
        'The rim drawn around a menu card.',
      ),
    ),
    ThemeColorSetting(
      'popup_shadow_color',
      ThemeGroup.popup,
      _color(
        'popup_shadow_color',
        'Popup shadow',
        'The shadow under a menu card. Fully transparent turns it off.',
      ),
    ),
    ThemeColorSetting(
      'popup_texture_color',
      ThemeGroup.popup,
      _color(
        'popup_texture_color',
        'Popup material tint',
        'The colour a menu card’s material is drawn in; alpha is its strength.',
      ),
    ),
    ThemeColorSetting(
      'popup_border_texture_color',
      ThemeGroup.popup,
      _color(
        'popup_border_texture_color',
        'Popup rim material tint',
        'The colour a menu card’s rim material is drawn in.',
      ),
    ),
    ThemeColorSetting(
      'scrim',
      ThemeGroup.overlay,
      _color(
        'scrim',
        'Overlay scrim',
        'The wash over the desktop behind a full-screen overlay.',
      ),
    ),
    ThemeColorSetting(
      'window_decor_color',
      ThemeGroup.windows,
      _color(
        'window_decor_color',
        'Window decoration',
        'The colour of what is drawn on the windows. Its alpha is how solid '
            'the ice is.',
      ),
    ),
    ThemeColorSetting(
      'control_surface',
      ThemeGroup.controls,
      _color(
        'control_surface',
        'Control surface',
        'The fill of a field, button or dropdown.',
      ),
    ),
    ThemeColorSetting(
      'surface_hover',
      ThemeGroup.controls,
      _color(
        'surface_hover',
        'Surface (hover)',
        'The wash behind a control the pointer is over.',
      ),
    ),
    ThemeColorSetting(
      'surface_pressed',
      ThemeGroup.controls,
      _color(
        'surface_pressed',
        'Surface (pressed)',
        'The wash behind a control being pressed.',
      ),
    ),
    ThemeColorSetting(
      'slider_track',
      ThemeGroup.controls,
      _color(
        'slider_track',
        'Slider track',
        'The unfilled part of a volume or brightness slider.',
      ),
    ),
    ThemeColorSetting(
      'notification_badge',
      ThemeGroup.notifications,
      _color(
        'notification_badge',
        'Notification badge',
        'The colour an unread notification is announced in — the floating '
            'card, the bell’s count and the dot on an unread message.',
      ),
    ),
    ThemeColorSetting(
      'notification_badge_foreground',
      ThemeGroup.notifications,
      _color(
        'notification_badge_foreground',
        'Notification badge text',
        'Text and glyphs drawn on the notification badge colour.',
      ),
    ),
  ];

  // -------------------------------------------------------------------------
  // Shell › Modules
  //
  // The id *is* the config path — `modules.dart` splits it rather than being
  // handed one, so a key and the row that edits it cannot disagree.
  // -------------------------------------------------------------------------

  static final workspacesShowAppIcons = _module(
    'modules.workspaces.show_app_icons',
    'Show app icons',
    'Draws the icons of what is open on each workspace.',
    const ['workspace', 'icons', 'taskbar'],
  );
  static final workspacesSelectedAppsOnly = _module(
    'modules.workspaces.selected_apps_only',
    'Only the selected workspace\'s apps',
    'Shows app icons on the selected workspace alone; the others fold theirs '
        'away, and switching slides one set out as the next slides in.',
    const ['workspace', 'icons', 'focused', 'current', 'active', 'hide'],
  );
  static final workspacesShowLabels = _module(
    'modules.workspaces.show_labels',
    'Show workspace numbers',
    'Draws each workspace\'s number or name in its dot. Off, an empty '
        'workspace is a bare dot.',
    const ['workspace', 'number', 'name', 'label', 'dot', 'hide'],
  );
  static final workspacesIconSize = _module(
    'modules.workspaces.icon_size',
    'Icon size',
    'How large the per-workspace app icons are drawn.',
    const ['workspace', 'icons'],
  );
  static final workspacesMaxIcons = _module(
    'modules.workspaces.max_icons',
    'Max icons per workspace',
    'How many app icons one workspace will show before it stops.',
    const ['workspace', 'icons', 'limit'],
  );
  static final workspacesFlashUrgent = _module(
    'modules.workspaces.flash_urgent',
    'Flash urgent workspaces',
    'Breathes the accent colour in a workspace dot while something on it '
        'is demanding attention.',
    const ['workspace', 'urgent', 'attention', 'alert', 'blink', 'pulse'],
  );
  static final workspacesUrgentFlashSeconds = _module(
    'modules.workspaces.urgent_flash_seconds',
    'Urgent flash period (seconds)',
    'How long one breath of the urgency flash takes.',
    const ['workspace', 'urgent', 'speed', 'blink'],
  );
  static final workspacesShowPolicyToggle = _module(
    'modules.workspaces.show_policy_toggle',
    'Tiling/floating toggle',
    "Puts the rows that switch a workspace between tiling and floating the "
        "windows opened on it next in that workspace's right-click "
        'menu.',
    const [
      'workspace',
      'tile',
      'tiling',
      'float',
      'floating',
      'policy',
      'placement',
      'layout',
      'menu',
      'right-click',
    ],
  );

  static final weatherLocation = _module(
    'modules.weather.location',
    'Location',
    'Which place the weather is reported for. Left automatic, it is looked up '
        'from your IP address.',
    const ['weather', 'city', 'place', 'latitude', 'longitude', 'where'],
  );
  static final weatherUnit = _module(
    'modules.weather.unit',
    'Unit',
    'Whether temperatures are reported in Fahrenheit or Celsius.',
    const ['weather', 'temperature', 'celsius', 'fahrenheit', 'metric'],
  );
  static final weatherRefreshMinutes = _module(
    'modules.weather.refresh_minutes',
    'Refresh (minutes)',
    'How often a new forecast is fetched.',
    const ['weather', 'interval', 'update', 'poll'],
  );

  static final batteryPollSeconds = _module(
    'modules.battery.poll_seconds',
    'Poll (seconds)',
    'How often the battery level is re-read.',
    const ['battery', 'power', 'interval', 'charge'],
  );

  static final clockShowWeekday = _module(
    'modules.clock.show_weekday',
    'Show weekday',
    'Puts the day\'s name, such as Mon, in the bar.',
    const ['clock', 'day', 'weekday', 'monday', 'calendar'],
  );
  static final clockShowDate = _module(
    'modules.clock.show_date',
    'Show date',
    'Puts the month and the day of the month, such as Nov 2, in the bar.',
    const ['clock', 'time', 'date', 'calendar', 'day', 'month'],
  );
  static final clockShowYear = _module(
    'modules.clock.show_year',
    'Show year',
    'Puts the year in the bar.',
    const ['clock', 'date', 'year', 'calendar'],
  );
  static final clockShowWeekNumber = _module(
    'modules.clock.show_week_number',
    'Show week number',
    'Puts the ISO week of the year, such as W45, in the bar.',
    const ['clock', 'week', 'number', 'iso', 'calendar'],
  );
  static final clockShowTime = _module(
    'modules.clock.show_time',
    'Show time',
    'Puts the hour and minute in the bar. With every part off, the bar shows '
        'a clock icon, so its popup can still be opened.',
    const ['clock', 'time', 'hour', 'minute'],
  );
  static final clockShowSeconds = _module(
    'modules.clock.show_seconds',
    'Show seconds',
    'Adds the seconds to the time.',
    const ['clock', 'time', 'seconds'],
  );
  static final clockHourFormat = _module(
    'modules.clock.hour_format',
    'Hour format',
    'Whether the time reads 14:05 or 2:05 PM.',
    const ['clock', 'time', '12 hour', '24 hour', 'am', 'pm', 'military'],
  );
  static final clockTimerSound = _module(
    'modules.clock.timer_sound',
    'Timer sound',
    'What rings when a countdown reaches zero.',
    // Tagged for "timer" and "alarm" as well as "clock", because a user
    // looking for this types what ran out rather than what module owns it.
    const [
      'timer',
      'alarm',
      'countdown',
      'sound',
      'ding',
      'clock',
      'silent',
    ],
  );
  static final clockTimerVolume = _module(
    'modules.clock.timer_volume',
    'Timer volume',
    'How loud the timer alarm is, from 0 to 1.',
    const ['timer', 'alarm', 'volume', 'sound', 'loud', 'quiet'],
  );

  static final mediaPlayerMaxTextWidth = _module(
    'modules.media_player.max_text_width',
    'Max text width',
    'How wide the track title may get in the bar before it scrolls.',
    const ['media', 'music', 'mpris', 'marquee', 'title'],
  );

  static final systemTrayIconSize = _module(
    'modules.system_tray.icon_size',
    'Icon size',
    'How large each tray icon is drawn.',
    const ['tray', 'systray', 'notification area', 'icons'],
  );
  static final systemTrayCollapsedOverlap = _module(
    'modules.system_tray.collapsed_overlap',
    'Collapsed overlap',
    'How far tray icons overlap each other at rest.',
    const ['tray', 'systray', 'spacing', 'condensed'],
  );
  static final systemTrayExpandedSpacing = _module(
    'modules.system_tray.expanded_spacing',
    'Expanded spacing',
    'The gap between tray icons once the strip is hovered.',
    const ['tray', 'systray', 'spacing'],
  );
  static final systemTrayHiddenItems = _module(
    'modules.system_tray.hidden_items',
    'Hidden items',
    'Tray applications to keep out of the strip, by id or title.',
    const ['tray', 'systray', 'hide', 'ignore', 'blocklist'],
  );

  static final dockIconSize = _module(
    'modules.dock.icon_size',
    'Icon size',
    'How large each dock icon is drawn.',
    const ['dock', 'launcher', 'icons', 'taskbar'],
  );
  static final dockShowAppDirectory = _module(
    'modules.dock.show_app_directory',
    'Show app directory',
    'Puts the all-applications button on the dock.',
    const ['dock', 'launcher', 'apps', 'menu'],
  );
  static final dockApps = _module(
    'modules.dock.apps',
    'Apps',
    'Which applications are pinned to the dock, in order.',
    const ['dock', 'pinned', 'favourites', 'favorites', 'launcher'],
  );

  static final systemMonitorPollSeconds = _module(
    'modules.system_monitor.poll_seconds',
    'Poll (seconds)',
    'How often CPU, memory, temperature and network are sampled.',
    const ['monitor', 'cpu', 'memory', 'interval', 'stats'],
  );
  static final systemMonitorTempUnit = _module(
    'modules.system_monitor.temp_unit',
    'Temperature unit',
    'Whether temperatures are reported in Celsius or Fahrenheit.',
    const ['monitor', 'temperature', 'celsius', 'fahrenheit', 'thermal'],
  );
  static final systemMonitorHistorySamples = _module(
    'modules.system_monitor.history_samples',
    'Graph history (samples)',
    'How many samples the monitor graphs keep.',
    const ['monitor', 'graph', 'chart', 'history'],
  );
  static final systemMonitorCpuPercentMode = _module(
    'modules.system_monitor.cpu_percent_mode',
    'CPU percentages',
    'Whether a process’s CPU figure is a share of the whole machine or of '
        'one core, as top reports it.',
    const ['monitor', 'cpu', 'processes', 'top', 'percent'],
  );
  static final systemMonitorShowKernelThreads = _module(
    'modules.system_monitor.show_kernel_threads',
    'Show kernel threads',
    'Lists kernel threads alongside ordinary processes.',
    const ['monitor', 'processes', 'kernel', 'threads'],
  );
  static final systemMonitorConfirmKill = _module(
    'modules.system_monitor.confirm_kill',
    'Confirm before quitting a process',
    'Asks first when you end a process from the monitor.',
    const ['monitor', 'processes', 'kill', 'quit', 'confirm'],
  );

  static final notificationsSound = _module(
    'modules.notifications.sound',
    'Notification sound',
    'What plays when a notification arrives. One of the shipped sounds — '
        'chime, ping, glass, bell, knock — the name of a sound from the '
        'system’s sound theme, a path to a sound file, or none for silence.',
    const [
      'notifications',
      'sound',
      'chime',
      'audio',
      'alert',
      'bell',
      'ping',
      'noise',
      'silent',
    ],
  );
  static final notificationsSoundVolume = _module(
    'modules.notifications.sound_volume',
    'Notification sound volume',
    'How loud that sound plays, from 0 to 1. It does not touch the system '
        'volume.',
    const ['notifications', 'sound', 'volume', 'loud', 'quiet', 'chime'],
  );

  static final notificationsSide = _module(
    'modules.notifications.side',
    'Panel side',
    'Which edge of the screen the notification panel docks against. Windows '
        'are moved out of its way while it is open.',
    const ['notifications', 'panel', 'left', 'right', 'side', 'dock'],
  );
  static final notificationsWidth = _module(
    'modules.notifications.width',
    'Panel width',
    'How wide the notification panel is, in pixels — which is also how much '
        'of the screen it takes from your windows while it is open.',
    const ['notifications', 'panel', 'width', 'size'],
  );
  static final notificationsAnimation = _flyout(
    'notifications',
    'animation',
    'Panel animation',
    'How the notification panel arrives and leaves: sliding out of its edge, '
        'fading, uncovered from the edge, stretching out of it, or not '
        'animated at all.',
    const [
      'notifications',
      'panel',
      'animation',
      'effect',
      'slide',
      'fade',
      'reveal',
      'stretch',
    ],
  );
  static final notificationsAnimationCurve = _flyout(
    'notifications',
    'animation_curve',
    'Animation easing',
    'How the notification panel’s animation is paced. Leaving plays it '
        'backwards. An overshoot never pulls the panel off its edge.',
    const [
      'notifications',
      'panel',
      'animation',
      'curve',
      'easing',
      'bounce',
      'elastic',
    ],
  );
  static final notificationsAnimationDuration = _flyout(
    'notifications',
    'animation_duration',
    'Animation duration (ms)',
    'How long the notification panel takes to arrive, in milliseconds. 0 '
        'turns the animation off.',
    const [
      'notifications',
      'panel',
      'animation',
      'duration',
      'speed',
      'time',
      'fast',
      'slow',
    ],
  );
  static final notificationsAnimationExitRatio = _flyout(
    'notifications',
    'animation_exit_ratio',
    'Exit speed ratio',
    'How long leaving takes, as a proportion of arriving: 1 is the same, '
        '0.5 twice as quick.',
    const [
      'notifications',
      'panel',
      'animation',
      'exit',
      'close',
      'speed',
      'ratio',
    ],
  );
  static final notificationsAnimationTravel = _flyout(
    'notifications',
    'animation_travel',
    'Animation travel',
    'How much of its width the notification panel moves through, from 0.05 '
        'to 1. 1 starts it fully off the screen; less starts it part of the '
        'way in, which reads best with the fade on.',
    const [
      'notifications',
      'panel',
      'animation',
      'distance',
      'travel',
      'offset',
    ],
  );
  static final notificationsAnimationFade = _flyout(
    'notifications',
    'animation_fade',
    'Fade while moving',
    'Fades the notification panel in and out as it slides, uncovers or '
        'stretches.',
    const [
      'notifications',
      'panel',
      'animation',
      'fade',
      'opacity',
      'transparent',
    ],
  );

  static final networkPollSeconds = _module(
    'modules.network.poll_seconds',
    'Poll (seconds)',
    'How often the network module re-reads the connection.',
    // Deliberately not tagged "wifi": this is the bar module's poll interval,
    // and a search for wifi wants the Network pane. A tag is what a user would
    // type *looking for this row*, not every word the row is adjacent to —
    // over-tagging is how a search stops ranking.
    const ['network', 'connection', 'interval', 'status'],
  );

  static final screenshotDirectory = _module(
    'modules.screenshot.directory',
    'Save to',
    'The folder screenshots are written to.',
    const ['screenshot', 'capture', 'folder', 'directory', 'pictures'],
  );
  static final screenshotCopyToClipboard = _module(
    'modules.screenshot.copy_to_clipboard',
    'Copy to clipboard',
    'Also puts each screenshot on the clipboard, ready to paste.',
    const ['screenshot', 'clipboard', 'copy', 'paste'],
  );
  static final screenshotDelaySeconds = _module(
    'modules.screenshot.delay_seconds',
    'Delay (seconds)',
    'How long the shutter waits after you choose what to capture.',
    const ['screenshot', 'timer', 'countdown', 'delay'],
  );
  static final screenshotShutterSound = _module(
    'modules.screenshot.shutter_sound',
    'Shutter sound',
    'What plays when a screenshot has been saved.',
    const [
      'screenshot',
      'shutter',
      'sound',
      'click',
      'camera',
      'audio',
      'silent',
    ],
  );
  static final screenshotShutterVolume = _module(
    'modules.screenshot.shutter_volume',
    'Shutter volume',
    'How loud the shutter is, from 0 to 1.',
    const ['screenshot', 'shutter', 'volume', 'sound', 'loud', 'quiet'],
  );
  static final screenshotShowCursor = _module(
    'modules.screenshot.show_cursor',
    'Include the pointer',
    'Draws the mouse pointer into the screenshot.',
    const ['screenshot', 'cursor', 'mouse', 'pointer'],
  );

  static final githubRefreshSeconds = _module(
    'modules.github.refresh_seconds',
    'Check every (seconds)',
    'How often the notification list is re-read. GitHub enforces a floor of a '
        'minute, and asks for longer when it is busy.',
    const ['github', 'notifications', 'refresh', 'poll', 'interval'],
  );
  static final githubShowCount = _module(
    'modules.github.show_count',
    'Show the unread count',
    'Puts the number of unread notifications beside the mark in the bar.',
    const ['github', 'notifications', 'count', 'badge'],
  );
  static final githubParticipatingOnly = _module(
    'modules.github.participating_only',
    'Only what involves you',
    'Lists threads you are mentioned in, assigned to or asked to review, '
        'rather than everything you watch.',
    const ['github', 'notifications', 'mention', 'review', 'participating'],
  );
  static final githubIncludeRead = _module(
    'modules.github.include_read',
    'Include read notifications',
    'Keeps threads in the list after they have been marked read.',
    const ['github', 'notifications', 'read', 'history'],
  );
  static final githubMarkReadOnOpen = _module(
    'modules.github.mark_read_on_open',
    'Mark read when opened',
    'Marks a notification read as it opens in the browser, the way clicking '
        'one on github.com does.',
    const ['github', 'notifications', 'read', 'open', 'browser'],
  );

  static final stocksSymbols = _module(
    'modules.stocks.symbols',
    'Tickers',
    'The watchlist the stock market strip crawls and the desktop widget '
        'lists, in order — symbols as Yahoo Finance spells them. The strip\'s '
        'own popup searches by company name.',
    const [
      'stocks',
      'stock market',
      'ticker',
      'symbol',
      'watchlist',
      'shares',
      'quote',
      'finance',
    ],
  );
  static final stocksRefreshSeconds = _module(
    'modules.stocks.refresh_seconds',
    'Refresh (seconds)',
    'How often prices are re-read while a market on the list is trading. '
        'While every one is closed, they are re-read every two minutes.',
    const ['stocks', 'ticker', 'quote', 'interval', 'update', 'poll'],
  );
  static final stocksScroll = _module(
    'modules.stocks.scroll',
    'Scroll',
    'Crawls the whole watchlist along the bar. Off, the strip stands still '
        'and shows the first ticker on the list.',
    const ['stocks', 'ticker', 'crawl', 'scroll', 'marquee', 'static'],
  );
  static final stocksScrollSpeed = _module(
    'modules.stocks.scroll_speed',
    'Scroll speed',
    'How fast the strip crawls along the bar, in pixels a second. Hovering '
        'it holds it still.',
    const ['stocks', 'ticker', 'crawl', 'scroll', 'speed', 'marquee'],
  );
  static final stocksWidth = _module(
    'modules.stocks.width',
    'Strip width',
    'How much of a horizontal bar the crawling strip takes. A watchlist '
        'narrower than this sits still.',
    const ['stocks', 'ticker', 'crawl', 'width', 'size'],
  );

  static final clipboardSide = _module(
    'modules.clipboard.side',
    'Side',
    'Which edge of the screen the clipboard history docks against. Windows '
        'are moved out of its way while it is open.',
    const ['clipboard', 'history', 'panel', 'left', 'right', 'side', 'dock'],
  );
  static final clipboardWidth = _module(
    'modules.clipboard.width',
    'Width',
    'How wide the clipboard history is, in pixels — which is also how much '
        'of the screen it takes from your windows while it is open.',
    const ['clipboard', 'history', 'panel', 'width', 'size'],
  );
  static final clipboardAnimation = _flyout(
    'clipboard',
    'animation',
    'Panel animation',
    'How the clipboard history arrives and leaves: sliding out of its edge, '
        'fading, uncovered from the edge, stretching out of it, or not '
        'animated at all.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'effect',
      'slide',
      'fade',
      'reveal',
      'stretch',
    ],
  );
  static final clipboardAnimationCurve = _flyout(
    'clipboard',
    'animation_curve',
    'Animation easing',
    'How the clipboard history’s animation is paced. Leaving plays it '
        'backwards. An overshoot never pulls the panel off its edge.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'curve',
      'easing',
      'bounce',
      'elastic',
    ],
  );
  static final clipboardAnimationDuration = _flyout(
    'clipboard',
    'animation_duration',
    'Animation duration (ms)',
    'How long the clipboard history takes to arrive, in milliseconds. 0 '
        'turns the animation off.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'duration',
      'speed',
      'time',
      'fast',
      'slow',
    ],
  );
  static final clipboardAnimationExitRatio = _flyout(
    'clipboard',
    'animation_exit_ratio',
    'Exit speed ratio',
    'How long leaving takes, as a proportion of arriving: 1 is the same, '
        '0.5 twice as quick.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'exit',
      'close',
      'speed',
      'ratio',
    ],
  );
  static final clipboardAnimationTravel = _flyout(
    'clipboard',
    'animation_travel',
    'Animation travel',
    'How much of its width the clipboard history moves through, from 0.05 '
        'to 1. 1 starts it fully off the screen; less starts it part of the '
        'way in, which reads best with the fade on.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'distance',
      'travel',
      'offset',
    ],
  );
  static final clipboardAnimationFade = _flyout(
    'clipboard',
    'animation_fade',
    'Fade while moving',
    'Fades the clipboard history in and out as it slides, uncovers or '
        'stretches.',
    const [
      'clipboard',
      'history',
      'panel',
      'animation',
      'fade',
      'opacity',
      'transparent',
    ],
  );
  static final clipboardMaxEntries = _module(
    'modules.clipboard.max_entries',
    'Entries kept',
    'How many things the history remembers before the oldest are dropped. '
        'Pinned entries are kept on top of this.',
    const ['clipboard', 'history', 'limit', 'entries', 'items', 'count'],
  );
  static final clipboardPersist = _module(
    'modules.clipboard.persist',
    'Keep across restarts',
    'Saves the history so it is still there after the shell restarts. Off, '
        'it starts empty every time.',
    const ['clipboard', 'history', 'save', 'persist', 'disk', 'privacy'],
  );
  static final clipboardMaxItemMb = _module(
    'modules.clipboard.max_item_mb',
    'Largest item (MB)',
    'Anything copied that is bigger than this is not remembered. Copied files '
        'are remembered as their paths, so this is about pictures and media '
        'copied directly.',
    const ['clipboard', 'history', 'size', 'limit', 'image', 'video'],
  );

  static final recorderDirectory = _module(
    'modules.screen_recorder.directory',
    'Save to',
    'The folder screen recordings are written to.',
    const ['recording', 'screencast', 'video', 'folder', 'directory'],
  );
  static final recorderContainer = _module(
    'modules.screen_recorder.container',
    'Format',
    'The container a screen recording is written in.',
    const ['recording', 'screencast', 'video', 'mp4', 'webm', 'codec'],
  );
  static final recorderFps = _module(
    'modules.screen_recorder.fps',
    'Frames per second',
    'How many frames a second a screen recording is written at.',
    const ['recording', 'screencast', 'video', 'fps', 'framerate'],
  );
  static final recorderQuality = _module(
    'modules.screen_recorder.quality',
    'Quality (CRF, lower is better)',
    'The encoder’s constant rate factor: lower is better looking and '
        'larger.',
    const ['recording', 'screencast', 'video', 'bitrate', 'crf', 'size'],
  );
  static final recorderShowCursor = _module(
    'modules.screen_recorder.show_cursor',
    'Include the pointer',
    'Draws the mouse pointer into the recording.',
    const ['recording', 'screencast', 'cursor', 'mouse', 'pointer'],
  );

  // -------------------------------------------------------------------------
  // Shell › Panels & Layout
  // -------------------------------------------------------------------------

  static final panelHeight = shellField(
    'panels.height',
    'Height',
    section: 'Panels & Layout',
    description:
        'How thick the bar is. A larger font wants a taller bar to sit in.',
    tags: const ['bar', 'taskbar', 'panel', 'thickness', 'size'],
  );
  static final panelPaddingHorizontal = shellField(
    'panels.padding_horizontal',
    'Horizontal padding',
    section: 'Panels & Layout',
    description: 'The inset between the bar’s ends and its first module.',
    tags: const ['bar', 'taskbar', 'panel', 'spacing', 'margin'],
  );
  static final panelAnchor = shellField(
    'panels.anchor',
    'Anchor',
    section: 'Panels & Layout',
    description: 'Which screen edge the bar is pinned to.',
    tags: const [
      'bar',
      'taskbar',
      'panel',
      'top',
      'bottom',
      'left',
      'right',
      'edge',
      'position',
    ],
  );
  static final panelLayer = shellField(
    'panels.layer',
    'Layer',
    section: 'Panels & Layout',
    description:
        'How the bar stacks against application windows — background, bottom, '
        'top or overlay.',
    tags: const [
      'bar',
      'taskbar',
      'panel',
      'stacking',
      'above',
      'below',
      'z order',
    ],
  );
  static final panelModules = _shellPane(
    'Panels & Layout',
    'Panel modules',
    description:
        'Which modules each bar carries, and in which of its three slots — '
        'left, centre and right.',
    tags: const [
      'bar',
      'taskbar',
      'panel',
      'clock',
      'tray',
      'dock',
      'workspaces',
      'launcher',
      'slots',
      'layout',
      'add panel',
    ],
  );

  // -------------------------------------------------------------------------
  // Shell › Wallpaper
  // -------------------------------------------------------------------------

  static final backgroundWallpapers = _shellPane(
    'Wallpaper',
    'Wallpapers',
    description:
        'Which pictures or videos the desktop shows, including the ones this '
        'machine already ships.',
    tags: const [
      'wallpaper',
      'background',
      'desktop',
      'picture',
      'photo',
      'slideshow',
    ],
  );
  static final backgroundFit = shellField(
    'background.fit',
    'Fit',
    section: 'Wallpaper',
    description:
        'Whether the wallpaper fills the screen, fits inside it, or is drawn at '
        'its own size.',
    tags: const ['wallpaper', 'background', 'scale', 'stretch', 'crop', 'zoom'],
  );
  static final backgroundIntervalMinutes = shellField(
    'background.interval_minutes',
    'Rotation interval (minutes)',
    section: 'Wallpaper',
    description: 'How long each selected wallpaper is shown before the next.',
    tags: const [
      'wallpaper',
      'background',
      'slideshow',
      'rotate',
      'change',
      'timer',
    ],
  );
  static final backgroundTransition = shellField(
    'background.transition',
    'Transition',
    section: 'Wallpaper',
    description:
        'How one wallpaper gives way to the next — or a different way each '
        'time.',
    tags: const [
      'wallpaper',
      'background',
      'animation',
      'effect',
      'fade',
      'random',
      'checkerboard',
      'circle',
      'flip',
      'slide',
      'wipe',
      'blinds',
      'zoom',
      'dissolve',
    ],
  );
  static final backgroundTransitionDuration = shellField(
    'background.transition_duration',
    'Transition duration (ms)',
    section: 'Wallpaper',
    description: 'How long the change from one wallpaper to the next takes.',
    tags: const ['wallpaper', 'background', 'animation', 'speed', 'time'],
  );

  // -------------------------------------------------------------------------
  // Shell › Desktop Grid
  // -------------------------------------------------------------------------

  static final desktopEnabled = shellField(
    'desktop.enabled',
    'Show desktop icons',
    section: 'Desktop Grid',
    description: 'Draws the grid of pinned applications, files and widgets.',
    tags: const ['desktop', 'icons', 'grid', 'widgets'],
  );
  static final desktopCellWidth = shellField(
    'desktop.cell_width',
    'Cell width',
    section: 'Desktop Grid',
    description: 'How wide one cell of the desktop grid is.',
    tags: const ['desktop', 'grid', 'size', 'spacing'],
  );
  static final desktopCellHeight = shellField(
    'desktop.cell_height',
    'Cell height',
    section: 'Desktop Grid',
    description: 'How tall one cell of the desktop grid is.',
    tags: const ['desktop', 'grid', 'size', 'spacing'],
  );
  static final desktopSpacing = shellField(
    'desktop.spacing',
    'Spacing',
    section: 'Desktop Grid',
    description: 'The gap between one desktop cell and the next.',
    tags: const ['desktop', 'grid', 'gap', 'padding'],
  );
  static final desktopPadding = shellField(
    'desktop.padding',
    'Edge padding',
    section: 'Desktop Grid',
    description: 'How far the grid keeps clear of the screen edges.',
    tags: const ['desktop', 'grid', 'margin', 'inset'],
  );
  static final desktopIconSize = shellField(
    'desktop.icon_size',
    'Icon size',
    section: 'Desktop Grid',
    description: 'How large a pinned item’s icon is drawn.',
    tags: const ['desktop', 'icons', 'size'],
  );
  static final desktopShowLabels = shellField(
    'desktop.show_labels',
    'Show labels',
    section: 'Desktop Grid',
    description: 'Writes each pinned item’s name under its icon.',
    tags: const ['desktop', 'icons', 'names', 'text', 'captions'],
  );
  static final newsSources = shellField(
    'news.sources',
    'News sources',
    section: 'Desktop Grid',
    description:
        'The outlets the News widget reads, merged newest first. AP and '
        'Reuters are read through Google News, which indexes both; any other '
        'RSS or Atom feed can be added by its address.',
    tags: const [
      'news',
      'headlines',
      'feed',
      'rss',
      'atom',
      'ap',
      'associated press',
      'reuters',
      'npr',
      'bbc',
      'pbs',
      'widget',
    ],
  );
  static final newsRefreshMinutes = shellField(
    'news.refresh_minutes',
    'News refresh (minutes)',
    section: 'Desktop Grid',
    description:
        'How often the News widget reads its feeds again while it is on the '
        'desktop.',
    tags: const ['news', 'headlines', 'interval', 'update', 'poll', 'widget'],
  );
  static final desktopItems = _shellPane(
    'Desktop Grid',
    'Pinned items',
    description:
        'The applications, files and folders on the desktop, and what to add.',
    tags: const ['desktop', 'icons', 'shortcuts', 'pin', 'add', 'files'],
  );

  // -------------------------------------------------------------------------
  // Shell › Lock Screen
  // -------------------------------------------------------------------------

  static final lockBackground = shellField(
    'lock.background',
    'Wallpaper',
    section: 'Lock Screen',
    description: 'The picture or video shown behind the password field.',
    tags: const ['lock', 'screensaver', 'wallpaper', 'background', 'picture'],
  );
  static final lockFit = shellField(
    'lock.fit',
    'Fit',
    section: 'Lock Screen',
    description:
        'Whether the lock wallpaper fills the screen, fits inside it, or is '
        'drawn at its own size.',
    tags: const ['lock', 'wallpaper', 'scale', 'stretch', 'crop'],
  );
  static final lockShowUsername = shellField(
    'lock.show_username',
    'Show name',
    section: 'Lock Screen',
    description: 'Puts the account’s name above the password field.',
    tags: const ['lock', 'username', 'account', 'user', 'privacy'],
  );
  static final osdVolumeSound = shellField(
    'osd.volume_sound',
    'Volume change sound',
    section: 'Volume & Sound',
    description:
        'What plays when the output volume changes or is unmuted: a shipped '
        'sound, a sound-theme name, a path, or none.',
    tags: const [
      'volume',
      'sound',
      'feedback',
      'beep',
      'pop',
      'click',
      'audio',
      'silent',
    ],
  );

  static final osdVolumeSoundVolume = shellField(
    'osd.volume_sound_volume',
    'Volume change sound level',
    section: 'Volume & Sound',
    description:
        'How loud the volume change sound is, from 0 to 1, relative to the '
        'output it plays through.',
    tags: const ['volume', 'sound', 'feedback', 'loud', 'quiet'],
  );

  static final lockBlurSigma = shellField(
    'lock.blur_sigma',
    'Blur when unlocking',
    section: 'Lock Screen',
    description:
        'How strongly the lock wallpaper blurs once the password field appears. '
        'Zero leaves it sharp.',
    tags: const ['lock', 'blur', 'wallpaper', 'password'],
  );

  // -------------------------------------------------------------------------
  // Shell › Power Button
  // -------------------------------------------------------------------------

  static final powerKeyAction = shellField(
    'power.key_action',
    'When pressed',
    section: 'Power Button',
    description:
        'What the machine’s power key does — open the power menu, or run '
        'one of its five actions directly.',
    tags: const [
      'power',
      'shutdown',
      'restart',
      'reboot',
      'sleep',
      'suspend',
      'log out',
      'lock',
      'button',
      'key',
    ],
  );
  static final powerInhibitLogind = shellField(
    'power.inhibit_logind',
    'Hold the system lock',
    section: 'Power Button',
    description:
        'Stops systemd-logind powering the machine off behind the power menu.',
    tags: const ['power', 'logind', 'systemd', 'inhibit', 'shutdown'],
  );

  // -------------------------------------------------------------------------
  // Shell › Calendar
  // -------------------------------------------------------------------------

  static final calendarWeekStart = shellField(
    'calendar.week_start',
    'Week starts on',
    section: 'Calendar',
    description: 'Whether the month grid begins each week on Sunday or Monday.',
    tags: const ['calendar', 'week', 'sunday', 'monday', 'month', 'date'],
  );

  // A linked Google account's calendars, which live beside the month grid
  // rather than on Accounts: the account is signed in there once, and what the
  // shell does with it is ordinary config.

  static final googleCalendars = _shellPane(
    'Calendar',
    'Google calendars',
    description:
        "Which of each linked Google account's calendars show on the "
        'Calendar tab, and which put their meetings on the todo board.',
    tags: const [
      'google',
      'calendar',
      'calendars',
      'events',
      'shared',
      'agenda',
      'meetings',
      'todo',
      'kanban',
      'board',
      'sync',
    ],
  );

  // Calendars with no account behind them: a file exported from anywhere.
  static final calendarFiles = _shellPane(
    'Calendar',
    'Calendar files',
    description:
        'Calendars read from a file — an .ics or CSV exported from another '
        'calendar — with no account to link.',
    tags: const [
      'calendar',
      'file',
      'files',
      'ics',
      'ical',
      'icalendar',
      'csv',
      'import',
      'upload',
      'export',
      'outlook',
      'events',
      'todo',
    ],
  );

  static final googleRefreshMinutes = shellField(
    'google.refresh_minutes',
    'Refresh every (minutes)',
    section: 'Calendar',
    description: 'How often events are read again while something shows them.',
    tags: const ['google', 'poll', 'interval', 'sync'],
  );

  // The CalDAV servers' calendars, beside Google's for the same reason.

  static final caldavCalendars = _shellPane(
    'Calendar',
    'CalDAV calendars',
    description:
        "Which of each CalDAV server's calendars the Calendar tab shows.",
    tags: const [
      'caldav',
      'calendar',
      'calendars',
      'events',
      'nextcloud',
      'radicale',
      'fastmail',
      'icloud',
    ],
  );

  static final caldavShowInCalendar = shellField(
    'caldav.show_in_calendar',
    'Show CalDAV events in the calendar',
    section: 'Calendar',
    description:
        "Draw the chosen CalDAV calendars' events on the Calendar tab, beside "
        "any Google account's.",
    tags: const ['caldav', 'events', 'agenda', 'meetings', 'week', 'day'],
  );

  static final caldavRefreshMinutes = shellField(
    'caldav.refresh_minutes',
    'Refresh CalDAV every (minutes)',
    section: 'Calendar',
    description: 'How often events are read again while something shows them.',
    tags: const ['caldav', 'poll', 'interval', 'sync'],
  );

  // -------------------------------------------------------------------------
  // Accounts
  // -------------------------------------------------------------------------

  static final googleAccount = _pane(
    'accounts',
    'Accounts',
    'Google accounts',
    description:
        'Sign in to one or more Google accounts for the whole shell, so its '
        'calendar shows your events and the todo board your meetings.',
    tags: const [
      'google',
      'gmail',
      'sign in',
      'login',
      'account',
      'accounts',
      'add account',
      'calendar',
    ],
  );

  static final caldavAccount = _pane(
    'accounts',
    'Accounts',
    'CalDAV accounts',
    description:
        'Sign in to one or more CalDAV servers, so the Calendar tab shows '
        'their calendars and the todo board can sync with a task list.',
    tags: const [
      'caldav',
      'nextcloud',
      'radicale',
      'baikal',
      'fastmail',
      'icloud',
      'server',
      'sign in',
      'account',
      'accounts',
      'add account',
      'calendar',
      'tasks',
    ],
  );

  static final githubAccount = _pane(
    'accounts',
    'Accounts',
    'GitHub account',
    description:
        'Sign in to GitHub once for the whole shell, so its notification '
        'inbox — and anything else that reads GitHub — uses the one account.',
    tags: const [
      'github',
      'git',
      'sign in',
      'login',
      'account',
      'accounts',
      'token',
      'notifications',
      'device code',
    ],
  );

  static final gitlabAccount = _pane(
    'accounts',
    'Accounts',
    'GitLab account',
    description:
        'Link gitlab.com or your own GitLab with a read-only token, so the '
        'Code tab shows its merge requests, issues and to-dos.',
    tags: const [
      'gitlab',
      'git',
      'sign in',
      'login',
      'account',
      'accounts',
      'token',
      'merge requests',
      'self-hosted',
    ],
  );

  // -------------------------------------------------------------------------
  // Shell › Code Dashboard
  // -------------------------------------------------------------------------

  static final codeReviewStaleDays = shellField(
    'code.review_stale_days',
    'Reviews stale after (days)',
    section: kCodeSettingsCategory,
    description:
        'How long a review request can wait on you before the Code tab calls '
        'it stale. Short, because somebody else is waiting.',
    tags: const ['code', 'review', 'stale', 'github', 'gitlab', 'reminder'],
  );
  static final codeStaleDays = shellField(
    'code.stale_days',
    'Your changes stale after (days)',
    section: kCodeSettingsCategory,
    description:
        'How long one of your own pull or merge requests can go without '
        'activity before it is called stale.',
    tags: const ['code', 'pull request', 'merge request', 'stale', 'idle'],
  );
  static final codeIssueStaleDays = shellField(
    'code.issue_stale_days',
    'Issues stale after (days)',
    section: kCodeSettingsCategory,
    description:
        'How long an issue assigned to you can go without activity before it '
        'is called stale.',
    tags: const ['code', 'issue', 'assigned', 'stale', 'idle'],
  );
  static final codeShippedDays = shellField(
    'code.shipped_days',
    'Shipped window (days)',
    section: kCodeSettingsCategory,
    description:
        'How far back the Shipped list reaches for your merged changes.',
    tags: const ['code', 'merged', 'shipped', 'history', 'week'],
  );
  static final codeRefreshMinutes = shellField(
    'code.refresh_minutes',
    'Refresh every (minutes)',
    section: kCodeSettingsCategory,
    description:
        'How often GitHub and GitLab are read again while the Code tab is '
        'showing. Nothing is read while it is not.',
    tags: const ['code', 'github', 'gitlab', 'poll', 'interval', 'refresh'],
  );

  // -------------------------------------------------------------------------
  // The hardware panes
  //
  // Lists of what the machine has rather than tables of named fields, so these
  // land on the pane and highlight nothing.
  // -------------------------------------------------------------------------

  static final List<SettingsField> _hardware = [
    _pane(
      'network',
      'Network',
      'Wi-Fi and wired networks',
      description:
          'Join a wireless network, see what this machine is connected to, and '
          'forget a saved one.',
      tags: const [
        'wifi',
        'wi-fi',
        'wireless',
        'ethernet',
        'internet',
        'connection',
        'password',
        'hotspot',
      ],
    ),
    _pane(
      'network',
      'Network',
      'VPN connections',
      description:
          'Add an OpenVPN, PPTP or WireGuard VPN, or import one from a file, '
          'and turn each on or off.',
      tags: const [
        'vpn',
        'openvpn',
        'ovpn',
        'pptp',
        'wireguard',
        'wg',
        'tunnel',
        'import',
        'proxy',
      ],
    ),
    _pane(
      'bluetooth',
      'Bluetooth',
      'Bluetooth devices',
      description: 'Scan for, pair with and connect Bluetooth devices.',
      tags: const [
        'bluetooth',
        'pair',
        'headphones',
        'earbuds',
        'keyboard',
        'mouse',
        'speaker',
        'device',
      ],
    ),
    _pane(
      'display',
      'Display',
      'Displays and resolution',
      description:
          'Resolution, refresh rate, scale, rotation and how the monitors are '
          'arranged.',
      tags: const [
        'monitor',
        'screen',
        'resolution',
        'refresh rate',
        'hz',
        'scale',
        'hidpi',
        'rotate',
        'arrangement',
        'mirror',
        'brightness',
      ],
    ),
    _pane(
      'audio',
      'Audio',
      'Sound output and input',
      description:
          'Output and input devices, per-application volumes, and card '
          'profiles.',
      tags: const [
        'sound',
        'volume',
        'speaker',
        'headphones',
        'microphone',
        'mic',
        'mute',
        'pulseaudio',
        'balance',
        'profile',
      ],
    ),
    _pane(
      'keyboard',
      'Keyboard',
      'Keyboard layout',
      description:
          'The input sources this machine can switch between, and the layout '
          'in use.',
      tags: const [
        'keyboard',
        'layout',
        'input source',
        'language',
        'xkb',
        'variant',
        'qwerty',
        'dvorak',
      ],
    ),
  ];

  // -------------------------------------------------------------------------
  // Power
  //
  // The machine's power mode and the kernel knobs beneath it. Not `[power]`
  // config — that section is the power *button*, under Shell — so these ids
  // are `power_profile.*`, and none of them names a key in `config.toml`.
  // -------------------------------------------------------------------------

  static final powerPane = _pane(
    'power',
    'Power',
    'Power mode and CPU tuning',
    description:
        'Switch between power saver, balanced and performance, and tune the '
        'CPU and firmware power settings beneath them.',
    tags: const [
      'power',
      'battery',
      'energy',
      'performance',
      'profile',
      'power-profiles-daemon',
      'tuned',
    ],
  );

  static final powerMode = _power(
    'mode',
    'Power mode',
    description:
        'Power Saver, Balanced or Performance — one choice the profile daemon '
        'applies to every power control the hardware has.',
    tags: const [
      'power saver',
      'battery saver',
      'low power',
      'balanced',
      'performance',
      'profile',
      'power-profiles-daemon',
      'powerprofilesctl',
      'eco',
    ],
  );

  static final powerBatteryAware = _power(
    'battery_aware',
    'Adapt on battery',
    description:
        'Lets power-profiles-daemon save more power within each mode while '
        'the machine runs on battery.',
    tags: const ['battery', 'battery aware', 'unplugged', 'ac'],
  );

  static final powerTunedProfile = _power(
    'tuned_profile',
    'TuneD profile',
    description:
        'Any of TuneD\'s profiles — throughput, latency, virtual guest, a '
        'vendor\'s or your own — beyond the three power modes.',
    tags: const ['tuned', 'tuned-adm', 'profile', 'latency', 'throughput'],
  );

  static final powerPlatformProfile = _power(
    'platform_profile',
    'Platform profile',
    description:
        'The firmware\'s own fan and power-limit curve: quiet, cool, '
        'balanced, performance, or whatever the vendor offers.',
    tags: const ['acpi', 'firmware', 'fan', 'quiet', 'cool', 'thermal', 'bios'],
  );

  static final powerGovernor = _power(
    'cpu_governor',
    'CPU governor',
    description:
        'How the kernel picks a CPU frequency: powersave, performance, '
        'schedutil, ondemand…',
    tags: const [
      'cpu',
      'cpufreq',
      'governor',
      'frequency',
      'schedutil',
      'ondemand',
      'powersave',
    ],
  );

  static final powerEnergyPreference = _power(
    'energy_preference',
    'Energy preference',
    description:
        'The hint a modern CPU uses to trade speed for power by itself, from '
        'performance to power.',
    tags: const [
      'epp',
      'energy performance preference',
      'intel_pstate',
      'amd-pstate',
      'hwp',
      'cpu',
    ],
  );

  static final powerBoost = _power(
    'turbo_boost',
    'Turbo boost',
    description:
        'Lets the CPU run above its base clock for short bursts. Off is '
        'cooler and quieter.',
    tags: const [
      'turbo',
      'boost',
      'no_turbo',
      'cpu',
      'overclock',
      'precision boost',
    ],
  );

  static final powerMaxFrequency = _power(
    'max_frequency',
    'Maximum CPU speed',
    description:
        'Caps every core at a share of its top frequency, for a cooler and '
        'quieter machine.',
    tags: const [
      'cpu',
      'frequency',
      'clock',
      'cap',
      'limit',
      'scaling_max_freq',
      'mhz',
      'ghz',
      'throttle',
    ],
  );

  /// The Power rows, in the order the pane renders them.
  static final List<SettingsField> powerFields = [
    powerMode,
    powerBatteryAware,
    powerTunedProfile,
    powerPlatformProfile,
    powerGovernor,
    powerEnergyPreference,
    powerBoost,
    powerMaxFrequency,
  ];

  // -------------------------------------------------------------------------
  // Default Apps
  // -------------------------------------------------------------------------

  static final defaultAppsPane = _pane(
    'default_apps',
    'Default Apps',
    'Default applications',
    description:
        'Which application opens links, folders, pictures, music, video and '
        'every other kind of file.',
    tags: const [
      'default',
      'browser',
      'open with',
      'xdg-open',
      'mime',
      'file type',
      'association',
      'handler',
      'mimeapps',
    ],
  );

  /// The "Defaults" rows, one per [kDefaultAppCategories] entry, in its order.
  static final List<SettingsField> defaultAppFields = [
    for (final category in kDefaultAppCategories) _defaultApp(category),
  ];

  static final Map<String, SettingsField> _defaultAppFieldsById = {
    for (final field in defaultAppFields) field.id: field,
  };

  /// The catalogue entry for [category]'s row.
  static SettingsField defaultApp(DefaultAppCategory category) =>
      _defaultAppFieldsById['default_apps.${category.id}'] ??
      _defaultApp(category);

  // -------------------------------------------------------------------------
  // Window Manager (miracle-wm's own configuration)
  // -------------------------------------------------------------------------
  //
  // These name rows in a *different* file from every entry above: miracle's
  // configuration is the compositor's, read and written through
  // `libmiracle-wm-c` rather than through `ConfigStore`. They are catalogued
  // here all the same, because the index is the settings overlay's index and a
  // user searching for "gaps" or "action key" is not thinking about which
  // process owns the file.

  static final miracleTerminal = miracleField(
    'miracle.terminal',
    'Terminal',
    section: 'General',
    description:
        'The terminal emulator the compositor\'s own terminal binding '
        'launches. Left empty, miracle picks the first one it can find.',
    tags: const [
      'console', 'shell', 'kitty', 'alacritty', 'gnome-terminal',
      'command',
    ],
  );

  static final miracleActionKey = miracleField(
    'miracle.primary_modifier',
    'Action Key',
    section: 'General',
    description:
        'The modifier every one of miracle\'s built-in bindings is built '
        'on — the Super key unless you change it.',
    tags: const [
      'modifier', 'super', 'meta', 'windows', 'logo', 'alt', 'mod',
      'shortcut', 'keybind',
    ],
  );

  static final miracleMoveModifier = miracleField(
    'miracle.move_modifier',
    'Move modifier',
    section: 'General',
    description:
        'The modifier held down to move a window with the pointer.',
    tags: const ['modifier', 'drag', 'window', 'pointer', 'mouse'],
  );

  static final miraclePrimaryButton = miracleField(
    'miracle.primary_button',
    'Primary mouse button',
    section: 'General',
    description:
        'Which physical button miracle\'s pointer bindings count as the '
        'primary one. Set by plugins rather than by the configuration '
        'file, so it is not written when you save.',
    tags: const ['mouse', 'button', 'click', 'left', 'right', 'pointer'],
  );

  static final miracleBackAndForth = miracleField(
    'miracle.workspace_back_and_forth',
    'Switch back and forth',
    section: 'General',
    description:
        'Selecting the workspace you are already on returns you to the '
        'previous one.',
    tags: const ['workspace', 'toggle', 'previous', 'switch', 'desktop'],
  );

  static final miracleResizeJump = miracleField(
    'miracle.resize_jump',
    'Resize step',
    section: 'General',
    description:
        'How many pixels one press of a resize binding moves a window '
        'edge by.',
    tags: const ['resize', 'pixels', 'step', 'jump', 'keyboard', 'window'],
  );

  static final miracleBackgroundColor = miracleField(
    'miracle.background_color',
    'Background colour',
    section: 'General',
    description:
        'The colour the compositor clears the screen to, behind every '
        'window and behind the wallpaper. Always opaque.',
    tags: const [
      'colour', 'color', 'clear', 'desktop', 'wallpaper',
      'backdrop',
    ],
  );

  static final miracleInnerGapsX = miracleField(
    'miracle.inner_gaps_x',
    'Inner gap, horizontal',
    section: 'Gaps & Borders',
    description:
        'The horizontal space left between two windows sitting side by '
        'side.',
    tags: const ['gap', 'spacing', 'tiling', 'padding', 'window', 'margin'],
  );

  static final miracleInnerGapsY = miracleField(
    'miracle.inner_gaps_y',
    'Inner gap, vertical',
    section: 'Gaps & Borders',
    description:
        'The vertical space left between two windows stacked one above '
        'the other.',
    tags: const ['gap', 'spacing', 'tiling', 'padding', 'window', 'margin'],
  );

  static final miracleOuterGapsX = miracleField(
    'miracle.outer_gaps_x',
    'Outer gap, horizontal',
    section: 'Gaps & Borders',
    description:
        'The space left between the tiled windows and the left and '
        'right screen edges.',
    tags: const ['gap', 'spacing', 'tiling', 'edge', 'screen', 'margin'],
  );

  static final miracleOuterGapsY = miracleField(
    'miracle.outer_gaps_y',
    'Outer gap, vertical',
    section: 'Gaps & Borders',
    description:
        'The space left between the tiled windows and the top and '
        'bottom screen edges.',
    tags: const ['gap', 'spacing', 'tiling', 'edge', 'screen', 'margin'],
  );

  static final miracleBorderSize = miracleField(
    'miracle.border.size',
    'Border thickness',
    section: 'Gaps & Borders',
    description:
        'How thick a line miracle draws around each window. Zero draws '
        'none.',
    tags: const ['border', 'outline', 'width', 'frame', 'window'],
  );

  static final miracleBorderRadius = miracleField(
    'miracle.border.radius',
    'Border corner radius',
    section: 'Gaps & Borders',
    description:
        'How far the corners of a window\'s border are rounded.',
    tags: const ['border', 'rounded', 'corners', 'radius', 'window'],
  );

  static final miracleBorderFocusColor = miracleField(
    'miracle.border.focus_color',
    'Focused border colour',
    section: 'Gaps & Borders',
    description:
        'The colour of the border around the window that currently has '
        'focus.',
    tags: const ['border', 'colour', 'color', 'active', 'focus', 'highlight'],
  );

  static final miracleBorderColor = miracleField(
    'miracle.border.color',
    'Unfocused border colour',
    section: 'Gaps & Borders',
    description:
        'The colour of the border around every window that does not '
        'have focus.',
    tags: const ['border', 'colour', 'color', 'inactive', 'unfocused'],
  );

  static final miracleAnimationsEnabled = miracleField(
    'miracle.animations_enabled',
    'Animations',
    section: 'Animations',
    description:
        'Whether miracle animates anything at all. Off means every '
        'window appears, moves and disappears instantly.',
    tags: const [
      'animation', 'motion', 'effects', 'transition', 'reduce',
      'performance',
    ],
  );

  static final miracleAnimatedEvents = miracleField(
    '',
    'Animated events',
    section: 'Animations',
    description:
        'The animation each window and workspace event plays: how long '
        'it runs, and which movements and fades are combined into it.',
    tags: const [
      'animation', 'easing', 'curve', 'slide', 'fade', 'grow',
      'shrink', 'duration', 'event',
    ],
  );

  static final miracleMouseHandedness = miracleField(
    'miracle.mouse.handedness',
    'Handedness',
    section: 'Mouse',
    description:
        'Whether the mouse is set up for a right hand or a left one.',
    tags: const ['left', 'right', 'hand', 'buttons', 'swap', 'southpaw'],
  );

  static final miracleMouseAcceleration = miracleField(
    'miracle.mouse.acceleration',
    'Pointer acceleration',
    section: 'Mouse',
    description:
        'How pointer movement is filtered: flat, or adaptive to how '
        'fast you move.',
    tags: const [
      'acceleration', 'profile', 'pointer', 'speed', 'flat',
      'adaptive',
    ],
  );

  static final miracleMouseAccelerationBias = miracleField(
    'miracle.mouse.acceleration_bias',
    'Acceleration bias',
    section: 'Mouse',
    description:
        'How strongly pointer movement is accelerated, from -1 '
        '(slowest) through 0 (the device\'s own speed) to 1.',
    tags: const ['acceleration', 'sensitivity', 'speed', 'pointer', 'bias'],
  );

  static final miracleMouseVscroll = miracleField(
    'miracle.mouse.vscroll_speed',
    'Vertical scroll speed',
    section: 'Mouse',
    description:
        'A multiplier on how far one notch of the wheel scrolls up or '
        'down. 1 leaves the device alone.',
    tags: const ['scroll', 'wheel', 'speed', 'vertical', 'multiplier'],
  );

  static final miracleMouseHscroll = miracleField(
    'miracle.mouse.hscroll_speed',
    'Horizontal scroll speed',
    section: 'Mouse',
    description:
        'A multiplier on how far one notch of horizontal scrolling '
        'moves. 1 leaves the device alone.',
    tags: const ['scroll', 'wheel', 'speed', 'horizontal', 'multiplier'],
  );

  static final miracleCursorScale = miracleField(
    'miracle.cursor.scale',
    'Cursor size',
    section: 'Mouse',
    description:
        'How large the pointer is drawn, as a multiple of its natural '
        'size.',
    tags: const ['cursor', 'pointer', 'size', 'scale', 'bigger', 'larger'],
  );

  static final miracleCursorFocusMode = miracleField(
    'miracle.cursor.focus_mode',
    'Focus follows',
    section: 'Mouse',
    description:
        'Whether moving the pointer over a window focuses it, or '
        'whether you have to click.',
    tags: const ['focus', 'hover', 'click', 'sloppy', 'follows', 'mouse'],
  );

  static final miracleDragAndDrop = miracleField(
    'miracle.drag_and_drop.enabled',
    'Drag windows',
    section: 'Mouse',
    description:
        'Whether a window can be picked up and moved with the pointer '
        'at all.',
    tags: const ['drag', 'drop', 'move', 'window', 'pointer', 'mouse'],
  );

  static final miracleDragModifiers = miracleField(
    'miracle.drag_and_drop.modifiers',
    'Drag modifiers',
    section: 'Mouse',
    description:
        'The modifiers that must all be held down before a drag starts. '
        'With none chosen, a bare drag on a window moves it.',
    tags: const ['drag', 'modifier', 'super', 'alt', 'ctrl', 'shift', 'move'],
  );

  static final miracleTouchpadDisableTyping = miracleField(
    'miracle.touchpad.disable_while_typing',
    'Disable while typing',
    section: 'Touchpad',
    description:
        'Ignores the touchpad for a moment after each keystroke, so a '
        'palm cannot move the pointer mid-sentence.',
    tags: const ['palm', 'rejection', 'typing', 'keyboard', 'accidental'],
  );

  static final miracleTouchpadDisableMouse = miracleField(
    'miracle.touchpad.disable_with_external_mouse',
    'Disable with a mouse plugged in',
    section: 'Touchpad',
    description:
        'Turns the touchpad off entirely whenever an external mouse is '
        'connected.',
    tags: const ['external', 'mouse', 'usb', 'disable', 'laptop'],
  );

  static final miracleTouchpadTapToClick = miracleField(
    'miracle.touchpad.tap_to_click',
    'Tap to click',
    section: 'Touchpad',
    description:
        'A tap on the touchpad counts as a click, without pressing it '
        'down.',
    tags: const ['tap', 'click', 'touch', 'gesture'],
  );

  static final miracleTouchpadMiddleEmulation = miracleField(
    'miracle.touchpad.middle_mouse_button_emulation',
    'Middle-click emulation',
    section: 'Touchpad',
    description:
        'Pressing the left and right buttons together counts as a '
        'middle click.',
    tags: const ['middle', 'button', 'emulation', 'paste', 'three'],
  );

  static final miracleTouchpadClickMode = miracleField(
    'miracle.touchpad.click_mode',
    'Click mode',
    section: 'Touchpad',
    description:
        'How the touchpad decides which button a press is: by which '
        'area you pressed, or by how many fingers were down.',
    tags: const ['click', 'button', 'area', 'finger', 'count', 'right click'],
  );

  static final miracleTouchpadScrollMode = miracleField(
    'miracle.touchpad.scroll_mode',
    'Scroll mode',
    section: 'Touchpad',
    description:
        'How the touchpad scrolls: two fingers, along an edge, or while '
        'a button is held.',
    tags: const ['scroll', 'two finger', 'edge', 'button', 'gesture'],
  );

  static final miracleTouchpadAccelerationBias = miracleField(
    'miracle.touchpad.acceleration_bias',
    'Acceleration bias',
    section: 'Touchpad',
    description:
        'How strongly touchpad movement is accelerated, from -1 '
        '(slowest) through 0 (the device\'s own speed) to 1.',
    tags: const ['acceleration', 'sensitivity', 'speed', 'pointer', 'bias'],
  );

  static final miracleTouchpadVscroll = miracleField(
    'miracle.touchpad.vscroll_speed',
    'Vertical scroll speed',
    section: 'Touchpad',
    description:
        'A multiplier on how far a vertical scroll gesture moves the '
        'page. 1 leaves the device alone.',
    tags: const ['scroll', 'speed', 'vertical', 'multiplier', 'gesture'],
  );

  static final miracleTouchpadHscroll = miracleField(
    'miracle.touchpad.hscroll_speed',
    'Horizontal scroll speed',
    section: 'Touchpad',
    description:
        'A multiplier on how far a horizontal scroll gesture moves the '
        'page. 1 leaves the device alone.',
    tags: const ['scroll', 'speed', 'horizontal', 'multiplier', 'gesture'],
  );

  static final miracleKeymapEnabled = miracleField(
    'miracle.keymap.enabled',
    'Set the keyboard layout',
    section: 'Keyboard',
    description:
        'Whether miracle applies a layout of its own. Off leaves the '
        'system default in place.',
    tags: const ['keymap', 'layout', 'xkb', 'language', 'default'],
  );

  static final miracleKeymapLanguage = miracleField(
    'miracle.keymap.language',
    'Layout',
    section: 'Keyboard',
    description:
        'The XKB layout code miracle applies, e.g. `us`, `de`, `fr`.',
    tags: const [
      'keymap', 'xkb', 'language', 'country', 'us', 'de', 'fr',
      'layout',
    ],
  );

  static final miracleKeymapVariant = miracleField(
    'miracle.keymap.variant',
    'Variant',
    section: 'Keyboard',
    description:
        'The XKB variant of the layout, e.g. `dvorak` or `colemak`. '
        'Empty for the layout\'s default.',
    tags: const ['keymap', 'xkb', 'variant', 'dvorak', 'colemak', 'intl'],
  );

  static final miracleKeymapOptions = miracleField(
    'miracle.keymap.options',
    'XKB options',
    section: 'Keyboard',
    description:
        'Extra XKB options applied on top of the layout — the strings '
        'setxkbmap takes, e.g. `caps:swapescape` or `compose:ralt`.',
    tags: const [
      'xkb', 'option', 'caps', 'escape', 'compose', 'terminate',
      'swap',
    ],
  );

  static final miracleKeyRepeatDelay = miracleField(
    'miracle.key_repeat_delay',
    'Repeat delay',
    section: 'Keyboard',
    description:
        'How long a key must be held before it starts repeating, in '
        'milliseconds.',
    tags: const ['repeat', 'delay', 'hold', 'keyboard', 'milliseconds'],
  );

  static final miracleKeyRepeatRate = miracleField(
    'miracle.key_repeat_rate',
    'Repeat rate',
    section: 'Keyboard',
    description:
        'How many times a second a held key repeats.',
    tags: const ['repeat', 'rate', 'speed', 'keyboard', 'characters'],
  );

  static final miracleMagnifierEnabled = miracleField(
    'miracle.magnifier.enabled',
    'Magnifier',
    section: 'Accessibility',
    description:
        'Whether the screen magnifier can be turned on.',
    tags: const [
      'zoom', 'magnify', 'accessibility', 'vision', 'low vision',
      'loupe',
    ],
  );

  static final miracleMagnifierScale = miracleField(
    'miracle.magnifier.scale',
    'Magnification',
    section: 'Accessibility',
    description:
        'How far the magnifier zooms in.',
    tags: const ['zoom', 'magnify', 'scale', 'accessibility'],
  );

  static final miracleMagnifierScaleIncrement = miracleField(
    'miracle.magnifier.scale_increment',
    'Magnification step',
    section: 'Accessibility',
    description:
        'How much one press of a zoom binding changes the magnification '
        'by.',
    tags: const ['zoom', 'magnify', 'step', 'increment', 'keybind'],
  );

  static final miracleMagnifierWidth = miracleField(
    'miracle.magnifier.width',
    'Magnifier width',
    section: 'Accessibility',
    description:
        'The magnifier window\'s width, in pixels.',
    tags: const ['zoom', 'magnify', 'size', 'width', 'pixels'],
  );

  static final miracleMagnifierHeight = miracleField(
    'miracle.magnifier.height',
    'Magnifier height',
    section: 'Accessibility',
    description:
        'The magnifier window\'s height, in pixels.',
    tags: const ['zoom', 'magnify', 'size', 'height', 'pixels'],
  );

  static final miracleMagnifierSizeIncrement = miracleField(
    'miracle.magnifier.size_increment',
    'Magnifier size step',
    section: 'Accessibility',
    description:
        'How many pixels one press of a resize binding changes the '
        'magnifier by.',
    tags: const ['zoom', 'magnify', 'size', 'step', 'increment'],
  );

  static final miracleHoverClickEnabled = miracleField(
    'miracle.hover_click.enabled',
    'Hover click',
    section: 'Accessibility',
    description:
        'Clicks by resting the pointer still, for anybody who cannot '
        'press a button.',
    tags: const ['dwell', 'hover', 'click', 'accessibility', 'rest', 'motor'],
  );

  static final miracleHoverClickDuration = miracleField(
    'miracle.hover_click.hover_duration',
    'Hover time',
    section: 'Accessibility',
    description:
        'How long the pointer must rest before the click is dispatched, '
        'in milliseconds.',
    tags: const ['dwell', 'hover', 'delay', 'duration', 'milliseconds'],
  );

  static final miracleHoverClickCancel = miracleField(
    'miracle.hover_click.cancel_displacement_threshold',
    'Cancel distance',
    section: 'Accessibility',
    description:
        'How far the pointer may drift, in pixels, before a pending '
        'hover click is cancelled.',
    tags: const ['dwell', 'hover', 'cancel', 'drift', 'pixels', 'threshold'],
  );

  static final miracleHoverClickReclick = miracleField(
    'miracle.hover_click.reclick_displacement_threshold',
    'Re-click distance',
    section: 'Accessibility',
    description:
        'How far the pointer must move, in pixels, before it will '
        'hover-click again.',
    tags: const [
      'dwell', 'hover', 'repeat', 'distance', 'pixels',
      'threshold',
    ],
  );

  static final miracleSecondaryClickEnabled = miracleField(
    'miracle.simulated_secondary_click.enabled',
    'Hold to right-click',
    section: 'Accessibility',
    description:
        'Holding the primary button down counts as a right click.',
    tags: const [
      'right click', 'secondary', 'hold', 'long press',
      'accessibility',
    ],
  );

  static final miracleSecondaryClickHold = miracleField(
    'miracle.simulated_secondary_click.hold_duration',
    'Hold time',
    section: 'Accessibility',
    description:
        'How long the button must be held before the right click fires, '
        'in milliseconds.',
    tags: const [
      'right click', 'secondary', 'hold', 'duration',
      'milliseconds',
    ],
  );

  static final miracleSecondaryClickThreshold = miracleField(
    'miracle.simulated_secondary_click.displacement_threshold',
    'Hold cancel distance',
    section: 'Accessibility',
    description:
        'How far the pointer may drift, in pixels, before the pending '
        'right click is cancelled.',
    tags: const [
      'right click', 'secondary', 'drift', 'cancel', 'pixels',
      'threshold',
    ],
  );

  static final miracleSlowKeysEnabled = miracleField(
    'miracle.slow_keys.enabled',
    'Slow keys',
    section: 'Accessibility',
    description:
        'Ignores a key unless it is held down long enough, so a brushed '
        'key does nothing.',
    tags: const [
      'slow', 'keys', 'accessibility', 'tremor', 'accidental',
      'hold',
    ],
  );

  static final miracleSlowKeysDuration = miracleField(
    'miracle.slow_keys.hold_duration',
    'Slow keys hold time',
    section: 'Accessibility',
    description:
        'How long a key must be held before it registers, in '
        'milliseconds.',
    tags: const ['slow', 'keys', 'hold', 'duration', 'milliseconds'],
  );

  static final miracleStickyKeysEnabled = miracleField(
    'miracle.sticky_keys.enabled',
    'Sticky keys',
    section: 'Accessibility',
    description:
        'Latches a modifier when it is pressed, so a shortcut can be '
        'typed one key at a time.',
    tags: const ['sticky', 'modifier', 'latch', 'accessibility', 'one handed'],
  );

  static final miracleStickyKeysDisable = miracleField(
    'miracle.sticky_keys.disable_on_two_keys',
    'Release on two keys',
    section: 'Accessibility',
    description:
        'Pressing two modifiers together turns sticky keys off until '
        'every key is released.',
    tags: const ['sticky', 'modifier', 'disable', 'two', 'together'],
  );

  static final miracleOutputFilterShader = miracleField(
    'miracle.output_filter.shader_path',
    'Output shader',
    section: 'Accessibility',
    description:
        'A shader run over the whole screen — a colour-blindness '
        'filter, a night tint. Empty for none.',
    tags: const [
      'shader', 'filter', 'colour', 'color', 'blind', 'invert',
      'grayscale', 'night',
    ],
  );

  static final miracleCustomBindings = miracleField(
    '',
    'Custom key bindings',
    section: 'Key Bindings',
    description:
        'Your own shortcuts: a key, the modifiers held with it, and the '
        'shell command it runs.',
    tags: const [
      'keybind', 'shortcut', 'hotkey', 'command', 'bind', 'exec',
      'launch',
    ],
  );

  static final miracleBuiltInOverrides = miracleField(
    '',
    'Built-in command overrides',
    section: 'Key Bindings',
    description:
        'Rebindings of miracle\'s own commands — closing a window, '
        'switching workspace, reloading the configuration.',
    tags: const [
      'keybind', 'shortcut', 'hotkey', 'override', 'rebind',
      'default', 'workspace',
    ],
  );

  static final miracleStartupApps = miracleField(
    '',
    'Startup applications',
    section: 'Startup',
    description:
        'The programs miracle launches once the compositor is ready, '
        'and what it does if one of them exits.',
    tags: const [
      'autostart', 'launch', 'startup', 'boot', 'login', 'restart',
      'systemd',
    ],
  );

  static final miracleEnvironmentVariables = miracleField(
    '',
    'Environment variables',
    section: 'Startup',
    description:
        'The variables miracle sets for every application it launches.',
    tags: const [
      'environment', 'variable', 'env', 'export', 'toolkit',
      'scale',
    ],
  );

  static final miracleWorkspaces = miracleField(
    '',
    'Workspaces',
    section: 'Workspaces',
    description:
        'Per-workspace settings, matched to a workspace by its number '
        'or by its name.',
    tags: const ['workspace', 'desktop', 'name', 'number', 'label'],
  );

  static final miracleIncludes = miracleField(
    '',
    'Included files',
    section: 'Includes & Plugins',
    description:
        'Other configuration files merged into this one, so a '
        'configuration can be split up.',
    tags: const ['include', 'import', 'merge', 'file', 'split', 'fragment'],
  );

  static final miraclePlugins = miracleField(
    '',
    'Plugins',
    section: 'Includes & Plugins',
    description:
        'The shared objects miracle loads at startup to extend the '
        'compositor.',
    tags: const [
      'plugin', 'extension', 'shared object', 'so', 'load',
      'addon',
    ],
  );

  /// The title of each module's page in Modules, by its
  /// `[modules.<key>]` config key.
  ///
  /// Here rather than in `modules.dart` because a module row's search result
  /// names its page — "Shell › Modules › Clock" — and this file imports
  /// no page. `modules.dart` reads its page titles from this table, so the two
  /// cannot disagree.
  static const Map<String, String> moduleTitles = {
    'workspaces': 'Workspaces',
    'weather': 'Weather',
    'battery': 'Battery',
    'clock': 'Clock',
    'media_player': 'Media player',
    'system_tray': 'System tray',
    'dock': 'Dock',
    'system_monitor': 'System monitor',
    'network': 'Network',
    'notifications': 'Notifications',
    'github': 'GitHub',
    'stocks': 'Stock market',
    'clipboard': 'Clipboard',
    'screenshot': 'Screenshot',
    'screen_recorder': 'Screen recorder',
  };

  /// A row on one module's page. The page is the id's middle segment — the
  /// `[modules.<key>]` the row writes — so a row cannot be routed to another
  /// module's page than the one whose config it edits.
  /// One of a docked panel's `animation*` rows, which the notification panel
  /// and the clipboard history carry alike under `[modules.<module>]`.
  static SettingsField _flyout(
    String module,
    String key,
    String label,
    String description,
    List<String> tags,
  ) =>
      _module('modules.$module.$key', label, description, tags);

  static SettingsField _module(
    String id,
    String label,
    String description,
    List<String> tags,
  ) {
    final key = id.split('.')[1];
    return SettingsField(
      id: id,
      label: label,
      section: 'Shell › $kModuleSettingsCategory › ${moduleTitles[key] ?? key}',
      route: SettingsRoute.module(key),
      description: description,
      // The module's own name is always among the tags, because the page
      // title is what a user reads the row under and it is nowhere in the
      // label: "Show date" says nothing about a clock, and "Icon size" is four
      // different rows.
      tags: tags,
    );
  }

  /// Every entry, in the order the panes present them.
  ///
  /// Assembled here rather than concatenated from the pages, so nothing in this
  /// file imports a widget and the whole index stays testable without one.
  static final List<SettingsField> all = [
    themePicker,
    themeName,
    font,
    iconPack,
    fontSize,
    themeWallpaper,
    panelGradient,
    panelMargin,
    panelRadius,
    panelCorners,
    panelJoinRadius,
    panelJoin,
    panelSquareFlushCorners,
    panelBorderWidth,
    panelSections,
    panelSectionGradient,
    panelSectionRadius,
    panelSectionPadding,
    panelSectionBorderWidth,
    popupRadius,
    popupGap,
    popupAttachRadius,
    popupBorderWidth,
    dockedPanelPadding,
    popupShadowBlur,
    popupShadowSpread,
    popupShadowOffsetX,
    popupShadowOffsetY,
    popupAnimation,
    popupAnimationDuration,
    overlayRadius,
    panelTexture,
    panelEndTexture,
    panelEndLength,
    panelBevel,
    panelImage,
    panelFoliage,
    foliageDensity,
    panelOverhang,
    popupTexture,
    popupBorderTexture,
    popupImage,
    popupRoots,
    windowDecor,
    windowDecorReach,
    windowDecorGrowth,
    for (final colour in themeColors) colour.field,
    ...moduleFields,
    panelHeight,
    panelPaddingHorizontal,
    panelAnchor,
    panelLayer,
    panelModules,
    backgroundWallpapers,
    backgroundFit,
    backgroundIntervalMinutes,
    backgroundTransition,
    backgroundTransitionDuration,
    desktopEnabled,
    desktopCellWidth,
    desktopCellHeight,
    desktopSpacing,
    desktopPadding,
    desktopIconSize,
    desktopShowLabels,
    desktopItems,
    newsSources,
    newsRefreshMinutes,
    lockBackground,
    lockFit,
    lockShowUsername,
    lockBlurSigma,
    osdVolumeSound,
    osdVolumeSoundVolume,
    powerKeyAction,
    powerInhibitLogind,
    calendarWeekStart,
    googleCalendars,
    googleRefreshMinutes,
    calendarFiles,
    caldavCalendars,
    caldavShowInCalendar,
    caldavRefreshMinutes,
    googleAccount,
    caldavAccount,
    githubAccount,
    gitlabAccount,
    codeReviewStaleDays,
    codeStaleDays,
    codeIssueStaleDays,
    codeShippedDays,
    codeRefreshMinutes,
    ..._hardware,
    powerPane,
    ...powerFields,
    defaultAppsPane,
    ...defaultAppFields,
    ...miracleFields,
  ];

  /// Every Window Manager row, in the order the pane renders them.
  ///
  /// Split out for the same reason [moduleFields] is: it is the one block of
  /// the index that belongs to another program's configuration file, and
  /// `test/settings_search_test.dart` checks its ids and its categories against
  /// that pane rather than against the Shell one.
  static final List<SettingsField> miracleFields = [
    miracleTerminal,
    miracleActionKey,
    miracleMoveModifier,
    miraclePrimaryButton,
    miracleBackAndForth,
    miracleResizeJump,
    miracleBackgroundColor,
    miracleInnerGapsX,
    miracleInnerGapsY,
    miracleOuterGapsX,
    miracleOuterGapsY,
    miracleBorderSize,
    miracleBorderRadius,
    miracleBorderFocusColor,
    miracleBorderColor,
    miracleAnimationsEnabled,
    miracleAnimatedEvents,
    miracleMouseHandedness,
    miracleMouseAcceleration,
    miracleMouseAccelerationBias,
    miracleMouseVscroll,
    miracleMouseHscroll,
    miracleCursorScale,
    miracleCursorFocusMode,
    miracleDragAndDrop,
    miracleDragModifiers,
    miracleTouchpadDisableTyping,
    miracleTouchpadDisableMouse,
    miracleTouchpadTapToClick,
    miracleTouchpadMiddleEmulation,
    miracleTouchpadClickMode,
    miracleTouchpadScrollMode,
    miracleTouchpadAccelerationBias,
    miracleTouchpadVscroll,
    miracleTouchpadHscroll,
    miracleKeymapEnabled,
    miracleKeymapLanguage,
    miracleKeymapVariant,
    miracleKeymapOptions,
    miracleKeyRepeatDelay,
    miracleKeyRepeatRate,
    miracleMagnifierEnabled,
    miracleMagnifierScale,
    miracleMagnifierScaleIncrement,
    miracleMagnifierWidth,
    miracleMagnifierHeight,
    miracleMagnifierSizeIncrement,
    miracleHoverClickEnabled,
    miracleHoverClickDuration,
    miracleHoverClickCancel,
    miracleHoverClickReclick,
    miracleSecondaryClickEnabled,
    miracleSecondaryClickHold,
    miracleSecondaryClickThreshold,
    miracleSlowKeysEnabled,
    miracleSlowKeysDuration,
    miracleStickyKeysEnabled,
    miracleStickyKeysDisable,
    miracleOutputFilterShader,
    miracleCustomBindings,
    miracleBuiltInOverrides,
    miracleStartupApps,
    miracleEnvironmentVariables,
    miracleWorkspaces,
    miracleIncludes,
    miraclePlugins,
  ];

  /// Every `[modules.*]` row, in the order `modules.dart` renders them.
  ///
  /// Split out because that file builds its table *from* this one — the
  /// setting's config path is its id, split on the dots, and its page is the
  /// middle segment. `test/settings_search_test.dart` holds the two to the same
  /// rows, so a row added to a page cannot be left out of the search.
  static final List<SettingsField> moduleFields = [
    workspacesShowLabels,
    workspacesShowAppIcons,
    workspacesSelectedAppsOnly,
    workspacesIconSize,
    workspacesMaxIcons,
    workspacesFlashUrgent,
    workspacesUrgentFlashSeconds,
    workspacesShowPolicyToggle,
    weatherLocation,
    weatherUnit,
    weatherRefreshMinutes,
    batteryPollSeconds,
    clockShowWeekday,
    clockShowDate,
    clockShowYear,
    clockShowWeekNumber,
    clockShowTime,
    clockShowSeconds,
    clockHourFormat,
    clockTimerSound,
    clockTimerVolume,
    mediaPlayerMaxTextWidth,
    systemTrayIconSize,
    systemTrayCollapsedOverlap,
    systemTrayExpandedSpacing,
    systemTrayHiddenItems,
    dockIconSize,
    dockShowAppDirectory,
    dockApps,
    systemMonitorPollSeconds,
    systemMonitorTempUnit,
    systemMonitorHistorySamples,
    systemMonitorCpuPercentMode,
    systemMonitorShowKernelThreads,
    systemMonitorConfirmKill,
    networkPollSeconds,
    notificationsSide,
    notificationsWidth,
    notificationsAnimation,
    notificationsAnimationCurve,
    notificationsAnimationDuration,
    notificationsAnimationExitRatio,
    notificationsAnimationTravel,
    notificationsAnimationFade,
    notificationsSound,
    notificationsSoundVolume,
    githubRefreshSeconds,
    githubShowCount,
    githubParticipatingOnly,
    githubIncludeRead,
    githubMarkReadOnOpen,
    stocksSymbols,
    stocksRefreshSeconds,
    stocksScroll,
    stocksScrollSpeed,
    stocksWidth,
    clipboardSide,
    clipboardWidth,
    clipboardAnimation,
    clipboardAnimationCurve,
    clipboardAnimationDuration,
    clipboardAnimationExitRatio,
    clipboardAnimationTravel,
    clipboardAnimationFade,
    clipboardMaxEntries,
    clipboardPersist,
    clipboardMaxItemMb,
    screenshotDirectory,
    screenshotCopyToClipboard,
    screenshotDelaySeconds,
    screenshotShowCursor,
    screenshotShutterSound,
    screenshotShutterVolume,
    recorderDirectory,
    recorderContainer,
    recorderFps,
    recorderQuality,
    recorderShowCursor,
  ];

  /// [all], folded to lower case once.
  ///
  /// Lazy, so a shell whose user never opens the settings overlay builds none
  /// of it — `world_cities.dart`'s trick, which is `SearchableApp`'s.
  static final List<SearchableSetting> searchable = [
    for (final field in all) SearchableSetting(field),
  ];

  /// [searchable] without the Window Manager pane, which is greyed out on any
  /// compositor that is not miracle-wm — a result would jump into a pane the
  /// sidebar will not open.
  static final List<SearchableSetting> searchableWithoutMiracle = [
    for (final setting in searchable)
      if (setting.field.route.category != 'miracle') setting,
  ];
}
