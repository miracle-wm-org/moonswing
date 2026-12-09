import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonmonitor/system/format.dart';

/// One line on a [TimeSeriesChart].
@immutable
class ChartSeries {
  const ChartSeries({
    required this.values,
    required this.color,
    this.filled = true,
    this.label = '',
    this.format = _plain,
  });

  /// Oldest first.
  final List<double> values;
  final Color color;
  final bool filled;

  /// What the hover readout calls this line.
  final String label;

  /// How the hover readout spells one of [values].
  final String Function(double value) format;

  static String _plain(double value) => value.toStringAsFixed(1);
}

/// The x position, counted in samples from the chart's left edge, that a
/// pointer at [x] on a chart [width] wide rests on — the sample under it, or
/// the nearest — or null where no position is (a chart too narrow or holding
/// too few slots to have any).
@visibleForTesting
int? chartSlotAt(double x, double width, int capacity) {
  if (capacity < 2 || width <= 0 || !x.isFinite) return null;
  final dx = width / (capacity - 1);
  return (x / dx).round().clamp(0, capacity - 1);
}

/// The index into a right-aligned list of [length] samples that [slot] falls
/// on, or null in the part of the chart the list has not filled yet.
@visibleForTesting
int? chartIndexAt(int slot, int capacity, int length) {
  final index = slot - (capacity - length);
  return index >= 0 && index < length ? index : null;
}

/// A filled line chart over a fixed number of samples, which reads out the
/// values under the pointer.
///
/// [capacity] — not `values.length` — is what maps the x axis. A history buffer
/// that is still filling therefore draws a line growing in from the left at a
/// constant time scale, rather than a full-width line that rescales horizontally
/// on every sample, which reads as the data lurching about.
///
/// **Hovering is the chart's own business and costs the lines nothing.** The
/// pointer is followed as the sample *slot* it rests on, in a notifier, so a
/// move within one slot changes nothing at all; and the lines are a picture
/// behind a boundary of their own, so the crosshair moving re-records only
/// itself. The readout follows the pointer, not the sample: a pointer left
/// resting reads whatever moment slides under it as new samples arrive.
class TimeSeriesChart extends StatefulWidget {
  const TimeSeriesChart({
    super.key,
    required this.series,
    required this.capacity,
    this.times,
    this.maxY = 100,
    this.height = 96,
    this.gridDivisions = 4,
  });

  final List<ChartSeries> series;
  final int capacity;

  /// When each sample was taken, oldest first and right-aligned like the
  /// values. Null leaves the readout without a time.
  final List<DateTime>? times;

  /// Null autoscales to the largest value present — what network throughput
  /// needs, having no natural ceiling.
  final double? maxY;
  final double height;
  final int gridDivisions;

  @override
  State<TimeSeriesChart> createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart> {
  /// The slot under the pointer, or null while it is elsewhere.
  final ValueNotifier<int?> _hover = ValueNotifier(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  void _onHover(PointerEvent event) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    _hover.value = chartSlotAt(
      event.localPosition.dx,
      box.size.width,
      widget.capacity,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final scale = resolveChartMaxY(widget.series, widget.maxY);

    // Size.infinite rather than a LayoutBuilder: a LayoutBuilder reports no
    // intrinsic dimensions, and these charts sit inside the Overview page's
    // IntrinsicHeight rows, which would then throw during layout. The readout
    // is positioned, so it takes no part in the stack's intrinsics either.
    return RepaintBoundary(
      child: MouseRegion(
        onEnter: _onHover,
        onHover: _onHover,
        onExit: (_) => _hover.value = null,
        child: SizedBox(
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            // The crosshair's dots sit on a line at 0% or 100%, half over the
            // edge.
            clipBehavior: Clip.none,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _TimeSeriesPainter(
                    series: widget.series,
                    capacity: widget.capacity,
                    scale: scale,
                    gridColor: theme.divider,
                    gridDivisions: widget.gridDivisions,
                  ),
                ),
              ),
              CustomPaint(
                size: Size.infinite,
                painter: _CrosshairPainter(
                  hover: _hover,
                  series: widget.series,
                  capacity: widget.capacity,
                  scale: scale,
                  lineColor: theme.popupForeground.withValues(alpha: 0.35),
                  ringColor: theme.controlSurface,
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<int?>(
                    valueListenable: _hover,
                    builder: (context, slot, _) =>
                        _buildReadout(theme, slot),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReadout(MoonswingStyle theme, int? slot) {
    if (slot == null) return const SizedBox.shrink();
    final capacity = widget.capacity;
    final rows = <Widget>[];

    final times = widget.times;
    if (times != null && times.isNotEmpty) {
      final index = chartIndexAt(slot, capacity, times.length);
      if (index != null) {
        final at = times[index];
        rows.add(Text(
          '${formatClockTime(at)}  ·  '
          '${formatSampleAge(times.last.difference(at))}',
          style: TextStyle(
            fontSize: MoonswingFontSizes.caption,
            fontFamily: theme.fontFamily,
            color: theme.popupForeground.withValues(alpha: 0.6),
          ),
        ));
      }
    }

    var values = 0;
    for (final s in widget.series) {
      final index = chartIndexAt(slot, capacity, s.values.length);
      if (index == null) continue;
      values++;
      rows.add(Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            if (s.label.isNotEmpty) ...[
              Text(
                s.label,
                style: TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  fontFamily: theme.fontFamily,
                  color: theme.popupForeground.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Text(
              s.format(s.values[index]),
              style: TextStyle(
                fontSize: MoonswingFontSizes.secondary,
                fontFamily: theme.fontFamily,
                fontWeight: FontWeight.w600,
                color: theme.popupForeground,
              ),
            ),
          ],
        ),
      ));
    }
    // Over the part of the chart not filled yet there is nothing to read.
    if (values == 0) return const SizedBox.shrink();

    final x = capacity < 2 ? 0.0 : slot / (capacity - 1);
    return CustomSingleChildLayout(
      delegate: _ReadoutLayout(fraction: x),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: theme.opaqueFill,
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
          border: Border.all(color: theme.divider),
          boxShadow: [BoxShadow(color: theme.popupShadowColor, blurRadius: 8)],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      ),
    );
  }
}

/// Puts the readout beside the crosshair — to its right, or to its left where
/// the right has no room — at the top of the chart, and never past either of
/// its edges.
class _ReadoutLayout extends SingleChildLayoutDelegate {
  const _ReadoutLayout({required this.fraction});

  /// The crosshair's place across the chart, 0 to 1.
  final double fraction;

  static const double _gap = 10;
  static const double _top = 4;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = fraction * size.width;
    var left = x + _gap;
    if (left + childSize.width > size.width) left = x - _gap - childSize.width;
    final maxLeft = size.width - childSize.width;
    left = maxLeft <= 0 ? 0 : left.clamp(0.0, maxLeft);
    return Offset(left, _top);
  }

  @override
  bool shouldRelayout(_ReadoutLayout old) => old.fraction != fraction;
}

/// The y ceiling a chart draws to: [maxY], or, when that is null, the largest
/// value any series holds.
double resolveChartMaxY(List<ChartSeries> series, double? maxY) {
  if (maxY != null) return maxY;
  var max = 0.0;
  for (final s in series) {
    for (final v in s.values) {
      if (v > max) max = v;
    }
  }
  // A flat-zero autoscaled chart would divide by zero; give it a nominal
  // ceiling so it draws a flat line along the bottom.
  return max > 0 ? max : 1;
}

double _yOf(double value, double scale, double height) =>
    height - (value / scale).clamp(0.0, 1.0) * height;

bool _seriesEqual(List<ChartSeries> a, List<ChartSeries> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].color != b[i].color) return false;
    if (!listEquals(a[i].values, b[i].values)) return false;
  }
  return true;
}

class _TimeSeriesPainter extends CustomPainter {
  const _TimeSeriesPainter({
    required this.series,
    required this.capacity,
    required this.scale,
    required this.gridColor,
    required this.gridDivisions,
  });

  final List<ChartSeries> series;
  final int capacity;
  final double scale;
  final Color gridColor;
  final int gridDivisions;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= gridDivisions; i++) {
      final y = size.height * i / gridDivisions;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    if (scale <= 0 || capacity < 2) return;

    final dx = size.width / (capacity - 1);

    for (final s in series) {
      if (s.values.length < 2) continue;

      // Right-align: the newest sample sits at the right edge and older ones
      // trail off to the left, so a partial buffer looks like a chart that has
      // not filled yet rather than one squeezed into the left margin.
      final firstIndex = capacity - s.values.length;

      final path = Path();
      for (var i = 0; i < s.values.length; i++) {
        final x = (firstIndex + i) * dx;
        final y = _yOf(s.values[i], scale, size.height);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      if (s.filled) {
        final fill = Path.from(path)
          ..lineTo((capacity - 1) * dx, size.height)
          ..lineTo(firstIndex * dx, size.height)
          ..close();
        canvas.drawPath(
          fill,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, 0),
              Offset(0, size.height),
              [
                s.color.withValues(alpha: 0.30),
                s.color.withValues(alpha: 0.0),
              ],
            ),
        );
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(_TimeSeriesPainter old) =>
      old.capacity != capacity ||
      old.scale != scale ||
      old.gridColor != gridColor ||
      old.gridDivisions != gridDivisions ||
      !_seriesEqual(old.series, series);
}

/// The line down the chart at the hovered slot and a dot where it crosses each
/// series. Repaints on [hover] alone; the lines beneath are another picture.
class _CrosshairPainter extends CustomPainter {
  _CrosshairPainter({
    required this.hover,
    required this.series,
    required this.capacity,
    required this.scale,
    required this.lineColor,
    required this.ringColor,
  }) : super(repaint: hover);

  final ValueListenable<int?> hover;
  final List<ChartSeries> series;
  final int capacity;
  final double scale;
  final Color lineColor;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = hover.value;
    if (slot == null || capacity < 2 || scale <= 0) return;

    final points = <(Offset, Color)>[];
    final x = slot * size.width / (capacity - 1);
    for (final s in series) {
      final index = chartIndexAt(slot, capacity, s.values.length);
      if (index == null) continue;
      points.add((Offset(x, _yOf(s.values[index], scale, size.height)), s.color));
    }
    if (points.isEmpty) return;

    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = lineColor
        ..strokeWidth = 1,
    );
    final ring = Paint()..color = ringColor;
    for (final (point, color) in points) {
      canvas.drawCircle(point, 4.5, ring);
      canvas.drawCircle(point, 3, Paint()..color = color);
    }
  }

  // Hover is the repaint listenable; this answers only the inputs.
  @override
  bool shouldRepaint(_CrosshairPainter old) =>
      old.capacity != capacity ||
      old.scale != scale ||
      old.lineColor != lineColor ||
      old.ringColor != ringColor ||
      !_seriesEqual(old.series, series);
}

/// The chart palette, derived from the user's accent so a retheme carries.
///
/// The style has one accent and no secondary, so a second and third series
/// colour are rotated off it in HSL rather than hardcoded — otherwise a user who
/// themes the shell blue would still get the stock pink on their memory graph.
Color chartPrimary(MoonswingStyle theme) => theme.accent;

Color chartSecondary(MoonswingStyle theme) => _rotate(theme.accent, 150);

Color chartTertiary(MoonswingStyle theme) => _rotate(theme.accent, 250);

Color _rotate(Color base, double degrees) {
  final hsl = HSLColor.fromColor(base);
  return hsl
      .withHue((hsl.hue + degrees) % 360)
      // The stock accent is dark and low-contrast against the panel; a chart
      // line needs to read at 1.5px, so lift it.
      .withLightness((hsl.lightness + 0.12).clamp(0.0, 1.0))
      .toColor();
}
