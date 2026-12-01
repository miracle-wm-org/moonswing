import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/overview_page.dart';
import 'package:moonmonitor/monitor/process_table.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

/// The monitor's two pages.
enum MonitorPage { overview, processes }

/// The system monitor: the machine's hardware at a glance, and every process
/// on it — Moonmonitor's window, and the overview's Monitor tab.
///
/// **It must be told when it is visible.** The overview's [IndexedStack]
/// keeps a tab alive once built, so this widget's `State` would happily keep
/// polling while the user sits on Calendar. [active] gates that: the leases,
/// and with them the per-process `/proc` walk, are held only while it shows.
class MonitorView extends StatefulWidget {
  const MonitorView({super.key, required this.active, this.store});

  final bool active;

  /// Injected by tests. Null is the process-wide store.
  final SystemStatsStore? store;

  @override
  State<MonitorView> createState() => _MonitorViewState();
}

class _MonitorViewState extends State<MonitorView> {
  late final SystemStatsStore _store =
      widget.store ?? SystemStatsStore.instance;
  MonitorPage _page = MonitorPage.overview;

  bool _holdingLight = false;
  bool _holdingDetail = false;

  @override
  void initState() {
    super.initState();
    _syncLeases();
  }

  @override
  void didUpdateWidget(MonitorView old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _syncLeases();
  }

  @override
  void dispose() {
    _setLight(false);
    _setDetail(false);
    super.dispose();
  }

  /// Both pages want the process list — the overview shows process and thread
  /// counts, and it is where the disk poll is driven from — so the detail lease
  /// tracks visibility rather than the page.
  void _syncLeases() {
    _setLight(widget.active);
    _setDetail(widget.active);
  }

  void _setLight(bool want) {
    if (want == _holdingLight) return;
    _holdingLight = want;
    want ? _store.acquireLight() : _store.releaseLight();
  }

  void _setDetail(bool want) {
    if (want == _holdingDetail) return;
    _holdingDetail = want;
    want ? _store.acquireDetail() : _store.releaseDetail();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);

    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                MoonswingTab(
                  icon: MoonswingGlyph.gauge,
                  label: 'Overview',
                  selected: _page == MonitorPage.overview,
                  onTap: () => setState(() => _page = MonitorPage.overview),
                ),
                const SizedBox(width: 4),
                MoonswingTab(
                  icon: MoonswingGlyph.listUl,
                  label: 'Processes',
                  selected: _page == MonitorPage.processes,
                  onTap: () => setState(() => _page = MonitorPage.processes),
                ),
              ],
            ),
          ),
          Container(height: 1, color: theme.divider),
          Expanded(
            // IndexedStack again, for the same reason the overview uses one:
            // the process table owns sort, filter, and expansion state that
            // must survive a trip to the overview and back.
            child: IndexedStack(
              index: _page.index,
              sizing: StackFit.expand,
              children: [
                OverviewPage(store: _store),
                ProcessTable(store: _store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
