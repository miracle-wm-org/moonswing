/// A Moonswing client outside the shell: [MoonswingStandaloneApp] and the host
/// it puts above the client, which reads the shell's theme and settings from
/// `~/.config/moonswing/`, draws the controls itself, and posts notifications
/// to the session's daemon.
library;

export 'src/standalone/app.dart';
export 'src/standalone/controls.dart';
export 'src/standalone/host.dart';
export 'src/standalone/host_environment.dart';
export 'src/standalone/notifications.dart';
export 'src/standalone/settings.dart';
