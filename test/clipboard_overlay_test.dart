// The clipboard history overlay and the bar button that opens it: what is
// drawn, what the search finds, what choosing an entry does, what the controls
// act on, and that it is still at rest.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/clipboard/clipboard_config.dart';
import 'package:moonswing/clipboard/clipboard_overlay.dart';
import 'package:moonswing/clipboard/clipboard_overlay_controller.dart';
import 'package:moonswing/clipboard/clipboard_store.dart';
import 'package:moonswing/clipboard/wl_clipboard.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing/history_overlay.dart';
import 'package:moonswing/modules/clipboard.dart';
import 'package:moonswing/scopes.dart';

import 'clipboard_fakes.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: DefaultTextStyle(
    style: const TextStyle(fontSize: 14),
    child: ThemeScope(
      theme: const ThemeConfig(),
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1280, 800)),
        child: child,
      ),
    ),
  ),
);

void main() {
  late Directory dir;
  late FakeClipboard clipboard;
  late ClipboardHistoryStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('clipboard_overlay');
    clipboard = FakeClipboard();
    store = ClipboardHistoryStore.forTesting(
      backend: clipboard,
      directory: '${dir.path}/clipboard',
      clock: () => DateTime(2026, 10, 15, 9, 30),
    );
    // Not persisted: a debounced save is a timer the fake clock would hold
    // open past the test, and saving is the store test's business.
    store.configure(const ClipboardConfig(persist: false));
  });

  tearDown(() async {
    store.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// Starts the history and copies [texts] in order, outside the fake clock:
  /// the store reads and writes real files.
  Future<void> seed(WidgetTester tester, List<Object> offers) async {
    await tester.runAsync(() async {
      store.acquire();
      await settle(store);
      for (final offer in offers) {
        clipboard.offer(
          offer is String
              ? {'text/plain;charset=utf-8': offer}
              : offer as Map<String, Object>,
        );
        clipboard.emit();
        await settle(store);
      }
    });
    addTearDown(store.release);
  }

  final copied = <String?>[];
  var closed = 0;
  setUp(() {
    copied.clear();
    closed = 0;
  });

  Future<ValueNotifier<bool>> pumpOverlay(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final closing = ValueNotifier(false);
    addTearDown(closing.dispose);
    await tester.pumpWidget(
      _host(
        ClipboardOverlay(
          closingNotifier: closing,
          onClosed: () => closed++,
          onCopy: (entry) => copied.add(entry.text),
          store: store,
          now: () => DateTime(2026, 10, 15, 12),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return closing;
  }

  Finder row(String text) => find.descendant(
    of: find.byType(ListView),
    matching: find.text(text, findRichText: true),
  );

  /// One of the buttons on the row at [index] of the list as it stands.
  Finder button(String name, [int index = 0]) =>
      find.byKey(ValueKey((name, store.entries[index].id)));

  /// [text] as it is floated beside the card.
  Finder floated(String text) => find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.text(text),
  );

  Future<TestGesture> mouseAt(WidgetTester tester, Offset at) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  testWidgets('lists what was copied, newest first, and comes to rest', (
    tester,
  ) async {
    await seed(tester, [
      'first thing',
      {'text/uri-list': 'file:///home/me/holiday.mp4\r\n'},
      'second thing',
    ]);
    await pumpOverlay(tester);

    expect(find.text('3 items'), findsOneWidget);
    expect(
      tester.getTopLeft(row('second thing')).dy,
      lessThan(tester.getTopLeft(row('holiday.mp4   Video file')).dy),
    );
    expect(
      tester.getTopLeft(row('holiday.mp4   Video file')).dy,
      lessThan(tester.getTopLeft(row('first thing')).dy),
    );
    // Off the list is the caret's blink timer; no ticker runs.
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('the search narrows by contents and by kind', (tester) async {
    await seed(tester, [
      'Milk and eggs',
      {'text/uri-list': 'file:///home/me/holiday.mp4\r\n'},
      'eggs only',
    ]);
    await pumpOverlay(tester);

    await tester.enterText(find.byType(EditableText), 'EGGS milk');
    await tester.pump();
    expect(find.text('1 of 3'), findsOneWidget);
    expect(row('Milk and eggs'), findsOneWidget);
    expect(row('eggs only'), findsNothing);

    await tester.enterText(find.byType(EditableText), 'video');
    await tester.pump();
    expect(row('holiday.mp4   Video file'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'nothing like it');
    await tester.pump();
    expect(find.text('Nothing matches'), findsOneWidget);
    // Nothing selected, so nothing to act on, by button or by key.
    expect(button('delete'), findsNothing);
    await press(tester, LogicalKeyboardKey.enter);
    expect(copied, isEmpty);
    expect(closed, 0);
  });

  testWidgets('a click on an entry copies it and closes', (tester) async {
    await seed(tester, ['older', 'newer']);
    await pumpOverlay(tester);

    await tester.tap(row('older'));
    await tester.pump();
    expect(copied, ['older']);
    expect(closed, 1);
  });

  testWidgets('Enter takes the selected one, once', (tester) async {
    await seed(tester, ['a', 'b', 'c']);
    await pumpOverlay(tester);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.enter);
    expect(copied, ['b']);
    expect(closed, 1);
  });

  testWidgets('every row has buttons, which act on it alone', (tester) async {
    await seed(tester, ['a', 'b', 'c']);
    await pumpOverlay(tester);

    // The one in the middle, while the first is the selected one.
    await tester.tap(button('pin', 1));
    await tester.pump();
    expect(store.entries.map((e) => e.pinned), [false, true, false]);
    await tester.tap(button('delete', 1));
    await tester.pump();
    expect(store.entries.map((e) => e.text), ['c', 'a']);
    expect(copied, isEmpty);
    expect(closed, 0);

    await tester.tap(button('copy', 1));
    await tester.pump();
    expect(copied, ['a']);
    expect(closed, 1);
  });

  testWidgets('the keys act on the selected entry and stay open', (
    tester,
  ) async {
    await seed(tester, ['a', 'b', 'c']);
    await pumpOverlay(tester);

    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.delete);
    expect(store.entries.map((e) => e.text), ['c', 'a']);
    // The one that moved up into its place is selected.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await press(tester, LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(store.entries.last.pinned, isTrue);
    expect(closed, 0);
  });

  testWidgets('resting on an entry shows all of it beside the card', (
    tester,
  ) async {
    final long = [for (var i = 0; i < 2000; i++) 'line $i'].join('\n');
    await seed(tester, [long, 'short one']);
    await pumpOverlay(tester);
    // Nothing under the list, and nothing until it is asked for.
    expect(find.byType(CustomScrollView), findsNothing);

    final mouse = await mouseAt(tester, Offset.zero);
    final short = tester.getRect(row('short one'));
    await mouse.moveTo(short.centerLeft + const Offset(4, 0));
    await tester.pump(kHistoryHoverRest * 2);
    expect(floated('short one'), findsOneWidget);
    final list = tester.getRect(find.byType(ListView));
    final float = tester.getRect(find.byType(CustomScrollView));
    expect(float.left, greaterThan(list.right));
    expect(float.height, lessThan(40), reason: 'as short as its contents');

    // On to the long one, then into what it shows, which stays and scrolls.
    await mouse.moveTo(short.centerLeft + const Offset(4, kHistoryRowHeight));
    await tester.pump(kHistoryHoverRest * 2);
    expect(floated('short one'), findsNothing);
    await mouse.moveTo(tester.getCenter(find.byType(CustomScrollView)));
    await tester.pump(kHistoryHoverLeave * 2);
    expect(find.byType(CustomScrollView), findsOneWidget);
    await tester.tap(find.byType(CustomScrollView));
    expect(closed, 0);
    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    for (var i = 0; i < 20; i++) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
    }
    expect(find.textContaining('line 1999'), findsOneWidget);

    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(kHistoryHoverLeave * 2);
    expect(find.byType(CustomScrollView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the arrows show what they move to, and typing hides it', (
    tester,
  ) async {
    await seed(tester, ['a', 'b']);
    await pumpOverlay(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(floated('a'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'b');
    await tester.pump();
    expect(find.byType(CustomScrollView), findsNothing);
  });

  testWidgets('with no room beside the card it covers neither its row nor a '
      'click', (tester) async {
    await seed(tester, ['a', 'b', 'c']);
    await pumpOverlay(tester);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();

    final mouse = await mouseAt(tester, Offset.zero);
    await mouse.moveTo(tester.getCenter(row('c')));
    await tester.pump(kHistoryHoverRest * 2);
    expect(floated('c'), findsOneWidget);
    expect(
      tester.getRect(find.byType(CustomScrollView)).top,
      greaterThan(tester.getRect(row('c')).bottom),
    );
    await tester.tap(row('b'), warnIfMissed: false);
    expect(copied, ['b']);
  });

  testWidgets('Delete is the field\'s while it has something to delete', (
    tester,
  ) async {
    await seed(tester, ['one', 'two']);
    await pumpOverlay(tester);

    await tester.enterText(find.byType(EditableText), 'o');
    final field = tester.widget<EditableText>(find.byType(EditableText));
    field.controller.selection = const TextSelection.collapsed(offset: 0);
    await press(tester, LogicalKeyboardKey.delete);
    expect(store.entries, hasLength(2));

    field.controller.selection = TextSelection.collapsed(
      offset: field.controller.text.length,
    );
    await press(tester, LogicalKeyboardKey.delete);
    expect(store.entries, hasLength(1));
  });

  testWidgets('a pointer passing over rows selects none of them', (
    tester,
  ) async {
    await seed(tester, ['a', 'b', 'c', 'd']);
    await pumpOverlay(tester);

    final mouse = await mouseAt(tester, tester.getCenter(row('d')));
    // Up across the list and off it, never stopping.
    for (final text in ['c', 'b', 'a']) {
      await mouse.moveTo(tester.getCenter(row(text)));
      await tester.pump(kHistoryHoverRest ~/ 2);
    }
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(kHistoryHoverRest * 2);
    await press(tester, LogicalKeyboardKey.delete);
    expect(store.entries.map((e) => e.text), ['c', 'b', 'a']);

    // Resting on one does select it.
    await mouse.moveTo(tester.getCenter(row('b')));
    await tester.pump(kHistoryHoverRest * 2);
    await press(tester, LogicalKeyboardKey.delete);
    expect(store.entries.map((e) => e.text), ['c', 'a']);
  });

  testWidgets('the selection stays on its entry as others arrive', (
    tester,
  ) async {
    await seed(tester, ['a', 'b']);
    await pumpOverlay(tester);

    await tester.runAsync(() async {
      clipboard.offer({'text/plain;charset=utf-8': 'c'});
      clipboard.emit();
      await settle(store);
    });
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    expect(copied, ['b']);
  });

  testWidgets('the arrows keep the selection on screen', (tester) async {
    await seed(tester, [for (var i = 0; i < 30; i++) 'item $i']);
    await pumpOverlay(tester);

    expect(row('item 0'), findsNothing);
    for (var i = 0; i < 29; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    final list = tester.getRect(find.byType(ListView));
    expect(tester.getRect(row('item 0')).bottom, lessThan(list.bottom));
    await press(tester, LogicalKeyboardKey.enter);
    expect(copied, ['item 0']);
  });

  testWidgets(
    'Clear keeps the pinned, and goes when nothing is left to clear',
    (tester) async {
      await seed(tester, ['a', 'b']);
      store.togglePin(store.entries.last);
      await pumpOverlay(tester);

      expect(find.text('2 items, 1 pinned'), findsOneWidget);
      await tester.tap(find.text('Clear unpinned'));
      await tester.pump();
      expect(store.entries.map((e) => e.text), ['a']);
      expect(find.text('Clear unpinned'), findsNothing);
    },
  );

  testWidgets('Escape and the scrim play the exit, then close once', (
    tester,
  ) async {
    await seed(tester, const []);
    final closing = await pumpOverlay(tester);

    expect(find.text('Nothing copied yet'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    expect(closing.value, isTrue);
    expect(closed, 0, reason: 'not torn down under its own animation');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  testWidgets('a dead watcher says why and offers a retry', (tester) async {
    await seed(tester, ['kept']);
    await tester.runAsync(() async {
      clipboard.fail(
        const ClipboardWatchFailure(
          'The clipboard history needs wl-paste, from the wl-clipboard package.',
          missing: true,
        ),
      );
      await settle(store);
    });
    await pumpOverlay(tester);

    expect(find.text('Clipboard history stopped'), findsOneWidget);
    expect(find.textContaining('wl-clipboard'), findsOneWidget);
    // What was recorded before is still there.
    expect(row('kept'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    // The restart needs no I/O — the history is already loaded — so the fake
    // clock's own microtasks carry it.
    await tester.pump();
    await tester.pump();
    expect(find.text('Clipboard history stopped'), findsNothing);
    expect(clipboard.watching, isTrue);
  });

  testWidgets('it fits a short output and a large font', (tester) async {
    await seed(tester, ['a', 'b']);
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final closing = ValueNotifier(false);
    addTearDown(closing.dispose);
    await tester.pumpWidget(
      _host(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
          child: ClipboardOverlay(
            closingNotifier: closing,
            onClosed: () {},
            onCopy: (_) {},
            store: store,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('ClipboardButton', () {
    // Each starts the history first, in real time: a first lease taken under
    // the tester's fake clock would load the history there, where its file
    // reads only move when the clock is pumped.
    testWidgets('holds a lease while it is on a bar', (tester) async {
      await seed(tester, const []);
      final controller = ClipboardOverlayController.forTesting();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(ClipboardButton(controller: controller, store: store)),
      );
      expect(store.leaseCount, 2);
      await tester.pumpWidget(_host(const SizedBox()));
      expect(store.leaseCount, 1);
    });

    testWidgets('a press asks the root to toggle the overlay', (tester) async {
      await seed(tester, const []);
      final controller = ClipboardOverlayController.forTesting();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          Center(
            child: ClipboardButton(controller: controller, store: store),
          ),
        ),
      );
      await tester.tap(find.byType(ClipboardButton));
      expect(controller.signalCount, 1);

      // Drawn pressed while the root reports the overlay up.
      controller.setOpen(true);
      await tester.pump();
      expect(controller.isOpen.value, isTrue);
      await tester.pumpWidget(_host(const SizedBox()));
    });
  });
}
