// The card behind the notification list and the clipboard history: the
// launcher's shape — a search field over a list, centred on a scrim — for a
// list of things that have happened rather than things to start.
//
// What acts on the whole list sits between the field and the list, and what
// acts on one entry sits under it, applied to whichever is selected. A row
// carries no button of its own: it is one thing, and choosing it is the only
// thing a click on it can mean.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing/launcher/launcher_overlay.dart'
    show kLauncherCardWidth;
import 'package:moonswing/overlay_fade_scaffold.dart';
import 'package:moonswing/overlay_search_field.dart';
import 'package:moonswing_core/hover_region.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// One row, before the theme's text scale — see [_HistoryOverlayState._extent].
const double kHistoryRowHeight = 44;

/// The list. Fixed, not a maximum, for the launcher's reason: the card must
/// not resize as the user types.
const double kHistoryListHeight = 308;

/// The selected entry in full, under the list, over one line of buttons. Fixed
/// for the same reason; a longer entry scrolls in it.
const double kHistoryPreviewHeight = 104;

/// How long the pointer rests on a row before that row is the selected one.
///
/// Not at once, as in the launcher: the controls under the list act on the
/// selection, and a pointer on its way down to them crosses every row between.
/// Were each of those selected in passing, Delete would delete the last one
/// crossed.
const Duration kHistoryHoverRest = Duration(milliseconds: 90);

/// The most text of one entry the search reads. An entry can be megabytes, and
/// all of them are searched on every keystroke, on the isolate that draws the
/// bars.
const int kHistorySearchChars = 20000;

/// Whether every word of [query] is somewhere in [haystack], which is already
/// lower-cased. An empty query matches everything.
bool matchesHistoryQuery(String haystack, String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .every((word) => haystack.contains(word));

/// Runs an act that is the end of the overlay's business: once only, and the
/// window goes with it.
typedef HistoryFinish = void Function(VoidCallback act);

class HistoryOverlay<T extends Object> extends StatefulWidget {
  const HistoryOverlay({
    super.key,
    required this.closingNotifier,
    required this.onClosed,
    required this.hint,
    required this.items,
    required this.idOf,
    required this.searchText,
    required this.summary,
    this.viewControls = const [],
    this.notice,
    required this.rowBuilder,
    required this.previewBuilder,
    required this.itemControls,
    required this.onSelect,
    required this.onDelete,
    this.shortcuts = const {},
    required this.empty,
    this.loading = false,
  });

  /// Flipped to ask for the exit; [onClosed] tears the window down after it.
  final ValueNotifier<bool> closingNotifier;
  final VoidCallback onClosed;

  final String hint;

  /// Everything there is, in the order it is listed.
  final List<T> items;

  /// What stays the same about an item while it is on the list, which is what
  /// the selection follows: the list moves under it as things arrive.
  final Object Function(T item) idOf;

  /// What the search looks in. Asked once for each item *object*, and only
  /// once something has been typed.
  final String Function(T item) searchText;

  /// How much is on the list; while filtering, how much of it matches is said
  /// instead.
  final String? summary;

  /// What acts on the whole list, beside [summary].
  final List<Widget> viewControls;

  /// Between those and the list: what is wrong, or a view's settings.
  final Widget? notice;

  final Widget Function(BuildContext context, T item) rowBuilder;
  final Widget Function(BuildContext context, T item) previewBuilder;

  /// What acts on the selected entry, under the list.
  final List<Widget> Function(T item, HistoryFinish finish) itemControls;

  /// Enter, or a click on a row. The overlay closes with it.
  final void Function(T item) onSelect;

  /// The Delete key. The overlay stays, on the next entry.
  final void Function(T item) onDelete;

  /// What Ctrl and a key do to the selected entry.
  final Map<LogicalKeyboardKey, void Function(T item)> shortcuts;

  /// Shown when [items] is empty.
  final Widget empty;

  /// Whether [items] is still being read.
  final bool loading;

  @override
  State<HistoryOverlay<T>> createState() => _HistoryOverlayState<T>();
}

class _HistoryOverlayState<T extends Object> extends State<HistoryOverlay<T>> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'history-search');
  final _scrollController = ScrollController();

  String _query = '';
  List<T> _results = const [];

  /// Which row the controls act on. A notifier so moving it rebuilds the rows'
  /// decorations and the preview, never the field.
  final _selected = ValueNotifier<int>(0);

  /// [HistoryOverlay.idOf] of that row, so it stays the selected one when the
  /// list changes around it.
  Object? _selectedId;

  /// The lower-cased search text of each item. Keyed on the object, and gone
  /// with it.
  final _haystacks = Expando<String>();

  Timer? _rest;

  /// Set by the act that ends the overlay, so a second Enter before the window
  /// is gone cannot act on whatever moved up into the first one's place.
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _results = widget.items;
    _selectedId = _results.isEmpty ? null : widget.idOf(_results.first);
  }

  @override
  void didUpdateWidget(HistoryOverlay<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _results = _matching();
    final kept = _results.indexWhere((i) => widget.idOf(i) == _selectedId);
    // Gone: whatever took its place, so Delete can be pressed again.
    _setSelected(kept >= 0 ? kept : _selected.value);
  }

  @override
  void dispose() {
    _rest?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    _selected.dispose();
    super.dispose();
  }

  List<T> _matching() {
    final query = _query.trim();
    if (query.isEmpty) return widget.items;
    return [
      for (final item in widget.items)
        if (matchesHistoryQuery(_haystackOf(item), query)) item,
    ];
  }

  String _haystackOf(T item) => _haystacks[item] ??= () {
    final text = widget.searchText(item);
    return text
        .substring(0, math.min(text.length, kHistorySearchChars))
        .toLowerCase();
  }();

  void _setSelected(int index) {
    if (_results.isEmpty) {
      _selectedId = null;
      _selected.value = 0;
      return;
    }
    final next = index.clamp(0, _results.length - 1);
    _selectedId = widget.idOf(_results[next]);
    _selected.value = next;
  }

  T? get _selectedItem =>
      _selected.value < _results.length ? _results[_selected.value] : null;

  void _onQueryChanged(String value) {
    _rest?.cancel();
    setState(() {
      _query = value;
      _results = _matching();
      _setSelected(0);
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _requestClose() => widget.closingNotifier.value = true;

  void _finish(VoidCallback act) {
    if (_finished || widget.closingNotifier.value) return;
    _finished = true;
    act();
    // No exit animation, as for a launch: the window holds the keyboard, and
    // the user is on their way to the one behind it.
    widget.onClosed();
  }

  /// The pointer moved over [item]'s row. Restarted by every move, so only a
  /// pointer that stops there selects it — see [kHistoryHoverRest]. Moves
  /// rather than entries, because rows scrolling under a still pointer enter
  /// it too and must not take the selection from the arrow keys.
  void _onRowHover(T item) {
    _rest?.cancel();
    final id = widget.idOf(item);
    if (id == _selectedId) return;
    _rest = Timer(kHistoryHoverRest, () {
      final index = _results.indexWhere((i) => widget.idOf(i) == id);
      if (index >= 0) _setSelected(index);
    });
  }

  /// A row's height: [kHistoryRowHeight], grown with the theme's type, since a
  /// fixed extent would cut a large one off.
  double get _extent =>
      kHistoryRowHeight *
      math.max(1.0, MediaQuery.textScalerOf(context).scale(1));

  void _move(int delta) {
    if (_results.isEmpty) return;
    _rest?.cancel();
    _setSelected(_selected.value + delta);
    if (!_scrollController.hasClients) return;
    final top = _selected.value * _extent;
    final position = _scrollController.position;
    if (top < position.pixels) {
      _scrollController.jumpTo(top);
    } else if (top + _extent > position.pixels + position.viewportDimension) {
      _scrollController.jumpTo(top + _extent - position.viewportDimension);
    }
  }

  /// True when Delete has no character after the caret to take.
  bool get _caretAtEnd {
    final selection = _searchController.selection;
    final end = _searchController.text.length;
    return end == 0 || (selection.isCollapsed && selection.baseOffset == end);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final page = math.max(1, kHistoryListHeight ~/ _extent);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        _requestClose();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _move(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageDown:
        _move(page);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageUp:
        _move(-page);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        final item = _selectedItem;
        if (item != null && event is KeyDownEvent) {
          _finish(() => widget.onSelect(item));
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.delete:
        if (!_caretAtEnd) return KeyEventResult.ignored;
        // Not on a repeat: a key held a moment too long would empty the list.
        final item = _selectedItem;
        if (item != null && event is KeyDownEvent && !_finished) {
          widget.onDelete(item);
        }
        return KeyEventResult.handled;
    }
    if (!HardwareKeyboard.instance.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final act = widget.shortcuts[event.logicalKey];
    if (act == null) return KeyEventResult.ignored;
    final item = _selectedItem;
    if (item != null && event is KeyDownEvent && !_finished) act(item);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    // No WidgetsApp is mounted, so the text-editing keys are supplied by hand,
    // with the Focus nested inside them so this handler has first refusal.
    return DefaultTextEditingShortcuts(
      child: Focus(
        onKeyEvent: _onKey,
        child: FadeOverlayScaffold(
          closing: widget.closingNotifier,
          onClosed: widget.onClosed,
          // The window covers the output, bars included, so without this there
          // is no way out by mouse.
          onBackdropTap: _requestClose,
          child: _buildCard(theme),
        ),
      ),
    );
  }

  Widget _buildCard(ThemeConfig theme) {
    final filtering = _query.trim().isNotEmpty;
    final summary = filtering
        ? '${_results.length} of ${widget.items.length}'
        : widget.summary;
    return GestureDetector(
      // Absorbs taps, so a click inside the card does not dismiss it.
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: SizedBox(
        width: kLauncherCardWidth,
        child: OverlayCard(
          color: theme.popupBackground,
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OverlaySearchField(
                controller: _searchController,
                focusNode: _searchFocus,
                theme: theme,
                hint: widget.hint,
                onChanged: _onQueryChanged,
              ),
              const SizedBox(height: 8),
              // At least one button tall whether or not there is one, so the
              // list stays put when the last of them goes.
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: _controlHeight,
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        summary ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: ShellFontSizes.secondary,
                          color: theme.muted,
                        ),
                      ),
                    ),
                    for (final control in widget.viewControls) ...[
                      const SizedBox(width: 6),
                      control,
                    ],
                  ],
                ),
              ),
              if (widget.notice case final notice?) ...[
                const SizedBox(height: 8),
                notice,
              ],
              const SizedBox(height: 8),
              // Flexible, then a fixed height: one size however many rows, and
              // less only where the output is too short for it.
              Flexible(
                child: SizedBox(
                  height: kHistoryListHeight,
                  child: _buildList(theme),
                ),
              ),
              const SizedBox(height: 8),
              Container(height: 1, color: theme.divider),
              const SizedBox(height: 8),
              ValueListenableBuilder<int>(
                valueListenable: _selected,
                builder: (context, _, _) => _buildSelected(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(ThemeConfig theme) {
    if (widget.loading) {
      return Center(child: LoadingIndicator(color: theme.muted, size: 18));
    }
    if (widget.items.isEmpty) return widget.empty;
    if (_results.isEmpty) {
      return Center(
        child: Text(
          'Nothing matches',
          style: TextStyle(color: theme.muted, fontSize: ShellFontSizes.body),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      padding: EdgeInsets.zero,
      itemExtent: _extent,
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final item = _results[index];
        return MouseRegion(
          key: ValueKey(widget.idOf(item)),
          onHover: (_) => _onRowHover(item),
          onExit: (_) => _rest?.cancel(),
          child: ValueListenableBuilder<int>(
            valueListenable: _selected,
            child: widget.rowBuilder(context, item),
            builder: (context, selected, child) => HoverRegion(
              onTap: () => _finish(() => widget.onSelect(item)),
              builder: (context, hovered) => Container(
                margin: const EdgeInsets.symmetric(vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: index == selected
                      ? theme.surfaceHover
                      : hovered
                      ? theme.surfaceHover.atMostAlpha(0.14)
                      : null,
                  borderRadius: BorderRadius.circular(ShellRadii.card),
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  /// The selected entry in full, over what can be done to it. One height
  /// whatever is selected, and with nothing selected, or the card would move
  /// under the pointer: a second line of buttons takes its room from the
  /// preview, and any more scroll.
  Widget _buildSelected() {
    final item = _selectedItem;
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    return SizedBox(
      height: kHistoryPreviewHeight + 8 + _controlHeight * scale,
      child: item == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    // Keyed, so one entry's scroll is not the next one's.
                    key: ValueKey(widget.idOf(item)),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: widget.previewBuilder(context, item),
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: _controlHeight * scale * 2 + 6,
                  ),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.itemControls(item, _finish),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

const double _controlHeight = ShellSizes.iconButton + 6;

/// One of the overlay's buttons: an icon, a word, and the key that does the
/// same.
///
/// A tint of the accent it is lettered in, never `surface_hover` at full
/// strength: that key is the accent itself in the shipped palette, and the
/// word would disappear into its own button under the pointer.
class HistoryControl extends StatelessWidget {
  const HistoryControl({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.shortcut,
  });

  final String label;
  final VoidCallback onTap;
  final ShellGlyph? icon;

  /// As written on the keys: `Enter`, `Ctrl+P`.
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return HoverRegion(
      onTap: onTap,
      builder: (context, hovered) => Container(
        constraints: const BoxConstraints(minHeight: _controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: theme.accent.withValues(alpha: hovered ? 0.22 : 0.1),
          border: Border.all(
            color: theme.accent.withValues(alpha: hovered ? 0.9 : 0.4),
          ),
          borderRadius: BorderRadius.circular(ShellRadii.control),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?) ...[
              ShellIcon(
                icon,
                size: ShellFontSizes.secondary,
                color: theme.accentText,
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ShellFontSizes.body,
                  color: theme.accentText,
                ),
              ),
            ),
            if (shortcut case final shortcut?) ...[
              const SizedBox(width: 8),
              Text(
                shortcut,
                style: TextStyle(
                  fontSize: ShellFontSizes.caption,
                  color: theme.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A row's words: what it is, then — quieter, and first to be cut short — more
/// of it, and at the far end where and when it came from.
class HistoryRowText extends StatelessWidget {
  const HistoryRowText({
    super.key,
    required this.title,
    this.detail = '',
    required this.trailing,
    this.emphasised = false,
  });

  final String title;
  final String detail;
  final String trailing;

  /// Draws [title] in semibold: something not dealt with yet.
  final bool emphasised;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: TextStyle(
                    fontSize: ShellFontSizes.label,
                    fontWeight: emphasised ? FontWeight.w600 : null,
                    color: theme.popupForeground,
                  ),
                ),
                if (detail.isNotEmpty)
                  TextSpan(
                    text: '   $detail',
                    style: TextStyle(
                      fontSize: ShellFontSizes.body,
                      color: theme.muted,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 200),
          child: Text(
            trailing,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: ShellFontSizes.secondary,
              color: theme.muted,
            ),
          ),
        ),
      ],
    );
  }
}

/// The start of [text] on one line, for a row that has room for no more.
String historyOneLine(String text, {int maxChars = 200}) {
  final start = text.trimLeft();
  return start
      .substring(0, math.min(start.length, maxChars))
      .replaceAll(RegExp(r'\s+'), ' ');
}

/// The empty state, which is also the overlay's instructions.
class HistoryEmpty extends StatelessWidget {
  const HistoryEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final ShellGlyph icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ShellIcon(
              icon,
              size: 40,
              color: theme.popupForeground.withValues(alpha: 0.28),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: ShellFontSizes.label,
                fontWeight: FontWeight.w600,
                color: theme.popupForeground.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: ShellFontSizes.secondary,
                height: 1.4,
                color: theme.popupForeground.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
