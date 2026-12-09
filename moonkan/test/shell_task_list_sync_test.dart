// The task list as Moonkan asks the shell about it: the status as both ends
// spell it, and the stand-in the backups page is handed — against a shell the
// test answers for. The same stand-in over a real bus, into the shell's own
// object, is the shell's `test/task_list_bridge_test.dart`.

import 'dart:async';

import 'package:caldav/caldav_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonkan/app/shell_task_list_sync.dart';
import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonkan/todo/todo_sync_status.dart';

final _home = CalDavCollection(
  url: Uri.parse('https://dav.example/tasks/home/'),
  name: 'Home',
  color: '#aabbcc',
);
final _work = CalDavCollection(
  url: Uri.parse('https://dav.work/tasks/work/'),
  name: 'Work',
);

TaskListStatus _status({
  TodoRemoteLink? link,
  DateTime? lastSuccess,
  String? error,
  bool signedIn = true,
}) => TaskListStatus(
  signedIn: signedIn,
  accountLabels: const ['me@example', 'me@work'],
  taskLists: [
    (list: _home, account: 'me@example'),
    (list: _work, account: 'me@work'),
  ],
  link: link,
  linkSignedIn: link != null,
  lastSuccess: lastSuccess,
  error: error,
  conflicts: const ['Buy milk: title'],
);

class _Shell implements TaskListShell {
  /// Null is no shell on the bus.
  TaskListStatus? answer = _status();
  final List<String> calls = [];
  final StreamController<void> changed = StreamController.broadcast();
  String? refusal;
  int statusReads = 0;
  bool closed = false;

  void _refuse() {
    if (refusal case final refusal?) throw TaskListShellException(refusal);
  }

  @override
  Future<String?> status() async {
    statusReads++;
    return answer?.encode();
  }

  @override
  Future<String> link(String url, {required bool replace}) async {
    calls.add('link $url $replace');
    _refuse();
    answer = _status(
      link: TodoRemoteLink(url: url, name: 'Home'),
    );
    return replace ? '/backup/before.json' : '';
  }

  @override
  Future<void> unlink() async {
    calls.add('unlink');
    _refuse();
    answer = _status();
  }

  @override
  Future<String> sync() async {
    calls.add('sync');
    _refuse();
    return '';
  }

  @override
  Future<void> refreshLists() async => calls.add('refresh');

  @override
  Future<void> dismissConflicts() async => calls.add('dismiss');

  @override
  Stream<void> get changes => changed.stream;

  @override
  Future<void> close() async => closed = true;
}

void main() {
  group('the status', () {
    test('reads back as it was written', () {
      final at = DateTime(2026, 11, 2, 9, 30);
      final status = _status(
        link: const TodoRemoteLink(
          url: 'https://dav.example/tasks/home/',
          name: 'Home',
          color: '#aabbcc',
          changeToken: 'not sent',
        ),
        lastSuccess: at,
        error: 'The server said no.',
      );
      final read = TaskListStatus.decode(status.encode())!;
      expect(read.signedIn, isTrue);
      expect(read.accountLabels, ['me@example', 'me@work']);
      expect(read.taskLists, [
        (list: _home, account: 'me@example'),
        (list: _work, account: 'me@work'),
      ]);
      expect(read.link!.url, 'https://dav.example/tasks/home/');
      expect(read.link!.color, '#aabbcc');
      // How far the last run got is the syncing process's own business.
      expect(read.link!.changeToken, isNull);
      expect(read.linkSignedIn, isTrue);
      expect(read.lastSuccess, at);
      expect(read.error, 'The server said no.');
      expect(read.conflicts, ['Buy milk: title']);
    });

    test('a wrong key costs that key, a wrong list that list', () {
      final read = TaskListStatus.decode(
        '{"signed_in":"yes","account_labels":["a",3],'
        '"task_lists":[{"url":"https://dav.example/a/","name":7},'
        '{"url":42},"nope",{"url":"no scheme"}],'
        '"link":"none","last_success":"soon","conflicts":{}}',
      )!;
      expect(read.signedIn, isFalse);
      expect(read.accountLabels, ['a']);
      expect(read.taskLists, hasLength(1));
      // A list with no name is called by its address.
      expect(read.taskLists.single.list.name, 'https://dav.example/a/');
      expect(read.taskLists.single.account, isNull);
      expect(read.link, isNull);
      expect(read.lastSuccess, isNull);
      expect(read.conflicts, isEmpty);
    });

    test('what is not an object is not a status', () {
      expect(TaskListStatus.decode('[]'), isNull);
      expect(TaskListStatus.decode('not json'), isNull);
    });
  });

  group('the stand-in', () {
    late _Shell shell;
    late TodoStore store;
    late ShellTaskListSync sync;
    late int notified;
    var now = DateTime(2026, 11, 2, 12);

    setUp(() {
      now = DateTime(2026, 11, 2, 12);
      shell = _Shell();
      store = TodoStore.forTesting(items: const []);
      sync = ShellTaskListSync(store: store, shell: shell, now: () => now);
      notified = 0;
      sync.addListener(() => notified++);
    });

    tearDown(() {
      sync.dispose();
      store.dispose();
    });

    test('is the shell\'s answer, once it has one', () async {
      expect(sync.available, isFalse);
      sync.start();
      await pumpEventQueue();
      expect(sync.available, isTrue);
      expect(sync.signedIn, isTrue);
      expect(sync.taskLists, [_home, _work]);
      expect(sync.accountLabelOf(_work.url), 'me@work');
      expect(sync.accountLabels, hasLength(2));
      expect(sync.link, isNull);
      expect(sync.conflicts, ['Buy milk: title']);
    });

    test('with no shell, says so and offers nothing', () async {
      shell.answer = null;
      sync.start();
      await pumpEventQueue();
      expect(sync.available, isFalse);
      expect(sync.taskLists, isEmpty);
      // The link the database holds is still the link.
      expect(sync.link, store.remoteLink);
      // A shell starting is heard.
      shell.answer = _status();
      shell.changed.add(null);
      await pumpEventQueue();
      expect(sync.available, isTrue);
    });

    test('an answer that says nothing new notifies nobody', () async {
      sync.start();
      await pumpEventQueue();
      final before = notified;
      shell.changed.add(null);
      await pumpEventQueue();
      expect(shell.statusReads, 2);
      expect(notified, before);
    });

    test('links through the shell, and reads what came of it', () async {
      sync.start();
      await pumpEventQueue();
      final kept = await sync.linkTo(_home, replaceLocal: true);
      expect(shell.calls, ['link https://dav.example/tasks/home/ true']);
      expect(kept, '/backup/before.json');
      expect(sync.link!.url, 'https://dav.example/tasks/home/');
      expect(sync.running, isFalse);
      expect(await sync.linkTo(_home), isNull);
    });

    test(
      'a refused link is the shell\'s sentence, for the page to say',
      () async {
        sync.start();
        await pumpEventQueue();
        shell.refusal = 'The board has not been read yet.';
        await expectLater(
          sync.linkTo(_home),
          throwsA(
            isA<TodoFormatException>().having(
              (e) => e.message,
              'message',
              'The board has not been read yet.',
            ),
          ),
        );
        expect(sync.running, isFalse);
      },
    );

    test('shows a call of its own as a run while it is out', () async {
      sync.start();
      await pumpEventQueue();
      final run = sync.syncNow();
      expect(sync.running, isTrue);
      expect(await run, isNull);
      expect(sync.running, isFalse);
      shell.refusal = 'The board is not linked to a task list.';
      expect(await sync.syncNow(), 'The board is not linked to a task list.');
    });

    test('unlinks, looks again and dismisses through the shell', () async {
      shell.answer = _status(
        link: const TodoRemoteLink(url: 'https://dav.example/a/', name: 'A'),
      );
      sync.start();
      await pumpEventQueue();
      await sync.unlink();
      expect(sync.link, isNull);
      await sync.refreshTaskLists();
      sync.dismissConflicts();
      await pumpEventQueue();
      expect(shell.calls, ['unlink', 'refresh', 'dismiss']);
    });

    test('opening the board syncs a list not synced lately', () async {
      shell.answer = _status(
        link: const TodoRemoteLink(url: 'https://dav.example/a/', name: 'A'),
        lastSuccess: now.subtract(const Duration(minutes: 10)),
      );
      // Asked from the board's initState, before the shell has answered.
      sync
        ..syncIfStale()
        ..start();
      await pumpEventQueue();
      expect(shell.calls, ['sync']);

      // One synced moments ago is left alone.
      shell
        ..calls.clear()
        ..answer = _status(
          link: const TodoRemoteLink(url: 'https://dav.example/a/', name: 'A'),
          lastSuccess: now.subtract(const Duration(seconds: 5)),
        );
      await sync.refresh();
      sync.syncIfStale();
      await pumpEventQueue();
      expect(shell.calls, isEmpty);
    });

    test('nothing linked is nothing to sync', () async {
      sync
        ..syncIfStale()
        ..start();
      await pumpEventQueue();
      expect(shell.calls, isEmpty);
    });

    test('closes its connection with itself', () async {
      final own = _Shell();
      ShellTaskListSync(store: store, shell: own)
        ..start()
        ..dispose();
      await pumpEventQueue();
      expect(own.closed, isTrue);
    });
  });
}
