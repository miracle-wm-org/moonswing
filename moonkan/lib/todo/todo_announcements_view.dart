// The announcements: the board's standup summaries, as a page of their own
// beside the board. Every summary taken so far, to pick from, copy again and
// edit — a summary is a starting point, and whatever else is worth saying at
// the standup is typed into it — and the button that takes a new one (opening
// the page does not: looking back at yesterday's must not start today's).

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonkan/todo/todo_link_menu.dart';
import 'package:moonkan/todo/todo_links.dart';
import 'package:moonkan/todo/todo_search.dart';
import 'package:moonkan/todo/todo_selectable.dart';
import 'package:moonkan/todo/todo_standup.dart';
import 'package:moonkan/todo/todo_store.dart';

/// The width of the list of summaries down the page's left side.
const double kTodoStandupListWidth = 210;

/// The height of one row in that list.
const double kTodoStandupRowHeight = 44;

/// The announcements page: [TodoStore.standups], newest first, the one picked
/// shown beside the list. A new summary is taken only from the page's own
/// "New summary" button; "Edit" turns the one shown into a text box, kept on
/// Save ([TodoStore.editStandup]) and dropped on Cancel or Escape.
///
/// Listens to [store], which says so when the other process — the shell, or
/// Moonkan — has taken or edited one.
class TodoAnnouncementsView extends StatefulWidget {
  const TodoAnnouncementsView({
    super.key,
    required this.store,
    required this.onOpenLink,
    this.onLinkMenu,
    this.copy,
  });

  final TodoStore store;

  /// What a click on a link in a summary does with its address.
  final ValueChanged<String> onOpenLink;

  /// What a right click on a link in a summary opens: the board's menu, which
  /// offers to copy the address. Null, and a right click there does nothing.
  final TodoLinkMenuCallback? onLinkMenu;

  /// How a copy of the selected text copies: the host's by default; a test
  /// records instead of forking `wl-copy`.
  final Future<MoonswingCopyResult> Function(String text)? copy;

  @override
  State<TodoAnnouncementsView> createState() => _TodoAnnouncementsViewState();
}

class _TodoAnnouncementsViewState extends State<TodoAnnouncementsView> {
  /// The summary picked, or null for the latest. Held as the summary rather
  /// than an index, so one taken in the other process does not move the
  /// pick to a different summary under the pointer.
  StandupSummary? _picked;

  /// Why the last copy or save did not land, or null. A copy that did says
  /// nothing: the user pressed Ctrl+C and will paste.
  String? _error;

  /// The summary being edited, or null.
  StandupSummary? _editing;
  final TextEditingController _draft = TextEditingController();
  final FocusNode _draftFocus = FocusNode(debugLabel: 'announcement editor');

  @override
  void dispose() {
    _draft.dispose();
    _draftFocus.dispose();
    super.dispose();
  }

  static bool _same(StandupSummary a, StandupSummary b) =>
      a.seq != null || b.seq != null ? a.seq == b.seq : identical(a, b);

  /// Where [summary] now is in [summaries], or -1.
  static int _indexOf(List<StandupSummary> summaries, StandupSummary summary) =>
      summaries.indexWhere((s) => _same(s, summary));

  /// The index shown: the pick, while it is still kept, else the latest.
  int _selectedIn(List<StandupSummary> summaries) {
    final picked = _picked;
    if (picked == null) return 0;
    final at = _indexOf(summaries, picked);
    return at < 0 ? 0 : at;
  }

  void _select(List<StandupSummary> summaries, int index) {
    if (_editing != null) return;
    setState(() {
      _picked = index == 0 ? null : summaries[index];
      _error = null;
    });
  }

  Future<void> _copy(String text) async {
    final host = MoonswingHost.of(context);
    final result = await (widget.copy ?? host.copyText)(text);
    if (!mounted) return;
    setState(() {
      _error = switch (result) {
        MoonswingCopyResult.copied => null,
        MoonswingCopyResult.unavailable =>
          'Install ${host.copyToolPackage} to copy it.',
        MoonswingCopyResult.failed =>
          '${host.copyToolCommand} could not copy it.',
      };
    });
  }

  void _generate() {
    if (widget.store.takeStandup() == null) return;
    setState(() {
      _picked = null;
      _error = null;
    });
  }

  void _startEditing(StandupSummary summary) {
    final text = standupReportBody(summary.report);
    setState(() {
      _editing = summary;
      _error = null;
      _draft.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    // The field is built this frame; it can take the keyboard after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing != null) _draftFocus.requestFocus();
    });
  }

  void _cancelEditing() {
    if (_editing == null) return;
    setState(() => _editing = null);
  }

  void _save() {
    final editing = _editing;
    if (editing == null) return;
    final saved = widget.store.editStandup(editing, _draft.text.trimRight());
    setState(() {
      if (saved == null) {
        _error = 'It could not be saved: the summary is no longer kept.';
        return;
      }
      _editing = null;
      _picked = _picked == null ? null : saved;
    });
  }

  /// Escape gives the edit up and Ctrl+S or Ctrl+Enter keeps it — handled, so
  /// the board around the page, which goes back to the columns on Escape,
  /// never hears one the editor answered.
  KeyEventResult _onEditorKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _cancelEditing();
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isControlPressed &&
        (key == LogicalKeyboardKey.keyS || key == LogicalKeyboardKey.enter)) {
      _save();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final store = widget.store;
    final summaries = store.standups;
    final selected = _selectedIn(summaries);
    final shown = summaries.isEmpty ? null : summaries[selected];
    final editing = _editing;
    final editable = store.editable;
    final actions = editing != null
        ? [
            SizedBox(
              width: 90,
              child: MoonswingActionButton(
                label: 'Cancel',
                onTap: _cancelEditing,
              ),
            ),
            SizedBox(
              width: 90,
              child: MoonswingActionButton(
                label: 'Save',
                primary: true,
                onTap: _save,
              ),
            ),
          ]
        : [
            SizedBox(
              width: 90,
              child: MoonswingActionButton(
                label: 'Edit',
                icon: MoonswingGlyph.edit,
                enabled: editable && shown != null,
                onTap: () {
                  if (shown != null) _startEditing(shown);
                },
              ),
            ),
            SizedBox(
              width: 130,
              child: MoonswingActionButton(
                label: 'New summary',
                primary: true,
                enabled: editable,
                onTap: _generate,
              ),
            ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoonswingPageHeader(
          title: 'Announcements',
          subtitle:
              'Standup summaries of what was finished, started and still to '
              'do. Edit one to add anything else worth saying.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, action) in actions.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                action,
              ],
            ],
          ),
        ),
        Expanded(
          child: MoonswingPageColumn(
            padding: kMoonswingPagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?) ...[
                  Text(
                    error,
                    style: TextStyle(
                      fontSize: MoonswingFontSizes.secondary,
                      color: kMoonswingErrorColor,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Expanded(
                  child: summaries.isEmpty
                      ? Align(
                          alignment: Alignment.topCenter,
                          child: _ReportBox(
                            summary: null,
                            onOpenLink: widget.onOpenLink,
                            onLinkMenu: widget.onLinkMenu,
                            onCopy: _copy,
                          ),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: kTodoStandupListWidth,
                              child: _SummaryList(
                                summaries: summaries,
                                selected: selected,
                                locked: editing != null,
                                now: store.now,
                                onSelect: (index) => _select(summaries, index),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: editing != null
                                  ? _ReportEditor(
                                      controller: _draft,
                                      focusNode: _draftFocus,
                                      onKey: _onEditorKey,
                                    )
                                  : _ReportBox(
                                      summary: shown,
                                      onOpenLink: widget.onOpenLink,
                                      onLinkMenu: widget.onLinkMenu,
                                      onCopy: _copy,
                                    ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Every kept summary, newest first, one fixed-height row each. [locked]
/// while one is being edited: picking another would leave the edit behind.
class _SummaryList extends StatelessWidget {
  const _SummaryList({
    required this.summaries,
    required this.selected,
    required this.locked,
    required this.now,
    required this.onSelect,
  });

  final List<StandupSummary> summaries;
  final int selected;
  final bool locked;
  final DateTime now;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.popupBackground,
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        border: Border.all(color: theme.divider),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemExtent: kTodoStandupRowHeight,
          scrollCacheExtent: const ScrollCacheExtent.pixels(
            kTodoStandupRowHeight * 10,
          ),
          itemCount: summaries.length,
          itemBuilder: (context, index) => RepaintBoundary(
            child: _SummaryRow(
              label: _labelOf(summaries[index], now),
              latest: index == 0,
              selected: index == selected,
              enabled: !locked || index == selected,
              onTap: () => onSelect(index),
            ),
          ),
        ),
      ),
    );
  }

  static String _labelOf(StandupSummary summary, DateTime now) {
    final moment = describeStandupMoment(summary.takenAt, now: now);
    return '${moment[0].toUpperCase()}${moment.substring(1)}';
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.latest,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool latest;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final alpha = enabled ? 1.0 : 0.4;
    return MoonswingHoverRegion(
      enabled: enabled,
      onTap: enabled ? onTap : null,
      builder: (context, hovered) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: selected
              ? theme.accent.withValues(alpha: 0.18)
              : hovered && enabled
              ? theme.surfaceHover
              : const Color(0x00000000),
          borderRadius: BorderRadius.circular(MoonswingRadii.control),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  color: theme.popupForeground.withValues(alpha: alpha),
                ),
              ),
            ),
            if (latest)
              Text(
                'Latest',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.caption,
                  color: theme.accentText.withValues(alpha: alpha),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The summary shown, as a text box to type into.
class _ReportEditor extends StatelessWidget {
  const _ReportEditor({
    required this.controller,
    required this.focusNode,
    required this.onKey,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKey;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          onKeyEvent: onKey,
          child: MoonswingTextField(
            controller: controller,
            focusNode: focusNode,
            hint: 'What to announce',
            minLines: 12,
            maxLines: 24,
            onChanged: (_) {},
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Ctrl+S saves; Escape gives the edit up.',
          style: TextStyle(
            fontSize: MoonswingFontSizes.caption,
            color: theme.popupForeground.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}

/// The text of the summary on show, scrollable, and selectable in place: a drag
/// or a double click selects, Ctrl+A selects it all, and Ctrl+C copies what is
/// selected. A web address in it is a link, and clicking it opens it; a link
/// the host draws as a chip (a GitHub issue or pull request) is that chip, as
/// it is on a card.
class _ReportBox extends StatelessWidget {
  const _ReportBox({
    required this.summary,
    required this.onOpenLink,
    required this.onLinkMenu,
    required this.onCopy,
  });

  final StandupSummary? summary;
  final ValueChanged<String> onOpenLink;
  final TodoLinkMenuCallback? onLinkMenu;
  final ValueChanged<String> onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final summary = this.summary;
    return Container(
      decoration: BoxDecoration(
        color: theme.popupBackground,
        borderRadius: BorderRadius.circular(MoonswingRadii.control),
        border: Border.all(color: theme.divider),
      ),
      child: SingleChildScrollView(
        // Keyed on the summary, so picking another starts at its top with
        // nothing selected.
        key: ObjectKey(summary),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: summary == null
            ? Text(
                'No summaries yet. "New summary" takes one of what was '
                'finished, started and still to do.',
                style: TextStyle(
                  fontSize: MoonswingFontSizes.body,
                  height: 1.4,
                  color: theme.popupForeground.withValues(alpha: 0.6),
                ),
              )
            : _SelectableReport(
                text: standupReportBody(summary.report),
                onOpenLink: onOpenLink,
                onLinkMenu: onLinkMenu,
                onCopy: onCopy,
              ),
      ),
    );
  }
}

/// [text] in a [TodoSelectable], with its links underlined and live, or
/// drawn as the host's chips where it has them.
class _SelectableReport extends StatefulWidget {
  const _SelectableReport({
    required this.text,
    required this.onOpenLink,
    required this.onLinkMenu,
    required this.onCopy,
  });

  final String text;
  final ValueChanged<String> onOpenLink;
  final TodoLinkMenuCallback? onLinkMenu;
  final ValueChanged<String> onCopy;

  @override
  State<_SelectableReport> createState() => _SelectableReportState();
}

class _SelectableReportState extends State<_SelectableReport> {
  /// One recognizer per address, kept across builds and disposed once the
  /// address is gone, since a [TextSpan] does not own its recognizer.
  final Map<String, TodoLinkRecognizer> _recognizers = {};

  TodoLinkRecognizer _recognizerFor(TodoLink link) => _recognizers.putIfAbsent(
    link.url,
    () =>
        TodoLinkRecognizer(link.url)..onTap = () => widget.onOpenLink(link.url),
  );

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
    final links = findLinks(widget.text);
    _forgetAllBut(links);
    // Listened to only where a link is one it draws, as a card does: an
    // account coming or going changes nothing else here.
    final linkChips = MoonswingHost.of(context).linkChips(context);
    if (linkChips == null || !links.any((l) => linkChips.handles(l.url))) {
      return _report(context, links, null);
    }
    return ListenableBuilder(
      listenable: linkChips,
      builder: (context, _) => _report(context, links, linkChips),
    );
  }

  Widget _report(
    BuildContext context,
    List<TodoLink> links,
    MoonswingLinkChips? linkChips,
  ) {
    final theme = MoonswingStyle.of(context);
    final chips = linkChips != null && linkChips.enabled ? linkChips : null;
    const size = MoonswingFontSizes.body;
    final selectable = TodoSelectable(
      debugLabel: 'standup summary',
      onCopy: widget.onCopy,
      child: Text.rich(
        TextSpan(
          children: highlightMatchesWithChips(
            widget.text,
            const [],
            hit: const TextStyle(),
            links: links,
            link: TextStyle(
              color: theme.accent,
              decoration: TextDecoration.underline,
              decorationColor: theme.accent,
            ),
            recognizerFor: _recognizerFor,
            chipFor: (link, matched) {
              if (chips == null || !chips.handles(link.url)) return null;
              return markTodoLinkChip(
                chips.chip(
                  link.url,
                  highlighted: false,
                  fontSize: size,
                  onOpen: () => widget.onOpenLink(link.url),
                ),
                link.url,
              );
            },
          ),
        ),
        style: TextStyle(
          fontSize: size,
          height: 1.4,
          color: theme.popupForeground,
        ),
      ),
    );
    final onLinkMenu = widget.onLinkMenu;
    if (onLinkMenu == null) return selectable;
    // Heard as the button goes down, around the region, which claims a
    // right click inside itself (see [TodoSelectable]); a right click off
    // any link opens nothing, as before.
    return Listener(
      onPointerDown: (event) {
        if (event.buttons != kSecondaryMouseButton) return;
        final url = todoLinkAt(context, event.position);
        if (url != null) onLinkMenu(url, event.position, widget.onCopy);
      },
      child: selectable,
    );
  }
}
