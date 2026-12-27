/// The reactive core: properties that know who read them, bindings that
/// re-evaluate when one of those changes, and the objects, signals and scopes
/// QML is made of.
///
/// A [Prop] read while a [Dependent] is evaluating records the dependency; a
/// [Prop] that changes re-runs its dependents. A [Binding] re-evaluates at
/// once, as QML's do — a handler that follows it sees the new value — while a
/// [Reaction] (layout, a text's measurement) is queued and run when the
/// outermost entry into the engine returns, so ten changes cost one layout.
library;

import '../js/ast.dart';
import '../js/values.dart';
import '../qml/document.dart';
import 'engine.dart';
import 'value_types.dart';

// ---------------------------------------------------------------------------
// Dependency tracking
// ---------------------------------------------------------------------------

/// The dependent being evaluated, which every property read reports to.
Dependent? _tracking;

/// Runs [body] with no dependent listening: a signal handler, or a read that
/// must not become a dependency.
T untracked<T>(T Function() body) {
  final saved = _tracking;
  _tracking = null;
  try {
    return body();
  } finally {
    _tracking = saved;
  }
}

abstract class Dependent {
  final List<Prop> _deps = [];
  bool disposed = false;

  /// One of the properties this read has changed.
  void invalidate();

  void _depend(Prop prop) {
    final dependents = prop._dependents ??= <Dependent>{};
    if (dependents.add(this)) _deps.add(prop);
  }

  void clearDependencies() {
    for (final prop in _deps) {
      prop._dependents?.remove(this);
    }
    _deps.clear();
  }

  T track<T>(T Function() body) {
    final saved = _tracking;
    _tracking = this;
    try {
      return body();
    } finally {
      _tracking = saved;
    }
  }

  void dispose() {
    disposed = true;
    clearDependencies();
  }
}

/// A computation re-run, later, when what it read changes: layout.
class Reaction extends Dependent {
  Reaction(this.engine, this._body);

  final QmlEngine engine;
  final void Function() _body;
  bool _queued = false;
  bool _running = false;

  @override
  void invalidate() {
    // What a reaction writes is its own business; it does not re-run for it.
    if (disposed || _running || _queued) return;
    _queued = true;
    engine.enqueue(this);
  }

  /// Queues the first run.
  void start() => invalidate();

  void run() {
    _queued = false;
    if (disposed) return;
    _running = true;
    clearDependencies();
    try {
      track(_body);
    } finally {
      _running = false;
    }
  }
}

// ---------------------------------------------------------------------------
// Properties
// ---------------------------------------------------------------------------

enum PropKind {
  variant,
  real,
  integer,
  boolean,
  string,
  color,
  url,
  object,
  list,
  component,
}

PropKind kindOfTypeName(String type) {
  if (type.startsWith('list<')) return PropKind.list;
  return switch (type) {
    'int' => PropKind.integer,
    'real' || 'double' => PropKind.real,
    'bool' => PropKind.boolean,
    'string' => PropKind.string,
    'color' => PropKind.color,
    'url' => PropKind.url,
    'var' || 'variant' || 'date' || 'point' || 'size' || 'rect' || 'font' =>
      PropKind.variant,
    'Component' => PropKind.component,
    _ => PropKind.object,
  };
}

Object? defaultForKind(PropKind kind) => switch (kind) {
      PropKind.real => 0.0,
      PropKind.integer => 0,
      PropKind.boolean => false,
      PropKind.string => '',
      PropKind.color => QColor.black,
      PropKind.url => '',
      PropKind.variant => undefined,
      PropKind.list => <Object?>[],
      PropKind.object || PropKind.component => null,
    };

/// What `Qt.binding(function)` returns: assigning it binds.
class QtBindingMarker {
  QtBindingMarker(this.function);
  final JsFunction function;
}

/// Takes a property's writes in place of the property: a `Behavior`.
abstract class PropInterceptor {
  /// Whether the write was taken; false lets it land as usual.
  bool intercept(Prop prop, Object? value);
}

class Prop {
  Prop(this.owner, this.name, this._value,
      {this.kind = PropKind.variant, this.readOnly = false, this.onChanged});

  final QmlObject owner;
  final String name;
  PropKind kind;
  bool readOnly;
  Object? _value;
  Binding? binding;
  Set<Dependent>? _dependents;
  List<void Function()>? _listeners;
  PropInterceptor? interceptor;

  /// The owner's own reaction to a change, run before anybody else's.
  void Function()? onChanged;

  /// Whether a document or a script has given this a value or a binding —
  /// what tells an explicit `width` from one following `implicitWidth`.
  bool isSet = false;

  /// `required property`: must be given by whoever creates the object.
  bool isRequired = false;

  /// The value, recording the read with whatever is evaluating.
  Object? get value {
    // A binding not yet evaluated is, first: the reader must not be told of
    // the change that is this property's own first value.
    final b = binding;
    if (b != null && b.pending && !b.deferred) b.evaluate();
    final tracking = _tracking;
    if (tracking != null) tracking._depend(this);
    return _value;
  }

  /// The value, unrecorded: for painting and for native code that is not
  /// itself a dependent.
  Object? get peek {
    final b = binding;
    if (b != null && b.pending && !b.deferred) b.evaluate();
    return _value;
  }

  double get number => toDouble(value);
  double get peekNumber => toDouble(peek);
  bool get flag => toBool(value);
  bool get peekFlag => toBool(peek);
  String get text => toStr(value);
  int get integer => toInt(value);

  /// A script's assignment: the value lands and any binding is gone.
  void write(Object? v, {QmlContext? from}) {
    if (readOnly) {
      throw JsError.type('Cannot assign to read-only property "$name"');
    }
    if (v is QtBindingMarker) {
      final fn = v.function;
      bind(Binding(this, () => fn.call(owner, const [])));
      binding!.evaluate();
      return;
    }
    final b = binding;
    if (b != null && !b._evaluating) removeBinding();
    isSet = true;
    assign(v, from: from);
  }

  /// Coerces and stores, through the interceptor if there is one.
  void assign(Object? v, {QmlContext? from}) {
    if (identical(v, undefined) && kind != PropKind.variant) {
      if (owner.resetProperty(this)) return;
      if (kind == PropKind.object ||
          kind == PropKind.component ||
          kind == PropKind.list) {
        v = null;
      } else {
        owner.engine.warn(
            'Unable to assign [undefined] to "$name" of ${owner.typeName}');
        return;
      }
    }
    final coerced = coerce(v, from: from);
    final i = interceptor;
    if (i != null && owner.isComplete && i.intercept(this, coerced)) return;
    store(coerced);
  }

  Object? coerce(Object? v, {QmlContext? from}) {
    switch (kind) {
      case PropKind.variant:
      case PropKind.object:
      case PropKind.component:
        return v;
      case PropKind.real:
        if (v is double) return v;
        final n = toNum(v);
        return n.isNaN ? 0.0 : n.toDouble();
      case PropKind.integer:
        return v is int ? v : toInt(v);
      case PropKind.boolean:
        return toBool(v);
      case PropKind.string:
        return isNullish(v) ? '' : toStr(v);
      case PropKind.color:
        final color = QColor.from(v);
        if (color == null) {
          if (!isNullish(v) && v != '') {
            owner.engine.warn('Unable to assign "${toStr(v)}" to color "$name"');
          }
          return _value;
        }
        return color;
      case PropKind.url:
        if (isNullish(v)) return '';
        return owner.engine
            .resolveUrl(toStr(v), from ?? owner.context);
      case PropKind.list:
        if (v == null || identical(v, undefined)) return <Object?>[];
        if (v is List) return v;
        if (v is JsIndexed && v is! QmlObject) {
          return List<Object?>.generate(v.length, v.at);
        }
        return <Object?>[v];
    }
  }

  /// Stores an already-typed value, as native code sets one: no coercion, no
  /// interceptor, and a binding stays.
  bool store(Object? v) {
    final old = _value;
    if (_same(old, v)) return false;
    _value = v;
    notify();
    return true;
  }

  static bool _same(Object? a, Object? b) {
    if (identical(a, b)) {
      // A list or object assigned again is how a script says it changed one
      // in place.
      return a is! List && a is! Map;
    }
    if (a is num && b is num) return a == b || (a.isNaN && b.isNaN);
    if (a is String && b is String) return a == b;
    if (a is QColor && b is QColor) return a == b;
    if (a is QValue) return a.strictEquals(b);
    return false;
  }

  void notify() {
    final engine = owner.engine;
    final saved = _tracking;
    _tracking = null;
    engine.changed = true;
    engine.enter();
    try {
      onChanged?.call();
      final dependents = _dependents;
      if (dependents != null && dependents.isNotEmpty) {
        for (final d in dependents.toList(growable: false)) {
          if (!d.disposed) d.invalidate();
        }
      }
      final listeners = _listeners;
      if (listeners != null && listeners.isNotEmpty) {
        for (final l in listeners.toList(growable: false)) {
          l();
        }
      }
    } finally {
      _tracking = saved;
      engine.leave();
    }
  }

  void bind(Binding b) {
    binding?.dispose();
    binding = b;
    isSet = true;
  }

  void removeBinding() {
    binding?.dispose();
    binding = null;
  }

  void listen(void Function() listener) =>
      (_listeners ??= []).add(listener);

  void unlisten(void Function() listener) => _listeners?.remove(listener);

  void dispose() {
    binding?.dispose();
    binding = null;
    _listeners = null;
    _dependents = null;
  }
}

/// A property kept equal to an expression.
class Binding extends Dependent {
  Binding(this.prop, this.compute, {this.context, this.line});

  final Prop prop;
  final Object? Function() compute;

  /// Where the expression was written, for a relative url and for an error.
  final QmlContext? context;
  final int? line;

  /// Not evaluated yet: a read of the property evaluates it first.
  bool pending = true;

  /// Evaluated only when its owner says so: a `ScriptAction`'s script.
  bool deferred = false;
  bool _evaluating = false;

  void evaluate() {
    if (disposed) return;
    final engine = prop.owner.engine;
    if (_evaluating) {
      engine.warn(
          'Binding loop detected for property "${prop.name}"',
          context: context,
          line: line);
      return;
    }
    _evaluating = true;
    pending = false;
    clearDependencies();
    engine.enter();
    try {
      // A deferred binding is a script to run, not a value to keep up.
      final value = deferred ? untracked(compute) : track(compute);
      if (!disposed) prop.assign(value, from: context);
    } catch (error) {
      engine.reportError(error, context: context, line: line);
    } finally {
      _evaluating = false;
      engine.leave();
    }
  }

  @override
  void invalidate() {
    if (!pending) evaluate();
  }
}

// ---------------------------------------------------------------------------
// Signals
// ---------------------------------------------------------------------------

class QmlSignal extends JsFunction {
  QmlSignal(this.engine, this.name, [this.parameters = const []]);

  final QmlEngine engine;
  @override
  final String name;
  final List<String> parameters;
  final List<Object> _slots = [];

  bool get hasListeners => _slots.isNotEmpty;

  /// Connects a Dart callback.
  void listen(void Function(List<Object?> args) slot) => _slots.add(slot);

  void connect(JsFunction slot) => _slots.add(slot);

  void disconnect(Object? slot) {
    if (slot == null) {
      _slots.clear();
    } else {
      _slots.remove(slot);
    }
  }

  void emit([List<Object?> args = const []]) {
    if (_slots.isEmpty) return;
    final saved = _tracking;
    _tracking = null;
    engine.enter();
    try {
      for (final slot in _slots.toList(growable: false)) {
        try {
          if (slot is JsFunction) {
            slot.call(undefined, args);
          } else {
            (slot as void Function(List<Object?>))(args);
          }
        } catch (error) {
          engine.reportError(error);
        }
      }
    } finally {
      _tracking = saved;
      engine.leave();
    }
  }

  @override
  Object? call(Object? thisArg, List<Object?> args) {
    emit(args);
    return undefined;
  }

  @override
  Object? getMember(String name) => switch (name) {
        'connect' => NativeFunction('connect', (_, args) {
            final slot = args.isEmpty ? null : args.last;
            if (slot is JsFunction) connect(slot);
            return undefined;
          }),
        'disconnect' => NativeFunction('disconnect', (_, args) {
            disconnect(args.isEmpty ? null : args.last);
            return undefined;
          }),
        _ => super.getMember(name),
      };
}

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

class QmlTypeInfo {
  QmlTypeInfo(
    this.name, {
    this.create,
    this.enums = const {},
    this.attached,
    this.singleton,
    this.isInstance,
    this.defaultIsComponent = false,
  });

  final String name;

  /// Makes one; null for a type that only carries enums or attached
  /// properties.
  final QmlObject Function(QmlEngine engine)? create;
  final Map<String, int> enums;

  /// Makes the object `Type.property` reads and writes on [target].
  final QmlObject Function(QmlEngine engine, QmlObject target)? attached;

  /// Makes the one instance of a singleton type.
  final QmlObject Function(QmlEngine engine)? singleton;
  final bool Function(Object? value)? isInstance;

  /// Whether a child written inside is kept as a component, not made:
  /// `Repeater { Rectangle {} }`.
  final bool defaultIsComponent;
}

class QmlModule {
  QmlModule(this.uri, Iterable<QmlTypeInfo> types)
      : types = {for (final t in types) t.name: t};

  final String uri;
  final Map<String, QmlTypeInfo> types;
}

/// A type named in an expression: `Text.AlignHCenter`, `Layout.fillWidth`,
/// `item instanceof Rectangle`.
class QmlTypeRef extends JsHost implements JsConstructor {
  QmlTypeRef(this.type, this.scopeObject, {this.documentEnums});

  final QmlTypeInfo? type;
  final QmlObject? scopeObject;

  /// A document type's `enum`s, flattened and by enum name.
  final QmlDocument? documentEnums;

  @override
  Object? getMember(String name) {
    final value = type?.enums[name];
    if (value != null) return value;
    final doc = documentEnums;
    if (doc != null) {
      final named = doc.root.enums[name];
      if (named != null) return Map<String, Object?>.of(named);
      for (final values in doc.root.enums.values) {
        final v = values[name];
        if (v != null) return v;
      }
    }
    final target = scopeObject;
    final t = type;
    if (target != null && t != null && t.attached != null) {
      return target.attachedFor(t)?.getMember(name) ?? undefined;
    }
    return undefined;
  }

  @override
  bool setMember(String name, Object? value) {
    final target = scopeObject;
    final t = type;
    if (target != null && t != null && t.attached != null) {
      return target.attachedFor(t)?.setMember(name, value) ?? false;
    }
    return false;
  }

  @override
  Object? construct(List<Object?> args) =>
      throw JsError.type('${type?.name} is not a constructor');

  @override
  bool hasInstance(Object? value) {
    if (value is! QmlObject) return false;
    final doc = documentEnums;
    if (doc != null) return value.documents?.contains(doc) ?? false;
    return type?.isInstance?.call(value) ?? identical(value.typeInfo, type);
  }

  @override
  String toString() => '[type ${type?.name ?? documentEnums?.name}]';
}

// ---------------------------------------------------------------------------
// Objects
// ---------------------------------------------------------------------------

class QmlObject extends JsHost {
  QmlObject(this.engine);

  final QmlEngine engine;
  QmlTypeInfo? typeInfo;

  /// The documents this object is the root of, outermost last: `Foo {}` made
  /// from `Foo.qml` whose root is `Bar {}` from `Bar.qml`.
  List<QmlDocument>? documents;

  /// The context the object was written in.
  QmlContext? context;
  String? id;
  QmlObject? parentObject;
  List<QmlObject>? _owned;

  final Map<String, Prop> props = {};
  Map<String, QmlSignal>? _signals;
  Map<String, JsFunction>? _methods;
  Map<QmlTypeInfo, QmlObject>? _attached;

  /// The property children written inside the object are appended to.
  String? defaultProperty;

  bool isComplete = false;
  bool isDestroyed = false;

  String get typeName =>
      documents?.last.name ?? typeInfo?.name ?? runtimeType.toString();

  List<QmlObject> get ownedChildren => _owned ?? const [];

  Prop define(String name, Object? value,
      {PropKind kind = PropKind.variant,
      bool readOnly = false,
      void Function()? onChanged}) {
    return props[name] =
        Prop(this, name, value, kind: kind, readOnly: readOnly, onChanged: onChanged);
  }

  QmlSignal signal(String name, [List<String> parameters = const []]) =>
      (_signals ??= {})[name] = QmlSignal(engine, name, parameters);

  QmlSignal? findSignal(String name) => _signals?[name];

  void method(String name, Object? Function(List<Object?> args) body) =>
      (_methods ??= {})[name] = NativeFunction(name, (_, args) => body(args));

  void addFunction(String name, JsFunction fn) => (_methods ??= {})[name] = fn;

  Prop? prop(String name) => props[name];

  /// The attached object of [type] on this one, made on first use.
  QmlObject? attachedFor(QmlTypeInfo type) {
    final make = type.attached;
    if (make == null) return null;
    return (_attached ??= {})[type] ??= make(engine, this)
      ..typeInfo = type
      ..parentObject = this;
  }

  QmlObject? attachedIfAny(QmlTypeInfo type) => _attached?[type];

  /// Takes [child] as this object's to destroy.
  void adopt(QmlObject child) {
    if (identical(child.parentObject, this)) return;
    child.parentObject?._owned?.remove(child);
    child.parentObject = this;
    (_owned ??= []).add(child);
  }

  /// Where `createObject(parent)` puts a new object: owned by [parent], and
  /// for an item, shown in it.
  void setCreationParent(QmlObject parent) => parent.adopt(this);

  /// A child written inside the object with no property named.
  void addChild(QmlObject child) {
    final name = defaultProperty;
    if (name != null) {
      appendToProperty(name, child);
    } else {
      adopt(child);
    }
  }

  /// Appends to a list property, or sets a single-valued one.
  void appendToProperty(String name, Object? value) {
    final p = props[name];
    if (p == null) {
      if (value is QmlObject) adopt(value);
      return;
    }
    if (!identical(p.owner, this)) {
      // An alias: the property is another object's.
      p.owner.appendToProperty(p.name, value);
      return;
    }
    if (p.kind == PropKind.list) {
      final list = p.peek;
      if (value is QmlObject) adopt(value);
      p.store(<Object?>[...(list is List ? list : const []), value]);
    } else {
      if (value is QmlObject) adopt(value);
      p.assign(value);
    }
  }

  /// Whether a binding on [name] is left unevaluated when the object is
  /// made — a script the object runs itself, later.
  bool defersBinding(String name) => false;

  /// Puts a property back to its default — `width = undefined`. False where
  /// the property has none to go back to.
  bool resetProperty(Prop prop) => false;

  /// Every binding of the component this object belongs to is in place.
  void componentComplete() {
    isComplete = true;
  }

  void destroy() {
    if (isDestroyed) return;
    isDestroyed = true;
    final attached = _attached;
    if (attached != null) {
      for (final a in attached.values.toList()) {
        a.destroy();
      }
    }
    onDestroy();
    final owned = _owned;
    if (owned != null) {
      for (final child in owned.toList()) {
        child.destroy();
      }
      owned.clear();
    }
    for (final p in props.values) {
      if (identical(p.owner, this)) p.dispose();
    }
    parentObject?._owned?.remove(this);
    parentObject = null;
  }

  /// Native teardown: a timer cancelled, a process killed.
  void onDestroy() {}

  // -- JsHost ---------------------------------------------------------------

  /// A member as a script reads it, or [notFound] — which a scope lookup
  /// needs to tell from a property holding `undefined`.
  Object? lookupMember(String name) {
    final p = props[name];
    if (p != null) return p.value;
    final s = _signals?[name];
    if (s != null) return s;
    final m = _methods?[name];
    if (m != null) return m;
    if (name.endsWith('Changed') && name.length > 7) {
      final target = props[name.substring(0, name.length - 7)];
      if (target != null) return changeSignal(target);
    }
    switch (name) {
      case 'destroy':
        return NativeFunction('destroy', (_, args) {
          final delay = args.isEmpty ? 0 : toInt(args[0]);
          engine.later(destroy, delay);
          return undefined;
        });
      case 'toString':
        return NativeFunction('toString', (_, _) => toString());
      case 'objectName':
        return '';
    }
    final value = typeInfo?.enums[name];
    if (value != null) return value;
    return notFound;
  }

  /// `xChanged` as a signal a script can `connect` to.
  QmlSignal changeSignal(Prop p) {
    final key = '${p.name}Changed';
    final existing = _signals?[key];
    if (existing != null) return existing;
    final s = signal(key);
    p.listen(s.emit);
    return s;
  }

  @override
  Object? getMember(String name) {
    final value = lookupMember(name);
    return identical(value, notFound) ? undefined : value;
  }

  @override
  bool hasMember(String name) => !identical(lookupMember(name), notFound);

  @override
  bool setMember(String name, Object? value) {
    final p = props[name];
    if (p == null) return false;
    p.write(value);
    return true;
  }

  @override
  Object? callMember(String name, List<Object?> args) {
    final m = _methods?[name];
    if (m != null) return m.call(this, args);
    final member = lookupMember(name);
    if (member is JsFunction) return member.call(this, args);
    throw JsError.type(
        "Property '$name' of object $this is not a function");
  }

  @override
  Iterable<String> get memberNames => props.keys;

  @override
  String toString() => id == null ? typeName : '$typeName($id)';
}

// ---------------------------------------------------------------------------
// Contexts and scopes
// ---------------------------------------------------------------------------

/// One instance of a component: the ids written in its document, and the
/// object at its root.
class QmlContext {
  QmlContext(this.engine, {this.parent, this.document});

  final QmlEngine engine;

  /// The context the component was declared in — what an inline delegate
  /// still sees — or null for a file's.
  final QmlContext? parent;
  final QmlDocument? document;
  final Map<String, QmlObject> ids = {};
  QmlObject? root;

  /// What a delegate is given by its model: `modelData`, `index`, a role.
  Map<String, Prop>? values;

  /// Names the host put in scope for everything made under one view, in
  /// whichever document: the bar a module sits in.
  Map<String, Object?>? inherited;

  void setValue(String name, Object? value) {
    final values = this.values ??= {};
    final existing = values[name];
    if (existing != null) {
      existing.store(value);
    } else {
      values[name] = Prop(engine.contextOwner, name, value);
    }
  }
}

/// The names an expression written on [scopeObject] in [context] can see.
class QmlScope implements ScopeResolver {
  QmlScope(this.context, this.scopeObject) {
    env = Env(context.engine.globalEnv)
      ..resolver = this
      ..isFunction = true
      ..hasThis = true
      ..thisVal = scopeObject;
  }

  final QmlContext context;
  final QmlObject? scopeObject;
  late final Env env;
  Map<String, Object?>? _types;

  @override
  Object? lookup(String name) {
    final self = scopeObject;
    for (QmlContext? c = context; c != null; c = c.parent) {
      final byId = c.ids[name];
      if (byId != null) return byId;
      final values = c.values;
      if (values != null) {
        final v = values[name];
        if (v != null) return v.value;
      }
      if (identical(c, context) && self != null) {
        final member = self.lookupMember(name);
        if (!identical(member, notFound)) return member;
      }
      final root = c.root;
      if (root != null && !identical(root, self)) {
        final member = root.lookupMember(name);
        if (!identical(member, notFound)) return member;
      }
    }
    final inherited = context.inherited;
    if (inherited != null) {
      final value = inherited[name];
      if (value != null || inherited.containsKey(name)) return value;
    }
    final types = _types ??= {};
    final cached = types[name];
    if (cached != null) return cached;
    if (types.containsKey(name)) return notFound;
    final resolved = context.engine.resolveName(name, context, self);
    types[name] = identical(resolved, notFound) ? null : resolved;
    return resolved;
  }

  @override
  bool assign(String name, Object? value) {
    final self = scopeObject;
    for (QmlContext? c = context; c != null; c = c.parent) {
      final values = c.values;
      if (values != null && values.containsKey(name)) {
        values[name]!.store(value);
        return true;
      }
      if (identical(c, context) && self != null) {
        final p = self.props[name];
        if (p != null) {
          p.write(value);
          return true;
        }
      }
      final root = c.root;
      if (root != null && !identical(root, self)) {
        final p = root.props[name];
        if (p != null) {
          p.write(value);
          return true;
        }
      }
    }
    return false;
  }

  /// Evaluates a binding's code: an expression, or a statement whose value
  /// is what it returns or last evaluated.
  Object? evaluate(ScriptValue code) {
    final expression = code.expression;
    if (expression != null) return expression.eval(env);
    return run(code.statement, null);
  }

  /// Runs a statement with [locals] in scope — a signal's parameters.
  Object? run(Stmt statement, Map<String, Object?>? locals) {
    final e = Env(env)
      ..isFunction = true
      ..vars = locals;
    completionValue = undefined;
    final hoisted = <String>[];
    statement.collectVars(hoisted);
    for (final name in hoisted) {
      if (!(e.vars?.containsKey(name) ?? false)) e.declare(name, undefined);
    }
    final completion = statement.exec(e);
    if (completion != null && completion.kind == Completion.kReturn) {
      return completion.value;
    }
    return completionValue;
  }
}
