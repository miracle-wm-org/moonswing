// The disk scan: the walk over raw syscalls, the tree it fills, and the
// coordinator that shares it between workers — against a real directory
// tree, since what is under test is what the kernel says.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonmonitor/storage/disk_scan.dart';
import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';

import 'storage_fixture.dart';

void main() {
  late StorageFixture fixture;

  setUp(() => fixture = StorageFixture());
  tearDown(() => fixture.dispose());

  group('a scan', () {
    test('counts every file once, and nothing through a link', () async {
      final scan = await scanToEnd(fixture.path);
      final tree = scan.tree;

      expect(scan.error, isNull);
      expect(scan.wasCancelled, isFalse);
      expect(tree.pendingCount, 0);
      // film, photo, notes, main, build, one, two, solo, the link itself,
      // .hidden.
      expect(tree.filesOf(ScanTree.root), fixture.hasHardLink ? 10 : 9);
      // root, media, projects, app, empty, links — and not media again
      // through `elsewhere`.
      expect(tree.directoryCount, 6);
      expect(tree.deniedCount, 0);
      expect(tree.mountCount, 0);
      expect(nodeAt(tree, 'links/elsewhere'), -1);
    });

    test('agrees with du to the byte', () async {
      final du = Process.runSync('du', ['-s', '--block-size=1', fixture.path]);
      if (du.exitCode != 0) {
        markTestSkipped('no du to compare with');
        return;
      }
      final expected = int.parse('${du.stdout}'.split(RegExp(r'\s')).first);
      final scan = await scanToEnd(fixture.path);
      expect(scan.tree.bytesOf(ScanTree.root).round(), expected);
    });

    test('lists a file by name from the floor up, and sums the rest', () async {
      final scan = await scanToEnd(fixture.path);
      final tree = scan.tree;

      final film = nodeAt(tree, 'media/film.mkv');
      expect(film, isNonNegative);
      expect(tree.isFile(film), isTrue);
      expect(tree.bytesOf(film), greaterThanOrEqualTo(600 * 1024));
      expect(nodeAt(tree, 'media/photo.JPG'), isNonNegative);

      // The note is counted, and has no node.
      final media = nodeAt(tree, 'media');
      expect(nodeAt(tree, 'media/notes.txt'), -1);
      expect(tree.smallFilesOf(media), 1);
      expect(tree.filesOf(media), 3);
      expect(
        tree.bytesOf(media),
        greaterThanOrEqualTo(
          tree.bytesOf(film) + tree.bytesOf(nodeAt(tree, 'media/photo.JPG')),
        ),
      );

      // Largest first.
      expect(tree.nameOf(tree.childrenOf(media).first), 'film.mkv');
      expect(tree.pathOf(film), '${fixture.path}/media/film.mkv');
      expect(tree.ancestryOf(film), [ScanTree.root, media, film]);
    });

    test('shares a file with two names between them', () async {
      if (!fixture.hasHardLink) {
        markTestSkipped('this filesystem makes no hard links');
        return;
      }
      final tree = (await scanToEnd(fixture.path)).tree;
      final one = tree.bytesOf(nodeAt(tree, 'links/one.bin'));
      final two = tree.bytesOf(nodeAt(tree, 'links/two.bin'));
      final solo = tree.bytesOf(nodeAt(tree, 'links/solo.bin'));
      expect(one, two);
      // Together they are the one file they are.
      expect(one + two, solo);
    });

    test('sorts what it found by kind, and the kinds add up', () async {
      final scan = await scanToEnd(fixture.path);
      expect(scan.categoryFiles[FileCategory.videos.index], 1);
      expect(scan.categoryFiles[FileCategory.images.index], 1);
      expect(scan.categoryFiles[FileCategory.documents.index], 1);
      expect(scan.categoryFiles[FileCategory.archives.index], 1);
      // main.dart, and the `.bin` files under links/.
      expect(
        scan.categoryFiles[FileCategory.code.index],
        fixture.hasHardLink ? 4 : 3,
      );
      expect(
        scan.categoryBytes[FileCategory.videos.index],
        greaterThanOrEqualTo(600 * 1024),
      );
      final sum = scan.categoryBytes.fold<double>(0, (a, b) => a + b);
      expect(sum, scan.tree.bytesOf(ScanTree.root));
    });

    test('remembers the largest files, largest first', () async {
      final tree = (await scanToEnd(fixture.path)).tree;
      final largest = tree.largestFiles();
      expect(tree.nameOf(largest.first), 'film.mkv');
      expect(
        [for (final node in largest) tree.bytesOf(node)],
        orderedEquals(
          [for (final node in largest) tree.bytesOf(node)]
            ..sort((a, b) => b.compareTo(a)),
        ),
      );
      expect(largest.every(tree.isFile), isTrue);
    });

    test('is the same tree however finely the work is cut', () async {
      final whole = await scanToEnd(fixture.path);
      // A slice of nothing: every job reads one directory and hands the
      // rest back, so every directory arrives in a chunk of its own.
      final pieces = await scanToEnd(fixture.path, sliceMicros: 0);
      expect(sizesByPath(pieces.tree), sizesByPath(whole.tree));
      expect(pieces.tree.filesOf(ScanTree.root), whole.tree.filesOf(0));
      expect(pieces.tree.directoryCount, whole.tree.directoryCount);
      expect(pieces.categoryBytes, whole.categoryBytes);
    });

    test('is the same tree on worker isolates', () async {
      final inline = await scanToEnd(fixture.path);
      for (final slice in [0, kSliceMicros]) {
        final parallel = await scanToEnd(
          fixture.path,
          workers: IsolateScanWorkers(count: 3),
          sliceMicros: slice,
        );
        expect(parallel.error, isNull);
        expect(sizesByPath(parallel.tree), sizesByPath(inline.tree));
        expect(parallel.categoryFiles, inline.categoryFiles);
      }
    });

    test('of a folder that is not there fails, and says so', () async {
      final scan = await scanToEnd('${fixture.path}/nowhere');
      expect(scan.error, isNotNull);
      expect(scan.isFinished, isTrue);
    });

    test('follows its own root through a link', () async {
      final scan = await scanToEnd('${fixture.path}/links/elsewhere');
      expect(scan.error, isNull);
      expect(scan.tree.filesOf(ScanTree.root), 3);
    });

    test('marks a folder it may not open, and carries on', () async {
      final locked = Directory('${fixture.path}/projects/locked')..createSync();
      File('${locked.path}/secret').writeAsStringSync('x');
      Process.runSync('chmod', ['000', locked.path]);
      addTearDown(() => Process.runSync('chmod', ['755', locked.path]));
      var readable = true;
      try {
        locked.listSync();
      } on FileSystemException {
        readable = false;
      }
      if (readable) {
        markTestSkipped('running as a user no folder is closed to');
        return;
      }
      final tree = (await scanToEnd(fixture.path)).tree;
      expect(tree.deniedCount, 1);
      expect(tree.kindOf(nodeAt(tree, 'projects/locked')), ScanNodeKind.denied);
      expect(nodeAt(tree, 'media/film.mkv'), isNonNegative);
    });

    test('stopped reports its end once and keeps what it had', () async {
      var finished = 0;
      final scan = DiskScan(
        path: fixture.path,
        workers: InlineScanWorkers(),
        onProgress: () {},
        onFinished: () => finished++,
      );
      scan.start();
      scan.cancel();
      scan.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(finished, 1);
      expect(scan.wasCancelled, isTrue);
      expect(scan.isFinished, isTrue);
    });

    test('a path under / is not doubled at its root', () {
      final tree = ScanTree('/');
      expect(tree.pathOf(ScanTree.root), '/');
      expect(ScanTree('/home/user/').rootPath, '/home/user');
    });
  });

  group('a file\'s kind', () {
    test('is told from its extension, whatever its case', () {
      expect(categoryOfName('holiday.MP4'), FileCategory.videos);
      expect(categoryOfName('photo.jpeg'), FileCategory.images);
      expect(categoryOfName('song.flac'), FileCategory.audio);
      expect(categoryOfName('thesis.pdf'), FileCategory.documents);
      expect(categoryOfName('backup.tar.gz'), FileCategory.archives);
      expect(categoryOfName('main.dart'), FileCategory.code);
      expect(categoryOfName('libfoo.so'), FileCategory.apps);
    });

    test('is Other with no extension, a leading dot, or one it does not '
        'know', () {
      expect(categoryOfName('Makefile'), FileCategory.other);
      expect(categoryOfName('.bashrc'), FileCategory.other);
      expect(categoryOfName('trailing.'), FileCategory.other);
      expect(categoryOfName('file.unknownext'), FileCategory.other);
      expect(
        categoryOfName('archive.averyveryverylongextension'),
        FileCategory.other,
      );
      expect(categoryOfName(''), FileCategory.other);
    });
  });
}
