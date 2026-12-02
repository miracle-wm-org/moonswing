// Moonlab's accounts: GitHub and GitLab, linked here or anywhere else in
// Moonswing — the cards drive the stores every Moonswing app shares
// (`package:moonswing_accounts`), so an account linked here is the shell's
// Code tab's and bar module's too, and one linked there is already here.

import 'package:flutter/widgets.dart';
import 'package:moonswing_accounts/account_cards.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_host/moonswing_host.dart';

class MoonlabAccountsPage extends StatelessWidget {
  const MoonlabAccountsPage({super.key, this.github, this.gitlab});

  /// Injected by tests. Null is the process-wide store.
  final GithubAccountStore? github;
  final GitlabAccountStore? gitlab;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The page header and column every Moonswing app's pages share.
        const MoonswingPageHeader(
          title: 'Accounts',
          subtitle:
              'Linked once for every Moonswing app: these are the accounts '
              'the shell’s Settings › Accounts shows, and signing in or out '
              'here does it there too.',
        ),
        MoonswingPageColumn(
          padding: kMoonswingPagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GithubAccountCard(store: github ?? GithubAccountStore.instance),
              const SizedBox(height: 12),
              GitlabAccountCard(store: gitlab ?? GitlabAccountStore.instance),
            ],
          ),
        ),
      ],
    ),
  );
}
