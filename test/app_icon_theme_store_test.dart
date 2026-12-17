import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_core/app_icon_theme/app_icon_theme_store.dart';
import 'package:moonswing_core/app_icon_theme/gtk_icon_theme_setting.dart';
import 'package:moonswing_core/app_icon_theme/icon_theme_catalog.dart';
import 'package:moonswing_core/config_store.dart';

/// GTK's side of `icon_theme`, recorded: every theme it was handed, with null
/// for "back to the desktop's own".
class _FakeSetting implements AppIconThemeSetting {
  static const String system = 'Adwaita';

  final List<String?> applied = [];
  bool works = true;

  @override
  String? read() => applied.isEmpty ? system : applied.last ?? system;

  @override
  bool apply(String? name) {
    applied.add(name);
    return works;
  }
}

/// Pins `icon_theme`: the key is followed and handed to GTK only when the
/// theme to draw actually changes, and a theme that is not installed is never
/// handed over at all.
void main() {
  late Directory dir;
  late ConfigStore config;
  late _FakeSetting gtk;
  late Set<String> installed;
  late List<InstalledIconTheme> found;
  late AppIconThemeStore store;
  var scans = 0;
  var checks = 0;

  Future<void> boot([String toml = '']) async {
    final path = '${dir.path}/config.toml';
    await File(path).writeAsString(toml);
    config = await ConfigStore.loadFrom(path);
    store = AppIconThemeStore.forTesting(
      setting: gtk,
      installed: (id) {
        checks++;
        return installed.contains(id);
      },
      scan: () async {
        scans++;
        return found;
      },
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('icon_theme_store_');
    gtk = _FakeSetting();
    installed = {'Papirus', 'Papirus-Dark'};
    found = const [
      InstalledIconTheme(id: 'Papirus', name: 'Papirus'),
      InstalledIconTheme(id: 'Papirus-Dark', name: 'Papirus-Dark'),
    ];
    scans = 0;
    checks = 0;
  });

  tearDown(() async {
    store.dispose();
    config.dispose();
    await dir.delete(recursive: true);
  });

  test('no key is the desktop\'s own theme, and GTK is left alone', () async {
    await boot();
    store.start(config: config);
    expect(store.selected, isNull);
    expect(store.selectedMissing, isFalse);
    expect(store.systemName, 'Adwaita');
    expect(gtk.applied, isEmpty);
  });

  test('the configured theme is applied at start', () async {
    await boot('icon_theme = "Papirus"\n');
    store.start(config: config);
    expect(store.selected, 'Papirus');
    expect(gtk.applied, ['Papirus']);
    // Read before the override, or it would answer with the override.
    expect(store.systemName, 'Adwaita');
  });

  test('a pick is written to config.toml and applied', () async {
    await boot();
    store.start(config: config);
    var notified = 0;
    store.addListener(() => notified++);

    store.select('Papirus-Dark');
    expect(config.get<String>(['icon_theme']), 'Papirus-Dark');
    expect(store.selected, 'Papirus-Dark');
    expect(gtk.applied, ['Papirus-Dark']);
    expect(notified, 1);

    await config.flush();
    expect(
      File('${dir.path}/config.toml').readAsStringSync(),
      matches(RegExp('icon_theme = [\'"]Papirus-Dark[\'"]')),
    );
  });

  test('picking the system default removes the key and resets GTK', () async {
    await boot('icon_theme = "Papirus"\n');
    store.start(config: config);

    store.select(null);
    expect(config.get<String>(['icon_theme']), isNull);
    expect(store.selected, isNull);
    expect(gtk.applied, ['Papirus', null]);
  });

  test('an unrelated config edit touches neither GTK nor a listener', () async {
    await boot('icon_theme = "Papirus"\n');
    store.start(config: config);
    var notified = 0;
    store.addListener(() => notified++);

    final asked = checks;
    config.set(['modules', 'clock', 'show_date'], true);
    config.set(['theme'], 'dracula');
    expect(gtk.applied, ['Papirus']);
    expect(notified, 0);
    // Nor the disk: this runs for every keystroke in every settings field.
    expect(checks, asked);
  });

  test('a theme that is not installed is not handed to GTK', () async {
    await boot('icon_theme = "Nope"\n');
    store.start(config: config);
    expect(store.selected, 'Nope');
    expect(store.selectedMissing, isTrue);
    // Not applied, and nothing to reset either.
    expect(gtk.applied, isEmpty);
  });

  test('switching to a theme that is not installed falls back', () async {
    await boot('icon_theme = "Papirus"\n');
    store.start(config: config);
    config.set(['icon_theme'], 'Nope');
    expect(store.selectedMissing, isTrue);
    expect(gtk.applied, ['Papirus', null]);
  });

  test('a rescan applies a theme installed since', () async {
    await boot('icon_theme = "Tela"\n');
    store.start(config: config);
    expect(store.selectedMissing, isTrue);

    installed.add('Tela');
    found = [...found, const InstalledIconTheme(id: 'Tela', name: 'Tela')];
    var notified = 0;
    store.addListener(() => notified++);
    await store.refresh();

    expect(store.selectedMissing, isFalse);
    expect(gtk.applied, ['Tela']);
    expect(store.themes!.map((t) => t.id), contains('Tela'));
    expect(notified, 1);
  });

  test('the key is trimmed, and a blank or mistyped one is no theme', () async {
    await boot('icon_theme = "  Papirus  "\n');
    store.start(config: config);
    expect(store.selected, 'Papirus');

    config.set(['icon_theme'], '   ');
    expect(store.selected, isNull);
    // A number where a name belongs costs the key, nothing else.
    config.set(['icon_theme'], 7);
    expect(store.selected, isNull);
    expect(gtk.applied, ['Papirus', null]);
  });

  test('a GTK that refuses is not asked again for the same theme', () async {
    gtk.works = false;
    await boot('icon_theme = "Papirus"\n');
    store.start(config: config);
    config.set(['modules', 'clock', 'show_date'], true);
    config.set(['modules', 'clock', 'show_date'], false);
    expect(gtk.applied, ['Papirus']);
  });

  group('the list of installed themes', () {
    test('is scanned once, on demand, and announced', () async {
      await boot();
      store.start(config: config);
      expect(store.themes, isNull);
      var notified = 0;
      store.addListener(() => notified++);

      store.ensureScanned();
      // Never synchronously: this is called from `initState`.
      expect(notified, 0);
      store.ensureScanned();
      await pumpEventQueue();

      expect(scans, 1);
      expect(store.themes, found);
      expect(notified, 1);
    });

    test('a rescan that finds the same themes notifies nobody', () async {
      await boot();
      store.start(config: config);
      await store.refresh();
      var notified = 0;
      store.addListener(() => notified++);
      await store.refresh();
      expect(scans, 2);
      expect(notified, 0);
    });

    test('a store bound to no config scans nothing', () async {
      await boot();
      store.ensureScanned();
      await pumpEventQueue();
      expect(scans, 0);
      // And has nowhere to write a pick.
      store.select('Papirus');
      expect(gtk.applied, isEmpty);
    });

    test('a scan that throws is an empty list', () async {
      await boot();
      store.dispose();
      store = AppIconThemeStore.forTesting(
        setting: gtk,
        installed: installed.contains,
        scan: () async => throw const FileSystemException('no'),
      );
      store.start(config: config);
      await store.refresh();
      expect(store.themes, isEmpty);
    });
  });

  test('the real setting answers, rather than throws, with no GTK', () async {
    await boot();
    // flutter_tester links no GTK: every symbol lookup fails.
    final real = GtkAppIconThemeSetting();
    expect(real.read(), isNull);
    expect(real.apply('Papirus'), isFalse);
    expect(real.apply(null), isFalse);
  });
}
