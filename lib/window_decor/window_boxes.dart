/// Where the windows are: miracle's tree read down to one rectangle a window.
///
/// `window_decor` draws *on other programs' windows*, and nothing in Wayland
/// tells a client where those are — the shell's own surfaces are placed for it
/// and it never learns a neighbour's geometry. Miracle's IPC does: `GET_TREE`
/// carries every container's place in the compositor's logical coordinates,
/// which is what this file reads. So the whole feature is miracle's, and on any
/// other compositor there is nothing to draw on.
///
/// What the tree says is not uniform, which is why the reading is here and
/// pinned by a test rather than spread through a painter:
///
///  * a **tiled** leaf's `rect` is its slot, gaps included, and `window_rect`
///    is the window *within* that slot;
///  * a **floating** container's `rect` is the window and `window_rect` is the
///    same thing again in *absolute* coordinates — and it reports itself
///    `visible` whatever workspace it is on, so visibility is the workspace's
///    to say;
///  * a leaf in a stacked or tabbed parent is `visible` only while it is the
///    one showing;
///  * a workspace with a fullscreen window shows nothing else.
///
/// Pure: `package:miracle`'s node types in, plain values out.
library;

import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;
import 'package:miracle/miracle.dart' hide Rect;
import 'package:miracle/miracle.dart' as miracle show Rect;

/// One window, as much of it as a decoration needs.
@immutable
class WindowBox {
  const WindowBox({
    required this.id,
    required this.rect,
    required this.output,
    this.floating = false,
    this.visible = true,
    this.moves = 0,
  });

  /// Miracle's container id: stable for the window's life.
  final int id;

  /// The window itself, in the compositor's logical coordinates.
  final Rect rect;

  /// The connector name of the output its workspace is on.
  final String output;

  /// Whether it floats above the tiled windows.
  final bool floating;

  /// Whether it is on screen at all: on a showing workspace, not hidden behind
  /// a tab, and not under somebody's fullscreen window.
  final bool visible;

  /// How many times the compositor has *said* this window moved.
  ///
  /// A count beside [rect] because the two disagree in exactly the case that
  /// matters: a tiled window dragged out of its slot and dropped back reports
  /// a `move` and the rectangle it always had.
  final int moves;

  WindowBox moved(int moves) => WindowBox(
    id: id,
    rect: rect,
    output: output,
    floating: floating,
    visible: visible,
    moves: moves,
  );

  @override
  bool operator ==(Object other) =>
      other is WindowBox &&
      other.id == id &&
      other.rect == rect &&
      other.output == output &&
      other.floating == floating &&
      other.visible == visible &&
      other.moves == moves;

  @override
  int get hashCode => Object.hash(id, rect, output, floating, visible, moves);

  @override
  String toString() =>
      'WindowBox($id, $rect, $output'
      '${floating ? ', floating' : ''}'
      '${visible ? '' : ', hidden'}, moves: $moves)';
}

/// Every window the compositor has, and the outputs they are laid out on.
@immutable
class WindowScene {
  const WindowScene({this.windows = const [], this.outputs = const {}});

  static const WindowScene empty = WindowScene();

  /// Bottom to top: the tiled windows of a workspace, then its floating ones
  /// with the focused one last. Hidden windows are listed too — see
  /// [WindowBox.visible].
  final List<WindowBox> windows;

  /// Each output's place in the same coordinates, by connector name.
  final Map<String, Rect> outputs;

  /// Whether anything on screen floats — the one case the compositor does not
  /// report a move for until it is over.
  bool get hasVisibleFloating =>
      windows.any((window) => window.floating && window.visible);

  /// The windows on [output], in that output's own coordinates.
  ///
  /// [fallbackOrigin] is where the caller believes the output is, for a tree
  /// that does not list it. With no [output] at all — a monitor GDK could name
  /// no connector for — a scene with one output is that output, and one with
  /// several answers nothing rather than guess.
  List<WindowBox> on(String? output, {Offset? fallbackOrigin}) {
    var name = output;
    if (name == null || name.isEmpty) {
      if (outputs.length != 1) return const [];
      name = outputs.keys.single;
    }
    final origin = outputs[name]?.topLeft ?? fallbackOrigin;
    if (origin == null) return const [];
    return [
      for (final window in windows)
        if (window.output == name)
          WindowBox(
            id: window.id,
            rect: window.rect.shift(-origin),
            output: name,
            floating: window.floating,
            visible: window.visible,
            moves: window.moves,
          ),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is WindowScene &&
      listEquals(other.windows, windows) &&
      mapEquals(other.outputs, outputs);

  @override
  int get hashCode => Object.hash(Object.hashAll(windows), outputs.length);
}

Rect _rect(miracle.Rect rect) => Rect.fromLTWH(
  rect.x.toDouble(),
  rect.y.toDouble(),
  rect.width.toDouble(),
  rect.height.toDouble(),
);

/// The window a container is, in the compositor's coordinates.
///
/// Falls back to the container's own `rect` wherever `window_rect` is empty:
/// a rectangle a little generous is a decoration a few pixels out, and no
/// rectangle is a window with none.
Rect windowRectOf(ContainerNode node) {
  final slot = _rect(node.rect);
  final inner = node.windowRect;
  if (inner.width <= 0 || inner.height <= 0) return slot;
  if (node.isFloating) return _rect(inner);
  return Rect.fromLTWH(
    slot.left + inner.x,
    slot.top + inner.y,
    inner.width.toDouble(),
    inner.height.toDouble(),
  );
}

/// A container with nothing inside it is a window: a split is in the tree
/// only for as long as it holds one. Not `window`, which miracle sends as 0
/// for a floating container, and not `app_id`, which a window need not have.
bool _isWindow(ContainerNode node) =>
    node.nodes.isEmpty &&
    node.floatingNodes.isEmpty &&
    node.rect.width > 0 &&
    node.rect.height > 0;

/// Reads [tree] into a [WindowScene].
///
/// [moves] is each window's count of reported moves so far, by id; a window
/// not in it has none.
WindowScene readWindowScene(BaseNode tree, {Map<int, int> moves = const {}}) {
  final outputs = <String, Rect>{};
  for (final output in tree.outputs) {
    if (output.name.isEmpty) continue;
    outputs[output.name] = _rect(output.rect);
  }

  final windows = <WindowBox>[];
  for (final workspace in tree.workspaces) {
    final tiled = <ContainerNode>[];
    final floating = <ContainerNode>[];
    void collect(BaseNode node, {required bool floats}) {
      if (node is ContainerNode && _isWindow(node)) {
        (floats || node.isFloating ? floating : tiled).add(node);
        return;
      }
      for (final child in node.nodes) {
        collect(child, floats: floats);
      }
      for (final child in node.floatingNodes) {
        collect(child, floats: true);
      }
    }

    for (final child in workspace.nodes) {
      collect(child, floats: false);
    }
    for (final child in workspace.floatingNodes) {
      collect(child, floats: true);
    }

    // The focused floating window is the one on top; miracle keeps no other
    // order among them that the tree shows.
    final focused = floating.where((node) => node.focused).toList();
    floating
      ..removeWhere((node) => node.focused)
      ..addAll(focused);

    final covered = [...tiled, ...floating].any((node) => node.isFullscreen);
    final showing = workspace.visible && !covered;

    for (final node in tiled) {
      windows.add(
        WindowBox(
          id: node.id,
          rect: windowRectOf(node),
          output: workspace.output,
          visible: showing && node.visible,
          moves: moves[node.id] ?? 0,
        ),
      );
    }
    for (final node in floating) {
      windows.add(
        WindowBox(
          id: node.id,
          rect: windowRectOf(node),
          output: workspace.output,
          floating: true,
          visible: showing,
          moves: moves[node.id] ?? 0,
        ),
      );
    }
  }
  return WindowScene(
    windows: List.unmodifiable(windows),
    outputs: Map.unmodifiable(outputs),
  );
}

/// For each of [windows], the rectangles of the windows drawn over it.
///
/// What a decoration on window *i* has to be cut away from: [windows] is bottom
/// to top, so that is every visible window after it that overlaps. Tiled
/// windows never overlap one another, so for most of a screen this is empty.
List<List<Rect>> coveringRects(List<WindowBox> windows) => [
  for (var i = 0; i < windows.length; i++)
    [
      for (var j = i + 1; j < windows.length; j++)
        if (windows[j].visible && windows[j].rect.overlaps(windows[i].rect))
          windows[j].rect,
    ],
];
