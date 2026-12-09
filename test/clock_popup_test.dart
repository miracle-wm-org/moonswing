import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mooncal/calendar/time_zones.dart';
import 'package:mooncal/clock/minute_clock_store.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/timers/timer_sound.dart';

import 'package:moonswing/clock/clock_popup.dart';
import 'package:moonswing/modules/clock.dart';
import 'package:moonswing/moonswing_apps.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing/timers/timer_store.dart';
import 'package:moonswing/timers/timer_widgets.dart';

import 'glyph_finder.dart';

// A Monday afternoon. November 2026 begins on a Sunday.
final _monday = DateTime(2026, 11, 2, 14, 5);

TodoItem _card(
  String id,
  String title, {
  TodoColumn column = TodoColumn.todo,
  DateTime? due,
  TodoExternal? external,
}) => TodoItem(
  id: id,
  title: title,
  body: '',
  column: column,
  created: DateTime(2026, 10, 1),
  due: due,
  external: external,
);

class _Popup {
  _Popup(this.tester);

  final WidgetTester tester;
  DateTime now = _monday;
  final List<MoonswingApp> opened = [];
  int closed = 0;

  late final MinuteClockStore clock = MinuteClockStore.forTesting(
    clock: () => now,
  );
  late final TimersStore timers = TimersStore.forTesting(now: () => now);
  late TodoStore todos;

  Future<void> pump({
    List<TodoItem> cards = const [],
    CalendarConfig calendar = const CalendarConfig(),
    ClockConfig config = const ClockConfig(),
    Map<String, Duration> offsets = const {},
    TodoStore? board,
  }) async {
    todos = board ?? TodoStore.forTesting(items: cards, now: () => now);
    final sound = TimerSoundStore.forTesting();
    addTearDown(() {
      clock.dispose();
      timers.dispose();
      todos.dispose();
      sound.dispose();
    });
    await tester.pumpWidget(
      ThemeScope(
        theme: const ThemeConfig(),
        child: Align(
          alignment: Alignment.topLeft,
          // The width `openBarPopup` pins the card to.
          child: SizedBox(
            width: kClockPopupWidth,
            child: ClockPopup(
              onClose: () => closed++,
              config: config,
              timers: timers,
              todos: todos,
              clock: clock,
              // The frozen clock's zones: a zone's time is [now] plus its
              // offset, whatever zone the test machine is in.
              zones: FixedClockSource(now: now, offsets: offsets),
              calendar: calendar,
              timerSound: sound,
              onOpenApp: opened.add,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Unmounts the popup: its minute-clock lease is a real timer, which must
  /// not outlive the test.
  Future<void> close() => tester.pumpWidget(const SizedBox());

  /// The month grid's text, in order: the title, seven initials, 42 days.
  List<String> get calendarText => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(MiniCalendar),
        matching: find.byType(Text),
      ),
    ))
      text.data ?? '',
  ];
}

void main() {
  group('the card', () {
    testWidgets('is one fixed box, however much it holds', (tester) async {
      final popup = _Popup(tester);
      await popup.pump();
      final empty = tester.getSize(find.byType(PopupCard));
      expect(empty.width, kClockPopupWidth);
      await popup.close();

      final busy = _Popup(tester);
      for (var i = 0; i < 6; i++) {
        busy.timers.startStopwatch();
      }
      await busy.pump(
        cards: [
          for (var i = 0; i < 30; i++)
            _card('c$i', 'Card $i', due: DateTime(2026, 11, 2)),
        ],
        calendar: CalendarConfig(
          worldClocks: [
            for (var i = 0; i < 12; i++) WorldClock(zone: 'Zone/Place_$i'),
          ],
        ),
      );
      expect(tester.getSize(find.byType(PopupCard)), empty);
      expect(tester.takeException(), isNull);
      await busy.close();
    });

    testWidgets('shows the time and the date, in the clock\'s hour format', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      expect(find.text('14:05'), findsOneWidget);
      expect(find.text('Monday, November 2'), findsOneWidget);
      await popup.close();

      final twelve = _Popup(tester);
      await twelve.pump(
        config: const ClockConfig(hourFormat: ClockHourFormat.h12),
      );
      expect(find.text('2:05 PM'), findsOneWidget);
      await twelve.close();
    });

    testWidgets('follows the minute, and wakes for nothing else', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      expect(popup.clock.leaseCount, 1);
      // Nothing is counting, so nothing ticks: no frame is scheduled.
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);

      popup.now = DateTime(2026, 11, 2, 14, 6);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('14:06'), findsOneWidget);

      await popup.close();
      expect(popup.clock.leaseCount, 0);
    });

    testWidgets('Escape closes it', (tester) async {
      final popup = _Popup(tester);
      await popup.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(popup.closed, 1);
      await popup.close();
    });
  });

  group('the month', () {
    testWidgets('is today\'s, with today marked and no events', (tester) async {
      final popup = _Popup(tester);
      await popup.pump(
        cards: [_card('a', 'Dentist', due: DateTime(2026, 11, 12))],
      );
      final text = popup.calendarText;
      expect(text.first, 'November 2026');
      expect(text, hasLength(1 + 7 + 42));
      // A day is its number and nothing else: the card due on the 12th is
      // not on the grid.
      expect(
        find.descendant(
          of: find.byType(MiniCalendar),
          matching: find.text('Dentist'),
        ),
        findsNothing,
      );
      // Sunday first by default, and November 2026 begins on one.
      expect(text.sublist(1, 8), ['S', 'M', 'T', 'W', 'T', 'F', 'S']);
      expect(text[8], '1');

      // Today is the one filled cell.
      final marked = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(MiniCalendar),
              matching: find.byType(Container),
            ),
          )
          .where((c) => c.decoration != null)
          .toList();
      expect(marked, hasLength(1));
      expect(
        (marked.single.decoration! as BoxDecoration).color,
        const ThemeConfig().accent,
      );
      await popup.close();
    });

    testWidgets('starts its weeks where [calendar] says', (tester) async {
      final popup = _Popup(tester);
      await popup.pump(
        calendar: const CalendarConfig(weekStart: DateTime.monday),
      );
      final text = popup.calendarText;
      expect(text.sublist(1, 8), ['M', 'T', 'W', 'T', 'F', 'S', 'S']);
      // The week holding Sunday the 1st began on Monday 26 October.
      expect(text[8], '26');
      await popup.close();
    });

    testWidgets('pages by its arrows and comes back by its title', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      final before = tester.getSize(find.byType(MiniCalendar));

      await tester.tap(findGlyph(ShellGlyph.chevronRight));
      await tester.pump();
      await tester.tap(findGlyph(ShellGlyph.chevronRight));
      await tester.pump();
      expect(popup.calendarText.first, 'January 2027');
      // Six weeks always, so paging moves nothing under it.
      expect(tester.getSize(find.byType(MiniCalendar)), before);

      await tester.tap(find.text('January 2027'));
      await tester.pump();
      expect(popup.calendarText.first, 'November 2026');

      await tester.tap(findGlyph(ShellGlyph.chevronLeft));
      await tester.pump();
      expect(popup.calendarText.first, 'October 2026');
      await popup.close();
    });

    testWidgets('left open over the end of a month, is still this month', (
      tester,
    ) async {
      final popup = _Popup(tester)..now = DateTime(2026, 11, 30, 23, 59);
      await popup.pump();
      expect(popup.calendarText.first, 'November 2026');
      popup.now = DateTime(2026, 12, 1, 0, 0);
      await tester.pump(const Duration(minutes: 1));
      expect(popup.calendarText.first, 'December 2026');
      await popup.close();
    });

    testWidgets('the Calendar button opens Mooncal and closes the popup', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      await tester.tap(find.text('Calendar'));
      expect(popup.opened, [MoonswingApp.mooncal]);
      expect(popup.closed, 1);
      await popup.close();
    });
  });

  group('the world clocks', () {
    testWidgets('show every added zone\'s time, offset and day', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump(
        calendar: const CalendarConfig(
          worldClocks: [
            WorldClock(zone: 'Europe/London'),
            WorldClock(zone: 'Asia/Tokyo', label: 'Head office'),
            WorldClock(zone: 'Pacific/Kiritimati'),
            WorldClock(zone: 'America/Los_Angeles'),
          ],
        ),
        offsets: const {
          'Europe/London': Duration.zero,
          'Asia/Tokyo': Duration(hours: 9),
          'Pacific/Kiritimati': Duration(hours: 14),
          'America/Los_Angeles': Duration(hours: -15),
        },
      );
      expect(tester.widgetList(find.byType(WorldClockRow)), hasLength(4));
      Finder inRow(String label, String text) => find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(WorldClockRow),
        ),
        matching: find.text(text),
      );
      // The zone's city, humanised, unless it was renamed.
      expect(inRow('London', 'UTC'), findsOneWidget);
      expect(inRow('Head office', 'UTC+9'), findsOneWidget);
      expect(inRow('Head office', '23:05'), findsOneWidget);
      // Already tomorrow there, and still yesterday here.
      expect(inRow('Kiritimati', '04:05'), findsOneWidget);
      expect(inRow('Kiritimati', '+1d'), findsOneWidget);
      expect(inRow('Los Angeles', '23:05'), findsOneWidget);
      expect(inRow('Los Angeles', '-1d'), findsOneWidget);
      await popup.close();
    });

    testWidgets('a zone the database does not know is a row that says so', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump(
        calendar: const CalendarConfig(
          worldClocks: [WorldClock(zone: 'Mars/Olympus_Mons')],
        ),
      );
      expect(find.text('Olympus Mons'), findsOneWidget);
      expect(find.text('Unknown time zone'), findsOneWidget);
      await popup.close();
    });

    testWidgets('with none added, says where they are added', (tester) async {
      final popup = _Popup(tester);
      await popup.pump();
      expect(find.byType(WorldClockRow), findsNothing);
      expect(find.textContaining('Add time zones'), findsOneWidget);
      await popup.close();
    });
  });

  group('today', () {
    testWidgets('lists what is due, meetings first, and counts it', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump(
        cards: [
          _card('later', 'Next week', due: DateTime(2026, 11, 9)),
          _card('today', 'Water the plants', due: DateTime(2026, 11, 2)),
          _card('late', 'File the report', due: DateTime(2026, 10, 30)),
          _card(
            'meet',
            'Standup',
            external: TodoExternal(
              source: TodoExternal.googleCalendar,
              key: 'primary/1',
              title: 'Standup',
              start: DateTime(2026, 11, 2, 16),
              end: DateTime(2026, 11, 2, 16, 30),
            ),
          ),
          _card(
            'done',
            'Already done',
            column: TodoColumn.finished,
            due: DateTime(2026, 11, 2),
          ),
        ],
      );
      final titles = [
        for (final row in tester.widgetList<TodayTodoRow>(
          find.byType(TodayTodoRow),
        ))
          row.todo.item.title,
      ];
      expect(titles, ['Standup', 'File the report', 'Water the plants']);
      expect(find.text('16:00 – 16:30'), findsOneWidget);
      expect(find.text('Due Oct 30'), findsOneWidget);
      // The count beside the heading — a "3" that is not a day of the month.
      expect(
        find.text('3').evaluate().length -
            find
                .descendant(
                  of: find.byType(MiniCalendar),
                  matching: find.text('3'),
                )
                .evaluate()
                .length,
        1,
      );
      expect(find.text('Next week'), findsNothing);
      expect(find.text('Already done'), findsNothing);
      await popup.close();
    });

    testWidgets('a card is finished from its row', (tester) async {
      final popup = _Popup(tester);
      await popup.pump(
        cards: [
          _card('a', 'Water the plants', due: DateTime(2026, 11, 2)),
          _card('b', 'File the report', due: DateTime(2026, 11, 2)),
        ],
      );
      final check = find.descendant(
        of: find.ancestor(
          of: find.text('Water the plants'),
          matching: find.byType(TodayTodoRow),
        ),
        matching: findGlyph(ShellGlyph.circle),
      );
      // The corner of its box, not the glyph: the whole button answers.
      final box = tester.getRect(check);
      await tester.tapAt(box.topLeft - const Offset(4, 4));
      await tester.pump();

      expect(popup.todos.item('a')!.column, TodoColumn.finished);
      expect(popup.todos.item('b')!.column, TodoColumn.todo);
      expect(find.text('Water the plants'), findsNothing);
      expect(find.text('File the report'), findsOneWidget);
      await popup.close();
    });

    testWidgets('with nothing due, says so', (tester) async {
      final popup = _Popup(tester);
      await popup.pump(cards: [_card('a', 'Someday')]);
      expect(find.text('Nothing due today.'), findsOneWidget);
      expect(find.byType(TodayTodoRow), findsNothing);
      await popup.close();
    });

    testWidgets('before the board has been read, says that instead', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump(board: TodoStore.forTesting(now: () => _monday));
      expect(find.text('Reading the board…'), findsOneWidget);
      expect(find.text('Nothing due today.'), findsNothing);
      await popup.close();
    });

    testWidgets('the Board button opens Moonkan and closes the popup', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      await tester.tap(find.text('Board'));
      expect(popup.opened, [MoonswingApp.moonkan]);
      expect(popup.closed, 1);
      await popup.close();
    });
  });

  group('timers and stopwatches', () {
    testWidgets('a stopwatch is started, paused and removed in place', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      expect(find.textContaining('No timers'), findsOneWidget);

      await tester.tap(find.text('Stopwatch'));
      await tester.pump();
      expect(popup.timers.length, 1);
      expect(find.byType(TimerRow), findsOneWidget);
      expect(popup.timers.entries.single.running, isTrue);

      await tester.tap(findGlyph(ShellGlyph.pause));
      await tester.pump();
      expect(popup.timers.entries.single.running, isFalse);

      await tester.tap(findGlyph(ShellGlyph.stop));
      await tester.pump();
      expect(popup.timers.isEmpty, isTrue);
      expect(find.byType(TimerRow), findsNothing);
      await popup.close();
    });

    testWidgets('a readout follows the store', (tester) async {
      final popup = _Popup(tester);
      popup.timers.startTimer(const Duration(minutes: 5), label: 'Tea');
      await popup.pump();
      expect(find.text('05:00'), findsOneWidget);
      expect(find.text('Tea · 05:00'), findsOneWidget);

      popup.now = popup.now.add(const Duration(seconds: 61));
      popup.timers.tick();
      await tester.pump();
      expect(find.text('03:59'), findsOneWidget);
      await popup.close();
    });

    testWidgets('several can be stopped at once', (tester) async {
      final popup = _Popup(tester);
      popup.timers.startStopwatch();
      await popup.pump();
      expect(find.text('Stop all'), findsNothing);

      popup.timers.startTimer(const Duration(minutes: 1));
      await tester.pump();
      await tester.tap(find.text('Stop all'));
      await tester.pump();
      expect(popup.timers.isEmpty, isTrue);
      await popup.close();
    });

    testWidgets('a timer is composed on a page of its own, same card', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump(
        cards: [_card('a', 'Water the plants', due: DateTime(2026, 11, 2))],
      );
      final size = tester.getSize(find.byType(PopupCard));

      await tester.tap(find.text('Timer'));
      await tester.pump();
      expect(find.text('New timer'), findsOneWidget);
      expect(find.byType(TimerComposer), findsOneWidget);
      // The page is over the column: today's cards are not hit or shown.
      expect(find.text('Water the plants').hitTestable(), findsNothing);
      expect(tester.getSize(find.byType(PopupCard)), size);

      // The field arrives holding five minutes; Enter starts it.
      await tester.enterText(find.byType(EditableText).first, '1:30');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(popup.timers.entries.single.total, const Duration(seconds: 90));
      expect(find.byType(TimerComposer), findsNothing);
      expect(find.byType(TimerRow), findsOneWidget);
      expect(find.text('Water the plants').hitTestable(), findsOneWidget);
      expect(popup.closed, 0);
      await popup.close();
    });

    testWidgets('Escape backs out of the composer before it closes the popup', (
      tester,
    ) async {
      final popup = _Popup(tester);
      await popup.pump();
      await tester.tap(find.text('Timer'));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(TimerComposer), findsNothing);
      expect(popup.closed, 0);
      expect(popup.timers.isEmpty, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(popup.closed, 1);
      await popup.close();
    });

    testWidgets('the back arrow leaves the composer too', (tester) async {
      final popup = _Popup(tester);
      await popup.pump();
      await tester.tap(find.text('Timer'));
      await tester.pump();
      await tester.tap(findGlyph(ShellGlyph.arrowLeft));
      await tester.pump();
      expect(find.byType(TimerComposer), findsNothing);
      await popup.close();
    });
  });
}
