// Opening Moonsettings on Shell › Calendar, which is where what Mooncal shows
// is chosen: the week's first day, each linked account's calendars, the
// calendar files. Mooncal edits none of it but the world clocks.
//
// Moonsettings takes its page on its command line (`moonsettings shell
// Calendar`; see `moonsettings/lib/app/arguments.dart`), so this is finding
// the program and starting it, detached, so it outlives this window:
//
// - **In the snap, through `snap run`.** Moonsettings' loader path is the
//   `environment:` snapd applies to the `moonsettings` app, which starting
//   `$SNAP/bin/moonsettings` directly would never get — it would run with this
//   app's own `lib/` (and its `libapp.so`) on the path instead. The instance
//   name, so a parallel install opens its own.
// - **Elsewhere, beside this bundle first**: `make install` puts both under
//   `$(PREFIX)/lib/`, and a source tree builds both under the repository; then
//   `PATH`. Looked for on every press, so installing Moonsettings repairs the
//   button with no restart.
//
// Either way the program is started with the host's environment
// (`hostEnvironment`), never this process's staged libraries.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/standalone.dart' show hostEnvironment;

/// Moonsettings' command line for the Shell › Calendar page.
const List<String> kCalendarSettingsArguments = ['shell', 'Calendar'];

/// A program and its arguments.
@immutable
class LaunchCommand {
  const LaunchCommand(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;

  @override
  bool operator ==(Object other) =>
      other is LaunchCommand &&
      other.executable == executable &&
      listEquals(other.arguments, arguments);

  @override
  int get hashCode => Object.hash(executable, Object.hashAll(arguments));

  @override
  String toString() => [executable, ...arguments].join(' ');
}

/// How to start Moonsettings with [arguments], or null when it cannot be
/// found. [environment], [executable] (this app's own binary) and [isFile]
/// default to the process's; tests pass their own.
LaunchCommand? locateMoonsettings(
  List<String> arguments, {
  Map<String, String>? environment,
  String? executable,
  bool Function(String path)? isFile,
}) {
  final env = environment ?? Platform.environment;
  final exists = isFile ?? (path) => File(path).existsSync();
  final pathDirectories = [
    for (final directory in (env['PATH'] ?? '').split(':'))
      if (directory.isNotEmpty) directory,
  ];

  final snap = env['SNAP'] ?? '';
  final instance = env['SNAP_INSTANCE_NAME'] ?? env['SNAP_NAME'] ?? '';
  if (snap.isNotEmpty && instance.isNotEmpty) {
    for (final candidate in [
      '/usr/bin/snap',
      for (final directory in pathDirectories) '$directory/snap',
    ]) {
      if (exists(candidate)) {
        return LaunchCommand(candidate, [
          'run',
          '$instance.moonsettings',
          ...arguments,
        ]);
      }
    }
    // No `snap` to ask: the search below may still find a host install.
  }

  final candidates = <String>[];
  final self = executable ?? Platform.resolvedExecutable;
  final slash = self.lastIndexOf('/');
  if (slash > 0) {
    final beside = self.substring(0, slash);
    // `$(PREFIX)/lib/mooncal/mooncal` beside `$(PREFIX)/lib/moonsettings/`.
    candidates.add('$beside/../moonsettings/moonsettings');
    // mooncal/build/linux/x64/<mode>/bundle/, and moonsettings/ of the same
    // tree.
    for (final mode in const ['release', 'profile', 'debug']) {
      candidates.add(
        '$beside/../../../../../../moonsettings/build/linux/x64/$mode/'
        'bundle/moonsettings',
      );
    }
  }
  for (final directory in pathDirectories) {
    candidates.add('$directory/moonsettings');
  }
  for (final candidate in candidates) {
    if (exists(candidate)) return LaunchCommand(candidate, arguments);
  }
  return null;
}

/// Starts Moonsettings on Shell › Calendar. Answers null once it has started,
/// or why it could not be: the reason is the user's to read.
typedef CalendarSettingsOpener = Future<String?> Function();

/// The real [CalendarSettingsOpener]: [locateMoonsettings], then a detached
/// process with the host's environment.
Future<String?> openCalendarSettings() async {
  final command = locateMoonsettings(kCalendarSettingsArguments);
  if (command == null) return 'Moonsettings is not installed.';
  try {
    await Process.start(
      command.executable,
      command.arguments,
      mode: ProcessStartMode.detached,
      environment: hostEnvironment(Platform.environment),
      includeParentEnvironment: false,
    );
    return null;
  } catch (e) {
    debugPrint('mooncal: could not start $command: $e');
    return 'Moonsettings would not start: $e';
  }
}
