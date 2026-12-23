// What Mooncalc's field answers: a calculation, a conversion or a number base —
// the launcher's three rows as one answer.
//
// The launcher asks each through its strict gate, because every query it is
// typed is an app search first. Mooncalc's field has no apps to find, so the
// calculation is asked ungated ([evaluateMath]): `5` is an answer, and `ans` is
// the last one.
//
// Pure — no Flutter, no I/O.

import 'package:mooncalc/calc/expression.dart';
import 'package:mooncalc/calc/number_base.dart';
import 'package:mooncalc/calc/unit_convert.dart';

/// One answer to a query.
sealed class CalcAnswer {
  const CalcAnswer();

  /// The answer as one line: what is copied, and what the tape prints.
  String get text;

  /// The answer as one number, for `ans` — or null where it is several (a
  /// quantity's peers) and so no one of them is "the" answer.
  double? get number;
}

/// `6 × 7` = 42.
final class MathAnswer extends CalcAnswer {
  const MathAnswer(this.value);

  final double value;

  @override
  String get text => formatResult(value) ?? '';

  @override
  double get number => value;
}

/// `5 km to mi` = 3.10686 mi; `1 kg` = 2.20462 lb, 35.274 oz, …
final class ConversionAnswer extends CalcAnswer {
  const ConversionAnswer(this.conversion);

  final UnitConversion conversion;

  @override
  String get text => conversion.results.map(formatQuantity).join(', ');

  @override
  double? get number =>
      conversion.explicit ? conversion.results.single.value : null;
}

/// `255 in hex` = 0xFF; `0xff` = 255, 0b11111111, 0o377.
final class BaseAnswer extends CalcAnswer {
  const BaseAnswer(this.conversion);

  final BaseConversion conversion;

  @override
  String get text => conversion.results.join(', ');

  @override
  double? get number =>
      conversion.explicit ? conversion.input.value.toDouble() : null;
}

/// Answers [query], or null when it is none of the three. [ans] is bound to
/// `ans` in a calculation, and its angles are in [angles]. Never throws.
CalcAnswer? answerQuery(
  String query, {
  double? ans,
  AngleUnit angles = AngleUnit.radians,
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;
  // A prefixed literal first: `0b10` must not be read by a grammar that might
  // one day take `b10` for a name.
  if (convertBaseQuery(trimmed) case final base?) return BaseAnswer(base);
  if (evaluateMath(trimmed, ans: ans, angles: angles) case final value?) {
    return MathAnswer(value);
  }
  if (convertQuery(trimmed) case final conversion?) {
    return ConversionAnswer(conversion);
  }
  return null;
}
