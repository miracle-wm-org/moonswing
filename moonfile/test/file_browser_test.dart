// The file manager: what a click, a key and a menu do to a real folder.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_status.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/files/trash.dart';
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

  Future<void> open(WidgetTester tester, {String? location, Size? size}) async {
    controller = fixture.controller(location: location);
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(controller: controller),
      size: size,
    );
  }

  List<String> shown() => [for (final entry in controller.visible) entry.name];

  /// The entry called [name] in the folder being shown — by its path, since
  /// a folder's name is in the sidebar and the path bar too.
  Finder tile(String name) =>
      find.byKey(ValueKey('${controller.location}/$name'));

  testWidgets('shows folders first and leaves hidden files out', (
    tester,
  ) async {
    await open(tester);
    expect(shown(), ['Documents', 'Pictures', 'notes.txt', 'report.pdf']);
    expect(find.text('notes.txt'), findsOneWidget);
    expect(find.text('.hidden'), findsNothing);
    expect(browserSummary(controller), '4 items');
    expect(find.text('Moonfile'), findsOneWidget);
  });

  testWidgets('Ctrl+H shows what is hidden', (tester) async {
    await open(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyH),
    );
    expect(find.text('.hidden'), findsOneWidget);
    expect(fixture.prefs.value.showHidden, isTrue);
  });

  testWidgets(
    'a double click opens a folder, and Back returns to it selected',
    (tester) async {
      await open(tester);
      await doubleClick(tester, tile('Documents'));
      expect(controller.location, fixture.p('home/Documents'));
      expect(find.text('plan.md'), findsOneWidget);
      // The path bar says where: Home, then the folder.
      expect(find.text('Documents'), findsWidgets);

      await tester.tap(iconButton('Back'));
      await settle(tester);
      expect(controller.location, fixture.home);
      expect(controller.selection.paths, [fixture.p('home/Documents')]);
    },
  );

  testWidgets('a double click opens a file with its application', (
    tester,
  ) async {
    await open(tester);
    await doubleClick(tester, find.text('notes.txt'));
    expect(fixture.host.opened, [
      Uri.file(fixture.p('home/notes.txt')).toString(),
    ]);
    expect(controller.location, fixture.home);
  });

  testWidgets('a tile is pressed anywhere in its box, corners included', (
    tester,
  ) async {
    await open(tester);
    final tile = find.byKey(ValueKey(fixture.p('home/notes.txt')));
    final box = tester.getRect(tile);
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await settle(tester);
    expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
    await tester.tapAt(
      tester
              .getRect(find.byKey(ValueKey(fixture.p('home/report.pdf'))))
              .bottomRight -
          const Offset(2, 2),
    );
    await settle(tester);
    expect(controller.selection.paths, [fixture.p('home/report.pdf')]);
  });

  testWidgets('Ctrl adds to the selection, Shift takes the range, and a click '
      'on the folder itself clears it', (tester) async {
    await open(tester);
    await tester.tap(tile('Documents'));
    await settle(tester);
    // Not the same entry twice: that would be a double click.
    await withControl(tester, () => tester.tap(find.text('notes.txt')));
    expect(controller.selection.length, 2);
    expect(browserSummary(controller), contains('2 selected'));

    await tester.tap(tile('Documents'));
    await settle(tester);
    await withShift(tester, () => tester.tap(find.text('report.pdf')));
    expect(controller.selection.length, 4);

    final pane = tester.getRect(find.byType(BrowserContent));
    await tester.tapAt(pane.bottomRight - const Offset(20, 20));
    await settle(tester);
    expect(controller.selection.isEmpty, isTrue);
  });

  testWidgets('the menu renames, and a taken name is said in the card', (
    tester,
  ) async {
    await open(tester);
    await rightClick(tester, find.text('notes.txt'));
    expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
    await tester.tap(find.text('Rename…'));
    await settle(tester);
    expect(find.text('Rename “notes.txt”'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).last, 'report.pdf');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(find.text('“report.pdf” is already here'), findsOneWidget);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isTrue);

    await tester.enterText(find.byType(EditableText).last, 'ideas.txt');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(find.text('Rename “notes.txt”'), findsNothing);
    expect(File(fixture.p('home/ideas.txt')).existsSync(), isTrue);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isFalse);
    expect(controller.selection.paths, [fixture.p('home/ideas.txt')]);
  });

  testWidgets('Ctrl+Shift+N makes a folder', (tester) async {
    await open(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
    expect(find.text('New folder'), findsWidgets);
    await tester.enterText(find.byType(EditableText).last, 'Projects');
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(Directory(fixture.p('home/Projects')).existsSync(), isTrue);
    expect(controller.selection.paths, [fixture.p('home/Projects')]);
  });

  testWidgets('Delete moves to the trash, where it can be restored from', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('notes.txt'));
    await settle(tester);
    await press(tester, LogicalKeyboardKey.delete);
    expect(fixture.operations.single.kind, FileOperationKind.trash);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isFalse);
    expect(find.text('notes.txt'), findsNothing);

    await tester.tap(find.text('Trash'));
    await settle(tester);
    expect(controller.inTrash, isTrue);
    expect(find.text('notes.txt'), findsOneWidget);
    expect(find.text('Empty trash'), findsOneWidget);

    await rightClick(tester, find.text('notes.txt'));
    await tester.tap(find.text('Restore'));
    await settle(tester);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isTrue);
    expect(find.text('The trash is empty.'), findsOneWidget);
  });

  testWidgets('Shift+Delete asks before deleting for good', (tester) async {
    await open(tester);
    await tester.tap(find.text('report.pdf'));
    await settle(tester);
    await withShift(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.delete),
    );
    expect(find.text('Delete “report.pdf” permanently?'), findsOneWidget);
    expect(fixture.operations, isEmpty);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(fixture.operations.single.kind, FileOperationKind.delete);
    expect(File(fixture.p('home/report.pdf')).existsSync(), isFalse);
  });

  testWidgets('copy and paste into another folder, asking about a taken name', (
    tester,
  ) async {
    File(fixture.p('home/Documents/notes.txt')).writeAsStringSync('older');
    await open(tester);
    await tester.tap(find.text('notes.txt'));
    await settle(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyC),
    );
    expect(fixture.system.held?.paths, [fixture.p('home/notes.txt')]);

    await doubleClick(tester, tile('Documents'));
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyV),
    );
    expect(find.text('“notes.txt” is already in “Documents”'), findsOneWidget);
    expect(fixture.operations, isEmpty);

    await tester.tap(find.text('Keep both'));
    await settle(tester);
    final operation = fixture.operations.single;
    expect(operation.kind, FileOperationKind.copy);
    expect(operation.conflict, ConflictPolicy.keepBoth);
    expect(
      File(fixture.p('home/Documents/notes (copy).txt')).readAsStringSync(),
      'hello',
    );
    expect(
      File(fixture.p('home/Documents/notes.txt')).readAsStringSync(),
      'older',
    );
    // What was pasted is what is selected.
    expect(controller.selection.paths, [
      fixture.p('home/Documents/notes (copy).txt'),
    ]);
  });

  testWidgets('cut and paste moves, and Escape on the question moves nothing', (
    tester,
  ) async {
    File(fixture.p('home/Documents/notes.txt')).writeAsStringSync('older');
    await open(tester);
    await tester.tap(find.text('notes.txt'));
    await settle(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyX),
    );
    expect(controller.clipboard.cutPaths, {fixture.p('home/notes.txt')});

    await doubleClick(tester, tile('Documents'));
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyV),
    );
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Keep both'), findsNothing);
    expect(fixture.operations, isEmpty);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isTrue);

    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyV),
    );
    await tester.tap(find.text('Replace'));
    await settle(tester);
    expect(fixture.operations.single.kind, FileOperationKind.move);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isFalse);
    expect(
      File(fixture.p('home/Documents/notes.txt')).readAsStringSync(),
      'hello',
    );
  });

  testWidgets('Duplicate copies beside the original', (tester) async {
    await open(tester);
    await rightClick(tester, find.text('notes.txt'));
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(File(fixture.p('home/notes (copy).txt')).existsSync(), isTrue);
  });

  testWidgets('Copy path puts the path on the clipboard', (tester) async {
    await open(tester);
    await rightClick(tester, find.text('report.pdf'));
    await tester.tap(find.text('Copy path'));
    await settle(tester);
    expect(fixture.host.copied, [fixture.p('home/report.pdf')]);
  });

  testWidgets('the mouse\'s back and forward buttons go through the folders', (
    tester,
  ) async {
    await open(tester, size: const Size(1000, 700));
    await doubleClick(tester, tile('Documents'));
    expect(controller.location, fixture.p('home/Documents'));

    await mouseButton(tester, kBackMouseButton);
    expect(controller.location, fixture.home);
    await mouseButton(tester, kForwardMouseButton);
    expect(controller.location, fixture.p('home/Documents'));

    // Under a dialog with a browser of its own, the one behind stays put.
    await rightClick(tester, find.text('plan.md'));
    await tester.tap(find.text('Move to…'));
    await settle(tester);
    expect(find.byType(FileBrowser), findsNWidgets(2));
    await mouseButton(tester, kBackMouseButton);
    expect(controller.location, fixture.p('home/Documents'));
  });

  testWidgets('Move to… asks for a folder with a browser of its own', (
    tester,
  ) async {
    await open(tester, size: const Size(1000, 700));
    await rightClick(tester, find.text('notes.txt'));
    await tester.tap(find.text('Move to…'));
    await settle(tester);
    expect(find.text('Move “notes.txt” to'), findsOneWidget);
    expect(find.byType(FileBrowser), findsNWidgets(2));

    // The inner browser shows folders alone.
    final inner = find.byType(FileBrowser).last;
    await tester.tap(
      find.descendant(of: inner, matching: find.text('Pictures')).last,
    );
    await settle(tester);
    await tester.tap(find.text('Move here'));
    await settle(tester);
    expect(find.byType(FileBrowser), findsOneWidget);
    expect(fixture.operations.single.kind, FileOperationKind.move);
    expect(File(fixture.p('home/Pictures/notes.txt')).existsSync(), isTrue);
    expect(File(fixture.p('home/notes.txt')).existsSync(), isFalse);
  });

  testWidgets('the search narrows the folder, and Escape ends it before '
      'anything else', (tester) async {
    await open(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyF),
    );
    await tester.enterText(find.byType(EditableText).first, 'rep');
    await settle(tester);
    expect(shown(), ['report.pdf']);
    expect(browserSummary(controller), '1 of 4 items match');

    await press(tester, LogicalKeyboardKey.escape);
    expect(controller.query, '');
    expect(shown(), hasLength(4));

    await tester.enterText(find.byType(EditableText).first, 'zzz');
    await settle(tester);
    expect(find.text('Nothing here matches “zzz”.'), findsOneWidget);
  });

  testWidgets('the keyboard walks the folder', (tester) async {
    await open(tester);
    fixture.prefs.update((p) => p.copyWith(viewMode: FileViewMode.list));
    await settle(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(controller.selection.paths, [fixture.p('home/Documents')]);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
    await press(tester, LogicalKeyboardKey.end);
    expect(controller.selection.paths, [fixture.p('home/report.pdf')]);
    await withShift(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.arrowUp),
    );
    expect(controller.selection.length, 2);

    await press(tester, LogicalKeyboardKey.home);
    await press(tester, LogicalKeyboardKey.enter);
    expect(controller.location, fixture.p('home/Documents'));
    await press(tester, LogicalKeyboardKey.backspace);
    expect(controller.location, fixture.home);
    // Back out of a folder leaves it selected.
    expect(controller.selection.paths, [fixture.p('home/Documents')]);

    // Typing a name jumps to it.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR, character: 'r');
    await settle(tester);
    expect(controller.selection.paths, [fixture.p('home/report.pdf')]);
  });

  testWidgets('the list sorts by the heading clicked', (tester) async {
    File(fixture.p('home/big.bin')).writeAsBytesSync(List.filled(4096, 0));
    await open(tester);
    await tester.tap(iconButton('Show as a list'));
    await settle(tester);
    expect(fixture.prefs.value.viewMode, FileViewMode.list);
    expect(find.text('Modified'), findsOneWidget);

    await tester.tap(find.text('Size'));
    await settle(tester);
    expect(controller.sort.key.name, 'size');
    // Sizes read best from the largest.
    final files = [
      for (final entry in controller.visible)
        if (!entry.isDirectory) entry.name,
    ];
    expect(files.first, 'big.bin');
    await tester.tap(find.text('Size'));
    await settle(tester);
    expect(controller.sort.ascending, isTrue);
  });

  testWidgets('the path bar takes a typed path', (tester) async {
    await open(tester);
    await withControl(
      tester,
      () => tester.sendKeyEvent(LogicalKeyboardKey.keyL),
    );
    final field = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(field).controller.text, '~');
    await tester.enterText(field, '~/Documents');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(controller.location, fixture.p('home/Documents'));
  });

  testWidgets('a pin goes into the sidebar, and comes out', (tester) async {
    Directory(fixture.p('home/Projects')).createSync();
    await open(tester, location: fixture.p('home/Projects'));
    expect(find.text('Projects'), findsOneWidget);
    await tester.tap(iconButton('Pin to the sidebar'));
    await settle(tester);
    expect(controller.isBookmarked, isTrue);
    // In the path bar, and now in the sidebar too.
    expect(find.text('Projects'), findsNWidgets(2));
    expect(
      File(fixture.places.bookmarksFile).readAsStringSync(),
      contains('Projects'),
    );
    await tester.tap(iconButton('Unpin from the sidebar'));
    await settle(tester);
    expect(controller.isBookmarked, isFalse);
  });

  testWidgets(
    'a folder that cannot be read says why, with a way to try again',
    (tester) async {
      await open(tester, location: fixture.p('home/gone'));
      expect(find.text('This folder could not be opened'), findsOneWidget);
      Directory(fixture.p('home/gone')).createSync();
      await tester.tap(find.text('Retry'));
      await settle(tester);
      expect(find.text('This folder could not be opened'), findsNothing);
      expect(find.text('This folder is empty.'), findsOneWidget);
    },
  );

  testWidgets('emptying the trash asks first', (tester) async {
    fixture.trash.trash(fixture.p('home/notes.txt'));
    fixture.trash.trash(fixture.p('home/report.pdf'));
    await open(tester, location: kTrashLocation);
    expect(shown(), unorderedEquals(['notes.txt', 'report.pdf']));
    await tester.tap(find.text('Empty trash'));
    await settle(tester);
    expect(find.text('Empty the trash?'), findsOneWidget);
    await tester.tap(find.text('Empty trash').last);
    await settle(tester);
    expect(find.text('The trash is empty.'), findsOneWidget);
    expect(fixture.trash.list(), isEmpty);
  });

  testWidgets('properties say what a file is', (tester) async {
    await open(tester);
    await rightClick(tester, find.text('notes.txt'));
    await tester.tap(find.text('Properties'));
    await settle(tester);
    expect(find.text('Kind'), findsOneWidget);
    expect(find.text('Text'), findsOneWidget);
    expect(find.text('5 bytes'), findsOneWidget);
    expect(find.text('Allow running as a program'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await settle(tester);
    expect(find.text('Kind'), findsNothing);
  });

  testWidgets('it fits a small window, with the sidebar folded', (
    tester,
  ) async {
    await open(tester, size: const Size(480, 340));
    expect(tester.takeException(), isNull);
    // Folded: the places are icons, named only on hover.
    expect(find.text('Trash'), findsNothing);
    expect(find.text('notes.txt'), findsOneWidget);
  });

  testWidgets('nothing animates while it sits there', (tester) async {
    await open(tester);
    await tester.tap(find.text('notes.txt'));
    await settle(tester);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('a long folder builds only what is in view', (tester) async {
    for (var i = 0; i < 600; i++) {
      File(fixture.p('home/Pictures/shot-$i.txt')).createSync();
    }
    await open(tester, location: fixture.p('home/Pictures'));
    expect(controller.visible, hasLength(600));
    expect(find.byType(EntryIcon).evaluate().length, lessThan(120));
    await press(tester, LogicalKeyboardKey.end);
    expect(find.text('shot-599.txt'), findsOneWidget);
    expect(
      MoonswingHost.of(tester.element(find.byType(FileBrowser))),
      isNotNull,
    );
  });
}
