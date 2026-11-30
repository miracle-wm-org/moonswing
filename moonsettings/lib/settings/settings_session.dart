import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// What the settings need to know about the session from whatever embeds
/// them: whether the compositor is *not* Miracle WM, which greys out the
/// Window Manager pane and keeps its rows out of the search.
///
/// A listenable, because it can be settled after the settings opened — the
/// shell's `MiracleManager` asks an i3-compatible socket and waits for an
/// answer. With no session above it the compositor is taken to be Miracle,
/// which is what a page pumped alone in a test wants.
class SettingsSession extends InheritedWidget {
  const SettingsSession({
    super.key,
    required this.notMiracle,
    required super.child,
  });

  final ValueListenable<bool> notMiracle;

  static final ValueListenable<bool> _miracle = ValueNotifier(false);

  /// The nearest session's answer, without subscribing to the scope: a
  /// consumer listens to the listenable itself.
  static ValueListenable<bool> notMiracleOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsSession>()?.notMiracle ??
      _miracle;

  @override
  bool updateShouldNotify(SettingsSession oldWidget) =>
      notMiracle != oldWidget.notMiracle;
}
