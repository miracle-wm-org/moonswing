// Taking a calendar file in: what Settings does with the file the user picks.
//
// The file is *copied* into `$XDG_DATA_HOME/moonswing/calendars/`, and the
// `[[calendar.files]]` entry names the copy. A picked file is usually a
// download, and a calendar that vanished the day `~/Downloads` was tidied
// would be a calendar the user thought they had added. (An entry written by
// hand may point anywhere, and is read where it is — that is how a file some
// other program keeps current stays current.)
//
// It is read before it is kept: a file that is no calendar is refused here,
// with the reason, rather than added and left to fail on the Calendar tab.
//
// Flutter-free. The work is synchronous — a read, a parse and a write — so a
// caller on a UI isolate runs [importCalendarFile] through `compute`.

import 'dart:io';

import 'package:moonswing_core/calendar_files/calendar_file_reader.dart';

/// Where imported calendar files are kept, resolved per call so a test that
/// sets `XDG_DATA_HOME` is not defeated by a value cached at start-up.
String calendarFilesDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final data = env['XDG_DATA_HOME'];
  if (data != null && data.isNotEmpty) return '$data/moonswing/calendars';
  final home = env['HOME'] ?? '.';
  return '$home/.local/share/moonswing/calendars';
}

/// Whether [path] is a copy this module made, and so its to overwrite or
/// delete: a file directly inside [directory].
bool isImportedCalendarFile(String path, {String? directory}) {
  final dir = directory ?? calendarFilesDirectory();
  final slash = path.lastIndexOf('/');
  return slash > 0 && path.substring(0, slash) == dir;
}

/// One import: the file picked, where copies go, and — to bring a calendar
/// already added up to date — the copy to write over.
class CalendarFileImportRequest {
  const CalendarFileImportRequest({
    required this.source,
    required this.directory,
    this.replacing,
  });

  final String source;
  final String directory;

  /// An earlier import's path. The new contents take its place, so the
  /// calendar keeps its identity and the todo board its cards.
  final String? replacing;
}

/// What an import found and where it put it.
class ImportedCalendarFile {
  const ImportedCalendarFile({
    required this.path,
    required this.suggestedName,
    required this.eventCount,
    this.color,
  });

  /// The copy's path.
  final String path;

  /// The calendar's own name, else the picked file's without its extension.
  final String suggestedName;

  /// `#rrggbb` the file asks for, when it does.
  final String? color;

  final int eventCount;
}

/// Reads [request]'s file as a calendar and copies it into the directory.
/// Throws a [CalendarFileException] — worded for the user — when it is not a
/// calendar, holds no events, or cannot be read or written.
ImportedCalendarFile importCalendarFile(CalendarFileImportRequest request) {
  final List<int> bytes;
  try {
    final source = File(request.source);
    if (source.lengthSync() > kMaxCalendarFileBytes) {
      throw const CalendarFileException(
        'The file is too large to be a calendar',
      );
    }
    bytes = source.readAsBytesSync();
  } on FileSystemException catch (e) {
    throw CalendarFileException(
      'Could not read the file: ${e.osError?.message ?? e.message}',
    );
  }
  final data = parseCalendarFile(bytes);
  if (data.eventCount == 0) {
    throw const CalendarFileException('That calendar has no events in it');
  }
  final base = request.source.substring(request.source.lastIndexOf('/') + 1);
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  final extension = dot > 0 ? base.substring(dot) : '';
  try {
    final replacing = request.replacing;
    final String target;
    if (replacing != null &&
        isImportedCalendarFile(replacing, directory: request.directory)) {
      target = replacing;
    } else {
      Directory(request.directory).createSync(recursive: true);
      target = _freePath(request.directory, stem, extension);
    }
    // Written beside the target and renamed over it, so the shell — which
    // watches the directory — never reads half a calendar.
    final temporary = File('$target.$pid.tmp');
    temporary.writeAsBytesSync(bytes, flush: true);
    temporary.renameSync(target);
    return ImportedCalendarFile(
      path: target,
      suggestedName: data.name ?? stem,
      color: data.color,
      eventCount: data.eventCount,
    );
  } on FileSystemException catch (e) {
    throw CalendarFileException(
      'Could not keep a copy of the file: ${e.osError?.message ?? e.message}',
    );
  }
}

/// A path in [directory] nothing is at: `stem.ext`, then `stem-2.ext`, …
/// The name is the picked file's, less whatever a path cannot hold.
String _freePath(String directory, String stem, String extension) {
  String clean(String s) => s
      .replaceAll(RegExp(r'[/\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'^\.+'), '');
  var name = clean(stem);
  if (name.isEmpty) name = 'calendar';
  final suffix = clean(extension);
  final ending = suffix.isEmpty ? '' : '.$suffix';
  for (var n = 1; ; n++) {
    final path = '$directory/${n == 1 ? name : '$name-$n'}$ending';
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return path;
    }
  }
}

/// Deletes [path] if it is a copy an import made. A file anywhere else is the
/// user's own and is left where it is.
void deleteImportedCalendarFile(String path, {String? directory}) {
  if (!isImportedCalendarFile(path, directory: directory)) return;
  try {
    File(path).deleteSync();
  } on FileSystemException {
    // Already gone, or not ours to remove after all: the entry goes anyway.
  }
}
