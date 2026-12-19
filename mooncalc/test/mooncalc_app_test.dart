// The app: the window and its three pages, the calculator's field, tape and
// keypad, the converter and the number bases, and copying any answer.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:mooncalc/app/mooncalc_app.dart';
import 'package:mooncalc/calculator/calculator_page.dart';
import 'package:mooncalc/programmer/programmer_page.dart';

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
  }) async {
    tester.view.physicalSize = const Size(900, 720);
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

  testWidgets('a window of three pages, opening on the calculator', (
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

  testWidgets('the mouse\'s back button steps back through the pages', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Programmer'));
    await tester.pump();
    expect(find.textContaining('A whole number in every base'), findsOneWidget);
    await mouseButton(tester, kBackMouseButton);
    await tester.pump();
    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, MooncalcPage.calculator.index);
  });

  test('a page is named on the command line by its name', () {
    expect(MooncalcPage.named('converter'), MooncalcPage.converter);
    expect(MooncalcPage.named('Programmer'), MooncalcPage.programmer);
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
