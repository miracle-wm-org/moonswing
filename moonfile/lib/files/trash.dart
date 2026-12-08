// The trash, as the freedesktop.org Trash specification lays it out, so what
// is trashed here is in every other file manager's trash and theirs is in
// ours: `$XDG_DATA_HOME/Trash/files` holds the things, and `info` a
// `.trashinfo` beside each saying where it was and when it went.
//
// Trashing never copies. Something on another filesystem goes to that
// filesystem's own trash (`<mount>/.Trash-<uid>`), as the specification
// says: moving a 40 GB file off a USB stick to delete it is not what was
// asked for. Flutter-free; the worker isolate runs it.

import 'dart:io';

import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_native.dart';
import 'package:moonfile/files/file_primitives.dart';
import 'package:moonfile/files/mounts.dart';
import 'package:moonfile/files/paths.dart';

/// The location that shows the trash, where a folder's path would be.
const String kTrashLocation = 'trash:///';

/// Something in the trash.
class TrashedItem {
  const TrashedItem({
    required this.trashDirectory,
    required this.name,
    required this.originalPath,
    this.deletedAt,
  });

  /// The trash it is in: the user's own, or a volume's.
  final String trashDirectory;

  /// Its name inside that trash's `files`.
  final String name;

  /// Where it was.
  final String originalPath;
  final DateTime? deletedAt;

  String get filePath => '$trashDirectory/files/$name';
  String get infoPath => '$trashDirectory/info/$name.trashinfo';
}

/// Why something could not be trashed, worded for the user.
class TrashException implements Exception {
  const TrashException(this.message);

  final String message;

  @override
  String toString() => message;
}

class TrashCan {
  TrashCan({
    Map<String, String>? environment,
    int? userId,
    List<Mount> Function()? mounts,
  }) : _environment = environment ?? Platform.environment,
       _userId = userId,
       _mounts = mounts ?? readMounts;

  final Map<String, String> _environment;
  final int? _userId;
  final List<Mount> Function() _mounts;

  String get _home => homeDirectory(_environment);

  /// The user's own trash.
  String get homeTrash {
    final dataHome = _environment['XDG_DATA_HOME'];
    final data = dataHome == null || dataHome.isEmpty
        ? '$_home/.local/share'
        : normalizePath(dataHome);
    return '$data/Trash';
  }

  int? get _uid => _userId ?? currentUserId();

  /// A volume's trash for this user, `<mount>/.Trash-<uid>`, or null where
  /// the user's id is not known.
  String? _volumeTrash(String mountPoint) {
    final uid = _uid;
    if (uid == null) return null;
    return joinPath(mountPoint, '.Trash-$uid');
  }

  /// Every trash there is to show: the user's, then each mounted volume's
  /// that exists.
  List<String> trashDirectories() {
    final home = homeTrash;
    final homeMount = mountPointOf(home, _mounts());
    return [
      home,
      for (final mount in _mounts())
        if (mount.point != homeMount && mount.point != '/')
          if (_volumeTrash(mount.point) case final dir?)
            if (Directory('$dir/info').existsSync()) dir,
    ];
  }

  /// Moves what is at [path] into the trash.
  TrashedItem trash(String path, {DateTime? now}) {
    final source = normalizePath(path);
    if (source == '/' || source == _home) {
      throw const TrashException('That cannot be moved to the trash.');
    }
    if (isWithin(homeTrash, source)) {
      throw const TrashException('The trash cannot be moved to the trash.');
    }
    if (FileSystemEntity.typeSync(source, followLinks: false) ==
        FileSystemEntityType.notFound) {
      throw TrashException('“${basenameOf(source)}” is no longer there.');
    }
    final when = now ?? DateTime.now();
    try {
      return _moveInto(homeTrash, source, source, when);
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode != kCrossDeviceError) rethrow;
    }
    // Another filesystem: that filesystem's own trash, the path recorded
    // relative to its mount point so the trash still reads right when the
    // volume is mounted somewhere else.
    final mount = mountPointOf(source, _mounts());
    final volumeTrash = _volumeTrash(mount);
    if (volumeTrash == null || mount == '/') {
      throw const TrashException(
        'This is on another filesystem, which has no trash.',
      );
    }
    final relative = source.substring(mount.length == 1 ? 1 : mount.length + 1);
    try {
      return _moveInto(volumeTrash, source, relative, when, original: source);
    } on FileSystemException catch (e) {
      throw TrashException(
        'Its volume has no trash that can be written to '
        '(${e.osError?.message ?? e.message}).',
      );
    }
  }

  TrashedItem _moveInto(
    String trashDirectory,
    String source,
    String recordedPath,
    DateTime when, {
    String? original,
  }) {
    Directory('$trashDirectory/files').createSync(recursive: true);
    Directory('$trashDirectory/info').createSync(recursive: true);
    final base = basenameOf(source);
    for (var n = 1; ; n++) {
      final name = n == 1 ? base : '$base.$n';
      final item = TrashedItem(
        trashDirectory: trashDirectory,
        name: name,
        originalPath: original ?? source,
        deletedAt: when,
      );
      // The info file first and exclusively: it is what reserves the name,
      // so two programs trashing a `notes.txt` at once cannot both get it.
      final info = File(item.infoPath);
      try {
        info.createSync(exclusive: true);
      } on PathExistsException {
        continue;
      }
      try {
        info.writeAsStringSync(trashInfoFor(recordedPath, when));
        renameEntity(source, item.filePath);
      } catch (_) {
        try {
          info.deleteSync();
        } on FileSystemException {
          // The move's own failure is the one to report.
        }
        rethrow;
      }
      return item;
    }
  }

  /// Everything in the trash, newest first.
  List<TrashedItem> list() {
    final mounts = _mounts();
    final items = <TrashedItem>[];
    for (final dir in trashDirectories()) {
      final List<FileSystemEntity> infos;
      try {
        infos = Directory('$dir/info').listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      // A volume's trash records paths from its mount point.
      final top = dir == homeTrash ? null : mountPointOf(dir, mounts);
      for (final info in infos) {
        final file = basenameOf(info.path);
        if (info is! File || !file.endsWith('.trashinfo')) continue;
        final name = file.substring(0, file.length - '.trashinfo'.length);
        final item = _readInfo(dir, name, top);
        if (item != null) items.add(item);
      }
    }
    items.sort((a, b) {
      final x = a.deletedAt;
      final y = b.deletedAt;
      if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
      return y.compareTo(x);
    });
    return items;
  }

  TrashedItem? _readInfo(String dir, String name, String? top) {
    final List<String> lines;
    try {
      lines = File('$dir/info/$name.trashinfo').readAsLinesSync();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    final parsed = parseTrashInfo(lines);
    if (parsed == null) return null;
    // A record whose thing is gone is not something that can be restored.
    if (FileSystemEntity.typeSync('$dir/files/$name', followLinks: false) ==
        FileSystemEntityType.notFound) {
      return null;
    }
    var path = parsed.$1;
    if (!path.startsWith('/')) path = joinPath(top ?? '/', path);
    return TrashedItem(
      trashDirectory: dir,
      name: name,
      originalPath: path,
      deletedAt: parsed.$2,
    );
  }

  /// The trashed item kept at [path], or null when [path] is not one — a
  /// file somewhere else, or something inside a trashed folder.
  TrashedItem? itemAt(String path) {
    final p = normalizePath(path);
    final mounts = _mounts();
    for (final dir in trashDirectories()) {
      if (parentOf(p) != '$dir/files') continue;
      return _readInfo(
        dir,
        basenameOf(p),
        dir == homeTrash ? null : mountPointOf(dir, mounts),
      );
    }
    return null;
  }

  /// Whether [path] is in a trash, at any depth.
  bool contains(String path) {
    final p = normalizePath(path);
    return trashDirectories().any((dir) => isWithin(p, '$dir/files'));
  }

  /// Puts [item] back where it was, and answers where that came to: beside
  /// whatever has taken its place since, under a name that is free.
  String restore(TrashedItem item) {
    var target = item.originalPath;
    Directory(parentOf(target)).createSync(recursive: true);
    if (FileSystemEntity.typeSync(target, followLinks: false) !=
        FileSystemEntityType.notFound) {
      target = joinPath(
        parentOf(target),
        uniqueName(parentOf(target), basenameOf(target)),
      );
    }
    renameEntity(item.filePath, target);
    _deleteInfo(item);
    return target;
  }

  /// Deletes [item] for good.
  void delete(TrashedItem item) {
    deleteEntity(item.filePath);
    _deleteInfo(item);
  }

  void _deleteInfo(TrashedItem item) {
    try {
      File(item.infoPath).deleteSync();
    } on FileSystemException {
      // An orphan record is skipped by `list`, which checks for the thing.
    }
  }

  /// Deletes everything in the trash for good, and answers what could not
  /// be: each path with the reason.
  List<(String, String)> empty() {
    final failures = <(String, String)>[];
    for (final item in list()) {
      try {
        delete(item);
      } on FileSystemException catch (e) {
        failures.add((item.originalPath, e.osError?.message ?? e.message));
      }
    }
    return failures;
  }
}

/// A `.trashinfo`'s contents for something that was at [path] and went at
/// [when].
String trashInfoFor(String path, DateTime when) {
  String two(int n) => n.toString().padLeft(2, '0');
  final encoded = path.split('/').map(Uri.encodeComponent).join('/');
  return '[Trash Info]\n'
      'Path=$encoded\n'
      'DeletionDate=${when.year}-${two(when.month)}-${two(when.day)}'
      'T${two(when.hour)}:${two(when.minute)}:${two(when.second)}\n';
}

/// A `.trashinfo`'s path and date, or null when it names no path.
(String, DateTime?)? parseTrashInfo(Iterable<String> lines) {
  String? path;
  DateTime? when;
  for (final line in lines) {
    if (line.startsWith('Path=')) {
      final raw = line.substring(5);
      try {
        path = raw.split('/').map(Uri.decodeComponent).join('/');
      } on ArgumentError {
        // Another program's escape that is not one: taken as written.
        path = raw;
      }
    } else if (line.startsWith('DeletionDate=')) {
      when = DateTime.tryParse(line.substring(13).trim());
    }
  }
  if (path == null || path.isEmpty) return null;
  return (path, when);
}

/// The trash as a folder's listing: each thing under the name it had, with
/// where it was and when it went.
DirectoryListing listTrash(TrashCan trash) => DirectoryListing([
  for (final item in trash.list())
    () {
      final stat = statEntry(
        item.filePath,
        name: basenameOf(item.originalPath),
      );
      return FileEntry(
        path: stat.path,
        name: stat.name,
        isDirectory: stat.isDirectory,
        isSymlink: stat.isSymlink,
        linkTarget: stat.linkTarget,
        size: stat.size,
        modified: stat.modified,
        mode: stat.mode,
        originalPath: item.originalPath,
        deletedAt: item.deletedAt,
      );
    }(),
]);
