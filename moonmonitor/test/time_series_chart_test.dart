import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonmonitor/monitor/time_series_chart.dart';

import 'monitor_harness.dart';

const _chartKey = Key('chart');

/// A chart of [capacity] slots holding [values], the newest taken at 12:00:10
/// and each one a second before the next.
Widget _chart(
  List<double> values, {
  int capacity = 10,
  List<ChartSeries> extra = const [],
}) {
  final newest = DateTime(2026, 12, 2, 12, 0, 10);
  return Center(
    child: SizedBox(
      width: 450,
      child: TimeSeriesChart(
        key: _chartKey,
        series: [
          ChartSeries(
            values: values,
            color: const Color(0xFF3366FF),
            label: 'CPU',
            format: (v) => '${v.toStringAsFixed(1)}%',
          ),
          ...extra,
        ],
        times: [
          for (var i = 0; i < values.length; i++)
            newest.subtract(Duration(seconds: values.length - 1 - i)),
        ],
        capacity: capacity,
        height: 100,
      ),
    ),
  );
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

/// The point [fraction] of the way across the chart, halfway down — kept half
/// a pixel inside, since a box's right edge is not in it.
Offset _across(WidgetTester tester, double fraction) {
  final rect = tester.getRect(find.byKey(_chartKey));
  final x = (rect.left + rect.width * fraction)
      .clamp(rect.left + 0.5, rect.right - 0.5);
  return Offset(x, rect.center.dy);
}

void main() {
  group('chartSlotAt', () {
    test('snaps to the nearest sample', () {
      // Ten slots across 450px: one every 50px.
      expect(chartSlotAt(0, 450, 10), 0);
      expect(chartSlotAt(24, 450, 10), 0);
      expect(chartSlotAt(26, 450, 10), 1);
      expect(chartSlotAt(450, 450, 10), 9);
    });

    test('never answers a slot off either edge', () {
      expect(chartSlotAt(-30, 450, 10), 0);
      expect(chartSlotAt(900, 450, 10), 9);
    });

    test('a chart with no positions has no slot', () {
      expect(chartSlotAt(10, 450, 1), isNull);
      expect(chartSlotAt(10, 0, 10), isNull);
      expect(chartSlotAt(double.nan, 450, 10), isNull);
    });
  });

  group('chartIndexAt', () {
    test('right-aligns a buffer still filling', () {
      // Four samples in ten slots occupy slots 6 to 9.
      expect(chartIndexAt(9, 10, 4), 3);
      expect(chartIndexAt(6, 10, 4), 0);
      expect(chartIndexAt(5, 10, 4), isNull);
    });

    test('a full buffer maps slot for slot', () {
      expect(chartIndexAt(0, 10, 10), 0);
      expect(chartIndexAt(9, 10, 10), 9);
    });
  });

  group('hovering', () {
    testWidgets('reads out the value and time under the pointer',
        (tester) async {
      await pumpUnderHost(tester, _chart([10, 20, 30, 40, 50]));
      final mouse = await _mouse(tester);

      expect(find.text('CPU'), findsNothing);

      // The newest sample, at the right edge.
      await mouse.moveTo(_across(tester, 1));
      await tester.pump();
      expect(find.text('CPU'), findsOneWidget);
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('12:00:10  ·  now'), findsOneWidget);

      // Two slots back: 450 / 9 = 50px a slot.
      await mouse.moveTo(_across(tester, 1) - const Offset(100, 0));
      await tester.pump();
      expect(find.text('30.0%'), findsOneWidget);
      expect(find.text('12:00:08  ·  2s ago'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reads every series at the same moment', (tester) async {
      await pumpUnderHost(
        tester,
        _chart(
          [10, 20, 30],
          extra: [
            ChartSeries(
              values: const [1, 2, 3],
              color: const Color(0xFFFF6633),
              label: 'Up',
              format: (v) => '${v.round()} B/s',
            ),
          ],
        ),
      );
      final mouse = await _mouse(tester);

      await mouse.moveTo(_across(tester, 1));
      await tester.pump();
      expect(find.text('30.0%'), findsOneWidget);
      expect(find.text('Up'), findsOneWidget);
      expect(find.text('3 B/s'), findsOneWidget);
    });

    testWidgets('shows nothing over the part not filled yet', (tester) async {
      await pumpUnderHost(tester, _chart([10, 20, 30]));
      final mouse = await _mouse(tester);

      await mouse.moveTo(_across(tester, 0.05));
      await tester.pump();
      expect(find.text('CPU'), findsNothing);
    });

    testWidgets('goes when the pointer leaves', (tester) async {
      await pumpUnderHost(tester, _chart([10, 20, 30]));
      final mouse = await _mouse(tester);

      await mouse.moveTo(_across(tester, 1));
      await tester.pump();
      expect(find.text('CPU'), findsOneWidget);

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.text('CPU'), findsNothing);
    });

    testWidgets('keeps the readout inside the chart at either edge',
        (tester) async {
      await pumpUnderHost(
        tester,
        _chart([for (var i = 0; i < 10; i++) i * 10.0]),
      );
      final mouse = await _mouse(tester);
      final chart = tester.getRect(find.byKey(_chartKey));

      for (final fraction in [0.0, 1.0]) {
        await mouse.moveTo(_across(tester, fraction));
        await tester.pump();
        final readout = tester.getRect(find.ancestor(
          of: find.text('CPU'),
          matching: find.byType(Container),
        ).first);
        expect(readout.left, greaterThanOrEqualTo(chart.left));
        expect(readout.right, lessThanOrEqualTo(chart.right));
      }
    });

    testWidgets('follows new samples under a resting pointer',
        (tester) async {
      await pumpUnderHost(tester, _chart([10, 20, 30]));
      final mouse = await _mouse(tester);

      await mouse.moveTo(_across(tester, 1));
      await tester.pump();
      expect(find.text('30.0%'), findsOneWidget);

      await pumpUnderHost(tester, _chart([10, 20, 30, 40]));
      expect(find.text('40.0%'), findsOneWidget);
    });

    testWidgets('leaves nothing animating', (tester) async {
      await pumpUnderHost(tester, _chart([10, 20, 30]));
      final mouse = await _mouse(tester);

      await mouse.moveTo(_across(tester, 1));
      await tester.pumpAndSettle();
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
    });
  });
}
