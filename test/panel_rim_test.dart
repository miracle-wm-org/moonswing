import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/panel_background.dart';
import 'package:moonswing_core/panel_join.dart';
import 'package:moonswing/panel_rim.dart';
import 'package:moonswing_core/theme/builtin_themes.dart';

/// A rimmed bar draws its rim along its *inner* edge too — the edge every menu
/// comes out of — and the compositor places a bar popup **below** the panel, so
/// nothing the card paints can ever reach that line. The bar has to leave it
/// out across the mouth itself, which is what these pin: the arithmetic that
/// says how much of the bar the mouth covers, and the painter that skips it.

/// The shape `carbon` ships: rimmed, attached, flared.
const _carbonish = ThemeConfig(
  panelBorder: Color(0xFF525252),
  panelBorderWidth: 1.0,
  popupGap: 0.0,
  popupAttachRadius: 12.0,
);

void main() {
  group('which themes paint their own rim', () {
    test('only a bar that is rimmed and attaches its popups', () {
      expect(panelPaintsOwnRim(_carbonish), isTrue);
      // No rim: nothing to break, and the decoration keeps building no Border
      // at all.
      expect(panelPaintsOwnRim(const ThemeConfig()), isFalse);
      // A gap, and a bar floating clear of every screen edge: the cards
      // genuinely float clear of the bar and every side of it is a boundary,
      // so the rim stays the decoration's.
      expect(
          panelPaintsOwnRim(const ThemeConfig(
            panelBorderWidth: 1.0,
            popupGap: 6.0,
            panelMargin: PanelMargins.all(8),
          )),
          isFalse);
    });

    test('or a rimmed bar lying flush against a screen edge', () {
      // The rim leaves that side out, and a `Border.all` cannot.
      expect(
          panelPaintsOwnRim(
              const ThemeConfig(panelBorderWidth: 1.0, popupGap: 6.0)),
          isTrue);
      expect(
          panelPaintsOwnRim(const ThemeConfig(
            panelBorderWidth: 1.0,
            popupGap: 6.0,
            panelMargin: PanelMargins(right: 8, bottom: 8, left: 8),
          )),
          isTrue);
    });

    test('and only then does the decoration give the rim up', () {
      // Both halves or neither: the decoration must keep its Border for every
      // theme the painter does not cover, or those bars lose their rim outright.
      expect(
          panelBackgroundDecoration(theme: _carbonish, includeRim: false)
              .border,
          isNull);
      expect(panelBackgroundDecoration(theme: _carbonish).border,
          Border.all(color: _carbonish.panelBorder, width: 1.0));
    });
  });

  group('the sides lying flush against the screen', () {
    ThemeConfig margins(PanelMargins margin, {bool join = false}) =>
        ThemeConfig(panelBorderWidth: 1.0, panelMargin: margin, panelJoin: join);

    test('are the outer side and the ends with no margin off them', () {
      expect(panelFlushEdges(theme: margins(PanelMargins.zero)),
          {'top', 'left', 'right'});
      expect(
          panelFlushEdges(
              anchor: 'bottom', theme: margins(PanelMargins.zero)),
          {'bottom', 'left', 'right'});
      // A side bar reads its margins in its own frame: `right` is its top end
      // and `top` the side against the screen's left edge.
      expect(
          panelFlushEdges(anchor: 'left', theme: margins(PanelMargins.zero)),
          {'left', 'top', 'bottom'});
    });

    test('and a margin above zero gives that side its rim back', () {
      expect(
          panelFlushEdges(theme: margins(const PanelMargins(top: 4))),
          {'left', 'right'});
      expect(
          panelFlushEdges(theme: margins(const PanelMargins(left: 4))),
          {'top', 'right'});
      expect(panelFlushEdges(theme: margins(PanelMargins.all(4))), isEmpty);
      // The side bar's top end is its `right`.
      expect(
          panelFlushEdges(
              anchor: 'left', theme: margins(const PanelMargins(right: 4))),
          {'left', 'bottom'});
    });

    test('never at an end that butts against another bar', () {
      // A side bar stops at the inner edge of the bar running across the
      // corner, so there is a bar beside its end, not the screen.
      expect(
          panelFlushEdges(
            anchor: 'left',
            theme: margins(PanelMargins.zero),
            joins: const PanelJoins(start: 32),
          ),
          {'left', 'bottom'});
      expect(
          panelFlushEdges(
            anchor: 'left',
            theme: margins(PanelMargins.zero, join: true),
            joins: const PanelJoins(start: 32, end: 28),
          ),
          {'left'});
      // The bar running across reaches the screen's side all the same.
      expect(
          panelFlushEdges(
            theme: margins(PanelMargins.zero),
            joins: const PanelJoins(start: 40),
          ),
          {'top', 'left', 'right'});
    });

    test('push the outline a rim past the box, so no line lies inside it', () {
      Rect outline(Set<String> flush, {double width = 2}) => PanelRimPainter(
            color: const Color(0xFF525252),
            width: width,
            radius: BorderRadius.zero,
            anchor: 'top',
            flush: flush,
          ).outlineRect(const Size(1600, 32));

      expect(outline(const {}), const Rect.fromLTRB(0, 0, 1600, 32));
      expect(outline(const {'top', 'left', 'right'}),
          const Rect.fromLTRB(-2, -2, 1602, 32));
      expect(outline(const {'top'}, width: 1.5),
          const Rect.fromLTRB(0, -1.5, 1600, 32));
    });

    test('repaint when they change', () {
      const base = PanelRimPainter(
        color: Color(0xFF525252),
        width: 1,
        radius: BorderRadius.zero,
        anchor: 'top',
        flush: {'top'},
      );
      expect(
          base.shouldRepaint(const PanelRimPainter(
            color: Color(0xFF525252),
            width: 1,
            radius: BorderRadius.zero,
            anchor: 'top',
            flush: {'top'},
          )),
          isFalse);
      expect(
          base.shouldRepaint(const PanelRimPainter(
            color: Color(0xFF525252),
            width: 1,
            radius: BorderRadius.zero,
            anchor: 'top',
            flush: {'top', 'left'},
          )),
          isTrue);
    });

    testWidgets('leaves no rim pixel along a flush edge', (tester) async {
      // Painted for real: a 40x20 top bar flush on top and at both ends, a 2px
      // white rim on black. The inner edge keeps its line, edge to edge.
      final key = GlobalKey();
      await tester.pumpWidget(Center(
        child: RepaintBoundary(
          key: key,
          child: Container(
            width: 40,
            height: 20,
            color: const Color(0xFF000000),
            child: CustomPaint(
              painter: const PanelRimPainter(
                color: Color(0xFFFFFFFF),
                width: 2,
                radius: BorderRadius.zero,
                anchor: 'top',
                flush: {'top', 'left', 'right'},
              ),
            ),
          ),
        ),
      ));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await tester.runAsync(() => boundary.toImage());
      final bytes = (await tester.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
      int red(int x, int y) => bytes.getUint8((y * 40 + x) * 4);
      // Top row, and the outer columns down the middle: fill, no line.
      for (var x = 0; x < 40; x++) {
        expect(red(x, 0), 0, reason: 'top row at $x');
      }
      for (var y = 0; y < 17; y++) {
        expect(red(0, y), 0, reason: 'left column at $y');
        expect(red(39, y), 0, reason: 'right column at $y');
      }
      // The inner edge, right out to both screen edges.
      expect(red(0, 19), 255);
      expect(red(20, 19), 255);
      expect(red(39, 19), 255);
      image!.dispose();
    });
  });

  group('the stretch the mouth covers', () {
    // A 1600-wide bar, a module centred at 400, a card 200 wide inside a window
    // grown by a 12px flare on each side.
    PanelRimBreak range({
      double anchorCentre = 400,
      double cardExtent = 200,
      double flare = 12,
      double panelExtent = 1600,
    }) =>
        attachedMouthRange(
          anchorCentre: anchorCentre,
          windowExtent: cardExtent + 2 * flare,
          leadingInset: flare,
          cardExtent: cardExtent,
          flare: flare,
          panelExtent: panelExtent,
        );

    test('is the card plus its flare, centred on the module', () {
      // The flare bows the card outward exactly where it meets the bar, so that
      // is the width the join occupies — breaking only the card's width would
      // leave two stubs of the bar's rim under the ears.
      expect(range(), (288.0, 512.0));
    });

    test('a square join breaks exactly the card', () {
      expect(range(flare: 0), (300.0, 500.0));
    });

    test('slides back onto the bar the way the compositor slides the popup',
        () {
      // kPopupSlide is what keeps a popup opened from a module at either end of
      // the bar on the output, and the break has to move with it or it opens
      // under empty bar. The window is 224 wide here, so the last position it
      // fits at starts at 1376.
      expect(range(anchorCentre: 1590), (1376.0, 1600.0));
      expect(range(anchorCentre: 10), (0.0, 224.0));
    });

    test('a window wider than the bar starts at the bar', () {
      // Degenerate rather than negative: clamping to a negative slack would put
      // the break off the near end.
      final wide = range(cardExtent: 2000, panelExtent: 1600);
      expect(wide.$1, lessThanOrEqualTo(0));
      expect(wide.$2, greaterThan(1600));
    });
  });

  group('the painter', () {
    const size = Size(1600, 32);

    Rect? cut(String anchor, {PanelRimBreak? gap, double width = 1.0}) =>
        PanelRimPainter(
          color: const Color(0xFF525252),
          width: width,
          radius: BorderRadius.zero,
          anchor: anchor,
          gap: gap,
        ).breakRect(anchor == 'left' || anchor == 'right'
            ? const Size(32, 1600)
            : size);

    test('cuts the inner edge, on whichever side that is', () {
      // The inner edge is the one facing the screen's interior, so it is the
      // opposite of the edge the bar is anchored to.
      expect(cut('top', gap: (300, 500)),
          const Rect.fromLTRB(300, 31, 500, 32));
      expect(cut('bottom', gap: (300, 500)),
          const Rect.fromLTRB(300, 0, 500, 1));
      expect(cut('left', gap: (300, 500)),
          const Rect.fromLTRB(31, 300, 32, 500));
      expect(cut('right', gap: (300, 500)),
          const Rect.fromLTRB(0, 300, 1, 500));
    });

    test('cuts exactly the rim\'s own thickness and no more', () {
      // A taller band would eat into the bar's *fill*, which the decoration
      // underneath draws — and the desktop would show through the hole.
      final rect = cut('top', gap: (300, 500), width: 3)!;
      expect(rect.height, 3.0);
      expect(rect.bottom, 32.0);
    });

    test('cuts nothing without a break, or for a degenerate one', () {
      expect(cut('top'), isNull);
      expect(cut('top', gap: (400, 400)), isNull);
      expect(cut('top', gap: (500, 300)), isNull);
      expect(cut('top', gap: (300, 500), width: 0), isNull);
    });

    test('repaints when the break moves and not otherwise', () {
      // Every panel on every monitor listens to the store, so a popup that
      // resizes while open — the sound slider swaps its label on every drag —
      // must not repaint bars whose break did not move.
      const base = PanelRimPainter(
        color: Color(0xFF525252),
        width: 1,
        radius: BorderRadius.zero,
        anchor: 'top',
        gap: (300, 500),
      );
      expect(base.shouldRepaint(base), isFalse);
      expect(
          base.shouldRepaint(const PanelRimPainter(
            color: Color(0xFF525252),
            width: 1,
            radius: BorderRadius.zero,
            anchor: 'top',
            gap: (301, 500),
          )),
          isTrue);
    });

    testWidgets('paints without complaint, broken or whole', (tester) async {
      for (final anchor in const ['top', 'bottom', 'left', 'right']) {
        for (final gap in <PanelRimBreak?>[null, (300, 500)]) {
          await tester.pumpWidget(Center(
            child: SizedBox(
              width: 1600,
              height: 32,
              child: CustomPaint(
                painter: PanelRimPainter(
                  color: const Color(0xFF525252),
                  width: 1,
                  // Rounded as well as square: the corner arcs are part of the
                  // same stroked outline and the break is clipped out of it, so
                  // a radius is never in the break's way.
                  radius: BorderRadius.circular(6),
                  anchor: anchor,
                  gap: gap,
                ),
              ),
            ),
          ));
          expect(tester.takeException(), isNull, reason: '$anchor $gap');
        }
      }
    });
  });

  group('the rim does not take the bar\'s clicks', () {
    // The regression this group exists for: the rim first shipped as a
    // `CustomPaint` *stacked over* the bar's content, on the reasoning that a
    // painter with no child absorbs no hits. The opposite is true — a
    // background painter's `hitTest` defaults to *every point is a hit*
    // (`hitTestSelf` is `hitTest(position) ?? true`), and only a foreground
    // painter's defaults to none — so a full-width rim over a `carbon` bar
    // swallowed every click on every module in it.
    setUp(PanelRimBreaks.instance.clearAll);
    tearDown(PanelRimBreaks.instance.clearAll);

    // A 700x32 bar — one that fits the test surface whole, so the tap
    // coordinates below are the bar's own — whose content is one tappable
    // module.
    Widget bar(ThemeConfig theme, Object? panel, VoidCallback onTap) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 700,
              height: 32,
              child: panelWithRim(
                theme: theme,
                anchor: 'top',
                panel: panel,
                content: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );

    testWidgets('a module under the rim still fires', (tester) async {
      var taps = 0;
      await tester.pumpWidget(bar(_carbonish, null, () => taps++));
      await tester.tap(find.byType(GestureDetector));
      expect(taps, 1);
    });

    testWidgets('including flush against the edge the rim is drawn on',
        (tester) async {
      // Corners and the inner edge, the way `tap_target_test` does: a centre
      // tap passes even when the line itself is eating hits.
      var taps = 0;
      await tester.pumpWidget(bar(_carbonish, null, () => taps++));
      final box = tester.getRect(find.byType(GestureDetector));
      for (final at in [
        box.topLeft + const Offset(0.5, 0.5),
        box.bottomRight - const Offset(0.5, 0.5),
        // The inner edge — where the mouth of every menu opens.
        Offset(box.center.dx, box.bottom - 0.5),
      ]) {
        await tester.tapAt(at);
      }
      expect(taps, 3);
    });

    testWidgets('and still fires with a menu open across the mouth',
        (tester) async {
      final panel = Object();
      var taps = 0;
      PanelRimBreaks.instance.set(panel, (300, 500));
      await tester.pumpWidget(bar(_carbonish, panel, () => taps++));
      // Under the break and beside it alike: the clip is a paint concern only.
      await tester.tapAt(tester.getRect(find.byType(GestureDetector)).topLeft +
          const Offset(400, 16));
      await tester.tap(find.byType(GestureDetector));
      expect(taps, 2);

      // And once the menu closes: the rim comes back whole over a bar that is
      // still taking clicks.
      PanelRimBreaks.instance.clear(panel);
      await tester.pump();
      await tester.tap(find.byType(GestureDetector));
      expect(taps, 3);
    });

    testWidgets('a theme that paints no rim is handed back untouched',
        (tester) async {
      // No wrapper at all for every other theme, so those bars keep the tree,
      // the layers and the hit test they always had.
      const theme = ThemeConfig();
      final content = SizedBox(key: UniqueKey());
      expect(
          panelWithRim(
              theme: theme, anchor: 'top', panel: null, content: content),
          same(content));

      var taps = 0;
      await tester.pumpWidget(bar(theme, null, () => taps++));
      await tester.tap(find.byType(GestureDetector));
      expect(taps, 1);
    });
  });

  group('a theme switch keeps the bar\'s modules mounted', () {
    // The regression: the clip and the rim wrap the modules only for some
    // themes, so a switch that added or dropped one moved the modules to a
    // different depth and the framework rebuilt every one of them. The clock
    // hosts the settings overlay and closes it from `dispose`, so picking
    // Dracula over Glassy in a panel opened from the clock closed the panel.
    setUp(PanelRimBreaks.instance.clearAll);
    tearDown(PanelRimBreaks.instance.clearAll);

    ThemeConfig shipped(String slug) => ThemeConfig.fromMap(
        TomlDocument.parse(kBuiltInThemes[slug]!).toMap());

    Widget bar(ThemeConfig theme, Widget content) => Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 700,
              height: 32,
              child: PanelContentFrame(
                theme: theme,
                anchor: 'top',
                panel: null,
                content: content,
              ),
            ),
          ),
        );

    testWidgets('across every shape a shipped theme gives the bar',
        (tester) async {
      // Forest's beam is the rounded bar: glassy's is square, and
      // midnight's draws nothing and leaves the rounding to its islands.
      final forest = shipped('forest');
      final dracula = shipped('dracula');
      final carbon = shipped('carbon');
      // The three shapes, or this would pass without exercising anything:
      // rounded, square and plain, and square with its own rim.
      expect(panelCornerRadius(theme: forest), isNot(BorderRadius.zero));
      expect(panelCornerRadius(theme: dracula), BorderRadius.zero);
      expect(panelPaintsOwnRim(dracula), isFalse);
      expect(panelPaintsOwnRim(carbon), isTrue);

      var created = 0;
      var disposed = 0;
      var taps = 0;
      final probe = _LifecycleProbe(
        onInit: () => created++,
        onDispose: () => disposed++,
        onTap: () => taps++,
      );
      for (final theme in [forest, dracula, carbon, forest, carbon, dracula]) {
        await tester.pumpWidget(bar(theme, probe));
      }
      expect(created, 1);
      expect(disposed, 0);

      // And it is still the same module taking the clicks.
      await tester.tap(find.byType(_LifecycleProbe));
      expect(taps, 1);
    });
  });

  group('the store', () {
    setUp(PanelRimBreaks.instance.clearAll);
    tearDown(PanelRimBreaks.instance.clearAll);

    test('is keyed per panel', () {
      final a = Object();
      final b = Object();
      PanelRimBreaks.instance.set(a, (10, 20));
      expect(PanelRimBreaks.instance.of(a), (10.0, 20.0));
      expect(PanelRimBreaks.instance.of(b), isNull);
      expect(PanelRimBreaks.instance.of(null), isNull);
    });

    test('does not notify for a break that did not move', () {
      // Every bar in the shell listens; a popup rebuilding at the same size
      // must not re-lay any of them.
      final panel = Object();
      var notifications = 0;
      void listener() => notifications++;
      PanelRimBreaks.instance.addListener(listener);
      addTearDown(() => PanelRimBreaks.instance.removeListener(listener));

      PanelRimBreaks.instance.set(panel, (10, 20));
      expect(notifications, 1);
      PanelRimBreaks.instance.set(panel, (10, 20));
      expect(notifications, 1);
      PanelRimBreaks.instance.set(panel, (10, 21));
      expect(notifications, 2);
      PanelRimBreaks.instance.clear(panel);
      expect(notifications, 3);
      PanelRimBreaks.instance.clear(panel);
      expect(notifications, 3, reason: 'nothing left to clear');
    });
  });
}

/// A module stand-in that reports its own `initState` and `dispose`.
class _LifecycleProbe extends StatefulWidget {
  const _LifecycleProbe({
    required this.onInit,
    required this.onDispose,
    required this.onTap,
  });

  final VoidCallback onInit;
  final VoidCallback onDispose;
  final VoidCallback onTap;

  @override
  State<_LifecycleProbe> createState() => _LifecycleProbeState();
}

class _LifecycleProbeState extends State<_LifecycleProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: const SizedBox.expand(),
      );
}
