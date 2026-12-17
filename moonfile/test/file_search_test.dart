// Looking for a name everywhere: the walk, what it leaves out, and the order
// its answer is shown in.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_search.dart';
import 'package:moonfile/files/mounts.dart';

void main() {
  late Directory root;
  String p(String relative) => '${root.path}/$relative';

  setUp(() {
    root = Directory.systemTemp.createTempSync('moonfile-search');
    Directory(p('home/work/deep/deeper')).createSync(recursive: true);
    Directory(p('home/.cache')).createSync();
    Directory(p('usr/share')).createSync(recursive: true);
    Directory(p('proc/1')).createSync(recursive: true);
    File(p('home/report.txt')).writeAsStringSync('a');
    File(p('home/work/Annual Report 2024.pdf')).writeAsStringSync('b');
    File(p('home/work/deep/deeper/report-draft.md')).writeAsStringSync('c');
    File(p('home/.cache/report.tmp')).writeAsStringSync('d');
    File(p('home/.report')).writeAsStringSync('e');
    File(p('usr/share/report.txt')).writeAsStringSync('f');
    File(p('proc/1/report')).writeAsStringSync('g');
    Directory(p('usr/share/reports')).createSync();
  });

  tearDown(() => root.deleteSync(recursive: true));

  (List<String>, FileSearchDone) walk(
    String query, {
    List<String>? roots,
    bool showHidden = false,
    int limit = kSearchResultLimit,
    List<Mount> mounts = const [],
  }) {
    final events = <FileSearchEvent>[];
    walkForFiles(
      FileSearchRequest(
        query: query,
        roots: roots ?? [root.path],
        showHidden: showHidden,
        limit: limit,
      ),
      emit: events.add,
      mounts: mounts,
    );
    expect(events.last, isA<FileSearchDone>());
    expect(events.whereType<FileSearchDone>(), hasLength(1));
    final found = [
      for (final event in events.whereType<FileSearchFound>())
        for (final entry in event.entries)
          entry.path.substring(root.path.length + 1),
    ];
    return (found, events.last as FileSearchDone);
  }

  group('walkForFiles', () {
    test('finds a name in every folder, however deep', () {
      final (found, done) = walk('report');
      expect(found.toSet(), {
        'home/report.txt',
        'home/work/Annual Report 2024.pdf',
        'home/work/deep/deeper/report-draft.md',
        'usr/share/report.txt',
        'usr/share/reports',
        'proc/1/report',
      });
      expect(done.truncated, isFalse);
      expect(done.scanned, greaterThan(5));
    });

    test('matches every word, in any order and any case', () {
      expect(walk('2024 annual').$1, ['home/work/Annual Report 2024.pdf']);
      expect(walk('REPORT draft').$1, [
        'home/work/deep/deeper/report-draft.md',
      ]);
      expect(walk('nothing-is-called-this').$1, isEmpty);
    });

    test('an empty search finds nothing, rather than everything', () {
      final (found, done) = walk('   ');
      expect(found, isEmpty);
      expect(done.scanned, 0);
    });

    test('leaves hidden names out, and hidden folders unread', () {
      final plain = walk('report').$1;
      expect(plain, isNot(contains('home/.report')));
      expect(plain, isNot(contains('home/.cache/report.tmp')));
      final all = walk('report', showHidden: true).$1;
      expect(all, containsAll(['home/.report', 'home/.cache/report.tmp']));
    });

    test('what is nearest a root is found first', () {
      final (found, _) = walk('report', roots: [p('home')]);
      expect(found.first, 'home/report.txt');
      expect(found.last, 'home/work/deep/deeper/report-draft.md');
    });

    test('an earlier root is not walked again from a later one', () {
      final (found, _) = walk('report.txt', roots: [p('home'), root.path]);
      expect(found, ['home/report.txt', 'usr/share/report.txt']);
    });

    test('does not walk into what is not a disk', () {
      final (found, _) = walk(
        'report',
        mounts: [
          Mount(point: p('proc'), type: 'proc', source: 'proc'),
          Mount(point: p('usr'), type: 'ext4', source: '/dev/sda2'),
        ],
      );
      expect(found, isNot(contains('proc/1/report')));
      expect(found, contains('usr/share/report.txt'));
    });

    test('a root is walked whatever it is mounted as', () {
      final (found, _) = walk(
        'report',
        roots: [p('proc')],
        mounts: [Mount(point: p('proc'), type: 'proc', source: 'proc')],
      );
      expect(found, ['proc/1/report']);
    });

    test('finds a link to a folder and does not follow it', () {
      Link(p('home/loop')).createSync(p('home'));
      final (found, _) = walk('loop');
      expect(found, ['home/loop']);
      // Followed, the walk would find the report through the link as well.
      expect(walk('report.txt', roots: [p('home')]).$1, ['home/report.txt']);
    });

    test('stops at its limit and says there was more', () {
      final (found, done) = walk('report', limit: 2);
      expect(found, hasLength(2));
      expect(done.truncated, isTrue);
    });

    test('asked to stop, it stops', () {
      var asked = 0;
      final events = <FileSearchEvent>[];
      walkForFiles(
        FileSearchRequest(query: 'report', roots: [root.path]),
        emit: events.add,
        stop: () => ++asked > 1,
        mounts: const [],
      );
      expect(events.last, isA<FileSearchDone>());
      expect(events.last.scanned, 1);
    });

    test('searchInIsolate answers the same from another isolate', () async {
      final events = await searchInIsolate(
        FileSearchRequest(query: 'draft', roots: [p('home')]),
      ).toList();
      expect(events.last, isA<FileSearchDone>());
      expect(
        [
          for (final event in events.whereType<FileSearchFound>())
            for (final entry in event.entries) entry.name,
        ],
        ['report-draft.md'],
      );
    });

    test('a cancelled search says no more', () async {
      final seen = <FileSearchEvent>[];
      final subscription = searchInIsolate(
        FileSearchRequest(query: 'report', roots: [root.path]),
      ).listen(seen.add);
      await subscription.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(seen, isEmpty);
    });
  });

  group('isSearchedMount', () {
    Mount at(String point, String type) =>
        Mount(point: point, type: type, source: type);

    test('disks are, the kernel\'s and the network\'s are not', () {
      expect(isSearchedMount(at('/', 'ext4')), isTrue);
      expect(isSearchedMount(at('/media/u/stick', 'vfat')), isTrue);
      expect(isSearchedMount(at('/home', 'btrfs')), isTrue);
      expect(isSearchedMount(at('/proc', 'proc')), isFalse);
      expect(isSearchedMount(at('/sys', 'sysfs')), isFalse);
      expect(isSearchedMount(at('/dev', 'devtmpfs')), isFalse);
      expect(isSearchedMount(at('/snap/core22/1', 'squashfs')), isFalse);
      expect(isSearchedMount(at('/mnt/share', 'nfs4')), isFalse);
      expect(isSearchedMount(at('/mnt/share', 'cifs')), isFalse);
    });

    test('memory is not, except where people keep things', () {
      expect(isSearchedMount(at('/run', 'tmpfs')), isFalse);
      expect(isSearchedMount(at('/run/user/1000', 'tmpfs')), isFalse);
      expect(isSearchedMount(at('/tmp', 'tmpfs')), isTrue);
    });
  });

  group('search locations', () {
    test('carry what is searched for, whatever it is', () {
      for (final query in ['report', 'a b', 'ünïcode/and?odd#bits', '']) {
        final location = searchLocation(query);
        expect(isSearchLocation(location), isTrue);
        expect(searchQueryOf(location), query);
      }
      expect(isSearchLocation('/home/u'), isFalse);
      expect(isSearchLocation('trash:///'), isFalse);
      expect(searchQueryOf('/home/u'), '');
    });
  });

  group('rankFound', () {
    FileEntry entry(String path) => FileEntry(
      path: path,
      name: path.substring(path.lastIndexOf('/') + 1),
      isDirectory: false,
    );

    List<String> ranked(List<String> paths, String query) => [
      for (final found in rankFound(
        [for (final path in paths) entry(path)],
        query,
        home: '/home/u',
      ))
        found.path,
    ];

    test('the name itself, then what starts with it, then what holds it', () {
      expect(
        ranked([
          '/home/u/old-report.txt',
          '/home/u/reports.txt',
          '/home/u/report.txt',
          '/home/u/draft report final.txt',
        ], 'report'),
        [
          '/home/u/report.txt',
          '/home/u/reports.txt',
          '/home/u/draft report final.txt',
          '/home/u/old-report.txt',
        ],
      );
    });

    test('scattered words rank below the phrase', () {
      expect(
        ranked([
          '/home/u/report of the annual.txt',
          '/home/u/annual report',
        ], ('annual report')),
        ['/home/u/annual report', '/home/u/report of the annual.txt'],
      );
    });

    test('the home folder before the system, the shallow before the deep', () {
      expect(
        ranked([
          '/usr/share/doc/report.txt',
          '/home/u/a/b/c/report.txt',
          '/home/u/report.txt',
          '/opt/report.txt',
        ], 'report.txt'),
        [
          '/home/u/report.txt',
          '/home/u/a/b/c/report.txt',
          '/opt/report.txt',
          '/usr/share/doc/report.txt',
        ],
      );
    });

    test('a folder is ranked as a file is, not put first', () {
      final found = rankFound(
        [
          const FileEntry(
            path: '/home/u/reporting',
            name: 'reporting',
            isDirectory: true,
          ),
          entry('/home/u/report'),
        ],
        'report',
        home: '/home/u',
      );
      expect([for (final e in found) e.name], ['report', 'reporting']);
    });
  });
}
