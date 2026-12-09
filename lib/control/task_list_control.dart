// `org.moonswing.Shell1`'s task-list methods, against the sync.
//
// Moonkan draws the page a CalDAV task list is linked on, and the shell is the
// only thing that syncs with one — it has the accounts — so the page reaches
// the shell's sync through these. Apart from `LiveShellControl`, which is only
// this over the sync the shell started, so the round trip can be tested over
// a bus with a sync of the test's own (`test/task_list_bridge_test.dart`).

import 'package:caldav/caldav_client.dart';
import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_sync_status.dart';

import 'package:moonswing/control/shell_control_server.dart';

class TaskListControl {
  const TaskListControl(this._sync);

  final TodoTaskListSync _sync;

  String status() => TaskListStatus.of(_sync).encode();

  /// Links to the list at [url] — one a signed-in account has, since the
  /// caller names a list and the shell is what knows them.
  Future<String> link(String url, bool replace) async {
    CalDavCollection? list;
    for (final candidate in _sync.accounts.taskLists) {
      if (candidate.url.toString() == url) list = candidate;
    }
    if (list == null) {
      throw ShellControlException.invalidArgs(
          'No CalDAV account signed in to has a task list at $url.');
    }
    try {
      return await _sync.linkTo(list, replaceLocal: replace) ?? '';
    } on TodoFormatException catch (e) {
      throw ShellControlException.failed(e.message);
    }
  }

  Future<void> unlink() => _sync.unlink();

  Future<String> sync() async {
    if (_sync.link == null) {
      throw const ShellControlException.unavailable(
          'The board is not linked to a task list.');
    }
    return await _sync.syncNow() ?? '';
  }

  Future<void> refreshLists() => _sync.accounts.refreshTaskLists();

  void dismissConflicts() => _sync.dismissConflicts();

  /// The sync and the accounts both: a list found, or an account signed out,
  /// changes the answer as much as a run does.
  void watch(void Function() changed) {
    _sync.addListener(changed);
    _sync.accounts.addListener(changed);
  }
}
