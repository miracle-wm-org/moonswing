// The pure half of the model: path arithmetic, the listing, its order and
// search, the type table and the chooser's filters.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/files/file_kind.dart';
import 'package:moonfile/files/mime.dart';
import 'package:moonfile/files/mounts.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonswing_host/moonswing_host.dart';

void main() {
  group('paths', () {
    test('basenameOf', () {
      expect(basenameOf('/home/user/photo.png'), 'photo.png');
      expect(basenameOf('/home/user/'), 'user');
      expect(basenameOf('/'), '/');
    });

    test('parentOf', () {
      expect(parentOf('/home/user/photo.png'), '/home/user');
      expect(parentOf('/home/'), '/');
      expect(parentOf('/home'), '/');
      expect(parentOf('/'), '/');
    });

    test('isWithin does not take a prefix for a parent', () {
      expect(isWithin('/home/user/a', '/home/user'), isTrue);
      expect(isWithin('/home/user', '/home/user'), isTrue);
      expect(isWithin('/home/username', '/home/user'), isFalse);
      expect(isWithin('/etc', '/'), isTrue);
    });

    test('extensionStart keeps a compound extension together', () {
      expect('report.pdf'.substring(extensionStart('report.pdf')), '.pdf');
      expect('site.tar.gz'.substring(extensionStart('site.tar.gz')), '.tar.gz');
      // A hidden file's dot is not an extension's.
      expect(extensionStart('.bashrc'), '.bashrc'.length);
      expect(extensionStart('README'), 'README'.length);
    });

    test('tildePath folds the home directory', () {
      expect(tildePath('/home/u', home: '/home/u'), '~');
      expect(tildePath('/home/u/Music', home: '/home/u'), '~/Music');
      expect(tildePath('/home/uu', home: '/home/u'), '/home/uu');
      expect(tildePath('/etc', home: '/'), '/etc');
    });

    test('expandTypedPath reads what a person types', () {
      String expand(String typed) =>
          expandTypedPath(typed, relativeTo: '/srv/data', home: '/home/u');
      expect(expand('~'), '/home/u');
      expect(expand('~/Pictures/'), '/home/u/Pictures');
      expect(expand('logs'), '/srv/data/logs');
      expect(expand('../other'), '/srv/other');
      expect(expand('/var//log/'), '/var/log');
      expect(expand('file:///tmp/a%20b'), '/tmp/a b');
      expect(expand('  '), '/srv/data');
    });

    test('invalidNameReason refuses what the filesystem would', () {
      expect(invalidNameReason('notes.txt'), isNull);
      expect(invalidNameReason(''), isNotNull);
      expect(invalidNameReason('  '), isNotNull);
      expect(invalidNameReason('a/b'), isNotNull);
      expect(invalidNameReason('..'), isNotNull);
      expect(invalidNameReason('x' * 256), isNotNull);
    });
  });

  group('compareNames', () {
    test('reads a run of digits as a number', () {
      final names = [
        'photo 10.jpg',
        'photo 9.jpg',
        'Photo 1.jpg',
        'photo 02.jpg',
      ];
      names.sort(compareNames);
      expect(names, [
        'Photo 1.jpg',
        'photo 02.jpg',
        'photo 9.jpg',
        'photo 10.jpg',
      ]);
    });

    test('ignores case but still orders names that differ only by it', () {
      expect(compareNames('apple', 'Banana'), lessThan(0));
      expect(compareNames('Readme', 'readme'), isNot(0));
      expect(compareNames('same', 'same'), 0);
    });
  });

  group('listDirectory', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('moonfile-list');
      Directory('${root.path}/beta').createSync();
      Directory('${root.path}/Alpha').createSync();
      Directory('${root.path}/.config').createSync();
      File('${root.path}/zebra.png').writeAsStringSync('xx');
      File('${root.path}/apple.txt').writeAsStringSync('12345');
      File('${root.path}/.hidden').writeAsStringSync('x');
      Link('${root.path}/to-beta').createSync('${root.path}/beta');
      Link('${root.path}/dangling').createSync('${root.path}/nowhere');
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('reads every entry, hidden ones included, with its stat', () {
      final listing = listDirectory(root.path);
      expect(listing.error, isNull);
      final byName = {for (final e in listing.entries) e.name: e};
      expect(byName.keys, hasLength(8));
      expect(byName['apple.txt']!.size, 5);
      expect(byName['apple.txt']!.isDirectory, isFalse);
      expect(byName['apple.txt']!.modified, isNotNull);
      expect(byName['beta']!.isDirectory, isTrue);
      expect(byName['beta']!.size, -1);
      expect(byName['.hidden']!.isHidden, isTrue);
    });

    test('a link to a folder is a folder, and a dangling one is broken', () {
      final byName = {
        for (final e in listDirectory(root.path).entries) e.name: e,
      };
      final link = byName['to-beta']!;
      expect(link.isSymlink, isTrue);
      expect(link.isDirectory, isTrue);
      expect(link.linkTarget, '${root.path}/beta');
      final dangling = byName['dangling']!;
      expect(dangling.isSymlink, isTrue);
      expect(dangling.isBroken, isTrue);
      expect(dangling.isDirectory, isFalse);
      expect(kindLabel(dangling), 'Broken link');
    });

    test(
      'a folder that cannot be read says why, rather than looking empty',
      () {
        final listing = listDirectory('${root.path}/not-here');
        expect(listing.entries, isEmpty);
        expect(listing.error, isNotNull);
        expect(listing.error, isNot(contains(root.path)));
      },
    );

    test('loadDirectory answers the same from another isolate', () async {
      final listing = await loadDirectory(root.path);
      expect(listing.entries, hasLength(8));
    });
  });

  group('sortEntries', () {
    FileEntry file(String name, {int size = 0, DateTime? modified}) =>
        FileEntry(
          path: '/d/$name',
          name: name,
          isDirectory: false,
          size: size,
          modified: modified,
        );
    FileEntry folder(String name) =>
        FileEntry(path: '/d/$name', name: name, isDirectory: true);

    final entries = [
      file('b.txt', size: 10, modified: DateTime(2026, 3)),
      folder('zeta'),
      file('a.png', size: 30, modified: DateTime(2026, 1)),
      folder('Alpha'),
      file('c.md', size: 20, modified: DateTime(2026, 2)),
    ];

    List<String> names(FileSort sort) => [
      for (final e in sortEntries(entries, sort)) e.name,
    ];

    test('folders first, then by name', () {
      expect(names(const FileSort()), [
        'Alpha',
        'zeta',
        'a.png',
        'b.txt',
        'c.md',
      ]);
    });

    test('descending keeps folders first', () {
      expect(names(const FileSort(ascending: false)), [
        'zeta',
        'Alpha',
        'c.md',
        'b.txt',
        'a.png',
      ]);
    });

    test('by size and by date', () {
      expect(
        names(const FileSort(key: FileSortKey.size, ascending: false)).skip(2),
        ['a.png', 'c.md', 'b.txt'],
      );
      expect(names(const FileSort(key: FileSortKey.modified)).skip(2), [
        'a.png',
        'c.md',
        'b.txt',
      ]);
    });

    test('by type groups extensions, names breaking the tie', () {
      expect(names(const FileSort(key: FileSortKey.type)).skip(2), [
        'c.md',
        'a.png',
        'b.txt',
      ]);
    });

    test('toggled flips the key it has and starts another sensibly', () {
      const byName = FileSort();
      expect(byName.toggled(FileSortKey.name).ascending, isFalse);
      // Sizes and dates read best from the largest and newest.
      expect(byName.toggled(FileSortKey.size).ascending, isFalse);
      expect(byName.toggled(FileSortKey.modified).ascending, isFalse);
      expect(byName.toggled(FileSortKey.type).ascending, isTrue);
    });
  });

  group('matchesSearch', () {
    test('every token, in any order, case-insensitively', () {
      expect(matchesSearch('4K-sunset-02.png', 'sun 4k'), isTrue);
      expect(matchesSearch('4K-sunset-02.png', 'moon'), isFalse);
      expect(matchesSearch('anything', '   '), isTrue);
    });
  });

  group('MimeDatabase', () {
    final db = MimeDatabase.parse([
      '# comment',
      '50:image/png:*.png',
      '50:image/jpeg:*.jpg',
      '50:application/gzip:*.gz',
      '50:application/x-compressed-tar:*.tar.gz',
      '50:text/x-makefile:makefile',
      '50:text/x-readme:readme*',
      'nonsense',
      '60:text/x-csrc:*.c',
      '50:text/x-c++src:*.C:cs',
    ]);

    test('types a name by its extension, whatever its case', () {
      expect(db.typeOf('/a/Photo.PNG'), 'image/png');
      expect(db.typeOf('shot.jpg'), 'image/jpeg');
      expect(db.typeOf('mystery'), isNull);
    });

    test('the longest suffix wins', () {
      expect(db.typeOf('site.tar.gz'), 'application/x-compressed-tar');
      expect(db.typeOf('notes.gz'), 'application/gzip');
    });

    test('literal names and wildcards', () {
      expect(db.typeOf('Makefile'), 'text/x-makefile');
      expect(db.typeOf('README.rst'), 'text/x-readme');
    });

    test('the heavier glob wins a tie', () {
      expect(db.typeOf('main.c'), 'text/x-csrc');
    });

    test('mimeMatches takes a type or its family', () {
      expect(mimeMatches('image/png', 'image/*'), isTrue);
      expect(mimeMatches('image/png', 'image/png'), isTrue);
      expect(mimeMatches('image/png', 'video/*'), isFalse);
      expect(mimeMatches('text/plain', '*/*'), isTrue);
    });

    test('a machine without the table types nothing and breaks nothing', () {
      final empty = MimeDatabase.parse(const []);
      expect(empty.isEmpty, isTrue);
      expect(empty.typeOf('a.png'), isNull);
    });
  });

  group('FilePickerFilter', () {
    test('one that names nothing matches everything', () {
      expect(FilePickerFilter.all.matches('/x/y.png'), isTrue);
      expect(FilePickerFilter.all.matches('/x/y'), isTrue);
      expect(FilePickerFilter.all.matches('/x/.hidden'), isTrue);
    });

    test('matches by extension, case-insensitively', () {
      const images = FilePickerFilter.images;
      expect(images.matches('/a/b/photo.JPG'), isTrue);
      expect(images.matches('/a/b/photo.webp'), isTrue);
      expect(images.matches('/a/b/notes.txt'), isFalse);
      expect(images.matches('/a/b/noext'), isFalse);
      expect(FilePickerFilter.desktopEntries.matches('/a/Foo.DESKTOP'), isTrue);
    });

    test('a compound extension', () {
      const tarballs = FilePickerFilter(label: 'T', extensions: {'.tar.gz'});
      expect(tarballs.matches('site.tar.gz'), isTrue);
      expect(tarballs.matches('site.gz'), isFalse);
    });

    test('matches by glob, as a portal client sends them', () {
      const filter = FilePickerFilter(
        label: 'Docs',
        globs: ['*.od[tsp]', 'README*'],
      );
      expect(filter.matches('/d/report.odt'), isTrue);
      expect(filter.matches('/d/REPORT.ODS'), isTrue);
      expect(filter.matches('/d/readme.md'), isTrue);
      expect(filter.matches('/d/report.pdf'), isFalse);
    });

    test('parse reads a label and its patterns', () {
      final filter = FilePickerFilter.parse('Images:*.png, .jpg ,image/*')!;
      expect(filter.label, 'Images');
      expect(filter.globs, ['*.png']);
      expect(filter.extensions, {'.jpg'});
      expect(filter.mimeTypes, ['image/*']);
      expect(filter.matches('a.png'), isTrue);
      expect(filter.matches('a.JPG'), isTrue);

      final bare = FilePickerFilter.parse('*.txt')!;
      expect(bare.label, '*.txt');
      expect(FilePickerFilter.parse(''), isNull);
      expect(FilePickerFilter.parse('Everything:')!.matchesEverything, isTrue);
    });
  });

  group('file kinds', () {
    test('a glyph per family', () {
      expect(iconForFile('/a/b.png'), MoonswingGlyph.fileImage);
      expect(iconForFile('/a/b.MP4'), MoonswingGlyph.fileVideo);
      expect(iconForFile('/a/b.unknownext'), MoonswingGlyph.file);
      expect(
        iconForEntry(const FileEntry(path: '/a', name: 'a', isDirectory: true)),
        MoonswingGlyph.folderFilled,
      );
    });

    test('only what the engine decodes has a thumbnail', () {
      FileEntry e(String name) => FileEntry(
        path: '/d/$name',
        name: name,
        isDirectory: false,
        modified: DateTime(2026),
      );
      expect(hasThumbnail(e('a.png')), isTrue);
      expect(hasThumbnail(e('a.svg')), isFalse);
      expect(hasThumbnail(e('a.txt')), isFalse);
    });

    test('sizes, dates and permission bits', () {
      const folder = FileEntry(path: '/a', name: 'a', isDirectory: true);
      expect(formatEntrySize(folder), 'Folder');
      expect(
        formatEntrySize(
          const FileEntry(
            path: '/b',
            name: 'b',
            isDirectory: false,
            size: 2048,
          ),
        ),
        '2.0K',
      );
      expect(
        formatEntrySize(
          const FileEntry(path: '/b', name: 'b', isDirectory: false),
        ),
        '',
      );
      final now = DateTime(2026, 8, 26, 18);
      expect(
        formatEntryModified(DateTime(2026, 8, 26, 9, 5), now: now),
        '09:05',
      );
      expect(
        formatEntryModified(DateTime(2026, 8, 25, 9, 5), now: now),
        '2026-08-25',
      );
      expect(formatMode(int.parse('755', radix: 8)), 'rwxr-xr-x');
      expect(formatMode(int.parse('600', radix: 8)), 'rw-------');
    });
  });

  group('mounts', () {
    final mounts = parseMountInfo([
      '22 1 8:1 / / rw,relatime shared:1 - ext4 /dev/sda1 rw',
      '30 22 0:26 / /run rw shared:5 - tmpfs tmpfs rw',
      r'90 22 8:17 / /media/u/My\040Stick rw shared:40 - vfat /dev/sdb1 rw',
      '91 22 8:33 / /mnt/data rw - ext4 /dev/sdc1 rw',
      'garbage',
    ]);

    test('parses the mount point, type and source, spaces unescaped', () {
      expect(mounts, hasLength(4));
      expect(mounts[2].point, '/media/u/My Stick');
      expect(mounts[2].type, 'vfat');
      expect(mounts[2].source, '/dev/sdb1');
    });

    test('mountPointOf is the longest mount a path is within', () {
      expect(
        mountPointOf('/media/u/My Stick/a/b', mounts),
        '/media/u/My Stick',
      );
      expect(mountPointOf('/home/u/a', mounts), '/');
      expect(mountPointOf('/running', mounts), '/');
    });

    test('userVolumes are what a person mounted', () {
      expect(
        [for (final m in userVolumes(mounts)) m.point],
        ['/media/u/My Stick', '/mnt/data'],
      );
    });
  });
}
