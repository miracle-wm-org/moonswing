// The top of the Storage page: where to look (the home folder and each
// filesystem, as tiles), and what was found there in one glance — the total,
// and what kinds of file it is made of.

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/monitor/usage_bar.dart';
import 'package:moonmonitor/storage/disk_scan.dart';
import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/storage_format.dart';
import 'package:moonmonitor/storage/storage_store.dart';
import 'package:moonmonitor/storage/volumes.dart';

/// A filesystem this full is said to be, in words and in the error colour.
const double kAlmostFullFraction = 0.9;

Color _cardColor(MoonswingStyle theme) => theme.controlSurface;

// ---------------------------------------------------------------------------
// Targets
// ---------------------------------------------------------------------------

/// The places a scan can be pointed at: the home folder, then each
/// filesystem. The one scanned is rimmed in the accent.
class StorageTargets extends StatelessWidget {
  const StorageTargets({super.key, required this.store});

  final StorageStore store;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final scanned = store.scannedPath;
    final homeVolume = store.volumes.containing(store.home);
    final homeBytes = scanned == store.home
        ? store.tree?.bytesOf(ScanTree.root)
        : null;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _TargetTile(
          theme: theme,
          glyph: MoonswingGlyph.home,
          title: 'Home',
          detail: store.home,
          selected: scanned == store.home,
          figure: homeBytes == null
              ? abbreviateHome(store.home, '')
              : formatBytes(homeBytes.round()),
          // The home folder's share of the disk it is on, once it is known.
          fraction: homeBytes != null && homeVolume != null
              ? homeBytes / homeVolume.totalBytes
              : null,
          onTap: () => store.scanPath(store.home),
        ),
        for (final volume in store.volumes.volumes)
          _TargetTile(
            theme: theme,
            glyph: MoonswingGlyph.server,
            title: volume.label,
            detail: [
              volume.mountPoint,
              volume.fsType,
              volume.sourceName,
              '${formatBytes(volume.availableBytes)} free',
            ].join(' · '),
            selected: scanned == volume.mountPoint,
            // Nearly full is said in words — short ones, since the tile is
            // narrow and this is the line that must not be cut off. What is
            // left is in the tooltip.
            figure: volume.usedFraction >= kAlmostFullFraction
                ? 'Almost full · ${formatShare(volume.usedFraction)}'
                : '${formatBytes(volume.usedBytes)} of '
                      '${formatBytes(volume.totalBytes)}',
            fraction: volume.usedFraction,
            almostFull: volume.usedFraction >= kAlmostFullFraction,
            onTap: () => store.scanPath(volume.mountPoint),
          ),
      ],
    );
  }
}

/// The width of a target's tile.
const double kStorageTargetWidth = 208;

class _TargetTile extends StatelessWidget {
  const _TargetTile({
    required this.theme,
    required this.glyph,
    required this.title,
    required this.detail,
    required this.selected,
    required this.figure,
    required this.fraction,
    required this.onTap,
    this.almostFull = false,
  });

  final MoonswingStyle theme;
  final MoonswingGlyph glyph;
  final String title;

  /// Where it is and what it is made of — the tooltip's, so the tile stays
  /// two lines.
  final String detail;
  final bool selected;
  final String figure;
  final double? fraction;
  final bool almostFull;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MoonswingTooltip(
      message: selected ? detail : 'Scan $detail',
      child: MoonswingHoverRegion(
        onTap: onTap,
        builder: (context, hovered) => Container(
          width: kStorageTargetWidth,
          padding: const EdgeInsets.fromLTRB(10, 9, 12, 11),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              theme.popupForeground.withValues(alpha: hovered ? 0.04 : 0),
              _cardColor(theme),
            ),
            borderRadius: BorderRadius.circular(MoonswingRadii.card),
            border: Border.all(
              width: 1.5,
              color: selected
                  ? theme.accentText
                  : theme.popupForeground.withValues(alpha: 0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.popupForeground.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(
                        MoonswingRadii.control,
                      ),
                    ),
                    child: MoonswingIcon(
                      glyph,
                      size: 13,
                      color: theme.popupForeground.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: MoonswingFontSizes.body,
                            fontFamily: theme.fontFamily,
                            fontWeight: FontWeight.w600,
                            color: theme.popupForeground,
                          ),
                        ),
                        Row(
                          children: [
                            if (almostFull) ...[
                              const MoonswingIcon(
                                MoonswingGlyph.warning,
                                size: 10,
                                color: kMoonswingErrorColor,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Expanded(
                              child: Text(
                                figure,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: MoonswingFontSizes.caption,
                                  fontFamily: theme.fontFamily,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: theme.popupForeground.withValues(
                                    alpha: 0.65,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              UsageBar(
                value: fraction ?? 0,
                // Nearly full is the one state here somebody has to act on,
                // so it stops looking like every other bar.
                fillColor: almostFull ? kMoonswingErrorColor : theme.accent,
                trackColor: theme.sliderTrack,
                height: 5,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Summary
// ---------------------------------------------------------------------------

/// One piece of the "what it is made of" bar.
@immutable
class StorageSegment {
  const StorageSegment({
    required this.label,
    required this.bytes,
    required this.color,
    this.files,
  });

  final String label;
  final double bytes;
  final Color color;
  final int? files;
}

/// The segments for [scan]: its files by kind, in the fixed order. The bar
/// is the scan, not the disk — a home folder that is a hundredth of its disk
/// would otherwise be a hundredth of its own breakdown; how full the disk is
/// is the tiles' to say.
///
/// One thing is added, for a scan of a whole filesystem ([volume], where the
/// scan started at its mount point): what `statvfs` says is used and the
/// scan could not account for — other users' files, folders that could not
/// be read, the filesystem's own bookkeeping.
List<StorageSegment> buildStorageSegments(
  DiskScan scan,
  StorageVolume? volume,
  StoragePalette palette,
) {
  final segments = <StorageSegment>[];
  var scanned = 0.0;
  for (final category in FileCategory.values) {
    final bytes = scan.categoryBytes[category.index];
    scanned += bytes;
    if (bytes <= 0) continue;
    segments.add(
      StorageSegment(
        label: category.label,
        bytes: bytes,
        color: palette.category(category),
        files: scan.categoryFiles[category.index],
      ),
    );
  }
  if (volume != null &&
      scan.isFinished &&
      volume.mountPoint == scan.tree.rootPath) {
    final unaccounted = volume.usedBytes - scanned;
    if (unaccounted > volume.usedBytes * 0.01) {
      segments.add(
        StorageSegment(
          label: 'Not readable',
          bytes: unaccounted,
          color: Color.lerp(palette.neutral, palette.surface, 0.5)!,
        ),
      );
    }
  }
  return segments;
}

class StorageSummary extends StatelessWidget {
  const StorageSummary({super.key, required this.store, required this.palette});

  final StorageStore store;
  final StoragePalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = MoonswingStyle.of(context);
    final scan = store.scan;
    final phase = store.phase;
    final muted = theme.popupForeground.withValues(alpha: 0.6);

    final String title;
    if (scan == null) {
      title = 'Storage';
    } else if (scan.tree.rootPath == store.home) {
      title = 'Home folder';
    } else {
      // A whole disk is called what its tile calls it.
      final path = scan.tree.rootPath;
      final volume = store.scannedVolume;
      title =
          volume != null && volume.mountPoint == path && path != volume.label
          ? '${volume.label} · $path'
          : path;
    }

    final tree = scan?.tree;
    final total = tree?.bytesOf(ScanTree.root) ?? 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 13, 14, 16),
      decoration: BoxDecoration(
        color: _cardColor(theme),
        borderRadius: BorderRadius.circular(MoonswingRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: MoonswingFontSizes.body,
                    fontFamily: theme.fontFamily,
                    color: muted,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (phase == StoragePhase.scanning)
                MoonswingActionButton(
                  label: 'Stop',
                  compact: true,
                  onTap: store.stop,
                )
              else if (scan != null)
                MoonswingActionButton(
                  label: phase == StoragePhase.failed ? 'Try again' : 'Rescan',
                  icon: MoonswingGlyph.refresh,
                  compact: true,
                  onTap: store.rescan,
                ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                tree == null ? '—' : formatBytes(total.round()),
                style: TextStyle(
                  fontSize: 30,
                  height: 1.1,
                  fontFamily: theme.fontFamily,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: theme.popupForeground,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  // Onto the figure's baseline, near enough: the figure is a
                  // far larger face.
                  padding: const EdgeInsets.only(bottom: 5, right: 4),
                  child: _StatusLine(store: store, theme: theme),
                ),
              ),
            ],
          ),
          if (scan != null && phase != StoragePhase.failed) ...[
            const SizedBox(height: 13),
            _Composition(
              segments: buildStorageSegments(
                scan,
                store.scannedVolume,
                palette,
              ),
              theme: theme,
              palette: palette,
            ),
          ],
        ],
      ),
    );
  }
}

/// What the scan is doing, or what it came to.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.store, required this.theme});

  final StorageStore store;
  final MoonswingStyle theme;

  @override
  Widget build(BuildContext context) {
    final scan = store.scan;
    final style = TextStyle(
      fontSize: MoonswingFontSizes.body,
      fontFamily: theme.fontFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: theme.popupForeground.withValues(alpha: 0.6),
    );
    if (scan == null) {
      return Text('Nothing has been scanned yet.', style: style);
    }
    final tree = scan.tree;
    final counts =
        '${formatCounted(tree.filesOf(ScanTree.root), 'file')} · '
        '${formatCounted(tree.directoryCount, 'folder')}';

    switch (store.phase) {
      case StoragePhase.scanning:
        final path = scan.currentPath;
        return Row(
          children: [
            const MoonswingLoadingIndicator(size: 12),
            const SizedBox(width: 8),
            Text('Scanning · $counts', style: style),
            if (path != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _pathTail(abbreviateHome(path, store.home)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(
                    color: theme.popupForeground.withValues(alpha: 0.38),
                  ),
                ),
              ),
            ],
          ],
        );
      case StoragePhase.failed:
        return Row(
          children: [
            const MoonswingIcon(
              MoonswingGlyph.warning,
              size: 12,
              color: kMoonswingErrorColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                store.error ?? 'The scan could not run.',
                style: style.copyWith(color: theme.popupForeground),
              ),
            ),
          ],
        );
      case StoragePhase.idle:
      case StoragePhase.done:
      case StoragePhase.stopped:
        final notes = [
          counts,
          if (store.phase == StoragePhase.stopped)
            'stopped early'
          else
            'scanned in ${formatScanTime(scan.elapsed)}',
          if (tree.deniedCount > 0)
            '${formatCounted(tree.deniedCount, 'folder')} not readable',
          if (tree.mountCount > 0)
            '${formatCounted(tree.mountCount, 'other filesystem')} skipped',
        ];
        return Text(
          notes.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
    }
  }
}

/// The end of a path is the part that changes as a scan moves: a long one is
/// cut at the front.
String _pathTail(String path) =>
    path.length <= 56 ? path : '…${path.substring(path.length - 55)}';

/// The bar of what the space is made of, and its legend.
class _Composition extends StatelessWidget {
  const _Composition({
    required this.segments,
    required this.theme,
    required this.palette,
  });

  final List<StorageSegment> segments;
  final MoonswingStyle theme;
  final StoragePalette palette;

  @override
  Widget build(BuildContext context) {
    final total = segments.fold<double>(0, (sum, s) => sum + s.bytes);
    if (total <= 0) {
      return Container(
        height: 14,
        decoration: BoxDecoration(
          color: palette.track,
          borderRadius: BorderRadius.circular(4),
        ),
      );
    }
    // Flex is an integer: ten thousandths of the bar. A segment thinner than
    // one is in the legend and not in the bar.
    final drawn = [
      for (final segment in segments)
        if ((segment.bytes / total * 10000).round() >= 1) segment,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 14,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < drawn.length; i++) ...[
                  // Touching segments are told apart by a gap of the card,
                  // never an outline.
                  if (i > 0) const SizedBox(width: 2),
                  Flexible(
                    flex: (drawn[i].bytes / total * 10000).round(),
                    fit: FlexFit.tight,
                    child: MoonswingTooltip(
                      message: _describe(drawn[i], total),
                      delay: const Duration(milliseconds: 150),
                      child: ColoredBox(color: drawn[i].color),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 18,
          runSpacing: 5,
          children: [for (final segment in segments) _legend(segment)],
        ),
      ],
    );
  }

  static String _describe(StorageSegment segment, double total) {
    final files = segment.files;
    return [
      segment.label,
      formatBytes(segment.bytes.round()),
      formatShare(segment.bytes / total),
      if (files != null && files > 0) formatCounted(files, 'file'),
    ].join(' · ');
  }

  Widget _legend(StorageSegment segment) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: segment.color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        segment.label,
        style: TextStyle(
          fontSize: MoonswingFontSizes.secondary,
          fontFamily: theme.fontFamily,
          color: theme.popupForeground.withValues(alpha: 0.75),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        formatBytes(segment.bytes.round()),
        style: TextStyle(
          fontSize: MoonswingFontSizes.secondary,
          fontFamily: theme.fontFamily,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: theme.popupForeground,
        ),
      ),
    ],
  );
}
