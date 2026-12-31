// Starting one Moonswing app from another, or from the shell.
//
// Every workspace is an app of its own — Moonkan, Moonlab, Moonmonitor,
// Moonsettings, Mooncal, Moonfile, Mooncalc — and the shell draws none of them, so "open
// the settings on this page" is finding that program and starting it,
// detached, so it outlives whatever asked:
//
// - **In the snap, through `snap run`.** An app's loader path is the
//   `environment:` snapd applies to it (or its wrapper), which starting
//   `$SNAP/bin/<app>` directly from another app would never get — it would run
//   with the caller's own `lib/` (and its `libapp.so`) on the path instead. By
//   instance name, so a parallel install opens its own.
// - **Elsewhere, beside the caller's bundle first**: `make install` puts every
//   bundle under `$(PREFIX)/lib/`, and a source tree builds each under the
//   repository; then `PATH`. Looked for on every call, so installing an app
//   repairs the button that opens it with no restart.
//
// Either way the program is started with the host's environment
// ([hostEnvironment]), never the caller's staged libraries.
//
// Flutter-free, so anything may ask.

import 'dart:io';

import 'src/standalone/host_environment.dart';

/// The apps, by the command each is installed as.
enum MoonswingApp {
  /// The todo board.
  moonkan('moonkan', 'Moonkan'),

  /// The code dashboard.
  moonlab('moonlab', 'Moonlab'),

  /// The system monitor.
  moonmonitor('moonmonitor', 'Moonmonitor'),

  /// Every setting, and the keyboard shortcuts.
  moonsettings('moonsettings', 'Moonsettings'),

  /// The calendar.
  mooncal('mooncal', 'Mooncal'),

  /// The file manager.
  moonfile('moonfile', 'Moonfile'),

  /// The calculator: calculations, conversions and number bases.
  mooncalc('mooncalc', 'Mooncalc');

  const MoonswingApp(this.command, this.title);

  /// The executable's name, the snap app's, and the bundle's directory.
  final String command;

  /// What a person calls it.
  final String title;

  /// The app's desktop entry, without `.desktop` — what a dock pins it by.
  ///
  /// snapd names a snap's entries `<instance>_<app>`, a parallel install's
  /// instance joined by a `+`; from source they are `org.moonswing.<Title>`.
  /// Only our own snap counts: a shell started from another one, a
  /// compositor's say, inherits that snap's `SNAP_NAME`.
  String desktopId({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    if (env['SNAP_NAME'] != 'moonswing') return 'org.moonswing.$title';
    final instance = env['SNAP_INSTANCE_NAME'] ?? '';
    return '${instance.isEmpty ? 'moonswing' : instance.replaceFirst('_', '+')}'
        '_$command';
  }

  static MoonswingApp? fromCommand(String command) {
    for (final app in values) {
      if (app.command == command) return app;
    }
    return null;
  }
}

/// A program and its arguments.
class LaunchCommand {
  const LaunchCommand(
    this.executable,
    this.arguments, {
    this.throughSnap = false,
  });

  final String executable;
  final List<String> arguments;

  /// Whether this is `snap run`, which gives what it starts a scope of its
  /// own — so a caller that adopts its children into one leaves this alone.
  final bool throughSnap;

  @override
  bool operator ==(Object other) {
    if (other is! LaunchCommand ||
        other.executable != executable ||
        other.arguments.length != arguments.length) {
      return false;
    }
    for (var i = 0; i < arguments.length; i++) {
      if (other.arguments[i] != arguments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(executable, Object.hashAll(arguments));

  @override
  String toString() => [executable, ...arguments].join(' ');
}

/// How to start [app] with [arguments], or null when it cannot be found.
/// [environment], [executable] (the caller's own binary) and [isFile] default
/// to the process's; tests pass their own.
LaunchCommand? locateMoonswingApp(
  MoonswingApp app,
  List<String> arguments, {
  Map<String, String>? environment,
  String? executable,
  bool Function(String path)? isFile,
}) {
  final env = environment ?? Platform.environment;
  final exists = isFile ?? (path) => File(path).existsSync();
  final name = app.command;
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
          '$instance.$name',
          ...arguments,
        ], throughSnap: true);
      }
    }
    // No `snap` to ask: the search below may still find a host install.
  }

  final candidates = <String>[];
  final self = executable ?? Platform.resolvedExecutable;
  final slash = self.lastIndexOf('/');
  if (slash > 0) {
    final beside = self.substring(0, slash);
    // `$(PREFIX)/lib/<caller>/<caller>` beside `$(PREFIX)/lib/<app>/`.
    candidates.add('$beside/../$name/$name');
    // A source tree. The shell's bundle is `build/linux/x64/<mode>/bundle/`
    // at the repository's root, five levels down; an app's is the same under
    // its own directory, six.
    for (final up in const ['../../../../..', '../../../../../..']) {
      for (final mode in const ['release', 'profile', 'debug']) {
        candidates.add(
          '$beside/$up/$name/build/linux/x64/$mode/bundle/$name',
        );
      }
    }
  }
  for (final directory in pathDirectories) {
    candidates.add('$directory/$name');
  }
  for (final candidate in candidates) {
    if (exists(candidate)) return LaunchCommand(candidate, arguments);
  }
  return null;
}

/// What came of starting an app: its process, or why there is none.
class AppStart {
  const AppStart.started(this.pid, {this.throughSnap = false})
    : problem = null,
      missing = false;

  const AppStart.failed(String this.problem, {this.missing = false})
    : pid = null,
      throughSnap = false;

  /// The started process, or null when nothing started.
  final int? pid;

  /// [LaunchCommand.throughSnap].
  final bool throughSnap;

  /// Why it did not start, in a sentence the user can read; null once it has.
  final String? problem;

  /// Whether the reason is that the app is not installed — the one failure
  /// the user can do something about.
  final bool missing;

  bool get started => problem == null;
}

/// Starts an app. Injectable wherever one is started, so a test starts none.
typedef MoonswingAppStarter =
    Future<AppStart> Function(MoonswingApp app, List<String> arguments);

/// The real [MoonswingAppStarter]: [locateMoonswingApp], then a detached
/// process with the host's environment.
Future<AppStart> startMoonswingApp(
  MoonswingApp app, [
  List<String> arguments = const [],
]) async {
  final command = locateMoonswingApp(app, arguments);
  if (command == null) {
    return AppStart.failed('${app.title} is not installed.', missing: true);
  }
  try {
    final process = await Process.start(
      command.executable,
      command.arguments,
      mode: ProcessStartMode.detached,
      environment: hostEnvironment(Platform.environment),
      includeParentEnvironment: false,
    );
    return AppStart.started(process.pid, throughSnap: command.throughSnap);
  } catch (e) {
    return AppStart.failed('${app.title} would not start: $e');
  }
}
