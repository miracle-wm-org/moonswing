// Copy, move, trash, delete and restore — what `FileJobs` runs on another
// isolate, and what the tests run in place. Flutter-free.
//
// The file I/O is synchronous on purpose: the isolate has nothing else to
// do, and a synchronous copy of a small file is one `sendfile`. It yields
// to the event loop between files and between chunks of a large one, which
// is where a cancel is heard. An operation never stops at the first thing
// it cannot do: each failure is recorded against its path and the rest
// carries on, because eleven of twelve photos copied and one named is more
// use than a dialog after the third.

import 'dart:async';
import 'dart:io';

import 'package:moonfile/files/file_native.dart';
import 'package:moonfile/files/file_primitives.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/trash.dart';

/// What a file operation does.
enum FileOperationKind { copy, move, trash, delete, restore }

/// What to do when the destination already has something of the same name.
enum ConflictPolicy {
  /// Keep it, and give the newcomer a free name.
  keepBoth,

  /// Put the newcomer in its place; two folders are merged.
  replace,

  /// Leave it, and leave the newcomer where it was.
  skip,
}

/// One operation over a set of paths.
class FileOperation {
  const FileOperation.copy(
    this.sources,
    String this.destination, {
    this.conflict = ConflictPolicy.keepBoth,
  }) : kind = FileOperationKind.copy;

  const FileOperation.move(
    this.sources,
    String this.destination, {
    this.conflict = ConflictPolicy.keepBoth,
  }) : kind = FileOperationKind.move;

  const FileOperation.trash(this.sources)
    : kind = FileOperationKind.trash,
      destination = null,
      conflict = ConflictPolicy.keepBoth;

  const FileOperation.delete(this.sources)
    : kind = FileOperationKind.delete,
      destination = null,
      conflict = ConflictPolicy.keepBoth;

  const FileOperation.restore(this.sources)
    : kind = FileOperationKind.restore,
      destination = null,
      conflict = ConflictPolicy.keepBoth;

  final FileOperationKind kind;
  final List<String> sources;

  /// The folder a copy or move puts things in.
  final String? destination;
  final ConflictPolicy conflict;

  /// What the operation is called while it runs: `Copying 3 items`.
  String get label {
    final what = sources.length == 1
        ? '“${basenameOf(sources.single)}”'
        : '${sources.length} items';
    return switch (kind) {
      FileOperationKind.copy => 'Copying $what',
      FileOperationKind.move => 'Moving $what',
      FileOperationKind.trash => 'Moving $what to the trash',
      FileOperationKind.delete => 'Deleting $what',
      FileOperationKind.restore => 'Restoring $what',
    };
  }
}

/// How far an operation has got.
class OperationProgress {
  const OperationProgress({required this.fraction, required this.current});

  /// 0 to 1, or null while there is nothing to measure against.
  final double? fraction;

  /// The name being worked on.
  final String current;
}

/// One thing an operation could not do.
class OperationFailure {
  const OperationFailure(this.path, this.message);

  final String path;

  /// Why, in the system's words: `Permission denied`.
  final String message;
}

/// What an operation came to.
class OperationResult {
  const OperationResult({
    this.created = const [],
    this.failures = const [],
    this.cancelled = false,
  });

  /// The paths it made: what a paste selects afterwards.
  final List<String> created;
  final List<OperationFailure> failures;
  final bool cancelled;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// A file this size or larger is copied in chunks, for a bar that moves and a
/// cancel that lands; anything smaller is one kernel copy.
const int kChunkedCopyThreshold = 8 * 1024 * 1024;
const int _kChunk = 4 * 1024 * 1024;

/// Runs [operation] on the calling isolate.
Future<OperationResult> runFileOperation(
  FileOperation operation, {
  void Function(OperationProgress progress)? onProgress,
  bool Function()? isCancelled,
  TrashCan? trash,
}) => _Runner(
  operation,
  onProgress: onProgress,
  isCancelled: isCancelled,
  trash: trash ?? TrashCan(),
).run();

class _Runner {
  _Runner(
    this.operation, {
    required this.onProgress,
    required this.isCancelled,
    required this.trash,
  });

  final FileOperation operation;
  final void Function(OperationProgress progress)? onProgress;
  final bool Function()? isCancelled;
  final TrashCan trash;

  final List<String> _created = [];
  final List<OperationFailure> _failures = [];
  final Stopwatch _sinceReport = Stopwatch()..start();

  int _bytesDone = 0;
  int _bytesTotal = 0;
  int _itemsDone = 0;

  Future<OperationResult> run() async {
    var cancelled = false;
    try {
      switch (operation.kind) {
        case FileOperationKind.copy:
          await _copy();
        case FileOperationKind.move:
          await _move();
        case FileOperationKind.trash:
          await _each((path) => trash.trash(path));
        case FileOperationKind.delete:
          await _each((path) {
            final item = trash.itemAt(path);
            item == null ? deleteEntity(path) : trash.delete(item);
          });
        case FileOperationKind.restore:
          await _each((path) {
            final item = trash.itemAt(path);
            if (item == null) {
              throw const TrashException('That is not in the trash.');
            }
            _created.add(trash.restore(item));
          });
      }
    } on _Cancelled {
      cancelled = true;
    }
    return OperationResult(
      created: _created,
      failures: _failures,
      cancelled: cancelled,
    );
  }

  /// The event loop gets a turn — which is when a cancel arrives — and a
  /// cancel that has arrived stops the operation here.
  Future<void> _breathe() async {
    await Future<void>.delayed(Duration.zero);
    if (isCancelled?.call() ?? false) throw const _Cancelled();
  }

  void _report(String current, {bool force = false}) {
    final report = onProgress;
    if (report == null) return;
    // A folder of ten thousand small files is ten thousand steps and should
    // not be ten thousand messages.
    if (!force && _sinceReport.elapsedMilliseconds < 60) return;
    _sinceReport.reset();
    final double? fraction;
    if (_bytesTotal > 0) {
      fraction = (_bytesDone / _bytesTotal).clamp(0.0, 1.0);
    } else if (operation.sources.isNotEmpty) {
      fraction = (_itemsDone / operation.sources.length).clamp(0.0, 1.0);
    } else {
      fraction = null;
    }
    report(OperationProgress(fraction: fraction, current: current));
  }

  void _fail(String path, Object error) =>
      _failures.add(OperationFailure(path, _describe(error)));

  /// One step per source, each failing on its own.
  Future<void> _each(void Function(String path) step) async {
    for (final source in operation.sources) {
      await _breathe();
      _report(basenameOf(source));
      try {
        step(source);
      } on FileSystemException catch (e) {
        _fail(source, e);
      } on TrashException catch (e) {
        _fail(source, e);
      }
      _itemsDone++;
    }
    _report('', force: true);
  }

  /// Where [source] lands in the destination, or null when it is to be left
  /// alone. [isCopy] is false for a move, where landing on itself is nothing
  /// to do rather than a duplicate to make.
  String? _target(String source, {required bool isCopy}) {
    final destination = operation.destination!;
    final name = basenameOf(source);
    final target = joinPath(destination, name);
    if (target == source) {
      if (!isCopy) return null;
      return joinPath(destination, uniqueName(destination, name));
    }
    if (isWithin(destination, source)) {
      throw const FileSystemException('A folder cannot go inside itself');
    }
    if (!pathExists(target)) return target;
    switch (operation.conflict) {
      case ConflictPolicy.skip:
        return null;
      case ConflictPolicy.keepBoth:
        return joinPath(destination, uniqueName(destination, name));
      case ConflictPolicy.replace:
        return target;
    }
  }

  Future<void> _copy() async {
    final plan = <(String, String)>[];
    for (final source in operation.sources) {
      try {
        final target = _target(source, isCopy: true);
        if (target != null) plan.add((source, target));
      } on FileSystemException catch (e) {
        _fail(source, e);
      }
    }
    _report('', force: true);
    for (final (source, _) in plan) {
      _bytesTotal += await _measure(source);
    }
    for (final (source, target) in plan) {
      final before = _failures.length;
      await _copyTree(source, target);
      if (_failures.length == before) _created.add(target);
      _itemsDone++;
    }
    _report('', force: true);
  }

  Future<void> _move() async {
    // A rename where one will do, which is every move within a filesystem
    // and is instant whatever the size. What is left — another filesystem,
    // or a folder merged into one that is there — is a copy and a delete.
    final byCopy = <(String, String)>[];
    for (final source in operation.sources) {
      await _breathe();
      _report(basenameOf(source));
      try {
        final target = _target(source, isCopy: false);
        if (target == null) {
          _itemsDone++;
          continue;
        }
        if (pathExists(target) && !_bothFolders(source, target)) {
          deleteEntity(target);
        }
        try {
          renameEntity(source, target);
          _created.add(target);
          _itemsDone++;
        } on FileSystemException catch (e) {
          final code = e.osError?.errorCode;
          if (code != kCrossDeviceError && code != kNotEmptyError) rethrow;
          byCopy.add((source, target));
        }
      } on FileSystemException catch (e) {
        _fail(source, e);
        _itemsDone++;
      }
    }
    for (final (source, _) in byCopy) {
      _bytesTotal += await _measure(source);
    }
    for (final (source, target) in byCopy) {
      final before = _failures.length;
      await _copyTree(source, target);
      // The original goes only once every part of it has arrived.
      if (_failures.length == before) {
        try {
          deleteEntity(source);
          _created.add(target);
        } on FileSystemException catch (e) {
          _fail(source, e);
        }
      }
      _itemsDone++;
    }
    _report('', force: true);
  }

  bool _bothFolders(String a, String b) =>
      FileSystemEntity.typeSync(a, followLinks: false) ==
          FileSystemEntityType.directory &&
      FileSystemEntity.typeSync(b, followLinks: false) ==
          FileSystemEntityType.directory;

  /// The bytes in the files under [path]: what a copy's bar is measured
  /// against.
  Future<int> _measure(String path) async {
    var total = 0;
    var seen = 0;
    void add(String file) {
      try {
        total += File(file).lengthSync();
      } on FileSystemException {
        // It will fail again in the copy, which is where it is reported.
      }
    }

    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      add(path);
    } else if (type == FileSystemEntityType.directory) {
      try {
        for (final entity in Directory(
          path,
        ).listSync(recursive: true, followLinks: false)) {
          if (entity is File) add(entity.path);
          if (++seen % 2000 == 0) await _breathe();
        }
      } on FileSystemException {
        // Likewise.
      }
    }
    return total;
  }

  Future<void> _copyTree(String from, String to) async {
    await _breathe();
    _report(basenameOf(from));
    try {
      switch (FileSystemEntity.typeSync(from, followLinks: false)) {
        case FileSystemEntityType.link:
          // A link is copied as a link: following it would turn a link to
          // `/` into a copy of the disk.
          if (pathExists(to)) deleteEntity(to);
          Link(to).createSync(Link(from).targetSync());
        case FileSystemEntityType.directory:
          await _copyDirectory(from, to);
        case FileSystemEntityType.file:
          await _copyFile(from, to);
        case FileSystemEntityType.notFound:
          throw const FileSystemException('No such file or directory');
        default:
          throw const FileSystemException(
            'Not a file, a folder or a link, so it was left out',
          );
      }
    } on FileSystemException catch (e) {
      _fail(from, e);
    }
  }

  Future<void> _copyDirectory(String from, String to) async {
    final target = Directory(to);
    if (FileSystemEntity.typeSync(to, followLinks: false) !=
        FileSystemEntityType.directory) {
      if (pathExists(to)) deleteEntity(to);
      target.createSync();
    }
    for (final child in Directory(from).listSync(followLinks: false)) {
      await _copyTree(child.path, joinPath(to, basenameOf(child.path)));
    }
    // Last, so a read-only folder can still be filled.
    final stat = FileStat.statSync(from);
    if (stat.type != FileSystemEntityType.notFound) setFileMode(to, stat.mode);
  }

  Future<void> _copyFile(String from, String to) async {
    final source = File(from);
    final stat = source.statSync();
    if (FileSystemEntity.typeSync(to, followLinks: false) ==
        FileSystemEntityType.directory) {
      throw const FileSystemException('A folder of that name is in the way');
    }
    if (stat.size < kChunkedCopyThreshold) {
      if (pathExists(to)) deleteEntity(to);
      source.copySync(to);
      _bytesDone += stat.size;
    } else {
      await _copyInChunks(source, to, stat.size);
    }
    setFileMode(to, stat.mode);
    try {
      File(to).setLastModifiedSync(stat.modified);
    } on FileSystemException {
      // A copy with today's date is still the copy that was asked for.
    }
  }

  Future<void> _copyInChunks(File source, String to, int size) async {
    if (pathExists(to)) deleteEntity(to);
    final input = source.openSync();
    final output = File(to).openSync(mode: FileMode.writeOnly);
    var finished = false;
    try {
      while (true) {
        final chunk = input.readSync(_kChunk);
        if (chunk.isEmpty) break;
        output.writeFromSync(chunk);
        _bytesDone += chunk.length;
        _report(basenameOf(source.path));
        await _breathe();
      }
      finished = true;
    } finally {
      input.closeSync();
      output.closeSync();
      // Half a file under the real name is worse than no file.
      if (!finished) {
        try {
          File(to).deleteSync();
        } on FileSystemException {
          // Nothing more to be done about it here.
        }
      }
    }
  }
}

String _describe(Object error) {
  if (error is FileSystemException) {
    final os = error.osError?.message;
    if (os != null && os.isNotEmpty) return os;
    return error.message;
  }
  return error.toString();
}

/// The names in [sources] that [destination] already has, for asking what to
/// do about them before anything moves. Something landing on itself is not
/// one: a copy there is a duplicate, and a move is nothing.
List<String> conflictsIn(String destination, List<String> sources) => [
  for (final source in sources)
    if (joinPath(destination, basenameOf(source)) != source &&
        pathExists(joinPath(destination, basenameOf(source))))
      basenameOf(source),
];

/// Makes a folder called [name] in [directory] and answers its path.
String createFolder(String directory, String name) {
  final path = joinPath(directory, name);
  if (pathExists(path)) {
    throw FileSystemException('“$name” is already here');
  }
  Directory(path).createSync();
  return path;
}

/// Makes an empty file called [name] in [directory] and answers its path.
String createEmptyFile(String directory, String name) {
  final path = joinPath(directory, name);
  if (pathExists(path)) {
    throw FileSystemException('“$name” is already here');
  }
  File(path).createSync(exclusive: true);
  return path;
}

/// Renames what is at [path] to [name], in the folder it is in, and answers
/// its new path.
String renameInPlace(String path, String name) {
  final target = joinPath(parentOf(path), name);
  if (target == path) return path;
  if (pathExists(target)) {
    throw FileSystemException('“$name” is already here');
  }
  renameEntity(path, target);
  return target;
}

/// The bytes under [path], counted on the calling isolate: a folder's size
/// for Properties. Links are not followed, and what cannot be read counts
/// nothing.
int sizeOnDisk(String path) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.file) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }
  if (type != FileSystemEntityType.directory) return 0;
  var total = 0;
  try {
    for (final entity in Directory(
      path,
    ).listSync(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += entity.lengthSync();
        } on FileSystemException {
          // Counted as nothing.
        }
      }
    }
  } on FileSystemException {
    // What was counted before the walk stopped is what there is.
  }
  return total;
}
