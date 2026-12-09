import 'package:flutter/foundation.dart';

import 'package:moonswing_core/request_controller.dart';

/// The Shell category that lists every module, each pushing its own page.
const String kModuleSettingsCategory = 'Modules';

/// The Shell category with a tab per configured panel.
const String kPanelsSettingsCategory = 'Panels & Layout';

/// The Shell category holding `[code]` — Moonlab's staleness thresholds.
const String kCodeSettingsCategory = 'Code Dashboard';

/// Which page of the settings to land on.
///
/// The sidebar category and the pages' own places are state seeded in
/// `initState`, so a route is a *starting point*, not a live address. It is
/// also what Moonsettings' command line spells (`app/arguments.dart`), which is
/// how the shell — which has no settings surface of its own — sends somebody
/// to one.
@immutable
class SettingsRoute {
  const SettingsRoute({
    this.category = 'shell',
    this.shellCategory,
    this.miracleCategory,
    this.module,
    this.panel,
    this.audioTab,
  });

  /// One panel's tab in Shell › Panels & Layout, named by its `[panels.<name>]`
  /// key — where a right-click on a bar's blank space goes.
  const SettingsRoute.panel(String name)
    : this(shellCategory: kPanelsSettingsCategory, panel: name);

  /// One module's own page inside Shell › Modules, named by its
  /// `[modules.<key>]` config key — `clock`, `screen_recorder`.
  const SettingsRoute.module(String key)
    : this(shellCategory: kModuleSettingsCategory, module: key);

  /// One of the settings sidebar ids: `network`, `bluetooth`, `display`,
  /// `audio`, `keyboard`, `power`, `default_apps`, `accounts`, `shell`,
  /// `shortcuts`, `miracle`, `my_computer`.
  final String category;

  /// A `_ShellCategory.title` inside the Shell pane, e.g. `Wallpaper`. Null
  /// lands on the category list.
  final String? shellCategory;

  /// A `_MiracleCategory.title` inside the Window Manager pane, e.g. `Gaps &
  /// Borders`. Null lands on that pane's category list.
  ///
  /// A second field rather than a rename of [shellCategory] to something
  /// neutral: the two panes are two nested `Navigator`s with two unrelated sets
  /// of category titles, and one field holding either would let a Shell route
  /// name a Window Manager category. `test/settings_search_test.dart` checks
  /// each against its own pane's list, which it can only do while they are
  /// separate.
  final String? miracleCategory;

  /// A `[modules.<key>]` config key inside [kModuleSettingsCategory], e.g.
  /// `clock`: that module's page is pushed over the module list. Null lands on
  /// the list itself.
  ///
  /// Keyed on the config key rather than the page's title, because the key is
  /// already in every module row's id — the catalogue derives this field from
  /// it, so a row cannot point at another module's page.
  final String? module;

  /// A `[panels.<name>]` key inside [kPanelsSettingsCategory]: that panel's
  /// tab is selected. Null, or a name no longer configured, lands on the first.
  final String? panel;

  /// One of the Audio page's tabs, `output` or `input`, for a route with
  /// [category] `audio`. Null lands on the first, Output.
  final String? audioTab;

  /// The settings with nothing asked for: the sidebar's first page.
  static const SettingsRoute home = SettingsRoute(category: 'network');

  /// The keyboard shortcut sheet — the compositor's bindings and the shell's
  /// own, which are edited there.
  static const SettingsRoute shortcuts = SettingsRoute(category: 'shortcuts');

  /// Where "Change background…" on the desktop goes.
  static const SettingsRoute background =
      SettingsRoute(shellCategory: 'Wallpaper');

  /// Where the desktop grid's own settings live.
  static const SettingsRoute desktop =
      SettingsRoute(shellCategory: 'Desktop Grid');

  /// The list of modules, each of which pushes its own page.
  static const SettingsRoute modules =
      SettingsRoute(shellCategory: kModuleSettingsCategory);

  /// Where the stock market widget's "Manage tickers" goes — the watchlist is
  /// a row on that module's page.
  static const SettingsRoute stocks = SettingsRoute.module('stocks');

  /// Where the keyboard layout popup's "Keyboard settings…" footer goes.
  ///
  /// A top-level category rather than a Shell one: the first six sidebar entries
  /// are the machine's hardware and Shell is this shell's own configuration, and
  /// an input source is the former.
  static const SettingsRoute keyboard = SettingsRoute(category: 'keyboard');

  /// The machine's power mode and the CPU and firmware knobs beneath it.
  ///
  /// A sidebar category of its own rather than a Shell one, for
  /// [keyboard]'s reason: it is the machine's state, not the shell's
  /// configuration. Shell › Power Button is the other "power" page, and that
  /// one *is* the shell's — what the physical key does.
  static const SettingsRoute power = SettingsRoute(category: 'power');

  /// The Audio page on its Output tab — the speakers and headphones.
  static const SettingsRoute audioOutput =
      SettingsRoute(category: 'audio', audioTab: 'output');

  /// The Audio page on its Input tab — the microphones.
  static const SettingsRoute audioInput =
      SettingsRoute(category: 'audio', audioTab: 'input');

  /// Where anything that needs an account linked goes — the GitHub popup's
  /// "Open Accounts settings", and any module or widget signed out of the
  /// service it reads.
  static const SettingsRoute accounts = SettingsRoute(category: 'accounts');

  /// Where anything offering to configure the *compositor* goes.
  static const SettingsRoute windowManager = SettingsRoute(category: 'miracle');

  /// Where the applications that open each kind of file are chosen — the
  /// default browser, file manager, image viewer.
  static const SettingsRoute defaultApps =
      SettingsRoute(category: 'default_apps');

  @override
  bool operator ==(Object other) =>
      other is SettingsRoute &&
      other.category == category &&
      other.shellCategory == shellCategory &&
      other.miracleCategory == miracleCategory &&
      other.module == module &&
      other.panel == panel &&
      other.audioTab == audioTab;

  @override
  int get hashCode => Object.hash(
    category,
    shellCategory,
    miracleCategory,
    module,
    panel,
    audioTab,
  );
}

/// The seam between "something on a shell surface wants the settings open at
/// a particular page" and whatever opens them.
///
/// The shell has no settings surface of its own: Moonsettings is an app, and
/// the shell's listener (`lib/moonswing_apps.dart`) starts it on the page the
/// route names. A seam rather than a call, so a widget test reads what was
/// asked for and starts nothing.
///
/// A [SignalController] with a payload. (Why not `InputTriggerStore`: see
/// the base.)
class SettingsController extends SignalController {
  SettingsController._();

  static final SettingsController instance = SettingsController._();

  @visibleForTesting
  factory SettingsController.forTesting() => SettingsController._();

  SettingsRoute? _pending;

  /// The route nothing has acted on yet, or null.
  SettingsRoute? get pending => _pending;

  /// Asks for the settings at [route].
  ///
  /// Never a toggle: it is reached from menu items that name a destination,
  /// and a "Change background…" that dismissed the settings would be nonsense.
  void open([SettingsRoute route = const SettingsRoute()]) {
    _pending = route;
    signal();
  }

  /// Called by the listener once it has acted on [pending].
  void consume() {
    _pending = null;
  }
}
