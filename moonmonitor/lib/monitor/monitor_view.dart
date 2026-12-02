import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/overview_page.dart';
import 'package:moonmonitor/monitor/process_table.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

/// The narrowest a page of the monitor lays out: the process table's fixed
/// columns and a name beside them, the overview's tiles. Below it the sidebar
/// stays folded ([MoonswingAppScaffold.minBodyWidth]) — which it is at the
/// overview's smallest panel.
const double kMonitorMinPageWidth = 640;

/// The monitor's two pages, in its sidebar's order.
enum MonitorPage {
  overview('Overview', MoonswingGlyph.gauge),
  processes('Processes', MoonswingGlyph.listUl);

  const MonitorPage(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}

/// The system monitor: the machine's hardware at a glance, and every process
/// on it — Moonmonitor's window, and the overview's Monitor tab.
///
/// Laid out as every Moonswing app is ([MoonswingAppScaffold]): the pages in
/// a sidebar that folds to its icons, beside the page; [header] over both
/// where the monitor is a window of its own, none in the overview, whose
/// header is its own.
///
/// **It must be told when it is visible.** The overview's [IndexedStack]
/// keeps a tab alive once built, so this widget's `State` would happily keep
/// polling while the user sits on Calendar. [active] gates that: the leases,
/// and with them the per-process `/proc` walk, are held only while it shows.
class MonitorView extends StatefulWidget {
  const MonitorView({super.key, required this.active, this.store, this.header});

  final bool active;

  /// Moonmonitor's [MoonswingAppHeader]; null in the overview.
  final Widget? header;

  /// Injected by tests. Null is the process-wide store.
  final SystemStatsStore? store;

  @override
  State<MonitorView> createState() => _MonitorViewState();
}

class _MonitorViewState extends State<MonitorView> {
  late final SystemStatsStore _store =
      widget.store ?? SystemStatsStore.instance;
  MonitorPage _page = MonitorPage.overview;

  /// Whether the sidebar was last left folded, for the rest of the session.
  static bool _collapsedLast = false;

  late final ValueNotifier<bool> _collapsed = ValueNotifier(_collapsedLast)
    ..addListener(() => _collapsedLast = _collapsed.value);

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
    _collapsed.dispose();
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
  Widget build(BuildContext context) => MoonswingAppScaffold(
    header: widget.header,
    minBodyWidth: kMonitorMinPageWidth,
    sidebar: MoonswingSidebar<MonitorPage>(
      items: [
        for (final page in MonitorPage.values)
          MoonswingSidebarItem(id: page, label: page.label, glyph: page.glyph),
      ],
      selected: _page,
      onSelected: (page) => setState(() => _page = page),
      collapsed: _collapsed,
    ),
    // A sample landing rebuilds the pages, never the sidebar.
    body: ListenableBuilder(
      listenable: _store,
      // IndexedStack again, for the same reason the overview uses one: the
      // process table owns sort, filter, and expansion state that must
      // survive a trip to the overview page and back.
      builder: (context, _) => IndexedStack(
        index: _page.index,
        sizing: StackFit.expand,
        children: [
          OverviewPage(store: _store),
          ProcessTable(store: _store),
        ],
      ),
    ),
  );
}
