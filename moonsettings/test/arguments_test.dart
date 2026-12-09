import 'package:flutter_test/flutter_test.dart';

import 'package:moonsettings/app/arguments.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_view.dart';

void main() {
  test('no arguments is the first page', () {
    expect(routeFromArguments(const []), isNull);
    expect(routeFromArguments(const ['--verbose']), isNull);
  });

  test('a page by its sidebar id', () {
    expect(
      routeFromArguments(const ['audio']),
      const SettingsRoute(category: 'audio'),
    );
    expect(
      routeFromArguments(const ['default-apps']),
      const SettingsRoute(category: 'default_apps'),
    );
  });

  test('a Shell or Window Manager category after the page', () {
    expect(
      routeFromArguments(const ['shell', 'Panels', '&', 'Layout']),
      const SettingsRoute(shellCategory: 'Panels & Layout'),
    );
    expect(
      routeFromArguments(const ['miracle', 'Gaps & Borders']),
      const SettingsRoute(
        category: 'miracle',
        miracleCategory: 'Gaps & Borders',
      ),
    );
  });

  test('a page id may be spelled with a dash', () {
    expect(
      routeFromArguments(const ['my-computer']),
      const SettingsRoute(category: 'my_computer'),
    );
  });

  test('an id that is no page opens the app anyway', () {
    expect(routeFromArguments(const ['bogus']), isNull);
  });

  test('every sidebar page can be named, and nothing else', () {
    expect(kSettingsCategories, [for (final p in kSettingsPages) p.id]);
    for (final id in kSettingsCategories) {
      expect(routeFromArguments([id])?.category, id, reason: id);
    }
  });

  test('a module or a panel names its Shell category by itself', () {
    expect(
      routeFromArguments(const ['shell', '--module=clock']),
      const SettingsRoute.module('clock'),
    );
    expect(
      routeFromArguments(const ['shell', '--panel=top']),
      const SettingsRoute.panel('top'),
    );
    // Only Shell has modules and panels.
    expect(
      routeFromArguments(const ['audio', '--module=clock']),
      const SettingsRoute(category: 'audio'),
    );
  });

  test('the audio page opens on a tab', () {
    expect(routeFromArguments(const ['audio', '--tab=input']),
        SettingsRoute.audioInput);
  });

  test('the Shortcuts page is a page', () {
    expect(routeFromArguments(const ['shortcuts']), SettingsRoute.shortcuts);
  });

  test('every route the shell asks for survives the command line', () {
    for (final route in [
      const SettingsRoute(),
      SettingsRoute.home,
      SettingsRoute.shortcuts,
      SettingsRoute.background,
      SettingsRoute.desktop,
      SettingsRoute.modules,
      SettingsRoute.stocks,
      SettingsRoute.keyboard,
      SettingsRoute.power,
      SettingsRoute.audioOutput,
      SettingsRoute.audioInput,
      SettingsRoute.accounts,
      SettingsRoute.windowManager,
      SettingsRoute.defaultApps,
      const SettingsRoute.module('clock'),
      const SettingsRoute.panel('top'),
      // A name that looks like an option is still one argument's value.
      const SettingsRoute.panel('-odd name'),
      const SettingsRoute(shellCategory: 'Panels & Layout'),
      const SettingsRoute(category: 'miracle', miracleCategory: 'Gaps & Borders'),
    ]) {
      expect(
        routeFromArguments(settingsArguments(route)),
        route,
        reason: settingsArguments(route).join(' '),
      );
    }
  });
}
