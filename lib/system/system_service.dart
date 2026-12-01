// Start-up for the system monitor: hand `[modules.system_monitor]` to the
// stats store and keep it in step with edits made in Settings.
//
// The store and the Monitor tab are Moonmonitor's (`moonmonitor/`), which
// cannot see `ConfigStore`; standalone, Moonmonitor reads the same table from
// the file (`moonmonitor/lib/app/moonmonitor_config.dart`).

import 'package:moonmonitor/system/system_monitor_config.dart';
import 'package:moonmonitor/system/system_stats_store.dart';
import 'package:moonswing_core/config_store.dart';

/// Configures [SystemStatsStore.instance] from the live config and keeps it in
/// step with edits made in the settings UI.
///
/// Deliberately does not start polling: the first lease does that, so a shell
/// with no system-monitor module and the tab unopened reads nothing at all.
void startSystemStatsService() {
  SystemMonitorConfig read() => SystemMonitorConfig.fromMap(
    ConfigStore.instance.get<Map<String, dynamic>>([
      'modules',
      'system_monitor',
    ]),
  );

  // `configure` compares, so a settings keystroke elsewhere costs one parse of
  // an eight-key table and nothing more.
  void apply() => SystemStatsStore.instance.configure(read());

  apply();
  ConfigStore.instance.addListener(apply);
}
