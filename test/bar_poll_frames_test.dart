// A poll that changes nothing on screen must not ask for a frame: every bar and
// background on every monitor shares one, so an idle module that rebuilds is
// all of them drawn again.

import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonmonitor/system/models.dart';
import 'package:moonmonitor/system/proc_reader.dart';
import 'package:moonmonitor/system/process_sampler.dart';
import 'package:moonmonitor/system/system_stats_store.dart';
import 'package:moonswing/modules/system_monitor.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/network/network_status.dart';

class _NoProcesses implements ProcessSampler {
  @override
  Future<List<ProcessRaw>> sample(Set<int> skipCmdlineFor) async => const [];
}

NetworkInfo _wifi({String name = 'home', int signal = 60, String ip = ''}) =>
    NetworkInfo(
      type: NetworkType.wifi,
      name: name,
      signal: signal,
      ip: ip,
      prefix: 24,
    );

void main() {
  group('NetworkStatusStore', () {
    late NetworkInfo answer;
    late NetworkStatusStore store;
    late int notified;

    setUp(() async {
      answer = _wifi();
      store = NetworkStatusStore.forTesting(query: () async => answer);
      notified = 0;
      store.addListener(() => notified++);
      store.acquire();
      await pumpEventQueue();
    });

    tearDown(() {
      store.release();
      store.dispose();
    });

    test('the first reading is announced', () {
      expect(notified, 1);
      expect(store.info.name, 'home');
    });

    test('an unchanged poll is not', () async {
      answer = _wifi();
      await store.refresh();
      expect(notified, 1);
    });

    test('a signal that wobbled is kept but not announced', () async {
      answer = _wifi(signal: 57);
      await store.refresh();
      expect(notified, 1);
      expect(store.info.signal, 57);
    });

    test('another network, address or no network at all is', () async {
      answer = _wifi(name: 'work');
      await store.refresh();
      expect(notified, 2);
      answer = _wifi(name: 'work', ip: '10.0.0.3');
      await store.refresh();
      expect(notified, 3);
      answer = NetworkInfo.none;
      await store.refresh();
      expect(notified, 4);
    });
  });

  testWidgets('the system monitor asks for a frame only when its text moves',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('bar_poll_frames');
    addTearDown(() => root.deleteSync(recursive: true));
    void writeCpu({required int user, required int idle}) =>
        File('${root.path}/stat').writeAsStringSync(
          'cpu  $user 0 0 $idle 0 0 0 0 0 0\n'
          'cpu0 $user 0 0 $idle 0 0 0 0 0 0\n',
        );

    writeCpu(user: 0, idle: 0);
    final store = SystemStatsStore.forTesting(
      reader: ProcReader(procRoot: root.path, sysRoot: root.path),
      sampler: _NoProcesses(),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeScope(
          theme: const ThemeConfig(),
          child: BarScope(
            anchor: 'top',
            child: Center(child: SystemMonitor(store: store)),
          ),
        ),
      ),
    );

    writeCpu(user: 250, idle: 750);
    await store.tickForTesting();
    await tester.pump();
    expect(find.text('25%'), findsOneWidget);

    // 25.2% over the next interval: the graphs' news, not the button's.
    var notified = 0;
    store.addListener(() => notified++);
    writeCpu(user: 502, idle: 1498);
    await store.tickForTesting();
    expect(notified, 1);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);

    writeCpu(user: 1002, idle: 1998);
    await store.tickForTesting();
    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(store.isPolling, isFalse);
    store.dispose();
  });
}
