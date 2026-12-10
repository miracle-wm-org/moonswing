import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/panel_background.dart';
import 'package:moonswing/panel_rim.dart';
import 'package:moonswing/panel_section.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/theme/builtin_themes.dart';
import 'package:moonswing_core/theme/icon_pack.dart';
import 'package:moonswing_core/theme/overlay_effect.dart';
import 'package:moonswing_core/theme/panel_gradient.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/surface_material.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The shipped theme [slug], parsed the way the store parses it off disk.
ThemeConfig _shipped(String slug) =>
    ThemeConfig.fromMap(TomlDocument.parse(kBuiltInThemes[slug]!).toMap());

/// The WCAG contrast ratio between two colours, spelled out here rather than
/// reached for in the library: a test that measured contrast with the same
/// expression the code does could only ever agree with itself.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

void main() {
  test('the default theme ships', () {
    expect(kBuiltInThemes.keys, contains(kDefaultThemeName));
  });

  test('every shipped theme parses and names itself', () {
    for (final entry in kBuiltInThemes.entries) {
      final map = TomlDocument.parse(entry.value).toMap();
      expect(map['name'], isA<String>(),
          reason: '${entry.key} needs a display name');
      expect(() => ThemeConfig.fromMap(map), returnsNormally);
    }
  });

  test('every shipped theme spells out every key', () {
    // A shipped theme must not lean on a ThemeConfig default: changing a
    // default would then silently restyle it.
    final expected = {
      ...ThemeConfig.colorKeys,
      'font',
      'font_size',
      'icon_pack',
      'panel_gradient',
      'panel_margin',
      'panel_radius',
      'panel_corners',
      'panel_join_radius',
      'panel_join',
      'panel_square_flush_corners',
      'panel_border_width',
      'panel_sections',
      'panel_section_gradient',
      'panel_section_radius',
      'panel_section_padding',
      'panel_section_border_width',
      'popup_radius',
      'popup_gap',
      'popup_attach_radius',
      'popup_border_width',
      'popup_shadow_blur',
      'popup_shadow_spread',
      'popup_shadow_offset_x',
      'popup_shadow_offset_y',
      'popup_animation_duration',
      'overlay_radius',
      'docked_panel_padding',
      'overlay_animation',
      'overlay_animation_duration',
      'overlay_animation_exit_ratio',
      'overlay_animation_curve',
      'panel_texture',
      'panel_end_texture',
      'panel_end_length',
      'panel_bevel',
      'panel_image',
      'panel_foliage',
      'foliage_density',
      'panel_overhang',
      'popup_texture',
      'popup_border_texture',
      'popup_image',
      'popup_roots',
      'window_decor',
      'window_decor_reach',
      'window_decor_growth',
      'wallpaper',
    };
    for (final entry in kBuiltInThemes.entries) {
      final map = TomlDocument.parse(entry.value).toMap();
      expect(map.keys, containsAll(expected), reason: 'in ${entry.key}');
    }
  });

  test('a shipped theme that keeps the gradient is opaque enough to read', () {
    // Nothing forces a bar to be translucent, but a gradient one puts the
    // accent against the screen edge — so a theme either commits to the fade
    // or turns it off, which is the choice glassy makes.
    for (final entry in kBuiltInThemes.entries) {
      final theme =
          ThemeConfig.fromMap(TomlDocument.parse(entry.value).toMap());
      if (theme.panelGradient != PanelGradient.accent) continue;
      expect(theme.panelBackground.a, greaterThan(0.5), reason: 'in ${entry.key}');
    }
  });

  test('the flush themes keep the geometry the bar always had', () {
    // Dracula is a flat palette and should never have moved off the screen
    // edge.
    for (final slug in const ['dracula']) {
      final theme =
          ThemeConfig.fromMap(TomlDocument.parse(kBuiltInThemes[slug]!).toMap());
      expect(theme.panelMargin, PanelMargins.zero, reason: 'in $slug');
      expect(theme.panelRadius, const PanelRadii.all(0.0), reason: 'in $slug');
      expect(theme.panelBorderWidth, 0.0, reason: 'in $slug');
    }
  });

  test('glassy floats, and its sections are rounded, rimmed panes', () {
    // Alpha alone made the bar see-through, but it still read as a strip of
    // tint rather than glass. Now the strip is gone altogether: the bar draws
    // nothing, and each section is a pane of its own.
    final glassy = _shipped('glassy');
    expect(glassy.panelMargin.isZero, isFalse);
    expect(glassy.panelSections, isTrue);
    expect(glassy.panelSectionRadius, greaterThan(0));
    expect(glassy.panelSectionBorderWidth, greaterThan(0));
    expect(glassy.panelSectionBorder.a, greaterThan(0),
        reason: 'a rim with a transparent colour draws nothing');
    expect(glassy.panelSectionBackground.a, greaterThan(0));
  });

  test('glassy popups are made of the same material as its panes', () {
    // The reported bug: glassy's bar was rounded and rimmed while its popups
    // were flat rectangles. A menu should read as a pane dropped out of the
    // pane it came from, so the two shapes are pinned to each other.
    final glassy = _shipped('glassy');
    expect(glassy.popupRadius, glassy.panelSectionRadius);
    expect(glassy.popupBorder, glassy.panelSectionBorder);
    expect(glassy.popupBorderWidth, glassy.panelSectionBorderWidth);
    expect(glassy.popupBorder.a, greaterThan(0),
        reason: 'a rim with a transparent colour draws nothing');
  });

  test('a shipped theme with islands draws no bar beneath them', () {
    // The point of an island is the wallpaper between it and the next one: a
    // bar painted under the panes would be a strip with lumps on it.
    final islands = [
      for (final slug in kBuiltInThemes.keys)
        if (_shipped(slug).panelSections) slug,
    ];
    expect(islands, containsAll(['glassy', 'midnight']));
    for (final slug in islands) {
      final theme = _shipped(slug);
      expect(theme.panelBackground.a, 0.0, reason: 'in $slug');
      expect(theme.panelGradient, PanelGradient.none, reason: 'in $slug');
      expect(theme.panelBorderWidth, 0.0, reason: 'in $slug');
      expect(theme.panelHasDecor, isFalse, reason: 'in $slug');
      // A rounded bar clips its content, and an invisible one would cut the
      // panes at its ends for no corner anybody can see.
      expect(panelCornerRadius(theme: theme), BorderRadius.zero,
          reason: 'in $slug');
      expect(theme.panelSectionPadding, greaterThan(0),
          reason: 'in $slug: room for the curve at either end');
    }
  });

  test('forest is made of something', () {
    final forest = _shipped('forest');
    // A band of greenwood on capstones: the canopy, not a timber beam.
    expect(forest.panelTexture, SurfaceMaterial.canopy);
    expect(forest.panelEndTexture, SurfaceMaterial.stone);
    expect(forest.panelEndLength, greaterThan(0));
    expect(forest.panelBevel, greaterThan(0));
    expect(forest.panelHasDecor, isTrue);
    // The leaves are the picture, so nothing fades under it, and it is opaque
    // so the wallpaper does not show between them.
    expect(forest.panelGradient, PanelGradient.none);
    expect(forest.panelTextureColor.a, 1.0);
    // Floating, so the leaves hang from something that is visibly hung.
    expect(forest.panelMargin.isZero, isFalse);
    expect(panelCornerRadius(theme: forest),
        BorderRadius.circular(forest.panelRadius.topLeft));
  });

  test('forest is overgrown, and the overgrowth hangs over the windows', () {
    final forest = _shipped('forest');
    expect(forest.panelFoliage, FoliageStyle.wildwood);
    expect(forest.panelReach, greaterThan(0),
        reason: 'the leaves need room past the bar to hang into');
    // Berries are the notification colour's family: the one warm note.
    expect(forest.foliageBloom.r, greaterThan(forest.foliageBloom.b));
    expect(forest.foliageColor.g, greaterThan(forest.foliageColor.r));
  });

  test('every forest menu is a trunk growing out of the bar', () {
    final forest = _shipped('forest');
    expect(forest.popupGap, 0.0, reason: 'a trunk grows out of the bar');
    expect(forest.popupAttachRadius, greaterThan(0),
        reason: "a trunk's foot flares");
    expect(forest.popupBorderTexture, SurfaceMaterial.bark);
    expect(forest.popupBorderWidth, greaterThan(4),
        reason: 'bark a hairline thick is not bark');
    expect(forest.popupRoots, greaterThan(0));
    expect(forest.popupEffect, PopupEffect.sprout);
    expect(forest.popupHasMaterial, isTrue);
    // The card is read, so its own grain is a ghost.
    expect(forest.popupTextureColor.a, lessThan(0.25));
    // Its text still reads on the heartwood.
    expect(_contrast(forest.popupForeground, forest.popupBackground),
        greaterThan(7.0));
    // And on the bar: parchment on the leaves.
    expect(_contrast(forest.foreground, forest.panelTextureColor),
        greaterThan(4.5));
    // A rimmed bar that attaches its menus breaks its rim for them.
    expect(panelPaintsOwnRim(forest), isTrue);
  });

  test('autumn is forest at the turn of the year', () {
    final autumn = _shipped('autumn');
    // Not forest's canopy: the bar is the woodland floor beneath it.
    expect(autumn.panelTexture, SurfaceMaterial.leaves);
    expect(autumn.panelTexture, isNot(_shipped('forest').panelTexture));
    expect(autumn.panelEndTexture, SurfaceMaterial.bark);
    expect(autumn.panelEndLength, greaterThan(0));
    expect(autumn.panelGradient, PanelGradient.none);
    // Flush, so the leaves framing the screen start at its very corners.
    expect(autumn.panelMargin, PanelMargins.zero);
    // The harvest: turning leaves and pumpkins, with room for the corner
    // heaps to spill down the side of the screen.
    expect(autumn.panelFoliage, FoliageStyle.harvest);
    expect(autumn.panelReach, greaterThan(72));
    // Still green, and turned: the bloom is the warm one, an orange.
    expect(autumn.foliageColor.g, greaterThan(autumn.foliageColor.r));
    expect(autumn.foliageBloom.r, greaterThan(autumn.foliageBloom.g));
    expect(autumn.foliageBloom.g, greaterThan(autumn.foliageBloom.b));
    // Its menus are trunks too.
    expect(autumn.popupGap, 0.0);
    expect(autumn.popupBorderTexture, SurfaceMaterial.bark);
    expect(autumn.popupRoots, greaterThan(0));
    expect(autumn.popupEffect, PopupEffect.sprout);
    expect(autumn.popupTextureColor.a, lessThan(0.25));
    expect(_contrast(autumn.popupForeground, autumn.popupBackground),
        greaterThan(7.0));
    expect(_contrast(autumn.foreground, autumn.panelTextureColor),
        greaterThan(4.5));
    // The accent is a fill that carries white.
    expect(_contrast(kOnAccent, autumn.accent), greaterThan(4.5));
    expect(panelPaintsOwnRim(autumn), isTrue);
  });

  test("autumn's unread badge is a colour the season does not use", () {
    final autumn = _shipped('autumn');
    final badge = HSLColor.fromColor(autumn.notificationBadge);
    // Every leaf and pumpkin is a warm hue; the badge is the cold sky.
    expect(badge.hue, inInclusiveRange(180, 240));
  });

  test('only forest and autumn are made of anything', () {
    for (final slug in kBuiltInThemes.keys) {
      if (slug == 'forest' || slug == 'autumn') continue;
      final theme = _shipped(slug);
      expect(theme.panelTexture, SurfaceMaterial.none, reason: slug);
      expect(theme.panelEndTexture, SurfaceMaterial.none, reason: slug);
      expect(theme.popupHasMaterial, isFalse, reason: slug);
      // Winter's snow is the one thing on a bar that is not growing out of
      // a material.
      if (slug == 'winter') continue;
      expect(theme.panelHasDecor, isFalse, reason: slug);
      expect(theme.panelReach, 0, reason: slug);
    }
  });

  test('winter is a bar you can see through, with snow lying on it', () {
    final winter = _shipped('winter');
    expect(winter.panelBackground.a, lessThan(0.25),
        reason: 'mostly transparent');
    expect(winter.panelGradient, PanelGradient.none);
    expect(winter.panelSections, isFalse,
        reason: 'snow lies along one ledge, not across the gaps of islands');
    expect(winter.panelMargin.isZero, isTrue);
    expect(winter.panelFoliage, FoliageStyle.snow);
    expect(winter.panelFoliage.plants, isFalse, reason: 'nothing grows');
    expect(winter.panelReach, greaterThan(40),
        reason: 'room under the bar for icicles, and for snow to fall through');
    // Snow is white, and the shadow in it is blue.
    expect(winter.foliageColor, const Color(0xFFFFFFFF));
    expect(winter.foliageBloom.b, greaterThan(winter.foliageBloom.r));
  });

  test('winter draws its own icons, and frosts the windows', () {
    final winter = _shipped('winter');
    expect(winter.iconPack, IconPack.winter);
    expect(winter.iconPack.isDrawn, isTrue);
    expect(winter.windowDecor, WindowDecor.ice);
    expect(winter.decoratesWindows, isTrue);
    expect(winter.windowDecorReach, inInclusiveRange(24, 96));
    // Long enough that ice is something a window left alone earns.
    expect(winter.windowDecorGrowth, greaterThanOrEqualTo(20));
    // Its menus float, and are read.
    expect(winter.popupGap, greaterThan(0));
    expect(_contrast(winter.popupForeground, winter.popupBackground),
        greaterThan(7.0));
  });

  test('only winter draws on the windows', () {
    for (final slug in kBuiltInThemes.keys) {
      final theme = _shipped(slug);
      expect(theme.decoratesWindows, slug == 'winter', reason: slug);
      if (slug != 'winter') {
        expect(theme.windowDecor, WindowDecor.none, reason: slug);
        expect(theme.iconPack.isDrawn, isFalse, reason: slug);
      }
    }
  });

  test('dracula is flat: a solid Dracula background, no purple fade', () {
    final dracula = _shipped('dracula');
    expect(dracula.panelGradient, PanelGradient.none);
    expect(dracula.panelBackground, const Color(0xFF282A36));
  });

  test('carbon is flat: no fade, no lift, and no shadow at all', () {
    final carbon = _shipped('carbon');
    // Flat is the whole brief, and it is spelled on every key that could
    // contradict it — including the one no other shipped theme touches.
    expect(carbon.panelGradient, PanelGradient.none);
    expect(carbon.panelBackground.a, 1.0,
        reason: 'a translucent bar lets the wallpaper decide what colour the '
            'flattest surface in the theme is');
    expect(carbon.panelMargin, PanelMargins.zero);
    expect(carbon.panelRadius, const PanelRadii.all(0.0));
    // popup_shadow_color's alpha is the documented off switch, and switching
    // it off has to give back the geometry of a shell built before shadows
    // existed: an off shadow that still grew every popup's window would be
    // the margin without the paint.
    expect(popupShadow(carbon), isNull);
    expect(popupShadowInsets(carbon), EdgeInsets.zero);
  });

  test('carbon spends its one piece of shaping on the join', () {
    final carbon = _shipped('carbon');
    expect(carbon.popupGap, 0.0,
        reason: 'the flare is unread at any gap above zero');
    expect(carbon.popupAttachRadius, greaterThan(0));

    // Attached: the two corners on the join square off and only the far pair
    // take popup_radius.
    final r = Radius.circular(carbon.popupRadius);
    expect(popupCornerRadius(carbon, attach: 'top'),
        BorderRadius.only(bottomLeft: r, bottomRight: r));

    // The flare paints outside the card, so the popup's own surface has to
    // carry it — and with no shadow to take the larger of, it carries the flare
    // and nothing else: the two sides that meet the join, and nothing past the
    // join itself, which is what leaves the surface flush with the bar.
    final attach = popupAttachInsets(carbon, attachEdge: 'top');
    expect(attach,
        EdgeInsets.symmetric(horizontal: carbon.popupAttachRadius));
    expect(
        popupSurfaceInsets(
            popupShadowInsets(carbon, attachEdge: 'top'), attach),
        attach);
  });

  test('carbon runs one rim off the bar and round its menus', () {
    final carbon = _shipped('carbon');
    // The bar is rimmed, and a panel's rim is drawn along its *inner* edge too
    // — the edge every menu comes out of — so the card has to cover that band
    // or the theme's one line runs straight across the mouth of every popup.
    expect(carbon.panelBorderWidth, greaterThan(0));
    expect(carbon.popupGap, 0.0);

    // One line, so it cannot step where the bar's outline hands over to the
    // card's: equal widths lay the card's stroke over the very band the bar's
    // rim occupies.
    expect(carbon.panelBorder, carbon.popupBorder);
    expect(carbon.panelBorderWidth, carbon.popupBorderWidth);
    expect(carbon.panelBorder.a, greaterThan(0),
        reason: 'a rim with a transparent colour draws nothing');

    // And the covering is the *bar's* job, not the card's: the compositor
    // places the popup below the panel, so the panel paints its own rim and
    // leaves out the stretch the mouth covers. The card's surface margin is
    // therefore the flare's alone.
    expect(panelPaintsOwnRim(carbon), isTrue);
    expect(popupAttachInsets(carbon, attachEdge: 'top').top, 0.0,
        reason: 'the card reaches nowhere near the bar');
    expect(
        panelBackgroundDecoration(anchor: 'top', theme: carbon, includeRim: false)
            .border,
        isNull,
        reason: 'the decoration leaves the rim to the painter');
  });

  test('carbon draws its popups out of the same graphite as its bar', () {
    final carbon = _shipped('carbon');
    // The join carries this theme, and a colour step across it is the one thing
    // that would still read as two surfaces meeting after the gap, the shadow and
    // the rim have all been taken away. panelBackgroundDecoration paints
    // panel_background verbatim under panel_gradient = false.
    expect(carbon.popupBackground, carbon.panelBackground,
        reason: 'a card that grows out of the bar is made of the bar');
    expect(carbon.panelGradient, PanelGradient.none,
        reason: 'a fade would step across the join the flare exists to erase');
    expect(carbon.popupBackground.a, 1.0,
        reason: 'a translucent card would let the wallpaper decide which half '
            'of the join is which');
    // With no step in the fill, the rim is the only thing drawing the flare's
    // sweep — so it has to be distinguishable from both surfaces it separates.
    expect(carbon.popupBorderWidth, greaterThan(0));
    expect(carbon.popupBorder, isNot(carbon.popupBackground));
    // And a control still has to lift off the card it sits on, which it now
    // does by two of Carbon's steps rather than one.
    expect(carbon.controlSurface, isNot(carbon.popupBackground));
  });

  test('a shipped theme rims its bar only if its join can carry the line', () {
    // panel_border_width above zero draws the bar's rim along its *inner* edge
    // too, which is the edge an attached popup meets. A *flared* join takes that
    // over: the card reaches one rim-width into the panel and the arcs carry the
    // line down the card. A square butt join has nothing to carry it with, so for
    // those the two keys are still a pair — which is where moonswing and dracula
    // sit.
    for (final slug in kBuiltInThemes.keys) {
      final theme = _shipped(slug);
      if (theme.popupGap > 0 || theme.popupAttachRadius > 0) continue;
      expect(theme.panelBorderWidth, 0.0, reason: 'in $slug');
    }
  });

  test('classic95 is the grey, navy and teal of 1995', () {
    final classic = _shipped('classic95');
    // The system palette, to the value.
    expect(classic.panelBackground, const Color(0xFFC0C0C0));
    expect(classic.popupBackground, const Color(0xFFC0C0C0));
    expect(classic.accent, const Color(0xFF000080));
    expect(classic.foreground, const Color(0xFF000000));
    expect(classic.popupForeground, const Color(0xFF000000));
    expect(classic.controlSurface, const Color(0xFFFFFFFF),
        reason: 'every text box and list view was white');
    expect(classic.wallpaper, 'wallpaper-classic95.jpg');
    // Flat, flush, square and opaque: nothing in the original was any of the
    // things these keys can add.
    expect(classic.panelGradient, PanelGradient.none);
    expect(classic.panelMargin, PanelMargins.zero);
    expect(classic.panelRadius, const PanelRadii.all(0.0));
    expect(classic.popupRadius, 0.0);
    expect(classic.overlayRadius, 0.0);
    expect(classic.panelHasDecor, isFalse);
    // And nothing animated.
    expect(classic.popupEffect, PopupEffect.none);
    expect(classic.overlayEffect, OverlayEffect.none);
    // The one light theme: black type on the grey card, and the navy fill
    // carrying white the way a title bar did.
    expect(_contrast(classic.foreground, classic.panelBackground),
        greaterThan(7.0));
    expect(_contrast(kOnAccent, classic.accent), greaterThan(7.0));
    expect(classic.accentText, classic.accent,
        reason: 'navy reads on the grey card as it is');
  });

  test('classic95 raises its menus on a two-tone bevel', () {
    final classic = _shipped('classic95');
    // The lit half: a white rim on the grey card.
    expect(classic.popupBorder, const Color(0xFFFFFFFF));
    expect(classic.popupBorderWidth, greaterThan(0));
    // The dark half: a hard black line down and to the right — no blur, no
    // spread, so it is an edge rather than a shadow.
    final edge = popupShadow(classic)!;
    expect(edge.color, const Color(0xFF000000));
    expect(edge.blurRadius, 0.0);
    expect(edge.spreadRadius, 0.0);
    expect(edge.offset.dx, greaterThan(0));
    expect(edge.offset.dy, greaterThan(0));
    // Which grows the popup's surface on the two sides it falls on, and no
    // other.
    final insets = popupShadowInsets(classic);
    expect(insets.left, 0.0);
    expect(insets.top, 0.0);
    expect(insets.right, edge.offset.dx);
    expect(insets.bottom, edge.offset.dy);
    // The bar's lit top edge, which a floating menu never meets.
    expect(classic.panelBorder, const Color(0xFFFFFFFF));
    expect(classic.panelBorderWidth, greaterThan(0));
    expect(classic.popupGap, greaterThan(0));
    // Flush on three sides, which are the screen's own edges and draw no line,
    // so the painter draws the one side that is left: the lit inner edge.
    expect(panelPaintsOwnRim(classic), isTrue);
    expect(panelFlushEdges(theme: classic), {'top', 'left', 'right'});
  });

  test('midnight glows rather than casting a shadow', () {
    final midnight = _shipped('midnight');
    final glow = popupShadow(midnight)!;
    // Three things separate a bloom from a shadow, and this theme is the only
    // shipped one that does any of them.
    expect(glow.offset, Offset.zero,
        reason: 'a glow surrounds the card; a shadow falls away from it');
    expect(glow.spreadRadius, greaterThan(0));
    expect(glow.color.b, greaterThan(glow.color.r));
    expect(glow.color.b, greaterThan(glow.color.g),
        reason: 'the glow takes the accent hue, not a neutral black');

    // Zero offset is a geometric statement as much as a visual one: the shell
    // grows a floating popup's window by the shadow's reach per side, and with
    // no displacement all four sides come out equal.
    final insets = popupShadowInsets(midnight);
    expect(insets.left, insets.right);
    expect(insets.top, insets.bottom);
    expect(insets.top, insets.left);

    for (final slug in kBuiltInThemes.keys) {
      if (slug == 'midnight') continue;
      expect(popupShadow(_shipped(slug))?.spreadRadius ?? 0.0,
          lessThanOrEqualTo(0.0),
          reason: 'in $slug');
    }
  });

  test('midnight treats the type scale as part of the palette', () {
    // font_size is the body tier and every other size is a fixed ratio to it, so
    // this is the whole shell set one rung up rather than a larger label here and
    // there. It is also the only shipped theme that moves the scale at all, which
    // makes it the only one pinning that a theme *can*.
    final midnight = _shipped('midnight');
    expect(midnight.fontSize, greaterThan(ShellFontSizes.body));
    expect(midnight.textScale, greaterThan(1.0));
    for (final slug in kBuiltInThemes.keys) {
      if (slug == 'midnight') continue;
      expect(_shipped(slug).textScale, 1.0, reason: 'in $slug');
    }
  });

  test('midnight lights each pane from one corner, in four colours', () {
    // The shipped demonstration of a "corners" gradient, and the only theme
    // that uses one — on its sections, since its bar draws nothing.
    final midnight = _shipped('midnight');
    expect(midnight.panelSectionGradient, PanelGradient.corners);
    final corners = PanelCorners.of(midnight);
    final colours = [
      corners.topLeft,
      corners.topRight,
      corners.bottomRight,
      corners.bottomLeft,
    ];
    expect(colours.toSet(), hasLength(4),
        reason: 'a colour of its own in each corner');
    for (final c in colours) {
      // One opacity, as the accent fade has, so no corner reads as a patch of
      // the wallpaper showing through more than the rest.
      expect(c.a, midnight.panelSectionBackground.a);
      expect(_contrast(midnight.foreground, c.withValues(alpha: 1)),
          greaterThan(7.0),
          reason: 'the bar is read in every corner of it');
    }
    // Lit from the top-left: the far corner is the darkest of the four.
    expect(corners.topLeft.computeLuminance(),
        greaterThan(corners.bottomRight.computeLuminance()));
    for (final c in colours.take(3)) {
      expect(corners.bottomRight.computeLuminance(),
          lessThanOrEqualTo(c.computeLuminance()));
    }
    expect(panelSectionDecoration(midnight), isA<PanelCornerDecoration>());

    for (final slug in kBuiltInThemes.keys) {
      if (slug == 'midnight') continue;
      expect(_shipped(slug).panelGradient, isNot(PanelGradient.corners),
          reason: 'in $slug');
      expect(_shipped(slug).panelSectionGradient, isNot(PanelGradient.corners),
          reason: 'in $slug');
    }
  });

  test('midnight floats, and its popups are made of its panes', () {
    // glassy's rule: a bar lifted off the screen edge cannot open
    // a menu glued to it, and a menu should read as a pane dropped out of the
    // pane it came from — same gap, same corner, same rim, same weight of rim.
    final midnight = _shipped('midnight');
    expect(midnight.panelMargin.isZero, isFalse);
    expect(midnight.popupGap, midnight.panelMargin.top.toDouble());
    expect(midnight.panelSections, isTrue);
    expect(midnight.popupRadius, midnight.panelSectionRadius);
    expect(midnight.popupBorder, midnight.panelSectionBorder);
    expect(midnight.popupBorderWidth, midnight.panelSectionBorderWidth);
    expect(midnight.panelSectionBorderWidth, greaterThan(1.0),
        reason: 'a hairline thins out visibly around a corner this round');
    expect(midnight.panelSectionBorder.a, greaterThan(0),
        reason: 'a rim with a transparent colour draws nothing');
  });

  test('every shipped theme gives its popups a shape', () {
    // A shipped theme may turn its bar's rounding off — moonswing and dracula
    // both do — but a popup has no screen edge to sit flush against, so a
    // square shipped card would only ever be an oversight. Classic 95 is the
    // one exception, and it is deliberate: a rounded Win95 menu is not one.
    for (final entry in kBuiltInThemes.entries) {
      final theme =
          ThemeConfig.fromMap(TomlDocument.parse(entry.value).toMap());
      if (entry.key != 'classic95') {
        expect(theme.popupRadius, greaterThan(0), reason: 'in ${entry.key}');
      }
      expect(theme.popupBorderWidth, greaterThan(0), reason: 'in ${entry.key}');
      expect(theme.popupBorder.a, greaterThan(0), reason: 'in ${entry.key}');
    }
  });

  test('every shipped theme can be read on its own popup', () {
    // The reported bug, pinned for every shipped theme. One palette's `muted`
    // was its accent verbatim — a fill colour, chosen dark enough to carry
    // white — which put every menu header, timestamp, unit and greyed row on
    // its own card at 1.8:1. A popup is where the shell does its reading, so
    // the three colours it reads in are held to a floor here rather than to an
    // eye.
    for (final slug in kBuiltInThemes.keys) {
      final theme = _shipped(slug);
      expect(_contrast(theme.popupForeground, theme.popupBackground),
          greaterThanOrEqualTo(kTextContrast),
          reason: 'popup_foreground in $slug');
      expect(_contrast(theme.accentText, theme.popupBackground),
          greaterThanOrEqualTo(kTextContrast),
          reason: 'accentText in $slug');
      // Secondary text is held to the large-text floor rather than AA's body
      // ratio. It is the tier that is *meant* to recede, and dracula's `muted`
      // is Dracula's own comment colour — authentic to the palette it is taken
      // from, and a shade the theme would not be itself without. What the floor
      // rules out is the tier vanishing altogether, which is where moonswing had
      // it.
      expect(_contrast(theme.muted, theme.popupBackground),
          greaterThanOrEqualTo(3.0),
          reason: 'muted in $slug');
      expect(theme.muted, isNot(theme.accent),
          reason: 'secondary text in $slug is a fill colour');
    }
  });

  test('accentText lifts an accent only as far as reading it needs', () {
    // The accent stays the accent: whatever a theme fills with is what gets
    // filled, and only the *writing* moves.
    for (final slug in kBuiltInThemes.keys) {
      final theme = _shipped(slug);
      final reads =
          _contrast(theme.accent, theme.popupBackground) >= kTextContrast;
      expect(theme.accentText == theme.accent, reads,
          reason: 'an accent that already reads is handed back untouched, and '
              'one that does not is not — in $slug');
    }

    // moonswing is the case this exists for, and the one that cannot be fixed
    // by choosing a better accent: nothing that holds kOnAccent's white on a
    // button also clears 4.5:1 as text on a #2C2C2C card.
    const moonswing = ThemeConfig();
    expect(_contrast(moonswing.accent, moonswing.popupBackground), lessThan(2.0));
    expect(_contrast(moonswing.accentText, moonswing.popupBackground),
        greaterThanOrEqualTo(kTextContrast));
    // The same colour read louder, not a different one: hue and saturation are
    // held, so a maroon theme is still lettered in maroon.
    final accent = HSLColor.fromColor(moonswing.accent);
    final lifted = HSLColor.fromColor(moonswing.accentText);
    expect(lifted.hue, closeTo(accent.hue, 1.0));
    expect(lifted.saturation, closeTo(accent.saturation, 0.01));
    expect(lifted.lightness, greaterThan(accent.lightness));
  });

  test('accentText darkens instead when the card is a pale one', () {
    // Classic 95 is light, but its navy already reads on its grey card, so
    // none of the shipped themes reaches this branch — and the rule has to
    // still be "away from the surface" rather than "upwards" for one that does.
    const pale = ThemeConfig(
      accent: Color(0xFFFFE08A),
      popupBackground: Color(0xFFFAFAFA),
    );
    expect(_contrast(pale.accent, pale.popupBackground),
        lessThan(kTextContrast));
    expect(_contrast(pale.accentText, pale.popupBackground),
        greaterThanOrEqualTo(kTextContrast));
    expect(HSLColor.fromColor(pale.accentText).lightness,
        lessThan(HSLColor.fromColor(pale.accent).lightness));
  });

  test('every shipped theme comes with a wallpaper the shell installs', () {
    // A bare name, so it resolves among the installed wallpapers; and one the
    // repository actually has, or `make install` and the snap ship a theme
    // whose "Theme default" tile is empty.
    final makefile = File('Makefile').readAsStringSync();
    final snap = File('snap/snapcraft.yaml').readAsStringSync();
    final credits = File('assets/CREDITS.md').readAsStringSync();
    for (final slug in kBuiltInThemes.keys) {
      final name = _shipped(slug).wallpaper;
      expect(name, isNotEmpty, reason: slug);
      expect(name, isNot(contains('/')), reason: slug);
      expect(File('assets/$name').existsSync(), isTrue,
          reason: '$slug names assets/$name');
      expect(
        makefile.contains('assets/$name') ||
            (name.startsWith('wallpaper-') &&
                makefile.contains('assets/wallpaper-*.jpg')),
        isTrue,
        reason: '$slug: make install must install $name',
      );
      expect(
        snap.contains(name) ||
            (name.startsWith('wallpaper-') && snap.contains('wallpaper-*.jpg')),
        isTrue,
        reason: '$slug: the snap must stage $name',
      );
      expect(credits, contains('`$name`'),
          reason: '$slug: $name needs its licence in assets/CREDITS.md');
    }
  });

  test('the default theme keeps the moon', () {
    expect(_shipped(kDefaultThemeName).wallpaper, 'wallpaper.jpg');
  });

  test('toMap round-trips through TOML unchanged', () {
    for (final entry in kBuiltInThemes.entries) {
      final parsed =
          ThemeConfig.fromMap(TomlDocument.parse(entry.value).toMap());
      final written = TomlDocument.fromMap(parsed.toMap()).toString();
      expect(ThemeConfig.fromMap(TomlDocument.parse(written).toMap()), parsed,
          reason: '${entry.key} did not survive a save/load cycle');
    }
  });
}
