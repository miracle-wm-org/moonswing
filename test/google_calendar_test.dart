import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_store.dart';
import 'package:moonswing_core/google/google_account_file.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/google/google_api.dart';
import 'package:moonswing_core/google/google_calendar_store.dart';
import 'package:moonswing_core/google/google_config.dart';
import 'package:moonswing/calendar/calendar_todo_sync.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_store.dart';

import 'google_fakes.dart';

GoogleEvent event(
  String id,
  DateTime start, {
  Duration length = const Duration(minutes: 30),
  String calendar = 'primary',
  bool allDay = false,
  bool cancelled = false,
}) => GoogleEvent(
  id: id,
  calendarId: calendar,
  summary: 'Event $id',
  start: start,
  end: start.add(length),
  allDay: allDay,
  cancelled: cancelled,
  meetingLink: 'https://meet.google.com/$id',
);

/// Lets queued microtasks and the fake client's futures run.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Directory tempDir;
  late FakeGoogleClient client;
  late GoogleAccountStore account;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('moonswing-google-cal');
    final file = GoogleAccountFile(directory: tempDir.path);
    await file.write(const [
      GoogleAccountData(
        clientId: 'id',
        refreshToken: 'r',
        email: 'me@example.com',
      ),
    ]);
    client = FakeGoogleClient();
    account = GoogleAccountStore.forTesting(client: client, file: file);
    await account.load();
  });

  tearDown(() {
    account.dispose();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('GoogleCalendarStore', () {
    test('fetches nothing until a lease asks, then the leased span', () async {
      client.events = {
        'primary': [
          event('a', DateTime(2026, 9, 25, 10)),
          event('b', DateTime(2026, 9, 25, 14), cancelled: true),
          event(
            'all',
            DateTime(2026, 9, 25),
            allDay: true,
            length: const Duration(days: 1),
          ),
          event('oct', DateTime(2026, 10, 3, 9)),
        ],
      };
      final store = GoogleCalendarStore.forTesting(account: account);
      addTearDown(store.dispose);
      await settle();
      expect(client.eventCalls, 0);

      final lease = store.acquire(DateTime(2026, 9, 1), DateTime(2026, 10, 1));
      await settle();
      expect(client.eventCalls, 1);
      expect(
        store.covers(DateTime(2026, 9, 25), DateTime(2026, 9, 26)),
        isTrue,
      );
      // All-day first, then by start; cancelled left out.
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.id), [
        'all',
        'a',
      ]);
      expect(store.hasEventsOn(DateTime(2026, 9, 25)), isTrue);
      expect(store.hasEventsOn(DateTime(2026, 9, 26)), isFalse);

      // A window already covered is not fetched again.
      lease.update(DateTime(2026, 9, 2), DateTime(2026, 9, 30));
      await settle();
      expect(client.eventCalls, 1);

      // One that is not, is.
      lease.update(DateTime(2026, 10, 1), DateTime(2026, 11, 1));
      await settle();
      expect(client.eventCalls, 2);
      expect(store.hasEventsOn(DateTime(2026, 10, 3)), isTrue);

      lease.release();
      expect(store.leaseCount, 0);
    });

    test('every configured calendar is read', () async {
      client.events = {
        'primary': [event('a', DateTime(2026, 9, 25, 10))],
        'team': [event('t', DateTime(2026, 9, 25, 9), calendar: 'team')],
      };
      final store = GoogleCalendarStore.forTesting(
        account: account,
        config: const GoogleConfig(calendars: ['primary', 'team']),
      );
      addTearDown(store.dispose);
      store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.key), [
        'team/t',
        'me@example.com/a',
      ]);

      // Dropping a calendar refetches rather than waiting out an interval.
      store.configure(const GoogleConfig(calendars: ['primary']));
      await settle();
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.key), [
        'me@example.com/a',
      ]);
    });

    test(
      'a failure keeps the last answer on screen, with the reason',
      () async {
        client.events = {
          'primary': [event('a', DateTime(2026, 9, 25, 10))],
        };
        final store = GoogleCalendarStore.forTesting(account: account);
        addTearDown(store.dispose);
        store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
        await settle();

        client.eventsError = const GoogleException('Could not reach Google');
        await store.refresh();
        expect(store.error, 'Could not reach Google');
        expect(store.eventsOn(DateTime(2026, 9, 25)), hasLength(1));

        client.eventsError = null;
        await store.refresh();
        expect(store.error, isEmpty);
      },
    );

    test('a calendar that fails costs that calendar alone, by name', () async {
      client
        ..calendars = const [
          GoogleCalendar(id: 'me@example.com', summary: 'Me', primary: true),
          GoogleCalendar(id: 'gone@group.calendar.google.com', summary: 'Gone'),
        ]
        ..events = {
          'primary': [event('a', DateTime(2026, 9, 25, 10))],
        }
        ..eventsErrors = {
          'gone@group.calendar.google.com': const GoogleException(
            'Google Calendar: Not Found',
          ),
        };
      final store = GoogleCalendarStore.forTesting(
        account: account,
        config: const GoogleConfig(
          calendars: ['primary', 'gone@group.calendar.google.com'],
        ),
      );
      addTearDown(store.dispose);
      store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.id), ['a']);
      expect(store.errors, ['Gone: Google Calendar: Not Found']);
      expect(
        store.covers(DateTime(2026, 9, 25), DateTime(2026, 9, 26)),
        isFalse,
        reason: 'not a whole answer, so the todo sync abandons nothing',
      );
    });

    test('a calendar the list does not hold is still asked for', () async {
      client.events = {
        'public@group.v.calendar.google.com': [
          event(
            'h',
            DateTime(2026, 9, 25),
            calendar: 'public@group.v.calendar.google.com',
            allDay: true,
            length: const Duration(days: 1),
          ),
        ],
      };
      final store = GoogleCalendarStore.forTesting(
        account: account,
        config: const GoogleConfig(
          calendars: ['public@group.v.calendar.google.com'],
        ),
      );
      addTearDown(store.dispose);
      store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.id), ['h']);
      expect(store.error, isEmpty);
    });

    test('every account is read, each through its own token', () async {
      await account.load();
      // A second account, as a sign-in would leave it.
      final file = GoogleAccountFile(directory: tempDir.path);
      await file.write(const [
        GoogleAccountData(
          clientId: 'id',
          refreshToken: 'r',
          email: 'me@example.com',
        ),
        GoogleAccountData(
          clientId: 'id',
          refreshToken: 'w',
          email: 'me@work.example',
        ),
      ]);
      final both = GoogleAccountStore.forTesting(client: client, file: file);
      addTearDown(both.dispose);
      await both.load();
      client
        ..calendarsByRefresh = {
          'r': const [
            GoogleCalendar(id: 'me@example.com', summary: 'Me', primary: true),
            GoogleCalendar(id: 'shared', summary: 'Shared', color: '#00ff00'),
          ],
          'w': const [
            GoogleCalendar(
              id: 'me@work.example',
              summary: 'Work',
              primary: true,
              color: '#ff0000',
            ),
            GoogleCalendar(id: 'shared', summary: 'Shared'),
          ],
        }
        ..eventsByRefresh = {
          'r': {
            'primary': [event('home', DateTime(2026, 9, 25, 8))],
            'shared': [
              event('s', DateTime(2026, 9, 25, 12), calendar: 'shared'),
            ],
          },
          'w': {
            'primary': [event('work', DateTime(2026, 9, 25, 9))],
            'shared': [
              event('s', DateTime(2026, 9, 25, 12), calendar: 'shared'),
            ],
          },
        };
      final store = GoogleCalendarStore.forTesting(
        account: both,
        config: const GoogleConfig(calendars: ['primary', 'shared']),
      );
      addTearDown(store.dispose);
      store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      final day = store.eventsOn(DateTime(2026, 9, 25));
      expect(day.map((e) => e.key), [
        'me@example.com/home',
        'me@work.example/work',
        'shared/s',
      ]);
      expect(store.colorOf(day[1]), '#ff0000');
      expect(store.calendarOf(day[1])?.summary, 'Work');
      expect(store.colorOf(day[2]), '#00ff00', reason: 'read once, the first');

      // Signing one out takes its events and nothing else.
      await both.signOut('me@work.example');
      await settle();
      expect(store.eventsOn(DateTime(2026, 9, 25)).map((e) => e.key), [
        'me@example.com/home',
        'shared/s',
      ]);
    });

    test('signing out takes the account\'s events with it', () async {
      client.events = {
        'primary': [event('a', DateTime(2026, 9, 25, 10))],
      };
      final store = GoogleCalendarStore.forTesting(account: account);
      addTearDown(store.dispose);
      store.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      await account.signOut('me@example.com');
      expect(store.events, isEmpty);
      expect(
        store.covers(DateTime(2026, 9, 25), DateTime(2026, 9, 26)),
        isFalse,
      );
    });
  });

  group('CalendarTodoSync', () {
    test('today\'s timed meetings land on the board while it is on', () async {
      final now = DateTime(2026, 9, 25, 10, 5);
      client.calendars = const [
        GoogleCalendar(
          id: 'me@example.com',
          summary: 'Me',
          primary: true,
          color: '#123456',
        ),
      ];
      client.events = {
        'primary': [
          event('standup', DateTime(2026, 9, 25, 10)),
          event('review', DateTime(2026, 9, 25, 15)),
          event(
            'holiday',
            DateTime(2026, 9, 25),
            allDay: true,
            length: const Duration(days: 1),
          ),
        ],
      };
      final calendar = GoogleCalendarStore.forTesting(account: account);
      addTearDown(calendar.dispose);
      final todo = TodoStore.forTesting(now: () => now, items: const []);
      addTearDown(todo.dispose);
      final files = CalendarFileStore.forTesting();
      addTearDown(files.dispose);
      final sync = CalendarTodoSync(
        account: account,
        calendar: calendar,
        files: files,
        todo: todo,
        now: () => now,
        autoTimers: false,
      );
      addTearDown(sync.dispose);
      // As the service does: one `[google]` for the store and the sync.
      void configure(GoogleConfig config) {
        calendar.configure(config);
        sync.configure(config);
      }

      configure(const GoogleConfig());
      await settle();
      expect(sync.active, isFalse);
      expect(client.eventCalls, 0, reason: 'off means no requests at all');

      configure(const GoogleConfig(todoSync: true));
      await settle();
      expect(sync.active, isTrue);
      expect(todo.itemsIn(TodoColumn.inProgress).map((i) => i.title), [
        'Event standup',
      ]);
      expect(todo.itemsIn(TodoColumn.todo).map((i) => i.title), [
        'Event review',
      ]);
      expect(todo.items, hasLength(2), reason: 'all-day events stay off');
      // Each card says which calendar it came from, in that calendar's colour.
      final card = todo.items.first.external!;
      expect(card.calendar, 'Me');
      expect(card.color, '#123456');

      configure(const GoogleConfig());
      expect(sync.active, isFalse);
      expect(calendar.leaseCount, 0);
    });

    test('a failed fetch abandons nothing', () async {
      final now = DateTime(2026, 9, 25, 9);
      client.eventsError = const GoogleException('offline');
      final calendar = GoogleCalendarStore.forTesting(
        account: account,
        config: const GoogleConfig(todoSync: true),
      );
      addTearDown(calendar.dispose);
      final existing = TodoItem(
        id: 'm',
        title: 'Event standup',
        body: '',
        column: TodoColumn.todo,
        created: now,
        external: TodoExternal(
          source: TodoExternal.googleCalendar,
          key: 'primary/standup',
          title: 'Event standup',
          start: DateTime(2026, 9, 25, 10),
          end: DateTime(2026, 9, 25, 10, 30),
        ),
      );
      final todo = TodoStore.forTesting(now: () => now, items: [existing]);
      addTearDown(todo.dispose);
      final files = CalendarFileStore.forTesting();
      addTearDown(files.dispose);
      final sync = CalendarTodoSync(
        account: account,
        calendar: calendar,
        files: files,
        todo: todo,
        now: () => now,
        autoTimers: false,
      );
      addTearDown(sync.dispose);
      sync.configure(const GoogleConfig(todoSync: true));
      await settle();
      expect(calendar.error, 'offline');
      expect(todo.item('m')!.column, TodoColumn.todo);
    });

    test('a meeting invited to two accounts is one card', () async {
      final now = DateTime(2026, 9, 25, 9);
      GoogleEvent invite(String id, String calendar) => GoogleEvent(
        id: id,
        calendarId: calendar,
        summary: 'Planning',
        start: DateTime(2026, 9, 25, 11),
        end: DateTime(2026, 9, 25, 12),
        iCalUid: 'planning@example.com',
      );
      client
        ..calendars = const [
          GoogleCalendar(id: 'me@example.com', summary: 'Me', primary: true),
          GoogleCalendar(id: 'team', summary: 'Team'),
        ]
        ..events = {
          'primary': [invite('p1', 'primary')],
          'team': [invite('t1', 'team')],
        };
      const config = GoogleConfig(
        calendars: ['primary', 'team'],
        todoSync: true,
      );
      final calendar = GoogleCalendarStore.forTesting(
        account: account,
        config: config,
      );
      addTearDown(calendar.dispose);
      final todo = TodoStore.forTesting(now: () => now, items: const []);
      addTearDown(todo.dispose);
      final files = CalendarFileStore.forTesting();
      addTearDown(files.dispose);
      final sync = CalendarTodoSync(
        account: account,
        calendar: calendar,
        files: files,
        todo: todo,
        now: () => now,
        autoTimers: false,
      );
      addTearDown(sync.dispose);
      sync.configure(config);
      await settle();
      expect(calendar.eventsOn(DateTime(2026, 9, 25)), hasLength(2));
      expect(todo.items.map((i) => i.title), ['Planning']);
    });

    test('a calendar is on the tab, the board, both or neither', () async {
      final now = DateTime(2026, 9, 25, 9);
      final day = DateTime(2026, 9, 25);
      client
        ..calendars = const [
          GoogleCalendar(id: 'me@example.com', summary: 'Me', primary: true),
          GoogleCalendar(id: 'team', summary: 'Team'),
          GoogleCalendar(id: 'gym', summary: 'Gym'),
          GoogleCalendar(id: 'noise', summary: 'Noise'),
        ]
        ..events = {
          'primary': [event('mine', DateTime(2026, 9, 25, 10))],
          'team': [
            event('standup', DateTime(2026, 9, 25, 11), calendar: 'team'),
          ],
          'gym': [event('spin', DateTime(2026, 9, 25, 18), calendar: 'gym')],
          'noise': [
            event('spam', DateTime(2026, 9, 25, 12), calendar: 'noise'),
          ],
        };
      // Mine on both, Team on the board alone, Gym on the tab alone.
      const config = GoogleConfig(
        calendars: ['primary', 'gym'],
        todoCalendars: ['primary', 'team'],
        todoSync: true,
      );
      final calendar = GoogleCalendarStore.forTesting(
        account: account,
        config: config,
      );
      addTearDown(calendar.dispose);
      final todo = TodoStore.forTesting(now: () => now, items: const []);
      addTearDown(todo.dispose);
      final files = CalendarFileStore.forTesting();
      addTearDown(files.dispose);
      final sync = CalendarTodoSync(
        account: account,
        calendar: calendar,
        files: files,
        todo: todo,
        now: () => now,
        autoTimers: false,
      );
      addTearDown(sync.dispose);
      sync.configure(config);
      // The tab's own lease, as it would hold while open.
      calendar.acquire(day, DateTime(2026, 9, 26));
      await settle();

      expect(calendar.eventsOn(day).map((e) => e.id), ['mine', 'spin']);
      expect(calendar.todoEventsOn(day).map((e) => e.id), ['mine', 'standup']);
      expect(todo.items.map((i) => i.title).toSet(), {
        'Event mine',
        'Event standup',
      });
      expect(
        {for (final j in calendar.plan()) j.calendar},
        {'primary', 'team', 'gym'},
        reason: 'a calendar on neither list is never requested',
      );

      // Moving Team from the board to the tab needs no request: its events
      // are already here.
      final calls = client.eventCalls;
      calendar.configure(
        const GoogleConfig(
          calendars: ['primary', 'gym', 'team'],
          todoCalendars: ['primary'],
          todoSync: true,
        ),
      );
      expect(calendar.eventsOn(day).map((e) => e.id), [
        'mine',
        'standup',
        'spin',
      ]);
      expect(calendar.todoEventsOn(day).map((e) => e.id), ['mine']);
      await settle();
      expect(client.eventCalls, calls);
    });

    test('a list whose switch is off asks for nothing', () async {
      client.calendars = const [
        GoogleCalendar(id: 'me@example.com', summary: 'Me', primary: true),
        GoogleCalendar(id: 'team', summary: 'Team'),
      ];
      final calendar = GoogleCalendarStore.forTesting(
        account: account,
        config: const GoogleConfig(
          calendars: ['primary'],
          todoCalendars: ['team'],
          showInCalendar: false,
        ),
      );
      addTearDown(calendar.dispose);
      calendar.acquire(DateTime(2026, 9, 25), DateTime(2026, 9, 26));
      await settle();
      expect(calendar.plan(), isEmpty);
      expect(client.eventCalls, 0);
    });

    test(
      'a calendar file feeds the board, and answers only for itself',
      () async {
        final now = DateTime(2026, 9, 25, 9);
        final ics = File('${tempDir.path}/club.ics')
          ..writeAsStringSync(
            [
              'BEGIN:VCALENDAR',
              'BEGIN:VEVENT',
              'UID:practice',
              'SUMMARY:Practice',
              'DTSTART:20260925T170000',
              'DTEND:20260925T180000',
              'END:VEVENT',
              'BEGIN:VEVENT',
              'UID:fete',
              'SUMMARY:Fete',
              'DTSTART;VALUE=DATE:20260925',
              'END:VEVENT',
              'END:VCALENDAR',
            ].join('\r\n'),
          );
        // Google cannot answer today; its card must stay where it is.
        client.eventsError = const GoogleException('offline');
        const config = GoogleConfig(todoSync: true);
        final calendar = GoogleCalendarStore.forTesting(
          account: account,
          config: config,
        );
        addTearDown(calendar.dispose);
        final google = TodoItem(
          id: 'g',
          title: 'Event standup',
          body: '',
          column: TodoColumn.todo,
          created: now,
          external: TodoExternal(
            source: TodoExternal.googleCalendar,
            key: 'me@example.com/standup',
            title: 'Event standup',
            start: DateTime(2026, 9, 25, 10),
            end: DateTime(2026, 9, 25, 10, 30),
          ),
        );
        final stale = TodoItem(
          id: 'f',
          title: 'Old practice',
          body: '',
          column: TodoColumn.todo,
          created: now,
          external: TodoExternal(
            source: TodoExternal.googleCalendar,
            key: 'file:${ics.path}/gone',
            title: 'Old practice',
            start: DateTime(2026, 9, 25, 12),
            end: DateTime(2026, 9, 25, 13),
          ),
        );
        final todo = TodoStore.forTesting(
          now: () => now,
          items: [google, stale],
        );
        addTearDown(todo.dispose);
        final files = CalendarFileStore.forTesting(
          files: [
            CalendarFileConfig(
              path: ics.path,
              name: 'Club',
              color: '#33b679',
              todoSync: true,
            ),
          ],
        );
        addTearDown(files.dispose);
        final sync = CalendarTodoSync(
          account: account,
          calendar: calendar,
          files: files,
          todo: todo,
          now: () => now,
          autoTimers: false,
        );
        addTearDown(sync.dispose);
        sync.configure(config);
        await settle();

        final practice = todo.items.singleWhere((i) => i.title == 'Practice');
        expect(practice.column, TodoColumn.todo);
        expect(practice.external!.calendar, 'Club');
        expect(practice.external!.color, '#33b679');
        expect(todo.items.any((i) => i.title == 'Fete'), isFalse);
        // The file answered whole, so its missing meeting is abandoned…
        expect(todo.item('f')!.column, TodoColumn.abandoned);
        // …and Google did not, so its card is left alone.
        expect(todo.item('g')!.column, TodoColumn.todo);

        // Switching the file off the board drops the lease.
        files.configure([CalendarFileConfig(path: ics.path, name: 'Club')]);
        await settle();
        expect(files.leaseCount, 0);
      },
    );
  });
}
