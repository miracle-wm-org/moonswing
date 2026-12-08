// The type of a file, told by its name: shared-mime-info's glob table
// (`/usr/share/mime/globs2`), read once. Flutter-free.
//
// By name and never by content: this answers for every row of a folder and
// for every file a chooser's filter is asked about, and opening each one to
// sniff it is a folder of ten thousand files read from disk to draw a list.
// What a type-by-name gets wrong — a text file with no extension — is the
// generic file it was already going to be drawn as.

import 'dart:io';

import 'package:moonfile/files/paths.dart';

/// One glob of the table and the type it names.
class _Glob {
  const _Glob(this.pattern, this.type, this.weight);

  final RegExp pattern;
  final String type;
  final int weight;
}

/// File name → MIME type.
class MimeDatabase {
  MimeDatabase._(this._byExtension, this._byName, this._globs);

  /// Parses a `globs2` file's [lines]: `weight:type:glob[:flags]`.
  factory MimeDatabase.parse(Iterable<String> lines) {
    final byExtension = <String, (String, int)>{};
    final byName = <String, (String, int)>{};
    final globs = <_Glob>[];
    void keep(Map<String, (String, int)> into, String key, String type, int w) {
      final had = into[key];
      if (had == null || w > had.$2) into[key] = (type, w);
    }

    for (final line in lines) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(':');
      if (parts.length < 3) continue;
      final weight = int.tryParse(parts[0]);
      if (weight == null) continue;
      final type = parts[1];
      final glob = parts[2];
      if (glob.isEmpty || type.isEmpty) continue;
      // Nearly every glob is `*.ext`; those are a map lookup. The few that
      // are not (`Makefile`, `*.tar.gz` is still a suffix, `README*`) are
      // kept as patterns.
      final suffix = glob.startsWith('*.') ? glob.substring(1) : null;
      if (suffix != null && !_hasWildcard(suffix)) {
        keep(byExtension, suffix.toLowerCase(), type, weight);
      } else if (!_hasWildcard(glob)) {
        keep(byName, glob.toLowerCase(), type, weight);
      } else {
        globs.add(_Glob(globToRegExp(glob), type, weight));
      }
    }
    return MimeDatabase._(byExtension, byName, globs);
  }

  /// The database of this machine, from the XDG data directories; an empty
  /// one where shared-mime-info is not installed, which types nothing and
  /// breaks nothing.
  factory MimeDatabase.system([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final lines = <String>[];
    for (final dir in xdgDataDirectories(env)) {
      try {
        lines.addAll(File('$dir/mime/globs2').readAsLinesSync());
      } on FileSystemException {
        // Not every data directory has a MIME database.
      } on FormatException {
        // Nor one that is UTF-8.
      }
    }
    return MimeDatabase.parse(lines);
  }

  static MimeDatabase? _instance;

  /// The process's one database, read the first time a type is asked for.
  static MimeDatabase get instance => _instance ??= MimeDatabase.system();

  final Map<String, (String, int)> _byExtension;
  final Map<String, (String, int)> _byName;
  final List<_Glob> _globs;

  bool get isEmpty => _byExtension.isEmpty && _byName.isEmpty && _globs.isEmpty;

  /// The type of a file called [name] (a path is fine), or null when no glob
  /// knows it.
  String? typeOf(String name) {
    final base = basenameOf(name).toLowerCase();
    (String, int)? best = _byName[base];
    // The longest suffix wins, so `.tar.gz` is tried before `.gz`.
    for (
      var dot = base.indexOf('.');
      dot >= 0;
      dot = base.indexOf('.', dot + 1)
    ) {
      final hit = _byExtension[base.substring(dot)];
      if (hit != null) {
        if (best == null || hit.$2 >= best.$2) best = hit;
        break;
      }
    }
    for (final glob in _globs) {
      if (best != null && glob.weight <= best.$2) continue;
      if (glob.pattern.hasMatch(base)) best = (glob.type, glob.weight);
    }
    return best?.$1;
  }
}

bool _hasWildcard(String glob) =>
    glob.contains('*') || glob.contains('?') || glob.contains('[');

/// A shell glob as a pattern over a whole, lower-cased file name: `*` and
/// `?` as the shell means them, a `[set]` kept, everything else literal.
RegExp globToRegExp(String glob) {
  final out = StringBuffer('^');
  for (var i = 0; i < glob.length; i++) {
    final c = glob[i];
    switch (c) {
      case '*':
        out.write('.*');
      case '?':
        out.write('.');
      case '[':
        final close = glob.indexOf(']', i + 1);
        if (close < 0) {
          out.write(r'\[');
        } else {
          var set = glob.substring(i + 1, close);
          if (set.startsWith('!')) set = '^${set.substring(1)}';
          out.write('[${set.replaceAll(r'\', r'\\')}]');
          i = close;
        }
      default:
        out.write(RegExp.escape(c));
    }
  }
  out.write(r'$');
  return RegExp(out.toString(), caseSensitive: false);
}

/// Whether [type] is what [pattern] asks for: the type itself, or a whole
/// family (`image/*`).
bool mimeMatches(String type, String pattern) {
  final p = pattern.toLowerCase();
  final t = type.toLowerCase();
  if (p == '*/*' || p == '*') return true;
  if (p.endsWith('/*')) return t.startsWith(p.substring(0, p.length - 1));
  return t == p;
}

/// `$XDG_DATA_HOME`, then each of `$XDG_DATA_DIRS`, most important first.
List<String> xdgDataDirectories([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final home = homeDirectory(env);
  final dataHome = env['XDG_DATA_HOME'];
  final dataDirs = env['XDG_DATA_DIRS'];
  return [
    dataHome == null || dataHome.isEmpty ? '$home/.local/share' : dataHome,
    ...(dataDirs == null || dataDirs.isEmpty
            ? '/usr/local/share:/usr/share'
            : dataDirs)
        .split(':')
        .where((d) => d.isNotEmpty),
  ];
}
