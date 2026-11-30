// The overview's Code tab is Moonlab's dashboard (the `moonlab` package),
// embedded through the shell's host: drawn with the shell's own controls, its
// links going where the overview sends them.

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonlab/code/code_dashboard.dart';
import 'package:moonlab/code/code_github.dart';
import 'package:moonlab/code/code_gitlab.dart';
import 'package:moonlab/code/code_model.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_store.dart';
import 'package:moonswing_accounts/github_token_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_accounts/gitlab_token_store.dart';
import 'package:moonswing_accounts/testing.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing/shell_host.dart';

void main() {
  testWidgets('the shell draws the dashboard in its own controls', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('code-tab');
    addTearDown(() => dir.deleteSync(recursive: true));
    final hub = GithubAccountStore.forTesting(
      client: FakeGithubClient(),
      tokens: GithubTokenStore(directory: dir.path),
    )..seed(stage: GithubAuthStage.signedOut);
    final lab = GitlabAccountStore.forTesting(
      client: FakeGitlabClient(),
      tokens: GitlabTokenStore(directory: dir.path),
    )..seed(stage: GitlabAuthStage.signedOut);
    final inbox = GithubStore.forTesting(account: hub);
    final code = CodeStore.forTesting(
      github: hub,
      gitlab: lab,
      githubClient: _NoGithub(),
      gitlabClient: _NoGitlab(),
    );
    addTearDown(() {
      code.dispose();
      inbox.dispose();
      hub.dispose();
      lab.dispose();
    });

    var accounts = 0;
    var settings = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeScope(
          theme: const ThemeConfig(),
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => MoonswingHostScope(
                  host: const ShellMoonswingHost(),
                  child: CodeDashboard(
                    active: true,
                    store: code,
                    inbox: inbox,
                    onOpenAccounts: () => accounts++,
                    onOpenSettings: () => settings++,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();

    expect(
      find.text('Everything waiting on you, in one place'),
      findsOneWidget,
    );
    // The host's button is the shell's settings button.
    expect(find.byType(SettingsActionButton), findsOneWidget);
    await tester.tap(find.text('Connect an account'));
    expect(accounts, 1);
    expect(settings, 0);
  });
}

/// Signed out, nothing is read; a read would be a failure of the test.
class _NoGithub implements CodeGithubClient {
  @override
  Future<CodeSnapshot> fetch({
    required String token,
    required String login,
    required DateTime since,
  }) => throw StateError('read while signed out');
}

class _NoGitlab implements CodeGitlabClient {
  @override
  Future<CodeSnapshot> fetchDashboard({
    required Uri instance,
    required String token,
    required String username,
    required DateTime since,
  }) => throw StateError('read while signed out');

  @override
  Future<void> markTodoDone({
    required Uri instance,
    required String token,
    required String id,
  }) => throw StateError('write while signed out');

  @override
  Future<void> markAllTodosDone({
    required Uri instance,
    required String token,
  }) => throw StateError('write while signed out');
}
