// Files leaving for another program: the forms they are offered in, the
// clipboard that knows when it has been taken, and the pull on an entry that
// becomes a drag out of the window.

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_content.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_drag.dart';
import 'package:moonfile/files/file_offer.dart';
import 'package:moonfile/files/gtk_file_clipboard.dart';
import 'package:moonfile/files/trash.dart';

import 'browser_harness.dart';

/// A clipboard that can be told somebody else has copied something.
class OwnedMemoryClipboard extends MemoryClipboard
    implements OwnedFileClipboard {
  void Function()? _onLost;

  @override
  set onLost(void Function()? callback) => _onLost = callback;

  @override
  bool owns = false;

  @override
  Future<bool> write(FileClip clip) async {
    owns = !clip.isEmpty;
    return super.write(clip);
  }

  void takenByAnother() {
    owns = false;
    held = null;
    _onLost?.call();
  }
}

void main() {
  group('the forms files are offered in', () {
    const paths = ['/home/u/a b.txt', '/tmp/ünï#code?.md'];

    test('a uri-list is addresses, each ended as the RFC ends a line', () {
      expect(
        encodeUriList(paths),
        'file:///home/u/a%20b.txt\r\n'
        'file:///tmp/%C3%BCn%C3%AF%23code%3F.md\r\n',
      );
      // And it reads back as the files it names.
      expect(FileClip.decode(encodeUriList(paths))!.paths, paths);
      expect(FileClip.decode(encodeUriList(paths))!.cut, isFalse);
    });

    test('each form says the same files its own way', () {
      expect(
        encodeFileOffer(FileOfferKind.copiedFiles, paths, cut: true),
        'cut\nfile:///home/u/a%20b.txt\n'
        'file:///tmp/%C3%BCn%C3%AF%23code%3F.md',
      );
      expect(
        encodeFileOffer(FileOfferKind.copiedFiles, paths),
        startsWith('copy\n'),
      );
      expect(
        encodeFileOffer(FileOfferKind.uriList, paths),
        encodeUriList(paths),
      );
      expect(
        encodeFileOffer(FileOfferKind.text, paths),
        '/home/u/a b.txt\n/tmp/ünï#code?.md',
      );
      expect(encodeFileOffer(FileOfferKind.kdeCut, paths, cut: true), '1');
    });

    test(
      'the clipboard offers what a file manager and an editor each read',
      () {
        final copied = [
          for (final (type, _) in clipboardOfferTargets(cut: false)) type,
        ];
        // GTK's file managers' own first, then what everything else reads.
        expect(copied.take(2), [kCopiedFilesType, kUriListType]);
        expect(copied, contains('text/plain;charset=utf-8'));
        expect(copied, isNot(contains(kKdeCutType)));

        final cut = clipboardOfferTargets(cut: true);
        expect(cut, contains((kKdeCutType, FileOfferKind.kdeCut)));
        // Each type is answered in the form it names.
        for (final (type, kind) in cut) {
          expect(kind, switch (type) {
            kCopiedFilesType => FileOfferKind.copiedFiles,
            kUriListType => FileOfferKind.uriList,
            kKdeCutType => FileOfferKind.kdeCut,
            _ => FileOfferKind.text,
          }, reason: type);
        }
      },
    );

    test('a drag offers a uri-list and text, not a clipboard\'s form', () {
      final types = [for (final (type, _) in dragOfferTargets()) type];
      expect(types.first, kUriListType);
      expect(types, isNot(contains(kCopiedFilesType)));
      expect(types, contains('text/plain'));
    });
  });

  group('a clipboard that is served from here', () {
    test('forgets what it copied when somebody else copies something', () {
      final system = OwnedMemoryClipboard();
      final clipboard = FileClipboard(system: system);
      var notified = 0;
      clipboard.addListener(() => notified++);

      clipboard.cut(['/a', '/b']);
      expect(clipboard.cutPaths, {'/a', '/b'});
      expect(notified, 1);

      system.takenByAnother();
      // No longer waiting to move, and no longer what a paste puts down.
      expect(clipboard.clip, isNull);
      expect(clipboard.cutPaths, isEmpty);
      expect(notified, 2);

      system.takenByAnother();
      expect(notified, 2);
    });

    test('hands nothing on when there is nothing of its own to hand', () async {
      // Not owned: `wl-copy`'s own, already outside this process.
      final plain = FileClipboard(system: MemoryClipboard());
      plain.copy(['/a']);
      await plain.handOver();

      // Owned once, and since taken.
      final system = OwnedMemoryClipboard();
      final owned = FileClipboard(system: system);
      owned.copy(['/a']);
      system.takenByAnother();
      await owned.handOver();
    });

    test('without GTK the GTK clipboard is the one it was handed', () async {
      // `flutter test` has no GTK: nothing to ask, so nothing is asked.
      final fallback = MemoryClipboard();
      final clipboard = GtkFileClipboard(fallback: fallback);
      expect(clipboard.available, isFalse);
      expect(clipboard.owns, isFalse);
      expect(await clipboard.write(const FileClip(['/a'])), isTrue);
      expect(fallback.held!.paths, ['/a']);
      expect((await clipboard.read())!.paths, ['/a']);
    });

    test('without GTK there is no drag, and a pull starts nothing', () {
      final source = GtkFileDragSource();
      expect(source.available, isFalse);
      expect(source.start(['/a']), isFalse);
      expect(const NoFileDrag().start(['/a']), isFalse);
    });
  });

  group('a pull on an entry', () {
    late BrowserFixture fixture;
    late FileBrowserController controller;

    setUp(() => fixture = BrowserFixture());
    tearDown(() {
      controller.dispose();
      fixture.dispose();
    });

    Future<void> open(WidgetTester tester, {String? location}) async {
      controller = fixture.controller(location: location);
      await pumpBrowser(
        tester,
        fixture.host,
        FileBrowser(controller: controller),
      );
    }

    Finder tile(String name) => find.byKey(ValueKey(fixture.p('home/$name')));

    Future<TestGesture> pressOn(WidgetTester tester, Finder finder) async {
      final gesture = await tester.startGesture(
        tester.getCenter(finder),
        kind: PointerDeviceKind.mouse,
      );
      // Long enough that the press has landed as one.
      await tester.pump(const Duration(milliseconds: 150));
      return gesture;
    }

    testWidgets('past the slop is a drag of that entry out of the window', (
      tester,
    ) async {
      await open(tester);
      final gesture = await pressOn(tester, tile('notes.txt'));
      await gesture.moveBy(const Offset(kBrowserDragSlop + 4, 0));
      await tester.pump();
      expect(fixture.drag.started, [
        [fixture.p('home/notes.txt')],
      ]);
      expect(controller.selection.paths, [fixture.p('home/notes.txt')]);

      // One drag a press, however far it goes on.
      await gesture.moveBy(const Offset(200, 80));
      await tester.pump();
      expect(fixture.drag.started, hasLength(1));
      await gesture.cancel();
      await settle(tester);
    });

    testWidgets('pulled before the press has landed, it is still that entry', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(tile('report.pdf'));
      await settle(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(tile('notes.txt')),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(fixture.drag.started, [
        [fixture.p('home/notes.txt')],
      ]);
      await gesture.cancel();
      await settle(tester);
    });

    testWidgets('a click that wobbles is a click', (tester) async {
      await open(tester);
      final gesture = await pressOn(tester, tile('notes.txt'));
      await gesture.moveBy(const Offset(3, 2));
      await gesture.up();
      await settle(tester);
      expect(fixture.drag.started, isEmpty);
      expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
    });

    testWidgets('the other button drags nothing', (tester) async {
      await open(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(tile('notes.txt')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await gesture.moveBy(const Offset(40, 0));
      await gesture.up();
      await settle(tester);
      expect(fixture.drag.started, isEmpty);
    });

    testWidgets('several selected go together, in the order they are shown', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(tile('report.pdf'));
      await settle(tester);
      await withControl(tester, () => tester.tap(tile('notes.txt')));
      await withControl(tester, () => tester.tap(tile('Documents')));
      expect(controller.selection.length, 3);

      // Pressing one of them keeps them all: it may be about to drag them.
      final gesture = await pressOn(tester, tile('notes.txt'));
      expect(controller.selection.length, 3);
      await gesture.moveBy(const Offset(30, 10));
      await tester.pump();
      expect(fixture.drag.started, [
        [
          fixture.p('home/Documents'),
          fixture.p('home/notes.txt'),
          fixture.p('home/report.pdf'),
        ],
      ]);
      await gesture.cancel();
      await settle(tester);
      expect(controller.selection.length, 3);
    });

    testWidgets('a click on one of several selected picks it alone, on the '
        'way up', (tester) async {
      await open(tester);
      // The second of the two is the other one: a press on the entry last
      // pressed, this soon after, would be the second half of a double
      // click.
      await tester.tap(tile('notes.txt'));
      await settle(tester);
      await withControl(tester, () => tester.tap(tile('report.pdf')));
      expect(controller.selection.length, 2);

      final gesture = await pressOn(tester, tile('notes.txt'));
      expect(controller.selection.length, 2);
      await gesture.up();
      await settle(tester);
      expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
      expect(fixture.drag.started, isEmpty);
    });

    testWidgets('a double click on one of several selected still opens it', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(tile('Pictures'));
      await settle(tester);
      await withControl(tester, () => tester.tap(tile('Documents')));
      await tester.pump(const Duration(milliseconds: 500));
      await doubleClick(tester, tile('Documents'));
      expect(controller.location, fixture.p('home/Documents'));
    });

    testWidgets('nothing is dragged out of the trash', (tester) async {
      await open(tester);
      await tester.tap(tile('notes.txt'));
      await settle(tester);
      await press(tester, LogicalKeyboardKey.delete);
      unawaited(controller.open(kTrashLocation));
      await settle(tester);
      expect(controller.inTrash, isTrue);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('notes.txt')),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await gesture.up();
      await settle(tester);
      expect(fixture.drag.started, isEmpty);
    });

    testWidgets('where there is no way out, a pull is nothing', (tester) async {
      fixture.drag.available = false;
      await open(tester);
      final gesture = await pressOn(tester, tile('notes.txt'));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.up();
      await settle(tester);
      expect(fixture.drag.started, isEmpty);
      expect(controller.selection.paths, [fixture.p('home/notes.txt')]);
    });

    testWidgets('what a search found is dragged from wherever it is', (
      tester,
    ) async {
      await open(tester);
      unawaited(controller.searchEverywhere('plan'));
      await tester.pump(const Duration(milliseconds: 300));
      await settle(tester);
      final gesture = await pressOn(
        tester,
        // By its name: a pull on the rest of a row selects.
        find.text('plan.md'),
      );
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(fixture.drag.started, [
        [fixture.p('home/Documents/plan.md')],
      ]);
      await gesture.cancel();
      await settle(tester);
    });
  });
}
