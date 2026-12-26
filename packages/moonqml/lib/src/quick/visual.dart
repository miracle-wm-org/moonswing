/// The items that put pixels down: `Rectangle`, `Text`, `Image`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart' show SvgBytesLoader, vg;

import '../engine/core.dart';
import '../engine/engine.dart';
import '../engine/value_types.dart';
import '../js/values.dart';
import 'item.dart';

ui.Color toUiColor(QColor c, [double alpha = 1]) => ui.Color.fromARGB(
    (c.a * alpha * 255).round().clamp(0, 255),
    (c.r * 255).round().clamp(0, 255),
    (c.g * 255).round().clamp(0, 255),
    (c.b * 255).round().clamp(0, 255));

// ---------------------------------------------------------------------------
// Rectangle
// ---------------------------------------------------------------------------

class BorderGroup extends QmlObject {
  BorderGroup(super.engine, void Function() changed) {
    width = define('width', 0.0, kind: PropKind.real, onChanged: changed);
    color =
        define('color', QColor.black, kind: PropKind.color, onChanged: changed);
    define('pixelAligned', true, kind: PropKind.boolean);
  }
  late final Prop width, color;
}

class GradientStop extends QmlObject {
  GradientStop(super.engine) {
    position = define('position', 0.0, kind: PropKind.real);
    color = define('color', QColor.black, kind: PropKind.color);
  }
  late final Prop position, color;
}

class QuickGradient extends QmlObject {
  QuickGradient(super.engine) {
    stops = define('stops', <Object?>[], kind: PropKind.list);
    orientation = define('orientation', 2, kind: PropKind.integer);
    defaultProperty = 'stops';
  }
  late final Prop stops, orientation;
}

class QuickRectangle extends QuickItem {
  QuickRectangle(super.engine) {
    color =
        define('color', QColor.white, kind: PropKind.color, onChanged: update);
    radius = define('radius', 0.0, kind: PropKind.real, onChanged: update);
    for (final corner in const [
      'topLeftRadius', 'topRightRadius', 'bottomLeftRadius', //
      'bottomRightRadius',
    ]) {
      define(corner, 0.0, kind: PropKind.real, onChanged: update);
    }
    border = BorderGroup(engine, update);
    define('border', border, kind: PropKind.object, readOnly: true);
    gradient = define('gradient', null, kind: PropKind.object, onChanged: _gradientChanged);
  }

  late final Prop color, radius, gradient;
  late final BorderGroup border;
  Reaction? _gradientReaction;

  void _gradientChanged() {
    // The stops are read while painting; this is what repaints for them.
    _gradientReaction?.dispose();
    _gradientReaction = null;
    final g = gradient.peek;
    if (g is QuickGradient) {
      _gradientReaction = Reaction(engine, () {
        g.orientation.value;
        final stops = g.stops.value;
        if (stops is List) {
          for (final s in stops) {
            if (s is GradientStop) {
              s.position.value;
              s.color.value;
            }
          }
        }
        update();
      })
        ..start();
    }
    update();
  }

  double _corner(String name, double fallback) {
    final p = props[name]!;
    return p.isSet ? p.peekNumber : fallback;
  }

  /// The rounded outline, inset by [inset].
  ui.RRect outline([double inset = 0]) {
    final w = width.peekNumber, h = height.peekNumber;
    final limit = math.max(0.0, math.min(w, h) / 2);
    final r = radius.peekNumber.clamp(0.0, limit);
    ui.Radius corner(String name) => ui.Radius.circular(
        math.max(0.0, _corner(name, r).clamp(0.0, limit) - inset));
    return ui.RRect.fromRectAndCorners(
      ui.Rect.fromLTWH(inset, inset, math.max(0.0, w - 2 * inset),
          math.max(0.0, h - 2 * inset)),
      topLeft: corner('topLeftRadius'),
      topRight: corner('topRightRadius'),
      bottomLeft: corner('bottomLeftRadius'),
      bottomRight: corner('bottomRightRadius'),
    );
  }

  @override
  void clipPaint(ui.Canvas canvas) => canvas.clipRRect(outline());

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final w = width.peekNumber, h = height.peekNumber;
    if (w <= 0 || h <= 0) return;
    final fill = color.peek as QColor;
    final g = gradient.peek;
    final borderWidth = border.width.peekNumber;
    final borderColor = border.color.peek as QColor;
    final shape = outline();
    final paint = ui.Paint()..isAntiAlias = true;
    if (g is QuickGradient) {
      final stops = [
        for (final s in (g.stops.peek as List))
          if (s is GradientStop) s,
      ]..sort((a, b) => a.position.peekNumber.compareTo(b.position.peekNumber));
      if (stops.length >= 2) {
        final horizontal = g.orientation.peek == 1;
        paint.shader = ui.Gradient.linear(
          ui.Offset.zero,
          horizontal ? ui.Offset(w, 0) : ui.Offset(0, h),
          [for (final s in stops) toUiColor(s.color.peek as QColor, alpha)],
          [for (final s in stops) s.position.peekNumber.clamp(0.0, 1.0)],
        );
        canvas.drawRRect(shape, paint);
      } else if (stops.length == 1) {
        paint.color = toUiColor(stops.first.color.peek as QColor, alpha);
        canvas.drawRRect(shape, paint);
      }
    } else if (fill.a > 0) {
      paint.color = toUiColor(fill, alpha);
      canvas.drawRRect(shape, paint);
    }
    if (borderWidth > 0 && borderColor.a > 0) {
      final stroke = ui.Paint()
        ..isAntiAlias = true
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = toUiColor(borderColor, alpha);
      canvas.drawRRect(outline(borderWidth / 2), stroke);
    }
  }

  @override
  void onDestroy() {
    _gradientReaction?.dispose();
    border.destroy();
    super.onDestroy();
  }
}

// ---------------------------------------------------------------------------
// Text
// ---------------------------------------------------------------------------

class QuickFont extends QmlObject {
  QuickFont(super.engine) {
    family = define('family', '', kind: PropKind.string);
    pixelSize = define('pixelSize', 0.0, kind: PropKind.real);
    pointSize = define('pointSize', 0.0, kind: PropKind.real);
    bold = define('bold', false, kind: PropKind.boolean);
    italic = define('italic', false, kind: PropKind.boolean);
    weight = define('weight', 400, kind: PropKind.integer);
    underline = define('underline', false, kind: PropKind.boolean);
    strikeout = define('strikeout', false, kind: PropKind.boolean);
    overline = define('overline', false, kind: PropKind.boolean);
    letterSpacing = define('letterSpacing', 0.0, kind: PropKind.real);
    wordSpacing = define('wordSpacing', 0.0, kind: PropKind.real);
    capitalization = define('capitalization', 0, kind: PropKind.integer);
    define('hintingPreference', 0, kind: PropKind.integer);
    define('kerning', true, kind: PropKind.boolean);
    define('preferShaping', true, kind: PropKind.boolean);
    define('styleName', '', kind: PropKind.string);
    define('features', undefined);
    variableAxes = define('variableAxes', undefined);
    define('contextFontMerging', false, kind: PropKind.boolean);
    define('preferTypoLineMetrics', false, kind: PropKind.boolean);
  }

  late final Prop family, pixelSize, pointSize, bold, italic, weight;
  late final Prop underline, strikeout, overline, letterSpacing, wordSpacing;
  late final Prop capitalization, variableAxes;

  static ui.FontWeight _weightOf(int w) {
    // Qt 5 counted to 99; Qt 6 counts as CSS does.
    final css = w < 100
        ? switch (w) {
            < 13 => 100,
            < 25 => 200,
            < 38 => 300,
            < 57 => 400,
            < 63 => 500,
            < 75 => 600,
            < 81 => 700,
            < 87 => 800,
            _ => 900,
          }
        : w;
    return ui.FontWeight.values[((css / 100).round() - 1).clamp(0, 8)];
  }

  /// The style this font draws in, read tracked. Unset parts come from
  /// [settings].
  TextStyle style(QuickSettings settings, ui.Color color) {
    final familyName = family.text;
    final px = pixelSize.number;
    final pt = pointSize.number;
    final size = px > 0
        ? px
        : (pt > 0 ? pt * 4 / 3 : settings.fontPixelSize.number);
    final defaultFamily = settings.fontFamily.text;
    final decorations = [
      if (underline.flag) TextDecoration.underline,
      if (strikeout.flag) TextDecoration.lineThrough,
      if (overline.flag) TextDecoration.overline,
    ];
    final axes = variableAxes.value;
    return TextStyle(
      color: color,
      fontSize: size,
      fontFamily: familyName.isNotEmpty
          ? familyName
          : (defaultFamily.isEmpty ? null : defaultFamily),
      fontFamilyFallback: familyName.isNotEmpty && defaultFamily.isNotEmpty
          ? [defaultFamily]
          : null,
      fontWeight: bold.flag && weight.integer <= 400
          ? ui.FontWeight.bold
          : _weightOf(weight.integer),
      fontStyle: italic.flag ? ui.FontStyle.italic : ui.FontStyle.normal,
      letterSpacing: letterSpacing.number == 0 ? null : letterSpacing.number,
      wordSpacing: wordSpacing.number == 0 ? null : wordSpacing.number,
      decoration:
          decorations.isEmpty ? null : TextDecoration.combine(decorations),
      decorationColor: color,
      fontVariations: axes is Map
          ? [
              for (final e in axes.entries)
                ui.FontVariation(toStr(e.key), toDouble(e.value)),
            ]
          : null,
      height: null,
    );
  }
}

final _tagPattern = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>');
final _entityPattern = RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);');
const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': '\u00a0', //
};

String _decodeEntities(String s) => s.replaceAllMapped(_entityPattern, (m) {
      final e = m[1]!;
      if (e.startsWith('#')) {
        final code = e.startsWith('#x') || e.startsWith('#X')
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.substring(1));
        return code == null ? m[0]! : String.fromCharCode(code);
      }
      return _entities[e] ?? m[0]!;
    });

/// The small part of HTML Qt's `StyledText` draws: bold, italic, underline,
/// strike-through, colour, size and line breaks.
TextSpan styledTextSpan(String html, TextStyle base, ui.Color linkColor) {
  final stack = <TextStyle>[base];
  final children = <InlineSpan>[];
  var last = 0;
  void text(String s) {
    if (s.isEmpty) return;
    children.add(TextSpan(text: _decodeEntities(s), style: stack.last));
  }

  for (final m in _tagPattern.allMatches(html)) {
    text(html.substring(last, m.start));
    last = m.end;
    final closing = m[1] == '/';
    final tag = m[2]!.toLowerCase();
    final attributes = m[3] ?? '';
    if (tag == 'br') {
      children.add(TextSpan(text: '\n', style: stack.last));
      continue;
    }
    if (closing) {
      if (stack.length > 1) stack.removeLast();
      if (tag == 'p' || tag == 'div') {
        children.add(TextSpan(text: '\n', style: stack.last));
      }
      continue;
    }
    String? attribute(String name) => RegExp(
            '$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
            caseSensitive: false)
        .firstMatch(attributes)
        ?.groups([1, 2, 3])
        .whereType<String>()
        .firstOrNull;
    var style = stack.last;
    switch (tag) {
      case 'b' || 'strong':
        style = style.copyWith(fontWeight: ui.FontWeight.bold);
      case 'i' || 'em':
        style = style.copyWith(fontStyle: ui.FontStyle.italic);
      case 'u':
        style = style.copyWith(decoration: TextDecoration.underline);
      case 's' || 'strike' || 'del':
        style = style.copyWith(decoration: TextDecoration.lineThrough);
      case 'a':
        style = style.copyWith(
            color: linkColor, decoration: TextDecoration.underline);
      case 'font' || 'span':
        var color = attribute('color');
        final css = attribute('style');
        if (css != null) {
          color ??= RegExp(r'(?:^|;)\s*color\s*:\s*([^;]+)')
              .firstMatch(css)?[1]
              ?.trim();
          final size = RegExp(r'font-size\s*:\s*([\d.]+)px').firstMatch(css)?[1];
          if (size != null) {
            style = style.copyWith(fontSize: double.tryParse(size));
          }
          if (RegExp(r'font-weight\s*:\s*(bold|[6-9]00)').hasMatch(css)) {
            style = style.copyWith(fontWeight: ui.FontWeight.bold);
          }
        }
        final parsed = color == null ? null : QColor.from(color);
        if (parsed != null) style = style.copyWith(color: toUiColor(parsed));
        final pixel = attribute('pixelsize');
        if (pixel != null) {
          style = style.copyWith(fontSize: double.tryParse(pixel));
        }
      case 'h1' || 'h2' || 'h3':
        style = style.copyWith(fontWeight: ui.FontWeight.bold);
    }
    stack.add(style);
  }
  text(html.substring(last));
  return TextSpan(children: children, style: base);
}

class QuickText extends QuickItem {
  QuickText(super.engine) {
    text = define('text', '', kind: PropKind.string);
    color = define('color', QColor.black, kind: PropKind.color);
    font = QuickFont(engine);
    define('font', font, kind: PropKind.object, readOnly: true);
    horizontalAlignment = define('horizontalAlignment', 1,
        kind: PropKind.integer, onChanged: update);
    verticalAlignment = define('verticalAlignment', 0x20,
        kind: PropKind.integer, onChanged: update);
    wrapMode = define('wrapMode', 0, kind: PropKind.integer);
    elide = define('elide', 3, kind: PropKind.integer);
    maximumLineCount = define('maximumLineCount', 0x7fffffff, kind: PropKind.integer);
    lineHeight = define('lineHeight', 1.0, kind: PropKind.real);
    lineHeightMode = define('lineHeightMode', 0, kind: PropKind.integer);
    textFormat = define('textFormat', 2, kind: PropKind.integer);
    define('style', 0, kind: PropKind.integer);
    define('styleColor', QColor.black, kind: PropKind.color);
    linkColor = define('linkColor', const QColor(0, 0, 1), kind: PropKind.color);
    define('renderType', 0, kind: PropKind.integer);
    define('renderTypeQuality', 0, kind: PropKind.integer);
    define('fontSizeMode', 0, kind: PropKind.integer);
    define('minimumPixelSize', 12, kind: PropKind.integer);
    define('minimumPointSize', 12, kind: PropKind.integer);
    define('baseUrl', '', kind: PropKind.string);
    define('textMargin', 0.0, kind: PropKind.real);
    for (final name in const [
      'padding', 'leftPadding', 'rightPadding', 'topPadding', 'bottomPadding', //
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    contentWidth = define('contentWidth', 0.0, kind: PropKind.real, readOnly: true);
    contentHeight =
        define('contentHeight', 0.0, kind: PropKind.real, readOnly: true);
    props['paintedWidth'] = contentWidth;
    props['paintedHeight'] = contentHeight;
    lineCount = define('lineCount', 1, kind: PropKind.integer, readOnly: true);
    truncated = define('truncated', false, kind: PropKind.boolean, readOnly: true);
    define('effectiveHorizontalAlignment', 1, kind: PropKind.integer);
    signal('linkActivated', const ['link']);
    signal('linkHovered', const ['link']);
    _layout = Reaction(engine, _performLayout)..start();
  }

  late final Prop text, color, horizontalAlignment, verticalAlignment;
  late final Prop wrapMode, elide, maximumLineCount, lineHeight, lineHeightMode;
  late final Prop textFormat, linkColor, contentWidth, contentHeight;
  late final Prop lineCount, truncated;
  late final QuickFont font;
  late final Reaction _layout;
  TextPainter? _painter;

  double _padding(String name) {
    final p = props[name]!;
    return p.isSet ? p.number : props['padding']!.number;
  }

  static bool _looksRich(String s) =>
      s.contains('<') && RegExp(r'<[a-zA-Z/][^>]*>').hasMatch(s);

  void _performLayout() {
    if (isDestroyed) return;
    final settings = QuickSettings.of(engine);
    final own = color.value as QColor;
    final textColor = color.isSet ? own : settings.textColor.value as QColor;
    var style = font.style(settings, toUiColor(textColor));
    final lh = lineHeight.number;
    if (lh != 1.0 && lh > 0) {
      final size = style.fontSize ?? 13;
      style = style.copyWith(
          height: lineHeightMode.integer == 1 ? lh / size : lh * 1.17);
    }
    var content = text.text;
    switch (font.capitalization.integer) {
      case 1:
        content = content.toUpperCase();
      case 2:
        content = content.toLowerCase();
      case 4:
        content = content.replaceAllMapped(
            RegExp(r'\b\w'), (m) => m[0]!.toUpperCase());
    }
    final format = textFormat.integer;
    final rich = format == 1 ||
        format == 4 ||
        format == 3 ||
        (format == 2 && _looksRich(content));
    final span = rich
        ? styledTextSpan(content, style, toUiColor(linkColor.value as QColor))
        : TextSpan(text: content, style: style);
    final align = switch (horizontalAlignment.integer & 0x0f) {
      2 => TextAlign.right,
      4 => TextAlign.center,
      8 => TextAlign.justify,
      _ => TextAlign.left,
    };
    final wrap = wrapMode.integer != 0;
    final elided = elide.integer != 3;
    final maxLines = maximumLineCount.integer;
    final lp = _padding('leftPadding'), rp = _padding('rightPadding');
    final tp = _padding('topPadding'), bp = _padding('bottomPadding');

    final painter = TextPainter(
      text: span,
      textAlign: align,
      textDirection: ui.TextDirection.ltr,
      maxLines: maxLines >= 0x7fffffff
          ? (elided && !wrap ? 1 : null)
          : math.max(1, maxLines),
      ellipsis: elided ? '\u2026' : null,
    );
    painter.layout();
    final natural = painter.width;
    final available = width.number - lp - rp;
    if ((width.isSet || widthControlled) &&
        (wrap || elided) &&
        available < natural) {
      painter.layout(maxWidth: math.max(0.0, available));
    }
    _painter?.dispose();
    _painter = painter;
    contentWidth.store(painter.width);
    contentHeight.store(painter.height);
    lineCount.store(painter.computeLineMetrics().length);
    truncated.store(painter.didExceedMaxLines);
    implicitWidth.store((natural + lp + rp).ceilToDouble());
    implicitHeight.store((painter.height + tp + bp).ceilToDouble());
    props['baselineOffset']!.store(
        tp + painter.computeDistanceToActualBaseline(ui.TextBaseline.alphabetic));
    update();
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final painter = _painter;
    if (painter == null) return;
    final w = width.peekNumber, h = height.peekNumber;
    final lp = _padding('leftPadding'), rp = _padding('rightPadding');
    final tp = _padding('topPadding'), bp = _padding('bottomPadding');
    final innerW = w - lp - rp, innerH = h - tp - bp;
    final dx = switch (horizontalAlignment.peekNumber.toInt() & 0x0f) {
      2 => innerW - painter.width,
      4 => (innerW - painter.width) / 2,
      _ => 0.0,
    };
    final dy = switch (verticalAlignment.peekNumber.toInt() & 0xe0) {
      0x40 => innerH - painter.height,
      0x80 => (innerH - painter.height) / 2,
      _ => 0.0,
    };
    final offset = ui.Offset(lp + dx, tp + dy);
    if (alpha < 1) {
      canvas.saveLayer(
          (offset & painter.size).inflate(2),
          ui.Paint()..color = ui.Color.fromARGB((alpha * 255).round(), 255, 255, 255));
      painter.paint(canvas, offset);
      canvas.restore();
    } else {
      painter.paint(canvas, offset);
    }
  }

  @override
  void onDestroy() {
    _layout.dispose();
    _painter?.dispose();
    _painter = null;
    font.destroy();
    super.onDestroy();
  }
}

// ---------------------------------------------------------------------------
// Image
// ---------------------------------------------------------------------------

/// A decoded picture: a raster image, or an SVG's recording and its size.
class LoadedImage {
  LoadedImage.raster(ui.Image this.image)
      : picture = null,
        size = ui.Size(image.width.toDouble(), image.height.toDouble());
  LoadedImage.vector(ui.Picture this.picture, this.size) : image = null;

  final ui.Image? image;
  final ui.Picture? picture;
  final ui.Size size;
}

/// The engine's pictures, each read and decoded once.
class ImageStore {
  ImageStore._(this.engine);

  static final Expando<ImageStore> _of = Expando();
  static ImageStore of(QmlEngine engine) => _of[engine] ??= ImageStore._(engine);

  final QmlEngine engine;
  final Map<String, Future<LoadedImage?>> _cache = {};

  /// Reads a url's bytes; a test's own, since a test has no disk to read.
  Future<Uint8List?> Function(String url)? reader;

  Future<LoadedImage?> load(String url, {bool cache = true}) {
    if (!cache) return _load(url);
    return _cache[url] ??= _load(url);
  }

  void evict(String url) => _cache.remove(url);

  /// Hands the store a picture the host made itself, under a url of the
  /// host's choosing: an icon that came as pixels rather than as a file.
  void put(String url, Future<LoadedImage?> image) => _cache[url] = image;

  bool has(String url) => _cache.containsKey(url);

  /// The bytes behind a url: a file's, or what an http request answers.
  Future<Uint8List?> readBytes(String url) async {
    final custom = reader;
    if (custom != null) return custom(url);
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();
        if (response.statusCode != 200) return null;
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
        }
        return builder.takeBytes();
      } finally {
        client.close();
      }
    }
    if (url.startsWith('/')) return File(url).readAsBytes();
    return null;
  }

  Future<LoadedImage?> _load(String url) async {
    try {
      var path = url;
      if (url.startsWith('image://icon/')) {
        final name = Uri.decodeComponent(url.substring(13).split('?').first);
        final resolved = name.startsWith('/')
            ? name
            : QuickSettings.of(engine).iconResolver?.call(name);
        if (resolved == null) return null;
        path = resolved;
      }
      final bytes = await readBytes(path);
      if (bytes == null) return null;
      final head = String.fromCharCodes(bytes.take(256));
      if (path.toLowerCase().split('?').first.endsWith('.svg') ||
          head.contains('<svg') ||
          head.trimLeft().startsWith('<?xml')) {
        final info = await vg.loadPicture(SvgBytesLoader(bytes), null);
        return LoadedImage.vector(info.picture, info.size);
      }
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return LoadedImage.raster(frame.image);
    } catch (_) {
      return null;
    }
  }
}

class SourceSizeGroup extends QmlObject {
  SourceSizeGroup(super.engine, void Function() changed) {
    width = define('width', 0.0, kind: PropKind.real, onChanged: changed);
    height = define('height', 0.0, kind: PropKind.real, onChanged: changed);
  }
  late final Prop width, height;
}

class QuickImage extends QuickItem {
  QuickImage(super.engine) {
    source = define('source', '', kind: PropKind.url, onChanged: _reload);
    fillMode =
        define('fillMode', 0, kind: PropKind.integer, onChanged: update);
    status = define('status', 0, kind: PropKind.integer, readOnly: true);
    progress = define('progress', 0.0, kind: PropKind.real, readOnly: true);
    define('asynchronous', false, kind: PropKind.boolean);
    cache = define('cache', true, kind: PropKind.boolean);
    define('smooth', true, kind: PropKind.boolean);
    define('mipmap', false, kind: PropKind.boolean);
    mirror = define('mirror', false, kind: PropKind.boolean, onChanged: update);
    define('mirrorVertically', false, kind: PropKind.boolean);
    define('autoTransform', false, kind: PropKind.boolean);
    define('horizontalAlignment', 4, kind: PropKind.integer, onChanged: update);
    define('verticalAlignment', 0x80, kind: PropKind.integer, onChanged: update);
    define('retainWhileLoading', false, kind: PropKind.boolean);
    paintedWidth = define('paintedWidth', 0.0, kind: PropKind.real, readOnly: true);
    paintedHeight =
        define('paintedHeight', 0.0, kind: PropKind.real, readOnly: true);
    sourceSize = SourceSizeGroup(engine, _sizeChanged);
    define('sourceSize', sourceSize, kind: PropKind.object, readOnly: true);
    _loaded = Prop(this, 'loaded', 0);
    _painted = Reaction(engine, () {
      _loaded.value;
      fillMode.value;
      final dst = _destination(width.number, height.number);
      paintedWidth.store(dst == null ? 0.0 : math.min(dst.width, width.number));
      paintedHeight
          .store(dst == null ? 0.0 : math.min(dst.height, height.number));
    })
      ..start();
  }

  /// Bumped when the picture changes: what the painted size is read from.
  late final Prop _loaded;
  late final Reaction _painted;

  late final Prop source, fillMode, status, progress, cache, mirror;
  late final Prop paintedWidth, paintedHeight;
  late final SourceSizeGroup sourceSize;
  LoadedImage? _image;
  int _generation = 0;

  static const int kNull = 0, kReady = 1, kLoading = 2, kError = 3;

  @override
  void componentComplete() {
    super.componentComplete();
    _reload();
  }

  void _reload() {
    if (!isComplete || isDestroyed) return;
    final url = source.peek as String;
    final generation = ++_generation;
    if (url.isEmpty) {
      _image = null;
      status.store(kNull);
      _sizeChanged();
      update();
      return;
    }
    status.store(kLoading);
    ImageStore.of(engine).load(url, cache: cache.peekFlag).then((loaded) {
      if (generation != _generation || isDestroyed || engine.isDisposed) return;
      engine.batch(() {
        _image = loaded;
        if (loaded == null) {
          engine.warnOnce('Cannot open image: $url');
          status.store(kError);
        } else {
          progress.store(1.0);
          status.store(kReady);
        }
        _sizeChanged();
        update();
      });
    });
  }

  /// The size the image asks for: what `sourceSize` names, else its own.
  void _sizeChanged() {
    final natural = _image?.size ?? ui.Size.zero;
    final sw = sourceSize.width.peekNumber, sh = sourceSize.height.peekNumber;
    var w = natural.width, h = natural.height;
    if (sw > 0 && sh > 0) {
      w = sw;
      h = sh;
    } else if (sw > 0 && natural.width > 0) {
      w = sw;
      h = natural.height * sw / natural.width;
    } else if (sh > 0 && natural.height > 0) {
      h = sh;
      w = natural.width * sh / natural.height;
    }
    setImplicitSize(w, h);
    _loaded.store((_loaded.peek as int) + 1);
  }

  void setImplicitSize(double w, double h) {
    implicitWidth.store(w);
    implicitHeight.store(h);
  }

  /// Where the picture lands in an item of this size, or null with none.
  ui.Rect? _destination(double w, double h) {
    final src = _image?.size;
    if (src == null || w <= 0 || h <= 0 || src.width <= 0 || src.height <= 0) {
      return null;
    }
    switch (fillMode.peekNumber.toInt()) {
      case 1: // PreserveAspectFit
        final k = math.min(w / src.width, h / src.height);
        final dw = src.width * k, dh = src.height * k;
        return ui.Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh);
      case 2: // PreserveAspectCrop
        final k = math.max(w / src.width, h / src.height);
        final dw = src.width * k, dh = src.height * k;
        return ui.Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh);
      case 6: // Pad
        return ui.Rect.fromLTWH(
            (w - src.width) / 2, (h - src.height) / 2, src.width, src.height);
      default:
        return ui.Rect.fromLTWH(0, 0, w, h);
    }
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final loaded = _image;
    final w = width.peekNumber, h = height.peekNumber;
    final dst = _destination(w, h);
    if (loaded == null || dst == null) return;
    final src = loaded.size;
    final mode = fillMode.peekNumber.toInt();
    canvas.save();
    if (mode == 2 || mode == 6) canvas.clipRect(ui.Rect.fromLTWH(0, 0, w, h));
    if (mirror.peekFlag) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.medium
      ..color = ui.Color.fromARGB((alpha * 255).round(), 255, 255, 255);
    final image = loaded.image;
    if (image != null) {
      canvas.drawImageRect(image, ui.Offset.zero & src, dst, paint);
    } else {
      if (alpha < 1) canvas.saveLayer(dst, paint);
      canvas.translate(dst.left, dst.top);
      canvas.scale(dst.width / src.width, dst.height / src.height);
      canvas.drawPicture(loaded.picture!);
      if (alpha < 1) canvas.restore();
    }
    canvas.restore();
  }

  @override
  void onDestroy() {
    _generation++;
    _image = null;
    _painted.dispose();
    sourceSize.destroy();
    super.onDestroy();
  }
}
