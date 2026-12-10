/// The procedural materials, each drawn once as a seamless tile.
///
/// A tile is generated at the screen's pixel density, cached as a `ui.Image`
/// ([MaterialTiles]) and painted through an [ImageShader] that repeats it — so
/// the thousands of grain lines, stones and ridges below are walked **once per
/// material and tint**, never per frame and never per surface. Every bar on
/// every monitor, every popup and every root shares the same tile: the shell is
/// one isolate, and an image made in it is good in any of its views.
///
/// Every tile is drawn in one canonical frame: **x runs along the grain** — the
/// length of a plank, the axis of a trunk — and y across it. A surface whose
/// grain runs some other way rotates the shader, never the drawing
/// ([materialShaderTransform]).
///
/// Seamless is a property each painter has to earn: anything near one edge is
/// drawn again one tile over, and anything that wanders (a grain line, a
/// ridge) wanders on [PeriodicNoise1D], whose lattice closes on itself at the
/// tile's edge.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:moonswing_core/decor/seeded_random.dart';
import 'package:moonswing_core/theme/surface_material.dart';

/// [color] moved along its lightness ramp by [amount] (−1…1), hue and
/// saturation kept, opaque.
Color shade(Color color, double amount) {
  final hsl = HSLColor.fromColor(color.withValues(alpha: 1));
  return hsl.withLightness(unit(hsl.lightness + amount)).toColor();
}

/// [color] with its hue turned by [degrees] and saturation scaled by [sat].
Color tone(Color color, {double degrees = 0, double sat = 1, double light = 0}) {
  final hsl = HSLColor.fromColor(color.withValues(alpha: 1));
  return hsl
      .withHue((hsl.hue + degrees) % 360)
      .withSaturation(unit(hsl.saturation * sat))
      .withLightness(unit(hsl.lightness + light))
      .toColor();
}

/// A tile's size in logical pixels, in the canonical frame (x along the
/// grain).
Size materialTileSize(SurfaceMaterial material) => switch (material) {
      SurfaceMaterial.wood => const Size(384, 96),
      SurfaceMaterial.stone => const Size(168, 168),
      SurfaceMaterial.bark => const Size(208, 120),
      SurfaceMaterial.moss => const Size(128, 128),
      SurfaceMaterial.leaves => const Size(240, 120),
      SurfaceMaterial.canopy => const Size(240, 120),
      SurfaceMaterial.none => const Size(1, 1),
    };

/// Draws [material]'s tile, in [tint], into [canvas] over
/// [materialTileSize]. Pure drawing: the caller owns the recorder.
void paintMaterialTile(Canvas canvas, SurfaceMaterial material, Color tint) {
  final size = materialTileSize(material);
  final seed = mixSeed([material.index, 0x5EED]);
  switch (material) {
    case SurfaceMaterial.wood:
      _paintWood(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.stone:
      _paintStone(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.bark:
      _paintBark(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.moss:
      _paintMoss(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.leaves:
      _paintLeaves(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.canopy:
      _paintCanopy(canvas, size, tint, SeededRandom(seed));
    case SurfaceMaterial.none:
      break;
  }
}

// ---------------------------------------------------------------------------
// Wood
// ---------------------------------------------------------------------------

/// Two boards to a tile, each with its own tone, a butt joint or two, a knot
/// or two that the grain swings round, and forty-odd grain lines wandering on
/// two scales.
void _paintWood(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final w = size.width;
  final h = size.height;
  canvas.drawRect(Offset.zero & size, Paint()..color = shade(tint, 0));
  const boards = 2;
  final boardH = h / boards;

  for (var b = 0; b < boards; b++) {
    final top = b * boardH;
    final board = Rect.fromLTWH(0, top, w, boardH);
    final boardTone = tone(tint,
        degrees: rng.jitter(4), light: rng.jitter(0.045), sat: rng.range(0.9, 1.1));
    // The board's own sheen: lighter through its middle, as a plank's crown
    // catches more light than its edges.
    canvas.drawRect(
      board,
      Paint()
        ..shader = ui.Gradient.linear(
          board.topCenter,
          board.bottomCenter,
          [shade(boardTone, -0.05), shade(boardTone, 0.035), shade(boardTone, -0.06)],
          const [0.0, 0.45, 1.0],
        ),
    );

    // Knots, wrapped across the tile's long edge.
    final knots = <(double, double, double)>[];
    final knotCount = rng.nextInt(3);
    for (var k = 0; k < knotCount; k++) {
      knots.add((
        rng.range(0, w),
        top + rng.range(boardH * 0.25, boardH * 0.75),
        rng.range(3.2, 6.5),
      ));
    }

    canvas.save();
    canvas.clipRect(board);
    final lines = (boardH / 1.7).round();
    final noise = PeriodicNoise1D(rng.nextUint32(), 12);
    final drift = PeriodicNoise1D(rng.nextUint32(), 5);
    for (var i = 0; i < lines; i++) {
      final y0 = top + (i + rng.range(0.1, 0.9)) * (boardH / lines);
      final amp = rng.range(0.8, 2.6);
      final phase = rng.range(0, 12);
      final path = Path();
      for (var x = 0.0; x <= w + 0.01; x += 3) {
        final u = x / w;
        var y = y0 +
            amp * noise.fbm(u * 12 + phase) +
            1.8 * drift.at(u * 5 + i * 0.05);
        for (final (kx, ky, r) in knots) {
          final dx = _wrapped(x - kx, w);
          final dy = y0 - ky;
          final reach = r * 2.4;
          final fall = math.exp(-(dx * dx) / (2 * reach * reach));
          final near = math.exp(-dy.abs() / (r * 2.2));
          y += (dy >= 0 ? 1 : -1) * r * 1.7 * fall * near;
        }
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final dark = rng.chance(0.7);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rng.range(0.45, 1.25)
          ..color = (dark
                  ? shade(boardTone, -rng.range(0.08, 0.2))
                  : shade(boardTone, rng.range(0.04, 0.1)))
              .withValues(alpha: rng.range(0.35, 0.8)),
      );
    }

    // Pores: short dashes along the grain, the texture under the figure.
    final pores = Float32List(2 * 2 * 260);
    for (var p = 0; p < 260; p++) {
      final x = rng.range(0, w);
      final y = top + rng.range(0, boardH);
      final len = rng.range(1.0, 3.5);
      pores
        ..[p * 4] = x
        ..[p * 4 + 1] = y
        ..[p * 4 + 2] = x + len
        ..[p * 4 + 3] = y;
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      pores,
      Paint()
        ..strokeWidth = 0.6
        ..color = shade(boardTone, -0.18).withValues(alpha: 0.35),
    );

    for (final (kx, ky, r) in knots) {
      for (final dx in [0.0, -w, w]) {
        _paintKnot(canvas, Offset(kx + dx, ky), r, boardTone, rng);
      }
    }

    // Butt joints: where one board ends and the next begins along the run.
    final joints = 1;
    for (var j = 0; j < joints; j++) {
      final x = rng.range(20, w - 20);
      canvas.drawLine(Offset(x, top), Offset(x, top + boardH),
          Paint()
            ..strokeWidth = 1.4
            ..color = shade(boardTone, -0.3).withValues(alpha: 0.9));
      canvas.drawLine(Offset(x + 1.2, top), Offset(x + 1.2, top + boardH),
          Paint()
            ..strokeWidth = 0.7
            ..color = shade(boardTone, 0.12).withValues(alpha: 0.5));
      // Nail heads either side of the joint.
      for (final side in [-4.5, 5.5]) {
        for (final f in [0.3, 0.7]) {
          final c = Offset(x + side, top + boardH * f);
          canvas.drawCircle(c, 1.3, Paint()..color = shade(tint, -0.32));
          canvas.drawCircle(c.translate(-0.35, -0.35), 0.6,
              Paint()..color = shade(tint, 0.05).withValues(alpha: 0.6));
        }
      }
    }
    canvas.restore();

    // The seam between this board and the next: a groove, dark above a lit lip.
    final seamY = top + boardH;
    canvas.drawLine(Offset(0, seamY - 0.6), Offset(w, seamY - 0.6),
        Paint()
          ..strokeWidth = 1.3
          ..color = shade(tint, -0.3).withValues(alpha: 0.95));
    canvas.drawLine(Offset(0, (seamY + 0.7) % h), Offset(w, (seamY + 0.7) % h),
        Paint()
          ..strokeWidth = 0.7
          ..color = shade(tint, 0.12).withValues(alpha: 0.45));
  }
}

void _paintKnot(
    Canvas canvas, Offset c, double r, Color tint, SeededRandom rng) {
  final oval = Rect.fromCenter(center: c, width: r * 2.6, height: r * 1.6);
  canvas.drawOval(
    oval,
    Paint()
      ..shader = ui.Gradient.radial(
        c,
        r * 1.3,
        [shade(tint, -0.34), shade(tint, -0.2), shade(tint, -0.06).withValues(alpha: 0)],
        const [0.0, 0.55, 1.0],
      ),
  );
  for (var ring = 1; ring <= 3; ring++) {
    final f = ring / 3.2;
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 2.6 * f, height: r * 1.6 * f),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = shade(tint, -0.4).withValues(alpha: 0.55),
    );
  }
  canvas.drawCircle(c, r * 0.28, Paint()..color = shade(tint, -0.45));
}

/// [d] folded into `(-period/2, period/2]`: the shortest way round a tile.
double _wrapped(double d, double period) {
  var v = d % period;
  if (v > period / 2) v -= period;
  if (v <= -period / 2) v += period;
  return v;
}

// ---------------------------------------------------------------------------
// Stone
// ---------------------------------------------------------------------------

/// Coursed stone: rows of uneven height, each laid with stones of uneven
/// length, every one a slightly bowed and rounded block shaded as a lump lit
/// from the upper left, bedded in thin dark mortar, speckled, sometimes
/// cracked, and with moss gathering in the joints below.
void _paintStone(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final s = size.width;
  final mortar = shade(tint, -0.22);
  canvas.drawRect(Offset.zero & size, Paint()..color = mortar);
  _speckle(canvas, size, shade(tint, -0.3), 500, rng, alpha: 0.5);

  final mossGreen = HSLColor.fromAHSL(
          1, 95, 0.42, unit(HSLColor.fromColor(tint).lightness * 0.7 + 0.1))
      .toColor();

  // Course heights summing exactly to the tile, so it repeats down as well as
  // along.
  final heights = _partition(rng, s, 4, 0.28);
  var y = 0.0;
  for (final rowH in heights) {
    final widths = _partition(rng, s, 3 + rng.nextInt(2), 0.4);
    var x = rng.range(0, s);
    for (final w in widths) {
      final rect = Rect.fromLTWH(x + 1.1, y + 1.1, w - 2.2, rowH - 2.2);
      final shape = _stoneShape(rng, rect);
      final stoneTone = tone(tint,
          degrees: rng.jitter(12),
          light: rng.jitter(0.06),
          sat: rng.range(0.7, 1.3));
      final crack = rng.chance(0.25);
      final mossy = rng.chance(0.5);
      final detail = rng.nextUint32();
      for (final dx in [-s, 0.0]) {
        for (final dy in [-s, 0.0, s]) {
          if (dy != 0 && y + dy > s) continue;
          _paintStoneBlock(canvas, shape.shift(Offset(dx, dy)),
              rect.shift(Offset(dx, dy)), stoneTone, crack, mossy, mossGreen,
              SeededRandom(detail));
        }
      }
      x += w;
    }
    y += rowH;
  }
}

/// [total] split into [parts] pieces of jittered length that sum to it.
List<double> _partition(SeededRandom rng, double total, int parts, double jitter) {
  final raw = [for (var i = 0; i < parts; i++) 1 + rng.range(-jitter, jitter)];
  final sum = raw.fold(0.0, (a, b) => a + b);
  return [for (final r in raw) r / sum * total];
}

/// A block inside [r]: a rounded rectangle whose four sides bow in or out a
/// little and whose corners are cut unevenly, so no two read as a tile.
Path _stoneShape(SeededRandom rng, Rect r) {
  final rad = math.min(r.width, r.height) * rng.range(0.22, 0.4);
  double j(double v) => rng.jitter(v);
  final tl = r.topLeft.translate(j(1.5), j(1.5));
  final tr = r.topRight.translate(j(1.5), j(1.5));
  final br = r.bottomRight.translate(j(1.5), j(1.5));
  final bl = r.bottomLeft.translate(j(1.5), j(1.5));
  final path = Path()..moveTo(tl.dx + rad, tl.dy);
  void side(Offset a, Offset b, Offset corner, Offset next) {
    final mid = (a + b) / 2;
    final normal = Offset(-(b - a).dy, (b - a).dx) / (b - a).distance;
    final bow = mid + normal * j(1.6);
    path.quadraticBezierTo(bow.dx, bow.dy, b.dx, b.dy);
    path.quadraticBezierTo(corner.dx, corner.dy, next.dx, next.dy);
  }
  side(Offset(tl.dx + rad, tl.dy), Offset(tr.dx - rad, tr.dy), tr,
      Offset(tr.dx, tr.dy + rad));
  side(Offset(tr.dx, tr.dy + rad), Offset(br.dx, br.dy - rad), br,
      Offset(br.dx - rad, br.dy));
  side(Offset(br.dx - rad, br.dy), Offset(bl.dx + rad, bl.dy), bl,
      Offset(bl.dx, bl.dy - rad));
  side(Offset(bl.dx, bl.dy - rad), Offset(tl.dx, tl.dy + rad), tl,
      Offset(tl.dx + rad, tl.dy));
  path.close();
  return path;
}

void _paintStoneBlock(Canvas canvas, Path p, Rect r, Color stoneTone,
    bool crack, bool mossy, Color mossGreen, SeededRandom rng) {
  // Its shadow in the mortar, cast down and right.
  canvas.drawPath(
    p.shift(const Offset(0.8, 1.2)),
    Paint()
      ..color = const Color(0x99000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.0),
  );
  final c = r.center;
  final reach = r.longestSide * 0.75;
  canvas.drawPath(
    p,
    Paint()
      ..shader = ui.Gradient.radial(
        c.translate(-r.width * 0.22, -r.height * 0.3),
        reach,
        [shade(stoneTone, 0.12), shade(stoneTone, 0.0), shade(stoneTone, -0.13)],
        const [0.0, 0.55, 1.0],
      ),
  );
  canvas.save();
  canvas.clipPath(p);
  final n = (r.width * r.height / 14).round();
  for (var i = 0; i < n; i++) {
    final o = Offset(r.left + rng.range(0, r.width), r.top + rng.range(0, r.height));
    canvas.drawCircle(
      o,
      rng.range(0.3, 0.85),
      Paint()
        ..color = (rng.chance(0.5) ? shade(stoneTone, 0.17) : shade(stoneTone, -0.17))
            .withValues(alpha: rng.range(0.25, 0.6)),
    );
  }
  // Strata: a couple of faint bands across the block.
  for (var i = 0; i < 2; i++) {
    final yy = r.top + rng.range(0.2, 0.8) * r.height;
    canvas.drawLine(
      Offset(r.left, yy),
      Offset(r.right, yy + rng.jitter(3)),
      Paint()
        ..strokeWidth = rng.range(1.5, 3.5)
        ..color = shade(stoneTone, rng.jitter(0.08)).withValues(alpha: 0.25),
    );
  }
  if (crack) {
    final path = Path()..moveTo(r.left + rng.range(0, r.width), r.top);
    var q = Offset(r.left + rng.range(0, r.width), r.top);
    for (var t = 0.25; t <= 1.0; t += 0.25) {
      q = Offset(q.dx + rng.jitter(5), r.top + r.height * t);
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = shade(stoneTone, -0.3).withValues(alpha: 0.85));
  }
  canvas.restore();
  // The lit shoulder on the upper left, and the turned-away edge below.
  canvas.save();
  canvas.clipRect(Rect.fromLTRB(r.left - 2, r.top - 2, r.right, r.top + r.height * 0.4));
  canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = shade(stoneTone, 0.2).withValues(alpha: 0.6));
  canvas.restore();
  if (mossy) {
    final at = Offset(r.left + rng.range(0.1, 0.9) * r.width, r.bottom);
    _mossClump(canvas, at, rng.range(4, 9), mossGreen, rng);
  }
}

void _mossClump(
    Canvas canvas, Offset at, double size, Color green, SeededRandom rng) {
  for (var i = 0; i < 14; i++) {
    final o = at.translate(rng.jitter(size), rng.jitter(size * 0.6));
    canvas.drawCircle(
      o,
      rng.range(0.6, 1.8),
      Paint()
        ..color = tone(green, degrees: rng.jitter(10), light: rng.jitter(0.08))
            .withValues(alpha: rng.range(0.55, 0.95)),
    );
  }
}

void _speckle(Canvas canvas, Size size, Color color, int count,
    SeededRandom rng, {double alpha = 0.6}) {
  final pts = Float32List(count * 2);
  for (var i = 0; i < count; i++) {
    pts[i * 2] = rng.range(0, size.width);
    pts[i * 2 + 1] = rng.range(0, size.height);
  }
  canvas.drawRawPoints(
    ui.PointMode.points,
    pts,
    Paint()
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: alpha),
  );
}

// ---------------------------------------------------------------------------
// Bark
// ---------------------------------------------------------------------------

/// Plates of bark: ridges running along the trunk, each broken into segments
/// that taper into the fissures between them, lit along one flank and shaded
/// along the other, with lichen on a few.
void _paintBark(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final l = size.width;
  final d = size.height;
  final fissure = shade(tint, -0.16);
  canvas.drawRect(Offset.zero & size, Paint()..color = fissure);
  // Depth in the fissures: a darker core line down each one is drawn by the
  // plates' own shadows, so the ground only needs grain.
  _speckle(canvas, size, shade(tint, -0.24), 300, rng, alpha: 0.6);

  final lichen = HSLColor.fromAHSL(1, 78, 0.22,
          unit(HSLColor.fromColor(tint).lightness + 0.32))
      .toColor();

  const ridges = 5;
  final spacing = d / ridges;
  for (var r = 0; r < ridges; r++) {
    final y0 = (r + 0.5) * spacing + rng.jitter(spacing * 0.12);
    final halfW = spacing * rng.range(0.5, 0.62);
    final wander = PeriodicNoise1D(rng.nextUint32(), 8);
    final girth = PeriodicNoise1D(rng.nextUint32(), 10);
    // Segments along the run, summing to the tile so the ridge closes on
    // itself, each overlapping the next a little so the fissure between two
    // plates is a pinch rather than a gap.
    var x = rng.range(0, l);
    for (final len in _partition(rng, l, 3 + rng.nextInt(2), 0.45)) {
      final segTone = tone(tint, light: rng.jitter(0.06), degrees: rng.jitter(5));
      final hasLichen = rng.chance(0.18);
      final segSeed = rng.nextUint32();
      for (final dy in [-d, 0.0, d]) {
        for (final dx in [-l, 0.0]) {
          _barkPlate(canvas, x + dx - 3, len + 6, y0 + dy, halfW, wander,
              girth, l, segTone, SeededRandom(segSeed));
        }
      }
      if (hasLichen) {
        final m = SeededRandom(segSeed ^ 0x11C);
        final at = Offset((x + len * m.range(0.2, 0.8)) % l, y0 + m.jitter(halfW * 0.5));
        for (final dx in [-l, 0.0, l]) {
          _lichen(canvas, at.translate(dx, 0), m.range(3, 6), lichen, SeededRandom(segSeed));
        }
      }
      x += len;
    }
  }
}

void _barkPlate(
  Canvas canvas,
  double x0,
  double len,
  double y0,
  double halfW,
  PeriodicNoise1D wander,
  PeriodicNoise1D girth,
  double period,
  Color plateTone,
  SeededRandom rng,
) {
  final top = <Offset>[];
  final bottom = <Offset>[];
  const steps = 14;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final x = x0 + len * t;
    final u = (x % period) / period;
    final centre = y0 + 3.2 * wander.fbm(u * 8);
    // Tapered at both ends, which is what opens the fissure across the ridge.
    final taper = math.sin(math.pi * t);
    final hw = halfW * (0.7 + 0.3 * girth.at(u * 10).abs()) * math.pow(taper, 0.3);
    top.add(Offset(x, centre - hw));
    bottom.add(Offset(x, centre + hw));
  }
  final path = Path()..moveTo(top.first.dx, top.first.dy);
  for (final p in top.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  for (final p in bottom.reversed) {
    path.lineTo(p.dx, p.dy);
  }
  path.close();

  final bounds = path.getBounds();
  canvas.drawPath(
    path,
    Paint()
      ..shader = ui.Gradient.linear(
        bounds.topCenter,
        bounds.bottomCenter,
        [shade(plateTone, 0.12), shade(plateTone, 0.02), shade(plateTone, -0.14)],
        const [0.0, 0.45, 1.0],
      ),
  );
  // Fibres along the plate.
  canvas.save();
  canvas.clipPath(path);
  for (var i = 0; i < 9; i++) {
    final y = bounds.top + rng.range(0, bounds.height);
    final xs = x0 + rng.range(0, len * 0.6);
    canvas.drawLine(
      Offset(xs, y),
      Offset(xs + rng.range(6, len * 0.5), y + rng.jitter(1.0)),
      Paint()
        ..strokeWidth = rng.range(0.4, 0.9)
        ..color = (rng.chance(0.5) ? shade(plateTone, -0.16) : shade(plateTone, 0.12))
            .withValues(alpha: rng.range(0.3, 0.6)),
    );
  }
  canvas.restore();
  // Lit flank and shadowed flank.
  final lit = Path()..moveTo(top.first.dx, top.first.dy);
  for (final p in top.skip(1)) {
    lit.lineTo(p.dx, p.dy + 0.6);
  }
  canvas.drawPath(
      lit,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = shade(plateTone, 0.2).withValues(alpha: 0.6));
  final dark = Path()..moveTo(bottom.first.dx, bottom.first.dy);
  for (final p in bottom.skip(1)) {
    dark.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
      dark,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = shade(plateTone, -0.2).withValues(alpha: 0.9));
}

void _lichen(Canvas canvas, Offset at, double size, Color color, SeededRandom rng) {
  for (var i = 0; i < 10; i++) {
    final o = at.translate(rng.jitter(size), rng.jitter(size * 0.7));
    canvas.drawCircle(
      o,
      rng.range(0.8, 2.2),
      Paint()
        ..color = tone(color, light: rng.jitter(0.08))
            .withValues(alpha: rng.range(0.35, 0.7)),
    );
  }
}

// ---------------------------------------------------------------------------
// Moss
// ---------------------------------------------------------------------------

/// A moss bed: soft light and dark patches under a few thousand tufts.
void _paintMoss(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final s = size.width;
  canvas.drawRect(Offset.zero & size, Paint()..color = shade(tint, -0.12));
  for (var i = 0; i < 26; i++) {
    final c = Offset(rng.range(0, s), rng.range(0, s));
    final r = rng.range(10, 26);
    final light = rng.chance(0.5);
    for (final dx in [-s, 0.0, s]) {
      for (final dy in [-s, 0.0, s]) {
        canvas.drawCircle(
          c.translate(dx, dy),
          r,
          Paint()
            ..color = (light ? shade(tint, 0.08) : shade(tint, -0.1))
                .withValues(alpha: 0.35)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.6),
        );
      }
    }
  }
  final tufts = Float32List(2600 * 4);
  final colors = <Color>[
    shade(tint, 0.14),
    shade(tint, 0.06),
    shade(tint, -0.06),
    shade(tint, -0.18),
  ];
  // Four passes, one colour each, so the tufts can still be one raw draw.
  for (var pass = 0; pass < colors.length; pass++) {
    var n = 0;
    for (var i = 0; i < 650; i++) {
      final x = rng.range(0, s);
      final y = rng.range(0, s);
      final a = rng.range(-math.pi, 0);
      final len = rng.range(1.2, 3.4);
      tufts
        ..[n++] = x
        ..[n++] = y
        ..[n++] = (x + math.cos(a) * len)
        ..[n++] = (y + math.sin(a) * len);
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.sublistView(tufts, 0, n),
      Paint()
        ..strokeWidth = 0.7
        ..strokeCap = StrokeCap.round
        ..color = colors[pass].withValues(alpha: 0.75),
    );
  }
}

// ---------------------------------------------------------------------------
// Leaves
// ---------------------------------------------------------------------------

/// The leaf shapes the litter and the canopy are made of, each in a unit
/// frame: the stalk joins at the origin and the blade runs along +x to its tip
/// at about 1.
enum _LeafKind { maple, oak, beech, ivy, fern }

/// A bed of fallen leaves: a dark ground of old leaf-mould, then three layers
/// of leaves from the most rotted at the bottom to the freshest on top, every
/// one turned off the tint's hue towards claret or gold, browned or not,
/// veined, sometimes spotted, and shadowed on whatever it lies on. A few twigs
/// lie in the middle layer.
///
/// Lightness is held within a narrow band of the tint's — a top leaf is at
/// most a little lighter than it — because this is what a bar's text is read
/// on, and the contrast a theme measures is against the tint.
void _paintLeaves(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final w = size.width;
  final h = size.height;
  final ground = shade(tint, -0.2);
  canvas.drawRect(Offset.zero & size, Paint()..color = ground);
  // Mould: soft darker and lighter patches the first layer does not hide.
  for (var i = 0; i < 18; i++) {
    final c = Offset(rng.range(0, w), rng.range(0, h));
    final r = rng.range(8, 20);
    final light = rng.chance(0.4);
    final color = (light ? shade(tint, -0.12) : shade(tint, -0.27)).withValues(
      alpha: 0.5,
    );
    _wrappedDraw(Rect.fromCircle(center: c, radius: r * 1.6), size, (offset) {
      canvas.drawCircle(
        c + offset,
        r,
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.5),
      );
    });
  }
  _speckle(canvas, size, shade(tint, -0.32), 240, rng, alpha: 0.5);

  final shapes = {for (final k in _LeafKind.values) k: _leafShape(k)};
  // (count, light, saturation) per layer, bottom first.
  const layers = [(150, -0.1, 0.7), (120, -0.05, 0.85), (85, 0.0, 1.0)];
  for (var layer = 0; layer < layers.length; layer++) {
    final (count, light, sat) = layers[layer];
    for (var i = 0; i < count; i++) {
      final roll = rng.nextDouble();
      final kind = roll < 0.36
          ? _LeafKind.maple
          : roll < 0.68
          ? _LeafKind.oak
          : _LeafKind.beech;
      final length = switch (kind) {
        _LeafKind.maple => rng.range(14, 22),
        _LeafKind.oak => rng.range(15, 23),
        _ => rng.range(11, 17),
      };
      // Seen at an angle, or lying curled: narrower across than it is.
      final squash = rng.range(0.7, 1.0);
      final matrix = _leafMatrix(
        Offset(rng.range(0, w), rng.range(0, h)),
        rng.range(-math.pi, math.pi),
        length,
        length * squash * (rng.chance(0.5) ? 1 : -1),
      );
      // Turned towards claret (−) or gold (+), and now and then browned off.
      final browned = rng.chance(0.22);
      final color = tone(
        tint,
        degrees: browned ? rng.range(-4, 8) : rng.range(-15, 16),
        sat: (browned ? rng.range(0.55, 0.75) : rng.range(0.9, 1.3)) * sat,
        light: light + rng.range(-0.06, 0.045),
      );
      _dropLeaf(canvas, size, shapes[kind]!, matrix, color, rng.nextUint32());
    }
    if (layer == 1) {
      for (var t = 0; t < 3; t++) {
        _paintTwig(canvas, size, tint, rng);
      }
    }
  }
}

/// The forest overhead: green leaves three deep — beech, ivy and fern fronds
/// — from the shaded underneath to the sunlit top, every one turned a little
/// way round the tint's hue towards blue-green or yellow-green, veined and
/// shadowed on the ones beneath, with dapples of light falling through.
///
/// As with the litter, lightness stays in a narrow band round the tint's,
/// since this is what a bar's text is read on.
void _paintCanopy(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final w = size.width;
  final h = size.height;
  canvas.drawRect(Offset.zero & size, Paint()..color = shade(tint, -0.2));

  final shapes = {for (final k in _LeafKind.values) k: _leafShape(k)};
  // (count, light, saturation) per layer, bottom first.
  const layers = [(130, -0.11, 0.75), (105, -0.05, 0.9), (75, 0.0, 1.0)];
  for (final (count, light, sat) in layers) {
    for (var i = 0; i < count; i++) {
      final roll = rng.nextDouble();
      final kind = roll < 0.42
          ? _LeafKind.beech
          : roll < 0.8
          ? _LeafKind.ivy
          : _LeafKind.fern;
      final length = switch (kind) {
        _LeafKind.beech => rng.range(13, 20),
        _LeafKind.ivy => rng.range(13, 19),
        _ => rng.range(24, 36),
      };
      final squash = rng.range(0.75, 1.0);
      final matrix = _leafMatrix(
        Offset(rng.range(0, w), rng.range(0, h)),
        rng.range(-math.pi, math.pi),
        length,
        length * squash * (rng.chance(0.5) ? 1 : -1),
      );
      final color = tone(
        tint,
        degrees: rng.range(-12, 18),
        sat: rng.range(0.8, 1.2) * sat,
        light: light + rng.range(-0.05, 0.04),
      );
      _dropLeaf(canvas, size, shapes[kind]!, matrix, color, rng.nextUint32());
    }
  }

  // Sun through the leaves: soft warm patches, faint enough to read over.
  final sun = tone(tint, degrees: 22, sat: 1.1, light: 0.24);
  for (var i = 0; i < 9; i++) {
    final c = Offset(rng.range(0, w), rng.range(0, h));
    final r = rng.range(6, 14);
    final paint = Paint()
      ..color = sun.withValues(alpha: rng.range(0.1, 0.18))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.6);
    _wrappedDraw(Rect.fromCircle(center: c, radius: r * 2), size, (offset) {
      canvas.drawCircle(c + offset, r, paint);
    });
  }
}

/// Runs [draw] once for every copy of something within [bounds] that falls
/// on the tile, shifted by the offset that copy is drawn at — so whatever
/// crosses one edge comes back in at the other.
void _wrappedDraw(Rect bounds, Size size, void Function(Offset offset) draw) {
  final tile = Offset.zero & size;
  for (final dy in [-size.height, 0.0, size.height]) {
    for (final dx in [-size.width, 0.0, size.width]) {
      final offset = Offset(dx, dy);
      if (bounds.shift(offset).overlaps(tile)) draw(offset);
    }
  }
}

/// Lays one leaf of [shape] where [matrix] puts it, in [color], wrapped round
/// the tile's edges; [detail] seeds its spots, so every copy is the same leaf.
void _dropLeaf(Canvas canvas, Size size, (Path, Path) shape,
    Float64List matrix, Color color, int detail) {
  final (outline, veins) = shape;
  final leaf = outline.transform(matrix);
  final ribs = veins.transform(matrix);
  final base = _apply(matrix, Offset.zero);
  final tip = _apply(matrix, const Offset(1, 0));
  _wrappedDraw(leaf.getBounds().inflate(2), size, (offset) {
    _paintLeaf(canvas, leaf.shift(offset), ribs.shift(offset), base + offset,
        tip + offset, color, SeededRandom(detail));
  });
}

/// The column-major matrix taking a unit leaf to [at], turned [angle], [along]
/// long and [across] wide (negative to mirror it).
Float64List _leafMatrix(Offset at, double angle, double along, double across) {
  final c = math.cos(angle);
  final s = math.sin(angle);
  return Float64List.fromList([
    c * along, s * along, 0, 0, //
    -s * across, c * across, 0, 0, //
    0, 0, 1, 0, //
    at.dx, at.dy, 0, 1,
  ]);
}

Offset _apply(Float64List m, Offset p) => Offset(
  m[0] * p.dx + m[4] * p.dy + m[12],
  m[1] * p.dx + m[5] * p.dy + m[13],
);

/// A leaf's outline and its veins, in the unit frame [_LeafKind] describes.
(Path, Path) _leafShape(_LeafKind kind) {
  final outline = Path();
  final veins = Path()
    ..moveTo(-0.14, 0.01)
    ..lineTo(0, 0);
  switch (kind) {
    case _LeafKind.maple:
      // Palmate: five pointed lobes round a centre, the two by the stalk the
      // smallest, with a fine tooth along every edge.
      const r = 1 / 1.3;
      const centre = Offset(0.3 * r, 0);
      double radius(double a) {
        final lobes = math.pow((1 + math.cos(5 * a)) / 2, 1.1);
        final teeth = 0.06 * math.pow((1 + math.cos(15 * a)) / 2, 4);
        return r * (0.6 + 0.4 * lobes + teeth) * (0.75 + 0.25 * math.cos(a));
      }
      const steps = 120;
      for (var i = 0; i <= steps; i++) {
        final a = -math.pi + 2 * math.pi * i / steps;
        final p = centre + Offset(math.cos(a), math.sin(a)) * radius(a);
        if (i == 0) {
          outline.moveTo(p.dx, p.dy);
        } else {
          outline.lineTo(p.dx, p.dy);
        }
      }
      outline.close();
      veins.lineTo(centre.dx, centre.dy);
      for (final a in [0.0, 1.0, -1.0, 2.0, -2.0]) {
        final angle = a * 2 * math.pi / 5;
        final end =
            centre +
            Offset(math.cos(angle), math.sin(angle)) * radius(angle) * 0.85;
        veins
          ..moveTo(centre.dx, centre.dy)
          ..lineTo(end.dx, end.dy);
      }
    case _LeafKind.oak:
      // Oblong, with rounded lobes in pairs down both sides, widest past the
      // middle.
      const steps = 48;
      final top = <Offset>[];
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final envelope =
            math.pow(math.sin(math.pi * t), 0.75) * (0.75 + 0.25 * t) * 0.34;
        final lobe =
            0.7 + 0.3 * math.pow(math.sin(math.pi * t * 4.5).abs(), 0.5);
        top.add(Offset(t, -envelope * lobe));
      }
      outline.moveTo(0, 0);
      for (final p in top) {
        outline.lineTo(p.dx, p.dy);
      }
      for (final p in top.reversed) {
        outline.lineTo(p.dx, -p.dy);
      }
      outline.close();
      veins.lineTo(0.95, 0);
      for (final t in [0.22, 0.44, 0.66, 0.84]) {
        veins
          ..moveTo(t - 0.06, 0)
          ..lineTo(t + 0.02, -0.2)
          ..moveTo(t - 0.06, 0)
          ..lineTo(t + 0.02, 0.2);
      }
    case _LeafKind.beech:
      // Ovate, pointed, with straight parallel veins.
      outline
        ..moveTo(0, 0)
        ..cubicTo(0.08, -0.36, 0.62, -0.4, 1, 0)
        ..cubicTo(0.62, 0.4, 0.08, 0.36, 0, 0)
        ..close();
      veins.lineTo(0.96, 0);
      for (final t in [0.18, 0.34, 0.5, 0.66, 0.8]) {
        final reach = 0.3 * math.sin(math.pi * (t + 0.1)) * 0.85;
        veins
          ..moveTo(t, 0)
          ..lineTo(t + 0.14, -reach)
          ..moveTo(t, 0)
          ..lineTo(t + 0.14, reach);
      }
    case _LeafKind.ivy:
      // Three broad, shallow lobes round a heart-shaped base.
      const r = 1 / 1.36;
      const centre = Offset(0.36 * r, 0);
      double radius(double a) {
        final lobes = math.pow((1 + math.cos(3 * a)) / 2, 1.6);
        return r * (0.6 + 0.4 * lobes) * (0.8 + 0.2 * math.cos(a));
      }
      const steps = 90;
      for (var i = 0; i <= steps; i++) {
        final a = -math.pi + 2 * math.pi * i / steps;
        final p = centre + Offset(math.cos(a), math.sin(a)) * radius(a);
        if (i == 0) {
          outline.moveTo(p.dx, p.dy);
        } else {
          outline.lineTo(p.dx, p.dy);
        }
      }
      outline.close();
      veins.lineTo(centre.dx, centre.dy);
      for (final a in [0.0, 1.0, -1.0]) {
        final angle = a * 2 * math.pi / 3;
        final end = centre +
            Offset(math.cos(angle), math.sin(angle)) * radius(angle) * 0.8;
        veins
          ..moveTo(centre.dx, centre.dy)
          ..lineTo(end.dx, end.dy);
      }
    case _LeafKind.fern:
      // A frond: paired leaflets swept towards the tip along a stem, each
      // pair shorter than the last.
      veins.lineTo(1, 0);
      const pairs = 9;
      for (var k = 0; k < pairs; k++) {
        final t = 0.1 + k * 0.095;
        final length = 0.3 * (1 - t) + 0.05;
        for (final side in [-1.0, 1.0]) {
          final angle = side * 1.05;
          final c = math.cos(angle);
          final sn = math.sin(angle);
          final pinna = Path()
            ..addOval(Rect.fromLTWH(0, -length * 0.2, length, length * 0.4));
          outline.addPath(
            pinna,
            Offset.zero,
            matrix4: Float64List.fromList([
              c, sn, 0, 0, //
              -sn, c, 0, 0, //
              0, 0, 1, 0, //
              t, 0, 0, 1,
            ]),
          );
          veins
            ..moveTo(t, 0)
            ..lineTo(t + c * length * 0.85, sn * length * 0.85);
        }
      }
      outline.addOval(
          Rect.fromCenter(center: const Offset(0.98, 0), width: 0.1, height: 0.06));
  }
  return (outline, veins);
}

void _paintLeaf(
  Canvas canvas,
  Path leaf,
  Path veins,
  Offset base,
  Offset tip,
  Color color,
  SeededRandom rng,
) {
  // Its shadow on whatever it lies on, cast down and right.
  canvas.drawPath(
    leaf.shift(const Offset(0.7, 1.1)),
    Paint()
      ..color = const Color(0x8C000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1),
  );
  // A little lighter towards the tip, as the blade is thinner there.
  canvas.drawPath(
    leaf,
    Paint()
      ..shader = ui.Gradient.linear(base, tip, [
        shade(color, -0.04),
        shade(color, 0.03),
      ]),
  );
  final bounds = leaf.getBounds();
  canvas.save();
  canvas.clipPath(leaf);
  // Spots and a browned patch or two.
  final spots = rng.nextInt(4);
  for (var i = 0; i < spots; i++) {
    final c = Offset(
      bounds.left + rng.range(0, bounds.width),
      bounds.top + rng.range(0, bounds.height),
    );
    canvas.drawCircle(
      c,
      rng.range(0.6, 2.4),
      Paint()
        ..color = tone(
          color,
          sat: 0.5,
          light: -rng.range(0.1, 0.2),
        ).withValues(alpha: rng.range(0.4, 0.8))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.6),
    );
  }
  canvas.restore();
  canvas.drawPath(
    veins,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55
      ..strokeCap = StrokeCap.round
      ..color = shade(color, -0.13).withValues(alpha: 0.75),
  );
  // A dry, darker edge.
  canvas.drawPath(
    leaf,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = shade(color, -0.16).withValues(alpha: 0.7),
  );
}

/// A thin, slightly crooked twig lying across the litter, with a stub or two.
void _paintTwig(Canvas canvas, Size size, Color tint, SeededRandom rng) {
  final start = Offset(rng.range(0, size.width), rng.range(0, size.height));
  final angle = rng.range(-math.pi, math.pi);
  final length = rng.range(26, 46);
  final path = Path()..moveTo(start.dx, start.dy);
  var at = start;
  var heading = angle;
  const joints = 4;
  final stubs = <(Offset, double)>[];
  for (var j = 0; j < joints; j++) {
    heading += rng.jitter(0.35);
    at += Offset(math.cos(heading), math.sin(heading)) * (length / joints);
    path.lineTo(at.dx, at.dy);
    if (rng.chance(0.35)) stubs.add((at, heading + rng.jitter(0.6) + 0.7));
  }
  for (final (from, a) in stubs) {
    final to = from + Offset(math.cos(a), math.sin(a)) * rng.range(4, 8);
    path
      ..moveTo(from.dx, from.dy)
      ..lineTo(to.dx, to.dy);
  }
  final color = tone(tint, sat: 0.35, light: -0.12);
  final width = rng.range(1.2, 2.0);
  _wrappedDraw(path.getBounds().inflate(3), size, (offset) {
    final p = path.shift(offset);
    canvas.drawPath(
      p.shift(const Offset(0.7, 1.0)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x80000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.9),
    );
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    canvas.drawPath(
      p.shift(const Offset(-0.3, -0.35)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 0.35
        ..strokeCap = StrokeCap.round
        ..color = shade(color, 0.1).withValues(alpha: 0.6),
    );
  });
}
