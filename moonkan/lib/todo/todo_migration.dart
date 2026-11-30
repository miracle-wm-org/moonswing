// Where the board lives, and the one move of it from the shell's data
// directory to Moonkan's own.
//
// The board was kept in `$XDG_DATA_HOME/moonswing/` while it was the shell's
// alone. It is Moonkan's now — the shell embeds it — so it lives in
// `$XDG_DATA_HOME/moonkan/`, and the first start of either after the change
// moves it there.
//
// The move has to be safe against three things:
//
//  * **A process that already has the database open** — an older shell still
//    running after a snap refresh, say. Every file is *renamed*, never copied:
//    an open descriptor follows the file it names, so that process goes on
//    reading and writing the very database that is now in the new directory,
//    and no edit it makes is stranded in a copy nobody reads.
//  * **Being interrupted.** The write-ahead log and shared memory go first and
//    the database itself last, so the database being in the new directory is
//    what "moved" means: until it is, the next start picks up where this one
//    stopped and moves whatever is left.
//  * **Two processes starting at once** (the shell and the app, at login): the
//    move is made under a lock in the new directory, and re-checked once the
//    lock is held.
//
// Afterwards the old directory keeps a link to the database and to the backup
// folder, so whatever outside the board reads them there — a timer committing
// the backup folder to Git, a script reading the database — keeps working. A
// rename that fails (the two directories on different filesystems) stops the
// move, and the board stays where it was, saying why.

import 'dart:io';

/// The board's directory: Moonkan's own, under `$XDG_DATA_HOME`.
String boardDataDirectory(Map<String, String> environment) =>
    '${_dataHome(environment)}/moonkan';

/// Where the board was kept while it was the shell's alone.
String legacyBoardDirectory(Map<String, String> environment) =>
    '${_dataHome(environment)}/moonswing';

String _dataHome(Map<String, String> environment) {
  final data = environment['XDG_DATA_HOME'];
  if (data != null && data.isNotEmpty) return data;
  return '${environment['HOME'] ?? '.'}/.local/share';
}

/// The database's own files, in the order they are moved: its log and shared
/// memory before it, so the database arriving is the last step.
const List<String> _kDatabaseFiles = [
  'notes.db-wal',
  'notes.db-shm',
  'notes.db',
];

/// The board's other files, moved alongside: the old JSON board (imported or
/// not), and any database set aside as damaged, with its log.
bool _isBoardFile(String name) =>
    name == 'todo.json' ||
    name == 'todo.json.imported' ||
    name.startsWith('notes.db.damaged-');

/// What [moveBoardDirectory] came to.
typedef BoardMove = ({
  /// The directory the board is to be read from.
  String directory,

  /// Said to the user: why the board is still in [from], or null.
  String? problem,

  /// Whether this call moved it.
  bool moved,
});

/// Moves the board from [from] to [to] if it is still in [from], and answers
/// which directory to read it from. Never throws: a move that cannot be made
/// leaves the board where it was, with the reason.
BoardMove moveBoardDirectory({required String from, required String to}) {
  if (!_needsMove(from, to)) {
    return (directory: to, problem: null, moved: false);
  }
  RandomAccessFile? lock;
  try {
    Directory(to).createSync(recursive: true);
    lock = File('$to/.moving-board.lock').openSync(mode: FileMode.append);
    // Blocking: the other process is moving it, and a moment's wait is
    // shorter than reading a board that is half in each place.
    lock.lockSync(FileLock.blockingExclusive);
    if (!_needsMove(from, to)) {
      return (directory: to, problem: null, moved: false);
    }
    _moveAll(from, to);
    _leaveLinks(from, to);
    return (directory: to, problem: null, moved: true);
  } on FileSystemException catch (e) {
    final stillThere = _isFile('$from/notes.db');
    if (stillThere) _putBackLog(from, to);
    return (
      directory: stillThere ? from : to,
      problem: stillThere
          ? 'The board could not be moved from $from to $to, so it is still '
                'read from $from: ${e.message}'
                '${e.path == null ? '' : ' (${e.path})'}'
          : null,
      moved: false,
    );
  } finally {
    try {
      lock?.closeSync();
    } catch (_) {}
  }
}

/// Whether the board — its database, or what is left of a move — is still in
/// [from] and not yet in [to].
bool _needsMove(String from, String to) {
  if (_exists('$to/notes.db')) return false;
  return _kDatabaseFiles.any((name) => _isFile('$from/$name')) ||
      _isFile('$from/todo.json') ||
      _isDirectory('$from/backup');
}

void _moveAll(String from, String to) {
  // Everything but the database first: the old JSON board, damaged copies,
  // the backup folder. Each only where the new directory has nothing of that
  // name, so a second run never overwrites what a first one moved.
  for (final entity in Directory(from).listSync(followLinks: false)) {
    final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (!_isBoardFile(name) || entity is! File) continue;
    if (!_exists('$to/$name')) entity.renameSync('$to/$name');
  }
  if (_isDirectory('$from/backup') && !_exists('$to/backup')) {
    Directory('$from/backup').renameSync('$to/backup');
  }
  for (final name in _kDatabaseFiles) {
    if (_isFile('$from/$name') && !_exists('$to/$name')) {
      File('$from/$name').renameSync('$to/$name');
    }
  }
}

/// After a move that failed short of the database: its log and shared memory
/// go back beside it, or the board read from [from] would be missing every
/// commit not yet checkpointed into the file.
void _putBackLog(String from, String to) {
  for (final name in ['notes.db-wal', 'notes.db-shm']) {
    try {
      if (_isFile('$to/$name') && !_exists('$from/$name')) {
        File('$to/$name').renameSync('$from/$name');
      }
    } on FileSystemException {
      // Nothing more to try: the reason already being reported stands.
    }
  }
}

/// Links in the old directory to what moved, for anything outside the board
/// that still looks there. SQLite follows a link to the database, so its log
/// is kept beside the real file, never beside the link.
void _leaveLinks(String from, String to) {
  for (final name in ['notes.db', 'backup']) {
    if (_exists('$from/$name') || !_exists('$to/$name')) continue;
    try {
      Link('$from/$name').createSync('$to/$name');
    } on FileSystemException {
      // A convenience: the board itself never reads through it.
    }
  }
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

bool _isFile(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) ==
    FileSystemEntityType.file;

bool _isDirectory(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) ==
    FileSystemEntityType.directory;
