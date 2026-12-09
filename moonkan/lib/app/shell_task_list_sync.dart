// The task-list sync, as Moonkan sees it: the shell's, asked over the shell's
// own control interface (`org.moonswing.Shell1`).
//
// Only the shell syncs — it has the CalDAV accounts, and two processes
// running the same merge against one list would each bring every task in as a
// card of its own. But the page a task list is linked on is the board's, and
// the board's window is this app. So the page is handed a [TodoTaskListSync]
// that keeps no link and runs nothing: every getter is the shell's last
// answer, every action a method call, and the shell says when its answer
// would differ (`TaskListChanged`) so nothing here polls.
//
// With no shell on the bus — or one too old to know the methods — it is
// [ShellTaskListSync.available] false, and the page says the link the
// database holds and offers nothing; a shell starting later is heard (its
// name appearing) and the page fills in.

import 'dart:async';

import 'package:caldav/caldav_client.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonkan/todo/todo_sync_status.dart';

/// The shell refused: its sentence, to be read by the user.
class TaskListShellException implements Exception {
  const TaskListShellException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The shell, as far as the task list goes. A seam, so a test answers for it.
abstract interface class TaskListShell {
  /// A [TaskListStatus], encoded — or null when no shell answers.
  Future<String?> status();

  /// Where the board [replace] removed was saved, or empty.
  Future<String> link(String url, {required bool replace});
  Future<void> unlink();

  /// Why the run failed, or empty.
  Future<String> sync();
  Future<void> refreshLists();
  Future<void> dismissConflicts();

  /// An event whenever [status] would answer differently: the shell said so,
  /// or a shell came or went.
  Stream<void> get changes;

  Future<void> close();
}

/// [TaskListShell] over the session bus.
class DBusTaskListShell implements TaskListShell {
  DBusTaskListShell({DBusClient? client})
    : _client = client ?? DBusClient.session();

  final DBusClient _client;

  late final DBusRemoteObject _object = DBusRemoteObject(
    _client,
    name: kTaskListBusName,
    path: DBusObjectPath(kTaskListObjectPath),
  );

  Future<List<DBusValue>> _call(
    String name,
    List<DBusValue> values,
    String reply,
  ) async {
    try {
      final response = await _object.callMethod(
        kTaskListInterface,
        name,
        values,
        replySignature: DBusSignature(reply),
      );
      return response.returnValues;
    } on DBusMethodResponseException catch (e) {
      final said = e.response.values;
      throw TaskListShellException(
        said.isNotEmpty && said.first is DBusString
            ? (said.first as DBusString).value
            : 'Moonswing did not answer (${e.response.errorName}).',
      );
    } on Exception catch (e) {
      // The bus itself: nothing to say but that.
      throw TaskListShellException('Moonswing could not be reached: $e');
    }
  }

  @override
  Future<String?> status() async {
    try {
      final values = await _call(TaskListMethod.status, const [], 's');
      return (values.single as DBusString).value;
    } on TaskListShellException {
      // No shell, or one from before the page moved here: nothing to ask.
      return null;
    }
  }

  @override
  Future<String> link(String url, {required bool replace}) async {
    final values = await _call(TaskListMethod.link, [
      DBusString(url),
      DBusBoolean(replace),
    ], 's');
    return (values.single as DBusString).value;
  }

  @override
  Future<void> unlink() => _call(TaskListMethod.unlink, const [], '');

  @override
  Future<String> sync() async {
    final values = await _call(TaskListMethod.sync, const [], 's');
    return (values.single as DBusString).value;
  }

  @override
  Future<void> refreshLists() => _call(TaskListMethod.refresh, const [], '');

  @override
  Future<void> dismissConflicts() =>
      _call(TaskListMethod.dismissConflicts, const [], '');

  @override
  Stream<void> get changes {
    late final StreamController<void> controller;
    final subscriptions = <StreamSubscription<Object?>>[];
    controller = StreamController<void>(
      onListen: () {
        subscriptions
          ..add(
            DBusRemoteObjectSignalStream(
              object: _object,
              interface: kTaskListInterface,
              name: TaskListMethod.changed,
            ).listen((_) => controller.add(null), onError: (Object _) {}),
          )
          ..add(
            _client.nameOwnerChanged
                .where((event) => event.name == kTaskListBusName)
                .listen((_) => controller.add(null), onError: (Object _) {}),
          );
      },
      onCancel: () async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<void> close() => _client.close();
}

/// The shell's task-list sync, for the board's backups page.
class ShellTaskListSync extends ChangeNotifier
    implements TodoTaskListSync, TodoTaskLists {
  ShellTaskListSync({
    required TodoStore store,
    TaskListShell? shell,
    DateTime Function()? now,
  }) : _store = store,
       _shell = shell ?? DBusTaskListShell(),
       _now = now ?? DateTime.now;

  final TodoStore _store;
  final TaskListShell _shell;
  final DateTime Function() _now;

  StreamSubscription<void>? _changes;
  TaskListStatus? _status;

  /// The answer [_status] was read from: what a new one is compared with, so
  /// a read that found nothing new notifies nobody.
  String? _statusText;
  Future<void>? _reading;
  bool _again = false;
  bool _disposed = false;

  /// Calls of this window's own that the shell has not answered yet.
  int _runs = 0;
  bool _looking = false;

  /// [syncIfStale] asked before the shell's first answer.
  bool _staleAsked = false;

  /// Asks the shell, and follows it from here on. Once.
  void start() {
    if (_changes != null || _disposed) return;
    _changes = _shell.changes.listen((_) => unawaited(refresh()));
    unawaited(refresh());
  }

  /// Reads the shell's answer again. One read at a time: asked for during
  /// one, it is read once more after it.
  Future<void> refresh() {
    if (_reading case final reading?) {
      _again = true;
      return reading;
    }
    return _reading = _read().whenComplete(() => _reading = null);
  }

  Future<void> _read() async {
    do {
      _again = false;
      final text = await _shell.status();
      if (_disposed) return;
      final status = text == null ? null : TaskListStatus.decode(text);
      final kept = status == null ? null : text;
      if (kept == _statusText) continue;
      _statusText = kept;
      _status = status;
      notifyListeners();
    } while (_again);
    if (_staleAsked) {
      _staleAsked = false;
      if (_status != null) syncIfStale();
    }
  }

  @override
  bool get available => _status != null;

  @override
  TodoTaskLists get accounts => this;

  /// The shell's, while there is one: it is what the link was made in, and
  /// this process's store hears of it a moment later.
  @override
  TodoRemoteLink? get link =>
      _status == null ? _store.remoteLink : _status!.link;

  @override
  bool get linkSignedIn => _status?.linkSignedIn ?? false;

  @override
  bool get running => _runs > 0 || (_status?.running ?? false);

  @override
  DateTime? get lastSuccess => _status?.lastSuccess;

  @override
  String? get error => _status?.error;

  @override
  List<String> get conflicts => _status?.conflicts ?? const [];

  @override
  bool get signedIn => _status?.signedIn ?? false;

  @override
  bool get busy => _looking || (_status?.busy ?? false);

  @override
  String get refreshError => _status?.refreshError ?? '';

  @override
  List<CalDavCollection> get taskLists => [
    for (final choice in _status?.taskLists ?? const <TaskListChoice>[])
      choice.list,
  ];

  @override
  List<String> get accountLabels => _status?.accountLabels ?? const [];

  @override
  String? accountLabelOf(Uri collection) {
    for (final choice in _status?.taskLists ?? const <TaskListChoice>[]) {
      if (choice.list.url == collection) return choice.account;
    }
    return null;
  }

  /// One of this window's own calls, shown as a run while it is out.
  Future<T> _run<T>(Future<T> Function() call) async {
    _runs++;
    notifyListeners();
    try {
      return await call();
    } finally {
      _runs--;
      if (!_disposed) {
        notifyListeners();
        await refresh();
      }
    }
  }

  @override
  Future<String?> linkTo(
    CalDavCollection list, {
    bool replaceLocal = false,
  }) async {
    try {
      final kept = await _run(
        () => _shell.link(list.url.toString(), replace: replaceLocal),
      );
      return kept.isEmpty ? null : kept;
    } on TaskListShellException catch (e) {
      throw TodoFormatException(e.message);
    }
  }

  @override
  Future<void> unlink() async {
    try {
      await _run(_shell.unlink);
    } on TaskListShellException catch (e) {
      debugPrint('moonkan: the task list was not unlinked: ${e.message}');
    }
  }

  @override
  Future<String?> syncNow() async {
    try {
      final failure = await _run(_shell.sync);
      return failure.isEmpty ? null : failure;
    } on TaskListShellException catch (e) {
      return e.message;
    }
  }

  /// Decided here, from the shell's last answer, so opening the board with a
  /// fresh list costs the shell nothing; asked before that answer, it waits
  /// for it.
  @override
  void syncIfStale() {
    final status = _status;
    if (status == null) {
      _staleAsked = true;
      return;
    }
    if (status.link == null || !status.signedIn || running) return;
    final last = status.lastSuccess;
    if (last != null && _now().difference(last).abs() < kTaskListFreshEnough) {
      return;
    }
    scheduleMicrotask(() => unawaited(syncNow()));
  }

  @override
  void dismissConflicts() {
    if (conflicts.isEmpty) return;
    unawaited(() async {
      try {
        await _shell.dismissConflicts();
      } on TaskListShellException catch (e) {
        debugPrint('moonkan: ${e.message}');
      }
      if (!_disposed) await refresh();
    }());
  }

  @override
  Future<void> refreshTaskLists() async {
    if (_looking) return;
    _looking = true;
    notifyListeners();
    try {
      await _shell.refreshLists();
    } on TaskListShellException catch (e) {
      debugPrint('moonkan: ${e.message}');
    } finally {
      _looking = false;
      if (!_disposed) {
        notifyListeners();
        await refresh();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    unawaited(_shell.close());
    super.dispose();
  }
}
