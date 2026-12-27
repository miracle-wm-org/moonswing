/// Items that make other items: `Repeater`, `Loader`, `ListView`, and the
/// `Flickable` a list scrolls in.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/qtqml.dart';
import '../js/values.dart';
import 'item.dart';

class Repeater extends QuickItem {
  Repeater(super.engine) {
    model = define('model', undefined);
    delegate = define('delegate', null, kind: PropKind.component);
    count = define('count', 0, kind: PropKind.integer, readOnly: true);
    itemAdded = signal('itemAdded', const ['index', 'item']);
    itemRemoved = signal('itemRemoved', const ['index', 'item']);
    method('itemAt', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      return i >= 0 && i < _delegates.objects.length
          ? _delegates.objects[i]
          : null;
    });
    defaultProperty = null;
  }

  late final Prop model, delegate, count;
  late final QmlSignal itemAdded, itemRemoved;
  late final DelegateSet _delegates = DelegateSet(engine);
  Reaction? _reaction;

  @override
  bool get ignoredByLayouts => true;

  @override
  void addChild(QmlObject child) {
    if (child is QmlComponent) {
      delegate.assign(child);
    } else {
      super.addChild(child);
    }
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _reaction = Reaction(engine, () {
      if (isDestroyed) return;
      final rows = ModelRows.of(model.value);
      final component = delegate.value;
      // The delegates go where the repeater stands, among its siblings.
      parent.value;
      untracked(() {
        final host = parentItem;
        _delegates.update(
          host == null ? ModelRows(const []) : rows,
          component is QmlComponent ? component : null,
          parent: host,
          added: (i, o) {
            if (o is QuickItem && host != null) {
              final previous = i == 0 ? this : _delegates.objects[i - 1];
              o.setParentItem(host,
                  after: previous is QuickItem ? previous : this);
            }
            itemAdded.emit([i, o]);
          },
          removed: (i, o) => itemRemoved.emit([i, o]),
        );
        count.store(_delegates.objects.length);
      });
    })
      ..start();
  }

  @override
  void onDestroy() {
    _reaction?.dispose();
    _delegates.clear((_, _) {});
    super.onDestroy();
  }
}

class Loader extends QuickItem {
  Loader(super.engine) {
    active = define('active', true, kind: PropKind.boolean);
    source = define('source', '', kind: PropKind.url);
    sourceComponent = define('sourceComponent', null, kind: PropKind.component);
    item = define('item', null, kind: PropKind.object, readOnly: true);
    status = define('status', 0, kind: PropKind.integer, readOnly: true);
    define('progress', 0.0, kind: PropKind.real, readOnly: true);
    define('asynchronous', false, kind: PropKind.boolean);
    loaded = signal('loaded');
    method('setSource', (args) {
      _initial = args.length > 1 && args[1] is Map
          ? {for (final e in (args[1] as Map).entries) toStr(e.key): e.value}
          : null;
      source.write(args.isEmpty ? '' : args[0]);
      return undefined;
    });
  }

  late final Prop active, source, sourceComponent, item, status;
  late final QmlSignal loaded;
  Reaction? _reaction;
  Reaction? _sizeReaction;
  Object? _loadedFrom;
  Map<String, Object?>? _initial;

  @override
  void componentComplete() {
    super.componentComplete();
    _reaction = Reaction(engine, _load)..start();
    _sizeReaction = Reaction(engine, _size)..start();
  }

  void _load() {
    if (isDestroyed) return;
    final on = active.flag;
    final component = sourceComponent.value;
    final url = source.text;
    final Object? from = !on
        ? null
        : (component is QmlComponent ? component : (url.isEmpty ? null : url));
    if (from == _loadedFrom) return;
    untracked(() {
      final old = item.peek;
      item.store(null);
      if (old is QmlObject) old.destroy();
      _loadedFrom = from;
      if (from == null) {
        status.store(0);
        return;
      }
      final toMake =
          from is QmlComponent ? from : engine.loadComponent(from as String);
      final made = toMake?.create(parent: this, properties: _initial);
      _initial = null;
      if (made == null) {
        status.store(3);
        return;
      }
      item.store(made);
      status.store(1);
      props['progress']!.store(1.0);
      loaded.emit();
    });
  }

  /// A loader with no size of its own takes its item's; one with a size
  /// gives it to the item.
  void _size() {
    if (isDestroyed) return;
    final loaded = item.value;
    if (loaded is! QuickItem) {
      implicitWidth.store(0.0);
      implicitHeight.store(0.0);
      return;
    }
    implicitWidth.store(loaded.implicitWidth.number);
    implicitHeight.store(loaded.implicitHeight.number);
    if (width.isSet || widthControlled) {
      loaded.setControlledWidth(width.number);
    } else if (loaded.width.isSet) {
      implicitWidth.store(loaded.width.number);
    }
    if (height.isSet || heightControlled) {
      loaded.setControlledHeight(height.number);
    } else if (loaded.height.isSet) {
      implicitHeight.store(loaded.height.number);
    }
  }

  @override
  void onDestroy() {
    _reaction?.dispose();
    _sizeReaction?.dispose();
    super.onDestroy();
  }
}

/// A viewport onto a larger [contentItem], moved by the wheel.
class Flickable extends QuickItem implements PointerTarget {
  Flickable(super.engine) {
    contentItem = QuickItem(engine);
    contentItem.setParentItem(this);
    define('contentItem', contentItem, kind: PropKind.object, readOnly: true);
    contentX = define('contentX', 0.0, kind: PropKind.real, onChanged: _moved);
    contentY = define('contentY', 0.0, kind: PropKind.real, onChanged: _moved);
    contentWidth = define('contentWidth', -1.0, kind: PropKind.real);
    contentHeight = define('contentHeight', -1.0, kind: PropKind.real);
    interactive = define('interactive', true, kind: PropKind.boolean);
    define('boundsBehavior', 0, kind: PropKind.integer);
    define('boundsMovement', 0, kind: PropKind.integer);
    define('flickableDirection', 0, kind: PropKind.integer);
    define('flickDeceleration', 1500.0, kind: PropKind.real);
    define('maximumFlickVelocity', 2500.0, kind: PropKind.real);
    define('pixelAligned', false, kind: PropKind.boolean);
    define('moving', false, kind: PropKind.boolean, readOnly: true);
    define('flicking', false, kind: PropKind.boolean, readOnly: true);
    define('dragging', false, kind: PropKind.boolean, readOnly: true);
    define('atYBeginning', true, kind: PropKind.boolean, readOnly: true);
    define('atYEnd', true, kind: PropKind.boolean, readOnly: true);
    define('atXBeginning', true, kind: PropKind.boolean, readOnly: true);
    define('atXEnd', true, kind: PropKind.boolean, readOnly: true);
    for (final name in const [
      'topMargin', 'bottomMargin', 'leftMargin', 'rightMargin', //
      'originX', 'originY',
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    clip.store(false);
    method('returnToBounds', (_) {
      _clamp();
      return undefined;
    });
    method('cancelFlick', (_) => undefined);
    signal('movementStarted');
    signal('movementEnded');
    signal('flickStarted');
    signal('flickEnded');
    _bounds = Reaction(engine, () {
      if (isDestroyed) return;
      final extentH = contentExtent(vertical: true);
      final extentW = contentExtent(vertical: false);
      final maxY = math.max(0.0, extentH - height.number);
      final maxX = math.max(0.0, extentW - width.number);
      props['atYBeginning']!.store(contentY.number <= 0);
      props['atYEnd']!.store(contentY.number >= maxY - 0.5);
      props['atXBeginning']!.store(contentX.number <= 0);
      props['atXEnd']!.store(contentX.number >= maxX - 0.5);
      // The content is at least the viewport, so what fills it has a size.
      contentItem.width.store(math.max(extentW, width.number));
      contentItem.height.store(math.max(extentH, height.number));
    })
      ..start();
  }

  late final QuickItem contentItem;
  late final Prop contentX, contentY, contentWidth, contentHeight, interactive;
  late final Reaction _bounds;
  QuickScene? _registered;

  /// How long the content is along an axis, read tracked.
  double contentExtent({required bool vertical}) {
    final declared = (vertical ? contentHeight : contentWidth).number;
    if (declared >= 0) return declared;
    final rect = contentItem.lookupMember('childrenRect');
    if (rect is! JsHost) return 0;
    return toDouble(rect.getMember(vertical ? 'bottom' : 'right'));
  }

  void _moved() {
    contentItem.x.store(-contentX.peekNumber);
    contentItem.y.store(-contentY.peekNumber);
    update();
  }

  void _clamp() {
    final maxY = math.max(
        0.0, untracked(() => contentExtent(vertical: true)) - height.peekNumber);
    final maxX = math.max(
        0.0, untracked(() => contentExtent(vertical: false)) - width.peekNumber);
    contentY.store(contentY.peekNumber.clamp(0.0, maxY).toDouble());
    contentX.store(contentX.peekNumber.clamp(0.0, maxX).toDouble());
  }

  /// Children written in a flickable are its content's.
  @override
  void addChild(QmlObject child) {
    if (child is QuickItem) {
      adopt(child);
      child.setParentItem(contentItem);
    } else {
      adopt(child);
    }
  }

  @override
  void appendToProperty(String name, Object? value) {
    if (name == 'data' && value is QmlObject) {
      addChild(value);
      return;
    }
    super.appendToProperty(name, value);
  }

  @override
  void sceneChanged() {
    final s = isDestroyed ? null : scene;
    if (identical(s, _registered)) return;
    _registered?.removeTarget(this);
    _registered = s;
    s?.addTarget(this);
  }

  @override
  void clipPaint(ui.Canvas canvas) => canvas.clipRect(localRect);

  // -- PointerTarget --------------------------------------------------------

  @override
  QuickItem get targetItem => this;

  @override
  bool get pointerEnabled => enabled.peekFlag && interactive.peekFlag;

  @override
  bool get acceptsHover => false;

  @override
  bool get tracksMotion => false;

  @override
  int get acceptedButtonMask => 0;

  @override
  bool get wantsWheel {
    final maxY = untracked(() => contentExtent(vertical: true)) - height.peekNumber;
    final maxX = untracked(() => contentExtent(vertical: false)) - width.peekNumber;
    return maxY > 0.5 || maxX > 0.5;
  }

  @override
  bool wheel(PointerInfo info, double dx, double dy) {
    final beforeX = contentX.peekNumber, beforeY = contentY.peekNumber;
    // A wheel notch is 120 eighths of a degree; three lines of travel.
    contentY.store(beforeY - dy / 120 * 48);
    contentX.store(beforeX - dx / 120 * 48);
    _clamp();
    return contentX.peekNumber != beforeX || contentY.peekNumber != beforeY;
  }

  @override
  void hoverChanged(bool hovered, ui.Offset local) {}

  @override
  void hoverMoved(ui.Offset local) {}

  @override
  void pressed(PointerInfo info) {}

  @override
  void moved(PointerInfo info) {}

  @override
  void released(PointerInfo info,
      {required bool inside, required bool canceled}) {}

  @override
  void onDestroy() {
    _bounds.dispose();
    _registered?.removeTarget(this);
    _registered = null;
    super.onDestroy();
  }
}

/// A scrolling list of delegates. Every row is made — a shell's lists are
/// short — and laid end to end in the flickable's content.
class ListView extends Flickable {
  ListView(super.engine) {
    model = define('model', undefined);
    delegate = define('delegate', null, kind: PropKind.component);
    spacing = define('spacing', 0.0, kind: PropKind.real);
    orientation = define('orientation', 2, kind: PropKind.integer);
    count = define('count', 0, kind: PropKind.integer, readOnly: true);
    currentIndex = define('currentIndex', -1, kind: PropKind.integer);
    currentItem =
        define('currentItem', null, kind: PropKind.object, readOnly: true);
    define('header', null, kind: PropKind.component);
    define('footer', null, kind: PropKind.component);
    define('highlight', null, kind: PropKind.component);
    define('cacheBuffer', 320, kind: PropKind.integer);
    define('reuseItems', false, kind: PropKind.boolean);
    define('snapMode', 0, kind: PropKind.integer);
    define('keyNavigationEnabled', true, kind: PropKind.boolean);
    define('keyNavigationWraps', false, kind: PropKind.boolean);
    define('highlightFollowsCurrentItem', true, kind: PropKind.boolean);
    define('highlightMoveDuration', -1, kind: PropKind.integer);
    define('highlightRangeMode', 0, kind: PropKind.integer);
    define('verticalLayoutDirection', 0, kind: PropKind.integer);
    define('section', DynamicObject(engine), kind: PropKind.object, readOnly: true);
    for (final name in const [
      'add', 'remove', 'move', 'displaced', 'populate', 'addDisplaced', //
      'removeDisplaced', 'moveDisplaced',
    ]) {
      define(name, null, kind: PropKind.object);
    }
    method('itemAtIndex', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      return i >= 0 && i < _delegates.objects.length
          ? _delegates.objects[i]
          : null;
    });
    method('positionViewAtIndex', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      if (i < 0 || i >= _delegates.objects.length) return undefined;
      final target = _delegates.objects[i];
      if (target is QuickItem) {
        if (orientation.peek == 1) {
          contentX.store(target.x.peekNumber);
        } else {
          contentY.store(target.y.peekNumber);
        }
        _clamp();
      }
      return undefined;
    });
    method('positionViewAtBeginning', (_) {
      contentX.store(0.0);
      contentY.store(0.0);
      return undefined;
    });
    method('positionViewAtEnd', (_) {
      contentY.store(double.maxFinite);
      contentX.store(double.maxFinite);
      _clamp();
      return undefined;
    });
    method('incrementCurrentIndex', (_) {
      currentIndex.store(math.min(
          _delegates.objects.length - 1, currentIndex.peekNumber.toInt() + 1));
      return undefined;
    });
    method('decrementCurrentIndex', (_) {
      currentIndex.store(math.max(0, currentIndex.peekNumber.toInt() - 1));
      return undefined;
    });
  }

  late final Prop model, delegate, spacing, orientation, count, currentIndex;
  late final Prop currentItem;
  late final DelegateSet _delegates = DelegateSet(engine);
  Reaction? _populate;
  Reaction? _arrange;

  @override
  void addChild(QmlObject child) {
    if (child is QmlComponent && delegate.peek == null) {
      delegate.assign(child);
    } else {
      super.addChild(child);
    }
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _populate = Reaction(engine, () {
      if (isDestroyed) return;
      final rows = ModelRows.of(model.value);
      final component = delegate.value;
      untracked(() {
        _delegates.update(
          rows,
          component is QmlComponent ? component : null,
          parent: contentItem,
          added: (i, o) {
            if (o is QuickItem) {
              final previous = i == 0 ? null : _delegates.objects[i - 1];
              o.setParentItem(contentItem,
                  after: previous is QuickItem ? previous : null);
            }
          },
          removed: (_, _) {},
        );
        count.store(_delegates.objects.length);
        _clamp();
      });
    })
      ..start();
    _arrange = Reaction(engine, () {
      if (isDestroyed) return;
      count.value;
      final horizontal = orientation.integer == 1;
      final gap = spacing.number;
      var at = 0.0, across = 0.0;
      final items = _delegates.objects.whereType<QuickItem>().toList();
      for (var i = 0; i < items.length; i++) {
        final c = items[i];
        if (horizontal) {
          c.x.store(at);
          at += c.width.number;
          across = math.max(across, c.height.number);
        } else {
          c.y.store(at);
          at += c.height.number;
          across = math.max(across, c.width.number);
        }
        if (i < items.length - 1) at += gap;
      }
      if (horizontal) {
        contentWidth.store(at);
        implicitHeight.store(across);
        implicitWidth.store(at);
      } else {
        contentHeight.store(at);
        implicitWidth.store(across);
        implicitHeight.store(at);
      }
      final current = currentIndex.integer;
      currentItem.store(current >= 0 && current < items.length
          ? items[current]
          : null);
    })
      ..start();
  }

  @override
  void onDestroy() {
    _populate?.dispose();
    _arrange?.dispose();
    _delegates.clear((_, _) {});
    super.onDestroy();
  }
}
