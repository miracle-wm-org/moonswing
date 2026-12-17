/// The freedesktop icon themes installed on this machine — what Settings ›
/// Theme offers for `icon_theme`.
///
/// Flutter-free and pure `dart:io`: the walk is a few dozen small files, but it
/// is still a disk walk, so `AppIconThemeStore` runs it on a background
/// isolate, and everything here is a top-level function over plain data for
/// that reason.
///
/// The search path is GTK's, in GTK's order, because GTK is what resolves the
/// icons: a theme this list offers and GTK cannot find would be a choice that
/// silently draws nothing.
library;

import 'dart:convert';
import 'dart:io';

/// One installed icon theme.
class InstalledIconTheme {
  const InstalledIconTheme({
    required this.id,
    required this.name,
    this.comment = '',
    this.previews = const <String>[],
  });

  /// The theme's directory name — what GTK, and so `icon_theme`, names it by.
  final String id;

  /// `Name=` from its `index.theme`, or [id] where there is none.
  final String name;

  /// `Comment=`, or empty.
  final String comment;

  /// A few of the icons this theme draws, as absolute paths, for the picker
  /// to show — see [kIconThemePreviewIcons]. The theme's own files where it
  /// has them and, as a lookup would, the themes it `Inherits` where it does
  /// not: a dark variant that is three dozen panel glyphs over its parent's
  /// applications is previewed as what picking it draws.
  final List<String> previews;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InstalledIconTheme &&
          other.id == id &&
          other.name == name &&
          other.comment == comment &&
          _listEquals(other.previews, previews);

  @override
  int get hashCode => Object.hash(id, name, comment, Object.hashAll(previews));

  @override
  String toString() => 'InstalledIconTheme($id, "$name")';
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// What a theme is previewed with: one icon per slot, each slot the names an
/// icon goes by, first found wins.
///
/// Freedesktop's generic names first, since nearly every full theme carries
/// them, then the application id a GNOME-era theme files the same picture
/// under. A folder, then applications — the two things `icon_theme` is seen
/// in.
const List<List<String>> kIconThemePreviewIcons = [
  ['folder'],
  ['web-browser', 'internet-web-browser', 'firefox'],
  ['utilities-terminal', 'org.gnome.Terminal', 'terminal'],
  ['system-file-manager', 'org.gnome.Nautilus', 'file-manager'],
  ['accessories-text-editor', 'org.gnome.TextEditor', 'text-editor'],
  ['accessories-calculator', 'org.gnome.Calculator', 'calc'],
];

/// The size a preview icon is looked for at. The picker draws them small, but
/// a theme's smallest sizes are often a different, simplified drawing.
const int _kPreviewSize = 48;

/// How many of a theme's directories are tried per context. A full theme has
/// one per size, a dozen or more; the nearest few to [_kPreviewSize] are
/// where a preview is, and the rest are stats that find the same picture.
const int _kPreviewDirectories = 4;

/// An `index.theme` larger than this is not one.
const int _kMaxIndexBytes = 4 * 1024 * 1024;

/// Whether [id] could be a theme's directory name at all — a single path
/// segment. What keeps a value read from `config.toml` from being joined onto
/// the search path as `../…`.
bool isIconThemeId(String id) =>
    id.isNotEmpty && id != '.' && id != '..' && !id.contains('/');

/// The directories icon themes are looked for in, in GTK's order: the user's
/// data directory, `~/.icons`, then each system data directory.
///
/// A missing or empty `XDG_DATA_HOME` / `XDG_DATA_DIRS` falls back as the
/// base-directory specification says. Duplicates are dropped, first kept.
List<String> iconThemeSearchPath([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final home = env['HOME'] ?? '';
  String? nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;

  final dataHome =
      nonEmpty(env['XDG_DATA_HOME']) ??
      (home.isEmpty ? null : '$home/.local/share');
  final dataDirs =
      (nonEmpty(env['XDG_DATA_DIRS']) ?? '/usr/local/share:/usr/share')
          .split(':')
          .where((dir) => dir.isNotEmpty);

  final path = <String>[];
  void add(String base) {
    // A trailing slash is the same directory.
    final normal = base.length > 1 && base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    final dir = '$normal/icons';
    if (!path.contains(dir)) path.add(dir);
  }

  if (dataHome != null) add(dataHome);
  if (home.isNotEmpty) path.add('$home/.icons');
  dataDirs.forEach(add);
  return path;
}

/// Whether a theme named [id] is installed: an `index.theme` under that name
/// somewhere on the search path.
///
/// Deliberately looser than [listIconThemes], which lists what is worth
/// *offering*: a hidden theme named by hand in `config.toml` is still one GTK
/// can load. A handful of stats, so cheap enough to ask synchronously.
bool iconThemeInstalled(String id, {Map<String, String>? environment}) {
  if (!isIconThemeId(id)) return false;
  for (final dir in iconThemeSearchPath(environment)) {
    try {
      if (File('$dir/$id/index.theme').existsSync()) return true;
    } catch (_) {
      // An unreadable directory holds nothing this process can use.
    }
  }
  return false;
}

/// Every icon theme on the search path that is worth offering, sorted by
/// name.
///
/// Left out: a theme that says it is `Hidden` (hicolor, the fallback every
/// theme already ends in), and one with no `Directories` — which is what a
/// cursor theme's `index.theme` looks like, and those live in the same
/// folders. A theme found in two places is listed once, described by the
/// first, as GTK reads it. One that cannot be read costs that theme.
///
/// [previews] false skips the search for preview files, for a caller that
/// wants the names alone.
List<InstalledIconTheme> listIconThemes({
  Map<String, String>? environment,
  bool previews = true,
}) {
  final searchPath = iconThemeSearchPath(environment);

  // id -> every directory of that name, in search order. The first one with
  // an index describes the theme; all of them hold its icons.
  final roots = <String, List<String>>{};
  for (final base in searchPath) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(base).listSync(followLinks: false);
    } catch (_) {
      continue; // Not there, or not ours to read.
    }
    for (final entry in entries) {
      final id = entry.path.substring(entry.path.lastIndexOf('/') + 1);
      if (!isIconThemeId(id)) continue;
      // A link to a directory is a theme too — how a package manager, or a
      // user, puts one theme under two names.
      try {
        if (!FileSystemEntity.isDirectorySync(entry.path)) continue;
      } catch (_) {
        continue;
      }
      (roots[id] ??= <String>[]).add(entry.path);
    }
  }

  // Read on first use and kept: a theme is read as itself and again as each
  // of its children's parent.
  final loaded = <String, _Theme?>{};
  _Theme? load(String id) => loaded.putIfAbsent(id, () {
    final dirs = roots[id];
    if (dirs == null) return null;
    try {
      return _Theme.read(id, dirs);
    } catch (_) {
      return null; // A theme that will not read costs that theme.
    }
  });

  final themes = <InstalledIconTheme>[];
  for (final id in roots.keys) {
    final theme = load(id);
    if (theme == null || !theme.offered) continue;
    themes.add(
      InstalledIconTheme(
        id: id,
        name: theme.name,
        comment: theme.comment,
        previews: previews
            ? _findPreviews(_lookupChain(theme, load))
            : const <String>[],
      ),
    );
  }
  themes.sort((a, b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  });
  return themes;
}

/// How many themes a preview is looked for through: the theme and the
/// nearest of what it inherits. Real chains are two or three long; the cap
/// is for a malformed one.
const int _kMaxLookupChain = 8;

/// [theme], then what it inherits, depth first and each once — the order a
/// lookup falls through them in. Without hicolor, which every chain ends in
/// and which holds applications' own icons rather than a theme's.
List<_Theme> _lookupChain(_Theme theme, _Theme? Function(String id) load) {
  final chain = <_Theme>[];
  final seen = <String>{'hicolor'};
  void visit(_Theme t) {
    if (chain.length >= _kMaxLookupChain || !seen.add(t.id)) return;
    chain.add(t);
    for (final parent in t.inherits) {
      final loaded = isIconThemeId(parent) ? load(parent) : null;
      if (loaded != null) visit(loaded);
    }
  }

  visit(theme);
  return chain;
}

/// One theme as read off the disk: its index, and every directory of its
/// name.
class _Theme {
  _Theme._(this.id, this.roots, this.index, this.header);

  /// Null where no directory of that name holds a readable index with an
  /// `[Icon Theme]` group.
  static _Theme? read(String id, List<String> roots) {
    for (final root in roots) {
      final index = _readIndex('$root/index.theme');
      final header = index?['Icon Theme'];
      if (index != null && header != null) {
        return _Theme._(id, roots, index, header);
      }
    }
    return null;
  }

  final String id;
  final List<String> roots;
  final Map<String, Map<String, String>> index;
  final Map<String, String> header;

  String get name {
    final name = header['Name']?.trim() ?? '';
    return name.isEmpty ? id : name;
  }

  String get comment => header['Comment']?.trim() ?? '';

  List<String> get inherits => _splitList(header['Inherits']);

  /// Whether the picker lists it: not hidden, and not a cursor theme — whose
  /// index names no directories.
  bool get offered =>
      header['Hidden']?.trim().toLowerCase() != 'true' &&
      _splitList(header['Directories']).isNotEmpty;

  /// The directories a preview is looked for in, best first.
  late final List<_IconDirectory> previewDirectories = _previewDirectories(
    _splitList(header['Directories']),
    index,
  );
}

List<String> _splitList(String? value) => value == null
    ? const <String>[]
    : [
        for (final item in value.split(','))
          if (item.trim().isNotEmpty) item.trim(),
      ];

/// The file as group -> key -> value, or null if it is not there or not
/// readable. Localised keys (`Name[de]`) are skipped: the picker shows the
/// name a theme is searched for and written down by.
Map<String, Map<String, String>>? _readIndex(String path) {
  final String text;
  try {
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() > _kMaxIndexBytes) return null;
    // Not `readAsStringSync`: one stray Latin-1 byte in a comment would throw
    // the whole theme away.
    text = utf8.decode(file.readAsBytesSync(), allowMalformed: true);
  } catch (_) {
    return null;
  }
  return parseIconThemeIndex(text);
}

/// Parses an `index.theme` — the desktop-entry syntax: `[Group]` headers,
/// `Key=Value` lines, `#` comments. A line that is none of those is skipped,
/// and the first value of a repeated key is kept, as GLib's key-file reader
/// does not: a repeated key is malformed, and either answer is defensible.
Map<String, Map<String, String>> parseIconThemeIndex(String text) {
  final groups = <String, Map<String, String>>{};
  Map<String, String>? group;
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      group = groups.putIfAbsent(
        line.substring(1, line.length - 1),
        () => <String, String>{},
      );
      continue;
    }
    final equals = line.indexOf('=');
    if (group == null || equals <= 0) continue;
    final key = line.substring(0, equals).trim();
    if (key.contains('[')) continue; // Localised.
    group.putIfAbsent(key, () => line.substring(equals + 1).trim());
  }
  return groups;
}

/// One of a theme's icon directories, as far as a preview cares.
class _IconDirectory {
  const _IconDirectory(this.path, this.size, this.context);

  /// Relative to the theme's root, e.g. `48x48/apps`.
  final String path;
  final int size;

  /// `apps` or `places`.
  final String context;

  /// Lower is better: the nearest size at or above the one asked for, then
  /// larger ones, and only then smaller, which scale up badly.
  int get rank => size >= _kPreviewSize
      ? size - _kPreviewSize
      : 10000 + (_kPreviewSize - size);
}

/// The context a directory group holds, as `apps`/`places`, or null for one a
/// preview never looks in (actions, status, mimetypes, …).
String? _contextOf(String path, Map<String, String>? group) {
  final declared = group?['Context']?.trim().toLowerCase();
  if (declared != null && declared.isNotEmpty) {
    return switch (declared) {
      'applications' => 'apps',
      'places' => 'places',
      _ => null,
    };
  }
  // No `Context`: go by the directory's own name, which every theme that
  // omits the key still follows.
  final segments = path.toLowerCase().split('/');
  if (segments.contains('apps')) return 'apps';
  if (segments.contains('places')) return 'places';
  return null;
}

/// The few of a theme's [directories] worth looking for a preview in: its
/// application and place icons at the sizes nearest [_kPreviewSize].
List<_IconDirectory> _previewDirectories(
  List<String> directories,
  Map<String, Map<String, String>> index,
) {
  final candidates = <String, List<_IconDirectory>>{
    'apps': <_IconDirectory>[],
    'places': <_IconDirectory>[],
  };
  for (final path in directories) {
    // A relative path inside the theme, never one that climbs out of it.
    if (path.startsWith('/') || path.split('/').contains('..')) continue;
    final group = index[path];
    final context = _contextOf(path, group);
    if (context == null) continue;
    // `@2` directories are the same drawings for a HiDPI output.
    final scale = int.tryParse(group?['Scale']?.trim() ?? '') ?? 1;
    if (scale != 1) continue;
    final size = int.tryParse(group?['Size']?.trim() ?? '');
    if (size == null || size <= 0) continue;
    candidates[context]!.add(_IconDirectory(path, size, context));
  }
  final tried = <_IconDirectory>[];
  for (final list in candidates.values) {
    list.sort((a, b) => a.rank.compareTo(b.rank));
    tried.addAll(list.take(_kPreviewDirectories));
  }
  return tried;
}

/// One file per slot of [kIconThemePreviewIcons], from the first theme of
/// [chain] that has it. A slot nothing in the chain fills is left out.
List<String> _findPreviews(List<_Theme> chain) {
  final found = <String>[];
  for (final names in kIconThemePreviewIcons) {
    for (final theme in chain) {
      final path = _findIcon(theme.roots, theme.previewDirectories, names);
      if (path != null) {
        found.add(path);
        break;
      }
    }
  }
  return found;
}

String? _findIcon(
  List<String> roots,
  List<_IconDirectory> directories,
  List<String> names,
) {
  for (final name in names) {
    for (final directory in directories) {
      for (final root in roots) {
        for (final extension in const ['svg', 'png']) {
          final path = '$root/${directory.path}/$name.$extension';
          try {
            // Follows links, which is most of what some themes are made of; a
            // dangling one is not there.
            if (File(path).existsSync()) return path;
          } catch (_) {
            // Unreadable: try the next.
          }
        }
      }
    }
  }
  return null;
}
