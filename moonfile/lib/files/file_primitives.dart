// The single steps every file operation is made of. Flutter-free.

import 'dart:io';

import 'package:moonfile/files/paths.dart';

/// `EXDEV`: a rename across filesystems.
const int kCrossDeviceError = 18;

/// `ENOTEMPTY`: a folder renamed onto one that holds something.
const int kNotEmptyError = 39;

/// Whether anything — a file, a folder, a link, even a dangling one — is at
/// [path].
bool pathExists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

/// A name for a copy of [name] that nothing in [directory] has yet:
/// `report (copy).pdf`, then `report (copy 2).pdf`.
String uniqueName(
  String directory,
  String name, {
  bool Function(String path)? exists,
}) {
  bool taken(String path) => exists != null
      ? exists(path)
      : FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.notFound;
  final split = extensionStart(name);
  final stem = name.substring(0, split);
  final extension = name.substring(split);
  for (var n = 1; ; n++) {
    final candidate = n == 1
        ? '$stem (copy)$extension'
        : '$stem (copy $n)$extension';
    if (!taken(joinPath(directory, candidate))) return candidate;
  }
}

/// Deletes whatever is at [path] for good: a folder with everything in it, a
/// link as the link and never its target.
void deleteEntity(String path) {
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    case FileSystemEntityType.link:
      Link(path).deleteSync();
    case FileSystemEntityType.notFound:
      return;
    default:
      File(path).deleteSync();
  }
}

/// Renames whatever is at [from] to [to]: dart:io renames by type, and a
/// folder renamed as a file is an error.
void renameEntity(String from, String to) {
  switch (FileSystemEntity.typeSync(from, followLinks: false)) {
    case FileSystemEntityType.directory:
      Directory(from).renameSync(to);
    case FileSystemEntityType.link:
      Link(from).renameSync(to);
    default:
      File(from).renameSync(to);
  }
}
