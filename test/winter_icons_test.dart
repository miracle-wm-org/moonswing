import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/icons/glyph_art.dart';
import 'package:moonswing_core/icons/glyph_art_painter.dart';
import 'package:moonswing_core/icons/packs/winter.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/theme/icon_pack.dart';
import 'package:moonswing_core/theme/theme_config.dart';

/// The winter pack's drawing of [glyph], which every non-brand has.
GlyphArt _art(ShellGlyph glyph) => winterGlyph(glyph)!.art;

Widget _winter(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: ThemeScope(
      theme: const ThemeConfig(iconPack: IconPack.winter),
      child: child,
    ),
  ),
);

/// The one `CustomPaint` a drawn [ShellIcon] builds.
Finder get _drawn => find.descendant(
  of: find.byType(ShellIcon),
  matching: find.byType(CustomPaint),
);

void main() {
  group('the winter table', () {
    test('draws every glyph but the brands', () {
      for (final glyph in ShellGlyph.values) {
        final own = winterGlyph(glyph);
        if (glyph.isBrand) {
          expect(own, isNull, reason: '$glyph is its owner\'s drawing');
        } else {
          expect(own, isNotNull, reason: '$glyph');
          expect(own!.art.inks, isNotEmpty, reason: '$glyph');
        }
      }
    });

    test('every path is SVG path syntax', () {
      for (final glyph in ShellGlyph.values) {
        if (glyph.isBrand) continue;
        for (final ink in _art(glyph).inks) {
          expect(
            () => parseSvgPath(ink.d),
            returnsNormally,
            reason: '$glyph: ${ink.d}',
          );
          // A path that parses to nothing would be drawn as nothing.
          expect(
            parseSvgPath(ink.d).computeMetrics(),
            isNotEmpty,
            reason: '$glyph: ${ink.d}',
          );
        }
      }
    });

    test('every glyph stays on its grid', () {
      // Half a unit of margin: a stroke that touches the edge of the box is
      // cut by it under any pack scale of one.
      const grid = Rect.fromLTRB(0.5, 0.5, kGlyphGrid - 0.5, kGlyphGrid - 0.5);
      final outside = <String>[];
      for (final glyph in ShellGlyph.values) {
        if (glyph.isBrand) continue;
        final bounds = glyphArtBounds(_art(glyph));
        if (bounds.left < grid.left ||
            bounds.top < grid.top ||
            bounds.right > grid.right ||
            bounds.bottom > grid.bottom) {
          outside.add('${glyph.name} covers $bounds');
        }
        // And is not a speck in the middle of it.
        expect(bounds.longestSide, greaterThan(12), reason: '$glyph');
      }
      expect(outside, isEmpty);
    });

    test("every glyph has a body in the call site's colour", () {
      // The trimmings keep their own tones, so a glyph made only of them
      // could not be muted, accented or turned red by the surface drawing it.
      for (final glyph in ShellGlyph.values) {
        if (glyph.isBrand) continue;
        expect(
          _art(glyph).inks.any((ink) => ink.tone == InkTone.main),
          isTrue,
          reason: '$glyph',
        );
      }
    });

    test('no line is finer than a 16px bar can show', () {
      for (final glyph in ShellGlyph.values) {
        if (glyph.isBrand) continue;
        for (final ink in _art(glyph).inks) {
          if (ink.style == InkStyle.fill) continue;
          expect(
            ink.width * ink.scale,
            greaterThanOrEqualTo(0.85),
            reason: '$glyph: ${ink.d}',
          );
        }
      }
    });

    test('glyphs that differ by state are different drawings', () {
      const families = <List<ShellGlyph>>[
        [
          ShellGlyph.circle,
          ShellGlyph.circleFilled,
          ShellGlyph.circleDot,
          ShellGlyph.circleDotFilled,
          ShellGlyph.circleCheck,
          ShellGlyph.circlePlay,
        ],
        [ShellGlyph.square, ShellGlyph.squareFilled, ShellGlyph.squareCheck],
        [ShellGlyph.folder, ShellGlyph.folderFilled, ShellGlyph.folderOpen],
        [ShellGlyph.eye, ShellGlyph.eyeSlash],
        [ShellGlyph.bell, ShellGlyph.bellSlash],
        [ShellGlyph.microphone, ShellGlyph.microphoneSlash],
        [
          ShellGlyph.volumeHigh,
          ShellGlyph.volumeLow,
          ShellGlyph.volumeOff,
          ShellGlyph.volumeMuted,
        ],
        [
          ShellGlyph.batteryFull,
          ShellGlyph.batteryThreeQuarters,
          ShellGlyph.batteryHalf,
          ShellGlyph.batteryQuarter,
          ShellGlyph.batteryEmpty,
        ],
        [
          ShellGlyph.temperatureLow,
          ShellGlyph.temperatureHalf,
          ShellGlyph.temperatureHigh,
        ],
        [ShellGlyph.play, ShellGlyph.circlePlay, ShellGlyph.pause],
        [ShellGlyph.stop, ShellGlyph.squareFilled],
        [
          ShellGlyph.calendar,
          ShellGlyph.calendarDays,
          ShellGlyph.calendarDay,
          ShellGlyph.calendarCheck,
        ],
        [ShellGlyph.copy, ShellGlyph.duplicate],
        [ShellGlyph.user, ShellGlyph.userPlus, ShellGlyph.userGear],
        [ShellGlyph.check, ShellGlyph.checkDouble],
        [ShellGlyph.search, ShellGlyph.searchDollar],
        [ShellGlyph.undo, ShellGlyph.redo],
        [ShellGlyph.skipBack, ShellGlyph.skipForward],
        [ShellGlyph.moonRise, ShellGlyph.moonSet],
        [ShellGlyph.location, ShellGlyph.placeMarker, ShellGlyph.myLocation],
        [
          ShellGlyph.arrowUp,
          ShellGlyph.arrowDown,
          ShellGlyph.arrowLeft,
          ShellGlyph.arrowRight,
        ],
        [
          ShellGlyph.chevronUp,
          ShellGlyph.chevronDown,
          ShellGlyph.chevronLeft,
          ShellGlyph.chevronRight,
        ],
        [ShellGlyph.caretUp, ShellGlyph.caretDown],
      ];
      for (final family in families) {
        for (var i = 0; i < family.length; i++) {
          for (var j = i + 1; j < family.length; j++) {
            expect(
              identical(_art(family[i]), _art(family[j])),
              isFalse,
              reason: '${family[i]} and ${family[j]}',
            );
            expect(
              winterGlyph(family[i]),
              isNot(winterGlyph(family[j])),
              reason: '${family[i]} and ${family[j]}',
            );
          }
        }
      }
    });

    test('a state is told by ink, not by a tint', () {
      // A ring and a filled ring, a box and a filled box, a folder and a
      // filled folder: the difference is in the call site's colour, so it
      // survives a surface that draws both in white.
      int fills(ShellGlyph glyph) => _art(glyph).inks
          .where((i) => i.tone == InkTone.main && i.style == InkStyle.fill)
          .length;
      expect(
        fills(ShellGlyph.circleFilled),
        greaterThan(fills(ShellGlyph.circle)),
      );
      expect(
        fills(ShellGlyph.squareFilled),
        greaterThan(fills(ShellGlyph.square)),
      );
      expect(
        fills(ShellGlyph.folderFilled),
        greaterThan(fills(ShellGlyph.folder)),
      );
      // A struck-out glyph is the glyph and one more line.
      for (final (plain, struck) in const [
        (ShellGlyph.bell, ShellGlyph.bellSlash),
        (ShellGlyph.eye, ShellGlyph.eyeSlash),
        (ShellGlyph.microphone, ShellGlyph.microphoneSlash),
      ]) {
        expect(
          _art(struck).inks.length,
          _art(plain).inks.length + 1,
          reason: '$struck',
        );
        expect(_art(struck).inks.last.tone, InkTone.main, reason: '$struck');
      }
      // Five batteries are five counts of charge.
      int charge(ShellGlyph glyph) =>
          _art(glyph).inks.where((i) => i.tone == InkTone.berry).length;
      expect(
        [
          charge(ShellGlyph.batteryEmpty),
          charge(ShellGlyph.batteryQuarter),
          charge(ShellGlyph.batteryHalf),
          charge(ShellGlyph.batteryThreeQuarters),
          charge(ShellGlyph.batteryFull),
        ],
        [0, 1, 2, 3, 4],
      );
    });

    test('the same drawing is the same glyph', () {
      expect(winterGlyph(ShellGlyph.bell), winterGlyph(ShellGlyph.bell));
      expect(
        winterGlyph(ShellGlyph.bell).hashCode,
        winterGlyph(ShellGlyph.bell).hashCode,
      );
      // The chevrons the default pack names twice are one drawing here.
      expect(
        winterGlyph(ShellGlyph.expandMore),
        winterGlyph(ShellGlyph.chevronDown),
      );
    });
  });

  group('parseSvgPath', () {
    Rect bounds(String d) => parseSvgPath(d).getBounds();

    test('reads absolute and relative lines', () {
      expect(bounds('M2 3L10 3L10 9'), const Rect.fromLTRB(2, 3, 10, 9));
      expect(bounds('m2 3l8 0l0 6'), const Rect.fromLTRB(2, 3, 10, 9));
      expect(bounds('M2 3H10V9'), const Rect.fromLTRB(2, 3, 10, 9));
      expect(bounds('M2 3h8v6'), const Rect.fromLTRB(2, 3, 10, 9));
    });

    test('repeats a command over the arguments that follow', () {
      // After a move, more pairs are lines; after any other command, more of
      // the same.
      expect(bounds('M1 1 5 1 5 7'), const Rect.fromLTRB(1, 1, 5, 7));
      expect(bounds('m1 1 4 0 0 6'), const Rect.fromLTRB(1, 1, 5, 7));
      expect(bounds('M0 0h2 3v1 4'), const Rect.fromLTRB(0, 0, 5, 5));
    });

    test('reads numbers run together', () {
      // A sign or a second point starts a new number with no separator.
      expect(bounds('M2-3L10-3'), const Rect.fromLTRB(2, -3, 10, -3));
      expect(bounds('M.5.5L4.5.5'), const Rect.fromLTRB(0.5, 0.5, 4.5, 0.5));
      expect(bounds('M1,1,5,1'), const Rect.fromLTRB(1, 1, 5, 1));
      expect(bounds('M1e1 2E0L2e1 2'), const Rect.fromLTRB(10, 2, 20, 2));
      expect(bounds('M1.5e-1 0L1 0').left, closeTo(0.15, 1e-6));
    });

    test('closes a contour back to where it began', () {
      final path = parseSvgPath('M2 2h6v6z');
      expect(path.contains(const Offset(7, 4)), isTrue);
      expect(path.contains(const Offset(3, 7)), isFalse);
      // A relative command after a close starts from the contour's start.
      expect(bounds('M2 2h6v6zl-1 0').left, 1);
    });

    test('reads curves and their smooth forms', () {
      final cubic = parseSvgPath('M0 0C0 10 10 10 10 0');
      expect(cubic.getBounds().right, 10);
      expect(cubic.computeMetrics().single.length, greaterThan(10));

      // `S` mirrors the last control point: the second half of this wave
      // goes as far below the line as the first went above it.
      final wave = parseSvgPath('M0 0C0 4 4 4 4 0S8-4 8 0');
      expect(wave.contains(const Offset(2, 2)), isTrue);
      expect(wave.contains(const Offset(6, -2)), isTrue);
      expect(
        parseSvgPath('M0 0c0 4 4 4 4 0s4-4 4 0').getBounds(),
        wave.getBounds(),
      );

      final quad = parseSvgPath('M0 0Q4 8 8 0T16 0');
      expect(quad.contains(const Offset(4, 2)), isTrue);
      expect(quad.contains(const Offset(12, -2)), isTrue);
      expect(parseSvgPath('M0 0q4 8 8 0t8 0').getBounds(), quad.getBounds());
    });

    test('reads arcs, with their flags run together', () {
      // A full circle of radius 5 about (12, 12), as two half turns.
      final circle = parseSvgPath('M7 12a5 5 0 1 0 10 0a5 5 0 1 0-10 0z');
      final r = circle.getBounds();
      expect(r.left, closeTo(7, 1e-3));
      expect(r.right, closeTo(17, 1e-3));
      expect(r.top, closeTo(7, 1e-3));
      expect(r.bottom, closeTo(17, 1e-3));
      expect(circle.contains(const Offset(12, 12)), isTrue);
      expect(circle.contains(const Offset(7.5, 7.5)), isFalse);

      // The flags are single digits, and minified paths give them no
      // separator: `a5 5 0 1010 0` is large-arc 1, sweep 0, then 10 0.
      final packed = parseSvgPath('M7 12a5 5 0 1010 0a5 5 0 10-10 0z');
      expect(packed.getBounds().top, closeTo(7, 1e-3));
      expect(packed.getBounds().bottom, closeTo(17, 1e-3));

      // The sweep flag picks the side the arc bulges to.
      final under = parseSvgPath('M0 0A5 5 0 0 0 10 0').getBounds();
      final over = parseSvgPath('M0 0A5 5 0 0 1 10 0').getBounds();
      expect(under.bottom, closeTo(5, 1e-3));
      expect(over.top, closeTo(-5, 1e-3));
    });

    test('refuses what is not a path', () {
      for (final bad in const [
        'hello',
        'M',
        'M1',
        'M1 2L',
        'M1 2L3',
        '1 2 3 4',
        'M1 2X3 4',
        'M1 2A5 5 0 2 0 10 0',
        'M1 2L3 4..5',
        'M1 2L3 -',
      ]) {
        expect(
          () => parseSvgPath(bad),
          throwsFormatException,
          reason: '"$bad"',
        );
      }
    });

    test('glyphPath answers the same path for the same data', () {
      expect(identical(glyphPath('M1 1h5'), glyphPath('M1 1h5')), isTrue);
    });
  });

  group('candyStripes', () {
    double length(Path path) =>
        path.computeMetrics().fold(0.0, (sum, m) => sum + m.length);

    test('a short cane still has a stripe', () {
      // Shorter than one period of stripe and gap.
      final stripes = candyStripes('M4 12h3', 2.4);
      expect(stripes.computeMetrics(), hasLength(1));
      expect(length(stripes), lessThanOrEqualTo(3));
    });

    test('a long cane is striped along its whole length, stick showing', () {
      final stripes = candyStripes('M4 12h16', 2.4);
      final count = stripes.computeMetrics().length;
      expect(count, greaterThan(2));
      // Stripes cover less than half of it: it is a white stick with red
      // bands, not a red one.
      expect(length(stripes), lessThan(8));
      // And the ends are stick: the stripes sit inside the line.
      final r = stripes.getBounds();
      expect(r.left, greaterThan(4));
      expect(r.right, lessThan(20));
      // Symmetrically, so a cross has no heavy end.
      expect(r.left - 4, closeTo(20 - r.right, 1e-6));
    });

    test('every contour of a path is striped', () {
      final stripes = candyStripes('M4 6h16M4 18h16', 2.4);
      final ys = {
        for (final m in stripes.computeMetrics())
          m.getTangentForOffset(0)!.position.dy,
      };
      expect(ys, {6.0, 18.0});
    });

    test('every candy ink in the pack has room for a stripe', () {
      for (final glyph in ShellGlyph.values) {
        if (glyph.isBrand) continue;
        for (final ink in _art(glyph).inks) {
          if (ink.style != InkStyle.candy) continue;
          expect(
            candyStripes(ink.d, ink.width).computeMetrics(),
            isNotEmpty,
            reason: '$glyph: ${ink.d}',
          );
        }
      }
    });
  });

  group('painting', () {
    test('a trimming keeps its tone and takes the body\'s alpha', () {
      const main = Color(0x80112233);
      expect(inkColor(InkTone.main, main), main);
      for (final tone in InkTone.values) {
        expect(inkColor(tone, main).a, closeTo(main.a, 1e-6), reason: '$tone');
      }
      expect(inkColor(InkTone.berry, const Color(0xFF112233)), kInkBerry);
    });

    test('every glyph paints, at a bar\'s size and at a card\'s', () {
      for (final size in const [12.0, 16.0, 96.0]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        for (final glyph in ShellGlyph.values) {
          if (glyph.isBrand) continue;
          paintGlyphArt(
            canvas,
            Offset.zero & Size.square(size),
            _art(glyph),
            const Color(0xFFEAF4FF),
          );
        }
        recorder.endRecording().dispose();
      }
    });

    test('an empty box paints nothing rather than dividing by it', () {
      final recorder = ui.PictureRecorder();
      paintGlyphArt(
        Canvas(recorder),
        Rect.zero,
        _art(ShellGlyph.bell),
        const Color(0xFFFFFFFF),
      );
      recorder.endRecording().dispose();
    });
  });

  group('ShellIcon under winter', () {
    testWidgets('draws the art, in a box of the size asked for', (
      tester,
    ) async {
      await tester.pumpWidget(
        _winter(const ShellIcon(ShellGlyph.bell, size: 16)),
      );
      expect(_drawn, findsOneWidget);
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(FaIcon), findsNothing);
      // The layout box is the size asked for; the drawing is the pack's
      // optical scale of it, overflowing evenly.
      expect(tester.getSize(find.byType(ShellIcon)), const Size(16, 16));
      expect(
        tester.getSize(_drawn),
        Size.square(16 * IconPack.winter.opticalScale),
      );
      expect(
        tester.getCenter(_drawn),
        tester.getCenter(find.byType(ShellIcon)),
      );
    });

    testWidgets('every glyph builds and lays out', (tester) async {
      await tester.pumpWidget(
        _winter(
          Wrap(
            children: [
              for (final glyph in ShellGlyph.values)
                ShellIcon(glyph, size: 16, color: const Color(0xFFEAF4FF)),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        _drawn,
        findsNWidgets(ShellGlyph.values.where((g) => !g.isBrand).length),
      );
    });

    testWidgets('a brand is still Font Awesome\'s', (tester) async {
      await tester.pumpWidget(
        _winter(const ShellIcon(ShellGlyph.github, size: 16)),
      );
      expect(find.byType(FaIcon), findsOneWidget);
      expect(_drawn, findsNothing);
    });

    testWidgets('size and colour come from the ambient IconTheme', (
      tester,
    ) async {
      await tester.pumpWidget(
        _winter(
          const IconTheme(
            data: IconThemeData(
              size: 20,
              color: Color(0xFF336699),
              opacity: 0.5,
            ),
            child: ShellIcon(ShellGlyph.close),
          ),
        ),
      );
      expect(tester.getSize(find.byType(ShellIcon)), const Size(20, 20));
      // The painter is the icon's own; what it was handed is read off it.
      final painter = tester.widget<CustomPaint>(_drawn).painter! as dynamic;
      final color = painter.color as Color;
      expect(color.r, closeTo(0x33 / 255, 1e-6));
      expect(color.g, closeTo(0x66 / 255, 1e-6));
      expect(color.b, closeTo(0x99 / 255, 1e-6));
      expect(color.a, closeTo(0.5, 1e-6));
    });

    testWidgets("a call site's own size and colour beat the ambient ones", (
      tester,
    ) async {
      await tester.pumpWidget(
        _winter(
          const IconTheme(
            data: IconThemeData(size: 20, color: Color(0xFF336699)),
            child: ShellIcon(
              ShellGlyph.close,
              size: 12,
              color: Color(0xFFE5484D),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(ShellIcon)), const Size(12, 12));
      final painter = tester.widget<CustomPaint>(_drawn).painter! as dynamic;
      expect(painter.color, const Color(0xFFE5484D));
    });

    testWidgets('a drawn icon takes no hits meant for what holds it', (
      tester,
    ) async {
      // Its paint is a `painter:`, which answers every point as a hit — but
      // only inside the icon's own box, like a font glyph's.
      var taps = 0;
      await tester.pumpWidget(
        _winter(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.square(
              dimension: 40,
              child: Center(child: ShellIcon(ShellGlyph.close, size: 16)),
            ),
          ),
        ),
      );
      await tester.tapAt(tester.getCenter(find.byType(ShellIcon)));
      await tester.tapAt(
        tester.getTopLeft(find.byType(GestureDetector)) + const Offset(2, 2),
      );
      expect(taps, 2);
    });

    testWidgets('it names itself to an accessibility client when asked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _winter(
          const ShellIcon(ShellGlyph.bell, size: 16, semanticLabel: 'Alerts'),
        ),
      );
      expect(find.bySemanticsLabel('Alerts'), findsOneWidget);
      handle.dispose();
    });
  });
}
