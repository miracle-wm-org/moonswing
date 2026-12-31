// The Calculator and Scientific pages: a short tape of what has been answered,
// the field, and a keypad over the rest of the window. A workspace — it fills
// the page under no header of its own. One widget for both, so a calculation
// half typed on one is still there on the other.
//
// The field answers what the launcher does — a calculation, a conversion, a
// number base (`lib/calc/answer.dart`) — live as it is typed, and Enter puts it
// on the tape. `ans` is the last answer that was one number.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:mooncalc/app/copy_button.dart';
import 'package:mooncalc/calc/answer.dart';
import 'package:mooncalc/calc/expression.dart';
import 'package:mooncalc/calculator/calculator_session.dart';
import 'package:mooncalc/calculator/keypad.dart';

/// The widest the calculator's column grows, and the scientific one's: past
/// it the keys are only further apart.
const double kCalculatorMaxWidth = 720;
const double kScientificMaxWidth = 1100;

/// The least the page is laid out in; a shorter window scrolls it.
const double kCalculatorMinHeight = 440;

/// The tape's share of the page's height, and its limits: a few lines, the
/// rest a scroll away. Decided by the window alone, never by what is on the
/// tape, or the keys would move under the pointer as answers are kept.
const double kTapeShare = 0.16;
const double kTapeMinHeight = 60;
const double kTapeMaxHeight = 150;

/// The size the field is set in.
const double kCalculatorFieldSize = 28;

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({
    super.key,
    required this.session,
    this.scientific = false,
    this.active = true,
    this.onDismiss,
  });

  final CalculatorSession session;

  /// Whether the scientific keys are shown beside the everyday ones.
  final bool scientific;

  /// Whether the page is the one showing: the field takes the keyboard when
  /// it becomes so.
  final bool active;

  /// Called by Escape with nothing typed, where there is something to close:
  /// the shell's popup. Null in the app's window, where Escape only clears.
  final VoidCallback? onDismiss;

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  TextEditingController get _field => widget.session.field;
  final FocusNode _focus = FocusNode(debugLabel: 'mooncalc-field');
  final ScrollController _tapeScroll = ScrollController();

  /// The session's field may already hold something, typed into an earlier page.
  late CalcAnswer? _preview = widget.session.preview(_field.text);

  @override
  void initState() {
    super.initState();
    if (widget.active) _focusSoon();
  }

  @override
  void didUpdateWidget(CalculatorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        (!oldWidget.active || widget.scientific != oldWidget.scientific)) {
      _focusSoon();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _tapeScroll.dispose();
    super.dispose();
  }

  void _focusSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && widget.active) _focus.requestFocus();
  });

  void _changed(String text) =>
      setState(() => _preview = widget.session.preview(text));

  void _submit([String? _]) {
    if (widget.session.commit(_field.text) == null) return;
    _field.clear();
    setState(() => _preview = null);
    _focus.requestFocus();
  }

  /// Puts [text] at the caret, over whatever is selected.
  void _insert(String text) {
    final value = _field.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final updated = value.text.replaceRange(
      selection.start,
      selection.end,
      text,
    );
    _field.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: selection.start + text.length),
    );
    _changed(updated);
    _focus.requestFocus();
  }

  void _backspace() {
    final value = _field.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    if (!selection.isCollapsed) {
      _insert('');
      return;
    }
    if (selection.start == 0) return;
    // One character back, whole: an emoji pasted in is two code units.
    final before = value.text.characters
        .take(value.text.substring(0, selection.start).characters.length - 1)
        .toString();
    final updated = before + value.text.substring(selection.start);
    _field.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: before.length),
    );
    _changed(updated);
    _focus.requestFocus();
  }

  void _clear() {
    _field.clear();
    _changed('');
    _focus.requestFocus();
  }

  void _escape() {
    if (_field.text.isEmpty) {
      widget.onDismiss?.call();
    } else {
      _clear();
    }
  }

  void _key(CalculatorKey key) => switch (key.action) {
    KeyAction.insert => _insert(key.insert),
    KeyAction.backspace => _backspace(),
    KeyAction.clear => _clear(),
    KeyAction.equals => _submit(),
    KeyAction.angles => _toggleAngles(),
  };

  void _toggleAngles() {
    widget.session.toggleAngles();
    _changed(_field.text);
    _focus.requestFocus();
  }

  /// A tape line clicked: its answer, where it is one number, into the field.
  void _reuse(TapeEntry entry) {
    final number = entry.answer.number;
    _insert(number == null ? entry.query : (formatResult(number) ?? ''));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = math.max(constraints.maxHeight, kCalculatorMinHeight);
      return SingleChildScrollView(
        child: SizedBox(
          height: height,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.scientific
                    ? kScientificMaxWidth
                    : kCalculatorMaxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                // Everything here types into the field, so a press on any of
                // it is not one outside the field and leaves it the keyboard.
                child: TextFieldTapRegion(
                  child: _buildColumn(
                    tapeHeight: (height * kTapeShare).clamp(
                      kTapeMinHeight,
                      kTapeMaxHeight,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _buildColumn({required double tapeHeight}) {
    final degrees = widget.session.angles == AngleUnit.degrees;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: tapeHeight,
          child: ListenableBuilder(
            listenable: widget.session,
            builder: (context, _) => _Tape(
              tape: widget.session.tape,
              controller: _tapeScroll,
              onReuse: _reuse,
              onClear: widget.session.clear,
            ),
          ),
        ),
        const SizedBox(height: 8),
        CallbackShortcuts(
          bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
          child: MoonswingTextField(
            controller: _field,
            focusNode: _focus,
            fontSize: kCalculatorFieldSize,
            // The keypad types at the caret: a field that selected itself on
            // the way back from a click would have the next key replace it.
            selectAllOnFocus: false,
            hint: '6 × 7, 5 km to mi, 0xff',
            onChanged: _changed,
            onSubmitted: _submit,
          ),
        ),
        const SizedBox(height: 8),
        _Preview(
          answer: _preview,
          typed: _field.text.trim().isNotEmpty,
          degrees: degrees,
        ),
        const SizedBox(height: 12),
        Expanded(
          child: CalculatorKeypad(
            onKey: _key,
            scientific: widget.scientific,
            degrees: degrees,
          ),
        ),
      ],
    );
  }
}

/// What has been answered, one line each, newest at the bottom and the list
/// anchored there.
class _Tape extends StatelessWidget {
  const _Tape({
    required this.tape,
    required this.controller,
    required this.onReuse,
    required this.onClear,
  });

  final List<TapeEntry> tape;
  final ScrollController controller;
  final ValueChanged<TapeEntry> onReuse;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (tape.isEmpty) {
      return const Align(
        alignment: Alignment.bottomLeft,
        child: MoonswingHint('Enter keeps an answer here; ans is the last.'),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MoonswingIconButton(
          icon: MoonswingGlyph.trash,
          tooltip: 'Clear tape',
          onTap: onClear,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ListView.builder(
            controller: controller,
            reverse: true,
            itemCount: tape.length,
            itemBuilder: (context, index) {
              final entry = tape[tape.length - 1 - index];
              return _TapeRow(entry: entry, onTap: () => onReuse(entry));
            },
          ),
        ),
      ],
    );
  }
}

class _TapeRow extends StatelessWidget {
  const _TapeRow({required this.entry, required this.onTap});

  final TapeEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return RepaintBoundary(
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  entry.query,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.popupForeground.withValues(alpha: 0.6),
                    fontSize: MoonswingFontSizes.body,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '= ${entry.answer.text}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.popupForeground,
                    fontSize: MoonswingFontSizes.label,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              CopyButton(text: entry.answer.text),
            ],
          ),
        ),
      ),
    );
  }
}

/// The answer to what is typed, before Enter keeps it.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.answer,
    required this.typed,
    required this.degrees,
  });

  final CalcAnswer? answer;

  /// Whether anything is typed — the difference between "nothing yet" and
  /// "no answer to that".
  final bool typed;

  /// Whether angles are in degrees, said on either page: the key that shows
  /// it is only on one, and `sin(30)` depends on it on both.
  final bool degrees;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final answer = this.answer;
    // One fixed height, so the keypad does not jump as an answer comes and
    // goes with each keystroke.
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          if (degrees)
            Text(
              'Degrees',
              style: TextStyle(
                color: theme.popupForeground.withValues(alpha: 0.6),
                fontSize: MoonswingFontSizes.secondary,
              ),
            ),
          Expanded(
            child: Text(
              answer != null
                  ? '= ${answer.text}'
                  : typed
                  ? 'No answer yet'
                  : '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: answer != null
                    ? theme.accentText
                    : theme.popupForeground.withValues(alpha: 0.5),
                fontSize: answer != null
                    ? MoonswingFontSizes.heading
                    : MoonswingFontSizes.body,
                fontWeight: answer != null ? FontWeight.w600 : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (answer != null) ...[
            const SizedBox(width: 6),
            CopyButton(text: answer.text),
          ],
        ],
      ),
    );
  }
}
