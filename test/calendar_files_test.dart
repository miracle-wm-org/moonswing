import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toml/toml.dart';

import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_import.dart';
import 'package:moonswing_core/calendar_files/calendar_file_reader.dart';
import 'package:moonswing_core/calendar_files/calendar_file_store.dart';
import 'package:moonswing_core/config.dart';

const _id = 'file:/calendars/club.ics';

String _ics(List<String> lines) =>
    ['BEGIN:VCALENDAR', 'VERSION:2.0', ...lines, 'END:VCALENDAR'].join('\r\n');

const _practice = [
  'BEGIN:VEVENT',
  'UID:practice',
  'SUMMARY:Practice',
  'LOCATION:https://meet.example/club',
  'DTSTART:20260902T170000',
  'DTEND:20260902T180000',
  'RRULE:FREQ=WEEKLY;BYDAY=WE',
  'EXDATE:20260916T170000',
  'END:VEVENT',
];

/// A top-level zone converter, as a background isolate needs.
DateTime? _shiftedZone(DateTime wallClock, String tzid) =>
    tzid == 'Test/Plus2' ? wallClock.add(const Duration(hours: 2)) : null;

/// Lets queued microtasks and file reads run.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('moonswing-calfile'));
  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  group('an iCalendar file', () {
    test('names itself, and repeats without a server to expand it', () {
      final data = parseCalendarText(
        _ics([
          'X-WR-CALNAME:Sailing club',
          'X-APPLE-CALENDAR-COLOR:#33B679FF',
          ..._practice,
          'BEGIN:VEVENT',
          'UID:regatta',
          'SUMMARY:Regatta',
          'DTSTART;VALUE=DATE:20260919',
          'DTEND;VALUE=DATE:20260921',
          'END:VEVENT',
        ]),
      );
      expect(data.name, 'Sailing club');
      expect(data.color, '#33b679');
      expect(data.eventCount, 2);

      final events = data.eventsIn(
        DateTime(2026, 9, 1),
        DateTime(2026, 10, 1),
        calendarId: _id,
      )..sort((a, b) => a.start.compareTo(b.start));
      expect(
        [
          for (final e in events)
            if (e.summary == 'Practice') e.start,
        ],
        [
          DateTime(2026, 9, 2, 17),
          DateTime(2026, 9, 9, 17),
          // The 16th is excluded.
          DateTime(2026, 9, 23, 17),
          DateTime(2026, 9, 30, 17),
        ],
      );
      final regatta = events.singleWhere((e) => e.summary == 'Regatta');
      expect(regatta.allDay, isTrue);
      expect(regatta.end, DateTime(2026, 9, 21));
      expect(events.every((e) => e.calendarId == _id), isTrue);
      expect(events.map((e) => e.key).toSet(), hasLength(events.length));
      expect(events.first.meetingLink, 'https://meet.example/club');
    });

    test('is known by what is in it: a lone VEVENT, any case', () {
      final data = parseCalendarText(
        'begin:vevent\nUID:one\nSUMMARY:Invitation\n'
        'DTSTART:20260902T170000\nEND:VEVENT\n',
      );
      expect(data.eventCount, 1);
      expect(
        data
            .eventsIn(DateTime(2026, 9), DateTime(2026, 10), calendarId: _id)
            .single
            .summary,
        'Invitation',
      );
    });
  });

  group('a CSV export', () {
    List<String> titles(CalendarFileData data) => [
      for (final e in data.eventsIn(
        DateTime(2026),
        DateTime(2027),
        calendarId: _id,
      ))
        '${e.summary} ${e.allDay ? 'all day' : ''}'
            '${e.start.toIso8601String()}–${e.end.toIso8601String()}',
    ];

    test("Google's import format: month first, AM and PM", () {
      final data = parseCalendarText(
        'Subject,Start Date,Start Time,End Date,End Time,All Day Event,'
        'Description,Location\n'
        'Final exam,05/30/2026,10:00 AM,05/30/2026,1:00 PM,False,'
        '"50 questions, two essays","Columbia, Schermerhorn 614"\n'
        'Holiday,7/4/2026,,,,True,,\n'
        '\n',
      );
      expect(data.eventCount, 2);
      final events = data.eventsIn(
        DateTime(2026),
        DateTime(2027),
        calendarId: _id,
      );
      expect(events[0].start, DateTime(2026, 5, 30, 10));
      expect(events[0].end, DateTime(2026, 5, 30, 13));
      expect(events[0].description, '50 questions, two essays');
      expect(events[0].location, 'Columbia, Schermerhorn 614');
      expect(events[1].allDay, isTrue);
      expect(events[1].start, DateTime(2026, 7, 4));
      expect(events[1].end, DateTime(2026, 7, 5));
    });

    test('day first is settled by any row that can only be read one way', () {
      final data = parseCalendarText(
        '"Subject";"Start Date";"Start Time";"End Date";"End Time"\n'
        '"Dentist";"3/4/2026";"14:30";"3/4/2026";"15:00"\n'
        '"Trip";"25/4/2026";"";"27/4/2026";""\n',
      );
      expect(titles(data), [
        'Dentist 2026-04-03T14:30:00.000–2026-04-03T15:00:00.000',
        // A sheet's last day is inclusive.
        'Trip all day2026-04-25T00:00:00.000–2026-04-28T00:00:00.000',
      ]);
    });

    test('dotted and ISO dates, a time in the date cell, no end at all', () {
      final data = parseCalendarText(
        'Title\tDate\n'
        'Call\t2026-03-04 09:15\n'
        'Lunch\t04.03.2026 12:00\n'
        'Birthday\t2026-03-05\n',
      );
      expect(titles(data), [
        // With no end, an hour.
        'Call 2026-03-04T09:15:00.000–2026-03-04T10:15:00.000',
        'Lunch 2026-03-04T12:00:00.000–2026-03-04T13:00:00.000',
        'Birthday all day2026-03-05T00:00:00.000–2026-03-06T00:00:00.000',
      ]);
    });

    test('the same export read twice keeps its ids', () {
      const csv =
          'Subject,Start Date,Start Time\n'
          'Standup,2026-03-04,09:00\n'
          'Standup,2026-03-04,09:00\n';
      List<String> ids() => [
        for (final e in parseCalendarText(
          csv,
        ).eventsIn(DateTime(2026), DateTime(2027), calendarId: _id))
          e.id,
      ];
      expect(ids(), ids());
      expect(ids().toSet(), hasLength(2));
    });
  });

  group('what is not a calendar', () {
    test('says so', () {
      for (final text in const [
        '',
        'just some notes',
        '{"events": []}',
        // A sheet with the right words and no dates in it.
        'Subject,From,Date\nHello,alice@example.com,tomorrow\n',
        'Name,Price\nWidget,4\n',
      ]) {
        expect(
          () => parseCalendarText(text),
          throwsA(isA<CalendarFileException>()),
          reason: text,
        );
      }
    });
  });

  group('decodeCalendarBytes', () {
    test('UTF-8 with a mark, UTF-16 by its mark, and a code page', () {
      expect(
        decodeCalendarBytes([0xEF, 0xBB, 0xBF, ...utf8.encode('Café')]),
        'Café',
      );
      expect(decodeCalendarBytes([0xFF, 0xFE, 0x43, 0x00, 0xE9, 0x00]), 'Cé');
      expect(decodeCalendarBytes([0xFE, 0xFF, 0x00, 0x43, 0x00, 0xE9]), 'Cé');
      // Latin-1 is not valid UTF-8.
      expect(decodeCalendarBytes([0x43, 0x61, 0x66, 0xE9]), 'Café');
    });
  });

  group('[[calendar.files]]', () {
    AppConfig load(String toml) =>
        AppConfig.fromMap(TomlDocument.parse(toml).toMap());

    test('none by default', () {
      expect(load('').calendar.files, isEmpty);
    });

    test('degrades per key, and a file is listed once', () {
      final files = load('''
[[calendar.files]]
path = "/calendars/club.ics"
name = "Club"
color = "#33B679"
todo_sync = true

[[calendar.files]]
path = "/calendars/work.csv"
color = "green"
show_in_calendar = "no"
todo_sync = 1

[[calendar.files]]
name = "No path"

[[calendar.files]]
path = "/calendars/club.ics"
''').calendar.files;
      expect(files, hasLength(2));
      expect(files[0].label, 'Club');
      expect(files[0].color, '#33b679');
      expect(files[0].showInCalendar, isTrue);
      expect(files[0].todoSync, isTrue);
      expect(files[0].id, 'file:/calendars/club.ics');
      // The name falls back to the file's, and each bad key to its default.
      expect(files[1].label, 'work');
      expect(files[1].color, isNull);
      expect(files[1].showInCalendar, isTrue);
      expect(files[1].todoSync, isFalse);
    });

    test('writes only what differs from the defaults, and reads it back', () {
      const file = CalendarFileConfig(
        path: '/calendars/club.ics',
        name: 'Club',
        showInCalendar: false,
        todoSync: true,
      );
      expect(const CalendarFileConfig(path: '/c.ics').toMap(), {
        'path': '/c.ics',
      });
      expect(CalendarFileConfig.fromMap(file.toMap()), file);
    });

    test('value equality reaches the files', () {
      const a = '[[calendar.files]]\npath = "/c.ics"\n';
      expect(load(a).calendar, load(a).calendar);
      expect(load(a).calendar, isNot(load('$a\ntodo_sync = true\n').calendar));
    });
  });

  group('importCalendarFile', () {
    late String downloads;
    late String kept;

    setUp(() {
      downloads = '${temp.path}/downloads';
      kept = '${temp.path}/data/calendars';
      Directory(downloads).createSync();
    });

    String download(String name, String contents) {
      final path = '$downloads/$name';
      File(path).writeAsStringSync(contents);
      return path;
    }

    test('keeps a copy, named after the file and never over another', () {
      final source = download(
        'club.ics',
        _ics(['X-WR-CALNAME:Sailing club', ..._practice]),
      );
      final first = importCalendarFile(
        CalendarFileImportRequest(source: source, directory: kept),
      );
      expect(first.path, '$kept/club.ics');
      expect(first.suggestedName, 'Sailing club');
      expect(first.eventCount, 1);
      expect(
        File(first.path).readAsStringSync(),
        File(source).readAsStringSync(),
      );

      // The download can go; the copy is the calendar.
      File(source).deleteSync();
      expect(File(first.path).existsSync(), isTrue);

      final second = importCalendarFile(
        CalendarFileImportRequest(
          source: download('club.ics', _ics(_practice)),
          directory: kept,
        ),
      );
      expect(second.path, '$kept/club-2.ics');
      // No name of its own: the file's.
      expect(second.suggestedName, 'club');
    });

    test('a newer export takes the place of the copy it replaces', () {
      final first = importCalendarFile(
        CalendarFileImportRequest(
          source: download('club.ics', _ics(_practice)),
          directory: kept,
        ),
      );
      final newer = download(
        'club (1).ics',
        _ics([
          ..._practice,
          'BEGIN:VEVENT',
          'UID:agm',
          'SUMMARY:AGM',
          'DTSTART:20261001T190000',
          'END:VEVENT',
        ]),
      );
      final replaced = importCalendarFile(
        CalendarFileImportRequest(
          source: newer,
          directory: kept,
          replacing: first.path,
        ),
      );
      expect(replaced.path, first.path, reason: 'the calendar keeps its id');
      expect(replaced.eventCount, 2);
      expect(Directory(kept).listSync(), hasLength(1));
    });

    test('refuses what is no calendar, or an empty one, and keeps nothing', () {
      for (final (name, contents) in [
        ('notes.txt', 'remember the milk'),
        ('empty.ics', _ics(const [])),
      ]) {
        expect(
          () => importCalendarFile(
            CalendarFileImportRequest(
              source: download(name, contents),
              directory: kept,
            ),
          ),
          throwsA(isA<CalendarFileException>()),
          reason: name,
        );
      }
      expect(
        () => importCalendarFile(
          CalendarFileImportRequest(
            source: '$downloads/missing.ics',
            directory: kept,
          ),
        ),
        throwsA(isA<CalendarFileException>()),
      );
      expect(Directory(kept).existsSync(), isFalse);
    });

    test('only a copy it made is its to delete', () {
      final source = download('club.ics', _ics(_practice));
      final copy = importCalendarFile(
        CalendarFileImportRequest(source: source, directory: kept),
      );
      deleteImportedCalendarFile(source, directory: kept);
      expect(File(source).existsSync(), isTrue);
      deleteImportedCalendarFile(copy.path, directory: kept);
      expect(File(copy.path).existsSync(), isFalse);
    });
  });

  group('CalendarFileStore', () {
    final from = DateTime(2026, 9, 1);
    final to = DateTime(2026, 10, 1);
    final day = DateTime(2026, 9, 9);

    String write(String name, String contents) {
      final path = '${temp.path}/$name';
      File(path).writeAsStringSync(contents);
      return path;
    }

    test(
      'reads nothing until a lease asks, then each file for its use',
      () async {
        var reads = 0;
        final club = write('club.ics', _ics(_practice));
        final work = write(
          'work.csv',
          'Subject,Start Date,Start Time\nReview,2026-09-09,11:00\n',
        );
        final store = CalendarFileStore.forTesting(
          files: [
            CalendarFileConfig(path: club, name: 'Club', color: '#33b679'),
            CalendarFileConfig(
              path: work,
              showInCalendar: false,
              todoSync: true,
            ),
            // On neither: never read.
            CalendarFileConfig(
              path: '${temp.path}/unused.ics',
              showInCalendar: false,
            ),
          ],
          loader: (request) async {
            reads++;
            expect(request.files, hasLength(2));
            return loadCalendarFiles(request);
          },
        );
        addTearDown(store.dispose);
        var notified = 0;
        store.addListener(() => notified++);
        await settle();
        expect(reads, 0);
        expect(store.active, isTrue);
        expect(store.syncing, isTrue);

        final lease = store.acquire(from, to);
        expect(notified, 0, reason: 'acquire runs inside an initState');
        await settle();
        expect(reads, 1);
        expect(store.error, isEmpty);
        expect(store.covers(from, to), isTrue);
        expect(store.eventsOn(day).map((e) => e.summary), ['Practice']);
        expect(store.todoEventsOn(day).map((e) => e.summary), ['Review']);
        expect(store.hasEventsOn(day), isTrue);
        final practice = store.eventsOn(day).single;
        expect(store.owns(practice), isTrue);
        expect(store.calendarLabelOf(practice), 'Club');
        expect(store.colorOf(practice), '#33b679');

        // The next month is in hand already: no second read.
        lease.update(DateTime(2026, 10, 1), DateTime(2026, 11, 1));
        await settle();
        expect(reads, 1);
        expect(store.eventsOn(DateTime(2026, 10, 7)), hasLength(1));
        // Half a year on is not.
        lease.update(DateTime(2027, 3, 1), DateTime(2027, 4, 1));
        await settle();
        expect(reads, 2);
        expect(store.eventsOn(DateTime(2027, 3, 3)), hasLength(1));
        lease.release();
      },
    );

    test('one file failing is named, and costs nobody else', () async {
      final club = write('club.ics', _ics(_practice));
      final notes = write('notes.txt', 'remember the milk');
      final store = CalendarFileStore.forTesting(
        files: [
          CalendarFileConfig(path: club, name: 'Club'),
          CalendarFileConfig(path: notes, name: 'Notes'),
          CalendarFileConfig(path: '${temp.path}/gone.ics', name: 'Gone'),
        ],
      );
      addTearDown(store.dispose);
      store.acquire(from, to);
      await settle();
      expect(store.eventsOn(day).map((e) => e.summary), ['Practice']);
      expect(store.error, contains('Notes: Not a calendar'));
      expect(store.error, contains('Gone: File not found'));
      expect(
        store.covers(from, to),
        isFalse,
        reason: 'a partial answer abandons no card',
      );

      // The last good answer stays through a failure…
      File(club).deleteSync();
      await store.refresh();
      expect(store.eventsOn(day), hasLength(1));
      expect(store.error, contains('Club: File not found'));
      // …and a retry picks the file up when it is back.
      write('club.ics', _ics(_practice));
      store.configure([CalendarFileConfig(path: club, name: 'Club')]);
      await store.refresh();
      expect(store.error, isEmpty);
      expect(store.covers(from, to), isTrue);
    });

    test('a switch lands at once, with no read', () async {
      var reads = 0;
      final club = write('club.ics', _ics(_practice));
      final store = CalendarFileStore.forTesting(
        files: [CalendarFileConfig(path: club)],
        loader: (request) async {
          reads++;
          return loadCalendarFiles(request);
        },
      );
      addTearDown(store.dispose);
      store.acquire(from, to);
      await settle();
      expect(reads, 1);

      // From the tab to the board: the events are already here.
      store.configure([
        CalendarFileConfig(path: club, showInCalendar: false, todoSync: true),
      ]);
      expect(store.eventsOn(day), isEmpty);
      expect(store.todoEventsOn(day), hasLength(1));
      // Off both, and gone.
      store.configure([CalendarFileConfig(path: club, showInCalendar: false)]);
      expect(store.events, isEmpty);
      await settle();
      expect(reads, 1);
      // Removed from the list altogether.
      store.configure(const []);
      expect(store.active, isFalse);
    });

    test('a file rewritten while leased is read again, unasked', () async {
      final club = write('club.ics', _ics(_practice));
      final store = CalendarFileStore.forTesting(
        files: [CalendarFileConfig(path: club)],
        watchFiles: true,
      );
      addTearDown(store.dispose);
      final lease = store.acquire(from, to);
      await settle();
      expect(store.watching, isTrue);
      expect(store.eventsOn(DateTime(2026, 9, 10)), isEmpty);

      // As an import replaces it: written beside, renamed over.
      File('$club.tmp').writeAsStringSync(
        _ics([
          'BEGIN:VEVENT',
          'UID:agm',
          'SUMMARY:AGM',
          'DTSTART:20260910T190000',
          'END:VEVENT',
        ]),
      );
      File('$club.tmp').renameSync(club);
      for (
        var i = 0;
        i < 100 && store.eventsOn(DateTime(2026, 9, 10)).isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(store.eventsOn(DateTime(2026, 9, 10)).single.summary, 'AGM');
      expect(store.eventsOn(day), isEmpty);

      // Nothing is watched while nothing is leased.
      lease.release();
      expect(store.watching, isFalse);
    });

    test('the read is one a background isolate can run', () async {
      final club = write(
        'club.ics',
        _ics([
          'BEGIN:VEVENT',
          'UID:far',
          'SUMMARY:Far',
          'DTSTART;TZID=Test/Plus2:20260909T100000',
          'END:VEVENT',
        ]),
      );
      final results = await compute(
        loadCalendarFiles,
        CalendarFilesRequest(
          files: [(id: 'file:$club', path: club)],
          from: from,
          to: to,
          zone: _shiftedZone,
        ),
      );
      expect(results.single.error, isNull);
      expect(results.single.events!.single.start, DateTime(2026, 9, 9, 12));
    });
  });
}
