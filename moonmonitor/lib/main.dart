// Moonmonitor: the machine's CPU, memory, network, disks and every running
// process, as an app of its own.
//
// The monitor is the shell's — the same code the overview's Monitor tab runs
// (`lib/monitor/`, over the stats store in `lib/system/`). The shell need not
// be running. `[modules.system_monitor]` is read from the shell's
// `config.toml` and followed as it changes.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/app/moonmonitor_app.dart';
import 'package:moonmonitor/app/moonmonitor_config.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MoonswingHost.instance = const StandaloneMoonswingHost();
  final directory = moonswingConfigDirectory();
  final settings = MoonswingSettingsStore(directory)..watch();
  MoonmonitorConfig(directory).watch();
  runApp(MoonmonitorApp(settings: settings));
}
