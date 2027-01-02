// Where a browser is, what it shows and what is selected: the state behind
// `FileBrowser`, whether that is Moonfile's window or a chooser in somebody
// else's.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_drag.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/files/file_jobs.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/file_search.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/places.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/files/trash.dart';

/// Reads a location — a folder's path, or [kTrashLocation]. A search
/// location is never asked of it: what a search finds arrives in pieces,
/// from a [FileSearcher].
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
    FileSearcher? searcher,
    List<String>? searchRoots,
    FileDragSource? dragSource,
    FilePickerFilter? filter,
    this.directoriesOnly = false,
    this.allowMultiple = true,
    bool watch = true,
  }) : prefs = prefs ?? MoonfilePrefs.instance,
       jobs = jobs ?? FileJobs.instance,
       clipboard = clipboard ?? FileClipboard.instance,
       dragSource = dragSource ?? FileDragSource.instance,
       trash = trash ?? TrashCan(),
       _placesReader = places ?? Places(),
       _loader = loader ?? loadLocation,
       _searcher =
           searcher ?? (debugReadInline ? searchInline : searchInIsolate),
       _searchRoots = searchRoots,
       watch = watch && !debugReadInline,
       _filter = filter {
    _location = initialLocation == null
        ? _placesReader.home
        : _clean(initialLocation);
    _hiddenShown = this.prefs.value.showHidden;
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

  /// How a drag out of the window is handed to the session.
  final FileDragSource dragSource;
  final TrashCan trash;
  final Places _placesReader;
  final LocationLoader _loader;
  final FileSearcher _searcher;

  /// Where a search everywhere starts; null is the home folder and then
  /// `/`. A test names a folder of its own.
  final List<String>? _searchRoots;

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
    searcher: _searcher,
    searchRoots: _searchRoots,
    dragSource: dragSource,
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

  /// Showing what a search of the whole disk found, rather than a folder.
  bool get inSearch => isSearchLocation(_location);

  /// Somewhere that is a folder on disk: where a paste, a new folder or a
  /// save can land.
  bool get inFolder => !inTrash && !inSearch;

  /// Inside a folder that is itself in the trash.
  bool get inTrashedFolder => !inTrash && _trashRoot(_location) != null;

  bool get canGoBack => _back.isNotEmpty;
  bool get canGoForward => _forward.isNotEmpty;
  bool get canGoUp => inFolder && _location != '/';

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
      location == kTrashLocation || isSearchLocation(location)
      ? location
      : normalizePath(location);

  /// What [location] is called: its folder's name, or the place it is.
  String titleOf(String location) {
    if (location == kTrashLocation) return 'Trash';
    if (isSearchLocation(location)) return 'Search';
    if (location == '/') return 'Filesystem';
    if (location == _placesReader.home) return 'Home';
    return basenameOf(location);
  }

  String get title => titleOf(_location);

  /// The path bar's crumbs, outermost first: each a label and where a click
  /// on it goes.
  List<(String, String)> get crumbs {
    if (inTrash) return const [('Trash', kTrashLocation)];
    if (inSearch) {
      final query = searchQueryOf(_location);
      return [(query.isEmpty ? 'Search' : 'Search for “$query”', _location)];
    }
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
    _typing?.cancel();
    _pendingSelection = select == null ? null : [select];
    selection.clear();
    _refreshPlaces();
    // Back at a search already made shows what it found, not the walk again.
    return _load(kept: true);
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

  Future<void> _load({bool kept = false}) async {
    if (inSearch) return _loadSearch(kept: kept);
    _stopSearch();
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

  void _unwatch() {
    unawaited(_watch?.cancel());
    _watch = null;
    _watched = null;
  }

  void _watchLocation() {
    if (!watch) return;
    final path = inTrash ? '${trash.homeTrash}/files' : _location;
    if (_watched == path && _watch != null) return;
    _unwatch();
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
    // What a search found was matched, and had its hidden names left out,
    // by the walk; only the chooser's filter is left to apply.
    final hidden = showHidden || inTrash || inSearch;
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
    final matched = _query.isEmpty || inSearch
        ? shown
        : [
            for (final entry in shown)
              if (matchesSearch(entry.name, _query)) entry,
          ];
    if (sortedByRelevance) return rankFound(matched, query, home: home);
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

  /// What is being searched for: in a folder, the words its entries are
  /// narrowed to; in a search of the whole disk, the words being looked for.
  String get query => inSearch ? searchQueryOf(_location) : _query;
  String _query = '';
  set query(String value) {
    if (inSearch) {
      _searchFor(value);
      return;
    }
    if (value == _query) return;
    _query = value;
    _changed();
  }

  // --- searching everywhere ---------------------------------------------------

  StreamSubscription<FileSearchEvent>? _search;
  Completer<void>? _searchDone;
  Timer? _typing;
  bool _truncated = false;
  late bool _hiddenShown;

  /// The last search that ran to its end, kept so that coming Back to it
  /// from a folder it found is not another walk of the disk.
  ({String location, bool hidden, List<FileEntry> entries, bool truncated})?
  _keptSearch;

  /// The search stopped at [kSearchResultLimit], with more that matches
  /// left unlisted.
  bool get searchTruncated => inSearch && _truncated;

  /// Looks for [words] — by default whatever this folder was being searched
  /// for — in every folder on the disk, not just this one. The answer is a
  /// place of its own, which Back leaves.
  Future<void> searchEverywhere([String? words]) {
    final query = words ?? this.query;
    if (inSearch) {
      this.query = query;
      return Future.value();
    }
    _searchSort = null;
    return open(searchLocation(query));
  }

  /// Leaves a search for where it was started from.
  Future<void> endSearch() {
    if (!inSearch) return Future.value();
    return canGoBack ? back() : open(home);
  }

  /// The words changed under a search: the place is the same place, so no
  /// step is added to the history, and the walk waits for the typing to
  /// pause.
  void _searchFor(String words) {
    if (words == query) return;
    _location = searchLocation(words);
    _stopSearch();
    _generation++;
    _entries = const [];
    _visible = null;
    _truncated = false;
    _loading = searchTokens(words).isNotEmpty;
    selection.clear();
    notifyListeners();
    if (!_loading) return;
    _typing = Timer(const Duration(milliseconds: 250), () {
      if (!_disposed) unawaited(_loadSearch());
    });
  }

  void _stopSearch() {
    _typing?.cancel();
    _typing = null;
    unawaited(_search?.cancel());
    _search = null;
    final done = _searchDone;
    _searchDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  Future<void> _loadSearch({bool kept = false}) {
    final generation = ++_generation;
    _stopSearch();
    _unwatch();
    final location = _location;
    final query = searchQueryOf(location);
    final hidden = showHidden;
    _hiddenShown = hidden;
    _error = null;
    _visible = null;
    _truncated = false;
    final last = _keptSearch;
    if (kept &&
        last != null &&
        last.location == location &&
        last.hidden == hidden) {
      _entries = last.entries;
      _truncated = last.truncated;
      _loading = false;
      _applySelectionAfterLoad();
      notifyListeners();
      return Future.value();
    }
    _entries = const [];
    if (searchTokens(query).isEmpty) {
      _loading = false;
      _pendingSelection = null;
      selection.clear();
      notifyListeners();
      return Future.value();
    }
    _loading = true;
    notifyListeners();
    final done = Completer<void>();
    _searchDone = done;

    void finish({bool truncated = false}) {
      if (generation != _generation || _disposed || !_loading) return;
      _loading = false;
      _truncated = truncated;
      _visible = null;
      _keptSearch = (
        location: location,
        hidden: hidden,
        entries: _entries,
        truncated: truncated,
      );
      _search = null;
      _searchDone = null;
      _applySelectionAfterLoad();
      notifyListeners();
      if (!done.isCompleted) done.complete();
    }

    _search =
        _searcher(
          FileSearchRequest(
            query: query,
            roots: _searchRoots ?? [home, '/'],
            showHidden: hidden,
          ),
        ).listen(
          (event) {
            if (generation != _generation || _disposed) return;
            switch (event) {
              case FileSearchFound(:final entries):
                if (entries.isEmpty) return;
                _entries = [..._entries, ...entries];
                _visible = null;
                notifyListeners();
              case FileSearchDone(:final truncated):
                finish(truncated: truncated);
            }
          },
          onError: (Object _) => finish(),
          onDone: finish,
        );
    return done.future;
  }

  /// What a search found, after something was done to it: what is no longer
  /// there is dropped, what is still there is read again, and whichever of
  /// [created] still answers the search joins it. Not the walk again — a
  /// rename should not cost a second pass over the disk.
  void _refreshFound(List<String> created) {
    final tokens = searchTokens(searchQueryOf(_location));
    final next = <FileEntry>[];
    final have = <String>{};
    for (final entry in _entries) {
      final type = FileSystemEntity.typeSync(entry.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      next.add(statEntry(entry.path));
      have.add(entry.path);
    }
    final made = <String>[];
    for (final path in created) {
      // What went into the trash is not somewhere a search looks.
      if (_trashRoot(path) != null) continue;
      final name = basenameOf(path).toLowerCase();
      if (tokens.isEmpty || !tokens.every(name.contains)) continue;
      if (have.add(path)) next.add(statEntry(path));
      made.add(path);
    }
    _entries = next;
    _visible = null;
    final last = _keptSearch;
    if (!_loading && last != null && last.location == _location) {
      _keptSearch = (
        location: last.location,
        hidden: last.hidden,
        entries: next,
        truncated: last.truncated,
      );
    }
    if (made.isNotEmpty) _pendingSelection = made;
    _applySelectionAfterLoad();
    notifyListeners();
  }

  FileViewMode get viewMode => prefs.value.viewMode;
  set viewMode(FileViewMode mode) =>
      prefs.update((v) => v.copyWith(viewMode: mode));

  /// The order entries are shown in. What a search found has an order of
  /// its own until one is asked for ([sortedByRelevance]), and an order
  /// asked for there is that search's, not every folder's from then on.
  FileSort get sort => (inSearch ? _searchSort : null) ?? prefs.value.sort;
  set sort(FileSort sort) {
    if (inSearch) {
      if (sort == _searchSort) return;
      _searchSort = sort;
      _changed();
      return;
    }
    prefs.update((v) => v.copyWith(sort: sort));
  }

  FileSort? _searchSort;

  /// What a search found is in the order it most likely answers the search,
  /// rather than by a column.
  bool get sortedByRelevance => inSearch && _searchSort == null;

  /// Puts what a search found back in the order it best answers it.
  void sortByRelevance() {
    if (_searchSort == null) return;
    _searchSort = null;
    _changed();
  }

  bool get showHidden => prefs.value.showHidden;
  set showHidden(bool show) =>
      prefs.update((v) => v.copyWith(showHidden: show));

  /// How many tiles the grid draws across, which Up and Down move by. Set by
  /// the grid as it lays out; 1 in the list.
  int columns = 1;

  void _onPrefs() {
    // Hidden names are the walk's to leave out, so showing them is a walk
    // that does not.
    if (inSearch && showHidden != _hiddenShown) {
      unawaited(_loadSearch());
      return;
    }
    _changed();
  }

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
      inFolder &&
      !inTrashedFolder &&
      !_places.any(
        (p) => p.kind != PlaceKind.bookmark && p.location == _location,
      );

  /// Pins the folder being shown to the sidebar, or unpins it. Answers why
  /// not, when it could not.
  String? toggleBookmark() {
    if (!inFolder) return null;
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

  /// Selects what a band drawn over the folder covers: [swept], in the order
  /// shown, over what was selected [before] it began. Alone it replaces that;
  /// [toggle] (Ctrl) turns each covered entry over, and [add] (Shift) adds
  /// them. [backwards] is a band pulled up, whose end is its first entry.
  void selectSwept(
    List<String> swept, {
    required Set<String> before,
    bool toggle = false,
    bool add = false,
    bool backwards = false,
  }) {
    if (!allowMultiple) return;
    final covered = swept.toSet();
    selection.replace(
      toggle
          ? before.difference(covered).union(covered.difference(before))
          : add
          ? before.union(covered)
          : covered,
      anchor: swept.isEmpty ? null : (backwards ? swept.last : swept.first),
      cursor: swept.isEmpty ? null : (backwards ? swept.first : swept.last),
    );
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
      if (inSearch) {
        _refreshFound(const []);
      } else if (inTrash || !watch) {
        unawaited(_load());
      }
    }
  }

  /// Runs [operation] and, where it made things in the folder being shown,
  /// leaves them selected.
  Future<OperationResult> run(FileOperation operation) async {
    final result = await jobs.run(operation);
    if (_disposed) return result;
    if (inSearch) {
      _refreshFound(result.created);
      return result;
    }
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

  /// Starts dragging [entry] out of the window, to be dropped on another
  /// program — with everything else that is selected, when it is one of the
  /// selection; alone, and selected, when it is not. Answers whether a drag
  /// began.
  bool dragOut(FileEntry entry) {
    if (inTrash || inTrashedFolder || !dragSource.available) return false;
    if (!selection.contains(entry.path)) click(entry);
    final paths = [for (final selected in selectedEntries) selected.path];
    if (paths.isEmpty) return false;
    return dragSource.start(paths);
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
    if (inSearch) {
      _refreshFound([path]);
      return null;
    }
    _pendingSelection = [path];
    unawaited(_load());
    return null;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _stopSearch();
    _settle?.cancel();
    unawaited(_watch?.cancel());
    prefs.removeListener(_onPrefs);
    jobs.removeListener(_onJobs);
    selection.dispose();
    super.dispose();
  }
}
