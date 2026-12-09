// The task-list sync as it is told from the process that runs it to one that
// does not: the shell answers `org.moonswing.Shell1`'s `TaskListStatus` with
// [TaskListStatus.encode], and Moonkan reads the answer with
// [TaskListStatus.decode].
//
// Here, in the package both ends depend on, so the two cannot spell a key
// differently — and pure, so the round trip is a unit test. The names of the
// bus, the object and the methods are here for the same reason.

import 'dart:convert';

import 'package:caldav/caldav_client.dart';

import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_database.dart';

/// The shell's bus name, object and interface — `lib/control/control_api.dart`
/// in the shell, which Moonkan cannot import; the shell's tests pin them to it.
const String kTaskListBusName = 'org.moonswing.Shell';
const String kTaskListObjectPath = '/org/moonswing/Shell';
const String kTaskListInterface = 'org.moonswing.Shell1';

/// The methods, and the signal the shell emits when an answer would differ.
abstract final class TaskListMethod {
  /// `() → s`: a [TaskListStatus], encoded.
  static const String status = 'TaskListStatus';

  /// `(s url, b replace) → s`: where the replaced board was saved, or empty.
  static const String link = 'LinkTaskList';

  /// `()`.
  static const String unlink = 'UnlinkTaskList';

  /// `() → s`: why the run failed, or empty.
  static const String sync = 'SyncTaskList';

  /// `()`: looks for task lists again.
  static const String refresh = 'RefreshTaskLists';

  /// `()`.
  static const String dismissConflicts = 'DismissTaskListConflicts';

  /// The signal, with no arguments.
  static const String changed = 'TaskListChanged';
}

/// One task list a board could be linked to, and the account it is on.
typedef TaskListChoice = ({CalDavCollection list, String? account});

/// What a [TodoTaskListSync] has to say, at one moment.
class TaskListStatus {
  const TaskListStatus({
    this.signedIn = false,
    this.busy = false,
    this.refreshError = '',
    this.accountLabels = const [],
    this.taskLists = const [],
    this.link,
    this.linkSignedIn = false,
    this.running = false,
    this.lastSuccess,
    this.error,
    this.conflicts = const [],
  });

  /// [sync] as it stands.
  factory TaskListStatus.of(TodoTaskListSync sync) {
    final accounts = sync.accounts;
    return TaskListStatus(
      signedIn: accounts.signedIn,
      busy: accounts.busy,
      refreshError: accounts.refreshError,
      accountLabels: List.unmodifiable(accounts.accountLabels),
      taskLists: List.unmodifiable([
        for (final list in accounts.taskLists)
          (list: list, account: accounts.accountLabelOf(list.url)),
      ]),
      link: sync.link,
      linkSignedIn: sync.linkSignedIn,
      running: sync.running,
      lastSuccess: sync.lastSuccess,
      error: sync.error,
      conflicts: List.unmodifiable(sync.conflicts),
    );
  }

  final bool signedIn;
  final bool busy;
  final String refreshError;
  final List<String> accountLabels;
  final List<TaskListChoice> taskLists;
  final TodoRemoteLink? link;
  final bool linkSignedIn;
  final bool running;
  final DateTime? lastSuccess;
  final String? error;
  final List<String> conflicts;

  String encode() => jsonEncode({
    'signed_in': signedIn,
    'busy': busy,
    'refresh_error': refreshError,
    'account_labels': accountLabels,
    'task_lists': [
      for (final choice in taskLists)
        {
          'url': choice.list.url.toString(),
          'name': choice.list.name,
          if (choice.list.color != null) 'color': choice.list.color,
          if (choice.account != null) 'account': choice.account,
        },
    ],
    // Without the change token: how far the last run got is the syncing
    // process's own business.
    if (link case final link?)
      'link': {
        'url': link.url,
        'name': link.name,
        if (link.color != null) 'color': link.color,
      },
    'link_signed_in': linkSignedIn,
    'running': running,
    if (lastSuccess case final at?) 'last_success': at.millisecondsSinceEpoch,
    'error': ?error,
    'conflicts': conflicts,
  });

  /// [text] read back. A key of the wrong type costs that key and a task list
  /// that cannot be one costs that list; only text that is not a JSON object
  /// is null.
  static TaskListStatus? decode(String text) {
    final Map<Object?, Object?> json;
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<Object?, Object?>) return null;
      json = decoded;
    } on FormatException {
      return null;
    }
    bool flag(String key) => json[key] == true;
    String? text_(Object? value) => value is String ? value : null;
    List<String> strings(String key) => [
      if (json[key] case final List<Object?> list)
        for (final value in list) ?text_(value),
    ];
    final at = json['last_success'];
    return TaskListStatus(
      signedIn: flag('signed_in'),
      busy: flag('busy'),
      refreshError: text_(json['refresh_error']) ?? '',
      accountLabels: List.unmodifiable(strings('account_labels')),
      taskLists: List.unmodifiable([
        if (json['task_lists'] case final List<Object?> lists)
          for (final row in lists) ?_choice(row),
      ]),
      link: TodoRemoteLink.fromJson(json['link']),
      linkSignedIn: flag('link_signed_in'),
      running: flag('running'),
      lastSuccess: at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null,
      error: text_(json['error']),
      conflicts: List.unmodifiable(strings('conflicts')),
    );
  }

  static TaskListChoice? _choice(Object? row) {
    if (row is! Map<Object?, Object?>) return null;
    final url = row['url'];
    final parsed = url is String ? Uri.tryParse(url) : null;
    if (parsed == null || !parsed.hasScheme) return null;
    String? text(String key) => switch (row[key]) {
      final String value => value,
      _ => null,
    };
    return (
      list: CalDavCollection(
        url: parsed,
        name: text('name') ?? parsed.toString(),
        color: text('color'),
      ),
      account: text('account'),
    );
  }
}
