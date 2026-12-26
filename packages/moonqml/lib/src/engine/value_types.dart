/// QML's value types as scripts hold them: `color`, `point`, `size`, `rect`.
library;

import 'dart:math' as math;

import '../js/values.dart';

/// The SVG colour names QML accepts, as `name:rrggbb` pairs.
const _namedColors =
    'aliceblue:f0f8ff antiquewhite:faebd7 aqua:00ffff aquamarine:7fffd4 '
    'azure:f0ffff beige:f5f5dc bisque:ffe4c4 black:000000 '
    'blanchedalmond:ffebcd blue:0000ff blueviolet:8a2be2 brown:a52a2a '
    'burlywood:deb887 cadetblue:5f9ea0 chartreuse:7fff00 chocolate:d2691e '
    'coral:ff7f50 cornflowerblue:6495ed cornsilk:fff8dc crimson:dc143c '
    'cyan:00ffff darkblue:00008b darkcyan:008b8b darkgoldenrod:b8860b '
    'darkgray:a9a9a9 darkgreen:006400 darkgrey:a9a9a9 darkkhaki:bdb76b '
    'darkmagenta:8b008b darkolivegreen:556b2f darkorange:ff8c00 '
    'darkorchid:9932cc darkred:8b0000 darksalmon:e9967a darkseagreen:8fbc8f '
    'darkslateblue:483d8b darkslategray:2f4f4f darkslategrey:2f4f4f '
    'darkturquoise:00ced1 darkviolet:9400d3 deeppink:ff1493 '
    'deepskyblue:00bfff dimgray:696969 dimgrey:696969 dodgerblue:1e90ff '
    'firebrick:b22222 floralwhite:fffaf0 forestgreen:228b22 fuchsia:ff00ff '
    'gainsboro:dcdcdc ghostwhite:f8f8ff gold:ffd700 goldenrod:daa520 '
    'gray:808080 grey:808080 green:008000 greenyellow:adff2f '
    'honeydew:f0fff0 hotpink:ff69b4 indianred:cd5c5c indigo:4b0082 '
    'ivory:fffff0 khaki:f0e68c lavender:e6e6fa lavenderblush:fff0f5 '
    'lawngreen:7cfc00 lemonchiffon:fffacd lightblue:add8e6 lightcoral:f08080 '
    'lightcyan:e0ffff lightgoldenrodyellow:fafad2 lightgray:d3d3d3 '
    'lightgreen:90ee90 lightgrey:d3d3d3 lightpink:ffb6c1 lightsalmon:ffa07a '
    'lightseagreen:20b2aa lightskyblue:87cefa lightslategray:778899 '
    'lightslategrey:778899 lightsteelblue:b0c4de lightyellow:ffffe0 '
    'lime:00ff00 limegreen:32cd32 linen:faf0e6 magenta:ff00ff maroon:800000 '
    'mediumaquamarine:66cdaa mediumblue:0000cd mediumorchid:ba55d3 '
    'mediumpurple:9370db mediumseagreen:3cb371 mediumslateblue:7b68ee '
    'mediumspringgreen:00fa9a mediumturquoise:48d1cc mediumvioletred:c71585 '
    'midnightblue:191970 mintcream:f5fffa mistyrose:ffe4e1 moccasin:ffe4b5 '
    'navajowhite:ffdead navy:000080 oldlace:fdf5e6 olive:808000 '
    'olivedrab:6b8e23 orange:ffa500 orangered:ff4500 orchid:da70d6 '
    'palegoldenrod:eee8aa palegreen:98fb98 paleturquoise:afeeee '
    'palevioletred:db7093 papayawhip:ffefd5 peachpuff:ffdab9 peru:cd853f '
    'pink:ffc0cb plum:dda0dd powderblue:b0e0e6 purple:800080 red:ff0000 '
    'rosybrown:bc8f8f royalblue:4169e1 saddlebrown:8b4513 salmon:fa8072 '
    'sandybrown:f4a460 seagreen:2e8b57 seashell:fff5ee sienna:a0522d '
    'silver:c0c0c0 skyblue:87ceeb slateblue:6a5acd slategray:708090 '
    'slategrey:708090 snow:fffafa springgreen:00ff7f steelblue:4682b4 '
    'tan:d2b48c teal:008080 thistle:d8bfd8 tomato:ff6347 turquoise:40e0d0 '
    'violet:ee82ee wheat:f5deb3 white:ffffff whitesmoke:f5f5f5 '
    'yellow:ffff00 yellowgreen:9acd32';

final Map<String, int> _colorTable = {
  for (final pair in _namedColors.split(' '))
    pair.substring(0, pair.indexOf(':')):
        int.parse(pair.substring(pair.indexOf(':') + 1), radix: 16),
};

/// A colour: four channels from 0 to 1.
class QColor extends JsHost implements JsLooseEquals, JsStrictEquals {
  const QColor(this.r, this.g, this.b, [this.a = 1]);

  factory QColor.fromArgb(int argb) => QColor(
      ((argb >> 16) & 0xff) / 255,
      ((argb >> 8) & 0xff) / 255,
      (argb & 0xff) / 255,
      ((argb >> 24) & 0xff) / 255);

  static const QColor black = QColor(0, 0, 0);
  static const QColor white = QColor(1, 1, 1);
  static const QColor transparent = QColor(0, 0, 0, 0);

  final double r, g, b, a;

  /// A colour from anything a `color` property is given: a colour, a name,
  /// `#rgb`, `#rrggbb` or `#aarrggbb`. Null where it is none of them.
  static QColor? from(Object? value) {
    if (value is QColor) return value;
    if (value is! String) return null;
    final text = value.trim().toLowerCase();
    if (text == 'transparent') return transparent;
    if (text.startsWith('#')) {
      final hex = text.substring(1);
      final n = int.tryParse(hex, radix: 16);
      if (n == null) return null;
      switch (hex.length) {
        case 3:
          return QColor(((n >> 8) & 0xf) / 15, ((n >> 4) & 0xf) / 15,
              (n & 0xf) / 15);
        case 4:
          return QColor(((n >> 8) & 0xf) / 15, ((n >> 4) & 0xf) / 15,
              (n & 0xf) / 15, ((n >> 12) & 0xf) / 15);
        case 6:
          return QColor.fromArgb(0xff000000 | n);
        case 8:
          return QColor.fromArgb(n);
      }
      return null;
    }
    final named = _colorTable[text];
    return named == null ? null : QColor.fromArgb(0xff000000 | named);
  }

  int get argb =>
      ((a * 255).round().clamp(0, 255) << 24) |
      ((r * 255).round().clamp(0, 255) << 16) |
      ((g * 255).round().clamp(0, 255) << 8) |
      (b * 255).round().clamp(0, 255);

  QColor withAlpha(double alpha) => QColor(r, g, b, alpha);

  /// Hue (0–1, or -1 for a grey), saturation and value.
  (double, double, double) get hsv {
    final mx = math.max(r, math.max(g, b));
    final mn = math.min(r, math.min(g, b));
    final d = mx - mn;
    if (d == 0) return (-1, 0, mx);
    double h;
    if (mx == r) {
      h = ((g - b) / d) % 6;
    } else if (mx == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h /= 6;
    if (h < 0) h += 1;
    return (h, mx == 0 ? 0 : d / mx, mx);
  }

  /// Hue (0–1, or -1 for a grey), saturation and lightness.
  (double, double, double) get hsl {
    final mx = math.max(r, math.max(g, b));
    final mn = math.min(r, math.min(g, b));
    final l = (mx + mn) / 2;
    final d = mx - mn;
    if (d == 0) return (-1, 0, l);
    final s = d / (1 - (2 * l - 1).abs());
    return (hsv.$1, s, l);
  }

  static QColor fromHsv(double h, double s, double v, [double a = 1]) {
    if (h < 0) return QColor(v, v, v, a);
    final hh = (h % 1) * 6;
    final c = v * s;
    final x = c * (1 - ((hh % 2) - 1).abs());
    final m = v - c;
    final (r, g, b) = switch (hh.floor()) {
      0 => (c, x, 0.0),
      1 => (x, c, 0.0),
      2 => (0.0, c, x),
      3 => (0.0, x, c),
      4 => (x, 0.0, c),
      _ => (c, 0.0, x),
    };
    return QColor(r + m, g + m, b + m, a);
  }

  static QColor fromHsl(double h, double s, double l, [double a = 1]) {
    final v = l + s * math.min(l, 1 - l);
    final sv = v == 0 ? 0.0 : 2 * (1 - l / v);
    return fromHsv(h, sv, v, a);
  }

  QColor lighter(double factor) {
    final (h, s, v) = hsv;
    var nv = v * factor;
    var ns = s;
    if (nv > 1) {
      ns = (ns - (nv - 1)).clamp(0.0, 1.0);
      nv = 1;
    }
    return fromHsv(h, ns, nv, a);
  }

  QColor darker(double factor) {
    final (h, s, v) = hsv;
    return fromHsv(h, s, v / factor, a);
  }

  @override
  Object? getMember(String name) => switch (name) {
        'r' => r,
        'g' => g,
        'b' => b,
        'a' => a,
        'hsvHue' => hsv.$1,
        'hsvSaturation' => hsv.$2,
        'hsvValue' => hsv.$3,
        'hslHue' => hsl.$1,
        'hslSaturation' => hsl.$2,
        'hslLightness' => hsl.$3,
        'valid' => true,
        'toString' => NativeFunction('toString', (_, _) => toString()),
        _ => undefined,
      };

  @override
  Iterable<String> get memberNames => const ['r', 'g', 'b', 'a'];

  @override
  bool looseEquals(Object? other) {
    final c = from(other);
    return c != null && c.argb == argb;
  }

  @override
  bool strictEquals(Object? other) => other is QColor && other.argb == argb;

  @override
  bool operator ==(Object other) =>
      other is QColor &&
      other.r == r &&
      other.g == g &&
      other.b == b &&
      other.a == a;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() {
    final v = argb;
    final rgb = (v & 0xffffff).toRadixString(16).padLeft(6, '0');
    final alpha = (v >> 24) & 0xff;
    return alpha == 0xff
        ? '#$rgb'
        : '#${alpha.toRadixString(16).padLeft(2, '0')}$rgb';
  }
}

/// `point`, `size` and `rect`: a few named numbers, compared by value.
class QValue extends JsHost implements JsStrictEquals {
  QValue(this.kind, this.fields);

  factory QValue.point(num x, num y) => QValue('point', {'x': x, 'y': y});
  factory QValue.size(num width, num height) =>
      QValue('size', {'width': width, 'height': height});
  factory QValue.rect(num x, num y, num width, num height) => QValue(
      'rect', {'x': x, 'y': y, 'width': width, 'height': height});

  final String kind;
  final Map<String, Object?> fields;

  double number(String name) => toDouble(fields[name]);

  @override
  Object? getMember(String name) {
    if (fields.containsKey(name)) return fields[name];
    if (kind == 'rect') {
      switch (name) {
        case 'left':
          return fields['x'];
        case 'top':
          return fields['y'];
        case 'right':
          return toNum(fields['x']) + toNum(fields['width']);
        case 'bottom':
          return toNum(fields['y']) + toNum(fields['height']);
      }
    }
    if (name == 'toString') {
      return NativeFunction('toString', (_, _) => toString());
    }
    return undefined;
  }

  @override
  bool setMember(String name, Object? value) {
    if (!fields.containsKey(name)) return false;
    fields[name] = value;
    return true;
  }

  @override
  Iterable<String> get memberNames => fields.keys;

  @override
  bool strictEquals(Object? other) =>
      other is QValue &&
      other.kind == kind &&
      other.fields.keys.every((k) => other.fields[k] == fields[k]);

  @override
  String toString() =>
      'Q${kind[0].toUpperCase()}${kind.substring(1)}(${fields.values.map(toStr).join(', ')})';
}
