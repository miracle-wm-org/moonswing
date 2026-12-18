// The mouse's back and forward buttons: the history they step through, the
// listener at the window's root, and the nested ones it asks first.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// A press and release of [button] at [at], as a mouse sends it.
Future<void> click(
  WidgetTester tester,
  int button, {
  Offset at = const Offset(10, 10),
}) async {
  final gesture = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: button,
  );
  await gesture.up();
  await tester.pump();
}

void main() {
  group('MoonswingHistory', () {
    test('a step remembers the page left and forgets the way forward', () {
      final history = MoonswingHistory('a');
      addTearDown(history.dispose);
      expect(history.canGoBack, isFalse);
      history.value = 'b';
      history.value = 'c';
      expect(history.back(), isTrue);
      expect(history.value, 'b');
      expect(history.canGoForward, isTrue);
      history.value = 'd';
      expect(history.canGoForward, isFalse);
      expect(history.back(), isTrue);
      expect(history.value, 'b');
      expect(history.back(), isTrue);
      expect(history.value, 'a');
      expect(history.back(), isFalse);
      expect(history.value, 'a');
      expect(history.forward(), isTrue);
      expect(history.forward(), isTrue);
      expect(history.value, 'd');
      expect(history.forward(), isFalse);
    });

    test('the page already showing is not a step', () {
      final history = MoonswingHistory('a');
      addTearDown(history.dispose);
      var notified = 0;
      history.addListener(() => notified++);
      history.value = 'a';
      expect(history.canGoBack, isFalse);
      expect(notified, 0);
    });

    test('remembers at most its limit', () {
      final history = MoonswingHistory(0, limit: 3);
      addTearDown(history.dispose);
      for (var i = 1; i <= 10; i++) {
        history.value = i;
      }
      var steps = 0;
      while (history.back()) {
        steps++;
      }
      expect(steps, 3);
      expect(history.value, 7);
    });
  });

  group('MoonswingMouseNavigation', () {
    testWidgets('the buttons step through the history from anywhere', (
      tester,
    ) async {
      final history = MoonswingHistory('a')..value = 'b';
      addTearDown(history.dispose);
      var tapped = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MoonswingMouseNavigation.history(
            history,
            child: Align(
              alignment: Alignment.topLeft,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => tapped++,
                child: const SizedBox(width: 50, height: 50),
              ),
            ),
          ),
        ),
      );

      // Over a control and over nothing.
      await click(tester, kBackMouseButton, at: const Offset(10, 10));
      expect(history.value, 'a');
      await click(tester, kForwardMouseButton, at: const Offset(300, 300));
      expect(history.value, 'b');
      // Neither is a tap.
      expect(tapped, 0);
      // The primary button moves nothing.
      await click(tester, kPrimaryButton);
      expect(history.value, 'b');
      expect(tapped, 1);
    });

    testWidgets('a back pressed while another button is held is heard', (
      tester,
    ) async {
      final history = MoonswingHistory('a')..value = 'b';
      addTearDown(history.dispose);
      await tester.pumpWidget(
        MoonswingMouseNavigation.history(
          history,
          child: const SizedBox.expand(),
        ),
      );
      final gesture = await tester.startGesture(
        const Offset(10, 10),
        pointer: 7,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.updateWithCustomEvent(
        const PointerMoveEvent(
          pointer: 7,
          kind: PointerDeviceKind.mouse,
          position: Offset(10, 10),
          buttons: kPrimaryButton | kBackMouseButton,
        ),
      );
      expect(history.value, 'a');
      await gesture.up();
    });

    testWidgets('a touch is no button', (tester) async {
      final history = MoonswingHistory('a')..value = 'b';
      addTearDown(history.dispose);
      await tester.pumpWidget(
        MoonswingMouseNavigation.history(
          history,
          child: const SizedBox.expand(),
        ),
      );
      final gesture = await tester.startGesture(
        const Offset(10, 10),
        buttons: kBackMouseButton,
      );
      await gesture.up();
      expect(history.value, 'b');
    });

    testWidgets(
      'nested ones are asked first, and the outer when they decline',
      (tester) async {
        final pages = MoonswingHistory('a')..value = 'b';
        addTearDown(pages.dispose);
        final folders = MoonswingHistory('/')..value = '/home';
        addTearDown(folders.dispose);
        await tester.pumpWidget(
          MoonswingMouseNavigation.history(
            pages,
            child: MoonswingMouseNavigation.history(
              folders,
              child: const SizedBox.expand(),
            ),
          ),
        );

        await click(tester, kBackMouseButton);
        expect((pages.value, folders.value), ('b', '/'));
        await click(tester, kBackMouseButton);
        expect((pages.value, folders.value), ('a', '/'));
        await click(tester, kForwardMouseButton);
        expect((pages.value, folders.value), ('a', '/home'));
        await click(tester, kForwardMouseButton);
        expect((pages.value, folders.value), ('b', '/home'));
      },
    );

    testWidgets('a nested one gone is asked no more', (tester) async {
      final pages = MoonswingHistory('a')..value = 'b';
      addTearDown(pages.dispose);
      var asked = 0;
      Widget build({required bool nested}) => MoonswingMouseNavigation.history(
        pages,
        child: nested
            ? MoonswingMouseNavigation(
                onBack: () {
                  asked++;
                  return true;
                },
                child: const SizedBox.expand(),
              )
            : const SizedBox.expand(),
      );
      await tester.pumpWidget(build(nested: true));
      await click(tester, kBackMouseButton);
      expect((asked, pages.value), (1, 'b'));
      await tester.pumpWidget(build(nested: false));
      await click(tester, kBackMouseButton);
      expect((asked, pages.value), (1, 'a'));
    });

    testWidgets('two in one hit path move once', (tester) async {
      final under = MoonswingHistory('a')..value = 'b';
      addTearDown(under.dispose);
      final over = MoonswingHistory('x')..value = 'y';
      addTearDown(over.dispose);
      // Two outermost ones, as a float in an `Overlay` lies over the page
      // beside it, both under the pointer.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              MoonswingMouseNavigation.history(
                under,
                child: const SizedBox.expand(),
              ),
              MoonswingMouseNavigation.history(
                over,
                child: const SizedBox.expand(),
              ),
            ],
          ),
        ),
      );
      await click(tester, kBackMouseButton);
      expect((under.value, over.value), ('b', 'x'));
    });
  });

  group('MoonswingNavigatorHistory', () {
    testWidgets('back pops, forward pushes the page again', (tester) async {
      final key = GlobalKey<NavigatorState>();
      Route<Object?> page(String name) => PageRouteBuilder<Object?>(
        settings: RouteSettings(name: name),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => Text(name),
      );
      final history = MoonswingNavigatorHistory(
        remake: (popped) => page(popped.settings.name!),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MoonswingMouseNavigation(
            onBack: history.back,
            onForward: history.forward,
            child: Navigator(
              key: key,
              observers: [history],
              onGenerateInitialRoutes: (_, _) => [page('home')],
            ),
          ),
        ),
      );
      key.currentState!.push(page('one'));
      await tester.pumpAndSettle();
      key.currentState!.push(page('two'));
      await tester.pumpAndSettle();
      expect(find.text('two'), findsOneWidget);

      await click(tester, kBackMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('one'), findsOneWidget);
      await click(tester, kBackMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      // Nowhere further back.
      expect(history.back(), isFalse);

      await click(tester, kForwardMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('one'), findsOneWidget);
      await click(tester, kForwardMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('two'), findsOneWidget);
      expect(history.canGoForward, isFalse);

      // A push of its own forgets the way forward.
      await click(tester, kBackMouseButton);
      await tester.pumpAndSettle();
      key.currentState!.push(page('three'));
      await tester.pumpAndSettle();
      expect(history.forward(), isFalse);
    });
  });
}
