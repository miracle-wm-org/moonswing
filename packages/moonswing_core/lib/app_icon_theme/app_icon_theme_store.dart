/// `icon_theme` — which installed icon theme draws application icons.
///
/// A top-level key of `config.toml`, not a key of the theme file beside
/// `icon_pack`: an icon theme is something *this machine* has installed, a
/// shipped theme could name one only by hoping, and somebody who wants Papirus
/// wants it under every palette. Absent (or naming a theme that is not
/// installed) is the desktop's own choice.
///
/// The store does three things: follows the key and hands it to GTK
/// ([AppIconThemeSetting]), which is the whole of applying it — see
/// `gtk_icon_theme_setting.dart`; writes the key for Settings; and lists what
/// is installed, on demand.
library;

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:moonswing_core/app_icon_theme/gtk_icon_theme_setting.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';
import 'package:moonswing_core/config_store.dart';

/// The `config.toml` key.
const String kIconThemeConfigKey = 'icon_theme';

class AppIconThemeStore extends ChangeNotifier {
  AppIconThemeStore._({
    AppIconThemeSetting? setting,
    bool Function(String id)? installed,
    Future<List<InstalledIconTheme>> Function()? scan,
  }) : _setting = setting ?? GtkAppIconThemeSetting(),
       _installed = installed ?? iconThemeInstalled,
       _scan = scan ?? _scanInBackground;

  /// The process-wide store. Each app that draws application icons binds it
  /// to its config once, at start-up — see [startAppIconThemeService].
  static final AppIconThemeStore instance = AppIconThemeStore._();

  /// A store over fakes: where the theme is set, which names count as
  /// installed, and what a scan finds.
  @visibleForTesting
  AppIconThemeStore.forTesting({
    required AppIconThemeSetting setting,
    required bool Function(String id) installed,
    required Future<List<InstalledIconTheme>> Function() scan,
  }) : this._(setting: setting, installed: installed, scan: scan);

  final AppIconThemeSetting _setting;
  final bool Function(String id) _installed;
  final Future<List<InstalledIconTheme>> Function() _scan;

  ConfigStore? _config;
  bool _disposed = false;

  String? _selected;
  bool _selectedInstalled = false;

  /// Whether the key has been read at all: until then a null [_selected] is
  /// "not read", not "names no theme".
  bool _followed = false;
  String? _systemName;

  /// What GTK was last handed: a theme's id, or null for the desktop's own.
  String? _applied;

  /// Whether GTK holds an override of this store's making. False until the
  /// first one is set, so a process that never names a theme never touches
  /// GTK's settings at all.
  bool _overriding = false;

  List<InstalledIconTheme>? _themes;
  int _scanGeneration = 0;
  bool _scanned = false;

  /// The theme `icon_theme` names, or null when it names none — the
  /// desktop's own choice. Kept even when it is not installed, so Settings
  /// can say so rather than show somebody else's choice as theirs.
  String? get selected => _selected;

  /// Whether [selected] names a theme this machine does not have — in which
  /// case the desktop's own is what is drawn.
  bool get selectedMissing => _selected != null && !_selectedInstalled;

  /// The icon theme the desktop itself asks for, as GTK read it before this
  /// store overrode anything; null where it could not be read. What "System
  /// default" means on this machine.
  String? get systemName => _systemName;

  /// The installed themes, or null until a scan has landed — see
  /// [ensureScanned].
  List<InstalledIconTheme>? get themes => _themes;

  /// Follows [config]'s `icon_theme` and applies it. Safe to call more than
  /// once; only the first config is bound.
  void start({required ConfigStore config}) {
    if (_config != null || _disposed) return;
    _config = config;
    // Before anything is overridden: afterwards GTK answers with the
    // override.
    _systemName = _setting.read();
    config.addListener(_onConfigChanged);
    _follow(notify: false);
  }

  /// Names [id] as the icon theme, or — null — goes back to the desktop's.
  /// Written through the bound config, so it is live in every process that
  /// follows the file.
  void select(String? id) {
    final config = _config;
    if (config == null) return;
    final name = id?.trim();
    if (name == null || name.isEmpty) {
      config.remove(const [kIconThemeConfigKey]);
    } else {
      config.set(const [kIconThemeConfigKey], name);
    }
  }

  /// Scans for installed themes if nothing has yet. Never notifies
  /// synchronously, so it is safe from `initState`.
  ///
  /// A store bound to no config scans nothing: it has nowhere to write a
  /// pick, so it has nothing to offer one from — which is also what keeps a
  /// widget test that never starts one from walking the machine's themes.
  void ensureScanned() {
    if (_scanned || _config == null) return;
    unawaited(refresh());
  }

  /// Looks for installed themes again — and re-applies `icon_theme`, since a
  /// theme it named may have been installed (or removed) since.
  Future<void> refresh() async {
    if (_disposed) return;
    _scanned = true;
    final generation = ++_scanGeneration;
    List<InstalledIconTheme> found;
    try {
      found = await _scan();
    } catch (_) {
      // A scan that could not run finds nothing; the row still offers the
      // desktop's own and whatever is configured.
      found = const <InstalledIconTheme>[];
    }
    // A later scan has started: its answer is the one that counts.
    if (_disposed || generation != _scanGeneration) return;
    final current = _themes;
    final moved = current == null || !listEquals(current, found);
    if (moved) _themes = found;
    final refollowed = _follow(notify: false, recheck: true);
    if (moved || refollowed) notifyListeners();
  }

  void _onConfigChanged() => _follow(notify: true);

  /// Reads the key, applies what it now means, and returns whether anything
  /// a listener renders moved.
  ///
  /// Runs on every config notify — which is every keystroke in any settings
  /// field — so it compares first: the same name as last time is no disk
  /// read and no GTK call, and GTK is touched only when the theme to apply
  /// has changed, since applying is a full reload of the icon theme and of
  /// every icon on screen with it. [recheck] asks the disk again for the
  /// same name — a rescan's question, not a keystroke's.
  bool _follow({required bool notify, bool recheck = false}) {
    final raw = _config?.get<String>(const [kIconThemeConfigKey])?.trim();
    final selected = raw == null || raw.isEmpty ? null : raw;
    if (_followed && !recheck && selected == _selected) return false;
    _followed = true;
    final installed = selected != null && _installed(selected);

    // A theme that is not installed is not handed to GTK, which would answer
    // with the bare fallback theme and so with next to no icons at all.
    final effective = installed ? selected : null;
    if (effective != _applied) {
      // Nothing to reset where nothing was ever set. A GTK that refuses (or
      // is not there) is not asked again for the same theme: this runs per
      // keystroke.
      if (effective != null || _overriding) {
        if (_setting.apply(effective)) _overriding = effective != null;
      }
      _applied = effective;
    }

    final moved = selected != _selected || installed != _selectedInstalled;
    _selected = selected;
    _selectedInstalled = installed;
    if (moved && notify) notifyListeners();
    return moved;
  }

  @override
  void dispose() {
    _disposed = true;
    _config?.removeListener(_onConfigChanged);
    super.dispose();
  }
}

Future<List<InstalledIconTheme>> _scanInBackground() =>
    Isolate.run(listIconThemes, debugName: 'icon-themes');

/// Applies `icon_theme` and follows it. Called from each app's `main()`
/// beside `startThemeService`, before the first frame, so no icon is ever
/// looked up in the wrong theme.
void startAppIconThemeService(ConfigStore config) =>
    AppIconThemeStore.instance.start(config: config);
