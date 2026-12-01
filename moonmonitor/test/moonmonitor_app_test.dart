// The standalone app and what it shares with the overview's Monitor tab: the
// view's leases and pages, the window around it, and `[modules.system_monitor]`
// read from the shell's configuration.

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonmonitor/app/moonmonitor_app.dart';
import 'package:moonmonitor/app/moonmonitor_config.dart';
import 'package:moonmonitor/monitor/monitor_view.dart';
import 'package:moonmonitor/system/disk_reader.dart';
import 'package:moonmonitor/system/models.dart';
import 'package:moonmonitor/system/proc_reader.dart';
import 'package:moonmonitor/system/process_reader.dart';
import 'package:moonmonitor/system/process_sampler.dart';
import 'package:moonmonitor/system/system_monitor_config.dart';
import 'package:moonmonitor/system/system_stats_store.dart';

import 'monitor_harness.dart';

class _Sampler implements ProcessSampler {
  @override
  Future<List<ProcessRaw>> sample(Set<int> skipCmdlineFor) async => const [
    ProcessRaw(
      pid: 3412,
      name: 'firefox',
      ppid: 1,
      state: 'S',
      threads: 4,
      utimeTicks: 0,
      stimeTicks: 0,
      starttimeTicks: 0,
      rssKb: 2048,
      cmdline: '/usr/bin/firefox',
    ),
  ];
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('moonmonitor-app');
    final proc = Directory('${root.path}/proc')..createSync();
    File('${proc.path}/stat').writeAsStringSync(
      'cpu  0 0 0 0 0 0 0 0 0 0\ncpu0 0 0 0 0 0 0 0 0 0 0\nbtime 1700000000\n',
    );
    File(
      '${proc.path}/meminfo',
    ).writeAsStringSync('MemTotal: 1000000 kB\nMemAvailable: 400000 kB\n');
    File('${proc.path}/uptime').writeAsStringSync('100000.0 90000.0\n');
  });

  tearDown(() => root.deleteSync(recursive: true));

  SystemStatsStore store({
    SystemMonitorConfig config = const SystemMonitorConfig(),
  }) {
    final store = SystemStatsStore.forTesting(
      reader: ProcReader(
        procRoot: '${root.path}/proc',
        sysRoot: '${root.path}/proc',
      ),
      sampler: _Sampler(),
      // The real one forks `df`, which never completes in fake async.
      disks: DiskReader(runner: (_, _) async => ProcessResult(0, 0, '', '')),
      config: config,
    );
    addTearDown(store.dispose);
    return store;
  }

  group('[modules.system_monitor]', () {
    test('is read from the shell\'s configuration table', () {
      final config = moonmonitorConfigFrom({
        'modules': {
          'system_monitor': {
            'poll_seconds': 3,
            'temp_unit': 'fahrenheit',
            'cpu_percent_mode': 'core',
            'confirm_kill': false,
          },
        },
      });
      expect(config.pollSeconds, 3);
      expect(config.tempUnit, 'fahrenheit');
      expect(config.cpuPercentMode, CpuPercentMode.core);
      expect(config.confirmKill, isFalse);
    });

    test('a missing table, or a wrong one, is the defaults', () {
      expect(moonmonitorConfigFrom(const {}), const SystemMonitorConfig());
      expect(
        moonmonitorConfigFrom({'modules': 'nonsense'}),
        const SystemMonitorConfig(),
      );
      // A wrongly-typed value costs that key, never the table.
      final config = moonmonitorConfigFrom({
        'modules': {
          'system_monitor': {'poll_seconds': 'often', 'confirm_kill': false},
        },
      });
      expect(config.pollSeconds, const SystemMonitorConfig().pollSeconds);
      expect(config.confirmKill, isFalse);
    });

    test('applying the file hands it to the store, which hears the same '
        'table again as nothing', () {
      final stats = store();
      File(
        '${root.path}/config.toml',
      ).writeAsStringSync('[modules.system_monitor]\nkill_grace_seconds = 9\n');
      final config = MoonmonitorConfig(root.path, store: stats);
      var notified = 0;
      stats.addListener(() => notified++);

      config.apply();
      expect(stats.config.killGraceSeconds, 9);
      expect(notified, 1);

      config.apply();
      expect(notified, 1);
    });
  });

  group('MonitorView', () {
    // The vitals card has a "Processes" line of its own.
    Finder tab(String label) => find.descendant(
      of: find.byType(MoonswingTab),
      matching: find.text(label),
    );

    testWidgets('holds the store\'s leases only while active', (tester) async {
      final stats = store();
      await pumpUnderHost(tester, MonitorView(active: false, store: stats));
      expect(stats.isPolling, isFalse);

      await pumpUnderHost(tester, MonitorView(active: true, store: stats));
      expect(stats.isPolling, isTrue);

      await pumpUnderHost(tester, MonitorView(active: false, store: stats));
      expect(stats.isPolling, isFalse);

      // And lets go when it goes away while showing.
      await pumpUnderHost(tester, MonitorView(active: true, store: stats));
      await pumpUnderHost(tester, const SizedBox());
      expect(stats.isPolling, isFalse);
    });

    testWidgets('its tabs switch between the overview and the processes', (
      tester,
    ) async {
      final stats = store();
      await pumpUnderHost(tester, MonitorView(active: true, store: stats));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();

      expect(find.text('Vitals'), findsOneWidget);
      expect(find.byType(MoonswingSearchField), findsNothing);

      await tester.tap(tab('Processes'));
      await tester.pump();
      expect(find.byType(MoonswingSearchField), findsOneWidget);
      expect(find.text('firefox'), findsOneWidget);
      expect(find.text('Vitals'), findsNothing);

      await tester.tap(tab('Overview'));
      await tester.pump();
      expect(find.text('Vitals'), findsOneWidget);

      await pumpUnderHost(tester, const SizedBox());
    });
  });

  testWidgets('the app is the monitor in a window of its own', (tester) async {
    tester.view.physicalSize = const Size(1100, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stats = store();
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);

    await tester.pumpWidget(MoonmonitorApp(settings: settings, store: stats));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Moonmonitor'), findsOneWidget);
    expect(find.text('CPU'), findsOneWidget);
    // A window on screen is a view showing: it polls.
    expect(stats.isPolling, isTrue);

    // Drawn in the theme the shell's settings name.
    settings.value = MoonswingSettings(
      style: styleFromTheme(const {'accent': '#3366FF'}),
    );
    await tester.pump();
    expect(
      MoonswingStyle.of(tester.element(find.byType(MonitorView))).accent,
      const Color(0xFF3366FF),
    );

    await tester.pumpWidget(const SizedBox());
    expect(stats.isPolling, isFalse);
  });
}
