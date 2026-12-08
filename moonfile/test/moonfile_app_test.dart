// The standalone app: what its command line asks for, and the window it
// makes for each answer.

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/app/arguments.dart';
import 'package:moonfile/app/moonfile_app.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/trash.dart';
import 'package:moonswing_host/standalone.dart';

import 'browser_harness.dart';

void main() {
  MoonfileArguments parse(List<String> arguments) =>
      parseMoonfileArguments(arguments, workingDirectory: '/work');

  group('the command line', () {
    test('nothing is the home folder', () {
      final arguments = parse(const []) as BrowseArguments;
      expect(arguments.location, isNull);
    });

    test('a path, relative to where it was run, or a file:// address', () {
      expect((parse(['/srv/data']) as BrowseArguments).location, '/srv/data');
      expect((parse(['photos']) as BrowseArguments).location, '/work/photos');
      expect((parse(['../up']) as BrowseArguments).location, '/up');
      expect(
        (parse(['file:///srv/my%20files']) as BrowseArguments).location,
        '/srv/my files',
      );
      expect(
        (parse(['trash:///']) as BrowseArguments).location,
        kTrashLocation,
      );
      expect((parse(['--', '-odd']) as BrowseArguments).location, '/work/-odd');
    });

    test('--pick is a chooser for one file, labelled Open', () {
      final request = (parse(['--pick']) as PickArguments).request;
      expect(request.allowMultiple, isFalse);
      expect(request.directoriesOnly, isFalse);
      expect(request.save, isFalse);
      expect(request.acceptLabel, 'Open');
      expect(request.filters, isEmpty);
    });

    test('--pick takes its options either way they are spelt', () {
      final arguments =
          parse([
                '--pick',
                '--multiple',
                '--title=Pick pictures',
                '--accept',
                'Use',
                '--folder',
                '/srv/pics',
                '--filter',
                'Images:*.png,.jpg,image/*',
                '--filter=All files:*',
                '--json',
              ])
              as PickArguments;
      final request = arguments.request;
      expect(arguments.json, isTrue);
      expect(request.allowMultiple, isTrue);
      expect(request.title, 'Pick pictures');
      expect(request.acceptLabel, 'Use');
      expect(request.initialDirectory, '/srv/pics');
      expect(request.filters, hasLength(2));
      expect(request.filters.first.label, 'Images');
      expect(request.filters.first.matches('a.PNG'), isTrue);
      expect(request.filters.first.matches('a.txt'), isFalse);
      expect(request.filters.last.matches('a.txt'), isTrue);
    });

    test('--save is one path, started from a name', () {
      final request =
          (parse(['--pick', '--save', '--multiple', '--name', 'out.csv'])
                  as PickArguments)
              .request;
      expect(request.save, isTrue);
      expect(request.multiple, isFalse);
      expect(request.suggestedName, 'out.csv');
      expect(request.acceptLabel, 'Save');
    });

    test('--directory chooses folders', () {
      final request =
          (parse(['--pick', '--directory', '/srv']) as PickArguments).request;
      expect(request.directoriesOnly, isTrue);
      expect(request.initialDirectory, '/srv');
    });

    test('what it cannot read is a usage error, never a window', () {
      for (final wrong in [
        ['--nope'],
        ['--pick', '--filter'],
        ['--pick', '--save', '--directory'],
        ['--multiple'],
      ]) {
        final arguments = parse(wrong) as UsageArguments;
        expect(arguments.exitCode, 2, reason: '$wrong');
        expect(arguments.message, contains('Usage: moonfile'));
      }
      final help = parse(['--help']) as UsageArguments;
      expect(help.exitCode, 0);
      expect(help.message, kMoonfileUsage);
    });

    test('what a chooser prints', () {
      expect(
        formatPickResult(['/a/b c.txt', '/d'], json: false),
        '/a/b c.txt\n/d\n',
      );
      expect(jsonDecode(formatPickResult(['/a'], json: true, filterIndex: 1)), {
        'paths': ['/a'],
        'filter': 1,
      });
    });
  });

  group('the window', () {
    late BrowserFixture fixture;
    final settings = ValueNotifier(MoonswingSettings.defaults);

    setUp(() => fixture = BrowserFixture());
    tearDown(() => fixture.dispose());

    testWidgets('is the file manager', (tester) async {
      final controller = fixture.controller();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MoonfileApp(
          settings: settings,
          arguments: const BrowseArguments(),
          controller: controller,
          host: fixture.host,
        ),
      );
      await settle(tester);
      expect(find.text('Moonfile'), findsOneWidget);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      // A double click opens the file; it is not an answer to anything.
      await doubleClick(tester, find.text('notes.txt'));
      expect(fixture.host.opened, hasLength(1));
    });

    testWidgets('started with --pick, answers with the choice and its filter', (
      tester,
    ) async {
      final arguments =
          parse(['--pick', '--filter', 'Text:.txt', '--filter', 'All:*'])
              as PickArguments;
      final controller = fixture.controller(
        filter: arguments.request.filters.first,
        allowMultiple: false,
      );
      addTearDown(controller.dispose);
      List<String>? picked;
      int? filter;
      await tester.pumpWidget(
        MoonfileApp(
          settings: settings,
          arguments: arguments,
          controller: controller,
          host: fixture.host,
          onPicked: (paths, index) {
            picked = paths;
            filter = index;
          },
        ),
      );
      await settle(tester);
      expect(find.byType(FileBrowser), findsOneWidget);
      expect(find.text('Select a file'), findsOneWidget);
      expect(find.text('report.pdf'), findsNothing);
      await tester.tap(find.text('notes.txt'));
      await settle(tester);
      await tester.tap(find.text('Open'));
      await settle(tester);
      expect(picked, [fixture.p('home/notes.txt')]);
      expect(filter, 0);
      expect(fixture.host.opened, isEmpty);
    });
  });
}
