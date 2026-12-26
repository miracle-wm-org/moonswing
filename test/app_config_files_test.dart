// Each app's configuration in a file of its own, behind the one document the
// shell and Moonsettings read and edit.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_host/app_config.dart';
import 'package:toml/toml.dart';

void main() {
  late Directory home;
  String path(String app) => '${home.path}/$app/config.toml';
  File write(String app, String text) => File(path(app))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  Map<String, dynamic> read(String app) =>
      TomlDocument.parse(File(path(app)).readAsStringSync()).toMap();
  Future<ConfigStore> open() =>
      ConfigStore.loadFrom(path('moonswing'), configHome: home.path);

  setUp(() => home = Directory.systemTemp.createTempSync('app_config_files'));
  tearDown(() => home.deleteSync(recursive: true));

  test("an app's tables are read out of its own file", () async {
    write('moonswing', 'theme = "nord"\n');
    write('mooncal', '[calendar]\nweek_start = "monday"\n');
    write('moonlab', '[github]\nscopes = "repo"\n');
    write('moonmonitor', '[system_monitor]\npoll_seconds = 4\n');
    final store = await open();
    expect(store.get<String>(['theme']), 'nord');
    expect(store.appConfig.calendar.weekStart, DateTime.monday);
    expect(store.get<String>(['modules', 'github', 'scopes']), 'repo');
    expect(store.get<int>(['modules', 'system_monitor', 'poll_seconds']), 4);
    store.dispose();
  });

  test('an edit writes the file that holds it, and no other', () async {
    const shell = '# mine\ntheme = "nord"\n';
    write('moonswing', shell);
    write('moonlab', 'future = 1\n[code]\nstale_days = 3\n');
    final store = await open();
    store.set(['modules', 'github', 'show_count'], false);
    store.set(['calendar', 'week_start'], 'monday');
    await store.save();

    expect(File(path('moonswing')).readAsStringSync(), shell);
    expect(read('moonlab'), {
      'future': 1, // what this build does not know is kept
      'code': {'stale_days': 3},
      'github': {'show_count': false},
    });
    expect(read('mooncal'), {
      'calendar': {'week_start': 'monday'},
    });
    expect(File(path('moonmonitor')).existsSync(), isFalse);

    store.set(['theme'], 'glassy');
    store.remove(['modules', 'github', 'show_count']);
    await store.save();
    expect(read('moonswing'), {'theme': 'glassy'});
    expect(read('moonlab')['github'], isEmpty);
    store.dispose();
  });

  test('an edit queued at dispose reaches the app\'s file', () async {
    final store = await open();
    store.set(['code', 'stale_days'], 9);
    store.dispose();
    expect(read('moonlab')['code'], {'stale_days': 9});
    expect(File(path('moonswing')).existsSync(), isFalse);
  });

  group('tables the shell\'s file still has', () {
    const legacy = '''
# my config
theme = "nord"

[modules.system_monitor] # the machine
poll_seconds = 4

# the clock
[modules.clock]
show_date = true # yes

[google]
calendars = ["a"]

# clocks
[[calendar.world_clocks]]
zone = "Europe/London"

[[calendar.world_clocks]]
zone = "Asia/Tokyo"

# the end
[lock]
show_username = true
''';

    test('are moved, and nothing else in it is touched', () async {
      write('moonswing', legacy);
      final store = await open();
      final before = store.appConfig;
      await store.moveAppTables();

      expect(File(path('moonswing')).readAsStringSync(), '''
# my config
theme = "nord"

# the clock
[modules.clock]
show_date = true # yes

# the end
[lock]
show_username = true
''');
      expect(read('mooncal'), {
        'google': {
          'calendars': ['a'],
        },
        'calendar': {
          'world_clocks': [
            {'zone': 'Europe/London'},
            {'zone': 'Asia/Tokyo'},
          ],
        },
      });
      expect(read('moonmonitor'), {
        'system_monitor': {'poll_seconds': 4},
      });
      expect(store.appConfig, before);
      store.dispose();

      final again = await open();
      expect(again.appConfig, before);
      again.dispose();
    });

    test('are moved when spelt inline, which cannot be cut out', () async {
      write('moonswing', 'theme = "nord"\ncode = { stale_days = 3 }\n');
      final store = await open();
      await store.moveAppTables();
      expect(read('moonswing'), {'theme': 'nord'});
      expect(read('moonlab'), {
        'code': {'stale_days': 3},
      });
      store.dispose();
    });

    test('lose to the app\'s own', () async {
      write('moonswing', '[code]\nstale_days = 3\n');
      write('moonlab', '[code]\nstale_days = 5\n');
      final store = await open();
      expect(store.get<int>(['code', 'stale_days']), 5);
      store.dispose();
    });

    test('stay where they are when the app\'s file cannot be written',
        () async {
      write('moonswing', '[code]\nstale_days = 3\n');
      // A file where Moonlab's folder would be.
      File('${home.path}/moonlab').writeAsStringSync('');
      final store = await open();
      await store.moveAppTables();
      store.set(['theme'], 'nord');
      await store.save();
      expect(read('moonswing'), {
        'theme': 'nord',
        'code': {'stale_days': 3},
      });
      store.dispose();
    });

    test('do not overwrite an app\'s file that does not parse', () async {
      write('moonswing', '[code]\nstale_days = 3\n');
      write('moonlab', '[code\nstale_days = 5\n');
      final store = await open();
      await store.moveAppTables();
      expect(store.get<int>(['code', 'stale_days']), 3);
      expect(read('moonswing')['code'], {'stale_days': 3});
      expect(File(path('moonlab')).readAsStringSync(), startsWith('[code\n'));
      store.dispose();
    });
  });

  test('another process\'s write to an app\'s file is followed', () async {
    final shell = await open();
    await shell.watch();
    final settings = await open();
    shell.set(['code', 'stale_days'], 9);
    final heard = Completer<void>();
    shell.addListener(() {
      if (!heard.isCompleted) heard.complete();
    });
    settings.set(['code', 'shipped_days'], 2);
    await settings.save();
    await heard.future.timeout(const Duration(seconds: 5));
    // Its own unsaved edit is laid over the other's.
    expect(shell.get<Map>(['code']), {'stale_days': 9, 'shipped_days': 2});
    shell.dispose();
    settings.dispose();
  });

  test('the default config leaves the apps\' tables to the apps', () {
    final shell = TomlDocument.parse(buildDefaultConfig('/home/u')).toMap();
    for (final table in AppConfigTable.values) {
      expect(configValueAt(shell, table.path), isNull, reason: table.key);
    }
  });
}
