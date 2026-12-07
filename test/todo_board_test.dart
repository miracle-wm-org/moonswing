import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/accounts/accounts_scope.dart';
import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart'
    show kClipboardPackage;
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/github_api.dart';
import 'package:moonswing_accounts/github_link_store.dart';
import 'package:moonswing_accounts/github_token_store.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing/shell_host.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing/modules/todo.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/overlay/settings_date_picker.dart';
import 'package:moonswing/overlay/todo_header_search.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonkan/todo/todo_backup_panel.dart';
import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_checklist.dart';
import 'package:moonkan/todo/todo_database.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_board.dart';
import 'package:moonkan/todo/todo_announcements_view.dart';
import 'package:moonkan/todo/todo_store.dart';

import 'package:moonswing_accounts/testing.dart';
import 'glyph_finder.dart';

TodoItem _item(
  String id,
  TodoColumn column, {
  DateTime? due,
  List<TodoMove>? history,
}) => TodoItem(
  id: id,
  title: 'Card $id',
  body: 'Body of $id',
  column: column,
  created: DateTime(2026, 9, 20, 10),
  due: due,
  history:
      history ??
      [TodoMove(from: null, to: column, at: DateTime(2026, 9, 20, 10))],
);

/// The text of the standup summary on show.
String standupText(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byType(SelectableRegion),
        matching: find.byType(Text),
      ),
    )
    .textSpan!
    .toPlainText();

/// The middle of the one stretch of text [finder] finds.
Offset centreOf(FinderBase<TextRangeContext> finder) {
  final range = finder.evaluate().single;
  final boxes = range.renderObject.getBoxesForSelection(
    TextSelection(
      baseOffset: range.textRange.start,
      extentOffset: range.textRange.end,
    ),
  );
  return range.renderObject.localToGlobal(boxes.first.toRect().center);
}

Future<void> sendCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// The edit button in an open card's corner.
final Finder editButton = find.byWidgetPredicate(
  (w) => w is SettingsIconButton && w.tooltip == 'Edit',
);

/// Opens the card titled [title] and then its editor: a click opens the
/// card in place, whose edit button opens the editor.
Future<void> openEditor(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(editButton);
  await tester.pumpAndSettle();
}

/// A card opened in place by a click.
final Finder openCard = find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == '_OpenCard',
);

/// Sets the editor's due date as its date picker would.
Future<void> pickDue(WidgetTester tester, DateTime day) async {
  tester
      .widget<SettingsDatePickerButton>(
        find.byType(SettingsDatePickerButton).first,
      )
      .onPicked(day);
  await tester.pump();
}

/// [board] under the overview's header search, as the overview lays them out,
/// where there is a [controller] for it.
Widget _withHeaderSearch(TodoSearchController? controller, Widget board) =>
    controller == null
    ? board
    : Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 240,
              child: TodoHeaderSearch(controller: controller),
            ),
            Expanded(child: board),
          ],
        ),
      );

/// [child] under the board's [TransientScope], as the shell builds it.
Widget _maybeScoped(TransientHandle? board, Widget child) =>
    board == null ? child : TransientScope(handle: board, child: child);

void main() {
  // The board as the shell embeds it: the shell's theme, controls and icons.
  setUpAll(() => MoonswingHost.instance = const ShellMoonswingHost());

  late ValueNotifier<bool> closing;
  late DateTime now;

  // Escapes that got past the board to the overview around it.
  late int escapesPast;

  setUp(() {
    closing = ValueNotifier(false);
    escapesPast = 0;
    now = DateTime(2026, 9, 24, 12);
  });

  tearDown(() => closing.dispose());

  Future<TodoStore> pump(
    WidgetTester tester,
    List<TodoItem> items, {
    bool inMemory = false,
    ValueChanged<String>? onOpenLink,
    VoidCallback? onOpenAccounts,
    ValueChanged<TodoCalDavSync>? withSync,
    GithubLinkStore? githubLinks,
    Future<MoonswingCopyResult> Function(String text)? copy,
    TransientHandle? board,
    bool active = true,
    TodoSearchController? searchController,
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = TodoStore.forTesting(
      items: items,
      now: () => now,
      inMemory: inMemory,
    );
    addTearDown(store.dispose);
    // Never the shell's own: that one reads the real account file.
    final sync = TodoCalDavSync.forTesting(
      store: store,
      accounts: CalDavAccountStore.forTesting(
        directory: '${Directory.systemTemp.path}/todo-overlay-no-account',
      ),
      now: () => now,
    );
    addTearDown(sync.dispose);
    withSync?.call(sync);
    await tester.pumpWidget(
      ThemeScope(
        theme: const ThemeConfig(),
        child: AccountsScope(
          githubLinks: githubLinks,
          child: _maybeScoped(
            board,
            // The overview's key listener in miniature, so a test can tell
            // an Escape the board answered from one it let go.
            Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  escapesPast++;
                }
                return KeyEventResult.ignored;
              },
              child: _withHeaderSearch(
                searchController,
                TodoBoard(
                  closingNotifier: closing,
                  active: active,
                  store: store,
                  sync: sync,
                  onOpenAccounts: onOpenAccounts ?? () {},
                  onOpenLink: onOpenLink ?? (_) {},
                  copy: copy ?? (_) async => MoonswingCopyResult.copied,
                  searchController: searchController,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('draws the five columns and their cards', (tester) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.inProgress, due: DateTime(2026, 9, 24)),
    ]);
    // No heading of its own: the overview's tab says "Kanban".
    for (final column in TodoColumn.values) {
      expect(find.text(column.label), findsOneWidget);
    }
    expect(find.text('Card a'), findsOneWidget);
    expect(find.text('Body of a'), findsOneWidget);
    // The due chip reads relative to today.
    expect(find.text('Today'), findsOneWidget);
    // When the card arrived in its column.
    expect(find.text('20 Sep 2026, 10:00'), findsNWidgets(2));
  });

  testWidgets('a calendar card is marked in its calendar\'s colour', (
    tester,
  ) async {
    TodoItem meeting(String id, String? color) =>
        _item(id, TodoColumn.todo).copyWith(
          external: TodoExternal(
            source: TodoExternal.googleCalendar,
            key: 'work/$id',
            title: 'Card $id',
            start: DateTime(2026, 9, 24, 15),
            end: DateTime(2026, 9, 24, 16),
            calendar: color == null ? null : 'Work',
            color: color,
          ),
        );
    await pump(tester, [
      meeting('m', '#ff0000'),
      meeting('n', null),
      _item('a', TodoColumn.todo),
    ]);
    // The calendar is named on the card, and the icon beside it is its colour.
    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);
    final icons = tester
        .widgetList<ShellIcon>(findGlyph(ShellGlyph.calendar))
        .map((i) => i.color)
        .toList();
    const theme = ThemeConfig();
    expect(icons, containsAll([const Color(0xFFFF0000), theme.accent]));

    expect(
      calendarCardColor(meeting('m', '#ff0000'), moonswingStyleOf(theme)),
      const Color(0xFFFF0000),
    );
    expect(
      calendarCardColor(meeting('n', null), moonswingStyleOf(theme)),
      theme.accent,
    );
    expect(
      calendarCardColor(meeting('x', 'nonsense'), moonswingStyleOf(theme)),
      theme.accent,
    );
    expect(
      calendarCardColor(_item('a', TodoColumn.todo), moonswingStyleOf(theme)),
      isNull,
    );
  });

  testWidgets('the add button creates an item in its own column', (
    tester,
  ) async {
    final store = await pump(tester, []);
    // The fourth column's plus: Finished.
    final adds = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == 'SettingsIconButton',
    );
    expect(adds, findsNWidgets(TodoColumn.values.length));
    await tester.tap(adds.at(TodoColumn.values.indexOf(TodoColumn.finished)));
    await tester.pumpAndSettle();
    expect(find.text('New item'), findsOneWidget);
    // Typed into at once: the title has the keyboard, not the search.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo title');

    // The editor's title field; the first EditableText is the board's search.
    await tester.enterText(find.byType(EditableText).at(1), 'Write report');
    await tester.pump();
    await pickDue(tester, DateTime(2026, 9, 25));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final item = store.itemsIn(TodoColumn.finished).single;
    expect(item.title, 'Write report');
    expect(item.due, DateTime(2026, 9, 25));
    expect(find.text('New item'), findsNothing);
    expect(find.text('Write report'), findsOneWidget);
  });

  testWidgets('a card dragged onto another column moves there, with the time', (
    tester,
  ) async {
    final store = await pump(tester, [_item('a', TodoColumn.inbox)]);
    now = DateTime(2026, 9, 24, 15, 30);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Card a')),
    );
    await tester.pump();
    // Onto the empty In Progress column's placeholder.
    await gesture.moveTo(tester.getCenter(find.text('Drop a card here').at(1)));
    await tester.pump();
    await gesture.moveBy(const Offset(4, 4));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final moved = store.item('a')!;
    expect(moved.column, TodoColumn.inProgress);
    expect(moved.history.last.from, TodoColumn.inbox);
    expect(moved.history.last.at, DateTime(2026, 9, 24, 15, 30));
  });

  testWidgets('a card dropped on another card lands above it', (tester) async {
    final store = await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.todo),
      _item('c', TodoColumn.todo),
    ]);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Card a')),
    );
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('Card c')));
    await tester.pump();
    await gesture.moveBy(const Offset(2, 2));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(store.itemsIn(TodoColumn.todo).map((i) => i.id), ['b', 'a', 'c']);
  });

  testWidgets('a card\'s editor shows its history', (tester) async {
    await pump(tester, [
      _item(
        'a',
        TodoColumn.inProgress,
        history: [
          TodoMove(
            from: null,
            to: TodoColumn.inbox,
            at: DateTime(2026, 9, 20, 10),
          ),
          TodoMove(
            from: TodoColumn.inbox,
            to: TodoColumn.inProgress,
            at: DateTime(2026, 9, 22, 8, 5),
          ),
        ],
      ),
    ]);
    await openEditor(tester, 'Card a');
    expect(find.text('Edit item'), findsOneWidget);
    expect(find.text('Created in Inbox'), findsOneWidget);
    expect(find.text('Inbox → In Progress'), findsOneWidget);
    expect(find.text('22 Sep 2026, 08:05'), findsWidgets);
  });

  testWidgets('resting on a card shows its whole title, after a while', (
    tester,
  ) async {
    const title =
        'A title long enough that the card cuts it off at two lines, which is '
        'why the pointer resting on the card has to be able to read the rest '
        'of it without opening the card at all';
    await pump(tester, [_item('a', TodoColumn.inbox).copyWith(title: title)]);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(800, 990));
    addTearDown(gesture.removePointer);
    await tester.pump();

    await gesture.moveTo(tester.getCenter(find.text(title)));
    await tester.pump(const Duration(milliseconds: 500));
    // Not on every pass of the pointer: the card's own title only.
    expect(find.text(title), findsOneWidget);
    await tester.pump(kTodoCardTooltipDelay);
    expect(find.text(title), findsNWidgets(2));

    await gesture.moveTo(const Offset(800, 990));
    await tester.pump();
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('a click opens a card in place, where its checklist ticks', (
    tester,
  ) async {
    // A step among the text, as another client might have put it.
    final store = await pump(tester, [
      _item(
        'a',
        TodoColumn.inProgress,
      ).copyWith(body: '- [x] Draft\nBody of a\n\n* [ ] Review\n- [ ] Send'),
    ]);
    List<bool> ticks() => [
      for (final step in parseTodoBody(store.item('a')!.body).checklist)
        step.done,
    ];
    // The card's face carries the count beside its bar, and the steps are
    // not drawn as text.
    expect(find.text('1/3'), findsOneWidget);
    expect(find.textContaining('[ ]'), findsNothing);

    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    expect(openCard, findsOneWidget);
    Finder inCard(String text) =>
        find.descendant(of: openCard, matching: find.text(text));
    expect(inCard('Card a'), findsOneWidget);
    expect(inCard('Body of a'), findsOneWidget);
    expect(inCard('1 of 3 done'), findsOneWidget);
    expect(inCard('33%'), findsOneWidget);
    // The face is gone once it has opened: its bar's count with it.
    expect(find.text('1/3'), findsNothing);
    // Opening it is not editing it.
    expect(find.text('Edit item'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo board');

    // A tick is written as it is made.
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(ticks(), [true, true, false]);
    expect(inCard('67%'), findsOneWidget);
    await tester.tap(find.text('Draft'));
    await tester.pumpAndSettle();
    expect(ticks(), [false, true, false]);
    // Ticked where it stands, nothing else about the body moved.
    expect(
      store.item('a')!.body,
      '- [ ] Draft\nBody of a\n\n* [x] Review\n- [ ] Send',
    );
    // The card is still where it was: a checklist is not its column.
    expect(store.item('a')!.column, TodoColumn.inProgress);

    // A click elsewhere leaves it open: it is part of the board, not a popup.
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(openCard, findsOneWidget);

    // Its chevron closes it, back to the face.
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is SettingsIconButton && w.tooltip == 'Close',
      ),
    );
    await tester.pumpAndSettle();
    expect(openCard, findsNothing);
    expect(find.text('1/3'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');
    // No ticker is left behind once it has closed.
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a card opens downwards in its column, animated', (tester) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox).copyWith(
        body:
            'A description long enough to need more lines than the face '
            'shows of it, so that the open card is taller than the face. '
            'It goes on, and on, and on, well past three lines of a column.',
      ),
      _item('b', TodoColumn.inbox),
    ]);
    Rect cardRect(String title) => tester.getRect(
      find
          .ancestor(
            of: find.text(title).first,
            matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_DraggableCard',
            ),
          )
          .first,
    );
    final scrims = find.byWidgetPredicate(
      (w) => w is ColoredBox && w.color == const ThemeConfig().scrim,
    );
    final scrimsBefore = scrims.evaluate().length;
    final closed = cardRect('Card a');
    final belowBefore = cardRect('Card b').top;

    await tester.tap(find.text('Card a'));
    await tester.pump();
    await tester.pump(kTodoCardOpenDuration ~/ 2);
    // Part of the way: the card has started growing, and the face and the
    // open card are both there, one fading into the other.
    final midway = cardRect('Card a');
    expect(midway.top, closed.top);
    expect(midway.height, greaterThan(closed.height));
    expect(openCard, findsOneWidget);
    expect(tester.binding.transientCallbackCount, greaterThan(0));

    await tester.pumpAndSettle();
    final open = cardRect('Card a');
    // Downwards from where it was, the card under it pushed down with it.
    expect(open.top, closed.top);
    expect(open.width, closed.width);
    expect(open.height, greaterThan(midway.height));
    expect(cardRect('Card b').top, greaterThan(belowBefore));
    // In the board, not over it.
    expect(scrims.evaluate().length, scrimsBefore);
    expect(tester.binding.transientCallbackCount, 0);

    // Opening another closes the first.
    await tester.tap(find.text('Card b'));
    await tester.pumpAndSettle();
    expect(openCard, findsOneWidget);
    expect(
      find.descendant(of: openCard, matching: find.text('Card b')),
      findsOneWidget,
    );
    expect(cardRect('Card a').height, closed.height);

    // Only the edit button is a dialog: the editor, over a scrim.
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    expect(find.text('Edit item'), findsOneWidget);
    expect(scrims.evaluate().length, scrimsBefore + 1);
  });

  testWidgets(
    'an open card\'s text can be selected and copied',
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    (tester) async {
      final copied = <String>[];
      await pump(
        tester,
        [_item('a', TodoColumn.inbox)],
        copy: (text) async {
          copied.add(text);
          return MoonswingCopyResult.copied;
        },
      );
      await tester.tap(find.text('Card a'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: openCard, matching: find.byType(SelectableRegion)),
        findsOneWidget,
      );

      // A double click selects a word, and Ctrl+C copies it the host's way.
      final body = find.descendant(
        of: openCard,
        matching: find.text('Body of a'),
      );
      final start = tester.getTopLeft(body) + const Offset(4, 6);
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getTopRight(body) + const Offset(-2, 6));
      await gesture.up();
      await tester.pumpAndSettle();
      await sendCtrl(tester, LogicalKeyboardKey.keyC);
      expect(copied, hasLength(1));
      expect(copied.single, contains('Body of'));
    },
  );

  testWidgets('an open card is not picked up: its text is dragged over', (
    tester,
  ) async {
    final store = await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.todo),
    ]);
    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.descendant(of: openCard, matching: find.text('Card a')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(store.item('a')!.column, TodoColumn.inbox);
  });

  testWidgets('a card that arrives in a column unfolds into it', (
    tester,
  ) async {
    final store = await pump(tester, [_item('a', TodoColumn.inbox)]);
    // The board as first read plays nothing.
    expect(tester.binding.transientCallbackCount, 0);

    store.add(TodoColumn.inbox, title: 'Fresh');
    await tester.pump();
    await tester.pump(kTodoCardArrivalDuration ~/ 4);
    final card = find.ancestor(
      of: find.text('Fresh'),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_DraggableCard',
      ),
    );
    final early = tester.getSize(card).height;
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.getSize(card).height, greaterThan(early));
    expect(tester.binding.transientCallbackCount, 0);

    // A move into another column is an arrival there too.
    store.move('a', TodoColumn.todo);
    await tester.pump();
    await tester.pump(kTodoCardArrivalDuration ~/ 4);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a card\'s editor deletes it, once asked, in the error red', (
    tester,
  ) async {
    final store = await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.inbox),
    ]);
    // Not on the open card: deleting is the editor's and the menu's.
    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: openCard, matching: find.text('Delete')),
      findsNothing,
    );
    await tester.tap(editButton);
    await tester.pumpAndSettle();
    final delete = find.byWidgetPredicate(
      (w) => w is SettingsActionButton && w.label == 'Delete',
    );
    expect(tester.widget<SettingsActionButton>(delete).destructive, isTrue);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    final confirm = find.byType(SettingsConfirmCard);
    expect(confirm, findsOneWidget);
    expect(store.item('a'), isNotNull);

    await tester.tap(
      find.descendant(of: confirm, matching: find.text('Delete')),
    );
    await tester.pumpAndSettle();
    expect(store.item('a'), isNull);
    expect(store.item('b'), isNotNull);
    expect(openCard, findsNothing);
    expect(find.text('Edit item'), findsNothing);
  });

  testWidgets('the due date is cleared by its own button, with no quick '
      'picks', (tester) async {
    final store = await pump(tester, [
      _item('a', TodoColumn.inbox, due: DateTime(2026, 9, 30)),
    ]);
    await openEditor(tester, 'Card a');
    for (final quick in ['Today', 'Tomorrow', 'Next week', 'None']) {
      expect(find.text(quick), findsNothing);
    }
    final clear = find.byWidgetPredicate(
      (w) => w is SettingsIconButton && w.tooltip == 'Clear the due date',
    );
    expect(tester.widget<SettingsIconButton>(clear).enabled, isTrue);
    await tester.tap(clear);
    await tester.pump();
    expect(find.text('2026-09-30'), findsNothing);
    expect(tester.widget<SettingsIconButton>(clear).enabled, isFalse);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.item('a')!.due, isNull);
  });

  testWidgets('the editor writes a checklist, blank lines left out', (
    tester,
  ) async {
    final store = await pump(tester, [
      _item(
        'a',
        TodoColumn.todo,
      ).copyWith(body: 'Body of a\n\n- [x] First\n- [ ] Second'),
    ]);
    await openEditor(tester, 'Card a');
    expect(find.text('Edit item'), findsOneWidget);
    // The open card stays behind the editor; these are the editor's own.
    final editor = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_TodoEditor',
    );
    Finder inEditor(String text) =>
        find.descendant(of: editor, matching: find.text(text));
    expect(inEditor('1 of 2 done'), findsOneWidget);
    // The description field holds the text alone.
    expect(
      tester
          .widgetList<SettingsTextField>(find.byType(SettingsTextField))
          .map((f) => f.controller?.text),
      contains('Body of a'),
    );

    // One more line, from the list's own adder.
    await tester.tap(find.text('Add a step'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(SettingsListAddField),
        matching: find.byType(EditableText),
      ),
      'Third',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(inEditor('1 of 3 done'), findsOneWidget);

    // The first line removed, and the second emptied: neither is written.
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) => w is SettingsIconButton && w.tooltip == 'Remove this step',
          )
          .first,
    );
    await tester.pumpAndSettle();
    // The lines' own fields, not the adder's, which stays open for another.
    final lines = find.byWidgetPredicate(
      (w) => w is SettingsTextField && w.hint == 'A step',
    );
    expect(lines, findsNWidgets(2));
    await tester.enterText(
      find.descendant(of: lines.first, matching: find.byType(EditableText)),
      '  ',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // Written into the body as a task list, which is what a task list syncs.
    expect(store.item('a')!.body, 'Body of a\n\n- [ ] Third');
    // Back on the open card, which draws the new list.
    expect(openCard, findsOneWidget);
    expect(find.text('0 of 1 done'), findsOneWidget);
  });

  testWidgets('a save that changes neither keeps the body as it was', (
    tester,
  ) async {
    const body = 'Step one first:\n- [ ] One\nthen the rest.';
    final store = await pump(tester, [
      _item('a', TodoColumn.todo).copyWith(body: body),
    ]);
    await openEditor(tester, 'Card a');
    await pickDue(tester, DateTime(2026, 9, 25));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.item('a')!.due, DateTime(2026, 9, 25));
    expect(store.item('a')!.body, body);
  });

  testWidgets('a link in a card opens its address, not the card', (
    tester,
  ) async {
    final opened = <String>[];
    await pump(tester, [
      TodoItem(
        id: 'a',
        title: 'Read https://example.com/title',
        body: 'Notes at www.example.org/notes.',
        column: TodoColumn.inbox,
        created: DateTime(2026, 9, 20, 10),
      ),
    ], onOpenLink: opened.add);

    // Taps the middle of the character at [offset] in [text].
    Future<void> tapCharacter(String text, int offset) async {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(text, findRichText: true),
      );
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 1),
          )
          .single;
      await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
      await tester.pumpAndSettle();
    }

    await tapCharacter('Read https://example.com/title', 12);
    await tapCharacter('Notes at www.example.org/notes.', 12);
    expect(opened, [
      'https://example.com/title',
      'https://www.example.org/notes',
    ]);
    expect(openCard, findsNothing);

    // The words before the link still open the card.
    await tapCharacter('Read https://example.com/title', 1);
    expect(openCard, findsOneWidget);
    expect(opened, hasLength(2));
  });

  testWidgets('a GitHub link is its title, and still opens the address', (
    tester,
  ) async {
    final tokens = Directory.systemTemp.createTempSync('todo-github-');
    addTearDown(() => tokens.deleteSync(recursive: true));
    final client = FakeGithubClient()
      ..issues['o/r/12'] = const GithubIssue(
        number: 12,
        title: 'Fix the thing',
        state: GithubIssueState.open,
        isPullRequest: true,
      );
    final account = GithubAccountStore.forTesting(
      client: client,
      tokens: GithubTokenStore(directory: tokens.path),
    )..seed();
    addTearDown(account.dispose);
    final links = GithubLinkStore.forTesting(account: account);
    addTearDown(links.dispose);
    const url = 'https://github.com/o/r/pull/12';
    final opened = <String>[];
    await pump(
      tester,
      [
        TodoItem(
          id: 'a',
          title: 'Review $url',
          body: 'and https://github.com/o/r/issues/99 too',
          column: TodoColumn.inbox,
          created: DateTime(2026, 9, 20, 10),
        ),
      ],
      onOpenLink: opened.add,
      githubLinks: links,
    );

    expect(find.text('Fix the thing #12', findRichText: true), findsOneWidget);
    // A link GitHub would not answer for is still a chip, by its number.
    expect(find.text('r#99', findRichText: true), findsOneWidget);
    expect(find.textContaining(url, findRichText: true), findsNothing);

    await tester.tap(find.text('Fix the thing #12', findRichText: true));
    await tester.pumpAndSettle();
    expect(opened, [url]);
    expect(openCard, findsNothing);

    // Signed out, the address is the address again.
    account.seed(stage: GithubAuthStage.signedOut);
    await tester.pumpAndSettle();
    expect(find.text('Fix the thing #12', findRichText: true), findsNothing);
    expect(find.text('Review $url', findRichText: true), findsOneWidget);
  });

  testWidgets('a GitHub link in an announcement is a chip, as on a card', (
    tester,
  ) async {
    final tokens = Directory.systemTemp.createTempSync('todo-github-');
    addTearDown(() => tokens.deleteSync(recursive: true));
    final client = FakeGithubClient()
      ..issues['o/r/12'] = const GithubIssue(
        number: 12,
        title: 'Fix the thing',
        state: GithubIssueState.open,
        isPullRequest: true,
      );
    final account = GithubAccountStore.forTesting(
      client: client,
      tokens: GithubTokenStore(directory: tokens.path),
    )..seed();
    addTearDown(account.dispose);
    final links = GithubLinkStore.forTesting(account: account);
    addTearDown(links.dispose);
    const url = 'https://github.com/o/r/pull/12';
    final opened = <String>[];
    final store = await pump(
      tester,
      [
        TodoItem(
          id: 'a',
          title: 'Review $url',
          body: '',
          column: TodoColumn.inProgress,
          created: DateTime(2026, 9, 20, 10),
        ),
      ],
      inMemory: true,
      onOpenLink: opened.add,
      githubLinks: links,
    );
    await tester.tap(find.text('Announcements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    expect(store.standups, hasLength(1));
    // The card behind the page is offstage: this is the announcement's chip.
    expect(find.text('Fix the thing #12', findRichText: true), findsOneWidget);
    expect(find.textContaining(url, findRichText: true), findsNothing);
    await tester.tap(find.text('Fix the thing #12', findRichText: true));
    await tester.pumpAndSettle();
    expect(opened, [url]);

    // An edit adds to it, and the chip stays a chip.
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText).last;
    final text = tester.widget<EditableText>(field).controller.text;
    await tester.enterText(field, '$text\nAlso https://github.com/o/r/pull/12');
    await sendCtrl(tester, LogicalKeyboardKey.keyS);
    expect(store.standups.single.report, endsWith('Also $url'));
    expect(
      find.text('Fix the thing #12', findRichText: true),
      findsNWidgets(2),
    );
    expect(closing.value, isFalse);
  });

  testWidgets('Escape closes the editor, then the open card, then the board', (
    tester,
  ) async {
    await pump(tester, [_item('a', TodoColumn.inbox)]);
    await openEditor(tester, 'Card a');
    expect(find.text('Edit item'), findsOneWidget);

    // Back to the card it was opened from, still open.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Edit item'), findsNothing);
    expect(openCard, findsOneWidget);
    expect(closing.value, isFalse);
    // Answered here: the overview's own Escape would close everything.
    expect(escapesPast, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(openCard, findsNothing);
    expect(closing.value, isFalse);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closing.value, isTrue);
  });

  testWidgets('the editor has a date picker beside each date field', (
    tester,
  ) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox, due: DateTime(2026, 9, 30)),
    ]);
    await openEditor(tester, 'Card a');
    final pickers = find.byType(SettingsDatePickerButton);
    expect(pickers, findsOneWidget);
    // It opens on what the field holds, and on the calendar's week.
    final due = tester.widget<SettingsDatePickerButton>(pickers);
    expect(due.selected, DateTime(2026, 9, 30));
    expect(due.today, DateTime(2026, 9, 24));
    expect(due.weekStart, DateTime.sunday);

    // The first scheduled day gets one too, once the item repeats.
    await tester.tap(find.byType(SettingsToggle));
    await tester.pumpAndSettle();
    expect(pickers, findsNWidgets(2));
    expect(
      tester.widget<SettingsDatePickerButton>(pickers.at(1)).selected,
      DateTime(2026, 9, 24),
    );

    // A pick lands in the field it belongs to.
    tester
        .widget<SettingsDatePickerButton>(pickers.first)
        .onPicked(DateTime(2026, 10, 2));
    await tester.pump();
    expect(find.text('2026-10-02'), findsOneWidget);
    expect(
      tester.widget<SettingsDatePickerButton>(pickers.first).selected,
      DateTime(2026, 10, 2),
    );
  });

  testWidgets('Escape closes an open date picker before the editor', (
    tester,
  ) async {
    // The board's own registration, and a picker opened as a popup of it.
    final board = PopupCoordinator.instance.open(
      owner: Object(),
      onDismiss: () {},
    );
    addTearDown(() => PopupCoordinator.instance.close(board));

    await pump(tester, [_item('a', TodoColumn.inbox)], board: board);
    await openEditor(tester, 'Card a');
    expect(find.text('Edit item'), findsOneWidget);

    // Opened after the click that opened the editor, which would have closed
    // it: a click on the board closes a picker.
    var pickerDismissed = 0;
    final picker = PopupCoordinator.instance.open(
      owner: Object(),
      parent: board,
      onDismiss: () => pickerDismissed++,
    );
    addTearDown(() => PopupCoordinator.instance.close(picker));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(pickerDismissed, 1);
    expect(find.text('Edit item'), findsOneWidget);

    // Gone (it is closing), so the next Escape is the editor's.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(pickerDismissed, 1);
    expect(find.text('Edit item'), findsNothing);
    expect(closing.value, isFalse);
  });

  testWidgets('the calendar button opens the picker and a pick fills the '
      'field', (tester) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox, due: DateTime(2026, 9, 30)),
    ]);
    await openEditor(tester, 'Card a');
    final card = find.byType(SettingsDatePickerCard);
    expect(card, findsNothing);
    final registered = PopupCoordinator.instance.openHandles.length;

    await tester.tap(find.byType(SettingsDatePickerButton));
    await tester.pumpAndSettle();
    // In the board's own window, on the month the field holds.
    expect(card, findsOneWidget);
    expect(find.text('September 2026'), findsOneWidget);

    await tester.tap(find.descendant(of: card, matching: find.text('15')));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('2026-09-15'), findsOneWidget);
    expect(find.text('Edit item'), findsOneWidget);
    expect(PopupCoordinator.instance.openHandles, hasLength(registered));
  });

  testWidgets('a press off the date picker closes it and nothing else', (
    tester,
  ) async {
    await pump(tester, [_item('a', TodoColumn.inbox)]);
    await openEditor(tester, 'Card a');
    final button = find.byType(SettingsDatePickerButton);
    final card = find.byType(SettingsDatePickerCard);
    final registered = PopupCoordinator.instance.openHandles.length;

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    // The button again: a toggle, not a reopen. The press lands on the
    // barrier over it, which is what closes the card.
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(card, findsNothing);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Edit item'), findsOneWidget);
    expect(PopupCoordinator.instance.openHandles, hasLength(registered));
  });

  testWidgets('a picker opened from the button is the board\'s, for Escape', (
    tester,
  ) async {
    final board = PopupCoordinator.instance.open(
      owner: Object(),
      onDismiss: () {},
    );
    addTearDown(() => PopupCoordinator.instance.close(board));
    await pump(tester, [_item('a', TodoColumn.inbox)], board: board);
    await openEditor(tester, 'Card a');

    await tester.tap(find.byType(SettingsDatePickerButton));
    await tester.pumpAndSettle();
    final card = find.byType(SettingsDatePickerCard);
    expect(card, findsOneWidget);
    // Opening it spared the board it opened over.
    expect(board.closing, isFalse);
    final picker = PopupCoordinator.instance.openHandles.last;
    expect(picker.parent, board);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text('Edit item'), findsOneWidget);
    expect(PopupCoordinator.instance.openHandles, isNot(contains(picker)));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Edit item'), findsNothing);
    expect(closing.value, isFalse);
  });

  testWidgets('a date picker closes as the board starts its exit', (
    tester,
  ) async {
    final board = PopupCoordinator.instance.open(
      owner: Object(),
      onDismiss: () {},
    );
    addTearDown(() => PopupCoordinator.instance.close(board));
    await pump(tester, [_item('a', TodoColumn.inbox)], board: board);
    var pickerDismissed = 0;
    final picker = PopupCoordinator.instance.open(
      owner: Object(),
      parent: board,
      onDismiss: () => pickerDismissed++,
    );
    addTearDown(() => PopupCoordinator.instance.close(picker));

    // The bar button's way: the notifier, not the coordinator.
    closing.value = true;
    await tester.pump();
    expect(pickerDismissed, 1);
    expect(board.closing, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('becoming the visible tab hands the search the keyboard', (
    tester,
  ) async {
    await pump(tester, [_item('a', TodoColumn.inbox)], active: false);
    // The overview takes the keyboard back when the user leaves the tab.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('todo search'),
    );
    await pump(tester, [_item('a', TodoColumn.inbox)]);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');
  });

  testWidgets('the editor opens with its title focused, not the search', (
    tester,
  ) async {
    await pump(tester, [_item('a', TodoColumn.inbox)]);
    await openEditor(tester, 'Card a');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo title');
    await tester.enterText(
      find
          .descendant(
            of: find.byType(SettingsTextField),
            matching: find.byType(EditableText),
          )
          .first,
      'Renamed',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // Back on the open card, renamed.
    expect(openCard, findsOneWidget);
    expect(find.text('Renamed'), findsOneWidget);

    // The keyboard is the board's, not left in the editor that went away, so
    // Escape closes the card and then the board.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo board');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(openCard, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closing.value, isTrue);
  });

  testWidgets(
    'Tab walks the editor\'s fields and stays in the editor',
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    (tester) async {
      await pump(tester, []);
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w.runtimeType.toString() == 'SettingsIconButton',
            )
            .first,
      );
      await tester.pumpAndSettle();
      // Repeating, so the form has all five of its fields.
      await tester.tap(find.byType(SettingsToggle));
      await tester.pumpAndSettle();

      final fields = find.descendant(
        of: find.byType(SettingsTextField),
        matching: find.byType(EditableText),
      );
      expect(fields, findsNWidgets(5));
      int focused() => [
        for (var i = 0; i < 5; i++)
          tester.widget<EditableText>(fields.at(i)).focusNode.hasPrimaryFocus,
      ].indexOf(true);
      Future<void> tab({bool shift = false}) async {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      }

      // Title, details, due, every, starting — then round to the title
      // again, never out to the board's search behind the scrim.
      expect(focused(), 0);
      for (final next in [1, 2, 3, 4, 0]) {
        await tab();
        expect(focused(), next);
      }
      await tab(shift: true);
      expect(focused(), 4);

      // Tab moves the focus rather than typing into the field it leaves.
      await tab(shift: true);
      await tab(shift: true);
      await tab(shift: true);
      expect(focused(), 1);
      expect(tester.widget<EditableText>(fields.at(1)).controller.text, '');
    },
  );

  Future<void> rightClick(WidgetTester tester, Finder finder) async {
    final gesture = await tester.startGesture(
      tester.getCenter(finder),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a card\'s right-click menu copies its title or description', (
    tester,
  ) async {
    final copied = <String>[];
    final store = await pump(
      tester,
      [
        _item(
          'a',
          TodoColumn.inbox,
        ).copyWith(title: '  Ship it  ', body: 'Line one\nLine two\n'),
      ],
      copy: (text) async {
        copied.add(text);
        return MoonswingCopyResult.copied;
      },
    );
    await rightClick(tester, find.text('Ship it'));
    expect(find.text('Copy title'), findsOneWidget);
    expect(find.text('Copy description'), findsOneWidget);
    // A right click opens the menu, never the card, and does not pick it up.
    expect(openCard, findsNothing);
    expect(store.item('a')!.column, TodoColumn.inbox);

    await tester.tap(find.text('Copy title'));
    await tester.pumpAndSettle();
    expect(copied, ['Ship it']);
    expect(find.text('Copy title'), findsNothing);
    expect(openCard, findsNothing);

    await rightClick(tester, find.text('Ship it'));
    await tester.tap(find.text('Copy description'));
    await tester.pumpAndSettle();
    expect(copied, ['Ship it', 'Line one\nLine two']);
    expect(find.text('Nothing was copied'), findsNothing);
  });

  /// Right-clicks at [at], a global position.
  Future<void> rightClickAt(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// The middle of [part] of the rich text [text], inside [within] if given.
  Offset partOf(String text, String part, {Finder? within}) {
    final whole = find.text(text, findRichText: true);
    return centreOf(
      find.textRange.ofSubstring(
        part,
        descendentOf: within == null
            ? whole
            : find.descendant(of: within, matching: whole),
      ),
    );
  }

  testWidgets(
    'a right click on a link offers to copy its address',
    // A right click in an open card's text is Linux's, as below.
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    (tester) async {
      final copied = <String>[];
      final opened = <String>[];
      await pump(
        tester,
        [
          TodoItem(
            id: 'a',
            title: 'Read https://example.com/title',
            body: 'Notes at www.example.org/notes.',
            column: TodoColumn.inbox,
            created: DateTime(2026, 9, 20, 10),
          ),
        ],
        onOpenLink: opened.add,
        copy: (text) async {
          copied.add(text);
          return MoonswingCopyResult.copied;
        },
      );
      const title = 'Read https://example.com/title';
      const body = 'Notes at www.example.org/notes.';

      // On the link: the card's menu, with the link's copy first.
      await rightClickAt(tester, partOf(title, 'https://example.com/title'));
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Copy title'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Copy link')).dy,
        lessThan(tester.getTopLeft(find.text('Copy title')).dy),
      );
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(copied, ['https://example.com/title']);
      expect(find.text('Copy link'), findsNothing);
      expect(opened, isEmpty);
      expect(openCard, findsNothing);

      // The address copied is the one a click opens.
      await rightClickAt(tester, partOf(body, 'www.example.org/notes'));
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(copied.last, 'https://www.example.org/notes');

      // Off the link, the card's menu as it was.
      await rightClickAt(tester, partOf(title, 'Read'));
      expect(find.text('Copy title'), findsOneWidget);
      expect(find.text('Copy link'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Copy title'), findsNothing);

      // An open card's links offer it too.
      await tester.tapAt(partOf(title, 'Read'));
      await tester.pumpAndSettle();
      expect(openCard, findsOneWidget);
      await rightClickAt(
        tester,
        partOf(title, 'https://example.com/title', within: openCard),
      );
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(copied.last, 'https://example.com/title');
      expect(opened, isEmpty);
    },
  );

  testWidgets('a right click on a GitHub chip copies its address', (
    tester,
  ) async {
    final tokens = Directory.systemTemp.createTempSync('todo-github-');
    addTearDown(() => tokens.deleteSync(recursive: true));
    final client = FakeGithubClient()
      ..issues['o/r/12'] = const GithubIssue(
        number: 12,
        title: 'Fix the thing',
        state: GithubIssueState.open,
        isPullRequest: true,
      );
    final account = GithubAccountStore.forTesting(
      client: client,
      tokens: GithubTokenStore(directory: tokens.path),
    )..seed();
    addTearDown(account.dispose);
    final links = GithubLinkStore.forTesting(account: account);
    addTearDown(links.dispose);
    const url = 'https://github.com/o/r/pull/12';
    final copied = <String>[];
    final opened = <String>[];
    final store = await pump(
      tester,
      [
        TodoItem(
          id: 'a',
          title: 'Review $url',
          body: '',
          column: TodoColumn.inProgress,
          created: DateTime(2026, 9, 20, 10),
        ),
      ],
      inMemory: true,
      onOpenLink: opened.add,
      githubLinks: links,
      copy: (text) async {
        copied.add(text);
        return MoonswingCopyResult.copied;
      },
    );
    final chip = find.text('Fix the thing #12', findRichText: true);

    // On a card: the card's menu, with the chip's address to copy.
    await rightClick(tester, chip);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Copy title'), findsOneWidget);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, [url]);
    expect(opened, isEmpty);
    expect(openCard, findsNothing);

    // In an announcement: a menu of the link alone.
    await tester.tap(find.text('Announcements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    expect(store.standups, hasLength(1));
    await rightClick(tester, chip);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Copy title'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    // Escape closes the menu, and leaves the page where it is.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Copy link'), findsNothing);
    expect(find.text('New summary'), findsOneWidget);

    await rightClick(tester, chip);
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, [url, url]);
    expect(opened, isEmpty);

    // Signed out, the address is underlined text, and still copies.
    account.seed(stage: GithubAuthStage.signedOut);
    await tester.pumpAndSettle();
    await rightClickAt(
      tester,
      centreOf(
        find.textRange.ofSubstring(
          url,
          descendentOf: find.byType(SelectableRegion),
        ),
      ),
    );
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, [url, url, url]);

    // Off a link, a right click in an announcement opens nothing.
    await rightClick(
      tester,
      find.textContaining('In progress', findRichText: true).first,
    );
    expect(find.text('Copy link'), findsNothing);
  });

  testWidgets(
    'a card\'s right-click menu deletes it, once asked',
    // A right click in an open card's text is Linux's: it shows no
    // selection toolbar there, as it does on a phone.
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    (tester) async {
      final store = await pump(tester, [
        _item('a', TodoColumn.inbox),
        _item('b', TodoColumn.inbox),
      ]);
      await rightClick(tester, find.text('Card a'));
      expect(findGlyph(ShellGlyph.trash), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      // The menu goes, and the question is asked first.
      expect(find.text('Copy title'), findsNothing);
      final confirm = find.byType(SettingsConfirmCard);
      expect(confirm, findsOneWidget);
      expect(store.item('a'), isNotNull);

      await tester.tap(
        find.descendant(of: confirm, matching: find.text('Delete')),
      );
      await tester.pumpAndSettle();
      expect(store.item('a'), isNull);
      expect(store.item('b'), isNotNull);

      // An open card has the same menu, its text's selection notwithstanding.
      await tester.tap(find.text('Card b'));
      await tester.pumpAndSettle();
      await rightClick(
        tester,
        find.descendant(of: openCard, matching: find.text('Body of b')),
      );
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(SettingsConfirmCard),
          matching: find.text('Delete'),
        ),
      );
      await tester.pumpAndSettle();
      expect(store.item('b'), isNull);
      expect(openCard, findsNothing);
    },
  );

  testWidgets('a card menu closes on a click elsewhere or Escape', (
    tester,
  ) async {
    final copied = <String>[];
    await pump(
      tester,
      // A column clear of the menu, which opens over the one beside it.
      [_item('a', TodoColumn.inbox), _item('b', TodoColumn.inProgress)],
      copy: (text) async {
        copied.add(text);
        return MoonswingCopyResult.copied;
      },
    );
    await rightClick(tester, find.text('Card a'));
    expect(find.text('Copy title'), findsOneWidget);
    // The click that closes the menu does nothing else: not open the card
    // under it.
    await tester.tap(find.text('Card b'));
    await tester.pumpAndSettle();
    expect(find.text('Copy title'), findsNothing);
    expect(openCard, findsNothing);

    await rightClick(tester, find.text('Card a'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Copy title'), findsNothing);
    expect(closing.value, isFalse);
    expect(copied, isEmpty);
  });

  testWidgets('a card with no description cannot copy one', (tester) async {
    final copied = <String>[];
    await pump(
      tester,
      [_item('a', TodoColumn.inbox).copyWith(body: '  ')],
      copy: (text) async {
        copied.add(text);
        return MoonswingCopyResult.copied;
      },
    );
    await rightClick(tester, find.text('Card a'));
    await tester.tap(find.text('Copy description'));
    await tester.pumpAndSettle();
    expect(copied, isEmpty);
  });

  testWidgets('a copy that did not reach the clipboard says why', (
    tester,
  ) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox),
    ], copy: (_) async => MoonswingCopyResult.unavailable);
    await rightClick(tester, find.text('Card a'));
    await tester.tap(find.text('Copy title'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing was copied'), findsOneWidget);
    expect(find.textContaining(kClipboardPackage), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing was copied'), findsNothing);
  });

  testWidgets('the board says where its backup is, and opens Backups', (
    tester,
  ) async {
    final store = await pump(tester, [_item('a', TodoColumn.inbox)]);
    final footer = find.textContaining('Backed up to ');
    expect(footer, findsOneWidget);
    final path = displayPath(store.backupPath);
    expect(tester.widget<Text>(footer).data, contains(path));

    await tester.tap(find.text('Backups…'));
    await tester.pumpAndSettle();
    expect(find.text('Backup file'), findsOneWidget);
    expect(find.text(path), findsOneWidget);
    expect(find.text('Keep a copy somewhere else'), findsOneWidget);
    expect(find.textContaining('git init'), findsOneWidget);
    // A page beside the board, in its place.
    expect(find.text('Card a'), findsNothing);

    // Escape goes back to the board before it closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Backup file'), findsNothing);
    expect(find.text('Card a'), findsOneWidget);
    expect(closing.value, isFalse);

    // The sidebar opens the same page.
    await tester.tap(find.text('Backups'));
    await tester.pumpAndSettle();
    expect(find.text('Backup file'), findsOneWidget);
  });

  testWidgets('Backups offers a task list, and sends the user to sign in', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, const [], onOpenAccounts: () => opened++);
    await tester.tap(find.text('Backups…'));
    await tester.pumpAndSettle();
    expect(find.text('Task list'), findsOneWidget);
    expect(find.text('No CalDAV server is signed in to.'), findsOneWidget);
    await tester.tap(find.text('Set up in Settings…'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    // The overview switches to Settings in place: nothing closes.
    expect(closing.value, isFalse);
  });

  testWidgets('a linked board says so, and why a sync did not get through', (
    tester,
  ) async {
    late TodoCalDavSync sync;
    final store = await pump(tester, const [], withSync: (s) => sync = s);
    await tester.runAsync(
      () => store.linkRemote(
        const TodoRemoteLink(url: 'https://dav.example.com/t/', name: 'Home'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('synced with Home'), findsOneWidget);

    await tester.tap(find.text('Backups…'));
    await tester.pumpAndSettle();
    expect(find.text('Not synced yet.'), findsOneWidget);
    await tester.tap(find.text('Sync now'));
    await tester.pumpAndSettle();
    expect(sync.error, contains('Settings › Accounts'));
    expect(find.textContaining('Not signed in'), findsOneWidget);
    // And the board's footer says so, back on the board.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('Home could not be synced'), findsOneWidget);
  });

  testWidgets('the announcements take a summary since the last one', (
    tester,
  ) async {
    final store = await pump(tester, [
      _item(
        'done',
        TodoColumn.finished,
        history: [TodoMove(from: null, to: TodoColumn.finished, at: now)],
      ),
      _item('doing', TodoColumn.inProgress),
      _item('next', TodoColumn.todo),
    ]);
    final button = find.text('Announcements');
    // Opening the page takes nothing; its own button does.
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('New summary'), findsOneWidget);
    expect(store.standups, isEmpty);
    expect(store.lastStandup, isNull);
    expect(find.textContaining('No summaries yet'), findsOneWidget);
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    final report = standupText(tester);
    expect(report, startsWith('Done:\n• Card done'));
    expect(report, contains('In progress:\n• Card doing'));
    expect(report, contains('To do:\n• Card next'));
    expect(store.lastStandup, now);
    // Copying is selecting; there is no button for it, nor for forgetting one.
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Invalidate'), findsNothing);

    // Escape goes back to the board before it closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('New summary'), findsNothing);
    expect(find.text('Card next'), findsOneWidget);
    expect(closing.value, isFalse);

    // Reopening shows the kept summary without taking another.
    now = now.add(const Duration(hours: 1));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(store.standups, hasLength(1));
    expect(standupText(tester), contains('Done:\n• Card done'));

    // The next one counts from the first: nothing new has been finished.
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    expect(standupText(tester), contains('Done:\n• Nothing finished'));

    // Both are listed; picking the older one shows it.
    expect(store.standups, hasLength(2));
    expect(find.text('Latest'), findsOneWidget);
    await tester.tap(find.text('Today at 12:00'));
    await tester.pumpAndSettle();
    expect(standupText(tester), contains('Done:\n• Card done'));
  });

  testWidgets('a summary is selected and copied in place, its links live', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = TodoStore.forTesting(
      items: [
        _item(
          'doing',
          TodoColumn.inProgress,
        ).copyWith(title: 'Review https://example.com/pr/1 today'),
      ],
      now: () => now,
      inMemory: true,
    );
    addTearDown(store.dispose);
    final copied = <String>[];
    var result = MoonswingCopyResult.copied;
    final opened = <String>[];
    await tester.pumpWidget(
      ThemeScope(
        theme: const ThemeConfig(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (context) => TodoAnnouncementsView(
                  store: store,
                  onOpenLink: opened.add,
                  copy: (text) async {
                    copied.add(text);
                    return result;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('New summary'));
    await tester.pumpAndSettle();
    final report = standupText(tester);
    expect(report, contains('• Review https://example.com/pr/1 today'));

    // A click on the address opens it.
    final link = find.textRange.ofSubstring(
      'https://example.com/pr/1',
      descendentOf: find.byType(SelectableRegion),
    );
    await tester.tapAt(centreOf(link), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(opened, ['https://example.com/pr/1']);

    // A drag selects; Ctrl+C hands the selection to the clipboard helper.
    final word = find.textRange.ofSubstring(
      'In progress',
      descendentOf: find.byType(SelectableRegion),
    );
    final range = word.evaluate().single;
    final boxes = range.renderObject.getBoxesForSelection(
      TextSelection(
        baseOffset: range.textRange.start,
        extentOffset: range.textRange.end,
      ),
    );
    final from = range.renderObject.localToGlobal(
      boxes.first.toRect().centerLeft + const Offset(1, 0),
    );
    final to = range.renderObject.localToGlobal(
      boxes.last.toRect().centerRight,
    );
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await sendCtrl(tester, LogicalKeyboardKey.keyC);
    expect(copied, ['In progress']);

    // Ctrl+A takes all of it.
    await sendCtrl(tester, LogicalKeyboardKey.keyA);
    await sendCtrl(tester, LogicalKeyboardKey.keyC);
    expect(copied.last, report);

    expect(find.textContaining('wl-clipboard'), findsNothing);

    // A copy that fails says why.
    result = MoonswingCopyResult.unavailable;
    await sendCtrl(tester, LogicalKeyboardKey.keyC);
    expect(find.text('Install wl-clipboard to copy it.'), findsOneWidget);
  });

  Finder searchField() => find.byType(EditableText).first;

  testWidgets('searching filters every column down to the matches', (
    tester,
  ) async {
    await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.todo).copyWith(title: 'Fix the Bluetooth bug'),
      _item('c', TodoColumn.finished),
    ], inMemory: true);
    expect(find.text('Card a'), findsOneWidget);

    // The middle of a word, in the wrong case.
    await tester.enterText(searchField(), 'LUETOO');
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);
    expect(find.text('Fix the Bluetooth bug'), findsOneWidget);
    expect(find.text('Card c'), findsNothing);
    expect(find.text('1 match'), findsOneWidget);
    expect(
      find.text('No matches'),
      findsNWidgets(TodoColumn.values.length - 1),
    );

    // Every body says "Body of".
    await tester.enterText(searchField(), 'ody of');
    await tester.pumpAndSettle();
    expect(find.text('3 matches'), findsOneWidget);

    await tester.enterText(searchField(), 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Fix the Bluetooth bug'), findsNothing);
    // Every column, and the count in the header.
    expect(
      find.text('No matches'),
      findsNWidgets(TodoColumn.values.length + 1),
    );
  });

  testWidgets('a card edited while searching joins the results', (
    tester,
  ) async {
    final store = await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.inbox),
    ], inMemory: true);
    await tester.enterText(searchField(), 'dentist');
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);

    store.update(
      'a',
      title: 'Card a',
      body: 'Ring the dentist',
      column: TodoColumn.inbox,
      due: null,
      recurrence: null,
    );
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    expect(find.text('Card b'), findsNothing);
  });

  testWidgets('Escape clears the search before it closes the board', (
    tester,
  ) async {
    await pump(tester, [_item('a', TodoColumn.inbox)]);
    await tester.enterText(searchField(), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    expect(closing.value, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closing.value, isTrue);
  });

  testWidgets('in the overview, the search is the header\'s and the board\'s', (
    tester,
  ) async {
    final search = TodoSearchController();
    addTearDown(search.dispose);
    await pump(tester, [
      _item('a', TodoColumn.inbox),
      _item('b', TodoColumn.todo).copyWith(title: 'Fix the Bluetooth bug'),
    ], searchController: search);
    // One field, in the header: the board has no search row of its own.
    expect(find.byType(EditableText), findsOneWidget);
    final field = find.descendant(
      of: find.byType(TodoHeaderSearch),
      matching: find.byType(EditableText),
    );
    expect(field, findsOneWidget);
    // Handed the keyboard, as the board's own field was.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');

    await tester.enterText(field, 'luetoo');
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);
    expect(find.text('Fix the Bluetooth bug'), findsOneWidget);
    // The count is in the field.
    expect(
      find.descendant(
        of: find.byType(TodoHeaderSearch),
        matching: find.text('1 match'),
      ),
      findsOneWidget,
    );

    // The clear button empties it and shows every card.
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is SettingsIconButton && w.tooltip == 'Clear the search',
      ),
    );
    await tester.pumpAndSettle();
    expect(search.text.text, isEmpty);
    expect(find.text('Card a'), findsOneWidget);
    expect(search.matches.value, isNull);

    // Escape from the field is the board's: the search first, then the board.
    await tester.enterText(field, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
    expect(closing.value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(closing.value, isTrue);
    expect(escapesPast, 0);

    // Ctrl+F from the board puts the keyboard back in the header's field.
    await tester.tap(find.text('Card a'));
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('todo search'),
    );
    await sendCtrl(tester, LogicalKeyboardKey.keyF);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo search');
  });

  testWidgets('overdue cards sit at the top of an open column', (tester) async {
    await pump(tester, [
      _item('a', TodoColumn.todo),
      _item('b', TodoColumn.todo, due: DateTime(2026, 9, 22)),
    ]);
    expect(
      tester.getTopLeft(find.text('Card b')).dy,
      lessThan(tester.getTopLeft(find.text('Card a')).dy),
    );
  });

  testWidgets('Finished folds earlier days away; a click opens one', (
    tester,
  ) async {
    TodoItem finished(String id, DateTime at) => _item(
      id,
      TodoColumn.finished,
      history: [TodoMove(from: null, to: TodoColumn.finished, at: at)],
    );
    await pump(tester, [
      finished('today', DateTime(2026, 9, 24, 9)),
      finished('yesterday', DateTime(2026, 9, 23, 9)),
      finished('older', DateTime(2026, 9, 20, 9)),
    ]);
    expect(find.text('Card today'), findsOneWidget);
    expect(find.text('Card yesterday'), findsNothing);
    expect(find.text('Card older'), findsNothing);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('20 Sep 2026'), findsOneWidget);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    expect(find.text('Card yesterday'), findsOneWidget);
    expect(find.text('Card older'), findsNothing);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    expect(find.text('Card yesterday'), findsNothing);
  });

  testWidgets('Abandoned folds every day, today too', (tester) async {
    await pump(tester, [
      _item(
        'a',
        TodoColumn.abandoned,
        history: [
          TodoMove(
            from: null,
            to: TodoColumn.abandoned,
            at: DateTime(2026, 9, 24, 9),
          ),
        ],
      ),
    ]);
    expect(find.text('Card a'), findsNothing);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Card a'), findsOneWidget);
  });

  testWidgets('a search opens the folded day holding a match', (tester) async {
    await pump(tester, [
      _item('a', TodoColumn.finished).copyWith(title: 'Renew passport'),
      _item('b', TodoColumn.finished),
    ], inMemory: true);
    expect(find.text('Renew passport'), findsNothing);

    // Closed by hand first: a search still opens it.
    await tester.tap(find.text('20 Sep 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20 Sep 2026'));
    await tester.pumpAndSettle();

    await tester.enterText(searchField(), 'passport');
    await tester.pumpAndSettle();
    expect(find.text('Renew passport'), findsOneWidget);
    expect(find.text('Card b'), findsNothing);

    await tester.enterText(searchField(), '');
    await tester.pumpAndSettle();
    expect(find.text('Renew passport'), findsNothing);
  });

  testWidgets('a repeating item shows when its next copy comes', (
    tester,
  ) async {
    final store = await pump(tester, [_item('a', TodoColumn.todo)]);
    await openEditor(tester, 'Card a');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'SettingsToggle',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('The next one is on'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final rule = store.item('a')!.recurrence!;
    expect(rule.every, 1);
    expect(rule.unit, RecurrenceUnit.weeks);
    // The card being edited stands for today; the first copy is a week out.
    expect(rule.next, DateTime(2026, 10, 1));
  });

  testWidgets('the bar button asks for the board on its own output', (
    tester,
  ) async {
    final controller = SettingsController.forTesting();
    addTearDown(controller.dispose);
    final store = TodoStore.forTesting(
      items: [_item('a', TodoColumn.todo, due: DateTime(2026, 9, 23))],
      now: () => now,
    );
    addTearDown(store.dispose);
    await tester.pumpWidget(
      ThemeScope(
        theme: const ThemeConfig(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: TodoButton(controller: controller, store: store),
          ),
        ),
      ),
    );
    // One overdue item.
    expect(find.text('1'), findsOneWidget);
    var signals = 0;
    controller.addListener(() => signals++);
    await tester.tap(find.byType(TodoButton));
    expect(signals, 1);
    expect(controller.pendingToggle, OverviewTab.todo);
    // No DisplayScope above it: the root falls back to the focused output.
    expect(controller.output, isNull);
  });
}
