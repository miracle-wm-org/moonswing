// The Converter page: one quantity in every unit of its dimension at once —
// the launcher's conversion row, unabridged. A document page: a header over the
// content column.
//
// The table is the launcher's (`lib/calc/unit_convert.dart`), so a unit added
// there is offered here and answered there alike.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:mooncalc/app/copy_button.dart';
import 'package:mooncalc/calc/unit_convert.dart';

/// A unit's name as a row says it, where its id does not read as one.
const Map<String, String> _unitNames = {
  'psi': 'pounds per square inch',
  'btu': 'British thermal unit',
  'millimetre-of-mercury': 'millimetre of mercury',
};

/// `nautical-mile` → `nautical mile`.
String unitName(ConvertibleUnit unit) =>
    _unitNames[unit.id] ?? unit.id.replaceAll('-', ' ');

/// What an amount may be typed as: a signed decimal, nothing else.
final RegExp _amountCharacters = RegExp(r'[0-9.\-+]');

class ConverterPage extends StatefulWidget {
  const ConverterPage({super.key});

  @override
  State<ConverterPage> createState() => _ConverterPageState();
}

class _ConverterPageState extends State<ConverterPage> {
  final TextEditingController _amount = TextEditingController(text: '1');

  UnitDimension _dimension = UnitDimension.length;

  /// The unit chosen to convert from, for each dimension visited — so going
  /// to Mass and back to Length finds miles still chosen.
  final Map<UnitDimension, ConvertibleUnit> _from = {};

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  ConvertibleUnit get _source => _from[_dimension] ?? unitsOf(_dimension).first;

  @override
  Widget build(BuildContext context) {
    final amount = double.tryParse(_amount.text.trim());
    final source = _source;
    final input = amount == null || !amount.isFinite
        ? null
        : Quantity(amount, source);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const MoonswingPageHeader(
            title: 'Converter',
            subtitle:
                'One amount in every unit at once. The launcher answers the '
                'same table: type 5 km to mi, or just 1 kg.',
          ),
          MoonswingPageColumn(
            padding: kMoonswingPagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    // Each its own width: a pill fills the width it is
                    // given, and a wrap gives it the whole row.
                    for (final dimension in UnitDimension.values)
                      IntrinsicWidth(
                        child: MoonswingOptionButton(
                          label: dimension.label,
                          selected: dimension == _dimension,
                          onTap: () => setState(() => _dimension = dimension),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    SizedBox(
                      width: 180,
                      child: MoonswingTextField(
                        controller: _amount,
                        hint: 'Amount',
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(_amountCharacters),
                        ],
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // The dropdown fills what it is given, so it is given the
                    // rest of the row.
                    Expanded(
                      child: MoonswingDropdown<ConvertibleUnit>(
                        items: [
                          for (final unit in unitsOf(_dimension))
                            MoonswingDropdownItem(
                              value: unit,
                              label: '${unit.symbol} — ${unitName(unit)}',
                            ),
                        ],
                        selected: source,
                        onSelected: (unit) =>
                            setState(() => _from[_dimension] = unit),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (input == null)
                  const MoonswingHint('Type an amount to convert.')
                else
                  _ConversionTable(input: input),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [input] in every other unit of its dimension, one row each.
class _ConversionTable extends StatelessWidget {
  const _ConversionTable({required this.input});

  final Quantity input;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final rows = [
      for (final unit in unitsOf(input.unit.dimension))
        if (unit != input.unit) convertQuantity(input, unit),
    ];
    return Container(
      decoration: BoxDecoration(
        color: theme.controlSurface,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: theme.divider,
              ),
            _ConversionRow(quantity: rows[i]),
          ],
        ],
      ),
    );
  }
}

class _ConversionRow extends StatelessWidget {
  const _ConversionRow({required this.quantity});

  final Quantity quantity;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final value = formatQuantityValue(quantity.value) ?? '—';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              unitName(quantity.unit),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.popupForeground.withValues(alpha: 0.65),
                fontSize: MoonswingFontSizes.body,
              ),
            ),
          ),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    color: theme.popupForeground,
                    fontSize: MoonswingFontSizes.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' ${quantity.unit.symbol}',
                  style: TextStyle(
                    color: theme.popupForeground.withValues(alpha: 0.65),
                    fontSize: MoonswingFontSizes.body,
                  ),
                ),
              ],
            ),
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          CopyButton(text: formatQuantity(quantity)),
        ],
      ),
    );
  }
}
