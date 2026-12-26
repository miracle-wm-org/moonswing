/// Pointer input: `MouseArea`, and the handlers that stand for the item they
/// are written in (`HoverHandler`, `TapHandler`, `WheelHandler`).
library;

import 'dart:async';
import 'dart:ui' as ui;

import '../engine/core.dart';
import '../engine/value_types.dart';
import '../js/values.dart';
import 'item.dart';

/// The event a handler is given: `mouse.x`, `mouse.button`, `wheel.angleDelta`.
class MouseEvent extends JsHost {
  MouseEvent(PointerInfo info,
      {this.wasHeld = false, double dx = 0, double dy = 0})
      : _fields = {
          'x': info.local.dx,
          'y': info.local.dy,
          'button': info.button,
          'buttons': info.buttons,
          'modifiers': info.modifiers,
          'accepted': true,
          'wasHeld': wasHeld,
          'source': 0,
          'flags': 0,
          'inverted': false,
          'angleDelta': QValue.point(dx, dy),
          'pixelDelta': QValue.point(dx / 8, dy / 8),
        };

  final bool wasHeld;
  final Map<String, Object?> _fields;

  bool get accepted => toBool(_fields['accepted']);

  @override
  Object? getMember(String name) =>
      _fields.containsKey(name) ? _fields[name] : undefined;

  @override
  bool setMember(String name, Object? value) {
    _fields[name] = value;
    return true;
  }

  @override
  Iterable<String> get memberNames => _fields.keys;
}

const int kDoubleClickMs = 400;
const int kPressAndHoldMs = 800;

class MouseArea extends QuickItem implements PointerTarget {
  MouseArea(super.engine) {
    hoverEnabled = define('hoverEnabled', false, kind: PropKind.boolean);
    acceptedButtons = define('acceptedButtons', 1, kind: PropKind.integer);
    containsMouse =
        define('containsMouse', false, kind: PropKind.boolean, readOnly: true);
    containsPress =
        define('containsPress', false, kind: PropKind.boolean, readOnly: true);
    pressedProp = define('pressed', false, kind: PropKind.boolean, readOnly: true);
    pressedButtons =
        define('pressedButtons', 0, kind: PropKind.integer, readOnly: true);
    mouseX = define('mouseX', 0.0, kind: PropKind.real, readOnly: true);
    mouseY = define('mouseY', 0.0, kind: PropKind.real, readOnly: true);
    define('cursorShape', 0, kind: PropKind.integer);
    define('preventStealing', false, kind: PropKind.boolean);
    define('propagateComposedEvents', false, kind: PropKind.boolean);
    define('scrollGestureEnabled', true, kind: PropKind.boolean);
    define('pressAndHoldInterval', kPressAndHoldMs, kind: PropKind.integer);
    define('drag', _DragGroup(engine), kind: PropKind.object, readOnly: true);
    // The property is `pressed`; so is the signal, which `onPressed` finds.
    _pressedSignal = QmlSignal(engine, 'pressed', const ['mouse']);
    releasedSignal = signal('released', const ['mouse']);
    clicked = signal('clicked', const ['mouse']);
    doubleClicked = signal('doubleClicked', const ['mouse']);
    pressAndHold = signal('pressAndHold', const ['mouse']);
    canceled = signal('canceled');
    entered = signal('entered');
    exited = signal('exited');
    positionChanged = signal('positionChanged', const ['mouse']);
    wheelSignal = signal('wheel', const ['wheel']);
  }

  late final Prop hoverEnabled, acceptedButtons, containsMouse, containsPress;
  late final Prop pressedProp, pressedButtons, mouseX, mouseY;
  late final QmlSignal _pressedSignal, releasedSignal, clicked, doubleClicked;
  late final QmlSignal pressAndHold, canceled, entered, exited;
  late final QmlSignal positionChanged, wheelSignal;

  QuickScene? _registered;
  Timer? _holdTimer;
  bool _held = false;
  DateTime? _lastClick;

  @override
  QmlSignal? findSignal(String name) =>
      name == 'pressed' ? _pressedSignal : super.findSignal(name);

  @override
  void sceneChanged() => _register();

  void _register() {
    final s = isDestroyed ? null : scene;
    if (identical(s, _registered)) return;
    _registered?.removeTarget(this);
    _registered = s;
    s?.addTarget(this);
  }

  // -- PointerTarget --------------------------------------------------------

  @override
  QuickItem get targetItem => this;

  @override
  bool get pointerEnabled => enabled.peekFlag;

  @override
  bool get acceptsHover => hoverEnabled.peekFlag;

  @override
  int get acceptedButtonMask =>
      acceptedButtons.peek is num ? (acceptedButtons.peek as num).toInt() : 1;

  @override
  bool get wantsWheel => wheelSignal.hasListeners;

  @override
  bool get tracksMotion {
    if (positionChanged.hasListeners) return true;
    final drag = props['drag']!.peek;
    return drag is QmlObject && drag.props['target']!.peek != null;
  }

  void _position(ui.Offset local) {
    mouseX.store(local.dx);
    mouseY.store(local.dy);
  }

  @override
  void hoverChanged(bool hovered, ui.Offset local) {
    if (isDestroyed) return;
    if (hovered) _position(local);
    if (containsMouse.store(hovered)) {
      (hovered ? entered : exited).emit();
    }
  }

  @override
  void hoverMoved(ui.Offset local) {
    _position(local);
    if (positionChanged.hasListeners) {
      positionChanged.emit([MouseEvent(PointerInfo(local, 0, 0, 0))]);
    }
  }

  @override
  void pressed(PointerInfo info) {
    _position(info.local);
    _held = false;
    pressedButtons.store(info.buttons == 0 ? info.button : info.buttons);
    pressedProp.store(true);
    containsPress.store(true);
    if (!hoverEnabled.peekFlag && containsMouse.store(true)) entered.emit();
    _pressedSignal.emit([MouseEvent(info)]);
    _holdTimer?.cancel();
    if (pressAndHold.hasListeners) {
      final ms = toInt(props['pressAndHoldInterval']!.peek, kPressAndHoldMs);
      _holdTimer = engine.later(() {
        if (!pressedProp.peekFlag || isDestroyed) return;
        _held = true;
        pressAndHold.emit([MouseEvent(info, wasHeld: true)]);
      }, ms);
    }
  }

  @override
  void moved(PointerInfo info) {
    _position(info.local);
    final inside = localRect.contains(info.local);
    containsPress.store(inside && pressedProp.peekFlag);
    if (containsMouse.store(inside)) (inside ? entered : exited).emit();
    if (positionChanged.hasListeners) positionChanged.emit([MouseEvent(info)]);
  }

  @override
  void released(PointerInfo info,
      {required bool inside, required bool canceled}) {
    _holdTimer?.cancel();
    _holdTimer = null;
    _position(info.local);
    pressedProp.store(false);
    containsPress.store(false);
    pressedButtons.store(0);
    if (isDestroyed) return;
    if (canceled) {
      this.canceled.emit();
    } else {
      releasedSignal.emit([MouseEvent(info, wasHeld: _held)]);
      if (inside && !isDestroyed) {
        clicked.emit([MouseEvent(info, wasHeld: _held)]);
        final now = DateTime.now();
        final last = _lastClick;
        if (last != null &&
            now.difference(last).inMilliseconds <= kDoubleClickMs) {
          _lastClick = null;
          doubleClicked.emit([MouseEvent(info)]);
        } else {
          _lastClick = now;
        }
      }
    }
    if (!hoverEnabled.peekFlag && !isDestroyed && containsMouse.store(false)) {
      exited.emit();
    }
  }

  @override
  bool wheel(PointerInfo info, double dx, double dy) {
    final event = MouseEvent(info, dx: dx, dy: dy);
    wheelSignal.emit([event]);
    return event.accepted;
  }

  @override
  void onDestroy() {
    _holdTimer?.cancel();
    _registered?.removeTarget(this);
    _registered = null;
    super.onDestroy();
  }
}

class _DragGroup extends QmlObject {
  _DragGroup(super.engine) {
    define('target', null, kind: PropKind.object);
    define('active', false, kind: PropKind.boolean);
    define('axis', 3, kind: PropKind.integer);
    for (final name in const ['minimumX', 'maximumX', 'minimumY', 'maximumY']) {
      define(name, 0.0, kind: PropKind.real);
    }
    define('filterChildren', false, kind: PropKind.boolean);
    define('smoothed', true, kind: PropKind.boolean);
    define('threshold', 10.0, kind: PropKind.real);
  }
}

/// A handler written inside an item, which takes input for that item.
abstract class PointerHandler extends QmlObject implements PointerTarget {
  PointerHandler(super.engine) {
    enabledProp = define('enabled', true, kind: PropKind.boolean);
    define('target', null, kind: PropKind.object);
    define('parent', null, kind: PropKind.object, readOnly: true);
    define('margin', 0.0, kind: PropKind.real);
    define('acceptedDevices', 0xff, kind: PropKind.integer);
    define('acceptedModifiers', 0, kind: PropKind.integer);
    define('grabPermissions', 0, kind: PropKind.integer);
    define('cursorShape', 0, kind: PropKind.integer);
  }

  late final Prop enabledProp;
  QuickScene? _registered;
  QuickItem? _item;

  @override
  void componentComplete() {
    super.componentComplete();
    final owner = parentObject;
    if (owner is QuickItem) {
      _item = owner;
      props['parent']!.store(owner);
      (owner.sceneListeners ??= []).add(_register);
      _register();
    }
  }

  void _register() {
    if (isDestroyed) return;
    final s = _item?.scene;
    if (identical(s, _registered)) return;
    _registered?.removeTarget(this);
    _registered = s;
    s?.addTarget(this);
  }

  @override
  QuickItem get targetItem => _item!;

  @override
  bool get pointerEnabled => enabledProp.peekFlag;

  @override
  bool get acceptsHover => false;

  @override
  int get acceptedButtonMask => 0;

  @override
  bool get wantsWheel => false;

  @override
  bool get tracksMotion => false;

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
  bool wheel(PointerInfo info, double dx, double dy) => false;

  @override
  void onDestroy() {
    _item?.sceneListeners?.remove(_register);
    _registered?.removeTarget(this);
    _registered = null;
  }
}

class HoverHandler extends PointerHandler {
  HoverHandler(super.engine) {
    hovered = define('hovered', false, kind: PropKind.boolean, readOnly: true);
    point = define('point', _point(ui.Offset.zero), readOnly: true);
    define('blocking', false, kind: PropKind.boolean);
  }

  late final Prop hovered, point;

  static Map<String, Object?> _point(ui.Offset p) => {
        'position': QValue.point(p.dx, p.dy),
        'scenePosition': QValue.point(p.dx, p.dy),
      };

  @override
  bool get acceptsHover => true;

  @override
  void hoverChanged(bool hovered, ui.Offset local) {
    if (isDestroyed) return;
    if (hovered) point.store(_point(local));
    this.hovered.store(hovered);
  }

  @override
  void hoverMoved(ui.Offset local) => point.store(_point(local));
}

class TapHandler extends PointerHandler {
  TapHandler(super.engine) {
    acceptedButtons = define('acceptedButtons', 1, kind: PropKind.integer);
    pressedProp = define('pressed', false, kind: PropKind.boolean, readOnly: true);
    define('tapCount', 0, kind: PropKind.integer, readOnly: true);
    define('timeHeld', -1.0, kind: PropKind.real, readOnly: true);
    define('gesturePolicy', 0, kind: PropKind.integer);
    define('exclusiveSignals', 0, kind: PropKind.integer);
    define('longPressThreshold', 0.8, kind: PropKind.real);
    tapped = signal('tapped', const ['eventPoint', 'button']);
    singleTapped = signal('singleTapped', const ['eventPoint', 'button']);
    doubleTapped = signal('doubleTapped', const ['eventPoint', 'button']);
    longPressed = signal('longPressed');
    canceled = signal('canceled', const ['eventPoint', 'button']);
  }

  late final Prop acceptedButtons, pressedProp;
  late final QmlSignal tapped, singleTapped, doubleTapped, longPressed, canceled;
  DateTime? _lastTap;
  Timer? _holdTimer;

  @override
  int get acceptedButtonMask =>
      acceptedButtons.peek is num ? (acceptedButtons.peek as num).toInt() : 1;

  Map<String, Object?> _eventPoint(PointerInfo info) => {
        'position': QValue.point(info.local.dx, info.local.dy),
        'modifiers': info.modifiers,
      };

  @override
  void pressed(PointerInfo info) {
    pressedProp.store(true);
    _holdTimer?.cancel();
    if (longPressed.hasListeners) {
      _holdTimer = engine.later(() {
        if (pressedProp.peekFlag && !isDestroyed) longPressed.emit();
      }, (toDouble(props['longPressThreshold']!.peek) * 1000).round());
    }
  }

  @override
  void released(PointerInfo info,
      {required bool inside, required bool canceled}) {
    _holdTimer?.cancel();
    pressedProp.store(false);
    if (isDestroyed) return;
    final args = [_eventPoint(info), info.button];
    if (canceled || !inside) {
      this.canceled.emit(args);
      return;
    }
    tapped.emit(args);
    final now = DateTime.now();
    final last = _lastTap;
    if (last != null && now.difference(last).inMilliseconds <= kDoubleClickMs) {
      _lastTap = null;
      props['tapCount']!.store(2);
      doubleTapped.emit(args);
    } else {
      _lastTap = now;
      props['tapCount']!.store(1);
      singleTapped.emit(args);
    }
  }

  @override
  void onDestroy() {
    _holdTimer?.cancel();
    super.onDestroy();
  }
}

class WheelHandler extends PointerHandler {
  WheelHandler(super.engine) {
    define('orientation', 2, kind: PropKind.integer);
    define('rotation', 0.0, kind: PropKind.real);
    define('property', '', kind: PropKind.string);
    define('invertible', true, kind: PropKind.boolean);
    define('rotationScale', 1.0, kind: PropKind.real);
    wheelSignal = signal('wheel', const ['event']);
  }

  late final QmlSignal wheelSignal;

  @override
  bool get wantsWheel => true;

  @override
  bool wheel(PointerInfo info, double dx, double dy) {
    final rotation = props['rotation']!;
    rotation.store(rotation.peekNumber + dy / 8);
    final event = MouseEvent(info, dx: dx, dy: dy);
    wheelSignal.emit([event]);
    return true;
  }
}
