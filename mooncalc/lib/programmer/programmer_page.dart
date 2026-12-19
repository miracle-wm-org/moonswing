// The Programmer page: one whole number in binary, octal, decimal and
// hexadecimal at once — the launcher's base row, unabridged. A document page.
//
// The arithmetic is `lib/calc/number_base.dart`, which the launcher answers
// `0xff` and `255 in hex` from too. Whole numbers only, exact at any size.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:mooncalc/app/copy_button.dart';
import 'package:mooncalc/calc/number_base.dart';

/// The widths a number is said to fit, smallest first.
const List<int> kProgrammerWordSizes = [8, 16, 32, 64];

/// The smallest of [kProgrammerWordSizes] that holds [value] — unsigned for
/// a positive number, two's complement for a negative one — or null past
/// 64 bits.
int? wordSizeFor(BigInt value) {
  for (final bits in kProgrammerWordSizes) {
    final fits = value.isNegative
        ? value >= -(BigInt.one << (bits - 1))
        : value < (BigInt.one << bits);
    if (fits) return bits;
  }
  return null;
}

class ProgrammerPage extends StatefulWidget {
  const ProgrammerPage({super.key});

  @override
  State<ProgrammerPage> createState() => _ProgrammerPageState();
}

class _ProgrammerPageState extends State<ProgrammerPage> {
  final TextEditingController _field = TextEditingController(text: '255');

  /// The base unprefixed digits are read in. A prefix typed wins.
  NumberBase _base = NumberBase.decimal;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  /// Switches the base digits are read in, rewriting what is typed in it so
  /// the number on screen stays the same number.
  void _readAs(NumberBase base) {
    final current = parseBaseLiteral(_field.text, as: _base);
    setState(() {
      _base = base;
      if (current != null) {
        _field.text = formatInBase(current.value, base, prefix: false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final typed = _field.text.trim();
    final number = parseBaseLiteral(typed, as: _base);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MoonswingPageHeader(
            title: 'Programmer',
            subtitle:
                'A whole number in every base. Type it in the base chosen, or '
                'with its prefix — 0x, 0b, 0o — in any. The launcher answers '
                '0xff and 255 in hex too.',
          ),
          MoonswingPageColumn(
            padding: kMoonswingPagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (final base in NumberBase.values) ...[
                      MoonswingOptionButton(
                        label: base.label,
                        selected: base == _base,
                        onTap: () => _readAs(base),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                MoonswingTextField(
                  controller: _field,
                  hint: 'A whole number',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                if (number == null)
                  MoonswingHint(
                    typed.isEmpty
                        ? 'Type a number.'
                        : 'Not a whole number in '
                              '${_base.names.first}.',
                  )
                else
                  _BaseTable(value: number.value),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BaseTable extends StatelessWidget {
  const _BaseTable({required this.value});

  final BigInt value;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final bits = wordSizeFor(value);
    final length = value.isNegative
        ? (-value - BigInt.one).bitLength + 1
        : (value.bitLength == 0 ? 1 : value.bitLength);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: theme.controlSurface,
            borderRadius: BorderRadius.circular(MoonswingRadii.card),
          ),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final base in NumberBase.values) ...[
                if (base != NumberBase.values.first)
                  Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: theme.divider,
                  ),
                _BaseRow(value: value, base: base),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        MoonswingHint(
          '${length == 1 ? '1 bit' : '$length bits'}'
          '${bits == null ? ', wider than 64' : ' · fits in $bits'}'
          '${value.isNegative ? ' as two’s complement' : ''}',
        ),
      ],
    );
  }
}

class _BaseRow extends StatelessWidget {
  const _BaseRow({required this.value, required this.base});

  final BigInt value;
  final NumberBase base;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(
              base.label,
              style: TextStyle(
                color: theme.popupForeground.withValues(alpha: 0.6),
                fontSize: MoonswingFontSizes.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              formatInBase(value, base, prefix: false, group: true),
              style: TextStyle(
                color: theme.popupForeground,
                fontSize: MoonswingFontSizes.label,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 6),
          // The prefixed form: what pastes into code.
          CopyButton(text: formatInBase(value, base)),
        ],
      ),
    );
  }
}
