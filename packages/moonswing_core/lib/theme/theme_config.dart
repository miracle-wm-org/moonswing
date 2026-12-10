/// The resolved palette — [ThemeConfig] — and the key table that drives its
/// parsing, serialization, and equality.
library;

import 'dart:ui';

import 'package:flutter/painting.dart' show HSLColor;
import 'package:moonswing_host/config_reader.dart';
import 'package:moonswing_core/theme/icon_pack.dart';
import 'package:moonswing_core/theme/overlay_effect.dart';
import 'package:moonswing_core/theme/panel_gradient.dart';
import 'package:moonswing_core/theme/panel_shape.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/surface_material.dart';
import 'package:moonswing_core/theme/tokens.dart';

export 'package:moonswing_core/theme/panel_shape.dart';

/// The theme selected when `config.toml` names none, and the one every
/// failure path falls back to. Matches `lib/theme/builtin_themes.dart`.
const String kDefaultThemeName = 'glassy';

/// The shipped `popup_animation_duration`, in milliseconds.
///
/// [ShellDurations.popupIn] read as a number, so a theme spelling no duration
/// plays the shell's own pace — the same guarantee `font_size` makes against
/// [ShellFontSizes.body]. A const `int` rather than the token itself because
/// `Duration.inMilliseconds` is a getter, and a field default has to be a
/// constant expression.
const int _kDefaultPopupDurationMs = 120;

/// The shipped `overlay_animation_duration`, in milliseconds.
///
/// [ShellDurations.overlayFade] read as a number, for the reason
/// [_kDefaultPopupDurationMs] is [ShellDurations.popupIn]'s: a theme spelling no
/// duration plays the shell's own pace.
const int _kDefaultOverlayDurationMs = 130;

/// The shipped `overlay_animation_exit_ratio`: a theme spelling none leaves in
/// four fifths of the time it arrived in. A dismissal is the user being done,
/// and an exit that takes as long as the entrance keeps them waiting on a card
/// they have already finished with.
const double _kDefaultOverlayExitRatio = 0.8;

/// How a theme key parses and encodes.
///
/// [color] goes through [ThemeConfig.formatColor] and its inverse; [number] is a
/// clamped double; [integer] is read as a double and rounded, so a TOML float
/// coerces; [flag] and [text] are verbatim. [iconPack], [effect],
/// [overlayEffect] and [overlayCurve] are each an enum spelled by its slug —
/// closed sets, so an unknown slug falls back like any other wrongly-typed
/// value. [panelGradient] is one too, which also reads the booleans the key
/// was spelled in before it had a third answer.
enum _ThemeKeyKind {
  color,
  number,
  integer,
  flag,
  text,
  iconPack,
  effect,
  overlayEffect,
  overlayCurve,
  material,
  foliage,
  windowDecor,
  panelGradient,
  margins,
  radii,
  corners,
}

/// One TOML theme key: its spelling, its kind, its clamp range, and where it
/// lives on a [ThemeConfig].
///
/// [ThemeConfig._keys] is the single place a key is described: `fromMap`'s parse
/// rules, `toMap`, [ThemeConfig.colorKeys], [ThemeConfig.blend], `==` and
/// `hashCode` are all derived from it. Adding a key means declaring the field,
/// giving the constructor its default, adding one row, and linking key to
/// parameter in `_fromValues`. A key
/// cannot be *partially* added — the built-in themes' round-trip test fails on
/// any row `_fromValues` forgets, and it throws on a key the table lacks.
class _ThemeKey {
  const _ThemeKey(this.key, this.kind, this.get,
      {this.min, this.max, bool? blend})
      : _blend = blend;

  final String key;
  final _ThemeKeyKind kind;

  /// Reads this key's field off a theme. Doubles as the source of the per-key
  /// default — `get(const ThemeConfig())` — so defaults are spelled once, in
  /// the constructor.
  final Object Function(ThemeConfig) get;

  /// Clamp range for the numeric kinds; see [ThemeConfig.fromMap] for why
  /// every number is clamped.
  final double? min;
  final double? max;

  final bool? _blend;

  /// Whether a theme *switch* moves this key gradually rather than at once —
  /// see [ThemeConfig.blend]. Colours do unless their row says otherwise;
  /// nothing else does unless its row says so.
  bool get blends => _blend ?? kind == _ThemeKeyKind.color;

  /// This key's value [t] of the way from [a]'s to [b]'s, for a key that
  /// [blends]; [b]'s otherwise.
  Object between(ThemeConfig a, ThemeConfig b, double t) {
    final to = get(b);
    if (!blends) return to;
    final from = get(a);
    switch (kind) {
      case _ThemeKeyKind.color:
        return Color.lerp(from as Color, to as Color, t)!;
      case _ThemeKeyKind.number:
        return lerpDouble(from as double, to as double, t)!;
      default:
        return to;
    }
  }

  /// Parses this key out of [map] with the TomlReader discipline: a
  /// wrongly-typed value costs this one key, never the theme.
  Object parse(Map<String, dynamic> map, Object fallback) {
    switch (kind) {
      case _ThemeKeyKind.color:
        return ThemeConfig._parseColor(
            map.stringOrNull(key), fallback as Color);
      case _ThemeKeyKind.number:
        return map.doubleOr(key, fallback as double, min: min, max: max);
      case _ThemeKeyKind.integer:
        // Via doubleOr so a TOML float coerces; NaN and the infinities fall
        // back inside it, which is what keeps `.round()` from throwing.
        return map
            .doubleOr(key, (fallback as int).toDouble(), min: min, max: max)
            .round();
      case _ThemeKeyKind.flag:
        return map.boolOr(key, fallback as bool);
      case _ThemeKeyKind.text:
        return map.stringOrNull(key) ?? fallback;
      case _ThemeKeyKind.iconPack:
        return IconPack.fromSlug(map.stringOrNull(key)) ?? fallback as IconPack;
      case _ThemeKeyKind.effect:
        return PopupEffect.fromSlug(map.stringOrNull(key)) ??
            fallback as PopupEffect;
      case _ThemeKeyKind.overlayEffect:
        return OverlayEffect.fromSlug(map.stringOrNull(key)) ??
            fallback as OverlayEffect;
      case _ThemeKeyKind.overlayCurve:
        return OverlayCurve.fromSlug(map.stringOrNull(key)) ??
            fallback as OverlayCurve;
      case _ThemeKeyKind.material:
        return SurfaceMaterial.fromSlug(map.stringOrNull(key)) ??
            fallback as SurfaceMaterial;
      case _ThemeKeyKind.foliage:
        return FoliageStyle.fromSlug(map.stringOrNull(key)) ??
            fallback as FoliageStyle;
      case _ThemeKeyKind.windowDecor:
        return WindowDecor.fromSlug(map.stringOrNull(key)) ??
            fallback as WindowDecor;
      case _ThemeKeyKind.panelGradient:
        return PanelGradient.fromValue(map[key]) ?? fallback as PanelGradient;
      case _ThemeKeyKind.margins:
        return PanelMargins.fromValue(
              map[key],
              fallback: fallback as PanelMargins,
              min: (min ?? 0).round(),
              max: (max ?? 256).round(),
            ) ??
            fallback;
      case _ThemeKeyKind.radii:
        return PanelRadii.fromValue(
              map[key],
              fallback: fallback as PanelRadii,
              min: min ?? 0,
              max: max ?? 64,
            ) ??
            fallback;
      case _ThemeKeyKind.corners:
        return PanelCornerChoice.fromValue(map[key]) ??
            fallback as PanelCornerChoice;
    }
  }

  /// The value as [ThemeConfig.toMap] writes it.
  Object encode(ThemeConfig theme) {
    final value = get(theme);
    switch (kind) {
      case _ThemeKeyKind.color:
        return ThemeConfig.formatColor(value as Color);
      case _ThemeKeyKind.iconPack:
        return (value as IconPack).slug;
      case _ThemeKeyKind.effect:
        return (value as PopupEffect).slug;
      case _ThemeKeyKind.overlayEffect:
        return (value as OverlayEffect).slug;
      case _ThemeKeyKind.overlayCurve:
        return (value as OverlayCurve).slug;
      case _ThemeKeyKind.material:
        return (value as SurfaceMaterial).slug;
      case _ThemeKeyKind.foliage:
        return (value as FoliageStyle).slug;
      case _ThemeKeyKind.windowDecor:
        return (value as WindowDecor).slug;
      case _ThemeKeyKind.panelGradient:
        return (value as PanelGradient).slug;
      case _ThemeKeyKind.margins:
        return (value as PanelMargins).encode();
      case _ThemeKeyKind.radii:
        return (value as PanelRadii).encode();
      case _ThemeKeyKind.corners:
        return (value as PanelCornerChoice).encode();
      default:
        return value;
    }
  }
}

/// A resolved palette.
///
/// Each theme is its own file under `~/.config/moonswing/themes/`, with
/// `config.toml` naming the active one. The file *is* this table, flat, so
/// [fromMap] parses a whole theme document. See `lib/theme/theme_store.dart`.
class ThemeConfig {
  final Color foreground;
  final Color accent;
  final Color surfaceHover;
  final Color surfacePressed;
  final Color workspaceBackground;
  final Color popupBackground;
  final Color popupForeground;
  final Color controlSurface;
  final Color sliderTrack;

  /// Secondary text: menu headers, timestamps, units, a greyed-out row.
  ///
  /// A **text** colour, and the one place a palette is most tempted to save a
  /// key by reusing [accent]. It cannot: an accent is dark enough to be filled
  /// and carry white, so on the card it is written on it lands somewhere near
  /// invisible — which is exactly where the shell's own theme had this tier
  /// until it was given a rose grey of its own. Every shipped theme now spells
  /// it apart from its accent, and `test/builtin_themes_test.dart` holds them
  /// to it.
  final Color muted;

  final Color divider;

  /// The colour an unread notification is announced in.
  ///
  /// Deliberately its own key rather than [accent]. Accent is the bar's ordinary
  /// "this one is active" — it is on the focused workspace, the hovered button
  /// and half the controls in the settings panel — and a floating card that
  /// plants itself in the corner of every output wearing the same colour reads
  /// as more furniture. This is the one thing in the shell that is allowed to
  /// be louder than the palette, so every shipped theme spells it as a hue the
  /// rest of that theme does not use.
  ///
  /// Worn by the floating notification card, the bell's unread bubble and the
  /// dot on an unread card, so those three cannot disagree about what "unread"
  /// looks like.
  final Color notificationBadge;

  /// Text and glyphs drawn *on* [notificationBadge].
  ///
  /// A key of its own because the badge colour is chosen for how far it carries
  /// rather than to sit in the palette, so nothing already in the theme is
  /// reliably legible on it: [kOnAccent] is white, and these are light colours.
  final Color notificationBadgeForeground;

  /// The bar's own background.
  ///
  /// The one surface that had no colour of its own — the panel used to be painted
  /// from [workspaceBackground] at a hardcoded 93% opacity, so a translucent theme
  /// could not see through the surface sitting on the desktop. Its alpha is
  /// honoured verbatim and, unless [panelGradient] is
  /// [PanelGradient.corners], sets the whole bar's opacity.
  final Color panelBackground;

  /// The shape of the bar's background.
  ///
  /// [PanelGradient.none] is a flat [panelBackground]. [PanelGradient.accent]
  /// fades from [accent] across to [panelBackground], every stop taking its
  /// alpha from [panelBackground] so the bar has exactly one opacity and
  /// cannot band partway across. [PanelGradient.corners] blends the four
  /// corner colours ([panelGradientTopLeft] and its siblings) across the bar,
  /// each at its own alpha — they are colours the theme chose *for* the bar,
  /// not borrowed from elsewhere in the palette, so their alpha is meant.
  final PanelGradient panelGradient;

  /// The colour of the bar's top-left corner under [PanelGradient.corners].
  ///
  /// The corners are the bar's as it sits on the screen, whichever edge it is
  /// anchored to: a top bar's top-left is against the screen's top edge at its
  /// left end, a left bar's is at the top of the screen. So a theme that wants
  /// light from the top-left of the display gets it on every bar at once.
  final Color panelGradientTopLeft;

  /// The bar's top-right corner; see [panelGradientTopLeft].
  final Color panelGradientTopRight;

  /// The bar's bottom-right corner; see [panelGradientTopLeft].
  final Color panelGradientBottomRight;

  /// The bar's bottom-left corner; see [panelGradientTopLeft].
  final Color panelGradientBottomLeft;

  /// How far the bars float off the screen edges they are anchored to — one
  /// number for every side, or each side its own ([PanelMargins]).
  ///
  /// Read in the bar's own frame (`panel_shape.dart`): a top or bottom bar's
  /// sides are the screen's, and a side bar is a top bar turned a quarter turn
  /// anticlockwise, so `right` is the far end of every bar — a top bar's
  /// right-hand end, a side bar's top end.
  ///
  /// Under [panelJoin] the bars are one frame and this is read in the
  /// *screen's* frame instead: each side is how far the frame stands off that
  /// screen edge, and moves only the bar on that edge — a bar's end that meets
  /// another bar follows it rather than taking a margin of its own.
  ///
  /// A *native* `gtk_layer_set_margin`, never a Flutter `Padding`: with no
  /// input-region support, an inset inside a full-size surface would swallow
  /// every click in the gap.
  ///
  /// The exclusive zone is left at the panel's thickness. Per wlr-layer-shell,
  /// "the exclusive zone includes the margin", so reserving `height + margin`
  /// would reserve it twice.
  final PanelMargins panelMargin;

  /// The bar's corner rounding, at the corners [panelCorners] picks — one
  /// number for every corner, or each corner its own ([PanelRadii]), named in
  /// the bar's own frame as [panelMargin]'s sides are (the screen's, under
  /// [panelJoin], where each names one corner of the frame).
  final PanelRadii panelRadius;

  /// Which corners [panelRadius] rounds ([PanelCornerChoice]), named in the
  /// bar's own frame.
  ///
  /// [PanelCornerChoice.auto] by default: the two corners facing the screen's
  /// interior always, and a corner against the screen edge only where the bar
  /// is not flush in the display's own corner — rounding one there would cut a
  /// wallpaper wedge out of it. So a bar floating on every side rounds all four
  /// and a flush one the inner two, as the bar always did. A choice of corners
  /// rounds exactly those, on every bar.
  final PanelCornerChoice panelCorners;

  /// The concave rounding filled into the inner corner where two flush bars
  /// meet — a top or bottom bar and a left or right one — so the pair reads as
  /// one frame round the screen rather than two strips butted together.
  ///
  /// The inverse of [panelRadius] the way [popupAttachRadius] is the inverse of
  /// a corner radius: a fillet the bar *adds* past its own inner edge, painted in
  /// the bar's own colour, rather than a corner it takes away. At a joined end
  /// both bars square off the inner corner [panelRadius] would otherwise round,
  /// since the fillet is what turns that corner now.
  ///
  /// The fillet lies outside both bars, in the screen's corner of the work
  /// area, so it is painted into the strip a bar's surface reaches past the bar
  /// (`panelSurfaceReach`) — cut out of the input region exactly as
  /// [panelOverhang] is, so a click on it lands on the window beneath. Which bar
  /// paints it, and only where two bars actually meet, is `panel_join.dart`'s.
  ///
  /// Read only in a corner of the screen where both bars are flush
  /// ([PanelMargins.flushAt]): a bar floating off either edge meets nothing
  /// there.
  /// The default of 0 leaves the corner square, exactly as it always was.
  ///
  /// Under [panelJoin] every corner where two bars meet is a join, whatever
  /// the margins, and takes this fillet.
  final double panelJoinRadius;

  /// Whether the bars are one frame round the screen (`panel_join`).
  ///
  /// Where a top or bottom bar and a side bar both exist, they meet in the
  /// corner between them whatever [panelMargin] says: the margins are read in
  /// the screen's frame and move the frame's edges, the top or bottom bar runs
  /// across the corner, and the side bar's end stops against it with no margin
  /// of its own — so a `bottom` margin lifts the bottom bar and the side bars'
  /// ends come up with it. At a join both bars square the corners they meet
  /// in, the rim between them is left out so the pair has one outline, and
  /// [panelRadius] and [panelCorners] name the screen's corners, one radius for
  /// each corner of the frame. Which bars meet is `panel_join.dart`'s.
  ///
  /// Off by default: two bars then meet only in a corner where both are flush,
  /// and only under a [panelJoinRadius].
  final bool panelJoin;

  /// Whether a corner lying on a screen edge the bar touches is left square
  /// whatever [panelCorners] picks (`panel_square_flush_corners`).
  ///
  /// A bar touches an edge only where no margin separates it from that edge,
  /// so a top bar flush against the top of the screen squares its two top
  /// corners, and one whose right end runs to the screen's side squares both
  /// corners at that end. Off by default, which rounds every corner picked.
  final bool panelSquareFlushCorners;

  /// The colour of the bar's rim. Only drawn when [panelBorderWidth] > 0.
  final Color panelBorder;

  /// The bar's rim thickness, or 0 for no rim.
  ///
  /// Width, not alpha, is the off switch: at 0 no `Border` is built at all.
  ///
  /// The rim is drawn round the bar, its **inner** edge included — the edge an
  /// attached popup meets — except along a side lying flush against the screen
  /// (`panelFlushEdges`, `panel_background.dart`), where there is nothing beyond
  /// the bar for a line to separate it from. On a flush bar the inner edge is
  /// therefore the only side drawn. A bar popup is placed *below* that edge and can never paint over it,
  /// so at [popupGap] 0 the **panel** leaves the line out across the mouth of
  /// whatever menu is open and draws the rest of it itself; see `panel_rim.dart`.
  /// [popupAttachRadius] decides only how the line resumes at either end.
  final double panelBorderWidth;

  /// Whether each section of the bar — its left, centre and right groups of
  /// modules — is drawn as an island of its own (`panel_sections`).
  ///
  /// Each section takes a background, a rim and a corner rounding of its own
  /// ([panelSectionBackground] and the keys after it), drawn tightly round
  /// whatever the section holds: as long as its modules plus
  /// [panelSectionPadding] at either end, and the bar's depth across, inside
  /// the bar's own rim. The bar is still drawn beneath them, so a theme that
  /// wants the islands alone gives [panelBackground] an alpha of zero (and its
  /// gradient none) — which is what the shipped themes that use this do.
  ///
  /// A section with nothing to show — every module in it empty on this
  /// machine — draws no island at all, as an empty module costs no gap
  /// (`panel_section.dart`). Off by default, which draws exactly the bar it
  /// always did.
  final bool panelSections;

  /// Each section's fill under [panelSections]. Its alpha is honoured
  /// verbatim, as [panelBackground]'s is.
  final Color panelSectionBackground;

  /// The shape of each section's fill, as [panelGradient] is the bar's:
  /// [PanelGradient.none] is a flat [panelSectionBackground];
  /// [PanelGradient.accent] fades from [accent] to it at its alpha; and
  /// [PanelGradient.corners] blends the bar's four corner colours
  /// ([panelGradientTopLeft] and its siblings) across each section.
  final PanelGradient panelSectionGradient;

  /// Each section's corner rounding, on all four corners. Clamped when painted
  /// to half the island's depth, so a large radius is a capsule.
  final double panelSectionRadius;

  /// How far each island reaches past its first and last module along the
  /// bar — room for the rounding, so a module's hover fill is not cut by it.
  final double panelSectionPadding;

  /// The colour of each section's rim. Only drawn when
  /// [panelSectionBorderWidth] > 0.
  final Color panelSectionBorder;

  /// Each section's rim thickness, or 0 for none. The modules sit inside it,
  /// a couple of pixels clear, as they sit inside the bar's own
  /// (`panelModuleInset`).
  final double panelSectionBorderWidth;

  /// A popup card's corner rounding.
  ///
  /// All four corners for a popup that floats. A bar popup at [popupGap] 0 is the
  /// exception — it is *attached*, so the two corners on the join are squared off
  /// and only the far pair take this. See `popupCornerRadius`.
  final double popupRadius;

  /// How far a bar popup's card sits off the inner edge of its panel.
  ///
  /// The popup analogue of [panelMargin], one layer up: that floats the bar off
  /// the screen edge, this floats a popup off the bar.
  ///
  /// **0 is the attached mode**, not merely a small gap: the card is flush with
  /// the bar, the two corners touching it are squared off and flared out by
  /// [popupAttachRadius], the rim on that edge is dropped and the shadow is cut
  /// at the join. There is no separate flag; this key is the switch.
  ///
  /// Only bar popups are affected. A menu anchored to the pointer has no panel
  /// edge to sit off and keeps the geometry it always had.
  final double popupGap;

  /// How far an attached popup **flares outward** into the bar it is joined to.
  ///
  /// Reads as a corner radius and is the inverse of one. A convex corner curves
  /// *away* from the surface behind it, leaving transparent wedges where the card
  /// meets the bar; this sweeps each side *outward* as it reaches the panel, so
  /// the card is widest exactly where the two meet and they read as one surface.
  ///
  /// Being a concave fillet it is no [BorderRadius]: it is drawn by
  /// `AttachedPopupBorder`, which is why an attached card with a flare is the one
  /// card whose decoration is a `ShapeDecoration`. It paints *outside* the card's
  /// box, so the surface is grown by `popupAttachInsets`.
  ///
  /// What the flare does *not* decide is whether a bar may carry a rim: the
  /// panel leaves [panelBorderWidth] out across the mouth of every attached
  /// menu, flare or no flare (`panel_rim.dart`). What a flare adds is how the
  /// line resumes at either end — its two arcs, tangent to the join at their
  /// tips, picking the line up and carrying it down the card's sides, where a
  /// square join meets them at a right angle instead. It does widen the break,
  /// because the flare is how wide the join actually is.
  ///
  /// Read only at [popupGap] 0. The default of 0 is a square butt join.
  final double popupAttachRadius;

  /// The colour of a popup card's rim. Only drawn when [popupBorderWidth] > 0.
  final Color popupBorder;

  /// A popup card's rim thickness, or 0 for no rim.
  ///
  /// Width, not alpha, is the off switch, for [panelBorderWidth]'s reason: at 0
  /// no `Border` is built at all, and a `Border` carries a
  /// [BoxDecoration.padding] a `Container` silently adds to its child's.
  final double popupBorderWidth;

  /// The colour of a popup card's shadow.
  ///
  /// Alpha *is* the off switch here, unlike [popupBorderWidth]: a shadow carries
  /// no [BoxDecoration.padding] to shift. At alpha 0 — or with
  /// [popupShadowBlur], [popupShadowSpread] and both offsets at 0 —
  /// `popupDecoration` builds no `boxShadow` at all.
  final Color popupShadowColor;

  /// The shadow's blur radius, in the CSS sense: how far the falloff reaches past
  /// the card's edge.
  ///
  /// Flutter's [BoxShadow.blurRadius] maps to a sigma the way CSS does, so this
  /// doubles as the extent `popupShadowInsets` grows the popup's window by.
  final double popupShadowBlur;

  /// How far the shadow's shape is grown (or, negative, shrunk) before it is
  /// blurred. CSS's third length.
  final double popupShadowSpread;

  /// The shadow's horizontal displacement. Positive is right.
  final double popupShadowOffsetX;

  /// The shadow's vertical displacement. Positive is down.
  final double popupShadowOffsetY;

  /// Which animation a popup plays as it opens, and — reversed — as it closes.
  ///
  /// A card's *arrival* is part of its shape: a menu that unrolls out of the bar
  /// and one that fades in place belong to different themes even when every
  /// colour matches. Hence a theme key, alongside [popupGap] and [popupRadius].
  ///
  /// The exit is the entrance played backwards, always — see
  /// `lib/popup_transition.dart`. [PopupEffect.none] is a real off switch: nothing
  /// is wrapped, no controller is created, and the window is destroyed on the
  /// frame it is closed.
  final PopupEffect popupEffect;

  /// How long that animation lasts on the way in, in milliseconds.
  ///
  /// Pace is part of an entrance the same way its shape is: the same slide read
  /// at 60ms and at 400ms is a different theme. Ignored entirely under
  /// [PopupEffect.none], which builds no controller at all.
  ///
  /// The ceiling is well short of anything usable as a menu — a popup the user
  /// has to wait out is a broken bar, and a theme file is hand-edited — while
  /// the floor is 0, which is the animation played instantly rather than a
  /// controller that never completes.
  final int popupAnimationDuration;

  /// [popupAnimationDuration] as the entrance [Duration] a controller takes.
  Duration get popupInDuration =>
      Duration(milliseconds: popupAnimationDuration);

  /// The exit: the entrance reversed and shortened by
  /// [ShellDurations.popupExitFraction], which is where that trade is
  /// explained.
  Duration get popupOutDuration => Duration(
      milliseconds:
          (popupAnimationDuration * ShellDurations.popupExitFraction).round());

  /// The corner rounding of a full-screen overlay's card — the settings panel,
  /// the todo board, the launcher, the emoji picker and the screen-share picker.
  ///
  /// Separate from [popupRadius] because the two are different sizes of thing:
  /// a radius that suits a three-row menu reads as a pill on a card half the
  /// size of the output, and one that suits the settings panel makes a tooltip
  /// a circle. The overlays drawn as a [popupRadius] card — the power menu, the
  /// window switcher and the two consent prompts — are popups
  /// that happen to be centred, and keep that key.
  final double overlayRadius;

  /// How far a docked panel — the notification panel, the clipboard history —
  /// stands off the top and the bottom of its output, in logical pixels.
  ///
  /// A layer-shell **margin**, never a padding inside the surface: the panel
  /// is anchored top and bottom, so the margin shortens its window and the
  /// gap above and below it is the desktop's, clicks and all. It is measured
  /// from whatever the panel already keeps clear of — the bars' exclusive
  /// zones — so on a screen with a top bar it is the gap under the bar.
  /// Geometry, so it lands at once in a switch; an open panel takes a new
  /// value in place. 0 runs the panel the full height between the bars.
  final int dockedPanelPadding;

  /// Which animation a full-screen overlay plays as it opens, and — reversed —
  /// as it closes.
  ///
  /// The settings panel, the launcher, the emoji picker, the power menu, the
  /// polkit prompt, the screencast picker and the keybind cheat sheet all arrive
  /// this way. A theme key for the same reason [popupEffect] is one: how the
  /// shell's largest surfaces arrive is part of how the shell reads, and it used
  /// to be a constant in a scaffold.
  ///
  /// [OverlayEffect.none] is a real off switch: no controller is built, no layer
  /// is put over the card, and the window is destroyed on the frame it is
  /// closed.
  final OverlayEffect overlayEffect;

  /// How long that animation lasts on the way in, in milliseconds.
  ///
  /// A wider range than [popupAnimationDuration]'s, because an overlay is a
  /// surface the user has *asked* for rather than a menu they are already
  /// reaching past: a stately four-second reveal is a real (if eccentric)
  /// choice, where the same menu would be broken furniture. The floor is 0,
  /// which is the animation played instantly rather than a controller that never
  /// completes.
  final int overlayAnimationDuration;

  /// What fraction of the entrance the exit runs for.
  ///
  /// The second timing knob, and a *ratio* rather than a duration so the two
  /// cannot drift apart: a theme that slows the entrance slows the exit with it,
  /// and this key says only how the two relate. Below 1 is the usual shape — an
  /// entrance is paced to be followed, a dismissal is the user saying they are
  /// done — and popups hard-code exactly that at
  /// [ShellDurations.popupExitFraction]. Above 1 is allowed because an overlay
  /// that dissolves more slowly than it arrived is a legitimate theme; a menu
  /// that did would be in the way.
  final double overlayExitRatio;

  /// The easing [overlayEffect] is played on, in both directions.
  ///
  /// The exit reads the same curve backwards, so an overshoot on the way in is
  /// the anticipation dip on the way out.
  final OverlayCurve overlayCurve;

  /// [overlayAnimationDuration] as the entrance [Duration] a controller takes.
  Duration get overlayInDuration =>
      Duration(milliseconds: overlayAnimationDuration);

  /// The exit: the entrance reversed, scaled by [overlayExitRatio].
  Duration get overlayOutDuration => Duration(
      milliseconds: (overlayAnimationDuration * overlayExitRatio).round());

  /// [popupShadowOffsetX] and [popupShadowOffsetY] as one offset.
  ///
  /// The two are separate fields because a [_ThemeKey] maps one TOML scalar to one
  /// accessor; this is what every painter actually wants.
  Offset get popupShadowOffset =>
      Offset(popupShadowOffsetX, popupShadowOffsetY);

  /// The wash painted over the screen behind a full-screen overlay (the
  /// settings panel, the launcher card).
  final Color scrim;

  // There is no `blur` key. A `BackdropFilter` reaches only what Flutter has
  // already painted beneath it, and the overlay scaffold is the first thing
  // painted into its own window — under it is a transparent layer-shell surface
  // whose contents belong to the compositor, and Mir exposes no blur protocol. So
  // the filter had an empty backdrop and changed no pixel while every animated
  // frame paid for a full-output Gaussian. Translucency comes from alpha instead.


  // -------------------------------------------------------------------------
  // Materials, pictures and foliage
  //
  // Everything below is off at its default, and off means *absent*: no tile is
  // generated, no painter is built, no surface grows. A theme that spells none
  // of these is painted exactly as it was before they existed.
  // -------------------------------------------------------------------------

  /// What the bar is made of, painted over [panelBackground] (and over the
  /// gradient, when [panelGradient] is on). See `lib/decor/`.
  final SurfaceMaterial panelTexture;

  /// The tint [panelTexture] is generated in. Its **alpha is the material's
  /// strength** over the bar's own fill: opaque replaces it, and a low alpha
  /// is a grain glimpsed through the colour.
  final Color panelTextureColor;

  /// What the two *ends* of the bar are made of — capstones on a beam, brass
  /// on mahogany. Painted over [panelEndLength] at each end of the bar's main
  /// axis, with a seam where the two materials meet.
  final SurfaceMaterial panelEndTexture;

  /// The tint [panelEndTexture] is generated in; alpha is its strength.
  final Color panelEndColor;

  /// How far along the bar each end cap reaches, in logical pixels. 0 paints
  /// no caps whatever [panelEndTexture] says.
  final double panelEndLength;

  /// How deeply the bar is carved: a light bevel along the edge facing the
  /// light and a shadow along the one facing away, from 0 (flat) to 1. What
  /// turns a textured strip into a beam with a thickness.
  final double panelBevel;

  /// A picture tiled over the bar in place of [panelTexture] — absolute, `~/`,
  /// or relative to the themes directory. Empty is none. Until it has loaded,
  /// and for good if it will not, the material is painted instead: a missing
  /// file costs the picture, never the bar.
  final String panelImage;

  /// What grows off the bar's inner edge. Read only when [panelOverhang] is
  /// above zero, because that is the room it has to grow into.
  final FoliageStyle panelFoliage;

  /// The leaves' base colour. Every leaf is jittered off it in hue and
  /// lightness, so this is the colour of the canopy, not of any one leaf.
  final Color foliageColor;

  /// Berries and flowers: the one warm note in a green picture.
  final Color foliageBloom;

  /// How much grows, as a multiplier on the style's own recipe. 1 is the
  /// recipe as written.
  final double foliageDensity;

  /// How far past the bar's inner edge its foliage may reach, in logical
  /// pixels — over the windows beneath it.
  ///
  /// This **grows the bar's surface** by that much, and the growth is cut out
  /// of the surface's *input region*, so a click on a hanging leaf reaches the
  /// window under it. The exclusive zone does not move: windows still tile up
  /// to the bar itself, and the foliage hangs over them. If the shell cannot
  /// set an input region the surface is not grown and nothing hangs, because
  /// a strip of leaves that swallowed every click beneath it would be a
  /// broken bar rather than a decorated one.
  final int panelOverhang;

  /// What a popup card is made of, under its content. Alpha of
  /// [popupTextureColor] is its strength over [popupBackground] — a card is
  /// read, so a theme keeps this low.
  final SurfaceMaterial popupTexture;

  /// The tint [popupTexture] is generated in; alpha is its strength.
  final Color popupTextureColor;

  /// What a popup's *rim* is made of: [popupBorderWidth] of bark around a
  /// smooth card is a trunk. Painted in place of [popupBorder]'s flat colour.
  final SurfaceMaterial popupBorderTexture;

  /// The tint [popupBorderTexture] is generated in.
  final Color popupBorderTextureColor;

  /// A picture tiled over a popup card in place of [popupTexture]. Resolved
  /// and degraded the way [panelImage] is.
  final String popupImage;

  /// How far roots spread along the bar from either side of an attached
  /// popup's mouth, in logical pixels, painted in [popupBorderTexture] — so a
  /// menu reads as a trunk growing out of the bar rather than a card glued to
  /// it. Read only at [popupGap] 0, where there is a join to grow from.
  final double popupRoots;

  /// What is drawn over the session's windows; see [WindowDecor] and
  /// `lib/window_decor/`. Needs a compositor the shell can ask where its
  /// windows are — Miracle WM — and is nothing at all under any other.
  final WindowDecor windowDecor;

  /// The tint [windowDecor] is drawn in. Its **alpha is the decoration's
  /// strength**: what is laid over a window somebody is reading stays faint.
  final Color windowDecorColor;

  /// How far in from a window's edges the decoration may reach, in logical
  /// pixels, at its deepest — in a corner. 0 draws nothing.
  final double windowDecorReach;

  /// How long a window has to stay where it is for its decoration to grow in
  /// fully, in seconds.
  final double windowDecorGrowth;

  /// Whether anything is drawn over the windows at all: a style, room for it
  /// and a colour that shows.
  bool get decoratesWindows =>
      windowDecor.paints && windowDecorReach > 0 && windowDecorColor.a > 0;

  /// How far this bar's surface reaches past the bar: [panelOverhang] when
  /// something grows into it, and 0 otherwise — an overhang with nothing in it
  /// would be a margin of surface for no paint.
  int get panelReach => panelFoliage.grows ? panelOverhang : 0;

  /// Whether the bar paints anything over its fill at all.
  bool get panelHasDecor =>
      panelTexture.paints ||
      panelImage.isNotEmpty ||
      (panelEndTexture.paints && panelEndLength > 0) ||
      panelBevel > 0 ||
      (popupRoots > 0 && popupGap <= 0);

  /// Whether a popup card is anything but a flat fill and a flat rim.
  bool get popupHasMaterial =>
      popupTexture.paints ||
      popupImage.isNotEmpty ||
      (popupBorderTexture.paints && popupBorderWidth > 0);

  final String fontFamily;

  /// The desktop wallpaper this theme comes with — `wallpaper`, a path, or
  /// empty for none.
  ///
  /// Shown wherever the user's `[[background.entries]]` hold a `theme = true`
  /// entry, which is resolved against the *active* theme every time it is
  /// painted: switching theme with it selected is what changes the wallpaper,
  /// and nothing has to be written to `config.toml` for it to happen. A path is
  /// absolute, starts with `~/`, or is a bare name looked up beside the theme
  /// file and then among the shell's own installed wallpapers — which is how
  /// the shipped themes name theirs. See `lib/theme/theme_wallpaper.dart`.
  ///
  /// Never blends: a picture has no halfway, and the background surface
  /// cross-fades from one to the next on its own.
  final String wallpaper;

  /// Which icon font draws the interface glyphs — `icon_pack`, and the one key
  /// that changes every surface's iconography rather than its colour.
  ///
  /// Read by `ShellIcon` off the `ThemeScope` above it, so a change restyles
  /// every open window, popups included. The default is the pack the shell
  /// drew before the key existed. See [IconPack].
  final IconPack iconPack;

  /// The shell's body text size, and through it every other size in the shell.
  ///
  /// The size [ShellFontSizes.body] names, so the shipped default is that constant
  /// and a theme spelling no `font_size` renders exactly as before the key existed.
  ///
  /// A *default* in the strong sense: the rest of the type scale is a fixed ratio
  /// to it. A theme that could only move the text no `TextStyle` had sized would
  /// move almost nothing. See [textScale].
  final double fontSize;

  /// How far every size in the shell is scaled, as a plain factor.
  ///
  /// `ThemeProvider` turns this into the `TextScaler` on the `MediaQuery` above
  /// every themed tree, which reaches the three hundred-odd explicit `fontSize:`
  /// values as well as the text that names none. 1.0 is `TextScaler.noScaling`,
  /// so an unset key costs nothing.
  ///
  /// Sizes in *pixels* are not scaled: a panel's `height`, the grid's cell size
  /// and [ShellSizes] are layout, not type. A large font in a bar left at its
  /// default height will crop, and the answer is that panel's `height` key.
  double get textScale => fontSize / ShellFontSizes.body;

  /// [accent] as *text*, rather than as the fill it is chosen to be.
  ///
  /// An accent is picked to be filled — a primary button, the focused
  /// workspace, the travelled half of a slider — so it has to be dark enough to
  /// carry [kOnAccent]'s white, and the shell's own palette takes that to its
  /// limit: `#853953` holds white at 7.8:1 and then reads on its own popup at
  /// 1.8:1, which is not text so much as a stain. The two jobs pull opposite
  /// ways and on a card this dark no single colour does both, so the *fill*
  /// stays the theme's and anything **writing** in the accent reads this
  /// instead — the same hue and saturation, moved along the lightness ramp only
  /// as far as [kTextContrast] against [popupBackground] requires.
  ///
  /// Derived rather than an eighteenth colour key, and the difference is the
  /// point: a hand-written theme is fixed without being rewritten, the two can
  /// never drift apart, and a theme whose accent already reads as prose — of
  /// the shipped themes, dracula's, glassy's and classic95's do — is handed its own accent
  /// back untouched.
  ///
  /// Measured against [popupBackground] alone. It is the surface nearly every
  /// accent-coloured label in the shell is drawn on, it is what an overlay's
  /// panel is made opaque from (`overlayPanelFill`), and in a theme whose bar
  /// is a different colour the two are a shade apart rather than a tier. Alpha
  /// does not enter into it: a translucent card is composited over a wallpaper
  /// this layer cannot see, so its own colour is the only thing about it that
  /// is knowable here.
  Color get accentText => _readableOn(accent, popupBackground);

  const ThemeConfig({
    this.foreground = const Color(0xFFF3F4F4),
    this.accent = const Color(0xFF853953),
    this.surfaceHover = const Color(0xFF853953),
    this.surfacePressed = const Color(0xFF612D53),
    this.workspaceBackground = const Color(0xFF2C2C2C),
    this.popupBackground = const Color(0xFF2C2C2C),
    this.popupForeground = const Color(0xFFF3F4F4),
    this.controlSurface = const Color(0xFF39393D),
    this.sliderTrack = const Color(0xFF612D53),
    this.muted = const Color(0xFFC4A8B2),
    this.divider = const Color(0x33F3F4F4),
    this.notificationBadge = const Color(0xFFF2B441),
    this.notificationBadgeForeground = const Color(0xFF2C1218),
    this.panelBackground = const Color(0xEE2C2C2C),
    this.panelGradient = PanelGradient.accent,
    this.panelGradientTopLeft = const Color(0xEE853953),
    this.panelGradientTopRight = const Color(0xEE612D53),
    this.panelGradientBottomRight = const Color(0xEE2C2C2C),
    this.panelGradientBottomLeft = const Color(0xEE612D53),
    this.panelMargin = PanelMargins.zero,
    this.panelRadius = PanelRadii.zero,
    this.panelCorners = PanelCornerChoice.auto,
    this.panelJoinRadius = 0.0,
    this.panelJoin = false,
    this.panelSquareFlushCorners = false,
    this.panelBorder = const Color(0x33F3F4F4),
    this.panelBorderWidth = 0.0,
    this.panelSections = false,
    this.panelSectionBackground = const Color(0xEE2C2C2C),
    this.panelSectionGradient = PanelGradient.none,
    this.panelSectionRadius = 8.0,
    this.panelSectionPadding = 8.0,
    this.panelSectionBorder = const Color(0x33F3F4F4),
    this.panelSectionBorderWidth = 0.0,
    this.popupRadius = 8.0,
    this.popupGap = 0.0,
    this.popupAttachRadius = 0.0,
    this.popupBorder = const Color(0x33F3F4F4),
    this.popupBorderWidth = 1.0,
    this.popupShadowColor = const Color(0x66000000),
    this.popupShadowBlur = 16.0,
    this.popupShadowSpread = 0.0,
    this.popupShadowOffsetX = 0.0,
    this.popupShadowOffsetY = 6.0,
    this.popupEffect = PopupEffect.slide,
    this.popupAnimationDuration = _kDefaultPopupDurationMs,
    this.overlayRadius = 12.0,
    this.dockedPanelPadding = 0,
    this.overlayEffect = OverlayEffect.scale,
    this.overlayAnimationDuration = _kDefaultOverlayDurationMs,
    this.overlayExitRatio = _kDefaultOverlayExitRatio,
    this.overlayCurve = OverlayCurve.easeOut,
    this.scrim = const Color(0x882C2C2C),
    this.fontFamily = 'Ubuntu Sans',
    this.iconPack = IconPack.fontAwesome,
    this.fontSize = ShellFontSizes.body,
    this.panelTexture = SurfaceMaterial.none,
    this.panelTextureColor = const Color(0xFF6B4A2E),
    this.panelEndTexture = SurfaceMaterial.none,
    this.panelEndColor = const Color(0xFF6E726B),
    this.panelEndLength = 0.0,
    this.panelBevel = 0.0,
    this.panelImage = '',
    this.panelFoliage = FoliageStyle.none,
    this.foliageColor = const Color(0xFF3E7A3A),
    this.foliageBloom = const Color(0xFFE0A13A),
    this.foliageDensity = 1.0,
    this.panelOverhang = 0,
    this.popupTexture = SurfaceMaterial.none,
    this.popupTextureColor = const Color(0x206B4A2E),
    this.popupBorderTexture = SurfaceMaterial.none,
    this.popupBorderTextureColor = const Color(0xFF5A4030),
    this.popupImage = '',
    this.popupRoots = 0.0,
    this.windowDecor = WindowDecor.none,
    this.windowDecorColor = const Color(0xCCDDF1FF),
    this.windowDecorReach = 56.0,
    this.windowDecorGrowth = 45.0,
    this.wallpaper = '',
  });

  /// Every theme key, in the order [toMap] writes them; the colour subsequence is
  /// the order the settings editor lists ([colorKeys]).
  ///
  /// `static final` rather than `const` only because each row carries a field
  /// accessor and a function literal is not a constant expression.
  static final List<_ThemeKey> _keys = [
    _ThemeKey('font', _ThemeKeyKind.text, (t) => t.fontFamily),
    _ThemeKey('icon_pack', _ThemeKeyKind.iconPack, (t) => t.iconPack),
    // A theme file is hand-edited, and the two ends of this key are not
    // symmetrical failures of degree: 0 lays every string out as nothing, and a
    // few hundred leaves one letter on the screen. Either is recoverable only by
    // editing the file back with the shell unusable. The ceiling is well above
    // any size the bars can hold at their default height, which is the panel's
    // problem rather than this key's.
    _ThemeKey('font_size', _ThemeKeyKind.number, (t) => t.fontSize,
        min: 6.0, max: 32.0, blend: true),
    _ThemeKey('accent', _ThemeKeyKind.color, (t) => t.accent),
    _ThemeKey('foreground', _ThemeKeyKind.color, (t) => t.foreground),
    _ThemeKey('surface_hover', _ThemeKeyKind.color, (t) => t.surfaceHover),
    _ThemeKey('surface_pressed', _ThemeKeyKind.color, (t) => t.surfacePressed),
    _ThemeKey(
        'workspace_background', _ThemeKeyKind.color, (t) => t.workspaceBackground),
    _ThemeKey('popup_background', _ThemeKeyKind.color, (t) => t.popupBackground),
    _ThemeKey('popup_foreground', _ThemeKeyKind.color, (t) => t.popupForeground),
    _ThemeKey('control_surface', _ThemeKeyKind.color, (t) => t.controlSurface),
    _ThemeKey('slider_track', _ThemeKeyKind.color, (t) => t.sliderTrack),
    _ThemeKey('muted', _ThemeKeyKind.color, (t) => t.muted),
    _ThemeKey('divider', _ThemeKeyKind.color, (t) => t.divider),
    _ThemeKey(
        'notification_badge', _ThemeKeyKind.color, (t) => t.notificationBadge),
    _ThemeKey('notification_badge_foreground', _ThemeKeyKind.color,
        (t) => t.notificationBadgeForeground),
    _ThemeKey('panel_background', _ThemeKeyKind.color, (t) => t.panelBackground),
    _ThemeKey(
        'panel_gradient', _ThemeKeyKind.panelGradient, (t) => t.panelGradient),
    // Clockwise from the top-left, the order the settings editor lists them in.
    _ThemeKey('panel_gradient_top_left', _ThemeKeyKind.color,
        (t) => t.panelGradientTopLeft),
    _ThemeKey('panel_gradient_top_right', _ThemeKeyKind.color,
        (t) => t.panelGradientTopRight),
    _ThemeKey('panel_gradient_bottom_right', _ThemeKeyKind.color,
        (t) => t.panelGradientBottomRight),
    _ThemeKey('panel_gradient_bottom_left', _ThemeKeyKind.color,
        (t) => t.panelGradientBottomLeft),
    _ThemeKey('panel_margin', _ThemeKeyKind.margins, (t) => t.panelMargin,
        min: 0.0, max: 256.0),
    _ThemeKey('panel_radius', _ThemeKeyKind.radii, (t) => t.panelRadius,
        min: 0.0, max: 64.0),
    _ThemeKey('panel_corners', _ThemeKeyKind.corners, (t) => t.panelCorners),
    // Not blended: it sizes the panels' native surfaces, the reason geometry
    // never moves halfway through a switch.
    _ThemeKey(
        'panel_join_radius', _ThemeKeyKind.number, (t) => t.panelJoinRadius,
        min: 0.0, max: 64.0),
    // Geometry too, for the same reason: they move the panels' margins.
    _ThemeKey('panel_join', _ThemeKeyKind.flag, (t) => t.panelJoin),
    _ThemeKey('panel_square_flush_corners', _ThemeKeyKind.flag,
        (t) => t.panelSquareFlushCorners),
    _ThemeKey('panel_border', _ThemeKeyKind.color, (t) => t.panelBorder),
    _ThemeKey(
        'panel_border_width', _ThemeKeyKind.number, (t) => t.panelBorderWidth,
        min: 0.0, max: 16.0),
    _ThemeKey('panel_sections', _ThemeKeyKind.flag, (t) => t.panelSections),
    _ThemeKey('panel_section_background', _ThemeKeyKind.color,
        (t) => t.panelSectionBackground),
    _ThemeKey('panel_section_gradient', _ThemeKeyKind.panelGradient,
        (t) => t.panelSectionGradient),
    _ThemeKey(
        'panel_section_radius', _ThemeKeyKind.number, (t) => t.panelSectionRadius,
        min: 0.0, max: 64.0),
    // Geometry: it sets how long each island is, so it lands at once.
    _ThemeKey('panel_section_padding', _ThemeKeyKind.number,
        (t) => t.panelSectionPadding,
        min: 0.0, max: 64.0),
    _ThemeKey(
        'panel_section_border', _ThemeKeyKind.color, (t) => t.panelSectionBorder),
    _ThemeKey('panel_section_border_width', _ThemeKeyKind.number,
        (t) => t.panelSectionBorderWidth,
        min: 0.0, max: 16.0),
    _ThemeKey('popup_radius', _ThemeKeyKind.number, (t) => t.popupRadius,
        min: 0.0, max: 64.0),
    _ThemeKey('popup_gap', _ThemeKeyKind.number, (t) => t.popupGap,
        min: 0.0, max: 64.0),
    _ThemeKey('popup_attach_radius', _ThemeKeyKind.number,
        (t) => t.popupAttachRadius,
        min: 0.0, max: 64.0),
    _ThemeKey('popup_border', _ThemeKeyKind.color, (t) => t.popupBorder),
    _ThemeKey(
        'popup_border_width', _ThemeKeyKind.number, (t) => t.popupBorderWidth,
        min: 0.0, max: 16.0),
    _ThemeKey(
        'popup_shadow_color', _ThemeKeyKind.color, (t) => t.popupShadowColor),
    _ThemeKey('popup_shadow_blur', _ThemeKeyKind.number, (t) => t.popupShadowBlur,
        min: 0.0, max: 64.0),
    // Spread and the offsets take negative floors: CSS allows a shadow that is
    // shrunk before blurring, and one cast upward or to the left.
    _ThemeKey(
        'popup_shadow_spread', _ThemeKeyKind.number, (t) => t.popupShadowSpread,
        min: -32.0, max: 32.0),
    _ThemeKey('popup_shadow_offset_x', _ThemeKeyKind.number,
        (t) => t.popupShadowOffsetX,
        min: -64.0, max: 64.0),
    _ThemeKey('popup_shadow_offset_y', _ThemeKeyKind.number,
        (t) => t.popupShadowOffsetY,
        min: -64.0, max: 64.0),
    _ThemeKey('popup_animation', _ThemeKeyKind.effect, (t) => t.popupEffect),
    _ThemeKey('popup_animation_duration', _ThemeKeyKind.integer,
        (t) => t.popupAnimationDuration,
        min: 0.0, max: 2000.0),
    _ThemeKey('overlay_radius', _ThemeKeyKind.number, (t) => t.overlayRadius,
        min: 0.0, max: 64.0),
    _ThemeKey(
        'overlay_animation', _ThemeKeyKind.overlayEffect, (t) => t.overlayEffect),
    _ThemeKey('overlay_animation_duration', _ThemeKeyKind.integer,
        (t) => t.overlayAnimationDuration,
        min: 0.0, max: 4000.0),
    // A ratio, so it is unitless and small. The ceiling is deliberately above
    // 1: an overlay that leaves more slowly than it arrived is a legitimate
    // (if unusual) theme, where a *menu* that did would be in the way.
    _ThemeKey('overlay_animation_exit_ratio', _ThemeKeyKind.number,
        (t) => t.overlayExitRatio,
        min: 0.0, max: 2.0),
    _ThemeKey(
        'overlay_animation_curve', _ThemeKeyKind.overlayCurve, (t) => t.overlayCurve),
    _ThemeKey('scrim', _ThemeKeyKind.color, (t) => t.scrim),
    // Geometry: a native margin on the docked panels' windows. The ceiling
    // leaves a panel on any real output a few hundred pixels of height.
    _ThemeKey('docked_panel_padding', _ThemeKeyKind.integer,
        (t) => t.dockedPanelPadding,
        min: 0.0, max: 256.0),
    _ThemeKey('panel_texture', _ThemeKeyKind.material, (t) => t.panelTexture),
    // The decor tints never blend: each is what a material tile or a plant's
    // picture is *generated* in, so a tint that moved every frame would grow
    // the bar's foliage and draw its tiles afresh twenty times in a switch.
    _ThemeKey('panel_texture_color', _ThemeKeyKind.color,
        (t) => t.panelTextureColor,
        blend: false),
    _ThemeKey(
        'panel_end_texture', _ThemeKeyKind.material, (t) => t.panelEndTexture),
    _ThemeKey('panel_end_color', _ThemeKeyKind.color, (t) => t.panelEndColor,
        blend: false),
    _ThemeKey('panel_end_length', _ThemeKeyKind.number, (t) => t.panelEndLength,
        min: 0.0, max: 256.0),
    _ThemeKey('panel_bevel', _ThemeKeyKind.number, (t) => t.panelBevel,
        min: 0.0, max: 1.0),
    _ThemeKey('panel_image', _ThemeKeyKind.text, (t) => t.panelImage),
    _ThemeKey('panel_foliage', _ThemeKeyKind.foliage, (t) => t.panelFoliage),
    _ThemeKey('foliage_color', _ThemeKeyKind.color, (t) => t.foliageColor,
        blend: false),
    _ThemeKey('foliage_bloom', _ThemeKeyKind.color, (t) => t.foliageBloom,
        blend: false),
    // A multiplier on a recipe, so 0 is a bare bar and the ceiling is where a
    // bar is more leaf than bar — and every plant is a path the painter walks.
    _ThemeKey('foliage_density', _ThemeKeyKind.number, (t) => t.foliageDensity,
        min: 0.0, max: 3.0),
    // The surface grows by this much, so the ceiling is a generous fringe
    // rather than a curtain: past it the leaves are no longer hanging off a bar.
    _ThemeKey('panel_overhang', _ThemeKeyKind.integer, (t) => t.panelOverhang,
        min: 0.0, max: 160.0),
    _ThemeKey('popup_texture', _ThemeKeyKind.material, (t) => t.popupTexture),
    _ThemeKey('popup_texture_color', _ThemeKeyKind.color,
        (t) => t.popupTextureColor,
        blend: false),
    _ThemeKey('popup_border_texture', _ThemeKeyKind.material,
        (t) => t.popupBorderTexture),
    _ThemeKey('popup_border_texture_color', _ThemeKeyKind.color,
        (t) => t.popupBorderTextureColor, blend: false),
    _ThemeKey('popup_image', _ThemeKeyKind.text, (t) => t.popupImage),
    _ThemeKey('popup_roots', _ThemeKeyKind.number, (t) => t.popupRoots,
        min: 0.0, max: 96.0),
    _ThemeKey('window_decor', _ThemeKeyKind.windowDecor, (t) => t.windowDecor),
    // A tint a picture is drawn in, like the other decor tints: it lands with
    // the theme rather than moving through a switch.
    _ThemeKey('window_decor_color', _ThemeKeyKind.color,
        (t) => t.windowDecorColor,
        blend: false),
    // Laid over a window somebody is working in, so the ceiling is a frame
    // round it and never a sheet across it.
    _ThemeKey('window_decor_reach', _ThemeKeyKind.number,
        (t) => t.windowDecorReach,
        min: 0.0, max: 160.0),
    // Seconds. The floor keeps the growth an animation rather than a flash;
    // the ceiling is ten minutes, past which nobody would ever see it finish.
    _ThemeKey('window_decor_growth', _ThemeKeyKind.number,
        (t) => t.windowDecorGrowth,
        min: 1.0, max: 600.0),
    _ThemeKey('wallpaper', _ThemeKeyKind.text, (t) => t.wallpaper),
  ];

  static Color _parseColor(String? hex, Color fallback) {
    if (hex == null) return fallback;
    final s = hex.startsWith('#') ? hex.substring(1) : hex;
    final value = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
    return value != null ? Color(value) : fallback;
  }

  /// Renders [color] the way theme files spell it: `#RRGGBB` when opaque,
  /// `#AARRGGBB` otherwise. The inverse of [_parseColor].
  static String formatColor(Color color) {
    String hex(double c) =>
        (c * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final rgb = '${hex(color.r)}${hex(color.g)}${hex(color.b)}'.toUpperCase();
    if (color.a >= 1.0) return '#$rgb';
    return '#${hex(color.a).toUpperCase()}$rgb';
  }

  factory ThemeConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const ThemeConfig();
    // A theme file is hand-editable, so every read goes through TomlReader — a
    // wrongly-typed value costs that one key, not the theme — and every number is
    // clamped into a range that cannot crash a painter. Kind, clamp and default
    // come from [_keys]; [_fromValues] only links each TOML key to its named
    // parameter.
    const defaults = ThemeConfig();
    return ThemeConfig._fromValues({
      for (final k in _keys) k.key: k.parse(map, k.get(defaults)),
    });
  }

  /// The theme on screen [t] of the way through a switch from [from] to [to].
  ///
  /// Only the keys whose row [_ThemeKey.blends] move gradually — the palette
  /// and `font_size`. Everything else is [to]'s from the first frame, `t` 0
  /// included, which is why this is not a `lerp`: geometry such as
  /// `panel_overhang` and `popup_gap` sizes native surfaces and decides modes,
  /// and has to land in the same frame the store's own readers see it; a font
  /// family, an icon pack or an animation has no halfway; and the decor tints
  /// would regenerate their tiles every frame. [t] at 1 or beyond is [to]
  /// itself.
  static ThemeConfig blend(ThemeConfig from, ThemeConfig to, double t) {
    if (t >= 1.0 || identical(from, to)) return to;
    return ThemeConfig._fromValues({
      for (final k in _keys) k.key: k.between(from, to, t),
    });
  }

  /// Links each key's value in [values] to its named parameter, which Dart
  /// cannot do dynamically; shared by [fromMap] and [blend].
  factory ThemeConfig._fromValues(Map<String, Object> values) {
    T v<T>(String key) => values[key] as T;

    return ThemeConfig(
      fontFamily: v('font'),
      iconPack: v('icon_pack'),
      fontSize: v('font_size'),
      accent: v('accent'),
      foreground: v('foreground'),
      surfaceHover: v('surface_hover'),
      surfacePressed: v('surface_pressed'),
      workspaceBackground: v('workspace_background'),
      popupBackground: v('popup_background'),
      popupForeground: v('popup_foreground'),
      controlSurface: v('control_surface'),
      sliderTrack: v('slider_track'),
      muted: v('muted'),
      divider: v('divider'),
      notificationBadge: v('notification_badge'),
      notificationBadgeForeground: v('notification_badge_foreground'),
      panelBackground: v('panel_background'),
      panelGradient: v('panel_gradient'),
      panelGradientTopLeft: v('panel_gradient_top_left'),
      panelGradientTopRight: v('panel_gradient_top_right'),
      panelGradientBottomRight: v('panel_gradient_bottom_right'),
      panelGradientBottomLeft: v('panel_gradient_bottom_left'),
      panelMargin: v('panel_margin'),
      panelRadius: v('panel_radius'),
      panelCorners: v('panel_corners'),
      panelJoinRadius: v('panel_join_radius'),
      panelJoin: v('panel_join'),
      panelSquareFlushCorners: v('panel_square_flush_corners'),
      panelBorder: v('panel_border'),
      panelBorderWidth: v('panel_border_width'),
      panelSections: v('panel_sections'),
      panelSectionBackground: v('panel_section_background'),
      panelSectionGradient: v('panel_section_gradient'),
      panelSectionRadius: v('panel_section_radius'),
      panelSectionPadding: v('panel_section_padding'),
      panelSectionBorder: v('panel_section_border'),
      panelSectionBorderWidth: v('panel_section_border_width'),
      popupRadius: v('popup_radius'),
      popupGap: v('popup_gap'),
      popupAttachRadius: v('popup_attach_radius'),
      popupBorder: v('popup_border'),
      popupBorderWidth: v('popup_border_width'),
      popupShadowColor: v('popup_shadow_color'),
      popupShadowBlur: v('popup_shadow_blur'),
      popupShadowSpread: v('popup_shadow_spread'),
      popupShadowOffsetX: v('popup_shadow_offset_x'),
      popupShadowOffsetY: v('popup_shadow_offset_y'),
      popupEffect: v('popup_animation'),
      popupAnimationDuration: v('popup_animation_duration'),
      overlayRadius: v('overlay_radius'),
      overlayEffect: v('overlay_animation'),
      overlayAnimationDuration: v('overlay_animation_duration'),
      overlayExitRatio: v('overlay_animation_exit_ratio'),
      overlayCurve: v('overlay_animation_curve'),
      scrim: v('scrim'),
      dockedPanelPadding: v('docked_panel_padding'),
      panelTexture: v('panel_texture'),
      panelTextureColor: v('panel_texture_color'),
      panelEndTexture: v('panel_end_texture'),
      panelEndColor: v('panel_end_color'),
      panelEndLength: v('panel_end_length'),
      panelBevel: v('panel_bevel'),
      panelImage: (v<String>('panel_image')).trim(),
      panelFoliage: v('panel_foliage'),
      foliageColor: v('foliage_color'),
      foliageBloom: v('foliage_bloom'),
      foliageDensity: v('foliage_density'),
      panelOverhang: v('panel_overhang'),
      popupTexture: v('popup_texture'),
      popupTextureColor: v('popup_texture_color'),
      popupBorderTexture: v('popup_border_texture'),
      popupBorderTextureColor: v('popup_border_texture_color'),
      popupImage: (v<String>('popup_image')).trim(),
      popupRoots: v('popup_roots'),
      windowDecor: v('window_decor'),
      windowDecorColor: v('window_decor_color'),
      windowDecorReach: v('window_decor_reach'),
      windowDecorGrowth: v('window_decor_growth'),
      wallpaper: (v<String>('wallpaper')).trim(),
    );
  }

  /// The theme's key/value pairs, ready to hand to `TomlDocument.fromMap`.
  /// Every key is written explicitly so a saved theme never depends on a
  /// default that a later release might change.
  Map<String, dynamic> toMap() =>
      {for (final k in _keys) k.key: k.encode(this)};

  /// The TOML keys [toMap] writes, colours only, in the order the settings
  /// editor lists them — `font`, `icon_pack` and `font_size` have their own
  /// controls.
  static final List<String> colorKeys = List<String>.unmodifiable([
    for (final k in _keys)
      if (k.kind == _ThemeKeyKind.color) k.key,
  ]);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ThemeConfig && _keys.every((k) => k.get(other) == k.get(this));

  @override
  int get hashCode => Object.hashAll([for (final k in _keys) k.get(this)]);
}

// ---------------------------------------------------------------------------
// Reading a fill as text
// ---------------------------------------------------------------------------

/// What [ThemeConfig.accentText] has already answered, keyed on the pair it was
/// asked about.
///
/// The palette changes rarely and every surface on every monitor asks the same
/// question of it on every rebuild, so the search below would otherwise run a
/// few hundred times a frame for one answer. Cleared wholesale rather than
/// evicted: the only thing that mints palettes faster than it reuses them is a
/// colour picker under the pointer, and that wants the *newest* entry every
/// frame — a cache of one palette's worth of colours is the working set.
final Map<(int, int), Color> _readableCache = {};

/// The most palettes worth keeping. Two or three is the live count (the active
/// theme, and whatever the settings pane is previewing).
const int _kReadableCacheLimit = 16;

/// [color] as text on [surface]: itself when it already clears [kTextContrast]
/// there, and otherwise the least move along its own lightness ramp that does.
///
/// The rule [ThemeConfig.accentText] applies to the accent, for a colour that
/// is not the theme's own — a gain's green or a loss's red, which have to stay
/// green and red on every palette and still be read on each.
Color readableOn(Color color, Color surface) => _readableOn(color, surface);

/// [color], moved along its own lightness ramp until it clears [kTextContrast]
/// against [surface] — or as far as that ramp reaches, when nothing on it does.
///
/// Hue and saturation are held, so the answer is the same colour read louder
/// rather than a different colour altogether, and the direction is whichever
/// end of the ramp [surface] is furthest from: this darkens an accent on a
/// pale card exactly as it lightens one on a dark card, which is what lets a
/// light theme nobody has written yet work without a second rule.
///
/// Returns [color] itself when it already reads, so the common case costs one
/// luminance and the shipped themes that need nothing are changed by nothing.
Color _readableOn(Color color, Color surface) {
  final key = (color.toARGB32(), surface.toARGB32());
  final cached = _readableCache[key];
  if (cached != null) return cached;

  final resolved = _resolveReadable(color, surface);
  if (_readableCache.length >= _kReadableCacheLimit) _readableCache.clear();
  _readableCache[key] = resolved;
  return resolved;
}

Color _resolveReadable(Color color, Color surface) {
  final backdrop = surface.computeLuminance();
  if (_contrast(color.computeLuminance(), backdrop) >= kTextContrast) {
    return color;
  }

  final ramp = HSLColor.fromColor(color);
  Color at(double lightness) => ramp.withLightness(lightness).toColor();

  // White or black, whichever this surface leaves more room against. A mid-grey
  // card clears the floor in neither direction, and then the better of the two
  // is still the right answer — a washed-out label beats an invisible one.
  final end = _contrast(1.0, backdrop) >= _contrast(0.0, backdrop) ? 1.0 : 0.0;
  if (_contrast(at(end).computeLuminance(), backdrop) < kTextContrast) {
    return at(end);
  }

  // The least movement that clears it. `pass` always does and `fail` never
  // does, so the halving works in either direction without knowing which way
  // round they sit.
  var fail = ramp.lightness;
  var pass = end;
  for (var i = 0; i < 12; i++) {
    final mid = (fail + pass) / 2;
    if (_contrast(at(mid).computeLuminance(), backdrop) >= kTextContrast) {
      pass = mid;
    } else {
      fail = mid;
    }
  }
  return at(pass);
}

/// The WCAG contrast ratio between two relative luminances.
double _contrast(double a, double b) =>
    a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
