// The standalone app: the dashboard and the accounts page in the app's own
// controls, the way to the shell's settings (or what to do without a shell),
// and `[code]` read from the shell's configuration.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_accounts/account_cards.dart';
import 'package:moonswing_accounts/github_token_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_accounts/gitlab_token_store.dart';
import 'package:moonswing_accounts/testing.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonlab/app/moonlab_app.dart';
import 'package:moonlab/app/moonlab_config.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonlab/github/github_store.dart';

import 'code_fakes.dart';

/// A press and release of a mouse [button] in the window.
Future<void> mouseButton(WidgetTester tester, int button) async {
  final gesture = await tester.startGesture(
    const Offset(600, 400),
    kind: PointerDeviceKind.mouse,
    buttons: button,
  );
  await gesture.up();
  await tester.pump();
}

void main() {
  late Directory tempDir;

  setUp(() => tempDir = Directory.systemTemp.createTempSync('moonlab-app'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  ({CodeStore code, GithubStore inbox}) stores({bool signedIn = false}) {
    final hub =
        GithubAccountStore.forTesting(
          client: FakeGithubClient(),
          tokens: GithubTokenStore(directory: '${tempDir.path}/state'),
        )..seed(
          stage: signedIn
              ? GithubAuthStage.signedIn
              : GithubAuthStage.signedOut,
          login: 'octocat',
        );
    final lab = GitlabAccountStore.forTesting(
      client: FakeGitlabClient(),
      tokens: GitlabTokenStore(directory: '${tempDir.path}/state'),
    )..seed(stage: GitlabAuthStage.signedOut);
    final inbox = GithubStore.forTesting(account: hub);
    final code = CodeStore.forTesting(
      github: hub,
      gitlab: lab,
      githubClient: FakeCodeGithubClient(),
      gitlabClient: FakeCodeGitlabClient(),
    );
    addTearDown(() {
      code.dispose();
      inbox.dispose();
      hub.dispose();
      lab.dispose();
    });
    return (code: code, inbox: inbox);
  }

  Future<void> pump(
    WidgetTester tester, {
    bool signedIn = false,
    Future<bool> Function(String category)? openShellSettings,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = stores(signedIn: signedIn);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MoonlabApp(
        settings: settings,
        store: s.code,
        inbox: s.inbox,
        openShellSettings: openShellSettings ?? (_) async => false,
      ),
    );
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
  }

  testWidgets('signed out, Connect goes to the accounts page', (tester) async {
    await pump(tester);
    // Laid out as every Moonswing app is: the shared header, and the pages in
    // the shared sidebar.
    expect(
      find.descendant(
        of: find.byType(MoonswingAppHeader),
        matching: find.text('Moonlab'),
      ),
      findsOneWidget,
    );
    Finder page(String label) => find.descendant(
      of: find.byType(MoonswingSidebar<MoonlabPage>),
      matching: find.text(label),
    );
    expect(page('Dashboard'), findsOneWidget);
    expect(page('Accounts'), findsOneWidget);
    expect(
      find.text('Everything waiting on you, in one place'),
      findsOneWidget,
    );

    await tester.tap(find.text('Connect an account'));
    await tester.pump();
    expect(find.byType(GithubAccountCard), findsOneWidget);
    expect(find.byType(GitlabAccountCard), findsOneWidget);
    expect(find.text('Sign in with GitHub'), findsOneWidget);
    // The accounts page is a document page: the shared page header.
    expect(
      find.descendant(
        of: find.byType(MoonswingPageHeader),
        matching: find.text('Accounts'),
      ),
      findsOneWidget,
    );

    await tester.tap(page('Dashboard'));
    await tester.pump();
    expect(
      find.text('Everything waiting on you, in one place'),
      findsOneWidget,
    );

    // The mouse's back and forward buttons step through the pages shown.
    await mouseButton(tester, kBackMouseButton);
    expect(find.byType(GithubAccountCard), findsOneWidget);
    await mouseButton(tester, kBackMouseButton);
    expect(
      find.text('Everything waiting on you, in one place'),
      findsOneWidget,
    );
    await mouseButton(tester, kForwardMouseButton);
    expect(find.byType(GithubAccountCard), findsOneWidget);
  });

  testWidgets(
    'the stale settings are the shell\'s, or the file\'s without it',
    (tester) async {
      final asked = <String>[];
      await pump(
        tester,
        signedIn: true,
        openShellSettings: (category) async {
          asked.add(category);
          return false;
        },
      );
      await tester.tap(find.byType(StandaloneIconButton).last);
      await tester.pump();
      expect(asked, ['shell']);
      expect(find.text('Moonswing is not running'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      expect(find.text('Moonswing is not running'), findsNothing);
    },
  );

  test('[code] and [modules.github] come from config.toml', () {
    final (code, github) = moonlabConfigFrom({
      'code': {'review_stale_days': 4, 'stale_days': 'soon'},
      'modules': {
        'github': {'participating_only': true},
      },
    });
    expect(code.reviewStaleDays, 4);
    // A wrong type costs that key.
    expect(code.staleDays, 7);
    expect(github.participatingOnly, isTrue);

    final (none, noGithub) = moonlabConfigFrom(const {});
    expect(none.reviewStaleDays, 2);
    expect(noGithub.participatingOnly, isFalse);
  });
}
