// Start-up for the calendar files: hand `[[calendar.files]]` to the store and
// keep it in step with edits made in Settings.
//
// Not a `ShellService`, for `startGoogleService`'s reason: no panel waits on
// it, and it reads nothing itself — the store reads a file only for a lease,
// which the Calendar tab takes while it is open and the todo sync while a
// file is switched on for the board.

import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_store.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing/overlay/calendar/time_zones.dart';

/// Reads `[[calendar.files]]` off the live config.
List<CalendarFileConfig> readCalendarFiles() => CalendarFileConfig.parseList(
  ConfigStore.instance.get<List<dynamic>>(['calendar', 'files']),
);

void startCalendarFileService() {
  // A top-level function, as the store's background isolate needs.
  CalendarFileStore.instance.zone = zonedWallClockToLocal;
  void apply() => CalendarFileStore.instance.configure(readCalendarFiles());

  apply();
  ConfigStore.instance.addListener(apply);
}
