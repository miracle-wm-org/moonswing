import 'package:flutter_test/flutter_test.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonswing_core/modules/clock_config.dart';

import 'package:moonswing/clock/clock_format.dart';
import 'package:moonswing/clock/clock_popup.dart';
import 'package:moonswing/clock/today_todos.dart';

final _now = DateTime(2026, 11, 2, 14, 5);

TodoItem _card(
  String id, {
  TodoColumn column = TodoColumn.todo,
  DateTime? due,
  TodoExternal? external,
}) => TodoItem(
  id: id,
  title: 'Card $id',
  body: '',
  column: column,
  created: DateTime(2026, 10, 1),
  due: due,
  external: external,
);

TodoExternal _meeting(DateTime start, DateTime end) => TodoExternal(
  source: TodoExternal.googleCalendar,
  key: 'primary/${start.toIso8601String()}',
  title: 'Meeting',
  start: start,
  end: end,
);

void main() {
  List<String> ids(List<TodoItem> items) => [
    for (final row in todaysTodos(items, _now)) row.item.id,
  ];

  test('what is due today or before, and nothing else', () {
    expect(
      ids([
        _card('tomorrow', due: DateTime(2026, 11, 3)),
        _card('today', due: DateTime(2026, 11, 2)),
        _card('undated'),
        _card('late', due: DateTime(2026, 10, 30)),
      ]),
      ['late', 'today'],
    );
  });

  test('a finished or abandoned card is nobody\'s to do', () {
    expect(
      ids([
        _card('done', column: TodoColumn.finished, due: DateTime(2026, 11, 2)),
        _card(
          'dropped',
          column: TodoColumn.abandoned,
          due: DateTime(2026, 11, 1),
        ),
        _card('inbox', column: TodoColumn.inbox, due: DateTime(2026, 11, 2)),
        _card(
          'doing',
          column: TodoColumn.inProgress,
          due: DateTime(2026, 11, 2),
        ),
      ]),
      ['inbox', 'doing'],
    );
  });

  test('overdue first, oldest first; one day keeps the board\'s order', () {
    final rows = todaysTodos([
      _card('b', due: DateTime(2026, 11, 2)),
      _card('a', due: DateTime(2026, 11, 2)),
      _card('older', due: DateTime(2026, 10, 1)),
      _card('old', due: DateTime(2026, 11, 1)),
    ], _now);
    expect([for (final r in rows) r.item.id], ['older', 'old', 'b', 'a']);
    expect([for (final r in rows) r.overdue], [true, true, false, false]);
  });

  test('today\'s meetings lead, by start time', () {
    final rows = todaysTodos([
      _card('due', due: DateTime(2026, 11, 2)),
      _card(
        'standup',
        external: _meeting(
          DateTime(2026, 11, 2, 16),
          DateTime(2026, 11, 2, 17),
        ),
      ),
      _card(
        'breakfast',
        column: TodoColumn.inProgress,
        external: _meeting(DateTime(2026, 11, 2, 9), DateTime(2026, 11, 2, 10)),
      ),
      _card(
        'yesterday',
        external: _meeting(DateTime(2026, 11, 1, 9), DateTime(2026, 11, 1, 10)),
      ),
      _card(
        'tomorrow',
        external: _meeting(DateTime(2026, 11, 3, 9), DateTime(2026, 11, 3, 10)),
      ),
      _card(
        'over',
        column: TodoColumn.finished,
        external: _meeting(DateTime(2026, 11, 2, 8), DateTime(2026, 11, 2, 9)),
      ),
    ], _now);
    expect([for (final r in rows) r.item.id], ['breakfast', 'standup', 'due']);
    expect(rows.first.timed, isTrue);
    expect(rows.last.timed, isFalse);
  });

  test('an all-day event that ended as today began is yesterday\'s', () {
    expect(
      ids([
        _card(
          'holiday',
          external: _meeting(DateTime(2026, 11, 1), DateTime(2026, 11, 2)),
        ),
        _card(
          'today',
          external: _meeting(DateTime(2026, 11, 2), DateTime(2026, 11, 3)),
        ),
      ]),
      ['today'],
    );
  });

  test('a meeting that runs over midnight is today\'s on both days', () {
    final overnight = _card(
      'deploy',
      external: _meeting(DateTime(2026, 11, 1, 22), DateTime(2026, 11, 2, 2)),
    );
    expect(ids([overnight]), ['deploy']);
  });

  group('when a meeting is', () {
    final today = DateTime(2026, 11, 2);
    String at(DateTime start, DateTime end, [ClockHourFormat? format]) =>
        todayEventTime(start, end, _now, format ?? ClockHourFormat.h24);

    test('inside the day, its hours in the clock\'s format', () {
      expect(
        at(DateTime(2026, 11, 2, 9), DateTime(2026, 11, 2, 10, 30)),
        '09:00 – 10:30',
      );
      expect(
        at(
          DateTime(2026, 11, 2, 9),
          DateTime(2026, 11, 2, 14, 30),
          ClockHourFormat.h12,
        ),
        '9:00 AM – 2:30 PM',
      );
    });

    test('the whole day, said so', () {
      expect(at(today, DateTime(2026, 11, 3)), 'All day');
      expect(at(DateTime(2026, 10, 30), DateTime(2026, 11, 5)), 'All day');
    });

    test('begun earlier or ending later, the end it has today', () {
      expect(
        at(DateTime(2026, 11, 1, 22), DateTime(2026, 11, 2, 2)),
        'Until 02:00',
      );
      expect(
        at(DateTime(2026, 11, 2, 22), DateTime(2026, 11, 3, 2)),
        'From 22:00',
      );
    });
  });

  test('the wall clock, both ways round', () {
    final t = DateTime(2026, 11, 2, 0, 5, 9);
    expect(formatWallClock(t, ClockHourFormat.h24), '00:05');
    expect(formatWallClock(t, ClockHourFormat.h12), '12:05 AM');
    expect(formatWallClock(t, ClockHourFormat.h24, seconds: true), '00:05:09');
    expect(
      formatWallClock(DateTime(2026, 11, 2, 12), ClockHourFormat.h12),
      '12:00 PM',
    );
  });

  test('the month shown is today\'s, moved by whole months', () {
    expect(clockPopupMonth(_now, 0), DateTime(2026, 11));
    expect(clockPopupMonth(_now, 2), DateTime(2027, 1));
    expect(clockPopupMonth(DateTime(2026, 1, 31), 1), DateTime(2026, 2));
    expect(clockPopupMonth(_now, -11), DateTime(2025, 12));
  });
}
