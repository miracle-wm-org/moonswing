import 'package:flutter_test/flutter_test.dart';

import 'package:moonsettings/app/arguments.dart';
import 'package:moonsettings/settings/settings_route.dart';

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

  test('an id that is no page opens the app anyway', () {
    expect(routeFromArguments(const ['bogus']), isNull);
  });

  test('every id is a page the view draws', () {
    // The sidebar ids a route may name — pinned against the overview's own
    // list in the shell's test/settings_search_test.dart.
    expect(kSettingsCategories, hasLength(10));
    expect(kSettingsCategories.toSet(), hasLength(10));
  });
}
