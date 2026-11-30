// The todo board's start-up in the shell: the store the bar buttons, the
// overview's Kanban tab and the sticky notes all read, the task-list sync over
// the shell's CalDAV accounts, and the start-of-day reminder, posted through
// the shell's host to its own notification list.
//
// The board itself is the `moonkan` package's; these are the parts only the
// shell can do. The standalone Moonkan app opens the same database and syncs
// nothing — see `todo_caldav_sync.dart` there.

import 'dart:async';

import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:moonswing/shell_host.dart';

/// The board's task-list sync, over the CalDAV accounts in Settings ›
/// Accounts.
final TodoCalDavSync todoCalDavSync = TodoCalDavSync(
  store: TodoStore.instance,
  accounts: CalDavAccountStore.instance,
);

/// Reads the board and runs the start of the day: today's recurring copies,
/// then the reminder of what is due. Not a `ShellService` — there is nothing a
/// panel waits on, and a board that will not read is the overlay's to say, not
/// a start-up failure.
void startTodoService() {
  // Into the shell's own notification list, through its host.
  TodoStore.instance.onReminder = (summary, body) => unawaited(
    const ShellMoonswingHost().notify(
      appName: 'Todo',
      summary: summary,
      body: body,
    ),
  );
  unawaited(TodoStore.instance.start());
}

/// Starts the task-list sync. Not a `ShellService`: no panel waits on it, and
/// a server that will not answer is the board's to say.
void startTodoCalDavSync() => unawaited(() async {
  await CalDavAccountStore.instance.removeLegacyBackupServers();
  await todoCalDavSync.start();
}());
