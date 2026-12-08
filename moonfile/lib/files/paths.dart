// Path arithmetic for the file manager: plain strings, POSIX only, and
// Flutter-free — the worker isolate that copies files imports this.

import 'dart:io';

/// The user's home directory, `/` where the environment names none.
String homeDirectory([Map<String, String>? environment]) {
  final home = (environment ?? Platform.environment)['HOME'];
  return home == null || home.isEmpty ? '/' : normalizePath(home);
}

/// [path] without trailing slashes or doubled ones. `/` stays `/`.
String normalizePath(String path) {
  if (path.isEmpty) return path;
  final absolute = path.startsWith('/');
  final parts = [
    for (final part in path.split('/'))
      if (part.isNotEmpty && part != '.') part,
  ];
  final joined = parts.join('/');
  if (absolute) return '/$joined';
  return joined.isEmpty ? '.' : joined;
}

/// The last path segment of [path], tolerant of a trailing slash. `/` → `/`.
String basenameOf(String path) {
  var p = path;
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final i = p.lastIndexOf('/');
  if (i < 0) return p;
  final name = p.substring(i + 1);
  return name.isEmpty ? '/' : name;
}

/// The directory [path] is in. `/` is its own parent.
String parentOf(String path) {
  var p = path;
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final i = p.lastIndexOf('/');
  if (i <= 0) return '/';
  return p.substring(0, i);
}

/// [name] inside [directory].
String joinPath(String directory, String name) =>
    directory.endsWith('/') ? '$directory$name' : '$directory/$name';

/// Whether [path] is [ancestor] or somewhere beneath it.
bool isWithin(String path, String ancestor) {
  if (ancestor == '/') return path.startsWith('/');
  return path == ancestor || path.startsWith('$ancestor/');
}

/// Where a name's extension starts: the index of its last dot, or the name's
/// length when it has none. A leading dot is a hidden file's, not an
/// extension's, and `archive.tar.gz` keeps `.tar.gz` together — renaming it
/// should select `archive`, and a copy should be `archive (copy).tar.gz`.
int extensionStart(String name) {
  final lower = name.toLowerCase();
  for (final compound in const ['.tar.gz', '.tar.xz', '.tar.bz2', '.tar.zst']) {
    if (lower.endsWith(compound) && lower.length > compound.length) {
      return name.length - compound.length;
    }
  }
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name.length : dot;
}

/// The lower-cased extension of [path], with its dot — `.png` — or empty.
String extensionOf(String path) {
  final name = basenameOf(path);
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot).toLowerCase();
}

/// [path] with the home directory folded to `~`, as it is shown.
String tildePath(String path, {String? home}) {
  final h = home ?? homeDirectory();
  if (h == '/' || !isWithin(path, h)) return path;
  final rest = path.substring(h.length);
  return rest.isEmpty ? '~' : '~$rest';
}

/// What the user typed into the path bar, as an absolute path: `~` unfolded,
/// a `file://` address read, a relative path taken from [relativeTo].
String expandTypedPath(
  String typed, {
  required String relativeTo,
  String? home,
}) {
  var text = typed.trim();
  if (text.isEmpty) return relativeTo;
  if (text.startsWith('file://')) {
    try {
      text = Uri.parse(text).toFilePath();
    } catch (_) {
      // Left as typed: it will not be found, and the bar says so.
    }
  }
  final h = home ?? homeDirectory();
  if (text == '~') return h;
  if (text.startsWith('~/')) {
    return normalizePath(joinPath(h, text.substring(2)));
  }
  if (!text.startsWith('/')) text = joinPath(relativeTo, text);
  return collapseDots(normalizePath(text));
}

/// [path] with its `..` segments applied.
String collapseDots(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else {
      out.add(part);
    }
  }
  return '/${out.join('/')}';
}

/// A name the user may give a file: something, no slash, and not the two
/// names every directory already has. Null when it is fine; otherwise why
/// not, worded for the field it was typed into.
String? invalidNameReason(String name) {
  if (name.trim().isEmpty) return 'A name is needed.';
  if (name.contains('/')) return 'A name cannot contain “/”.';
  if (name == '.' || name == '..') return '“$name” is not a name.';
  if (name.codeUnits.contains(0)) {
    return 'A name cannot contain that character.';
  }
  if (name.length > 255) return 'That name is too long.';
  return null;
}
