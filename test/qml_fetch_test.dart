import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonswing/qml/qml_fetch.dart';
import 'package:moonswing_core/qml_modules.dart';

/// A tar archive of [files] (path to contents); a null content is a
/// symbolic link to `/etc/passwd`.
Uint8List tarOf(Map<String, String?> files, {String? paxPathFor}) {
  final out = BytesBuilder();
  void entry(String name, List<int> data, int type, {String link = ''}) {
    final header = Uint8List(512);
    void put(int at, String text) {
      final bytes = utf8.encode(text);
      header.setRange(at, at + bytes.length, bytes);
    }

    put(0, name.length > 100 ? name.substring(0, 100) : name);
    put(100, '0000644\x00');
    put(108, '0000000\x00');
    put(116, '0000000\x00');
    put(124, '${data.length.toRadixString(8).padLeft(11, '0')}\x00');
    put(136, '00000000000\x00');
    header[156] = type;
    put(157, link);
    put(257, 'ustar\x0000');
    out.add(header);
    out.add(data);
    out.add(Uint8List((512 - data.length % 512) % 512));
  }

  files.forEach((name, content) {
    if (content == null) {
      entry(name, const [], 0x32, link: '/etc/passwd');
      return;
    }
    if (name == paxPathFor) {
      final record = 'path=$name\n';
      final length = record.length + 3;
      entry('PaxHeader', utf8.encode('$length $record'), 0x78);
      entry('truncated', utf8.encode(content), 0x30);
    } else {
      entry(name, utf8.encode(content), 0x30);
    }
  });
  out.add(Uint8List(1024));
  return out.takeBytes();
}

bool known(String module) => const {
      'QtQuick', 'QtQuick.Layouts', 'Quickshell', 'Quickshell.Io', //
      'Quickshell.Hyprland',
    }.contains(module);

void main() {
  group('a pasted line', () {
    GithubSource github(String input) =>
        parseQmlSource(input, environment: const {'HOME': '/home/u'})
            as GithubSource;

    test('is a GitHub repository, however it is spelt', () {
      for (final input in [
        'owner/shell',
        'github.com/owner/shell',
        'https://github.com/owner/shell',
        'https://github.com/owner/shell.git',
        'https://www.github.com/owner/shell/',
      ]) {
        final s = github(input);
        expect((s.owner, s.repo, s.ref, s.path), ('owner', 'shell', null, null),
            reason: input);
      }
      expect(github('owner/shell').archive.toString(),
          'https://codeload.github.com/owner/shell/tar.gz/HEAD');
      expect(github('owner/shell').name, 'owner-shell');
    });

    test('keeps the branch and the file or folder a link points at', () {
      var s = github('https://github.com/o/r/blob/main/modules/bar/Clock.qml');
      expect((s.ref, s.path), ('main', 'modules/bar/Clock.qml'));
      s = github('https://github.com/o/r/tree/dev/modules');
      expect((s.ref, s.path), ('dev', 'modules'));
      expect(s.archive.path, '/o/r/tar.gz/dev');
      // A raw link is the repository too: a widget needs what is beside it.
      s = github('https://raw.githubusercontent.com/o/r/main/bar/Clock.qml');
      expect((s.owner, s.repo, s.ref, s.path), ('o', 'r', 'main', 'bar/Clock.qml'));
      s = github(
          'https://raw.githubusercontent.com/o/r/refs/heads/main/bar/Clock.qml');
      expect((s.ref, s.path), ('main', 'bar/Clock.qml'));
    });

    test('is a file, a git remote, or a path', () {
      const env = {'HOME': '/home/u'};
      expect(parseQmlSource('https://example.org/x/Clock.qml'),
          isA<FileUrlSource>().having((s) => s.name, 'name', 'Clock.qml'));
      expect(parseQmlSource('https://gitlab.com/me/dots'),
          isA<GitSource>().having((s) => s.name, 'name', 'me-dots'));
      expect(parseQmlSource('git@codeberg.org:me/dots.git'),
          isA<GitSource>().having((s) => s.name, 'name', 'me-dots'));
      expect(parseQmlSource('~/src/bar', environment: env),
          isA<LocalSource>().having((s) => s.path, 'path', '/home/u/src/bar'));
      expect(parseQmlSource('/opt/bar/Clock.qml'), isA<LocalSource>());
      for (final nothing in ['', '   ', 'clock', 'https://example.org']) {
        expect(parseQmlSource(nothing), isNull, reason: nothing);
      }
    });
  });

  group('an archive', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('qml_fetch'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('is unpacked under one folder, its own top folder taken off', () {
      final long = 'r-abc/${'deep/' * 30}Leaf.qml';
      final count = extractTar(
          tarOf({
            'r-abc/shell.qml': 'ShellRoot {}',
            'r-abc/bar/Clock.qml': 'Text {}',
            long: 'Item {}',
          }, paxPathFor: long),
          dir.path);
      expect(count, 3);
      expect(File('${dir.path}/shell.qml').readAsStringSync(), 'ShellRoot {}');
      expect(File('${dir.path}/bar/Clock.qml').existsSync(), isTrue);
      expect(File('${dir.path}/${'deep/' * 30}Leaf.qml').readAsStringSync(),
          'Item {}');
    });

    test('never writes outside it, and follows no link', () {
      final count = extractTar(
          tarOf({
            'r/../../escape.qml': 'x',
            'r/ok/../../../escape2.qml': 'x',
            '/abs.qml': 'x',
            'r/link.qml': null,
            'r/.git/config': 'x',
            'r/fine.qml': 'Item {}',
          }),
          dir.path);
      expect(count, 1);
      expect(dir.listSync(recursive: true).map((e) => e.path),
          ['${dir.path}/fine.qml']);
      expect(File('${dir.parent.path}/escape.qml').existsSync(), isFalse);
      expect(safeArchivePath('r/a/../b'), isNull);
      expect(safeArchivePath('r'), isNull);
      expect(safeArchivePath('/r/a.qml'), 'a.qml');
    });
  });

  group('a fetch', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('qml_fetch'));
    tearDown(() => dir.deleteSync(recursive: true));

    QmlFetcher fetcher(Map<String, List<int>> pages, {GitRunner? git}) =>
        QmlFetcher(
          directory: '${dir.path}/qml',
          git: git,
          client: MockClient((request) async {
            final body = pages['${request.url}'];
            return body == null
                ? http.Response('', 404)
                : http.Response.bytes(body, 200);
          }),
        );

    test('downloads a GitHub repository into its own folder', () async {
      final archive = gzip.encode(tarOf({
        'shell-abc/shell.qml': 'ShellRoot {}',
        'shell-abc/bar/Clock.qml': 'import QtQuick\nText {}',
      }));
      final f = fetcher(
          {'https://codeload.github.com/me/shell/tar.gz/main': archive});
      final got = await f.fetch(parseQmlSource(
          'https://github.com/me/shell/blob/main/bar/Clock.qml')!);
      expect(got.directory, '${dir.path}/qml/me-shell');
      expect(got.selected, '${dir.path}/qml/me-shell/bar/Clock.qml');
      expect(File(got.selected!).existsSync(), isTrue);
      final note = jsonDecode(
          File('${got.directory}/$kQmlSourceNote').readAsStringSync()) as Map;
      expect(note['source'], 'github.com/me/shell');
      expect(listQmlDownloads('${dir.path}/qml'), [got.directory]);
    });

    test('a second fetch replaces the first, and a failed one leaves it',
        () async {
      final first = gzip.encode(tarOf({'r-1/Old.qml': 'Item {}'}));
      final second = gzip.encode(tarOf({'r-2/New.qml': 'Item {}'}));
      final source = parseQmlSource('me/r')!;
      const url = 'https://codeload.github.com/me/r/tar.gz/HEAD';
      await fetcher({url: first}).fetch(source);
      await fetcher({url: second}).fetch(source);
      final target = '${dir.path}/qml/me-r';
      expect(File('$target/New.qml').existsSync(), isTrue);
      expect(File('$target/Old.qml').existsSync(), isFalse);
      await expectLater(
          fetcher({url: utf8.encode('not an archive')}).fetch(source),
          throwsA(anything));
      expect(File('$target/New.qml').existsSync(), isTrue);
      // Nothing half-made is left beside it.
      expect(Directory('${dir.path}/qml').listSync().map((e) => e.path),
          [target]);
    });

    test('never replaces a folder or a file it did not download', () async {
      const url = 'https://codeload.github.com/me/r/tar.gz/HEAD';
      final mine = Directory('${dir.path}/qml/me-r')..createSync(recursive: true);
      File('${mine.path}/Mine.qml').writeAsStringSync('Item {}');
      await expectLater(
          fetcher({url: gzip.encode(tarOf({'r-1/New.qml': 'Item {}'}))})
              .fetch(parseQmlSource('me/r')!),
          throwsA(isA<QmlFetchException>().having((e) => e.message, 'message',
              contains('was not downloaded by Moonswing'))));
      expect(File('${mine.path}/Mine.qml').existsSync(), isTrue);

      File('${dir.path}/qml/Clock.qml').writeAsStringSync('// my own clock');
      final f = fetcher(
          {'https://example.org/w/Clock.qml': utf8.encode('Text {}')});
      await expectLater(
          f.fetch(parseQmlSource('https://example.org/w/Clock.qml')!),
          throwsA(isA<QmlFetchException>()
              .having((e) => e.message, 'message', contains('already there'))));
      expect(File('${dir.path}/qml/Clock.qml').readAsStringSync(),
          '// my own clock');
    });

    test('an archive that inflates past the limit is refused as it inflates',
        () {
      // Sixteen megabytes of zeros is a few kilobytes compressed.
      final bomb = Uint8List.fromList(gzip.encode(Uint8List(16 * 1024 * 1024)));
      expect(bomb.length, lessThan(64 * 1024));
      expect(
          () => gunzipBounded(bomb, limit: 1024 * 1024),
          throwsA(isA<QmlFetchException>()
              .having((e) => e.message, 'message', contains('too large'))));
      expect(gunzipBounded(bomb).length, 16 * 1024 * 1024);
      expect(() => gunzipBounded(Uint8List.fromList(utf8.encode('nope'))),
          throwsA(isA<QmlFetchException>()));
    });

    test('says why it could not', () async {
      await expectLater(
          fetcher({}).fetch(parseQmlSource('me/missing')!),
          throwsA(isA<QmlFetchException>().having((e) => e.message, 'message',
              contains('No repository at github.com/me/missing'))));
      await expectLater(
          fetcher({}, git: (_) => throw const ProcessException('git', []))
              .fetch(parseQmlSource('https://gitlab.com/me/dots')!),
          throwsA(isA<QmlFetchException>()
              .having((e) => e.message, 'message', contains('package: git'))));
      await expectLater(
          fetcher({}).fetch(const LocalSource('/no/such/place')),
          throwsA(isA<QmlFetchException>()));
    });

    test('a single file lands in the modules folder; git is a shallow clone',
        () async {
      final f = fetcher({
        'https://example.org/w/Clock.qml': utf8.encode('Text {}'),
      }, git: (arguments) async {
        expect(arguments.sublist(0, 4), ['clone', '--depth', '1', '--']);
        Directory('${arguments.last}/.git').createSync(recursive: true);
        File('${arguments.last}/Bar.qml').writeAsStringSync('Item {}');
        return ProcessResult(1, 0, '', '');
      });
      final file =
          await f.fetch(parseQmlSource('https://example.org/w/Clock.qml')!);
      expect(file.selected, '${dir.path}/qml/Clock.qml');
      expect(File(file.selected!).readAsStringSync(), 'Text {}');
      final repo = await f.fetch(parseQmlSource('https://gitlab.com/me/dots')!);
      expect(File('${repo.directory}/Bar.qml').existsSync(), isTrue);
      expect(Directory('${repo.directory}/.git').existsSync(), isFalse);
    });
  });

  group('what is offered', () {
    test('is what a bar can show, widgets first', () {
      final dir = Directory.systemTemp.createTempSync('qml_scan');
      addTearDown(() => dir.deleteSync(recursive: true));
      void write(String path, String text) => File('${dir.path}/$path')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
      write('shell.qml',
          'import Quickshell\nShellRoot { Variants { PanelWindow {} } }');
      write('modules/bar/Clock.qml',
          '// a clock\nimport QtQuick\nimport qs.services\nText { text: "x" }');
      write('modules/bar/Fancy.qml',
          'import QtQuick\nimport QtQuick.Effects\nimport Quickshell.Hyprland\nItem {}');
      write('services/Time.qml', 'pragma Singleton\nimport Quickshell\nSingleton {}');
      write('services/Poller.qml', 'import Quickshell\nScope { }');
      write('windows/Launcher.qml', 'import Quickshell\nFloatingWindow {}');
      write('util/helpers.js', 'function f() {}');
      write('.hidden/Secret.qml', 'Item {}');
      write('Bar.qml', '/* PanelWindow {} is not the root */\nimport Quickshell\nPanelWindow {}');

      final found = scanQmlModules(dir.path, knowsModule: known);
      expect(found.map((c) => c.relative), [
        'modules/bar/Clock.qml',
        'modules/bar/Fancy.qml',
        'Bar.qml',
        'shell.qml',
      ]);
      final clock = found.first;
      expect((clock.name, clock.folder, clock.rootType, clock.kind),
          ('Clock', 'modules/bar', 'Text', QmlFileKind.widget));
      expect(clock.missing, isEmpty);
      expect(found[1].missing, ['QtQuick.Effects']);
      expect(found[2].kind, QmlFileKind.bar);
      expect(found[3].kind, QmlFileKind.bar);
    });

    test('is named in a layout by the shortest key that finds it', () {
      const env = {'HOME': '/home/u'};
      expect(qmlModuleKey('/home/u/.config/moonswing/qml/me-shell/bar/Clock.qml', env),
          'qml:me-shell/bar/Clock');
      expect(qmlModuleKey('/opt/bar/Clock.qml', env), 'qml:/opt/bar/Clock');
      for (final path in [
        '/home/u/.config/moonswing/qml/me-shell/bar/Clock.qml',
        '/opt/bar/Clock.qml',
      ]) {
        expect(qmlModulePath(qmlModuleKey(path, env), env), path);
      }
    });
  });
}
