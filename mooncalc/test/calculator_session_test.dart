import 'package:flutter_test/flutter_test.dart';
import 'package:mooncalc/calc/answer.dart';
import 'package:mooncalc/calculator/calculator_session.dart';

void main() {
  test('Enter keeps an answer, and a number becomes ans', () {
    final session = CalculatorSession();
    var notified = 0;
    session.addListener(() => notified++);

    expect(session.commit(' 6 * 7 ')?.text, '42');
    expect(session.tape.single.query, '6 * 7');
    expect(session.ans, 42);
    expect(session.preview('ans / 2')?.text, '21');
    expect(notified, 1);
  });

  test('a query with no answer changes nothing', () {
    final session = CalculatorSession();
    var notified = 0;
    session.addListener(() => notified++);
    expect(session.commit('2 +'), isNull);
    expect(session.commit('firefox'), isNull);
    expect(session.tape, isEmpty);
    expect(notified, 0);
  });

  test('conversions and bases answer too; only one number is ans', () {
    final session = CalculatorSession();
    expect(session.commit('5 km to mi'), isA<ConversionAnswer>());
    expect(session.ans, closeTo(3.10686, 1e-5));
    // A quantity's peers are several answers, so none of them is ans.
    expect(session.commit('1 kg'), isA<ConversionAnswer>());
    expect(session.ans, closeTo(3.10686, 1e-5));
    expect(session.commit('255 in hex')?.text, '0xFF');
    expect(session.ans, 255);
    expect(session.commit('0xff')?.text, '255, 0b11111111, 0o377');
    expect(session.ans, 255);
  });

  test('the tape keeps the newest, up to its limit', () {
    final session = CalculatorSession();
    for (var i = 0; i < kCalculatorTapeLimit + 5; i++) {
      session.commit('$i + 0');
    }
    expect(session.tape.length, kCalculatorTapeLimit);
    expect(session.tape.first.query, '5 + 0');
  });

  test('clear forgets the tape and ans', () {
    final session = CalculatorSession()..commit('2 + 2');
    session.clear();
    expect(session.tape, isEmpty);
    expect(session.ans, isNull);
    expect(session.preview('ans'), isNull);
  });
}
