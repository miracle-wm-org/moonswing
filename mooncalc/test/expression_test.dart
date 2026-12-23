import 'package:flutter_test/flutter_test.dart';
import 'package:mooncalc/calc/expression.dart';

void main() {
  group('evaluateExpression', () {
    test('evaluates the usual arithmetic', () {
      expect(evaluateExpression('2+2'), '4');
      expect(evaluateExpression('10/4'), '2.5');
      expect(evaluateExpression('2^10'), '1024');
      expect(evaluateExpression('(1+2)*3'), '9');
      expect(evaluateExpression('7 % 3'), '1');
      expect(evaluateExpression('-3 + 10'), '7');
      expect(evaluateExpression('sqrt(16)+1'), '5');
    });

    test('hides binary floating-point noise', () {
      expect(evaluateExpression('0.1+0.2'), '0.3');
      expect(evaluateExpression('1/3'), '0.333333333333');
    });

    test('surrounding whitespace does not matter', () {
      expect(evaluateExpression('  2 + 2  '), '4');
    });

    test('results that are not finite have nothing to show', () {
      // These come back as infinity/NaN rather than throwing, so they have to
      // be filtered explicitly.
      expect(evaluateExpression('1/0'), isNull);
      expect(evaluateExpression('0/0'), isNull);
      expect(evaluateExpression('1e400*10'), isNull);
    });

    test('an app search never turns into a calculation', () {
      // The parser reads a bare identifier as a variable and knows `e` and
      // `pi` as constants, so the gate has to reject these before it sees them.
      expect(evaluateExpression('gimp'), isNull);
      expect(evaluateExpression('e'), isNull);
      expect(evaluateExpression('pi'), isNull);
      expect(evaluateExpression('42'), isNull);
      expect(evaluateExpression('7zip'), isNull);
      expect(evaluateExpression('python3-dev'), isNull);
      expect(evaluateExpression('x11-utils'), isNull);
      expect(evaluateExpression('gtk2-engines'), isNull);
      expect(evaluateExpression('2 apps'), isNull);
      expect(evaluateExpression(''), isNull);
    });

    test('a half-typed expression is silent, not an error', () {
      expect(evaluateExpression('2+'), isNull);
      expect(evaluateExpression('(2+3'), isNull);
      expect(evaluateExpression('2**'), isNull);
    });
  });

  group('formatResult', () {
    test('whole numbers lose their decimal tail', () {
      expect(formatResult(4.0), '4');
      expect(formatResult(-12), '-12');
    });

    test('magnitudes past exact integer range fall back to exponent form', () {
      expect(formatResult(1e14), '100000000000000');
      expect(formatResult(1e20), '1e+20');
      expect(formatResult(1.5e30), '1.5e+30');
    });

    test('non-finite values have no rendering', () {
      expect(formatResult(double.nan), isNull);
      expect(formatResult(double.infinity), isNull);
      expect(formatResult(double.negativeInfinity), isNull);
    });
  });

  group('evaluateMath', () {
    test('a bare number is its own answer, unlike in the launcher', () {
      expect(evaluateMath('5'), 5);
      expect(evaluateExpression('5'), isNull);
      expect(evaluateMath('pi'), closeTo(3.14159, 1e-5));
    });

    test('the keypad\'s typographic operators read as ASCII', () {
      expect(evaluateMath('6 × 7'), 42);
      expect(evaluateMath('10 ÷ 4'), 2.5);
      expect(evaluateMath('3 − 5'), -2);
      expect(evaluateMath('π / 2'), closeTo(1.5708, 1e-4));
    });

    test('ans is the previous answer, and nothing while there is none', () {
      expect(evaluateMath('ans * 2', ans: 21), 42);
      expect(evaluateMath('sqrt(ans)', ans: 16), 4);
      expect(evaluateMath('ans * 2'), isNull);
    });

    test('an unknown name, a half-typed expression or 1/0 is null', () {
      expect(evaluateMath('x + 1'), isNull);
      expect(evaluateMath('2 +'), isNull);
      expect(evaluateMath('1/0'), isNull);
      expect(evaluateMath(''), isNull);
      expect(evaluateMath('   '), isNull);
    });
  });

  group('scientific', () {
    void near(String expression, double value, {bool degrees = false}) =>
        expect(
          evaluateMath(
            expression,
            angles: degrees ? AngleUnit.degrees : AngleUnit.radians,
          ),
          closeTo(value, 1e-9 * (value.abs() + 1)),
          reason: expression,
        );

    test('hyperbolics, roots and logarithms', () {
      near('sinh(1)', 1.1752011936438014);
      near('cosh(1)', 1.5430806348152437);
      near('tanh(1)', 0.7615941559557649);
      near('tanh(1000)', 1);
      near('asinh(sinh(2))', 2);
      near('arcsinh(-1)', -0.881373587019543);
      near('acosh(cosh(2))', 2);
      near('atanh(0.5)', 0.5493061443340548);
      near('cbrt(-27)', -3);
      near('nrt(3, -8)', -2);
      near('nrt(4, 16)', 2);
      near('log(1000)', 3);
      near('log(2, 8)', 3);
      expect(evaluateMath('acosh(0)'), isNull);
      // The launcher knows them too.
      expect(evaluateExpression('log(100)'), '2');
    });

    test('degrees are exact at the quarter turns', () {
      expect(evaluateMath('sin(180)', angles: AngleUnit.degrees), 0);
      expect(evaluateMath('cos(90)', angles: AngleUnit.degrees), 0);
      expect(evaluateMath('cos(-180)', angles: AngleUnit.degrees), -1);
      expect(evaluateMath('tan(90)', angles: AngleUnit.degrees), isNull);
      near('sin(30)', 0.5, degrees: true);
      near('cos(60)', 0.5, degrees: true);
      near('tan(45)', 1, degrees: true);
      near('asin(1)', 90, degrees: true);
      near('acos(0)', 90, degrees: true);
      near('atan(1)', 45, degrees: true);
      near('asin(1)', 1.5707963267948966);
    });

    test('what is written on paper', () {
      near('2π', 6.283185307179586);
      near('π2', 6.283185307179586);
      near('2πℯ', 17.079468445347132);
      near('3(4 + 1)', 15);
      near('(1+1)(2+2)', 8);
      near('2sqrt(16)', 8);
      near('2 log(100)', 4);
      near('3!2', 12);
      near('.5 + 1.', 1.5);
      near('1.5e3', 1500);
      near('1.5E-3', 0.0015);
      near('2^1e1', 1024);
      near('10^-3', 0.001);
      near('2^-3^2', 1 / 512);
      near('sqrt(16', 4);
      near('2ℯ+3', 8.43656365691809);
      expect(evaluateMath('2ans', ans: 21), 42);
    });

    test('e to a power takes only the power', () {
      near('e^2+1', 8.38905609893065);
      near('ℯ^(1)*2', 5.43656365691809);
      expect(evaluateExpression('e^0+1'), '2');
    });

    test('a factorial is of a whole number, and never a long wait', () {
      expect(evaluateMath('5!'), 120);
      expect(evaluateMath('0!'), 1);
      expect(evaluateMath('2.5!'), isNull);
      expect(evaluateMath('999999999999!'), isNull);
    });
  });
}
