// Number bases: `0xff`, `0b1010`, `255 in hex` — a whole number said in
// binary, octal, decimal and hexadecimal. Mooncalc's Programmer page and the
// shell launcher's base row both.
//
// Pure — no Flutter, no I/O. Whole numbers only, and as `BigInt`, so a 64-bit
// mask or a hash prefix is exact rather than rounded through a double.
//
// Disjoint from the other two answers by construction: a literal with a prefix
// is no quantity (`unitForToken('xff')` is null) and carries no operator, and
// `255 in hex` names no unit — so the launcher can never show two rows for one
// query.

/// The four bases, with the prefix a literal in each is written with.
enum NumberBase {
  decimal(10, '', 'DEC', ['decimal', 'dec', 'denary']),
  hexadecimal(16, '0x', 'HEX', ['hexadecimal', 'hex']),
  binary(2, '0b', 'BIN', ['binary', 'bin']),
  octal(8, '0o', 'OCT', ['octal', 'oct']);

  const NumberBase(this.radix, this.prefix, this.label, this.names);

  final int radix;

  /// What a literal in this base starts with; empty for decimal.
  final String prefix;

  /// The short name a programmer's calculator labels the row with.
  final String label;

  /// The words that name it as a target: `255 to hex`, `0xff in decimal`.
  final List<String> names;

  static NumberBase? named(String word) {
    final lower = word.toLowerCase();
    for (final base in values) {
      if (base.names.contains(lower)) return base;
    }
    return null;
  }
}

/// A whole number and the base it was written in.
class BaseNumber {
  const BaseNumber(this.value, this.base);

  final BigInt value;
  final NumberBase base;

  @override
  bool operator ==(Object other) =>
      other is BaseNumber && other.value == value && other.base == base;

  @override
  int get hashCode => Object.hash(value, base);

  @override
  String toString() => formatInBase(value, base);
}

/// A number-base query answered: what was typed, and what it is in the others.
class BaseConversion {
  const BaseConversion({
    required this.input,
    required this.results,
    required this.explicit,
  });

  final BaseNumber input;

  /// One entry when the query named its target (`255 in hex`); otherwise the
  /// other three bases, decimal first.
  final List<BaseNumber> results;

  /// Whether the query named its target base.
  final bool explicit;
}

const List<String> _connectives = ['to', 'in', 'into', 'as', '>'];

final RegExp _digitsFor2 = RegExp(r'^[01]+$');
final RegExp _digitsFor8 = RegExp(r'^[0-7]+$');
final RegExp _digitsFor10 = RegExp(r'^[0-9]+$');
final RegExp _digitsFor16 = RegExp(r'^[0-9a-fA-F]+$');

/// Separators a long literal may be grouped with: `0xFFFF_FFFF`, `1 000 000`
/// read back from a Programmer row, `1,000,000`.
final RegExp _separators = RegExp(r"[_\s,']");

/// Parses a literal in any base: `0xff`, `0b1010`, `0o17`, `-0x10`, `255`.
///
/// Decimal needs no prefix. [as] reads unprefixed digits in that base instead —
/// the Programmer page's field, set to hexadecimal, takes `ff`. Null for
/// anything that is not exactly one whole number.
BaseNumber? parseBaseLiteral(String text, {NumberBase? as}) {
  var rest = text.trim().replaceAll(_separators, '');
  if (rest.isEmpty) return null;
  var negative = false;
  if (rest.startsWith('-') || rest.startsWith('+')) {
    negative = rest.startsWith('-');
    rest = rest.substring(1);
  }
  NumberBase? base;
  final lower = rest.toLowerCase();
  for (final candidate in NumberBase.values) {
    if (candidate.prefix.isNotEmpty && lower.startsWith(candidate.prefix)) {
      base = candidate;
      rest = rest.substring(candidate.prefix.length);
      break;
    }
  }
  base ??= as ?? NumberBase.decimal;
  if (rest.isEmpty || !_validDigits(rest, base)) return null;
  final value = BigInt.parse(rest, radix: base.radix);
  return BaseNumber(negative ? -value : value, base);
}

bool _validDigits(String digits, NumberBase base) => switch (base) {
  NumberBase.binary => _digitsFor2.hasMatch(digits),
  NumberBase.octal => _digitsFor8.hasMatch(digits),
  NumberBase.decimal => _digitsFor10.hasMatch(digits),
  NumberBase.hexadecimal => _digitsFor16.hasMatch(digits),
};

/// [value] written in [base]: `0xFF`, `0b1010`, `255`.
///
/// Hexadecimal digits are upper case, the prefix lower. [prefix] false leaves
/// the prefix off; [group] breaks the digits up for reading — binary and
/// hexadecimal into padded fours, octal into threes, decimal into threes with
/// commas.
String formatInBase(
  BigInt value,
  NumberBase base, {
  bool prefix = true,
  bool group = false,
}) {
  final negative = value.isNegative;
  var digits = value.abs().toRadixString(base.radix).toUpperCase();
  if (group) digits = _group(digits, base);
  return '${negative ? '-' : ''}${prefix ? base.prefix : ''}$digits';
}

String _group(String digits, NumberBase base) {
  final nibbles = base == NumberBase.binary || base == NumberBase.hexadecimal;
  final size = nibbles ? 4 : 3;
  final separator = base == NumberBase.decimal ? ',' : ' ';
  if (nibbles) {
    // Binary and hexadecimal are read in whole nibbles and words: pad to the
    // group so `0b101` reads `0101`, a nibble, not a stray three bits.
    final pad = (size - digits.length % size) % size;
    digits = '${'0' * pad}$digits';
  }
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % size == 0) buffer.write(separator);
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// Answers [query] as a number-base conversion, or null when it is not one.
///
/// `0xff` (any prefixed literal) is answered in the other bases; `255 in hex`
/// and `0xff to binary` in the one named. A bare decimal number is not a
/// question — every numeric app name would grow a row. Never throws.
BaseConversion? convertBaseQuery(String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;

  final words = trimmed.split(RegExp(r'\s+'));
  if (words.length >= 3 &&
      _connectives.contains(words[words.length - 2].toLowerCase())) {
    final target = NumberBase.named(words.last);
    final input = target == null
        ? null
        : parseBaseLiteral(words.sublist(0, words.length - 2).join(' '));
    if (target != null && input != null) {
      return BaseConversion(
        input: input,
        results: [BaseNumber(input.value, target)],
        explicit: true,
      );
    }
  }

  // Grouped spaces would let `0x 1` through; a bare literal is one word.
  if (words.length != 1) return null;
  final input = parseBaseLiteral(trimmed);
  if (input == null || input.base == NumberBase.decimal) return null;
  return BaseConversion(
    input: input,
    results: [
      for (final base in NumberBase.values)
        if (base != input.base) BaseNumber(input.value, base),
    ],
    explicit: false,
  );
}
