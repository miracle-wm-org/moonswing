// The shell and the standalone app each hold a store over one database. These
// are two stores in one process over one directory, standing in for the two.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';

void main() {
  late Directory dir;
  late TodoStore shell;
  late TodoStore app;
  final now = DateTime(2026, 9, 24, 9);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('todo_store_shared_test');
    shell = TodoStore.forTesting(directory: dir.path, now: () => now);
    app = TodoStore.forTesting(directory: dir.path, now: () => now);
    await shell.load();
    await app.load();
  });

  tearDown(() {
    shell.dispose();
    app.dispose();
    dir.deleteSync(recursive: true);
  });

  test('a card added in one shows up in the other', () async {
    final id = app.add(TodoColumn.todo, title: 'From the app')!;
    await app.flush();
    var notified = 0;
    shell.addListener(() => notified++);
    shell.checkForOtherWrites();
    expect(shell.item(id)?.title, 'From the app');
    expect(notified, 1);
  });

  test('its own write is not read back as the other\'s', () async {
    shell.add(TodoColumn.todo, title: 'Mine');
    await shell.flush();
    var notified = 0;
    shell.addListener(() => notified++);
    shell.checkForOtherWrites();
    expect(notified, 0);
  });

  test('neither side\'s edit is lost when both edit at once', () async {
    final a = shell.add(TodoColumn.todo, title: 'A')!;
    final b = shell.add(TodoColumn.todo, title: 'B')!;
    await shell.flush();
    app.checkForOtherWrites();

    // Each edits a different card, the shell without writing yet.
    app.update(
      a,
      title: 'A, from the app',
      body: '',
      column: TodoColumn.inProgress,
      due: null,
      recurrence: null,
    );
    await app.flush();
    shell.update(
      b,
      title: 'B, from the shell',
      body: '',
      column: TodoColumn.todo,
      due: null,
      recurrence: null,
    );

    shell.checkForOtherWrites();
    expect(shell.item(a)?.title, 'A, from the app');
    expect(shell.item(a)?.column, TodoColumn.inProgress);
    expect(shell.item(b)?.title, 'B, from the shell');

    app.checkForOtherWrites();
    expect(app.item(b)?.title, 'B, from the shell');
  });

  test('a delete in one removes the card from the other', () async {
    final id = shell.add(TodoColumn.inbox, title: 'Gone soon')!;
    await shell.flush();
    app.checkForOtherWrites();
    app.delete(id);
    await app.flush();
    shell.checkForOtherWrites();
    expect(shell.item(id), isNull);
  });

  test('ids minted by the two never collide', () {
    final ids = {
      for (var i = 0; i < 50; i++) ...[
        shell.add(TodoColumn.inbox, title: 's$i')!,
        app.add(TodoColumn.inbox, title: 'a$i')!,
      ],
    };
    expect(ids, hasLength(100));
  });
}
