// What a folder holds, read once and kept: each entry with the stat fields a
// row prints, so nothing on screen costs a syscall per build.
//
// Flutter-free and made of plain values, because the read runs on another
// isolate (`loadDirectory`): one isolate drives every surface the browser is
// embedded in, and a folder on a slow disk or a stale network mount must not
// freeze them.

import 'dart:io';
import 'dart:isolate';

import 'package:moonfile/files/paths.dart';

/// One entry of a folder.
class FileEntry {
  const FileEntry({
    required this.path,
    required this.name,
    required this.isDirectory,
    this.isSymlink = false,
    this.linkTarget,
    this.size = -1,
    this.modified,
    this.mode = 0,
    this.originalPath,
    this.deletedAt,
  });

  /// Where the entry is on disk — for something in the trash, where the
  /// trash keeps it.
  final String path;

  /// What it is called on screen: its file name, or for something in the
  /// trash the name it had.
  final String name;

  /// A folder, or a link to one: what a double click goes into.
  final bool isDirectory;
  final bool isSymlink;

  /// Where a link points, as written in the link. Null for anything else.
  final String? linkTarget;

  /// Bytes, or -1 when there is no meaningful answer: a folder, or an entry
  /// whose stat failed (a dangling link, a permission the walk has and the
  /// stat does not).
  final int size;

  /// Last modification, or null when the stat failed — null rather than the
  /// epoch, so a row with no answer prints nothing instead of `1970-01-01`.
  final DateTime? modified;

  /// The permission bits, 0 when the stat failed.
  final int mode;

  /// For something in the trash: where it was, and when it was put there.
  final String? originalPath;
  final DateTime? deletedAt;

  bool get isHidden => name.startsWith('.');

  /// A link whose target is not there.
  bool get isBroken => isSymlink && modified == null;

  bool get isTrashed => originalPath != null;

  /// The lower-cased extension with its dot, empty for a folder.
  String get extension => isDirectory ? '' : extensionOf(name);
}

/// What reading a folder came to: its [entries], or why there are none.
class DirectoryListing {
  const DirectoryListing(this.entries, {this.error, this.isFile = false});

  final List<FileEntry> entries;

  /// Why the folder could not be read, worded for the pane. Null when it
  /// was: an empty folder and an unreadable one are different answers, and
  /// only one of them is "This folder is empty".
  final String? error;

  /// The path is a file's, not a folder's: what was asked for is its folder,
  /// with it selected.
  final bool isFile;
}

/// Reads [path] on the calling isolate. Hidden entries are included — hiding
/// them is the view's choice, and flipping it must not cost a second read.
DirectoryListing listDirectory(String path) {
  final List<FileSystemEntity> found;
  try {
    found = Directory(path).listSync(followLinks: false);
  } on FileSystemException catch (e) {
    return DirectoryListing(
      const [],
      error: describeFileError(e),
      isFile: FileSystemEntity.isFileSync(path),
    );
  }
  return DirectoryListing([for (final entity in found) statEntry(entity.path)]);
}

/// [listDirectory] on another isolate.
Future<DirectoryListing> loadDirectory(String path) =>
    Isolate.run(() => listDirectory(path));

/// The entry at [path], whatever it is; a path with nothing at it is an entry
/// whose stat failed.
FileEntry statEntry(String path, {String? name}) {
  var isDirectory = false;
  var isSymlink = false;
  String? linkTarget;
  var size = -1;
  var mode = 0;
  DateTime? modified;
  try {
    isSymlink = FileSystemEntity.isLinkSync(path);
    if (isSymlink) {
      try {
        linkTarget = Link(path).targetSync();
      } on FileSystemException {
        // A link that cannot be read is still shown as one.
      }
    }
    // Follows links, so a link to a folder is a folder: that is what a
    // double click on it should do.
    final stat = FileStat.statSync(path);
    // `statSync` reports a failure as `notFound` rather than by throwing and
    // leaves the other fields invalid.
    if (stat.type != FileSystemEntityType.notFound) {
      isDirectory = stat.type == FileSystemEntityType.directory;
      modified = stat.modified;
      mode = stat.mode;
      if (!isDirectory) size = stat.size;
    }
  } on FileSystemException {
    // Left as the "no answer" entry.
  }
  return FileEntry(
    path: path,
    name: name ?? basenameOf(path),
    isDirectory: isDirectory,
    isSymlink: isSymlink,
    linkTarget: linkTarget,
    size: size,
    modified: modified,
    mode: mode,
  );
}

/// [error] as the pane says it: the system's own words for what went wrong
/// (`Permission denied`), without the path and errno dart:io wraps them in.
String describeFileError(Object error) {
  if (error is FileSystemException) {
    final os = error.osError?.message;
    if (os != null && os.isNotEmpty) return os;
    if (error.message.isNotEmpty) return error.message;
  }
  return error.toString();
}

/// What a folder is ordered by.
enum FileSortKey { name, size, modified, type }

/// An order: a [key] and a direction. Folders come first either way.
class FileSort {
  const FileSort({this.key = FileSortKey.name, this.ascending = true});

  final FileSortKey key;
  final bool ascending;

  /// The order a click on [key]'s column gives: the other direction when it
  /// is already the key, else that key in the direction it reads best —
  /// names from A, sizes and dates from the largest and newest.
  FileSort toggled(FileSortKey key) => key == this.key
      ? FileSort(key: key, ascending: !ascending)
      : FileSort.by(key);

  /// [key] in the direction it reads best.
  FileSort.by(this.key)
    : ascending = key == FileSortKey.name || key == FileSortKey.type;

  @override
  bool operator ==(Object other) =>
      other is FileSort && other.key == key && other.ascending == ascending;

  @override
  int get hashCode => Object.hash(key, ascending);
}

/// Compares two names the way a person reads them: case-insensitively, and
/// with a run of digits as the number it spells, so `photo 9` comes before
/// `photo 10`.
int compareNames(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    if (_isDigit(cx) && _isDigit(cy)) {
      var si = i;
      var sj = j;
      while (si < x.length && x.codeUnitAt(si) == 0x30) {
        si++;
      }
      while (sj < y.length && y.codeUnitAt(sj) == 0x30) {
        sj++;
      }
      var ei = si;
      var ej = sj;
      while (ei < x.length && _isDigit(x.codeUnitAt(ei))) {
        ei++;
      }
      while (ej < y.length && _isDigit(y.codeUnitAt(ej))) {
        ej++;
      }
      // With leading zeros gone, the longer run is the larger number.
      if (ei - si != ej - sj) return (ei - si).compareTo(ej - sj);
      final digits = x.substring(si, ei).compareTo(y.substring(sj, ej));
      if (digits != 0) return digits;
      i = ei;
      j = ej;
      continue;
    }
    if (cx != cy) return cx.compareTo(cy);
    i++;
    j++;
  }
  final rest = (x.length - i).compareTo(y.length - j);
  // Names that differ only in case still need one order.
  return rest != 0 ? rest : a.compareTo(b);
}

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

/// [entries] in [sort]'s order, folders first. A new list.
List<FileEntry> sortEntries(List<FileEntry> entries, FileSort sort) {
  int byKey(FileEntry a, FileEntry b) {
    final int order;
    switch (sort.key) {
      case FileSortKey.name:
        order = 0;
      case FileSortKey.size:
        order = a.size.compareTo(b.size);
      case FileSortKey.modified:
        final x = a.deletedAt ?? a.modified;
        final y = b.deletedAt ?? b.modified;
        order = x == null
            ? (y == null ? 0 : -1)
            : (y == null ? 1 : x.compareTo(y));
      case FileSortKey.type:
        order = a.extension.compareTo(b.extension);
    }
    final directed = sort.ascending ? order : -order;
    if (directed != 0) return directed;
    // Ties fall back to the name, in the same direction when the name is
    // the key and A-first otherwise.
    final names = compareNames(a.name, b.name);
    return sort.key == FileSortKey.name && !sort.ascending ? -names : names;
  }

  final folders = [
    for (final e in entries)
      if (e.isDirectory) e,
  ]..sort(byKey);
  final files = [
    for (final e in entries)
      if (!e.isDirectory) e,
  ]..sort(byKey);
  return [...folders, ...files];
}

/// Whether [name] matches the search [query].
///
/// Every whitespace-separated token has to appear somewhere in the name, in
/// any order and case-insensitively — so `sun 4k` finds `4K-sunset-02.png`,
/// which a single substring match would not. An empty query matches
/// everything.
bool matchesSearch(String name, String query) {
  final tokens = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty);
  if (tokens.isEmpty) return true;
  final lower = name.toLowerCase();
  return tokens.every(lower.contains);
}
