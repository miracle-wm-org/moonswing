import 'package:flutter/widgets.dart';

import 'package:moonswing_core/quick_settings.dart';

/// Every module key a panel layout can name, in the order `main()` registers
/// them — what Settings › Panels & Layout offers a slot.
///
/// A list of its own rather than [Module.registeredKeys], because the settings
/// are also an app of their own (Moonsettings), which edits the layout without
/// the bar modules registered in it. `test/module_registry_test.dart` pins this
/// against the registry `main()` builds.
const List<String> kModuleKeys = [
  'workspaces',
  'media_player',
  'sound_control',
  'brightness',
  'battery',
  'weather',
  'clock',
  'dock',
  'system_monitor',
  'notifications',
  'network',
  'system',
  'system_tray',
  'launcher',
  'screenshot',
  'screen_recorder',
  'keyboard_layout',
  'keybinds',
  'github',
  'scratchpad',
  'stocks',
  'clipboard',
  'quick_settings',
  'mode',
  'calculator',
];

/// A module that exists in a bar.
///
/// Modules should be places in the "module" folder and extend this class.
abstract class Module {
  static final Map<String, Module> _registry = {};

  /// Registers a module in the global registry.
  ///
  /// Must be called before [AppConfig.load] so that config is applied.
  static void register(Module m) => _registry[m.configKey] = m;

  static final List<Module? Function(String key)> _resolvers = [];
  static final Map<String, Module> _resolved = {};

  /// Adds a way to answer for keys that are not registered by name — a
  /// `qml:` entry, whose module is a file the user wrote. Asked in the order
  /// added, after the registry; an answer is kept, so a key is one module
  /// however many bars name it.
  static void addResolver(Module? Function(String key) resolver) =>
      _resolvers.add(resolver);

  /// Looks up a module by the key a layout names it with: a registered one,
  /// or one a resolver answers for.
  static Module? lookup(String key) {
    final registered = _registry[key] ?? _resolved[key];
    if (registered != null) return registered;
    for (final resolver in _resolvers) {
      final module = resolver(key);
      if (module != null) return _resolved[key] = module;
    }
    return null;
  }

  /// All registered module keys, in registration order. Used by the settings
  /// UI to offer the set of modules a panel slot can contain.
  static Iterable<String> get registeredKeys => _registry.keys;

  static final _ModuleConfigNotifier _configChanges = _ModuleConfigNotifier();

  /// Fires once per [loadAll] in which some module's options actually moved.
  ///
  /// Module options are pushed *imperatively* — [loadAll] mutates each module's
  /// config in place and [builder] closes over it — so nothing about a module
  /// widget's inputs tells Flutter they changed. This is what says so; without it,
  /// toggling a `[modules.*]` option in the settings UI would silently do nothing
  /// until the next restart.
  ///
  /// Panels listen per module, so a `[modules.clock]` edit rebuilds the clock and
  /// nothing else.
  static Listenable get configChanges => _configChanges;

  /// Calls [loadConfig] on every registered module using [modulesMap], and
  /// fires [configChanges] if any of them took a new value.
  static void loadAll(Map<String, dynamic>? modulesMap) {
    var changed = false;
    for (final module in _registry.values) {
      // Type-tested, not cast: a `[modules.<key>]` that is not a table must
      // cost that module its options, not throw out of AppConfig.fromMap and
      // cost the user the whole config.
      final sub = modulesMap?[module.configKey];
      if (module.loadConfig(sub is Map<String, dynamic> ? sub : null)) {
        changed = true;
      }
    }
    // Once for the whole sweep, not once per module: `AppConfig.fromMap` calls
    // this, and `ConfigStore` notifies on every keystroke anywhere in the
    // settings UI.
    if (changed) _configChanges.fire();
  }

  /// Builds the standard module: a config parsed by [fromMap], handed to
  /// [builder]'s widget.
  ///
  /// Fourteen `Module` subclasses were this exact class modulo three identifiers;
  /// a new module is one call to this plus `Module.register` in `main()`.
  static Module simple<C>({
    required String configKey,
    required C Function(Map<String, dynamic>? map) fromMap,
    required Widget Function(BuildContext context, C config) builder,
    bool requiresMiracle = false,
    List<QuickSetting> Function()? quickSettings,
  }) =>
      _SimpleModule<C>(
        configKey,
        fromMap,
        builder,
        requiresMiracle,
        quickSettings,
      );

  /// A module with no options of its own: its `[modules.<key>]` table is
  /// ignored.
  static Module plain({
    required String configKey,
    required WidgetBuilder builder,
    bool requiresMiracle = false,
    List<QuickSetting> Function()? quickSettings,
  }) =>
      _SimpleModule<Null>(
        configKey,
        (_) => null,
        (context, _) => builder(context),
        requiresMiracle,
        quickSettings,
      );

  /// The widget builder for this module.
  WidgetBuilder get builder;

  /// The configuration key for this module.
  ///
  /// This must be unique so-as not to interfere with other
  /// modules.
  String get configKey;

  /// Whether the module is nothing but a view of Miracle WM's IPC — workspaces,
  /// the scratchpad. On any other compositor the panel leaves it out entirely,
  /// gap included, rather than drawing a control that can never work. See
  /// `MiracleManager.unsupported`.
  bool get requiresMiracle => false;

  /// What the module's right-click menu offers to change in place that is
  /// *not* a `[modules.<key>]` option on its settings page — the bell's
  /// silence. The page's own quick rows are added by the menu; this is only
  /// what the module alone can answer. Read each time the menu opens.
  List<QuickSetting> get quickSettings => const [];

  /// Loads the configuration for the given module, from the data at [configKey].
  ///
  /// Returns whether the options actually moved. [loadAll] runs on every
  /// `ConfigStore` notify — every keystroke anywhere in the settings UI — and only
  /// a true answer wakes [configChanges].
  bool loadConfig(Map<String, dynamic>? map);
}

/// [Module.configChanges] behind a `fire()` the registry can call;
/// `notifyListeners` is `@protected`.
class _ModuleConfigNotifier extends ChangeNotifier {
  void fire() => notifyListeners();
}

class _SimpleModule<C> extends Module {
  _SimpleModule(
    this.configKey,
    this._fromMap,
    this._builder,
    this.requiresMiracle,
    this._quickSettings,
  );

  @override
  final String configKey;

  @override
  final bool requiresMiracle;

  final C Function(Map<String, dynamic>? map) _fromMap;
  final Widget Function(BuildContext context, C config) _builder;
  final List<QuickSetting> Function()? _quickSettings;

  @override
  List<QuickSetting> get quickSettings => _quickSettings?.call() ?? const [];

  late C _config = _fromMap(null);

  /// The raw `[modules.<key>]` table [_config] was last built from, stringified —
  /// the `ConfigStore._restartSignature` idiom, for its reason: these `fromMap`s
  /// return a dozen unrelated types with no value equality between them, but the
  /// table they came from is always comparable. A false positive costs one
  /// rebuild; a false negative is impossible for the scalars and string lists
  /// these tables hold.
  ///
  /// Null until the first [loadConfig], so that one always counts as a change.
  String? _signature;

  @override
  bool loadConfig(Map<String, dynamic>? map) {
    final signature = '$map';
    if (_signature == signature) return false;
    _signature = signature;
    // Deliberately behind the guard: the system monitor's `fromMap` pushes
    // into `SystemStatsStore` as a side effect, and re-running that on every
    // keystroke is exactly what this is here to stop.
    _config = _fromMap(map);
    return true;
  }

  @override
  WidgetBuilder get builder => (context) => _builder(context, _config);
}
