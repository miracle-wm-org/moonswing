import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_core/google/google_api.dart';

import 'package:moonswing_core/caldav/caldav_events.dart';

const _calendar = 'https://dav.example.com/dav/calendars/me/events/';

String _ics(String events) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Test//EN\r\n'
    '$events'
    'END:VCALENDAR\r\n';

String _event(String uid, String props) =>
    'BEGIN:VEVENT\r\nUID:$uid\r\nDTSTAMP:20260901T000000Z\r\n'
    '$props'
    'END:VEVENT\r\n';

void main() {
  final from = DateTime(2026, 9, 1);
  final to = DateTime(2026, 10, 1);

  List<dynamic> read(String data, {ZoneConverter? zone}) => eventsFromICalendar(
    data,
    calendarId: _calendar,
    account: 'me@https://dav.example.com',
    from: from,
    to: to,
    zone: zone,
  );

  test('a timed event in UTC, with what the details show', () {
    final events = read(
      _ics(
        _event(
          'standup',
          'DTSTART:20260915T090000Z\r\nDTEND:20260915T093000Z\r\n'
              'SUMMARY:Standup\r\n'
              'LOCATION:https://meet.example.com/abc\r\n'
              'DESCRIPTION:Bring notes\\, please\r\n'
              'URL:https://example.com/agenda\r\n',
        ),
      ),
    );
    final e = events.single;
    expect(e.summary, 'Standup');
    expect(e.start, DateTime.utc(2026, 9, 15, 9).toLocal());
    expect(e.end, DateTime.utc(2026, 9, 15, 9, 30).toLocal());
    expect(e.allDay, isFalse);
    expect(e.calendarId, _calendar);
    expect(e.meetingLink, 'https://meet.example.com/abc');
    expect(e.description, 'Bring notes, please');
    expect(e.htmlLink, isNull);
    expect(e.links.map((l) => l.url), contains('https://example.com/agenda'));
    expect(e.key, '$_calendar/standup');
  });

  test('a TZID time goes through the zone converter, else reads as local', () {
    final data = _ics(
      _event(
        'tz',
        'DTSTART;TZID=Europe/Berlin:20260915T100000\r\n'
            'DURATION:PT1H\r\nSUMMARY:Zoned\r\n',
      ),
    );
    final converted = read(
      data,
      zone: (wall, tzid) =>
          tzid == 'Europe/Berlin' ? wall.add(const Duration(hours: 5)) : null,
    ).single;
    expect(converted.start, DateTime(2026, 9, 15, 15));
    expect(converted.end, DateTime(2026, 9, 15, 16));

    final unknown = read(data, zone: (_, _) => null).single;
    expect(unknown.start, DateTime(2026, 9, 15, 10));
  });

  test('an all-day event spans whole days, a missing end is one day', () {
    final events = read(
      _ics(
        _event(
              'trip',
              'DTSTART;VALUE=DATE:20260910\r\nDTEND;VALUE=DATE:20260913\r\n'
                  'SUMMARY:Trip\r\n',
            ) +
            _event(
              'holiday',
              'DTSTART;VALUE=DATE:20260920\r\nSUMMARY:Holiday\r\n',
            ),
      ),
    );
    final trip = events.firstWhere((e) => e.summary == 'Trip');
    expect(trip.allDay, isTrue);
    expect(trip.start, DateTime(2026, 9, 10));
    expect(trip.end, DateTime(2026, 9, 13));
    final holiday = events.firstWhere((e) => e.summary == 'Holiday');
    expect(holiday.end, DateTime(2026, 9, 21));
  });

  test('cancelled is kept but marked, and outside the window is dropped', () {
    final events = read(
      _ics(
        _event(
              'off',
              'DTSTART:20260915T090000Z\r\nDTEND:20260915T100000Z\r\n'
                  'STATUS:CANCELLED\r\nSUMMARY:Off\r\n',
            ) +
            _event(
              'later',
              'DTSTART:20261115T090000Z\r\nDTEND:20261115T100000Z\r\n'
                  'SUMMARY:Later\r\n',
            ),
      ),
    );
    expect(events.single.summary, 'Off');
    expect(events.single.cancelled, isTrue);
  });

  test('occurrences the server expanded keep apart by RECURRENCE-ID', () {
    final events = read(
      _ics(
        _event(
              'weekly',
              'RECURRENCE-ID:20260907T090000Z\r\n'
                  'DTSTART:20260907T090000Z\r\nDTEND:20260907T100000Z\r\n'
                  'SUMMARY:Weekly\r\n',
            ) +
            _event(
              'weekly',
              'RECURRENCE-ID:20260914T090000Z\r\n'
                  'DTSTART:20260914T110000Z\r\nDTEND:20260914T120000Z\r\n'
                  'SUMMARY:Weekly (moved)\r\n',
            ),
      ),
    );
    expect(events, hasLength(2));
    expect(events.map((e) => e.key).toSet(), hasLength(2));
  });

  test('a recurring event the server did not expand is expanded here', () {
    final events = read(
      _ics(
        _event(
              'weekly',
              'DTSTART:20260803T090000\r\nDTEND:20260803T100000\r\n'
                  'RRULE:FREQ=WEEKLY;BYDAY=MO,WE\r\n'
                  'EXDATE:20260909T090000\r\n'
                  'SUMMARY:Gym\r\n',
            ) +
            // One occurrence moved to the afternoon.
            _event(
              'weekly',
              'RECURRENCE-ID:20260914T090000\r\n'
                  'DTSTART:20260914T170000\r\nDTEND:20260914T180000\r\n'
                  'SUMMARY:Gym (late)\r\n',
            ),
      ),
    );
    final starts = [for (final e in events) e.start]..sort();
    expect(starts, [
      DateTime(2026, 9, 2, 9),
      DateTime(2026, 9, 7, 9),
      // 9 September is excluded.
      DateTime(2026, 9, 14, 17),
      DateTime(2026, 9, 16, 9),
      DateTime(2026, 9, 21, 9),
      DateTime(2026, 9, 23, 9),
      DateTime(2026, 9, 28, 9),
      DateTime(2026, 9, 30, 9),
    ]);
    expect(events.map((e) => e.key).toSet(), hasLength(events.length));
  });

  group('expandRecurrence', () {
    final start = DateTime(2026, 1, 31, 8);
    final until = DateTime(2026, 7, 1);

    test('monthly skips the months without the day', () {
      expect(expandRecurrence(start, 'FREQ=MONTHLY', until: until), [
        DateTime(2026, 1, 31, 8),
        DateTime(2026, 3, 31, 8),
        DateTime(2026, 5, 31, 8),
      ]);
    });

    test('count and interval', () {
      expect(
        expandRecurrence(start, 'FREQ=DAILY;INTERVAL=2;COUNT=3', until: until),
        [
          DateTime(2026, 1, 31, 8),
          DateTime(2026, 2, 2, 8),
          DateTime(2026, 2, 4, 8),
        ],
      );
    });

    test('count still counts what falls before the window', () {
      expect(
        expandRecurrence(
          start,
          'FREQ=DAILY;COUNT=3',
          until: until,
          after: DateTime(2026, 2, 1, 12),
        ),
        [DateTime(2026, 2, 2, 8)],
      );
    });

    test('a rule it cannot read is its first occurrence alone', () {
      for (final rule in const [
        'FREQ=HOURLY',
        'FREQ=YEARLY;BYWEEKNO=20',
        'FREQ=DAILY;BYHOUR=9,17',
        'FREQ=WEEKLY;BYDAY=2MO',
        'FREQ=MONTHLY;BYDAY=XX',
        'FREQ=MONTHLY;BYMONTHDAY=40',
      ]) {
        expect(expandRecurrence(start, rule, until: until), [
          start,
        ], reason: rule);
      }
    });

    test('the nth weekday of the month, from either end', () {
      // The first is always an occurrence, on the rule or not.
      expect(expandRecurrence(start, 'FREQ=MONTHLY;BYDAY=2MO', until: until), [
        start,
        DateTime(2026, 2, 9, 8),
        DateTime(2026, 3, 9, 8),
        DateTime(2026, 4, 13, 8),
        DateTime(2026, 5, 11, 8),
        DateTime(2026, 6, 8, 8),
      ]);
      expect(
        expandRecurrence(
          DateTime(2026, 1, 30, 8),
          'FREQ=MONTHLY;BYDAY=-1FR;COUNT=3',
          until: until,
        ),
        [
          DateTime(2026, 1, 30, 8),
          DateTime(2026, 2, 27, 8),
          DateTime(2026, 3, 27, 8),
        ],
      );
    });

    test('days of the month, counted from either end', () {
      expect(
        expandRecurrence(
          DateTime(2026, 1, 15, 8),
          'FREQ=MONTHLY;BYMONTHDAY=15,-1',
          until: DateTime(2026, 3, 20),
        ),
        [
          DateTime(2026, 1, 15, 8),
          DateTime(2026, 1, 31, 8),
          DateTime(2026, 2, 15, 8),
          DateTime(2026, 2, 28, 8),
          DateTime(2026, 3, 15, 8),
        ],
      );
    });

    test('the last weekday of the month, by BYSETPOS', () {
      expect(
        expandRecurrence(
          DateTime(2026, 1, 30, 8),
          'FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1',
          until: DateTime(2026, 5, 1),
        ),
        [
          DateTime(2026, 1, 30, 8),
          DateTime(2026, 2, 27, 8),
          DateTime(2026, 3, 31, 8),
          DateTime(2026, 4, 30, 8),
        ],
      );
    });

    test('yearly on a weekday of a month, as a holiday is written', () {
      // US Thanksgiving: the fourth Thursday of November.
      expect(
        expandRecurrence(
          DateTime(2024, 11, 28),
          'FREQ=YEARLY;BYMONTH=11;BYDAY=4TH',
          until: DateTime(2028),
          allDay: true,
        ),
        [
          DateTime(2024, 11, 28),
          DateTime(2025, 11, 27),
          DateTime(2026, 11, 26),
          DateTime(2027, 11, 25),
        ],
      );
    });

    test('weekdays every other week, from where the week starts', () {
      // A Sunday start with WKST=SU puts the Tuesday in the same week.
      final sunday = DateTime(2026, 2, 1, 9);
      expect(
        expandRecurrence(
          sunday,
          'FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,TU;WKST=SU',
          until: DateTime(2026, 2, 20),
        ),
        [
          DateTime(2026, 2, 1, 9),
          DateTime(2026, 2, 3, 9),
          DateTime(2026, 2, 15, 9),
          DateTime(2026, 2, 17, 9),
        ],
      );
      // With the default Monday, that Sunday ends its week instead.
      expect(
        expandRecurrence(
          sunday,
          'FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,TU',
          until: DateTime(2026, 2, 20),
        ),
        [
          DateTime(2026, 2, 1, 9),
          DateTime(2026, 2, 10, 9),
          DateTime(2026, 2, 15, 9),
        ],
      );
    });

    test('a rule years old reaches the window without its count drifting', () {
      // Daily since 2015: the window's days, and nothing walked on the way.
      expect(
        expandRecurrence(
          DateTime(2015, 3, 1, 7),
          'FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR',
          until: DateTime(2026, 9, 29),
          after: DateTime(2026, 9, 24),
        ),
        [
          DateTime(2026, 9, 24, 7),
          DateTime(2026, 9, 25, 7),
          DateTime(2026, 9, 28, 7),
        ],
      );
      expect(
        expandRecurrence(
          DateTime(2020, 1, 6, 7),
          'FREQ=WEEKLY;INTERVAL=3',
          until: DateTime(2026, 10, 1),
          after: DateTime(2026, 9, 1),
        ),
        [DateTime(2026, 9, 7, 7), DateTime(2026, 9, 28, 7)],
      );
    });
  });

  test('RDATE adds occurrences, with or without a rule', () {
    final events = eventsFromICalendar(
      [
        'BEGIN:VCALENDAR',
        'BEGIN:VEVENT',
        'UID:extra',
        'SUMMARY:Board',
        'DTSTART:20260902T100000',
        'DTEND:20260902T110000',
        'RDATE:20260910T100000,20260918T140000',
        'END:VEVENT',
        'END:VCALENDAR',
      ].join('\r\n'),
      calendarId: 'https://dav.example/cal/',
      account: 'a',
      from: DateTime(2026, 9, 1),
      to: DateTime(2026, 10, 1),
    );
    expect(events.map((e) => e.start), [
      DateTime(2026, 9, 2, 10),
      DateTime(2026, 9, 10, 10),
      DateTime(2026, 9, 18, 14),
    ]);
    expect(events.map((e) => e.key).toSet(), hasLength(3));
  });

  group('a zone only the calendar defines', () {
    // What Outlook writes: Windows' name for the zone, and its definition.
    const outlook = [
      'BEGIN:VCALENDAR',
      'BEGIN:VTIMEZONE',
      'TZID:Romance Standard Time',
      'BEGIN:STANDARD',
      'DTSTART:16011028T030000',
      'RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=10',
      'TZOFFSETFROM:+0200',
      'TZOFFSETTO:+0100',
      'END:STANDARD',
      'BEGIN:DAYLIGHT',
      'DTSTART:16010325T020000',
      'RRULE:FREQ=YEARLY;BYDAY=-1SU;BYMONTH=3',
      'TZOFFSETFROM:+0100',
      'TZOFFSETTO:+0200',
      'END:DAYLIGHT',
      'END:VTIMEZONE',
      'BEGIN:VEVENT',
      'UID:summer',
      'SUMMARY:Summer',
      'DTSTART;TZID=Romance Standard Time:20260715T100000',
      'DTEND;TZID=Romance Standard Time:20260715T110000',
      'END:VEVENT',
      'BEGIN:VEVENT',
      'UID:winter',
      'SUMMARY:Winter',
      'DTSTART;TZID=Romance Standard Time:20260115T100000',
      'DTEND;TZID=Romance Standard Time:20260115T110000',
      'END:VEVENT',
      'END:VCALENDAR',
    ];

    List<GoogleEvent> read({ZoneConverter? zone}) => eventsFromICalendar(
      outlook.join('\r\n'),
      calendarId: 'https://dav.example/cal/',
      account: 'a',
      from: DateTime(2026),
      to: DateTime(2027),
      zone: zone,
    );

    test('is placed by its own VTIMEZONE, daylight time and all', () {
      final events = read()..sort((a, b) => a.start.compareTo(b.start));
      // 10:00 in Paris is 09:00 UTC in winter and 08:00 UTC in summer.
      expect(events[0].start.toUtc(), DateTime.utc(2026, 1, 15, 9));
      expect(events[1].start.toUtc(), DateTime.utc(2026, 7, 15, 8));
      expect(events[1].end.toUtc(), DateTime.utc(2026, 7, 15, 9));
    });

    test('only where the converter passed in does not know it', () {
      final events = read(
        zone: (wall, tzid) => DateTime(2030, 1, 1, wall.hour),
      );
      expect(events.every((e) => e.start.year == 2030), isTrue);
    });
  });

  test('DURATION', () {
    expect(parseICalDuration('PT1H30M'), const Duration(minutes: 90));
    expect(parseICalDuration('P1W'), const Duration(days: 7));
    expect(parseICalDuration('-PT15M'), const Duration(minutes: -15));
    expect(parseICalDuration('P'), Duration.zero);
    expect(parseICalDuration('PT'), isNull);
    expect(parseICalDuration('nonsense'), isNull);
  });
}
