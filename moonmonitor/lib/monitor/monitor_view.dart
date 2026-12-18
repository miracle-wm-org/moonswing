import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/overview_page.dart';
import 'package:moonmonitor/monitor/process_table.dart';
import 'package:moonmonitor/monitor/storage/storage_page.dart';
import 'package:moonmonitor/storage/storage_store.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

/// The narrowest a page of the monitor lays out: the process table's fixed
/// columns and a name beside them, the Overview page's tiles. Below it the
/// sidebar stays folded ([MoonswingAppScaffold.minBodyWidth]).
const double kMonitorMinPageWidth = 640;

/// The monitor's pages, in its sidebar's order.
enum MonitorPage {
  overview('Overview', MoonswingGlyph.gauge),
  processes('Processes', MoonswingGlyph.listUl),
  storage('Storage', MoonswingGlyph.server);

  const MonitorPage(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}

/// The system monitor: the machine's hardware at a glance, every process on
/// it, and what is filling its disks — Moonmonitor's window.
///
/// Laid out as every Moonswing app is ([MoonswingAppScaffold]): the pages in
/// a sidebar that folds to its icons, beside the page, and [header] over
/// both.
///
/// **It must be told when it is visible.** [active] gates the leases, and
/// with them the per-process `/proc` walk: they are held only while it shows,
/// so a monitor kept alive behind something else samples nothing.
class MonitorView extends StatefulWidget {
  const MonitorView({
    super.key,
    required this.active,
    this.store,
    this.storage,
    this.header,
  });

  final bool active;

  /// Moonmonitor's [MoonswingAppHeader]; null draws none.
  final Widget? header;

  /// Injected by tests. Null is the process-wide store.
  final SystemStatsStore? store;

  /// The Storage page's store. Injected by tests; null is the process-wide
  /// one.
  final StorageStore? storage;

  @override
  State<MonitorView> createState() => _MonitorViewState();
}

class _MonitorViewState extends State<MonitorView> {
  late final SystemStatsStore _store =
      widget.store ?? SystemStatsStore.instance;
  late final StorageStore _storage = widget.storage ?? StorageStore.instance;

  /// The page showing, and the way back and forward through the pages —
  /// what the mouse's back and forward buttons step along.
  final MoonswingHistory<MonitorPage> _page = MoonswingHistory(
    MonitorPage.overview,
  );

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
    _page.dispose();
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
  Widget build(BuildContext context) => MoonswingMouseNavigation.history(
    _page,
    child: ValueListenableBuilder<MonitorPage>(
      valueListenable: _page,
      builder: (context, shown, _) => _build(shown),
    ),
  );

  Widget _build(MonitorPage shown) => MoonswingAppScaffold(
    header: widget.header,
    minBodyWidth: kMonitorMinPageWidth,
    sidebar: MoonswingSidebar<MonitorPage>(
      items: [
        for (final page in MonitorPage.values)
          MoonswingSidebarItem(id: page, label: page.label, glyph: page.glyph),
      ],
      selected: shown,
      onSelected: (page) => _page.value = page,
      collapsed: _collapsed,
    ),
    // A sample landing rebuilds the pages, never the sidebar.
    body: ListenableBuilder(
      listenable: _store,
      // IndexedStack again, for the same reason the overview uses one: the
      // process table owns sort, filter, and expansion state that must
      // survive a trip to the overview page and back.
      builder: (context, _) => IndexedStack(
        index: shown.index,
        sizing: StackFit.expand,
        children: [
          OverviewPage(store: _store),
          ProcessTable(store: _store),
          // Its own store, which it listens to itself; told when it is the
          // page showing, since that — not being built — is what starts its
          // first scan.
          StoragePage(
            store: _storage,
            active: widget.active && shown == MonitorPage.storage,
          ),
        ],
      ),
    ),
  );
}
