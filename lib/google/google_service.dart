// Start-up for the Google accounts: Mooncal's (`startGoogleCalendarService`,
// which reads the saved accounts and hands `[google]` to the calendar store),
// plus the shell's own consumer of the same section — the todo board's
// calendar sync — kept in step with edits made in Settings.
//
// Deliberately not a `ShellService`, for `startTodoService`'s reason: no panel
// waits on it, and an account that will not sign in is the settings row's to
// say, not a start-up failure. It starts no network traffic itself. The
// calendar store fetches only for a lease, and the todo sync takes a lease only
// while `todo_sync` is on and the account is signed in.

import 'package:mooncal/calendar/calendar_services.dart';
import 'package:moonswing/calendar/calendar_todo_sync.dart';

void startGoogleService() =>
    startGoogleCalendarService(onConfig: CalendarTodoSync.instance.configure);
