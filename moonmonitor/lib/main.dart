// Moonmonitor: the machine's CPU, memory, network, disks and every running
// process, as an app of its own.
//
// The monitor is `lib/monitor/`, over the stats store in `lib/system/` that
// the shell's `system_monitor` bar module leases too. The shell need not be
// running. `[system_monitor]` is read from
// `~/.config/moonmonitor/config.toml` and followed as it changes.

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
