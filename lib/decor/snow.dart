/// The snow on a bar: where it lies, what knocks it loose, and how it is
/// painted.
///
/// `panel_foliage = "snow"` grows nothing. A **drift** lies along the bar's
/// *ground* — wherever snow would come to rest on it — and that is the one
/// thing the anchor decides:
///
///  * a **top** bar is a ledge: the drift lies along its inner edge, a lip of
///    it sags over that edge with icicles under it, and the room below — the
///    bar's overhang — is what loose snow falls through;
///  * a **bottom** bar is already on the ground: the drift lies against the
///    screen edge, and snow knocked out of it is kicked up and settles back;
///  * a **side** bar has only its foot to stand on: a heap there, and a few
///    flakes shaken down the bar from wherever it is touched.
///
/// Gravity is the screen's, always: unlike `foliage.dart`'s plants, which are
/// grown in a frame the anchor turns, snow falls *down* on every bar.
///
/// Three things move, and all three are **functions of the time they started
/// rather than state stepped per frame**: a particle's place is its launch
/// plus a closed-form fall, a dent's depth is how long ago it was made, and so
/// a frame dropped, a ticker stopped and restarted, or a paint at any moment
/// all draw the same snow. That is also what lets the widget tick at the
/// display's rate only while something is in the air, drop to a few frames a
/// second while the drift fills back in, and stop altogether at rest.
///
/// Pure geometry and painting — no widgets — so the lot is a unit test.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:moonswing_core/decor/seeded_random.dart';

/// Where snow rests on a bar, in the coordinates of the bar's surface.
class SnowGround {
  const SnowGround({
    required this.start,
    required this.end,
    required this.y,
    required this.open,
    required this.fall,
    required this.rise,
    required this.vertical,
    required this.column,
    required this.ceiling,
  });

  /// The ground's extent across the screen.
  final double start;
  final double end;

  /// The ground line: snow lies on it and stands up from it.
  final double y;

  /// Whether there is air under the ground — a top bar with an overhang —
  /// so that loose snow falls through it and away rather than landing.
  final bool open;

  /// How far below [y] snow may fall before it is gone; 0 unless [open].
  final double fall;

  /// The highest the drift stands above [y].
  final double rise;

  /// Whether the bar runs down the screen, so that a touch is somewhere
  /// *above* this ground rather than somewhere along it.
  final bool vertical;

  /// The bar itself, which is where a side bar's loose flakes start.
  final Rect column;

  /// The highest a kicked-up clump may go: the top of the surface.
  final double ceiling;

  double get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is SnowGround &&
      other.start == start &&
      other.end == end &&
      other.y == y &&
      other.open == open &&
      other.fall == fall &&
      other.rise == rise &&
      other.vertical == vertical &&
      other.column == column &&
      other.ceiling == ceiling;

  @override
  int get hashCode =>
      Object.hash(start, end, y, open, fall, rise, vertical, column, ceiling);
}

/// The ground of a bar [thickness] deep on [anchor], inside a surface of
/// [surface] size — the bar plus whatever overhang it was given.
///
/// [density] is `foliage_density`: it deepens the drift by its square root, so
/// twice the snow is a visibly heavier fall without burying a 32px bar.
SnowGround snowGround({
  required String anchor,
  required Size surface,
  required double thickness,
  double density = 1.0,
}) {
  final deep = math.sqrt(density.clamp(0.0, 3.0));
  switch (anchor) {
    case 'bottom':
      return SnowGround(
        start: 0,
        end: surface.width,
        y: surface.height,
        open: false,
        fall: 0,
        rise: (thickness * 0.3).clamp(5.0, 16.0) * deep,
        vertical: false,
        column: Rect.fromLTWH(
            0, surface.height - thickness, surface.width, thickness),
        ceiling: 0,
      );
    case 'left' || 'right':
      final left = anchor == 'left' ? 0.0 : surface.width - thickness;
      return SnowGround(
        start: left,
        end: left + thickness,
        y: surface.height,
        open: false,
        fall: 0,
        // A heap, not a dusting: the foot is the only ground a side bar has.
        rise: (thickness * 0.55).clamp(6.0, 26.0) * deep,
        vertical: true,
        column: Rect.fromLTWH(left, 0, thickness, surface.height),
        ceiling: 0,
      );
    default: // 'top'
      final reach = math.max(0.0, surface.height - thickness);
      return SnowGround(
        start: 0,
        end: surface.width,
        y: thickness,
        open: reach > 0,
        fall: reach,
        rise: (thickness * 0.3).clamp(5.0, 16.0) * deep,
        vertical: false,
        column: Rect.fromLTWH(0, 0, surface.width, thickness),
        ceiling: 0,
      );
  }
}

/// One icicle hanging under a ledge.
class Icicle {
  const Icicle({
    required this.x,
    required this.length,
    required this.width,
    required this.lean,
  });

  /// Where along the ground it hangs from.
  final double x;
  final double length;

  /// Its width where it meets the snow.
  final double width;

  /// How far its tip is off plumb.
  final double lean;
}

/// The snow as it lies when nothing has touched it: the drift's profile, the
/// lip that sags over an open ground, the icicles under it and the glints on
/// it. Laid once per bar; deterministic in everything it is laid from.
class SnowDrift {
  SnowDrift._(this.ground, this.step, this.heights, this.lip, this.icicles,
      this.glints);

  final SnowGround ground;

  /// The distance between samples of [heights] and [lip].
  final double step;

  /// How high the drift stands above the ground at each sample.
  final Float32List heights;

  /// How far the drift sags below an open ground at each sample; all zero
  /// over a closed one.
  final Float32List lip;

  final List<Icicle> icicles;

  /// Glints on the snow: where along the ground, how far up the drift (0…1),
  /// and how big.
  final List<(double x, double up, double size)> glints;

  /// The drift's height at [x], untouched.
  double heightAt(double x) => _sample(heights, x);

  /// The lip's sag at [x].
  double lipAt(double x) => _sample(lip, x);

  double _sample(Float32List values, double x) {
    if (values.isEmpty) return 0;
    final f = ((x - ground.start) / step).clamp(0.0, values.length - 1.0);
    final i = f.floor();
    if (i >= values.length - 1) return values.last;
    final t = f - i;
    return values[i] + (values[i + 1] - values[i]) * t;
  }
}

/// Lays the drift on [ground].
///
/// [taper] thins it to nothing over that many pixels at each end — for a bar
/// that floats, whose snow should not run off a corner that is not there.
/// Icicles hang only under an open ground with room for them.
SnowDrift layDrift(
  SnowGround ground, {
  double density = 1.0,
  double taper = 0.0,
  int seed = 0,
}) {
  final length = ground.length;
  if (length <= 0 || ground.rise <= 0 || density <= 0) {
    return SnowDrift._(
        ground, 1, Float32List(0), Float32List(0), const [], const []);
  }
  final step = ground.vertical ? 2.0 : 3.0;
  final n = (length / step).ceil() + 1;
  final salt = mixSeed([seed, length.round(), ground.y.round(),
      ground.vertical ? 1 : 0, ground.open ? 1 : 0]);
  // Three scales: the drift's long swell, the lumps on it, and the grain of
  // its crest. Non-periodic use of a periodic lattice: wide enough that no
  // bar is long enough to meet its own repeat.
  final swell = PeriodicNoise1D(salt, 4096);
  final lumps = PeriodicNoise1D(salt ^ 0x5F356495, 4096);
  final grain = PeriodicNoise1D(salt ^ 0x1B873593, 4096);
  final heights = Float32List(n);
  final lip = Float32List(n);
  for (var i = 0; i < n; i++) {
    final x = i * step;
    double shape;
    if (ground.vertical) {
      // A heap across the foot of the bar, highest a little off centre.
      final u = (x / length).clamp(0.0, 1.0);
      shape = 0.42 +
          0.5 * math.sin(math.pi * (0.12 + 0.76 * u)) +
          0.10 * lumps.at(x / 6);
    } else {
      shape = 0.52 +
          0.28 * swell.at(x / 96) +
          0.20 * lumps.at(x / 27) +
          0.07 * grain.at(x / 7);
      // Snow gathers in a corner.
      final toEnd = math.min(x, length - x);
      shape += 0.38 * math.exp(-toEnd / 46);
    }
    var h = ground.rise * shape.clamp(0.22, 1.0);
    if (taper > 0) {
      final toEnd = math.min(x, length - x);
      final t = (toEnd / taper).clamp(0.0, 1.0);
      h *= t * t * (3 - 2 * t);
    }
    heights[i] = h;
    if (ground.open) {
      // The lip follows the drift: where more snow lies, more hangs over.
      lip[i] = h <= 0.2
          ? 0
          : 1.0 + 1.6 * (0.5 + 0.5 * lumps.at(x / 13 + 7.7)) * (h / ground.rise);
    }
  }

  final rng = SeededRandom(salt ^ 0x2545F491);
  final icicles = <Icicle>[];
  if (ground.open && ground.fall >= 10) {
    final longest = math.min(ground.fall * 0.42, 22.0);
    // In runs, as they form: a few together where the melt drips, then a gap.
    final runs = math.max(1, (length / 170 * density).round());
    for (var r = 0; r < runs; r++) {
      final centre = rng.range(taper + 12, length - taper - 12);
      final count = 2 + rng.nextInt(4);
      for (var k = 0; k < count; k++) {
        final x = centre + rng.jitter(26);
        if (x < taper + 4 || x > length - taper - 4) continue;
        final middle = 1 - (k - (count - 1) / 2).abs() / count;
        icicles.add(Icicle(
          x: ground.start + x,
          length: longest * rng.range(0.3, 1.0) * (0.55 + 0.45 * middle),
          width: rng.range(2.4, 4.6),
          lean: rng.jitter(0.9),
        ));
      }
    }
    icicles.sort((a, b) => a.x.compareTo(b.x));
  }

  final glints = <(double, double, double)>[];
  if (!ground.vertical) {
    final count = (length / 150 * density).round();
    for (var i = 0; i < count; i++) {
      glints.add((
        ground.start + rng.range(8, math.max(9, length - 8)),
        rng.range(0.35, 0.9),
        rng.range(1.3, 2.4),
      ));
    }
  }
  return SnowDrift._(ground, step, heights, lip, icicles, glints);
}

/// A hollow knocked into the drift at [at], which fills back in.
class _Dent {
  _Dent(this.at, this.radius, this.depth, this.born);

  final double at;
  final double radius;

  /// How much of the drift's height it took at its centre, 0…1.
  final double depth;
  final double born;

  /// How deep it still is at [now]: whole for [kSnowDentHold], then filling
  /// in over [kSnowDentFill].
  double depthAt(double now) {
    final t = ((now - born - kSnowDentHold) / kSnowDentFill).clamp(0.0, 1.0);
    return depth * (1 - t * t * (3 - 2 * t));
  }

  bool gone(double now) => now - born >= kSnowDentHold + kSnowDentFill;
}

/// How long a hollow stays as it was knocked, in seconds, before the snow
/// starts to fill it.
const double kSnowDentHold = 1.2;

/// How long a hollow then takes to fill, in seconds.
const double kSnowDentFill = 7.0;

/// The most particles in the air at once. A pointer scrubbed along the bar
/// asks for more than anybody can see; past this, the oldest are let go.
const int kSnowMaxParticles = 260;

/// One piece of loose snow: a clump that drops, or a flake that drifts.
class SnowParticle {
  SnowParticle({
    required this.born,
    required this.origin,
    required this.velocity,
    required this.radius,
    required this.drag,
    required this.life,
    required this.sway,
    required this.phase,
  });

  final double born;
  final Offset origin;

  /// Where it was going as it came loose, in pixels a second.
  final Offset velocity;
  final double radius;

  /// Air resistance: what a flake has a lot of and a clump almost none of.
  /// Its terminal speed is [kSnowGravity] over this.
  final double drag;

  /// The longest it lives, in seconds, wherever it has got to.
  final double life;

  /// How far a flake wanders side to side as it falls.
  final double sway;
  final double phase;

  /// Where it is [age] seconds after it came loose: a fall against linear
  /// drag, solved, so any age can be asked for in any order.
  Offset at(double age) {
    final k = drag;
    final e = 1 - math.exp(-k * age);
    final terminal = kSnowGravity / k;
    final dy = terminal * age + (velocity.dy - terminal) * e / k;
    final dx = velocity.dx * e / k + sway * math.sin(phase + age * 5.3);
    return origin + Offset(dx, dy);
  }
}

/// Gravity on a bar, in logical pixels per second squared. Not the world's —
/// a bar is 32 pixels deep, and snow that crossed its overhang in a frame
/// would not be seen falling at all.
const double kSnowGravity = 900.0;

/// The snow on one bar, as it is now: the drift it was laid as, the hollows
/// knocked into it and the snow in the air.
class SnowField {
  SnowField(this.drift, {this.density = 1.0, int seed = 0})
      : _rng = SeededRandom(mixSeed([seed, 0x736E6F77]));

  final SnowDrift drift;
  final double density;
  final SeededRandom _rng;
  final List<_Dent> _dents = [];
  final List<SnowParticle> _particles = [];

  SnowGround get ground => drift.ground;

  /// How much of the drift's height is left at [x] at [now], 0…1.
  double _left(double x, double now) {
    var left = 1.0;
    for (final d in _dents) {
      final u = (x - d.at) / d.radius;
      if (u.abs() > 2.6) continue;
      left *= 1 - d.depthAt(now) * math.exp(-u * u);
    }
    return left;
  }

  /// The drift's height at [x] at [now], hollows included.
  double heightAt(double x, double now) =>
      drift.heightAt(x) * _left(x, now);

  /// Whether any snow is in the air at [now].
  bool flying(double now) {
    for (final p in _particles) {
      if (_alpha(p, now) != null) return true;
    }
    return false;
  }

  /// Whether the drift is still filling a hollow back in at [now].
  bool settling(double now) => _dents.any((d) => !d.gone(now));

  /// Whether the snow is exactly as it was laid, with nothing in the air.
  bool atRest(double now) => !flying(now) && !settling(now);

  int get particleCount => _particles.length;

  /// Forgets what has landed and what has filled in.
  void prune(double now) {
    _particles.removeWhere((p) => _alpha(p, now) == null);
    _dents.removeWhere((d) => d.gone(now));
  }

  /// Knocks snow loose where the bar was touched.
  ///
  /// [along] is where along the bar — across the screen on a top or bottom
  /// bar, down it on a side one. [strength] is 0…1: the pointer brushing past
  /// is a little, a click is a lot.
  void stir(double along, double strength, double now) {
    final g = ground;
    if (drift.heights.isEmpty || strength <= 0) return;
    prune(now);
    final s = strength.clamp(0.0, 1.0);
    final spread = 14.0 + 22.0 * s;
    final clumps = (2 + 6 * s * density).round();
    final flakes = (5 + 16 * s * density).round();

    if (g.vertical) {
      // Nothing lies along a side bar to knock out: a few flakes shaken down
      // it from where it was touched, and the heap at its foot jolted if the
      // touch was near enough to reach it.
      final from = along.clamp(g.column.top, g.column.bottom);
      for (var i = 0; i < flakes; i++) {
        _add(SnowParticle(
          born: now + _rng.range(0, 0.12),
          origin: Offset(_rng.range(g.start + 2, g.end - 2),
              from + _rng.jitter(spread * 0.6)),
          velocity: Offset(_rng.jitter(14), _rng.range(0, 40)),
          radius: _rng.range(0.7, 1.5),
          drag: _rng.range(4.5, 8.0),
          life: _rng.range(0.9, 1.7),
          sway: _rng.range(1.5, 5.0),
          phase: _rng.range(0, math.pi * 2),
        ));
      }
      if (g.y - from < g.rise * 3 + 40) {
        _dents.add(_Dent((g.start + g.end) / 2, g.length * 0.6, 0.5 * s, now));
      }
      return;
    }

    final at = along.clamp(g.start, g.end);
    _dents.add(_Dent(at, spread, (0.35 + 0.5 * s).clamp(0.0, 0.9), now));
    if (_dents.length > 40) _dents.removeAt(0);

    for (var i = 0; i < clumps + flakes; i++) {
      final clump = i < clumps;
      final x = (at + _rng.jitter(spread)).clamp(g.start, g.end);
      // Off the drift's own surface, as it stood before this touch.
      final top = g.y - drift.heightAt(x) * _rng.range(0.2, 1.0);
      final Offset velocity;
      if (g.open) {
        // Over the ledge and down.
        velocity = Offset(_rng.jitter(clump ? 18 : 30),
            _rng.range(10, clump ? 90 : 40));
      } else {
        // Kicked up off the ground, to come back down on it.
        final kick = _rng.range(150, 300) * (0.55 + 0.45 * s);
        velocity = Offset(_rng.jitter(clump ? 34 : 60), -kick);
      }
      _add(SnowParticle(
        born: now + _rng.range(0, clump ? 0.06 : 0.16),
        origin: Offset(x, top),
        velocity: velocity,
        radius: clump ? _rng.range(1.5, 3.1) : _rng.range(0.6, 1.4),
        drag: clump ? _rng.range(1.6, 2.6) : _rng.range(5.0, 9.0),
        life: clump ? 1.6 : _rng.range(1.2, 2.4),
        sway: clump ? 0 : _rng.range(1.5, 6.0),
        phase: _rng.range(0, math.pi * 2),
      ));
    }
  }

  void _add(SnowParticle p) {
    if (_particles.length >= kSnowMaxParticles) _particles.removeAt(0);
    _particles.add(p);
  }

  /// How visible [p] is at [now], or null once it is gone — landed, fallen
  /// out of the overhang, or simply too old.
  double? _alpha(SnowParticle p, double now) {
    final age = now - p.born;
    if (age < 0) return 0; // Not loose yet: still part of the drift.
    if (age >= p.life) return null;
    final g = ground;
    final at = p.at(age);
    var alpha = 1.0;
    if (g.open) {
      final fallen = at.dy - g.y;
      if (fallen >= g.fall) return null;
      // Gone before the edge of the surface, never cut off by it.
      final t = ((fallen / g.fall - 0.5) / 0.5).clamp(0.0, 1.0);
      alpha *= 1 - t * t;
    } else {
      // Landed: back in the drift (and it only counts once it is on the way
      // down — a clump kicked up starts *in* the drift).
      final rising = age < 0.08 || _risingAt(p, age);
      if (!rising && at.dy >= g.y - drift.heightAt(at.dx) * 0.5) return null;
      if (at.dy < g.ceiling - 4) return 0;
    }
    final t = age / p.life;
    if (t > 0.7) alpha *= 1 - (t - 0.7) / 0.3;
    return alpha.clamp(0.0, 1.0);
  }

  bool _risingAt(SnowParticle p, double age) {
    final terminal = kSnowGravity / p.drag;
    final vy = terminal + (p.velocity.dy - terminal) * math.exp(-p.drag * age);
    return vy < 0;
  }

  /// Every piece of snow in the air at [now]: where, how big, how visible.
  Iterable<(Offset at, double radius, double alpha)> particles(
      double now) sync* {
    for (final p in _particles) {
      final alpha = _alpha(p, now);
      if (alpha == null || alpha <= 0) continue;
      yield (p.at(now - p.born), p.radius, alpha);
    }
  }
}

// ---------------------------------------------------------------------------
// Painting
// ---------------------------------------------------------------------------

/// Paints [field]'s drift, lip, icicles and glints as they stand at [now].
///
/// [snow] is `foliage_color` and [shade] `foliage_bloom`: the colour of the
/// drift in the light, and of its hollows, its underside and the ice.
void paintSnowDrift(
  ui.Canvas canvas,
  SnowField field,
  double now, {
  required Color snow,
  required Color shade,
}) {
  final drift = field.drift;
  final g = drift.ground;
  final n = drift.heights.length;
  if (n < 2) return;
  final step = drift.step;

  // The icicles first: the lip hangs in front of where they start.
  if (drift.icicles.isNotEmpty) {
    final ice = Color.lerp(snow, shade, 0.55)!;
    for (final icicle in drift.icicles) {
      final top = g.y + drift.lipAt(icicle.x) - 1.2;
      final tip = Offset(icicle.x + icicle.lean, top + icicle.length);
      final half = icicle.width / 2;
      final path = Path()
        ..moveTo(icicle.x - half, top)
        ..quadraticBezierTo(
            icicle.x - half * 0.45, top + icicle.length * 0.5, tip.dx, tip.dy)
        ..quadraticBezierTo(
            icicle.x + half * 0.45, top + icicle.length * 0.5,
            icicle.x + half, top)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(icicle.x, top),
            tip,
            [
              ice.withValues(alpha: ice.a * 0.92),
              shade.withValues(alpha: shade.a * 0.45),
            ],
          ),
      );
      // The light down its near side.
      canvas.drawLine(
        Offset(icicle.x - half * 0.35, top + 1),
        Offset(icicle.x - half * 0.1 + icicle.lean * 0.6,
            top + icicle.length * 0.62),
        Paint()
          ..color = snow.withValues(alpha: snow.a * 0.8)
          ..strokeWidth = 0.7
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  final crest = Path();
  final body = Path();
  final under = Path();
  for (var i = 0; i < n; i++) {
    final x = g.start + math.min(i * step, g.length);
    final y = g.y - drift.heights[i] * field._left(x, now);
    if (i == 0) {
      body.moveTo(x, y);
      crest.moveTo(x, y + 0.8);
    } else {
      body.lineTo(x, y);
      crest.lineTo(x, y + 0.8);
    }
  }
  for (var i = n - 1; i >= 0; i--) {
    final x = g.start + math.min(i * step, g.length);
    final y = g.y + drift.lip[i] * field._left(x, now);
    body.lineTo(x, y);
    if (g.open) {
      if (i == n - 1) {
        under.moveTo(x, y - 0.5);
      } else {
        under.lineTo(x, y - 0.5);
      }
    }
  }
  body.close();

  final base = Color.lerp(snow, shade, 0.5)!;
  canvas.drawPath(
    body,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, g.y - g.rise),
        Offset(0, g.y + (g.open ? 3 : 0)),
        [snow, base],
      ),
  );
  if (g.open) {
    // The underside of the lip, in its own shadow.
    canvas.drawPath(
      under,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = shade.withValues(alpha: shade.a * 0.55),
    );
  }
  // The crest catches the light.
  canvas.drawPath(
    crest,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFFFFFFF).withValues(alpha: snow.a * 0.9),
  );

  for (final (x, up, size) in drift.glints) {
    final h = field.heightAt(x, now);
    if (h < 2.5) continue;
    final at = Offset(x, g.y - h * up);
    final glint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(at - Offset(size, 0), at + Offset(size, 0), glint)
      ..drawLine(at - Offset(0, size), at + Offset(0, size), glint);
  }
}

/// Paints the snow in the air at [now].
void paintSnowParticles(
  ui.Canvas canvas,
  SnowField field,
  double now, {
  required Color snow,
}) {
  final paint = Paint();
  for (final (at, radius, alpha) in field.particles(now)) {
    paint.color = snow.withValues(alpha: snow.a * alpha);
    canvas.drawCircle(at, radius, paint);
    // A clump is not a ball: a second lobe, off to one side.
    if (radius > 1.5) {
      canvas.drawCircle(
          at + Offset(radius * 0.7, -radius * 0.35), radius * 0.68, paint);
    }
  }
}
