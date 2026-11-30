// The accounts linked under Settings › Accounts, and the content read through
// them, as one ambient scope — so a bar module or a desktop widget that wants
// the user's GitHub inbox or Google calendar asks its context for the store the
// rest of the shell is already using, rather than reaching for a singleton or
// running a sign-in of its own.
//
//   final github = AccountsScope.githubOf(context);   // GithubAccountStore
//   github.withToken((token) => ...);
//   final calendar = AccountsScope.googleCalendarOf(context);
//   final lease = calendar.acquire(from, to);
//
// The scope hands out *stores*, not snapshots: each is a `ChangeNotifier` with
// its own leases, and a consumer listens to the one it reads (a
// `ListenableBuilder`, or `StoreSelector` for one value). So the lookup does
// not register a dependency — the stores are fixed for the life of a window,
// and the scope rebuilding must not rebuild every consumer — and it is safe
// from `initState`, which is where a lease is taken.
//
// Every root-owned window gets one (`_windowChrome` in `main.dart`). A popup
// lays out under a FlutterView of its own with nothing above it, so every
// lookup falls back to the process-wide instance rather than throwing: a
// popup's content sees the same account its opener does. Tests put a scope of
// their own above the widget they pump, with stores over fakes, which is the
// point of injecting through a scope at all.

import 'package:flutter/widgets.dart';

import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:moonswing_core/caldav/caldav_calendar_store.dart';
import 'package:moonlab/code/code_store.dart';
import 'package:moonswing_core/github/github_link_store.dart';
import 'package:moonlab/github/github_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/google/google_calendar_store.dart';

/// The shell's linked accounts and the content stores built on them.
class AccountsScope extends InheritedWidget {
  const AccountsScope({
    super.key,
    this.google,
    this.googleCalendar,
    this.github,
    this.githubNotifications,
    this.githubLinks,
    this.gitlab,
    this.caldav,
    this.caldavCalendar,
    this.code,
    required super.child,
  });

  /// The process-wide stores — what `_windowChrome` provides.
  AccountsScope.shell({super.key, required super.child})
    : google = GoogleAccountStore.instance,
      googleCalendar = GoogleCalendarStore.instance,
      github = GithubAccountStore.instance,
      githubNotifications = GithubStore.instance,
      githubLinks = GithubLinkStore.instance,
      gitlab = GitlabAccountStore.instance,
      caldav = CalDavAccountStore.instance,
      caldavCalendar = CalDavCalendarStore.instance,
      code = CodeStore.instance;

  /// The Google accounts — any number — and the access token behind each.
  /// Null falls through to [GoogleAccountStore.instance].
  final GoogleAccountStore? google;

  /// Every selected calendar of every Google account, leased by time window.
  final GoogleCalendarStore? googleCalendar;

  /// The GitHub account and the token behind every request.
  final GithubAccountStore? github;

  /// The GitHub notification inbox, polled under a lease.
  final GithubStore? githubNotifications;

  /// The titles behind links to GitHub issues and pull requests.
  final GithubLinkStore? githubLinks;

  /// The GitLab account — on gitlab.com or a self-managed instance — and the
  /// token behind every request.
  final GitlabAccountStore? gitlab;

  /// The CalDAV servers — any number — and the calendars on each.
  final CalDavAccountStore? caldav;

  /// Every chosen calendar of every CalDAV account, leased by time window.
  final CalDavCalendarStore? caldavCalendar;

  /// What every linked forge says is waiting on the user — the Code tab's.
  final CodeStore? code;

  static AccountsScope? _scope(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountsScope>();

  /// The Google accounts: [GoogleAccountStore.accounts], the sign-in, and
  /// [GoogleAccountStore.withAccessToken] for a request of a module's own.
  static GoogleAccountStore googleOf(BuildContext context) =>
      _scope(context)?.google ?? GoogleAccountStore.instance;

  /// The events of the calendars chosen under Settings › Accounts.
  static GoogleCalendarStore googleCalendarOf(BuildContext context) =>
      _scope(context)?.googleCalendar ?? GoogleCalendarStore.instance;

  /// The GitHub account: [GithubAccountStore.login], the sign-in, and
  /// [GithubAccountStore.withToken] for a request of a module's own.
  static GithubAccountStore githubOf(BuildContext context) =>
      _scope(context)?.github ?? GithubAccountStore.instance;

  /// The GitHub notification inbox.
  static GithubStore githubNotificationsOf(BuildContext context) =>
      _scope(context)?.githubNotifications ?? GithubStore.instance;

  /// What a link to a GitHub issue or pull request is called, read as the
  /// signed-in account.
  static GithubLinkStore githubLinksOf(BuildContext context) =>
      _scope(context)?.githubLinks ?? GithubLinkStore.instance;

  /// The GitLab account: [GitlabAccountStore.label], the connect, and
  /// [GitlabAccountStore.withToken] for a request of a module's own.
  static GitlabAccountStore gitlabOf(BuildContext context) =>
      _scope(context)?.gitlab ?? GitlabAccountStore.instance;

  /// The review requests, changes, issues and shipped work of every linked
  /// forge.
  static CodeStore codeOf(BuildContext context) =>
      _scope(context)?.code ?? CodeStore.instance;

  /// The CalDAV accounts: [CalDavAccountStore.accounts], their calendars and
  /// task lists, and [CalDavAccountStore.clientFor] for a request of a
  /// module's own.
  static CalDavAccountStore caldavOf(BuildContext context) =>
      _scope(context)?.caldav ?? CalDavAccountStore.instance;

  /// The events of the CalDAV calendars chosen under Settings › Calendar.
  static CalDavCalendarStore caldavCalendarOf(BuildContext context) =>
      _scope(context)?.caldavCalendar ?? CalDavCalendarStore.instance;

  @override
  bool updateShouldNotify(AccountsScope old) =>
      google != old.google ||
      googleCalendar != old.googleCalendar ||
      github != old.github ||
      githubNotifications != old.githubNotifications ||
      githubLinks != old.githubLinks ||
      gitlab != old.gitlab ||
      caldav != old.caldav ||
      caldavCalendar != old.caldavCalendar ||
      code != old.code;
}
