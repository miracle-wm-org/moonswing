/// Ice on a window: where it grows, how far it has got, and what is left in
/// the air when the window moves.
///
/// `window_decor = "ice"` frosts every window the way a pane frosts: a crust
/// of crystals standing in from the frame, thick in the four corners and thin
/// along the runs between them, with feathers of frost growing out of it. It
/// **grows only while the window is still**, to `window_decor_reach` over
/// `window_decor_growth` seconds, and the moment the window moves all of it
/// shatters where it was and starts again from nothing.
///
/// Everything that moves is a function of the time it started, the rule
/// `snow.dart` states: a window holds the moment it last came to rest, never a
/// growth it steps, and a shard its launch and a closed-form fall. Three
/// things follow from that, and they are the design:
///
///  * **Growing ice needs no ticker.** Growth is read off the clock in
///    [kFrostStages] steps, so a window forty seconds from fully frosted is
///    repainted once a second or so by a one-shot timer to the next step, and
///    a fully frosted screen is never repainted at all.
///  * **A frame is needed only for what flies or fades** — shards for under a
///    second after a move, and the ice coming back into view on a workspace
///    the user has just switched to.
///  * **A hidden window keeps frosting.** Its clock is its own, so a window
///    left on another workspace is found as iced as the time it sat there.
///
/// Pure geometry and painting — no widgets, no compositor — so the lot is a
/// unit test.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:moonswing_core/decor/seeded_random.dart';

import 'package:moonswing/window_decor/window_boxes.dart';

/// How many steps a window's ice takes from nothing to its full reach.
const int kFrostStages = 36;

/// A window that has just come into view keeps its ice back this long, in
/// seconds — the compositor is still sliding the workspace in — and then
/// fades it in over [kFrostRevealFade].
const double kFrostRevealDelay = 0.25;
const double kFrostRevealFade = 0.45;

/// The longest any shard lasts, in seconds.
const double kShardLife = 0.9;

/// What pulls a shard down, in logical pixels per second squared.
const double kShardGravity = 1500;

/// The most shards one window breaks into, and the most in the air at once.
const int kShardsPerWindow = 150;
const int kFrostMaxShards = 420;

/// The least a window can be across and still be frosted.
const double kFrostMinWindow = 48;

/// How much of the reach the ice has covered [progress] of the way through
/// its growth: quick to show, slow to finish.
double frostEase(double progress) =>
    1 - math.pow(1 - unit(progress), 2.2).toDouble();

/// One side branch of a [FrostSpine].
class FrostBarb {
  const FrostBarb({
    required this.at,
    required this.angle,
    required this.length,
    this.twigs = false,
  });

  /// How far along the spine it roots.
  final double at;

  /// Which way it points, in radians, in the window's own frame.
  final double angle;
  final double length;

  /// Whether it is long enough to branch once more.
  final bool twigs;
}

/// One feather of frost: a straight spine and the barbs along it.
class FrostSpine {
  const FrostSpine({
    required this.root,
    required this.angle,
    required this.length,
    required this.start,
    required this.barbs,
  });

  /// Where it starts, on the window's edge, in the window's own frame.
  final Offset root;
  final double angle;
  final double length;

  /// How far through the window's growth this feather begins, 0–1, so an
  /// edge fills in over time rather than all at once.
  final double start;
  final List<FrostBarb> barbs;

  /// How far along itself the spine has grown at [ease].
  double reachAt(double ease) =>
      start >= 1 ? 0 : length * unit((ease - start) / (1 - start));
}

/// One tooth of the crust along an edge: a crystal standing in from the
/// frame, with a valley after it.
class FrostTooth {
  const FrostTooth({
    required this.tipAt,
    required this.depth,
    required this.to,
    required this.valley,
    required this.start,
  });

  /// Where along the edge its tip is, and how far in from the frame.
  final double tipAt;
  final double depth;

  /// Where along the edge it ends, and how deep the crust is there.
  final double to;
  final double valley;

  /// As [FrostSpine.start].
  final double start;

  double depthAt(double ease) {
    final grown = start >= 1 ? 0.0 : unit((ease - start) / (1 - start));
    // Never shallower than the valleys either side of it, or a tooth that
    // has not started yet would be a notch.
    return math.max(depth * grown, valley * ease);
  }
}

/// The crust along one edge of a window, in that edge's own frame: `along`
/// runs down the edge from its first corner, `depth` in from the frame.
class FrostEdge {
  const FrostEdge({
    required this.origin,
    required this.quarter,
    required this.length,
    required this.lead,
    required this.teeth,
  });

  /// The corner the edge starts from, in the window's frame, and how many
  /// quarter turns clockwise its frame is from the top edge's.
  final Offset origin;
  final int quarter;
  final double length;

  /// How deep the crust is at the very start of the edge.
  final double lead;
  final List<FrostTooth> teeth;

  /// A point of this edge's frame, in the window's.
  Offset at(double along, double depth) =>
      origin +
      switch (quarter % 4) {
        0 => Offset(along, depth),
        1 => Offset(-depth, along),
        2 => Offset(-along, -depth),
        _ => Offset(depth, -along),
      };
}

/// The ice one window will grow, in that window's own frame.
class FrostPlan {
  const FrostPlan({
    required this.size,
    required this.cap,
    required this.edges,
    required this.spines,
  });

  static const FrostPlan none = FrostPlan(
    size: Size.zero,
    cap: 0,
    edges: [],
    spines: [],
  );

  final Size size;

  /// How far in from a corner the ice gets: the theme's reach, held to a
  /// share of the window.
  final double cap;
  final List<FrostEdge> edges;
  final List<FrostSpine> spines;

  bool get isEmpty => edges.isEmpty;
}

const double _third = math.pi / 3;

List<FrostBarb> _barbs(SeededRandom rng, double angle, double length) {
  final barbs = <FrostBarb>[];
  final spacing = (length / 11).clamp(3.5, 7.0);
  for (
    var d = spacing * rng.range(0.7, 1.2);
    d < length * 0.95;
    d += spacing * rng.range(0.85, 1.2)
  ) {
    final along = d / length;
    // Short at the root, longest a little way out, tapering to the tip.
    final shape = math.pow(1 - along, 0.75) * (along < 0.15 ? along / 0.15 : 1);
    for (final side in const [-1.0, 1.0]) {
      final reach = length * 0.36 * shape * rng.range(0.7, 1.05);
      if (reach < 1.5) continue;
      barbs.add(
        FrostBarb(
          at: d,
          angle: angle + side * _third * rng.range(0.9, 1.08),
          length: reach,
          twigs: reach > 8,
        ),
      );
    }
  }
  return barbs;
}

/// Plans the ice for a window [size] across.
///
/// [reach] is the theme's — how far the ice gets in from a corner — held to a
/// share of the window so a small one keeps a clear middle. [seed] is the
/// window's, so every window frosts differently and the same window the same
/// way twice.
FrostPlan planFrost(Size size, {required double reach, required int seed}) {
  if (size.shortestSide < kFrostMinWindow || reach <= 0) return FrostPlan.none;
  final cap = math.min(reach, size.shortestSide * 0.42);
  if (cap < 6) return FrostPlan.none;
  final rng = SeededRandom(
    mixSeed([seed, size.width.round(), size.height.round(), 0x1CE]),
  );

  // How deep the crust stands [t] from the nearer corner: the full reach in
  // the corner itself, falling away along the frame to a thin rim. Two edges
  // of that meet in a hollow curve, which is how frost takes a pane — from
  // the corners, along the frame, the middle last.
  double profile(double t) => cap * (0.16 + 0.84 * math.exp(-t / (cap * 1.1)));

  final w = size.width;
  final h = size.height;
  final frames = [
    (Offset.zero, 0, w),
    (Offset(w, 0), 1, h),
    (Offset(w, h), 2, w),
    (Offset(0, h), 3, h),
  ];
  final edges = <FrostEdge>[];
  final spines = <FrostSpine>[];
  for (final (origin, quarter, length) in frames) {
    double near(double along) => math.min(along, length - along);
    final teeth = <FrostTooth>[];
    var from = 0.0;
    while (from < length) {
      // Uneven on purpose — a run of equal teeth reads as a zip, not as ice —
      // and finer where the crust is thin.
      final width =
          rng.range(4, 15) +
          10 * unit(profile(near(from)) / cap) * rng.nextDouble();
      final to = math.min(length, from + width);
      final tipAt = from + (to - from) * rng.range(0.25, 0.75);
      // Most stand about as deep as the crust; one in six is a needle.
      final stand = rng.chance(0.16)
          ? rng.range(1.15, 1.6)
          : rng.range(0.5, 1.0);
      final depth = profile(near(tipAt)) * stand;
      teeth.add(
        FrostTooth(
          tipAt: tipAt,
          depth: depth,
          to: to,
          valley: math.min(depth, profile(near(to))) * rng.range(0.18, 0.5),
          start: rng.range(0, 0.4),
        ),
      );
      from = to;
    }
    final edge = FrostEdge(
      origin: origin,
      quarter: quarter,
      length: length,
      lead: cap * rng.range(0.5, 0.8),
      teeth: List.unmodifiable(teeth),
    );
    edges.add(edge);

    // The feathers: one hugging the frame out of each corner, one across the
    // diagonal, and a scatter of shorter ones along the run between.
    final inward = (quarter + 1) * math.pi / 2;
    void feather(double along, double angle, double length, double start) {
      spines.add(
        FrostSpine(
          root: edge.at(along, 0),
          angle: angle,
          length: length,
          start: start,
          barbs: _barbs(rng, angle, length),
        ),
      );
    }

    feather(
      rng.range(0, cap * 0.12),
      inward - math.pi / 2 + rng.range(0.16, 0.3),
      cap * rng.range(0.95, 1.25),
      rng.range(0, 0.1),
    );
    feather(
      length - rng.range(0, cap * 0.12),
      inward + math.pi / 2 - rng.range(0.16, 0.3),
      cap * rng.range(0.95, 1.25),
      rng.range(0, 0.1),
    );
    feather(
      0,
      inward - math.pi / 4 + rng.jitter(0.12),
      cap * rng.range(0.6, 0.8),
      rng.range(0.05, 0.2),
    );
    for (
      var along = cap * 1.4 + rng.range(0, 60);
      along < length - cap * 1.4;
      along += rng.range(46, 120)
    ) {
      feather(
        along,
        inward + rng.jitter(0.38),
        cap * rng.range(0.28, 0.62),
        rng.range(0.1, 0.55),
      );
    }
  }

  return FrostPlan(
    size: size,
    cap: cap,
    edges: List.unmodifiable(edges),
    spines: List.unmodifiable(spines),
  );
}

Offset _polar(double angle, double distance) =>
    Offset(math.cos(angle), math.sin(angle)) * distance;

/// A [FrostPlan] grown to one moment, as the paths it is painted with.
class FrostPaths {
  FrostPaths._(this.crusts, this.rim, this.spines, this.barbs, this.twigs);

  /// The crust along each edge, as a closed shape, with the edge it is on.
  final List<(FrostEdge, ui.Path)> crusts;

  /// Every crust's inner outline.
  final ui.Path rim;

  /// The feathers, as the three weights they are stroked in.
  final ui.Path spines;
  final ui.Path barbs;
  final ui.Path twigs;
}

/// The paths of [plan] grown to [ease].
FrostPaths frostPaths(FrostPlan plan, double ease) {
  final crusts = <(FrostEdge, ui.Path)>[];
  final rim = ui.Path();
  for (final edge in plan.edges) {
    final crust = ui.Path();
    final first = edge.at(0, edge.lead * ease);
    final corner = edge.at(0, 0);
    crust
      ..moveTo(corner.dx, corner.dy)
      ..lineTo(first.dx, first.dy);
    rim.moveTo(first.dx, first.dy);
    for (final tooth in edge.teeth) {
      final depth = tooth.depthAt(ease);
      final tip = edge.at(tooth.tipAt, depth);
      final end = edge.at(tooth.to, tooth.valley * ease);
      crust
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(end.dx, end.dy);
      rim
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(end.dx, end.dy);
    }
    final last = edge.at(edge.length, 0);
    crust
      ..lineTo(last.dx, last.dy)
      ..close();
    crusts.add((edge, crust));
  }

  final spines = ui.Path();
  final barbs = ui.Path();
  final twigs = ui.Path();
  for (final spine in plan.spines) {
    final reach = spine.reachAt(ease);
    if (reach < 0.75) continue;
    final tip = spine.root + _polar(spine.angle, reach);
    spines
      ..moveTo(spine.root.dx, spine.root.dy)
      ..lineTo(tip.dx, tip.dy);
    for (final barb in spine.barbs) {
      if (barb.at >= reach) break;
      // A barb grows as the spine passes it, so the tip is always bare.
      final grown = unit((reach - barb.at) / math.max(barb.length * 1.4, 1));
      final length = barb.length * grown;
      if (length < 0.75) continue;
      final from = spine.root + _polar(spine.angle, barb.at);
      final to = from + _polar(barb.angle, length);
      barbs
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
      if (!barb.twigs) continue;
      for (final share in const [0.45, 0.75]) {
        final sprout = unit((grown - share) / 0.3);
        if (sprout <= 0) continue;
        final at = from + _polar(barb.angle, barb.length * share);
        final twig = barb.length * 0.3 * sprout;
        for (final side in const [-1.0, 1.0]) {
          final end = at + _polar(barb.angle + side * _third, twig);
          twigs
            ..moveTo(at.dx, at.dy)
            ..lineTo(end.dx, end.dy);
        }
      }
    }
  }
  return FrostPaths._(crusts, rim, spines, barbs, twigs);
}

/// Paints [plan] grown to [ease] at the canvas's origin.
///
/// [paths] is [frostPaths] for the same pair, so a caller that paints one
/// stage many times builds them once.
void paintFrost(
  ui.Canvas canvas,
  FrostPlan plan,
  double ease, {
  required Color color,
  double opacity = 1,
  FrostPaths? paths,
}) {
  if (plan.isEmpty || ease <= 0 || opacity <= 0) return;
  Color tint(double strength) =>
      color.withValues(alpha: color.a * strength * opacity);
  final light = Color.lerp(color, const Color(0xFFFFFFFF), 0.5)!;
  final built = paths ?? frostPaths(plan, ease);

  // The crust: ice thickest against the frame and thinning to its teeth. Two
  // edges overlap in each corner, which is where it should be thickest.
  final depth = plan.cap * ease;
  final fill = Paint();
  for (final (edge, crust) in built.crusts) {
    fill.shader = ui.Gradient.linear(
      edge.at(0, 0),
      edge.at(0, math.max(depth, 1)),
      [tint(0.72), tint(0.3), tint(0.1)],
      const [0, 0.4, 1],
    );
    canvas.drawPath(crust, fill);
  }

  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.miter
    ..strokeCap = StrokeCap.round;
  canvas
    ..drawPath(
      built.rim,
      stroke
        ..strokeWidth = 1.0
        ..color = light.withValues(alpha: color.a * 0.8 * opacity),
    )
    ..drawPath(
      built.twigs,
      stroke
        ..strokeWidth = 0.8
        ..color = tint(0.6),
    )
    ..drawPath(
      built.barbs,
      stroke
        ..strokeWidth = 1.05
        ..color = tint(0.82),
    )
    ..drawPath(
      built.spines,
      stroke
        ..strokeWidth = 1.5
        ..color = light.withValues(alpha: color.a * opacity),
    );
}

/// A piece of ice in the air.
class FrostShard {
  const FrostShard({
    required this.from,
    required this.velocity,
    required this.born,
    required this.life,
    required this.size,
    required this.turn,
    required this.spin,
    required this.bright,
  });

  final Offset from;
  final Offset velocity;
  final double born;
  final double life;
  final double size;

  /// Its attitude at launch, and how fast that turns, in radians.
  final double turn;
  final double spin;

  /// Whether it catches the light: the lighter of the two tones.
  final bool bright;

  bool alive(double now) => now - born < life;

  Offset at(double now) {
    final t = now - born;
    return from + velocity * t + Offset(0, 0.5 * kShardGravity * t * t);
  }

  /// 1 as it breaks off, 0 as it is gone — late, so it reads as ice falling
  /// rather than ice fading.
  double alpha(double now) {
    final t = unit((now - born) / life);
    return 1 - t * t;
  }
}

/// Breaks [plan], grown to [ease], into shards launched at [now] from a window
/// whose corner is at [origin].
List<FrostShard> shatterFrost(
  FrostPlan plan,
  double ease, {
  required Offset origin,
  required double now,
  required SeededRandom rng,
}) {
  final spots = <(Offset, double)>[];
  for (final edge in plan.edges) {
    for (final tooth in edge.teeth) {
      final depth = tooth.depthAt(ease);
      if (depth < 3) continue;
      spots.add((
        origin + edge.at(tooth.tipAt, depth * rng.range(0.25, 0.8)),
        depth,
      ));
    }
  }
  for (final spine in plan.spines) {
    final reach = spine.reachAt(ease);
    if (reach < 3) continue;
    final pieces = 1 + (reach / 14).floor();
    for (var i = 0; i < pieces; i++) {
      final along = reach * (i + rng.nextDouble()) / pieces;
      spots.add((origin + spine.root + _polar(spine.angle, along), reach));
    }
  }
  // A big window has more ice than there are shards to spare: every nth.
  final stride = (spots.length / kShardsPerWindow).ceil().clamp(1, 1 << 20);
  final shards = <FrostShard>[];
  for (var i = rng.nextInt(stride); i < spots.length; i += stride) {
    final (at, reach) = spots[i];
    final heading = rng.range(0, 2 * math.pi);
    shards.add(
      FrostShard(
        from: at,
        // Thrown every way, with a little hop so the break reads as a burst
        // before gravity has it.
        velocity:
            _polar(heading, rng.range(30, 230)) + Offset(0, -rng.range(0, 130)),
        born: now + rng.range(0, 0.06),
        life: rng.range(0.45, kShardLife),
        size: (3 + reach * rng.range(0.05, 0.2)).clamp(3.0, 13.0),
        turn: rng.range(0, 2 * math.pi),
        spin: rng.jitter(9),
        bright: rng.chance(0.4),
      ),
    );
  }
  return shards;
}

class _Frost {
  _Frost(this.box, {required this.since, required this.shown});

  WindowBox box;

  /// When the window last came to rest, and when it last came into view.
  double since;
  double shown;

  FrostPlan? plan;
  int _pathStage = -1;
  FrostPaths? _paths;

  FrostPaths paths(FrostPlan plan, int stage) {
    if (_pathStage != stage || _paths == null) {
      _pathStage = stage;
      _paths = frostPaths(plan, frostEase(stage / kFrostStages));
    }
    return _paths!;
  }

  void forget() {
    _pathStage = -1;
    _paths = null;
  }
}

/// The ice on every window of one output.
class FrostField {
  FrostField({required this.reach, required this.growth, this.seed = 0})
    : _rng = SeededRandom(mixSeed([seed, 0x5A7D]));

  /// `window_decor_reach`, in logical pixels.
  final double reach;

  /// `window_decor_growth`: how long a window sits still to be fully frosted,
  /// in seconds.
  final double growth;
  final int seed;

  final SeededRandom _rng;
  final Map<int, _Frost> _byId = {};
  List<_Frost> _order = const [];
  List<List<Rect>> _covers = const [];
  final List<FrostShard> _shards = [];

  /// How many windows the field is keeping a clock for, hidden ones included.
  int get windowCount => _byId.length;

  /// How many shards have been launched and not yet pruned.
  int get shardCount => _shards.length;

  FrostPlan _planFor(_Frost frost) => frost.plan ??= planFrost(
    frost.box.rect.size,
    reach: reach,
    seed: mixSeed([seed, frost.box.id]),
  );

  int _stage(_Frost frost, double now) {
    if (growth <= 0) return kFrostStages;
    final progress = (now - frost.since) / growth;
    if (progress <= 0) return 0;
    // The epsilon is for the timer that fires *at* a boundary: the stage it
    // was set for must be the one it finds.
    return math.min(kFrostStages, (progress * kFrostStages + 1e-6).floor());
  }

  /// How much of its reach the ice on window [id] covers at [now], 0–1, or 0
  /// for a window the field does not know.
  double growthOf(int id, double now) {
    final frost = _byId[id];
    if (frost == null) return 0;
    return frostEase(_stage(frost, now) / kFrostStages);
  }

  double _opacity(_Frost frost, double now) =>
      unit((now - frost.shown - kFrostRevealDelay) / kFrostRevealFade);

  void _shatter(_Frost frost, double now) {
    if (!frost.box.visible) return;
    final ease = frostEase(_stage(frost, now) / kFrostStages);
    // Ice still held back from view has nothing to break.
    if (ease < 0.04 || _opacity(frost, now) <= 0) return;
    _shards.addAll(
      shatterFrost(
        _planFor(frost),
        ease,
        origin: frost.box.rect.topLeft,
        now: now,
        rng: _rng,
      ),
    );
    if (_shards.length > kFrostMaxShards) {
      _shards.removeRange(0, _shards.length - kFrostMaxShards);
    }
  }

  /// Takes the windows as they now are, bottom to top, in the output's own
  /// coordinates.
  ///
  /// A window that moved, was resized, or that the compositor says moved
  /// shatters and starts again; one that closed shatters and is forgotten; a
  /// new one starts from nothing. A window that only went out of view or came
  /// back keeps its clock.
  void update(List<WindowBox> boxes, double now) {
    prune(now);
    final seen = <int>{};
    final kept = <WindowBox>[];
    final order = <_Frost>[];
    for (final box in boxes) {
      if (!seen.add(box.id)) continue;
      kept.add(box);
      final frost = _byId[box.id];
      if (frost == null) {
        // Already in view, so nothing to hold back for: there is no ice yet.
        order.add(
          _byId[box.id] = _Frost(
            box,
            since: now,
            shown: now - kFrostRevealDelay - kFrostRevealFade,
          ),
        );
        continue;
      }
      final old = frost.box;
      if (old.rect != box.rect || old.moves != box.moves) {
        _shatter(frost, now);
        frost.since = now;
        frost.forget();
        if (old.rect.size != box.rect.size) frost.plan = null;
      }
      if (box.visible && !old.visible) frost.shown = now;
      frost.box = box;
      order.add(frost);
    }
    for (final id in _byId.keys.toList()) {
      if (seen.contains(id)) continue;
      _shatter(_byId.remove(id)!, now);
    }
    _order = order;
    _covers = coveringRects(kept);
  }

  /// Forgets every window without breaking anything — the compositor went
  /// away, which is not the windows moving.
  void clear() {
    _byId.clear();
    _order = const [];
    _covers = const [];
  }

  /// Drops the shards that have had their time.
  void prune(double now) => _shards.removeWhere((shard) => !shard.alive(now));

  /// Whether a shard is in the air at [now].
  bool flying(double now) => _shards.any((shard) => shard.alive(now));

  /// Whether ice is still fading back into view at [now].
  bool revealing(double now) {
    for (final frost in _order) {
      if (!frost.box.visible) continue;
      if (now - frost.shown >= kFrostRevealDelay + kFrostRevealFade) continue;
      if (_stage(frost, now) > 0) return true;
    }
    return false;
  }

  /// Whether anything needs a frame, rather than a timer, at [now].
  bool animating(double now) => flying(now) || revealing(now);

  /// When the ice on a window in view next grows a step, or null when every
  /// one of them is as frosted as it gets.
  double? nextStageAt(double now) {
    if (growth <= 0) return null;
    double? next;
    for (final frost in _order) {
      if (!frost.box.visible || _planFor(frost).isEmpty) continue;
      final stage = _stage(frost, now);
      if (stage >= kFrostStages) continue;
      final at = frost.since + (stage + 1) * growth / kFrostStages;
      if (next == null || at < next) next = at;
    }
    return next;
  }

  /// Paints the ice on every window in view, each cut away from the windows
  /// over it.
  void paint(ui.Canvas canvas, double now, {required Color color}) {
    for (var i = 0; i < _order.length; i++) {
      final frost = _order[i];
      if (!frost.box.visible) continue;
      final stage = _stage(frost, now);
      if (stage == 0) continue;
      final opacity = _opacity(frost, now);
      if (opacity <= 0) continue;
      final plan = _planFor(frost);
      if (plan.isEmpty) continue;
      final rect = frost.box.rect;
      canvas
        ..save()
        ..clipRect(rect);
      for (final cover in _covers[i]) {
        canvas.clipRect(cover, clipOp: ui.ClipOp.difference);
      }
      canvas.translate(rect.left, rect.top);
      paintFrost(
        canvas,
        plan,
        frostEase(stage / kFrostStages),
        color: color,
        opacity: opacity,
        paths: frost.paths(plan, stage),
      );
      canvas.restore();
    }
  }

  /// Paints the shards in the air at [now].
  void paintShards(ui.Canvas canvas, double now, {required Color color}) {
    if (_shards.isEmpty) return;
    final bright = Color.lerp(color, const Color(0xFFFFFFFF), 0.6)!;
    final paint = Paint();
    final path = ui.Path();
    for (final shard in _shards) {
      if (now < shard.born || !shard.alive(now)) continue;
      final at = shard.at(now);
      final turn = shard.turn + shard.spin * (now - shard.born);
      // A sliver, not a regular triangle: three corners at uneven radii.
      final a = at + _polar(turn, shard.size);
      final b = at + _polar(turn + 2.2, shard.size * 0.62);
      final c = at + _polar(turn + 4.1, shard.size * 0.8);
      path
        ..reset()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close();
      final tone = shard.bright ? bright : color;
      paint.color = tone.withValues(alpha: tone.a * shard.alpha(now));
      canvas.drawPath(path, paint);
    }
  }
}
