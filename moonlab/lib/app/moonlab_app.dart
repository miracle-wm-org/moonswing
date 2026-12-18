// Moonlab's window: the dashboard and the accounts it reads, filling a
// `MoonswingStandaloneApp` drawn through the standalone host in the shell's
// theme.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/app/accounts_page.dart';
import 'package:moonlab/app/shell_link.dart' as shell;
import 'package:moonlab/code/code_dashboard.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_store.dart';

/// Moonlab's two pages, in its sidebar's order.
enum MoonlabPage {
  dashboard('Dashboard', MoonswingGlyph.pullRequest),
  accounts('Accounts', MoonswingGlyph.user);

  const MoonlabPage(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}

class MoonlabApp extends StatelessWidget {
  const MoonlabApp({
    super.key,
    required this.settings,
    this.store,
    this.inbox,
    this.openShellSettings = shell.openShellSettings,
  });

  final ValueNotifier<MoonswingSettings> settings;

  /// Injected by tests. Null is the process-wide store.
  final CodeStore? store;
  final GithubStore? inbox;

  /// Asks a running shell to open its Settings; injected by tests.
  final Future<bool> Function(String category) openShellSettings;

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Moonlab',
    settings: settings,
    // Tooltips and the controls' lists float, so the window has an overlay.
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => MoonlabHome(
            store: store,
            inbox: inbox,
            openShellSettings: openShellSettings,
          ),
        ),
      ],
    ),
  );
}

/// The layout every Moonswing app has ([MoonswingAppScaffold]): the header,
/// and the pages in a sidebar that folds to its icons, beside the page.
class MoonlabHome extends StatefulWidget {
  const MoonlabHome({
    super.key,
    this.store,
    this.inbox,
    this.openShellSettings = shell.openShellSettings,
  });

  final CodeStore? store;
  final GithubStore? inbox;
  final Future<bool> Function(String category) openShellSettings;

  @override
  State<MoonlabHome> createState() => _MoonlabHomeState();
}

class _MoonlabHomeState extends State<MoonlabHome> {
  /// The page showing, and the way back and forward through the pages —
  /// what the mouse's back and forward buttons step along.
  final MoonswingHistory<MoonlabPage> _page = MoonswingHistory(
    MoonlabPage.dashboard,
  );

  /// Said when the shell was asked for its Settings and nobody answered.
  bool _noShell = false;

  /// Whether the sidebar is folded, for as long as the window is open.
  final ValueNotifier<bool> _collapsed = ValueNotifier(false);

  @override
  void dispose() {
    _collapsed.dispose();
    _page.dispose();
    super.dispose();
  }

  void _show(MoonlabPage page) => _page.value = page;

  /// `[code]` is the shell's configuration, edited in its Settings › Shell ›
  /// Code Dashboard; Moonlab reads it and never writes it.
  Future<void> _openSettings() async {
    final opened = await widget.openShellSettings('shell');
    if (!mounted) return;
    setState(() => _noShell = !opened);
  }

  @override
  Widget build(BuildContext context) => MoonswingHost.of(context).wrapSurface(
    context,
    MoonswingMouseNavigation.history(
      _page,
      child: ValueListenableBuilder<MoonlabPage>(
        valueListenable: _page,
        builder: (context, shown, _) => _buildPage(shown),
      ),
    ),
  );

  Widget _buildPage(MoonlabPage shown) => MoonswingAppScaffold(
    header: const MoonswingAppHeader(title: 'Moonlab'),
    sidebar: MoonswingSidebar<MoonlabPage>(
      items: [
        for (final page in MoonlabPage.values)
          MoonswingSidebarItem(id: page, label: page.label, glyph: page.glyph),
      ],
      selected: shown,
      onSelected: _show,
      collapsed: _collapsed,
    ),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_noShell)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: MoonswingBanner(
              title: 'Moonswing is not running',
              message:
                  'When things go stale is [code] in '
                  '~/.config/moonswing/config.toml — review_stale_days, '
                  'stale_days, issue_stale_days. Moonlab follows the file '
                  'as it changes.',
              action: MoonswingActionButton(
                label: 'Dismiss',
                compact: true,
                onTap: () => setState(() => _noShell = false),
              ),
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: shown.index,
            children: [
              CodeDashboard(
                active: true,
                store: widget.store,
                inbox: widget.inbox,
                onOpenAccounts: () => _show(MoonlabPage.accounts),
                onOpenSettings: _openSettings,
              ),
              MoonlabAccountsPage(
                github: widget.store?.github,
                gitlab: widget.store?.gitlab,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
