// The calculator's keypad: what a pointer types into the field.
//
// Every key types into the field, which is what is answered — `×`, `÷`, `−`
// and `π` are read as `*`, `/`, `-` and `pi` (`normaliseExpression`) — so the
// keypad is a convenience over the field, not a second way to calculate.
//
// Drawn from the host's style rather than as host buttons: a key is a cell of
// a grid that fills its share of the row, which no form control is.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// What a key does.
enum KeyAction { insert, backspace, clear, equals }

/// One key: its face, and what it types.
@immutable
class CalculatorKey {
  const CalculatorKey(
    this.label, {
    String? insert,
    this.action = KeyAction.insert,
    this.tooltip,
  }) : insert = insert ?? label;

  /// What the key shows.
  final String label;

  /// What it types into the field, for [KeyAction.insert].
  final String insert;
  final KeyAction action;

  /// What it does, where its face does not say.
  final String? tooltip;

  /// Drawn as the operator column — a quieter tier than the digits.
  bool get isOperator => !RegExp(r'^[0-9.]$').hasMatch(label);
}

/// The keypad's rows, top to bottom. Five columns: functions down the right,
/// the operators beside the digits, as on a desk calculator.
const List<List<CalculatorKey>> kCalculatorKeys = [
  [
    CalculatorKey('√', insert: 'sqrt(', tooltip: 'Square root'),
    CalculatorKey('x²', insert: '^2', tooltip: 'Squared'),
    CalculatorKey('^', tooltip: 'To the power of'),
    CalculatorKey('('),
    CalculatorKey(')'),
  ],
  [
    CalculatorKey('7'),
    CalculatorKey('8'),
    CalculatorKey('9'),
    CalculatorKey('÷'),
    CalculatorKey('⌫', action: KeyAction.backspace, tooltip: 'Backspace'),
  ],
  [
    CalculatorKey('4'),
    CalculatorKey('5'),
    CalculatorKey('6'),
    CalculatorKey('×'),
    CalculatorKey('C', action: KeyAction.clear, tooltip: 'Clear (Escape)'),
  ],
  [
    CalculatorKey('1'),
    CalculatorKey('2'),
    CalculatorKey('3'),
    CalculatorKey('−'),
    CalculatorKey('ans', tooltip: 'The last answer'),
  ],
  [
    CalculatorKey('0'),
    CalculatorKey('.'),
    CalculatorKey('π'),
    CalculatorKey('+'),
    CalculatorKey('=', action: KeyAction.equals, tooltip: 'Keep (Enter)'),
  ],
];

/// How tall one key is.
const double kCalculatorKeyHeight = 44;

/// The gap between keys, either way.
const double kCalculatorKeyGap = 6;

class CalculatorKeypad extends StatelessWidget {
  const CalculatorKeypad({
    super.key,
    required this.onKey,
    this.keys = kCalculatorKeys,
  });

  final ValueChanged<CalculatorKey> onKey;
  final List<List<CalculatorKey>> keys;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var row = 0; row < keys.length; row++) ...[
        if (row > 0) const SizedBox(height: kCalculatorKeyGap),
        Row(
          children: [
            for (var column = 0; column < keys[row].length; column++) ...[
              if (column > 0) const SizedBox(width: kCalculatorKeyGap),
              Expanded(
                child: _Key(
                  calculatorKey: keys[row][column],
                  onTap: () => onKey(keys[row][column]),
                ),
              ),
            ],
          ],
        ),
      ],
    ],
  );
}

class _Key extends StatelessWidget {
  const _Key({required this.calculatorKey, required this.onTap});

  final CalculatorKey calculatorKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final key = calculatorKey;
    final equals = key.action == KeyAction.equals;
    final face = Text(
      key.label,
      style: TextStyle(
        fontFamily: theme.fontFamily,
        fontSize: MoonswingFontSizes.title,
        fontWeight: equals ? FontWeight.w700 : FontWeight.w500,
        color: equals
            ? theme.accentText
            : key.isOperator
            ? theme.popupForeground.withValues(alpha: 0.75)
            : theme.popupForeground,
      ),
    );
    // A boundary per key: hovering one repaints it and nothing else.
    final button = RepaintBoundary(
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          height: kCalculatorKeyHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: equals
                ? theme.accent.withValues(alpha: hovered ? 0.3 : 0.2)
                : hovered
                ? theme.surfaceHover
                : theme.controlSurface,
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
            border: equals ? Border.all(color: theme.accent) : null,
          ),
          child: face,
        ),
      ),
    );
    return MoonswingTooltip(message: key.tooltip, child: button);
  }
}
