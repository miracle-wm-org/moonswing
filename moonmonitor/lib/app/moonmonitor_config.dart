// What standalone Moonmonitor reads from `~/.config/moonmonitor/config.toml`:
// `[system_monitor]` — the cadence, the history, the temperature unit, how CPU
// is counted and how a kill is confirmed — which the shell loads too, for its
// bar module, so the two agree.
//
// Read, never written: Moonsettings and the shell each hold the file in memory
// and reconcile their writes (`ConfigStore`), which another writer would have
// to as well. It is edited in Settings, or by hand, and watched here (inotify),
// so an edit lands in an open Moonmonitor.

import 'dart:async';
import 'dart:io';

import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/system/system_monitor_config.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

/// The table out of the whole configuration (`readMoonswingConfig`), where it is
/// `modules.system_monitor`.
SystemMonitorConfig moonmonitorConfigFrom(Map<String, Object?> config) {
  Map<String, dynamic>? table(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  return SystemMonitorConfig.fromMap(
    table(table(config['modules'])?['system_monitor']),
  );
}

/// Applies the configuration to the store, and keeps applying it.
class MoonmonitorConfig {
  MoonmonitorConfig(this.directory, {SystemStatsStore? store})
    : _store = store ?? SystemStatsStore.instance;

  /// The shell's configuration directory, which the app's is beside.
  final String directory;
  final SystemStatsStore _store;

  StreamSubscription<FileSystemEvent>? _watch;
  bool _disposed = false;

  /// Reads the configuration and hands the table to the store, which compares and does
  /// nothing when nothing moved.
  void apply() =>
      _store.configure(moonmonitorConfigFrom(readMoonswingConfig(directory)));

  /// Applies now, then on every change to `~/.config/moonmonitor/config.toml`.
  void watch() {
    apply();
    _watch ??= watchAppConfig(directory, 'moonmonitor', () {
      if (!_disposed) apply();
    }, create: true);
  }

  void dispose() {
    _disposed = true;
    unawaited(_watch?.cancel());
  }
}
