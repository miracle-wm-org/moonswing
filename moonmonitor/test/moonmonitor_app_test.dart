// The app: the view's leases and pages, the window around it, and `[modules.system_monitor]`
// read from the shell's configuration.

import 'dart:io';

import 'package:flutter/gestures.dart';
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

/// A press and release of a mouse [button] in the window.
Future<void> mouseButton(WidgetTester tester, int button) async {
  final gesture = await tester.startGesture(
    const Offset(600, 400),
    kind: PointerDeviceKind.mouse,
    buttons: button,
  );
  await gesture.up();
  await tester.pump();
}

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
    Finder page(String label) => find.descendant(
      of: find.byType(MoonswingSidebar<MonitorPage>),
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

    testWidgets('its sidebar switches between the overview and the '
        'processes, and folds to its icons', (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final stats = store();
      await pumpUnderHost(tester, MonitorView(active: true, store: stats));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();

      expect(find.text('Vitals'), findsOneWidget);
      expect(find.byType(MoonswingSearchField), findsNothing);

      // The pages are the sidebar's, as every Moonswing app's are: no tab
      // strip over them.
      expect(find.byType(MoonswingTab), findsNothing);
      await tester.tap(page('Processes'));
      await tester.pump();
      expect(find.byType(MoonswingSearchField), findsOneWidget);
      expect(find.text('firefox'), findsOneWidget);
      expect(find.text('Vitals'), findsNothing);

      await tester.tap(page('Overview'));
      await tester.pump();
      expect(find.text('Vitals'), findsOneWidget);

      // The mouse's back and forward buttons step through the pages shown.
      await mouseButton(tester, kBackMouseButton);
      expect(find.text('firefox'), findsOneWidget);
      expect(find.text('Vitals'), findsNothing);
      await mouseButton(tester, kForwardMouseButton);
      expect(find.text('Vitals'), findsOneWidget);

      await tester.tap(find.text('Collapse'));
      await tester.pump();
      expect(page('Processes'), findsNothing);
      expect(
        tester.getSize(find.byType(MoonswingSidebar<MonitorPage>)).width,
        kMoonswingSidebarCollapsedWidth,
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MoonswingTooltip && w.message == 'Expand',
        ),
      );
      await tester.pump();
      expect(page('Processes'), findsOneWidget);

      await pumpUnderHost(tester, const SizedBox());
    });

    testWidgets('its sidebar stays folded where opening it would leave a '
        'page too narrow', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final narrowest = kOverviewTabExtremes.first;
      tester.view.physicalSize = narrowest;
      final stats = store();
      await pumpUnderHost(
        tester,
        MonitorView(active: true, store: stats),
        size: narrowest,
      );
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();

      final sidebar = find.byType(MoonswingSidebar<MonitorPage>);
      expect(tester.getSize(sidebar).width, kMoonswingSidebarCollapsedWidth);
      // The fold button says why it will not open, and does nothing.
      final expand = find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'No room to expand',
      );
      expect(expand, findsOneWidget);
      await tester.tap(expand);
      await tester.pump();
      expect(tester.getSize(sidebar).width, kMoonswingSidebarCollapsedWidth);
      expect(tester.takeException(), isNull);

      // Given the room, it opens again on its own.
      final widest = kOverviewTabExtremes.last;
      tester.view.physicalSize = widest;
      await pumpUnderHost(
        tester,
        MonitorView(active: true, store: stats),
        size: widest,
      );
      await tester.pump();
      expect(tester.getSize(sidebar).width, kMoonswingSidebarWidth);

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
    // The header every Moonswing app's window has.
    expect(
      find.descendant(
        of: find.byType(MoonswingAppHeader),
        matching: find.text('Moonmonitor'),
      ),
      findsOneWidget,
    );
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
