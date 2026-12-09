// The board's task list, from Moonkan's backups page to the shell's sync and
// back: Moonkan's own client and stand-in (`ShellTaskListSync`), over a real
// D-Bus connection (an in-process bus), into the shell's exported object and
// `TaskListControl`, against a sync the test answers for. What can go wrong
// here is the two ends disagreeing — a name, a signature, a key of the status
// — and a round trip is what catches it.

import 'dart:io';

import 'package:caldav/caldav_client.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonkan/app/shell_task_list_sync.dart';
import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonkan/todo/todo_sync_status.dart';

import 'package:moonswing/control/control_api.dart';
import 'package:moonswing/control/shell_control_server.dart';
import 'package:moonswing/control/task_list_control.dart';

final _home = CalDavCollection(
  url: Uri.parse('https://dav.example/tasks/home/'),
  name: 'Home',
  color: '#aabbcc',
  components: const {'VTODO'},
);

/// The shell's sync, as far as the page can tell.
class _Sync extends ChangeNotifier implements TodoTaskListSync, TodoTaskLists {
  final List<String> calls = [];
  String? refusal;

  @override
  bool available = true;
  @override
  TodoRemoteLink? link;
  @override
  bool running = false;
  @override
  DateTime? lastSuccess;
  @override
  String? error;
  @override
  List<String> conflicts = const [];
  @override
  bool signedIn = true;
  @override
  bool busy = false;
  @override
  String refreshError = '';
  @override
  List<CalDavCollection> taskLists = [_home];
  @override
  List<String> accountLabels = const ['me@example'];

  @override
  TodoTaskLists get accounts => this;

  @override
  bool get linkSignedIn => link != null;

  @override
  String? accountLabelOf(Uri collection) =>
      collection == _home.url ? 'me@example' : null;

  @override
  Future<String?> linkTo(
    CalDavCollection list, {
    bool replaceLocal = false,
  }) async {
    calls.add('link ${list.name} $replaceLocal');
    if (refusal case final refusal?) throw TodoFormatException(refusal);
    link = TodoRemoteLink(
      url: list.url.toString(),
      name: list.name,
      color: list.color,
    );
    lastSuccess = DateTime(2026, 11, 2, 9);
    notifyListeners();
    return replaceLocal ? '/backup/before.json' : null;
  }

  @override
  Future<void> unlink() async {
    calls.add('unlink');
    link = null;
    notifyListeners();
  }

  @override
  Future<String?> syncNow() async {
    calls.add('sync');
    return error;
  }

  @override
  void syncIfStale() {}

  @override
  void dismissConflicts() {
    calls.add('dismiss');
    conflicts = const [];
    notifyListeners();
  }

  @override
  Future<void> refreshTaskLists() async {
    calls.add('refresh');
    taskLists = [
      _home,
      CalDavCollection(url: Uri.parse('https://dav.example/b/'), name: 'B'),
    ];
    notifyListeners();
  }
}

/// A shell that answers only for the task list.
class _Shell implements ShellControl {
  _Shell(_Sync sync) : _taskList = TaskListControl(sync);

  final TaskListControl _taskList;

  @override
  String taskListStatus() => _taskList.status();
  @override
  Future<String> linkTaskList(String url, bool replace) =>
      _taskList.link(url, replace);
  @override
  Future<void> unlinkTaskList() => _taskList.unlink();
  @override
  Future<String> syncTaskList() => _taskList.sync();
  @override
  Future<void> refreshTaskLists() => _taskList.refreshLists();
  @override
  void dismissTaskListConflicts() => _taskList.dismissConflicts();
  @override
  void watchTaskList(void Function() changed) => _taskList.watch(changed);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  test('Moonkan names the shell as the shell names itself', () {
    expect(kTaskListBusName, kShellControlBusName);
    expect(kTaskListObjectPath, kShellControlObjectPath);
    expect(kTaskListInterface, kShellControlInterface);
  });

  group('over the bus', () {
    late Directory dir;
    late DBusServer bus;
    late DBusClient shellSide;
    late _Sync shellSync;
    late TodoStore store;
    late ShellTaskListSync page;

    /// Waits until [done], for as long as the signals take to cross.
    Future<void> until(bool Function() done) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!done()) {
        if (DateTime.now().isAfter(deadline)) fail('Never happened.');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('task_list_bridge');
      bus = DBusServer();
      final address = await bus.listenAddress(
        DBusAddress.unix(path: '${dir.path}/bus'),
      );
      shellSync = _Sync();
      shellSide = DBusClient(address);
      await shellSide.registerObject(ShellControlServer(_Shell(shellSync)));
      await shellSide.requestName(kShellControlBusName);
      store = TodoStore.forTesting(items: const []);
      page = ShellTaskListSync(
        store: store,
        shell: DBusTaskListShell(client: DBusClient(address)),
      )..start();
      await until(() => page.available);
    });

    tearDown(() async {
      page.dispose();
      store.dispose();
      await shellSide.close();
      await bus.close();
      await dir.delete(recursive: true);
    });

    test('the page sees the shell\'s accounts and lists', () {
      expect(page.signedIn, isTrue);
      expect(page.accountLabels, ['me@example']);
      expect(page.taskLists.single.url, _home.url);
      expect(page.taskLists.single.name, 'Home');
      expect(page.taskLists.single.color, '#aabbcc');
      expect(page.accountLabelOf(_home.url), 'me@example');
      expect(page.link, isNull);
    });

    test('links, syncs and unlinks in the shell', () async {
      final kept = await page.linkTo(page.taskLists.single, replaceLocal: true);
      expect(kept, '/backup/before.json');
      expect(shellSync.calls, ['link Home true']);
      expect(page.link!.name, 'Home');
      expect(page.linkSignedIn, isTrue);
      expect(page.lastSuccess, DateTime(2026, 11, 2, 9));

      expect(await page.syncNow(), isNull);
      shellSync.error = 'The server said no.';
      expect(await page.syncNow(), 'The server said no.');
      expect(page.error, 'The server said no.');

      await page.unlink();
      expect(page.link, isNull);
      expect(shellSync.calls, ['link Home true', 'sync', 'sync', 'unlink']);
      // With nothing linked there is nothing to run, and the shell says so.
      shellSync.error = null;
      expect(await page.syncNow(), 'The board is not linked to a task list.');
    });

    test('a list no account has is refused in the shell\'s words', () async {
      await expectLater(
        page.linkTo(
          CalDavCollection(url: Uri.parse('https://else/x/'), name: 'X'),
        ),
        throwsA(
          isA<TodoFormatException>().having(
            (e) => e.message,
            'message',
            contains('https://else/x/'),
          ),
        ),
      );
      shellSync.refusal = 'The board has not been read yet.';
      await expectLater(
        page.linkTo(page.taskLists.single),
        throwsA(
          isA<TodoFormatException>().having(
            (e) => e.message,
            'message',
            'The board has not been read yet.',
          ),
        ),
      );
    });

    test('hears of what the shell did by itself', () async {
      // A run in the shell that nobody here asked for.
      shellSync
        ..conflicts = const ['Buy milk: title']
        ..running = true
        ..notifyListeners();
      await until(() => page.running);
      expect(page.conflicts, ['Buy milk: title']);

      page.dismissConflicts();
      await until(() => page.conflicts.isEmpty);
      await page.refreshTaskLists();
      expect(page.taskLists, hasLength(2));
      expect(shellSync.calls, ['dismiss', 'refresh']);
    });

    test('a shell going away leaves the page with nothing to ask', () async {
      await shellSide.releaseName(kShellControlBusName);
      await until(() => !page.available);
      expect(page.taskLists, isEmpty);
      // And one coming back is heard.
      await shellSide.requestName(kShellControlBusName);
      await until(() => page.available);
    });
  });
}
