import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonsettings/settings/shell/app_icon_theme.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/app_icon_theme/app_icon_theme_store.dart';
import 'package:moonswing_core/app_icon_theme/gtk_icon_theme_setting.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';
import 'package:moonswing_core/app_info.dart' show IconFileImage;
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';

class _FakeSetting implements AppIconThemeSetting {
  final List<String?> applied = [];

  @override
  String? read() => 'Adwaita';

  @override
  bool apply(String? name) {
    applied.add(name);
    return true;
  }
}

/// The Theme page's "App icon theme" row: every installed theme is offered,
/// the desktop's own choice first, and a pick lands in `config.toml`.
void main() {
  late Directory dir;
  late ConfigStore config;
  late _FakeSetting gtk;
  late AppIconThemeStore store;
  late Set<String> installed;
  late List<InstalledIconTheme> found;

  Future<void> boot([String toml = '']) async {
    final path = '${dir.path}/config.toml';
    await File(path).writeAsString(toml);
    config = await ConfigStore.loadFrom(path);
    store = AppIconThemeStore.forTesting(
      setting: gtk,
      installed: installed.contains,
      scan: () async => found,
    )..start(config: config);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('icon_theme_row_');
    gtk = _FakeSetting();
    installed = {'Adwaita', 'Papirus', 'Papirus-Dark'};
    found = [
      const InstalledIconTheme(id: 'Adwaita', name: 'Adwaita'),
      InstalledIconTheme(
        id: 'Papirus',
        name: 'Papirus',
        previews: ['${dir.path}/folder.svg', '${dir.path}/firefox.png'],
      ),
      const InstalledIconTheme(id: 'Papirus-Dark', name: 'Papirus (dark)'),
      const InstalledIconTheme(id: 'ubuntu-mono', name: 'Ubuntu-Mono'),
    ];
    await boot();
  });

  tearDown(() async {
    store.dispose();
    config.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 14),
          child: ThemeScope(
            theme: const ThemeConfig(),
            child: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => Align(
                    alignment: Alignment.topCenter,
                    child: AppIconThemeRow(icons: store),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The scan the row asked for as it mounted.
    await tester.pump();
  }

  Finder inTrigger(String label) => find.descendant(
    of: find.byKey(const ValueKey('icon_theme')),
    matching: find.text(label),
  );

  /// Opens the list and settles its scroll-to-selection.
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('icon_theme')));
    await tester.pump();
    await tester.pump();
  }

  /// A pick schedules the config's debounced write; land it before the test
  /// ends with a timer pending.
  Future<void> flush(WidgetTester tester) => tester.runAsync(config.flush);

  testWidgets('with no key the row shows the system default', (tester) async {
    await pump(tester);
    expect(find.text('App icon theme'), findsOneWidget);
    expect(inTrigger('System default'), findsOneWidget);
    expect(find.textContaining('not installed'), findsNothing);
  });

  testWidgets('every installed theme is offered, the desktop\'s first', (
    tester,
  ) async {
    await pump(tester);
    await open(tester);

    for (final label in ['Adwaita', 'Papirus', 'Papirus (dark)']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    // The directory name beside a theme that calls itself something else:
    // it is what `icon_theme` takes.
    expect(find.text('Papirus-Dark'), findsOneWidget);
    // ...and not beside one whose name is its directory's in another case.
    expect(find.text('Ubuntu-Mono'), findsOneWidget);
    expect(find.text('ubuntu-mono'), findsNothing);
    // Which theme the default is, here — and it sits above the themes.
    final system = tester.getTopLeft(find.text('System default').last).dy;
    final papirus = tester.getTopLeft(find.text('Papirus')).dy;
    expect(system, lessThan(papirus));
    // The desktop's theme is drawn with that theme's samples (none here);
    // Papirus with its two.
    expect(find.byType(IconFileImage), findsNWidgets(2));
  });

  testWidgets('a pick is written to config.toml and shown', (tester) async {
    await pump(tester);
    await open(tester);
    await tester.tap(find.text('Papirus (dark)'));
    await tester.pump();

    expect(config.get<String>(['icon_theme']), 'Papirus-Dark');
    expect(gtk.applied, ['Papirus-Dark']);
    expect(inTrigger('Papirus (dark)'), findsOneWidget);
    await flush(tester);
  });

  testWidgets('picking the system default removes the key', (tester) async {
    config.set(['icon_theme'], 'Papirus');
    await pump(tester);
    expect(inTrigger('Papirus'), findsOneWidget);

    await open(tester);
    await tester.tap(find.text('System default'));
    await tester.pump();

    expect(config.get<String>(['icon_theme']), isNull);
    expect(gtk.applied, ['Papirus', null]);
    expect(inTrigger('System default'), findsOneWidget);
    await flush(tester);
  });

  testWidgets('a pick made elsewhere moves the trigger', (tester) async {
    await pump(tester);
    // Another process's write, as the store hears of it.
    config.set(['icon_theme'], 'Papirus');
    await tester.pump();
    expect(inTrigger('Papirus'), findsOneWidget);
    await flush(tester);
  });

  testWidgets('a theme that is not installed is named, and says so', (
    tester,
  ) async {
    config.set(['icon_theme'], 'Tela');
    await pump(tester);

    // Still the selected row, rather than somebody else's choice.
    expect(inTrigger('Tela'), findsOneWidget);
    expect(
      find.text(
        'Tela is not installed, so the system default is drawn instead.',
      ),
      findsOneWidget,
    );
    expect(gtk.applied, isEmpty);

    await open(tester);
    expect(find.text('not installed'), findsOneWidget);
    await flush(tester);
  });

  testWidgets('scanning again offers a theme installed since', (tester) async {
    config.set(['icon_theme'], 'Tela');
    await pump(tester);
    expect(find.textContaining('is not installed'), findsOneWidget);

    installed.add('Tela');
    found = [...found, const InstalledIconTheme(id: 'Tela', name: 'Tela')];
    await tester.runAsync(store.refresh);
    await tester.pump();

    expect(find.textContaining('is not installed'), findsNothing);
    expect(gtk.applied, ['Tela']);
    expect(inTrigger('Tela'), findsOneWidget);
    await flush(tester);
  });
}
