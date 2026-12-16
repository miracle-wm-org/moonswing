// What is in the folder at the chart's centre, as rows: the table the chart
// is a picture of. Largest first, each row wearing the colour of its arc.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/monitor/storage/sunburst.dart';
import 'package:moonmonitor/monitor/storage/sunburst_layout.dart';
import 'package:moonmonitor/monitor/usage_bar.dart';
import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/storage_format.dart';

/// What a row is.
enum StorageEntryKind {
  folder,
  file,

  /// The files in the folder too small to be listed by name.
  smallFiles,

  /// A folder that could not be opened.
  denied,

  /// A folder another filesystem is mounted on, which the scan did not
  /// enter.
  mount,
}

/// One row: a child of the folder in view.
@immutable
class StorageEntry {
  const StorageEntry({
    required this.key,
    required this.kind,
    required this.name,
    required this.bytes,
    required this.files,
    required this.fraction,
    required this.slot,
    required this.scanning,
    required this.modified,
  });

  /// The tree node, or [kFilesEntryKey].
  final int key;
  final StorageEntryKind kind;
  final String name;
  final double bytes;
  final int files;

  /// Its share of the folder in view.
  final double fraction;

  /// Its colour, as the chart's first ring has it; -1 is neutral.
  final int slot;

  /// Whether anything under it is still being read.
  final bool scanning;
  final DateTime? modified;

  bool get opens => kind == StorageEntryKind.folder;
}

/// The rows for [folder], largest first — the same order, and so the same
/// colours, as the chart's first ring.
List<StorageEntry> buildStorageEntries(
  ScanTree tree,
  int folder, {
  required bool scanning,
}) {
  final total = tree.bytesOf(folder);
  double share(double bytes) => total > 0 ? bytes / total : 0;

  final entries = <StorageEntry>[];
  final children = tree.childrenOf(folder);
  for (var i = 0; i < children.length; i++) {
    final node = children[i];
    final bytes = tree.bytesOf(node);
    entries.add(
      StorageEntry(
        key: node,
        kind: switch (tree.kindOf(node)) {
          ScanNodeKind.file => StorageEntryKind.file,
          ScanNodeKind.denied => StorageEntryKind.denied,
          ScanNodeKind.mount => StorageEntryKind.mount,
          _ => StorageEntryKind.folder,
        },
        name: tree.nameOf(node),
        bytes: bytes,
        files: tree.filesOf(node),
        fraction: share(bytes),
        slot: i < kStorageSlots ? i : -1,
        scanning: scanning && tree.isScanning(node),
        modified: tree.modifiedOf(node),
      ),
    );
  }

  final smallFiles = tree.smallFilesOf(folder);
  if (smallFiles > 0) {
    final bytes = tree.smallBytesOf(folder);
    final entry = StorageEntry(
      key: kFilesEntryKey,
      kind: StorageEntryKind.smallFiles,
      name:
          '${formatCounted(smallFiles, 'file')} under '
          '${formatRoundBytes(kListedFileFloor)}',
      bytes: bytes,
      files: smallFiles,
      fraction: share(bytes),
      slot: -1,
      scanning: false,
      modified: null,
    );
    // In its place by size, like every other row.
    var at = entries.length;
    while (at > 0 && entries[at - 1].bytes < bytes) {
      at--;
    }
    entries.insert(at, entry);
  }
  return entries;
}

/// The glyph a file of [name] is drawn with.
MoonswingGlyph glyphForFileName(String name) => switch (categoryOfName(name)) {
  FileCategory.videos => MoonswingGlyph.fileVideo,
  FileCategory.images => MoonswingGlyph.fileImage,
  FileCategory.audio => MoonswingGlyph.fileAudio,
  FileCategory.documents =>
    name.toLowerCase().endsWith('.pdf')
        ? MoonswingGlyph.filePdf
        : MoonswingGlyph.fileText,
  FileCategory.archives => MoonswingGlyph.fileArchive,
  FileCategory.code => MoonswingGlyph.fileCode,
  FileCategory.apps || FileCategory.other => MoonswingGlyph.file,
};

/// A row's height before the theme's text scale.
const double kStorageRowHeight = 36;

class StorageEntryList extends StatelessWidget {
  const StorageEntryList({
    super.key,
    required this.entries,
    required this.palette,
    required this.hover,
    required this.now,
    required this.onOpen,
    required this.onReveal,
    required this.onCopyPath,
    this.emptyMessage = 'This folder is empty',
  });

  final List<StorageEntry> entries;
  final StoragePalette palette;
  final ValueNotifier<StorageHover?> hover;

  /// What a row's age is counted back from.
  final DateTime now;

  /// Opens a folder row: it becomes the folder in view.
  final ValueChanged<StorageEntry> onOpen;

  /// Shows a row in the file manager.
  final ValueChanged<StorageEntry> onReveal;
  final ValueChanged<StorageEntry> onCopyPath;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    if (entries.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: TextStyle(
            fontSize: MoonswingFontSizes.body,
            fontFamily: theme.fontFamily,
            color: theme.popupForeground.withValues(alpha: 0.5),
          ),
        ),
      );
    }
    final extent = MediaQuery.textScalerOf(context).scale(kStorageRowHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        // What a narrow list drops, least needed first.
        final width = constraints.maxWidth;
        final showAge = width >= 500;
        final showCount = width >= 430;
        final showBar = width >= 330;
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 6),
          itemExtent: extent,
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final entry = entries[i];
            return _EntryRow(
              key: ValueKey(entry.key),
              entry: entry,
              theme: theme,
              palette: palette,
              hover: hover,
              now: now,
              showAge: showAge,
              showCount: showCount,
              showBar: showBar,
              onOpen: onOpen,
              onReveal: onReveal,
              onCopyPath: onCopyPath,
            );
          },
        );
      },
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.theme,
    required this.palette,
    required this.hover,
    required this.now,
    required this.showAge,
    required this.showCount,
    required this.showBar,
    required this.onOpen,
    required this.onReveal,
    required this.onCopyPath,
  });

  final StorageEntry entry;
  final MoonswingStyle theme;
  final StoragePalette palette;
  final ValueNotifier<StorageHover?> hover;
  final DateTime now;
  final bool showAge;
  final bool showCount;
  final bool showBar;
  final ValueChanged<StorageEntry> onOpen;
  final ValueChanged<StorageEntry> onReveal;
  final ValueChanged<StorageEntry> onCopyPath;

  /// A row that is a thing on disk — the lump of small files is not.
  bool get _hasPath => entry.key >= 0;

  void _enter() => hover.value = StorageHover(entry.key);

  void _exit() {
    final hovered = hover.value;
    if (hovered != null &&
        hovered.arc == null &&
        hovered.entryKey == entry.key) {
      hover.value = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = theme.popupForeground.withValues(alpha: 0.55);
    final quiet =
        entry.kind == StorageEntryKind.denied ||
        entry.kind == StorageEntryKind.mount;
    final nameStyle = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: theme.fontFamily,
      color: theme.popupForeground.withValues(alpha: quiet ? 0.55 : 1),
    );
    final figureStyle = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: theme.fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: theme.popupForeground.withValues(alpha: 0.85),
    );
    final mutedStyle = TextStyle(
      fontSize: MoonswingFontSizes.secondary,
      fontFamily: theme.fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: muted,
    );

    final glyph = switch (entry.kind) {
      StorageEntryKind.folder => MoonswingGlyph.folderFilled,
      StorageEntryKind.file => glyphForFileName(entry.name),
      StorageEntryKind.smallFiles => MoonswingGlyph.copy,
      StorageEntryKind.denied => MoonswingGlyph.ban,
      StorageEntryKind.mount => MoonswingGlyph.server,
    };
    final note = switch (entry.kind) {
      StorageEntryKind.denied => 'not readable',
      StorageEntryKind.mount => 'another filesystem',
      _ => entry.scanning ? 'reading…' : null,
    };

    // Everything that does not change with the pointer is built once, and
    // handed to the two listeners below as their child.
    final content = Row(
      children: [
        const SizedBox(width: 12),
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: palette.slot(entry.slot),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 18,
          child: Center(child: MoonswingIcon(glyph, size: 13, color: muted)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: nameStyle,
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: 8),
                Text(note, maxLines: 1, style: mutedStyle),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (showCount)
          SizedBox(
            width: 96,
            child: _CountOrActions(
              entry: entry,
              hover: hover,
              style: mutedStyle,
              onReveal: _hasPath ? () => onReveal(entry) : null,
              onCopyPath: _hasPath ? () => onCopyPath(entry) : null,
            ),
          ),
        if (showAge)
          SizedBox(
            width: 52,
            child: Text(
              entry.modified == null ? '' : formatAge(entry.modified, now),
              textAlign: TextAlign.right,
              style: mutedStyle,
            ),
          ),
        if (showBar) const SizedBox(width: 12),
        if (showBar)
          SizedBox(
            width: 60,
            child: UsageBar(
              value: entry.fraction,
              fillColor: palette.slot(entry.slot),
              trackColor: palette.track,
              height: 6,
            ),
          ),
        SizedBox(
          width: 44,
          child: Text(
            formatShare(entry.fraction),
            textAlign: TextAlign.right,
            style: mutedStyle,
          ),
        ),
        SizedBox(
          width: 58,
          child: Text(
            formatBytes(entry.bytes.round()),
            textAlign: TextAlign.right,
            style: figureStyle,
          ),
        ),
        SizedBox(
          width: 26,
          child: entry.opens
              ? Center(
                  child: MoonswingIcon(
                    MoonswingGlyph.chevronRight,
                    size: 10,
                    color: muted,
                  ),
                )
              : null,
        ),
      ],
    );

    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _exit(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: entry.opens ? () => onOpen(entry) : null,
        // Each row repaints alone as the highlight moves down the list.
        child: RepaintBoundary(
          child: ValueListenableBuilder<StorageHover?>(
            valueListenable: hover,
            builder: (context, hovered, child) => DecoratedBox(
              decoration: BoxDecoration(
                color: hovered?.entryKey == entry.key
                    ? theme.popupForeground.withValues(alpha: 0.06)
                    : null,
              ),
              child: child,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// A row's file count — or, while the pointer is on the row, what can be
/// done with it. One cell for both, so nothing in the row moves.
class _CountOrActions extends StatelessWidget {
  const _CountOrActions({
    required this.entry,
    required this.hover,
    required this.style,
    required this.onReveal,
    required this.onCopyPath,
  });

  final StorageEntry entry;
  final ValueNotifier<StorageHover?> hover;
  final TextStyle style;
  final VoidCallback? onReveal;
  final VoidCallback? onCopyPath;

  @override
  Widget build(BuildContext context) {
    final count = Align(
      alignment: Alignment.centerRight,
      child: Text(
        entry.kind == StorageEntryKind.folder
            ? formatCounted(entry.files, 'file')
            : '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
    final onReveal = this.onReveal;
    final onCopyPath = this.onCopyPath;
    if (onReveal == null || onCopyPath == null) return count;
    return ValueListenableBuilder<StorageHover?>(
      valueListenable: hover,
      builder: (context, hovered, child) {
        final onRow =
            hovered != null &&
            hovered.arc == null &&
            hovered.entryKey == entry.key;
        if (!onRow) return child!;
        return Row(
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
        );
      },
      child: count,
    );
  }
}
