/// What a themed surface is *made of*, and what grows on it.
///
/// A colour says what a surface looks like from across the room; a material
/// says what it looks like up close — grain, joints, fissures, a moss bed. The
/// two are separate keys because they are separate decisions: `forest` paints
/// its bar a near-black green and then lays a timber beam over it, and the
/// same oak would read just as well over a lighter palette.
///
/// Pure — no Flutter, no `dart:ui` — for `popup_effect.dart`'s reason: the
/// theme parser and the settings pickers read these tables, and a plain unit
/// test pins them. The pixels are `lib/decor/`'s.
library;

/// One procedural material a bar, a bar's ends, a popup card or a popup's rim
/// can be painted in.
///
/// Every member is *arithmetic*: a tile drawn once from a seeded generator and
/// cached as an image, never an asset — the rule the shipped themes, sounds and
/// emoji table already keep, since nothing in the shell resolves a path inside
/// the bundle. A theme that wants a real photograph names a file instead
/// (`panel_image`, `popup_image`), which wins over the material once it loads.
enum SurfaceMaterial {
  /// Nothing: the surface is its colour alone, exactly as before materials
  /// existed. The default for every key, so a theme spelling none of them is
  /// painted byte-for-byte as it was.
  none('none', 'None', 'No texture; the surface is its colour alone.'),

  /// Planks, with their grain running the length of the surface, knots the
  /// grain bends around, and a seam where one board butts the next.
  wood('wood', 'Wood',
      'Timber planks: grain running the length of the surface, knots, seams.'),

  /// Fitted stones — rounded, irregular, each one shaded as a lump rather than
  /// a flat tile — in a dark mortar bed, with moss in the joints.
  stone('stone', 'Stone',
      'Fitted, rounded stones in a dark mortar bed, with moss in the joints.'),

  /// Tree bark: deep fissures between raised ridges that run *along* the
  /// trunk, crossed by the odd crack and spotted with lichen.
  bark('bark', 'Bark',
      'Ridged bark with deep fissures running along the trunk, and lichen.'),

  /// A soft bed of moss: thousands of fine tufts, with no edges anywhere in it.
  moss('moss', 'Moss', 'A soft bed of fine moss, with no edges in it.'),

  /// Fallen leaves: maple, oak and beech heaped three deep, each one turned a
  /// little way round the tint's hue — redder, more golden, browner — veined,
  /// spotted and casting its own shadow on the ones beneath, with the odd twig
  /// among them. What `autumn`'s bar is made of.
  leaves('leaves', 'Fallen leaves',
      'A bed of fallen maple, oak and beech leaves, turned every shade of the '
          'tint.'),

  /// Living foliage seen from below: beech, ivy and fern fronds three deep,
  /// every one turned a little way round the tint's hue, veined and shadowed
  /// on the ones beneath, with dapples of sun falling through. What
  /// `forest`'s bar is made of.
  canopy('canopy', 'Canopy',
      'Layered green leaves — beech, ivy and fern — with sun dappling through.');

  const SurfaceMaterial(this.slug, this.label, this.description);

  /// How a theme file spells this material.
  final String slug;

  /// The settings UI's name for it.
  final String label;

  /// One sentence for the settings UI's dropdown.
  final String description;

  /// Whether anything is painted at all. [none] is a real off switch: no tile
  /// is generated and no painter is built.
  bool get paints => this != SurfaceMaterial.none;

  /// The material [slug] names, or null if this build has no such material —
  /// null so `ThemeConfig.fromMap` holds the fallback, as it does for every
  /// other closed set.
  static SurfaceMaterial? fromSlug(String? slug) {
    if (slug == null) return null;
    for (final m in SurfaceMaterial.values) {
      if (m.slug == slug) return m;
    }
    return null;
  }
}

/// What grows off a bar — painted foliage that hangs (or, from a bottom bar,
/// climbs) past the bar's inner edge and over whatever is behind it.
///
/// Each member is a *recipe*: how much of each plant part a bar of a given
/// length grows. The plants themselves are `lib/decor/foliage.dart`'s, and
/// which way they grow is not part of the recipe at all — it is the bar's
/// anchor, read as gravity. A top bar's vines hang, a bottom bar's ferns
/// stand up, and a side bar's tendrils leave it sideways and droop.
enum FoliageStyle {
  /// Nothing grows. The off switch, and the default.
  none('none', 'None', 'Nothing grows off the bar.'),

  /// Ivy: long vines of heart-shaped leaves, dense along the bar itself.
  ivy('ivy', 'Ivy',
      'Long trailing vines of ivy, dense where they leave the bar.'),

  /// Moss: fine hanging strands and drips, a few small leaves, no vines to
  /// speak of. The quietest recipe.
  moss('moss', 'Hanging moss',
      'Fine strands of moss and the odd small leaf — the quietest of these.'),

  /// Everything: ivy vines, hanging moss, ferns sprouting from the bar's ends,
  /// clumps of leaves along its edge and a scatter of berries and flowers in
  /// the bloom colour. What `forest` grows.
  wildwood('wildwood', 'Wildwood',
      'Vines, moss, ferns at the ends, leaf clumps along the edge, and a '
          'scatter of berries and flowers.'),

  /// Autumn: turning boughs of maple and oak gathered in a bar's two corners,
  /// with the odd leaf on its way down — or, on a bar the plants stand on,
  /// pumpkin patches along its edge. The leaves are every colour between
  /// `foliage_color`'s green and `foliage_bloom`'s orange and past it, and
  /// the pumpkins are mostly the bloom. What `autumn` grows.
  harvest('harvest', 'Harvest',
      'Turning leaves in the corners of a top or side bar, and pumpkin '
          'patches along a bottom one.'),

  /// Winter: nothing grows at all. A drift of snow lies along the bar's
  /// ground — the lower edge of a top or bottom bar, the foot of a side one —
  /// with icicles under a bar that has room beneath it, and the snow comes
  /// loose where the bar is disturbed: under the pointer, at a click, around
  /// the mouth of a menu. It falls into the overhang (or, from a bar already
  /// on the ground, is kicked up and settles), and the drift it left fills in
  /// again over a few seconds. `foliage_color` is the snow and
  /// `foliage_bloom` the shade in its hollows and the ice. What `winter`
  /// carries.
  snow('snow', 'Snow',
      'A drift of snow along the bar, with icicles under it, that falls off '
          'where the pointer disturbs it and settles back.');

  const FoliageStyle(this.slug, this.label, this.description);

  /// How a theme file spells this style.
  final String slug;

  /// The settings UI's name for it.
  final String label;

  /// One sentence for the settings UI's dropdown.
  final String description;

  /// Whether anything grows at all.
  bool get grows => this != FoliageStyle.none;

  /// Whether this style is drawn from plants — the sprigs of
  /// `lib/decor/foliage.dart` — rather than by a painter of its own, as
  /// [snow] is (`lib/decor/snow.dart`).
  bool get plants => grows && this != FoliageStyle.snow;

  /// The style [slug] names, or null when this build has none by that name.
  static FoliageStyle? fromSlug(String? slug) {
    if (slug == null) return null;
    for (final s in FoliageStyle.values) {
      if (s.slug == slug) return s;
    }
    return null;
  }
}

/// What is drawn over the session's *windows* — other programs' — by a
/// full-screen, click-through surface that follows each one's place on screen.
///
/// The shell cannot paint into another client's surface, so this is paint laid
/// over it: `lib/window_decor/` reads where the windows are from the
/// compositor (miracle's IPC; nothing is drawn under any other), and each
/// style here is a rule for what a window wears and what happens to it when
/// the window moves. Off is absent: no surface is created, no tree is read and
/// nothing wakes.
enum WindowDecor {
  /// Nothing. The off switch, and the default.
  none('none', 'None', 'Nothing is drawn over the windows.'),

  /// Ice: frost creeps in from a window's corners and edges for as long as
  /// the window stays where it is, and shatters — shards flying off and gone —
  /// the moment it moves or is resized. It only starts again once the window
  /// has come to rest. What `winter` freezes its windows in.
  ice('ice', 'Ice',
      'Frost creeps in from the edges of a window that stays put, and '
          'shatters when the window moves.');

  const WindowDecor(this.slug, this.label, this.description);

  /// How a theme file spells this style.
  final String slug;

  /// The settings UI's name for it.
  final String label;

  /// One sentence for the settings UI's dropdown.
  final String description;

  /// Whether anything is drawn at all.
  bool get paints => this != WindowDecor.none;

  /// The style [slug] names, or null when this build has none by that name.
  static WindowDecor? fromSlug(String? slug) {
    if (slug == null) return null;
    for (final s in WindowDecor.values) {
      if (s.slug == slug) return s;
    }
    return null;
  }
}
