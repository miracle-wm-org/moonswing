import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing/history_overlay.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing/modules/notifications.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/scopes.dart';

/// The overlay as the root hosts it, minus the layer-shell window it really
/// lives in: a [ThemeScope], and whatever size the test view is.
Widget _panel({
  required ValueNotifier<bool> closing,
  required VoidCallback onClosed,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: ThemeScope(
      theme: const ThemeConfig(),
      child: NotificationOverlay(
        closingNotifier: closing,
        onClosed: onClosed,
        now: () => DateTime(2026, 1, 1, 12),
      ),
    ),
  );
}

void main() {
  final store = NotificationStore.instance;

  tearDown(() {
    store.resetDaemonState();
    store.dismissAll();
  });

  _activationTests(store);

  group('NotificationOverlay dismissal', () {
    testWidgets('Escape asks for the exit rather than closing outright', (
      tester,
    ) async {
      final closing = ValueNotifier(false);
      addTearDown(closing.dispose);
      var closed = 0;

      await tester.pumpWidget(
        _panel(closing: closing, onClosed: () => closed++),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closing.value, isTrue);
      expect(closed, 0);

      await tester.pumpAndSettle();
      expect(closed, 1);
    });
  });

  group('NotificationOverlay content', () {
    testWidgets('says how much is waiting, not just what it is called',
        (tester) async {
      final closing = ValueNotifier(false);
      addTearDown(closing.dispose);

      await tester.pumpWidget(_panel(closing: closing, onClosed: () {}));
      await tester.pumpAndSettle();
      // No count line over an empty list: the empty state already says it.
      expect(find.text('Nothing waiting'), findsNothing);

      store.addOrReplace(NotificationItem(
        id: store.allocateId(),
        appName: 'App',
        summary: 'Hello',
        body: '',
        actions: const [],
        expireTimeout: 0,
        arrivedAt: DateTime(2026, 1, 1),
      ));
      await tester.pumpAndSettle();

      // Singular, because "1 notifications" is the thing that makes a panel
      // read as generated rather than written.
      expect(find.text('1 notification'), findsOneWidget);
    });

    // An empty panel is the one the user sees most often, so it says what the
    // surface is for rather than reporting that it has nothing.
    testWidgets('the empty state explains itself', (tester) async {
      final closing = ValueNotifier(false);
      addTearDown(closing.dispose);

      await tester.pumpWidget(_panel(closing: closing, onClosed: () {}));
      await tester.pumpAndSettle();

      expect(find.text('You are all caught up'), findsOneWidget);
      expect(
        find.textContaining('appear here', findRichText: true),
        findsOneWidget,
      );
      // Nothing on the panel empties the list in one press.
      expect(find.text('Clear all'), findsNothing);
    });
  });

  // Every chip in the panel is lettered in the accent, so none of them may be
  // *filled* with it: `surface_hover` is the accent itself in the shipped
  // palette, and a label drawn in the colour it sits on is not a label.
  group('NotificationOverlay highlights', () {
    Future<void> pumpPanel(WidgetTester tester) async {
      final closing = ValueNotifier(false);
      addTearDown(closing.dispose);
      await tester.pumpWidget(_panel(closing: closing, onClosed: () {}));
      await tester.pumpAndSettle();
    }

    void expectTint(WidgetTester tester, String label) {
      final container = tester.widget<Container>(find
          .ancestor(of: find.text(label), matching: find.byType(Container))
          .first);
      final fill = (container.decoration! as BoxDecoration).color;
      final ink = tester.widget<Text>(find.text(label)).style!.color!;
      if (fill == null) return;
      // A tint the card reads through, never the letters' own colour.
      expect(fill, isNot(ink));
      expect(fill.a, lessThan(0.5));
    }

    testWidgets('an action chip is a tint of the accent it is lettered in',
        (tester) async {
      store.addOrReplace(NotificationItem(
        id: store.allocateId(),
        appName: 'Mail',
        summary: 'Hello',
        body: '',
        actions: const ['reply', 'Reply'],
        expireTimeout: 0,
        arrivedAt: DateTime(2026, 1, 1),
      ));
      await pumpPanel(tester);

      // At rest, which is where the old fill made it unreadable: the resting
      // chip wore `surface_hover` and only the *hovered* one was tinted.
      expectTint(tester, 'Reply');

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.text('Reply')));
      await tester.pumpAndSettle();

      expectTint(tester, 'Reply');
    });
  });
}

/// Choosing a notification is choosing the thing it is about.
void _activationTests(NotificationStore store) {
  group('NotificationOverlay activation', () {
    int seed({
      List<String> actions = const [],
      String desktopEntry = '',
      String app = 'Chat',
      String summary = 'Somebody said hi',
      String body = '',
    }) {
      return store.addOrReplace(NotificationItem(
        id: store.allocateId(),
        appName: app,
        summary: summary,
        body: body,
        actions: actions,
        expireTimeout: 0,
        arrivedAt: DateTime(2026, 1, 1),
        desktopEntry: desktopEntry,
      ));
    }

    final invoked = <(int, String)>[];
    final launched = <String>[];
    var closed = 0;
    setUp(() {
      invoked.clear();
      launched.clear();
      closed = 0;
      store.setActionInvokedCallback((id, key) => invoked.add((id, key)));
      store.appLauncher = (entry) {
        launched.add(entry);
        return true;
      };
    });

    Future<void> pumpPanel(WidgetTester tester) async {
      final closing = ValueNotifier(false);
      addTearDown(closing.dispose);
      await tester.pumpWidget(
        _panel(closing: closing, onClosed: () => closed++),
      );
      await tester.pumpAndSettle();
    }

    Finder row(String text) => find.descendant(
      of: find.byType(ListView),
      matching: find.textContaining(text, findRichText: true),
    );

    testWidgets('a click takes its default action and closes', (tester) async {
      final id = seed(actions: ['default', 'Open', 'reply', 'Reply']);
      await pumpPanel(tester);

      await tester.tap(row('Somebody said hi'));
      await tester.pump();

      expect(invoked, [(id, 'default')]);
      expect(launched, isEmpty);
      expect(store.items, isEmpty);
      expect(closed, 1);
    });

    testWidgets('an action button does only its own action, and closes', (
      tester,
    ) async {
      final id = seed(actions: ['default', 'Open', 'reply', 'Reply']);
      await pumpPanel(tester);

      expect(row('Reply'), findsNothing);
      await tester.tap(find.text('Reply'));
      await tester.pump();

      expect(invoked, [(id, 'reply')]);
      expect(closed, 1);
    });

    testWidgets('with no default action it opens the sending application', (
      tester,
    ) async {
      seed(desktopEntry: 'discord');
      await pumpPanel(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(invoked, isEmpty);
      expect(launched, ['discord']);
      expect(store.items, isEmpty);
      expect(closed, 1);
    });

    testWidgets('with nothing to open it is marked read, and it closes', (
      tester,
    ) async {
      seed();
      await pumpPanel(tester);

      await tester.tap(row('Somebody said hi'));
      await tester.pump();

      expect(invoked, isEmpty);
      expect(store.items.single.read, isTrue);
      expect(closed, 1);
    });

    testWidgets('the search looks in the sender, the summary and the body', (
      tester,
    ) async {
      final mail = seed(
        app: 'Mail',
        summary: 'Invoice',
        body: 'Due on Friday',
        actions: ['default', 'Open'],
      );
      seed(app: 'Chat', summary: 'Lunch', body: 'Noon?');
      await pumpPanel(tester);

      for (final query in ['mail', 'INVOICE', 'friday due']) {
        await tester.enterText(find.byType(EditableText), query);
        await tester.pump();
        expect(row('Invoice'), findsOneWidget, reason: query);
        expect(row('Lunch'), findsNothing, reason: query);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(invoked, [(mail, 'default')]);
    });

    testWidgets('the selected one is shown in full, off the list', (
      tester,
    ) async {
      seed(body: 'The first line\nand the second');
      await pumpPanel(tester);
      expect(find.text('The first line\nand the second'), findsOneWidget);
    });

    testWidgets('search and list are left of the entry, settings below both', (
      tester,
    ) async {
      seed(body: 'The first line\nand the second');
      await pumpPanel(tester);

      final list = tester.getRect(find.byType(ListView));
      final field = tester.getRect(find.byType(EditableText));
      final body = tester.getRect(find.text('The first line\nand the second'));
      expect(field.bottom, lessThan(list.top));
      expect(field.right, lessThan(list.right));
      expect(body.left, greaterThan(list.right));
      for (final type in [NotificationSilenceRow, NotificationSoundRow]) {
        expect(
          tester.getRect(find.byType(type)).top,
          greaterThan(list.bottom),
        );
      }
    });

    testWidgets('the pane opens from the selected row, wherever it is', (
      tester,
    ) async {
      for (var i = 0; i < 20; i++) {
        seed(summary: 'number $i.');
      }
      await pumpPanel(tester);

      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is HistoryTabPainter,
      );
      // Where the tab is drawn, on the screen.
      Rect? tab() {
        final painter =
            tester.widget<CustomPaint>(paint).painter! as HistoryTabPainter;
        final box = tester.getRect(paint);
        return painter.tabRect(box.size)?.shift(box.topLeft);
      }

      void expectTabOn(String text) {
        final title = tester.getRect(row(text));
        expect(tab()!.top, lessThan(title.top));
        expect(tab()!.bottom, greaterThan(title.bottom));
        // Reaches the pane, which starts where the list ends.
        expect(
          tab()!.right,
          moreOrLessEquals(
            tester.getRect(find.byType(ListView)).right,
            epsilon: 1,
          ),
        );
      }

      expectTabOn('number 19.');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expectTabOn('number 18.');
      for (var i = 0; i < 18; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pump();
      expectTabOn('number 0.');

      // Scrolled out of sight, the tab goes with its row.
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      position.jumpTo(0);
      await tester.pump();
      expect(tab(), isNull);
    });

    testWidgets('a daemon failure arriving keeps what was typed', (
      tester,
    ) async {
      seed(summary: 'Invoice');
      await pumpPanel(tester);
      await tester.enterText(find.byType(EditableText), 'invoice');
      store.reportDaemonUnavailable('gone');
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'invoice');
      expect(field.focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('many long actions share the row', (tester) async {
      seed(actions: [
        for (var i = 0; i < 6; i++) ...['a$i', 'A rather long action name $i'],
      ]);
      await pumpPanel(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Dismiss'), findsOneWidget);
    });

    testWidgets('Delete dismisses it and moves on to the next', (tester) async {
      final older = seed(summary: 'older');
      seed(summary: 'newer');
      await pumpPanel(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(store.items.map((i) => i.id), [older]);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(store.items.single.read, isTrue);
      expect(closed, 0);
    });
  });
}
