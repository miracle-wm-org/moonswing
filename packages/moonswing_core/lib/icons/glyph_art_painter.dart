/// Puts a [GlyphArt] on a canvas: the SVG path reader, the candy stripes, and
/// the pack's trimmings as colours.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:moonswing_core/icons/glyph_art.dart';

/// Snow, fur trim and icing.
const Color kInkSnow = Color(0xFFFFFFFF);

/// Berries, ribbon and candy stripes.
const Color kInkBerry = Color(0xFFE5484D);

/// Holly and fir.
const Color kInkHolly = Color(0xFF3FA66B);

/// Stars and candlelight.
const Color kInkGold = Color(0xFFF5C451);

/// Ice and frost.
const Color kInkIce = Color(0xFF9FD3FF);

/// [tone] as a colour, for a glyph the call site asked for in [main].
///
/// A trimming keeps its own hue and takes the call site's **opacity**: a
/// greyed-out row passes a colour at part alpha, and berries at full strength
/// on a half-faded bell would be the one bright thing in a disabled control.
Color inkColor(InkTone tone, Color main) {
  final own = switch (tone) {
    InkTone.main => main,
    InkTone.snow => kInkSnow,
    InkTone.berry => kInkBerry,
    InkTone.holly => kInkHolly,
    InkTone.gold => kInkGold,
    InkTone.ice => kInkIce,
  };
  return tone == InkTone.main || main.a >= 1.0
      ? own
      : own.withValues(alpha: own.a * main.a);
}

/// Whether [color] is so near [kInkBerry] that a berry stripe on it would not
/// show — an error-red icon — in which case a candy cane is striped in snow.
bool _isBerryish(Color color) =>
    color.r > 0.62 && color.g < 0.48 && color.b < 0.48;

/// Paths parsed so far, by their text. A pack is a few hundred strings drawn
/// over and over; none is parsed twice.
final Map<String, Path> _paths = {};

/// The stripes of a candy cane so far, by path text and line width.
final Map<(String, double), Path> _stripes = {};

/// [d] as a [Path], parsed once.
///
/// Throws a [FormatException] for a path that is not SVG path syntax —
/// `test/winter_icons_test.dart` walks every shipped one, so a painter never
/// meets one.
Path glyphPath(String d) => _paths[d] ??= parseSvgPath(d);

/// The stripes across a candy cane drawn along [d] at [width]: short lengths
/// of the path itself, to be stroked with butt caps so each is a band across
/// the stick. The first starts a little way in, so the cane's rounded tip is
/// the stick's own colour.
Path candyStripes(String d, double width) => _stripes[(d, width)] ??= () {
  final stripes = Path();
  final on = width * 0.58;
  final period = width * 1.52;
  for (final metric in glyphPath(d).computeMetrics()) {
    // Centred along the contour, so both ends show the same amount of
    // stick and a short cane does not end on half a stripe.
    final count = math.max(1, ((metric.length - on) / period).floor() + 1);
    final used = (count - 1) * period + on;
    var at = math.max(0.0, (metric.length - used) / 2);
    for (var i = 0; i < count; i++) {
      final end = math.min(metric.length, at + on);
      if (end > at) {
        stripes.addPath(metric.extractPath(at, end), Offset.zero);
      }
      at += period;
    }
  }
  return stripes;
}();

/// Draws [art] into [box] — its 24-unit grid scaled to the box's shorter side
/// and centred — in [color].
void paintGlyphArt(Canvas canvas, Rect box, GlyphArt art, Color color) {
  final unit = box.shortestSide / kGlyphGrid;
  if (unit <= 0 || !unit.isFinite) return;
  canvas
    ..save()
    ..translate(
      box.left + (box.width - box.shortestSide) / 2,
      box.top + (box.height - box.shortestSide) / 2,
    )
    ..scale(unit);
  final paint = Paint()..isAntiAlias = true;
  for (final ink in art.inks) {
    final placed =
        ink.dx != 0 || ink.dy != 0 || ink.scale != 1 || ink.turn != 0;
    if (placed) {
      canvas
        ..save()
        ..translate(ink.dx, ink.dy)
        ..rotate(ink.turn * math.pi / 180)
        ..scale(ink.scale);
    }
    final path = glyphPath(ink.d);
    final tone = inkColor(ink.tone, color);
    switch (ink.style) {
      case InkStyle.fill:
        paint
          ..style = PaintingStyle.fill
          ..color = tone;
        canvas.drawPath(path, paint);
      case InkStyle.stroke:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = ink.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tone;
        canvas.drawPath(path, paint);
      case InkStyle.candy:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = ink.width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tone;
        canvas.drawPath(path, paint);
        paint
          ..strokeCap = StrokeCap.butt
          ..color = inkColor(
            _isBerryish(tone) ? InkTone.snow : InkTone.berry,
            color,
          );
        canvas.drawPath(candyStripes(ink.d, ink.width), paint);
    }
    if (placed) canvas.restore();
  }
  canvas.restore();
}

/// The box [art]'s ink covers on the grid, line widths included — for the
/// test that keeps every glyph inside its 24 units.
///
/// Walked along each contour rather than read off [Path.getBounds], which
/// answers the box of a curve's *control points*: a long arc's lie well
/// outside the arc, and a turned ink's box is not its outline's.
Rect glyphArtBounds(GlyphArt art) {
  Rect? bounds;
  for (final ink in art.inks) {
    final a = ink.turn * math.pi / 180;
    final c = math.cos(a) * ink.scale;
    final s = math.sin(a) * ink.scale;
    Rect? r;
    for (final metric in glyphPath(ink.d).computeMetrics()) {
      final steps = math.max(1, (metric.length / 0.1).ceil());
      for (var i = 0; i <= steps; i++) {
        final p = metric
            .getTangentForOffset(metric.length * i / steps)
            ?.position;
        if (p == null) continue;
        final at = Offset(
          p.dx * c - p.dy * s + ink.dx,
          p.dx * s + p.dy * c + ink.dy,
        );
        final point = Rect.fromPoints(at, at);
        r = r == null ? point : r.expandToInclude(point);
      }
    }
    if (r == null) continue;
    if (ink.style != InkStyle.fill) r = r.inflate(ink.width * ink.scale / 2);
    bounds = bounds == null ? r : bounds.expandToInclude(r);
  }
  return bounds ?? Rect.zero;
}

// ---------------------------------------------------------------------------
// SVG path syntax
// ---------------------------------------------------------------------------

/// Reads [d], SVG path data, into a [Path].
///
/// The whole grammar an icon needs: move, line, horizontal, vertical, cubic
/// and quadratic curves with their smooth forms, elliptical arcs and close,
/// absolute and relative, with implicit repeats of a command's arguments.
/// Throws a [FormatException] on anything else, naming where.
Path parseSvgPath(String d) {
  final path = Path();
  final scan = _PathScanner(d);
  var current = Offset.zero;
  var start = Offset.zero;
  // The previous segment's last control point, for the smooth forms.
  Offset? cubicControl;
  Offset? quadControl;
  String? command;

  while (true) {
    scan.skipSeparators();
    if (scan.done) break;
    if (scan.atCommand) {
      command = scan.takeCommand();
    } else if (command == null) {
      throw FormatException('path data must start with a command', d, scan.at);
    } else if (command == 'M') {
      // Further pairs after a move are lines.
      command = 'L';
    } else if (command == 'm') {
      command = 'l';
    } else if (command == 'Z' || command == 'z') {
      throw FormatException('numbers after a close', d, scan.at);
    }
    final relative = command == command.toLowerCase();
    Offset point(double x, double y) =>
        relative ? current + Offset(x, y) : Offset(x, y);
    Offset? nextCubic;
    Offset? nextQuad;
    switch (command.toUpperCase()) {
      case 'M':
        current = point(scan.number(), scan.number());
        start = current;
        path.moveTo(current.dx, current.dy);
      case 'L':
        current = point(scan.number(), scan.number());
        path.lineTo(current.dx, current.dy);
      case 'H':
        final x = scan.number();
        current = Offset(relative ? current.dx + x : x, current.dy);
        path.lineTo(current.dx, current.dy);
      case 'V':
        final y = scan.number();
        current = Offset(current.dx, relative ? current.dy + y : y);
        path.lineTo(current.dx, current.dy);
      case 'C':
        final c1 = point(scan.number(), scan.number());
        final c2 = point(scan.number(), scan.number());
        final end = point(scan.number(), scan.number());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        nextCubic = c2;
        current = end;
      case 'S':
        final c1 = cubicControl == null ? current : current * 2 - cubicControl;
        final c2 = point(scan.number(), scan.number());
        final end = point(scan.number(), scan.number());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        nextCubic = c2;
        current = end;
      case 'Q':
        final c = point(scan.number(), scan.number());
        final end = point(scan.number(), scan.number());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        nextQuad = c;
        current = end;
      case 'T':
        final c = quadControl == null ? current : current * 2 - quadControl;
        final end = point(scan.number(), scan.number());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        nextQuad = c;
        current = end;
      case 'A':
        final rx = scan.number().abs();
        final ry = scan.number().abs();
        final rotation = scan.number();
        final large = scan.flag();
        final sweep = scan.flag();
        final end = point(scan.number(), scan.number());
        if (rx == 0 || ry == 0) {
          path.lineTo(end.dx, end.dy);
        } else {
          path.arcToPoint(
            end,
            radius: Radius.elliptical(rx, ry),
            rotation: rotation,
            largeArc: large,
            clockwise: sweep,
          );
        }
        current = end;
      case 'Z':
        path.close();
        current = start;
      default:
        throw FormatException('unknown path command "$command"', d, scan.at);
    }
    cubicControl = nextCubic;
    quadControl = nextQuad;
  }
  return path;
}

class _PathScanner {
  _PathScanner(this.text);

  final String text;
  int at = 0;

  bool get done => at >= text.length;

  static bool _isSeparator(int c) =>
      c == 0x20 || c == 0x2C || c == 0x09 || c == 0x0A || c == 0x0D;

  static bool _isLetter(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  void skipSeparators() {
    while (!done && _isSeparator(text.codeUnitAt(at))) {
      at++;
    }
  }

  /// A command letter is next — any letter but the `e` of an exponent, which
  /// only ever follows a digit and is taken by [number].
  bool get atCommand => !done && _isLetter(text.codeUnitAt(at));

  String takeCommand() => text[at++];

  /// An arc's flag: a lone `0` or `1`, which may run straight into the number
  /// after it (`a1 1 0 011 1`).
  bool flag() {
    skipSeparators();
    if (done) throw FormatException('expected a flag', text, at);
    final c = text.codeUnitAt(at);
    if (c != 0x30 && c != 0x31) {
      throw FormatException('expected a flag (0 or 1)', text, at);
    }
    at++;
    return c == 0x31;
  }

  double number() {
    skipSeparators();
    final from = at;
    if (!done && (text.codeUnitAt(at) == 0x2D || text.codeUnitAt(at) == 0x2B)) {
      at++;
    }
    var digits = 0;
    while (!done && _isDigit(text.codeUnitAt(at))) {
      at++;
      digits++;
    }
    if (!done && text.codeUnitAt(at) == 0x2E) {
      at++;
      while (!done && _isDigit(text.codeUnitAt(at))) {
        at++;
        digits++;
      }
    }
    if (digits == 0) throw FormatException('expected a number', text, from);
    if (!done && (text.codeUnitAt(at) == 0x65 || text.codeUnitAt(at) == 0x45)) {
      final mark = at;
      at++;
      if (!done &&
          (text.codeUnitAt(at) == 0x2D || text.codeUnitAt(at) == 0x2B)) {
        at++;
      }
      var exponent = 0;
      while (!done && _isDigit(text.codeUnitAt(at))) {
        at++;
        exponent++;
      }
      // An `e` with no digits after it was a command after all.
      if (exponent == 0) at = mark;
    }
    return double.parse(text.substring(from, at));
  }
}
