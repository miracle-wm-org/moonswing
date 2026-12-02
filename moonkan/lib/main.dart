// Moonkan: the Moonswing todo board as an app of its own.
//
// The board is the shell's — the same code the overview's Kanban tab runs
// (`lib/todo/`), over the same database in `$XDG_DATA_HOME/moonswing/`, so a
// card moved here is moved there. The shell need not be running; when it is,
// each sees the other's edits as they land (see `TodoStore`). What it needs
// from around it comes from `package:moonswing_host`'s standalone host, and
// its GitHub links are read as the GitHub account every Moonswing app shares
// (`package:moonswing_accounts`), so they are chips here as in the overview.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/github_link_chip.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonkan/app/moonkan_app.dart';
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
  runApp(MoonkanApp(settings: settings, store: store, host: host));
}
