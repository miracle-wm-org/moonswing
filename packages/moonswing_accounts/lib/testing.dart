// Fakes for any test of a Moonswing app that reads an account: an offline
// [GithubClient] and [GitlabClient], the builder that makes a notification, and
// the waits a store's file I/O needs.
//
// A library of the package rather than a `test/` file, because the shell's
// tests, Moonlab's and this package's own all use it — and imported only by
// tests. Every store test takes a real lease on a real store, and none of them
// may reach for a network the runner does not have.

import 'dart:async';

import 'package:moonswing_accounts/github_api.dart';
import 'package:moonswing_accounts/gitlab_api.dart';

/// A client that answers from what it was handed, counts its calls, and opens
/// nothing.
class FakeGithubClient implements GithubClient {
  FakeGithubClient({
    this.deviceCode = const GithubDeviceCode(
      deviceCode: 'device-code',
      userCode: 'ABCD-1234',
      verificationUri: 'https://github.com/login/device',
      // Zero, so a test's poll loop runs at the speed of the event queue rather
      // than of a real sign-in.
      interval: 0,
      expiresIn: 900,
    ),
    List<GithubNotificationPage>? pages,
    List<GithubTokenResult>? tokenResults,
    this.login = 'octocat',
  }) : pages = pages ?? [const GithubNotificationPage(items: [])],
       tokenResults =
           tokenResults ?? [const GithubTokenGranted('access-token')];

  /// What [requestDeviceCode] answers, or the failure it throws instead.
  GithubDeviceCode deviceCode;
  GithubException? failDeviceCodeWith;

  /// Successive answers from [pollAccessToken]; the last one repeats.
  List<GithubTokenResult> tokenResults;
  GithubException? failTokenWith;

  /// Successive answers from [fetchNotifications]; the last one repeats.
  List<GithubNotificationPage> pages;
  GithubException? failFetchWith;

  /// When set, [fetchNotifications] never completes — the only way a test can
  /// hold the store in its loading state.
  bool pending = false;

  String login;
  GithubException? failWriteWith;

  /// What [fetchIssue] answers, by `owner/repo/number`; a missing one is the
  /// 404 GitHub sends.
  final Map<String, GithubIssue> issues = {};
  GithubException? failIssueWith;

  /// When set, [fetchIssue] waits on it — the way a test holds reads in
  /// flight to count them.
  Completer<void>? issueGate;
  final List<String> issueCalls = [];

  int deviceCodeCalls = 0;
  int tokenCalls = 0;
  int fetchCalls = 0;
  int loginCalls = 0;
  final List<String> markedRead = [];
  int markAllCalls = 0;

  /// What the last fetch was asked for, so a test can pin that a config change
  /// reached the request rather than only the store.
  String? lastModifiedSeen;
  bool participatingSeen = false;
  bool includeReadSeen = false;

  @override
  Future<GithubDeviceCode> requestDeviceCode({
    required String clientId,
    required String scopes,
  }) async {
    deviceCodeCalls++;
    final failure = failDeviceCodeWith;
    if (failure != null) throw failure;
    return deviceCode;
  }

  @override
  Future<GithubTokenResult> pollAccessToken({
    required String clientId,
    required String deviceCode,
  }) async {
    tokenCalls++;
    final failure = failTokenWith;
    if (failure != null) throw failure;
    return tokenResults.length == 1
        ? tokenResults.first
        : tokenResults.removeAt(0);
  }

  @override
  Future<String> fetchLogin(String token) async {
    loginCalls++;
    return login;
  }

  @override
  Future<GithubNotificationPage> fetchNotifications({
    required String token,
    String? lastModified,
    bool participating = false,
    bool includeRead = false,
  }) {
    fetchCalls++;
    lastModifiedSeen = lastModified;
    participatingSeen = participating;
    includeReadSeen = includeRead;
    if (pending) return Completer<GithubNotificationPage>().future;
    final failure = failFetchWith;
    if (failure != null) return Future.error(failure);
    return Future.value(pages.length == 1 ? pages.first : pages.removeAt(0));
  }

  @override
  Future<void> markThreadRead({
    required String token,
    required String id,
  }) async {
    final failure = failWriteWith;
    if (failure != null) throw failure;
    markedRead.add(id);
  }

  @override
  Future<GithubIssue> fetchIssue({
    required String token,
    required String owner,
    required String repo,
    required int number,
  }) async {
    final key = '$owner/$repo/$number';
    issueCalls.add(key);
    final gate = issueGate;
    if (gate != null) await gate.future;
    final failure = failIssueWith;
    if (failure != null) throw failure;
    final issue = issues[key];
    if (issue == null) throw const GithubException('Not found');
    return issue;
  }

  @override
  Future<void> markAllRead({
    required String token,
    DateTime? lastReadAt,
  }) async {
    markAllCalls++;
    final failure = failWriteWith;
    if (failure != null) throw failure;
  }
}

/// A GitLab instance that answers `/user` from what it was handed.
class FakeGitlabClient implements GitlabClient {
  FakeGitlabClient({
    this.user = const GitlabUser(id: 7, username: 'tanuki', name: 'Tanuki'),
  });

  GitlabUser user;
  GitlabException? failUserWith;

  /// When set, [fetchUser] waits on it — a connect held in flight.
  Completer<void>? userGate;

  int userCalls = 0;
  Uri? lastInstance;
  String? lastToken;

  @override
  Future<GitlabUser> fetchUser({
    required Uri instance,
    required String token,
  }) async {
    userCalls++;
    lastInstance = instance;
    lastToken = token;
    final gate = userGate;
    if (gate != null) await gate.future;
    final failure = failUserWith;
    if (failure != null) throw failure;
    return user;
  }
}

/// A notification with everything filled in, for the fields a test does not
/// care about.
GithubNotification testNotification({
  String id = '1',
  String title = 'Fix the thing',
  String repository = 'miracle-wm-org/moonswing',
  GithubSubjectType type = GithubSubjectType.pullRequest,
  String reason = 'review_requested',
  bool unread = true,
  DateTime? updatedAt,
  String url = 'https://github.com/miracle-wm-org/moonswing/pull/1',
}) => GithubNotification(
  id: id,
  title: title,
  repository: repository,
  repositoryUrl: 'https://github.com/$repository',
  type: type,
  reason: reason,
  unread: unread,
  updatedAt: updatedAt,
  url: url,
);

/// Waits until [done] holds, then [settle]s whatever it set off.
///
/// For work that leaves the isolate: `GithubTokenStore.read` is real file I/O,
/// answered from Dart's I/O thread whenever the disk gets to it, so no number
/// of event-loop turns is guaranteed to outlast it — on a loaded CI runner 24
/// did not, and the test asserted on a store that had not signed in yet. So
/// this waits on the state itself, with real (1ms) delays between looks, and
/// fails loudly rather than letting a test carry on against the wrong one.
Future<void> settleUntil(
  bool Function() done, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('settleUntil: condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  await settle();
}

/// Lets everything the store started off an `unawaited` call finish.
///
/// The store's `acquire()` is fire-and-forget by design — a widget's
/// `initState` cannot await a token read — so a test that wants to see what it
/// did has to let the event queue drain. Turns rather than a delay, so this
/// costs no wall-clock time and cannot flake on a loaded runner.
Future<void> settle([int turns = 24]) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
