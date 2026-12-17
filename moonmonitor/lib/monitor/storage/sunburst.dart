// The sunburst: a folder at the centre, what is in it as rings around it.
//
// Three things are kept apart so that the pointer crossing the chart costs
// almost nothing. The rings are one picture behind a repaint boundary,
// repainted only when the layout changes or while they grow in. What the
// pointer is on is a second, sparse layer — a veil and the few arcs it
// leaves bright — repainted from a notifier. And the words at the centre are
// a third, rebuilt from the same notifier. Nothing here ticks at rest.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/monitor/storage/sunburst_layout.dart';

/// What the pointer is on, shared by the chart and the list beside it.
@immutable
class StorageHover {
  const StorageHover(this.entryKey, [this.arc]);

  /// The first-ring entry: a row of the list.
  final int entryKey;

  /// The arc itself, where the pointer is on the chart; null where it is on
  /// a row, which lights the row's whole wedge.
  final SunburstArc? arc;

  @override
  bool operator ==(Object other) =>
      other is StorageHover &&
      other.entryKey == entryKey &&
      identical(other.arc, arc);

  @override
  int get hashCode => Object.hash(entryKey, arc);
}

/// The words at the chart's centre.
@immutable
class SunburstReadout {
  const SunburstReadout({
    required this.title,
    required this.value,
    this.caption,
  });

  final String title;
  final String value;
  final String? caption;
}

class Sunburst extends StatefulWidget {
  const Sunburst({
    super.key,
    required this.layout,
    required this.palette,
    required this.hover,
    required this.readout,
    required this.onArcTap,
    this.onUp,
    this.busy = false,
  });

  final SunburstLayout layout;
  final StoragePalette palette;
  final ValueNotifier<StorageHover?> hover;

  /// What the centre says for [hover] — null is the centre folder itself.
  final SunburstReadout Function(StorageHover? hover) readout;
  final ValueChanged<SunburstArc> onArcTap;

  /// A click on the centre: up to the folder above. Null at the top.
  final VoidCallback? onUp;

  /// Whether the folder is still being read, shown where there is nothing to
  /// draw yet.
  final bool busy;

  @override
  State<Sunburst> createState() => _SunburstState();
}

class _SunburstState extends State<Sunburst>
    with SingleTickerProviderStateMixin {
  /// The rings growing out from the centre. Runs when the centre folder
  /// changes, and at no other time: a scan filling the same folder in moves
  /// the arcs where they stand.
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );

  final ValueNotifier<bool> _overCentre = ValueNotifier(false);

  @override
  void didUpdateWidget(Sunburst old) {
    super.didUpdateWidget(old);
    if (old.layout.focus != widget.layout.focus) _grow.forward(from: 0);
    if (!identical(old.layout, widget.layout) &&
        widget.hover.value?.arc != null) {
      // The arc under the pointer belonged to the layout that has just been
      // replaced. It is let go after this frame, not in it: clearing it
      // notifies, and this is a build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _clearOwnHover();
      });
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    _overCentre.dispose();
    super.dispose();
  }

  void _clearOwnHover() {
    if (widget.hover.value?.arc != null) widget.hover.value = null;
  }

  void _onHover(Offset position, Size size) {
    final geometry = SunburstGeometry(size, widget.layout.rings.length);
    final (ring, angle) = geometry.locate(position);
    _overCentre.value = ring == 0;
    final arc = ring > 0 ? widget.layout.arcAt(ring, angle) : null;
    if (arc == null) {
      _clearOwnHover();
    } else if (!identical(widget.hover.value?.arc, arc)) {
      widget.hover.value = StorageHover(arc.top, arc);
    }
  }

  void _onTap(Offset position, Size size) {
    final geometry = SunburstGeometry(size, widget.layout.rings.length);
    final (ring, angle) = geometry.locate(position);
    if (ring == 0) {
      widget.onUp?.call();
      return;
    }
    final arc = ring > 0 ? widget.layout.arcAt(ring, angle) : null;
    if (arc != null) widget.onArcTap(arc);
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final geometry = SunburstGeometry(size, widget.layout.rings.length);
        return MouseRegion(
          onHover: (event) => _onHover(event.localPosition, size),
          onExit: (_) {
            _overCentre.value = false;
            _clearOwnHover();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _onTap(details.localPosition, size),
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _RingsPainter(
                      layout: widget.layout,
                      palette: widget.palette,
                      grow: _grow,
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _HoverPainter(
                      layout: widget.layout,
                      palette: widget.palette,
                      hover: widget.hover,
                    ),
                  ),
                ),
                Center(
                  child: SizedBox(
                    width: geometry.hole * 2 - 14,
                    height: geometry.hole * 2 - 14,
                    child: _Centre(
                      theme: theme,
                      hover: widget.hover,
                      overCentre: _overCentre,
                      readout: widget.readout,
                      canGoUp: widget.onUp != null,
                      busy: widget.busy && widget.layout.isEmpty,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Where the rings are in a box: shared by the painters and the hit test, so
/// what lights up is what is under the pointer.
class SunburstGeometry {
  SunburstGeometry(Size size, int rings)
    : centre = size.center(Offset.zero),
      outer = math.max(0, math.min(size.width, size.height) / 2 - 2) {
    hole = outer * 0.38;
    // Each ring a little thinner than the one inside it: the first ring is
    // the one read, the outer ones are texture.
    var weight = 1.0;
    var sum = 0.0;
    final weights = <double>[];
    for (var i = 0; i < rings; i++) {
      weights.add(weight);
      sum += weight;
      weight *= 0.86;
    }
    var radius = hole;
    bounds = [hole];
    for (final w in weights) {
      radius += (outer - hole) * w / sum;
      bounds.add(radius);
    }
  }

  final Offset centre;
  final double outer;
  late final double hole;

  /// The radius each ring starts at, and where the last ends.
  late final List<double> bounds;

  /// The ring [position] is in — 0 for the centre, -1 outside the chart —
  /// and its angle clockwise from twelve o'clock.
  (int, double) locate(Offset position) {
    final delta = position - centre;
    final radius = delta.distance;
    var angle = math.atan2(delta.dx, -delta.dy);
    if (angle < 0) angle += 2 * math.pi;
    if (radius < hole) return (0, angle);
    for (var i = 1; i < bounds.length; i++) {
      if (radius < bounds[i]) return (i, angle);
    }
    return (-1, angle);
  }

  /// The outline of an arc of ring [depth] with a gap of [gap] pixels kept
  /// clear around it, the ring scaled towards the hole by [scale] (1 is its
  /// place).
  Path arcPath(SunburstArc arc, {double gap = 2, double scale = 1}) {
    final inner = hole + (bounds[arc.depth - 1] - hole) * scale + gap / 2;
    final outer = hole + (bounds[arc.depth] - hole) * scale - gap / 2;
    final path = Path();
    if (outer <= inner) return path;
    // The same pixel gap at both radii, so the edges of neighbouring arcs
    // run parallel; never more than most of a thin arc.
    final padOuter = math.min(gap / 2 / outer, arc.sweep * 0.3);
    final padInner = math.min(gap / 2 / inner, arc.sweep * 0.3);
    const quarter = math.pi / 2;
    path
      ..arcTo(
        Rect.fromCircle(center: centre, radius: outer),
        arc.start + padOuter - quarter,
        arc.sweep - 2 * padOuter,
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: centre, radius: inner),
        arc.end - padInner - quarter,
        -(arc.sweep - 2 * padInner),
        false,
      )
      ..close();
    return path;
  }
}

/// An arc's colour: its ring's shade of its folder's hue — and for the lump
/// of things too thin to draw, that shade stepped back again, so it reads as
/// "the rest of this folder" rather than as one more thing in it.
Color _arcColor(StoragePalette palette, SunburstArc arc) {
  final color = palette.ring(arc.slot, arc.depth);
  return arc.kind == SunburstArcKind.rest && arc.depth > 1
      ? Color.lerp(color, palette.surface, 0.45)!
      : color;
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({
    required this.layout,
    required this.palette,
    required this.grow,
  }) : super(repaint: grow);

  final SunburstLayout layout;
  final StoragePalette palette;
  final Animation<double> grow;

  @override
  void paint(Canvas canvas, Size size) {
    final rings = layout.rings;
    final geometry = SunburstGeometry(size, rings.length);
    final paint = Paint()..isAntiAlias = true;
    final t = grow.value;

    if (layout.isEmpty) {
      // An empty folder still has a shape: one quiet ring.
      canvas.drawCircle(
        geometry.centre,
        (geometry.hole + geometry.bounds[1]) / 2,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = geometry.bounds[1] - geometry.hole - 2
          ..color = palette.track,
      );
      return;
    }

    for (var d = 0; d < rings.length; d++) {
      // Each ring starts a beat after the one inside it.
      final local = ((t * (1 + 0.22 * (rings.length - 1))) - 0.22 * d).clamp(
        0.0,
        1.0,
      );
      if (local <= 0) continue;
      final eased = Curves.easeOutCubic.transform(local);
      for (final arc in rings[d]) {
        paint.color = _arcColor(palette, arc).withValues(alpha: eased);
        canvas.drawPath(geometry.arcPath(arc, scale: eased), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      !identical(old.layout, layout) || old.palette != palette;
}

class _HoverPainter extends CustomPainter {
  _HoverPainter({
    required this.layout,
    required this.palette,
    required this.hover,
  }) : super(repaint: hover);

  final SunburstLayout layout;
  final StoragePalette palette;
  final ValueNotifier<StorageHover?> hover;

  @override
  void paint(Canvas canvas, Size size) {
    final hovered = hover.value;
    if (hovered == null || layout.isEmpty) return;
    final rings = layout.rings;
    final geometry = SunburstGeometry(size, rings.length);

    final lit = <SunburstArc>[];
    final arc = hovered.arc;
    if (arc != null) {
      lit.add(arc);
    } else {
      for (final ring in rings) {
        for (final a in ring) {
          if (a.top == hovered.entryKey) lit.add(a);
        }
      }
    }
    if (lit.isEmpty) return;

    // Everything else steps back…
    final middle = (geometry.hole + geometry.outer) / 2;
    canvas.drawCircle(
      geometry.centre,
      middle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = geometry.outer - geometry.hole + 2
        ..color = palette.surface.withValues(alpha: 0.5),
    );
    // …and what the pointer is on is drawn again, a shade brighter.
    final paint = Paint()..isAntiAlias = true;
    for (final a in lit) {
      paint.color = Color.lerp(
        _arcColor(palette, a),
        const Color(0xFFFFFFFF),
        0.14,
      )!;
      canvas.drawPath(geometry.arcPath(a), paint);
    }
  }

  @override
  bool shouldRepaint(_HoverPainter old) =>
      !identical(old.layout, layout) ||
      old.palette != palette ||
      !identical(old.hover, hover);

  // A `painter:` answers every point as a hit; this layer is only ink.
  @override
  bool? hitTest(Offset position) => false;
}

class _Centre extends StatelessWidget {
  const _Centre({
    required this.theme,
    required this.hover,
    required this.overCentre,
    required this.readout,
    required this.canGoUp,
    required this.busy,
  });

  final MoonswingStyle theme;
  final ValueNotifier<StorageHover?> hover;
  final ValueNotifier<bool> overCentre;
  final SunburstReadout Function(StorageHover? hover) readout;
  final bool canGoUp;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const Center(child: MoonswingLoadingIndicator(size: 20));
    }
    // Two builders rather than one over a merged listenable: a merge made in
    // `build` is a new object every build, which re-subscribes each time.
    return ValueListenableBuilder<StorageHover?>(
      valueListenable: hover,
      builder: (context, hovered, _) => ValueListenableBuilder<bool>(
        valueListenable: overCentre,
        builder: (context, over, _) => _words(hovered, over),
      ),
    );
  }

  Widget _words(StorageHover? hovered, bool over) {
    final words = readout(hovered);
    final caption = words.caption;
    final goingUp = canGoUp && over && hovered == null;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (canGoUp) ...[
          MoonswingIcon(
            MoonswingGlyph.arrowUp,
            size: 11,
            color: theme.popupForeground.withValues(
              alpha: goingUp ? 0.95 : 0.4,
            ),
          ),
          const SizedBox(height: 3),
        ],
        Text(
          words.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: MoonswingFontSizes.secondary,
            fontFamily: theme.fontFamily,
            color: theme.popupForeground.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 1),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            words.value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 22,
              height: 1.15,
              fontFamily: theme.fontFamily,
              fontWeight: FontWeight.w600,
              color: theme.popupForeground,
            ),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 1),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: MoonswingFontSizes.caption,
              fontFamily: theme.fontFamily,
              color: theme.popupForeground.withValues(alpha: 0.55),
            ),
          ),
        ],
      ],
    );
  }
}
