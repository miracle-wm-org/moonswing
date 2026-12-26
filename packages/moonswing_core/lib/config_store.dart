import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing_host/app_config.dart';

/// Read/mutate/write layer for moonswing's own `config.toml` and the apps'.
///
/// **One document, several files.** An app's settings are its own
/// (`~/.config/mooncal/config.toml`, …), and [AppConfigTable] is which tables
/// those are; the rest is the shell's file. Callers never see the split: a
/// path like `['calendar', 'week_start']` reads and writes the same wherever it
/// is kept, and an edit rewrites only the file that holds it. A table still in
/// the shell's file from before the apps had their own is read from there
/// until a save moves it ([initShared] makes one).
///
/// Loads a mutable deep copy of the parsed documents, exposes nested key-path
/// access, and writes changes back atomically (temp file + rename) with a short
/// debounce so that dragging a slider does not thrash the disk.
///
/// The single in-memory source of truth for the process: the running shell
/// watches it as a [Listenable] and rebuilds live, while the settings UI mutates
/// it. A restart is only needed for what latches at startup: whether the
/// background surface exists, and the global shortcuts. Panels are recreated
/// live by the shell's root as `[panels]` changes.
///
/// **Several processes write these files**: the shell, Moonsettings and
/// Mooncal. Each holds the whole document, so each [watch]es every file, and a
/// store records the edits it has not written yet ([_ConfigFile.pending]). Another writer's change is read and this store's unsaved edits
/// are replayed over it, and a save re-reads first if the file has moved since
/// it was last read or written — so an edit made in one process is never
/// rolled back by a whole-document write from the other. What this store last
/// read or wrote ([_ConfigFile.onDisk]) is how its own writes are told from the other's.
class ConfigStore extends ChangeNotifier {
  ConfigStore._(this._shell, this._apps) {
    _rebuild();
    _startupRestartSignature = _restartSignature();
    final shortcuts = _root['shortcuts'];
    _startupShortcuts = shortcuts is Map
        ? {for (final entry in shortcuts.entries) '${entry.key}': entry.value}
        : const {};
  }

  /// The shell's own file.
  final _ConfigFile _shell;

  /// Each app's file, by the app's folder.
  final Map<String, _ConfigFile> _apps;

  Iterable<_ConfigFile> get _files => [_shell, ..._apps.values];

  /// The logical document: every file's tables, with the edits not yet
  /// written applied.
  final Map<String, dynamic> _root = {};

  final List<StreamSubscription<FileSystemEvent>> _watches = [];
  bool _watching = false;
  Timer? _settle;

  /// Signature of the restart-only fields captured when the store loaded, used
  /// by [needsRestart] to decide whether the "restart to apply" banner shows.
  late final String _startupRestartSignature;

  /// `[shortcuts]` as the store loaded it: what the shell registers its
  /// global shortcuts from, once, and so what they stay until it restarts.
  late final Map<String, dynamic> _startupShortcuts;

  Timer? _saveDebounce;
  bool _disposed = false;

  static const Duration _debounce = Duration(milliseconds: 400);

  /// The process-wide store shared by the running shell and the settings UI.
  /// Populated by [initShared] during startup.
  static ConfigStore? _shared;

  /// The shared singleton. Throws if used before [initShared].
  static ConfigStore get instance {
    final store = _shared;
    if (store == null) {
      throw StateError('ConfigStore.instance used before initShared()');
    }
    return store;
  }

  /// The shared singleton, or null before [initShared] — for a widget that
  /// has something to offer from the config but is also drawn by tests that
  /// never load one.
  static ConfigStore? get maybeInstance => _shared;

  /// Loads the shared singleton from the real config paths, and moves any
  /// app's table still in the shell's file to the app's. Idempotent — a second
  /// call returns the already-loaded store. Call once from `main()`.
  static Future<ConfigStore> initShared() async {
    if (_shared case final store?) return store;
    final path = AppConfig.resolveConfigPath();
    final store = await loadFrom(
      path,
      configHome: File(path).parent.parent.path,
    );
    await store.moveAppTables();
    return _shared ??= store;
  }

  /// A freshly-derived typed [AppConfig] built from the current in-memory map.
  /// Also re-applies per-module options via [Module.loadAll] as a side effect
  /// (see [AppConfig.fromMap]), so this must be read outside of `build` — from
  /// a listener callback that then triggers a rebuild.
  AppConfig get appConfig => AppConfig.fromMap(_root);

  /// Loads a store from an explicit [path], falling back to an empty document
  /// where a file is missing or unparseable. The apps' files are looked for in
  /// their folders under [configHome], which defaults to [path]'s own
  /// directory — so a test handed a temporary directory stays inside it and
  /// never touches the user's real configuration.
  @visibleForTesting
  static Future<ConfigStore> loadFrom(String path, {String? configHome}) async {
    final home = configHome ?? File(path).parent.path;
    final shell = _ConfigFile(path);
    final apps = {
      for (final app in kConfiguredApps)
        app: _ConfigFile(appConfigFile(home, app)),
    };
    for (final file in [shell, ...apps.values]) {
      final text = await file.readText();
      if (text != null) file.adopt(text);
    }
    return ConfigStore._(shell, apps);
  }

  /// Follows every file for another process's writes — Moonsettings' when this
  /// is the shell, the shell's when this is Moonsettings. Each file's directory
  /// is watched (an atomic write is a rename onto the file; the directory is
  /// made if need be, so that an app's first setting is heard), settled for a
  /// moment, and the files re-read; this store's own writes read back as what it last
  /// wrote and change nothing. A file that does not parse — half-written, or a
  /// hand edit with a syntax error — is left alone until it does.
  ///
  /// Called once at start-up by each app; tests do not, unless that is what
  /// they test.
  Future<void> watch() async {
    if (_watching || _disposed) return;
    _watching = true;
    for (final config in _files) {
      final file = File(config.path);
      final name = file.uri.pathSegments.last;
      try {
        await file.parent.create(recursive: true);
        if (_disposed) return;
        _watches.add(
          file.parent.watch().listen((event) {
            final names = [
              event.path,
              if (event is FileSystemMoveEvent) ?event.destination,
            ].map((p) => p.substring(p.lastIndexOf('/') + 1));
            if (!names.contains(name)) return;
            _settle?.cancel();
            _settle = Timer(const Duration(milliseconds: 150), reread);
          }, onError: (Object _) {}),
        );
      } catch (_) {
        // An unwatchable directory: this process keeps what it read.
      }
    }
  }

  /// Reads the files again and adopts what another writer changed, with this
  /// store's unsaved edits replayed over it. Notifies only if the document
  /// moved. Public for tests, which drive it without a watch.
  @visibleForTesting
  Future<void> reread() async {
    if (_disposed) return;
    final texts = await _readAll();
    if (_disposed) return;
    if (_adopt(texts)) notifyListeners();
  }

  /// Every file's text now; one that is gone for a moment (mid-rename), or
  /// unreadable, is left out.
  Future<Map<_ConfigFile, String>> _readAll() async => {
    for (final file in _files) file: ?await file.readText(),
  };

  /// Takes the [texts] that are not what this store last read or wrote.
  /// Returns whether the document moved; one that does not parse is ignored.
  bool _adopt(Map<_ConfigFile, String> texts) {
    var read = false;
    for (final MapEntry(key: file, value: text) in texts.entries) {
      if (text != file.onDisk && file.adopt(text)) read = true;
    }
    if (!read) return false;
    final before = _encode(_root);
    _rebuild();
    return _encode(_root) != before;
  }

  /// Makes the document again out of the files, with the edits not yet
  /// written replayed over them.
  void _rebuild() {
    final merged = withAppConfigs(_shell.document, {
      for (final MapEntry(key: app, value: file) in _apps.entries)
        app: file.document,
    });
    _root
      ..clear()
      ..addAll(_deepCopyMap(merged));
    for (final file in _files) {
      for (final edit in file.pending) {
        edit.applyTo(this);
      }
    }
  }

  /// Records an edit against the file its path is kept in — every file it
  /// reaches into, for one above an app's table.
  void _record(List<String> path, Object? value) {
    final edit = _ConfigEdit(List.of(path), value);
    for (final table in AppConfigTable.values) {
      final shared = math.min(path.length, table.path.length);
      if (!listEquals(path.sublist(0, shared), table.path.sublist(0, shared))) {
        continue;
      }
      _apps[table.app]!.pending.add(edit);
      if (path.length >= table.path.length) return;
    }
    _shell.pending.add(edit);
  }

  /// Reads the value at [path] (e.g. `['theme', 'accent']`), or null if any
  /// segment is missing or the leaf is not a [T].
  T? get<T>(List<String> path) {
    dynamic node = _root;
    for (final key in path) {
      if (node is Map && node.containsKey(key)) {
        node = node[key];
      } else {
        return null;
      }
    }
    return node is T ? node : null;
  }

  /// Reads the list at [path] as a `List<T>` (empty if absent/wrong type).
  List<T> getList<T>(List<String> path) {
    final value = get<List>(path);
    if (value == null) return <T>[];
    return value.whereType<T>().toList();
  }

  /// Sets [value] at [path], creating intermediate maps as needed, then
  /// schedules a debounced save. Passing a null [value] removes the key.
  void set(List<String> path, Object? value) {
    if (value == null) {
      remove(path);
      return;
    }
    if (path.isEmpty) return;
    _record(path, value);
    _setRaw(path, value);
    _onChanged();
  }

  void _setRaw(List<String> path, Object value) {
    Map<String, dynamic> node = _root;
    for (var i = 0; i < path.length - 1; i++) {
      final key = path[i];
      final child = node[key];
      if (child is Map<String, dynamic>) {
        node = child;
      } else {
        final created = <String, dynamic>{};
        node[key] = created;
        node = created;
      }
    }
    node[path.last] = value;
  }

  /// Removes the key at [path] (no-op if absent), then schedules a save.
  void remove(List<String> path) {
    if (path.isEmpty) return;
    if (_removeRaw(path)) {
      _record(path, null);
      _onChanged();
    }
  }

  bool _removeRaw(List<String> path) {
    dynamic node = _root;
    for (var i = 0; i < path.length - 1; i++) {
      final key = path[i];
      if (node is Map && node[key] is Map) {
        node = node[key];
      } else {
        return false; // nothing to remove
      }
    }
    if (node is Map && node.containsKey(path.last)) {
      node.remove(path.last);
      return true;
    }
    return false;
  }

  /// True when a restart-only field has changed since the store loaded: whether
  /// the background surface exists at all, and `[shortcuts]`, which is not a
  /// window but latches just as hard: the compositor is asked for the shell's
  /// global shortcuts once, on its first answer, so a rebinding is a change to
  /// what the *next* run registers. Everything else updates live — panels
  /// included, whose windows the root recreates when their set or geometry
  /// moves.
  ///
  /// "Since the store loaded" is the *shell's* load: in the shell that is this
  /// store, and in Moonsettings it is the signature the running shell
  /// published ([followRestartBaseline]) — with no shell running there is
  /// nothing to restart, and the answer is false.
  bool get needsRestart {
    if (_baselinePath == null) {
      return _restartSignature() != _startupRestartSignature;
    }
    final baseline = _shellBaseline;
    // No baseline, or one left behind by a shell that has since gone.
    if (baseline == null || !_shellAlive) return false;
    return _restartSignature() != baseline;
  }

  /// Where the running shell publishes what it started from: one line of JSON
  /// holding its pid, the restart signature, the `[shortcuts]` table it
  /// registered its global shortcuts from, and — once the compositor has
  /// answered — whether it could register any. In the session's runtime
  /// directory, so it goes with the session.
  static String restartBaselinePath([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final runtime = env['XDG_RUNTIME_DIR'];
    final dir = runtime == null || runtime.isEmpty
        ? '${Directory.systemTemp.path}/moonswing-${env['USER'] ?? 'user'}'
        : '$runtime/moonswing';
    return '$dir/config-restart-baseline';
  }

  /// Publishes the signature this store loaded with, for Moonsettings'
  /// [needsRestart], and the shortcuts it loaded with, for its shortcut
  /// sheet. The shell's, called once at start-up. [path] is for tests.
  Future<void> publishRestartBaseline({String? path}) {
    _publishPath = path ?? restartBaselinePath();
    return _writeBaseline();
  }

  /// Adds to the published baseline whether the compositor let the shell
  /// register global shortcuts at all — known only once its first burst of
  /// globals has arrived, well after [publishRestartBaseline]. The shell's.
  /// Nothing is written before a baseline has been published.
  Future<void> publishGlobalShortcuts({required bool available}) {
    if (_publishedGlobalShortcuts == available) return _baselineWrite;
    _publishedGlobalShortcuts = available;
    if (_publishPath == null) return _baselineWrite;
    return _writeBaseline();
  }

  String? _publishPath;
  bool? _publishedGlobalShortcuts;

  /// The writes in order, so the later of two never lands first.
  Future<void> _baselineWrite = Future<void>.value();

  Future<void> _writeBaseline() => _baselineWrite = _baselineWrite.then((_) async {
    final target = _publishPath;
    if (target == null) return;
    try {
      final tmp = File('$target.$pid.tmp');
      await tmp.parent.create(recursive: true);
      await tmp.writeAsString(
        jsonEncode({
          'pid': pid,
          'signature': _startupRestartSignature,
          'shortcuts': _startupShortcuts,
          'global_shortcuts': ?_publishedGlobalShortcuts,
        }),
        flush: true,
      );
      await tmp.rename(target);
    } catch (_) {
      // Moonsettings then says nothing needs a restart; the shell still knows.
    }
  });

  String? _baselinePath;
  String? _shellBaseline;
  int? _shellPid;
  Map<String, dynamic>? _shellShortcuts;
  bool? _shellGlobalShortcuts;
  StreamSubscription<FileSystemEvent>? _baselineWatch;

  /// Whether this store answers about a shell that is some other process
  /// ([followRestartBaseline]) rather than about itself.
  bool get followsShell => _baselinePath != null;

  /// Whether the shell whose baseline this store follows is still running.
  bool get _shellAlive {
    final shell = _shellPid;
    return shell != null && Directory('/proc/$shell').existsSync();
  }

  /// The `[shortcuts]` table the running shell registered its global shortcuts
  /// from — what the keys do right now, whatever the file says since. Null
  /// with no shell running, or one that published none.
  Map<String, dynamic>? get shellShortcuts =>
      _shellAlive ? _shellShortcuts : null;

  /// Whether the running shell could register global shortcuts at all, or
  /// null while that is not known — no shell, or one still starting.
  bool? get shellGlobalShortcuts => _shellAlive ? _shellGlobalShortcuts : null;

  /// Makes [needsRestart] answer against the running shell's baseline rather
  /// than this store's own load, and follows it as the shell restarts.
  /// Moonsettings', called once at start-up. [path] is for tests.
  Future<void> followRestartBaseline({String? path}) async {
    if (_baselinePath != null || _disposed) return;
    final target = _baselinePath = path ?? restartBaselinePath();
    _readBaseline();
    final file = File(target);
    final name = file.uri.pathSegments.last;
    try {
      await file.parent.create(recursive: true);
      _baselineWatch = file.parent.watch().listen((event) {
        final names = [
          event.path,
          if (event is FileSystemMoveEvent) ?event.destination,
        ].map((p) => p.substring(p.lastIndexOf('/') + 1));
        if (!names.contains(name)) return;
        _readBaseline();
        notifyListeners();
      }, onError: (Object _) {});
    } catch (_) {
      // Unwatchable: the baseline read now stands until Moonsettings restarts.
    }
  }

  void _readBaseline() {
    _shellBaseline = null;
    _shellPid = null;
    _shellShortcuts = null;
    _shellGlobalShortcuts = null;
    final String text;
    try {
      text = File(_baselinePath!).readAsStringSync();
    } catch (_) {
      // No shell has published one.
      return;
    }
    try {
      final json = jsonDecode(text);
      if (json is Map) {
        final shellPid = json['pid'];
        final signature = json['signature'];
        if (shellPid is! int || signature is! String) return;
        _shellPid = shellPid;
        _shellBaseline = signature;
        if (json['shortcuts'] case final Map shortcuts) {
          _shellShortcuts = {
            for (final entry in shortcuts.entries) '${entry.key}': entry.value,
          };
        }
        if (json['global_shortcuts'] case final bool available) {
          _shellGlobalShortcuts = available;
        }
        return;
      }
    } on FormatException {
      // Not JSON: the two lines an older shell wrote, read below.
    }
    // A shell from before the baseline carried its shortcuts: its pid, a
    // newline, the signature. Still enough for [needsRestart].
    final newline = text.indexOf('\n');
    if (newline < 0) return;
    _shellPid = int.tryParse(text.substring(0, newline));
    _shellBaseline = text.substring(newline + 1);
  }

  String _restartSignature() {
    final parts = <String>[];
    // What is restart-only is whether the background *surface* exists, not what
    // fed that decision. Signing the decision rather than its two inputs means
    // enabling the desktop grid on a config that already has a wallpaper does not
    // demand a restart. Grid geometry and the item list are live and deliberately
    // absent from the signature.
    final background = _root['background'];
    final entries = background is Map ? background['entries'] : null;
    final hasWallpaper = entries is List && entries.isNotEmpty;
    // The grid is on by default, so an absent `[desktop]` section — or a
    // wrongly-typed `enabled`, which `boolOr` also answers with the default — is
    // an *enabled* grid. Mirroring `DesktopConfig.fromMap` here keeps this
    // signature agreeing with the surface `main()` actually built; reading
    // `== true` off the raw map would sign a fresh config as surface-less and
    // raise the banner on the next edit.
    final desktop = _root['desktop'];
    final rawDesktopEnabled = desktop is Map ? desktop['enabled'] : null;
    final desktopEnabled =
        rawDesktopEnabled is bool ? rawDesktopEnabled : true;
    parts.add('bg:${hasWallpaper || desktopEnabled}');
    // The four global shortcuts, signed as they are written rather than as they
    // parse: this asks "has the user changed one", and a value the parser
    // rejects still changes what the next run will make of it. An absent key is
    // signed as absent, which is how falling back to the default reads as the
    // change it is.
    final shortcuts = _root['shortcuts'];
    final shortcutKeys = shortcuts is Map
        ? (shortcuts.keys.map((key) => '$key').toList()..sort())
        : const <String>[];
    for (final key in shortcutKeys) {
      parts.add('shortcut:$key:${(shortcuts as Map)[key]}');
    }
    return parts.join('|');
  }

  /// The top-level table names under `[panels]`, in document order.
  List<String> get panelNames {
    final panels = _root['panels'];
    if (panels is Map) return panels.keys.whereType<String>().toList();
    return const [];
  }

  void _onChanged() {
    notifyListeners();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(_debounce, () {
      // Fire-and-forget; errors are swallowed so a transient write failure
      // never crashes the settings UI.
      save();
    });
  }

  /// [document] as TOML, or null when it holds a value TOML cannot encode —
  /// in which case the write is skipped rather than allowed to corrupt the
  /// file.
  static String? _encode(Map<String, dynamic> document) {
    try {
      return TomlDocument.fromMap(document).toString();
    } catch (_) {
      return null;
    }
  }

  /// The apps' tables only the shell's file has, from before the apps had
  /// their own. An app's file that does not parse is not written over for
  /// one: the table stays where it is, and is read from there.
  List<AppConfigTable> get _unmoved => [
    for (final table in AppConfigTable.values)
      if (configValueAt(_shell.document, table.path) != null &&
          !_apps[table.app]!.broken &&
          !_apps[table.app]!.document.containsKey(table.key))
        table,
  ];

  /// Moves the apps' tables out of the shell's file, if it has any.
  @visibleForTesting
  Future<void> moveAppTables() async {
    if (_unmoved.isNotEmpty) await save();
  }

  /// What [app]'s file should hold: its tables off the document, beside
  /// anything else in it.
  Map<String, dynamic> _appDocument(String app) {
    final document = {..._apps[app]!.document};
    for (final table in AppConfigTable.values) {
      if (table.app != app) continue;
      final value = configValueAt(_root, table.path);
      if (value == null) {
        document.remove(table.key);
      } else {
        document[table.key] = value;
      }
    }
    return document;
  }

  /// What the shell's file should hold: the document without the apps'
  /// tables. One is left out only once the app's file has it (or the shell's
  /// never did), so a move whose first half failed loses nothing.
  Map<String, dynamic> get _shellDocument {
    var document = _root;
    for (final table in AppConfigTable.values) {
      if (_apps[table.app]!.document.containsKey(table.key) ||
          configValueAt(_shell.document, table.path) == null) {
        document = withoutConfigValue(document, table.path);
      }
    }
    return document;
  }

  /// The writes a save makes, in order, each worked out only as it is reached:
  /// the apps' files with something to write, then the shell's — which is
  /// written for an edit of its own or to drop what has just been moved.
  Iterable<_ConfigWrite> get _writes sync* {
    final unmoved = _unmoved;
    for (final MapEntry(key: app, value: file) in _apps.entries) {
      if (file.pending.isEmpty && !unmoved.any((t) => t.app == app)) continue;
      final document = _deepCopyMap(_appDocument(app));
      final toml = _encode(document);
      if (toml != null) yield _ConfigWrite(file, document, toml);
    }
    final moved = unmoved.any(
      (t) => _apps[t.app]!.document.containsKey(t.key),
    );
    if (_shell.pending.isEmpty && !moved) return;
    final document = _deepCopyMap(_shellDocument);
    var toml = _encode(document);
    if (toml == null) return;
    // Nothing but a move: the tables are cut out of the text, which keeps the
    // user's comments and layout.
    if (_shell.pending.isEmpty) {
      toml = _withoutAppTables(_shell.onDisk, toml) ?? toml;
    }
    yield _ConfigWrite(_shell, document, toml);
  }

  /// [text] without the apps' tables, or null when cutting them out by their
  /// headers does not come to the same document as [wanted] — a table spelt
  /// inline, say.
  static String? _withoutAppTables(String? text, String wanted) {
    if (text == null) return null;
    final header = RegExp(r'^\s*\[\[?([^\[\]]+)\]\]?\s*(#.*)?$');
    final kept = <String>[];
    // Comments directly above a header are that table's.
    final comments = <String>[];
    var cutting = false;
    for (final line in text.split('\n')) {
      if (line.trimLeft().startsWith('#')) {
        comments.add(line);
        continue;
      }
      if (header.firstMatch(line) case final match?) {
        final name = match[1]!.trim();
        cutting = AppConfigTable.values.any((table) {
          final path = table.path.join('.');
          return name == path || name.startsWith('$path.');
        });
      }
      if (!cutting) kept.addAll([...comments, line]);
      comments.clear();
    }
    if (!cutting) kept.addAll(comments);
    final cut = kept.join('\n');
    try {
      return _encode(TomlDocument.parse(cut).toMap()) == wanted ? cut : null;
    } catch (_) {
      return null;
    }
  }

  /// Writes every file with an unsaved edit, each atomically.
  Future<void> save() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    // Another writer's change not yet heard is brought in first, so these
    // whole-document writes do not roll it back.
    if (_adopt(await _readAll())) notifyListeners();
    for (final write in _writes) {
      try {
        final tmp = File(write.temporaryPath);
        await tmp.parent.create(recursive: true);
        await tmp.writeAsString(write.toml, flush: true);
        await tmp.rename(write.file.path);
        write.landed();
      } catch (_) {
        // Disk error — leave the existing file untouched.
      }
    }
  }

  /// The same atomic writes, done synchronously — the shape
  /// `ThemeStore._write` uses, and the only shape [dispose] can use.
  ///
  /// `dispose` cannot await, so calling `save()` there left a write in flight
  /// *after* the store was gone: in the shell that races process exit, and in a
  /// test it is a `.tmp` file landing in a temp directory the harness has already
  /// started deleting.
  void _saveSync() {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    final texts = <_ConfigFile, String>{};
    for (final file in _files) {
      try {
        texts[file] = File(file.path).readAsStringSync();
      } catch (_) {}
    }
    _adopt(texts);
    for (final write in _writes) {
      try {
        final tmp = File(write.temporaryPath);
        tmp.parent.createSync(recursive: true);
        tmp.writeAsStringSync(write.toml, flush: true);
        tmp.renameSync(write.file.path);
        write.landed();
      } catch (_) {
        // Disk error — leave the existing file untouched.
      }
    }
  }

  /// Flushes any pending debounced write immediately.
  Future<void> flush() async {
    if (_saveDebounce?.isActive ?? false) {
      await save();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // Best-effort flush of any queued change before tearing down, synchronously
    // so that nothing outlives the store — see [_saveSync].
    if (_saveDebounce?.isActive ?? false) {
      _saveSync();
    }
    _saveDebounce?.cancel();
    _settle?.cancel();
    for (final watch in _watches) {
      unawaited(watch.cancel());
    }
    _watches.clear();
    unawaited(_baselineWatch?.cancel());
    _baselineWatch = null;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Deep copy — TomlDocument.toMap() returns unmodifiable maps/lists.
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _deepCopyMap(Map<dynamic, dynamic> src) {
    final out = <String, dynamic>{};
    for (final entry in src.entries) {
      out['${entry.key}'] = _deepCopyValue(entry.value);
    }
    return out;
  }

  static dynamic _deepCopyValue(dynamic value) {
    if (value is Map) return _deepCopyMap(value);
    if (value is List) return value.map(_deepCopyValue).toList();
    return value;
  }
}

/// One file behind a [ConfigStore].
class _ConfigFile {
  _ConfigFile(this.path);

  final String path;

  /// The file's text as the store last read or wrote it, or null when there
  /// was no file (or none that parsed).
  String? onDisk;

  /// [onDisk], parsed. Never changed in place.
  Map<String, dynamic> document = const {};

  /// Whether the file is there and does not parse.
  bool broken = false;

  /// Every [ConfigStore.set] and [ConfigStore.remove] since the last write, in
  /// order: what another writer's version of the file is brought up to before
  /// the store adopts or overwrites it.
  final List<_ConfigEdit> pending = [];

  Future<String?> readText() async {
    try {
      return await File(path).readAsString();
    } catch (_) {
      return null;
    }
  }

  /// Takes [text] as what is on disk, or returns false where it does not
  /// parse.
  bool adopt(String text) {
    try {
      document = TomlDocument.parse(text).toMap();
    } catch (_) {
      broken = true;
      return false;
    }
    broken = false;
    onDisk = text;
    return true;
  }
}

/// One file's next contents.
class _ConfigWrite {
  _ConfigWrite(this.file, this.document, this.toml)
    : _edits = file.pending.length;

  final _ConfigFile file;
  final Map<String, dynamic> document;
  final String toml;

  /// Only the edits this write carries are done with: one made while it is in
  /// flight is in memory but not in [toml], and must still be replayed if the
  /// other writer's file is adopted before the next save.
  final int _edits;

  String get temporaryPath => '${file.path}.$pid.tmp';

  void landed() {
    file
      ..onDisk = toml
      ..document = document
      ..broken = false;
    file.pending.removeRange(0, math.min(_edits, file.pending.length));
  }
}

/// One [ConfigStore.set] (or, with a null [value], [ConfigStore.remove]) not
/// yet written — replayed over another writer's version of the file.
class _ConfigEdit {
  const _ConfigEdit(this.path, this.value);

  final List<String> path;
  final Object? value;

  void applyTo(ConfigStore store) {
    final value = this.value;
    if (value == null) {
      store._removeRaw(path);
    } else {
      store._setRaw(path, value);
    }
  }
}
