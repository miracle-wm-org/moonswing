// Two apps, one account: what one store writes, another store watching the
// same directory adopts — a sign-in, a different account, a sign-out.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/github_token_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_accounts/gitlab_token_store.dart';
import 'package:moonswing_accounts/src/credential_file.dart';
import 'package:moonswing_accounts/testing.dart';

void main() {
  late Directory tempDir;

  setUp(() => tempDir = Directory.systemTemp.createTempSync('accounts-'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  test('the state directory is XDG_STATE_HOME\'s, else ~/.local/state', () {
    expect(
      moonswingStateDirectory({'XDG_STATE_HOME': '/s', 'HOME': '/h'}),
      '/s/moonswing',
    );
    expect(
      moonswingStateDirectory({'HOME': '/h'}),
      '/h/.local/state/moonswing',
    );
  });

  test(
    'a token is written whole, private, and with nothing left beside it',
    () async {
      final tokens = GithubTokenStore(directory: '${tempDir.path}/state');
      expect(await tokens.write('secret'), isTrue);
      expect(await tokens.read(), 'secret');
      final mode = File(tokens.path).statSync().mode & 0x1FF;
      expect(mode, 0x180); // 0600
      expect(Directory('${tempDir.path}/state').listSync(), hasLength(1));
    },
  );

  group('GitHub', () {
    GithubAccountStore app(FakeGithubClient client) =>
        GithubAccountStore.forTesting(
          client: client,
          tokens: GithubTokenStore(directory: '${tempDir.path}/state'),
        );

    test(
      'a sign-in in one app signs the other in, and a sign-out out',
      () async {
        final shell = app(FakeGithubClient());
        final lab = app(FakeGithubClient(login: 'octocat'));
        await shell.load();
        await lab.load();
        await lab.watch();
        expect(lab.signedIn, isFalse);

        await shell.signIn();
        expect(shell.signedIn, isTrue);
        await settleUntil(() => lab.signedIn && lab.login == 'octocat');
        expect(lab.token, 'access-token');

        await shell.signOut();
        await settleUntil(() => !lab.signedIn);
        expect(lab.token, isNull);

        shell.dispose();
        lab.dispose();
      },
    );

    test('an app\'s own write changes nothing it holds', () async {
      final client = FakeGithubClient();
      final shell = app(client);
      await shell.load();
      await shell.watch();
      await shell.signIn();
      final logins = client.loginCalls;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      // No re-adoption of its own token, so no second `/user`.
      expect(client.loginCalls, logins);
      expect(shell.signedIn, isTrue);
      shell.dispose();
    });
  });

  group('GitLab', () {
    GitlabAccountStore app() => GitlabAccountStore.forTesting(
      client: FakeGitlabClient(),
      tokens: GitlabTokenStore(directory: '${tempDir.path}/state'),
    );

    test(
      'a connect in one app connects the other, and a sign-out out',
      () async {
        final shell = app();
        final lab = app();
        await shell.load();
        await lab.load();
        await lab.watch();

        expect(
          await shell.connect(host: 'git.example.org', token: 'glpat-x'),
          isTrue,
        );
        await settleUntil(() => lab.signedIn);
        expect(lab.host, 'git.example.org');
        expect(lab.username, 'tanuki');

        await shell.signOut();
        await settleUntil(() => !lab.signedIn);

        shell.dispose();
        lab.dispose();
      },
    );
  });
}
