// Where a browser is, what it shows and what is selected: the state behind
// `FileBrowser`, whether that is Moonfile's window or a chooser in somebody
// else's.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/files/file_jobs.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/places.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/files/trash.dart';

/// Reads a location — a folder's path, or [kTrashLocation].
typedef LocationLoader = Future<DirectoryListing> Function(String location);

/// The default loader: the read happens on another isolate.
Future<DirectoryListing> loadLocation(String location) {
  if (FileBrowserController.debugReadInline) {
    return Future.value(
      location == kTrashLocation
          ? listTrash(TrashCan())
          : listDirectory(location),
    );
  }
  return location == kTrashLocation
      ? Isolate.run(() => listTrash(TrashCan()))
      : loadDirectory(location);
}

/// What is selected. Its own listenable, so a click repaints the tiles that
/// changed and never re-lays-out the folder.
class FileSelection extends ChangeNotifier {
  final Set<String> _paths = {};

  /// Where a Shift+click's range starts.
  String? anchor;

  /// Where the keyboard is.
  String? cursor;

  bool contains(String path) => _paths.contains(path);
  bool get isEmpty => _paths.isEmpty;
  bool get isNotEmpty => _paths.isNotEmpty;
  int get length => _paths.length;
  List<String> get paths => List.unmodifiable(_paths);

  void replace(Iterable<String> paths, {String? anchor, String? cursor}) {
    final next = paths.toSet();
    final same =
        next.length == _paths.length &&
        _paths.containsAll(next) &&
        anchor == this.anchor &&
        cursor == this.cursor;
    if (same) return;
    _paths
      ..clear()
      ..addAll(next);
    this.anchor = anchor;
    this.cursor = cursor;
    notifyListeners();
  }

  void clear() => replace(const []);
}

class FileBrowserController extends ChangeNotifier {
  FileBrowserController({
    String? initialLocation,
    String? select,
    MoonfilePrefs? prefs,
    FileJobs? jobs,
    FileClipboard? clipboard,
    TrashCan? trash,
    Places? places,
    LocationLoader? loader,
    FilePickerFilter? filter,
    this.directoriesOnly = false,
    this.allowMultiple = true,
    bool watch = true,
  }) : prefs = prefs ?? MoonfilePrefs.instance,
       jobs = jobs ?? FileJobs.instance,
       clipboard = clipboard ?? FileClipboard.instance,
       trash = trash ?? TrashCan(),
       _placesReader = places ?? Places(),
       _loader = loader ?? loadLocation,
       watch = watch && !debugReadInline,
       _filter = filter {
    _location = initialLocation == null
        ? _placesReader.home
        : _clean(initialLocation);
    _pendingSelection = select == null ? null : [select];
    _places = _placesReader.read();
    this.prefs.addListener(_onPrefs);
    this.jobs.addListener(_onJobs);
    _jobsFinished = this.jobs.finished;
    unawaited(_load());
  }

  /// Reads folders on the calling isolate and watches none, for a widget
  /// test of a surface that makes its own browser: under a test's fake
  /// clock, an answer from another isolate never arrives.
  @visibleForTesting
  static bool debugReadInline = false;

  final MoonfilePrefs prefs;
  final FileJobs jobs;
  final FileClipboard clipboard;
  final TrashCan trash;
  final Places _placesReader;
  final LocationLoader _loader;

  /// A chooser for folders: files are not shown.
  final bool directoriesOnly;

  /// Whether more than one entry can be selected.
  final bool allowMultiple;

  /// Whether the folder being shown is watched for changes. Off in a test
  /// that drives the reads itself.
  final bool watch;

  final FileSelection selection = FileSelection();

  /// The home folder, which `~` stands for.
  String get home => _placesReader.home;

  /// A controller for a browser floated by this one's (Move to…): somewhere
  /// else to look, through the same preferences, jobs, clipboard and trash.
  FileBrowserController child({
    String? initialLocation,
    FilePickerFilter? filter,
    bool directoriesOnly = false,
    bool allowMultiple = true,
  }) => FileBrowserController(
    initialLocation: initialLocation,
    prefs: prefs,
    jobs: jobs,
    clipboard: clipboard,
    trash: trash,
    places: _placesReader,
    loader: _loader,
    filter: filter,
    directoriesOnly: directoriesOnly,
    allowMultiple: allowMultiple,
    watch: watch,
  );

  // --- where --------------------------------------------------------------

  String get location => _location;
  late String _location;

  final List<String> _back = [];
  final List<String> _forward = [];

  bool get inTrash => _location == kTrashLocation;

  /// Inside a folder that is itself in the trash.
  bool get inTrashedFolder => !inTrash && _trashRoot(_location) != null;

  bool get canGoBack => _back.isNotEmpty;
  bool get canGoForward => _forward.isNotEmpty;
  bool get canGoUp => !inTrash && _location != '/';

  /// The `files` directories of the trashes last listed, which a folder
  /// inside the trash is told by.
  List<String> _trashRoots = const [];

  String? _trashRoot(String path) {
    for (final root in [..._trashRoots, '${trash.homeTrash}/files']) {
      if (isWithin(path, root)) return root;
    }
    return null;
  }

  String _clean(String location) =>
      location == kTrashLocation ? location : normalizePath(location);

  /// What [location] is called: its folder's name, or the place it is.
  String titleOf(String location) {
    if (location == kTrashLocation) return 'Trash';
    if (location == '/') return 'Filesystem';
    if (location == _placesReader.home) return 'Home';
    return basenameOf(location);
  }

  String get title => titleOf(_location);

  /// The path bar's crumbs, outermost first: each a label and where a click
  /// on it goes.
  List<(String, String)> get crumbs {
    if (inTrash) return const [('Trash', kTrashLocation)];
    final trashRoot = _trashRoot(_location);
    final home = _placesReader.home;
    final String base;
    final crumbs = <(String, String)>[];
    if (trashRoot != null) {
      base = trashRoot;
      crumbs.add(const ('Trash', kTrashLocation));
    } else if (home != '/' && isWithin(_location, home)) {
      base = home;
      crumbs.add(('Home', home));
    } else {
      base = '/';
      crumbs.add(const ('Filesystem', '/'));
    }
    var path = base;
    final rest = _location.substring(base.length);
    for (final part in rest.split('/')) {
      if (part.isEmpty) continue;
      path = joinPath(path, part);
      crumbs.add((part, path));
    }
    return crumbs;
  }

  /// Goes to [location], remembering where it came from. A file's path goes
  /// to its folder with the file selected.
  Future<void> open(String location, {String? select}) {
    final next = _clean(location);
    if (next == _location) {
      if (select != null) _pendingSelection = [select];
      return refresh();
    }
    _back.add(_location);
    _forward.clear();
    return _go(next, select: select);
  }

  Future<void> back() {
    if (_back.isEmpty) return Future.value();
    final previous = _location;
    _forward.add(previous);
    // Coming back out of a folder leaves it selected, so a wrong turn is
    // one key press from the right one.
    return _go(_back.removeLast(), select: previous);
  }

  Future<void> forward() {
    if (_forward.isEmpty) return Future.value();
    _back.add(_location);
    return _go(_forward.removeLast());
  }

  Future<void> up() {
    if (!canGoUp) return Future.value();
    final parent = parentOf(_location);
    final from = _location;
    return open(
      _trashRoots.contains(parent) || parent == '${trash.homeTrash}/files'
          ? kTrashLocation
          : parent,
      select: from,
    );
  }

  Future<void> _go(String location, {String? select}) {
    _location = location;
    _entries = const [];
    _error = null;
    _query = '';
    _pendingSelection = select == null ? null : [select];
    selection.clear();
    _refreshPlaces();
    return _load();
  }

  // --- what is there --------------------------------------------------------

  bool get loading => _loading;
  bool _loading = true;

  /// Why the location could not be read; null when it was.
  String? get error => _error;
  String? _error;

  List<FileEntry> _entries = const [];
  List<FileEntry>? _visible;
  int _total = 0;
  int _generation = 0;
  List<String>? _pendingSelection;

  StreamSubscription<FileSystemEvent>? _watch;
  String? _watched;
  Timer? _settle;

  Future<void> refresh() => _load();

  Future<void> _load() async {
    final generation = ++_generation;
    final location = _location;
    _loading = true;
    notifyListeners();
    DirectoryListing listing;
    try {
      listing = await _loader(location);
    } catch (e) {
      listing = DirectoryListing(const [], error: describeFileError(e));
    }
    // Somewhere else was opened while this was read.
    if (generation != _generation || _disposed) return;
    if (listing.isFile) {
      // Asked for a file: its folder, with it selected. Not a step in the
      // history — nobody was ever "at" the file.
      _location = parentOf(location);
      _pendingSelection = [location];
      return _load();
    }
    _entries = listing.entries;
    _error = listing.error;
    _loading = false;
    _visible = null;
    if (location == kTrashLocation) {
      _trashRoots = {
        for (final entry in _entries) parentOf(entry.path),
      }.toList();
    }
    _applySelectionAfterLoad();
    _watchLocation();
    notifyListeners();
  }

  void _applySelectionAfterLoad() {
    final present = {for (final entry in _entries) entry.path};
    final pending = _pendingSelection;
    _pendingSelection = null;
    if (pending != null) {
      final found = [
        for (final path in pending)
          if (present.contains(path)) path,
      ];
      if (found.isNotEmpty) {
        selection.replace(
          allowMultiple ? found : [found.first],
          anchor: found.first,
          cursor: found.first,
        );
        return;
      }
    }
    // What was selected and has gone is no longer selected.
    final kept = [
      for (final path in selection.paths)
        if (present.contains(path)) path,
    ];
    selection.replace(
      kept,
      anchor: present.contains(selection.anchor) ? selection.anchor : null,
      cursor: present.contains(selection.cursor) ? selection.cursor : null,
    );
  }

  void _watchLocation() {
    if (!watch) return;
    final path = inTrash ? '${trash.homeTrash}/files' : _location;
    if (_watched == path && _watch != null) return;
    unawaited(_watch?.cancel());
    _watch = null;
    _watched = path;
    try {
      _watch = Directory(path).watch().listen((_) {
        // A burst — an archive unpacking, a build — is one read, a moment
        // after it goes quiet.
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 250), () {
          if (!_disposed) unawaited(_load());
        });
      }, onError: (Object _) {});
    } on FileSystemException {
      // No watch (the folder is gone, or inotify is out of watches): the
      // listing is as fresh as the last read, and Refresh still works.
    }
  }

  /// The entries shown: hidden ones dropped unless asked for, the chooser's
  /// filter applied to files, the search applied to both, in order.
  List<FileEntry> get visible => _visible ??= _compute();

  /// How many entries the location shows before the search narrows them.
  int get total {
    visible;
    return _total;
  }

  List<FileEntry> _compute() {
    final hidden = showHidden || inTrash;
    final filter = _filter;
    final shown = <FileEntry>[
      for (final entry in _entries)
        if (hidden || !entry.isHidden)
          // The type filter does not reach folders — a folder has no
          // extension to match, and it is the way to the files that do.
          if (entry.isDirectory ||
              (!directoriesOnly &&
                  (filter == null || filter.matches(entry.name))))
            entry,
    ];
    _total = shown.length;
    final matched = _query.isEmpty
        ? shown
        : [
            for (final entry in shown)
              if (matchesSearch(entry.name, _query)) entry,
          ];
    return sortEntries(matched, sort);
  }

  /// Everything the location holds, shown or not.
  List<FileEntry> get entries => _entries;

  FileEntry? entryAt(String path) {
    for (final entry in _entries) {
      if (entry.path == path) return entry;
    }
    return null;
  }

  /// The selected entries, in the order they are shown.
  List<FileEntry> get selectedEntries => [
    for (final entry in visible)
      if (selection.contains(entry.path)) entry,
  ];

  // --- how it is shown ------------------------------------------------------

  FilePickerFilter? get filter => _filter;
  FilePickerFilter? _filter;
  set filter(FilePickerFilter? value) {
    if (identical(value, _filter)) return;
    _filter = value;
    _changed();
  }

  String get query => _query;
  String _query = '';
  set query(String value) {
    if (value == _query) return;
    _query = value;
    _changed();
  }

  FileViewMode get viewMode => prefs.value.viewMode;
  set viewMode(FileViewMode mode) =>
      prefs.update((v) => v.copyWith(viewMode: mode));

  FileSort get sort => prefs.value.sort;
  set sort(FileSort sort) => prefs.update((v) => v.copyWith(sort: sort));

  bool get showHidden => prefs.value.showHidden;
  set showHidden(bool show) =>
      prefs.update((v) => v.copyWith(showHidden: show));

  /// How many tiles the grid draws across, which Up and Down move by. Set by
  /// the grid as it lays out; 1 in the list.
  int columns = 1;

  void _onPrefs() => _changed();

  void _changed() {
    _visible = null;
    notifyListeners();
  }

  // --- places ---------------------------------------------------------------

  List<Place> get places => _places;
  late List<Place> _places;

  void _refreshPlaces() {
    final next = _placesReader.read();
    if (listEquals(next, _places)) return;
    _places = next;
    notifyListeners();
  }

  bool get isBookmarked => _places.any(
    (p) => p.kind == PlaceKind.bookmark && p.location == _location,
  );

  /// Whether the folder being shown is one that can be pinned: a folder that
  /// is not already a place of another kind.
  bool get canBookmark =>
      !inTrash &&
      !inTrashedFolder &&
      !_places.any(
        (p) => p.kind != PlaceKind.bookmark && p.location == _location,
      );

  /// Pins the folder being shown to the sidebar, or unpins it. Answers why
  /// not, when it could not.
  String? toggleBookmark() {
    try {
      _placesReader.toggleBookmark(_location);
    } on FileSystemException catch (e) {
      return describeFileError(e);
    }
    _refreshPlaces();
    return null;
  }

  // --- selecting ------------------------------------------------------------

  /// A click on [entry]: alone it selects just that; with Ctrl it adds or
  /// removes it; with Shift it selects from the last click to here.
  void click(FileEntry entry, {bool toggle = false, bool range = false}) {
    final path = entry.path;
    if (!allowMultiple || (!toggle && !range)) {
      selection.replace([path], anchor: path, cursor: path);
      return;
    }
    if (range) {
      selection.replace(
        _rangeTo(path, selection.anchor ?? path),
        anchor: selection.anchor ?? path,
        cursor: path,
      );
      return;
    }
    final next = selection.paths.toSet();
    if (!next.remove(path)) next.add(path);
    selection.replace(next, anchor: path, cursor: path);
  }

  List<String> _rangeTo(String path, String anchor) {
    final shown = visible;
    final a = shown.indexWhere((e) => e.path == anchor);
    final b = shown.indexWhere((e) => e.path == path);
    if (a < 0 || b < 0) return [path];
    final low = a < b ? a : b;
    final high = a < b ? b : a;
    return [for (var i = low; i <= high; i++) shown[i].path];
  }

  void selectAll() {
    if (!allowMultiple || visible.isEmpty) return;
    selection.replace(
      [for (final entry in visible) entry.path],
      anchor: visible.first.path,
      cursor: selection.cursor ?? visible.first.path,
    );
  }

  /// Moves the keyboard's place by [delta] entries and selects where it
  /// lands; [extend] (Shift) selects everything from the anchor to there.
  /// Answers the entry it landed on.
  FileEntry? moveCursor(int delta, {bool extend = false}) {
    final shown = visible;
    if (shown.isEmpty) return null;
    final current = shown.indexWhere((e) => e.path == selection.cursor);
    final index = current < 0
        ? (delta >= 0 ? 0 : shown.length - 1)
        : (current + delta).clamp(0, shown.length - 1);
    return _cursorTo(shown[index], extend: extend);
  }

  /// Moves the keyboard's place to the first or last entry.
  FileEntry? moveCursorToEnd({required bool last, bool extend = false}) {
    final shown = visible;
    if (shown.isEmpty) return null;
    return _cursorTo(last ? shown.last : shown.first, extend: extend);
  }

  FileEntry _cursorTo(FileEntry entry, {required bool extend}) {
    if (extend && allowMultiple) {
      final anchor = selection.anchor ?? entry.path;
      selection.replace(
        _rangeTo(entry.path, anchor),
        anchor: anchor,
        cursor: entry.path,
      );
    } else {
      selection.replace([entry.path], anchor: entry.path, cursor: entry.path);
    }
    return entry;
  }

  /// Selects the first entry whose name starts with [typed], and answers it.
  FileEntry? selectByPrefix(String typed) {
    final prefix = typed.toLowerCase();
    for (final entry in visible) {
      if (entry.name.toLowerCase().startsWith(prefix)) {
        return _cursorTo(entry, extend: false);
      }
    }
    return null;
  }

  // --- doing ----------------------------------------------------------------

  int _jobsFinished = 0;

  void _onJobs() {
    // No directory watch covers every trash, so the trash is read again
    // when an operation ends.
    if (jobs.finished != _jobsFinished) {
      _jobsFinished = jobs.finished;
      if (inTrash || !watch) unawaited(_load());
    }
  }

  /// Runs [operation] and, where it made things in the folder being shown,
  /// leaves them selected.
  Future<OperationResult> run(FileOperation operation) async {
    final result = await jobs.run(operation);
    if (_disposed) return result;
    final here = [
      for (final path in result.created)
        if (parentOf(path) == _location) path,
    ];
    if (here.isNotEmpty) _pendingSelection = here;
    await _load();
    return result;
  }

  /// Puts the selection on the clipboard, to be copied or (with [cut])
  /// moved by a paste.
  void copySelection({bool cut = false}) {
    final paths = selection.paths;
    if (paths.isEmpty) return;
    cut ? clipboard.cut(paths) : clipboard.copy(paths);
  }

  /// Makes a folder called [name] here. Answers why not, when it could not.
  String? newFolder(String name) => _make(() => createFolder(_location, name));

  /// Makes an empty file called [name] here.
  String? newFile(String name) => _make(() => createEmptyFile(_location, name));

  /// Renames [entry] to [name].
  String? rename(FileEntry entry, String name) =>
      _make(() => renameInPlace(entry.path, name));

  String? _make(String Function() act) {
    final String path;
    try {
      path = act();
    } on FileSystemException catch (e) {
      // `describeFileError` prefers the system's words, and falls back to
      // the message these helpers give for a taken name.
      return describeFileError(e);
    }
    _pendingSelection = [path];
    unawaited(_load());
    return null;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _settle?.cancel();
    unawaited(_watch?.cancel());
    prefs.removeListener(_onPrefs);
    jobs.removeListener(_onJobs);
    selection.dispose();
    super.dispose();
  }
}
