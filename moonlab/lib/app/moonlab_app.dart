// Moonlab's window: the dashboard — the same one the shell's overview shows on
// its Code tab — and the accounts it reads, filling a `MoonswingStandaloneApp`
// drawn through the standalone host in the shell's theme.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/app/accounts_page.dart';
import 'package:moonlab/app/shell_link.dart' as shell;
import 'package:moonlab/code/code_dashboard.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_store.dart';

/// Moonlab's two pages.
enum MoonlabPage { dashboard, accounts }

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

/// The header, and the page under it.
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
  MoonlabPage _page = MoonlabPage.dashboard;

  /// Said when the shell was asked for its Settings and nobody answered.
  bool _noShell = false;

  void _show(MoonlabPage page) => setState(() => _page = page);

  /// `[code]` is the shell's configuration, edited in its Settings › Shell ›
  /// Code Dashboard; Moonlab reads it and never writes it.
  Future<void> _openSettings() async {
    final opened = await widget.openShellSettings('shell');
    if (!mounted) return;
    setState(() => _noShell = !opened);
  }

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
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Row(
                children: [
                  Text(
                    'Moonlab',
                    style: TextStyle(
                      fontSize: MoonswingFontSizes.title,
                      fontWeight: FontWeight.w600,
                      color: style.popupForeground,
                    ),
                  ),
                  const Spacer(),
                  for (final page in MoonlabPage.values) ...[
                    const SizedBox(width: 6),
                    MoonswingOptionButton(
                      label: switch (page) {
                        MoonlabPage.dashboard => 'Dashboard',
                        MoonlabPage.accounts => 'Accounts',
                      },
                      selected: _page == page,
                      onTap: () => _show(page),
                    ),
                  ],
                ],
              ),
            ),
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
                index: _page.index,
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
      ),
    );
  }
}
