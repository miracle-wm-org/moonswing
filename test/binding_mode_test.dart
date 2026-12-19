import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miracle/miracle.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing/binding_mode/binding_mode_store.dart';
import 'package:moonswing/modules/mode.dart';
import 'package:moonswing/scopes.dart';

import 'tap_target.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: ThemeScope(
    theme: const ThemeConfig(),
    child: Center(child: child),
  ),
);

/// Lets a store's answer land and the frame it asks for be drawn: the
/// answer arrives in a microtask after the first frame's.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

ModeEvent _mode(String mode) => ModeEvent(mode: mode, pangoMarkup: true);

/// A connection the store can be pointed at, recording what it was asked.
class _FakeCompositor {
  _FakeCompositor({this.mode = 'default'});

  String mode;
  Object? readError;
  final events = StreamController<Event>.broadcast();
  int subscribes = 0;
  int reads = 0;

  /// When set, the next read waits on it instead of answering at once.
  Completer<void>? holdRead;

  late final BindingModeSource source = BindingModeSource(
    token: Object(),
    events: events.stream,
    subscribe: () async => subscribes++,
    readMode: () async {
      reads++;
      final hold = holdRead;
      holdRead = null;
      final answer = mode;
      if (hold != null) await hold.future;
      if (readError case final error?) throw error;
      return answer;
    },
  );

  void emit(String next) {
    mode = next;
    events.add(_mode(next));
  }
}

void main() {
  group('BindingModeStore', () {
    test('asks nothing of the compositor until a lease is taken', () async {
      final compositor = _FakeCompositor();
      final store = BindingModeStore.forTesting()
        ..attachSource(compositor.source);
      await pumpEventQueue();
      expect(compositor.subscribes, 0);
      expect(compositor.reads, 0);
      expect(store.mode, isNull);
    });

    test('the first lease subscribes, then reads', () async {
      final compositor = _FakeCompositor(mode: 'resize');
      final store = BindingModeStore.forTesting()
        ..attachSource(compositor.source);
      var notified = 0;
      store.addListener(() => notified++);

      store.acquire();
      // Never synchronously: acquire runs inside a widget's initState.
      expect(notified, 0);
      await pumpEventQueue();

      expect(compositor.subscribes, 1);
      expect(compositor.reads, 1);
      expect(store.mode, 'resize');
      expect(notified, 1);

      // A second bar shares the one subscription and the one answer.
      store.acquire();
      await pumpEventQueue();
      expect(compositor.subscribes, 1);
      expect(compositor.reads, 1);
    });

    test(
      'follows the mode event, and an unchanged mode wakes nobody',
      () async {
        final compositor = _FakeCompositor();
        final store = BindingModeStore.forTesting()
          ..attachSource(compositor.source)
          ..acquire();
        await pumpEventQueue();
        var notified = 0;
        store.addListener(() => notified++);

        compositor.emit('overview');
        await pumpEventQueue();
        expect(store.mode, 'overview');
        expect(notified, 1);

        compositor.emit('overview');
        await pumpEventQueue();
        expect(notified, 1);

        // Other events are not the mode.
        compositor.events.add(TickEvent(first: false, payload: ''));
        await pumpEventQueue();
        expect(notified, 1);
      },
    );

    test(
      'an event that overtakes the first read is not undone by it',
      () async {
        final compositor = _FakeCompositor(mode: 'default')
          ..holdRead = Completer<void>();
        final hold = compositor.holdRead!;
        final store = BindingModeStore.forTesting()
          ..attachSource(compositor.source)
          ..acquire();
        await pumpEventQueue();
        expect(compositor.reads, 1);

        compositor.emit('dragging');
        await pumpEventQueue();
        hold.complete();
        await pumpEventQueue();

        expect(store.mode, 'dragging');
      },
    );

    test(
      'the last release stops listening; the next lease reads again',
      () async {
        final compositor = _FakeCompositor(mode: 'moving');
        final store = BindingModeStore.forTesting()
          ..attachSource(compositor.source)
          ..acquire();
        await pumpEventQueue();
        store.release();
        expect(store.mode, isNull);
        expect(compositor.events.hasListener, isFalse);

        compositor.mode = 'default';
        store.acquire();
        await pumpEventQueue();
        expect(store.mode, 'default');
        expect(compositor.reads, 2);
        // Miracle has no unsubscribe, so the subscription is not sent twice.
        expect(compositor.subscribes, 1);
      },
    );

    test('a reconnect subscribes on the new connection', () async {
      final first = _FakeCompositor(mode: 'resize');
      final second = _FakeCompositor(mode: 'default');
      final store = BindingModeStore.forTesting()
        ..attachSource(first.source)
        ..acquire();
      await pumpEventQueue();

      store.attachSource(second.source);
      await pumpEventQueue();
      expect(second.subscribes, 1);
      expect(store.mode, 'default');

      // The old connection's events are nothing to this store now.
      first.emit('overview');
      await pumpEventQueue();
      expect(store.mode, 'default');

      store.attachSource(null);
      expect(store.mode, isNull);
    });

    test(
      'a failed read is kept with the last mode, and retry recovers',
      () async {
        final compositor = _FakeCompositor(mode: 'resize');
        final store = BindingModeStore.forTesting()
          ..attachSource(compositor.source)
          ..acquire();
        await pumpEventQueue();

        compositor.readError = MiracleConnectionException(
          'Miracle did not answer',
        );
        store.retry();
        await pumpEventQueue();
        expect(store.error, 'Miracle did not answer');
        expect(store.mode, 'resize');

        compositor.readError = null;
        compositor.mode = 'default';
        store.retry();
        await pumpEventQueue();
        expect(store.error, isNull);
        expect(store.mode, 'default');
      },
    );
  });

  group('the label', () {
    test('is miracle\'s word, capitalised', () {
      expect(bindingModeLabel('default'), 'Default');
      expect(bindingModeLabel('overview'), 'Overview');
      expect(bindingModeLabel(''), '');
    });

    test('the hover label names the mode, and says why when it cannot', () {
      expect(bindingModeTooltip(mode: 'resize'), 'Window manager mode: Resize');
      final broken = bindingModeTooltip(
        mode: 'resize',
        error: 'the socket closed',
      ).split('\n');
      expect(broken, contains('the socket closed'));
      expect(broken.last, 'Click to retry');
    });
  });

  group('the module', () {
    test('needs Miracle', () {
      expect(modeModule.requiresMiracle, isTrue);
      expect(modeModule.configKey, 'mode');
    });

    testWidgets('shows the mode and follows it', (tester) async {
      final compositor = _FakeCompositor(mode: 'default');
      final store = BindingModeStore.forTesting()
        ..attachSource(compositor.source);
      await tester.pumpWidget(_host(BindingModeButton(store: store)));
      // Nothing read yet: no room taken.
      expect(find.text('Default'), findsNothing);
      await _settle(tester);
      expect(find.text('Default'), findsOneWidget);
      expect(store.active, isTrue);

      compositor.emit('resize');
      await _settle(tester);
      expect(find.text('Resize'), findsOneWidget);

      await tester.pumpWidget(_host(const SizedBox()));
      expect(store.active, isFalse);
    });

    testWidgets(
      'a failure dims the word, and a click from any corner retries',
      (tester) async {
        final compositor = _FakeCompositor(mode: 'resize');
        final store = BindingModeStore.forTesting()
          ..attachSource(compositor.source);
        await tester.pumpWidget(_host(BindingModeButton(store: store)));
        await _settle(tester);

        compositor.readError = MiracleConnectionException('the socket closed');
        store.retry();
        await _settle(tester);
        expect(find.text('Resize'), findsOneWidget);
        expect(store.error, isNotNull);

        final readsBefore = compositor.reads;
        await tapEveryCorner(tester, find.byType(BindingModeButton));
        expect(compositor.reads, readsBefore + 4);
      },
    );
  });
}
