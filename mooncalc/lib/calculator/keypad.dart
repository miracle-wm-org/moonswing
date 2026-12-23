// The calculator's keypads: what a pointer types into the field.
//
// Every key types into the field, which is what is answered — `×`, `÷`, `−`,
// `π` and `ℯ` are read as `*`, `/`, `-`, `pi` and `e` (`normaliseExpression`) —
// so a keypad is a convenience over the field, not a second way to calculate.
//
// Drawn from the host's style rather than as host buttons: a key is a cell of
// a grid that fills its share of the room, which no form control is.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// What a key does.
enum KeyAction { insert, backspace, clear, equals, angles }

/// What a key is, which is what it is coloured by.
enum KeyKind {
  /// A digit or the point: the neutral ones, and the most of them.
  digit,

  /// Arithmetic, powers and brackets.
  operator,

  /// A function of what follows it.
  function,

  /// Something that stands for a number: π, ℯ, `ans`.
  value,

  /// What takes away what is typed.
  delete,

  /// The angle unit, a setting rather than something typed.
  setting,

  /// `=`, the one in the theme's accent.
  equals,
}

/// One key: its face, and what it types.
@immutable
class CalculatorKey {
  const CalculatorKey(
    this.label, {
    required this.kind,
    String? insert,
    this.action = KeyAction.insert,
    this.tooltip,
  }) : insert = insert ?? label;

  const CalculatorKey.digit(String label) : this(label, kind: KeyKind.digit);

  const CalculatorKey.operator(String label, {String? insert, String? tooltip})
    : this(label, kind: KeyKind.operator, insert: insert, tooltip: tooltip);

  const CalculatorKey.function(String label, {String? insert, String? tooltip})
    : this(label, kind: KeyKind.function, insert: insert, tooltip: tooltip);

  const CalculatorKey.value(String label, {String? tooltip})
    : this(label, kind: KeyKind.value, tooltip: tooltip);

  /// What the key shows.
  final String label;

  /// What it types into the field, for [KeyAction.insert].
  final String insert;
  final KeyAction action;
  final KeyKind kind;

  /// What it does, where its face does not say.
  final String? tooltip;
}

/// The keypad's rows, top to bottom. Five columns: functions down the right,
/// the operators beside the digits, as on a desk calculator.
const List<List<CalculatorKey>> kCalculatorKeys = [
  [
    CalculatorKey.function('√', insert: 'sqrt(', tooltip: 'Square root'),
    CalculatorKey.operator('x²', insert: '^2', tooltip: 'Squared'),
    CalculatorKey.operator('^', tooltip: 'To the power of'),
    CalculatorKey.operator('('),
    CalculatorKey.operator(')'),
  ],
  [
    CalculatorKey.digit('7'),
    CalculatorKey.digit('8'),
    CalculatorKey.digit('9'),
    CalculatorKey.operator('÷'),
    CalculatorKey(
      '⌫',
      kind: KeyKind.delete,
      action: KeyAction.backspace,
      tooltip: 'Backspace',
    ),
  ],
  [
    CalculatorKey.digit('4'),
    CalculatorKey.digit('5'),
    CalculatorKey.digit('6'),
    CalculatorKey.operator('×'),
    CalculatorKey(
      'C',
      kind: KeyKind.delete,
      action: KeyAction.clear,
      tooltip: 'Clear (Escape)',
    ),
  ],
  [
    CalculatorKey.digit('1'),
    CalculatorKey.digit('2'),
    CalculatorKey.digit('3'),
    CalculatorKey.operator('−'),
    CalculatorKey.value('ans', tooltip: 'The last answer'),
  ],
  [
    CalculatorKey.digit('0'),
    CalculatorKey.digit('.'),
    CalculatorKey.value('π', tooltip: 'Pi'),
    CalculatorKey.operator('+'),
    CalculatorKey(
      '=',
      kind: KeyKind.equals,
      action: KeyAction.equals,
      tooltip: 'Keep (Enter)',
    ),
  ],
];

/// What the scientific keypad has to the left of [kCalculatorKeys], row for
/// row. The first key shows the angle unit in force, whatever its label.
const List<List<CalculatorKey>> kScientificKeys = [
  [
    CalculatorKey('Rad', kind: KeyKind.setting, action: KeyAction.angles),
    CalculatorKey.function('sin', insert: 'sin('),
    CalculatorKey.function('cos', insert: 'cos('),
    CalculatorKey.function('tan', insert: 'tan('),
    CalculatorKey.function('ln', insert: 'ln(', tooltip: 'Natural logarithm'),
    CalculatorKey.function('log', insert: 'log(', tooltip: 'Base 10 logarithm'),
  ],
  [
    CalculatorKey.operator('n!', insert: '!', tooltip: 'Factorial'),
    CalculatorKey.function('sin⁻¹', insert: 'asin(', tooltip: 'Inverse sine'),
    CalculatorKey.function('cos⁻¹', insert: 'acos(', tooltip: 'Inverse cosine'),
    CalculatorKey.function(
      'tan⁻¹',
      insert: 'atan(',
      tooltip: 'Inverse tangent',
    ),
    CalculatorKey.function('eˣ', insert: 'ℯ^(', tooltip: 'e to the power of'),
    CalculatorKey.function(
      '10ˣ',
      insert: '10^(',
      tooltip: '10 to the power of',
    ),
  ],
  [
    CalculatorKey.operator('x⁻¹', insert: '^(-1)', tooltip: 'Reciprocal'),
    CalculatorKey.function('sinh', insert: 'sinh(', tooltip: 'Hyperbolic sine'),
    CalculatorKey.function(
      'cosh',
      insert: 'cosh(',
      tooltip: 'Hyperbolic cosine',
    ),
    CalculatorKey.function(
      'tanh',
      insert: 'tanh(',
      tooltip: 'Hyperbolic tangent',
    ),
    CalculatorKey.function('∛', insert: 'cbrt(', tooltip: 'Cube root'),
    CalculatorKey.operator('x³', insert: '^3', tooltip: 'Cubed'),
  ],
  [
    CalculatorKey.function('|x|', insert: 'abs(', tooltip: 'Absolute value'),
    CalculatorKey.function(
      'sinh⁻¹',
      insert: 'asinh(',
      tooltip: 'Inverse hyperbolic sine',
    ),
    CalculatorKey.function(
      'cosh⁻¹',
      insert: 'acosh(',
      tooltip: 'Inverse hyperbolic cosine',
    ),
    CalculatorKey.function(
      'tanh⁻¹',
      insert: 'atanh(',
      tooltip: 'Inverse hyperbolic tangent',
    ),
    CalculatorKey.function(
      'ⁿ√x',
      insert: 'nrt(',
      tooltip: 'Root: nrt(4, 16) is the fourth root of 16',
    ),
    CalculatorKey.operator(',', tooltip: 'Between two arguments'),
  ],
  [
    CalculatorKey.operator('mod', insert: '%', tooltip: 'Remainder'),
    CalculatorKey.function('⌊x⌋', insert: 'floor(', tooltip: 'Round down'),
    CalculatorKey.function('⌈x⌉', insert: 'ceil(', tooltip: 'Round up'),
    CalculatorKey.function(
      'log₂',
      insert: 'log(2,',
      tooltip: 'Base 2 logarithm',
    ),
    CalculatorKey.value('ℯ', tooltip: 'Euler’s number'),
    CalculatorKey.operator(
      'EE',
      insert: 'E',
      tooltip: 'Times ten to the power of: 1.5E3 is 1500',
    ),
  ],
];

/// The gap between keys, either way.
const double kCalculatorKeyGap = 6;

/// The key height the faces are set in the type scale for. A taller key's face
/// grows with it, up to [_maxFaceScale].
const double _faceHeight = 60;
const double _maxFaceScale = 1.5;

/// A keypad filling the room it is given, every key the same size.
class CalculatorKeypad extends StatelessWidget {
  const CalculatorKeypad({
    super.key,
    required this.onKey,
    this.scientific = false,
    this.degrees = false,
  });

  final ValueChanged<CalculatorKey> onKey;

  /// Whether [kScientificKeys] are beside the everyday ones.
  final bool scientific;

  /// Which unit the angle key shows.
  final bool degrees;

  Widget _key(CalculatorKey key, double scale) => _Key(
    calculatorKey: key,
    scale: scale,
    label: key.action == KeyAction.angles
        ? (degrees ? 'Deg' : 'Rad')
        : key.label,
    tooltip: key.action == KeyAction.angles
        ? 'Angles are in ${degrees ? 'degrees' : 'radians'}'
        : key.tooltip,
    onTap: () => onKey(key),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildRows(
      (constraints.maxHeight / kCalculatorKeys.length / _faceHeight).clamp(
        1,
        _maxFaceScale,
      ),
    ),
  );

  Widget _buildRows(double scale) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var row = 0; row < kCalculatorKeys.length; row++) ...[
        if (row > 0) const SizedBox(height: kCalculatorKeyGap),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (column, key) in [
                if (scientific) ...kScientificKeys[row],
                ...kCalculatorKeys[row],
              ].indexed) ...[
                if (column > 0) const SizedBox(width: kCalculatorKeyGap),
                Expanded(child: _key(key, scale)),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}

/// The hue of a [KeyKind], a step for dark surfaces and one for light that
/// each read as text over their own tint. Null is no hue: the foreground.
///
/// Fixed hues rather than the accent's: here colour says what a key is, as
/// Moonmonitor's Storage page uses it, and the accent already says `=`.
Color? keyHue(KeyKind kind, {required bool dark}) => switch (kind) {
  KeyKind.digit || KeyKind.equals => null,
  KeyKind.operator => dark ? const Color(0xFFF5A35C) : const Color(0xFF6B3000),
  KeyKind.function => dark ? const Color(0xFFB9A5FA) : const Color(0xFF42289E),
  KeyKind.value => dark ? const Color(0xFF4FD1B5) : const Color(0xFF00463A),
  KeyKind.delete => dark ? const Color(0xFFF58A8B) : const Color(0xFF821216),
  KeyKind.setting => dark ? const Color(0xFFE8C35A) : const Color(0xFF4F3B00),
};

class _Key extends StatelessWidget {
  const _Key({
    required this.calculatorKey,
    required this.scale,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final CalculatorKey calculatorKey;
  final double scale;
  final String label;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final kind = calculatorKey.kind;
    final equals = kind == KeyKind.equals;
    final hue = keyHue(kind, dark: theme.opaqueFill.computeLuminance() < 0.4);
    final wash = hue ?? theme.popupForeground;
    // Digits are the quietest fill, hues a stronger one, and `=` is solid, so
    // that an accent of any hue is not taken for one of the kinds.
    final strength = kind == KeyKind.digit ? 0.07 : 0.14;
    final fill = theme.accent.withValues(alpha: 1);
    final face = Text(
      label,
      maxLines: 1,
      style: TextStyle(
        fontFamily: theme.fontFamily,
        fontSize:
            scale *
            (kind == KeyKind.function || kind == KeyKind.setting
                ? MoonswingFontSizes.title
                : MoonswingFontSizes.heading),
        fontWeight: equals ? FontWeight.w700 : FontWeight.w500,
        color: equals
            ? (theme.accent.computeLuminance() > 0.3
                  ? const Color(0xFF14161B)
                  : const Color(0xFFFFFFFF))
            : hue ?? theme.popupForeground,
      ),
    );
    // A boundary per key: hovering one repaints it and nothing else.
    final button = RepaintBoundary(
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: equals
                ? (hovered ? fill.withValues(alpha: 0.8) : fill)
                : wash.withValues(alpha: hovered ? strength * 2 : strength),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          // A narrow window shrinks a long name rather than cutting it.
          child: FittedBox(fit: BoxFit.scaleDown, child: face),
        ),
      ),
    );
    return MoonswingTooltip(message: tooltip, child: button);
  }
}
