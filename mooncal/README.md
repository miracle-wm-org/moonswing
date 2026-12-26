# Mooncal

The Moonswing calendar — the month, week and day with every linked calendar's
events, beside the local time and the world clocks.

- `lib/calendar/` — the calendar: `CalendarTab` (the month grid, the week and
  day time grids, the event bars and details, the clock column and its world
  clocks), the pure date and time-zone arithmetic, `MinuteClockStore`, and
  `calendar_services.dart`, which hands `[google]`, `[caldav]` and
  `[[calendar.files]]` to their stores — the shell's start-up and this app's.
  The shell's clock popup draws from the arithmetic and the minute clock.
- `lib/app/` + `lib/main.dart` — the standalone app: the calendar under the
  header every Moonswing app has, in the shell's own theme, and a **Calendar
  settings** button that opens Moonsettings on Shell › Calendar
  (`moonsettings_launcher.dart`).

What it reads is `package:moonswing_core` (`../packages/moonswing_core`):
the configuration (`~/.config/mooncal/config.toml`), the theme, and the Google, CalDAV and calendar-file stores — the
shell's own, shared. It is drawn with Moonsettings' controls.

```sh
flutter run -d linux
flutter test
```

See "The calendar" in the repository's `CLAUDE.md`.
