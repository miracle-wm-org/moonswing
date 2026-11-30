// The move of the board from the shell's data directory to Moonkan's own.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_migration.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';

void main() {
  late Directory root;
  late String from;
  late String to;
  final now = DateTime(2026, 9, 24, 9);

  setUp(() {
    root = Directory.systemTemp.createTempSync('todo_migration_test');
    from = '${root.path}/moonswing';
    to = '${root.path}/moonkan';
    Directory(from).createSync();
  });

  tearDown(() => root.deleteSync(recursive: true));

  FileSystemEntityType typeOf(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);

  /// A board of one card in [directory], written as the shell would have.
  Future<String> writeBoard(String directory, String title) async {
    final store = TodoStore.forTesting(directory: directory, now: () => now);
    await store.load();
    final id = store.add(TodoColumn.todo, title: title)!;
    await store.flush();
    store.dispose();
    return id;
  }

  test('the directories are Moonkan\'s own, and the shell\'s before it', () {
    const env = {'HOME': '/home/u'};
    expect(boardDataDirectory(env), '/home/u/.local/share/moonkan');
    expect(legacyBoardDirectory(env), '/home/u/.local/share/moonswing');
    const xdg = {'HOME': '/home/u', 'XDG_DATA_HOME': '/data'};
    expect(boardDataDirectory(xdg), '/data/moonkan');
    expect(legacyBoardDirectory(xdg), '/data/moonswing');
  });

  test('a board in the old directory is moved, with its backup, and the '
      'store reads it from the new one', () async {
    final id = await writeBoard(from, 'Kept');
    File('$from/todo.json.imported').writeAsStringSync('[]');
    // The shell's other files in its data directory are not the board's.
    File('$from/wallpaper-cache').writeAsStringSync('x');

    final store = TodoStore.forTesting(
      directory: to,
      legacyDirectory: from,
      now: () => now,
    );
    addTearDown(store.dispose);
    await store.load();

    expect(store.directory, to);
    expect(store.item(id)?.title, 'Kept');
    expect(store.moveProblem, isNull);
    expect(typeOf('$to/notes.db'), FileSystemEntityType.file);
    expect(typeOf('$to/backup'), FileSystemEntityType.directory);
    expect(typeOf('$to/todo.json.imported'), FileSystemEntityType.file);
    expect(typeOf('$from/wallpaper-cache'), FileSystemEntityType.file);
    // What looked there still finds it.
    expect(typeOf('$from/notes.db'), FileSystemEntityType.link);
    expect(typeOf('$from/backup'), FileSystemEntityType.link);
    expect(
      File('$from/backup/todo-backup.json').readAsStringSync(),
      contains('Kept'),
    );
  });

  test('a process holding the old database open keeps writing to the moved '
      'one', () async {
    await writeBoard(from, 'First');
    // An older shell, still running with the database open.
    final old = TodoDatabase.open('$from/notes.db');
    addTearDown(old.close);

    final move = moveBoardDirectory(from: from, to: to);
    expect(move.moved, isTrue);

    // It writes through what it had open...
    final card = TodoItem(
      id: 'late',
      title: 'Written by the old process',
      body: '',
      column: TodoColumn.inbox,
      created: now,
      history: [TodoMove(from: null, to: TodoColumn.inbox, at: now)],
    );
    old.apply(
      TodoChanges(
        todos: [(item: card, position: 0)],
        positions: const [],
        notes: const [],
        deletes: const [],
      ),
      at: now,
    );

    // ...and the board in the new directory has it.
    final fresh = TodoStore.forTesting(directory: to, now: () => now);
    addTearDown(fresh.dispose);
    await fresh.load();
    expect(fresh.item('late')?.title, 'Written by the old process');
    expect(fresh.items.map((i) => i.title), contains('First'));
  });

  test('a move cut short is finished by the next start', () async {
    final id = await writeBoard(from, 'Halfway');
    // The log went, then the move stopped before the database did.
    Directory(to).createSync();
    for (final name in ['notes.db-wal', 'notes.db-shm']) {
      if (File('$from/$name').existsSync()) {
        File('$from/$name').renameSync('$to/$name');
      }
    }
    final move = moveBoardDirectory(from: from, to: to);
    expect(move.moved, isTrue);
    final store = TodoStore.forTesting(directory: to, now: () => now);
    addTearDown(store.dispose);
    await store.load();
    expect(store.item(id)?.title, 'Halfway');
  });

  test('a board already in the new directory is never overwritten', () async {
    final mine = await writeBoard(to, 'New');
    await writeBoard(from, 'Old');
    final move = moveBoardDirectory(from: from, to: to);
    expect(move.moved, isFalse);
    expect(move.directory, to);
    final store = TodoStore.forTesting(directory: to, now: () => now);
    addTearDown(store.dispose);
    await store.load();
    expect(store.items.single.id, mine);
    // The old board is left exactly where it was.
    expect(typeOf('$from/notes.db'), FileSystemEntityType.file);
  });

  test('nothing to move is no move, and makes nothing', () {
    final move = moveBoardDirectory(from: from, to: to);
    expect(move, (directory: to, problem: null, moved: false));
    expect(Directory(to).existsSync(), isFalse);
  });

  test('a second run after a finished move does nothing', () async {
    await writeBoard(from, 'Once');
    expect(moveBoardDirectory(from: from, to: to).moved, isTrue);
    final again = moveBoardDirectory(from: from, to: to);
    expect(again.moved, isFalse);
    expect(again.directory, to);
  });

  test('a move that cannot be made leaves the board where it was, and says '
      'why', () async {
    final id = await writeBoard(from, 'Stays');
    // Somewhere no directory can be made: a file stands where one would go.
    final blocked = '${root.path}/blocked';
    File(blocked).writeAsStringSync('');
    final store = TodoStore.forTesting(
      directory: '$blocked/moonkan',
      legacyDirectory: from,
      now: () => now,
    );
    addTearDown(store.dispose);
    await store.load();
    expect(store.directory, from);
    expect(store.item(id)?.title, 'Stays');
    expect(store.moveProblem, contains('could not be moved'));
    expect(typeOf('$from/notes.db'), FileSystemEntityType.file);
  });
}
