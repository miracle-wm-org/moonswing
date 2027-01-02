// The app: the window and its five pages, the calculator's field, tape and
// keypad, the converter, the number bases and the times, and copying any answer.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:mooncalc/app/mooncalc_app.dart';
import 'package:mooncalc/calc/expression.dart';
import 'package:mooncalc/calculator/calculator_page.dart';
import 'package:mooncalc/calculator/keypad.dart';
import 'package:mooncalc/programmer/programmer_page.dart';
import 'package:mooncalc/time/time_page.dart';

/// The standalone host, except that copying is written down rather than done.
class RecordingHost extends StandaloneMoonswingHost {
  RecordingHost();

  final List<String> copied = [];

  @override
  Future<MoonswingCopyResult> copyText(String text) async {
    copied.add(text);
    return MoonswingCopyResult.copied;
  }
}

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

void main() {
  late RecordingHost host;

  Future<void> pumpApp(
    WidgetTester tester, {
    MooncalcPage page = MooncalcPage.calculator,
    Size size = const Size(900, 720),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    host = RecordingHost();
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MooncalcApp(settings: settings, initialPage: page, host: host),
    );
    await tester.pump();
  }

  /// What the calculator's field holds.
  String field(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byType(CalculatorPage),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  Future<void> typeIntoCalculator(WidgetTester tester, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(CalculatorPage),
        matching: find.byType(EditableText),
      ),
      text,
    );
    await tester.pump();
  }

  Future<void> tapKey(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pump();
  }

  testWidgets('a window of five pages, opening on the calculator', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(MoonswingAppHeader),
        matching: find.text('Mooncalc'),
      ),
      findsOneWidget,
    );
    for (final page in MooncalcPage.values) {
      expect(find.text(page.label), findsWidgets);
    }
    expect(find.byType(CalculatorPage), findsOneWidget);
    // The field has the keyboard: a calculator is typed into at once.
    final editable = tester.widget<EditableText>(
      find.descendant(
        of: find.byType(CalculatorPage),
        matching: find.byType(EditableText),
      ),
    );
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('the field answers live, Enter keeps it, and ans is the last', (
    tester,
  ) async {
    await pumpApp(tester);
    await typeIntoCalculator(tester, '6 * 7');
    expect(find.text('= 42'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(field(tester), isEmpty);
    expect(find.text('6 * 7'), findsOneWidget);
    expect(find.text('= 42'), findsOneWidget);

    await typeIntoCalculator(tester, 'ans + 1');
    expect(find.text('= 43'), findsOneWidget);
  });

  testWidgets('it answers what the launcher does: conversions and bases', (
    tester,
  ) async {
    await pumpApp(tester);
    await typeIntoCalculator(tester, '5 km to mi');
    expect(find.text('= 3.10686 mi'), findsOneWidget);
    await typeIntoCalculator(tester, '255 in hex');
    expect(find.text('= 0xFF'), findsOneWidget);
    await typeIntoCalculator(tester, 'firefox');
    expect(find.text('No answer yet'), findsOneWidget);
  });

  testWidgets('the keypad types into the field, and = keeps it', (
    tester,
  ) async {
    await pumpApp(tester);
    for (final key in ['1', '2', '×', '3']) {
      await tapKey(tester, key);
    }
    expect(field(tester), '12×3');
    expect(find.text('= 36'), findsOneWidget);
    await tapKey(tester, '⌫');
    expect(field(tester), '12×');
    await tapKey(tester, '4');
    await tapKey(tester, '=');
    expect(find.text('12×4'), findsOneWidget);
    expect(find.text('= 48'), findsOneWidget);
    expect(field(tester), isEmpty);

    // A tape line clicked puts its answer back in the field.
    await tester.tap(find.text('12×4'));
    await tester.pump();
    expect(field(tester), '48');
    await tapKey(tester, 'C');
    expect(field(tester), isEmpty);
  });

  // On Linux, where a one-line field selects itself as it takes the keyboard:
  // a click on a key took it away and gave it back, so each replaced the last.
  testWidgets('each key adds to what is typed, at the caret', (tester) async {
    await pumpApp(tester);
    Future<void> click(Finder finder) async {
      await tester.tap(finder.last, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump();
    }

    for (final key in ['1', '2', '+', '3', '4']) {
      await click(find.text(key));
    }
    expect(field(tester), '12+34');

    // Nor after the keyboard has been elsewhere.
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await click(find.text('5'));
    expect(field(tester), '12+345');
    await click(find.text('Scientific'));
    await click(find.text('n!'));
    expect(field(tester), '12+345!');

    final controller = tester
        .widget<EditableText>(find.byType(EditableText))
        .controller;
    controller.selection = const TextSelection.collapsed(offset: 2);
    await click(find.text('0'));
    expect(field(tester), '120+345!');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets(
    'the keypad fills the window, and stays put as answers are kept',
    (tester) async {
      await pumpApp(tester, size: const Size(1430, 970));
      final keypad = tester.getRect(find.byType(CalculatorKeypad));
      expect(keypad.bottom, 950);
      expect(keypad.height, greaterThan(970 / 2));
      for (var i = 0; i < 12; i++) {
        await typeIntoCalculator(tester, '$i + 100');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      expect(tester.getRect(find.byType(CalculatorKeypad)), keypad);
      // The newest is in sight, the oldest a scroll away.
      expect(find.text('11 + 100').hitTestable(), findsOneWidget);
      expect(find.text('0 + 100').hitTestable(), findsNothing);
    },
  );

  testWidgets('the scientific page has the functions, and an angle unit', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('sinh'), findsNothing);
    await typeIntoCalculator(tester, '1+');
    await tester.tap(find.text('Scientific'));
    await tester.pump();
    // One calculator with more keys: what was typed is still there.
    expect(field(tester), '1+');
    for (final key in ['sin', '3', '0', ')']) {
      await tapKey(tester, key);
    }
    expect(field(tester), '1+sin(30)');
    await tapKey(tester, 'Rad');
    expect(find.text('= 1.5'), findsOneWidget);
    expect(find.text('Degrees'), findsOneWidget);
    await tapKey(tester, 'Deg');
    expect(find.text('= 1.5'), findsNothing);
  });

  testWidgets('no page overflows a small window or a large one', (
    tester,
  ) async {
    for (final page in MooncalcPage.values) {
      for (final size in const [Size(560, 380), Size(2200, 1300)]) {
        await pumpApp(tester, page: page, size: size);
        expect(tester.takeException(), isNull, reason: '$page at $size');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  test('every key that is a whole term types one that is answered', () {
    // A function's key opens a bracket, and an operator's follows a number.
    for (final row in [...kScientificKeys, ...kCalculatorKeys]) {
      for (final key in row) {
        if (key.action != KeyAction.insert || key.label == ',') continue;
        final typed = switch (key.kind) {
          KeyKind.function when key.insert == 'nrt(' => 'nrt(3,8',
          // Every one of them is defined at one.
          KeyKind.function when key.label != 'tanh⁻¹' => '${key.insert}1',
          KeyKind.function => '${key.insert}0',
          KeyKind.operator when key.label == '(' => '(2',
          KeyKind.operator when key.label == ')' => '(2)',
          KeyKind.operator => '2${key.insert}3',
          KeyKind.digit when key.label == '.' => '.5',
          _ => key.insert,
        };
        expect(
          evaluateMath(typed, ans: 1),
          isNotNull,
          reason: '${key.label} types $typed',
        );
      }
    }
  });

  testWidgets('an answer is copied as it reads', (tester) async {
    await pumpApp(tester);
    await typeIntoCalculator(tester, '1 kg to lb');
    await tester.tap(find.byWidgetPredicate((w) => w is MoonswingIconButton));
    await tester.pump();
    expect(host.copied, ['2.20462 lb']);
    // The button says so in its own glyph, then goes back to being one.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the converter says one amount in every unit', (tester) async {
    await pumpApp(tester, page: MooncalcPage.converter);
    expect(find.text('Converter'), findsWidgets);
    // A metre, the Length page's first unit, in the others.
    expect(find.text('100 cm', findRichText: true), findsOneWidget);
    expect(find.text('3.28084 ft', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Temperature'));
    await tester.pump();
    expect(find.text('33.8 °F', findRichText: true), findsOneWidget);
    expect(find.text('274.15 K', findRichText: true), findsOneWidget);
  });

  testWidgets('the programmer page reads a number in any base', (tester) async {
    await pumpApp(tester, page: MooncalcPage.programmer);
    // 255, as it opens.
    expect(find.text('1111 1111'), findsOneWidget);
    expect(find.text('00FF'), findsOneWidget);
    expect(find.text('377'), findsOneWidget);
    expect(find.textContaining('fits in 8'), findsOneWidget);

    // Reading the digits as hexadecimal rewrites them in it.
    await tester.tap(find.text('HEX').first);
    await tester.pump();
    final editable = find.descendant(
      of: find.byType(ProgrammerPage),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editable).controller.text, 'FF');

    // A prefix wins over the base chosen.
    await tester.enterText(editable, '0b101');
    await tester.pump();
    // Five in decimal and in octal, a nibble in binary and a word in hex.
    expect(find.text('5'), findsNWidgets(2));
    expect(find.text('0101'), findsOneWidget);
    expect(find.text('0005'), findsOneWidget);
    await tester.enterText(editable, 'xyz');
    await tester.pump();
    expect(find.text('Not a whole number in hexadecimal.'), findsOneWidget);
  });

  group('the time page', () {
    final field = find.descendant(
      of: find.byType(TimePage),
      matching: find.byType(EditableText),
    );

    testWidgets('says a time in every form, and copies one', (tester) async {
      await pumpApp(
        tester,
        page: MooncalcPage.time,
        size: const Size(900, 1500),
      );
      await tester.enterText(field, '1700000000000');
      await tester.pump();
      expect(find.text('Read as: Unix milliseconds.'), findsOneWidget);
      expect(find.text('Tue 14 Nov 2023, 22:13:20 UTC'), findsOneWidget);
      expect(find.text('133444736000000000'), findsOneWidget);

      final row = find.ancestor(
        of: find.text('133444736000000000'),
        matching: find.byType(Row),
      );
      await tester.tap(
        find.descendant(
          of: row.first,
          matching: find.byType(MoonswingIconButton),
        ),
      );
      await tester.pump();
      expect(host.copied, ['133444736000000000']);

      await tester.enterText(field, 'teatime');
      await tester.pump();
      expect(find.text('Not a time Mooncalc can read.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('moves a time between zones found by typing', (tester) async {
      await pumpApp(
        tester,
        page: MooncalcPage.time,
        size: const Size(900, 1500),
      );
      await tester.enterText(field, '2027-01-02 09:00');
      await tester.pump();

      Future<void> pick(int dropdown, String typed, String label) async {
        await tester.tap(
          find.byWidgetPredicate((w) => w is MoonswingDropdown).at(dropdown),
        );
        await tester.pump();
        await tester.pump();
        await tester.enterText(find.byType(EditableText).last, typed);
        await tester.pump();
        await tester.tap(find.text(label));
        await tester.pump();
      }

      await pick(1, 'new york', 'New York — America');
      await pick(2, 'tokyo', 'Tokyo — Asia');
      expect(
        find.text('Sat 2 Jan 2027, 23:00:00 JST (+09:00)'),
        findsOneWidget,
      );
      expect(find.text('2027-01-02T14:00:00Z'), findsOneWidget);
    });

    testWidgets('switching the format keeps the time', (tester) async {
      await pumpApp(
        tester,
        page: MooncalcPage.time,
        size: const Size(900, 1500),
      );
      await tester.enterText(field, '1700000000');
      await tester.pump();
      await tester.tap(
        find.byWidgetPredicate((w) => w is MoonswingDropdown).first,
      );
      await tester.pump();
      await tester.enterText(find.byType(EditableText).last, 'filetime');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(
        tester.widget<EditableText>(field).controller.text,
        '133444736000000000',
      );
      expect(find.text('Tue 14 Nov 2023, 22:13:20 UTC'), findsOneWidget);
    });

    testWidgets('ticks each second, and only while it shows', (tester) async {
      var now = DateTime.utc(2027, 1, 2, 9, 0, 0, 250);
      Widget page({required bool active}) => MoonswingStandaloneApp(
        title: '',
        settings: ValueNotifier(MoonswingSettings.defaults),
        host: const StandaloneMoonswingHost(),
        child: Overlay.wrap(
          child: TimePage(active: active, clock: () => now),
        ),
      );
      await tester.pumpWidget(page(active: true));
      expect(find.text('1798880400'), findsWidgets);
      now = DateTime.utc(2027, 1, 2, 9, 0, 1, 3);
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('1798880401003'), findsOneWidget);

      await tester.pumpWidget(page(active: false));
      await tester.pump();
      now = DateTime.utc(2027, 1, 2, 9, 0, 2);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('1798880402000'), findsNothing);
      await tester.pumpWidget(page(active: true));
      await tester.pump();
      expect(find.text('1798880402000'), findsOneWidget);
    });
  });

  testWidgets('the mouse\'s back button steps back through the pages', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Programmer'));
    await tester.pump();
    expect(find.byType(ProgrammerPage), findsOneWidget);
    await mouseButton(tester, kBackMouseButton);
    await tester.pump();
    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 0);
  });

  test('a page is named on the command line by its name', () {
    expect(MooncalcPage.named('converter'), MooncalcPage.converter);
    expect(MooncalcPage.named('Programmer'), MooncalcPage.programmer);
    expect(MooncalcPage.named('time'), MooncalcPage.time);
    expect(MooncalcPage.named('nope'), isNull);
  });

  test('the word a number fits in', () {
    expect(wordSizeFor(BigInt.from(255)), 8);
    expect(wordSizeFor(BigInt.from(256)), 16);
    expect(wordSizeFor(BigInt.from(-128)), 8);
    expect(wordSizeFor(BigInt.from(-129)), 16);
    expect(wordSizeFor(BigInt.parse('FFFFFFFFFFFFFFFF', radix: 16)), 64);
    expect(wordSizeFor(BigInt.parse('10000000000000000', radix: 16)), isNull);
  });
}
