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
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Accounts',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.title,
                  fontWeight: FontWeight.w600,
                  color: style.popupForeground,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Linked once for every Moonswing app: these are the accounts '
                'the shell’s Settings › Accounts shows, and signing in or out '
                'here does it there too.',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  height: 1.4,
                  color: style.popupForeground.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 16),
              GithubAccountCard(store: github ?? GithubAccountStore.instance),
              const SizedBox(height: 12),
              GitlabAccountCard(store: gitlab ?? GitlabAccountStore.instance),
            ],
          ),
        ),
      ),
    );
  }
}
