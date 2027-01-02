// The controls a client is built from, as specs: each is a widget whose
// build asks the [MoonswingHost] to draw it.
//
// The fields are the contract between every client and every host. The
// shell's host draws each with the settings control of the same shape
// (`MoonswingActionButton` is a `SettingsActionButton`, and so on), so an
// embedded client is built from exactly the controls the shell's own surfaces
// are; the standalone host draws them with its own. A control a client needs
// and this file lacks is added here, and to both hosts — never drawn by the
// client itself, or it is the one control that does not follow the theme.

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';

/// An interface icon, resolved by the host.
class MoonswingIcon extends StatelessWidget {
  const MoonswingIcon(this.glyph, {super.key, this.size = 14, this.color});

  final MoonswingGlyph glyph;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).icon(context, glyph, size: size, color: color);
}

/// A labelled button. [primary] is the one filled in the accent; [compact]
/// is the shorter one that sits in a banner or a row of actions;
/// [destructive] is drawn in the error red, for an act that cannot be undone.
class MoonswingActionButton extends StatelessWidget {
  const MoonswingActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.destructive = false,
    this.loading = false,
    this.enabled = true,
    this.compact = false,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  /// Tinted in [kMoonswingErrorColor]: a delete, beside the buttons that are
  /// not. Not combined with [primary].
  final bool destructive;

  /// A glyph before the label.
  final MoonswingGlyph? icon;

  /// Shows that what the button started is still going, and takes no click.
  final bool loading;
  final bool enabled;
  final bool compact;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).actionButton(context, this);
}

/// Something wrong (or worth knowing) said above the content, with an
/// optional action beside it.
class MoonswingBanner extends StatelessWidget {
  const MoonswingBanner({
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
      MoonswingHost.of(context).banner(context, this);
}

/// One choice in a [MoonswingDropdown].
@immutable
class MoonswingDropdownItem<T> {
  const MoonswingDropdownItem({required this.value, required this.label});

  final T value;
  final String label;
}

/// One of a short list of choices, shown as the chosen one until opened.
class MoonswingDropdown<T> extends StatelessWidget {
  const MoonswingDropdown({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<MoonswingDropdownItem<T>> items;
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).dropdown<T>(context, this);
}

/// A quiet line of text: an empty state, or what to do next.
class MoonswingHint extends StatelessWidget {
  const MoonswingHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).hint(context, this);
}

/// A glyph that is a button, named by its [tooltip].
class MoonswingIconButton extends StatelessWidget {
  const MoonswingIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.enabled = true,
    this.active = false,
    this.tooltip,
  });

  final MoonswingGlyph icon;
  final VoidCallback onTap;
  final bool enabled;

  /// Drawn in the accent whether or not the pointer is on it: a toggle that
  /// is on, or the one of a pair that is chosen.
  final bool active;
  final String? tooltip;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).iconButton(context, this);
}

/// A pill among a few, lit while it is the [selected] one.
class MoonswingOptionButton extends StatelessWidget {
  const MoonswingOptionButton({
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
      MoonswingHost.of(context).optionButton(context, this);
}

/// One tab in a strip of them under a client's header — a page switch a level
/// below the environment's own tabs: the label, lit and underlined in the
/// accent while it is the [selected] one.
class MoonswingTab extends StatelessWidget {
  const MoonswingTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// A glyph before the label.
  final MoonswingGlyph? icon;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).tab(context, this);
}

/// A text field over a [controller] the client owns.
class MoonswingTextField extends StatelessWidget {
  const MoonswingTextField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hint,
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.inputFormatters,
    this.obscureText = false,
    this.fontSize = MoonswingFontSizes.body,
    this.selectAllOnFocus = true,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  /// Whether what is typed is hidden — a token or a password. One line.
  final bool obscureText;
  final FocusNode? focusNode;
  final String? hint;
  final ValueChanged<String>? onSubmitted;

  /// One is a single line, where Enter is [onSubmitted]; more is a box that
  /// grows from [minLines] to this many before it scrolls.
  final int maxLines;
  final int? minLines;
  final List<TextInputFormatter>? inputFormatters;

  /// The size the text is set in; the field's padding grows with it. Past
  /// [MoonswingFontSizes.body] only where the field is what the page is for.
  final double fontSize;

  /// Whether taking the keyboard selects what a one-line field holds, as a
  /// form's fields do. False leaves the caret where it was — for a field that
  /// something beside it also types into.
  final bool selectAllOnFocus;

  /// The padding above and below the text, for a host whose body-sized field
  /// has [base].
  double verticalPadding(double base) =>
      base + (fontSize - MoonswingFontSizes.body) * 0.5;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).textField(context, this);
}

/// An on/off switch.
class MoonswingToggle extends StatelessWidget {
  const MoonswingToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).toggle(context, this);
}

/// How long the pointer rests on something before its tooltip shows, unless
/// a [MoonswingTooltip] says otherwise.
const Duration kMoonswingTooltipDelay = Duration(milliseconds: 500);

/// [message] over [child] once the pointer has rested on it for [delay]. A
/// null [message] is no tooltip.
class MoonswingTooltip extends StatelessWidget {
  const MoonswingTooltip({
    super.key,
    required this.message,
    required this.child,
    this.delay = kMoonswingTooltipDelay,
  });

  final String? message;
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).tooltip(context, this);
}

/// A calendar button beside a date field: it opens a month to pick a day
/// from, its weeks starting on the host's [MoonswingHost.weekStart].
class MoonswingDatePickerButton extends StatelessWidget {
  const MoonswingDatePickerButton({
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
      MoonswingHost.of(context).datePickerButton(context, this);
}

/// An edited list: one box of rows, each with its own remove icon, reordered
/// by drag, closed by its [adder] as the last row.
class MoonswingList extends StatelessWidget {
  const MoonswingList({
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
      MoonswingHost.of(context).list(context, this);
}

/// A copy of [list] with the element at [from] moved so that it ends up at
/// index [to] — the contract of [MoonswingList.onReorder].
List<T> reorderedList<T>(List<T> list, int from, int to) {
  final next = [...list];
  if (from < 0 || from >= next.length) return next;
  final item = next.removeAt(from);
  next.insert(to.clamp(0, next.length), item);
  return next;
}

/// A [MoonswingList]'s last row: a field whose Enter adds what it holds.
class MoonswingListAddField extends StatelessWidget {
  const MoonswingListAddField({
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
      MoonswingHost.of(context).listAddField(context, this);
}

/// One row of a [MoonswingMenuCard].
@immutable
class MoonswingMenuEntry {
  const MoonswingMenuEntry({
    required this.label,
    required this.onTap,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onTap;
  final MoonswingGlyph? icon;
  final bool enabled;
}

/// A right-click menu's card.
class MoonswingMenuCard extends StatelessWidget {
  const MoonswingMenuCard({super.key, required this.entries});

  final List<MoonswingMenuEntry> entries;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).menuCard(context, this);
}

/// The card a popup is drawn on: the host's popup surface, its rim and
/// shadow, with [child] clipped inside it.
class MoonswingPopupCard extends StatelessWidget {
  const MoonswingPopupCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).popupCard(context, this);
}

/// A search field: a magnifier, the text, and a clear button — with
/// [trailing], where there is one, inside the field's far end.
class MoonswingSearchField extends StatelessWidget {
  const MoonswingSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;

  /// What the search itself is switched by: a `MoonswingSearchScopes`.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).searchField(context, this);
}

/// The one way a client shows that something is in flight.
class MoonswingLoadingIndicator extends StatelessWidget {
  const MoonswingLoadingIndicator({super.key, this.size = 16, this.color});

  final double size;

  /// The arc's colour. Null is the host's muted foreground.
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      MoonswingHost.of(context).loadingIndicator(context, this);
}

/// Asks the user to confirm through the host, and answers whether they did.
Future<bool> showMoonswingConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? warning,
}) => MoonswingHost.of(context).confirm(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  warning: warning,
);
