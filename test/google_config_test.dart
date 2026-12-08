import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/google/google_config.dart';

void main() {
  group('toggleCalendar', () {
    const primaries = ['me@example.com', 'me@work.example'];

    List<String> toggle(
      List<String> selected,
      String id, {
      required bool on,
      bool primary = false,
    }) => toggleCalendar(
      selected,
      id: id,
      primary: primary,
      on: on,
      primaries: primaries,
    );

    test('an ordinary calendar comes and goes by its id', () {
      expect(toggle(['primary'], 'team', on: true), ['primary', 'team']);
      expect(toggle(['primary', 'team'], 'team', on: false), ['primary']);
      expect(toggle(['primary', 'team'], 'team', on: true), [
        'primary',
        'team',
      ]);
    });

    test('one primary off spells the others out, and back on folds them', () {
      final off = toggle(
        ['primary', 'team'],
        'me@work.example',
        on: false,
        primary: true,
      );
      expect(off, ['me@example.com', 'team']);
      expect(
        isCalendarSelected(off, id: 'me@work.example', primary: true),
        isFalse,
      );
      expect(
        isCalendarSelected(off, id: 'me@example.com', primary: true),
        isTrue,
      );
      expect(toggle(off, 'me@work.example', on: true, primary: true), [
        'primary',
        'team',
      ]);
    });

    test('with one account it reads as it always did', () {
      List<String> single(List<String> s, {required bool on}) => toggleCalendar(
        s,
        id: 'me@example.com',
        primary: true,
        on: on,
        primaries: const ['me@example.com'],
      );
      expect(single(['primary', 'team'], on: false), ['team']);
      expect(single(['team'], on: true), ['team', 'primary']);
    });
  });
  group('toggleCalendarUse', () {
    ({List<String> selected, bool enabled}) use(
      List<String> selected,
      String id, {
      required bool enabled,
      required bool on,
      bool primary = false,
    }) => toggleCalendarUse(
      selected,
      enabled: enabled,
      id: id,
      primary: primary,
      on: on,
      primaries: const ['me@example.com'],
    );

    test('with the use on, it is the list alone that moves', () {
      final added = use(['primary'], 'team', enabled: true, on: true);
      expect(added.selected, ['primary', 'team']);
      expect(added.enabled, isTrue);
      final removed = use(
        ['primary', 'team'],
        'team',
        enabled: true,
        on: false,
      );
      expect(removed.selected, ['primary']);
      expect(removed.enabled, isTrue);
    });

    test('the first calendar switched on turns the use on, alone', () {
      // What the list held while the use was off was never showing, and
      // must not come on with the one calendar asked for.
      final gym = use(['primary', 'team'], 'gym', enabled: false, on: true);
      expect(gym.selected, ['gym']);
      expect(gym.enabled, isTrue);
      final own = use(
        ['team'],
        'me@example.com',
        enabled: false,
        on: true,
        primary: true,
      );
      expect(own.selected, ['primary']);
      expect(own.enabled, isTrue);
    });

    test('switching off under a use that is off changes nothing', () {
      final result = use(['primary'], 'team', enabled: false, on: false);
      expect(result.enabled, isFalse);
      expect(result.selected, ['primary']);
    });
  });

  group('todo_calendars', () {
    test('absent, the board follows the Calendar tab', () {
      final config = GoogleConfig.fromMap({
        'calendars': ['primary', 'team'],
        'todo_sync': true,
      });
      expect(config.todoCalendars, ['primary', 'team']);
      expect(config.syncedCalendars, ['primary', 'team']);
      expect(
        const GoogleConfig().todoCalendars,
        const GoogleConfig().calendars,
      );
    });

    test('present, each list is its own — an empty one included', () {
      final config = GoogleConfig.fromMap({
        'calendars': ['primary', 'team'],
        'todo_calendars': ['gym'],
        'todo_sync': true,
      });
      expect(config.shownCalendars, ['primary', 'team']);
      expect(config.syncedCalendars, ['gym']);
      expect(
        GoogleConfig.fromMap({
          'calendars': ['primary'],
          'todo_calendars': <String>[],
          'todo_sync': true,
        }).syncedCalendars,
        isEmpty,
      );
    });

    test('a wrong type costs the key, not the table', () {
      final config = GoogleConfig.fromMap({
        'calendars': ['team'],
        'todo_calendars': 'team',
        'refresh_minutes': 30,
      });
      expect(config.todoCalendars, ['team']);
      expect(config.refreshMinutes, 30);
    });

    test('a switch that is off asks for nothing', () {
      final config = GoogleConfig.fromMap({
        'calendars': ['team'],
        'todo_calendars': ['gym'],
        'show_in_calendar': false,
        'todo_sync': false,
      });
      expect(config.shownCalendars, isEmpty);
      expect(config.syncedCalendars, isEmpty);
    });

    test('the two lists are told apart by equality', () {
      GoogleConfig of(List<String> todo) => GoogleConfig.fromMap({
        'calendars': ['team'],
        'todo_calendars': todo,
      });
      expect(of(['gym']), of(['gym']));
      expect(of(['gym']), isNot(of(['team', 'gym'])));
      expect(of(['gym']).hashCode, of(['gym']).hashCode);
    });
  });
}
