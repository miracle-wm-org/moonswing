// The card behind the notification list and the clipboard history: the
// launcher's shape — a search field over a list, centred on a scrim — for a
// list of things that have happened rather than things to start.
//
// What acts on the whole list sits between the field and the list. There are
// two ways to what acts on one entry and to the entry in full. On its own, the
// list's rows carry their buttons, and resting on a row floats the entry beside
// the card. Side by side, the selected entry is a pane to the right of the list
// with the buttons under it, and its row is the tab that pane opens from.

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
const double kHistoryListHeight = 396;

/// The card, and the search, list and entry in it, side by side.
const double kHistorySplitCardWidth = 880;
const double kHistorySplitHeight = 460;

/// A row of two lines, for the narrower list beside a pane.
const double kHistoryTallRowHeight = 54;

/// How long the pointer rests on a row before that row is the selected one.
///
/// Not at once, as in the launcher: a pointer on its way to what is shown of
/// the selected entry, or to its buttons, crosses other rows, and were each of
/// those selected in passing it would arrive at another entry's.
const Duration kHistoryHoverRest = Duration(milliseconds: 90);

/// How long a floated entry outlives the pointer leaving its row: long enough
/// to cross the gap and scroll it.
const Duration kHistoryHoverLeave = Duration(milliseconds: 250);

/// The floated entry's width where there is room for it beside the card, and
/// the least room that counts.
const double kHistoryFloatWidth = 480;
const double _floatMinWidth = 260;

/// Between the card and the floated entry, and that and the screen's edge.
const double _floatGap = 8;
const double _floatMargin = 16;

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
    this.sideBySide = false,
    this.footer,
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

  /// What is wrong: between those and the list or, [sideBySide], above both
  /// columns.
  final Widget? notice;

  final Widget Function(BuildContext context, T item) rowBuilder;

  /// An entry in full: in the pane, or floated, where it is given a most
  /// height and is to be as short as its contents.
  final Widget Function(BuildContext context, T item) previewBuilder;

  /// What acts on one entry: under it in the pane, or else on its row.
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

  /// Puts the selected entry in a pane beside the list rather than floating it
  /// on hover, with rows [kHistoryTallRowHeight] tall.
  final bool sideBySide;

  /// Across the bottom of the card: settings of the whole thing.
  final Widget? footer;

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

  /// [HistoryOverlay.idOf] of the entry floated beside the card, if any. Never
  /// [HistoryOverlay.sideBySide], whose pane is always there.
  final _floated = ValueNotifier<Object?>(null);
  Timer? _leave;

  /// What the floated entry is placed against.
  final _cardKey = GlobalKey();
  final _listKey = GlobalKey();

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
    _leave?.cancel();
    _floated.dispose();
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
    _float(null);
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
    if (id == _floated.value) _leave?.cancel();
    if (id == _selectedId && (widget.sideBySide || id == _floated.value)) {
      return;
    }
    _rest = Timer(kHistoryHoverRest, () {
      final index = _results.indexWhere((i) => widget.idOf(i) == id);
      if (index < 0) return;
      _setSelected(index);
      _float(id);
    });
  }

  void _onRowExit(T item) {
    _rest?.cancel();
    // Only its own: a row the arrow keys scrolled out from under a still
    // pointer does not take away the one they moved to.
    if (widget.idOf(item) == _floated.value) _floatLeft();
  }

  void _float(Object? id) {
    _leave?.cancel();
    if (!widget.sideBySide) _floated.value = id;
  }

  void _floatLeft() {
    _leave?.cancel();
    _leave = Timer(kHistoryHoverLeave, () => _float(null));
  }

  /// A row's height: [HistoryOverlay.sideBySide]'s or the other, grown with the theme's type, since a
  /// fixed extent would cut a large one off.
  double get _extent =>
      (widget.sideBySide ? kHistoryTallRowHeight : kHistoryRowHeight) *
      math.max(1.0, MediaQuery.textScalerOf(context).scale(1));

  void _move(int delta) {
    if (_results.isEmpty) return;
    _rest?.cancel();
    _setSelected(_selected.value + delta);
    _float(_selectedId);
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
    final listHeight = _scrollController.hasClients
        ? _scrollController.position.viewportDimension
        : kHistoryListHeight;
    final page = math.max(1, listHeight ~/ _extent);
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            FadeOverlayScaffold(
              closing: widget.closingNotifier,
              onClosed: widget.onClosed,
              // The window covers the output, bars included, so without this
              // there is no way out by mouse.
              onBackdropTap: _requestClose,
              child: _buildCard(theme),
            ),
            // In this window, never a popup of its own: an overlay covers the
            // output, and one parented to it is not reliably above it. After
            // the card, whose layout it reads.
            if (!widget.sideBySide)
              ListenableBuilder(
                listenable: Listenable.merge([
                  _floated,
                  _scrollController,
                  widget.closingNotifier,
                ]),
                builder: (context, _) => LayoutBuilder(
                  builder: (context, constraints) =>
                      _buildFloated(theme, constraints.biggest),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The entry under the pointer in full, level with its row.
  Widget _buildFloated(ThemeConfig theme, Size size) {
    final id = _floated.value;
    final index = id == null
        ? -1
        : _results.indexWhere((i) => widget.idOf(i) == id);
    final cardBox = _cardKey.currentContext?.findRenderObject();
    final listBox = _listKey.currentContext?.findRenderObject();
    if (index < 0 ||
        widget.closingNotifier.value ||
        !_scrollController.hasClients ||
        cardBox is! RenderBox ||
        listBox is! RenderBox) {
      return const SizedBox.shrink();
    }
    // The card is centred, so its place is worked out rather than asked for:
    // the entrance may still be moving it.
    final card = Alignment.center.inscribe(cardBox.size, Offset.zero & size);
    final list =
        listBox.localToGlobal(card.topLeft, ancestor: cardBox) & listBox.size;
    final rowTop = list.top + index * _extent - _scrollController.offset;
    final top = rowTop.clamp(list.top, list.bottom);
    final bottom = (rowTop + _extent).clamp(list.top, list.bottom);

    final room = size.width - card.right - _floatGap - _floatMargin;
    final beside = room >= _floatMinWidth;
    final above = top - _floatMargin;
    final below = size.height - bottom - _floatMargin;
    final floated = KeyedSubtree(
      // Keyed, so one entry's scroll is not the next one's.
      key: ValueKey(id),
      child: RepaintBoundary(
        child: OverlayCard(
          // Opaque: with no room beside the card, it lies over the list.
          color: theme.popupBackground.withValues(alpha: 1),
          padding: const EdgeInsets.all(14),
          child: widget.previewBuilder(context, _results[index]),
        ),
      ),
    );
    return CustomSingleChildLayout(
      delegate: beside
          ? _FloatLayout(
              left: card.right + _floatGap,
              width: math.min(room, kHistoryFloatWidth),
              maxHeight: size.height - 2 * _floatMargin,
              top: top,
            )
          : _FloatLayout(
              left: list.left,
              width: list.width,
              maxHeight: math.max(0, math.max(above, below)),
              top: below >= above ? bottom : null,
              bottom: below >= above ? null : top,
            ),
      // Over the list it takes no pointer, or it would be in the way of the
      // rows under it.
      child: IgnorePointer(
        ignoring: !beside,
        child: MouseRegion(
          onEnter: (_) => _leave?.cancel(),
          onExit: (_) => _floatLeft(),
          child: GestureDetector(
            // Absorbs taps, as the card does.
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: floated,
          ),
        ),
      ),
    );
  }

  Widget _buildCard(ThemeConfig theme) {
    return GestureDetector(
      // Absorbs taps, so a click inside the card does not dismiss it.
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: SizedBox(
        key: _cardKey,
        width: widget.sideBySide ? kHistorySplitCardWidth : kLauncherCardWidth,
        child: OverlayCard(
          color: theme.popupBackground,
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.sideBySide) ..._sideBySide(theme) else ..._stacked(theme),
              if (widget.footer case final footer?) ...[
                const SizedBox(height: 8),
                Container(height: 1, color: theme.divider),
                const SizedBox(height: 4),
                footer,
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _stacked(ThemeConfig theme) => [
    _buildSearch(theme),
    const SizedBox(height: 8),
    _buildSummary(theme),
    if (widget.notice case final notice?) ...[
      const SizedBox(height: 8),
      notice,
    ],
    const SizedBox(height: 8),
    // Flexible, then a fixed height: one size however many rows, and
    // less only where the output is too short for it.
    Flexible(
      child: SizedBox(
        key: _listKey,
        height: kHistoryListHeight,
        child: _buildList(theme),
      ),
    ),
  ];

  List<Widget> _sideBySide(ThemeConfig theme) => [
    if (widget.notice case final notice?) ...[
      notice,
      const SizedBox(height: 8),
    ],
    Flexible(
      // Keyed, so a notice coming or going above it does not cost the field
      // what was typed into it.
      key: const ValueKey('history-columns'),
      child: SizedBox(
        height: kHistorySplitHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: HistoryTabPainter(
                    scroll: _scrollController,
                    selected: _selected,
                    count: widget.loading ? 0 : _results.length,
                    extent: _extent,
                    fill: theme.accent.withValues(alpha: 0.12),
                    line: theme.accentText.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: _listFlex,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: _tabGap),
                        child: _buildSearch(theme),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.only(right: _tabGap),
                        child: _buildSummary(theme),
                      ),
                      const SizedBox(height: 8),
                      // Last, and to the column's foot: the painter measures
                      // the list up from there.
                      Expanded(child: _buildList(theme)),
                    ],
                  ),
                ),
                Expanded(
                  flex: _paneFlex,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: widget.items.isEmpty && !widget.loading
                        ? widget.empty
                        : _buildSelected(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  ];

  Widget _buildSearch(ThemeConfig theme) => OverlaySearchField(
    controller: _searchController,
    focusNode: _searchFocus,
    theme: theme,
    hint: widget.hint,
    onChanged: _onQueryChanged,
  );

  Widget _buildSummary(ThemeConfig theme) {
    final summary = _query.trim().isNotEmpty
        ? '${_results.length} of ${widget.items.length}'
        : widget.summary;
    // At least one button tall whether or not there is one, so the list stays
    // put when the last of them goes.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _controlHeight),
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
    );
  }

  Widget _buildList(ThemeConfig theme) {
    if (widget.loading) {
      return Center(child: LoadingIndicator(color: theme.muted, size: 18));
    }
    if (widget.items.isEmpty) {
      // Side by side, the pane says it.
      return widget.sideBySide ? const SizedBox.shrink() : widget.empty;
    }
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
          onExit: (_) => _onRowExit(item),
          child: ValueListenableBuilder<int>(
            valueListenable: _selected,
            child: widget.sideBySide
                ? widget.rowBuilder(context, item)
                : Row(
                    children: [
                      Expanded(child: widget.rowBuilder(context, item)),
                      const SizedBox(width: 8),
                      ...widget.itemControls(item, _finish),
                    ],
                  ),
            builder: (context, selected, child) => HoverRegion(
              onTap: () => _finish(() => widget.onSelect(item)),
              builder: (context, hovered) => Container(
                margin: EdgeInsets.fromLTRB(
                  0,
                  1,
                  widget.sideBySide ? _tabGap : 0,
                  1,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  // Side by side, the tab painted behind it is its highlight.
                  color: index == selected
                      ? (widget.sideBySide ? null : theme.surfaceHover)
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

  double get _scale =>
      math.max(1.0, MediaQuery.textScalerOf(context).scale(1));

  /// The selected entry in full, over what can be done to it, filling a box
  /// whose size does not follow the selection: a second line of buttons takes
  /// its room from the preview, and any more scroll.
  Widget _buildSelected() {
    const padding = EdgeInsets.symmetric(horizontal: 16);
    return ValueListenableBuilder<int>(
      valueListenable: _selected,
      builder: (context, _, _) {
        final item = widget.loading ? null : _selectedItem;
        if (item == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                // Keyed, so one entry's scroll is not the next one's.
                key: ValueKey(widget.idOf(item)),
                padding: padding,
                child: widget.previewBuilder(context, item),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: padding,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: _controlHeight * _scale * 2 + 6,
                ),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: widget.itemControls(item, _finish),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Places the floated entry: [width] wide, as tall as it is up to [maxHeight],
/// hung from [top] or stood on [bottom], and moved up where it would run off
/// the screen.
class _FloatLayout extends SingleChildLayoutDelegate {
  const _FloatLayout({
    required this.left,
    required this.width,
    required this.maxHeight,
    this.top,
    this.bottom,
  });

  final double left;
  final double width;
  final double maxHeight;
  final double? top;
  final double? bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth: width, maxWidth: width, maxHeight: maxHeight);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final y = top ?? bottom! - childSize.height;
    final lowest = size.height - _floatMargin - childSize.height;
    return Offset(left, math.max(0, math.min(y, lowest)));
  }

  @override
  bool shouldRelayout(_FloatLayout old) =>
      old.left != left ||
      old.width != width ||
      old.maxHeight != maxHeight ||
      old.top != top ||
      old.bottom != bottom;
}

/// How the two columns share the card, side by side.
const int _listFlex = 2;
const int _paneFlex = 3;

/// Between the list and the pane, which only the selected row's tab crosses.
const double _tabGap = 10;

/// The pane beside the list and the selected row, as one shape: a tab and the
/// page it opens, filled together and outlined together, with no line between
/// them. That outline is what says which row the pane is showing.
///
/// Painted behind both columns rather than as either's decoration, since the
/// shape is neither's, and repainted from the scroll position and the
/// selection with no rebuild.
@visibleForTesting
class HistoryTabPainter extends CustomPainter {
  HistoryTabPainter({
    required this.scroll,
    required this.selected,
    required this.count,
    required this.extent,
    required this.fill,
    required this.line,
  }) : super(repaint: Listenable.merge([scroll, selected]));

  final ScrollController scroll;
  final ValueNotifier<int> selected;
  final int count;
  final double extent;
  final Color fill;
  final Color line;

  static const Radius _radius = Radius.circular(ShellRadii.card);

  /// Where the pane is, in a box of [size].
  Rect paneRect(Size size) => Rect.fromLTRB(
    size.width * _listFlex / (_listFlex + _paneFlex),
    0,
    size.width,
    size.height,
  ).deflate(0.5);

  /// The selected row as far as it is scrolled into view, reaching the pane;
  /// null when none of it is.
  Rect? tabRect(Size size) {
    if (selected.value >= count || !scroll.hasClients) return null;
    final position = scroll.position;
    if (!position.hasPixels || !position.hasViewportDimension) return null;
    final listTop = size.height - position.viewportDimension;
    final rowTop = listTop + selected.value * extent - position.pixels;
    final top = math.max(rowTop + 1, listTop) + 0.5;
    final bottom = math.min(rowTop + extent - 1, size.height) - 0.5;
    // Shorter than its corners, a sliver would be drawn as a spike.
    if (bottom - top < _radius.y * 2) return null;
    return Rect.fromLTRB(0.5, top, paneRect(size).left, bottom);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pane = paneRect(size);
    var shape = Path()..addRRect(RRect.fromRectAndRadius(pane, _radius));
    if (tabRect(size) case final tab?) {
      shape = Path.combine(
        PathOperation.union,
        shape,
        Path()
          ..addRRect(
            RRect.fromRectAndCorners(
              // Past the pane's own corner, or a row level with it would leave
              // a notch there.
              Rect.fromLTRB(tab.left, tab.top, tab.right + _radius.x, tab.bottom),
              topLeft: _radius,
              bottomLeft: _radius,
            ),
          ),
      );
    }
    canvas
      ..drawPath(shape, Paint()..color = fill)
      ..drawPath(
        shape,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(HistoryTabPainter old) =>
      old.scroll != scroll ||
      old.selected != selected ||
      old.count != count ||
      old.extent != extent ||
      old.fill != fill ||
      old.line != line;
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
