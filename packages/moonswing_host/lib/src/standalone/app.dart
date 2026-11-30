// The window a standalone client runs in: the shell's settings read and
// watched, the standalone host above the client, the theme's type size as a
// text scale, and the theme's popup surface behind it.

import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

/// A Moonswing client as an app of its own.
///
/// ```dart
/// void main() {
///   WidgetsFlutterBinding.ensureInitialized();
///   runApp(MoonswingStandaloneApp(
///     title: 'My tool',
///     settings: MoonswingSettingsStore(moonswingConfigDirectory())..watch(),
///     child: const MyClient(),
///   ));
/// }
/// ```
///
/// [child] is built once and kept: a theme change restyles it through the
/// host, never rebuilds it from here. It has no `Navigator` — a client that
/// floats anything (every standalone control that opens a list, a picker or
/// a confirm does) puts an `Overlay` at its root.
class MoonswingStandaloneApp extends StatefulWidget {
  const MoonswingStandaloneApp({
    super.key,
    required this.title,
    required this.settings,
    required this.child,
    this.host = const StandaloneMoonswingHost(),
  });

  final String title;

  /// The shell's settings, kept current. The app does not dispose it.
  final ValueNotifier<MoonswingSettings> settings;
  final Widget child;
  final MoonswingHost host;

  @override
  State<MoonswingStandaloneApp> createState() => _MoonswingStandaloneAppState();
}

class _MoonswingStandaloneAppState extends State<MoonswingStandaloneApp> {
  @override
  void initState() {
    super.initState();
    // Anything the client reaches outside the scope (a store posting a
    // notification at start-up) finds the same host.
    MoonswingHost.instance ??= widget.host;
  }

  @override
  Widget build(BuildContext context) => MoonswingSettingsScope(
    settings: widget.settings,
    child: MoonswingHostScope(
      host: widget.host,
      child: ValueListenableBuilder<MoonswingSettings>(
        valueListenable: widget.settings,
        builder: (context, settings, client) => WidgetsApp(
          title: widget.title,
          color: settings.style.accent,
          debugShowCheckedModeBanner: false,
          builder: (context, _) => MediaQuery(
            // The theme's `font_size` is a scale, as it is in the shell: the
            // whole type scale moves as one, and no box grows with it.
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(settings.fontSize / kBaseFontSize),
            ),
            child: DefaultTextStyle(
              style: TextStyle(
                fontFamily: settings.style.fontFamily,
                fontSize: MoonswingFontSizes.body,
                color: settings.style.popupForeground,
              ),
              child: ColoredBox(
                color: settings.style.opaqueFill,
                child: client,
              ),
            ),
          ),
        ),
        child: widget.child,
      ),
    ),
  );
}
