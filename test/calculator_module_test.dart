// The calculator module: Mooncalc's own Calculator page on a popup card, drawn
// through the shell's host, with nothing else of the app around it.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mooncalc/calculator/calculator_page.dart';
import 'package:mooncalc/calculator/calculator_session.dart';
import 'package:mooncalc/calculator/keypad.dart';
import 'package:moonsettings/settings/controls.dart' show kSettingsTooltipDelay;
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonswing/modules/calculator.dart';
import 'package:moonswing/scopes.dart';

import 'glyph_finder.dart';

Future<void> _pump(
  WidgetTester tester,
  CalculatorSession session, {
  VoidCallback? onClose,
  double textScale = 1,
}) => tester.pumpWidget(
  // No WidgetsApp and no Overlay: what a popup's window has above it.
  MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: ThemeScope(
      theme: const ThemeConfig(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: kCalculatorPopupWidth,
          height: kCalculatorPopupHeight,
          child: CalculatorPopup(session: session, onClose: onClose ?? () {}),
        ),
      ),
    ),
  ),
);

String _field(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).controller.text;

void main() {
  late CalculatorSession session;

  setUp(() => session = CalculatorSession());
  tearDown(() => session.dispose());

  Future<void> tapKey(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(CalculatorKeypad),
        matching: find.text(label),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  testWidgets('is the calculator page, and only it', (tester) async {
    await _pump(tester, session);
    await tester.pump();
    expect(tester.takeException(), isNull);
    final page = tester.widget<CalculatorPage>(find.byType(CalculatorPage));
    expect(page.scientific, isFalse);
    expect(find.byType(MoonswingAppHeader), findsNothing);
    expect(find.text('Scientific'), findsNothing);
    // Typed into at once.
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
    // Every key is on the card without a scroll.
    for (final row in kCalculatorKeys) {
      for (final key in row) {
        expect(find.text(key.label).hitTestable(), findsWidgets);
      }
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('its keys add up, and the tape outlives the popup', (
    tester,
  ) async {
    await _pump(tester, session);
    await tester.pump();
    for (final key in ['1', '2', '×', '3']) {
      await tapKey(tester, key);
    }
    expect(_field(tester), '12×3');
    await tapKey(tester, '=');
    expect(_field(tester), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, session);
    await tester.pump();
    expect(find.text('12×3'), findsOneWidget);
    expect(find.text('= 36'), findsOneWidget);
    await tapKey(tester, 'ans');
    await tapKey(tester, '+');
    await tapKey(tester, '1');
    expect(find.text('= 37'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a calculation half typed outlives the popup', (tester) async {
    await _pump(tester, session);
    await tester.pump();
    for (final key in ['1', '2', '×', '3']) {
      await tapKey(tester, key);
    }
    session.field.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, session);
    // On the first frame, the answer with it.
    expect(_field(tester), '12×3');
    expect(find.text('= 36'), findsOneWidget);
    await tester.pump();
    // The next key lands where the caret was left.
    await tapKey(tester, '0');
    expect(_field(tester), '120×3');
    expect(find.text('= 360'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Escape clears what is typed, then closes', (tester) async {
    var closed = 0;
    await _pump(tester, session, onClose: () => closed++);
    await tester.pump();
    await tester.enterText(find.byType(EditableText), '6*7');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_field(tester), isEmpty);
    expect(closed, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
  });

  testWidgets('a key says what it does under the pointer', (tester) async {
    await _pump(tester, session);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('√')));
    await tester.pump(kSettingsTooltipDelay);
    await tester.pump();
    expect(find.text('Square root'), findsOneWidget);
  });

  testWidgets('fits its box at a large font size', (tester) async {
    await _pump(tester, session, textScale: 1.8);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final anchor in ['top', 'left']) {
    testWidgets('the button fits a $anchor bar', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ThemeScope(
            theme: const ThemeConfig(),
            child: BarScope(
              anchor: anchor,
              thickness: 32,
              child: Center(
                child: SizedBox.square(
                  dimension: 32,
                  child: Builder(builder: calculatorModule.builder),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(findGlyph(ShellGlyph.calculator), findsOneWidget);
    });
  }
}
