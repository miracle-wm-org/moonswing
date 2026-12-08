// How the browser was last left — its view, its order, whether hidden files
// show — kept between runs in `$XDG_STATE_HOME/moonfile/prefs.json`.
//
// State, not configuration: nobody edits this by hand and nothing in
// `config.toml` names it. It is one small file read once at start-up and
// written beside and renamed, so two windows writing at once leave one whole
// file rather than half of each.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/paths.dart';

/// How a folder's contents are drawn.
enum FileViewMode {
  /// Tiles with a thumbnail: what choosing a picture wants.
  grid,

  /// One line an entry, with its size and date: what reading names wants.
  list,
}

@immutable
class MoonfilePrefsData {
  const MoonfilePrefsData({
    this.viewMode = FileViewMode.grid,
    this.sort = const FileSort(),
    this.showHidden = false,
    this.sidebarCollapsed = false,
  });

  final FileViewMode viewMode;
  final FileSort sort;
  final bool showHidden;
  final bool sidebarCollapsed;

  MoonfilePrefsData copyWith({
    FileViewMode? viewMode,
    FileSort? sort,
    bool? showHidden,
    bool? sidebarCollapsed,
  }) => MoonfilePrefsData(
    viewMode: viewMode ?? this.viewMode,
    sort: sort ?? this.sort,
    showHidden: showHidden ?? this.showHidden,
    sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
  );

  /// Reads what [toJson] wrote. A wrong or missing key costs that key.
  factory MoonfilePrefsData.fromJson(Object? json) {
    if (json is! Map) return const MoonfilePrefsData();
    T? named<T extends Enum>(List<T> values, Object? name) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return null;
    }

    bool flag(Object? value, bool fallback) => value is bool ? value : fallback;
    return MoonfilePrefsData(
      viewMode: named(FileViewMode.values, json['view']) ?? FileViewMode.grid,
      sort: FileSort(
        key: named(FileSortKey.values, json['sort']) ?? FileSortKey.name,
        ascending: flag(json['ascending'], true),
      ),
      showHidden: flag(json['hidden'], false),
      sidebarCollapsed: flag(json['sidebar_collapsed'], false),
    );
  }

  Map<String, Object?> toJson() => {
    'view': viewMode.name,
    'sort': sort.key.name,
    'ascending': sort.ascending,
    'hidden': showHidden,
    'sidebar_collapsed': sidebarCollapsed,
  };

  @override
  bool operator ==(Object other) =>
      other is MoonfilePrefsData &&
      other.viewMode == viewMode &&
      other.sort == sort &&
      other.showHidden == showHidden &&
      other.sidebarCollapsed == sidebarCollapsed;

  @override
  int get hashCode => Object.hash(viewMode, sort, showHidden, sidebarCollapsed);
}

/// The preferences, loaded once and written back a moment after they change.
class MoonfilePrefs extends ValueNotifier<MoonfilePrefsData> {
  /// [directory] null keeps them in memory only: a test, or a browser that
  /// should leave nothing behind.
  MoonfilePrefs({this.directory}) : super(_read(directory));

  /// The process's preferences, in the XDG state directory.
  static final MoonfilePrefs instance = MoonfilePrefs(
    directory: moonfileStateDirectory(),
  );

  final String? directory;
  Timer? _save;

  static MoonfilePrefsData _read(String? directory) {
    if (directory == null) return const MoonfilePrefsData();
    try {
      return MoonfilePrefsData.fromJson(
        jsonDecode(File('$directory/prefs.json').readAsStringSync()),
      );
    } on FileSystemException {
      return const MoonfilePrefsData();
    } on FormatException {
      return const MoonfilePrefsData();
    }
  }

  void update(MoonfilePrefsData Function(MoonfilePrefsData prefs) change) {
    final next = change(value);
    if (next == value) return;
    value = next;
    if (directory == null) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), flush);
  }

  /// Writes now. A state directory that cannot be written costs the
  /// preference, which is logged, and nothing else.
  void flush() {
    _save?.cancel();
    _save = null;
    final directory = this.directory;
    if (directory == null) return;
    try {
      Directory(directory).createSync(recursive: true);
      final temporary = File('$directory/prefs.json.$pid.tmp');
      temporary.writeAsStringSync(jsonEncode(value.toJson()));
      temporary.renameSync('$directory/prefs.json');
    } on FileSystemException catch (e) {
      debugPrint('moonfile: could not save preferences: $e');
    }
  }

  @override
  void dispose() {
    _save?.cancel();
    super.dispose();
  }
}

/// `$XDG_STATE_HOME/moonfile`.
String moonfileStateDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final state = env['XDG_STATE_HOME'];
  final base = state == null || state.isEmpty
      ? '${homeDirectory(env)}/.local/state'
      : normalizePath(state);
  return '$base/moonfile';
}
