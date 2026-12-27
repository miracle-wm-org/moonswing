/// Animations: values moved over time, frame by frame.
///
/// One [AnimationClock] per engine runs whatever is animating and asks the
/// host for a frame only while something is — a document at rest schedules
/// nothing.
library;

import 'dart:math' as math;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/engine.dart';
import '../engine/value_types.dart';
import '../js/values.dart';
import 'item.dart';

/// Asks for one call at the next frame, with that frame's time.
typedef FrameScheduler = void Function(void Function(Duration time) callback);

class AnimationClock {
  AnimationClock._(this.engine);

  static final Expando<AnimationClock> _of = Expando();
  static AnimationClock of(QmlEngine engine) =>
      _of[engine] ??= AnimationClock._(engine);

  final QmlEngine engine;

  /// The host's frames; set by the view. Unset, animations jump to their
  /// end — there is nothing to draw the frames in between on.
  FrameScheduler? scheduler;

  final List<QmlAnimation> _running = [];
  bool _scheduled = false;
  Duration? _last;

  bool get isIdle => _running.isEmpty;

  void add(QmlAnimation animation) {
    if (_running.contains(animation)) return;
    if (scheduler == null) {
      animation._finishNow();
      return;
    }
    _running.add(animation);
    _schedule();
  }

  void remove(QmlAnimation animation) => _running.remove(animation);

  void _schedule() {
    if (_scheduled || _running.isEmpty) return;
    final s = scheduler;
    if (s == null) return;
    _scheduled = true;
    s(_tick);
  }

  void _tick(Duration time) {
    _scheduled = false;
    if (engine.isDisposed) return;
    final last = _last;
    _last = time;
    // The first frame of a run has no frame before it to measure from.
    final dt = last == null
        ? 0.0
        : (time - last).inMicroseconds.clamp(0, 250000) / 1000.0;
    engine.batch(() {
      for (final a in _running.toList(growable: false)) {
        if (a.isDestroyed) {
          _running.remove(a);
          continue;
        }
        a._advance(dt);
      }
    });
    if (_running.isEmpty) {
      _last = null;
    } else {
      _schedule();
    }
  }
}

// ---------------------------------------------------------------------------
// Easing
// ---------------------------------------------------------------------------

const Map<String, int> kEasingEnums = {
  'Linear': 0, 'InQuad': 1, 'OutQuad': 2, 'InOutQuad': 3, 'OutInQuad': 4, //
  'InCubic': 5, 'OutCubic': 6, 'InOutCubic': 7, 'OutInCubic': 8,
  'InQuart': 9, 'OutQuart': 10, 'InOutQuart': 11, 'OutInQuart': 12,
  'InQuint': 13, 'OutQuint': 14, 'InOutQuint': 15, 'OutInQuint': 16,
  'InSine': 17, 'OutSine': 18, 'InOutSine': 19, 'OutInSine': 20,
  'InExpo': 21, 'OutExpo': 22, 'InOutExpo': 23, 'OutInExpo': 24,
  'InCirc': 25, 'OutCirc': 26, 'InOutCirc': 27, 'OutInCirc': 28,
  'InElastic': 29, 'OutElastic': 30, 'InOutElastic': 31, 'OutInElastic': 32,
  'InBack': 33, 'OutBack': 34, 'InOutBack': 35, 'OutInBack': 36,
  'InBounce': 37, 'OutBounce': 38, 'InOutBounce': 39, 'OutInBounce': 40,
  'BezierSpline': 45, 'Bezier': 45,
};

double _bounceOut(double t) {
  const n = 7.5625, d = 2.75;
  if (t < 1 / d) return n * t * t;
  if (t < 2 / d) {
    t -= 1.5 / d;
    return n * t * t + 0.75;
  }
  if (t < 2.5 / d) {
    t -= 2.25 / d;
    return n * t * t + 0.9375;
  }
  t -= 2.625 / d;
  return n * t * t + 0.984375;
}

double _easeIn(int family, double t, double overshoot) {
  switch (family) {
    case 0:
      return t * t;
    case 1:
      return t * t * t;
    case 2:
      return t * t * t * t;
    case 3:
      return t * t * t * t * t;
    case 4:
      return 1 - math.cos(t * math.pi / 2);
    case 5:
      return t == 0 ? 0 : math.pow(2, 10 * (t - 1)).toDouble();
    case 6:
      return 1 - math.sqrt(1 - t * t);
    case 7:
      if (t == 0 || t == 1) return t;
      return -math.pow(2, 10 * (t - 1)) *
          math.sin((t - 1.075) * 2 * math.pi / 0.3);
    case 8:
      return t * t * ((overshoot + 1) * t - overshoot);
    default:
      return 1 - _bounceOut(1 - t);
  }
}

/// A cubic bezier through (0,0) and (1,1), as CSS and Material spell an
/// easing: the y at the curve's x == [t].
double _bezier(List<double> c, double t) {
  if (c.length < 4) return t;
  final x1 = c[0], y1 = c[1], x2 = c[2], y2 = c[3];
  double at(double a, double b, double s) =>
      3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s;
  var lo = 0.0, hi = 1.0, s = t;
  for (var i = 0; i < 24; i++) {
    final x = at(x1, x2, s);
    if ((x - t).abs() < 1e-5) break;
    if (x < t) {
      lo = s;
    } else {
      hi = s;
    }
    s = (lo + hi) / 2;
  }
  return at(y1, y2, s);
}

double ease(int type, double t, {double overshoot = 1.70158, List<double>? bezier}) {
  t = t.clamp(0.0, 1.0);
  if (type == 0) return t;
  if (type == 45) return bezier == null ? t : _bezier(bezier, t);
  if (type < 1 || type > 40) return t;
  final family = (type - 1) ~/ 4;
  switch ((type - 1) % 4) {
    case 0:
      return _easeIn(family, t, overshoot);
    case 1:
      return 1 - _easeIn(family, 1 - t, overshoot);
    case 2:
      return t < 0.5
          ? _easeIn(family, t * 2, overshoot) / 2
          : 1 - _easeIn(family, (1 - t) * 2, overshoot) / 2;
    default:
      return t < 0.5
          ? (1 - _easeIn(family, 1 - t * 2, overshoot)) / 2
          : 0.5 + _easeIn(family, t * 2 - 1, overshoot) / 2;
  }
}

class EasingGroup extends QmlObject {
  EasingGroup(super.engine) {
    type = define('type', 0, kind: PropKind.integer);
    define('amplitude', 1.0, kind: PropKind.real);
    overshoot = define('overshoot', 1.70158, kind: PropKind.real);
    define('period', 0.3, kind: PropKind.real);
    bezierCurve = define('bezierCurve', <Object?>[], kind: PropKind.list);
  }

  late final Prop type, overshoot, bezierCurve;

  double apply(double t) {
    final curve = bezierCurve.peek;
    return ease(type.peekNumber.toInt(), t,
        overshoot: overshoot.peekNumber,
        bezier: curve is List && curve.length >= 4
            ? [for (final v in curve) toDouble(v)]
            : null);
  }
}

// ---------------------------------------------------------------------------
// Animations
// ---------------------------------------------------------------------------

/// What a `Behavior` or a `Transition` hands the animations inside it: the
/// property to move and where to.
class AnimationJob {
  AnimationJob(this.targets);
  final Map<Prop, Object?> targets;
}

abstract class QmlAnimation extends QmlObject implements PropertyValueSource {
  QmlAnimation(super.engine) {
    running =
        define('running', false, kind: PropKind.boolean, onChanged: _runningChanged);
    paused = define('paused', false, kind: PropKind.boolean);
    loops = define('loops', 1, kind: PropKind.integer);
    define('alwaysRunToEnd', false, kind: PropKind.boolean);
    started = signal('started');
    stopped = signal('stopped');
    finished = signal('finished');
    method('start', (_) {
      running.write(true);
      return undefined;
    });
    method('stop', (_) {
      running.write(false);
      return undefined;
    });
    method('restart', (_) {
      _halt();
      running.store(false);
      running.write(true);
      return undefined;
    });
    method('complete', (_) {
      _finishNow();
      return undefined;
    });
    method('pause', (_) {
      paused.write(true);
      return undefined;
    });
    method('resume', (_) {
      paused.write(false);
      return undefined;
    });
  }

  late final Prop running, paused, loops;
  late final QmlSignal started, stopped, finished;

  /// The property a `Type on property` or a behaviour gave this animation.
  Prop? defaultTarget;
  AnimationJob? job;

  double _elapsed = 0;
  int _loop = 0;
  bool _active = false;

  // What a parent group keeps for its children.
  bool entered = false;
  bool done = false;

  /// One pass, in milliseconds.
  double get duration;

  /// The pass begins: starting values are read.
  void enter();

  /// The state [t] milliseconds into the pass.
  void apply(double t);

  @override
  void setTarget(Prop target) {
    defaultTarget = target;
    running.store(true);
    if (isComplete) _runningChanged();
  }

  @override
  void componentComplete() {
    super.componentComplete();
    // A child of a group is run by the group.
    if (parentObject is QmlAnimation ||
        parentObject is Behavior ||
        parentObject is Transition) {
      return;
    }
    if (running.peekFlag) _begin();
  }

  void _runningChanged() {
    if (!isComplete || isDestroyed) return;
    if (running.peekFlag) {
      if (!_active) _begin();
    } else if (_active) {
      _halt();
      stopped.emit();
    }
  }

  void _begin() {
    _active = true;
    _elapsed = 0;
    _loop = 0;
    enter();
    apply(0);
    started.emit();
    AnimationClock.of(engine).add(this);
  }

  void _halt() {
    _active = false;
    AnimationClock.of(engine).remove(this);
  }

  /// Runs [job] with this animation: a behaviour's or a transition's.
  void runJob(AnimationJob job) {
    this.job = job;
    _halt();
    running.store(true);
    _begin();
  }

  void _advance(double dt) {
    if (!_active || paused.peekFlag) return;
    _elapsed += dt;
    final length = duration;
    final count = loops.peekNumber.toInt();
    while (_elapsed >= length) {
      apply(length);
      _loop++;
      if (count >= 0 && _loop >= count) {
        _complete();
        return;
      }
      if (length <= 0) return;
      _elapsed -= length;
      enter();
    }
    apply(_elapsed);
  }

  void _finishNow() {
    if (!_active) {
      enter();
    }
    apply(duration);
    _complete();
  }

  void _complete() {
    _halt();
    running.store(false);
    stopped.emit();
    finished.emit();
  }

  @override
  void onDestroy() => _halt();
}

Object? _interpolate(Object? from, Object? to, double t) {
  if (from is num && to is num) return from + (to - from) * t;
  if (from is QColor && to is QColor) {
    return QColor(
        from.r + (to.r - from.r) * t,
        from.g + (to.g - from.g) * t,
        from.b + (to.b - from.b) * t,
        from.a + (to.a - from.a) * t);
  }
  return t >= 1 ? to : from;
}

class PropertyAnimation extends QmlAnimation {
  PropertyAnimation(super.engine, {String defaultProperties = ''}) {
    target = define('target', null, kind: PropKind.object);
    targets = define('targets', <Object?>[], kind: PropKind.list);
    property = define('property', '', kind: PropKind.string);
    properties = define('properties', defaultProperties, kind: PropKind.string);
    from = define('from', undefined);
    to = define('to', undefined);
    durationProp = define('duration', 250, kind: PropKind.integer);
    easing = EasingGroup(engine);
    define('easing', easing, kind: PropKind.object, readOnly: true);
    define('exclude', <Object?>[], kind: PropKind.list);
    // SmoothedAnimation and SpringAnimation, which are run as the plain
    // animation they approximate.
    define('velocity', -1.0, kind: PropKind.real);
    define('reversingMode', 0, kind: PropKind.integer);
    define('maximumEasingTime', -1, kind: PropKind.integer);
    define('spring', 0.0, kind: PropKind.real);
    define('damping', 0.0, kind: PropKind.real);
    define('epsilon', 0.01, kind: PropKind.real);
    define('mass', 1.0, kind: PropKind.real);
    define('modulus', 0.0, kind: PropKind.real);
    define('direction', 0, kind: PropKind.integer);
  }

  late final Prop target, targets, property, properties, from, to, durationProp;
  late final EasingGroup easing;
  final List<(Prop, Object?, Object?)> _moves = [];

  @override
  double get duration => math.max(0, durationProp.peekNumber);

  Set<String> get _names => {
        if (property.peek != '') toStr(property.peek),
        ...toStr(properties.peek)
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty),
      };

  /// The animation that was handed a job or a target: this one, or the
  /// group it sits in.
  QmlAnimation get _root {
    QmlAnimation a = this;
    while (a.parentObject is QmlAnimation) {
      a = a.parentObject as QmlAnimation;
    }
    return a;
  }

  @override
  void enter() {
    _moves.clear();
    final names = _names;
    final explicitTo = to.peek;
    final explicitFrom = from.peek;
    final root = _root;
    final given = root.job;
    if (given != null) {
      // A behaviour's or a transition's properties, where the names match.
      given.targets.forEach((p, end) {
        if (names.isNotEmpty && !names.contains(p.name)) return;
        final own = target.peek;
        if (own is QmlObject && !identical(own, p.owner)) return;
        _add(p, explicitFrom, identical(explicitTo, undefined) ? end : explicitTo);
      });
      return;
    }
    final objects = <QmlObject>[
      if (target.peek is QmlObject) target.peek as QmlObject,
      for (final o in (targets.peek as List))
        if (o is QmlObject) o,
    ];
    final fallback = root.defaultTarget;
    if (objects.isEmpty && fallback != null) {
      if (names.isEmpty || names.contains(fallback.name)) {
        _add(fallback, explicitFrom, explicitTo);
      }
      return;
    }
    for (final object in objects) {
      for (final name in names) {
        final p = _resolve(object, name);
        if (p != null) _add(p, explicitFrom, explicitTo);
      }
    }
  }

  static Prop? _resolve(QmlObject object, String path) {
    var o = object;
    final parts = path.split('.');
    for (var i = 0; i < parts.length - 1; i++) {
      final next = o.props[parts[i]]?.peek;
      if (next is! QmlObject) return null;
      o = next;
    }
    return o.props[parts.last];
  }

  void _add(Prop p, Object? start, Object? end) {
    if (identical(end, undefined)) return;
    final a = identical(start, undefined) ? p.peek : p.coerce(start);
    _moves.add((p, a, p.coerce(end)));
  }

  @override
  void apply(double t) {
    final length = duration;
    final progress = length <= 0 ? 1.0 : (t / length).clamp(0.0, 1.0);
    final eased = easing.apply(progress);
    for (final (p, a, b) in _moves) {
      if (p.owner.isDestroyed) continue;
      p.store(progress >= 1 ? b : _interpolate(a, b, eased));
    }
  }
}

class PauseAnimation extends QmlAnimation {
  PauseAnimation(super.engine) {
    durationProp = define('duration', 250, kind: PropKind.integer);
  }

  late final Prop durationProp;

  @override
  double get duration => math.max(0, durationProp.peekNumber);

  @override
  void enter() {}

  @override
  void apply(double t) {}
}

class ScriptAction extends QmlAnimation implements HandlerSink {
  ScriptAction(super.engine) {
    script = define('script', undefined);
    define('scriptName', '', kind: PropKind.string);
  }

  late final Prop script;

  @override
  void addHandler(String signalName, void Function(List<Object?> args) run) {}

  /// The script is a binding that is not evaluated when the document is
  /// made: evaluating it is running it.
  @override
  bool defersBinding(String name) => name == 'script';

  @override
  double get duration => 0;

  @override
  void enter() {
    final b = script.binding;
    if (b == null) return;
    untracked(() {
      b.pending = true;
      b.evaluate();
      // It is run when the animation reaches it, never because something
      // it read has changed.
      b.clearDependencies();
      b.pending = true;
    });
  }

  @override
  void apply(double t) {}
}

class PropertyAction extends QmlAnimation {
  PropertyAction(super.engine) {
    target = define('target', null, kind: PropKind.object);
    property = define('property', '', kind: PropKind.string);
    define('properties', '', kind: PropKind.string);
    value = define('value', undefined);
  }

  late final Prop target, property, value;

  @override
  double get duration => 0;

  @override
  void enter() {
    final object = target.peek;
    final v = value.peek;
    if (object is QmlObject) {
      object.props[toStr(property.peek)]?.assign(v);
    } else {
      QmlAnimation root = this;
      while (root.parentObject is QmlAnimation) {
        root = root.parentObject as QmlAnimation;
      }
      final job = root.job;
      if (job != null) {
        job.targets.forEach((p, end) {
          if (toStr(property.peek).isEmpty || p.name == property.peek) {
            p.store(identical(v, undefined) ? end : p.coerce(v));
          }
        });
      } else {
        root.defaultTarget?.assign(v);
      }
    }
  }

  @override
  void apply(double t) {}
}

class AnimationGroup extends QmlAnimation {
  AnimationGroup(super.engine, {required this.sequential}) {
    animations = define('animations', <Object?>[], kind: PropKind.list);
    defaultProperty = 'animations';
  }

  final bool sequential;
  late final Prop animations;

  List<QmlAnimation> get _children =>
      (animations.peek as List).whereType<QmlAnimation>().toList();

  @override
  double get duration {
    var total = 0.0;
    for (final c in _children) {
      final d = c.duration * math.max(1, c.loops.peekNumber.toInt());
      total = sequential ? total + d : math.max(total, d);
    }
    return total;
  }

  @override
  void enter() {
    for (final c in _children) {
      c.entered = false;
      c.done = false;
    }
  }

  @override
  void apply(double t) {
    var start = 0.0;
    for (final c in _children) {
      final length = c.duration * math.max(1, c.loops.peekNumber.toInt());
      final begin = sequential ? start : 0.0;
      if (!c.entered && t >= begin) {
        c.entered = true;
        c.enter();
      }
      if (c.entered && !c.done) {
        final local = t - begin;
        if (local >= length) {
          c.apply(c.duration);
          c.done = true;
        } else {
          final one = c.duration;
          c.apply(one <= 0 ? 0 : local % one);
        }
      }
      start += length;
    }
  }
}

/// `Behavior on x { NumberAnimation { } }`: a write to the property is
/// animated to instead of landing.
class Behavior extends QmlObject implements PropertyValueSource, PropInterceptor {
  Behavior(super.engine) {
    animation = define('animation', null, kind: PropKind.object);
    enabled = define('enabled', true, kind: PropKind.boolean);
    define('targetValue', undefined, readOnly: true);
    defaultProperty = 'animation';
  }

  late final Prop animation, enabled;
  Prop? _target;

  @override
  void setTarget(Prop target) {
    _target = target;
    target.interceptor = this;
  }

  @override
  bool intercept(Prop prop, Object? value) {
    final a = animation.peek;
    if (a is! QmlAnimation || !enabled.peekFlag || !isComplete) return false;
    if (AnimationClock.of(engine).scheduler == null) return false;
    final current = prop.peek;
    // Only what can be moved through is animated.
    final movable = (current is num && value is num) ||
        (current is QColor && value is QColor);
    if (!movable) return false;
    if (current == value) return false;
    props['targetValue']!.store(value);
    a.runJob(AnimationJob({prop: value}));
    return true;
  }

  @override
  void onDestroy() {
    final t = _target;
    if (t != null && identical(t.interceptor, this)) t.interceptor = null;
  }
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

/// `PropertyChanges { target: item; color: "red" }`: whatever properties it
/// is given are the target's values in the state.
class PropertyChanges extends DynamicObject {
  PropertyChanges(super.engine) {
    define('target', null, kind: PropKind.object);
    define('explicit', false, kind: PropKind.boolean);
    define('restoreEntryValues', true, kind: PropKind.boolean);
  }

  static const _own = {'target', 'explicit', 'restoreEntryValues'};

  Map<Prop, Object?> changes() {
    final target = props['target']!.peek;
    if (target is! QmlObject) return const {};
    final out = <Prop, Object?>{};
    for (final p in props.values) {
      if (_own.contains(p.name)) continue;
      final tp = target.props[p.name];
      if (tp != null) out[tp] = p.peek;
    }
    return out;
  }
}

class QuickState extends QmlObject {
  QuickState(super.engine) {
    name = define('name', '', kind: PropKind.string);
    when = define('when', undefined, onChanged: _whenChanged);
    changes = define('changes', <Object?>[], kind: PropKind.list);
    define('extend', '', kind: PropKind.string);
    defaultProperty = 'changes';
  }

  late final Prop name, when, changes;

  void _whenChanged() {
    final owner = parentObject;
    if (owner is QuickItem) StateGroup.of(owner).whenChanged();
  }
}

class Transition extends QmlObject {
  Transition(super.engine) {
    from = define('from', '*', kind: PropKind.string);
    to = define('to', '*', kind: PropKind.string);
    animations = define('animations', <Object?>[], kind: PropKind.list);
    define('reversible', false, kind: PropKind.boolean);
    define('enabled', true, kind: PropKind.boolean);
    define('running', false, kind: PropKind.boolean, readOnly: true);
    defaultProperty = 'animations';
  }

  late final Prop from, to, animations;

  bool matches(String a, String b) {
    bool one(String pattern, String state) =>
        pattern == '*' || pattern.split(',').map((s) => s.trim()).contains(state);
    return one(toStr(from.peek), a) && one(toStr(to.peek), b);
  }
}

/// An item's states: which one it is in, and the values it had before.
class StateGroup {
  StateGroup._(this.item) {
    item.state.listen(_stateChanged);
  }

  static final Expando<StateGroup> _of = Expando();
  static StateGroup of(QuickItem item) => _of[item] ??= StateGroup._(item);

  /// Starts following an item's `state` once it has states to be in.
  static void attach(QuickItem item) {
    final states = item.states.peek;
    if (states is List && states.isNotEmpty) of(item).whenChanged();
  }

  final QuickItem item;
  String _current = '';
  final Map<Prop, Object?> _saved = {};

  void whenChanged() {
    if (!item.isComplete) return;
    final states = item.states.peek as List;
    var any = false;
    for (final s in states.whereType<QuickState>()) {
      final w = s.when.peek;
      if (identical(w, undefined)) continue;
      any = true;
      if (toBool(w)) {
        item.state.store(toStr(s.name.peek));
        return;
      }
    }
    if (any) item.state.store('');
  }

  void _stateChanged() {
    final next = toStr(item.state.peek);
    if (next == _current) return;
    final previous = _current;
    _current = next;
    final targets = <Prop, Object?>{..._saved};
    _saved.clear();
    final states = (item.states.peek as List).whereType<QuickState>();
    final state = states.where((s) => s.name.peek == next).firstOrNull;
    if (state != null) {
      for (final c in (state.changes.peek as List).whereType<PropertyChanges>()) {
        c.changes().forEach((p, v) {
          _saved[p] = targets.containsKey(p) ? targets[p] : p.peek;
          targets[p] = p.coerce(v);
        });
      }
    }
    final transitions =
        (item.props['transitions']!.peek as List).whereType<Transition>();
    final transition =
        transitions.where((t) => t.matches(previous, next)).firstOrNull;
    final animated = <Prop>{};
    if (transition != null &&
        AnimationClock.of(item.engine).scheduler != null) {
      final job = AnimationJob(targets);
      for (final a in (transition.animations.peek as List)
          .whereType<QmlAnimation>()) {
        animated.addAll(_claimed(a, targets));
        a.runJob(job);
      }
    }
    targets.forEach((p, v) {
      if (!animated.contains(p)) p.store(v);
    });
  }

  /// The properties [a] will move, so they are not also set outright.
  Set<Prop> _claimed(QmlAnimation a, Map<Prop, Object?> targets) {
    if (a is AnimationGroup) {
      return {
        for (final c in (a.animations.peek as List).whereType<QmlAnimation>())
          ..._claimed(c, targets),
      };
    }
    if (a is PropertyAnimation) {
      final names = a._names;
      return {
        for (final p in targets.keys)
          if (names.isEmpty || names.contains(p.name))
            if (targets[p] is num || targets[p] is QColor) p,
      };
    }
    return const {};
  }
}
