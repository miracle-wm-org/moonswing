// The folder itself: its entries as tiles or as rows, or why there are none.
//
// Both forms are lazy builders over fixed extents — a home directory is a few
// dozen entries and `node_modules` is forty thousand, and only one of those
// may cost a frame. The extents are arithmetic, so the keyboard can bring an
// entry into view without anything having been laid out there.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_kind.dart';
import 'package:moonfile/files/paths.dart';
import 'package:moonfile/files/prefs.dart';

/// The room round the entries.
const double kBrowserContentPadding = 12;

/// The narrowest a tile is drawn; the grid fits as many as will go and
/// shares what is left among them.
const double kBrowserTileMinWidth = 112;
const double kBrowserTileGap = 4;

/// A tile's picture: a thumbnail, or the icon of what it is.
const double kBrowserTileIconBox = 56;

const double kBrowserRowHeight = 30;
const double kBrowserListHeaderHeight = 28;

/// Below this the list drops its last column rather than squeeze the name.
const double kBrowserListWideAt = 520;

/// How far a press on an entry is pulled before it is a drag out of the
/// window: GTK's own threshold, well inside the slop a tap forgives, so a
/// click that wobbles is still a click.
const double kBrowserDragSlop = 8;

/// How much bigger than the shell's own the theme draws its text, never
/// less than 1: the extents below grow with the type and do not shrink
/// under it.
double browserTextScale(BuildContext context) => math.max(
  1,
  MediaQuery.textScalerOf(context).scale(MoonswingFontSizes.body) /
      MoonswingFontSizes.body,
);

double browserRowExtent(double scale) =>
    (kBrowserRowHeight * scale).roundToDouble();

/// A tile: its picture over two lines of name.
double browserTileExtent(double scale) =>
    (8 + kBrowserTileIconBox + 6 + 34 * scale + 8).roundToDouble();

int browserColumnsFor(double width) => math.max(
  1,
  ((width - 2 * kBrowserContentPadding + kBrowserTileGap) /
          (kBrowserTileMinWidth + kBrowserTileGap))
      .floor(),
);

class BrowserContent extends StatefulWidget {
  const BrowserContent({
    super.key,
    required this.controller,
    required this.onPressed,
    required this.onActivate,
    required this.onMenu,
    required this.emptyHint,
    this.onSearchEverywhere,
  });

  final FileBrowserController controller;

  /// Any press in the pane, which is when the browser takes the keyboard
  /// back from a field.
  final VoidCallback onPressed;

  /// A double click on [entry].
  final ValueChanged<FileEntry> onActivate;

  /// A right click, on [entry] or on the folder's own background, at a
  /// global position.
  final void Function(FileEntry? entry, Offset at) onMenu;

  /// What an empty folder says.
  final String emptyHint;

  /// Takes a search of this folder that found nothing to the whole disk.
  /// Null offers no such thing.
  final VoidCallback? onSearchEverywhere;

  @override
  State<BrowserContent> createState() => BrowserContentState();
}

class BrowserContentState extends State<BrowserContent> {
  final ScrollController _scroll = ScrollController();
  late Listenable _listenable;

  double _scale = 1;
  bool _list = false;

  /// The last press on an entry, for telling a double click.
  String? _pressedPath;
  final Stopwatch _sincePress = Stopwatch();

  static const Duration _doubleClick = Duration(milliseconds: 400);

  /// A press on one of several selected entries, which keeps them all
  /// selected until it turns out to be a click and not the start of a drag.
  String? _collapseOnTap;

  /// The press a drag out of the window might start from.
  FileEntry? _pulled;
  int _pullPointer = -1;
  Offset _pullFrom = Offset.zero;

  FileBrowserController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge([_controller, _controller.clipboard]);
  }

  @override
  void didUpdateWidget(BrowserContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _listenable = Listenable.merge([_controller, _controller.clipboard]);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// How many entries Page Up and Page Down move by.
  int get pageSize {
    if (!_scroll.hasClients) return 10;
    final rows = math.max(
      1,
      (_scroll.position.viewportDimension / _rowStride).floor() - 1,
    );
    return _list ? rows : rows * _controller.columns;
  }

  double get _rowStride => _list
      ? browserRowExtent(_scale)
      : browserTileExtent(_scale) + kBrowserTileGap;

  /// Scrolls just far enough that [entry] is in view.
  void reveal(FileEntry entry) {
    if (!_scroll.hasClients) return;
    final index = _controller.visible.indexWhere((e) => e.path == entry.path);
    if (index < 0) return;
    final row = _list ? index : index ~/ math.max(1, _controller.columns);
    final extent = _list ? browserRowExtent(_scale) : browserTileExtent(_scale);
    final top = (_list ? 0 : kBrowserContentPadding) + row * _rowStride;
    final position = _scroll.position;
    final offset = position.pixels;
    final view = position.viewportDimension;
    double? target;
    if (top < offset) {
      target = top - (_list ? 0 : kBrowserContentPadding);
    } else if (top + extent > offset + view) {
      target = top + extent - view + kBrowserContentPadding;
    }
    if (target == null) return;
    _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
  }

  void _press(FileEntry entry) {
    widget.onPressed();
    final keys = HardwareKeyboardState.read();
    final again =
        _pressedPath == entry.path &&
        _sincePress.isRunning &&
        _sincePress.elapsed <= _doubleClick &&
        !keys.control &&
        !keys.shift;
    if (again) {
      _pressedPath = null;
      _sincePress.stop();
      widget.onActivate(entry);
      return;
    }
    _pressedPath = entry.path;
    _sincePress
      ..reset()
      ..start();
    final selection = _controller.selection;
    if (!keys.control &&
        !keys.shift &&
        selection.length > 1 &&
        selection.contains(entry.path)) {
      // One of several: pressing it may be the start of dragging them all,
      // so they stay selected until the press is let go where it was made.
      _collapseOnTap = entry.path;
      return;
    }
    _collapseOnTap = null;
    _controller.click(entry, toggle: keys.control, range: keys.shift);
  }

  /// The press on [entry] was a click: let go without having been pulled.
  void _tapped(FileEntry entry) {
    if (_collapseOnTap != entry.path) return;
    _collapseOnTap = null;
    _controller.click(entry);
  }

  void _pointerDown(FileEntry entry, PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) {
      _pulled = null;
      return;
    }
    _pulled = entry;
    _pullPointer = event.pointer;
    _pullFrom = event.position;
  }

  /// Raw pointer movement, not a recognizer: a pan in the arena would hold
  /// every entry's tap-down back until it had lost. Past the slop the tap
  /// has not yet given up, but the drag is GTK's from here and the engine
  /// cancels the press the tap was watching.
  void _pointerMove(PointerMoveEvent event) {
    final entry = _pulled;
    if (entry == null || event.pointer != _pullPointer) return;
    if ((event.position - _pullFrom).distance < kBrowserDragSlop) return;
    // One pull a press, whether or not it became a drag.
    _pulled = null;
    if (_controller.dragOut(entry)) _collapseOnTap = null;
  }

  void _pointerEnd(PointerEvent event) {
    if (event.pointer == _pullPointer) _pulled = null;
  }

  void _menu(FileEntry? entry, Offset at) {
    widget.onPressed();
    if (entry != null && !_controller.selection.contains(entry.path)) {
      _controller.click(entry);
    }
    widget.onMenu(entry, at);
  }

  @override
  Widget build(BuildContext context) {
    _scale = browserTextScale(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // On release, which only the arena's winner sees: a press on an entry
      // is the entry's, and never also this.
      onTap: () {
        widget.onPressed();
        _controller.selection.clear();
      },
      onSecondaryTapUp: (details) => _menu(null, details.globalPosition),
      child: ListenableBuilder(
        listenable: _listenable,
        builder: (context, _) => _build(context),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final controller = _controller;
    // What a search found is always a list: a tile has no room to say which
    // folder a name was found in, and two results can share a name.
    _list = controller.viewMode == FileViewMode.list || controller.inSearch;
    final entries = controller.visible;
    if (controller.error case final error?) {
      return _Centred(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: MoonswingBanner(
            title: 'This folder could not be opened',
            message: error,
            action: MoonswingActionButton(
              label: 'Retry',
              compact: true,
              onTap: controller.refresh,
            ),
          ),
        ),
      );
    }
    if (entries.isEmpty) {
      if (controller.loading) {
        return const _Centred(child: MoonswingLoadingIndicator(size: 20));
      }
      if (controller.inSearch) {
        return _Centred(
          child: _EmptyHint(
            controller.query.trim().isEmpty
                ? 'Type a name to look for it in every folder.'
                : 'Nothing called “${controller.query}” was found.'
                      '${controller.showHidden ? '' : ' Hidden files were '
                                'not searched; Ctrl+H shows them.'}',
          ),
        );
      }
      final search = widget.onSearchEverywhere;
      return _Centred(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _EmptyHint(
              controller.query.isNotEmpty
                  ? 'Nothing here matches “${controller.query}”.'
                  : widget.emptyHint,
            ),
            if (controller.query.isNotEmpty && search != null) ...[
              const SizedBox(height: 12),
              MoonswingActionButton(
                label: 'Search everywhere',
                icon: MoonswingGlyph.search,
                compact: true,
                onTap: search,
              ),
            ],
          ],
        ),
      );
    }
    final cut = controller.clipboard.cutPaths;
    final now = DateTime.now();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_list) {
          controller.columns = 1;
          return _buildList(context, entries, cut, now, constraints.maxWidth);
        }
        final columns = browserColumnsFor(constraints.maxWidth);
        controller.columns = columns;
        return GridView.builder(
          controller: _scroll,
          padding: const EdgeInsets.all(kBrowserContentPadding),
          scrollCacheExtent: const ScrollCacheExtent.pixels(300),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: browserTileExtent(_scale),
            crossAxisSpacing: kBrowserTileGap,
            mainAxisSpacing: kBrowserTileGap,
          ),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return _EntryFrame(
              key: ValueKey(entry.path),
              entry: entry,
              selection: controller.selection,
              radius: MoonswingRadii.card,
              onPress: () => _press(entry),
              onTap: () => _tapped(entry),
              onMenu: (at) => _menu(entry, at),
              onPointerDown: (event) => _pointerDown(entry, event),
              onPointerMove: _pointerMove,
              onPointerEnd: _pointerEnd,
              child: _TileBody(entry: entry, dimmed: cut.contains(entry.path)),
            );
          },
        );
      },
    );
  }

  Widget _buildList(
    BuildContext context,
    List<FileEntry> entries,
    Set<String> cut,
    DateTime now,
    double width,
  ) {
    final controller = _controller;
    final wide = width >= kBrowserListWideAt;
    final trash = controller.inTrash;
    final search = controller.inSearch;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ListHeader(
          // In the order a search ranks them, no column is the one sorted
          // by.
          sort: controller.sortedByRelevance ? null : controller.sort,
          wide: wide,
          trash: trash,
          search: search,
          onSort: (key) => controller.sort = controller.sortedByRelevance
              ? FileSort.by(key)
              : controller.sort.toggled(key),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.only(bottom: kBrowserContentPadding),
            scrollCacheExtent: const ScrollCacheExtent.pixels(300),
            itemExtent: browserRowExtent(_scale),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _EntryFrame(
                key: ValueKey(entry.path),
                entry: entry,
                selection: controller.selection,
                radius: 0,
                onPress: () => _press(entry),
                onTap: () => _tapped(entry),
                onMenu: (at) => _menu(entry, at),
                onPointerDown: (event) => _pointerDown(entry, event),
                onPointerMove: _pointerMove,
                onPointerEnd: _pointerEnd,
                child: _RowBody(
                  entry: entry,
                  dimmed: cut.contains(entry.path),
                  wide: wide,
                  trash: trash,
                  search: search,
                  home: controller.home,
                  now: now,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Which modifiers are down, read at the press they qualify.
class HardwareKeyboardState {
  const HardwareKeyboardState({required this.control, required this.shift});

  factory HardwareKeyboardState.read() => HardwareKeyboardState(
    control: HardwareKeyboard.instance.isControlPressed,
    shift: HardwareKeyboard.instance.isShiftPressed,
  );

  final bool control;
  final bool shift;
}

class _Centred extends StatelessWidget {
  const _Centred({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(24), child: child),
  );
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: MoonswingFontSizes.body,
        fontFamily: style.fontFamily,
        color: style.popupForeground.withValues(alpha: 0.55),
      ),
    );
  }
}

/// What a tile and a row share: the press, the right click, and the fill
/// that says hovered, selected or where the keyboard is.
///
/// [child] is built once and handed through both builders, so a pointer
/// passing over the folder, or a selection changing, repaints a fill and
/// shapes no text.
class _EntryFrame extends StatelessWidget {
  const _EntryFrame({
    super.key,
    required this.entry,
    required this.selection,
    required this.radius,
    required this.onPress,
    required this.onTap,
    required this.onMenu,
    required this.onPointerDown,
    required this.onPointerMove,
    required this.onPointerEnd,
    required this.child,
  });

  final FileEntry entry;
  final FileSelection selection;
  final double radius;

  /// The press, as it lands.
  final VoidCallback onPress;

  /// The press let go where it was made.
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;

  /// The pointer itself, for telling a pull — a drag out of the window —
  /// from a click.
  final PointerDownEventListener onPointerDown;
  final PointerMoveEventListener onPointerMove;
  final ValueChanged<PointerEvent> onPointerEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return RepaintBoundary(
      child: Listener(
        onPointerDown: onPointerDown,
        onPointerMove: onPointerMove,
        onPointerUp: onPointerEnd,
        onPointerCancel: onPointerEnd,
        child: MoonswingHoverRegion(
          onTapDown: (_) => onPress(),
          onTap: onTap,
          onSecondaryTapDown: (details) => onMenu(details.globalPosition),
          builder: (context, hovered) => ListenableBuilder(
            listenable: selection,
            builder: (context, child) {
              final selected = selection.contains(entry.path);
              final cursor = selection.cursor == entry.path;
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? style.accent.withValues(alpha: hovered ? 0.34 : 0.26)
                      : (hovered ? style.surfaceHover : null),
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: cursor && selected
                        ? style.accent
                        : const Color(0x00000000),
                  ),
                ),
                child: child,
              );
            },
            child: child,
          ),
        ),
      ),
    );
  }
}

/// An entry's picture: a thumbnail of an image, else the icon of its kind,
/// with a mark in the corner for a link.
class EntryIcon extends StatelessWidget {
  const EntryIcon({super.key, required this.entry, required this.box});

  final FileEntry entry;

  /// The side of the square it is drawn in.
  final double box;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final icon = MoonswingIcon(
      entry.isBroken ? MoonswingGlyph.warning : iconForEntry(entry),
      size: box * 0.72,
      color: entry.isBroken
          ? kMoonswingWarningColor
          : entry.isDirectory
          ? style.accent
          : style.popupForeground.withValues(alpha: 0.7),
    );
    Widget picture = icon;
    if (hasThumbnail(entry) && box >= 32) {
      final pixels = (box * MediaQuery.devicePixelRatioOf(context)).round();
      picture = ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.file(
          File(entry.path),
          width: box,
          height: box,
          fit: BoxFit.cover,
          cacheWidth: pixels,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          // The icon stands in until the picture is decoded, and for one
          // that never is.
          frameBuilder: (context, child, frame, sync) =>
              frame == null ? Center(child: icon) : child,
          errorBuilder: (context, error, stack) => Center(child: icon),
        ),
      );
    }
    return SizedBox.square(
      dimension: box,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: picture),
          if (entry.isSymlink && !entry.isBroken)
            Align(
              alignment: Alignment.bottomRight,
              child: MoonswingIcon(
                MoonswingGlyph.link,
                size: math.max(8, box * 0.26),
                color: style.popupForeground,
              ),
            ),
        ],
      ),
    );
  }
}

class _TileBody extends StatelessWidget {
  const _TileBody({required this.entry, required this.dimmed});

  final FileEntry entry;

  /// Cut, and waiting to be pasted somewhere.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Opacity(
      opacity: dimmed ? 0.45 : (entry.isHidden ? 0.7 : 1.0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
        child: Column(
          children: [
            EntryIcon(entry: entry, box: kBrowserTileIconBox),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: MoonswingFontSizes.secondary,
                  fontFamily: style.fontFamily,
                  height: 1.25,
                  color: style.popupForeground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const double _kSizeColumn = 84;
const double _kDateColumn = 132;
const double _kOriginColumn = 220;
const double _kOriginColumnNarrow = 150;

class _RowBody extends StatelessWidget {
  const _RowBody({
    required this.entry,
    required this.dimmed,
    required this.wide,
    required this.trash,
    required this.search,
    required this.home,
    required this.now,
  });

  final FileEntry entry;
  final bool dimmed;
  final bool wide;
  final bool trash;

  /// A row of what a search found, which says where it found it.
  final bool search;

  /// What `~` stands for in that.
  final String home;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final text = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: style.fontFamily,
      color: style.popupForeground,
    );
    final dim = text.copyWith(
      fontSize: MoonswingFontSizes.secondary,
      color: style.popupForeground.withValues(alpha: 0.6),
    );
    final when = trash ? entry.deletedAt : entry.modified;
    final origin = entry.originalPath;
    return Opacity(
      opacity: dimmed ? 0.45 : (entry.isHidden ? 0.7 : 1.0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kBrowserContentPadding),
        child: Row(
          children: [
            EntryIcon(entry: entry, box: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text,
              ),
            ),
            if (trash && wide)
              SizedBox(
                width: _kOriginColumn,
                child: Text(
                  origin == null ? '' : tildePath(parentOf(origin)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dim,
                ),
              ),
            // Where it was found is what tells two results apart, so it is
            // the one column a narrow window keeps.
            if (search)
              SizedBox(
                width: wide ? _kOriginColumn : _kOriginColumnNarrow,
                child: Text(
                  tildePath(parentOf(entry.path), home: home),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: dim,
                ),
              ),
            if (!trash && (wide || !search))
              SizedBox(
                width: _kSizeColumn,
                child: Text(
                  formatEntrySize(entry),
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: dim,
                ),
              ),
            if (wide || trash)
              SizedBox(
                width: _kDateColumn,
                child: Text(
                  when == null ? '' : formatEntryModified(when, now: now),
                  maxLines: 1,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: dim,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The list's column headings; a click on one sorts by it, and again turns
/// the order round.
class _ListHeader extends StatelessWidget {
  const _ListHeader({
    required this.sort,
    required this.wide,
    required this.trash,
    required this.search,
    required this.onSort,
  });

  /// Null when the entries are in no column's order.
  final FileSort? sort;
  final bool wide;
  final bool trash;
  final bool search;
  final ValueChanged<FileSortKey> onSort;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    Widget heading(String label, FileSortKey? key, {bool right = false}) =>
        _Heading(
          label: label,
          right: right,
          ascending: key != null && sort?.key == key ? sort?.ascending : null,
          onTap: key == null ? null : () => onSort(key),
        );
    return Container(
      height: kBrowserListHeaderHeight * browserTextScale(context),
      padding: const EdgeInsets.symmetric(horizontal: kBrowserContentPadding),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: style.divider)),
      ),
      child: Row(
        children: [
          Expanded(child: heading('Name', FileSortKey.name)),
          if (trash && wide)
            SizedBox(width: _kOriginColumn, child: heading('From', null)),
          if (search)
            SizedBox(
              width: wide ? _kOriginColumn : _kOriginColumnNarrow,
              child: heading('Folder', null),
            ),
          if (!trash && (wide || !search))
            SizedBox(
              width: _kSizeColumn,
              child: heading('Size', FileSortKey.size, right: true),
            ),
          if (wide || trash)
            SizedBox(
              width: _kDateColumn,
              child: heading(
                trash ? 'Deleted' : 'Modified',
                FileSortKey.modified,
                right: true,
              ),
            ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.label,
    required this.right,
    required this.ascending,
    required this.onTap,
  });

  final String label;
  final bool right;

  /// Which way this column is sorted; null when it is not the one sorted by.
  final bool? ascending;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    final ascending = this.ascending;
    return MoonswingHoverRegion(
      enabled: onTap != null,
      onTap: onTap,
      builder: (context, hovered) {
        final color = style.popupForeground.withValues(
          alpha: hovered && onTap != null || ascending != null ? 0.9 : 0.55,
        );
        return SizedBox.expand(
          child: Row(
            mainAxisAlignment: right
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.caption,
                    fontFamily: style.fontFamily,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              if (ascending != null) ...[
                const SizedBox(width: 4),
                MoonswingIcon(
                  ascending ? MoonswingGlyph.caretUp : MoonswingGlyph.caretDown,
                  size: 9,
                  color: color,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
