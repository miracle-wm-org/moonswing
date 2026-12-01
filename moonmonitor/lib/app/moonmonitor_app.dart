// Moonmonitor's window: the monitor — the same one the shell's overview shows
// on its Monitor tab — filling a `MoonswingStandaloneApp` drawn through the
// standalone host in the shell's theme.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/monitor/monitor_view.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

class MoonmonitorApp extends StatelessWidget {
  const MoonmonitorApp({super.key, required this.settings, this.store});

  final ValueNotifier<MoonswingSettings> settings;

  /// Injected by tests. Null is the process-wide store.
  final SystemStatsStore? store;

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Moonmonitor',
    settings: settings,
    // Tooltips, the filter's clear button and the kill confirmation float,
    // so the window has an overlay.
    child: Overlay(
      initialEntries: [
        OverlayEntry(builder: (context) => MoonmonitorHome(store: store)),
      ],
    ),
  );
}

/// The title, and the monitor under it.
class MoonmonitorHome extends StatelessWidget {
  const MoonmonitorHome({super.key, this.store});

  final SystemStatsStore? store;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return MoonswingHost.of(context).wrapSurface(
      context,
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
              child: Text(
                'Moonmonitor',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.title,
                  fontWeight: FontWeight.w600,
                  color: style.popupForeground,
                ),
              ),
            ),
            // A window is on screen while it is open: the leases are held for
            // the app's life, as the overview holds them while its tab shows.
            Expanded(child: MonitorView(active: true, store: store)),
          ],
        ),
      ),
    );
  }
}
