// Moonkan: the Moonswing todo board as an app of its own.
//
// The board is `lib/todo/`, over the database in `$XDG_DATA_HOME/moonkan/` —
// the one the shell's clock popup lists today's cards from and its sync
// writes to, so a card finished there is finished here. The shell need not be
// running; when it is, each sees the other's edits as they land (see
// `TodoStore`). What it needs
// from around it comes from `package:moonswing_host`'s standalone host, and
// its GitHub links are read as the GitHub account every Moonswing app shares
// (`package:moonswing_accounts`), so a link is a chip with its title.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/github_link_chip.dart';
import 'package:moonswing_host/app_launcher.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonkan/app/moonkan_app.dart';
import 'package:moonkan/app/shell_task_list_sync.dart';
import 'package:moonkan/todo/todo_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final host = StandaloneMoonswingHost(chips: GithubLinkChips.of());
  MoonswingHost.instance = host;
  final settings = MoonswingSettingsStore(moonswingConfigDirectory())..watch();
  // The account a card's GitHub links are read as — followed, so a sign-in
  // or sign-out in the shell or Moonlab turns the chips on or off here.
  final github = GithubAccountStore.instance;
  unawaited(github.load());
  unawaited(github.watch());
  final store = TodoStore.instance
    ..onReminder = (summary, body) =>
        unawaited(host.notify(appName: 'Todo', summary: summary, body: body));
  // Reads the board, and — if no shell holds the day's duties — makes
  // today's recurring copies and posts what is due.
  unawaited(store.start());
  // The task list is the shell's to sync; the page it is linked on is here,
  // and asks the shell.
  final sync = ShellTaskListSync(store: store)..start();
  runApp(
    MoonkanApp(
      settings: settings,
      store: store,
      host: host,
      sync: sync,
      onOpenAccounts: () => unawaited(_openAccounts(host)),
    ),
  );
}

/// Settings › Accounts, where a CalDAV server is signed in to: Moonsettings,
/// started on that page. One that will not start is said, not swallowed.
Future<void> _openAccounts(StandaloneMoonswingHost host) async {
  final start = await startMoonswingApp(MoonswingApp.moonsettings, const [
    'accounts',
  ]);
  if (start.problem case final problem?) {
    await host.notify(
      appName: 'Moonkan',
      summary: 'Settings could not be opened',
      body: problem,
    );
  }
}
