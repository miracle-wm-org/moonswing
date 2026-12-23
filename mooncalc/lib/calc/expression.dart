// The calculator: turns a typed expression into a result, or null when it is
// not arithmetic. Mooncalc's and the shell launcher's both — the launcher asks
// through the strict gate ([evaluateExpression]), since every query it is typed
// is an app search first; Mooncalc's own field asks [evaluateMath], where `5`
// is an answer and `ans` is the last one.
//
// Pure — no Flutter, no I/O — so the gate and the formatting are unit tested
// without a widget in sight.

import 'dart:math' as math;

import 'package:math_expressions/math_expressions.dart';

/// The names an expression may use: `math_expressions`' own, and the ones
/// [_CalculatorGrammar] adds. Stripped out before the charset
/// check so `sqrt(16)+2` is recognised as arithmetic while `sqlitebrowser` is
/// not. Longest first, so `arctan` is not partially eaten as `tan`.
const List<String> _allowedIdentifiers = [
  'arcsinh', 'arccosh', 'arctanh', //
  'arccos', 'arcsin', 'arctan', //
  'asinh', 'acosh', 'atanh', 'asin', 'acos', 'atan', //
  'sinh', 'cosh', 'tanh', //
  'ceil', 'floor', 'sqrt', 'cbrt', 'sgn', 'abs', 'nrt', 'log',
  'cos', 'sin', 'tan', 'ln', 'pi', 'e',
];

/// What is left once identifiers are removed: digits, whitespace, operators,
/// grouping, and the decimal point / argument separator.
final RegExp _arithmeticOnly = RegExp(r'^[0-9\s+\-*/^%!(),.]*$');

/// An operator or a bracket has to appear somewhere, or `5` would "evaluate"
/// to `5` and every numeric app name would grow a pointless result row.
final RegExp _hasOperator = RegExp(r'[+\-*/^%!()]');

final RegExp _hasDigit = RegExp(r'[0-9]');

/// A number on its own (possibly signed / decimal) — nothing to compute.
final RegExp _bareNumber = RegExp(r'^[+-]?\d+(\.\d+)?$');

/// What the trigonometric functions take and their inverses answer in.
enum AngleUnit { radians, degrees }

/// The package's grammar with the functions a scientific calculator has and
/// it lacks: the hyperbolics, `cbrt`, the short names of the inverses, and
/// `log` of one number, to base 10.
class _CalculatorGrammar extends GrammarParser {
  _CalculatorGrammar() {
    functions1.addAll({'asin': Asin.new, 'acos': Acos.new, 'atan': Atan.new});
    void add(String name, double Function(double x) function) =>
        addFunction(name, (arguments) => function(arguments.single));
    double asinh(double x) => x.sign * math.log(x.abs() + math.sqrt(x * x + 1));
    double acosh(double x) => math.log(x + math.sqrt(x * x - 1));
    double atanh(double x) => math.log((1 + x) / (1 - x)) / 2;
    add('sinh', (x) => (math.exp(x) - math.exp(-x)) / 2);
    add('cosh', (x) => (math.exp(x) + math.exp(-x)) / 2);
    // Past 20 it is 1 to the last bit, and exp would overflow into NaN.
    add('tanh', (x) {
      if (x.abs() > 20) return x.sign;
      final squared = math.exp(2 * x);
      return (squared - 1) / (squared + 1);
    });
    for (final prefix in const ['a', 'arc']) {
      add('${prefix}sinh', asinh);
      add('${prefix}cosh', acosh);
      add('${prefix}tanh', atanh);
    }
    add('cbrt', (x) => _root(x, 3));
    add('log', (x) => math.log(x) / math.ln10);
  }
}

/// The [degree]th root of [x] — of a negative number too, where the degree is
/// odd, which `pow` answers NaN to.
double _root(double x, double degree) => x < 0 && degree % 2 == 1
    ? -math.pow(-x, 1 / degree).toDouble()
    : math.pow(x, 1 / degree).toDouble();

class _CalculatorEvaluator extends RealEvaluator {
  _CalculatorEvaluator({this.unit = AngleUnit.radians, ContextModel? context})
    : super(context);

  final AngleUnit unit;

  bool get _degrees => unit == AngleUnit.degrees;

  /// The top of the stack through [function], in degrees; exact at the
  /// quarter turns, where a conversion to radians is not.
  void _inDegrees(double Function(double degrees) function) {
    final (value,) = pop1();
    push1(function(value.toDouble()));
  }

  static double _sine(double degrees) => switch (degrees % 360) {
    0 || 180 => 0,
    90 => 1,
    270 => -1,
    final turned => math.sin(turned * math.pi / 180),
  };

  void _toDegrees() {
    if (!_degrees) return;
    final (value,) = pop1();
    push1(value * 180 / math.pi);
  }

  @override
  void visitSin(Sin func) =>
      _degrees ? _inDegrees(_sine) : super.visitSin(func);

  @override
  void visitCos(Cos func) => _degrees
      ? _inDegrees((degrees) => _sine(degrees % 360 + 90))
      : super.visitCos(func);

  @override
  void visitTan(Tan func) => _degrees
      // Infinite at a quarter turn, which is no answer.
      ? _inDegrees((x) => _sine(x) / _sine(x % 360 + 90))
      : super.visitTan(func);

  @override
  void visitAsin(Asin func) {
    super.visitAsin(func);
    _toDegrees();
  }

  @override
  void visitAcos(Acos func) {
    super.visitAcos(func);
    _toDegrees();
  }

  @override
  void visitAtan(Atan func) {
    super.visitAtan(func);
    _toDegrees();
  }

  @override
  void visitRoot(Root func) {
    final (radicand, degree) = pop2();
    push1(_root(radicand.toDouble(), degree.toDouble()));
  }

  /// The package's counts up to its argument, however large — `999999999!`
  /// held the isolate for seconds — and rounds a fraction to a whole number.
  @override
  void visitFactorial(Factorial func) {
    final (value,) = pop1();
    if (value < 0 || value != value.roundToDouble()) {
      push1(double.nan);
    } else if (value > 170) {
      push1(double.infinity);
    } else {
      var product = 1.0;
      for (var i = 2; i <= value; i++) {
        product *= i;
      }
      push1(product);
    }
  }
}

final GrammarParser _parser = _CalculatorGrammar();
final RealEvaluator _evaluator = _CalculatorEvaluator();

/// The name the previous answer is bound to in [evaluateMath].
const String kAnswerVariable = 'ans';

/// A run of letters in an expression: in [evaluateMath], each must be spelt
/// from the names the grammar knows (and `ans`), or the parser would read it
/// as an unbound variable.
final RegExp _identifier = RegExp(r'[a-z]+');

/// Whether [query] looks enough like arithmetic to be worth parsing.
///
/// Deliberately strict. The parser is happy to read a bare identifier as a
/// variable and `e` as Euler's number, so without this an app search for `e` or
/// `pi` would sprout a calculator row.
bool looksLikeExpression(String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return false;
  if (!_hasDigit.hasMatch(trimmed)) return false;
  if (!_hasOperator.hasMatch(trimmed)) return false;
  if (_bareNumber.hasMatch(trimmed)) return false;

  var stripped = trimmed.toLowerCase();
  for (final identifier in _allowedIdentifiers) {
    stripped = stripped.replaceAll(identifier, '');
  }
  return _arithmeticOnly.hasMatch(stripped);
}

/// Evaluates [query] as a mathematical expression, or returns null when it is not
/// one (or cannot be computed).
///
/// Never throws: a half-typed expression is the normal case, since this runs on
/// every keystroke.
String? evaluateExpression(String query) {
  if (!looksLikeExpression(query)) return null;
  final result = _evaluate(query.trim(), _evaluator);
  return result == null ? null : formatResult(result);
}

/// Evaluates [expression] with no gate: a bare number is its own answer, and
/// [ans] — the previous answer, when there is one — is bound to `ans`.
///
/// What a calculator's own field asks, where nothing typed is an app's name.
/// So it reads what is written on paper as well as what the grammar takes: a
/// keypad's `×`, `÷`, `−`, `π` and `ℯ`, `2π` and `3(4 + 1)` as products,
/// `1.5e-3`, `.5`, `5.`, `10^-3`, and a bracket left open as closed at the end.
/// Angles are in [angles].
///
/// Null for anything that is not a finite number: a half-typed expression, an
/// unknown name, `1/0`. Never throws.
double? evaluateMath(
  String expression, {
  double? ans,
  AngleUnit angles = AngleUnit.radians,
}) {
  final text = normaliseExpression(expression).toLowerCase();
  if (text.isEmpty) return null;
  // Every name must be one the grammar knows, or `ans` while there is one —
  // the parser would otherwise take `x` as a variable and throw on it later,
  // or worse, read `e` out of a typo as Euler's number.
  for (final match in _identifier.allMatches(text)) {
    var rest = match.group(0)!;
    for (final identifier in [
      if (ans != null) kAnswerVariable,
      ..._allowedIdentifiers,
    ]) {
      rest = rest.replaceAll(identifier, '');
    }
    if (rest.isNotEmpty) return null;
  }
  final evaluator = _CalculatorEvaluator(
    unit: angles,
    context: ans == null
        ? null
        : (ContextModel()..bindVariableName(kAnswerVariable, Number(ans))),
  );
  final result = _evaluate(_spellOut(text), evaluator)?.toDouble();
  if (result == null || !result.isFinite) return null;
  return result;
}

/// [expression] with a keypad's typographic operators and constants made
/// ASCII, and trimmed. A constant is bracketed, so that what it is written
/// against is a product and never part of its name.
String normaliseExpression(String expression) => expression
    .replaceAll('×', '*')
    .replaceAll('÷', '/')
    .replaceAll('−', '-')
    .replaceAll('π', '(pi)')
    .replaceAll('ℯ', '(e)')
    .trim();

final RegExp _bareFraction = RegExp(r'(?<!\d)\.(?=\d)');
final RegExp _danglingPoint = RegExp(r'(?<=\d)\.(?!\d)');
final RegExp _scientific = RegExp(
  r'(?<![a-z\d.])(\d+(?:\.\d+)?)e([+-]?\d+)(?![\d.])',
);
final RegExp _signedPower = RegExp(
  r'\^\s*([+-]\s*\d+(?:\.\d+)?)(?![\d.]|\s*[\^!(a-z])',
);
final RegExp _product = RegExp(
  r'(?<=[)!])\s*(?=[\da-z(.])|(?<=(?<![a-z\d_.])[\d.]+)\s*(?=[a-z(])',
);

/// [text] with the shorthands [evaluateMath] takes written as the grammar
/// wants them.
String _spellOut(String text) {
  final spelt = text
      .replaceAll(kAnswerVariable, '($kAnswerVariable)')
      .replaceAll(_danglingPoint, '')
      .replaceAll(_bareFraction, '0.')
      .replaceAllMapped(_scientific, (m) => '(${m[1]}*10^(${m[2]}))')
      .replaceAllMapped(_signedPower, (m) => '^(${m[1]})')
      .replaceAll(_product, '*');
  final open = '('.allMatches(spelt).length - ')'.allMatches(spelt).length;
  return open > 0 ? spelt + ')' * open : spelt;
}

/// Euler's number raised to a power. The grammar gives `e^` everything after
/// it, so `e^2 + 1` came to `e^3`; bracketed, it is a base like any other.
final RegExp _eulerPower = RegExp(r'(?<![a-z\d_])e(?=\s*\^)');

num? _evaluate(String text, RealEvaluator evaluator) {
  try {
    return evaluator.evaluate(
      _parser.parse(text.replaceAll(_eulerPower, '(e)')),
    );
  } catch (_) {
    // Unbound variable, unbalanced parens, half-typed operator — all expected
    // while the user is still typing.
    return null;
  }
}

/// Renders an evaluated result the way a calculator would.
///
/// `1/0` and `0/0` come back as infinity and NaN rather than throwing, so they are
/// filtered here: there is no useful thing to show for either.
///
/// [precision] is the significant-figure count the fractional form is trimmed to;
/// the unit converter passes a shorter one, because a conversion factor is a
/// measurement. It does not reach a value that is *exactly* an integer, which
/// prints in full either way — `1 mi` is 1,609,344 mm and not 1.60934e6.
String? formatResult(num value, {int precision = 12}) {
  final asDouble = value.toDouble();
  if (!asDouble.isFinite) return null;

  // Whole numbers print without a decimal tail, but only while a double still
  // represents them exactly.
  if (asDouble == asDouble.roundToDouble() && asDouble.abs() < 1e15) {
    return asDouble.toInt().toString();
  }

  // Trim to a precision that hides binary-floating-point noise: 0.1 + 0.2
  // should read 0.3, not 0.30000000000000004.
  final text = asDouble.toStringAsPrecision(precision);
  final exponent = text.indexOf('e');
  if (exponent == -1) return _trimZeros(text);
  return '${_trimZeros(text.substring(0, exponent))}${text.substring(exponent)}';
}

String _trimZeros(String mantissa) {
  if (!mantissa.contains('.')) return mantissa;
  var trimmed = mantissa.replaceFirst(RegExp(r'0+$'), '');
  if (trimmed.endsWith('.')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}
