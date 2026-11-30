// The controls the board is built from, as specs: each is a widget whose
// build asks the [KanbanHost] to draw it.
//
// The fields are what the board sets, nothing more — they are the contract
// between the board and every host. The shell's host draws each with the
// settings control of the same shape (`KanbanActionButton` is a
// `SettingsActionButton`, and so on), so the overview's Kanban tab is built
// from exactly the controls the rest of the overview is; the standalone app
// draws them with its own. A control the board needs and this file lacks is
// added here, and to both hosts.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonkan/host/kanban_glyph.dart';
import 'package:moonkan/host/kanban_host.dart';

/// An interface icon, resolved by the host.
class KanbanIcon extends StatelessWidget {
  const KanbanIcon(this.glyph, {super.key, this.size = 14, this.color});

  final KanbanGlyph glyph;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).icon(context, glyph, size: size, color: color);
}

/// A labelled button. [primary] is the one filled in the accent; [compact]
/// is the shorter one that sits in a banner or a row of actions.
class KanbanActionButton extends StatelessWidget {
  const KanbanActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.loading = false,
    this.enabled = true,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  /// Shows that what the button started is still going, and takes no click.
  final bool loading;
  final bool enabled;
  final bool compact;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).actionButton(context, this);
}

/// Something wrong (or worth knowing) said above the content, with an
/// optional action beside it.
class KanbanBanner extends StatelessWidget {
  const KanbanBanner({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).banner(context, this);
}

/// One choice in a [KanbanDropdown].
@immutable
class KanbanDropdownItem<T> {
  const KanbanDropdownItem({required this.value, required this.label});

  final T value;
  final String label;
}

/// One of a short list of choices, shown as the chosen one until opened.
class KanbanDropdown<T> extends StatelessWidget {
  const KanbanDropdown({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<KanbanDropdownItem<T>> items;
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).dropdown<T>(context, this);
}

/// A quiet line of text: an empty state, or what to do next.
class KanbanHint extends StatelessWidget {
  const KanbanHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).hint(context, this);
}

/// A glyph that is a button, named by its [tooltip].
class KanbanIconButton extends StatelessWidget {
  const KanbanIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.enabled = true,
    this.tooltip,
  });

  final KanbanGlyph icon;
  final VoidCallback onTap;
  final bool enabled;
  final String? tooltip;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).iconButton(context, this);
}

/// A pill among a few, lit while it is the [selected] one.
class KanbanOptionButton extends StatelessWidget {
  const KanbanOptionButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).optionButton(context, this);
}

/// A text field over a [controller] the board owns.
class KanbanTextField extends StatelessWidget {
  const KanbanTextField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hint,
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.inputFormatters,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final String? hint;
  final ValueChanged<String>? onSubmitted;

  /// One is a single line, where Enter is [onSubmitted]; more is a box that
  /// grows from [minLines] to this many before it scrolls.
  final int maxLines;
  final int? minLines;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).textField(context, this);
}

/// An on/off switch.
class KanbanToggle extends StatelessWidget {
  const KanbanToggle({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).toggle(context, this);
}

/// How long the pointer rests on something before its tooltip shows, unless
/// a [KanbanTooltip] says otherwise.
const Duration kKanbanTooltipDelay = Duration(milliseconds: 500);

/// [message] over [child] once the pointer has rested on it for [delay]. A
/// null [message] is no tooltip.
class KanbanTooltip extends StatelessWidget {
  const KanbanTooltip({
    super.key,
    required this.message,
    required this.child,
    this.delay = kKanbanTooltipDelay,
  });

  final String? message;
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).tooltip(context, this);
}

/// A calendar button beside a date field: it opens a month to pick a day
/// from, its weeks starting on the host's [KanbanHost.weekStart].
class KanbanDatePickerButton extends StatelessWidget {
  const KanbanDatePickerButton({
    super.key,
    required this.selected,
    required this.today,
    required this.onPicked,
    this.tooltip = 'Pick a date',
  });

  final DateTime? selected;
  final DateTime today;
  final ValueChanged<DateTime> onPicked;
  final String tooltip;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).datePickerButton(context, this);
}

/// An edited list: one box of rows, each with its own remove icon, reordered
/// by drag, closed by its [adder] as the last row.
class KanbanList extends StatelessWidget {
  const KanbanList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.adder,
    required this.onRemove,
    required this.onReorder,
    required this.itemKey,
    this.handleOnly = false,
    this.numbered = false,
    this.removeTooltip = 'Remove',
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final Widget adder;
  final ValueChanged<int> onRemove;

  /// Moves the row at `from` so that it ends up at index `to` — the contract
  /// [reorderedList] applies.
  final void Function(int from, int to) onReorder;

  /// Each row's identity, kept across a reorder so its fields keep their text.
  final Key Function(int index) itemKey;

  /// Whether only a grip moves a row, for rows that are themselves fields.
  final bool handleOnly;
  final bool numbered;
  final String removeTooltip;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).list(context, this);
}

/// A copy of [list] with the element at [from] moved so that it ends up at
/// index [to] — the contract of [KanbanList.onReorder].
List<T> reorderedList<T>(List<T> list, int from, int to) {
  final next = [...list];
  if (from < 0 || from >= next.length) return next;
  final item = next.removeAt(from);
  next.insert(to.clamp(0, next.length), item);
  return next;
}

/// A [KanbanList]'s last row: a field whose Enter adds what it holds.
class KanbanListAddField extends StatelessWidget {
  const KanbanListAddField({
    super.key,
    required this.label,
    required this.onSubmitted,
    this.hint,
  });

  final String label;
  final ValueChanged<String> onSubmitted;
  final String? hint;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).listAddField(context, this);
}

/// One row of a [KanbanMenuCard].
@immutable
class KanbanMenuEntry {
  const KanbanMenuEntry({
    required this.label,
    required this.onTap,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final KanbanGlyph? icon;
  final bool enabled;
}

/// A right-click menu's card.
class KanbanMenuCard extends StatelessWidget {
  const KanbanMenuCard({super.key, required this.entries});

  final List<KanbanMenuEntry> entries;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).menuCard(context, this);
}

/// The card a popup is drawn on: the host's popup surface, its rim and
/// shadow, with [child] clipped inside it.
class KanbanPopupCard extends StatelessWidget {
  const KanbanPopupCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).popupCard(context, this);
}

/// The board's search field: a magnifier, the text, and a clear button.
class KanbanSearchField extends StatelessWidget {
  const KanbanSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).searchField(context, this);
}

/// The one way the board shows that something is in flight.
class KanbanLoadingIndicator extends StatelessWidget {
  const KanbanLoadingIndicator({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) =>
      KanbanHost.of(context).loadingIndicator(context, this);
}

/// Asks the user to confirm through the host, and answers whether they did.
Future<bool> showKanbanConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? warning,
}) => KanbanHost.of(context).confirm(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  warning: warning,
);
