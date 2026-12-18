// The Storage page: how full the disks are, and what is filling them.
//
// Top to bottom: where to look (the home folder and each filesystem), what
// was found there at a glance, and the explorer — a sunburst of the folder
// in view beside the list of what is in it, or the largest files anywhere
// under the scan. A scan fills all of it in as it runs.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/storage/storage_list.dart';
import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/monitor/storage/storage_summary.dart';
import 'package:moonmonitor/monitor/storage/sunburst.dart';
import 'package:moonmonitor/monitor/storage/sunburst_layout.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/storage_format.dart';
import 'package:moonmonitor/storage/storage_store.dart';

/// The least height the explorer is given; on a shorter page it scrolls.
const double kStorageExplorerMinHeight = 380;

enum _Lens { folders, largest }

class StoragePage extends StatefulWidget {
  const StoragePage({super.key, required this.store, required this.active});

  final StorageStore store;

  /// Whether the page is the one showing. The first time it is, the volumes
  /// are read and the home folder is scanned — never before: a monitor
  /// opened on another page reads no disk.
  final bool active;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  @override
  void initState() {
    super.initState();
    if (widget.active) widget.store.open();
  }

  @override
  void didUpdateWidget(StoragePage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) widget.store.open();
  }

  final GlobalKey<_ExplorerState> _explorer = GlobalKey();

  /// Built once and handed back every build: the monitor rebuilds its pages
  /// on every sample it takes, and an identical widget is skipped outright.
  /// What changes this page is its own store, which the builder listens to,
  /// and the theme, which it depends on.
  late final Widget _content = ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      final palette = StoragePalette.of(MoonswingStyle.of(context));
      return CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            sliver: SliverList.list(
              children: [
                StorageTargets(store: store),
                const SizedBox(height: 12),
                StorageSummary(store: store, palette: palette),
                const SizedBox(height: 12),
              ],
            ),
          ),
          // The explorer takes what is left of the page, and never less
          // than it needs: on a short window the page scrolls to it.
          SliverLayoutBuilder(
            builder: (context, constraints) => SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverToBoxAdapter(
                child: SizedBox(
                  height: math.max(
                    kStorageExplorerMinHeight,
                    constraints.viewportMainAxisExtent -
                        constraints.precedingScrollExtent -
                        20,
                  ),
                  child: _Explorer(
                    key: _explorer,
                    store: store,
                    palette: palette,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  /// The mouse's back and forward buttons step through the folders the
  /// explorer has shown before they step through the monitor's pages — but
  /// only while this is the page showing, since the monitor keeps every page
  /// built.
  @override
  Widget build(BuildContext context) => MoonswingMouseNavigation(
    onBack: () => widget.active && (_explorer.currentState?.back() ?? false),
    onForward: () =>
        widget.active && (_explorer.currentState?.forward() ?? false),
    child: _content,
  );
}

/// What the explorer shows: a lens, and under Folders the folder in view.
typedef _Place = ({_Lens lens, int focus});

/// The explorer card: its bar (lens, breadcrumbs), and under it the chart
/// and list, or the largest files.
class _Explorer extends StatefulWidget {
  const _Explorer({super.key, required this.store, required this.palette});

  final StorageStore store;
  final StoragePalette palette;

  @override
  State<_Explorer> createState() => _ExplorerState();
}

class _ExplorerState extends State<_Explorer> {
  _Lens _lens = _Lens.folders;

  /// The folder in view, as a node of [_focusTree].
  int _focus = ScanTree.root;
  ScanTree? _focusTree;

  final ValueNotifier<StorageHover?> _hover = ValueNotifier(null);

  // What was computed from the tree, and for which state of it.
  int _builtRevision = -1;
  int _builtFocus = -1;
  ScanTree? _builtTree;
  SunburstLayout? _layout;
  List<StorageEntry> _entries = const [];
  List<int> _largest = const [];
  DateTime _now = DateTime.now();

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  /// The places shown before the one showing, and those a [back] left.
  /// Nodes are a scan's, so a new scan forgets both.
  final List<_Place> _behind = [];
  final List<_Place> _ahead = [];

  _Place get _place => (lens: _lens, focus: _focus);

  /// A step to [place]: the one left is remembered behind it, and the way
  /// forward forgotten.
  void _go(_Place place) {
    if (place == _place) return;
    _behind.add(_place);
    if (_behind.length > kMoonswingHistoryLimit) _behind.removeAt(0);
    _ahead.clear();
    _show(place);
  }

  void _show(_Place place) {
    if (place.focus != _focus) _hover.value = null;
    setState(() {
      _lens = place.lens;
      _focus = place.focus;
    });
  }

  /// Back to the place shown before; false where there is none.
  bool back() {
    if (_behind.isEmpty) return false;
    _ahead.add(_place);
    _show(_behind.removeLast());
    return true;
  }

  /// Forward to the place a [back] left; false where there is none.
  bool forward() {
    if (_ahead.isEmpty) return false;
    _behind.add(_place);
    _show(_ahead.removeLast());
    return true;
  }

  void _setFocus(int node) => _go((lens: _lens, focus: node));

  /// Recomputes the chart and the rows when the tree, or the folder in view,
  /// is not the one they were made from — and at no other rebuild.
  void _sync(ScanTree tree) {
    if (!identical(tree, _focusTree)) {
      // A new scan: its nodes are not the last one's.
      _focusTree = tree;
      _focus = ScanTree.root;
      _hover.value = null;
      _behind.clear();
      _ahead.clear();
    }
    final revision = widget.store.revision;
    if (identical(tree, _builtTree) &&
        revision == _builtRevision &&
        _focus == _builtFocus) {
      return;
    }
    _builtTree = tree;
    _builtRevision = revision;
    _builtFocus = _focus;
    _now = DateTime.now();
    final scanning = widget.store.phase == StoragePhase.scanning;
    _layout = SunburstLayout.compute(tree, _focus);
    _entries = buildStorageEntries(tree, _focus, scanning: scanning);
    _largest = tree.largestFiles();
  }

  SunburstReadout _readout(ScanTree tree, StorageHover? hover) {
    final total = tree.bytesOf(_focus);
    final arc = hover?.arc;
    if (hover == null) {
      return SunburstReadout(
        title: _focus == ScanTree.root ? _rootLabel(tree) : tree.nameOf(_focus),
        value: formatBytes(total.round()),
        caption: formatCounted(tree.filesOf(_focus), 'file'),
      );
    }
    final String title;
    final double bytes;
    if (arc != null) {
      bytes = arc.bytes;
      title = switch (arc.kind) {
        SunburstArcKind.node => tree.nameOf(arc.node),
        SunburstArcKind.files => 'Small files',
        SunburstArcKind.rest => 'Smaller items',
      };
    } else if (hover.entryKey >= 0) {
      bytes = tree.bytesOf(hover.entryKey);
      title = tree.nameOf(hover.entryKey);
    } else {
      bytes = tree.smallBytesOf(_focus);
      title = 'Small files';
    }
    return SunburstReadout(
      title: title,
      value: formatBytes(bytes.round()),
      caption: total > 0
          ? '${formatShare(bytes / total)} of this folder'
          : null,
    );
  }

  String _rootLabel(ScanTree tree) =>
      tree.rootPath == widget.store.home ? 'Home' : tree.rootPath;

  void _onArcTap(ScanTree tree, SunburstArc arc) {
    switch (arc.kind) {
      case SunburstArcKind.node:
        // A folder opens; a file opens the folder it is in.
        final node = tree.isFile(arc.node) ? arc.parent : arc.node;
        final kind = tree.kindOf(node);
        if (kind == ScanNodeKind.directory || kind == ScanNodeKind.pending) {
          _setFocus(node);
        }
      case SunburstArcKind.files:
      case SunburstArcKind.rest:
        _setFocus(arc.parent);
    }
  }

  void _reveal(ScanTree tree, int node) {
    // A folder is shown itself; a file, the folder it is in.
    final folder = tree.isFile(node) ? tree.parentOf(node) : node;
    MoonswingHost.of(context).openUri(Uri.file(tree.pathOf(folder)).toString());
  }

  void _copyPath(ScanTree tree, int node) {
    MoonswingHost.of(context).copyText(tree.pathOf(node));
  }

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final store = widget.store;
    final tree = store.tree;

    final Widget body;
    if (tree == null || store.phase == StoragePhase.failed) {
      body = Center(
        child: MoonswingHint(
          tree == null
              ? 'Pick a place above to see what is filling it.'
              : 'Nothing to show: the scan could not run.',
        ),
      );
    } else {
      _sync(tree);
      body = switch (_lens) {
        _Lens.folders => _buildFolders(theme, tree),
        _Lens.largest => _buildLargest(theme, tree),
      };
    }

    return Container(
      decoration: BoxDecoration(
        color: theme.controlSurface,
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                MoonswingOptionButton(
                  label: 'Folders',
                  selected: _lens == _Lens.folders,
                  onTap: () => _go((lens: _Lens.folders, focus: _focus)),
                ),
                const SizedBox(width: 6),
                MoonswingOptionButton(
                  label: 'Largest files',
                  selected: _lens == _Lens.largest,
                  onTap: () => _go((lens: _Lens.largest, focus: _focus)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: tree != null && _lens == _Lens.folders
                      ? _Breadcrumbs(
                          theme: theme,
                          labels: [
                            for (final node in tree.ancestryOf(_focus))
                              node == ScanTree.root
                                  ? _rootLabel(tree)
                                  : tree.nameOf(node),
                          ],
                          nodes: tree.ancestryOf(_focus),
                          onOpen: _setFocus,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          Container(height: 1, color: theme.divider),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _buildFolders(MoonswingStyle theme, ScanTree tree) {
    final scanning = widget.store.phase == StoragePhase.scanning;
    final list = StorageEntryList(
      entries: _entries,
      palette: widget.palette,
      hover: _hover,
      now: _now,
      emptyMessage: scanning && tree.isScanning(_focus)
          ? 'Reading…'
          : 'This folder is empty',
      onOpen: (entry) => _setFocus(entry.key),
      onReveal: (entry) => _reveal(tree, entry.key),
      onCopyPath: (entry) => _copyPath(tree, entry.key),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // The chart is square, as tall as the card allows and never more
        // than about half its width; a card too narrow for both keeps the
        // list, which is the one that can be read without the other.
        final side = math.min(
          constraints.maxHeight,
          math.min(460.0, constraints.maxWidth * 0.46),
        );
        if (side < 200) return list;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Center(
                child: SizedBox(
                  width: side - 28,
                  height: side - 28,
                  child: Sunburst(
                    layout: _layout!,
                    palette: widget.palette,
                    hover: _hover,
                    readout: (hover) => _readout(tree, hover),
                    onArcTap: (arc) => _onArcTap(tree, arc),
                    onUp: _focus == ScanTree.root
                        ? null
                        : () => _setFocus(tree.parentOf(_focus)),
                    busy: scanning,
                  ),
                ),
              ),
            ),
            Container(width: 1, color: theme.divider),
            Expanded(child: list),
          ],
        );
      },
    );
  }

  Widget _buildLargest(MoonswingStyle theme, ScanTree tree) {
    if (_largest.isEmpty) {
      return Center(
        child: MoonswingHint(
          widget.store.phase == StoragePhase.scanning
              ? 'Looking for large files…'
              : 'No file here is over ${formatRoundBytes(kListedFileFloor)}.',
        ),
      );
    }
    final extent = MediaQuery.textScalerOf(context).scale(46);
    final top = tree.bytesOf(_largest.first);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemExtent: extent,
      itemCount: _largest.length,
      itemBuilder: (context, i) {
        final node = _largest[i];
        return _LargeFileRow(
          key: ValueKey(node),
          theme: theme,
          palette: widget.palette,
          rank: i + 1,
          name: tree.nameOf(node),
          folder: abbreviateHome(
            tree.pathOf(tree.parentOf(node)),
            widget.store.home,
          ),
          bytes: tree.bytesOf(node),
          fraction: top > 0 ? tree.bytesOf(node) / top : 0,
          age: formatAge(tree.modifiedOf(node), _now),
          // Its folder becomes the one in view, under Folders.
          onOpen: () => _go((lens: _Lens.folders, focus: tree.parentOf(node))),
          onReveal: () => _reveal(tree, node),
          onCopyPath: () => _copyPath(tree, node),
        );
      },
    );
  }
}

/// The way down to the folder in view; every part but the last goes back up
/// to it.
class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({
    required this.theme,
    required this.labels,
    required this.nodes,
    required this.onOpen,
  });

  final MoonswingStyle theme;
  final List<String> labels;
  final List<int> nodes;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: theme.fontFamily,
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // A deep path keeps its end — where you are — in view; a short one
        // still starts at the left.
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Row(children: _crumbs(style)),
        ),
      ),
    );
  }

  List<Widget> _crumbs(TextStyle style) => [
    for (var i = 0; i < nodes.length; i++) ...[
      if (i > 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: MoonswingIcon(
            MoonswingGlyph.chevronRight,
            size: 9,
            color: theme.popupForeground.withValues(alpha: 0.35),
          ),
        ),
      if (i == nodes.length - 1)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(
            labels[i],
            style: style.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.popupForeground,
            ),
          ),
        )
      else
        MoonswingHoverRegion(
          onTap: () => onOpen(nodes[i]),
          builder: (context, hovered) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: theme.popupForeground.withValues(
                alpha: hovered ? 0.07 : 0,
              ),
              borderRadius: BorderRadius.circular(MoonswingRadii.control),
            ),
            child: Text(
              labels[i],
              style: style.copyWith(
                color: theme.popupForeground.withValues(
                  alpha: hovered ? 1 : 0.65,
                ),
              ),
            ),
          ),
        ),
    ],
  ];
}

class _LargeFileRow extends StatelessWidget {
  const _LargeFileRow({
    super.key,
    required this.theme,
    required this.palette,
    required this.rank,
    required this.name,
    required this.folder,
    required this.bytes,
    required this.fraction,
    required this.age,
    required this.onOpen,
    required this.onReveal,
    required this.onCopyPath,
  });

  final MoonswingStyle theme;
  final StoragePalette palette;
  final int rank;
  final String name;
  final String folder;
  final double bytes;

  /// Its size against the largest file's.
  final double fraction;
  final String age;
  final VoidCallback onOpen;
  final VoidCallback onReveal;
  final VoidCallback onCopyPath;

  @override
  Widget build(BuildContext context) {
    final muted = theme.popupForeground.withValues(alpha: 0.55);
    final mutedStyle = TextStyle(
      fontSize: MoonswingFontSizes.secondary,
      fontFamily: theme.fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: muted,
    );
    return MoonswingTooltip(
      message: 'Show its folder',
      delay: const Duration(milliseconds: 900),
      child: MoonswingHoverRegion(
        onTap: onOpen,
        builder: (context, hovered) => RepaintBoundary(
          child: Container(
            color: hovered
                ? theme.popupForeground.withValues(alpha: 0.06)
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                SizedBox(width: 30, child: Text('$rank', style: mutedStyle)),
                SizedBox(
                  width: 22,
                  child: Center(
                    child: MoonswingIcon(
                      glyphForFileName(name),
                      size: 14,
                      color: muted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: MoonswingFontSizes.body,
                          fontFamily: theme.fontFamily,
                          color: theme.popupForeground,
                        ),
                      ),
                      Text(
                        folder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mutedStyle.copyWith(
                          fontSize: MoonswingFontSizes.caption,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 60,
                  child: hovered
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            MoonswingIconButton(
                              icon: MoonswingGlyph.folderOpen,
                              tooltip: 'Show in file manager',
                              onTap: onReveal,
                            ),
                            const SizedBox(width: 2),
                            MoonswingIconButton(
                              icon: MoonswingGlyph.copy,
                              tooltip: 'Copy path',
                              onTap: onCopyPath,
                            ),
                          ],
                        )
                      : Text(
                          age,
                          textAlign: TextAlign.right,
                          style: mutedStyle,
                        ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 72,
                  child: _SizeBar(
                    fraction: fraction,
                    color: palette.slots.first,
                    track: palette.track,
                  ),
                ),
                SizedBox(
                  width: 62,
                  child: Text(
                    formatBytes(bytes.round()),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: MoonswingFontSizes.body,
                      fontFamily: theme.fontFamily,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: theme.popupForeground.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A file's size against the largest: one hue, since there is one series.
class _SizeBar extends StatelessWidget {
  const _SizeBar({
    required this.fraction,
    required this.color,
    required this.track,
  });

  final double fraction;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      child: ColoredBox(
        color: track,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: fraction.clamp(0.0, 1.0),
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}
