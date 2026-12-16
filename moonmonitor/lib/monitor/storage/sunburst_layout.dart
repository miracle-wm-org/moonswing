// Where each arc of the sunburst goes: a pure function of the scanned tree
// and the folder at its centre.
//
// The folder's children are the first ring, largest first from twelve
// o'clock; each child's own children are the ring outside it, within its
// span. An arc too thin to see or hit is not drawn on its own: what a folder
// has in such slivers is one neutral arc at the end of its span, so a ring
// is always as full as the folder is. That pruning is also what bounds the
// work — a ring holds a few hundred arcs however many files are under it.

import 'dart:math' as math;

import 'package:moonmonitor/monitor/storage/storage_palette.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_tree.dart';

/// What an arc stands for.
enum SunburstArcKind {
  /// One node of the tree: a folder or a listed file.
  node,

  /// The files directly in a folder that are too small to be nodes.
  files,

  /// Everything in a folder too thin to draw on its own.
  rest,
}

class SunburstArc {
  const SunburstArc({
    required this.kind,
    required this.node,
    required this.parent,
    required this.top,
    required this.depth,
    required this.start,
    required this.sweep,
    required this.slot,
    required this.bytes,
  });

  final SunburstArcKind kind;

  /// The tree node, for [SunburstArcKind.node]; -1 otherwise.
  final int node;

  /// The folder this arc is inside.
  final int parent;

  /// The first-ring entry this arc is under — its own [entryKey] at depth 1.
  final int top;

  /// 1 for the first ring.
  final int depth;

  /// Radians clockwise from twelve o'clock.
  final double start;
  final double sweep;

  /// The palette slot, or -1 for neutral.
  final int slot;
  final double bytes;

  double get end => start + sweep;

  /// What the list beside the chart calls this arc's row: the node, or
  /// [kFilesEntryKey] / [kRestEntryKey].
  int get entryKey => switch (kind) {
    SunburstArcKind.node => node,
    SunburstArcKind.files => kFilesEntryKey,
    SunburstArcKind.rest => kRestEntryKey,
  };
}

/// The key of a folder's "smaller files" entry.
const int kFilesEntryKey = -1;

/// The key of a ring's "everything too thin to draw" arc. Not a row.
const int kRestEntryKey = -2;

/// How many rings are drawn.
const int kSunburstDepth = 4;

/// The thinnest arc drawn on its own: about two thirds of a degree.
const double kSunburstMinSweep = 0.012;

class SunburstLayout {
  const SunburstLayout._(this.focus, this.total, this.rings);

  /// The folder at the centre.
  final int focus;

  /// Its bytes: what a full turn stands for.
  final double total;

  /// The arcs of each ring, the first ring first, each in angle order.
  final List<List<SunburstArc>> rings;

  bool get isEmpty => rings.isEmpty || rings.first.isEmpty;

  static SunburstLayout compute(
    ScanTree tree,
    int focus, {
    int maxDepth = kSunburstDepth,
    double minSweep = kSunburstMinSweep,
  }) {
    final rings = [for (var i = 0; i < maxDepth; i++) <SunburstArc>[]];
    final total = tree.bytesOf(focus);
    if (total > 0) {
      _fill(tree, rings, focus, 1, 0, 2 * math.pi, -1, 0, maxDepth, minSweep);
    }
    return SunburstLayout._(focus, total, rings);
  }

  static void _fill(
    ScanTree tree,
    List<List<SunburstArc>> rings,
    int folder,
    int depth,
    double start,
    double sweep,
    int slot,
    int top,
    int maxDepth,
    double minSweep,
  ) {
    final total = tree.bytesOf(folder);
    if (total <= 0) return;
    final ring = rings[depth - 1];
    final children = tree.childrenOf(folder);
    var angle = start;
    var rest = 0.0;
    var rank = 0;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      final bytes = tree.bytesOf(child);
      final span = sweep * bytes / total;
      if (span < minSweep) {
        // Largest first, so everything from here on is thinner still.
        for (var j = i; j < children.length; j++) {
          rest += tree.bytesOf(children[j]);
        }
        break;
      }
      final childSlot = depth == 1 ? (rank < kStorageSlots ? rank : -1) : slot;
      final childTop = depth == 1 ? child : top;
      ring.add(
        SunburstArc(
          kind: SunburstArcKind.node,
          node: child,
          parent: folder,
          top: childTop,
          depth: depth,
          start: angle,
          sweep: span,
          slot: childSlot,
          bytes: bytes,
        ),
      );
      if (depth < maxDepth && tree.kindOf(child) != ScanNodeKind.file) {
        _fill(
          tree,
          rings,
          child,
          depth + 1,
          angle,
          span,
          childSlot,
          childTop,
          maxDepth,
          minSweep,
        );
      }
      angle += span;
      rank++;
    }

    final small = tree.smallBytesOf(folder);
    final smallSpan = sweep * small / total;
    if (smallSpan >= minSweep) {
      ring.add(
        SunburstArc(
          kind: SunburstArcKind.files,
          node: -1,
          parent: folder,
          top: depth == 1 ? kFilesEntryKey : top,
          depth: depth,
          start: angle,
          sweep: smallSpan,
          // A folder's loose files are part of the folder: its colour, where
          // it has one. At the centre folder itself they are nobody's.
          slot: depth == 1 ? -1 : slot,
          bytes: small,
        ),
      );
      angle += smallSpan;
    } else {
      rest += small;
    }

    final restSpan = sweep * rest / total;
    // Half the floor: the lump is worth showing sooner than any one of its
    // parts was.
    if (restSpan >= minSweep / 2) {
      ring.add(
        SunburstArc(
          kind: SunburstArcKind.rest,
          node: -1,
          parent: folder,
          top: depth == 1 ? kRestEntryKey : top,
          depth: depth,
          start: angle,
          sweep: restSpan,
          slot: depth == 1 ? -1 : slot,
          bytes: rest,
        ),
      );
    }
  }

  /// The arc of ring [depth] (1 is the first) under [angle], or null where
  /// that part of the ring is empty.
  SunburstArc? arcAt(int depth, double angle) {
    if (depth < 1 || depth > rings.length) return null;
    final ring = rings[depth - 1];
    var low = 0;
    var high = ring.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final arc = ring[mid];
      if (angle < arc.start) {
        high = mid - 1;
      } else if (angle >= arc.end) {
        low = mid + 1;
      } else {
        return arc;
      }
    }
    return null;
  }
}
