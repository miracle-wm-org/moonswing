// The events of the calendars read from files, for the whole shell.
//
// `GoogleCalendarStore`'s shape with a disk where the network was: one reader
// for the machine however many surfaces show events and none while nothing
// does, a lease names the window of time its holder shows, and each file is
// handed to whichever of the Calendar tab ([eventsOn]) and the todo board
// ([todoEventsOn]) its `[[calendar.files]]` entry switches on.
//
// Three things differ, each because it is a file:
//
//  * **Nothing is read on this isolate.** A calendar exported with ten years
//    in it is megabytes to parse and every repeating event in it is expanded
//    here, so the read, the parse and the expansion are one background
//    isolate's work and only the window's events come back.
//  * **A wider span than was asked for is read**, so paging a month either
//    way is answered from what is in hand rather than by another isolate.
//  * **There is no poll.** The files' directories are watched (inotify) while
//    anything holds a lease, and a file that changes — re-imported from
//    Settings, or rewritten by whatever program keeps it — is read again
//    then. An idle shell with a calendar file wakes for it exactly never.
//
// Each file fails on its own and keeps its last good answer on screen with
// the reason beside it, named, as the other calendar stores do.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:moonswing_core/accounts/calendar_event_source.dart';
import 'package:moonswing_core/caldav/ical_timezone.dart';
import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_reader.dart';
import 'package:moonswing_core/google/google_api.dart';

/// A consumer's hold on the store: a window of time it wants events for.
class CalendarFileLease {
  CalendarFileLease._(this._store, this._from, this._to);

  final CalendarFileStore _store;
  DateTime _from;
  DateTime _to;
  bool _released = false;

  DateTime get from => _from;
  DateTime get to => _to;

  /// Moves the window. A window the last read does not cover is read now.
  void update(DateTime from, DateTime to) {
    if (_released || (from == _from && to == _to)) return;
    _from = from;
    _to = to;
    // Scheduled rather than run: a window moves from inside a build, and a
    // read starting publishes synchronously.
    scheduleMicrotask(_store._windowsChanged);
  }

  void release() {
    if (_released) return;
    _released = true;
    _store._release(this);
  }
}

/// Reads the files of a request. The store's own runs [loadCalendarFiles] on
/// a background isolate; a test hands in one that answers in place.
typedef CalendarFilesLoader =
    Future<List<CalendarFileResult>> Function(CalendarFilesRequest request);

Future<List<CalendarFileResult>> _loadInBackground(
  CalendarFilesRequest request,
) => compute(loadCalendarFiles, request);

/// How far either side of the leased span a read reaches.
const Duration _kReadAhead = Duration(days: 62);

/// The events of `[[calendar.files]]`, and the reads behind them.
class CalendarFileStore extends ChangeNotifier implements CalendarEventSource {
  CalendarFileStore._({
    CalendarFilesLoader? loader,
    bool watchFiles = true,
    this.zone,
  }) : _loader = loader ?? _loadInBackground,
       _watchFiles = watchFiles;

  static final CalendarFileStore instance = CalendarFileStore._();

  /// A detached store. [loader] defaults to reading in place, since a widget
  /// test's fake clock never sees another isolate answer; [watchFiles] false
  /// leaves the directories unwatched.
  @visibleForTesting
  factory CalendarFileStore.forTesting({
    List<CalendarFileConfig> files = const [],
    CalendarFilesLoader? loader,
    bool watchFiles = false,
    ZoneConverter? zone,
  }) {
    final store = CalendarFileStore._(
      loader: loader ?? (request) async => loadCalendarFiles(request),
      watchFiles: watchFiles,
      zone: zone,
    );
    store._files = List.unmodifiable(files);
    return store;
  }

  final CalendarFilesLoader _loader;
  final bool _watchFiles;

  /// How a time written with a `TZID` becomes local time. Set at start-up to
  /// the IANA database's, and sent to the reading isolate, so a top-level
  /// function; null reads every such time by the file's own `VTIMEZONE`, or
  /// as local.
  ZoneConverter? zone;

  // --- configuration -------------------------------------------------------

  List<CalendarFileConfig> _files = const [];

  /// The `[[calendar.files]]` entries, in document order.
  List<CalendarFileConfig> get files => _files;

  /// Whether any file is drawn on the Calendar tab.
  bool get active => _files.any((f) => f.showInCalendar);

  /// Whether any file's meetings go to the todo board.
  bool get syncing => _files.any((f) => f.todoSync);

  /// Applies [files]. A file gone from the list, or switched off, leaves the
  /// screen at once; one moved between the tab and the board changes hands
  /// at once, since its events are already here; a new one is read now.
  void configure(List<CalendarFileConfig> files) {
    if (listEquals(_files, files)) return;
    _files = List.unmodifiable(files);
    final used = {
      for (final f in files)
        if (f.used) f.id,
    };
    _byFile.removeWhere((id, _) => !used.contains(id));
    _failed.removeWhere((id, _) => !used.contains(id));
    _rebuildEvents();
    if (used.any((id) => !_byFile.containsKey(id))) {
      _fetched = null;
      if (_leases.isNotEmpty) unawaited(refresh());
    }
    _syncWatches();
    // The signature carries every switch, so a consumer hears of one once.
    _publish();
  }

  CalendarFileConfig? _fileOf(GoogleEvent event) {
    for (final f in _files) {
      if (f.id == event.calendarId) return f;
    }
    return null;
  }

  // --- published state -----------------------------------------------------

  List<GoogleEvent> _events = const [];
  List<GoogleEvent> _shown = const [];
  List<GoogleEvent> _todo = const [];

  /// Every occurrence read, in start order, whatever its file is for.
  List<GoogleEvent> get events => _events;

  /// The events the Calendar tab shows on [day].
  @override
  List<GoogleEvent> eventsOn(DateTime day) => _on(_shown, day);

  /// The events the todo board takes on [day].
  List<GoogleEvent> todoEventsOn(DateTime day) => _on(_todo, day);

  static List<GoogleEvent> _on(List<GoogleEvent> events, DateTime day) {
    final midnight = DateTime(day.year, day.month, day.day);
    return events.where((e) => !e.cancelled && e.overlapsDay(midnight)).toList()
      ..sort(compareEventsForDay);
  }

  @override
  bool hasEventsOn(DateTime day) {
    final midnight = DateTime(day.year, day.month, day.day);
    return _shown.any((e) => !e.cancelled && e.overlapsDay(midnight));
  }

  /// A file's events name `file:` and its path as their calendar.
  @override
  bool owns(GoogleEvent event) => event.calendarId.startsWith('file:');

  @override
  String? colorOf(GoogleEvent event) => event.color ?? _fileOf(event)?.color;

  @override
  String calendarLabelOf(GoogleEvent event) =>
      _fileOf(event)?.label ?? event.calendarId;

  bool _loading = false;

  @override
  bool get loading => _loading;

  /// Why each file that failed on the last read did, by calendar id.
  final Map<String, String> _failed = {};

  /// Why [file] could not be read on the last attempt, or empty.
  String errorOf(CalendarFileConfig file) => _failed[file.id] ?? '';

  /// One line per file that failed, named by its calendar.
  @override
  String get error => [
    for (final f in _files)
      if (_failed[f.id] case final reason?) '${f.label}: $reason',
  ].join('\n');

  /// The span the last read with no failure answered for.
  ({DateTime from, DateTime to})? _fetched;

  /// Whether the last read answered for all of [from]–[to], every file
  /// included. The todo sync abandons cards whose events are missing, so it
  /// must know the list in hand is a whole answer rather than an absent one.
  bool covers(DateTime from, DateTime to) {
    final fetched = _fetched;
    return fetched != null &&
        !fetched.from.isAfter(from) &&
        !fetched.to.isBefore(to);
  }

  String get _signature {
    final buffer = StringBuffer()
      ..write(_loading)
      ..write('|')
      ..write(error)
      ..write('|')
      ..write(_fetched?.from)
      ..write(_fetched?.to);
    for (final f in _files) {
      buffer
        ..write('|')
        ..write(f.id)
        ..write(f.label)
        ..write(f.color)
        ..write(f.showInCalendar)
        ..write(f.todoSync);
    }
    for (final e in _events) {
      buffer
        ..write('|')
        ..write(e.key)
        ..write(e.hashCode);
    }
    return buffer.toString();
  }

  String _published = '';

  void _publish() {
    final signature = _signature;
    if (signature == _published) return;
    _published = signature;
    notifyListeners();
  }

  // --- leases --------------------------------------------------------------

  final List<CalendarFileLease> _leases = [];

  /// Takes a lease on [from]–[to]. The first lease reads the files again —
  /// nothing watched them while nobody held one — and so does a window the
  /// last read does not cover. Never notifies synchronously, since it runs
  /// inside the acquirer's `initState`.
  CalendarFileLease acquire(DateTime from, DateTime to) {
    final lease = CalendarFileLease._(this, from, to);
    if (_leases.isEmpty) _fetched = null;
    _leases.add(lease);
    scheduleMicrotask(() {
      _syncWatches();
      _windowsChanged();
    });
    return lease;
  }

  void _release(CalendarFileLease lease) {
    _leases.remove(lease);
    if (_leases.isEmpty) _syncWatches();
  }

  @visibleForTesting
  int get leaseCount => _leases.length;

  @visibleForTesting
  bool get watching => _watches.isNotEmpty;

  ({DateTime from, DateTime to})? get _wanted {
    if (_leases.isEmpty) return null;
    var from = _leases.first.from;
    var to = _leases.first.to;
    for (final lease in _leases.skip(1)) {
      if (lease.from.isBefore(from)) from = lease.from;
      if (lease.to.isAfter(to)) to = lease.to;
    }
    return (from: from, to: to);
  }

  void _windowsChanged() {
    final wanted = _wanted;
    if (wanted == null) return;
    if (!covers(wanted.from, wanted.to)) unawaited(refresh());
  }

  // --- reading -------------------------------------------------------------

  bool _readInFlight = false;
  bool _reread = false;

  /// The last good answer per file, by calendar id, so one that fails keeps
  /// its events on screen while the others move on.
  final Map<String, List<GoogleEvent>> _byFile = {};

  void _rebuildEvents() {
    List<GoogleEvent> collect(bool Function(CalendarFileConfig) wanted) =>
        List.unmodifiable(
          <GoogleEvent>[
            for (final f in _files)
              if (wanted(f)) ...?_byFile[f.id],
          ]..sort((a, b) => a.start.compareTo(b.start)),
        );
    _events = collect((f) => f.used);
    _shown = collect((f) => f.showInCalendar);
    _todo = collect((f) => f.todoSync);
  }

  /// Reads the files for the leased span now. Public because a failure offers
  /// a retry: a file comes back and nothing may have been watching.
  @override
  Future<void> refresh() async {
    final wanted = _wanted;
    if (wanted == null) return;
    if (_readInFlight) {
      // A window moved, or a file changed, mid-read: read again after it.
      _reread = true;
      return;
    }
    final files = [
      for (final f in _files)
        if (f.used) f,
    ];
    final span = (
      from: wanted.from.subtract(_kReadAhead),
      to: wanted.to.add(_kReadAhead),
    );
    if (files.isEmpty) {
      _fetched = span;
      _publish();
      return;
    }
    _readInFlight = true;
    if (_fetched == null && _events.isEmpty) _loading = true;
    _publish();
    try {
      List<CalendarFileResult> results;
      try {
        results = await _loader(
          CalendarFilesRequest(
            files: [for (final f in files) (id: f.id, path: f.resolvedPath)],
            from: span.from,
            to: span.to,
            zone: zone,
          ),
        );
      } catch (e) {
        debugPrint('calendar files: read failed: $e');
        results = [
          for (final _ in files)
            (events: null, error: 'Could not read the file'),
        ];
      }
      // Answered for a list since changed: the next read is the one.
      if (!listEquals(files, [
        for (final f in _files)
          if (f.used) f,
      ])) {
        _reread = true;
      } else {
        _failed.clear();
        for (var i = 0; i < files.length; i++) {
          final id = files[i].id;
          if (results[i].events case final events?) {
            _byFile[id] = events;
          } else {
            _failed[id] = results[i].error ?? 'Could not read the file';
          }
        }
        _rebuildEvents();
        _fetched = _failed.isEmpty ? span : null;
      }
    } finally {
      _readInFlight = false;
      _loading = false;
      _publish();
      if (_reread) {
        _reread = false;
        unawaited(refresh());
      }
    }
  }

  // --- watching ------------------------------------------------------------

  /// One watch per directory holding a file that is in use, while leased.
  final Map<String, StreamSubscription<FileSystemEvent>> _watches = {};
  Timer? _settle;

  static String _directoryOf(String path) {
    final slash = path.lastIndexOf('/');
    return slash <= 0 ? '/' : path.substring(0, slash);
  }

  void _syncWatches() {
    final wanted = <String>{
      if (_watchFiles && _leases.isNotEmpty)
        for (final f in _files)
          if (f.used) _directoryOf(f.resolvedPath),
    };
    for (final directory in _watches.keys.toList()) {
      if (wanted.contains(directory)) continue;
      unawaited(_watches.remove(directory)!.cancel());
    }
    if (wanted.isEmpty) {
      _settle?.cancel();
      _settle = null;
    }
    for (final directory in wanted) {
      if (_watches.containsKey(directory)) continue;
      try {
        _watches[directory] = Directory(directory).watch().listen(
          _onFileEvent,
          // A directory that cannot be watched, or goes away, costs the
          // watch: the file is still read whenever a lease is next taken.
          onError: (Object e) {
            debugPrint('calendar files: watch of $directory failed: $e');
            unawaited(_watches.remove(directory)?.cancel());
          },
        );
      } catch (e) {
        debugPrint('calendar files: could not watch $directory: $e');
      }
    }
  }

  void _onFileEvent(FileSystemEvent event) {
    final touched = {
      event.path,
      if (event is FileSystemMoveEvent) ?event.destination,
    };
    if (!_files.any((f) => f.used && touched.contains(f.resolvedPath))) return;
    // A write arrives as several events, and a replace as a delete then a
    // create: read once it has gone quiet.
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 250), () {
      _settle = null;
      if (_leases.isEmpty) return;
      _fetched = null;
      unawaited(refresh());
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    for (final watch in _watches.values) {
      unawaited(watch.cancel());
    }
    _watches.clear();
    super.dispose();
  }
}
