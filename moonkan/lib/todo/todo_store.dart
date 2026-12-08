import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import 'package:moonkan/todo/todo_backup.dart';
import 'package:moonkan/todo/todo_calendar_sync.dart';
import 'package:moonkan/todo/todo_caldav_map.dart';
import 'package:moonkan/todo/todo_checklist.dart';
import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_migration.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_standup.dart';

/// How long the watch waits after a write to the database's files before it
/// asks whether the other process committed: one read for a burst of writes.
const Duration kTodoExternalSettle = Duration(milliseconds: 150);

/// How long a burst of edits waits before the board is written. A drag is one
/// write; so is a flurry of moves across the board.
const Duration kTodoWriteDebounce = Duration(milliseconds: 300);

/// The todo board — every item, in board order — and the notes kept beside
/// it, over the SQLite database they live in.
///
/// The singleton-[ChangeNotifier] shape, because the bar button on every
/// monitor and the overlay are separate FlutterViews that all read it. The
/// board is held in memory, because every surface reads it synchronously; the
/// database ([TodoDatabase]) is where it is kept and what [search] asks.
///
/// Six things a change here has to keep true:
///
///  * **User data, not configuration.** The board is in
///    `$XDG_DATA_HOME/moonkan/notes.db` (moved there from the shell's
///    `moonswing/` on first start — `todo_migration.dart`), never `config.toml`: it is written
///    on every drag, and a config file is hand-edited and pasted into bug
///    reports. Each write is one transaction of only the rows that changed, so
///    a crash mid-write leaves the last board rather than half of this one. A
///    board saved as `todo.json` before the database is imported once and the
///    file renamed to `todo.json.imported`, never deleted.
///  * **A database it could not read is never written into.** A board that
///    failed to open or read — or an old `todo.json` that failed to parse — is
///    shown as an error with a retry, and every edit is refused until a read
///    succeeds; the alternative is replacing somebody's list with the empty one
///    this store started from.
///  * **A search sees the edit just made.** Writes are debounced, so [search]
///    writes anything pending before it asks the index.
///  * **The day turns over on a timer, and only when it matters.** Recurring
///    items make their copies and the reminder is posted at start-up and then
///    at each local midnight — but the midnight timer exists only while there
///    is a recurring or dated open item for it to act on, so a shell with no
///    board wakes for this never.
///  * **The database is never the only copy.** Every write that lands is
///    mirrored to [backupPath], a JSON file in a directory of its own (so it
///    can be a Git repository without the database in it). A database that is
///    missing is restored from that file; one that is *damaged* is renamed
///    aside — never deleted — and rebuilt from it. Nothing else is: a
///    database from a newer shell, or one the loader cannot open for want of
///    a library, is not damaged and is left alone. The file is written only
///    from a board that read cleanly, so a failed read never empties it.
///  * **Every move is recorded.** A change of column appends a [TodoMove] with
///    the wall-clock time; nothing else does, so reordering within a column is
///    not history.
///  * **Two processes share the file.** The shell and the standalone Moonkan
///    app each hold a store over the same database. A write is only the rows
///    this process changed, so the other's edits to other cards survive it;
///    the directory is watched (inotify, so an idle board wakes for nothing)
///    and a commit from the *other* connection — told from this one's own by
///    SQLite's `data_version` — writes what is pending here and reads the
///    board again. The day's duties that would double up if both ran them —
///    the recurring copies, the reminder, moving calendar cards by the clock —
///    belong to whichever process holds [keeperPath]'s lock; the other asks
///    for it again at each start of day, so it takes over when the first
///    goes.
class TodoStore extends ChangeNotifier {
  TodoStore._({
    String? directory,
    String? legacyDirectory,
    DateTime Function()? now,
    bool autoTimers = true,
    bool backups = true,
  }) : _directory = directory,
       _legacyDirectory = legacyDirectory,
       _now = now ?? DateTime.now,
       _autoTimers = autoTimers,
       _backups = backups;

  /// The board, for the process. One per process whatever it embeds: the
  /// shell's bar buttons, its overview and its sticky notes all read this
  /// one, and so does the standalone app's window.
  static final TodoStore instance = TodoStore._();

  /// A store over [directory] that a test drives by hand: no debounce timer and
  /// no midnight timer (a pending [Timer] fails the widget binding's end-of-test
  /// invariants), so call [flush] and [startOfDay] instead.
  ///
  /// [legacyDirectory] stands in for the shell's old data directory, which
  /// [load] moves the board out of into [directory].
  ///
  /// [items] starts it already loaded with that board, and no file read — a
  /// widget test's fake clock never completes real I/O. [inMemory] puts it
  /// over an in-memory database (seeded with [items]) rather than none, for a
  /// test that searches through the real index; SQLite is synchronous, so that
  /// is fake-clock-safe too.
  @visibleForTesting
  factory TodoStore.forTesting({
    String? directory,
    String? legacyDirectory,
    DateTime Function()? now,
    List<TodoItem>? items,
    List<NoteItem>? notes,
    bool inMemory = false,
  }) {
    final store = TodoStore._(
      directory: directory,
      legacyDirectory: legacyDirectory,
      now: now,
      autoTimers: false,
      // Only over a directory the test owns: a store with none would mirror
      // its board into the real data directory.
      backups: directory != null,
    );
    if (items != null || notes != null) {
      store
        .._items = List.unmodifiable(items ?? const <TodoItem>[])
        .._notes = List.unmodifiable(notes ?? const <NoteItem>[])
        .._loaded = true;
    }
    if (inMemory) {
      store._db = TodoDatabase.openInMemory();
      store._writeNow();
    }
    return store;
  }

  final String? _directory;

  /// A test's stand-in for the shell's old data directory, which [load]
  /// moves the board out of (see `todo_migration.dart`). Null for a test's
  /// store that has none; the singleton works it out from the environment.
  final String? _legacyDirectory;

  /// The directory [load] settled on, once it has: Moonkan's own, or the old
  /// one where the board could not be moved out of it.
  String? _settledDirectory;
  String? _moveProblem;
  final DateTime Function() _now;
  final bool _autoTimers;
  final bool _backups;

  /// Called after every write of the board that lands — what the task-list
  /// sync (`todo_caldav_sync.dart`) sends on from.
  VoidCallback? onBoardWritten;

  /// Called with the reminder the start of each day produces. Set by the
  /// embedding — the shell posts it to its own notification list, the
  /// standalone app to the session's notification daemon — and left unset by
  /// a test, which then posts nowhere.
  void Function(String summary, String body)? onReminder;

  List<TodoItem> _items = const [];
  List<NoteItem> _notes = const [];
  bool _loaded = false;
  bool _loading = false;
  String? _loadError;
  String? _writeError;
  bool _started = false;
  DateTime? _lastStandup;
  List<StandupSummary> _standups = const [];
  Timer? _writeTimer;
  Timer? _midnight;
  Timer? _calendarClock;

  /// The day [startOfDay] last ran for, so a wakeup can tell whether it slept
  /// through a midnight.
  DateTime? _startedDay;
  int _idCounter = 0;

  /// Null until the first [load] opens it, and again after a failed open, so
  /// [retry] reopens.
  TodoDatabase? _db;

  /// What the database holds, as of the last write that landed: the diff
  /// between these and the board is the next write.
  Map<String, TodoItem> _savedItems = const {};
  Map<String, int> _savedOrder = const {};
  Map<String, NoteItem> _savedNotes = const {};

  late final TodoBackupFile _backupFile = TodoBackupFile(backupPath);

  /// The watch on [directory] for the other process's writes, while the board
  /// is read and timers are on.
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _externalCheck;

  /// [TodoDatabase.dataVersion] as of the last read, so a change on disk is
  /// told from the echo of this process's own write.
  int? _seenDataVersion;

  /// The open lock file while this process is the keeper.
  RandomAccessFile? _keeperLock;
  bool _keeper = false;

  /// Backup writes, one after another: each waits for the last, so an older
  /// board can never land after a newer one.
  Future<void> _backupChain = Future.value();
  String? _backupError;
  DateTime? _backupSaved;
  String? _recoveryNotice;

  /// Set when the database was found damaged and could not be rebuilt — there
  /// was no backup to rebuild it from. [restore] may then set it aside.
  bool _damaged = false;

  /// The board file's directory: `$XDG_DATA_HOME/moonkan`, or wherever
  /// [load] found it. Resolved per call until then, so a test that sets
  /// `XDG_DATA_HOME` is not defeated by a value cached at start-up.
  String get directory =>
      _settledDirectory ??
      _directory ??
      boardDataDirectory(Platform.environment);

  /// Why the board is still in the shell's old data directory rather than
  /// Moonkan's own, or null. Shown until dismissed: a board read from where
  /// it used to be works, but the user is the one who can free the move.
  String? get moveProblem => _moveProblem;

  void dismissMoveProblem() {
    if (_moveProblem == null) return;
    _moveProblem = null;
    notifyListeners();
  }

  /// Moves the board out of the shell's old data directory, once, before the
  /// first read (see `todo_migration.dart`).
  void _settleDirectory() {
    if (_settledDirectory != null) return;
    final env = Platform.environment;
    final to = _directory ?? boardDataDirectory(env);
    // Only the real store moves the real directories; a test's moves only
    // what it was handed.
    final from = _directory == null && _autoTimers
        ? legacyBoardDirectory(env)
        : _legacyDirectory;
    if (from == null) {
      _settledDirectory = to;
      return;
    }
    final move = moveBoardDirectory(from: from, to: to);
    _settledDirectory = move.directory;
    _moveProblem = move.problem;
    if (move.moved) debugPrint('todo: moved the board from $from to $to');
    if (move.problem case final problem?) debugPrint('todo: $problem');
  }

  /// The database.
  String get path => '$directory/notes.db';

  /// Where the board was kept before the database, read once to import it.
  String get legacyPath => '$directory/todo.json';

  /// The lock whose holder does the day's duties (see the class comment).
  String get keeperPath => '$directory/notes.db.keeper';

  /// Whether this process makes the recurring copies, posts the reminder and
  /// moves calendar cards by the clock. Always true for a test's store, which
  /// has no other process to share with.
  bool get keeper => !_autoTimers || _keeper;

  /// The backup file, which every write that lands is mirrored to.
  String get backupPath =>
      '${todoBackupDirectory(directory)}/$kTodoBackupFileName';

  /// Why the last backup write failed, or null.
  String? get backupError => _backupError;

  /// When the backup file was last known to match the board, or null before
  /// the first write.
  DateTime? get backupSaved => _backupSaved;

  /// What happened to the database on the way in — rebuilt from the backup,
  /// or restored because it was missing — or null. Shown until dismissed,
  /// because a board that quietly came back from a backup is a board that may
  /// be missing the last few changes, and the user is the one who knows.
  String? get recoveryNotice => _recoveryNotice;

  void dismissRecoveryNotice() {
    if (_recoveryNotice == null) return;
    _recoveryNotice = null;
    notifyListeners();
  }

  /// The backup file's contents for the board as it stands, or null while the
  /// board is not [editable] — a board that did not read is never backed up,
  /// here or anywhere else.
  String? get backupContents =>
      editable ? encodeTodoBackup(_items, _notes) : null;

  /// Every item, in board order.
  List<TodoItem> get items => _items;

  /// Every note, most recently edited first.
  List<NoteItem> get notes => _notes;

  /// Whether the database has been read — successfully or not. Until then the
  /// overlay shows a loader rather than an empty board it would be lying about.
  bool get loaded => _loaded;

  /// Why the board could not be read, or null. While set, edits are refused.
  String? get loadError => _loadError;

  /// Why the last write did not land, or null. The board on screen is still the
  /// user's; it is the database that is behind.
  String? get writeError => _writeError;

  /// Whether edits are accepted: the file has been read, and read cleanly.
  bool get editable => _loaded && _loadError == null;

  DateTime get now => _now();

  /// The items in [column], top to bottom.
  List<TodoItem> itemsIn(TodoColumn column) => [
    for (final item in _items)
      if (item.column == column) item,
  ];

  TodoItem? item(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  NoteItem? note(String id) {
    for (final note in _notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  /// Open items due today or earlier — what the bar button counts.
  int get dueCount {
    final today = _now();
    return _items.where((i) => i.isDueBy(today)).length;
  }

  /// When the last standup summary was taken, or null before the first.
  DateTime? get lastStandup => _lastStandup;

  /// Every standup summary taken, newest first.
  ///
  /// Not announced to listeners, like [takeStandup]: nothing on the board
  /// renders them, and the card that does reads them when it acts.
  List<StandupSummary> get standups => _standups;

  /// The standup summary of the board since [lastStandup] (see
  /// [standupReport]), kept at the head of [standups], with now recorded as
  /// the next one's starting point. Null while the board is not [editable]: a
  /// board that did not read has nothing true to report.
  ///
  /// Both are kept in the database, so they survive a restart; a failure to
  /// write them costs only that, and the summary is still returned; only a
  /// restart would then count from the earlier summary.
  StandupSummary? takeStandup() {
    if (!editable) return null;
    final now = _now();
    final summary = StandupSummary(
      takenAt: now,
      since: _lastStandup,
      report: standupReport(_items, since: _lastStandup, now: now),
    );
    _lastStandup = now;
    var kept = summary;
    try {
      final seq = _db?.recordStandup(summary);
      if (seq != null) {
        kept = StandupSummary(
          takenAt: summary.takenAt,
          since: summary.since,
          report: summary.report,
          seq: seq,
        );
      }
    } on SqliteException catch (e) {
      debugPrint('todo: could not record the standup: ${e.message}');
    }
    _standups = List.unmodifiable([kept, ..._standups]);
    return kept;
  }

  /// [summary], one of [standups], saying [report] instead — what the user
  /// typed into it — kept in its place in [standups] and written back to the
  /// database. Null while the board is not [editable], or when [summary] is no
  /// longer kept (the other process's write replaced the list).
  ///
  /// Not announced to listeners, like [takeStandup]. A failure to write costs
  /// only the edit's surviving a restart, as a failed take does.
  StandupSummary? editStandup(StandupSummary summary, String report) {
    if (!editable) return null;
    final at = _standups.indexWhere(
      (s) => summary.seq != null ? s.seq == summary.seq : identical(s, summary),
    );
    if (at < 0) return null;
    final edited = _standups[at].withReport(report);
    if (edited.report == _standups[at].report) return _standups[at];
    _standups = List.unmodifiable([
      for (var i = 0; i < _standups.length; i++)
        i == at ? edited : _standups[i],
    ]);
    if (edited.seq case final seq?) {
      try {
        _db?.updateStandup(seq, report);
      } on SqliteException catch (e) {
        debugPrint('todo: could not save the standup: ${e.message}');
      }
    }
    return edited;
  }

  /// Reads the board, makes today's recurring copies and posts the reminder.
  /// What `main()` calls once; later calls are no-ops.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await load();
    startOfDay();
  }

  /// Opens and reads the database, importing an old `todo.json` the first
  /// time. A missing database is restored from the backup file when there is
  /// one, and is otherwise an empty board; a damaged one is rebuilt from the
  /// backup file; any other failure is [loadError], and the board on screen is
  /// left as it was.
  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      _settleDirectory();
      var db = _db;
      if (db == null) {
        final existed = await File(path).exists();
        try {
          db = _db = await _open();
          _damaged = false;
          if (!existed) await _restoreMissing(db);
        } on TodoDatabaseDamaged catch (e) {
          db = _db = await _rebuild(e.message);
        }
      }
      await _importLegacy(db);
      try {
        _readFrom(db);
      } on SqliteException catch (e) {
        if (!isDamage(e)) rethrow;
        db = _db = await _rebuild('$path is damaged: ${e.message}');
        _readFrom(db);
      }
      _loadError = null;
    } on TodoFormatException catch (e) {
      _loadError = e.message;
    } catch (e) {
      _loadError = 'Could not read $path: $e';
    } finally {
      _loading = false;
      _loaded = true;
    }
    // Mirrors a board that read (and only one that did — this checks) to the
    // backup file: a first write, or none at all when the file matches.
    _queueBackup();
    _armMidnight();
    _armCalendarClock();
    _watchForOthers();
    notifyListeners();
  }

  /// Reads everything the store holds from [db], as the board on disk now.
  void _readFrom(TodoDatabase db) {
    _seenDataVersion = db.dataVersion;
    final board = db.readAll();
    _items = List.unmodifiable(board.todos);
    _notes = List.unmodifiable(board.notes);
    _lastStandup = db.standupAt;
    _standups = List.unmodifiable(db.standups);
    _dismissedCalendarKeys = db.dismissedCalendarKeys;
    _remoteLink = db.remoteLink;
    _tombstones = List.unmodifiable(db.tombstones);
    _markSaved();
  }

  /// Watches [directory] for the other process's commits. Only with timers
  /// on: a test's store shares its file with nobody.
  void _watchForOthers() {
    if (!_autoTimers || _watch != null || !editable || _db == null) return;
    try {
      _watch = Directory(directory)
          .watch(events: FileSystemEvent.modify | FileSystemEvent.create)
          .listen((event) {
            final name = event.path.split('/').last;
            // The database, or its write-ahead log, which is where a commit
            // lands in WAL mode.
            if (name != 'notes.db' && name != 'notes.db-wal') return;
            // One read for a burst: a commit is several writes to the log.
            _externalCheck?.cancel();
            _externalCheck = Timer(kTodoExternalSettle, () {
              _externalCheck = null;
              checkForOtherWrites();
            });
          }, onError: (Object e) => debugPrint('todo: watch failed: $e'));
    } catch (e) {
      // No inotify (a full watch table): the board still works, and sees the
      // other process's edits only at its next read.
      debugPrint('todo: could not watch $directory: $e');
    }
  }

  /// Reads the board again if the other process has committed since the last
  /// read — after writing whatever is pending here, so neither side's edit is
  /// lost: each write is only the rows its process changed. A no-op when
  /// nothing on disk moved, which is every echo of this process's own write.
  ///
  /// Public for tests, which have no watch to call it.
  @visibleForTesting
  void checkForOtherWrites() {
    final db = _db;
    if (!editable || db == null || _disposed) return;
    try {
      if (db.dataVersion == _seenDataVersion) return;
      _writeNow();
      final before = (
        items: _items,
        notes: _notes,
        link: _remoteLink,
        tombstones: _tombstones,
        standups: _standups,
      );
      _readFrom(db);
      final changed =
          !listEquals(before.items, _items) ||
          !listEquals(before.notes, _notes) ||
          before.link != _remoteLink ||
          !listEquals(before.tombstones, _tombstones);
      if (!changed) {
        // A summary taken or edited in the other process is nothing the
        // board or the task list owes anything to; only the announcements
        // page, which listens, shows it.
        if (!listEquals(before.standups, _standups)) notifyListeners();
        return;
      }
      _queueBackup();
      _armMidnight();
      _armCalendarClock();
      // The other process changed the board: what it changed may be owed to
      // the task list, which only the shell sends.
      onBoardWritten?.call();
      notifyListeners();
    } on SqliteException catch (e) {
      debugPrint('todo: could not read the other process\'s changes: $e');
    }
  }

  /// Takes the keeper's lock if no other process holds it, and answers
  /// whether this process now does.
  bool _claimKeeper() {
    if (keeper) return true;
    RandomAccessFile? file;
    try {
      file = File(keeperPath).openSync(mode: FileMode.append);
      file.lockSync(FileLock.exclusive);
      _keeperLock = file;
      _keeper = true;
    } on FileSystemException {
      // Held by the other process, or the directory is not there yet.
      file?.closeSync();
    }
    return _keeper;
  }

  Future<TodoDatabase> _open() async {
    await Directory(directory).create(recursive: true);
    return TodoDatabase.open(path);
  }

  /// A database that was not there is filled from the backup file, if there
  /// is one with anything in it: the database was deleted, or this is a new
  /// machine with the backup put back from wherever the user keeps it.
  Future<void> _restoreMissing(TodoDatabase db) async {
    final ({TodoBackup backup, DateTime saved})? saved;
    try {
      saved = await _backupFile.read();
    } on TodoFormatException catch (e) {
      // Not a board: the database stays empty and the file is left as it is
      // until the first edit rewrites it — by which time the user has been
      // told.
      _recoveryNotice =
          '$path was missing, and the backup at $backupPath could not be '
          'read to restore it: ${e.message}';
      return;
    }
    if (saved == null || saved.backup.isEmpty) return;
    db.replaceAll(saved.backup.items, saved.backup.notes, at: _now());
    _recoveryNotice =
        '$path was missing, so the board was restored from the backup saved '
        '${_describeMoment(saved.saved)} (${saved.backup.summary}).';
  }

  /// Sets the damaged database aside and builds a new one from the backup
  /// file. Throws [TodoFormatException] — the board stays unreadable, and
  /// nothing is renamed — when there is no backup to build from.
  Future<TodoDatabase> _rebuild(String reason) async {
    _db?.close();
    _db = null;
    final ({TodoBackup backup, DateTime saved})? saved;
    try {
      saved = await _backupFile.read();
    } on TodoFormatException catch (e) {
      _damaged = true;
      throw TodoFormatException(
        '$reason\nThe backup at $backupPath could not be read either: '
        '${e.message}',
      );
    }
    if (saved == null) {
      _damaged = true;
      throw TodoFormatException(
        '$reason\nThere is no backup at $backupPath to rebuild it from.',
      );
    }
    final aside = await _setAside();
    final db = await _open();
    db.replaceAll(saved.backup.items, saved.backup.notes, at: _now());
    _damaged = false;
    _recoveryNotice =
        'The database could not be read ($reason). It was rebuilt from the '
        'backup saved ${_describeMoment(saved.saved)} '
        '(${saved.backup.summary}), and the damaged file was kept as $aside.';
    return db;
  }

  /// Renames the database — and its write-ahead log and shared memory, which
  /// belong to it — out of the way, and returns where it went. Never a delete:
  /// a damaged database may still hold something worth recovering by hand.
  Future<String> _setAside() async {
    final stamp = _now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final aside = '$path.damaged-$stamp';
    for (final suffix in ['', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.rename('$aside$suffix');
    }
    return aside;
  }

  /// Replaces the whole board with [backup] — a restore from the backup file
  /// after the user put an older one back.
  ///
  /// The board being replaced is saved first, beside the backup file, as
  /// `todo-before-restore-<time>.json`, and that path is returned (null when
  /// the board was empty). Works on a board that did not read only when the
  /// reason was damage: a database from a newer shell is not this one's to
  /// replace. Throws [TodoFormatException] when it cannot be done.
  Future<String?> restore(TodoBackup backup) async {
    if (!editable && !_damaged) {
      throw TodoFormatException(
        _loadError ?? 'The board has not been read yet.',
      );
    }
    _writeNow();
    final kept = await _keepBeforeReplacing();
    var db = _db;
    if (db == null && _damaged) {
      try {
        await _setAside();
        db = _db = await _open();
      } on TodoFormatException {
        rethrow;
      } catch (e) {
        throw TodoFormatException('Could not make a new database: $e');
      }
    }
    try {
      // No database and not damaged is a test's store, held in memory only.
      db?.replaceAll(backup.items, backup.notes, at: _now());
    } catch (e) {
      throw TodoFormatException('Could not write the restored board: $e');
    }
    _damaged = false;
    _items = List.unmodifiable(backup.items);
    _notes = List.unmodifiable(backup.notes);
    _markSaved();
    _loadError = null;
    _writeError = null;
    _recoveryNotice = null;
    _loaded = true;
    _queueBackup();
    _armMidnight();
    _armCalendarClock();
    notifyListeners();
    await _backupChain;
    return kept;
  }

  /// Saves the board as it is beside the backup file, as
  /// `todo-before-restore-<time>.json`, before something replaces it, and
  /// returns where — or null when there was nothing to keep. Throws
  /// [TodoFormatException] when the copy could not be made, so nothing is
  /// replaced without one.
  Future<String?> _keepBeforeReplacing() async {
    if (!editable || (_items.isEmpty && _notes.isEmpty)) return null;
    final stamp = _now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[:.]'),
      '-',
    );
    final kept =
        '${todoBackupDirectory(directory)}/todo-before-restore-$stamp.json';
    try {
      await TodoBackupFile(kept).write(encodeTodoBackup(_items, _notes));
    } on FileSystemException catch (e) {
      throw TodoFormatException(
        'The board was not replaced, because a copy of it could not be '
        'saved first: ${e.message}',
      );
    }
    return kept;
  }

  /// The backup file as it is on disk — for a restore from it, after the user
  /// has put back a copy they kept.
  Future<({TodoBackup backup, DateTime saved})?> readBackupFile() =>
      _backupFile.read();

  /// Mirrors the board to the backup file, after whatever backup write is
  /// already under way.
  void _queueBackup() {
    if (!_backups || !editable) return;
    final contents = encodeTodoBackup(_items, _notes);
    _backupChain = _backupChain.then((_) => _writeBackup(contents));
  }

  Future<void> _writeBackup(String contents) async {
    String? error;
    var wrote = false;
    try {
      wrote = await _backupFile.write(contents);
      if (wrote) {
        _backupSaved = _now();
      } else {
        _backupSaved ??= await _backupFile.lastModified();
      }
    } catch (e) {
      error = 'Could not write the backup to $backupPath: $e';
    }
    final changed = error != _backupError || wrote;
    _backupError = error;
    if (changed && !_disposed) notifyListeners();
  }

  /// Imports the board a shell from before the database saved as `todo.json`,
  /// once. The file is renamed rather than deleted, and the database records
  /// the import, so a file put back is not imported twice. One that will not
  /// parse throws, which refuses edits exactly as an unreadable board always
  /// has — an empty board with the old one sitting unread beside it is how the
  /// old one gets forgotten.
  Future<void> _importLegacy(TodoDatabase db) async {
    if (db.importedJson) return;
    final file = File(legacyPath);
    if (!await file.exists()) return;
    final items = decodeTodoFile(await file.readAsString());
    db.importJson(items, at: _now());
    try {
      await file.rename('$legacyPath.imported');
    } catch (_) {
      // Harmless: the import is recorded in the database either way.
    }
  }

  /// Reads the database again after a failure, and — if it now reads — runs the
  /// start of the day that failure skipped.
  Future<void> retry() async {
    final wasBroken = _loadError != null;
    await load();
    if (wasBroken && _loadError == null) startOfDay(remind: false);
    if (_writeError != null && editable) _scheduleWrite();
  }

  /// Makes any recurring copies owed today and, when [remind], posts what is due.
  ///
  /// Public for tests, which step [now] rather than waiting for midnight.
  @visibleForTesting
  void startOfDay({bool remind = true}) {
    if (!editable) return;
    final now = _now();
    _startedDay = dateOnly(now);
    // The other process holds the duties: its copies and its reminder reach
    // this board through the file.
    if (!_claimKeeper()) {
      _armMidnight();
      _armCalendarClock();
      notifyListeners();
      return;
    }
    final spawned = spawnRecurring(_items, now, _newId, now: now);
    if (spawned != null) {
      _items = List.unmodifiable(spawned);
      _scheduleWrite();
    }
    _advanceCalendarCards();
    if (remind) {
      final reminder = dueReminder(_items, now);
      if (reminder != null) onReminder?.call(reminder.summary, reminder.body);
    }
    _armMidnight();
    _armCalendarClock();
    // Also on a quiet day: the date moved, so the bar's due count may have.
    notifyListeners();
  }

  /// A card or note id: the time, this store's own tag, and a count. The tag
  /// is what keeps two processes writing to one database — the shell and the
  /// standalone app, each counting from one — from minting the same id in the
  /// same microsecond.
  String _newId() {
    _idCounter++;
    return '${_now().microsecondsSinceEpoch.toRadixString(36)}'
        '-$_idTag${_idCounter.toRadixString(36)}';
  }

  late final String _idTag =
      '${(pid ^ Random().nextInt(1 << 16)).toRadixString(36)}.';

  /// Creates an item at the top of [column] and returns its id, or null when
  /// the board is not [editable].
  String? add(
    TodoColumn column, {
    required String title,
    String body = '',
    DateTime? due,
    TodoRecurrence? recurrence,
  }) {
    if (!editable) return null;
    final now = _now();
    final item = TodoItem(
      id: _newId(),
      title: title,
      body: body,
      column: column,
      created: now,
      due: due == null ? null : dateOnly(due),
      recurrence: recurrence,
      history: [TodoMove(from: null, to: column, at: now)],
    );
    final next = [..._items];
    final firstInColumn = next.indexWhere((i) => i.column == column);
    next.insert(firstInColumn < 0 ? next.length : firstInColumn, item);
    _commit(next);
    return item.id;
  }

  /// Replaces the editable fields of [id]. A different [column] is a move, and
  /// is recorded as one.
  void update(
    String id, {
    required String title,
    required String body,
    required TodoColumn column,
    required DateTime? due,
    required TodoRecurrence? recurrence,
  }) {
    final current = item(id);
    if (!editable || current == null) return;
    final edited = current.copyWith(
      title: title,
      body: body,
      due: due == null ? null : dateOnly(due),
      recurrence: recurrence,
    );
    if (column == current.column) {
      _commit([for (final i in _items) i.id == id ? edited : i]);
      return;
    }
    // A column change from the editor lands at the top of its new column, the
    // way a new item does.
    _moveItem(edited, column, beforeId: _firstIdIn(column));
  }

  /// Ticks (or unticks) step [index] of [id]'s checklist, which is a line of
  /// its body (see `todo_checklist.dart`), so the tick is an edit to the notes
  /// and goes to the task list as one. Nothing else about the card moves:
  /// finishing the last step is not finishing the card, which is still the
  /// user's to drag to Finished.
  void setChecked(String id, int index, {required bool done}) {
    final current = item(id);
    if (!editable || current == null) return;
    final body = setCheckedInBody(current.body, index, done: done);
    if (body == null || body == current.body) return;
    _commit([for (final i in _items) i.id == id ? i.copyWith(body: body) : i]);
  }

  /// Moves [id] into [column], just above [beforeId] — or to the bottom of the
  /// column when that is null or not in it. A change of column is recorded
  /// with the time; a reorder within one is not.
  void move(String id, TodoColumn column, {String? beforeId}) {
    final current = item(id);
    if (!editable || current == null || beforeId == id) return;
    _moveItem(current, column, beforeId: beforeId);
  }

  void _moveItem(TodoItem current, TodoColumn column, {String? beforeId}) {
    final moved = column == current.column
        ? current
        : current.copyWith(
            column: column,
            history: [
              ...current.history,
              TodoMove(from: current.column, to: column, at: _now()),
            ],
            // A calendar card the user has moved is theirs from now on: the
            // sync stops following the clock for it.
            external: current.external?.copyWith(manual: true),
          );
    final next = [
      for (final i in _items)
        if (i.id != current.id) i,
    ];
    var at = beforeId == null
        ? -1
        : next.indexWhere((i) => i.id == beforeId && i.column == column);
    if (at < 0) {
      // The bottom of the column: after its last item, or at the end.
      final last = next.lastIndexWhere((i) => i.column == column);
      at = last < 0 ? next.length : last + 1;
    }
    next.insert(at, moved);
    // A drop back where it started changes nothing and is not a write.
    if (listEquals(next, _items)) return;
    _commit(next);
  }

  String? _firstIdIn(TodoColumn column) {
    for (final i in _items) {
      if (i.column == column) return i.id;
    }
    return null;
  }

  void delete(String id) {
    final current = item(id);
    if (!editable || current == null) return;
    if (current.external case final e?) _dismissCalendarKey(e.key);
    if (current.remote case final r? when _remoteLink != null) {
      _addTombstone((href: r.href, etag: r.etag));
    }
    _commit([
      for (final i in _items)
        if (i.id != id) i,
    ]);
  }

  // --- calendar cards -----------------------------------------------------

  /// The calendar events whose cards the user deleted, so the sync does not put
  /// them straight back. Kept in the database's `meta` table.
  Set<String> _dismissedCalendarKeys = <String>{};

  /// How many dismissals are remembered. A meeting is only ever re-made on
  /// the day it happens, so the recent ones are all that matter.
  static const int _kMaxDismissed = 200;

  void _dismissCalendarKey(String key) {
    final keys = [..._dismissedCalendarKeys.where((k) => k != key), key];
    _dismissedCalendarKeys = keys
        .skip(keys.length > _kMaxDismissed ? keys.length - _kMaxDismissed : 0)
        .toSet();
    try {
      _db?.recordDismissedCalendarKeys(_dismissedCalendarKeys);
    } on SqliteException catch (e) {
      debugPrint('todo: could not record a dismissed event: ${e.message}');
    }
  }

  /// Brings the board's calendar cards in line with [sources], the synced
  /// calendars' timed events on [day] (see [syncCalendarCards]). A no-op
  /// while the board is not [editable], and not a write when nothing moved.
  ///
  /// [answersFor] says, by a card's key, whether [sources] is the whole
  /// answer for the calendar it came from — only then is a card with no
  /// event abandoned. Null answers for every card.
  void applyCalendarSync(
    List<CalendarCardSource> sources, {
    required DateTime day,
    bool Function(String key)? answersFor,
  }) {
    if (!editable) return;
    final next = syncCalendarCards(
      _items,
      sources,
      day: day,
      now: _now(),
      newId: _newId,
      dismissed: _dismissedCalendarKeys,
      answersFor: answersFor,
    );
    if (next != null) _commit(next);
  }

  /// Catches up after the machine slept: Dart's timers run on the monotonic
  /// clock, which stops during a suspend, so a meeting that started or ended
  /// while the lid was shut would otherwise move only once the timer's own
  /// time had passed *awake*. A night slept through is the next day's start.
  void resumed() {
    if (!editable) return;
    _midnight?.cancel();
    _midnight = null;
    if (_startedDay != dateOnly(_now())) {
      startOfDay();
    } else {
      _advanceCalendarCards();
      _armMidnight();
      _armCalendarClock();
    }
  }

  /// Moves calendar cards by the times recorded on them (see
  /// [advanceCalendarCards]) — what keeps them moving before the calendar has
  /// answered, while it cannot, and with no account signed in at all.
  void _advanceCalendarCards() {
    if (!editable || !keeper) return;
    final next = advanceCalendarCards(_items, _now());
    if (next != null) _commit(next);
  }

  /// One timer, to just past the next start or end of a card still following
  /// the clock, and none while no card is.
  void _armCalendarClock() {
    _calendarClock?.cancel();
    _calendarClock = null;
    if (!_autoTimers || !editable || !keeper) return;
    final now = _now();
    final next = nextCalendarCardBoundary(_items, now);
    if (next == null) return;
    // A second past the boundary, so the comparison on waking lands after it.
    _calendarClock = Timer(
      next.difference(now) + const Duration(seconds: 1),
      () {
        _calendarClock = null;
        _advanceCalendarCards();
        _armCalendarClock();
      },
    );
  }

  // --- the synced task list ----------------------------------------------

  TodoRemoteLink? _remoteLink;
  List<TodoTombstone> _tombstones = const [];

  /// The CalDAV task list the board syncs with, or null. Kept in the database,
  /// with the board, because the cards' [TodoRemote] records mean something
  /// only against it.
  TodoRemoteLink? get remoteLink => _remoteLink;

  /// Tasks deleted here whose delete the server has not had yet.
  List<TodoTombstone> get tombstones => _tombstones;

  /// A fresh card id, for a card a sync makes.
  String newCardId() => _newId();

  /// Links the board to [link], or unlinks it when null. Either way every
  /// card forgets the task it was — a record means something only against the
  /// list it came from — and the owed deletes are dropped.
  ///
  /// With [replaceLocal], every card that would be synced is removed first,
  /// so the board becomes the list; the board as it was is saved beside the
  /// backup file, and that path returned, as a restore does. Throws
  /// [TodoFormatException] when the board is not [editable] or that copy
  /// could not be made.
  Future<String?> linkRemote(
    TodoRemoteLink? link, {
    bool replaceLocal = false,
  }) async {
    if (!editable) {
      throw TodoFormatException(
        _loadError ?? 'The board has not been read yet.',
      );
    }
    _writeNow();
    final kept = replaceLocal ? await _keepBeforeReplacing() : null;
    final next = [
      for (final i in _items)
        if (!(replaceLocal && isSyncedCard(i)))
          i.remote == null ? i : i.copyWith(remote: null),
    ];
    _remoteLink = link;
    _tombstones = const [];
    try {
      _db?.recordRemoteLink(link);
      _db?.clearTombstones();
    } on SqliteException catch (e) {
      debugPrint('todo: could not record the task list: ${e.message}');
    }
    if (listEquals(next, _items)) {
      notifyListeners();
    } else {
      _commit(next);
    }
    return kept;
  }

  /// Records how far the last sync of [remoteLink] got. Not announced:
  /// nothing on the board renders it.
  void recordChangeToken(String? token) {
    final link = _remoteLink;
    if (link == null || link.changeToken == token) return;
    _remoteLink = link.copyWith(changeToken: token);
    try {
      _db?.recordRemoteLink(_remoteLink);
    } on SqliteException catch (e) {
      debugPrint('todo: could not record the sync: ${e.message}');
    }
  }

  void _addTombstone(TodoTombstone tombstone) {
    _tombstones = List.unmodifiable([
      for (final t in _tombstones)
        if (t.href != tombstone.href) t,
      tombstone,
    ]);
    try {
      _db?.recordTombstones(add: [tombstone]);
    } on SqliteException catch (e) {
      debugPrint('todo: could not record a deleted task: ${e.message}');
    }
  }

  /// Drops the tombstones for [hrefs]: the server has had the delete, or has
  /// a newer version the delete should not win over.
  void forgetTombstones(Iterable<String> hrefs) {
    final gone = hrefs.toSet();
    if (gone.isEmpty) return;
    _tombstones = List.unmodifiable(
      _tombstones.where((t) => !gone.contains(t.href)),
    );
    try {
      _db?.recordTombstones(remove: gone);
    } on SqliteException catch (e) {
      debugPrint('todo: could not record a sent delete: ${e.message}');
    }
  }

  /// Records that the server now has card [id] as [record], whatever has
  /// happened to the card's fields since the write was sent — a field edited
  /// meanwhile simply differs from [record] and goes on the next sync. A card
  /// deleted meanwhile is owed a delete of the task just written.
  void recordRemote(String id, TodoRemote record) {
    if (!editable) return;
    final current = item(id);
    if (current == null) {
      if (_remoteLink != null) {
        _addTombstone((href: record.href, etag: record.etag));
      }
      return;
    }
    if (current.remote == record) return;
    _commit([
      for (final i in _items) i.id == id ? i.copyWith(remote: record) : i,
    ]);
  }

  /// Applies what a pull found (see [planPull]). A card is only replaced or
  /// removed if it is still the version the plan was made from: an edit made
  /// while the server was answering wins, and is merged on the next sync.
  /// A card whose column changed goes to the top of its new column, the way
  /// a move from the editor does.
  void applyRemotePull(TodoPull pull) {
    if (!editable || pull.isEmpty) return;
    var next = [..._items];
    for (final (:was, next: replacement) in pull.changed) {
      final at = next.indexWhere((i) => i.id == was.id);
      if (at < 0 || next[at] != was) continue;
      if (replacement.column == was.column) {
        next[at] = replacement;
        continue;
      }
      next.removeAt(at);
      final first = next.indexWhere((i) => i.column == replacement.column);
      next.insert(first < 0 ? next.length : first, replacement);
    }
    final removed = {for (final r in pull.removed) r.id: r};
    next = [
      for (final i in next)
        if (removed[i.id] != i) i,
    ];
    for (final card in pull.added) {
      if (next.any((i) => i.id == card.id)) continue;
      final first = next.indexWhere((i) => i.column == card.column);
      next.insert(first < 0 ? next.length : first, card);
    }
    if (listEquals(next, _items)) return;
    _commit(next);
  }

  /// Creates a note and returns its id, or null when the store is not
  /// [editable]. Notes share the board's database and its search index, and
  /// have no column: they are text to be found again, not work to be done.
  String? addNote({
    String title = '',
    required String body,
    NotePlacement placement = const NotePlacement(),
  }) {
    if (!editable) return null;
    final now = _now();
    final note = NoteItem(
      id: _newId(),
      title: title,
      body: body,
      created: now,
      updated: now,
      placement: placement,
    );
    _commitNotes([note, ..._notes]);
    return note.id;
  }

  /// Replaces a note's text; the note moves to the front, as the most
  /// recently edited. Unchanged text is not a write.
  void updateNote(String id, {required String title, required String body}) {
    final current = note(id);
    if (!editable || current == null) return;
    if (current.title == title && current.body == body) return;
    final edited = current.copyWith(title: title, body: body, updated: _now());
    _commitNotes([
      edited,
      for (final n in _notes)
        if (n.id != id) n,
    ]);
  }

  /// Moves, recolours or resizes a note — [dx]/[dy] from the overview
  /// panel's centre. Not an edit: [NoteItem.updated] and the order the notes
  /// are drawn in stay as they were. An unchanged placement is not a write.
  void restyleNote(
    String id, {
    double? dx,
    double? dy,
    StickyColor? color,
    StickySize? size,
  }) {
    assert((dx == null) == (dy == null));
    final current = note(id);
    if (!editable || current == null) return;
    final placement = current.placement.copyWith(
      dx: dx,
      dy: dy,
      color: color,
      size: size,
    );
    if (placement == current.placement) return;
    _commitNotes([
      for (final n in _notes) n.id == id ? n.copyWith(placement: placement) : n,
    ]);
  }

  void deleteNote(String id) {
    if (!editable || note(id) == null) return;
    _commitNotes([
      for (final n in _notes)
        if (n.id != id) n,
    ]);
  }

  /// What matches [query] — cards and notes, or only [kind] — best first.
  ///
  /// Every whitespace-separated term has to appear somewhere in the title or
  /// body, in any case; see [TodoDatabase.search]. With no database to ask (a
  /// test's store, or one whose last write failed and so is behind the board)
  /// the same rule is applied to what is in memory, in board order.
  List<SearchHit> search(String query, {EntryKind? kind}) {
    final terms = searchTerms(query);
    if (terms.isEmpty) return const [];
    // Whatever is pending goes first — a diff, so with nothing pending it
    // costs a comparison and no write.
    _writeNow();
    final db = _db;
    if (db != null && editable && _writeError == null) {
      try {
        return db.search(query, kind: kind);
      } catch (_) {
        // The index is a way of asking, not the only one: fall through.
      }
    }
    return [
      if (kind != EntryKind.note)
        for (final i in _items)
          if (entryMatches(i.title, i.body, terms))
            (id: i.id, kind: EntryKind.todo),
      if (kind != EntryKind.todo)
        for (final n in _notes)
          if (entryMatches(n.title, n.body, terms))
            (id: n.id, kind: EntryKind.note),
    ];
  }

  void _commit(List<TodoItem> next) {
    _items = List.unmodifiable(next);
    _armMidnight();
    _armCalendarClock();
    _scheduleWrite();
    notifyListeners();
  }

  void _commitNotes(List<NoteItem> next) {
    _notes = List.unmodifiable(next);
    _scheduleWrite();
    notifyListeners();
  }

  void _scheduleWrite() {
    if (!_autoTimers) return;
    _writeTimer?.cancel();
    _writeTimer = Timer(kTodoWriteDebounce, () {
      _writeTimer = null;
      unawaited(flush());
    });
  }

  /// Writes the board now. A `Future` for the callers that await it; SQLite
  /// is synchronous, so the database write has landed (or failed) when this
  /// is called, and the backup file's when it completes.
  Future<void> flush() {
    _writeNow();
    return _backupChain;
  }

  /// Writes what changed since the last write that landed, in one transaction.
  /// A write that fails leaves the saved snapshot where it was, so the next
  /// one carries this one's changes too.
  void _writeNow() {
    _writeTimer?.cancel();
    _writeTimer = null;
    final db = _db;
    if (!editable || db == null) return;
    String? error;
    final changes = _diff();
    if (!changes.isEmpty) {
      try {
        db.apply(changes, at: _now());
        _markSaved();
        _queueBackup();
        onBoardWritten?.call();
      } catch (e) {
        error = 'Could not save $path: $e';
      }
    }
    if (error == _writeError) return;
    _writeError = error;
    notifyListeners();
  }

  TodoChanges _diff() {
    final todos = <({TodoItem item, int position})>[];
    final positions = <({String id, int position})>[];
    final notes = <NoteItem>[];
    final live = <String>{};
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      live.add(item.id);
      if (_savedItems[item.id] != item) {
        todos.add((item: item, position: i));
      } else if (_savedOrder[item.id] != i) {
        positions.add((id: item.id, position: i));
      }
    }
    for (final note in _notes) {
      live.add(note.id);
      if (_savedNotes[note.id] != note) notes.add(note);
    }
    return TodoChanges(
      todos: todos,
      positions: positions,
      notes: notes,
      deletes: [
        for (final id in _savedItems.keys)
          if (!live.contains(id)) id,
        for (final id in _savedNotes.keys)
          if (!live.contains(id)) id,
      ],
    );
  }

  void _markSaved() {
    _savedItems = {for (final i in _items) i.id: i};
    _savedOrder = {for (var i = 0; i < _items.length; i++) _items[i].id: i};
    _savedNotes = {for (final n in _notes) n.id: n};
  }

  /// One timer, to just past the next local midnight, and only while the
  /// board has something the date changes: a recurring item, or an open item
  /// with a due date.
  void _armMidnight() {
    final wanted =
        _autoTimers &&
        editable &&
        _items.any(
          (i) => i.recurrence != null || (i.column.isOpen && i.due != null),
        );
    if (!wanted) {
      _midnight?.cancel();
      _midnight = null;
      return;
    }
    if (_midnight != null) return;
    final now = _now();
    // A second past midnight, measured as a calendar step rather than
    // `Duration(days: 1)` so a daylight-saving night still lands on it.
    final wake = addDays(dateOnly(now), 1).add(const Duration(seconds: 1));
    _midnight = Timer(wake.difference(now), () {
      _midnight = null;
      startOfDay();
    });
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    // A pending edit is written rather than dropped.
    if (_writeTimer != null) _writeNow();
    _writeTimer?.cancel();
    _midnight?.cancel();
    _calendarClock?.cancel();
    _externalCheck?.cancel();
    unawaited(_watch?.cancel());
    _watch = null;
    _db?.close();
    _db = null;
    // Closing the file releases the lock, for the other process to take at
    // its next start of day.
    _keeperLock?.closeSync();
    _keeperLock = null;
    _keeper = false;
    super.dispose();
  }
}

/// "at 14:05 on 2026-09-24", for the recovery notice.
String _describeMoment(DateTime moment) {
  final local = moment.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'at ${two(local.hour)}:${two(local.minute)} on ${formatDate(local)}';
}
