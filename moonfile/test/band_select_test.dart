// The band: a pull over the folder's background that selects what it covers,
// and what is then done to all of it at once.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/prefs.dart';

import 'browser_harness.dart';

void main() {
  group('browserEntriesIn', () {
    // Three columns of 100 with gaps of 4, inside padding of 12.
    List<int> grid(Rect band, {int count = 8}) => browserEntriesIn(
      band,
      count: count,
      list: false,
      columns: 3,
      width: 332,
      scale: 1,
    );
    final tall = browserTileExtent(1);

    test('a grid answers the tiles touched, row by row', () {
      expect(grid(const Rect.fromLTRB(20, 20, 30, 30)), [0]);
      expect(grid(const Rect.fromLTRB(20, 20, 130, 30)), [0, 1]);
      expect(grid(Rect.fromLTRB(130, 20, 300, tall + 30)), [1, 2, 4, 5]);
    });

    test('the gaps and the padding are no tile', () {
      expect(grid(const Rect.fromLTRB(113, 20, 115, 30)), isEmpty);
      expect(grid(const Rect.fromLTRB(0, 0, 11, 500)), isEmpty);
      expect(grid(Rect.fromLTRB(20, tall + 13, 30, tall + 15)), isEmpty);
    });

    test('nothing past the last entry, however far the band goes', () {
      expect(grid(const Rect.fromLTRB(-50, -50, 900, 9000)), [
        for (var i = 0; i < 8; i++) i,
      ]);
      expect(grid(const Rect.fromLTRB(0, 0, 900, 900), count: 0), isEmpty);
    });

    test('a list is rows, wherever across them the band is', () {
      final row = browserRowExtent(1);
      expect(
        browserEntriesIn(
          Rect.fromLTRB(700, row * 1.5, 710, row * 3.5),
          count: 10,
          list: true,
          columns: 1,
          width: 800,
          scale: 1,
        ),
        [1, 2, 3],
      );
    });
  });

  group('a band', () {
    late BrowserFixture fixture;
    late FileBrowserController controller;

    setUp(() => fixture = BrowserFixture());
    tearDown(() {
      controller.dispose();
      fixture.dispose();
    });

    Future<void> open(
      WidgetTester tester, {
      bool list = false,
      bool allowMultiple = true,
      int more = 0,
    }) async {
      for (var i = 0; i < more; i++) {
        File(
          fixture.p('home/x${'$i'.padLeft(3, '0')}.txt'),
        ).writeAsStringSync('');
      }
      if (list) {
        fixture.prefs.update((p) => p.copyWith(viewMode: FileViewMode.list));
      }
      controller = fixture.controller(allowMultiple: allowMultiple);
      await pumpBrowser(
        tester,
        fixture.host,
        FileBrowser(controller: controller),
      );
    }

    Finder entry(String name) => find.byKey(ValueKey(fixture.p('home/$name')));

    List<String> names() => [
      for (final selected in controller.selectedEntries) selected.name,
    ];

    Future<TestGesture> pressAt(
      WidgetTester tester,
      Offset at, {
      PointerDeviceKind kind = PointerDeviceKind.mouse,
    }) async {
      final gesture = await tester.startGesture(at, kind: kind);
      await tester.pump(const Duration(milliseconds: 150));
      return gesture;
    }

    /// Empty space under the last tile.
    Offset below(WidgetTester tester) {
      final pane = tester.getRect(find.byType(GridView));
      return Offset(pane.left + 4, pane.bottom - 20);
    }

    testWidgets('selects what it covers as it is pulled, and keeps it', (
      tester,
    ) async {
      await open(tester);
      final gesture = await pressAt(tester, below(tester));
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await tester.pump();
      expect(names(), ['Documents', 'Pictures']);
      await gesture.moveTo(tester.getCenter(entry('Documents')));
      await tester.pump();
      expect(names(), ['Documents']);
      await gesture.moveTo(tester.getCenter(entry('notes.txt')));
      await gesture.up();
      await settle(tester);
      expect(names(), ['Documents', 'Pictures', 'notes.txt']);
      expect(fixture.drag.started, isEmpty);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a short one is not a click on the background', (tester) async {
      await open(tester);
      final tile = tester.getRect(entry('Documents'));
      // From the corner of the tile, where there is neither picture nor name.
      final gesture = await pressAt(tester, tile.topLeft + const Offset(3, 3));
      await gesture.moveBy(const Offset(7, 7));
      await gesture.up();
      await settle(tester);
      expect(names(), ['Documents']);
    });

    testWidgets('a click on the background still selects nothing', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(entry('notes.txt'));
      await settle(tester);
      final gesture = await pressAt(tester, below(tester));
      await gesture.up();
      await settle(tester);
      expect(names(), isEmpty);
    });

    testWidgets('with Ctrl turns over what it covers, with Shift adds it', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(entry('Documents'));
      await settle(tester);
      Future<void> sweep() async {
        final gesture = await pressAt(tester, below(tester));
        await gesture.moveTo(tester.getCenter(entry('Pictures')));
        await gesture.up();
      }

      await withControl(tester, sweep);
      expect(names(), ['Pictures']);
      await withShift(tester, sweep);
      expect(names(), ['Documents', 'Pictures']);
    });

    testWidgets('Escape puts back what was selected', (tester) async {
      await open(tester);
      await tester.tap(entry('report.pdf'));
      await settle(tester);
      final gesture = await pressAt(tester, below(tester));
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await tester.pump();
      expect(names(), ['Documents', 'Pictures']);
      await press(tester, LogicalKeyboardKey.escape);
      expect(names(), ['report.pdf']);
      await gesture.up();
      await settle(tester);
      expect(names(), ['report.pdf']);
    });

    testWidgets('in a list starts beside a name, and a name is dragged', (
      tester,
    ) async {
      await open(tester, list: true);
      final row = tester.getRect(entry('Documents'));
      var gesture = await pressAt(tester, row.center);
      await gesture.moveTo(tester.getRect(entry('notes.txt')).center);
      await gesture.up();
      await settle(tester);
      expect(names(), ['Documents', 'Pictures', 'notes.txt']);
      expect(fixture.drag.started, isEmpty);

      // Now they are selected, a pull anywhere on one takes them all.
      gesture = await pressAt(tester, row.center);
      await gesture.moveBy(const Offset(30, 0));
      expect(fixture.drag.started.single, hasLength(3));
      await gesture.cancel();
      await settle(tester);

      gesture = await pressAt(
        tester,
        tester.getCenter(find.text('report.pdf')),
      );
      await gesture.moveBy(const Offset(30, 0));
      expect(fixture.drag.started.last, [fixture.p('home/report.pdf')]);
      await gesture.cancel();
      await settle(tester);
    });

    testWidgets('held past the edge scrolls, and selects what it reaches', (
      tester,
    ) async {
      await open(tester, list: true, more: 200);
      final pane = tester.getRect(find.byType(ListView).last);
      final gesture = await pressAt(
        tester,
        tester.getRect(entry('Documents')).center,
      );
      await gesture.moveTo(Offset(pane.center.dx, pane.bottom + 25));
      await tester.pump();
      final before = controller.selection.length;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controller.selection.length, greaterThan(before + 5));
      // What scrolled out of the top is still under the band.
      expect(names().first, 'Documents');

      // Back inside, it is still.
      await gesture.moveTo(pane.center);
      await settle(tester);
      expect(tester.binding.transientCallbackCount, 0);
      await gesture.up();
      await settle(tester);
    });

    testWidgets('going somewhere else ends it', (tester) async {
      await open(tester);
      final gesture = await pressAt(tester, below(tester));
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await tester.pump();
      controller.open(fixture.p('home/Documents'));
      await settle(tester);
      await gesture.moveBy(const Offset(-20, -20));
      await gesture.up();
      await settle(tester);
      expect(names(), isEmpty);
    });

    testWidgets('a chooser of one file draws none', (tester) async {
      await open(tester, allowMultiple: false);
      final gesture = await pressAt(tester, below(tester));
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await gesture.up();
      await settle(tester);
      expect(names(), isEmpty);
    });

    testWidgets('a finger draws none', (tester) async {
      await open(tester);
      final gesture = await pressAt(
        tester,
        below(tester),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await gesture.up();
      await settle(tester);
      expect(names(), isEmpty);
    });

    testWidgets('what it selected is trashed together', (tester) async {
      await open(tester);
      final gesture = await pressAt(tester, below(tester));
      await gesture.moveTo(tester.getCenter(entry('Pictures')));
      await gesture.up();
      await settle(tester);
      await press(tester, LogicalKeyboardKey.delete);
      expect(fixture.operations.single.kind, FileOperationKind.trash);
      expect(fixture.operations.single.sources, [
        fixture.p('home/Documents'),
        fixture.p('home/Pictures'),
      ]);
      expect(Directory(fixture.p('home/Pictures')).existsSync(), isFalse);
    });
  });
}
