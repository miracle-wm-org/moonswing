/// The Flutter side: a widget that shows a scene, sized by what is in it,
/// and hands it the pointer.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/engine.dart';
import 'animation.dart';
import 'item.dart';

/// The scene an object was made for, for what is created under it later and
/// needs somewhere to be shown: a window written in a `Scope`.
final Expando<QuickScene> sceneOfRoot = Expando();

QuickScene? sceneFor(QmlObject object) {
  for (QmlObject? o = object; o != null; o = o.parentObject) {
    final scene = sceneOfRoot[o];
    if (scene != null) return scene;
    if (o is QuickItem && o.scene != null) return o.scene;
  }
  return null;
}

/// Gives animations Flutter's frames. Idempotent.
void useFlutterFrames(QmlEngine engine) {
  AnimationClock.of(engine).scheduler ??= (callback) {
    SchedulerBinding.instance.scheduleFrameCallback(callback);
    SchedulerBinding.instance.ensureVisualUpdate();
  };
}

/// Shows one instance of a component.
///
/// The view is as large as what it shows. Along an axis whose `…FromParent`
/// is set, the root's `parent` is as long as the view is allowed to be — so
/// `height: parent.height` fills it — and along the other it is the root's
/// own length.
class QmlView extends StatefulWidget {
  const QmlView({
    super.key,
    required this.component,
    this.properties,
    this.inherited,
    this.widthFromParent = true,
    this.heightFromParent = true,
    this.clip = true,
    this.onCreated,
  });

  final QmlComponent component;

  /// Set on the root before its bindings run.
  final Map<String, Object?>? properties;

  /// Names in scope for every document made under the root.
  final Map<String, Object?>? inherited;
  final bool widthFromParent;
  final bool heightFromParent;
  final bool clip;

  /// Sees the root once it is made; null where it could not be.
  final void Function(QmlObject? root)? onCreated;

  @override
  State<QmlView> createState() => _QmlViewState();
}

/// One instance of a component and the scene it is shown in: what a
/// [QmlView] keeps, for a host that wants to hold it itself — to know at
/// once whether the document could be made.
class QmlInstance {
  QmlInstance(
    QmlComponent component, {
    Map<String, Object?>? properties,
    Map<String, Object?>? inherited,
  })  : engine = component.engine,
        scene = QuickScene(component.engine) {
    useFlutterFrames(engine);
    root = component.create(
      parent: scene.contentItem,
      properties: properties,
      inherited: inherited,
      onRoot: (root) => sceneOfRoot[root] = scene,
    );
  }

  final QmlEngine engine;
  final QuickScene scene;

  /// The document's root, or null where it could not be made.
  QmlObject? root;

  void dispose() {
    if (!engine.isDisposed) {
      engine.batch(() {
        root?.destroy();
        scene.contentItem.destroy();
      });
    }
    scene.dispose();
    root = null;
  }
}

class _QmlViewState extends State<QmlView> {
  late QmlInstance _instance;

  @override
  void initState() {
    super.initState();
    _create();
  }

  void _create() {
    _instance = QmlInstance(widget.component,
        properties: widget.properties, inherited: widget.inherited);
    widget.onCreated?.call(_instance.root);
  }

  @override
  void didUpdateWidget(QmlView old) {
    super.didUpdateWidget(old);
    if (!identical(old.component, widget.component)) {
      _instance.dispose();
      _create();
    }
  }

  @override
  void dispose() {
    _instance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => QmlSceneView(
        scene: _instance.scene,
        widthFromParent: widget.widthFromParent,
        heightFromParent: widget.heightFromParent,
        clip: widget.clip,
      );
}

/// Shows a scene somebody else owns.
class QmlSceneView extends LeafRenderObjectWidget {
  const QmlSceneView({
    super.key,
    required this.scene,
    this.widthFromParent = true,
    this.heightFromParent = true,
    this.clip = true,
    this.dragCancelsPress = false,
    this.onMotionTracked,
  });

  final QuickScene scene;
  final bool widthFromParent;
  final bool heightFromParent;
  final bool clip;

  /// Whether a press that travels is given up — no click — unless what took
  /// it follows the pointer. For a host that drags the view itself: a bar
  /// whose modules are reordered by dragging them.
  final bool dragCancelsPress;

  /// Called when a press starts to move under something that follows it: the
  /// host's cue that this drag is the document's, not its own.
  final VoidCallback? onMotionTracked;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderQmlScene(
      scene,
      widthFromParent: widthFromParent,
      heightFromParent: heightFromParent,
      clip: clip)
    ..dragCancelsPress = dragCancelsPress
    ..onMotionTracked = onMotionTracked;

  @override
  void updateRenderObject(BuildContext context, RenderQmlScene renderObject) {
    renderObject
      ..scene = scene
      ..widthFromParent = widthFromParent
      ..heightFromParent = heightFromParent
      ..clip = clip
      ..dragCancelsPress = dragCancelsPress
      ..onMotionTracked = onMotionTracked;
  }
}

class _Winner extends GestureArenaMember {
  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {}
}

/// One notch of a mouse wheel as the Linux embedder reports it, in pixels.
const double _pixelsPerNotch = 53.0;

class RenderQmlScene extends RenderBox implements MouseTrackerAnnotation {
  RenderQmlScene(this._scene,
      {required bool widthFromParent,
      required bool heightFromParent,
      required bool clip})
      : _widthFromParent = widthFromParent,
        _heightFromParent = heightFromParent,
        _clip = clip;

  QuickScene _scene;
  bool _widthFromParent;
  bool _heightFromParent;
  bool _clip;
  bool _inLayout = false;
  Size _content = Size.zero;

  set scene(QuickScene value) {
    if (identical(value, _scene)) return;
    if (attached) _disconnect();
    _scene = value;
    if (attached) _connect();
    markNeedsLayout();
  }

  set widthFromParent(bool value) {
    if (value == _widthFromParent) return;
    _widthFromParent = value;
    markNeedsLayout();
  }

  set heightFromParent(bool value) {
    if (value == _heightFromParent) return;
    _heightFromParent = value;
    markNeedsLayout();
  }

  set clip(bool value) {
    if (value == _clip) return;
    _clip = value;
    markNeedsPaint();
  }

  void _connect() {
    _scene.onNeedsPaint = _needsPaint;
    _scene.engine.addSettledListener(_settled);
  }

  void _disconnect() {
    if (identical(_scene.onNeedsPaint, _needsPaint)) _scene.onNeedsPaint = null;
    _scene.engine.removeSettledListener(_settled);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _connect();
  }

  @override
  void detach() {
    _disconnect();
    super.detach();
  }

  void _needsPaint() {
    if (!attached || _inLayout) return;
    // Nothing in the engine changes while Flutter paints, but a view may be
    // told of a change from another view's layout; that is still before
    // paint, and marking is allowed there.
    if (owner?.debugDoingPaint ?? false) return;
    markNeedsPaint();
  }

  /// The engine has finished a round of work: has what is shown changed
  /// size?
  ///
  /// One engine draws many views, so the round may be another view's layout
  /// — which is no time to mark this one. It is asked again after the frame.
  void _settled() {
    if (!attached || _inLayout || !_laidOut) return;
    if (_measure() == _content) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_recheck) return;
      _recheck = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _recheck = false;
        if (attached && _measure() != _content) markNeedsLayout();
      });
      SchedulerBinding.instance.scheduleFrame();
      return;
    }
    markNeedsLayout();
  }

  bool _laidOut = false;
  bool _recheck = false;

  /// How far the scene's content reaches.
  Size _measure() {
    var w = 0.0, h = 0.0;
    for (final c in _scene.contentItem.childItems) {
      if (!c.visible.peekFlag) continue;
      w = math.max(w, c.x.peekNumber + c.width.peekNumber);
      h = math.max(h, c.y.peekNumber + c.height.peekNumber);
    }
    return Size(w.isFinite ? w.ceilToDouble() : 0, h.isFinite ? h.ceilToDouble() : 0);
  }

  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    _inLayout = true;
    try {
      final c = constraints;
      final view = _scene.contentItem;
      final givenW = _widthFromParent && c.hasBoundedWidth ? c.maxWidth : null;
      final givenH = _heightFromParent && c.hasBoundedHeight ? c.maxHeight : null;
      _scene.engine.batch(() {
        _scene.givesWidth.store(givenW != null);
        _scene.givesHeight.store(givenH != null);
        if (givenW != null) view.width.store(givenW);
        if (givenH != null) view.height.store(givenH);
      });
      var content = _measure();
      if (givenW == null || givenH == null) {
        _scene.engine.batch(() {
          if (givenW == null) view.width.store(content.width);
          if (givenH == null) view.height.store(content.height);
        });
        content = _measure();
      }
      _content = content;
      _laidOut = true;
      size = c.constrain(content);
    } finally {
      _inLayout = false;
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_measure());

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    if (_clip) canvas.clipRect(Offset.zero & size);
    _scene.paint(canvas);
    canvas.restore();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  static int _modifiers() {
    final keyboard = HardwareKeyboard.instance;
    return (keyboard.isShiftPressed ? 0x02000000 : 0) |
        (keyboard.isControlPressed ? 0x04000000 : 0) |
        (keyboard.isAltPressed ? 0x08000000 : 0) |
        (keyboard.isMetaPressed ? 0x10000000 : 0);
  }

  final Map<int, int> _down = {};
  final Map<int, Offset> _downAt = {};
  bool dragCancelsPress = false;
  VoidCallback? onMotionTracked;

  @override
  void handleEvent(PointerEvent event, covariant BoxHitTestEntry entry) {
    final local = event.localPosition;
    if (event is PointerHoverEvent) {
      _scene.pointerHover(local);
    } else if (event is PointerDownEvent) {
      // Flutter's button bits are Qt's: primary 1, secondary 2, middle 4.
      final button = event.buttons & -event.buttons;
      if (_scene.pointerDown(local, button, event.buttons, _modifiers())) {
        _down[event.pointer] = button;
        _downAt[event.pointer] = event.position;
        // The press is the scene's: nothing around the view also takes it.
        GestureBinding.instance.gestureArena
            .add(event.pointer, _Winner())
            .resolve(GestureDisposition.accepted);
      }
    } else if (event is PointerMoveEvent) {
      if (!_down.containsKey(event.pointer)) return;
      final start = _downAt[event.pointer];
      if (start != null && _scene.grabTracksMotion) {
        // What took the press follows it: the drag is the document's.
        _downAt.remove(event.pointer);
        onMotionTracked?.call();
      } else if (dragCancelsPress &&
          start != null &&
          (event.position - start).distance > kTouchSlop) {
        // The host is dragging the view; this is no longer a click.
        _down.remove(event.pointer);
        _downAt.remove(event.pointer);
        _scene.pointerUp(local, event.buttons, _modifiers(), canceled: true);
        return;
      }
      _scene.pointerMove(local, event.buttons, _modifiers());
    } else if (event is PointerUpEvent) {
      _downAt.remove(event.pointer);
      if (_down.remove(event.pointer) != null) {
        _scene.pointerUp(local, event.buttons, _modifiers());
      }
    } else if (event is PointerCancelEvent) {
      _downAt.remove(event.pointer);
      if (_down.remove(event.pointer) != null) {
        _scene.pointerUp(local, 0, _modifiers(), canceled: true);
      }
    } else if (event is PointerScrollEvent) {
      if (_scene.wouldScroll(local)) {
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          final scroll = e as PointerScrollEvent;
          _scene.pointerScroll(
              local,
              -scroll.scrollDelta.dx / _pixelsPerNotch * 120,
              -scroll.scrollDelta.dy / _pixelsPerNotch * 120,
              _modifiers());
        });
      }
    }
  }

  // -- MouseTrackerAnnotation -----------------------------------------------

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => (_) => _scene.pointerExit();

  @override
  MouseCursor get cursor => MouseCursor.defer;

  @override
  bool get validForMouseTracker => attached;
}
