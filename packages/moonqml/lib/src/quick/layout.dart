/// Positioners (`Row`, `Column`, `Grid`, `Flow`) and QtQuick.Layouts
/// (`RowLayout`, `ColumnLayout`, `GridLayout`, `StackLayout`).
///
/// Each is one [Reaction] that reads its children's sizes and writes their
/// places — and, for a layout, their sizes too.
library;

import 'dart:math' as math;

import '../engine/core.dart';
import '../js/values.dart';
import 'item.dart';

// ---------------------------------------------------------------------------
// Positioners
// ---------------------------------------------------------------------------

abstract class Positioner extends QuickItem {
  Positioner(super.engine) {
    spacing = define('spacing', 0.0, kind: PropKind.real);
    for (final name in const [
      'padding', 'leftPadding', 'rightPadding', 'topPadding', 'bottomPadding', //
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    layoutDirection = define('layoutDirection', 0, kind: PropKind.integer);
    define('effectiveLayoutDirection', 0, kind: PropKind.integer);
    for (final name in const ['add', 'move', 'populate']) {
      define(name, null, kind: PropKind.object);
    }
    method('forceLayout', (_) {
      _reaction.run();
      return undefined;
    });
    signal('positioningComplete');
    _reaction = Reaction(engine, () {
      if (!isDestroyed) arrangeChildren();
    })
      ..start();
  }

  late final Prop spacing, layoutDirection;
  late final Reaction _reaction;

  double padding(String side) {
    final p = props[side]!;
    return p.isSet ? p.number : props['padding']!.number;
  }

  /// The children that take a place: shown, and with some size.
  List<QuickItem> positioned() {
    children.value;
    return [
      for (final c in childItems)
        if (!c.ignoredByLayouts &&
            c.visible.flag &&
            c.width.number > 0 &&
            c.height.number > 0)
          c,
    ];
  }

  void arrangeChildren();

  @override
  void onDestroy() {
    _reaction.dispose();
    super.onDestroy();
  }
}

class QuickRow extends Positioner {
  QuickRow(super.engine);

  @override
  void arrangeChildren() {
    final items = positioned();
    final gap = spacing.number;
    final lp = padding('leftPadding'), rp = padding('rightPadding');
    final tp = padding('topPadding'), bp = padding('bottomPadding');
    var total = 0.0, tallest = 0.0;
    for (final c in items) {
      total += c.width.number;
      tallest = math.max(tallest, c.height.number);
    }
    if (items.length > 1) total += gap * (items.length - 1);
    implicitWidth.store(total + lp + rp);
    implicitHeight.store(tallest + tp + bp);
    final rtl = layoutDirection.integer == 1;
    var at = lp;
    for (final c in items) {
      final w = c.width.number;
      c.x.store(rtl ? width.number - at - w : at);
      if (tp != 0) c.y.store(tp);
      at += w + gap;
    }
  }
}

class QuickColumn extends Positioner {
  QuickColumn(super.engine);

  @override
  void arrangeChildren() {
    final items = positioned();
    final gap = spacing.number;
    final lp = padding('leftPadding'), rp = padding('rightPadding');
    final tp = padding('topPadding'), bp = padding('bottomPadding');
    var total = 0.0, widest = 0.0;
    for (final c in items) {
      total += c.height.number;
      widest = math.max(widest, c.width.number);
    }
    if (items.length > 1) total += gap * (items.length - 1);
    implicitWidth.store(widest + lp + rp);
    implicitHeight.store(total + tp + bp);
    var at = tp;
    for (final c in items) {
      c.y.store(at);
      if (lp != 0) c.x.store(lp);
      at += c.height.number + gap;
    }
  }
}

class QuickGrid extends Positioner {
  QuickGrid(super.engine) {
    rows = define('rows', 0, kind: PropKind.integer);
    columns = define('columns', 0, kind: PropKind.integer);
    rowSpacing = define('rowSpacing', 0.0, kind: PropKind.real);
    columnSpacing = define('columnSpacing', 0.0, kind: PropKind.real);
    flow = define('flow', 0, kind: PropKind.integer);
    define('horizontalItemAlignment', 1, kind: PropKind.integer);
    define('verticalItemAlignment', 0x20, kind: PropKind.integer);
  }

  late final Prop rows, columns, rowSpacing, columnSpacing, flow;

  @override
  void arrangeChildren() {
    final items = positioned();
    final lp = padding('leftPadding'), tp = padding('topPadding');
    final rp = padding('rightPadding'), bp = padding('bottomPadding');
    final gapX = columnSpacing.isSet ? columnSpacing.number : spacing.number;
    final gapY = rowSpacing.isSet ? rowSpacing.number : spacing.number;
    var cols = columns.integer, rws = rows.integer;
    if (cols <= 0 && rws <= 0) cols = 4;
    if (cols <= 0) cols = (items.length / rws).ceil();
    if (rws <= 0) rws = (items.length / cols).ceil();
    if (cols <= 0 || rws <= 0) {
      implicitWidth.store(lp + rp);
      implicitHeight.store(tp + bp);
      return;
    }
    final topToBottom = flow.integer == 1;
    final colWidths = List<double>.filled(cols, 0);
    final rowHeights = List<double>.filled(rws, 0);
    (int, int) cell(int i) =>
        topToBottom ? (i % rws, i ~/ rws) : (i ~/ cols, i % cols);
    for (var i = 0; i < items.length; i++) {
      final (r, c) = cell(i);
      if (r >= rws || c >= cols) break;
      colWidths[c] = math.max(colWidths[c], items[i].width.number);
      rowHeights[r] = math.max(rowHeights[r], items[i].height.number);
    }
    final hAlign = props['horizontalItemAlignment']!.integer;
    final vAlign = props['verticalItemAlignment']!.integer;
    for (var i = 0; i < items.length; i++) {
      final (r, c) = cell(i);
      if (r >= rws || c >= cols) break;
      var cx = lp, cy = tp;
      for (var k = 0; k < c; k++) {
        cx += colWidths[k] + gapX;
      }
      for (var k = 0; k < r; k++) {
        cy += rowHeights[k] + gapY;
      }
      final item = items[i];
      final freeX = colWidths[c] - item.width.number;
      final freeY = rowHeights[r] - item.height.number;
      item.x.store(cx + (hAlign & 2 != 0 ? freeX : (hAlign & 4 != 0 ? freeX / 2 : 0)));
      item.y.store(
          cy + (vAlign & 0x40 != 0 ? freeY : (vAlign & 0x80 != 0 ? freeY / 2 : 0)));
    }
    final usedCols = math.min(cols, topToBottom ? (items.length / rws).ceil() : items.length);
    final usedRows = math.min(rws, topToBottom ? items.length : (items.length / cols).ceil());
    var w = 0.0, h = 0.0;
    for (var k = 0; k < usedCols; k++) {
      w += colWidths[k] + (k > 0 ? gapX : 0);
    }
    for (var k = 0; k < usedRows; k++) {
      h += rowHeights[k] + (k > 0 ? gapY : 0);
    }
    implicitWidth.store(w + lp + rp);
    implicitHeight.store(h + tp + bp);
  }
}

class QuickFlow extends Positioner {
  QuickFlow(super.engine) {
    flow = define('flow', 0, kind: PropKind.integer);
  }

  late final Prop flow;

  @override
  void arrangeChildren() {
    final items = positioned();
    final gap = spacing.number;
    final lp = padding('leftPadding'), tp = padding('topPadding');
    final rp = padding('rightPadding'), bp = padding('bottomPadding');
    final limit = width.isSet || widthControlled
        ? width.number - lp - rp
        : double.infinity;
    var cx = 0.0, cy = 0.0, line = 0.0, widest = 0.0;
    for (final c in items) {
      final w = c.width.number, h = c.height.number;
      if (cx > 0 && cx + w > limit) {
        cx = 0;
        cy += line + gap;
        line = 0;
      }
      c.x.store(lp + cx);
      c.y.store(tp + cy);
      cx += w + gap;
      line = math.max(line, h);
      widest = math.max(widest, cx - gap);
    }
    implicitWidth.store(widest + lp + rp);
    implicitHeight.store(cy + line + tp + bp);
  }
}

// ---------------------------------------------------------------------------
// Layouts
// ---------------------------------------------------------------------------

/// `Layout.fillWidth` and the rest, attached to a layout's child.
class LayoutAttached extends QmlObject {
  LayoutAttached(super.engine) {
    fillWidth = define('fillWidth', undefined);
    fillHeight = define('fillHeight', undefined);
    for (final name in const [
      'preferredWidth', 'preferredHeight', 'minimumWidth', 'minimumHeight', //
      'maximumWidth', 'maximumHeight',
    ]) {
      define(name, -1.0, kind: PropKind.real);
    }
    alignment = define('alignment', 0, kind: PropKind.integer);
    for (final name in const [
      'margins', 'leftMargin', 'rightMargin', 'topMargin', 'bottomMargin', //
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    row = define('row', -1, kind: PropKind.integer);
    column = define('column', -1, kind: PropKind.integer);
    rowSpan = define('rowSpan', 1, kind: PropKind.integer);
    columnSpan = define('columnSpan', 1, kind: PropKind.integer);
    define('horizontalStretchFactor', -1, kind: PropKind.integer);
    define('verticalStretchFactor', -1, kind: PropKind.integer);
    define('useDefaultSizePolicy', 0, kind: PropKind.integer);
  }

  late final Prop fillWidth, fillHeight, alignment, row, column, rowSpan;
  late final Prop columnSpan;

  double margin(String side) {
    final p = props[side]!;
    return p.isSet ? p.number : props['margins']!.number;
  }
}

final QmlTypeInfo layoutType = QmlTypeInfo(
  'Layout',
  attached: (engine, target) => LayoutAttached(engine),
  enums: const {'FixedSize': 0, 'StretchSize': 1},
);

/// How one child wants to be sized along one axis.
class _Hint {
  _Hint(this.min, this.pref, this.max, this.fill, this.stretch);
  final double min, pref, max;
  final bool fill;
  final int stretch;
}

_Hint _hint(QuickItem c, LayoutAttached? a, {required bool horizontal}) {
  final fillValue = (horizontal ? a?.fillWidth : a?.fillHeight)?.value;
  final fill = fillValue is bool ? fillValue : c.fillsLayoutByDefault;
  final side = horizontal ? 'Width' : 'Height';
  final preferred = a?.props['preferred$side']!.number ?? -1;
  final implicit = (horizontal ? c.implicitWidth : c.implicitHeight).number;
  final own = horizontal ? c.width : c.height;
  var pref = preferred >= 0
      ? preferred
      : (implicit > 0 ? implicit : (own.isSet ? own.number : 0.0));
  final minimum = a?.props['minimum$side']!.number ?? -1;
  final maximum = a?.props['maximum$side']!.number ?? -1;
  final min = minimum >= 0 ? minimum : (fill ? 0.0 : pref);
  var max = maximum >= 0 ? maximum : (fill ? double.infinity : pref);
  if (max < min) max = min;
  pref = pref.clamp(min, max).toDouble();
  final stretch = a?.props[horizontal
          ? 'horizontalStretchFactor'
          : 'verticalStretchFactor']!
      .integer;
  return _Hint(min, pref, max, fill, stretch ?? -1);
}

/// Shares [available] among cells with these hints: each gets its preferred
/// size, and what is left over goes to the ones that fill — or, where none
/// does, to all of them evenly. Too little shrinks the fillers first.
List<double> _distribute(List<_Hint> hints, double available) {
  final sizes = [for (final h in hints) h.pref];
  var extra = available - sizes.fold(0.0, (a, b) => a + b);
  if (extra.abs() < 0.001 || hints.isEmpty) return sizes;
  if (extra > 0) {
    final fillers = [
      for (var i = 0; i < hints.length; i++)
        if (hints[i].fill) i,
    ];
    if (fillers.isEmpty) return sizes;
    var open = List<int>.of(fillers);
    while (extra > 0.001 && open.isNotEmpty) {
      final weights = [
        for (final i in open) hints[i].stretch > 0 ? hints[i].stretch : 1,
      ];
      final totalWeight = weights.fold(0, (a, b) => a + b);
      final next = <int>[];
      var used = 0.0;
      for (var k = 0; k < open.length; k++) {
        final i = open[k];
        final share = extra * weights[k] / totalWeight;
        final grown = math.min(hints[i].max, sizes[i] + share);
        used += grown - sizes[i];
        sizes[i] = grown;
        if (grown < hints[i].max) next.add(i);
      }
      extra -= used;
      if (used < 0.001) break;
      open = next;
    }
  } else {
    var open = [
      for (var i = 0; i < hints.length; i++)
        if (sizes[i] > hints[i].min) i,
    ];
    var deficit = -extra;
    while (deficit > 0.001 && open.isNotEmpty) {
      final share = deficit / open.length;
      final next = <int>[];
      var used = 0.0;
      for (final i in open) {
        final shrunk = math.max(hints[i].min, sizes[i] - share);
        used += sizes[i] - shrunk;
        sizes[i] = shrunk;
        if (shrunk > hints[i].min) next.add(i);
      }
      deficit -= used;
      if (used < 0.001) break;
      open = next;
    }
  }
  return sizes;
}

abstract class QuickLayout extends QuickItem {
  QuickLayout(super.engine) {
    define('layoutDirection', 0, kind: PropKind.integer);
    define('uniformCellSizes', false, kind: PropKind.boolean);
    _reaction = Reaction(engine, () {
      if (!isDestroyed) arrange();
    })
      ..start();
  }

  late final Reaction _reaction;
  final Set<QuickItem> _managed = {};

  @override
  bool get fillsLayoutByDefault => true;

  LayoutAttached? attachedOf(QuickItem c) =>
      c.attachedIfAny(layoutType) as LayoutAttached?;

  List<QuickItem> arranged() {
    children.value;
    final items = [
      for (final c in childItems)
        if (!c.ignoredByLayouts && c.visible.flag) c,
    ];
    // An item that has left the layout takes its own size back.
    for (final old in _managed.toList()) {
      if (!items.contains(old)) {
        _managed.remove(old);
        if (!old.isDestroyed) {
          old.layoutManaged = false;
          old.releaseControlledSize();
        }
      }
    }
    for (final c in items) {
      if (_managed.add(c)) c.layoutManaged = true;
    }
    return items;
  }

  /// Places [c] in a cell, sized by its hints across the cell.
  void place(QuickItem c, LayoutAttached? a,
      {required double cellX,
      required double cellY,
      required double cellW,
      required double cellH,
      double? w,
      double? h}) {
    final lm = a?.margin('leftMargin') ?? 0, rm = a?.margin('rightMargin') ?? 0;
    final tm = a?.margin('topMargin') ?? 0, bm = a?.margin('bottomMargin') ?? 0;
    final innerW = math.max(0.0, cellW - lm - rm);
    final innerH = math.max(0.0, cellH - tm - bm);
    double size(double? given, double inner, bool horizontal) {
      if (given != null) return math.min(given, math.max(inner, 0.0));
      final hint = _hint(c, a, horizontal: horizontal);
      if (hint.fill) return inner.clamp(hint.min, hint.max).toDouble();
      return hint.pref;
    }

    final cw = size(w, innerW, true);
    final ch = size(h, innerH, false);
    final align = a?.alignment.integer ?? 0;
    final dx = align & 2 != 0
        ? innerW - cw
        : (align & 4 != 0 ? (innerW - cw) / 2 : 0.0);
    final dy = align & 0x20 != 0
        ? 0.0
        : (align & 0x40 != 0 ? innerH - ch : (innerH - ch) / 2);
    c.setControlledWidth(cw);
    c.setControlledHeight(ch);
    c.x.store(cellX + lm + dx);
    c.y.store(cellY + tm + dy);
  }

  void arrange();

  @override
  void onDestroy() {
    _reaction.dispose();
    super.onDestroy();
  }
}

class LinearLayout extends QuickLayout {
  LinearLayout(super.engine, {required this.horizontal}) {
    spacing = define('spacing', 5.0, kind: PropKind.real);
  }

  final bool horizontal;
  late final Prop spacing;

  @override
  void arrange() {
    final items = arranged();
    final gap = spacing.number;
    final attached = [for (final c in items) attachedOf(c)];
    final hints = <_Hint>[];
    var cross = 0.0, total = 0.0;
    for (var i = 0; i < items.length; i++) {
      final a = attached[i];
      final along = _hint(items[i], a, horizontal: horizontal);
      final across = _hint(items[i], a, horizontal: !horizontal);
      final ms = horizontal
          ? (a?.margin('leftMargin') ?? 0) + (a?.margin('rightMargin') ?? 0)
          : (a?.margin('topMargin') ?? 0) + (a?.margin('bottomMargin') ?? 0);
      final mc = horizontal
          ? (a?.margin('topMargin') ?? 0) + (a?.margin('bottomMargin') ?? 0)
          : (a?.margin('leftMargin') ?? 0) + (a?.margin('rightMargin') ?? 0);
      // The cell holds the item and its margins.
      hints.add(_Hint(along.min + ms, along.pref + ms, along.max + ms,
          along.fill, along.stretch));
      total += along.pref + ms;
      cross = math.max(cross, across.pref + mc);
    }
    if (items.length > 1) total += gap * (items.length - 1);
    if (horizontal) {
      implicitWidth.store(total);
      implicitHeight.store(cross);
    } else {
      implicitWidth.store(cross);
      implicitHeight.store(total);
    }
    if (items.isEmpty) return;
    final length = (horizontal ? width : height).number;
    final breadth = (horizontal ? height : width).number;
    final available = length - gap * (items.length - 1);
    final sizes = _distribute(hints, available);
    // With nothing to take the slack, the cells share it and the items sit
    // at the start of theirs.
    final used = sizes.fold(0.0, (a, b) => a + b);
    final slack = hints.any((h) => h.fill) ? 0.0 : (available - used);
    final each = slack > 0 ? slack / items.length : 0.0;
    final rtl = horizontal && props['layoutDirection']!.integer == 1;
    var at = 0.0;
    for (var i = 0; i < items.length; i++) {
      final cell = sizes[i] + each;
      final a = attached[i];
      final ms = horizontal
          ? (a?.margin('leftMargin') ?? 0) + (a?.margin('rightMargin') ?? 0)
          : (a?.margin('topMargin') ?? 0) + (a?.margin('bottomMargin') ?? 0);
      final itemLength = math.max(0.0, sizes[i] - ms);
      if (horizontal) {
        place(items[i], a,
            cellX: rtl ? length - at - cell : at,
            cellY: 0,
            cellW: cell,
            cellH: breadth,
            w: itemLength);
      } else {
        place(items[i], a,
            cellX: 0, cellY: at, cellW: breadth, cellH: cell, h: itemLength);
      }
      at += cell + gap;
    }
  }
}

class GridLayout extends QuickLayout {
  GridLayout(super.engine) {
    rows = define('rows', 0, kind: PropKind.integer);
    columns = define('columns', 0, kind: PropKind.integer);
    rowSpacing = define('rowSpacing', 5.0, kind: PropKind.real);
    columnSpacing = define('columnSpacing', 5.0, kind: PropKind.real);
    flow = define('flow', 0, kind: PropKind.integer);
  }

  late final Prop rows, columns, rowSpacing, columnSpacing, flow;

  @override
  void arrange() {
    final items = arranged();
    final gapX = columnSpacing.number, gapY = rowSpacing.number;
    final topToBottom = flow.integer == 1;
    final maxCols = columns.integer > 0 ? columns.integer : 1 << 20;
    final maxRows = rows.integer > 0 ? rows.integer : 1 << 20;
    final taken = <int>{};
    int key(int r, int c) => r * 100003 + c;
    final cells = <(int r, int c, int rs, int cs)>[];
    var nextR = 0, nextC = 0;
    for (final item in items) {
      final a = attachedOf(item);
      final rs = math.max(1, a?.rowSpan.integer ?? 1);
      final cs = math.max(1, a?.columnSpan.integer ?? 1);
      var r = a?.row.integer ?? -1, c = a?.column.integer ?? -1;
      if (r < 0 || c < 0) {
        // The next free cell in flow order.
        while (true) {
          if (topToBottom) {
            if (nextR >= maxRows) {
              nextR = 0;
              nextC++;
            }
          } else if (nextC >= maxCols) {
            nextC = 0;
            nextR++;
          }
          if (!taken.contains(key(nextR, nextC))) break;
          if (topToBottom) {
            nextR++;
          } else {
            nextC++;
          }
        }
        r = r < 0 ? nextR : r;
        c = c < 0 ? nextC : c;
      }
      for (var i = 0; i < rs; i++) {
        for (var j = 0; j < cs; j++) {
          taken.add(key(r + i, c + j));
        }
      }
      cells.add((r, c, rs, cs));
    }
    var colCount = 0, rowCount = 0;
    for (final (r, c, rs, cs) in cells) {
      colCount = math.max(colCount, c + cs);
      rowCount = math.max(rowCount, r + rs);
    }
    if (colCount == 0 || rowCount == 0) {
      implicitWidth.store(0.0);
      implicitHeight.store(0.0);
      return;
    }
    List<_Hint> tracks(int count, bool horizontal) {
      final min = List<double>.filled(count, 0);
      final pref = List<double>.filled(count, 0);
      final fill = List<bool>.filled(count, false);
      for (var i = 0; i < items.length; i++) {
        final (r, c, rs, cs) = cells[i];
        final start = horizontal ? c : r;
        final span = horizontal ? cs : rs;
        final a = attachedOf(items[i]);
        final hint = _hint(items[i], a, horizontal: horizontal);
        final margins = horizontal
            ? (a?.margin('leftMargin') ?? 0) + (a?.margin('rightMargin') ?? 0)
            : (a?.margin('topMargin') ?? 0) + (a?.margin('bottomMargin') ?? 0);
        for (var k = start; k < start + span; k++) {
          if (hint.fill) fill[k] = true;
          pref[k] = math.max(pref[k], (hint.pref + margins) / span);
          min[k] = math.max(min[k], (hint.min + margins) / span);
        }
      }
      return [
        for (var k = 0; k < count; k++)
          _Hint(min[k], pref[k], fill[k] ? double.infinity : pref[k], fill[k], -1),
      ];
    }

    final colHints = tracks(colCount, true);
    final rowHints = tracks(rowCount, false);
    implicitWidth.store(
        colHints.fold(0.0, (a, h) => a + h.pref) + gapX * (colCount - 1));
    implicitHeight.store(
        rowHints.fold(0.0, (a, h) => a + h.pref) + gapY * (rowCount - 1));
    List<double> share(List<_Hint> hints, double available) {
      final sizes = _distribute(hints, available);
      if (!hints.any((h) => h.fill)) {
        final slack = available - sizes.fold(0.0, (a, b) => a + b);
        if (slack > 0) {
          for (var i = 0; i < sizes.length; i++) {
            sizes[i] += slack / sizes.length;
          }
        }
      }
      return sizes;
    }

    final colWidths = share(colHints, width.number - gapX * (colCount - 1));
    final rowHeights = share(rowHints, height.number - gapY * (rowCount - 1));
    for (var i = 0; i < items.length; i++) {
      final (r, c, rs, cs) = cells[i];
      var cx = 0.0, cy = 0.0, cw = 0.0, ch = 0.0;
      for (var k = 0; k < c; k++) {
        cx += colWidths[k] + gapX;
      }
      for (var k = 0; k < r; k++) {
        cy += rowHeights[k] + gapY;
      }
      for (var k = c; k < c + cs; k++) {
        cw += colWidths[k] + (k > c ? gapX : 0);
      }
      for (var k = r; k < r + rs; k++) {
        ch += rowHeights[k] + (k > r ? gapY : 0);
      }
      place(items[i], attachedOf(items[i]),
          cellX: cx, cellY: cy, cellW: cw, cellH: ch);
    }
  }
}

class StackLayout extends QuickLayout {
  StackLayout(super.engine) {
    currentIndex = define('currentIndex', 0, kind: PropKind.integer);
    count = define('count', 0, kind: PropKind.integer, readOnly: true);
  }

  late final Prop currentIndex, count;

  @override
  void arrange() {
    children.value;
    final items = [
      for (final c in childItems)
        if (!c.ignoredByLayouts) c,
    ];
    count.store(items.length);
    final current = currentIndex.integer;
    var w = 0.0, h = 0.0;
    for (var i = 0; i < items.length; i++) {
      final c = items[i];
      w = math.max(w, _hint(c, attachedOf(c), horizontal: true).pref);
      h = math.max(h, _hint(c, attachedOf(c), horizontal: false).pref);
      c.visible.store(i == current);
      c.layoutManaged = true;
      c.setControlledWidth(width.number);
      c.setControlledHeight(height.number);
      c.x.store(0.0);
      c.y.store(0.0);
    }
    implicitWidth.store(w);
    implicitHeight.store(h);
  }
}

/// An index into a list of children, clamped.
int clampIndex(Object? value, int length) =>
    length == 0 ? -1 : toInt(value).clamp(0, length - 1);
