// Opening the Moonswing apps from the shell.
//
// The shell draws no workspace of its own: the calendar, the todo board, the
// code dashboard, the system monitor and every setting are apps (Mooncal,
// Moonkan, Moonlab, Moonmonitor, Moonsettings), and a bar button, a menu's
// "Settings…" row, the `open_settings` shortcut and `org.moonswing.Shell1` all
// open one by starting it. This is the one place that does.
//
// - **Found on every request** (`locateMoonswingApp`), so installing an app
//   repairs the button that opens it with no restart.
// - **Adopted into a scope of its own**, as every application the shell
//   launches is (`app_scope.dart`) — except through `snap run`, which gives
//   what it starts one already.
// - **A failure is a notification**, since the press that asked has nothing of
//   its own to say it in: which app, and that it is not installed.
// - **One start at a time per request.** A second press while the first is
//   still being started is the same request, not a second window.

import 'dart:async';

import 'package:moonsettings/app/arguments.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/app_scope.dart';
import 'package:moonswing_host/app_launcher.dart';

import 'package:moonswing/notification_service.dart';

export 'package:moonswing_host/app_launcher.dart' show MoonswingApp;

/// Tells the user an app did not open. The default posts into the shell's own
/// notification list.
typedef AppProblemReporter = void Function(MoonswingApp app, AppStart start);

class MoonswingApps {
  MoonswingApps({
    MoonswingAppStarter? start,
    AppScopeAdopter? scopes,
    AppProblemReporter? report,
  }) : _start = start ?? startMoonswingApp,
       _scopes = scopes,
       _report = report ?? _notifyProblem;

  /// The process-wide launcher. Tests replace it with one that starts nothing.
  static MoonswingApps instance = MoonswingApps();

  final MoonswingAppStarter _start;
  final AppScopeAdopter? _scopes;
  final AppProblemReporter _report;

  /// The command lines being started right now.
  final Set<String> _starting = {};

  /// Starts [app]. Answers whether it started; a failure has been reported by
  /// the time this completes.
  Future<bool> open(
    MoonswingApp app, [
    List<String> arguments = const [],
  ]) async {
    final request = [app.command, ...arguments].join('\x00');
    if (!_starting.add(request)) return true;
    try {
      final AppStart start;
      try {
        start = await _start(app, arguments);
      } catch (e) {
        _report(app, AppStart.failed('${app.title} would not start: $e'));
        return false;
      }
      if (!start.started) {
        _report(app, start);
        return false;
      }
      final pid = start.pid;
      if (pid != null && !start.throughSnap) {
        unawaited(
          (_scopes ?? appScopes).adopt(
            pid: pid,
            appId: 'org.moonswing.${app.title}',
            appName: app.title,
          ),
        );
      }
      return true;
    } finally {
      _starting.remove(request);
    }
  }

  /// Moonsettings, on the page [route] names.
  Future<bool> openSettings([SettingsRoute route = const SettingsRoute()]) =>
      open(MoonswingApp.moonsettings, settingsArguments(route));
}

void _notifyProblem(MoonswingApp app, AppStart start) {
  final store = NotificationStore.instance;
  store.addOrReplace(
    NotificationItem(
      id: store.allocateId(),
      appName: 'Moonswing',
      summary: start.missing
          ? '${app.title} is not installed'
          : '${app.title} did not open',
      body: start.missing
          ? '${app.title} is one of the Moonswing apps, installed as '
                '`${app.command}`. Install it and try again — no restart needed.'
          : (start.problem ?? ''),
      actions: const [],
      expireTimeout: 0,
      arrivedAt: DateTime.now(),
    ),
  );
}

/// Routes every [SettingsController.open] in the shell — a module's "Settings…"
/// row, a desktop widget's, the keyboard icon, the `open_settings` shortcut —
/// to Moonsettings. Called once from `main()`; a test that never calls it reads
/// what was asked for off the controller's `pending` instead.
void startMoonswingAppsService({SettingsController? controller}) {
  final settings = controller ?? SettingsController.instance;
  settings.addListener(() {
    final route = settings.pending;
    if (route == null) return;
    settings.consume();
    unawaited(MoonswingApps.instance.openSettings(route));
  });
}
