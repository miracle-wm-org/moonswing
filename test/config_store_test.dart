import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:toml/toml.dart';
import 'package:moonswing_core/config_store.dart';

/// End-to-end test of the settings write layer against a real temp file.
///
/// Uses [ConfigStore.loadFrom] with an isolated temp directory so it never
/// touches the user's real `~/.config/moonswing/config.toml`.
void main() {
  late Directory tempDir;
  late String path;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gs_config_store_test');
    path = '${tempDir.path}/config.toml';
    await File(path).writeAsString('''
theme = "dracula"

[modules.weather]
unit = "fahrenheit"
refresh_minutes = 10

[panels.top.layout]
right = ["battery", "clock"]
''');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('loads, mutates nested keys and lists, and writes back atomically',
      () async {
    final store = await ConfigStore.loadFrom(path);

    // Reads existing values.
    expect(store.get<String>(['theme']), 'dracula');
    expect(store.get<num>(['modules', 'weather', 'refresh_minutes']), 10);
    expect(store.getList<String>(['panels', 'top', 'layout', 'right']),
        ['battery', 'clock']);

    // Mutates a scalar, creates a brand-new nested key, and replaces a list.
    // A top-level scalar beside the tables: TOML requires it be emitted
    // before them, so this also guards the writer's key ordering.
    store.set(['theme'], 'glassy');
    store.set(['modules', 'weather', 'unit'], 'celsius');
    store.set(['modules', 'clock', 'show_date'], true); // new table
    store.set(['panels', 'top', 'layout', 'right'], ['clock', 'battery']);

    await store.save();

    // Re-read the file fresh from disk.
    final reparsed = (await TomlDocument.load(path)).toMap();
    expect(reparsed['theme'], 'glassy');
    expect(reparsed['modules']['weather']['unit'], 'celsius');
    expect(reparsed['modules']['clock']['show_date'], true);
    expect(reparsed['panels']['top']['layout']['right'], ['clock', 'battery']);

    // Atomic write leaves no temp file behind.
    expect(
      tempDir.listSync().where((e) => e.path.endsWith('.tmp')),
      isEmpty,
    );

    // A second store instance sees the persisted changes (round-trip).
    final reopened = await ConfigStore.loadFrom(path);
    expect(reopened.get<String>(['theme']), 'glassy');

    store.dispose();
    reopened.dispose();
  });

  test('appConfig derives a typed config from the live in-memory map',
      () async {
    final store = await ConfigStore.loadFrom(path);

    expect(store.appConfig.themeName, 'dracula');
    expect(store.appConfig.panels['top']?.layout.right, ['battery', 'clock']);

    // A live edit is reflected immediately, without touching disk.
    store.set(['theme'], 'glassy');
    store.set(['panels', 'top', 'layout', 'right'], ['clock']);

    expect(store.appConfig.themeName, 'glassy');
    expect(store.appConfig.panels['top']?.layout.right, ['clock']);

    store.dispose();
  });

  test('needsRestart ignores panels, which are recreated live', () async {
    final store = await ConfigStore.loadFrom(path);
    expect(store.needsRestart, isFalse);

    store.set(['theme'], 'glassy');
    store.set(['panels', 'top', 'layout', 'right'], ['clock']);
    store.set(['panels', 'top', 'padding_horizontal'], 20);
    // Window geometry, an added panel and a removed one: all live now.
    store.set(['panels', 'top', 'anchor'], 'bottom');
    store.set(['panels', 'top', 'height'], 40);
    store.set(['panels', 'top', 'layer'], 'overlay');
    store.set(['panels', 'side', 'anchor'], 'left');
    store.remove(['panels', 'top']);
    expect(store.needsRestart, isFalse);

    store.dispose();
  });

  test('needsRestart flags background-layer presence', () async {
    // The wallpaper half needs a config that has *no* background surface yet,
    // and since the desktop grid is on by default that means saying so: a
    // config silent about `[desktop]` already has the surface, and adding a
    // wallpaper to one that exists is live (see the builder in main.dart,
    // which follows `LiveConfigScope` for everything but the surface itself).
    final gridless = '${tempDir.path}/gridless.toml';
    await File(gridless).writeAsString('''
[panels.top]
anchor = "top"
height = 32

[desktop]
enabled = false
''');
    final store2 = await ConfigStore.loadFrom(gridless);
    expect(store2.needsRestart, isFalse);
    store2.set(['background', 'entries'], [
      {'path': '/tmp/w.jpg', 'shown': true}
    ]);
    expect(store2.needsRestart, isTrue);
    store2.dispose();
  });

  // The signature encodes whether the background *surface* exists, not the two
  // inputs to that decision, so enabling the grid on a config that already has
  // a wallpaper must not demand a restart.
  test('needsRestart tracks the background surface, not its two causes',
      () async {
    final bare = Directory.systemTemp.createTempSync('gs_config_store_desktop');
    final barePath = '${bare.path}/config.toml';
    File(barePath).writeAsStringSync('''
[panels.top]
anchor = "top"
height = 32

[desktop]
enabled = false
''');

    // No wallpaper, no grid -> enabling the grid creates the surface.
    final store = await ConfigStore.loadFrom(barePath);
    expect(store.needsRestart, isFalse);
    store.set(['desktop', 'enabled'], true);
    expect(store.needsRestart, isTrue);
    // ...and turning it back off destroys it again.
    store.set(['desktop', 'enabled'], false);
    expect(store.needsRestart, isFalse);
    store.dispose();

    // The grid is on by default, so a config that names no `[desktop]` section
    // already has the surface: the signature must agree with the typed config
    // main() built it from, or the first unrelated edit raises the banner.
    File(barePath).writeAsStringSync('''
[panels.top]
anchor = "top"
height = 32
''');
    final implicit = await ConfigStore.loadFrom(barePath);
    implicit.set(['desktop', 'enabled'], true);
    expect(implicit.needsRestart, isFalse);
    implicit.set(['desktop', 'enabled'], false);
    expect(implicit.needsRestart, isTrue);
    implicit.dispose();

    // A wallpaper already forces the surface, so the grid is free.
    File(barePath).writeAsStringSync('''
[panels.top]
anchor = "top"
height = 32

[[background.entries]]
path = "/tmp/w.jpg"
shown = true
''');
    final withWallpaper = await ConfigStore.loadFrom(barePath);
    withWallpaper.set(['desktop', 'enabled'], true);
    expect(withWallpaper.needsRestart, isFalse);

    // Grid geometry and the item list are live, never restart-only.
    withWallpaper.set(['desktop', 'cell_width'], 120);
    withWallpaper.set(['desktop', 'items'], [
      {'kind': 'file', 'target': '/tmp/a.txt', 'column': 0, 'row': 0}
    ]);
    expect(withWallpaper.needsRestart, isFalse);
    withWallpaper.dispose();

    bare.deleteSync(recursive: true);
  });

  // What the Panels & Layout remove button does: one call drops the whole
  // `[panels.<name>]` sub-table. The shell takes the bar down live, so no
  // restart is asked for.
  test('removing a panel drops its whole table without demanding a restart',
      () async {
    // Two panels on disk, so the removal is of a panel that was there at load.
    final seed = await ConfigStore.loadFrom(path);
    seed.set(['panels', 'bottom', 'anchor'], 'bottom');
    await seed.save();
    seed.dispose();

    final store = await ConfigStore.loadFrom(path);
    expect(store.panelNames, containsAll(<String>['top', 'bottom']));
    expect(store.needsRestart, isFalse);

    // One call takes the whole sub-table, `[panels.top.layout]` included.
    store.remove(['panels', 'top']);
    expect(store.panelNames, ['bottom']);
    expect(store.needsRestart, isFalse);

    await store.save();
    final reparsed = (await TomlDocument.load(path)).toMap();
    expect((reparsed['panels'] as Map).containsKey('top'), isFalse);
    expect((reparsed['panels'] as Map).containsKey('bottom'), isTrue);
    store.dispose();
  });

  test('remove deletes a key and persists', () async {
    final store = await ConfigStore.loadFrom(path);
    store.remove(['modules', 'weather', 'refresh_minutes']);
    await store.save();
    final reparsed = (await TomlDocument.load(path)).toMap();
    expect(
        (reparsed['modules']['weather'] as Map).containsKey('refresh_minutes'),
        isFalse);
    store.dispose();
  });

  group('two writers — the shell and Moonsettings', () {
    test("adopts the other's write, keeping its own unsaved edits", () async {
      final shell = await ConfigStore.loadFrom(path);
      final settings = await ConfigStore.loadFrom(path);
      var notified = 0;
      shell.addListener(() => notified++);

      // The shell has an edit still in its debounce when Moonsettings writes.
      shell.set(['modules', 'clock', 'show_date'], false);
      notified = 0;
      settings.set(['theme'], 'nord');
      await settings.save();

      await shell.reread();
      expect(shell.get<String>(['theme']), 'nord');
      expect(shell.get<bool>(['modules', 'clock', 'show_date']), isFalse);
      expect(notified, 1);

      // And the shell's own write keeps Moonsettings' change.
      await shell.save();
      final reparsed = (await TomlDocument.load(path)).toMap();
      expect(reparsed['theme'], 'nord');
      expect(reparsed['modules']['clock']['show_date'], false);

      shell.dispose();
      settings.dispose();
    });

    test('an edit made while a write is under way is not dropped', () async {
      final store = await ConfigStore.loadFrom(path);
      store.set(['theme'], 'glassy');

      // Hold the write of the temporary file open, so an edit lands between
      // the document being encoded and the file being renamed into place.
      final started = Completer<void>();
      final release = Completer<void>();
      late Future<void> saving;
      IOOverrides.runWithIOOverrides(
        () => saving = store.save(),
        _GatedTempWrites(started, release.future),
      );
      await started.future;
      store.set(['modules', 'clock', 'show_date'], false);
      release.complete();
      await saving;

      // Moonsettings writes before this store's next save.
      final other = await ConfigStore.loadFrom(path);
      other.set(['theme'], 'nord');
      await other.save();
      other.dispose();

      await store.reread();
      expect(store.get<String>(['theme']), 'nord');
      expect(store.get<bool>(['modules', 'clock', 'show_date']), isFalse);
      store.dispose();
    });

    test("its own write reads back as nothing new", () async {
      final store = await ConfigStore.loadFrom(path);
      store.set(['theme'], 'glassy');
      await store.save();
      var notified = 0;
      store.addListener(() => notified++);
      await store.reread();
      expect(notified, 0);
      store.dispose();
    });

    test("a save brings in a write it has not heard of yet", () async {
      final shell = await ConfigStore.loadFrom(path);
      final settings = await ConfigStore.loadFrom(path);
      settings.remove(['modules', 'weather', 'refresh_minutes']);
      await settings.save();

      // No reread: the shell writes straight over the file.
      shell.set(['theme'], 'glassy');
      await shell.save();
      final reparsed = (await TomlDocument.load(path)).toMap();
      expect(reparsed['theme'], 'glassy');
      expect(
        (reparsed['modules']['weather'] as Map).containsKey('refresh_minutes'),
        isFalse,
      );
      shell.dispose();
      settings.dispose();
    });

    test('a file that does not parse is left until it does', () async {
      final store = await ConfigStore.loadFrom(path);
      await File(path).writeAsString('theme = "nord'); // half a value
      await store.reread();
      expect(store.get<String>(['theme']), 'dracula');
      store.dispose();
    });

    test("Moonsettings' restart banner is about the running shell", () async {
      final baseline = '${tempDir.path}/runtime/config-restart-baseline';
      final shell = await ConfigStore.loadFrom(path);
      await shell.publishRestartBaseline(path: baseline);

      final settings = await ConfigStore.loadFrom(path);
      await settings.followRestartBaseline(path: baseline);
      expect(settings.needsRestart, isFalse);
      settings.set(['shortcuts', 'launcher'], 'super+space');
      expect(settings.needsRestart, isTrue);
      await settings.save();
      settings.dispose();

      // Reopened, Moonsettings still owes the shell its restart: the baseline
      // is the shell's, not this app's own load.
      final reopened = await ConfigStore.loadFrom(path);
      await reopened.followRestartBaseline(path: baseline);
      expect(reopened.needsRestart, isTrue);
      reopened.dispose();
      shell.dispose();
    });

    test('the baseline carries the shortcuts the shell registered', () async {
      final baseline = '${tempDir.path}/runtime/config-restart-baseline';
      await File(path).writeAsString(
        '[shortcuts]\nlauncher = "super+d"\n',
        mode: FileMode.append,
      );
      final shell = await ConfigStore.loadFrom(path);
      await shell.publishRestartBaseline(path: baseline);

      final settings = await ConfigStore.loadFrom(path);
      await settings.followRestartBaseline(path: baseline);
      expect(settings.shellShortcuts, {'launcher': 'super+d'});
      // Not known until the compositor has answered the shell.
      expect(settings.shellGlobalShortcuts, isNull);

      // Rebound in the file: the running shell still holds the old key.
      settings.set(['shortcuts', 'launcher'], 'super+space');
      expect(settings.shellShortcuts, {'launcher': 'super+d'});
      expect(settings.needsRestart, isTrue);

      final heard = Completer<void>();
      settings.addListener(() {
        if (settings.shellGlobalShortcuts != null && !heard.isCompleted) {
          heard.complete();
        }
      });
      await shell.publishGlobalShortcuts(available: false);
      await heard.future.timeout(const Duration(seconds: 5));
      expect(settings.shellGlobalShortcuts, isFalse);
      expect(settings.shellShortcuts, {'launcher': 'super+d'});
      settings.dispose();
      shell.dispose();
    });

    test('nothing is published about shortcuts before a baseline', () async {
      final baseline = '${tempDir.path}/runtime/config-restart-baseline';
      final shell = await ConfigStore.loadFrom(path);
      await shell.publishGlobalShortcuts(available: true);
      expect(File(baseline).existsSync(), isFalse);
      // The baseline, once published, carries what was already known.
      await shell.publishRestartBaseline(path: baseline);
      final json = jsonDecode(await File(baseline).readAsString()) as Map;
      expect(json['pid'], pid);
      expect(json['global_shortcuts'], isTrue);
      shell.dispose();
    });

    test("an older shell's two-line baseline is still read", () async {
      final baseline = '${tempDir.path}/runtime/config-restart-baseline';
      final shell = await ConfigStore.loadFrom(path);
      await shell.publishRestartBaseline(path: baseline);
      final signature =
          (jsonDecode(await File(baseline).readAsString()) as Map)['signature']
              as String;
      await File(baseline).writeAsString('$pid\n$signature');

      final settings = await ConfigStore.loadFrom(path);
      await settings.followRestartBaseline(path: baseline);
      expect(settings.needsRestart, isFalse);
      // It said nothing of its shortcuts, so the sheet has none to compare.
      expect(settings.shellShortcuts, isNull);
      expect(settings.shellGlobalShortcuts, isNull);
      settings.set(['shortcuts', 'launcher'], 'super+space');
      expect(settings.needsRestart, isTrue);
      settings.dispose();
      shell.dispose();
    });

    test('with no shell running, nothing needs a restart', () async {
      final settings = await ConfigStore.loadFrom(path);
      await settings.followRestartBaseline(
        path: '${tempDir.path}/runtime/none',
      );
      settings.set(['shortcuts', 'launcher'], 'super+space');
      expect(settings.needsRestart, isFalse);
      settings.dispose();
    });

    test('watch follows a write from another process', () async {
      final store = await ConfigStore.loadFrom(path);
      await store.watch();
      final changed = Completer<void>();
      store.addListener(() {
        if (!changed.isCompleted) changed.complete();
      });
      final other = await ConfigStore.loadFrom(path);
      other.set(['theme'], 'nord');
      await other.save();
      await changed.future.timeout(const Duration(seconds: 5));
      expect(store.get<String>(['theme']), 'nord');
      store.dispose();
      other.dispose();
    });
  });
}

/// Gates `writeAsString` on the store's temporary file: [started] completes
/// when the write begins, and it finishes once [release] does.
final class _GatedTempWrites extends IOOverrides {
  _GatedTempWrites(this.started, this.release);

  final Completer<void> started;
  final Future<void> release;

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('.tmp') ? _GatedFile(file, this) : file;
  }
}

class _GatedFile implements File {
  _GatedFile(this._inner, this._gate);

  final File _inner;
  final _GatedTempWrites _gate;

  @override
  String get path => _inner.path;

  @override
  Directory get parent => _inner.parent;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    if (!_gate.started.isCompleted) _gate.started.complete();
    await _gate.release;
    return _inner.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  Future<File> rename(String newPath) => _inner.rename(newPath);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
