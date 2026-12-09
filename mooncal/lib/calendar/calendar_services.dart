// Start-up for the calendars the Calendar view draws: read the saved Google
// and CalDAV accounts, hand `[google]`, `[caldav]` and `[[calendar.files]]` to
// their stores, and keep each in step with edits made in Settings — in this
// process or, through `ConfigStore.watch`, in Moonsettings or the shell.
//
// Shared by the shell (`lib/main.dart`) and Mooncal (`lib/main.dart` here),
// which each run these once at start-up. None of it is a `ShellService`: no
// panel waits on it, an account that will not sign in is the settings row's to
// say, and it starts no network traffic or file read itself — each store
// fetches only for a lease, which the Calendar view takes while it is showing
// (and, in the shell, the todo board's calendar sync while it is switched on).

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueChanged;

import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:moonswing_core/caldav/caldav_calendar_store.dart';
import 'package:moonswing_core/caldav/caldav_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_config.dart';
import 'package:moonswing_core/calendar_files/calendar_file_store.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/google/google_calendar_store.dart';
import 'package:moonswing_core/google/google_config.dart';

import 'package:mooncal/calendar/time_zones.dart';

/// Reads `[google]` off the live config.
GoogleConfig readGoogleConfig() => GoogleConfig.fromMap(
  ConfigStore.instance.get<Map<String, dynamic>>(['google']),
);

/// Reads `[caldav]` off the live config.
CalDavConfig readCalDavConfig() => CalDavConfig.fromMap(
  ConfigStore.instance.get<Map<String, dynamic>>(['caldav']),
);

/// Reads `[[calendar.files]]` off the live config.
List<CalendarFileConfig> readCalendarFiles() => CalendarFileConfig.parseList(
  ConfigStore.instance.get<List<dynamic>>(['calendar', 'files']),
);

/// The Google accounts and `[google]`. [onConfig] is handed the same
/// configuration the calendar store is, at start and on every change — the
/// shell's todo sync, which reads `todo_calendars` from it.
void startGoogleCalendarService({ValueChanged<GoogleConfig>? onConfig}) {
  unawaited(GoogleAccountStore.instance.load());
  // Every other Moonswing app signs in and out of the same accounts.
  unawaited(GoogleAccountStore.instance.watch());
  void apply() {
    final config = readGoogleConfig();
    GoogleCalendarStore.instance.configure(config);
    onConfig?.call(config);
  }

  apply();
  ConfigStore.instance.addListener(apply);
}

/// The CalDAV accounts and `[caldav]`.
void startCalDavCalendarService() {
  unawaited(CalDavAccountStore.instance.load());
  // Every other Moonswing app signs in and out of the same accounts.
  unawaited(CalDavAccountStore.instance.watch());
  CalDavCalendarStore.instance.zone = zonedWallClockToLocal;
  void apply() => CalDavCalendarStore.instance.configure(readCalDavConfig());

  apply();
  ConfigStore.instance.addListener(apply);
}

/// `[[calendar.files]]`.
void startCalendarFileService() {
  // A top-level function, as the store's background isolate needs.
  CalendarFileStore.instance.zone = zonedWallClockToLocal;
  void apply() => CalendarFileStore.instance.configure(readCalendarFiles());

  apply();
  ConfigStore.instance.addListener(apply);
}
