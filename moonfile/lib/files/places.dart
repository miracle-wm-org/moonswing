// The places down the browser's side: the user's own folders, their
// bookmarks, what is mounted, the filesystem and the trash.
//
// The bookmarks are GTK's file — `~/.config/gtk-3.0/bookmarks` — rather than
// one of this app's own, so a folder pinned here is in every GTK file
// chooser's sidebar and Nautilus's, and theirs are here.

import 'dart:io';

import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/files/mounts.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/trash.dart';

enum PlaceKind {
  home(MoonswingGlyph.home),
  desktop(MoonswingGlyph.display),
  documents(MoonswingGlyph.fileText),
  downloads(MoonswingGlyph.arrowDown),
  music(MoonswingGlyph.music),
  pictures(MoonswingGlyph.image),
  videos(MoonswingGlyph.film),
  bookmark(MoonswingGlyph.pin),
  volume(MoonswingGlyph.server),
  filesystem(MoonswingGlyph.server),
  trash(MoonswingGlyph.trash);

  const PlaceKind(this.glyph);

  final MoonswingGlyph glyph;
}

/// One row of the sidebar.
class Place {
  const Place({
    required this.kind,
    required this.label,
    required this.location,
  });

  final PlaceKind kind;
  final String label;

  /// A folder's path, or [kTrashLocation].
  final String location;

  @override
  bool operator ==(Object other) =>
      other is Place &&
      other.kind == kind &&
      other.label == label &&
      other.location == location;

  @override
  int get hashCode => Object.hash(kind, label, location);
}

/// The XDG user directories and the kind each is shown as.
const List<(String, PlaceKind, String)> _kUserDirectories = [
  ('XDG_DESKTOP_DIR', PlaceKind.desktop, 'Desktop'),
  ('XDG_DOCUMENTS_DIR', PlaceKind.documents, 'Documents'),
  ('XDG_DOWNLOAD_DIR', PlaceKind.downloads, 'Downloads'),
  ('XDG_MUSIC_DIR', PlaceKind.music, 'Music'),
  ('XDG_PICTURES_DIR', PlaceKind.pictures, 'Pictures'),
  ('XDG_VIDEOS_DIR', PlaceKind.videos, 'Videos'),
];

/// `user-dirs.dirs`' [lines] as key → path: `XDG_DOWNLOAD_DIR="$HOME/Downloads"`.
Map<String, String> parseUserDirs(
  Iterable<String> lines, {
  required String home,
}) {
  final dirs = <String, String>{};
  final pattern = RegExp(r'^\s*(XDG_[A-Z]+_DIR)\s*=\s*"(.*)"\s*$');
  for (final line in lines) {
    final match = pattern.firstMatch(line);
    if (match == null) continue;
    var value = match[2]!.replaceAll(r'\"', '"');
    if (value.startsWith(r'$HOME')) {
      value = '$home${value.substring(5)}';
    } else if (!value.startsWith('/')) {
      // The specification allows nothing else.
      continue;
    }
    dirs[match[1]!] = normalizePath(value);
  }
  return dirs;
}

/// A GTK bookmarks file's [lines] as places: `file:///path Optional label`.
/// Anything that is not a local folder (an `sftp://` server) is left out.
List<Place> parseBookmarks(Iterable<String> lines) {
  final places = <Place>[];
  for (final line in lines) {
    final text = line.trim();
    if (!text.startsWith('file://')) continue;
    final space = text.indexOf(' ');
    final uri = space < 0 ? text : text.substring(0, space);
    final String path;
    try {
      path = normalizePath(Uri.parse(uri).toFilePath());
    } catch (_) {
      continue;
    }
    final label = space < 0 ? '' : text.substring(space + 1).trim();
    places.add(
      Place(
        kind: PlaceKind.bookmark,
        label: label.isEmpty ? basenameOf(path) : label,
        location: path,
      ),
    );
  }
  return places;
}

/// Reads and edits the places.
class Places {
  Places({Map<String, String>? environment, List<Mount> Function()? mounts})
    : _environment = environment ?? Platform.environment,
      _mounts = mounts ?? readMounts;

  final Map<String, String> _environment;
  final List<Mount> Function() _mounts;

  String get home => homeDirectory(_environment);

  String get _configHome {
    final config = _environment['XDG_CONFIG_HOME'];
    return config == null || config.isEmpty
        ? '$home/.config'
        : normalizePath(config);
  }

  String get bookmarksFile => '$_configHome/gtk-3.0/bookmarks';

  List<String> _lines(String path) {
    try {
      return File(path).readAsLinesSync();
    } on FileSystemException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  List<Place> bookmarks() => parseBookmarks(_lines(bookmarksFile));

  /// Every place, in the order the sidebar shows them. A user directory that
  /// is not there, or is the home directory itself (which is what an unset
  /// one is written as), is left out.
  List<Place> read() {
    final home = this.home;
    final dirs = parseUserDirs(
      _lines('$_configHome/user-dirs.dirs'),
      home: home,
    );
    final places = <Place>[
      Place(kind: PlaceKind.home, label: 'Home', location: home),
    ];
    final seen = <String>{home};
    for (final (key, kind, fallback) in _kUserDirectories) {
      final path = dirs[key] ?? '$home/$fallback';
      if (!seen.add(path) || !Directory(path).existsSync()) continue;
      places.add(Place(kind: kind, label: basenameOf(path), location: path));
    }
    for (final bookmark in bookmarks()) {
      if (seen.add(bookmark.location)) places.add(bookmark);
    }
    for (final volume in userVolumes(_mounts())) {
      if (!seen.add(volume.point)) continue;
      places.add(
        Place(
          kind: PlaceKind.volume,
          label: basenameOf(volume.point),
          location: volume.point,
        ),
      );
    }
    if (seen.add('/')) {
      places.add(
        const Place(
          kind: PlaceKind.filesystem,
          label: 'Filesystem',
          location: '/',
        ),
      );
    }
    places.add(
      const Place(
        kind: PlaceKind.trash,
        label: 'Trash',
        location: kTrashLocation,
      ),
    );
    return places;
  }

  bool isBookmarked(String path) =>
      bookmarks().any((place) => place.location == path);

  /// Adds [path] to the bookmarks, or takes it out if it is one.
  void toggleBookmark(String path) {
    final lines = _lines(bookmarksFile);
    final kept = <String>[];
    var found = false;
    for (final line in lines) {
      final parsed = parseBookmarks([line]);
      if (parsed.isNotEmpty && parsed.single.location == path) {
        found = true;
        continue;
      }
      kept.add(line);
    }
    if (!found) kept.add(Uri.file(path).toString());
    final file = File(bookmarksFile);
    file.parent.createSync(recursive: true);
    // Beside and renamed: GTK re-reads this file whenever it changes, and
    // must never read half of it.
    final temporary = File('$bookmarksFile.$pid.tmp');
    temporary.writeAsStringSync(kept.isEmpty ? '' : '${kept.join('\n')}\n');
    temporary.renameSync(bookmarksFile);
  }
}
