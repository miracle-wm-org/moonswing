// The file browser: Moonfile's window, and the chooser every other surface
// asks for a file with. One widget for both, so the chooser is a file
// manager — places, a path bar, new folders, renames — and not a list of
// names with two buttons under it.
//
// Everything it floats (a menu, a card that asks) is drawn in its own box;
// see `browser_floats.dart`. Everything it is drawn with is asked of the
// `MoonswingHost`, so it looks like the window it is in.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/browser_dialogs.dart';
import 'package:moonfile/browser/browser_floats.dart';
import 'package:moonfile/browser/browser_footer.dart';
import 'package:moonfile/browser/browser_status.dart';
import 'package:moonfile/browser/browser_toolbar.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/places.dart';
import 'package:moonfile/files/trash.dart';
import 'package:moonfile/picker/file_picker_request.dart';

/// The narrowest the folder is drawn beside an open sidebar; below it the
/// sidebar folds to its icons.
const double kBrowserMinBodyWidth = 420;

/// How wide the search field is, and how wide where the window is narrower
/// than [_kNarrowHeader] — room for the title is what it gives up.
const double _kSearchWidth = 340;
const double _kNarrowSearchWidth = 280;
const double _kNarrowHeader = 620;

class FileBrowser extends StatefulWidget {
  const FileBrowser({
    super.key,
    this.controller,
    this.initialLocation,
    this.select,
    this.request,
    this.onResult,
    this.title = 'Moonfile',
    this.autofocus = true,
    this.parent,
  });

  /// The state to show, for a test that drives it; null makes one, which
  /// the browser then owns.
  final FileBrowserController? controller;

  /// Where to open: a folder, a file (its folder, with it selected) or
  /// [kTrashLocation]. Null is the request's own, else the home folder.
  final String? initialLocation;

  /// A path to leave selected in [initialLocation].
  final String? select;

  /// What is being chosen. Null is the file manager, where a double click
  /// opens a file with its application.
  final FilePickerRequest? request;

  /// The chooser's answer: the chosen paths, or null when it was cancelled.
  /// Called once.
  final ValueChanged<List<String>?>? onResult;

  /// The header's title, where there is no [request] to word one.
  final String title;

  final bool autofocus;

  /// The browser this one is floated by (Move to…), whose preferences, jobs
  /// and clipboard it shares, and which has already been given the host's
  /// surface.
  final FileBrowserController? parent;

  @override
  State<FileBrowser> createState() => FileBrowserState();
}

class FileBrowserState extends State<FileBrowser> {
  late final FileBrowserController _controller;
  late final bool _ownsController;

  final FocusNode _focus = FocusNode(debugLabel: 'moonfile browser');
  final FocusNode _searchFocus = FocusNode(debugLabel: 'moonfile search');
  final TextEditingController _search = TextEditingController();
  final FocusNode _saveFocus = FocusNode(debugLabel: 'moonfile save name');
  late final TextEditingController _saveName = TextEditingController(
    text: widget.request?.suggestedName ?? '',
  );

  final ValueNotifier<bool> _editingPath = ValueNotifier(false);
  final ValueNotifier<BrowserFloat?> _float = ValueNotifier(null);
  final ValueNotifier<String?> _notice = ValueNotifier(null);

  /// Whether the search field is searching the whole disk, which is what
  /// it says it is for.
  final ValueNotifier<bool> _everywhere = ValueNotifier(false);
  late final ValueNotifier<bool> _sidebarCollapsed;

  final GlobalKey<BrowserContentState> _content = GlobalKey();
  final GlobalKey _layers = GlobalKey();

  /// Answers whoever is waiting on the float, when it goes without one.
  VoidCallback? _onFloatDismissed;

  String _lastLocation = '';
  bool _answered = false;

  /// What has been typed at the folder, to jump to a name by.
  String _typed = '';
  final Stopwatch _sinceTyped = Stopwatch();

  FileBrowserController get controller => _controller;
  FilePickerRequest? get _request => widget.request;
  bool get _picking => _request != null;

  @override
  void initState() {
    super.initState();
    final request = _request;
    _ownsController = widget.controller == null;
    final filter = request == null || request.filters.isEmpty
        ? null
        : request.filters.first;
    final directoriesOnly = request?.directoriesOnly ?? false;
    final allowMultiple = request?.multiple ?? true;
    _controller =
        widget.controller ??
        widget.parent?.child(
          initialLocation: _startingPlace(),
          filter: filter,
          directoriesOnly: directoriesOnly,
          allowMultiple: allowMultiple,
        ) ??
        FileBrowserController(
          initialLocation: _startingPlace(),
          select: widget.select,
          filter: filter,
          directoriesOnly: directoriesOnly,
          allowMultiple: allowMultiple,
        );
    _lastLocation = _controller.location;
    _everywhere.value = _controller.inSearch;
    _search.text = _controller.query;
    _sidebarCollapsed = ValueNotifier(_controller.prefs.value.sidebarCollapsed)
      ..addListener(_onSidebarFolded);
    _controller.addListener(_onController);
    _controller.selection.addListener(_onSelection);
  }

  /// Where the browser opens. A chooser asked to start somewhere that is no
  /// longer there starts at home instead: an error is no place to choose
  /// from.
  String? _startingPlace() {
    final asked = widget.initialLocation ?? _request?.initialDirectory;
    if (asked == null || asked == kTrashLocation) return asked;
    if (!_picking) return asked;
    return FileSystemEntity.typeSync(asked) == FileSystemEntityType.notFound
        ? null
        : asked;
  }

  @override
  void dispose() {
    _controller.removeListener(_onController);
    _controller.selection.removeListener(_onSelection);
    if (_ownsController) _controller.dispose();
    _sidebarCollapsed.dispose();
    _focus.dispose();
    _searchFocus.dispose();
    _search.dispose();
    _saveFocus.dispose();
    _saveName.dispose();
    _editingPath.dispose();
    _float.dispose();
    _notice.dispose();
    _everywhere.dispose();
    super.dispose();
  }

  void _onSidebarFolded() => _controller.prefs.update(
    (prefs) => prefs.copyWith(sidebarCollapsed: _sidebarCollapsed.value),
  );

  void _onController() {
    // Going somewhere else ends the search, and the field has to say so.
    if (_search.text != _controller.query) _search.text = _controller.query;
    _everywhere.value = _controller.inSearch;
    if (_controller.location != _lastLocation) {
      _lastLocation = _controller.location;
      _notice.value = null;
    }
    final folded = _controller.prefs.value.sidebarCollapsed;
    if (_sidebarCollapsed.value != folded) _sidebarCollapsed.value = folded;
  }

  /// A save takes the name of the file clicked on: the way to write over
  /// one, or to start from its name.
  void _onSelection() {
    if (!(_request?.save ?? false)) return;
    final selected = _controller.selectedEntries;
    if (selected.length == 1 && !selected.single.isDirectory) {
      _saveName.text = selected.single.name;
    }
  }

  // --- floats ---------------------------------------------------------------

  void _showMenu(Offset global, List<MoonswingMenuEntry> entries) {
    if (entries.isEmpty) return;
    final box = _layers.currentContext?.findRenderObject();
    final at = box is RenderBox ? box.globalToLocal(global) : global;
    _dismissFloat();
    _float.value = BrowserMenu(at, entries);
  }

  void _showDialog(Widget child, {bool modal = false}) {
    _dismissFloat();
    _float.value = BrowserDialog(child, modal: modal);
  }

  /// Takes the float down, telling whoever was waiting on it that it went
  /// unanswered, and gives the folder the keyboard back.
  void _dismissFloat() {
    if (_float.value == null) return;
    _float.value = null;
    final dismissed = _onFloatDismissed;
    _onFloatDismissed = null;
    dismissed?.call();
    if (mounted) _focus.requestFocus();
  }

  /// Floats the card [build] makes and waits for the answer it gives;
  /// null when it was dismissed without one.
  Future<T?> _ask<T>(Widget Function(void Function(T? answer) answer) build) {
    final completer = Completer<T?>();
    void answer(T? value) {
      if (completer.isCompleted) return;
      completer.complete(value);
      _onFloatDismissed = null;
      _dismissFloat();
    }

    _showDialog(build(answer), modal: true);
    _onFloatDismissed = () {
      if (!completer.isCompleted) completer.complete(null);
    };
    return completer.future;
  }

  void _say(String notice) => _notice.value = notice;

  // --- what a click does ----------------------------------------------------

  void _activate(FileEntry entry) {
    if (entry.isBroken) {
      _say('“${entry.name}” links to something that is not there.');
      return;
    }
    if (entry.isDirectory) {
      _controller.open(entry.path);
      return;
    }
    if (_picking) {
      if (!_controller.selection.contains(entry.path)) _controller.click(entry);
      _accept();
      return;
    }
    if (entry.isTrashed || _controller.inTrashedFolder) {
      _say('Restore “${entry.name}” from the trash to open it.');
      return;
    }
    final opened = MoonswingHost.of(
      context,
    ).openUri(Uri.file(entry.path).toString());
    if (!opened) _say('Nothing is set up to open “${entry.name}”.');
  }

  void _openMenuFor(FileEntry? entry, Offset at) =>
      _showMenu(at, entry == null ? _folderMenu() : _entryMenu());

  List<MoonswingMenuEntry> _entryMenu() {
    final selected = _controller.selectedEntries;
    if (selected.isEmpty) return const [];
    final single = selected.length == 1 ? selected.single : null;
    if (_controller.inTrash) {
      return [
        MoonswingMenuEntry(
          label: 'Restore',
          icon: MoonswingGlyph.undo,
          onTap: _restoreSelection,
        ),
        MoonswingMenuEntry(
          label: 'Delete permanently',
          icon: MoonswingGlyph.remove,
          onTap: _deleteSelection,
        ),
        MoonswingMenuEntry(
          label: 'Properties',
          icon: MoonswingGlyph.info,
          onTap: _showProperties,
        ),
      ];
    }
    if (_controller.inTrashedFolder) {
      return [
        MoonswingMenuEntry(
          label: 'Copy',
          icon: MoonswingGlyph.copy,
          onTap: _controller.copySelection,
        ),
        MoonswingMenuEntry(
          label: 'Properties',
          icon: MoonswingGlyph.info,
          onTap: _showProperties,
        ),
      ];
    }
    final found = _controller.inSearch;
    return [
      if (single != null)
        MoonswingMenuEntry(
          label: 'Open',
          icon: single.isDirectory
              ? MoonswingGlyph.folderOpen
              : MoonswingGlyph.externalLink,
          onTap: () => _activate(single),
        ),
      if (single != null && found)
        MoonswingMenuEntry(
          label: 'Open containing folder',
          icon: MoonswingGlyph.folder,
          onTap: () =>
              _controller.open(parentOf(single.path), select: single.path),
        ),
      MoonswingMenuEntry(
        label: 'Cut',
        icon: MoonswingGlyph.cut,
        onTap: () => _controller.copySelection(cut: true),
      ),
      MoonswingMenuEntry(
        label: 'Copy',
        icon: MoonswingGlyph.copy,
        onTap: _controller.copySelection,
      ),
      if (single != null && single.isDirectory)
        MoonswingMenuEntry(
          label: 'Paste into folder',
          icon: MoonswingGlyph.clipboard,
          onTap: () => _paste(into: single.path),
        ),
      if (!_picking) ...[
        MoonswingMenuEntry(
          label: 'Copy to…',
          icon: MoonswingGlyph.folder,
          onTap: () => _sendTo(move: false),
        ),
        MoonswingMenuEntry(
          label: 'Move to…',
          icon: MoonswingGlyph.arrowRight,
          onTap: () => _sendTo(move: true),
        ),
      ],
      // A copy lands beside what it is a copy of, and what a search found
      // is beside nothing: each is in a folder of its own.
      if (!found)
        MoonswingMenuEntry(
          label: 'Duplicate',
          icon: MoonswingGlyph.duplicate,
          onTap: _duplicateSelection,
        ),
      if (single != null)
        MoonswingMenuEntry(
          label: 'Rename…',
          icon: MoonswingGlyph.edit,
          onTap: _renameSelection,
        ),
      MoonswingMenuEntry(
        label: single == null ? 'Copy paths' : 'Copy path',
        icon: MoonswingGlyph.link,
        onTap: _copyPaths,
      ),
      MoonswingMenuEntry(
        label: 'Move to trash',
        icon: MoonswingGlyph.trash,
        onTap: _trashSelection,
      ),
      MoonswingMenuEntry(
        label: 'Properties',
        icon: MoonswingGlyph.info,
        onTap: _showProperties,
      ),
    ];
  }

  List<MoonswingMenuEntry> _folderMenu() {
    if (_controller.inTrash) {
      return [
        MoonswingMenuEntry(
          label: 'Empty trash',
          icon: MoonswingGlyph.trash,
          enabled: _controller.total > 0,
          onTap: _emptyTrash,
        ),
        MoonswingMenuEntry(
          label: 'Refresh',
          icon: MoonswingGlyph.refresh,
          onTap: _controller.refresh,
        ),
      ];
    }
    if (_controller.inSearch) {
      return [
        if (_controller.allowMultiple)
          MoonswingMenuEntry(
            label: 'Select all',
            icon: MoonswingGlyph.checkDouble,
            enabled: _controller.visible.isNotEmpty,
            onTap: _controller.selectAll,
          ),
        MoonswingMenuEntry(
          label: 'Search again',
          icon: MoonswingGlyph.refresh,
          onTap: _controller.refresh,
        ),
      ];
    }
    final writable = !_controller.inTrashedFolder;
    return [
      if (writable) ...[
        MoonswingMenuEntry(
          label: 'New folder…',
          icon: MoonswingGlyph.folder,
          onTap: _newFolder,
        ),
        MoonswingMenuEntry(
          label: 'New file…',
          icon: MoonswingGlyph.file,
          onTap: _newFile,
        ),
        MoonswingMenuEntry(
          label: 'Paste',
          icon: MoonswingGlyph.clipboard,
          onTap: _paste,
        ),
      ],
      if (_controller.allowMultiple)
        MoonswingMenuEntry(
          label: 'Select all',
          icon: MoonswingGlyph.checkDouble,
          enabled: _controller.visible.isNotEmpty,
          onTap: _controller.selectAll,
        ),
      MoonswingMenuEntry(
        label: 'Refresh',
        icon: MoonswingGlyph.refresh,
        onTap: _controller.refresh,
      ),
      MoonswingMenuEntry(
        label: 'Properties',
        icon: MoonswingGlyph.info,
        onTap: () => _showPropertiesOf([statEntry(_controller.location)]),
      ),
    ];
  }

  void _openViewMenu(Offset at) {
    final sort = _controller.sort;
    // What a search found is in no column's order until one is picked.
    final ranked = _controller.sortedByRelevance;
    MoonswingMenuEntry by(String label, FileSortKey key) => MoonswingMenuEntry(
      label: label,
      icon: !ranked && sort.key == key ? MoonswingGlyph.check : null,
      onTap: () => _controller.sort = FileSort(
        key: key,
        ascending: !ranked && sort.key == key ? sort.ascending : true,
      ),
    );
    _showMenu(at, [
      if (_controller.inSearch)
        MoonswingMenuEntry(
          label: 'Sort by best match',
          icon: ranked ? MoonswingGlyph.check : null,
          onTap: _controller.sortByRelevance,
        ),
      by('Sort by name', FileSortKey.name),
      by('Sort by size', FileSortKey.size),
      by('Sort by date modified', FileSortKey.modified),
      by('Sort by kind', FileSortKey.type),
      if (!ranked)
        MoonswingMenuEntry(
          label: sort.ascending ? 'Reverse the order' : 'Restore the order',
          icon: sort.ascending
              ? MoonswingGlyph.caretDown
              : MoonswingGlyph.caretUp,
          onTap: () => _controller.sort = FileSort(
            key: sort.key,
            ascending: !sort.ascending,
          ),
        ),
      MoonswingMenuEntry(
        label: _controller.showHidden
            ? 'Hide hidden files'
            : 'Show hidden files',
        icon: _controller.showHidden
            ? MoonswingGlyph.eyeSlash
            : MoonswingGlyph.eye,
        onTap: () => _controller.showHidden = !_controller.showHidden,
      ),
    ]);
  }

  void _openFilterMenu(Offset at) {
    final request = _request;
    if (request == null) return;
    _showMenu(at, [
      for (final filter in request.filters)
        MoonswingMenuEntry(
          label: filter.label,
          icon: identical(filter, _controller.filter)
              ? MoonswingGlyph.check
              : null,
          onTap: () => _controller.filter = filter,
        ),
    ]);
  }

  // --- the file things ------------------------------------------------------

  List<String> get _selectedPaths => [
    for (final entry in _controller.selectedEntries) entry.path,
  ];

  bool get _readOnlyPlace => _controller.inTrash || _controller.inTrashedFolder;

  /// Nowhere something new can be put: the trash, or what a search found,
  /// which is no folder at all.
  bool get _noFolderHere => _readOnlyPlace || _controller.inSearch;

  void _newFolder() {
    if (_noFolderHere) return;
    _showDialog(
      BrowserNameDialog(
        title: 'New folder',
        actionLabel: 'Create',
        initial: 'New folder',
        validate: invalidNameReason,
        onSubmit: _controller.newFolder,
        onClose: _dismissFloat,
      ),
      modal: true,
    );
  }

  void _newFile() {
    if (_noFolderHere) return;
    _showDialog(
      BrowserNameDialog(
        title: 'New file',
        actionLabel: 'Create',
        initial: 'New file.txt',
        selectStem: true,
        validate: invalidNameReason,
        onSubmit: _controller.newFile,
        onClose: _dismissFloat,
      ),
      modal: true,
    );
  }

  void _renameSelection() {
    final selected = _controller.selectedEntries;
    if (selected.length != 1 || _readOnlyPlace) return;
    final entry = selected.single;
    _showDialog(
      BrowserNameDialog(
        title: 'Rename “${entry.name}”',
        actionLabel: 'Rename',
        initial: entry.name,
        selectStem: !entry.isDirectory,
        validate: invalidNameReason,
        onSubmit: (name) => _controller.rename(entry, name),
        onClose: _dismissFloat,
      ),
      modal: true,
    );
  }

  /// Copies or moves [sources] into [destination], asking first about any
  /// name it already has.
  Future<bool> _transfer(
    List<String> sources,
    String destination, {
    required bool move,
  }) async {
    final moving = move
        ? [
            // A move to where it already is is nothing.
            for (final source in sources)
              if (parentOf(source) != destination) source,
          ]
        : sources;
    if (moving.isEmpty) return false;
    var policy = ConflictPolicy.keepBoth;
    final taken = conflictsIn(destination, moving);
    if (taken.isNotEmpty) {
      final chosen = await _ask<ConflictPolicy>(
        (answer) => BrowserConflictDialog(
          names: taken,
          destination: destination,
          onChosen: answer,
        ),
      );
      if (chosen == null || !mounted) return false;
      policy = chosen;
    }
    await _controller.run(
      move
          ? FileOperation.move(moving, destination, conflict: policy)
          : FileOperation.copy(moving, destination, conflict: policy),
    );
    return true;
  }

  Future<void> _paste({String? into}) async {
    if (_readOnlyPlace) return;
    if (into == null && _controller.inSearch) {
      _say('Open a folder to paste into it.');
      return;
    }
    final clip = await _controller.clipboard.read();
    if (!mounted) return;
    if (clip == null || clip.isEmpty) {
      _say('There is nothing to paste.');
      return;
    }
    final ran = await _transfer(
      clip.paths,
      into ?? _controller.location,
      move: clip.cut,
    );
    // A cut is spent by the move it was for — not by a question that was
    // backed out of, which leaves it to be pasted somewhere else.
    if (ran && clip.cut) _controller.clipboard.consumed(clip);
  }

  void _duplicateSelection() {
    final paths = _selectedPaths;
    if (paths.isEmpty || _noFolderHere) return;
    // A copy landing on itself is given another name; nothing to ask.
    _controller.run(FileOperation.copy(paths, _controller.location));
  }

  /// Asks for a folder with a browser of its own, and copies or moves the
  /// selection there.
  Future<void> _sendTo({required bool move}) async {
    final paths = _selectedPaths;
    if (paths.isEmpty || _readOnlyPlace) return;
    final label = move ? 'Move here' : 'Copy here';
    final chosen = await _ask<List<String>>(
      (answer) => SizedBox(
        width: 780,
        height: 540,
        child: FileBrowser(
          parent: _controller,
          // From what a search found there is no "here" to start at, so it
          // starts where the first of them is.
          initialLocation: _controller.inSearch
              ? parentOf(paths.first)
              : _controller.location,
          request: FilePickerRequest(
            directoriesOnly: true,
            allowMultiple: false,
            title: paths.length == 1
                ? '${move ? 'Move' : 'Copy'} “${basenameOf(paths.single)}” to'
                : '${move ? 'Move' : 'Copy'} ${paths.length} items to',
            acceptLabel: label,
          ),
          onResult: answer,
        ),
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    await _transfer(paths, chosen.single, move: move);
  }

  void _trashSelection() {
    if (_controller.inTrash) {
      _deleteSelection();
      return;
    }
    final paths = _selectedPaths;
    if (paths.isEmpty || _controller.inTrashedFolder) return;
    _controller.run(FileOperation.trash(paths));
  }

  Future<void> _deleteSelection() async {
    final selected = _controller.selectedEntries;
    if (selected.isEmpty || _controller.inTrashedFolder) return;
    final what = selected.length == 1
        ? '“${selected.single.name}”'
        : '${selected.length} items';
    final confirmed = await showMoonswingConfirm(
      context,
      title: 'Delete $what permanently?',
      message: 'This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await _controller.run(
      FileOperation.delete([for (final entry in selected) entry.path]),
    );
  }

  void _restoreSelection() {
    final paths = _selectedPaths;
    if (paths.isEmpty || !_controller.inTrash) return;
    _controller.run(FileOperation.restore(paths));
  }

  Future<void> _emptyTrash() async {
    final entries = _controller.entries;
    if (!_controller.inTrash || entries.isEmpty) return;
    final confirmed = await showMoonswingConfirm(
      context,
      title: 'Empty the trash?',
      message: entries.length == 1
          ? 'The one item in it is deleted permanently.'
          : 'All ${entries.length} items in it are deleted permanently.',
      confirmLabel: 'Empty trash',
    );
    if (!confirmed || !mounted) return;
    await _controller.run(
      FileOperation.delete([for (final entry in entries) entry.path]),
    );
  }

  Future<void> _copyPaths() async {
    final paths = _selectedPaths;
    if (paths.isEmpty) return;
    final host = MoonswingHost.of(context);
    final result = await host.copyText(paths.join('\n'));
    if (!mounted) return;
    switch (result) {
      case MoonswingCopyResult.copied:
        break;
      case MoonswingCopyResult.unavailable:
        _say('Copying a path needs ${host.copyToolPackage} installed.');
      case MoonswingCopyResult.failed:
        _say('The path could not be copied: ${host.copyToolCommand} failed.');
    }
  }

  void _showProperties() => _showPropertiesOf(_controller.selectedEntries);

  void _showPropertiesOf(List<FileEntry> entries) {
    if (entries.isEmpty) return;
    _showDialog(
      BrowserPropertiesDialog(
        entries: entries,
        onClose: _dismissFloat,
        onChanged: _controller.refresh,
      ),
    );
  }

  void _toggleBookmark() {
    final problem = _controller.toggleBookmark();
    if (problem != null) _say('The sidebar could not be changed: $problem.');
  }

  // --- choosing -------------------------------------------------------------

  void _answer(List<String>? paths) {
    if (_answered) return;
    _answered = true;
    widget.onResult?.call(paths);
  }

  /// What the chooser's button says, and whether it can be pressed.
  (String, bool) _acceptState() {
    final request = _request!;
    final selected = _controller.selectedEntries;
    final label = request.acceptLabel;
    if (request.save) {
      return (label ?? 'Save', _saveName.text.trim().isNotEmpty);
    }
    if (selected.isEmpty) {
      final here =
          request.choosesFolders && !_noFolderHere && _controller.error == null;
      return (here ? (label ?? 'Use this folder') : (label ?? 'Select'), here);
    }
    if (!request.choosesFolders && selected.every((e) => e.isDirectory)) {
      return ('Open', selected.length == 1);
    }
    return (label ?? 'Select', true);
  }

  void _accept() {
    final request = _request;
    if (request == null) return;
    if (request.save) {
      _acceptSave();
      return;
    }
    final selected = _controller.selectedEntries;
    if (selected.isEmpty) {
      if (_acceptState().$2) _answer([_controller.location]);
      return;
    }
    if (request.choosesFolders) {
      _answer([for (final entry in selected) entry.path]);
      return;
    }
    final files = [
      for (final entry in selected)
        if (!entry.isDirectory) entry.path,
    ];
    if (files.isNotEmpty) {
      _answer(files);
    } else if (selected.length == 1) {
      // A folder is not an answer here: it is the way to one.
      _controller.open(selected.single.path);
    }
  }

  Future<void> _acceptSave() async {
    final name = _saveName.text.trim();
    if (name.isEmpty) return;
    if (invalidNameReason(name) case final reason?) {
      _say(reason);
      return;
    }
    if (_readOnlyPlace) {
      _say('Nothing can be saved into the trash.');
      return;
    }
    if (_controller.inSearch) {
      _say('Open a folder to save into it.');
      return;
    }
    final path = joinPath(_controller.location, name);
    switch (FileSystemEntity.typeSync(path)) {
      case FileSystemEntityType.notFound:
        _answer([path]);
      case FileSystemEntityType.directory:
        // A folder's name typed into the field is a way to go there.
        _saveName.clear();
        await _controller.open(path);
      default:
        final replace = await _ask<bool>(
          (answer) => BrowserReplaceDialog(name: name, onAnswered: answer),
        );
        if (replace ?? false) _answer([path]);
    }
  }

  // --- keys -----------------------------------------------------------------

  /// Backs out of one thing, and answers whether there was anything.
  bool _escape() {
    if (MoonswingHost.of(context).dismissFloats(context)) return true;
    if (_float.value != null) {
      _dismissFloat();
      return true;
    }
    if (_editingPath.value) {
      _editingPath.value = false;
      _focus.requestFocus();
      return true;
    }
    if (_controller.inSearch) {
      // Out of the search, back to the folder it was started from.
      _controller.endSearch();
      _focus.requestFocus();
      return true;
    }
    if (_controller.query.isNotEmpty) {
      _controller.query = '';
      _focus.requestFocus();
      return true;
    }
    if (!_focus.hasPrimaryFocus && _focus.hasFocus) {
      _focus.requestFocus();
      return true;
    }
    if (_picking) {
      _answer(null);
      return true;
    }
    if (_controller.selection.isNotEmpty) {
      _controller.selection.clear();
      return true;
    }
    return false;
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  /// The search field, looking in every folder (Ctrl+Shift+F) or only in
  /// this one (Ctrl+F) — for whatever it already holds, when it holds
  /// something. The switch in the field is the same two.
  void _searchIn({required bool everywhere}) {
    if (everywhere != _controller.inSearch) {
      everywhere
          ? _controller.searchEverywhere(_search.text)
          : _controller.searchHere();
    }
    _focusSearch();
  }

  void _move(int delta, {required bool extend}) {
    final landed = _controller.moveCursor(delta, extend: extend);
    if (landed != null) _content.currentState?.reveal(landed);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      return _escape() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    // A card that is asking has the keyboard to itself.
    if (_float.value != null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final control = keys.isControlPressed;
    final shift = keys.isShiftPressed;
    final alt = keys.isAltPressed;
    if (control && key == LogicalKeyboardKey.keyF) {
      _searchIn(everywhere: shift);
      return KeyEventResult.handled;
    }
    if (control && key == LogicalKeyboardKey.keyL) {
      _editingPath.value = true;
      return KeyEventResult.handled;
    }
    if (!node.hasPrimaryFocus) {
      // A field has the keyboard. Down out of the search is the way into
      // what it found.
      if (_searchFocus.hasFocus &&
          (key == LogicalKeyboardKey.arrowDown ||
              key == LogicalKeyboardKey.enter)) {
        _focus.requestFocus();
        if (_controller.selection.isEmpty) _move(0, extend: false);
        return KeyEventResult.handled;
      }
      if (_saveFocus.hasFocus && key == LogicalKeyboardKey.enter) {
        _accept();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (alt) {
      if (key == LogicalKeyboardKey.arrowLeft) {
        _controller.back();
      } else if (key == LogicalKeyboardKey.arrowRight) {
        _controller.forward();
      } else if (key == LogicalKeyboardKey.arrowUp) {
        _controller.up();
      } else if (key == LogicalKeyboardKey.enter) {
        _showProperties();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (control) {
      if (key == LogicalKeyboardKey.keyA) {
        _controller.selectAll();
      } else if (key == LogicalKeyboardKey.keyC) {
        _controller.copySelection();
      } else if (key == LogicalKeyboardKey.keyX) {
        if (!_readOnlyPlace) _controller.copySelection(cut: true);
      } else if (key == LogicalKeyboardKey.keyV) {
        _paste();
      } else if (key == LogicalKeyboardKey.keyH) {
        _controller.showHidden = !_controller.showHidden;
      } else if (key == LogicalKeyboardKey.keyN && shift) {
        _newFolder();
      } else if (key == LogicalKeyboardKey.keyR) {
        _controller.refresh();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    final across = _controller.columns;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(across, extend: shift);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-across, extend: shift);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _move(1, extend: shift);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _move(-1, extend: shift);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _move(_content.currentState?.pageSize ?? 10, extend: shift);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _move(-(_content.currentState?.pageSize ?? 10), extend: shift);
    } else if (key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      final landed = _controller.moveCursorToEnd(
        last: key == LogicalKeyboardKey.end,
        extend: shift,
      );
      if (landed != null) _content.currentState?.reveal(landed);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _enter();
    } else if (key == LogicalKeyboardKey.backspace) {
      _controller.up();
    } else if (key == LogicalKeyboardKey.delete) {
      shift ? _deleteSelection() : _trashSelection();
    } else if (key == LogicalKeyboardKey.f2) {
      _renameSelection();
    } else if (key == LogicalKeyboardKey.f5) {
      _controller.refresh();
    } else {
      return _typeAhead(event);
    }
    return KeyEventResult.handled;
  }

  void _enter() {
    final selected = _controller.selectedEntries;
    if (_picking) {
      _accept();
      return;
    }
    if (selected.length == 1) {
      _activate(selected.single);
      return;
    }
    // Several at once: the files, each with its own application. Folders
    // are left, since there is one window to show a folder in.
    for (final entry in selected.take(12)) {
      if (!entry.isDirectory) _activate(entry);
    }
  }

  /// Letters typed at the folder jump to the first name that starts with
  /// them; a pause starts a new word.
  KeyEventResult _typeAhead(KeyEvent event) {
    final character = event.character;
    if (character == null ||
        character.isEmpty ||
        character.codeUnitAt(0) < 0x20 ||
        character.codeUnitAt(0) == 0x7f) {
      return KeyEventResult.ignored;
    }
    if (!_sinceTyped.isRunning ||
        _sinceTyped.elapsed > const Duration(seconds: 1)) {
      _typed = '';
    }
    if (_typed.isEmpty && character == ' ') return KeyEventResult.ignored;
    _typed += character;
    _sinceTyped
      ..reset()
      ..start();
    final landed = _controller.selectByPrefix(_typed);
    if (landed != null) _content.currentState?.reveal(landed);
    return KeyEventResult.handled;
  }

  // --- the window -----------------------------------------------------------

  String get _emptyHint {
    if (_controller.inTrash) return 'The trash is empty.';
    if (_controller.inSearch) return 'Nothing was found.';
    final request = _request;
    if (request == null) return 'This folder is empty.';
    if (request.directoriesOnly) return 'There are no folders in here.';
    final filter = _controller.filter;
    if (filter != null && !filter.matchesEverything) {
      return 'Nothing in this folder is one of “${filter.label}”.';
    }
    return 'This folder is empty.';
  }

  Widget _sidebar() => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => MoonswingSidebar<String>(
      items: [
        for (final place in _controller.places)
          // Nothing is chosen out of the trash.
          if (!_picking || place.kind != PlaceKind.trash)
            MoonswingSidebarItem(
              id: place.location,
              label: place.label,
              glyph: place.kind.glyph,
            ),
      ],
      selected: _controller.location,
      onSelected: (location) {
        _focus.requestFocus();
        _controller.open(location);
      },
      collapsed: _sidebarCollapsed,
    ),
  );

  Widget _searchField() => ValueListenableBuilder<bool>(
    valueListenable: _everywhere,
    builder: (context, everywhere, _) => MoonswingSearchField(
      controller: _search,
      focusNode: _searchFocus,
      hint: everywhere ? 'Search everywhere' : 'Search this folder',
      onChanged: (text) => _controller.query = text,
      trailing: MoonswingSearchScopes<bool>(
        scopes: const [
          MoonswingSearchScope(
            value: false,
            label: 'Folder',
            tooltip: 'Search this folder (Ctrl+F)',
          ),
          MoonswingSearchScope(
            value: true,
            label: 'Everywhere',
            tooltip: 'Search every folder (Ctrl+Shift+F)',
          ),
        ],
        selected: everywhere,
        onSelected: (everywhere) => _searchIn(everywhere: everywhere),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BrowserToolbar(
          controller: _controller,
          editingPath: _editingPath,
          onNewFolder: _newFolder,
          onToggleBookmark: _toggleBookmark,
          onViewMenu: _openViewMenu,
          onEmptyTrash: _emptyTrash,
          onPathDone: _focus.requestFocus,
        ),
        Expanded(
          child: ListenableBuilder(
            // The hint is worded from where the browser is.
            listenable: _controller,
            builder: (context, _) => BrowserContent(
              key: _content,
              controller: _controller,
              onPressed: _focus.requestFocus,
              onActivate: _activate,
              onMenu: _openMenuFor,
              emptyHint: _emptyHint,
              onSearchEverywhere: _controller.searchEverywhere,
            ),
          ),
        ),
        BrowserStatusBar(controller: _controller, notice: _notice),
        if (request != null)
          BrowserPickerFooter(
            request: request,
            controller: _controller,
            saveName: _saveName,
            saveFocus: _saveFocus,
            acceptState: _acceptState,
            onAccept: _accept,
            onCancel: () => _answer(null),
            onFilterMenu: _openFilterMenu,
          ),
      ],
    );
    final window = Focus(
      focusNode: _focus,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: Stack(
        key: _layers,
        children: [
          Positioned.fill(
            child: MoonswingAppScaffold(
              minBodyWidth: kBrowserMinBodyWidth,
              header: LayoutBuilder(
                builder: (context, constraints) => MoonswingAppHeader(
                  title: request?.effectiveTitle ?? widget.title,
                  trailing: SizedBox(
                    width: constraints.maxWidth < _kNarrowHeader
                        ? _kNarrowSearchWidth
                        : _kSearchWidth,
                    child: _searchField(),
                  ),
                ),
              ),
              sidebar: _sidebar(),
              body: body,
            ),
          ),
          Positioned.fill(
            child: ValueListenableBuilder<BrowserFloat?>(
              valueListenable: _float,
              builder: (context, float, _) => float == null
                  ? const SizedBox.shrink()
                  : BrowserFloatLayer(float: float, onDismiss: _dismissFloat),
            ),
          ),
        ],
      ),
    );
    // The mouse's back and forward buttons go through the folders, as
    // Alt+Left and Alt+Right do.
    final navigable = MoonswingMouseNavigation(
      onBack: () => _mouseStep(back: true),
      onForward: () => _mouseStep(back: false),
      child: window,
    );
    if (widget.parent != null) return navigable;
    return MoonswingHost.of(context).wrapSurface(context, navigable);
  }

  /// A step back or forward through the folders this browser has shown, for
  /// the mouse's buttons — whether the press is spent.
  ///
  /// Never from under a float: a menu or dialog is about the folder it was
  /// opened over. And one that is not the whole window — a browser in
  /// another's dialog, or a chooser over an app — keeps every press from
  /// what is behind it, moving or not.
  bool _mouseStep({required bool back}) {
    final floating = _float.value != null;
    if (!floating &&
        (back ? _controller.canGoBack : _controller.canGoForward)) {
      back ? _controller.back() : _controller.forward();
      return true;
    }
    return floating || widget.parent != null || _picking;
  }
}
