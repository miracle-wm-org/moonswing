// What standalone Moonmonitor reads from the shell's `config.toml`:
// `[modules.system_monitor]` — the cadence, the history, the temperature unit,
// how CPU is counted and how a kill is confirmed — the same table the shell's
// bar module and Monitor tab read, so the two agree.
//
// Read, never written: the shell holds that file in memory and rewrites it
// whole on every settings edit, so a second writer would be overwritten — or
// would overwrite. It is edited in Settings (the shell's, or Moonsettings'),
// or by hand, and watched here (inotify), so an edit lands in an open
// Moonmonitor.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/system/system_monitor_config.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

/// `[modules.system_monitor]` out of the configuration table.
SystemMonitorConfig moonmonitorConfigFrom(Map<String, Object?> config) {
  Map<String, dynamic>? table(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  return SystemMonitorConfig.fromMap(
    table(table(config['modules'])?['system_monitor']),
  );
}

/// Applies the shell's configuration to the store, and keeps applying it.
class MoonmonitorConfig {
  MoonmonitorConfig(this.directory, {SystemStatsStore? store})
    : _store = store ?? SystemStatsStore.instance;

  final String directory;
  final SystemStatsStore _store;

  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _settle;

  /// Reads the file and hands the table to the store, which compares and does
  /// nothing when nothing moved.
  void apply() =>
      _store.configure(moonmonitorConfigFrom(readMoonswingConfig(directory)));

  /// Applies now, then on every change to `config.toml`. A directory that is
  /// not there is not watched: the defaults stand.
  void watch() {
    apply();
    final dir = Directory(directory);
    if (_watch != null || !dir.existsSync()) return;
    try {
      _watch = dir.watch().listen((event) {
        // The shell writes atomically, a temporary file renamed over this
        // one, so the rename's destination is what names it: one read for the
        // burst.
        if (!watchedPathsOf(event).any((p) => p.endsWith('/config.toml'))) {
          return;
        }
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 200), apply);
      });
    } catch (e) {
      debugPrint('moonmonitor: could not watch $directory: $e');
    }
  }

  void dispose() {
    _settle?.cancel();
    unawaited(_watch?.cancel());
  }
}
