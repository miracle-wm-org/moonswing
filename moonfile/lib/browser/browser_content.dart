// The folder itself: its entries as tiles or as rows, or why there are none.
//
// Both forms are lazy builders over fixed extents — a home directory is a few
// dozen entries and `node_modules` is forty thousand, and only one of those
// may cost a frame. The extents are arithmetic, so the keyboard can bring an
// entry into view without anything having been laid out there.

import 'dart:io';
import 'dart:math' as math;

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
    _controller.click(entry, toggle: keys.control, range: keys.shift);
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
    _list = controller.viewMode == FileViewMode.list;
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
      return _Centred(
        child: _EmptyHint(
          controller.query.isNotEmpty
              ? 'Nothing here matches “${controller.query}”.'
              : widget.emptyHint,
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
              onMenu: (at) => _menu(entry, at),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ListHeader(
          sort: controller.sort,
          wide: wide,
          trash: trash,
          onSort: (key) => controller.sort = controller.sort.toggled(key),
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
                onMenu: (at) => _menu(entry, at),
                child: _RowBody(
                  entry: entry,
                  dimmed: cut.contains(entry.path),
                  wide: wide,
                  trash: trash,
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
    required this.onMenu,
    required this.child,
  });

  final FileEntry entry;
  final FileSelection selection;
  final double radius;
  final VoidCallback onPress;
  final ValueChanged<Offset> onMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return RepaintBoundary(
      child: MoonswingHoverRegion(
        onTapDown: (_) => onPress(),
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

class _RowBody extends StatelessWidget {
  const _RowBody({
    required this.entry,
    required this.dimmed,
    required this.wide,
    required this.trash,
    required this.now,
  });

  final FileEntry entry;
  final bool dimmed;
  final bool wide;
  final bool trash;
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
            if (!trash)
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
    required this.onSort,
  });

  final FileSort sort;
  final bool wide;
  final bool trash;
  final ValueChanged<FileSortKey> onSort;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    Widget heading(String label, FileSortKey? key, {bool right = false}) =>
        _Heading(
          label: label,
          right: right,
          ascending: key != null && sort.key == key ? sort.ascending : null,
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
          if (!trash)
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
