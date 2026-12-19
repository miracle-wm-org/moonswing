import 'package:flutter_test/flutter_test.dart';
import 'package:mooncalc/calc/expression.dart';
import 'package:mooncalc/calc/number_base.dart';
import 'package:mooncalc/calc/unit_convert.dart';

/// The answers as the launcher's row would print them.
List<String>? row(String query) => convertBaseQuery(
  query,
)?.results.map((result) => result.toString()).toList();

void main() {
  group('parseBaseLiteral', () {
    test('reads each prefix, either case, and a sign', () {
      expect(
        parseBaseLiteral('0xff'),
        BaseNumber(BigInt.from(255), NumberBase.hexadecimal),
      );
      expect(parseBaseLiteral('0XFF')!.value, BigInt.from(255));
      expect(parseBaseLiteral('0b1010')!.value, BigInt.from(10));
      expect(parseBaseLiteral('0o17')!.value, BigInt.from(15));
      expect(parseBaseLiteral('-0x10')!.value, BigInt.from(-16));
      expect(
        parseBaseLiteral('255'),
        BaseNumber(BigInt.from(255), NumberBase.decimal),
      );
    });

    test('takes the separators a grouped number is written with', () {
      expect(parseBaseLiteral('0xFFFF_FFFF')!.value, BigInt.from(0xFFFFFFFF));
      expect(parseBaseLiteral('1,000,000')!.value, BigInt.from(1000000));
      expect(parseBaseLiteral('0b 0101 1111')!.value, BigInt.from(0x5F));
    });

    test('unprefixed digits are read in the base asked for', () {
      expect(
        parseBaseLiteral('ff', as: NumberBase.hexadecimal)!.value,
        BigInt.from(255),
      );
      expect(parseBaseLiteral('ff'), isNull);
      // A prefix still wins.
      expect(
        parseBaseLiteral('0b11', as: NumberBase.hexadecimal)!.value,
        BigInt.from(3),
      );
    });

    test('a digit outside the base is no number', () {
      expect(parseBaseLiteral('0b102'), isNull);
      expect(parseBaseLiteral('0o8'), isNull);
      expect(parseBaseLiteral('0xfg'), isNull);
      expect(parseBaseLiteral('0x'), isNull);
      expect(parseBaseLiteral(''), isNull);
      expect(parseBaseLiteral('-'), isNull);
    });

    test('is exact past a double\'s 53 bits', () {
      expect(
        formatInBase(
          parseBaseLiteral('0xFFFFFFFFFFFFFFFF')!.value,
          NumberBase.decimal,
        ),
        '18446744073709551615',
      );
    });
  });

  group('formatInBase', () {
    test('upper-case digits, lower-case prefix', () {
      expect(formatInBase(BigInt.from(255), NumberBase.hexadecimal), '0xFF');
      expect(formatInBase(BigInt.from(-10), NumberBase.binary), '-0b1010');
      expect(
        formatInBase(BigInt.from(8), NumberBase.octal, prefix: false),
        '10',
      );
    });

    test('groups whole nibbles, and decimal in thousands', () {
      expect(
        formatInBase(BigInt.from(5), NumberBase.binary, group: true),
        '0b0101',
      );
      expect(
        formatInBase(
          BigInt.from(0x1FF),
          NumberBase.binary,
          group: true,
          prefix: false,
        ),
        '0001 1111 1111',
      );
      expect(
        formatInBase(
          BigInt.from(0x12345),
          NumberBase.hexadecimal,
          group: true,
          prefix: false,
        ),
        '0001 2345',
      );
      expect(
        formatInBase(BigInt.from(1234567), NumberBase.decimal, group: true),
        '1,234,567',
      );
      expect(
        formatInBase(
          BigInt.from(511),
          NumberBase.octal,
          group: true,
          prefix: false,
        ),
        '777',
      );
      expect(
        formatInBase(
          BigInt.from(4095),
          NumberBase.octal,
          group: true,
          prefix: false,
        ),
        '7 777',
      );
    });
  });

  group('convertBaseQuery', () {
    test(
      'a prefixed literal is answered in the other three, decimal first',
      () {
        expect(row('0xff'), ['255', '0b11111111', '0o377']);
        expect(row('0b1010'), ['10', '0xA', '0o12']);
        expect(convertBaseQuery('0xff')!.explicit, isFalse);
      },
    );

    test('a named target is answered alone', () {
      expect(row('255 in hex'), ['0xFF']);
      expect(row('255 to binary'), ['0b11111111']);
      expect(row('0xff as dec'), ['255']);
      expect(row('0b1111 into octal'), ['0o17']);
      expect(convertBaseQuery('255 in hex')!.explicit, isTrue);
    });

    test('a bare decimal, or words, are not a question', () {
      expect(convertBaseQuery('255'), isNull);
      expect(convertBaseQuery('7zip'), isNull);
      expect(convertBaseQuery('hex editor'), isNull);
      expect(convertBaseQuery('5 in dock'), isNull);
      expect(convertBaseQuery('0x 1'), isNull);
      expect(convertBaseQuery(''), isNull);
    });

    test('never two answers to one launcher query', () {
      for (final query in ['0xff', '255 in hex', '0b1010 to dec']) {
        expect(evaluateExpression(query), isNull, reason: query);
        expect(convertQuery(query), isNull, reason: query);
      }
    });
  });
}
