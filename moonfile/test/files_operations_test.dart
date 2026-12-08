// Copy, move, trash, restore and delete against a real temporary directory,
// with a trash of the test's own.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_jobs.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/file_primitives.dart';
import 'package:moonfile/files/places.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/files/trash.dart';

void main() {
  late Directory root;
  late TrashCan trash;

  String p(String relative) => '${root.path}/$relative';

  setUp(() {
    root = Directory.systemTemp.createTempSync('moonfile-ops');
    Directory(p('home')).createSync();
    Directory(p('src/sub')).createSync(recursive: true);
    Directory(p('dst')).createSync();
    File(p('src/a.txt')).writeAsStringSync('alpha');
    File(p('src/sub/b.txt')).writeAsStringSync('bravo');
    trash = TrashCan(
      environment: {'HOME': p('home'), 'XDG_DATA_HOME': p('home/.local/share')},
      userId: 1000,
      mounts: () => const [],
    );
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<OperationResult> run(FileOperation operation) =>
      runFileOperation(operation, trash: trash);

  group('uniqueName', () {
    test('counts up, and keeps the extension', () {
      File(p('dst/report.pdf')).createSync();
      expect(uniqueName(p('dst'), 'report.pdf'), 'report (copy).pdf');
      File(p('dst/report (copy).pdf')).createSync();
      expect(uniqueName(p('dst'), 'report.pdf'), 'report (copy 2).pdf');
      expect(uniqueName(p('dst'), 'site.tar.gz'), 'site (copy).tar.gz');
      expect(uniqueName(p('dst'), '.bashrc'), '.bashrc (copy)');
    });
  });

  group('copy', () {
    test('a file and a folder, with everything in it', () async {
      final result = await run(
        FileOperation.copy([p('src/a.txt'), p('src/sub')], p('dst')),
      );
      expect(result.failures, isEmpty);
      expect(result.created, [p('dst/a.txt'), p('dst/sub')]);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'alpha');
      expect(File(p('dst/sub/b.txt')).readAsStringSync(), 'bravo');
      // The originals are still there.
      expect(File(p('src/a.txt')).existsSync(), isTrue);
    });

    test('into its own folder makes a duplicate', () async {
      final result = await run(FileOperation.copy([p('src/a.txt')], p('src')));
      expect(result.created, [p('src/a (copy).txt')]);
      expect(File(p('src/a (copy).txt')).readAsStringSync(), 'alpha');
    });

    test('keeps a file\'s permissions and its date', () async {
      final source = File(p('src/tool.sh'))..writeAsStringSync('#!/bin/sh\n');
      Process.runSync('chmod', ['750', source.path]);
      final when = DateTime(2020, 5, 17, 12);
      source.setLastModifiedSync(when);
      await run(FileOperation.copy([source.path], p('dst')));
      final copy = File(p('dst/tool.sh')).statSync();
      expect(copy.mode & 0x1FF, int.parse('750', radix: 8));
      expect(copy.modified, when);
    });

    test('a link is copied as a link', () async {
      Link(p('src/link')).createSync('a.txt');
      await run(FileOperation.copy([p('src/link')], p('dst')));
      expect(FileSystemEntity.isLinkSync(p('dst/link')), isTrue);
      expect(Link(p('dst/link')).targetSync(), 'a.txt');
    });

    test('a folder cannot go inside itself', () async {
      final result = await run(FileOperation.copy([p('src')], p('src/sub')));
      expect(result.created, isEmpty);
      expect(result.failures.single.path, p('src'));
      expect(Directory(p('src/sub/src')).existsSync(), isFalse);
    });

    test('a name that is taken: keep both, skip, or replace', () async {
      File(p('dst/a.txt')).writeAsStringSync('old');
      expect(conflictsIn(p('dst'), [p('src/a.txt'), p('src/sub')]), ['a.txt']);

      var result = await run(FileOperation.copy([p('src/a.txt')], p('dst')));
      expect(result.created, [p('dst/a (copy).txt')]);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'old');

      result = await run(
        FileOperation.copy(
          [p('src/a.txt')],
          p('dst'),
          conflict: ConflictPolicy.skip,
        ),
      );
      expect(result.created, isEmpty);
      expect(result.failures, isEmpty);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'old');

      result = await run(
        FileOperation.copy(
          [p('src/a.txt')],
          p('dst'),
          conflict: ConflictPolicy.replace,
        ),
      );
      expect(result.created, [p('dst/a.txt')]);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'alpha');
    });

    test('replacing a folder merges into it', () async {
      Directory(p('dst/sub')).createSync();
      File(p('dst/sub/keep.txt')).writeAsStringSync('kept');
      File(p('dst/sub/b.txt')).writeAsStringSync('old');
      await run(
        FileOperation.copy(
          [p('src/sub')],
          p('dst'),
          conflict: ConflictPolicy.replace,
        ),
      );
      expect(File(p('dst/sub/keep.txt')).readAsStringSync(), 'kept');
      expect(File(p('dst/sub/b.txt')).readAsStringSync(), 'bravo');
    });

    test('one failure is recorded and the rest carries on', () async {
      final result = await run(
        FileOperation.copy([p('src/missing.txt'), p('src/a.txt')], p('dst')),
      );
      expect(result.failures.single.path, p('src/missing.txt'));
      expect(result.created, [p('dst/a.txt')]);
    });

    test('a large file is copied whole, in chunks, with progress', () async {
      final big = File(p('src/big.bin'));
      final sink = big.openSync(mode: FileMode.writeOnly);
      final block = List<int>.filled(1024 * 1024, 7);
      for (var i = 0; i < 9; i++) {
        sink.writeFromSync(block);
      }
      sink.closeSync();
      final fractions = <double?>[];
      final result = await runFileOperation(
        FileOperation.copy([big.path], p('dst')),
        onProgress: (progress) => fractions.add(progress.fraction),
        trash: trash,
      );
      expect(result.failures, isEmpty);
      expect(File(p('dst/big.bin')).lengthSync(), 9 * 1024 * 1024);
      expect(fractions.last, 1.0);
    });

    test('a cancel stops it and leaves no half file', () async {
      final big = File(p('src/big.bin'));
      final sink = big.openSync(mode: FileMode.writeOnly);
      final block = List<int>.filled(1024 * 1024, 7);
      for (var i = 0; i < 12; i++) {
        sink.writeFromSync(block);
      }
      sink.closeSync();
      // Asked to stop once the first chunk has landed: mid-file.
      final result = await runFileOperation(
        FileOperation.copy([big.path, p('src/a.txt')], p('dst')),
        isCancelled: () => File(p('dst/big.bin')).existsSync(),
        trash: trash,
      );
      expect(result.cancelled, isTrue);
      expect(File(p('dst/big.bin')).existsSync(), isFalse);
      expect(File(p('dst/a.txt')).existsSync(), isFalse);
    });
  });

  group('move', () {
    test('takes the original with it', () async {
      final result = await run(
        FileOperation.move([p('src/a.txt'), p('src/sub')], p('dst')),
      );
      expect(result.failures, isEmpty);
      expect(result.created, [p('dst/a.txt'), p('dst/sub')]);
      expect(File(p('src/a.txt')).existsSync(), isFalse);
      expect(Directory(p('src/sub')).existsSync(), isFalse);
      expect(File(p('dst/sub/b.txt')).readAsStringSync(), 'bravo');
    });

    test('to where it already is does nothing', () async {
      final result = await run(FileOperation.move([p('src/a.txt')], p('src')));
      expect(result.failures, isEmpty);
      expect(result.created, isEmpty);
      expect(File(p('src/a.txt')).readAsStringSync(), 'alpha');
    });

    test('onto a taken name keeps both unless told to replace', () async {
      File(p('dst/a.txt')).writeAsStringSync('old');
      var result = await run(FileOperation.move([p('src/a.txt')], p('dst')));
      expect(result.created, [p('dst/a (copy).txt')]);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'old');

      File(p('src/a.txt')).writeAsStringSync('newer');
      result = await run(
        FileOperation.move(
          [p('src/a.txt')],
          p('dst'),
          conflict: ConflictPolicy.replace,
        ),
      );
      expect(File(p('dst/a.txt')).readAsStringSync(), 'newer');
      expect(File(p('src/a.txt')).existsSync(), isFalse);
    });

    test('merging into a folder that is there moves what is inside', () async {
      Directory(p('dst/sub')).createSync();
      File(p('dst/sub/keep.txt')).writeAsStringSync('kept');
      final result = await run(
        FileOperation.move(
          [p('src/sub')],
          p('dst'),
          conflict: ConflictPolicy.replace,
        ),
      );
      expect(result.failures, isEmpty);
      expect(File(p('dst/sub/keep.txt')).readAsStringSync(), 'kept');
      expect(File(p('dst/sub/b.txt')).readAsStringSync(), 'bravo');
      expect(Directory(p('src/sub')).existsSync(), isFalse);
    });
  });

  group('trash', () {
    test('writes the record another file manager reads', () {
      final info = trashInfoFor(
        '/home/u/My Notes/a b.txt',
        DateTime(2026, 12, 8, 9, 5, 7),
      );
      expect(
        info,
        '[Trash Info]\n'
        'Path=/home/u/My%20Notes/a%20b.txt\n'
        'DeletionDate=2026-12-08T09:05:07\n',
      );
      final (path, date) = parseTrashInfo(info.split('\n'))!;
      expect(path, '/home/u/My Notes/a b.txt');
      expect(date, DateTime(2026, 12, 8, 9, 5, 7));
      expect(parseTrashInfo(const ['[Trash Info]']), isNull);
    });

    test('trash, list, restore', () async {
      final result = await run(FileOperation.trash([p('src/a.txt')]));
      expect(result.failures, isEmpty);
      expect(File(p('src/a.txt')).existsSync(), isFalse);

      final item = trash.list().single;
      expect(item.originalPath, p('src/a.txt'));
      expect(item.trashDirectory, trash.homeTrash);
      expect(File(item.filePath).readAsStringSync(), 'alpha');
      expect(File(item.infoPath).existsSync(), isTrue);
      expect(trash.contains(item.filePath), isTrue);
      expect(trash.itemAt(item.filePath)!.originalPath, p('src/a.txt'));
      expect(trash.itemAt(p('src/sub/b.txt')), isNull);

      final restored = await run(FileOperation.restore([item.filePath]));
      expect(restored.created, [p('src/a.txt')]);
      expect(File(p('src/a.txt')).readAsStringSync(), 'alpha');
      expect(trash.list(), isEmpty);
      expect(File(item.infoPath).existsSync(), isFalse);
    });

    test('two things of one name are kept apart', () {
      trash.trash(p('src/a.txt'));
      File(p('src/a.txt')).writeAsStringSync('second');
      trash.trash(p('src/a.txt'));
      final items = trash.list();
      expect(items, hasLength(2));
      expect({for (final i in items) i.name}, {'a.txt', 'a.txt.2'});
      expect({for (final i in items) i.originalPath}, {p('src/a.txt')});
    });

    test('restoring beside what took its place', () {
      final item = trash.trash(p('src/a.txt'));
      File(p('src/a.txt')).writeAsStringSync('replacement');
      expect(trash.restore(item), p('src/a (copy).txt'));
      expect(File(p('src/a.txt')).readAsStringSync(), 'replacement');
      expect(File(p('src/a (copy).txt')).readAsStringSync(), 'alpha');
    });

    test('restoring into a folder that has gone remakes it', () {
      final item = trash.trash(p('src/sub/b.txt'));
      Directory(p('src/sub')).deleteSync(recursive: true);
      trash.restore(item);
      expect(File(p('src/sub/b.txt')).readAsStringSync(), 'bravo');
    });

    test(
      'deleting from the trash takes the record too, and empty takes all',
      () async {
        final first = trash.trash(p('src/a.txt'));
        trash.trash(p('src/sub'));
        final result = await run(FileOperation.delete([first.filePath]));
        expect(result.failures, isEmpty);
        expect(File(first.infoPath).existsSync(), isFalse);
        expect(trash.list(), hasLength(1));
        expect(trash.empty(), isEmpty);
        expect(trash.list(), isEmpty);
      },
    );

    test('refuses the home directory and the trash itself', () {
      expect(() => trash.trash(p('home')), throwsA(isA<TrashException>()));
      Directory(trash.homeTrash).createSync(recursive: true);
      expect(
        () => trash.trash(trash.homeTrash),
        throwsA(isA<TrashException>()),
      );
      expect(
        () => trash.trash(p('src/not-there')),
        throwsA(isA<TrashException>()),
      );
    });
  });

  group('delete, rename, new', () {
    test('delete is for good, and a link goes without its target', () async {
      Link(p('dst/link')).createSync(p('src'));
      final result = await run(
        FileOperation.delete([p('src/a.txt'), p('dst/link')]),
      );
      expect(result.failures, isEmpty);
      expect(File(p('src/a.txt')).existsSync(), isFalse);
      expect(pathExists(p('dst/link')), isFalse);
      expect(Directory(p('src')).existsSync(), isTrue);
      expect(trash.list(), isEmpty);
    });

    test('rename in place, never over something', () {
      expect(renameInPlace(p('src/a.txt'), 'z.txt'), p('src/z.txt'));
      expect(File(p('src/z.txt')).readAsStringSync(), 'alpha');
      expect(
        () => renameInPlace(p('src/z.txt'), 'sub'),
        throwsA(isA<FileSystemException>()),
      );
      expect(renameInPlace(p('src/z.txt'), 'z.txt'), p('src/z.txt'));
    });

    test('new folder and new file, never over something', () {
      expect(createFolder(p('dst'), 'New'), p('dst/New'));
      expect(Directory(p('dst/New')).existsSync(), isTrue);
      expect(
        () => createFolder(p('dst'), 'New'),
        throwsA(isA<FileSystemException>()),
      );
      expect(createEmptyFile(p('dst'), 'note.txt'), p('dst/note.txt'));
      expect(
        () => createEmptyFile(p('dst'), 'note.txt'),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('sizeOnDisk adds a folder up', () {
      expect(sizeOnDisk(p('src')), 10);
      expect(sizeOnDisk(p('src/a.txt')), 5);
      expect(sizeOnDisk(p('nowhere')), 0);
    });
  });

  group('FileJobs', () {
    test('runs on an isolate and reports what it could not do', () async {
      final jobs = FileJobs();
      var notified = 0;
      jobs.addListener(() => notified++);
      final result = await jobs.run(
        FileOperation.copy([p('src/a.txt'), p('src/gone')], p('dst')),
      );
      expect(result.created, [p('dst/a.txt')]);
      expect(File(p('dst/a.txt')).readAsStringSync(), 'alpha');
      expect(jobs.running, isEmpty);
      expect(jobs.finished, 1);
      expect(jobs.report!.failures.single.path, p('src/gone'));
      expect(jobs.report!.summary, contains('gone'));
      expect(notified, greaterThanOrEqualTo(2));
      jobs.dismissReport();
      expect(jobs.report, isNull);
    });

    test('a job is listed while it runs, and can be asked to stop', () async {
      void Function()? stopped;
      final jobs = FileJobs(
        runner:
            (operation, {required onProgress, required onCancelReady}) async {
              var cancelled = false;
              onCancelReady(() => cancelled = true);
              onProgress(
                const OperationProgress(fraction: 0.5, current: 'a.txt'),
              );
              await Future<void>.delayed(const Duration(milliseconds: 20));
              stopped = () {};
              return OperationResult(cancelled: cancelled);
            },
      );
      final future = jobs.run(FileOperation.copy([p('src/a.txt')], p('dst')));
      await Future<void>.delayed(Duration.zero);
      final job = jobs.running.single;
      expect(job.fraction, 0.5);
      expect(job.current, 'a.txt');
      expect(job.operation.label, 'Copying “a.txt”');
      jobs.cancel(job);
      expect(job.cancelling, isTrue);
      final result = await future;
      expect(result.cancelled, isTrue);
      expect(stopped, isNotNull);
      expect(jobs.running, isEmpty);
      expect(jobs.report, isNull);
    });
  });

  group('FileClip', () {
    test('round-trips the form GTK file managers copy in', () {
      const clip = FileClip(['/home/u/a b.txt', '/tmp/c'], cut: true);
      expect(clip.encode(), 'cut\nfile:///home/u/a%20b.txt\nfile:///tmp/c');
      final back = FileClip.decode(clip.encode())!;
      expect(back.cut, isTrue);
      expect(back.paths, clip.paths);
    });

    test('a bare uri-list is a copy, and text is no files', () {
      final clip = FileClip.decode(
        '# comment\r\nfile:///tmp/a\r\nhttps://x.test/\r\n',
      )!;
      expect(clip.cut, isFalse);
      expect(clip.paths, ['/tmp/a']);
      expect(FileClip.decode('hello'), isNull);
      expect(FileClip.decode('copy'), isNull);
    });
  });

  group('FileClipboard', () {
    test(
      'prefers the session\'s clipboard, and forgets a pasted cut',
      () async {
        final system = _FakeSystemClipboard();
        final clipboard = FileClipboard(system: system);
        clipboard.cut(['/a']);
        expect(clipboard.cutPaths, {'/a'});
        expect(system.written.single.cut, isTrue);
        // Another window copied since.
        system.held = const FileClip(['/b']);
        expect((await clipboard.read())!.paths, ['/b']);
        // Nothing reachable: what this process cut.
        system.held = null;
        final own = (await clipboard.read())!;
        expect(own.paths, ['/a']);
        clipboard.consumed(own);
        expect(clipboard.clip, isNull);
        expect(clipboard.cutPaths, isEmpty);
        expect(await clipboard.read(), isNull);
      },
    );
  });

  group('Places', () {
    Places places() => Places(
      environment: {'HOME': p('home'), 'XDG_CONFIG_HOME': p('home/.config')},
      mounts: () => const [],
    );

    test('user-dirs.dirs', () {
      final dirs = parseUserDirs([
        '# comment',
        r'XDG_DOWNLOAD_DIR="$HOME/Downloads"',
        'XDG_MUSIC_DIR="/srv/music/"',
        'XDG_BAD_DIR="relative"',
        r'XDG_DESKTOP_DIR="$HOME"',
      ], home: '/home/u');
      expect(dirs, {
        'XDG_DOWNLOAD_DIR': '/home/u/Downloads',
        'XDG_MUSIC_DIR': '/srv/music',
        'XDG_DESKTOP_DIR': '/home/u',
      });
    });

    test('bookmarks, with and without a label', () {
      final marks = parseBookmarks([
        'file:///home/u/Projects',
        'file:///srv/My%20Share Shared things',
        'sftp://server/home',
        '',
      ]);
      expect(
        [for (final m in marks) (m.label, m.location)],
        [('Projects', '/home/u/Projects'), ('Shared things', '/srv/My Share')],
      );
    });

    test('reads the folders that exist, then bookmarks, root and trash', () {
      Directory(p('home/Downloads')).createSync();
      Directory(p('home/.config/gtk-3.0')).createSync(recursive: true);
      File(p('home/.config/user-dirs.dirs')).writeAsStringSync(
        'XDG_DOWNLOAD_DIR="\$HOME/Downloads"\nXDG_DESKTOP_DIR="\$HOME"\n',
      );
      File(
        p('home/.config/gtk-3.0/bookmarks'),
      ).writeAsStringSync('${Uri.file(p('src'))}\n');
      final read = places().read();
      expect(
        [for (final place in read) place.kind],
        [
          PlaceKind.home,
          PlaceKind.downloads,
          PlaceKind.bookmark,
          PlaceKind.filesystem,
          PlaceKind.trash,
        ],
      );
      expect(read.last.location, kTrashLocation);
    });

    test('toggleBookmark adds, removes and leaves the others alone', () {
      final places_ = places();
      expect(places_.isBookmarked(p('src')), isFalse);
      places_.toggleBookmark(p('src'));
      places_.toggleBookmark(p('dst'));
      expect(places_.isBookmarked(p('src')), isTrue);
      File(
        places_.bookmarksFile,
      ).writeAsStringSync('sftp://server/home Server\n', mode: FileMode.append);
      places_.toggleBookmark(p('src'));
      expect(places_.isBookmarked(p('src')), isFalse);
      expect(places_.isBookmarked(p('dst')), isTrue);
      expect(
        File(places_.bookmarksFile).readAsStringSync(),
        contains('sftp://server/home Server'),
      );
    });
  });

  group('MoonfilePrefs', () {
    test('survives a round trip through its file', () {
      final prefs = MoonfilePrefs(directory: p('state'));
      expect(prefs.value, const MoonfilePrefsData());
      prefs.update(
        (v) => v.copyWith(
          viewMode: FileViewMode.list,
          sort: const FileSort(key: FileSortKey.size, ascending: false),
          showHidden: true,
        ),
      );
      prefs.flush();
      prefs.dispose();
      final again = MoonfilePrefs(directory: p('state'));
      expect(again.value.viewMode, FileViewMode.list);
      expect(
        again.value.sort,
        const FileSort(key: FileSortKey.size, ascending: false),
      );
      expect(again.value.showHidden, isTrue);
      again.dispose();
    });

    test('a wrong key costs that key, and a broken file the defaults', () {
      expect(
        MoonfilePrefsData.fromJson({
          'view': 'list',
          'sort': 7,
          'hidden': 'yes',
        }),
        const MoonfilePrefsData(viewMode: FileViewMode.list),
      );
      Directory(p('state')).createSync();
      File(p('state/prefs.json')).writeAsStringSync('{not json');
      final prefs = MoonfilePrefs(directory: p('state'));
      expect(prefs.value, const MoonfilePrefsData());
      prefs.dispose();
    });
  });
}

class _FakeSystemClipboard implements SystemFileClipboard {
  FileClip? held;
  final List<FileClip> written = [];

  @override
  Future<FileClip?> read() async => held;

  @override
  Future<bool> write(FileClip clip) async {
    written.add(clip);
    return true;
  }
}
