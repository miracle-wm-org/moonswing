// What the standalone host takes from the shell's own files: the active theme,
// for a client's palette, font and type size, and the calendar's first day of
// the week, for the date pickers.
//
// Read, never written: `~/.config/moonswing/config.toml` names the theme
// (`theme = "dracula"`) and has a `[calendar]` table, and the theme is a flat
// table in `~/.config/moonswing/themes/<name>.toml`, which the shell writes
// out for its shipped themes as well as the user's own. With no shell ever
// run — no file, or a theme that will not parse — it falls back to the
// shell's default palette, one key at a time, the way the shell's own reader
// does: a wrong value costs that key, never the theme.
//
// Watched: a theme switched in the shell restyles an open client.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// The type size the shell's scale is written against: a theme's
/// `font_size` over this is the text scale.
const double kBaseFontSize = 13;

/// What the app reads from the shell's settings.
@immutable
class MoonswingSettings {
  const MoonswingSettings({
    required this.style,
    this.fontSize = kBaseFontSize,
    this.weekStart = DateTime.sunday,
  });

  /// The shell's defaults, for a machine where it has never run.
  static final MoonswingSettings defaults = MoonswingSettings(
    style: styleFromTheme(const {}),
  );

  final MoonswingStyle style;

  /// The theme's `font_size`, which the app scales its text by.
  final double fontSize;

  /// [DateTime.monday] or [DateTime.sunday].
  final int weekStart;

  @override
  bool operator ==(Object other) =>
      other is MoonswingSettings &&
      other.style == style &&
      other.fontSize == fontSize &&
      other.weekStart == weekStart;

  @override
  int get hashCode => Object.hash(style, fontSize, weekStart);
}

/// The shell's default theme, which a missing or unreadable key falls back to.
const Color _kAccent = Color(0xFF853953);
const Color _kPopupBackground = Color(0xFF2C2C2C);
const Color _kPopupForeground = Color(0xFFF3F4F4);
const Color _kControlSurface = Color(0xFF39393D);
const Color _kDivider = Color(0x33F3F4F4);
const Color _kSurfaceHover = Color(0xFF853953);
const Color _kPopupShadow = Color(0x66000000);
const Color _kScrim = Color(0x882C2C2C);
const String _kFont = 'Ubuntu Sans';

/// The shell's configuration directory.
String moonswingConfigDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final xdg = env['XDG_CONFIG_HOME'];
  final base = xdg != null && xdg.isNotEmpty
      ? xdg
      : '${env['HOME'] ?? '.'}/.config';
  return '$base/moonswing';
}

/// Reads the settings from [directory] (the shell's configuration directory).
/// Never throws: what cannot be read is the default.
MoonswingSettings readMoonswingSettings(String directory) {
  final config = _readToml('$directory/config.toml');
  final themeName = switch (config['theme']) {
    final String name when _isThemeName(name) => name,
    _ => 'glassy',
  };
  final calendar = config['calendar'];
  final weekStart =
      calendar is Map && '${calendar['week_start']}'.toLowerCase() == 'monday'
      ? DateTime.monday
      : DateTime.sunday;
  final theme = _readToml('$directory/themes/$themeName.toml');
  return MoonswingSettings(
    style: styleFromTheme(theme),
    fontSize: switch (theme['font_size']) {
      final num size when size.isFinite && size >= 8 && size <= 32 =>
        size.toDouble(),
      _ => kBaseFontSize,
    },
    weekStart: weekStart,
  );
}

/// A theme file's table as a client's palette.
MoonswingStyle styleFromTheme(Map<String, Object?> theme) {
  Color color(String key, Color fallback) =>
      parseThemeColor(theme[key]) ?? fallback;
  final accent = color('accent', _kAccent);
  final background = color('popup_background', _kPopupBackground);
  final font = theme['font'];
  return MoonswingStyle(
    accent: accent,
    accentText: readableOn(accent, background),
    popupBackground: background,
    popupForeground: color('popup_foreground', _kPopupForeground),
    controlSurface: color('control_surface', _kControlSurface),
    divider: color('divider', _kDivider),
    surfaceHover: color('surface_hover', _kSurfaceHover),
    popupShadowColor: color('popup_shadow_color', _kPopupShadow),
    scrim: color('scrim', _kScrim),
    fontFamily: font is String && font.trim().isNotEmpty ? font : _kFont,
  );
}

/// `#RRGGBB` or `#AARRGGBB`, as a theme file spells a colour, or null.
Color? parseThemeColor(Object? value) {
  if (value is! String) return null;
  final s = value.startsWith('#') ? value.substring(1) : value;
  if (s.length != 6 && s.length != 8) return null;
  final parsed = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
  return parsed == null ? null : Color(parsed);
}

/// [color] as text on [surface]: itself when it already reads there (a
/// contrast of 4.5), otherwise the least move along its own lightness ramp
/// that does — the rule the shell's theme applies to its accent.
Color readableOn(Color color, Color surface) {
  final backdrop = surface.computeLuminance();
  double contrast(Color c) {
    final l = c.computeLuminance();
    final hi = math.max(l, backdrop), lo = math.min(l, backdrop);
    return (hi + 0.05) / (lo + 0.05);
  }

  if (contrast(color) >= 4.5) return color;
  final ramp = HSLColor.fromColor(color);
  // Towards whichever end the surface is furthest from.
  final up = backdrop < 0.5;
  var best = color;
  for (var step = 1; step <= 50; step++) {
    final lightness = (ramp.lightness + (up ? step : -step) * 0.02).clamp(
      0.0,
      1.0,
    );
    best = ramp.withLightness(lightness).toColor();
    if (contrast(best) >= 4.5) return best;
  }
  return best;
}

/// The shell's `config.toml` in [directory] as a table — empty when there is
/// none or it will not parse. For a client with a section of its own to read
/// (Moonlab's `[code]`); never written.
Map<String, Object?> readMoonswingConfig(String directory) =>
    _readToml('$directory/config.toml');

bool _isThemeName(String name) =>
    RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(name) && !name.startsWith('.');

Map<String, Object?> _readToml(String path) {
  try {
    final file = File(path);
    if (!file.existsSync()) return const {};
    return TomlDocument.parse(file.readAsStringSync()).toMap();
  } catch (e) {
    debugPrint('moonswing_host: could not read $path: $e');
    return const {};
  }
}

/// [readMoonswingSettings], kept current: the configuration directory and its
/// `themes/` are watched (inotify — nothing wakes while nothing changes), and
/// a change that moves what the app draws notifies.
class MoonswingSettingsStore extends ValueNotifier<MoonswingSettings> {
  MoonswingSettingsStore(this.directory)
    : super(readMoonswingSettings(directory));

  final String directory;
  final List<StreamSubscription<FileSystemEvent>> _watches = [];
  Timer? _settle;

  /// Starts watching. A directory that is not there is simply not watched:
  /// the app keeps the defaults it started with.
  void watch() {
    for (final path in [directory, '$directory/themes']) {
      final dir = Directory(path);
      if (!dir.existsSync()) continue;
      try {
        _watches.add(
          dir.watch().listen((event) {
            if (!event.path.endsWith('.toml')) return;
            // The shell writes atomically, a temporary file and a rename: one
            // read for the burst.
            _settle?.cancel();
            _settle = Timer(const Duration(milliseconds: 200), () {
              value = readMoonswingSettings(directory);
            });
          }),
        );
      } catch (e) {
        debugPrint('moonswing_host: could not watch $path: $e');
      }
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    for (final w in _watches) {
      unawaited(w.cancel());
    }
    super.dispose();
  }
}
