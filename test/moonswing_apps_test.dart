import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/app_scope.dart';
import 'package:moonswing_host/app_launcher.dart';

import 'package:moonswing/moonswing_apps.dart';

void main() {
  /// A launcher that starts nothing and records what it was asked for.
  ({
    MoonswingApps apps,
    List<String> started,
    List<int> adopted,
    List<String> problems,
  })
  harness({AppStart Function(MoonswingApp app)? answer}) {
    final started = <String>[];
    final adopted = <int>[];
    final problems = <String>[];
    final apps = MoonswingApps(
      start: (app, arguments) async {
        started.add([app.command, ...arguments].join(' '));
        return answer?.call(app) ?? const AppStart.started(4242);
      },
      scopes: AppScopeAdopter(
        start: ({required unitName, required pid, required description}) async {
          adopted.add(pid);
        },
      ),
      report: (app, start) => problems.add('${app.title}: ${start.problem}'),
    );
    return (apps: apps, started: started, adopted: adopted, problems: problems);
  }

  test('an app is started, and given a scope of its own', () async {
    final h = harness();
    expect(await h.apps.open(MoonswingApp.moonkan), isTrue);
    await pumpEventQueue();
    expect(h.started, ['moonkan']);
    expect(h.adopted, [4242]);
    expect(h.problems, isEmpty);
  });

  test('snap run gives its child a scope already', () async {
    final h = harness(
      answer: (_) => const AppStart.started(7, throughSnap: true),
    );
    expect(await h.apps.open(MoonswingApp.mooncal), isTrue);
    await pumpEventQueue();
    expect(h.adopted, isEmpty);
  });

  test('settings open on the page that was asked for', () async {
    final h = harness();
    await h.apps.openSettings(const SettingsRoute.module('clock'));
    await h.apps.openSettings(SettingsRoute.shortcuts);
    await h.apps.openSettings(SettingsRoute.audioInput);
    expect(h.started, [
      'moonsettings shell Modules --module=clock',
      'moonsettings shortcuts',
      'moonsettings audio --tab=input',
    ]);
  });

  test('an app that is not installed is said, not swallowed', () async {
    final h = harness(
      answer: (app) =>
          AppStart.failed('${app.title} is not installed.', missing: true),
    );
    expect(await h.apps.open(MoonswingApp.moonlab), isFalse);
    expect(h.problems, ['Moonlab: Moonlab is not installed.']);
    expect(h.adopted, isEmpty);
  });

  test('a starter that throws is a failure like any other', () async {
    final apps = MoonswingApps(
      start: (app, arguments) => throw StateError('no fork'),
      report: (app, start) => expect(start.problem, contains('no fork')),
    );
    expect(await apps.open(MoonswingApp.moonfile), isFalse);
  });

  test(
    'a second press while the first is starting is the same request',
    () async {
      final gate = Completer<AppStart>();
      var starts = 0;
      final apps = MoonswingApps(
        start: (app, arguments) {
          starts++;
          return gate.future;
        },
        scopes: AppScopeAdopter(
          start:
              ({
                required unitName,
                required pid,
                required description,
              }) async {},
        ),
        report: (app, start) {},
      );
      final first = apps.open(MoonswingApp.moonkan);
      final second = apps.open(MoonswingApp.moonkan);
      // Another app is another request.
      final other = apps.open(MoonswingApp.mooncal);
      gate.complete(const AppStart.started(1));
      await Future.wait([first, second, other]);
      expect(starts, 2);
      // And once it has started, the next press starts another.
      await apps.open(MoonswingApp.moonkan);
      expect(starts, 3);
    },
  );

  test('a session with no systemd costs the scope and nothing else', () async {
    final apps = MoonswingApps(
      start: (app, arguments) async => const AppStart.started(9),
      scopes: AppScopeAdopter(
        start: ({required unitName, required pid, required description}) =>
            throw DBusMethodResponseException(
              DBusMethodErrorResponse(
                'org.freedesktop.DBus.Error.ServiceUnknown',
              ),
            ),
      ),
      report: (app, start) => fail('started fine'),
    );
    expect(await apps.open(MoonswingApp.moonmonitor), isTrue);
    await pumpEventQueue();
  });

  test('the service answers every request for a settings page', () async {
    final h = harness();
    final previous = MoonswingApps.instance;
    MoonswingApps.instance = h.apps;
    addTearDown(() => MoonswingApps.instance = previous);
    final controller = SettingsController.forTesting();
    addTearDown(controller.dispose);
    startMoonswingAppsService(controller: controller);

    controller.open(SettingsRoute.power);
    await pumpEventQueue();
    expect(h.started, ['moonsettings power']);
    expect(controller.pending, isNull, reason: 'consumed');

    controller.open();
    await pumpEventQueue();
    expect(h.started.last, 'moonsettings shell');
  });
}
