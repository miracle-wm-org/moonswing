import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_core/config.dart';

/// Read/mutate/write layer for moonswing's own `config.toml`.
///
/// Loads a mutable deep copy of the parsed document, exposes nested key-path
/// access, and writes changes back atomically (temp file + rename) with a short
/// debounce so that dragging a slider does not thrash the disk.
///
/// The single in-memory source of truth for the process: the running shell
/// watches it as a [Listenable] and rebuilds live, while the settings UI mutates
/// it. A restart is only needed for what latches at startup: whether the
/// background surface exists, and the global shortcuts. Panels are recreated
/// live by the shell's root as `[panels]` changes.
///
/// **Two processes write this file**: the shell, and Moonsettings — the same
/// settings as an app of its own. Each holds the whole document, so each
/// [watch]es the file, and a store records the edits it has not written yet
/// ([_pending]). Another writer's change is read and this store's unsaved edits
/// are replayed over it, and a save re-reads first if the file has moved since
/// it was last read or written — so an edit made in one process is never
/// rolled back by a whole-document write from the other. What this store last
/// read or wrote ([_onDisk]) is how its own writes are told from the other's.
class ConfigStore extends ChangeNotifier {
  ConfigStore._(this._path, this._root, this._onDisk) {
    _startupRestartSignature = _restartSignature();
    final shortcuts = _root['shortcuts'];
    _startupShortcuts = shortcuts is Map
        ? {for (final entry in shortcuts.entries) '${entry.key}': entry.value}
        : const {};
  }

  final String _path;
  final Map<String, dynamic> _root;

  /// The file's text as this store last read or wrote it, or null when there
  /// was no file (or none that parsed).
  String? _onDisk;

  /// Every [set] and [remove] since the last write, in order: what another
  /// writer's version of the file is brought up to before this store adopts or
  /// overwrites it.
  final List<_ConfigEdit> _pending = [];

  StreamSubscription<FileSystemEvent>? _watch;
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

  /// Loads the shared singleton from the real config path. Idempotent — a
  /// second call returns the already-loaded store. Call once from `main()`.
  static Future<ConfigStore> initShared() async =>
      _shared ??= await loadFrom(AppConfig.resolveConfigPath());

  /// A freshly-derived typed [AppConfig] built from the current in-memory map.
  /// Also re-applies per-module options via [Module.loadAll] as a side effect
  /// (see [AppConfig.fromMap]), so this must be read outside of `build` — from
  /// a listener callback that then triggers a rebuild.
  AppConfig get appConfig => AppConfig.fromMap(_root);

  /// Loads and parses the config file into a mutable map. Falls back to an
  /// empty document if the file is missing or unparseable.
  /// Loads a store from an explicit [path]. Exposed for tests so they never
  /// touch the user's real `config.toml`.
  @visibleForTesting
  static Future<ConfigStore> loadFrom(String path) async {
    String? text;
    Map<String, dynamic> root;
    try {
      text = await File(path).readAsString();
      root = _deepCopyMap(TomlDocument.parse(text).toMap());
    } catch (_) {
      text = null;
      root = <String, dynamic>{};
    }
    return ConfigStore._(path, root, text);
  }

  /// Follows the file for another process's writes — Moonsettings' when this
  /// is the shell, the shell's when this is Moonsettings. The directory is
  /// watched (an atomic write is a rename onto the file), settled for a moment,
  /// and the file re-read; this store's own writes read back as what it last
  /// wrote and change nothing. A file that does not parse — half-written, or a
  /// hand edit with a syntax error — is left alone until it does.
  ///
  /// Called once at start-up by each app; tests do not, unless that is what
  /// they test.
  Future<void> watch() async {
    if (_watch != null || _disposed) return;
    final file = File(_path);
    final name = file.uri.pathSegments.last;
    try {
      await file.parent.create(recursive: true);
      _watch = file.parent.watch().listen((event) {
        final names = [
          event.path,
          if (event is FileSystemMoveEvent) ?event.destination,
        ].map((p) => p.substring(p.lastIndexOf('/') + 1));
        if (!names.contains(name)) return;
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 150), reread);
      }, onError: (Object _) {});
    } catch (_) {
      // An unwatchable directory: this process keeps what it read.
    }
  }

  /// Reads the file again and adopts what another writer changed, with this
  /// store's unsaved edits replayed over it. Notifies only if the document
  /// moved. Public for tests, which drive it without a watch.
  @visibleForTesting
  Future<void> reread() async {
    if (_disposed) return;
    final String text;
    try {
      text = await File(_path).readAsString();
    } catch (_) {
      return; // Gone for a moment (mid-rename), or unreadable.
    }
    if (_disposed || text == _onDisk) return;
    if (!_adopt(text)) return;
    notifyListeners();
  }

  /// Replaces the document with [text]'s, replays [_pending] over it and
  /// records [text] as what is on disk. Returns whether the document moved;
  /// false, too, when [text] does not parse.
  bool _adopt(String text) {
    final Map<String, dynamic> parsed;
    try {
      parsed = _deepCopyMap(TomlDocument.parse(text).toMap());
    } catch (_) {
      return false;
    }
    final before = _encode();
    _root
      ..clear()
      ..addAll(parsed);
    for (final edit in _pending) {
      edit.applyTo(this);
    }
    _onDisk = text;
    return _encode() != before;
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
    _pending.add(_ConfigEdit(List.of(path), value));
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
      _pending.add(_ConfigEdit(List.of(path), null));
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

  /// The current document as TOML, or null when it holds a value TOML cannot
  /// encode — in which case the write is skipped rather than allowed to
  /// corrupt the file.
  String? _encode() {
    try {
      return TomlDocument.fromMap(_root).toString();
    } catch (_) {
      return null;
    }
  }

  /// Serializes the current document to TOML and writes it atomically.
  Future<void> save() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    // Another writer's change not yet heard is brought in first, so this
    // whole-document write does not roll it back.
    String? onDisk;
    try {
      onDisk = await File(_path).readAsString();
    } catch (_) {}
    if (onDisk != null && onDisk != _onDisk && _adopt(onDisk)) {
      notifyListeners();
    }
    final toml = _encode();
    if (toml == null) return;
    // Only the edits this write carries are done with: one made while it is
    // in flight is in memory but not in [toml], and must still be replayed if
    // the other writer's file is adopted before the next save.
    final written = _pending.length;
    try {
      final tmp = File('$_path.$pid.tmp');
      await tmp.parent.create(recursive: true);
      await tmp.writeAsString(toml, flush: true);
      await tmp.rename(_path);
      _onDisk = toml;
      _pending.removeRange(0, math.min(written, _pending.length));
    } catch (_) {
      // Disk error — leave the existing config untouched.
    }
  }

  /// The same atomic write, done synchronously — the shape `ThemeStore._write`
  /// uses, and the only shape [dispose] can use.
  ///
  /// `dispose` cannot await, so calling `save()` there left a write in flight
  /// *after* the store was gone: in the shell that races process exit, and in a
  /// test it is a `.tmp` file landing in a temp directory the harness has already
  /// started deleting.
  void _saveSync() {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    try {
      final onDisk = File(_path).readAsStringSync();
      if (onDisk != _onDisk) _adopt(onDisk);
    } catch (_) {}
    final toml = _encode();
    if (toml == null) return;
    try {
      final tmp = File('$_path.$pid.tmp');
      tmp.parent.createSync(recursive: true);
      tmp.writeAsStringSync(toml, flush: true);
      tmp.renameSync(_path);
      _onDisk = toml;
      // Synchronous, so nothing can have been added since [toml].
      _pending.clear();
    } catch (_) {
      // Disk error — leave the existing config untouched.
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
    unawaited(_watch?.cancel());
    _watch = null;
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
