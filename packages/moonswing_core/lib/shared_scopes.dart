// The scopes every Moonswing settings surface reads — the theme and the live
// config — apart from the shell-only ones in `scopes.dart` (the compositor,
// the bar, the display), so Moonsettings can read them without the shell.
// `scopes.dart` re-exports this file, so a shell file asks for either there.

import 'package:flutter/widgets.dart';
import 'package:moonswing_core/config.dart';

/// The nearest [S], or a [FlutterError] naming the missing scope — the
/// `WindowRegistry.of` pattern, so a widget built outside its provider fails
/// with a diagnosis instead of a bare null-check crash.
S requireScope<S extends InheritedWidget>(BuildContext context, String provider) {
  final scope = context.dependOnInheritedWidgetOfExactType<S>();
  assert(() {
    if (scope == null) {
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary('No $S found in context.'),
        ErrorDescription(
          '${context.widget.runtimeType} widgets must be built inside a '
          '$provider, which is what provides the $S.',
        ),
        context.describeOwnershipChain(
            'The ownership chain for the affected widget is'),
      ]);
    }
    return true;
  }());
  return scope!;
}

/// Provides the live [AppConfig] — the typed view of `config.toml` as the user is
/// editing it — to the widget subtree.
///
/// Never constructed outside `LiveConfigProvider`, the [ThemeScope] rule.
///
/// The value cannot be read from `build` at its source: `ConfigStore.appConfig`
/// rebuilds the whole typed config and re-applies every module's options as a
/// side effect, so the root derives it in a listener and publishes it here. What
/// that buys is the rebuild *boundary* — `ConfigStore` notifies on every
/// keystroke anywhere in the settings UI.
///
/// Window *geometry* is not in here: anchor, height and layer are frozen at
/// startup because the native surface was created from them, and the startup
/// snapshot stays on `MoonswingRoot.appConfig`.
class LiveConfigScope extends InheritedWidget {
  const LiveConfigScope({
    super.key,
    required this.config,
    required super.child,
  });

  final AppConfig config;

  static AppConfig of(BuildContext context) =>
      requireScope<LiveConfigScope>(context, 'LiveConfigProvider').config;

  static AppConfig? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiveConfigScope>()?.config;

  /// Value equality, not identity: `ConfigStore.appConfig` mints a fresh
  /// [AppConfig] on every read, so identity would make every keystroke a
  /// change and undo the whole point of the scope.
  @override
  bool updateShouldNotify(LiveConfigScope old) => config != old.config;
}

/// Provides [ThemeConfig] to the widget subtree.
///
/// Never constructed directly outside `ThemeProvider` — see the theming
/// section of CLAUDE.md.
class ThemeScope extends InheritedWidget {
  const ThemeScope({
    super.key,
    required this.theme,
    required super.child,
  });

  final ThemeConfig theme;

  static ThemeConfig of(BuildContext context) =>
      requireScope<ThemeScope>(context, 'ThemeProvider').theme;

  static ThemeConfig? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeScope>()?.theme;

  @override
  bool updateShouldNotify(ThemeScope old) => theme != old.theme;
}
