// The calculator: turns a typed expression into a result, or null when it is
// not arithmetic. Mooncalc's and the shell launcher's both — the launcher asks
// through the strict gate ([evaluateExpression]), since every query it is typed
// is an app search first; Mooncalc's own field asks [evaluateMath], where `5`
// is an answer and `ans` is the last one.
//
// Pure — no Flutter, no I/O — so the gate and the formatting are unit tested
// without a widget in sight.

import 'package:math_expressions/math_expressions.dart';

/// Identifiers `math_expressions` understands. Stripped out before the charset
/// check so `sqrt(16)+2` is recognised as arithmetic while `sqlitebrowser` is
/// not. Longest first, so `arctan` is not partially eaten as `tan`.
const List<String> _allowedIdentifiers = [
  'arccos', 'arcsin', 'arctan', //
  'ceil', 'floor', 'sqrt', 'sgn', 'abs', 'nrt', 'log',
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

final GrammarParser _parser = GrammarParser();
final RealEvaluator _evaluator = RealEvaluator();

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
/// The typographic operators a keypad shows (`×`, `÷`, `−`) are read as the
/// ASCII ones. Null for anything that is not a finite number: a half-typed
/// expression, an unknown name, `1/0`. Never throws.
double? evaluateMath(String expression, {double? ans}) {
  final text = normaliseExpression(expression);
  if (text.isEmpty) return null;
  // Every name must be one the grammar knows, or `ans` while there is one —
  // the parser would otherwise take `x` as a variable and throw on it later,
  // or worse, read `e` out of a typo as Euler's number.
  for (final match in _identifier.allMatches(text.toLowerCase())) {
    var rest = match.group(0)!;
    for (final identifier in [
      if (ans != null) kAnswerVariable,
      ..._allowedIdentifiers,
    ]) {
      rest = rest.replaceAll(identifier, '');
    }
    if (rest.isNotEmpty) return null;
  }
  final evaluator = ans == null
      ? _evaluator
      : RealEvaluator(
          ContextModel()..bindVariableName(kAnswerVariable, Number(ans)),
        );
  final result = _evaluate(text, evaluator)?.toDouble();
  if (result == null || !result.isFinite) return null;
  return result;
}

/// [expression] with a keypad's typographic operators made ASCII, and trimmed.
String normaliseExpression(String expression) => expression
    .replaceAll('×', '*')
    .replaceAll('÷', '/')
    .replaceAll('−', '-')
    .replaceAll('π', 'pi')
    .trim();

num? _evaluate(String text, RealEvaluator evaluator) {
  try {
    return evaluator.evaluate(_parser.parse(text));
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
