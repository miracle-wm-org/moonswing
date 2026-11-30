// Moonlab: the status of all of your code, as an app of its own.
//
// The dashboard is the shell's — the same code the overview's Code tab runs
// (`lib/code/`) — over the same accounts: GitHub and GitLab are linked once
// for every Moonswing app (`package:moonswing_accounts`), and each app follows
// the shared files, so a sign-in in the shell is one here and the other way
// round. The shell need not be running. `[code]` and `[modules.github]` are
// read from the shell's `config.toml` and followed as it changes.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/app/moonlab_app.dart';
import 'package:moonlab/app/moonlab_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MoonswingHost.instance = const StandaloneMoonswingHost();
  final directory = moonswingConfigDirectory();
  final settings = MoonswingSettingsStore(directory)..watch();
  MoonlabConfig(directory).watch();
  for (final account in [
    GithubAccountStore.instance.load,
    GithubAccountStore.instance.watch,
    GitlabAccountStore.instance.load,
    GitlabAccountStore.instance.watch,
  ]) {
    unawaited(account());
  }
  runApp(MoonlabApp(settings: settings));
}
