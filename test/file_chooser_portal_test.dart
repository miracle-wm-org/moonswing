import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/app/arguments.dart';
import 'package:moonfile/picker.dart';

import 'package:moonswing/file_chooser/file_chooser_portal.dart';
import 'package:moonswing/file_chooser/file_chooser_request.dart';
import 'package:moonswing/file_chooser/moonfile_launcher.dart';
import 'package:moonswing/portal_bus.dart';
import 'package:moonswing/screencast/screencast_portal.dart'
    show requestInterface;

/// The FileChooser portal backend: what a portal call becomes on Moonfile's
/// command line, and — over a real D-Bus connection, an in-process bus — what
/// the application is told once the chooser answers.
///
/// The chooser itself is a fake launcher. What can go wrong here is a
/// signature, an option read as the wrong type, or an argument Moonfile's own
/// parser would refuse, so the arguments are run through that parser too.

DBusValue _filter(String label, List<(int, String)> rules) => DBusStruct([
  DBusString(label),
  DBusArray(DBusSignature('(us)'), [
    for (final (kind, pattern) in rules)
      DBusStruct([DBusUint32(kind), DBusString(pattern)]),
  ]),
]);

DBusValue _bytes(String path) => DBusArray.byte([...utf8.encode(path), 0]);

class _FakeRun implements ChooserRun {
  final Completer<ChooserOutcome> done = Completer<ChooserOutcome>();
  bool cancelled = false;

  @override
  Future<ChooserOutcome> get outcome => done.future;

  @override
  void cancel() {
    cancelled = true;
    if (!done.isCompleted) done.complete(const ChooserCancelled());
  }
}

void main() {
  group('the command line', () {
    test('an open request carries its title, label, folder and switches', () {
      final call = FileChooserCall.from(
        FileChooserKind.openFile,
        title: 'Attach a file',
        options: {
          'accept_label': const DBusString('_Attach'),
          'multiple': const DBusBoolean(true),
          'current_folder': _bytes('/home/u/Documents'),
        },
      );
      expect(call.arguments, [
        '--pick',
        '--json',
        '--multiple',
        '--title=Attach a file',
        '--accept=Attach',
        '--folder=/home/u/Documents',
      ]);
    });

    test('directory asks for a folder', () {
      final call = FileChooserCall.from(
        FileChooserKind.openFile,
        title: '',
        options: {'directory': const DBusBoolean(true)},
      );
      expect(call.arguments, ['--pick', '--json', '--directory']);
    });

    test('the filter asked for goes first, and its index maps back', () {
      final images = _filter('Images', [(1, 'image/*'), (0, '*.svg')]);
      final text = _filter('Text: plain', [(0, '*.txt')]);
      final call = FileChooserCall.from(
        FileChooserKind.openFile,
        title: 'Open',
        options: {
          'filters': DBusArray(DBusSignature('(sa(us))'), [images, text]),
          'current_filter': text,
        },
      );
      expect(call.arguments.where((a) => a.startsWith('--filter=')), [
        '--filter=Text  plain:*.txt',
        '--filter=Images:image/*,*.svg',
      ]);
      final results = call.results(
        ['/home/u/a.txt'],
        filterIndex: 0,
        exists: (_) => false,
      );
      expect(results['current_filter'], text);
      expect((results['uris'] as DBusArray).children, [
        const DBusString('file:///home/u/a.txt'),
      ]);
    });

    test('a filter that is not one costs that filter', () {
      final call = FileChooserCall.from(
        FileChooserKind.openFile,
        title: '',
        options: {
          'filters': DBusArray(DBusSignature('v'), [
            const DBusVariant(DBusString('nonsense')),
            DBusVariant(_filter('', const [])),
            DBusVariant(_filter('Sheets', [(0, '*.csv'), (0, 'a,b')])),
          ]),
        },
      );
      expect(call.filters.map((f) => f.spec), ['Sheets:*.csv']);
    });

    test('a save takes its name and folder from current_file', () {
      final call = FileChooserCall.from(
        FileChooserKind.saveFile,
        title: 'Save',
        options: {'current_file': _bytes('/home/u/Pictures/shot.png')},
      );
      expect(call.arguments, [
        '--pick',
        '--json',
        '--save',
        '--title=Save',
        '--folder=/home/u/Pictures',
        '--name=shot.png',
      ]);
    });

    test('current_name wins over the file it would replace', () {
      final call = FileChooserCall.from(
        FileChooserKind.saveFile,
        title: '',
        options: {
          'current_name': const DBusString('copy.png'),
          'current_file': _bytes('/home/u/Pictures/shot.png'),
          'current_folder': _bytes('/tmp'),
        },
      );
      expect(call.arguments, containsAll(['--folder=/tmp', '--name=copy.png']));
    });

    test(
      'SaveFiles puts every name in the folder chosen, none over another',
      () {
        final call = FileChooserCall.from(
          FileChooserKind.saveFiles,
          title: 'Save all',
          options: {
            'files': DBusArray(DBusSignature('ay'), [
              _bytes('a.txt'),
              _bytes('notes'),
              _bytes('a.txt'),
            ]),
          },
        );
        expect(call.arguments, [
          '--pick',
          '--json',
          '--directory',
          '--title=Save all',
        ]);
        final results = call.results([
          '/home/u/out',
        ], exists: (path) => path == '/home/u/out/notes');
        expect((results['uris'] as DBusArray).children, [
          const DBusString('file:///home/u/out/a.txt'),
          const DBusString('file:///home/u/out/notes%20(1)'),
          const DBusString('file:///home/u/out/a%20(1).txt'),
        ]);
      },
    );

    test('Moonfile reads every argument the backend writes', () {
      final call = FileChooserCall.from(
        FileChooserKind.saveFile,
        title: '--a title that begins with dashes',
        options: {
          'accept_label': const DBusString('E_xport'),
          'current_name': const DBusString('report.pdf'),
          'current_folder': _bytes('/home/u'),
          'filters': DBusArray(DBusSignature('(sa(us))'), [
            _filter('PDF', [(1, 'application/pdf'), (0, '*.pdf')]),
          ]),
        },
      );
      final parsed = parseMoonfileArguments(
        call.arguments,
        workingDirectory: '/',
      );
      expect(parsed, isA<PickArguments>());
      final pick = parsed as PickArguments;
      expect(pick.json, isTrue);
      expect(
        pick.request,
        FilePickerRequest(
          filters: const [
            FilePickerFilter(
              label: 'PDF',
              globs: ['*.pdf'],
              mimeTypes: ['application/pdf'],
            ),
          ],
          allowMultiple: false,
          save: true,
          suggestedName: 'report.pdf',
          initialDirectory: '/home/u',
          title: '--a title that begins with dashes',
          acceptLabel: 'Export',
        ),
      );
    });

    test('the answer is the last line that is one', () {
      final printed =
          'The Dart VM service is listening on http://x/\n'
          '{"not":"it"}\n'
          '${formatPickResult(['/a b', '/c'], json: true, filterIndex: 1)}';
      final answer = parseChooserOutput(printed);
      expect(answer?.paths, ['/a b', '/c']);
      expect(answer?.filter, 1);
      expect(parseChooserOutput('nothing\n'), isNull);
    });
  });

  group('finding Moonfile', () {
    test('the snap launcher, then beside the shell, then PATH', () {
      String? find(Set<String> files, {Map<String, String> env = const {}}) =>
          locateMoonfile(
            environment: env,
            shellExecutable: '/opt/lib/moonswing/moonswing',
            isFile: files.contains,
          );
      const beside = '/opt/lib/moonswing/../moonfile/moonfile';
      expect(
        find({'/snap/m/1/bin/moonfile', beside}, env: {'SNAP': '/snap/m/1'}),
        '/snap/m/1/bin/moonfile',
      );
      expect(
        find({beside, '/usr/bin/moonfile'}, env: {'PATH': '/usr/bin'}),
        beside,
      );
      expect(
        find({'/usr/bin/moonfile'}, env: {'PATH': '/bin:/usr/bin'}),
        '/usr/bin/moonfile',
      );
      expect(find({}, env: {'PATH': '/bin'}), isNull);
    });
  });

  group('over the bus', () {
    late Directory dir;
    late DBusServer bus;
    late DBusClient shellSide;
    late DBusClient frontend;
    late DBusRemoteObject portal;
    late List<List<String>> launched;
    late List<_FakeRun> runs;
    late List<ChooserFailed> failures;
    late FileChooserPortalBackend backend;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('file_chooser');
      bus = DBusServer();
      final address = await bus.listenAddress(
        DBusAddress.unix(path: '${dir.path}/bus'),
      );
      shellSide = DBusClient(address);
      frontend = DBusClient(address);
      launched = [];
      runs = [];
      failures = [];
      backend = FileChooserPortalBackend(
        shellSide,
        launch: (arguments) {
          launched.add(arguments);
          final run = _FakeRun();
          runs.add(run);
          return run;
        },
        onFailure: failures.add,
        exists: (_) => false,
      );
      await shellSide.registerObject(backend);
      await shellSide.requestName(kPortalBusName);
      portal = DBusRemoteObject(
        frontend,
        name: kPortalBusName,
        path: DBusObjectPath(kPortalObjectPath),
      );
    });

    tearDown(() async {
      backend.dispose();
      await frontend.close();
      await shellSide.close();
      await bus.close();
      await dir.delete(recursive: true);
    });

    Future<DBusMethodSuccessResponse> call(
      String method, {
      String handle = '/org/freedesktop/portal/desktop/request/1_1/t',
      String title = 'Open',
      Map<String, DBusValue> options = const {},
    }) => portal.callMethod(fileChooserInterface, method, [
      DBusObjectPath(handle),
      const DBusString('org.example.App'),
      const DBusString(''),
      DBusString(title),
      DBusDict.stringVariant(options),
    ], replySignature: DBusSignature('ua{sv}'));

    Future<void> untilLaunched(int count) async {
      while (runs.length < count) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    Map<String, DBusValue> resultsOf(DBusMethodSuccessResponse reply) => {
      for (final entry in (reply.values[1] as DBusDict).children.entries)
        (entry.key as DBusString).value: (entry.value as DBusVariant).value,
    };

    test('OpenFile answers with the chosen files as URIs', () async {
      final reply = call(
        'OpenFile',
        options: {
          'multiple': const DBusBoolean(true),
          'filters': DBusArray(DBusSignature('(sa(us))'), [
            _filter('Images', [(1, 'image/*')]),
          ]),
        },
      );
      await untilLaunched(1);
      expect(launched.single, [
        '--pick',
        '--json',
        '--multiple',
        '--title=Open',
        '--filter=Images:image/*',
      ]);
      runs.single.done.complete(
        const ChooserChose(['/home/u/a.png', '/home/u/b c.png'], filter: 0),
      );
      final answer = await reply;
      expect(answer.values[0], const DBusUint32(0));
      final results = resultsOf(answer);
      expect((results['uris'] as DBusArray).children, [
        const DBusString('file:///home/u/a.png'),
        const DBusString('file:///home/u/b%20c.png'),
      ]);
      expect(results['current_filter'], _filter('Images', [(1, 'image/*')]));
      expect(results['writable'], const DBusBoolean(true));
    });

    test('SaveFile answers with the path to write', () async {
      final reply = call(
        'SaveFile',
        title: 'Save',
        options: {'current_name': const DBusString('notes.txt')},
      );
      await untilLaunched(1);
      expect(launched.single, [
        '--pick',
        '--json',
        '--save',
        '--title=Save',
        '--name=notes.txt',
      ]);
      runs.single.done.complete(const ChooserChose(['/home/u/notes.txt']));
      final answer = await reply;
      expect(answer.values[0], const DBusUint32(0));
      expect((resultsOf(answer)['uris'] as DBusArray).children, [
        const DBusString('file:///home/u/notes.txt'),
      ]);
    });

    test('SaveFiles answers with one URI a name', () async {
      final reply = call(
        'SaveFiles',
        options: {
          'files': DBusArray(DBusSignature('ay'), [_bytes('a'), _bytes('b')]),
        },
      );
      await untilLaunched(1);
      runs.single.done.complete(const ChooserChose(['/out']));
      expect((resultsOf(await reply)['uris'] as DBusArray).children, [
        const DBusString('file:///out/a'),
        const DBusString('file:///out/b'),
      ]);
    });

    test('closing the chooser is a cancel, not an error', () async {
      final reply = call('OpenFile');
      await untilLaunched(1);
      runs.single.done.complete(const ChooserCancelled());
      final answer = await reply;
      expect(answer.values[0], const DBusUint32(1));
      expect(resultsOf(answer), isEmpty);
      expect(failures, isEmpty);
    });

    test(
      'the request object closes the chooser, and goes with the call',
      () async {
        const handle = '/org/freedesktop/portal/desktop/request/1_1/close';
        final reply = call('OpenFile', handle: handle);
        await untilLaunched(1);
        final request = DBusRemoteObject(
          frontend,
          name: kPortalBusName,
          path: DBusObjectPath(handle),
        );
        await request.callMethod(
          requestInterface,
          'Close',
          const [],
          replySignature: DBusSignature(''),
        );
        expect(runs.single.cancelled, isTrue);
        expect((await reply).values[0], const DBusUint32(1));
        await expectLater(
          request.callMethod(requestInterface, 'Close', const []),
          throwsA(isA<DBusMethodResponseException>()),
        );
      },
    );

    test('a missing Moonfile is an error the user is told about', () async {
      final reply = call('OpenFile');
      await untilLaunched(1);
      runs.single.done.complete(
        const ChooserFailed('Moonfile is not installed', missing: true),
      );
      expect((await reply).values[0], const DBusUint32(2));
      expect(failures.single.missing, isTrue);
    });

    test('two applications get a chooser each', () async {
      final first = call(
        'OpenFile',
        handle: '/org/freedesktop/portal/desktop/request/1_1/a',
      );
      final second = call(
        'SaveFile',
        handle: '/org/freedesktop/portal/desktop/request/1_2/b',
      );
      await untilLaunched(2);
      runs[1].done.complete(const ChooserChose(['/b']));
      expect((resultsOf(await second)['uris'] as DBusArray).children, [
        const DBusString('file:///b'),
      ]);
      runs[0].done.complete(const ChooserChose(['/a']));
      expect((resultsOf(await first)['uris'] as DBusArray).children, [
        const DBusString('file:///a'),
      ]);
    });

    test('a call that is not the interface\'s is refused', () async {
      await expectLater(
        portal.callMethod(fileChooserInterface, 'OpenFile', [
          const DBusString('not a handle'),
        ]),
        throwsA(isA<DBusMethodResponseException>()),
      );
      expect(launched, isEmpty);
    });

    test('disposing takes every chooser down', () async {
      final reply = call('OpenFile');
      await untilLaunched(1);
      backend.dispose();
      expect((await reply).values[0], const DBusUint32(1));
    });
  });
}
