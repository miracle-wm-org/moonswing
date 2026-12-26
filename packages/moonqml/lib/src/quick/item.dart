/// `Item`: geometry, the tree of children, anchors, and the scene they are
/// painted in.
///
/// QtQuick's layout is the engine's own, not Flutter's: an item has an `x`,
/// a `width`, an `implicitWidth`, and anchors, positioners and layouts are
/// [Reaction]s that write them. The scene is then painted as one picture and
/// hit-tested as one box (`view.dart`).
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import '../engine/core.dart';
import '../engine/engine.dart';
import '../engine/value_types.dart';
import '../js/ast.dart' show notFound;
import '../js/values.dart';
import 'animation.dart' show StateGroup;

/// What an engine's items share: the colours and font of text that names
/// none, which the host sets to match what is around the view.
class QuickSettings {
  QuickSettings._(QmlEngine engine) {
    final owner = QmlObject(engine);
    textColor = Prop(owner, 'textColor', QColor.black);
    accentColor = Prop(owner, 'accentColor', const QColor(0.2, 0.45, 0.85));
    fontFamily = Prop(owner, 'fontFamily', '');
    fontPixelSize = Prop(owner, 'fontPixelSize', 13.0);
  }

  static final Expando<QuickSettings> _of = Expando();
  static QuickSettings of(QmlEngine engine) =>
      _of[engine] ??= QuickSettings._(engine);

  late final Prop textColor;

  /// What a control is filled with where it is on, or as far as it has
  /// gone: a switch, a slider's track.
  late final Prop accentColor;
  late final Prop fontFamily;
  late final Prop fontPixelSize;

  /// Finds the file an icon name is drawn from — `image://icon/<name>`.
  String? Function(String name)? iconResolver;
}

/// One edge or centre line of an item, as `parent.left` reads.
class AnchorLine {
  const AnchorLine(this.item, this.line);
  final QuickItem item;
  final int line;

  static const int left = 0,
      right = 1,
      top = 2,
      bottom = 3,
      horizontalCenter = 4,
      verticalCenter = 5,
      baseline = 6;

  @override
  String toString() => 'AnchorLine';
}

class QuickAnchors extends QmlObject {
  QuickAnchors(super.engine, this.item) {
    final changed = item._anchorsChanged;
    for (final name in const [
      'fill', 'centerIn', 'left', 'right', 'top', 'bottom', //
      'horizontalCenter', 'verticalCenter', 'baseline',
    ]) {
      define(name, undefined, onChanged: changed);
    }
    for (final name in const [
      'margins', 'leftMargin', 'rightMargin', 'topMargin', 'bottomMargin', //
      'horizontalCenterOffset', 'verticalCenterOffset', 'baselineOffset',
    ]) {
      define(name, 0.0, kind: PropKind.real, onChanged: changed);
    }
    define('alignWhenCentered', true, kind: PropKind.boolean);
  }

  final QuickItem item;

  @override
  bool resetProperty(Prop prop) {
    prop.store(prop.kind == PropKind.real ? 0.0 : undefined);
    prop.isSet = false;
    return true;
  }

  double margin(String name) {
    final p = props[name]!;
    return p.isSet ? p.number : props['margins']!.number;
  }
}

class QuickItem extends QmlObject {
  QuickItem(super.engine) {
    x = define('x', 0.0, kind: PropKind.real, onChanged: update);
    y = define('y', 0.0, kind: PropKind.real, onChanged: update);
    z = define('z', 0.0, kind: PropKind.real, onChanged: _orderChanged);
    width = define('width', 0.0, kind: PropKind.real, onChanged: update);
    height = define('height', 0.0, kind: PropKind.real, onChanged: update);
    implicitWidth = define('implicitWidth', 0.0,
        kind: PropKind.real, onChanged: _implicitWidthChanged);
    implicitHeight = define('implicitHeight', 0.0,
        kind: PropKind.real, onChanged: _implicitHeightChanged);
    visible =
        define('visible', true, kind: PropKind.boolean, onChanged: update);
    opacity = define('opacity', 1.0, kind: PropKind.real, onChanged: update);
    enabled = define('enabled', true, kind: PropKind.boolean);
    clip = define('clip', false, kind: PropKind.boolean, onChanged: update);
    rotation = define('rotation', 0.0, kind: PropKind.real, onChanged: update);
    scale = define('scale', 1.0, kind: PropKind.real, onChanged: update);
    transformOrigin = define('transformOrigin', 4,
        kind: PropKind.integer, onChanged: update);
    parent = define('parent', null,
        kind: PropKind.object, onChanged: _parentPropertyChanged);
    children = define('children', const <Object?>[], kind: PropKind.list);
    define('data', const <Object?>[], kind: PropKind.list);
    define('resources', const <Object?>[], kind: PropKind.list);
    anchors = QuickAnchors(engine, this);
    define('anchors', anchors, kind: PropKind.object, readOnly: true);
    define('focus', false, kind: PropKind.boolean);
    define('activeFocus', false, kind: PropKind.boolean, readOnly: true);
    define('activeFocusOnTab', false, kind: PropKind.boolean);
    define('antialiasing', true, kind: PropKind.boolean);
    define('smooth', true, kind: PropKind.boolean);
    define('baselineOffset', 0.0, kind: PropKind.real);
    define('objectName', '', kind: PropKind.string);
    state = define('state', '', kind: PropKind.string);
    states = define('states', const <Object?>[], kind: PropKind.list);
    define('transitions', const <Object?>[], kind: PropKind.list);
    define('transform', const <Object?>[], kind: PropKind.list);
    define('layer', _LayerGroup(engine), kind: PropKind.object, readOnly: true);
    defaultProperty = 'data';
    method('mapToItem', (args) => _map(args, toItem: true));
    method('mapFromItem', (args) => _map(args, toItem: false));
    method('mapToGlobal', (args) => _mapGlobal(args));
    method('contains', (args) {
      final p = args.isEmpty ? null : args[0];
      if (p is! QValue) return false;
      final px = p.number('x'), py = p.number('y');
      return px >= 0 && py >= 0 && px < width.peekNumber && py < height.peekNumber;
    });
    method('childAt', (args) {
      final px = toDouble(args.isEmpty ? 0 : args[0]);
      final py = toDouble(args.length > 1 ? args[1] : 0);
      for (final child in childItems.reversed) {
        if (!child.visible.peekFlag) continue;
        if (child.localRect.shift(child.position).contains(ui.Offset(px, py))) {
          return child;
        }
      }
      return null;
    });
    method('forceActiveFocus', (args) => undefined);
    method('grabToImage', (args) => false);
    method('nextItemInFocusChain', (args) => null);
  }

  late final Prop x, y, z, width, height, implicitWidth, implicitHeight;
  late final Prop visible, opacity, enabled, clip, rotation, scale;
  late final Prop transformOrigin, parent, children, state, states;
  late final QuickAnchors anchors;

  QuickItem? parentItem;
  final List<QuickItem> childItems = [];
  List<QuickItem>? _paintOrder;
  QuickScene? scene;

  /// Whether anchors or a layout decide the size, so it no longer follows
  /// the implicit one.
  bool widthControlled = false;
  bool heightControlled = false;

  /// Left out by positioners and layouts: a `Repeater`, which only stands
  /// where its delegates go.
  bool get ignoredByLayouts => false;

  /// Whether a layout stretches this item by default: only another layout.
  bool get fillsLayoutByDefault => false;

  Reaction? _anchorReaction;

  ui.Offset get position => ui.Offset(x.peekNumber, y.peekNumber);
  ui.Rect get localRect =>
      ui.Rect.fromLTWH(0, 0, width.peekNumber, height.peekNumber);

  @override
  void componentComplete() {
    super.componentComplete();
    StateGroup.attach(this);
  }

  // -- Size -----------------------------------------------------------------

  void _implicitWidthChanged() {
    if (!width.isSet && !widthControlled) width.store(implicitWidth.peek);
  }

  void _implicitHeightChanged() {
    if (!height.isSet && !heightControlled) height.store(implicitHeight.peek);
  }

  @override
  bool resetProperty(Prop prop) {
    if (identical(prop, width)) {
      prop.removeBinding();
      prop.isSet = false;
      if (!widthControlled) prop.store(implicitWidth.peek);
      return true;
    }
    if (identical(prop, height)) {
      prop.removeBinding();
      prop.isSet = false;
      if (!heightControlled) prop.store(implicitHeight.peek);
      return true;
    }
    if (identical(prop, parent)) {
      setParentItem(null);
      return true;
    }
    return false;
  }

  /// Sets the size a layout or anchors decided, which is not an explicit
  /// one: letting go puts the item back on its implicit size.
  void setControlledWidth(double value) {
    widthControlled = true;
    width.store(value);
  }

  void setControlledHeight(double value) {
    heightControlled = true;
    height.store(value);
  }

  void releaseControlledSize() {
    if (widthControlled) {
      widthControlled = false;
      if (!width.isSet) width.store(implicitWidth.peek);
    }
    if (heightControlled) {
      heightControlled = false;
      if (!height.isSet) height.store(implicitHeight.peek);
    }
  }

  // -- Tree -----------------------------------------------------------------

  void _parentPropertyChanged() {
    final p = parent.peek;
    if (!identical(p, parentItem)) setParentItem(p is QuickItem ? p : null);
  }

  /// Moves the item under [newParent]; after [after] among its children,
  /// or last.
  void setParentItem(QuickItem? newParent, {QuickItem? after}) {
    final old = parentItem;
    if (identical(old, newParent) && after == null) return;
    if (old != null) {
      old.childItems.remove(this);
      old._childrenChanged();
    }
    parentItem = newParent;
    if (newParent != null) {
      final index =
          after == null ? -1 : newParent.childItems.indexOf(after);
      if (index >= 0) {
        newParent.childItems.insert(index + 1, this);
      } else {
        newParent.childItems.add(this);
      }
      if (parentObject == null) newParent.adopt(this);
      newParent._childrenChanged();
    }
    _setScene(newParent?.scene);
    parent.store(newParent);
    update();
    old?.update();
  }

  void _setScene(QuickScene? s) {
    if (identical(scene, s)) return;
    scene?.itemRemoved(this);
    scene = s;
    sceneChanged();
    final listeners = sceneListeners;
    if (listeners != null) {
      for (final l in listeners.toList(growable: false)) {
        l();
      }
    }
    for (final child in childItems) {
      child._setScene(s);
    }
  }

  /// The item has moved into a scene, or out of one.
  void sceneChanged() {}

  /// Told the same: the handlers written inside the item.
  List<void Function()>? sceneListeners;

  void _childrenChanged() {
    _paintOrder = null;
    children.store(List<Object?>.of(childItems));
  }

  void _orderChanged() {
    parentItem?._paintOrder = null;
    update();
  }

  /// The children back to front: by `z`, then in the order written.
  List<QuickItem> get paintOrder {
    var order = _paintOrder;
    if (order == null) {
      order = List<QuickItem>.of(childItems);
      if (order.any((c) => c.z.peekNumber != 0)) {
        final indexed = [for (var i = 0; i < order.length; i++) (i, order[i])];
        indexed.sort((a, b) {
          final byZ = a.$2.z.peekNumber.compareTo(b.$2.z.peekNumber);
          return byZ != 0 ? byZ : a.$1.compareTo(b.$1);
        });
        order = [for (final e in indexed) e.$2];
      }
      _paintOrder = order;
    }
    return order;
  }

  @override
  void addChild(QmlObject child) {
    final name = defaultProperty;
    if (name != null && name != 'data') {
      appendToProperty(name, child);
    } else if (child is QuickItem) {
      adopt(child);
      child.setParentItem(this);
    } else {
      adopt(child);
    }
  }

  @override
  void appendToProperty(String name, Object? value) {
    final p = props[name];
    if (p != null &&
        identical(p.owner, this) &&
        (name == 'data' || name == 'children' || name == 'resources')) {
      if (value is QuickItem) {
        adopt(value);
        value.setParentItem(this);
      } else if (value is QmlObject) {
        adopt(value);
      }
      return;
    }
    super.appendToProperty(name, value);
  }

  @override
  void setCreationParent(QmlObject parent) {
    parent.adopt(this);
    if (parent is QuickItem) setParentItem(parent);
  }

  @override
  Object? lookupMember(String name) {
    final member = super.lookupMember(name);
    if (!identical(member, notFound)) return member;
    switch (name) {
      case 'left':
        return AnchorLine(this, AnchorLine.left);
      case 'right':
        return AnchorLine(this, AnchorLine.right);
      case 'top':
        return AnchorLine(this, AnchorLine.top);
      case 'bottom':
        return AnchorLine(this, AnchorLine.bottom);
      case 'horizontalCenter':
        return AnchorLine(this, AnchorLine.horizontalCenter);
      case 'verticalCenter':
        return AnchorLine(this, AnchorLine.verticalCenter);
      case 'baseline':
        return AnchorLine(this, AnchorLine.baseline);
      case 'childrenRect':
        return _childrenRect();
      case 'visibleChildren':
        return <Object?>[
          for (final c in childItems)
            if (c.visible.flag) c,
        ];
    }
    return notFound;
  }

  QValue _childrenRect() {
    children.value;
    double l = double.infinity, t = double.infinity;
    double r = double.negativeInfinity, b = double.negativeInfinity;
    for (final c in childItems) {
      if (!c.visible.flag) continue;
      final cx = c.x.number, cy = c.y.number;
      l = math.min(l, cx);
      t = math.min(t, cy);
      r = math.max(r, cx + c.width.number);
      b = math.max(b, cy + c.height.number);
    }
    if (l == double.infinity) return QValue.rect(0, 0, 0, 0);
    return QValue.rect(l, t, r - l, b - t);
  }

  /// This item's origin in the scene.
  ui.Offset get sceneOrigin {
    var offset = ui.Offset.zero;
    for (QuickItem? i = this; i != null; i = i.parentItem) {
      offset += i.position + i.contentOffset;
    }
    return offset - contentOffset;
  }

  /// How far the children are shifted inside the item: a flickable's scroll.
  ui.Offset get contentOffset => ui.Offset.zero;

  Object? _map(List<Object?> args, {required bool toItem}) {
    final other = args.isNotEmpty && args[0] is QuickItem
        ? args[0] as QuickItem
        : null;
    double px = 0, py = 0;
    final rest = args.skip(1).toList();
    if (rest.isNotEmpty && rest[0] is QValue) {
      px = (rest[0] as QValue).number('x');
      py = (rest[0] as QValue).number('y');
    } else {
      px = toDouble(rest.isNotEmpty ? rest[0] : 0);
      py = toDouble(rest.length > 1 ? rest[1] : 0);
    }
    final mine = sceneOrigin;
    final theirs = other?.sceneOrigin ?? ui.Offset.zero;
    final delta = toItem ? mine - theirs : theirs - mine;
    return QValue.point(px + delta.dx, py + delta.dy);
  }

  Object? _mapGlobal(List<Object?> args) {
    final px = toDouble(args.isNotEmpty ? args[0] : 0);
    final py = toDouble(args.length > 1 ? args[1] : 0);
    final origin = sceneOrigin;
    return QValue.point(px + origin.dx, py + origin.dy);
  }

  // -- Anchors --------------------------------------------------------------

  void _anchorsChanged() {
    final reaction = _anchorReaction ??= Reaction(engine, _applyAnchors);
    reaction.invalidate();
  }

  /// A sibling's or the parent's origin, in the coordinates this item is
  /// placed in.
  (double, double) _originOf(QuickItem target) {
    if (identical(target, parentItem)) return (0.0, 0.0);
    return (target.x.number, target.y.number);
  }

  double _lineAt(AnchorLine l) {
    final (ox, oy) = _originOf(l.item);
    switch (l.line) {
      case AnchorLine.left:
        return ox;
      case AnchorLine.right:
        return ox + l.item.width.number;
      case AnchorLine.horizontalCenter:
        return ox + l.item.width.number / 2;
      case AnchorLine.top:
        return oy;
      case AnchorLine.bottom:
        return oy + l.item.height.number;
      case AnchorLine.verticalCenter:
        return oy + l.item.height.number / 2;
      default:
        return oy + toDouble(l.item.props['baselineOffset']?.value);
    }
  }

  void _applyAnchors() {
    if (isDestroyed) return;
    final a = anchors;
    Object? line(String name) => a.props[name]!.value;
    final fill = line('fill');
    final centerIn = line('centerIn');
    final left = line('left'), right = line('right');
    final top = line('top'), bottom = line('bottom');
    final hCenter = line('horizontalCenter'), vCenter = line('verticalCenter');
    final baseline = line('baseline');
    final lm = a.margin('leftMargin'), rm = a.margin('rightMargin');
    final tm = a.margin('topMargin'), bm = a.margin('bottomMargin');

    var controlsWidth = false, controlsHeight = false;
    if (fill is QuickItem) {
      final (ox, oy) = _originOf(fill);
      controlsWidth = controlsHeight = true;
      widthControlled = heightControlled = true;
      x.store(ox + lm);
      y.store(oy + tm);
      width.store(math.max(0.0, fill.width.number - lm - rm));
      height.store(math.max(0.0, fill.height.number - tm - bm));
    } else if (centerIn is QuickItem) {
      final (ox, oy) = _originOf(centerIn);
      final align = a.props['alignWhenCentered']!.flag;
      final cx = ox +
          (centerIn.width.number - width.number) / 2 +
          a.props['horizontalCenterOffset']!.number;
      final cy = oy +
          (centerIn.height.number - height.number) / 2 +
          a.props['verticalCenterOffset']!.number;
      x.store(align ? cx.roundToDouble() : cx);
      y.store(align ? cy.roundToDouble() : cy);
    } else {
      if (left is AnchorLine && right is AnchorLine) {
        controlsWidth = true;
        widthControlled = true;
        final l = _lineAt(left) + lm;
        x.store(l);
        width.store(math.max(0.0, _lineAt(right) - rm - l));
      } else if (left is AnchorLine) {
        x.store(_lineAt(left) + lm);
      } else if (right is AnchorLine) {
        x.store(_lineAt(right) - rm - width.number);
      } else if (hCenter is AnchorLine) {
        x.store(_lineAt(hCenter) -
            width.number / 2 +
            a.props['horizontalCenterOffset']!.number);
      }
      if (top is AnchorLine && bottom is AnchorLine) {
        controlsHeight = true;
        heightControlled = true;
        final t = _lineAt(top) + tm;
        y.store(t);
        height.store(math.max(0.0, _lineAt(bottom) - bm - t));
      } else if (top is AnchorLine) {
        y.store(_lineAt(top) + tm);
      } else if (bottom is AnchorLine) {
        y.store(_lineAt(bottom) - bm - height.number);
      } else if (vCenter is AnchorLine) {
        y.store(_lineAt(vCenter) -
            height.number / 2 +
            a.props['verticalCenterOffset']!.number);
      } else if (baseline is AnchorLine) {
        y.store(_lineAt(baseline) -
            toDouble(props['baselineOffset']!.value) +
            a.props['baselineOffset']!.number);
      }
    }
    if (!controlsWidth && widthControlled && !_layoutManaged) {
      widthControlled = false;
      if (!width.isSet) width.store(implicitWidth.peek);
    }
    if (!controlsHeight && heightControlled && !_layoutManaged) {
      heightControlled = false;
      if (!height.isSet) height.store(implicitHeight.peek);
    }
  }

  /// Set by a layout that is sizing this item.
  bool _layoutManaged = false;
  set layoutManaged(bool value) => _layoutManaged = value;

  // -- Painting -------------------------------------------------------------

  /// Asks for a repaint of the scene.
  void update() => scene?.markNeedsPaint();

  /// Paints the item's own content, in its own coordinates. [alpha] is the
  /// opacity it has inherited, its own included.
  void paint(ui.Canvas canvas, double alpha) {}

  /// The point transforms turn about, in the item's coordinates.
  ui.Offset get _origin {
    final w = width.peekNumber, h = height.peekNumber;
    final o = transformOrigin.peek is num ? (transformOrigin.peek as num).toInt() : 4;
    return ui.Offset(w * (o % 3) / 2, h * (o ~/ 3) / 2);
  }

  bool get _transformed => rotation.peekNumber != 0 || scale.peekNumber != 1;

  void paintTree(ui.Canvas canvas, double inherited) {
    if (!visible.peekFlag) return;
    final alpha = inherited * opacity.peekNumber.clamp(0.0, 1.0);
    if (alpha <= 0) return;
    final clips = clip.peekFlag;
    canvas.save();
    canvas.translate(x.peekNumber, y.peekNumber);
    if (_transformed) {
      final o = _origin;
      canvas.translate(o.dx, o.dy);
      canvas.rotate(rotation.peekNumber * math.pi / 180);
      final s = scale.peekNumber;
      canvas.scale(s, s);
      canvas.translate(-o.dx, -o.dy);
    }
    if (clips) clipPaint(canvas);
    paint(canvas, alpha);
    final offset = contentOffset;
    if (offset != ui.Offset.zero) canvas.translate(offset.dx, offset.dy);
    for (final child in paintOrder) {
      child.paintTree(canvas, alpha);
    }
    canvas.restore();
  }

  /// Clips to the item, for `clip: true`.
  void clipPaint(ui.Canvas canvas) => canvas.clipRect(localRect);

  /// A point in the parent's coordinates, in this item's.
  ui.Offset mapFromParent(ui.Offset p) {
    var local = p - position;
    if (_transformed) {
      final o = _origin;
      local -= o;
      final angle = -rotation.peekNumber * math.pi / 180;
      final c = math.cos(angle), s = math.sin(angle);
      local = ui.Offset(local.dx * c - local.dy * s, local.dx * s + local.dy * c);
      final k = scale.peekNumber;
      if (k != 0) local = local / k;
      local += o;
    }
    return local;
  }

  /// Walks the items under [point] (in this item's parent's coordinates),
  /// front to back, calling [visit] with each and the point in its own
  /// coordinates until one answers true.
  bool hitTest(ui.Offset point, bool Function(QuickItem item, ui.Offset local) visit) {
    if (!visible.peekFlag || !enabled.peekFlag) return false;
    final local = mapFromParent(point);
    final inside = localRect.contains(local);
    if (clip.peekFlag && !inside) return false;
    final childPoint = local - contentOffset;
    final order = paintOrder;
    for (var i = order.length - 1; i >= 0; i--) {
      if (order[i].hitTest(childPoint, visit)) return true;
    }
    return inside && visit(this, local);
  }

  @override
  void onDestroy() {
    _anchorReaction?.dispose();
    anchors.destroy();
    final p = parentItem;
    if (p != null && !p.isDestroyed) {
      p.childItems.remove(this);
      p._childrenChanged();
      p.update();
    }
    parentItem = null;
    scene?.itemRemoved(this);
    scene = null;
  }
}

/// `layer.enabled` and its friends, which documents set and nothing here
/// needs: an item is always painted straight into the scene.
class _LayerGroup extends QmlObject {
  _LayerGroup(super.engine) {
    define('enabled', false, kind: PropKind.boolean);
    define('smooth', false, kind: PropKind.boolean);
    define('mipmap', false, kind: PropKind.boolean);
    define('effect', null, kind: PropKind.component);
    define('samples', 0, kind: PropKind.integer);
    define('textureSize', undefined);
    define('samplerName', 'source', kind: PropKind.string);
    define('format', 0, kind: PropKind.integer);
    define('wrapMode', 0, kind: PropKind.integer);
    define('sourceRect', undefined);
    define('live', true, kind: PropKind.boolean);
  }
}

/// Something that takes pointer input in the scene: a `MouseArea`, or a
/// handler standing for the item it sits in.
abstract class PointerTarget {
  QuickItem get targetItem;
  bool get acceptsHover;
  int get acceptedButtonMask;
  bool get wantsWheel;
  bool get pointerEnabled;

  /// Whether a press is followed as it moves — a slider — rather than only
  /// clicked.
  bool get tracksMotion;
  void hoverChanged(bool hovered, ui.Offset local);
  void hoverMoved(ui.Offset local);
  void pressed(PointerInfo info);
  void moved(PointerInfo info);
  void released(PointerInfo info, {required bool inside, required bool canceled});
  bool wheel(PointerInfo info, double dx, double dy);
}

class PointerInfo {
  PointerInfo(this.local, this.button, this.buttons, this.modifiers);
  final ui.Offset local;
  final int button;
  final int buttons;
  final int modifiers;
}

/// One view's worth of items: the root they hang from, and where their
/// repaints and pointer events meet.
class QuickScene {
  QuickScene(this.engine) {
    contentItem = QuickItem(engine)..scene = this;
    givesWidth = Prop(contentItem, 'givesWidth', false);
    givesHeight = Prop(contentItem, 'givesHeight', false);
  }

  /// Whether the host decided the viewport's length along each axis, or it
  /// is only as long as what is in it: what tells a window that may fill its
  /// screen edge from one that must be sized by its content.
  late final Prop givesWidth, givesHeight;

  final QmlEngine engine;

  /// The viewport: sized by the host, parent of whatever the view shows.
  late final QuickItem contentItem;

  /// Called when something painted has changed.
  void Function()? onNeedsPaint;
  bool _needsPaint = false;

  /// Targets per item, kept by the targets themselves.
  final Map<QuickItem, List<PointerTarget>> _targets = {};

  final List<PointerTarget> _hovered = [];
  PointerTarget? _grab;
  int _grabButton = 0;
  ui.Offset? _lastHover;

  void markNeedsPaint() {
    if (_needsPaint) return;
    _needsPaint = true;
    onNeedsPaint?.call();
  }

  void paint(ui.Canvas canvas) {
    _needsPaint = false;
    contentItem.paintTree(canvas, 1.0);
  }

  void addTarget(PointerTarget target) =>
      (_targets[target.targetItem] ??= []).add(target);

  void removeTarget(PointerTarget target) {
    _targets[target.targetItem]?.remove(target);
    if (_hovered.remove(target)) target.hoverChanged(false, ui.Offset.zero);
    if (identical(_grab, target)) _grab = null;
  }

  void itemRemoved(QuickItem item) {
    final targets = _targets.remove(item);
    if (targets == null) return;
    for (final t in targets) {
      _hovered.remove(t);
      if (identical(_grab, t)) _grab = null;
    }
  }

  /// The targets under [point], front to back, each with the point in its
  /// item's coordinates.
  List<(PointerTarget, ui.Offset)> targetsAt(ui.Offset point) {
    final found = <(PointerTarget, ui.Offset)>[];
    contentItem.hitTest(point, (item, local) {
      final targets = _targets[item];
      if (targets != null) {
        for (final t in targets.reversed) {
          if (t.pointerEnabled) found.add((t, local));
        }
      }
      return false;
    });
    return found;
  }

  ui.Offset _localFor(PointerTarget target, ui.Offset scenePoint) =>
      scenePoint - target.targetItem.sceneOrigin;

  /// Whether a press of [button] at [point] would be taken.
  bool wouldAccept(ui.Offset point, int button) =>
      targetsAt(point).any((t) => t.$1.acceptedButtonMask & button != 0);

  /// Whether what holds the press follows it as it moves.
  bool get grabTracksMotion => _grab?.tracksMotion ?? false;

  /// Whether a wheel turn at [point] would be taken.
  bool wouldScroll(ui.Offset point) =>
      targetsAt(point).any((t) => t.$1.wantsWheel);

  void pointerHover(ui.Offset point) => engine.batch(() {
        _lastHover = point;
        if (_grab != null) return;
        final under = targetsAt(point);
        // The topmost hover target, and every hover target it sits inside.
        final now = <PointerTarget>[];
        final locals = <PointerTarget, ui.Offset>{};
        QuickItem? top;
        for (final (target, local) in under) {
          if (!target.acceptsHover) continue;
          if (top == null) {
            top = target.targetItem;
          } else if (!_isAncestorOrSelf(target.targetItem, top)) {
            continue;
          }
          now.add(target);
          locals[target] = local;
        }
        for (final t in _hovered.toList()) {
          if (!now.contains(t)) {
            _hovered.remove(t);
            t.hoverChanged(false, _localFor(t, point));
          }
        }
        for (final t in now) {
          if (_hovered.contains(t)) {
            t.hoverMoved(locals[t]!);
          } else {
            _hovered.add(t);
            t.hoverChanged(true, locals[t]!);
          }
        }
      });

  bool _isAncestorOrSelf(QuickItem ancestor, QuickItem item) {
    for (QuickItem? i = item; i != null; i = i.parentItem) {
      if (identical(i, ancestor)) return true;
    }
    return false;
  }

  void pointerExit() => engine.batch(() {
        _lastHover = null;
        for (final t in _hovered.toList()) {
          t.hoverChanged(false, ui.Offset.zero);
        }
        _hovered.clear();
      });

  /// A button went down; whether anything took it.
  bool pointerDown(ui.Offset point, int button, int buttons, int modifiers) =>
      engine.batch(() {
        for (final (target, local) in targetsAt(point)) {
          if (target.acceptedButtonMask & button == 0) continue;
          _grab = target;
          _grabButton = button;
          target.pressed(PointerInfo(local, button, buttons, modifiers));
          return true;
        }
        return false;
      });

  void pointerMove(ui.Offset point, int buttons, int modifiers) =>
      engine.batch(() {
        final grab = _grab;
        if (grab == null) {
          pointerHover(point);
          return;
        }
        grab.moved(PointerInfo(
            _localFor(grab, point), _grabButton, buttons, modifiers));
      });

  void pointerUp(ui.Offset point, int buttons, int modifiers,
          {bool canceled = false}) =>
      engine.batch(() {
        final grab = _grab;
        if (grab == null) return;
        _grab = null;
        final local = _localFor(grab, point);
        final inside = grab.targetItem.localRect.contains(local);
        grab.released(PointerInfo(local, _grabButton, buttons, modifiers),
            inside: inside, canceled: canceled);
        // A mouse is still there after it lets go; a finger is not, and
        // must not leave what it tapped looking hovered.
        if (_lastHover != null) pointerHover(point);
      });

  bool pointerScroll(ui.Offset point, double dx, double dy, int modifiers) =>
      engine.batch(() {
        for (final (target, local) in targetsAt(point)) {
          if (!target.wantsWheel) continue;
          if (target.wheel(PointerInfo(local, 0, 0, modifiers), dx, dy)) {
            return true;
          }
        }
        return false;
      });

  void dispose() {
    onNeedsPaint = null;
    _targets.clear();
    _hovered.clear();
    _grab = null;
  }
}
