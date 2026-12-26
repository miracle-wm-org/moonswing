import 'dart:ffi' as ffi;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_core/app_info.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/launcher/app_search.dart';
import 'package:moonswing/launcher/launcher_overlay.dart';
import 'package:moonswing/scopes.dart';

/// Fake entries carry a null `GAppInfo*` — safe precisely because the launcher
/// takes its launch callbacks as parameters and never touches the pointer.
AppEntry _app(String name, {List<AppAction> actions = const []}) => AppEntry(
      id: name.toLowerCase(),
      name: name,
      iconName: '',
      categories: const [],
      actions: actions,
      appInfo: ffi.nullptr,
    );

final _apps = [
  _app('Firefox', actions: const [
    AppAction(id: 'new-private-window', name: 'New Private Window'),
    AppAction(id: 'new-window', name: 'New Window'),
  ]),
  _app('Files'),
  _app('Terminal'),
].map(SearchableApp.new).toList();

class LauncherHarness {
  final closing = ValueNotifier(false);
  final launched = <String>[];
  final launchedActions = <String>[];
  final copied = <String>[];
  var closedCount = 0;
}

Future<LauncherHarness> pumpLauncher(
  WidgetTester tester, {
  List<SearchableApp>? apps,
}) async {
  final harness = LauncherHarness();
  await tester.pumpWidget(
    ThemeScope(
      theme: const ThemeConfig(),
      child: Center(
        child: SizedBox(
          width: 900,
          height: 700,
          child: LauncherOverlay(
            closingNotifier: harness.closing,
            onClosed: () => harness.closedCount++,
            apps: apps ?? _apps,
            onLaunch: (app) => harness.launched.add(app.name),
            onCopy: harness.copied.add,
            onLaunchAction: (app, action) =>
                harness.launchedActions.add('${app.name}/${action.id}'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists every application before anything is typed',
      (tester) async {
    await pumpLauncher(tester);

    expect(find.text('Firefox'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
  });

  testWidgets('typing filters the list', (tester) async {
    await pumpLauncher(tester);
    await _type(tester, 'fire');

    expect(find.text('Firefox'), findsOneWidget);
    expect(find.text('Terminal'), findsNothing);
  });

  testWidgets('a query with no matches says so', (tester) async {
    await pumpLauncher(tester);
    await _type(tester, 'zzzz');

    expect(find.text('No matching applications'), findsOneWidget);
  });

  group('card size', () {
    Size cardSize(WidgetTester tester) =>
        tester.getSize(find.byType(LauncherOverlay));

    testWidgets('does not change as the result count does', (tester) async {
      // The card must not resize on every keystroke, and — the bug this
      // guards — an empty result set must not let it grow to fill the screen.
      final many = [
        for (var i = 0; i < 200; i++) _app('App $i'),
      ].map(SearchableApp.new).toList();
      await pumpLauncher(tester, apps: many);

      final withEverything = cardSize(tester);
      expect(withEverything.height, lessThan(700));

      await _type(tester, 'App 1');
      expect(cardSize(tester), withEverything);

      await _type(tester, 'App 12');
      expect(cardSize(tester), withEverything);

      await _type(tester, 'zzzz'); // no results at all
      expect(cardSize(tester), withEverything);
    });

    testWidgets('the results area keeps one fixed height', (tester) async {
      await pumpLauncher(tester);
      final listBox = find.ancestor(
        of: find.byType(ListView),
        matching: find.byType(SizedBox),
      );
      expect(tester.getSize(listBox.first).height, kLauncherListHeight);
    });
  });

  testWidgets('Enter launches the selected app and releases the window',
      (tester) async {
    final harness = await pumpLauncher(tester);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(harness.launched, ['Firefox']);
    // Launching skips the fade-out so the new window wins the focus race.
    expect(harness.closedCount, 1);
  });

  testWidgets('Down and Up move the selection', (tester) async {
    final harness = await pumpLauncher(tester);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(harness.launched, ['Files']);
  });

  testWidgets('the selection cannot run off either end', (tester) async {
    final harness = await pumpLauncher(tester);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(harness.launched, ['Firefox']);

    for (var i = 0; i < 10; i++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    await _press(tester, LogicalKeyboardKey.enter);
    expect(harness.launched.last, 'Terminal');
  });

  testWidgets('clicking a row launches it', (tester) async {
    final harness = await pumpLauncher(tester);
    await tester.tap(find.text('Terminal'));
    await tester.pumpAndSettle();

    expect(harness.launched, ['Terminal']);
  });

  testWidgets('Escape asks the host to close, and closes after the fade',
      (tester) async {
    final harness = await pumpLauncher(tester);
    await _press(tester, LogicalKeyboardKey.escape);

    expect(harness.closing.value, isTrue);
    expect(harness.closedCount, 1);
  });

  testWidgets('clicking the backdrop dismisses', (tester) async {
    // Required, not polish: the surface swallows every click on the monitor,
    // including on the bar button that opened it.
    final harness = await pumpLauncher(tester);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(harness.closing.value, isTrue);
  });

  testWidgets('clicking inside the card does not dismiss it', (tester) async {
    final harness = await pumpLauncher(tester);
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();

    expect(harness.closing.value, isFalse);
  });

  group('text selection', () {
    EditableText field(WidgetTester tester) =>
        tester.widget<EditableText>(find.byType(EditableText));

    testWidgets('selected text is painted on the accent', (tester) async {
      await pumpLauncher(tester);
      expect(field(tester).selectionColor, const ThemeConfig().accent);
    });

    testWidgets('dragging across the query selects it', (tester) async {
      // A bare EditableText has no gesture layer, so without the handlers on
      // the field this selects nothing at all.
      await pumpLauncher(tester);
      await _type(tester, 'firefox');

      final box = tester.getRect(find.byType(EditableText));
      final gesture =
          await tester.startGesture(box.centerLeft + const Offset(1, 0));
      await gesture.moveTo(box.centerRight - const Offset(1, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      final selection = field(tester).controller.selection;
      expect(selection.isCollapsed, isFalse);
      expect(selection.textInside('firefox'), 'firefox');
    });

    testWidgets('double-clicking a word selects it', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'text editor');

      final box = tester.getRect(find.byType(EditableText));
      await tester.tapAt(box.centerLeft + const Offset(6, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(box.centerLeft + const Offset(6, 0));
      await tester.pumpAndSettle();

      expect(field(tester).controller.selection.textInside('text editor'),
          'text');
    });

    testWidgets('triple-clicking selects the whole query', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'text editor');

      final box = tester.getRect(find.byType(EditableText));
      final at = box.centerLeft + const Offset(6, 0);
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      expect(field(tester).controller.selection.textInside('text editor'),
          'text editor');
    });

    testWidgets('clicking places the caret without selecting', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'firefox');

      final box = tester.getRect(find.byType(EditableText));
      await tester.tapAt(box.centerLeft + const Offset(1, 0));
      await tester.pumpAndSettle();

      final selection = field(tester).controller.selection;
      expect(selection.isCollapsed, isTrue);
      expect(selection.baseOffset, 0);
    });
  });

  group('calculator', () {
    testWidgets('a mathematical query shows a result row', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '2^10/4');

      expect(find.text('256'), findsOneWidget);
      expect(find.text('2^10/4 ='), findsOneWidget);
    });

    testWidgets('an ordinary app query shows no result row', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'fire');

      expect(find.textContaining('='), findsNothing);
    });
  });

  group('copying an answer', () {
    // Named to match the query, so an app row sits under the answer.
    final matching = [SearchableApp(_app('2+2 Game'))];

    testWidgets('Enter copies the answer and releases the window',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, '2^10/4');
      await _press(tester, LogicalKeyboardKey.enter);

      expect(harness.copied, ['256']);
      expect(harness.launched, isEmpty);
      expect(harness.closedCount, 1);
    });

    testWidgets('clicking the row copies it, corners included',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, '2+2');
      final row = tester.getRect(find
          .ancestor(of: find.text('2+2 ='), matching: find.byType(Container))
          .first);
      await tester.tapAt(row.topLeft + const Offset(1, 1));
      await tester.pumpAndSettle();

      expect(harness.copied, ['4']);
      expect(harness.closedCount, 1);
    });

    testWidgets('Down reaches the apps below, and Up comes back',
        (tester) async {
      final harness = await pumpLauncher(tester, apps: matching);
      await _type(tester, '2+2');
      expect(find.text('2+2 Game'), findsOneWidget);

      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(harness.launched, ['2+2 Game']);
      expect(harness.copied, isEmpty);

      await _press(tester, LogicalKeyboardKey.arrowUp);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(harness.copied, ['4']);
    });

    testWidgets('arrows are harmless with no app under the answer',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, '2+2');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.enter);

      expect(harness.copied, ['4']);
    });

    testWidgets('an app query after a calculation launches again',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, '2+2');
      await _type(tester, 'fire');
      await _press(tester, LogicalKeyboardKey.enter);

      expect(harness.launched, ['Firefox']);
      expect(harness.copied, isEmpty);
    });
  });

  group('unit converter', () {
    testWidgets('a bare quantity shows its peers', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '1kg');

      expect(find.text('1 kg ='), findsOneWidget);
      // Rich text, because the number and its symbol carry different tiers.
      expect(find.text('2.20462 lb', findRichText: true), findsOneWidget);
      expect(find.text('1000 g', findRichText: true), findsOneWidget);
    });

    testWidgets('a named target shows that one value', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '5 km to mi');

      expect(find.text('5 km ='), findsOneWidget);
      expect(find.text('3.10686 mi', findRichText: true), findsOneWidget);
      expect(find.text('5000 m', findRichText: true), findsNothing);
    });

    testWidgets('an ordinary app query shows no conversion row',
        (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'fire');

      expect(find.textContaining('='), findsNothing);
    });

    testWidgets('a calculation is never also a conversion', (tester) async {
      // The two gates are disjoint, so at most one row can be on screen —
      // and each row prints exactly one `=`.
      await pumpLauncher(tester);
      await _type(tester, '2+2');

      expect(find.text('4'), findsOneWidget);
      expect(find.textContaining('='), findsOneWidget);
    });

    testWidgets('clearing the query takes the row away', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '1kg');
      expect(find.text('1 kg ='), findsOneWidget);

      await _type(tester, '');
      expect(find.textContaining('='), findsNothing);
    });
  });

  group('number bases', () {
    testWidgets('a prefixed literal shows the other bases', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '0xff');

      expect(find.text('0xFF ='), findsOneWidget);
      expect(find.text('255', findRichText: true), findsOneWidget);
      expect(find.text('0b11111111', findRichText: true), findsOneWidget);
      expect(find.text('0o377', findRichText: true), findsOneWidget);
    });

    testWidgets('a named base shows that one, and only one row',
        (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '255 in hex');

      expect(find.text('255 ='), findsOneWidget);
      expect(find.text('0xFF', findRichText: true), findsOneWidget);
      expect(find.textContaining('='), findsOneWidget);
    });

    testWidgets('a bare number shows no row', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, '255');

      expect(find.textContaining('='), findsNothing);
    });
  });

  group('action flyout', () {
    testWidgets('Right at the end of the query opens it', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'fire');
      await _press(tester, LogicalKeyboardKey.arrowRight);

      expect(find.text('New Private Window'), findsOneWidget);
      expect(find.text('New Window'), findsOneWidget);
    });

    testWidgets('Right mid-query moves the caret instead', (tester) async {
      // The search field is focused; stealing Right unconditionally would make
      // the caret unmovable.
      await pumpLauncher(tester);
      await _type(tester, 'fire');
      tester.widget<EditableText>(find.byType(EditableText)).controller
          .selection = const TextSelection.collapsed(offset: 1);
      await tester.pumpAndSettle();

      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('New Private Window'), findsNothing);
    });

    testWidgets('an app with no actions has nothing to open', (tester) async {
      await pumpLauncher(tester);
      await _type(tester, 'terminal');
      await _press(tester, LogicalKeyboardKey.arrowRight);

      expect(find.text('New Private Window'), findsNothing);
    });

    testWidgets('choosing an action launches it and closes the launcher',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, 'fire');
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await tester.tap(find.text('New Private Window'));
      await tester.pumpAndSettle();

      expect(harness.launchedActions, ['Firefox/new-private-window']);
      expect(harness.launched, isEmpty);
      expect(harness.closedCount, 1);
    });

    testWidgets('Escape closes the flyout before it closes the launcher',
        (tester) async {
      final harness = await pumpLauncher(tester);
      await _type(tester, 'fire');
      await _press(tester, LogicalKeyboardKey.arrowRight);

      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.text('New Private Window'), findsNothing);
      expect(harness.closing.value, isFalse);

      await _press(tester, LogicalKeyboardKey.escape);
      expect(harness.closing.value, isTrue);
    });
  });
}
