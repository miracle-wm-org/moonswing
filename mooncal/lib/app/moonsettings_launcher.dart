// Opening Moonsettings on Shell › Calendar, which is where what Mooncal shows
// is chosen: the week's first day, each linked account's calendars, the
// calendar files. Mooncal edits none of it but the world clocks.
//
// Moonsettings takes its page on its command line (`moonsettings shell
// Calendar`; see `moonsettings/lib/app/arguments.dart`), so this is finding
// the program and starting it, detached, so it outlives this window — which is
// `package:moonswing_host/app_launcher.dart`'s, shared with the shell and
// every other app that opens one.

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/app_launcher.dart';

export 'package:moonswing_host/app_launcher.dart' show LaunchCommand;

/// Moonsettings' command line for the Shell › Calendar page.
const List<String> kCalendarSettingsArguments = ['shell', 'Calendar'];

/// How to start Moonsettings with [arguments], or null when it cannot be
/// found. [environment], [executable] (this app's own binary) and [isFile]
/// default to the process's; tests pass their own.
LaunchCommand? locateMoonsettings(
  List<String> arguments, {
  Map<String, String>? environment,
  String? executable,
  bool Function(String path)? isFile,
}) => locateMoonswingApp(
  MoonswingApp.moonsettings,
  arguments,
  environment: environment,
  executable: executable,
  isFile: isFile,
);

/// Starts Moonsettings on Shell › Calendar. Answers null once it has started,
/// or why it could not be: the reason is the user's to read.
typedef CalendarSettingsOpener = Future<String?> Function();

/// The real [CalendarSettingsOpener]: a detached Moonsettings with the host's
/// environment.
Future<String?> openCalendarSettings() async {
  final start = await startMoonswingApp(
    MoonswingApp.moonsettings,
    kCalendarSettingsArguments,
  );
  if (!start.started) debugPrint('mooncal: ${start.problem}');
  return start.problem;
}
