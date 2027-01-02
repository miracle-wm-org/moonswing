// Mooncalc: calculations, unit conversions, number bases and times, as an app of
// its own.
//
// The arithmetic is `lib/calc/`, which the shell's launcher answers the same
// queries from — so `5 km to mi` comes to the same thing in either. The shell
// need not be running; its theme is read from `~/.config/moonswing/` and
// followed as it changes.
//
// `mooncalc converter` (or `scientific`, `programmer`, `time`) opens on that page.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:mooncalc/app/mooncalc_app.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  MoonswingHost.instance = const StandaloneMoonswingHost();
  final settings = MoonswingSettingsStore(moonswingConfigDirectory())..watch();
  final page = arguments.isEmpty ? null : MooncalcPage.named(arguments.first);
  runApp(
    MooncalcApp(
      settings: settings,
      initialPage: page ?? MooncalcPage.calculator,
    ),
  );
}
