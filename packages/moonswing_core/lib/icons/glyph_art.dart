/// A glyph that is *drawn* rather than set from a font: a few inked paths on
/// a 24-unit grid.
///
/// Every other icon pack is a font, and a font glyph is one shape in one
/// colour. The shell's own packs want more than that — a candy-cane arrow is
/// a stick *and* its stripes, a bell is a bell with holly on it — so a drawn
/// glyph is a short list of [Ink]s, each a path in SVG path syntax with a
/// [InkTone] saying which colour it is: the one the call site asked for, or
/// one of the pack's own trimmings.
///
/// **The call site's colour still carries the icon.** The body of every glyph
/// is [InkTone.main], so "this one is active", "this one is disabled" and
/// "this one is an error" read exactly as they do under a font; the trimmings
/// are small, and they keep the call site's *opacity* even though they keep
/// their own hue.
///
/// Pure — no Flutter, no `dart:ui` — so a pack's table is a plain unit test:
/// every path can be walked for syntax and bounds without a canvas. The
/// pixels are `glyph_art_painter.dart`'s.
library;

/// The side of the grid every [Ink] is drawn on, as in Lucide and Material
/// Symbols: a path is authored in 0…24 and scaled to the icon's box.
const double kGlyphGrid = 24.0;

/// Which colour an [Ink] is drawn in.
enum InkTone {
  /// The colour the call site passed — the icon's own. Everything that makes
  /// the glyph *mean* what it means is in this tone.
  main,

  /// Snow, fur trim, icing: white.
  snow,

  /// Berries, ribbon, a Santa hat: red.
  berry,

  /// Holly and fir: green.
  holly,

  /// Stars, bells' clappers, candlelight: gold.
  gold,

  /// Ice and frost: a pale blue.
  ice,
}

/// How an [Ink]'s path is put down.
enum InkStyle {
  /// A line of [Ink.width], with round caps and joins.
  stroke,

  /// The path's interior.
  fill,

  /// A candy cane: a [stroke] in the ink's tone with stripes across it, in
  /// [InkTone.berry] — or in [InkTone.snow] where the stick itself is red.
  /// What every arrow, chevron, tick and cross is drawn in.
  candy,
}

/// One path of a drawn glyph.
class Ink {
  /// [d] as a line [width] grid units thick.
  const Ink(
    this.d, {
    this.tone = InkTone.main,
    this.width = 2.0,
    this.dx = 0.0,
    this.dy = 0.0,
    this.scale = 1.0,
    this.turn = 0.0,
  }) : style = InkStyle.stroke;

  /// [d] filled.
  const Ink.fill(
    this.d, {
    this.tone = InkTone.main,
    this.dx = 0.0,
    this.dy = 0.0,
    this.scale = 1.0,
    this.turn = 0.0,
  })  : style = InkStyle.fill,
        width = 0.0;

  /// [d] as a candy cane [width] grid units thick.
  const Ink.candy(
    this.d, {
    this.tone = InkTone.main,
    this.width = 2.4,
    this.dx = 0.0,
    this.dy = 0.0,
    this.scale = 1.0,
    this.turn = 0.0,
  }) : style = InkStyle.candy;

  /// The path, in SVG path syntax (`M`, `L`, `H`, `V`, `C`, `S`, `Q`, `T`,
  /// `A`, `Z` and their relative forms), on the [kGlyphGrid] grid.
  final String d;

  final InkTone tone;
  final InkStyle style;

  /// The line's thickness in grid units; unread by a [InkStyle.fill].
  final double width;

  /// Where a motif is put: the path is scaled by [scale] and turned by [turn]
  /// degrees clockwise about the grid's origin, then moved by ([dx], [dy]).
  /// How one sprig of holly, drawn once about the origin, is pinned to the
  /// corner of twenty glyphs. A line's [width] is scaled with it.
  final double dx;
  final double dy;
  final double scale;
  final double turn;
}

/// A drawn glyph: its [inks], bottom layer first.
class GlyphArt {
  const GlyphArt(this.inks);

  final List<Ink> inks;
}
