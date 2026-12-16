// Moonmonitor's window: the monitor, filling a `MoonswingStandaloneApp` drawn
// through the standalone host in the shell's theme.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/monitor/monitor_view.dart';
import 'package:moonmonitor/storage/storage_store.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

class MoonmonitorApp extends StatelessWidget {
  const MoonmonitorApp({
    super.key,
    required this.settings,
    this.store,
    this.storage,
  });

  final ValueNotifier<MoonswingSettings> settings;

  /// Injected by tests. Null is the process-wide store.
  final SystemStatsStore? store;

  /// The Storage page's store. Injected by tests; null is the process-wide
  /// one.
  final StorageStore? storage;

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Moonmonitor',
    settings: settings,
    // Tooltips, the filter's clear button and the kill confirmation float,
    // so the window has an overlay.
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => MoonmonitorHome(store: store, storage: storage),
        ),
      ],
    ),
  );
}

/// The monitor, under the header every Moonswing app's window has.
class MoonmonitorHome extends StatelessWidget {
  const MoonmonitorHome({super.key, this.store, this.storage});

  final SystemStatsStore? store;
  final StorageStore? storage;

  @override
  Widget build(BuildContext context) => MoonswingHost.of(context).wrapSurface(
    context,
    // A window is on screen while it is open: the leases are held for the
    // app's life.
    MonitorView(
      active: true,
      store: store,
      storage: storage,
      header: const MoonswingAppHeader(title: 'Moonmonitor'),
    ),
  );
}
