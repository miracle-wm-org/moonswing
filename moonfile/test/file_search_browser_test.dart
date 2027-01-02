// Ctrl+Shift+F: the browser looking for a name in every folder, not just
// the one it is showing — over the fixture's own folder, which is the whole
// disk as far as these tests go.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/browser_status.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_search.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/picker/file_picker_request.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'browser_harness.dart';

void main() {
  late BrowserFixture fixture;
  late FileBrowserController controller;

  setUp(() => fixture = BrowserFixture());
  tearDown(() {
    controller.dispose();
    fixture.dispose();
  });

  Future<void> open(WidgetTester tester, {FilePickerRequest? request}) async {
    controller = fixture.controller();
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(controller: controller, request: request, onResult: (_) {}),
    );
  }

  List<String> shown() => [for (final entry in controller.visible) entry.name];

  Finder row(String relative) => find.byKey(ValueKey(fixture.p(relative)));

  /// One side of the switch in the search field.
  Finder scope(String label) => find.descendant(
    of: find.byType(MoonswingSearchScopes<bool>),
    matching: find.text(label),
  );

  /// [label] anywhere but in that switch.
  Finder columnHeader(String label) => find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.data == label &&
        !scope(label).evaluate().any((found) => found.widget == widget),
  );

  bool everywhereLit(WidgetTester tester) => tester
      .widget<MoonswingSearchScopes<bool>>(
        find.byType(MoonswingSearchScopes<bool>),
      )
      .selected;

  EditableText field(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText).first);

  Future<void> searchEverywhere(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
  }

  /// Types into the search field and waits out the pause the walk waits for.
  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(EditableText).first, text);
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
  }

  testWidgets('Ctrl+Shift+F finds a name in a folder that is not this one', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Search this folder'), findsOneWidget);

    await searchEverywhere(tester);
    expect(controller.inSearch, isTrue);
    expect(find.text('Search everywhere'), findsWidgets);
    expect(
      find.text('Type a name to look for it in every folder.'),
      findsOneWidget,
    );
    expect(fixture.searches, isEmpty);

    await type(tester, 'plan');
    expect(shown(), ['plan.md']);
    expect(fixture.searches.single.query, 'plan');
    expect(fixture.searches.single.roots, [fixture.home]);
    expect(fixture.searches.single.showHidden, isFalse);
    // A list, whichever view the folders are in, saying where it was found.
    expect(controller.viewMode, FileViewMode.grid);
    expect(columnHeader('Folder'), findsOneWidget);
    expect(find.text('~/Documents'), findsOneWidget);
    expect(find.text('Search for “plan”'), findsOneWidget);
    expect(browserSummary(controller), '1 found');
  });

  testWidgets('the walk waits for the typing to pause', (tester) async {
    await open(tester);
    await searchEverywhere(tester);
    final field = find.byType(EditableText).first;
    await tester.enterText(field, 'p');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'pl');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'pla');
    expect(fixture.searches, isEmpty);
    expect(browserSummary(controller), 'Searching…');
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect([for (final search in fixture.searches) search.query], ['pla']);
    expect(shown(), ['plan.md']);
  });

  testWidgets('a search of the folder that finds nothing offers the disk', (
    tester,
  ) async {
    await open(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyF),
    );
    await tester.enterText(find.byType(EditableText).first, 'plan');
    await settle(tester);
    expect(find.text('Nothing here matches “plan”.'), findsOneWidget);

    await tester.tap(find.text('Search everywhere'));
    await tester.pump(const Duration(milliseconds: 300));
    await settle(tester);
    expect(controller.inSearch, isTrue);
    expect(controller.query, 'plan');
    expect(shown(), ['plan.md']);
    // The field still says what is being looked for.
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      'plan',
    );
  });

  testWidgets('Ctrl+F brings a search of the disk back to its folder', (
    tester,
  ) async {
    await open(tester);
    await searchEverywhere(tester);
    expect(everywhereLit(tester), isTrue);
    await type(tester, 'notes');
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyF),
    );
    expect(controller.inSearch, isFalse);
    expect(everywhereLit(tester), isFalse);
    expect(controller.location, fixture.home);
    // For the same words, which the field still holds.
    expect(controller.query, 'notes');
    expect(shown(), ['notes.txt']);
    expect(field(tester).controller.text, 'notes');
    expect(field(tester).focusNode.hasFocus, isTrue);
  });

  testWidgets('the switch in the field is the two shortcuts', (tester) async {
    await open(tester);
    await type(tester, 'plan');
    expect(shown(), isEmpty);

    // A corner, since a label's middle is hit whatever is around it.
    await tester.tapAt(
      tester.getTopLeft(
            find.ancestor(
              of: scope('Everywhere'),
              matching: find.byType(MoonswingHoverRegion),
            ),
          ) +
          const Offset(2, 2),
    );
    await settle(tester);
    expect(controller.inSearch, isTrue);
    expect(everywhereLit(tester), isTrue);
    expect(shown(), ['plan.md']);
    expect(field(tester).focusNode.hasFocus, isTrue);

    await tester.tap(scope('Folder'));
    await settle(tester);
    expect(controller.inSearch, isFalse);
    expect(everywhereLit(tester), isFalse);
    expect(controller.query, 'plan');
    expect(shown(), isEmpty);
    expect(field(tester).focusNode.hasFocus, isTrue);
  });

  testWidgets('a search with no folder behind it comes back to home', (
    tester,
  ) async {
    controller = fixture.controller(location: searchLocation('report'));
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(controller: controller),
    );
    await tester.tap(scope('Folder'));
    await settle(tester);
    expect(controller.location, fixture.home);
    expect(shown(), ['report.pdf']);
  });

  testWidgets('nothing found says so, and says what was not looked at', (
    tester,
  ) async {
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'hidden');
    expect(shown(), isEmpty);
    expect(
      find.text(
        'Nothing called “hidden” was found. Hidden files were not '
        'searched; Ctrl+H shows them.',
      ),
      findsOneWidget,
    );

    // Showing hidden files is another walk, which reads them.
    fixture.prefs.update((prefs) => prefs.copyWith(showHidden: true));
    await settle(tester);
    expect(shown(), ['.hidden']);
    expect(fixture.searches, hasLength(2));
    expect(fixture.searches.last.showHidden, isTrue);
  });

  testWidgets('Back from a folder that was found is what was found, unwalked', (
    tester,
  ) async {
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'doc');
    expect(shown(), ['Documents']);

    await doubleClick(tester, row('home/Documents'));
    expect(controller.location, fixture.p('home/Documents'));
    expect(controller.inSearch, isFalse);
    expect(find.text('Search this folder'), findsOneWidget);

    unawaited(controller.back());
    await settle(tester);
    expect(controller.inSearch, isTrue);
    expect(controller.query, 'doc');
    expect(shown(), ['Documents']);
    expect(controller.selection.paths, [fixture.p('home/Documents')]);
    expect(fixture.searches, hasLength(1));

    // Asked for again, it is walked again.
    unawaited(controller.refresh());
    await settle(tester);
    expect(fixture.searches, hasLength(2));
  });

  testWidgets('Escape leaves the search for the folder it began in', (
    tester,
  ) async {
    await open(tester);
    await doubleClick(
      tester,
      find.byKey(ValueKey(fixture.p('home/Documents'))),
    );
    await searchEverywhere(tester);
    await type(tester, 'notes');
    expect(shown(), ['notes.txt']);

    await press(tester, LogicalKeyboardKey.escape);
    expect(controller.inSearch, isFalse);
    expect(controller.location, fixture.p('home/Documents'));
    expect(shown(), ['plan.md']);
  });

  testWidgets('what was found is renamed and trashed where it is', (
    tester,
  ) async {
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'plan');
    await tester.tap(row('home/Documents/plan.md'));
    await settle(tester);

    await press(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(EditableText).last, 'plan-b.md');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(File(fixture.p('home/Documents/plan-b.md')).existsSync(), isTrue);
    expect(shown(), ['plan-b.md']);
    expect(controller.selection.paths, [fixture.p('home/Documents/plan-b.md')]);

    await press(tester, LogicalKeyboardKey.delete);
    expect(File(fixture.p('home/Documents/plan-b.md')).existsSync(), isFalse);
    expect(shown(), isEmpty);
    // Neither was another walk of the disk.
    expect(fixture.searches, hasLength(1));
  });

  testWidgets('a rename out of what was searched for leaves the results', (
    tester,
  ) async {
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'plan');
    await tester.tap(row('home/Documents/plan.md'));
    await settle(tester);
    await press(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(EditableText).last, 'ideas.md');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(File(fixture.p('home/Documents/ideas.md')).existsSync(), isTrue);
    expect(shown(), isEmpty);
  });

  testWidgets('a found file\'s menu goes to its folder, and makes no copy '
      'beside nothing', (tester) async {
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'plan');
    await rightClick(tester, row('home/Documents/plan.md'));
    expect(find.text('Duplicate'), findsNothing);
    expect(find.text('Move to trash'), findsOneWidget);

    await tester.tap(find.text('Open containing folder'));
    await settle(tester);
    expect(controller.location, fixture.p('home/Documents'));
    expect(controller.selection.paths, [fixture.p('home/Documents/plan.md')]);
  });

  testWidgets('there is no folder here to paste or make one in', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('notes.txt'));
    await settle(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyC),
    );
    await searchEverywhere(tester);
    await type(tester, 'plan');
    await tester.tap(row('home/Documents/plan.md'));
    await settle(tester);

    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyV),
    );
    expect(find.text('Open a folder to paste into it.'), findsOneWidget);
    expect(fixture.operations, isEmpty);
    expect(iconButton('New folder'), findsNothing);
    expect(iconButton('Show as tiles'), findsNothing);
    expect(controller.canGoUp, isFalse);
    expect(controller.canBookmark, isFalse);
  });

  testWidgets('the best match is first until a column is asked for', (
    tester,
  ) async {
    File(fixture.p('home/Documents/notes.txt.bak')).writeAsStringSync('');
    Directory(fixture.p('home/Pictures/notes.txt folder')).createSync();
    await open(tester);
    await searchEverywhere(tester);
    await type(tester, 'notes.txt');
    expect(controller.sortedByRelevance, isTrue);
    // The name itself — nearest first, and with or without an extension —
    // then what only starts with it: the folder last, not first.
    expect(shown(), ['notes.txt', 'notes.txt.bak', 'notes.txt folder']);

    await tester.tap(find.text('Name'));
    await settle(tester);
    expect(controller.sortedByRelevance, isFalse);
    expect(shown(), ['notes.txt folder', 'notes.txt', 'notes.txt.bak']);
    // The search's own order, not every folder's from now on.
    expect(fixture.prefs.value.sort.key.name, 'name');
    controller.sortByRelevance();
    await settle(tester);
    expect(shown().first, 'notes.txt');
  });

  testWidgets('a chooser searches too, and answers with what it found', (
    tester,
  ) async {
    List<String>? answer;
    controller = fixture.controller();
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(
        controller: controller,
        request: const FilePickerRequest(),
        onResult: (paths) => answer = paths,
      ),
    );
    await searchEverywhere(tester);
    await type(tester, 'plan');
    await doubleClick(tester, row('home/Documents/plan.md'));
    expect(answer, [fixture.p('home/Documents/plan.md')]);
  });

  testWidgets('a search location is one the controller can be opened at', (
    tester,
  ) async {
    controller = fixture.controller(location: searchLocation('report'));
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(controller: controller),
    );
    expect(controller.inSearch, isTrue);
    expect(shown(), ['report.pdf']);
    expect(controller.title, 'Search');
  });
}
