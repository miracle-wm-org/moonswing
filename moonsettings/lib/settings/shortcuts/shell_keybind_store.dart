// The shell's own `[shortcuts]`, as the shortcut sheet reads and writes them.
//
// [KeybindStore] answers "what does the compositor do", and cannot be asked to
// change anything: miracle's bindings are miracle's, and the sheet is a sheet.
// This is the other half — the shortcuts the shell registers itself, which
// live in the shell's own `config.toml` and are therefore editable here.
//
// It reads the `[shortcuts]` table alone rather than `ConfigStore.appConfig`,
// for `ThemeStore`'s reason: building a whole [AppConfig] re-runs
// `Module.loadAll` as a side effect, which is not something a keystroke in
// this editor should set off.
//
// The one thing it cannot do is make a change take effect. Global shortcuts are
// registered once, at the shell's start-up, on the compositor's first answer —
// so an edit here is a change to what the shell's *next* run will register,
// and [needsRestart] is how the sheet says so instead of showing a binding
// that does nothing. What the running shell registered is the shell's to say:
// it publishes the table it started from beside its restart baseline
// (`ConfigStore.publishRestartBaseline`), and a store bound with no
// `registered` of its own follows that — with no shell running there is
// nothing an edit is waiting on, and nothing is pending.

import 'package:flutter/foundation.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/input_trigger/keysym.dart';
import 'package:moonsettings/settings/shortcuts/shell_keybinds.dart';

/// The shell's global shortcuts: what the config file says now, what the
/// running shell actually registered, and the writes that change the first.
class ShellKeybindStore extends ChangeNotifier {
  ShellKeybindStore._();

  static final ShellKeybindStore instance = ShellKeybindStore._();

  /// A detached store, so a widget test can drive the editor against a
  /// [ConfigStore] over a temporary file — or against none at all.
  @visibleForTesting
  factory ShellKeybindStore.forTesting({
    ConfigStore? config,
    ShortcutsConfig? registered = const ShortcutsConfig(),
    ValueListenable<bool>? notMiracle,
  }) {
    final store = ShellKeybindStore._();
    if (config != null) store.bind(config, registered: registered);
    if (notMiracle != null) store.watchNotMiracle(notMiracle);
    return store;
  }

  ConfigStore? _config;

  /// The snapshot [bind] was handed, or null to follow the running shell's.
  ShortcutsConfig? _fixedRegistered;

  ShortcutsConfig _registered = const ShortcutsConfig();

  /// What the shell registered with the compositor when it started.
  ///
  /// The start-up snapshot, not the live config: it is what the keys on the
  /// user's keyboard actually do right now, and the only thing an edit can
  /// honestly be compared against. With no shell running it is the config
  /// itself — nothing is waiting on a restart that nothing can be given.
  ShortcutsConfig get registered => _registered;

  ShortcutsConfig _shortcuts = const ShortcutsConfig();

  /// What `[shortcuts]` says now — the edits included.
  ShortcutsConfig get shortcuts => _shortcuts;

  /// Whether there is a config file behind this store at all.
  ///
  /// False in a widget test that pumps the sheet on its own, and the sheet then
  /// draws the shortcuts without offering to change them: an editor whose
  /// writes go nowhere is worse than no editor.
  bool get canEdit => _config != null;

  /// Points the store at the shell's config. Called once from `main()`.
  ///
  /// [registered] is what the shell registered from it, for a store that
  /// knows — a test's. Null follows the running shell's own account instead
  /// (`ConfigStore.shellShortcuts`), which is what Moonsettings, a process of
  /// its own, has to do; so [config] should be following the shell's baseline.
  void bind(ConfigStore config, {ShortcutsConfig? registered}) {
    _config?.removeListener(_reread);
    _config = config;
    _fixedRegistered = registered;
    _shortcuts = _read(config);
    _registered = _readRegistered(config);
    if (registered == null) _globalShortcuts = config.shellGlobalShortcuts;
    config.addListener(_reread);
  }

  ValueListenable<bool>? _notMiracle;
  bool _miracleUnsupported = false;

  /// Whether the compositor is known not to be Miracle WM, so the shortcuts
  /// that only drive its IPC were never registered and have no row.
  bool get miracleUnsupported => _miracleUnsupported;

  /// The rows the sheet draws: every shortcut, less the Miracle-only ones on a
  /// compositor that is not Miracle.
  Iterable<ShellShortcut> get shown => ShellShortcut.values.where(
    (shortcut) => !(shortcut.needsMiracle && _miracleUnsupported),
  );

  /// Follows the settings' verdict on the compositor ([notMiracle] true once
  /// it is known not to be Miracle WM), which may only be settled after the
  /// sheet opened.
  void watchNotMiracle(ValueListenable<bool> notMiracle) {
    _notMiracle?.removeListener(_onMiracle);
    _notMiracle = notMiracle..addListener(_onMiracle);
    _onMiracle();
  }

  void _onMiracle() {
    final unsupported = _notMiracle?.value ?? false;
    if (unsupported == _miracleUnsupported) return;
    _miracleUnsupported = unsupported;
    notifyListeners();
  }

  bool? _globalShortcuts;

  /// Whether the compositor turned out to have no global-shortcut protocol
  /// (`ext-input-trigger-v1`) — sway, for one — so none of these keys reaches
  /// the shell whatever they are bound to. False until that is known.
  bool get globalShortcutsUnavailable => _globalShortcuts == false;

  /// Records whether the shortcuts could be registered at all — for a store
  /// that is told. One following the running shell reads the shell's own
  /// report instead (`ConfigStore.shellGlobalShortcuts`).
  void reportGlobalShortcuts({required bool available}) {
    if (_globalShortcuts == available) return;
    _globalShortcuts = available;
    notifyListeners();
  }

  /// What [shortcut] is bound to now, or null when the user disabled it.
  ShortcutSpec? specFor(ShellShortcut shortcut) => shortcut.specIn(_shortcuts);

  /// Whether [shortcut] is on something other than what the running shell
  /// registered — an edit waiting for a restart.
  bool isPending(ShellShortcut shortcut) =>
      shortcut.specIn(_shortcuts) != shortcut.specIn(_registered);

  /// Whether any of them is. What the sheet says "restart to apply" over.
  bool get needsRestart => _shortcuts != _registered;

  /// Whether [shortcut] is on the value it has with nothing in the config file,
  /// so the sheet knows whether to offer to put it back.
  bool isDefault(ShellShortcut shortcut) =>
      shortcut.specIn(_shortcuts) == shortcut.defaultSpec;

  /// Binds [shortcut] to [spec], writing it as the string a hand-written
  /// `config.toml` would have held.
  ///
  /// [ConfigStore] debounces the write, so a run of edits is one save.
  void setShortcut(ShellShortcut shortcut, ShortcutSpec spec) =>
      _write(shortcut, formatShortcut(spec));

  /// Turns [shortcut] off — an explicit empty string, which is what the config
  /// reader tells apart from an absent key.
  void disable(ShellShortcut shortcut) => _write(shortcut, '');

  /// Drops the key entirely, so [shortcut] falls back to its default.
  void restoreDefault(ShellShortcut shortcut) {
    final config = _config;
    if (config == null) return;
    config.remove(['shortcuts', shortcut.configKey]);
  }

  void _write(ShellShortcut shortcut, String value) {
    final config = _config;
    if (config == null) return;
    config.set(['shortcuts', shortcut.configKey], value);
  }

  /// [ConfigStore] notifies on every keystroke anywhere in the file — and,
  /// following a shell, whenever the shell's baseline moves — so this compares
  /// before it passes the notification on: `[shortcuts]` changes about four
  /// times a year.
  void _reread() {
    final config = _config;
    if (config == null) return;
    final next = _read(config);
    final registered = _readRegistered(config);
    final global = _fixedRegistered == null
        ? config.shellGlobalShortcuts
        : _globalShortcuts;
    if (next == _shortcuts &&
        registered == _registered &&
        global == _globalShortcuts) {
      return;
    }
    _shortcuts = next;
    _registered = registered;
    _globalShortcuts = global;
    notifyListeners();
  }

  static ShortcutsConfig _read(ConfigStore config) =>
      ShortcutsConfig.fromMap(config.get<Map<String, dynamic>>(['shortcuts']));

  /// What the shell registered: the snapshot this store was bound with, else
  /// the running shell's published table, else — no shell — the file as it is.
  ShortcutsConfig _readRegistered(ConfigStore config) {
    final fixed = _fixedRegistered;
    if (fixed != null) return fixed;
    final shell = config.shellShortcuts;
    return shell == null ? _read(config) : ShortcutsConfig.fromMap(shell);
  }

  @override
  void dispose() {
    _config?.removeListener(_reread);
    _config = null;
    _notMiracle?.removeListener(_onMiracle);
    _notMiracle = null;
    super.dispose();
  }
}
