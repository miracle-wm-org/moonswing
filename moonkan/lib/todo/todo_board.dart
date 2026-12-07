// The todo board: five columns of cards, the overview's Todo tab. The bar's
// checklist button opens the overview on that tab, on the output whose bar was
// clicked; the board has no window of its own.
//
// It reads nothing itself. [TodoStore] owns the database, the history of moves
// and the day turning over; `todo_model.dart` owns every date rule, and
// [TodoBoardSearch] what the search field leaves showing. This file is the
// panel, the search field, the columns, the cards, drag and drop between them,
// a card's right-click menu, a card opened in place by a click (where a
// checklist is ticked off and the text can be selected), and the editor that
// creates and changes one — and the sidebar beside them that switches the
// area to the announcements (`todo_announcements_view.dart`) or the backups
// (`todo_backup_panel.dart`) and back (`todo_sidebar.dart`).

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonkan/todo/todo_announcements_view.dart';
import 'package:moonkan/todo/todo_backup_panel.dart';
import 'package:moonkan/todo/todo_caldav_sync.dart';
import 'package:moonkan/todo/todo_checklist.dart';
import 'package:moonkan/todo/todo_layout.dart';
import 'package:moonkan/todo/todo_link_menu.dart';
import 'package:moonkan/todo/todo_links.dart';
import 'package:moonkan/todo/todo_model.dart';
import 'package:moonkan/todo/todo_search.dart';
import 'package:moonkan/todo/todo_selectable.dart';
import 'package:moonkan/todo/todo_sidebar.dart';
import 'package:moonkan/todo/todo_store.dart';

/// The gap between two cards, which is also where a drop indicator is drawn.
const double kTodoCardGap = 8;

/// The editor card's width.
const double kTodoEditorWidth = 540;

/// How long a card takes to open downwards, or to close again.
const Duration kTodoCardOpenDuration = Duration(milliseconds: 220);

/// How long a card that has just arrived in a column takes to unfold into it.
const Duration kTodoCardArrivalDuration = Duration(milliseconds: 260);

/// How long after a card lands in a column its arrival is still played, should
/// it be built that late: long enough for the frame that builds it, short
/// enough that scrolling to it later finds it already there.
const Duration _kArrivalWindow = Duration(milliseconds: 600);

/// The search field's width in the header.
const double kTodoSearchWidth = 320;

/// How long the pointer rests on a card before its whole title is shown.
///
/// Longer than an icon button's tip: the card is what is being read, and a
/// label over every card the pointer crosses on its way across the board is in
/// the way of reading them.
const Duration kTodoCardTooltipDelay = Duration(milliseconds: 1000);

/// The board's search, for an embedding that draws the field in a header of
/// its own — the overview, whose header holds it where the Settings tab has
/// the settings search — rather than heading the board with it.
///
/// The embedder owns it and disposes it, and draws a field over [text] and
/// [focusNode] that reports each edit to [changed] and passes the keys it
/// declines through [handleKey], so Escape backs out of the board one layer at
/// a time from the field as it does from anywhere on the board. Until a
/// [TodoBoard] is given it, every call is a no-op.
class TodoSearchController {
  final TextEditingController text = TextEditingController();
  final FocusNode focusNode = FocusNode(debugLabel: 'todo search');

  /// How many cards the search leaves showing; null while nothing is searched.
  ValueListenable<int?> get matches => _matches;
  final ValueNotifier<int?> _matches = ValueNotifier(null);

  _TodoBoardState? _board;

  /// The field's text changed to [value].
  void changed(String value) => _board?._onSearchChanged(value);

  /// Empties the field and shows every card again.
  void clear() => _board?._clearSearch();

  /// Gives the field the keyboard with its text selected — Ctrl+F.
  void focus() => _board?._focusSearch();

  /// The board's own key handling, for the keys the field lets through.
  KeyEventResult handleKey(FocusNode node, KeyEvent event) =>
      _board?._onKey(node, event) ?? KeyEventResult.ignored;

  void dispose() {
    text.dispose();
    focusNode.dispose();
    _matches.dispose();
  }
}

/// How the board says how many cards a search left showing.
String describeTodoMatches(int count) => switch (count) {
  0 => 'No matches',
  1 => '1 match',
  _ => '$count matches',
};

/// What the editor was opened for: an existing item, or a new one in a column.
@immutable
class _EditRequest {
  const _EditRequest.edit(String this.id) : column = null;
  const _EditRequest.create(TodoColumn this.column) : id = null;

  final String? id;
  final TodoColumn? column;
}

/// Which cards have just landed in a column — made, moved there, or brought
/// by a sync — so the card built for one unfolds into its place rather than
/// appearing.
///
/// Read from the store's own notifications, before the frame that builds the
/// cards. The board as first read arrives all at once and plays nothing, and
/// so does a search: a card it brings back was in its column all along.
class _Arrivals {
  _Arrivals(this._store) {
    _store.addListener(_onStore);
    _onStore();
  }

  final TodoStore _store;

  /// Where each card was at the last notification; null until the board has
  /// read, so its first read is not one arrival per card.
  Map<String, TodoColumn>? _columns;

  /// Cards that arrived, and when, until a card claims its arrival or it is
  /// too old to play.
  final Map<String, DateTime> _pending = {};

  void _onStore() {
    if (!_store.loaded) return;
    final now = DateTime.now();
    final previous = _columns;
    final next = {for (final item in _store.items) item.id: item.column};
    if (previous != null) {
      for (final MapEntry(key: id, value: column) in next.entries) {
        if (previous[id] != column) _pending[id] = now;
      }
    }
    _pending.removeWhere(
      (id, at) => !next.containsKey(id) || now.difference(at) > _kArrivalWindow,
    );
    _columns = next;
  }

  /// Whether the card [id] has just arrived and has not played it yet. True
  /// once per arrival.
  bool take(String id) {
    final at = _pending.remove(id);
    return at != null && DateTime.now().difference(at) <= _kArrivalWindow;
  }

  void dispose() => _store.removeListener(_onStore);
}

/// The todo board and its backdrop.
///
/// The board, as the overview's Todo tab lays it out: the header, the columns,
/// and the layers over them.
///
/// It draws no card, scrim or close button of its own — the overview it sits
/// in has all three. [closingNotifier] is the overview's: the board flips it
/// when Escape has nothing left on the board to back out of, and listens to it
/// so a date picker goes as the overview starts its exit.
class TodoBoard extends StatefulWidget {
  const TodoBoard({
    super.key,
    required this.closingNotifier,
    this.active = true,
    this.store,
    this.sync,
    this.onOpenAccounts,
    this.onOpenLink,
    this.copy,
    this.title,
    this.searchController,
  });

  final ValueNotifier<bool> closingNotifier;

  /// The search, where the embedding draws its field (see
  /// [TodoSearchController]); the board then has no search row of its own.
  /// Null draws the field on the board, or in the header [title] names.
  final TodoSearchController? searchController;

  /// The window's title, where the board is a window of its own (Moonkan):
  /// drawn in the header every Moonswing app has, with the board's search at
  /// its far end. Null in the overview, whose header is its own; the search
  /// then heads the board.
  final String? title;

  /// Whether this is the overview's visible tab. Becoming it hands the board's
  /// search field the keyboard, so the tab opens ready to be searched as the
  /// board's own window used to.
  final bool active;

  /// Defaults to the singleton; a widget test passes one over a temporary
  /// directory.
  final TodoStore? store;

  /// The task-list sync, or null where nothing syncs — the standalone app,
  /// which leaves the task list to the shell (see `todo_caldav_sync.dart`).
  final TodoCalDavSync? sync;

  /// Opens wherever CalDAV accounts are signed in to. The overview passes its
  /// own tab switch; the default is the host's [MoonswingHost.openAccountSettings].
  final VoidCallback? onOpenAccounts;

  /// What a click on a link in a card's title or body does with its address.
  /// The host's [MoonswingHost.openUri] by default; a widget test records it
  /// instead.
  final ValueChanged<String>? onOpenLink;

  /// How a card menu's copy copies: the host's [MoonswingHost.copyText] by
  /// default; a widget test records instead of forking `wl-copy`.
  final Future<MoonswingCopyResult> Function(String text)? copy;

  @override
  State<TodoBoard> createState() => _TodoBoardState();
}

class _TodoBoardState extends State<TodoBoard> {
  late final TodoStore _store = widget.store ?? TodoStore.instance;
  late final TodoCalDavSync? _sync = widget.sync;

  /// The embedding, read once: a host is fixed for the life of a window.
  late final MoonswingHost _host = MoonswingHost.of(context);

  void _openLink(String url) {
    final open = widget.onOpenLink;
    if (open != null) {
      open(url);
    } else {
      _host.openUri(url);
    }
  }

  @override
  void initState() {
    super.initState();
    // Opening the board is when somebody is about to read it: whatever
    // changed on the phone since the last poll is fetched now.
    _sync?.syncIfStale();
    widget.closingNotifier.addListener(_onClosing);
    _view.addListener(_onView);
    _sidebarCollapsed.addListener(_onSidebarCollapsed);
    widget.searchController?._board = this;
    _search.addListener(_onSearch);
    if (widget.active) _focusSearchSoon();
  }

  /// Keeps [TodoSearchController.matches] to what the search left showing.
  void _onSearch() {
    widget.searchController?._matches.value = _search.active
        ? _search.matches?.length ?? 0
        : null;
  }

  @override
  void didUpdateWidget(TodoBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _focusSearchSoon();
  }

  /// Gives the search field the keyboard once this frame has laid out —
  /// before it, the tab is still behind the overview's `ExcludeFocus` and a
  /// request would be refused.
  void _focusSearchSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      if (_view.value == TodoView.board) {
        _searchFocus.requestFocus();
      } else {
        _focusNode.requestFocus();
      }
    });
  }

  /// A date picker goes as the overview starts its exit, however that was
  /// asked for — a bar button flips [TodoBoard.closingNotifier] directly —
  /// rather than sitting over the fade: it floats in the overview's own
  /// overlay, outside the card that fades.
  void _onClosing() {
    if (!widget.closingNotifier.value || !mounted) return;
    _host.dismissFloats(context);
  }

  /// Null where the embedding has nowhere to sign in.
  late final VoidCallback? _openAccounts =
      widget.onOpenAccounts ?? _host.openAccountSettings;

  /// What the sidebar has picked to fill the area beside it. A notifier for
  /// [_editing]'s reason.
  final ValueNotifier<TodoView> _view = ValueNotifier(TodoView.board);

  /// Whether the sidebar is folded to its icons — as it was last left, for
  /// the rest of the session.
  late final ValueNotifier<bool> _sidebarCollapsed = ValueNotifier(
    _sidebarCollapsedLast,
  );

  static bool _sidebarCollapsedLast = false;

  void _onSidebarCollapsed() => _sidebarCollapsedLast = _sidebarCollapsed.value;

  /// Switching away from the board leaves nothing of it floating over the
  /// page; switching back to it hands the search the keyboard, as opening
  /// the board does. Any other page gives it to the board's own node, which
  /// hears Escape: the search field is offstage with the board.
  void _onView() {
    _menu.value = null;
    _host.dismissFloats(context);
    if (_view.value == TodoView.board) {
      _searchFocus.requestFocus();
    } else {
      _focusNode.requestFocus();
    }
  }

  /// The board's key handler. Skipped by Tab, or it would be a stop of its
  /// own with nothing drawn as focused.
  final FocusNode _focusNode = FocusNode(
    debugLabel: 'todo board',
    skipTraversal: true,
  );

  /// The search field's, owned here so the key handler can read and clear it
  /// — or the embedding's, where it draws the field.
  late final TextEditingController _searchText =
      widget.searchController?.text ?? TextEditingController();
  late final FocusNode _searchFocus =
      widget.searchController?.focusNode ??
      FocusNode(debugLabel: 'todo search');
  late final TodoBoardSearch _search = TodoBoardSearch(_store);

  /// What the board rebuilds on. Merged once, here: a merge built in `build`
  /// would re-subscribe on every rebuild.
  late final Listenable _board = Listenable.merge([_store, _search]);

  /// Which of Finished's and Abandoned's day groups are open.
  late final _DayFoldsNotifier _folds = _DayFoldsNotifier(_search);

  /// The open editor, or null. A notifier rather than state on this widget, so
  /// opening the editor rebuilds the editor layer and not five columns of
  /// cards.
  final ValueNotifier<_EditRequest?> _editing = ValueNotifier(null);

  /// The open card menu, or null. A notifier for [_editing]'s reason.
  final ValueNotifier<_CardMenuRequest?> _menu = ValueNotifier(null);

  /// The card opened in place, or null. A notifier, and each card listens
  /// for its own id alone, so opening one rebuilds the two cards that change
  /// and not five columns.
  final ValueNotifier<String?> _opened = ValueNotifier(null);

  /// Which cards have just landed in a column, to unfold as they are built.
  late final _Arrivals _arrivals = _Arrivals(_store);

  /// The panel's layer stack, which a card menu's position is measured in.
  final GlobalKey _layersKey = GlobalKey(debugLabel: 'todo layers');

  /// Why the last copy from a card menu did not reach the clipboard, or null.
  final ValueNotifier<String?> _copyError = ValueNotifier(null);

  /// The panel lives in an [Overlay] of its own, for two things that insert
  /// into the nearest one: a dragged card's feedback, and the editor's
  /// dropdowns.
  late final OverlayEntry _panelEntry = OverlayEntry(
    builder: (context) => _TodoPanel(
      store: _store,
      board: _board,
      search: _search,
      folds: _folds,
      searchField: _buildSearchField(context),
      title: widget.title,
      searchRow: widget.title == null && widget.searchController == null,
      editing: _editing,
      onEditorDone: _closeEditor,
      opened: _opened,
      arrivals: _arrivals,
      onToggleCard: _toggleCard,
      onEditCard: _editCard,
      menu: _menu,
      onDeleteCard: _deleteCard,
      layersKey: _layersKey,
      copyError: _copyError,
      onCopy: _copy,
      view: _view,
      sidebarCollapsed: _sidebarCollapsed,
      copyText: widget.copy,
      sync: _sync,
      onOpenAccounts: _openAccounts,
      onOpenLink: _openLink,
    ),
  );

  void _requestClose() => widget.closingNotifier.value = true;

  /// Closes the editor and gives the keyboard back: the editor's title had
  /// it, and a focus left on nothing would leave Escape and Ctrl+F with no one
  /// to hear them. Back to the open card, if the editor was opened from one
  /// that is still there, else to the search field.
  void _closeEditor() {
    _editing.value = null;
    if (_openedCard() != null) {
      _focusNode.requestFocus();
    } else {
      _opened.value = null;
      _searchFocus.requestFocus();
    }
  }

  /// The id of the open card, while it is still on the board.
  String? _openedCard() {
    final id = _opened.value;
    return id != null && _store.item(id) != null ? id : null;
  }

  /// Opens the card [id] in place, closing whichever was open; or closes it,
  /// if it is the one open.
  ///
  /// The keyboard goes to the board's own node rather than staying in the
  /// search field, where a key typed at the open card would quietly filter
  /// the board under it; the board's handler is what hears Escape either way.
  void _toggleCard(String id) {
    if (_opened.value == id) {
      _closeCard();
      return;
    }
    _opened.value = id;
    _focusNode.requestFocus();
  }

  void _closeCard() {
    _opened.value = null;
    _searchFocus.requestFocus();
  }

  void _editCard(String id) => _editing.value = _EditRequest.edit(id);

  /// Deletes [item], from its right-click menu, once asked — in the panel's
  /// context, which is under the board's own [Overlay] as the editor's is,
  /// and outlives the menu.
  Future<void> _deleteCard(TodoItem item) async {
    _menu.value = null;
    final panel = _layersKey.currentContext;
    if (panel == null) return;
    if (!await _confirmDelete(panel, item) || !mounted) return;
    _store.delete(item.id);
    if (_opened.value == item.id) _closeCard();
  }

  /// Copies [text] from a card menu, saying so on the board if it could not.
  Future<void> _copy(String text) async {
    final copy = widget.copy ?? _host.copyText;
    final result = await copy(text);
    if (!mounted) return;
    _copyError.value = switch (result) {
      MoonswingCopyResult.copied => null,
      MoonswingCopyResult.unavailable =>
        'Install ${_host.copyToolPackage} to copy from a card.',
      MoonswingCopyResult.failed =>
        '${_host.copyToolCommand} could not copy it.',
    };
  }

  Widget _buildSearchField(BuildContext context) => SizedBox(
    width: kTodoSearchWidth,
    child: MoonswingSearchField(
      controller: _searchText,
      focusNode: _searchFocus,
      hint: 'Search todos',
      onChanged: _onSearchChanged,
    ),
  );

  void _onSearchChanged(String value) {
    _search.query = value;
    // In a header the field is there on every page; what it searches is the
    // board.
    if (_view.value != TodoView.board) _view.value = TodoView.board;
  }

  void _clearSearch() {
    _searchText.clear();
    _search.clear();
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _searchText.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchText.text.length,
    );
  }

  /// Handled, so the overview's own Escape and Ctrl+F — it is an ancestor —
  /// never hear a key the board has already answered.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyF &&
        HardwareKeyboard.instance.isControlPressed &&
        _menu.value == null &&
        _editing.value == null &&
        _view.value == TodoView.board) {
      _focusSearch();
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    // An open card that went from under it (a sync, a restore) shows
    // nothing, and is not a layer for Escape to spend itself on.
    if (_opened.value != null && _openedCard() == null) {
      _opened.value = null;
    }
    // Escape backs out one layer at a time: a date picker, a card menu, the
    // editor, a page beside the board (back to the board), the open card,
    // then the search, then the board. In the shell
    // the picker floats in the window's root overlay, out of the board's
    // reach, so it is the host that knows it is open.
    if (_host.dismissFloats(context)) {
      return KeyEventResult.handled;
    }
    if (_menu.value != null) {
      _menu.value = null;
    } else if (_editing.value != null) {
      _closeEditor();
    } else if (_view.value != TodoView.board) {
      _view.value = TodoView.board;
    } else if (_opened.value != null) {
      _closeCard();
    } else if (_searchText.text.isNotEmpty) {
      _clearSearch();
    } else {
      _requestClose();
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    widget.closingNotifier.removeListener(_onClosing);
    _focusNode.dispose();
    final controller = widget.searchController;
    if (controller == null) {
      _searchFocus.dispose();
      _searchText.dispose();
    } else if (controller._board == this) {
      controller._board = null;
    }
    _search.removeListener(_onSearch);
    _folds.dispose();
    _search.dispose();
    _editing.dispose();
    _opened.dispose();
    _arrivals.dispose();
    _menu.dispose();
    _copyError.dispose();
    _view.dispose();
    _sidebarCollapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      // Whatever the embedding has to supply for fields and keys to work: the
      // shell has no WidgetsApp above any window, so its host adds the
      // editing shortcuts, Tab between the editor's fields, and opaque popups
      // for the editor's dropdowns, which float over dense text.
      child: _host.wrapSurface(
        context,
        DefaultTextStyle(
          style: TextStyle(
            fontFamily: theme.fontFamily,
            fontSize: MoonswingFontSizes.body,
            color: theme.popupForeground,
          ),
          // Hears every key the fields inside let through. Not autofocused:
          // the search field is given the keyboard instead (see [active]).
          child: Focus(
            focusNode: _focusNode,
            onKeyEvent: _onKey,
            child: Overlay(initialEntries: [_panelEntry]),
          ),
        ),
      ),
    );
  }
}

/// The board's content: header, the five columns, and the editor over them.
class _TodoPanel extends StatelessWidget {
  const _TodoPanel({
    required this.store,
    required this.board,
    required this.search,
    required this.folds,
    required this.searchField,
    required this.title,
    required this.searchRow,
    required this.editing,
    required this.onEditorDone,
    required this.opened,
    required this.arrivals,
    required this.onToggleCard,
    required this.onEditCard,
    required this.menu,
    required this.onDeleteCard,
    required this.layersKey,
    required this.copyError,
    required this.onCopy,
    required this.view,
    required this.sidebarCollapsed,
    required this.copyText,
    required this.sync,
    required this.onOpenAccounts,
    required this.onOpenLink,
  });

  final TodoStore store;
  final ValueNotifier<TodoView> view;
  final ValueNotifier<bool> sidebarCollapsed;

  /// The board's [TodoBoard.copy], for the pages beside it to copy with.
  final Future<MoonswingCopyResult> Function(String text)? copyText;
  final TodoCalDavSync? sync;
  final VoidCallback? onOpenAccounts;

  /// [store] and [search] together.
  final Listenable board;
  final TodoBoardSearch search;
  final _DayFoldsNotifier folds;

  /// Built by the overlay, which owns its controller and focus; handed in
  /// unchanged so a board rebuild does not rebuild the field.
  final Widget searchField;

  /// [TodoBoard.title]: where there is one, the search is in the window's
  /// header rather than heading the board.
  final String? title;

  /// Whether the search heads the board: neither in the window's header nor
  /// in the embedding's (see [TodoBoard.searchController]).
  final bool searchRow;
  final ValueNotifier<_EditRequest?> editing;
  final VoidCallback onEditorDone;
  final ValueListenable<String?> opened;
  final _Arrivals arrivals;
  final ValueChanged<String> onToggleCard;
  final ValueChanged<String> onEditCard;
  final ValueNotifier<_CardMenuRequest?> menu;
  final ValueChanged<TodoItem> onDeleteCard;

  /// On the [Stack] the editor, the other cards and the menu are layered in.
  final GlobalKey layersKey;
  final ValueNotifier<String?> copyError;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onOpenLink;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Stack(
      key: layersKey,
      children: [
        Positioned.fill(
          // The layout every Moonswing app shares, as Settings has it.
          child: MoonswingAppScaffold(
            header: switch (title) {
              final title? => MoonswingAppHeader(
                title: title,
                trailing: ListenableBuilder(
                  listenable: search,
                  builder: (context, field) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (search.active) ...[
                        _MatchCount(search: search),
                        const SizedBox(width: 12),
                      ],
                      field!,
                    ],
                  ),
                  child: searchField,
                ),
              ),
              null => null,
            },
            sidebar: ListenableBuilder(
              listenable: Listenable.merge([store, view]),
              builder: (context, _) => MoonswingSidebar<TodoView>(
                items: [
                  for (final page in TodoView.values)
                    MoonswingSidebarItem(
                      id: page,
                      label: page.label,
                      glyph: page.glyph,
                      // A board that did not read has nothing true to
                      // announce.
                      disabledReason:
                          page == TodoView.announcements && !store.editable
                          ? 'The board could not be read.'
                          : null,
                    ),
                ],
                selected: view.value,
                onSelected: (page) => view.value = page,
                collapsed: sidebarCollapsed,
              ),
            ),
            body: ValueListenableBuilder<TodoView>(
              valueListenable: view,
              // Built once and handed in, so switching pages rebuilds no
              // column; kept while another page shows, so the board comes
              // back scrolled and folded as it was left.
              child: ListenableBuilder(
                listenable: board,
                builder: (context, _) => _buildBoard(context, theme),
              ),
              builder: (context, shown, board) => Stack(
                fit: StackFit.expand,
                children: [
                  Visibility(
                    visible: shown == TodoView.board,
                    maintainState: true,
                    child: board!,
                  ),
                  if (shown == TodoView.announcements)
                    TodoAnnouncementsView(
                      store: store,
                      onOpenLink: onOpenLink,
                      onLinkMenu: _openLinkMenu,
                      copy: copyText,
                    ),
                  if (shown == TodoView.backups)
                    TodoBackupView(
                      store: store,
                      sync: sync,
                      onOpenAccounts: onOpenAccounts,
                      copy: copyText,
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ValueListenableBuilder<_EditRequest?>(
            valueListenable: editing,
            builder: (context, request, _) => request == null
                ? const SizedBox.shrink()
                : _EditorLayer(
                    // Keyed on the request, so opening a different item
                    // seeds a fresh set of fields.
                    key: ObjectKey(request),
                    store: store,
                    request: request,
                    onDone: onEditorDone,
                  ),
          ),
        ),
        // Last, so a menu opened over a card is over everything.
        Positioned.fill(
          child: ValueListenableBuilder<_CardMenuRequest?>(
            valueListenable: menu,
            builder: (context, request, _) => request == null
                ? const SizedBox.shrink()
                : _CardMenuLayer(
                    request: request,
                    canDelete: store.editable,
                    onCopy: (text) {
                      menu.value = null;
                      (request.copy ?? onCopy)(text);
                    },
                    onDelete: () {
                      if (request.item case final item?) onDeleteCard(item);
                    },
                    onDismiss: () => menu.value = null,
                  ),
          ),
        ),
      ],
    );
  }

  /// Opens [item]'s menu at [at], a global position, measured into the layer
  /// the menu is drawn in; with [link], the address the click landed on.
  void _openMenu(TodoItem item, Offset at, String? link) =>
      menu.value = _CardMenuRequest(item, _inLayers(at), link: link);

  /// Opens the menu of a link on a page beside the board, which copies with
  /// [copy], the page's own.
  void _openLinkMenu(String url, Offset at, ValueChanged<String> copy) =>
      menu.value = _CardMenuRequest(null, _inLayers(at), link: url, copy: copy);

  /// [at], a global position, in the layer the menu is drawn in.
  Offset _inLayers(Offset at) {
    final layers = layersKey.currentContext?.findRenderObject();
    return layers is RenderBox ? layers.globalToLocal(at) : at;
  }

  Widget _buildBoard(BuildContext context, MoonswingStyle theme) {
    final loadError = store.loadError;
    final writeError = store.writeError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (searchRow) ...[
          _Header(search: search, searchField: searchField),
          Container(height: 1, color: theme.divider),
        ],
        ValueListenableBuilder<String?>(
          valueListenable: copyError,
          builder: (context, error, _) => error == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: MoonswingBanner(
                    title: 'Nothing was copied',
                    message: error,
                    action: MoonswingActionButton(
                      label: 'OK',
                      compact: true,
                      onTap: () => copyError.value = null,
                    ),
                  ),
                ),
        ),
        if (loadError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: MoonswingBanner(
              title: 'The todo list could not be read',
              message:
                  '$loadError\nNothing will be saved over it until it reads '
                  'cleanly. Its backup file is '
                  '${displayPath(store.backupPath)}, and Backups can '
                  'restore from it.',
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MoonswingActionButton(
                    label: 'Backups…',
                    compact: true,
                    onTap: () => view.value = TodoView.backups,
                  ),
                  const SizedBox(width: 8),
                  MoonswingActionButton(
                    label: 'Retry',
                    compact: true,
                    onTap: store.retry,
                  ),
                ],
              ),
            ),
          )
        else if (store.recoveryNotice case final notice?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: MoonswingBanner(
              title: 'The board was restored from its backup',
              message:
                  '$notice\nAnything changed after that backup was written is '
                  'not on the board.',
              action: MoonswingActionButton(
                label: 'OK',
                compact: true,
                onTap: store.dismissRecoveryNotice,
              ),
            ),
          )
        else if (store.moveProblem case final problem?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: MoonswingBanner(
              title: 'The board is still in its old folder',
              message:
                  '$problem\nIt works from there; it moves the next time the '
                  'board is opened with that fixed.',
              action: MoonswingActionButton(
                label: 'OK',
                compact: true,
                onTap: store.dismissMoveProblem,
              ),
            ),
          )
        else if (writeError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: MoonswingBanner(
              title: 'Changes are not being saved',
              message: writeError,
              action: MoonswingActionButton(
                label: 'Retry',
                compact: true,
                onTap: store.flush,
              ),
            ),
          ),
        Expanded(
          child: !store.loaded
              ? const Center(child: MoonswingLoadingIndicator(size: 24))
              : Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final column in TodoColumn.values) ...[
                        if (column != TodoColumn.values.first)
                          const SizedBox(width: 12),
                        Expanded(
                          child: _ColumnView(
                            column: column,
                            items: [
                              for (final item in store.itemsIn(column))
                                if (search.shows(item.id)) item,
                            ],
                            filtered: search.active,
                            terms: search.terms,
                            folds: folds,
                            store: store,
                            opened: opened,
                            arrivals: arrivals,
                            onToggle: onToggleCard,
                            onEdit: onEditCard,
                            onMenu: _openMenu,
                            onOpenLink: onOpenLink,
                            onCopy: onCopy,
                            onAdd: () =>
                                editing.value = _EditRequest.create(column),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
        Container(height: 1, color: theme.divider),
        TodoBackupFooter(
          store: store,
          sync: sync,
          onOpen: () => view.value = TodoView.backups,
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.search, required this.searchField});

  final TodoBoardSearch search;
  final Widget searchField;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // No title, icon or close button: the sidebar says where this is, the
      // overview's tab strip above carries the one ✕, and the board's other
      // pages are the sidebar's — so the row is the search.
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          searchField,
          const SizedBox(width: 12),
          if (search.active) _MatchCount(search: search),
        ],
      ),
    );
  }
}

/// How many cards the search has left showing.
class _MatchCount extends StatelessWidget {
  const _MatchCount({required this.search});

  final TodoBoardSearch search;

  @override
  Widget build(BuildContext context) => Text(
    describeTodoMatches(search.matches?.length ?? 0),
    style: TextStyle(
      fontSize: MoonswingFontSizes.secondary,
      color: MoonswingStyle.of(context).popupForeground.withValues(alpha: 0.6),
    ),
  );
}

/// One column: its heading, its add button, and its cards — and the drop
/// target for the space below the last card.
class _ColumnView extends StatelessWidget {
  const _ColumnView({
    required this.column,
    required this.items,
    required this.filtered,
    required this.terms,
    required this.folds,
    required this.store,
    required this.opened,
    required this.arrivals,
    required this.onToggle,
    required this.onEdit,
    required this.onMenu,
    required this.onOpenLink,
    required this.onCopy,
    required this.onAdd,
  });

  final TodoColumn column;

  /// The cards shown: every card in the column, or those the search matched,
  /// in the store's order. [layoutColumn] decides how they are drawn.
  final List<TodoItem> items;

  /// Whether a search is hiding some of the column.
  final bool filtered;

  /// What to highlight on each card.
  final List<String> terms;
  final _DayFoldsNotifier folds;
  final TodoStore store;

  /// The card opened in place, which each card listens to for its own id.
  final ValueListenable<String?> opened;
  final _Arrivals arrivals;

  /// Opens a card in place, or closes it.
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onEdit;
  final _CardMenuCallback onMenu;
  final ValueChanged<String> onOpenLink;
  final ValueChanged<String> onCopy;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final editable = store.editable;
    // The column itself takes whatever lands below its last card (or on an
    // empty column), and puts it at the bottom. A card's own target sits
    // deeper in the tree and is asked first, so this only sees the gaps.
    return DragTarget<String>(
      onWillAcceptWithDetails: (_) => editable,
      onAcceptWithDetails: (details) => store.move(details.data, column),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        return Container(
          decoration: BoxDecoration(
            color: hovering
                ? theme.accent.withValues(alpha: 0.10)
                : theme.controlSurface.atMostAlpha(0.5),
            borderRadius: BorderRadius.circular(MoonswingRadii.card),
            border: Border.all(color: hovering ? theme.accent : theme.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        column.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: MoonswingFontSizes.label,
                          fontWeight: FontWeight.w600,
                          color: theme.popupForeground,
                        ),
                      ),
                    ),
                    Text(
                      '${items.length}',
                      style: TextStyle(
                        fontSize: MoonswingFontSizes.secondary,
                        color: theme.popupForeground.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // An add button goes at the top right of the collection
                    // it adds to.
                    MoonswingIconButton(
                      icon: MoonswingGlyph.add,
                      enabled: editable,
                      onTap: onAdd,
                      tooltip: 'Add a card to ${column.label}',
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: theme.divider),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          filtered
                              ? 'No matches'
                              : editable
                              ? 'Drop a card here'
                              : '',
                          style: TextStyle(
                            fontSize: MoonswingFontSizes.secondary,
                            color: theme.popupForeground.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                      )
                    : _buildList(context),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildList(BuildContext context) {
    final layout = layoutColumn(column, items, store.now);
    return LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        // Only a column with day groups listens: folding one rebuilds that
        // column's rows, not the board.
        listenable: layout.days.isEmpty ? _never : folds,
        builder: (context, _) {
          final rows = <Object>[
            ...layout.loose,
            for (final group in layout.days) ...[
              group,
              if (folds.isOpen(column, group.day, searching: filtered))
                ...group.items,
            ],
          ];
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(
              8,
              kTodoCardGap,
              8,
              // Room under the last card to drop onto.
              48,
            ),
            itemCount: rows.length,
            itemBuilder: (context, index) => switch (rows[index]) {
              final TodoDayGroup group => Padding(
                key: ValueKey(group.day),
                padding: const EdgeInsets.only(bottom: kTodoCardGap),
                child: _DayHeading(
                  day: group.day,
                  today: store.now,
                  count: group.items.length,
                  open: folds.isOpen(column, group.day, searching: filtered),
                  onTap: () =>
                      folds.toggle(column, group.day, searching: filtered),
                ),
              ),
              final TodoItem item => Padding(
                key: ValueKey(item.id),
                padding: const EdgeInsets.only(bottom: kTodoCardGap),
                child: _DraggableCard(
                  item: item,
                  terms: terms,
                  width: constraints.maxWidth - 16,
                  store: store,
                  opened: opened,
                  arrives: arrivals.take(item.id),
                  onToggle: onToggle,
                  onEdit: onEdit,
                  onMenu: onMenu,
                  onOpenLink: onOpenLink,
                  onCopy: onCopy,
                ),
              ),
              _ => const SizedBox.shrink(),
            },
          );
        },
      ),
    );
  }
}

/// A listenable that never fires, for a column with nothing to fold.
const Listenable _never = _Never();

class _Never implements Listenable {
  const _Never();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

/// [TodoDayFolds] for the board: notifies when a group is flipped, and forgets
/// what was flipped by hand whenever the search's words change.
class _DayFoldsNotifier extends ChangeNotifier {
  _DayFoldsNotifier(this._search) : _terms = _search.terms {
    _search.addListener(_onSearch);
  }

  final TodoBoardSearch _search;
  final TodoDayFolds _folds = TodoDayFolds();
  List<String> _terms;

  bool isOpen(TodoColumn column, DateTime day, {required bool searching}) =>
      _folds.isOpen(column, day, searching: searching);

  void toggle(TodoColumn column, DateTime day, {required bool searching}) {
    _folds.toggle(column, day, searching: searching);
    notifyListeners();
  }

  /// The search notifies when its words change and when a store edit moves
  /// its matches; only the first is a new search.
  void _onSearch() {
    final terms = _search.terms;
    if (listEquals(terms, _terms)) return;
    _terms = terms;
    if (_folds.reset()) notifyListeners();
  }

  @override
  void dispose() {
    _search.removeListener(_onSearch);
    super.dispose();
  }
}

/// The heading of one day's cards in Finished or Abandoned: the day, how many
/// cards it holds, and a chevron saying whether they are showing. A click
/// folds or unfolds it.
class _DayHeading extends StatelessWidget {
  const _DayHeading({
    required this.day,
    required this.today,
    required this.count,
    required this.open,
    required this.onTap,
  });

  final DateTime day;
  final DateTime today;
  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final dim = theme.popupForeground.withValues(alpha: 0.6);
    // Its own layer, for a card's reason: the hover tint repaints the heading.
    return RepaintBoundary(
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          constraints: const BoxConstraints(
            minHeight: MoonswingSizes.minTapTarget + 4,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: hovered ? theme.surfaceHover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                child: MoonswingIcon(
                  open
                      ? MoonswingGlyph.chevronDown
                      : MoonswingGlyph.chevronRight,
                  size: MoonswingFontSizes.caption,
                  color: dim,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  describeDueDate(day, today),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.secondary,
                    fontWeight: FontWeight.w600,
                    color: theme.popupForeground.withValues(
                      alpha: hovered ? 0.9 : 0.75,
                    ),
                  ),
                ),
              ),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.caption,
                  color: dim,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card that can be picked up, and that takes a drop *above* itself.
///
/// A click opens it downwards, in place: the face gives way to the card in
/// full — the whole title and description, the facts, the checklist with
/// boxes to tick — with an edit button in its top right corner, and all of
/// its text can be selected and copied. An open card is not picked up, since
/// a drag across it selects text; closing it (its chevron, Escape, or opening
/// another) makes it draggable again.
///
/// It listens to [opened] for its own id alone, so opening a card rebuilds
/// that card and the one that closed. Both animations — opening, and
/// unfolding into its column as it arrives — make their controller when they
/// start and drop it when they finish, so a board at rest holds no ticker.
class _DraggableCard extends StatefulWidget {
  const _DraggableCard({
    required this.item,
    required this.terms,
    required this.width,
    required this.store,
    required this.opened,
    required this.arrives,
    required this.onToggle,
    required this.onEdit,
    required this.onMenu,
    required this.onOpenLink,
    required this.onCopy,
  });

  final TodoItem item;
  final List<String> terms;
  final double width;
  final TodoStore store;
  final ValueListenable<String?> opened;

  /// Whether the card has just landed in this column, and so unfolds into it
  /// rather than appearing.
  final bool arrives;
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onEdit;
  final _CardMenuCallback onMenu;
  final ValueChanged<String> onOpenLink;
  final ValueChanged<String> onCopy;

  @override
  State<_DraggableCard> createState() => _DraggableCardState();
}

class _DraggableCardState extends State<_DraggableCard>
    with TickerProviderStateMixin {
  late bool _open = widget.opened.value == widget.item.id;

  /// How far open the card is, while it opens or closes; null at rest.
  AnimationController? _opening;

  /// How far into its column the card has unfolded, while it does; null at
  /// rest.
  AnimationController? _arriving;
  CurvedAnimation? _arrivingCurve;

  @override
  void initState() {
    super.initState();
    widget.opened.addListener(_onOpened);
    if (widget.arrives) _arrive();
  }

  @override
  void didUpdateWidget(_DraggableCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opened != widget.opened) {
      oldWidget.opened.removeListener(_onOpened);
      widget.opened.addListener(_onOpened);
      _sync();
    }
    if (widget.arrives && !oldWidget.arrives) _arrive();
  }

  @override
  void dispose() {
    widget.opened.removeListener(_onOpened);
    _opening?.dispose();
    _arrivingCurve?.dispose();
    _arriving?.dispose();
    super.dispose();
  }

  void _onOpened() {
    if (_sync()) setState(() {});
  }

  /// Follows [_DraggableCard.opened], starting the card opening or closing
  /// if it moved for this card. Whether it did.
  bool _sync() {
    final open = widget.opened.value == widget.item.id;
    if (open == _open) return false;
    final controller = _opening ??= AnimationController(
      vsync: this,
      duration: kTodoCardOpenDuration,
      value: _open ? 1 : 0,
    )..addStatusListener(_onOpeningStatus);
    _open = open;
    if (open) {
      controller.forward();
    } else {
      controller.reverse();
    }
    return true;
  }

  void _onOpeningStatus(AnimationStatus status) {
    if (status.isAnimating || !mounted) return;
    final done = _opening;
    setState(() => _opening = null);
    // After the frame that stops listening to it.
    WidgetsBinding.instance.addPostFrameCallback((_) => done?.dispose());
  }

  void _arrive() {
    _arrivingCurve?.dispose();
    _arriving?.dispose();
    final controller = _arriving = AnimationController(
      vsync: this,
      duration: kTodoCardArrivalDuration,
    );
    _arrivingCurve = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );
    controller
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed || !mounted) return;
        if (!identical(_arriving, controller)) return;
        final curve = _arrivingCurve;
        setState(() {
          _arriving = null;
          _arrivingCurve = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          curve?.dispose();
          controller.dispose();
        });
      })
      ..forward();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final store = widget.store;
    final theme = MoonswingStyle.of(context);
    final face = _CardFace(
      item: item,
      today: store.now,
      terms: widget.terms,
      onOpenLink: widget.onOpenLink,
    );
    final stripe = calendarCardColor(item, theme);
    final title = item.title.trim();
    final opening = _opening;
    final card = _cardBody(
      face: face,
      title: title,
      stripe: stripe,
      opening: opening,
    );
    final Widget placed;
    if (!store.editable) {
      placed = RepaintBoundary(child: card);
    } else {
      placed = DragTarget<String>(
        onWillAcceptWithDetails: (details) => details.data != item.id,
        onAcceptWithDetails: (details) =>
            store.move(details.data, item.column, beforeId: item.id),
        builder: (context, candidates, _) => Stack(
          // Passthrough, so the card keeps the column's full width: a loose
          // Stack would shrink it to its text.
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            // Its own layer: a card's hover tint repaints the card, not the
            // column around it.
            RepaintBoundary(
              child: Draggable<String>(
                data: item.id,
                // An open card is read, its text selected: it is closed to be
                // carried. Not dropped from the tree, which would rebuild the
                // card under it and cut its opening off.
                maxSimultaneousDrags: _open ? 0 : null,
                // Translucent, because the card's tooltip is not: a
                // `MouseRegion(opaque: false)` answers every hit test with
                // "missed", so a drag that deferred to its child would never
                // hear the press that picks the card up.
                hitTestBehavior: HitTestBehavior.translucent,
                // The feedback floats in the board's own Overlay, outside the
                // column's constraints, so it is given the column's width.
                feedback: SizedBox(
                  width: widget.width,
                  child: _CardChrome(
                    hovered: true,
                    lifted: true,
                    stripe: stripe,
                    child: face,
                  ),
                ),
                childWhenDragging: Opacity(
                  opacity: 0.35,
                  child: _CardChrome(
                    hovered: false,
                    stripe: stripe,
                    child: face,
                  ),
                ),
                child: card,
              ),
            ),
            // The drop indicator is drawn in the gap above the card rather
            // than inserted into the column, so the cards do not jump out
            // from under the pointer as it arrives.
            if (candidates.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: -(kTodoCardGap / 2) - 1.5,
                height: 3,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    // Always the same three widgets, so a card that arrives keeps its element
    // when the unfolding ends; at rest they neither clip, fade nor resize.
    return _Arrival(
      progress: _arrivingCurve ?? kAlwaysCompleteAnimation,
      child: placed,
    );
  }

  /// The card's chrome around its face, its full view, or — while it opens
  /// or closes — the one fading into the other as the card grows or shrinks
  /// between their heights.
  Widget _cardBody({
    required Widget face,
    required String title,
    required Color? stripe,
    required AnimationController? opening,
  }) {
    final item = widget.item;
    final showFace = !_open || opening != null;
    final showFull = _open || opening != null;
    final children = <Widget>[
      if (showFace)
        KeyedSubtree(
          key: const ValueKey('face'),
          // The whole title once the pointer has rested on the card, since
          // the face cuts a long one off at two lines. Inside the drag: a
          // press hides it, so it never rides along with a card being
          // carried.
          child: MoonswingTooltip(
            message: title.isEmpty ? null : title,
            delay: kTodoCardTooltipDelay,
            child: face,
          ),
        ),
      if (showFull)
        KeyedSubtree(
          key: const ValueKey('full'),
          child: _OpenCard(
            item: item,
            store: widget.store,
            terms: widget.terms,
            onEdit: () => widget.onEdit(item.id),
            onClose: () => widget.onToggle(item.id),
            onOpenLink: widget.onOpenLink,
            onCopy: widget.onCopy,
          ),
        ),
    ];
    Widget content(double t) =>
        _CrossFadeSize(progress: t, showsSecond: _open, children: children);
    // An open card's right click is heard as the button goes down rather than
    // through the arena, where its text's selection would win it.
    return Listener(
      onPointerDown: (event) {
        if (_open && event.buttons == kSecondaryMouseButton) {
          widget.onMenu(
            item,
            event.position,
            todoLinkAt(context, event.position),
          );
        }
      },
      child: MoonswingHoverRegion(
        // An open card is closed by its own chevron: a click on it is a click
        // in its text, to place or clear a selection.
        onTap: _open ? null : () => widget.onToggle(item.id),
        onSecondaryTapDown: (details) {
          if (!_open) {
            final at = details.globalPosition;
            widget.onMenu(item, at, todoLinkAt(context, at));
          }
        },
        builder: (context, hovered) => _CardChrome(
          hovered: hovered,
          open: _open,
          stripe: stripe,
          child: opening == null
              ? content(_open ? 1 : 0)
              : AnimatedBuilder(
                  animation: opening,
                  builder: (context, _) =>
                      content(Curves.easeInOutCubic.transform(opening.value)),
                ),
        ),
      ),
    );
  }
}

/// A card unfolding into its column: growing from nothing to its height,
/// top first, and fading in as it does. At [progress] 1 it is the card alone.
class _Arrival extends AnimatedWidget {
  const _Arrival({required Animation<double> progress, required this.child})
    : super(listenable: progress);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    return ClipRect(
      // Not at rest: the drop indicator hangs above the card.
      clipBehavior: t < 1 ? Clip.hardEdge : Clip.none,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: t,
        // The column's width, which the Align would otherwise loosen into
        // the card's text's.
        child: SizedBox(
          width: double.infinity,
          child: Opacity(opacity: t, child: child),
        ),
      ),
    );
  }
}

/// Up to two children, laid out to the same width: one at rest, or, while a
/// card opens or closes, the first fading out as the second fades in, sized
/// between their two heights by [progress] — 0 the first's, 1 the second's —
/// and clipped to it. The first is gone by halfway and the second only starts
/// a little before, so the two layouts of one text are never both legible.
///
/// Only the child [showsSecond] names takes the pointer, so a card that is
/// closing cannot have its edit button clicked on the way.
class _CrossFadeSize extends MultiChildRenderObjectWidget {
  const _CrossFadeSize({
    required this.progress,
    required this.showsSecond,
    required super.children,
  });

  final double progress;
  final bool showsSecond;

  @override
  _RenderCrossFadeSize createRenderObject(BuildContext context) =>
      _RenderCrossFadeSize(progress: progress, showsSecond: showsSecond);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCrossFadeSize renderObject,
  ) {
    renderObject
      ..progress = progress
      ..showsSecond = showsSecond;
  }
}

class _CrossFadeParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderCrossFadeSize extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CrossFadeParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CrossFadeParentData> {
  _RenderCrossFadeSize({required double progress, required bool showsSecond})
    : _progress = progress,
      _showsSecond = showsSecond;

  double _progress;
  double get progress => _progress;
  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    if (childCount > 1) markNeedsLayout();
  }

  bool _showsSecond;
  set showsSecond(bool value) => _showsSecond = value;

  bool get _fading => childCount > 1;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CrossFadeParentData) {
      child.parentData = _CrossFadeParentData();
    }
  }

  @override
  bool get alwaysNeedsCompositing => _fading;

  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: constraints.minWidth,
        maxWidth: constraints.maxWidth,
      );

  Size _sizeFor(BoxConstraints constraints, Size Function(RenderBox) sizeOf) {
    final first = firstChild;
    if (first == null) return constraints.smallest;
    final last = lastChild!;
    final a = sizeOf(first);
    if (identical(first, last)) return constraints.constrain(a);
    final b = sizeOf(last);
    return constraints.constrain(
      Size(
        a.width > b.width ? a.width : b.width,
        a.height + (b.height - a.height) * _progress,
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(
    constraints,
    (child) => child.getDryLayout(_childConstraints(constraints)),
  );

  @override
  void performLayout() {
    final childConstraints = _childConstraints(constraints);
    size = _sizeFor(constraints, (child) {
      child.layout(childConstraints, parentUsesSize: true);
      return child.size;
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final first = firstChild;
    if (first == null) return;
    if (!_fading) {
      context.paintChild(first, offset);
      return;
    }
    final last = lastChild!;
    int alpha(double opacity) => (opacity.clamp(0.0, 1.0) * 255).round();
    final firstOpacity = 1 - _progress / 0.5;
    final lastOpacity = (_progress - 0.35) / 0.65;
    context.pushClipRect(needsCompositing, offset, Offset.zero & size, (
      context,
      offset,
    ) {
      if (firstOpacity > 0) {
        context.pushOpacity(
          offset,
          alpha(firstOpacity),
          (context, offset) => context.paintChild(first, offset),
        );
      }
      if (lastOpacity > 0) {
        context.pushOpacity(
          offset,
          alpha(lastOpacity),
          (context, offset) => context.paintChild(last, offset),
        );
      }
    });
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = _showsSecond ? lastChild : firstChild;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: Offset.zero,
      position: position,
      hitTest: (result, transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}

/// The colour a card the calendar sync made is marked in: its calendar's, else
/// the theme's accent, the way the calendar overlay draws the same event. Null
/// for a card the user made.
@visibleForTesting
Color? calendarCardColor(TodoItem item, MoonswingStyle theme) {
  final external = item.external;
  if (external == null) return null;
  final hex = external.color;
  return (hex == null ? null : _parseHexColor(hex)) ?? theme.accent;
}

/// `#RRGGBB` or `#AARRGGBB`, as a calendar spells its colour; null for
/// anything else.
Color? _parseHexColor(String hex) {
  final s = hex.startsWith('#') ? hex.substring(1) : hex;
  if (s.length != 6 && s.length != 8) return null;
  final value = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
  return value != null ? Color(value) : null;
}

/// The width of the band down a calendar card's left edge.
const double _kStripeWidth = 4;

class _CardChrome extends StatelessWidget {
  const _CardChrome({
    required this.hovered,
    required this.child,
    this.lifted = false,
    this.open = false,
    this.stripe,
  });

  final bool hovered;
  final bool lifted;

  /// Opened in place: rimmed in the accent, and never tinted under the
  /// pointer, which is over it to read and select its text.
  final bool open;

  /// The band down the left edge that says where the card came from, or
  /// null for a card the user made.
  final Color? stripe;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    const padding = EdgeInsets.fromLTRB(10, 8, 10, 8);
    final stripe = this.stripe;
    return Container(
      padding: stripe == null
          ? padding
          : padding.copyWith(left: padding.left + _kStripeWidth),
      decoration: BoxDecoration(
        color: hovered && !open
            ? Color.alphaBlend(
                theme.surfaceHover.atMostAlpha(0.5),
                theme.opaqueFill,
              )
            : theme.opaqueFill,
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        border: Border.all(
          color: hovered || open ? theme.accent : theme.divider,
        ),
        boxShadow: lifted
            ? [
                BoxShadow(
                  color: theme.popupShadowColor,
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      // Painted as a decoration rather than laid out as a child, so the card's
      // height is still its text's alone and the band needs no intrinsic pass.
      foregroundDecoration: stripe == null
          ? null
          : _StripeDecoration(color: stripe, width: _kStripeWidth),
      child: child,
    );
  }
}

/// A band of [color] [width] wide down the left edge of a card, inside its
/// one-pixel border and following its rounded corners.
class _StripeDecoration extends Decoration {
  const _StripeDecoration({required this.color, required this.width});

  final Color color;
  final double width;

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      false;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _StripePainter(color, width);

  @override
  bool operator ==(Object other) =>
      other is _StripeDecoration &&
      other.color == color &&
      other.width == width;

  @override
  int get hashCode => Object.hash(color, width);
}

class _StripePainter extends BoxPainter {
  _StripePainter(this.color, this.width);

  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    // Inside the 1px border, so the inner radius is one less than the card's.
    const inner = Radius.circular(MoonswingRadii.control - 1);
    final rect = Rect.fromLTWH(
      offset.dx + 1,
      offset.dy + 1,
      width,
      size.height - 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(rect, topLeft: inner, bottomLeft: inner),
      Paint()..color = color,
    );
  }
}

/// What a card shows: the title, the start of the body, and a line of facts —
/// when it is due, how it repeats, and when it arrived in this column.
///
/// A web address in the title or body is a link: clicking it opens the address
/// and not the card, because the text's recognizer sits deeper than the card's
/// and so wins the tap. A link to a GitHub issue or pull request is drawn as a
/// chip carrying its title and state instead, while there is a GitHub account
/// to read it as — where the host has chips to offer ([MoonswingLinkChips]); the
/// card then listens to them for the account coming and going, and nothing
/// else.
class _CardFace extends StatefulWidget {
  const _CardFace({
    required this.item,
    required this.today,
    required this.onOpenLink,
    this.terms = const [],
    this.expanded = false,
    this.actions,
  });

  final TodoItem item;
  final DateTime today;
  final ValueChanged<String> onOpenLink;

  /// What the search matched, drawn highlighted.
  final List<String> terms;

  /// The open card rather than its face: the title and description in full,
  /// the facts between them, and no checklist bar — the open card draws the
  /// checklist itself.
  final bool expanded;

  /// The open card's buttons, in its top right corner beside the title.
  final Widget? actions;

  @override
  State<_CardFace> createState() => _CardFaceState();
}

class _CardFaceState extends State<_CardFace> {
  /// One recognizer per address on the card, kept across builds and disposed
  /// once the address is gone, since a [TextSpan] does not own its recognizer.
  final Map<String, TodoLinkRecognizer> _recognizers = {};

  TodoLinkRecognizer _recognizerFor(TodoLink link) => _recognizers.putIfAbsent(
    link.url,
    () =>
        TodoLinkRecognizer(link.url)..onTap = () => widget.onOpenLink(link.url),
  );

  /// Disposes the recognizers of addresses no longer in [links].
  void _forgetAllBut(Iterable<TodoLink> links) {
    final keep = {for (final link in links) link.url};
    _recognizers.removeWhere((url, recognizer) {
      if (keep.contains(url)) return false;
      recognizer.dispose();
      return true;
    });
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.item.title.trim();
    // The checklist's lines are drawn as a bar here and as boxes in the
    // details, never as text.
    final parsed = parseTodoBody(widget.item.body);
    final body = parsed.description;
    final checklist = parsed.checklist;
    final titleLinks = findLinks(title);
    final bodyLinks = findLinks(body);
    _forgetAllBut([...titleLinks, ...bodyLinks]);
    final linkChips = MoonswingHost.of(context).linkChips(context);
    if (linkChips == null ||
        ![...titleLinks, ...bodyLinks].any((l) => linkChips.handles(l.url))) {
      return _face(
        context,
        title,
        body,
        checklist,
        titleLinks,
        bodyLinks,
        null,
      );
    }
    return ListenableBuilder(
      listenable: linkChips,
      builder: (context, _) => _face(
        context,
        title,
        body,
        checklist,
        titleLinks,
        bodyLinks,
        linkChips,
      ),
    );
  }

  Widget _face(
    BuildContext context,
    String title,
    String body,
    List<TodoCheckItem> checklist,
    List<TodoLink> titleLinks,
    List<TodoLink> bodyLinks,
    MoonswingLinkChips? linkChips,
  ) {
    final item = widget.item;
    final terms = widget.terms;
    final theme = MoonswingStyle.of(context);
    final dim = theme.popupForeground.withValues(alpha: 0.6);
    final due = item.due;
    final recurrence = item.recurrence;
    final hit = TextStyle(
      backgroundColor: theme.accent.withValues(alpha: 0.35),
      color: theme.popupForeground,
    );
    final link = TextStyle(
      color: theme.accent,
      decoration: TextDecoration.underline,
      decorationColor: theme.accent,
    );
    final chips = linkChips != null && linkChips.enabled ? linkChips : null;
    final expanded = widget.expanded;
    // The same sizes open as closed, so the title stays where it was as the
    // face fades into the open card.
    const titleSize = MoonswingFontSizes.body;
    const bodySize = MoonswingFontSizes.secondary;
    List<InlineSpan> spans(String text, List<TodoLink> links, double size) =>
        highlightMatchesWithChips(
          text,
          terms,
          hit: hit,
          links: links,
          link: link,
          recognizerFor: _recognizerFor,
          chipFor: (link, matched) {
            if (chips == null || !chips.handles(link.url)) return null;
            return markTodoLinkChip(
              chips.chip(
                link.url,
                highlighted: matched,
                fontSize: size,
                onOpen: () => widget.onOpenLink(link.url),
              ),
              link.url,
            );
          },
        );
    final titleText = Text.rich(
      TextSpan(
        children: title.isEmpty
            ? [const TextSpan(text: 'Untitled')]
            : spans(title, titleLinks, titleSize),
      ),
      maxLines: expanded ? null : 2,
      overflow: expanded ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: titleSize,
        fontWeight: FontWeight.w600,
        color: title.isEmpty ? dim : theme.popupForeground,
      ),
    );
    final bodyText = Text.rich(
      TextSpan(children: spans(body, bodyLinks, bodySize)),
      maxLines: expanded ? null : 3,
      overflow: expanded ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: bodySize,
        height: expanded ? 1.4 : null,
        color: expanded ? theme.popupForeground.withValues(alpha: 0.8) : dim,
      ),
    );
    final facts = Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (due != null) _DueChip(item: item, due: due, today: widget.today),
        if (recurrence != null)
          _Fact(icon: MoonswingGlyph.repeat, label: recurrence.describe()),
        if (item.external case final e?)
          _Fact(
            icon: MoonswingGlyph.calendar,
            label: e.calendar ?? 'Calendar',
            iconColor: calendarCardColor(item, theme),
          ),
        if (item.external?.link case final join? when item.column.isOpen)
          TodoLinkTarget(
            url: join,
            child: _JoinChip(onTap: () => widget.onOpenLink(join)),
          ),
        _Fact(icon: MoonswingGlyph.clock, label: formatMoment(item.movedAt)),
      ],
    );
    if (expanded) {
      final actions = widget.actions;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (actions == null)
            titleText
          else
            // The buttons hang in the corner rather than sitting in a row
            // with the title, which would push it down off the line the
            // face drew it on.
            Stack(
              clipBehavior: Clip.none,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: _kOpenCardActionsWidth),
                  child: titleText,
                ),
                Positioned(top: -5, right: -6, child: actions),
              ],
            ),
          const SizedBox(height: 8),
          facts,
          if (body.isNotEmpty) ...[const SizedBox(height: 10), bodyText],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        titleText,
        if (body.isNotEmpty) ...[const SizedBox(height: 4), bodyText],
        if (checklist.isNotEmpty) ...[
          const SizedBox(height: 8),
          _ChecklistBar(checklist: checklist),
        ],
        const SizedBox(height: 6),
        facts,
      ],
    );
  }
}

/// How far through its checklist a card is: a bar filled to the share of
/// lines ticked, and the count. [large] is the open card's and the editor's — a
/// thicker bar, the count in words and the percentage — and the small one is
/// the card face's, which has a column's width to fit in.
class _ChecklistBar extends StatelessWidget {
  const _ChecklistBar({required this.checklist, this.large = false});

  final List<TodoCheckItem> checklist;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final progress = checklistProgress(checklist);
    final complete = progress.total > 0 && progress.done == progress.total;
    final tint = complete
        ? theme.accentText
        : theme.popupForeground.withValues(alpha: 0.6);
    final thickness = large ? 6.0 : 4.0;
    final bar = SizedBox(
      height: thickness,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(thickness / 2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: theme.divider),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress.fraction,
              child: ColoredBox(color: theme.accent),
            ),
          ],
        ),
      ),
    );
    if (!large) {
      return Row(
        children: [
          MoonswingIcon(
            MoonswingGlyph.listCheck,
            size: MoonswingFontSizes.caption - 1,
            color: tint,
          ),
          const SizedBox(width: 6),
          Expanded(child: bar),
          const SizedBox(width: 6),
          Text(
            '${progress.done}/${progress.total}',
            style: TextStyle(fontSize: MoonswingFontSizes.caption, color: tint),
          ),
        ],
      );
    }
    final style = TextStyle(
      fontSize: MoonswingFontSizes.secondary,
      color: tint,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                complete
                    ? 'All ${progress.total} done'
                    : '${progress.done} of ${progress.total} done',
                style: style,
              ),
            ),
            Text(
              '${(progress.fraction * 100).round()}%',
              style: style.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 6),
        bar,
      ],
    );
  }
}

/// A checklist line's box: ticked or not, and a click flips it. Null [onTap]
/// draws it without taking a click, for a board that cannot be written to.
class _CheckBox extends StatelessWidget {
  const _CheckBox({required this.done, required this.onTap});

  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return MoonswingHoverRegion(
      enabled: onTap != null,
      onTap: onTap,
      builder: (context, hovered) => SizedBox.square(
        dimension: MoonswingSizes.minTapTarget,
        child: Center(
          child: MoonswingIcon(
            done ? MoonswingGlyph.squareCheck : MoonswingGlyph.square,
            size: MoonswingFontSizes.body + 1,
            color: done
                ? theme.accent
                : theme.popupForeground.withValues(alpha: hovered ? 0.9 : 0.55),
          ),
        ),
      ),
    );
  }
}

class _DueChip extends StatelessWidget {
  const _DueChip({required this.item, required this.due, required this.today});

  final TodoItem item;
  final DateTime due;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final day = dateOnly(today);
    final open = item.column.isOpen;
    final Color? color;
    if (open && due.isBefore(day)) {
      color = kMoonswingErrorColor;
    } else if (open && due == day) {
      color = theme.accentText;
    } else {
      color = null;
    }
    return _Fact(
      icon: MoonswingGlyph.calendarDay,
      label: describeDueDate(due, today),
      color: color,
    );
  }
}

/// A calendar card's way into the meeting: the link is in the body too, but a
/// meeting about to start wants a target bigger than a line of underlined text.
class _JoinChip extends StatelessWidget {
  const _JoinChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final chip = _Fact(
      icon: MoonswingGlyph.video,
      label: 'Join',
      color: theme.accentText,
    );
    return MoonswingTooltip(
      message: 'Join the meeting',
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          constraints: const BoxConstraints(
            minHeight: MoonswingSizes.minTapTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: hovered
                ? theme.surfaceHover
                : theme.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          alignment: Alignment.center,
          child: chip,
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.label,
    this.color,
    this.iconColor,
  });

  final MoonswingGlyph icon;
  final String label;
  final Color? color;

  /// The icon's own colour, where it differs from the label's.
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final tint = color ?? theme.popupForeground.withValues(alpha: 0.5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MoonswingIcon(
          icon,
          size: MoonswingFontSizes.caption - 1,
          color: iconColor ?? tint,
        ),
        const SizedBox(width: 4),
        // Wraps rather than overflowing when a column is narrower than the
        // label: a small board on a laptop is still five columns.
        Flexible(
          child: Text(
            label,
            style: TextStyle(fontSize: MoonswingFontSizes.caption, color: tint),
          ),
        ),
      ],
    );
  }
}

/// A right click on a card, or on a link on a page beside the board: the
/// card as it was clicked, the link it landed on, and where.
@immutable
class _CardMenuRequest {
  const _CardMenuRequest(this.item, this.at, {this.link, this.copy});

  /// Null for a link outside any card: one in an announcement.
  final TodoItem? item;

  /// The pointer, in the coordinates of the layer the menu is drawn in.
  final Offset at;

  /// The address of the link the click landed on, if it landed on one.
  final String? link;

  /// How this menu copies, where the page it was opened on says itself why
  /// a copy failed; the board's own copy otherwise.
  final ValueChanged<String>? copy;
}

/// A right click on [item] at [at], a global position, and the link under
/// it, if any.
typedef _CardMenuCallback =
    void Function(TodoItem item, Offset at, String? link);

/// A card's right-click menu, opened at the pointer over a barrier covering
/// the board: a click anywhere else, a right click included, closes it. A
/// right click on a link offers to copy its address first; one on a link
/// outside any card offers only that.
///
/// Drawn in the board's own window rather than as a popup surface: the board
/// spans the output, so there is no outside for a menu to need to reach.
class _CardMenuLayer extends StatelessWidget {
  const _CardMenuLayer({
    required this.request,
    required this.canDelete,
    required this.onCopy,
    required this.onDelete,
    required this.onDismiss,
  });

  final _CardMenuRequest request;

  /// False while the board cannot be written to.
  final bool canDelete;
  final ValueChanged<String> onCopy;

  /// Asks, and then deletes.
  final VoidCallback onDelete;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final item = request.item;
    final link = request.link;
    final title = item?.title.trim() ?? '';
    final body = item?.body.trim() ?? '';
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            onSecondaryTapDown: (_) => onDismiss(),
          ),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _AtPointerLayout(request.at),
            // Absorbs clicks on the card's own chrome, which would otherwise
            // fall through to the barrier.
            child: Listener(
              behavior: HitTestBehavior.opaque,
              child: MoonswingMenuCard(
                entries: [
                  if (link != null) copyLinkEntry(link, onCopy),
                  if (item != null) ...[
                    MoonswingMenuEntry(
                      label: 'Copy title',
                      icon: MoonswingGlyph.copy,
                      enabled: title.isNotEmpty,
                      onTap: () => onCopy(title),
                    ),
                    MoonswingMenuEntry(
                      label: 'Copy description',
                      icon: MoonswingGlyph.alignLeft,
                      enabled: body.isNotEmpty,
                      onTap: () => onCopy(body),
                    ),
                    MoonswingMenuEntry(
                      label: 'Delete',
                      icon: MoonswingGlyph.trash,
                      enabled: canDelete,
                      onTap: onDelete,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Puts the menu's top-left corner at the pointer, slid back inside the board
/// where it would hang off its right or bottom edge.
class _AtPointerLayout extends SingleChildLayoutDelegate {
  const _AtPointerLayout(this.at);

  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    at.dx.clamp(0, (size.width - childSize.width).clamp(0, double.infinity)),
    at.dy.clamp(0, (size.height - childSize.height).clamp(0, double.infinity)),
  );

  @override
  bool shouldRelayout(_AtPointerLayout oldDelegate) => oldDelegate.at != at;
}

const List<String> _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `24 Sep 2026, 14:02` — when a card was moved.
String formatMoment(DateTime at) =>
    '${at.day} ${_kMonths[at.month - 1]} ${at.year}, '
    '${at.hour.toString().padLeft(2, '0')}:'
    '${at.minute.toString().padLeft(2, '0')}';

/// "Today", "Tomorrow", "Yesterday", or `24 Sep 2026`.
String describeDueDate(DateTime due, DateTime today) {
  final day = dateOnly(today);
  if (due == day) return 'Today';
  if (due == addDays(day, 1)) return 'Tomorrow';
  if (due == addDays(day, -1)) return 'Yesterday';
  return '${due.day} ${_kMonths[due.month - 1]} ${due.year}';
}

/// Asks before [item] is deleted, from its right-click menu or its editor.
Future<bool> _confirmDelete(BuildContext context, TodoItem item) {
  final title = item.title.trim();
  return showMoonswingConfirm(
    context,
    title: 'Delete this item?',
    message:
        '${title.isEmpty ? 'This item' : '“$title”'} and its history will be '
        'gone for good. Moving it to Abandoned keeps both.',
    warning: item.recurrence == null
        ? null
        : 'It is the item that repeats, so no more copies of it will be made.',
    confirmLabel: 'Delete',
  );
}

/// The room the open card keeps beside its title for the buttons in its
/// corner: two icon buttons, less what they hang past the card's padding.
const double _kOpenCardActionsWidth = 2 * MoonswingSizes.iconButton - 4;

/// A card opened by a click, in place: everything on it in full — the title,
/// the facts, the description and the checklist, whose lines are ticked off
/// here — with buttons in its top right corner to edit it and to close it
/// again. Every word of it can be selected and copied.
///
/// There is no draft here to lose, since a tick is written as it is made;
/// only the edit button opens a dialog, the editor, which has one. Built from
/// the store's item, so a tick, a sync or an edit elsewhere is on it at once.
class _OpenCard extends StatelessWidget {
  const _OpenCard({
    required this.item,
    required this.store,
    required this.terms,
    required this.onEdit,
    required this.onClose,
    required this.onOpenLink,
    required this.onCopy,
  });

  final TodoItem item;
  final TodoStore store;
  final List<String> terms;
  final VoidCallback onEdit;
  final VoidCallback onClose;
  final ValueChanged<String> onOpenLink;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final editable = store.editable;
    final checklist = parseTodoBody(item.body).checklist;
    return TodoSelectable(
      debugLabel: 'todo card',
      onCopy: onCopy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _CardFace(
            item: item,
            today: store.now,
            terms: terms,
            onOpenLink: onOpenLink,
            expanded: true,
            actions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MoonswingIconButton(
                  icon: MoonswingGlyph.edit,
                  enabled: editable,
                  tooltip: 'Edit',
                  onTap: onEdit,
                ),
                MoonswingIconButton(
                  icon: MoonswingGlyph.chevronUp,
                  tooltip: 'Close',
                  onTap: onClose,
                ),
              ],
            ),
          ),
          if (checklist.isNotEmpty) ...[
            const SizedBox(height: 12),
            _ChecklistBar(checklist: checklist, large: true),
            const SizedBox(height: 4),
            for (var i = 0; i < checklist.length; i++)
              _CheckLine(
                line: checklist[i],
                onTap: editable
                    ? () =>
                          store.setChecked(item.id, i, done: !checklist[i].done)
                    : null,
              ),
          ],
        ],
      ),
    );
  }
}

/// One line of a checklist on an open card: the box and the text, struck
/// through once it is done. The whole row is the click target, not just the
/// box.
class _CheckLine extends StatelessWidget {
  const _CheckLine({required this.line, required this.onTap});

  final TodoCheckItem line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final text = Text(
      line.text,
      style: TextStyle(
        fontSize: MoonswingFontSizes.body,
        color: theme.popupForeground.withValues(alpha: line.done ? 0.5 : 0.9),
        decoration: line.done ? TextDecoration.lineThrough : null,
        decorationColor: theme.popupForeground.withValues(alpha: 0.5),
      ),
    );
    // Its own layer, for a card's reason: the hover tint repaints the row.
    return RepaintBoundary(
      child: MoonswingHoverRegion(
        enabled: onTap != null,
        onTap: onTap,
        builder: (context, hovered) => Container(
          constraints: const BoxConstraints(
            minHeight: MoonswingSizes.minTapTarget + 4,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: hovered && onTap != null
                ? theme.surfaceHover
                : const Color(0x00000000),
            borderRadius: BorderRadius.circular(MoonswingRadii.control),
          ),
          child: Row(
            children: [
              // Drawn here rather than as a [_CheckBox], whose own click would
              // be a second target inside this one.
              SizedBox.square(
                dimension: MoonswingSizes.minTapTarget,
                child: Center(
                  child: MoonswingIcon(
                    line.done
                        ? MoonswingGlyph.squareCheck
                        : MoonswingGlyph.square,
                    size: MoonswingFontSizes.body + 1,
                    color: line.done
                        ? theme.accent
                        : theme.popupForeground.withValues(
                            alpha: hovered && onTap != null ? 0.9 : 0.55,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(child: text),
            ],
          ),
        ),
      ),
    );
  }
}

/// The editor, over a scrim that covers the board.
class _EditorLayer extends StatelessWidget {
  const _EditorLayer({
    super.key,
    required this.store,
    required this.request,
    required this.onDone,
  });

  final TodoStore store;
  final _EditRequest request;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final id = request.id;
    final existing = id == null ? null : store.item(id);
    // The item went away under the editor (deleted from elsewhere, or a retry
    // re-read the file without it): there is nothing left to edit.
    if (id != null && existing == null) return const SizedBox.shrink();
    return GestureDetector(
      // Absorbs clicks meant for the board underneath; deliberately not a
      // dismiss, because the editor holds a draft.
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: ColoredBox(
        color: theme.scrim,
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: kTodoEditorWidth.clamp(0, constraints.maxWidth - 32),
                maxHeight: (constraints.maxHeight - 32).clamp(
                  0,
                  double.infinity,
                ),
              ),
              // A scope of its own, so Tab cycles through the editor's
              // fields and never leaves for the board's search behind the
              // scrim.
              child: FocusScope(
                child: _TodoEditor(
                  store: store,
                  existing: existing,
                  column: existing?.column ?? request.column!,
                  onDone: onDone,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of the checklist as the editor holds it until Save.
class _DraftLine {
  _DraftLine(String text, {this.done = false})
    : text = TextEditingController(text: text);

  final TextEditingController text;
  bool done;

  /// The row's key for the life of the draft. A [MoonswingTextField] seeds
  /// itself once, so a row keyed by its index would keep the old text when a
  /// line above it is removed or a line is dragged past it.
  final Key key = UniqueKey();
}

/// The form behind a card: title, body, checklist, column, due date and
/// repetition, and the card's history of moves. Nothing is written until
/// Save.
class _TodoEditor extends StatefulWidget {
  const _TodoEditor({
    required this.store,
    required this.existing,
    required this.column,
    required this.onDone,
  });

  final TodoStore store;
  final TodoItem? existing;
  final TodoColumn column;
  final VoidCallback onDone;

  @override
  State<_TodoEditor> createState() => _TodoEditorState();
}

class _TodoEditorState extends State<_TodoEditor> {
  late final TextEditingController _title = TextEditingController(
    text: widget.existing?.title ?? '',
  );

  /// The body as the card had it, split: the description goes in the field,
  /// the checklist in the list under it, and Save puts them back together.
  late final TodoBody _parsed = parseTodoBody(widget.existing?.body ?? '');
  late final TextEditingController _body = TextEditingController(
    text: _parsed.description,
  );
  late final TextEditingController _due = TextEditingController(
    text: switch (widget.existing?.due) {
      final due? => formatDate(due),
      null => '',
    },
  );
  late final TextEditingController _every = TextEditingController(
    text: '${widget.existing?.recurrence?.every ?? 1}',
  );
  late final TextEditingController _start = TextEditingController(
    text: formatDate(
      widget.existing?.recurrence?.start ?? dateOnly(widget.store.now),
    ),
  );

  /// The title's, focused as the editor opens. Asked for explicitly, because
  /// `autofocus` only takes focus in a scope where nothing has it, and the
  /// board's search field already does.
  final FocusNode _titleFocus = FocusNode(debugLabel: 'todo title');
  late TodoColumn _column = widget.column;
  late bool _repeats = widget.existing?.recurrence != null;
  late RecurrenceUnit _unit =
      widget.existing?.recurrence?.unit ?? RecurrenceUnit.weeks;

  late final List<_DraftLine> _lines = [
    for (final line in _parsed.checklist)
      _DraftLine(line.text, done: line.done),
  ];

  @override
  void initState() {
    super.initState();
    // Every field the rest of the form reads back: the due date's clear
    // button off the due date, the Save button and the next-copy line off all three,
    // and the checklist's bar off its lines.
    for (final controller in [
      _due,
      _every,
      _start,
      for (final line in _lines) line.text,
    ]) {
      controller.addListener(_onDraftChanged);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _titleFocus.requestFocus();
    });
  }

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _body,
      _due,
      _every,
      _start,
      for (final line in _lines) line.text,
    ]) {
      c.dispose();
    }
    _titleFocus.dispose();
    super.dispose();
  }

  void _addLine(String text) {
    final line = _DraftLine(text)..text.addListener(_onDraftChanged);
    setState(() => _lines.add(line));
  }

  void _removeLine(int index) {
    final line = _lines[index];
    line.text.removeListener(_onDraftChanged);
    setState(() => _lines.removeAt(index));
    // After the frame that takes its field away, which still holds it until
    // then.
    WidgetsBinding.instance.addPostFrameCallback((_) => line.text.dispose());
  }

  void _reorderLines(int from, int to) {
    final next = reorderedList(_lines, from, to);
    setState(() => _lines.setAll(0, next));
  }

  /// The checklist as Save would write it: blank lines dropped, text trimmed.
  List<TodoCheckItem> _draftChecklist() => [
    for (final line in _lines)
      if (line.text.text.trim() case final text when text.isNotEmpty)
        TodoCheckItem(text: text, done: line.done),
  ];

  /// The body Save writes: the description with the checklist after it.
  ///
  /// Neither touched, it is the body exactly as it was, so steps another
  /// client put among the text stay where they were put rather than being
  /// gathered at the end by an edit to the due date.
  String _draftBody() {
    final description = _body.text.trimRight();
    final checklist = _draftChecklist();
    final existing = widget.existing;
    if (existing != null &&
        description == _parsed.description &&
        listEquals(checklist, _parsed.checklist)) {
      return existing.body;
    }
    return composeTodoBody(description, checklist);
  }

  /// The draft as the store would take it, or why it cannot be taken.
  ({String? error, DateTime? due, TodoRecurrence? recurrence}) _validate() {
    DateTime? due;
    if (_due.text.trim().isNotEmpty) {
      due = parseDate(_due.text);
      if (due == null) {
        return (
          error: 'The due date is not a date. Write it as YYYY-MM-DD.',
          due: null,
          recurrence: null,
        );
      }
    }
    if (!_repeats) return (error: null, due: due, recurrence: null);
    final every = int.tryParse(_every.text.trim());
    if (every == null || every < 1 || every > kMaxRecurrenceInterval) {
      return (
        error: 'Repeat every 1 to $kMaxRecurrenceInterval ${_unit.plural}.',
        due: due,
        recurrence: null,
      );
    }
    final start = parseDate(_start.text);
    if (start == null) {
      return (
        error:
            'The first scheduled day is not a date. Write it as '
            'YYYY-MM-DD.',
        due: due,
        recurrence: null,
      );
    }
    final previous = widget.existing?.recurrence;
    final today = dateOnly(widget.store.now);
    final unchanged =
        previous != null &&
        previous.every == every &&
        previous.unit == _unit &&
        previous.start == start;
    return (
      error: null,
      due: due,
      // An untouched rule keeps its record of the last copy. A new or changed
      // one counts from today: the card being edited stands for today, so the
      // first copy is the next scheduled day after it.
      recurrence: TodoRecurrence(
        every: every,
        unit: _unit,
        start: start,
        since: unchanged ? previous.since : today,
      ),
    );
  }

  void _save() {
    final draft = _validate();
    if (draft.error != null) return;
    final existing = widget.existing;
    if (existing == null) {
      widget.store.add(
        _column,
        title: _title.text.trim(),
        body: _draftBody(),
        due: draft.due,
        recurrence: draft.recurrence,
      );
    } else {
      widget.store.update(
        existing.id,
        title: _title.text.trim(),
        body: _draftBody(),
        column: _column,
        due: draft.due,
        recurrence: draft.recurrence,
      );
    }
    widget.onDone();
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final confirmed = await _confirmDelete(context, existing);
    if (!confirmed || !mounted) return;
    widget.store.delete(existing.id);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final existing = widget.existing;
    final draft = _validate();
    final today = dateOnly(widget.store.now);
    final parsedDue = parseDate(_due.text);
    return Container(
      decoration: BoxDecoration(
        color: theme.opaqueFill,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
        border: Border.all(color: theme.accent),
        boxShadow: [BoxShadow(color: theme.popupShadowColor, blurRadius: 24)],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              existing == null ? 'New item' : 'Edit item',
              style: TextStyle(
                fontSize: MoonswingFontSizes.title,
                fontWeight: FontWeight.w600,
                color: theme.popupForeground,
              ),
            ),
            const SizedBox(height: 14),
            const _Label('Title'),
            MoonswingTextField(
              controller: _title,
              focusNode: _titleFocus,
              hint: 'What needs doing',
              onChanged: (_) {},
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 12),
            const _Label('Details'),
            MoonswingTextField(
              controller: _body,
              hint: 'Notes, links, anything else',
              maxLines: 8,
              minLines: 4,
              onChanged: (_) {},
            ),
            const SizedBox(height: 12),
            const _Label('Checklist'),
            if (_draftChecklist() case final checklist
                when checklist.isNotEmpty) ...[
              _ChecklistBar(checklist: checklist, large: true),
              const SizedBox(height: 8),
            ],
            MoonswingList(
              itemCount: _lines.length,
              itemKey: (i) => _lines[i].key,
              // Each row is a text field, so a drag inside one selects text;
              // the grip moves the line.
              handleOnly: true,
              numbered: false,
              onReorder: _reorderLines,
              onRemove: _removeLine,
              removeTooltip: 'Remove this step',
              itemBuilder: (context, i) => Row(
                children: [
                  _CheckBox(
                    done: _lines[i].done,
                    onTap: () =>
                        setState(() => _lines[i].done = !_lines[i].done),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: MoonswingTextField(
                      controller: _lines[i].text,
                      hint: 'A step',
                      onChanged: (_) {},
                    ),
                  ),
                ],
              ),
              adder: MoonswingListAddField(
                label: 'Add a step',
                hint: 'Checklist Item',
                onSubmitted: _addLine,
              ),
            ),
            const SizedBox(height: 12),
            const _Label('Column'),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 200,
                child: MoonswingDropdown<TodoColumn>(
                  items: [
                    for (final column in TodoColumn.values)
                      MoonswingDropdownItem(value: column, label: column.label),
                  ],
                  selected: _column,
                  onSelected: (column) => setState(() => _column = column),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const _Label('Due'),
            Row(
              children: [
                SizedBox(
                  width: 140,
                  child: MoonswingTextField(
                    controller: _due,
                    hint: 'YYYY-MM-DD',
                    onChanged: (_) {},
                  ),
                ),
                const SizedBox(width: 4),
                MoonswingDatePickerButton(
                  selected: parsedDue,
                  today: today,
                  tooltip: 'Pick the due date',
                  onPicked: (day) => _due.text = formatDate(day),
                ),
                MoonswingIconButton(
                  icon: MoonswingGlyph.close,
                  enabled: _due.text.isNotEmpty,
                  tooltip: 'Clear the due date',
                  onTap: () => _due.text = '',
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: _Label('Repeats', bottom: 0)),
                MoonswingToggle(
                  value: _repeats,
                  onChanged: (value) => setState(() => _repeats = value),
                ),
              ],
            ),
            if (_repeats) ...[
              const SizedBox(height: 10),
              // A Wrap, so a narrow editor puts the start date on a line of
              // its own rather than overflowing.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Every'),
                  SizedBox(
                    width: 64,
                    child: MoonswingTextField(
                      controller: _every,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      onChanged: (_) {},
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: MoonswingDropdown<RecurrenceUnit>(
                      items: [
                        for (final unit in RecurrenceUnit.values)
                          MoonswingDropdownItem(
                            value: unit,
                            label: unit.plural,
                          ),
                      ],
                      selected: _unit,
                      onSelected: (unit) => setState(() => _unit = unit),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('starting'),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 130,
                        child: MoonswingTextField(
                          controller: _start,
                          hint: 'YYYY-MM-DD',
                          onChanged: (_) {},
                        ),
                      ),
                      const SizedBox(width: 4),
                      MoonswingDatePickerButton(
                        selected: parseDate(_start.text),
                        today: today,
                        tooltip: 'Pick the first scheduled day',
                        onPicked: (day) => _start.text = formatDate(day),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                switch (draft.recurrence) {
                  final rule? =>
                    'A copy of this item is added to Todo on each scheduled '
                        'day, due that day. The next one is on '
                        '${describeDueDate(rule.next, today)}.',
                  null => '',
                },
                style: TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  color: theme.popupForeground.withValues(alpha: 0.6),
                ),
              ),
            ],
            if (existing != null) ...[
              const SizedBox(height: 16),
              const _Label('History'),
              for (final move in existing.history.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          move.from == null
                              ? 'Created in ${move.to.label}'
                              : '${move.from!.label} → ${move.to.label}',
                          style: const TextStyle(
                            fontSize: MoonswingFontSizes.secondary,
                          ),
                        ),
                      ),
                      Text(
                        formatMoment(move.at),
                        style: TextStyle(
                          fontSize: MoonswingFontSizes.secondary,
                          color: theme.popupForeground.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (draft.error != null) ...[
              const SizedBox(height: 12),
              Text(
                draft.error!,
                style: const TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  color: kMoonswingErrorColor,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                if (existing != null)
                  SizedBox(
                    width: 90,
                    child: MoonswingActionButton(
                      label: 'Delete',
                      destructive: true,
                      onTap: _delete,
                    ),
                  ),
                const Spacer(),
                SizedBox(
                  width: 90,
                  child: MoonswingActionButton(
                    label: 'Cancel',
                    onTap: widget.onDone,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: MoonswingActionButton(
                    label: 'Save',
                    primary: true,
                    enabled: draft.error == null && widget.store.editable,
                    onTap: _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.bottom = 6});

  final String text;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Text(
        text,
        style: TextStyle(
          fontSize: MoonswingFontSizes.secondary,
          fontWeight: FontWeight.w600,
          color: theme.popupForeground.withValues(alpha: 0.75),
        ),
      ),
    );
  }
}
