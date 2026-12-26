// Where an icon name's file is, for a QML `Image` or `IconImage` showing
// `image://icon/<name>` — which is how Quickshell's `Quickshell.iconPath`
// spells one.
//
// A walk of the icon directories rather than GTK's own lookup: that answers
// with a pixbuf through a plugin channel, and the QML engine wants a path it
// can decode itself. So this is the freedesktop search in outline — the
// chosen theme, then hicolor, then pixmaps; scalable before the largest
// raster — without `index.theme`'s directory list, which costs it nothing
// for the application and status icons a bar draws.

import 'dart:io';

import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';
import 'package:moonswing_core/config_store.dart';

final Map<String, String?> _found = {};
final Map<String, List<String>> _directories = {};
String? _cachedFor;

/// The theme `icon_theme` names, or null where the config is not loaded —
/// a test — or names none.
String? _configuredTheme() {
  try {
    final name = ConfigStore.instance.get<String>(['icon_theme']);
    return name != null && isIconThemeId(name) ? name : null;
  } on StateError {
    return null;
  }
}

/// A theme's icon directories, best first: scalable, then by size, largest
/// first.
List<String> _themeDirectories(String theme) {
  return _directories[theme] ??= () {
    final out = <(int, String)>[];
    try {
      for (final size in Directory(theme).listSync()) {
        if (size is! Directory) continue;
        final name = size.uri.pathSegments.where((s) => s.isNotEmpty).last;
        final pixels =
            int.tryParse(RegExp(r'^(\d+)').firstMatch(name)?[1] ?? '');
        final rank = name.startsWith('scalable') || name == 'symbolic'
            ? 100000
            : (pixels ?? 0);
        try {
          for (final context in size.listSync()) {
            if (context is Directory) out.add((rank, context.path));
          }
        } on FileSystemException {
          continue;
        }
      }
    } on FileSystemException {
      // Not a theme this machine has.
    }
    out.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final e in out) e.$2];
  }();
}

/// The file [name] is drawn from, or null where no theme has one.
String? findIconFile(String name) {
  if (name.isEmpty) return null;
  if (name.startsWith('/')) return File(name).existsSync() ? name : null;
  final theme = _configuredTheme();
  if (theme != _cachedFor) {
    _found.clear();
    _cachedFor = theme;
  }
  if (_found.containsKey(name)) return _found[name];
  String? found;
  search:
  for (final base in iconThemeSearchPath()) {
    for (final themeName in [?theme, 'hicolor']) {
      for (final directory in _themeDirectories('$base/$themeName')) {
        for (final extension in const ['svg', 'png']) {
          final path = '$directory/$name.$extension';
          if (File(path).existsSync()) {
            found = path;
            break search;
          }
        }
      }
    }
    for (final extension in const ['svg', 'png', 'xpm']) {
      final path = '$base/$name.$extension';
      if (File(path).existsSync()) {
        found = path;
        break search;
      }
    }
  }
  if (found == null) {
    for (final extension in const ['svg', 'png']) {
      final path = '/usr/share/pixmaps/$name.$extension';
      if (File(path).existsSync()) {
        found = path;
        break;
      }
    }
  }
  return _found[name] = found;
}
