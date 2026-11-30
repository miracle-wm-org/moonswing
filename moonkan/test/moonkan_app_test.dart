// The standalone app: the board drawn with the app's own controls, from the
// shell's theme file.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonkan/app/moonkan_app.dart';
import 'package:moonkan/app/moonswing_settings.dart';
import 'package:moonkan/app/standalone_controls.dart';
import 'package:moonkan/app/standalone_host.dart';
import 'package:moonkan/host/kanban_glyph.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';

void main() {
  final now = DateTime(2026, 9, 24, 12);

  TodoItem item(String id, TodoColumn column) => TodoItem(
    id: id,
    title: 'Card $id',
    body: '',
    column: column,
    created: DateTime(2026, 9, 20),
    history: [TodoMove(from: null, to: column, at: DateTime(2026, 9, 20))],
  );

  Future<TodoStore> pump(WidgetTester tester, List<TodoItem> items) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = TodoStore.forTesting(items: items, now: () => now);
    addTearDown(store.dispose);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    await tester.pumpWidget(MoonkanApp(settings: settings, store: store));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('draws the board in the app\'s own controls', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    for (final column in TodoColumn.values) {
      expect(find.text(column.label), findsOneWidget);
    }
    expect(find.text('Card a'), findsOneWidget);
    expect(find.byType(StandaloneSearchField), findsOneWidget);
    expect(
      find.byType(StandaloneIconButton),
      findsAtLeastNWidgets(TodoColumn.values.length),
    );
  });

  testWidgets('a card is made through the editor', (tester) async {
    final store = await pump(tester, []);
    await tester.tap(find.byType(StandaloneIconButton).first);
    await tester.pumpAndSettle();
    expect(find.text('New item'), findsOneWidget);

    // The first field is the board's search; the editor's title is next.
    await tester.enterText(find.byType(EditableText).at(1), 'Write report');
    await tester.tap(find.text('Tomorrow'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final made = store.itemsIn(TodoColumn.inbox).single;
    expect(made.title, 'Write report');
    expect(made.due, DateTime(2026, 9, 25));
    expect(find.text('Write report'), findsOneWidget);
  });

  testWidgets('the column dropdown and the date picker float, and Escape '
      'closes them first', (tester) async {
    final store = await pump(tester, []);
    await tester.tap(find.byType(StandaloneIconButton).first);
    await tester.pumpAndSettle();

    // The column: Inbox, picked from the list for Todo.
    await tester.tap(find.text('Inbox').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todo').last);
    await tester.pumpAndSettle();

    // The due date's picker: open, then backed out of with Escape, which
    // leaves the editor up.
    await tester.tap(find.byType(StandaloneDatePickerButton).first);
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsNothing);
    expect(find.text('New item'), findsOneWidget);

    // Picked from the month this time.
    await tester.tap(find.byType(StandaloneDatePickerButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('30'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText).at(1), 'Plan');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final made = store.itemsIn(TodoColumn.todo).single;
    expect(made.title, 'Plan');
    expect(made.due, DateTime(2026, 9, 30));
  });

  testWidgets('a delete is confirmed on the app\'s own card', (tester) async {
    final store = await pump(tester, [item('a', TodoColumn.inbox)]);
    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this item?'), findsOneWidget);
    // Escape answers no.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(store.item('a'), isNotNull);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(store.item('a'), isNull);
  });

  testWidgets('Escape with nothing open leaves the window up', (tester) async {
    await pump(tester, [item('a', TodoColumn.inbox)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    // Nothing animates at rest.
    expect(tester.binding.transientCallbackCount, 0);
  });

  group('the shell\'s settings', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('moonkan_settings'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('the active theme is read from its file, key by key', () {
      File('${dir.path}/config.toml').writeAsStringSync(
        'theme = "mine"\n[calendar]\nweek_start = "monday"\n',
      );
      Directory('${dir.path}/themes').createSync();
      File('${dir.path}/themes/mine.toml').writeAsStringSync(
        'accent = "#112233"\npopup_background = "#FAFAFA"\n'
        'divider = 7\nfont = "Inter"\nfont_size = 15.0\n',
      );
      final settings = readMoonswingSettings(dir.path);
      expect(settings.style.accent, const Color(0xFF112233));
      expect(settings.style.popupBackground, const Color(0xFFFAFAFA));
      // A wrongly typed key costs that key alone.
      expect(settings.style.divider, MoonswingSettings.defaults.style.divider);
      expect(settings.style.fontFamily, 'Inter');
      expect(settings.fontSize, 15);
      expect(settings.weekStart, DateTime.monday);
    });

    test('with no shell ever run, it is the shell\'s default', () {
      expect(readMoonswingSettings(dir.path), MoonswingSettings.defaults);
    });

    test('an accent too faint to read as text is moved until it reads', () {
      const pale = Color(0xFFEEEEEE);
      final text = readableOn(pale, const Color(0xFFFFFFFF));
      expect(text, isNot(pale));
      expect(text.computeLuminance(), lessThan(pale.computeLuminance()));
    });
  });

  test('every glyph has its own Font Awesome face', () {
    final faces = {
      for (final glyph in KanbanGlyph.values) fontAwesomeOf(glyph).codePoint,
    };
    expect(faces, hasLength(KanbanGlyph.values.length));
  });
}
