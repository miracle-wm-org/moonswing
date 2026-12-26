/// Turning an object definition into objects.
///
/// One [Creator] serves one top-level creation, nested components included,
/// and works in the order QML does: every object first — so every id exists
/// — then every binding, then `componentComplete` and `Component.onCompleted`.
library;

import '../js/ast.dart';
import '../js/values.dart';
import '../qml/document.dart';
import 'core.dart';
import 'engine.dart';

/// `Component`: the element, the attached `onCompleted`, and its status
/// enum.
final QmlTypeInfo componentType = QmlTypeInfo(
  'Component',
  enums: const {'Null': 0, 'Ready': 1, 'Loading': 2, 'Error': 3},
  attached: (engine, target) => QmlObject(engine)
    ..signal('completed')
    ..signal('destruction'),
  isInstance: (v) => v is QmlComponent,
);

/// `ListElement` and anything else that takes whatever properties it is
/// given.
class DynamicObject extends QmlObject {
  DynamicObject(super.engine);
}

/// Something written as `Type on property { }`: an animation, a `Behavior`.
abstract class PropertyValueSource {
  void setTarget(Prop target);
}

/// An object that takes `onSomething:` handlers for signals that are not its
/// own: `Connections`.
abstract class HandlerSink {
  void addHandler(String signalName, void Function(List<Object?> args) run);
}

class QmlComponent extends QmlObject {
  QmlComponent(super.engine, this.def, this.creationContext) {
    typeInfo = componentType;
    define('status', 1, kind: PropKind.integer, readOnly: true);
    define('progress', 1.0, kind: PropKind.real, readOnly: true);
    define('url', def.document.path, kind: PropKind.string, readOnly: true);
    method('createObject', (args) {
      final parent = args.isNotEmpty && args[0] is QmlObject
          ? args[0] as QmlObject
          : null;
      final properties = args.length > 1 && args[1] is Map
          ? <String, Object?>{
              for (final e in (args[1] as Map).entries) toStr(e.key): e.value,
            }
          : null;
      return create(parent: parent, properties: properties);
    });
    method('errorString', (args) => '');
  }

  final ObjectDef def;

  /// The context an inline component was written in; null for a file's.
  final QmlContext? creationContext;

  /// Makes one. [values] are what a model gives its delegate; [properties]
  /// are set before any binding runs, and replace the document's own for
  /// those names; [inherited] are names every document made under this one
  /// can see, which default to those of where it is being made. [onRoot] sees the root as soon as it exists, before its
  /// bindings do.
  QmlObject? create({
    QmlObject? parent,
    Map<String, Object?>? properties,
    Map<String, Object?>? values,
    Map<String, Object?>? inherited,
    void Function(QmlObject root)? onRoot,
    void Function(QmlContext context)? onContext,
  }) {
    QmlObject? root;
    engine.batch(() {
      final creator = Creator(engine,
          inherited: inherited ??
              creationContext?.inherited ??
              parent?.context?.inherited);
      try {
        root = creator.createRoot(def, creationContext,
            values: values, onContext: onContext);
        if (parent != null) root!.setCreationParent(parent);
        onRoot?.call(root!);
        if (properties != null) creator.setInitial(root!, properties);
        creator.finish();
      } catch (error) {
        engine.reportError(error);
      }
    });
    return root;
  }
}

bool _isUpper(String s) {
  if (s.isEmpty) return false;
  final c = s.codeUnitAt(0);
  return c >= 0x41 && c <= 0x5a;
}

class _PendingAlias {
  _PendingAlias(this.owner, this.decl, this.context);
  final QmlObject owner;
  final PropertyDecl decl;
  final QmlContext context;
}

class _DeferredBinding {
  _DeferredBinding(this.target, this.binding, this.scope);
  final QmlObject target;
  final BindingDef binding;
  final QmlScope scope;
}

class Creator {
  Creator(this.engine, {this.inherited});

  final QmlEngine engine;
  final Map<String, Object?>? inherited;
  final List<Binding> _bindings = [];
  final List<QmlObject> _created = [];
  final List<_PendingAlias> _aliases = [];
  final List<_DeferredBinding> _deferred = [];

  /// Instantiates [def] as the root of a new context under [parentContext].
  QmlObject createRoot(ObjectDef def, QmlContext? parentContext,
      {Map<String, Object?>? values,
      void Function(QmlContext context)? onContext}) {
    final context =
        QmlContext(engine, parent: parentContext, document: def.document)
          ..inherited = parentContext?.inherited ?? inherited;
    values?.forEach(context.setValue);
    onContext?.call(context);
    final root = _instantiate(def, context);
    context.root = root;
    final doc = def.document;
    if (identical(def, doc.root) || doc.inlineComponents.containsValue(def)) {
      (root.documents ??= []).add(doc);
    }
    _resolveAliases(context);
    // What the model gives is also given to a required property of its name.
    final given = context.values;
    if (given != null) {
      for (final entry in given.entries) {
        final p = root.props[entry.key];
        if (p == null || !p.isRequired) continue;
        final source = entry.value;
        final binding = Binding(p, () => source.value);
        p.bind(binding);
        _bindings.add(binding);
      }
    }
    return root;
  }

  /// Sets properties ahead of the bindings, which lose those names.
  void setInitial(QmlObject root, Map<String, Object?> properties) {
    properties.forEach((name, value) {
      final p = root.props[name];
      if (p == null) {
        if (root is DynamicObject) {
          root.define(name, value);
        } else {
          engine.warn(
              'Cannot assign to non-existent property "$name" of ${root.typeName}');
        }
        return;
      }
      p.removeBinding();
      p.isSet = true;
      p.assign(value);
    });
  }

  /// Evaluates what was bound, then completes what was made.
  void finish() {
    // A binding can create objects (a `Loader`), which is its own creation;
    // the lists are walked by index because this one's may still grow.
    for (var i = 0; i < _bindings.length; i++) {
      final b = _bindings[i];
      if (!b.disposed && b.pending) b.evaluate();
    }
    for (var i = 0; i < _created.length; i++) {
      final o = _created[i];
      if (!o.isDestroyed) o.componentComplete();
    }
    for (var i = 0; i < _created.length; i++) {
      final o = _created[i];
      if (o.isDestroyed) continue;
      o.attachedIfAny(componentType)?.findSignal('completed')?.emit();
    }
  }

  QmlObject _instantiate(ObjectDef def, QmlContext context) {
    final resolved = engine.resolveType(def.typeName, def.document);
    QmlObject object;
    switch (resolved) {
      case NativeType(:final info):
        if (identical(info, componentType)) {
          if (def.children.length != 1) {
            throw QmlSyntaxError('Component must hold exactly one object',
                def.document.path, def.line);
          }
          final component = QmlComponent(engine, def.children.single, context)
            ..context = context;
          if (def.id != null) {
            context.ids[def.id!] = component;
            component.id = def.id;
          }
          return component;
        }
        final create = info.create;
        if (create == null) {
          engine.warn('${def.typeName} cannot be created',
              context: context, line: def.line);
          object = _placeholder();
        } else {
          object = create(engine)..typeInfo = info;
        }
        object.context = context;
      case DocumentType(:final def):
        if (resolved.document.isSingleton && identical(def, resolved.document.root)) {
          engine.warn('${def.typeName} is a singleton and cannot be created',
              context: context, line: def.line);
        }
        object = createRoot(def, null);
      case null:
        engine.warnOnce('${def.typeName} is not a type '
            '(${def.document.path}:${def.line})');
        object = _placeholder()..context = context;
    }
    _created.add(object);
    final id = def.id;
    if (id != null) {
      context.ids[id] = object;
      object.id ??= id;
    }
    _populate(object, def, context);
    return object;
  }

  QmlObject _placeholder() =>
      engine.placeholderFactory?.call(engine) ?? DynamicObject(engine);

  void _populate(QmlObject object, ObjectDef def, QmlContext context) {
    final scope = QmlScope(context, object);
    for (final decl in def.properties) {
      if (decl.isDefault) object.defaultProperty = decl.name;
      if (decl.isAlias) {
        _aliases.add(_PendingAlias(object, decl, context));
        continue;
      }
      final kind = kindOfTypeName(decl.type);
      final p = object.props[decl.name] ??
          object.define(decl.name, defaultForKind(kind), kind: kind);
      p.isRequired = decl.isRequired;
      final value = decl.value;
      if (value != null) _applyValue(object, p, value, scope, decl.line);
      if (decl.isReadonly) p.readOnly = true;
    }
    for (final name in def.requiredNames) {
      object.props[name]?.isRequired = true;
    }
    for (final s in def.signals) {
      object.signal(s.name, s.parameters);
    }
    for (final f in def.functions) {
      object.addFunction(f.name, JsClosure(f, scope.env));
    }
    for (final b in def.bindings) {
      _applyBinding(object, b, scope, defer: true);
    }
    final wrapsChildren = (object.typeInfo?.defaultIsComponent ?? false) &&
        object.defaultProperty == null;
    for (final child in def.children) {
      if (wrapsChildren && !_isComponentElement(child)) {
        object.addChild(QmlComponent(engine, child, context)..context = context);
      } else {
        object.addChild(_instantiate(child, context));
      }
    }
    for (final source in def.valueSources) {
      final made = _instantiate(source.object, context);
      object.adopt(made);
      final target = _propertyAt(object, source.target, context);
      if (target == null) {
        engine.warn(
            'Cannot assign to non-existent property "${source.target.join('.')}"',
            context: context,
            line: source.object.line);
      } else if (made is PropertyValueSource) {
        (made as PropertyValueSource).setTarget(target);
      } else {
        engine.warn('${made.typeName} cannot be written "on" a property',
            context: context, line: source.object.line);
      }
    }
  }

  bool _isComponentElement(ObjectDef def) {
    final resolved = engine.resolveType(def.typeName, def.document);
    return resolved is NativeType && identical(resolved.info, componentType);
  }

  void _resolveAliases(QmlContext context) {
    final mine = _aliases.where((a) => identical(a.context, context)).toList();
    if (mine.isEmpty && _deferred.isEmpty) return;
    _aliases.removeWhere((a) => identical(a.context, context));
    for (final alias in mine) {
      final decl = alias.decl;
      final value = decl.value;
      final expression = value is ScriptValue ? value.expression : null;
      final path = <String>[];
      Expr? e = expression;
      while (e is Member) {
        path.insert(0, e.name);
        e = e.object;
      }
      if (e is! Identifier) {
        engine.warn('Invalid alias target for "${decl.name}"',
            context: context, line: decl.line);
        continue;
      }
      QmlObject? target = context.ids[e.name];
      if (target == null &&
          path.isNotEmpty &&
          alias.owner.props.containsKey(e.name)) {
        // `property alias x: someProperty.x` on the object itself.
        final v = alias.owner.props[e.name]!.peek;
        target = v is QmlObject ? v : null;
      }
      if (target == null) {
        engine.warn('Invalid alias target "${e.name}" for "${decl.name}"',
            context: context, line: decl.line);
        continue;
      }
      if (path.isEmpty) {
        alias.owner
            .define(decl.name, target, kind: PropKind.object, readOnly: true);
        continue;
      }
      final p = _propertyAt(target, path, context);
      if (p == null) {
        engine.warn(
            'Invalid alias target "${e.name}.${path.join('.')}" for "${decl.name}"',
            context: context,
            line: decl.line);
        continue;
      }
      alias.owner.props[decl.name] = p;
    }
    final waiting =
        _deferred.where((d) => identical(d.scope.context, context)).toList();
    _deferred.removeWhere((d) => identical(d.scope.context, context));
    for (final d in waiting) {
      _applyBinding(d.target, d.binding, d.scope, defer: false);
    }
  }

  /// The property at a dotted path from [object], through grouped and
  /// attached objects.
  Prop? _propertyAt(QmlObject object, List<String> path, QmlContext context) {
    final target = _groupAt(object, path, context);
    return target?.props[path.last];
  }

  /// The object the last segment of [path] names a member of.
  QmlObject? _groupAt(QmlObject object, List<String> path, QmlContext context) {
    var target = object;
    final doc = context.document;
    for (var i = 0; i < path.length - 1; i++) {
      final segment = path[i];
      if (_isUpper(segment) && doc != null) {
        var resolved = engine.resolveType(segment, doc);
        if (resolved == null && i + 1 < path.length - 1) {
          // `Qualifier.Type.property`.
          resolved = engine.resolveType('$segment.${path[i + 1]}', doc);
          if (resolved != null) i++;
        }
        final attached =
            resolved is NativeType ? target.attachedFor(resolved.info) : null;
        if (attached == null) return null;
        target = attached;
      } else {
        final group = target.props[segment]?.peek;
        if (group is! QmlObject) return null;
        target = group;
      }
    }
    return target;
  }

  void _applyBinding(QmlObject object, BindingDef b, QmlScope scope,
      {required bool defer}) {
    final context = scope.context;
    final target = _groupAt(object, b.path, context);
    if (target == null) {
      if (defer && _aliases.any((a) => a.decl.name == b.path.first)) {
        _deferred.add(_DeferredBinding(object, b, scope));
        return;
      }
      if (object is! DynamicObject) {
        engine.warn(
            'Cannot assign to non-existent property "${b.path.join('.')}"',
            context: context,
            line: b.line);
      }
      return;
    }
    final name = b.path.last;
    var p = target.props[name];
    if (p == null &&
        name.length > 2 &&
        name.startsWith('on') &&
        _isUpper(name.substring(2))) {
      _connectHandler(target, name, b, scope);
      return;
    }
    if (p == null) {
      if (defer && _aliases.any((a) => a.decl.name == name)) {
        _deferred.add(_DeferredBinding(object, b, scope));
        return;
      }
      if (target is DynamicObject) {
        p = target.define(name, undefined);
      } else {
        engine.warn(
            'Cannot assign to non-existent property "${b.path.join('.')}" '
            'of ${object.typeName}',
            context: context,
            line: b.line);
        return;
      }
    }
    _applyValue(target, p, b.value, scope, b.line);
  }

  void _connectHandler(
      QmlObject target, String name, BindingDef b, QmlScope scope) {
    final context = scope.context;
    final value = b.value;
    if (value is! ScriptValue) {
      engine.warn('"$name" needs a script', context: context, line: b.line);
      return;
    }
    final signalName = name[2].toLowerCase() + name.substring(3);
    final expression = value.expression;
    final isFunction = expression is FunctionExpr;
    void run(List<String> parameters, List<Object?> args) {
      try {
        if (isFunction) {
          final fn = expression.eval(scope.env) as JsFunction;
          fn.call(scope.scopeObject, args);
        } else {
          scope.run(value.statement, {
            for (var i = 0; i < parameters.length; i++)
              parameters[i]: i < args.length ? args[i] : undefined,
          });
        }
      } catch (error) {
        engine.reportError(error, context: context, line: b.line);
      }
    }

    final signal = target.findSignal(signalName);
    if (signal != null) {
      signal.listen((args) => run(signal.parameters, args));
      return;
    }
    if (signalName.endsWith('Changed')) {
      final p = target.props[signalName.substring(0, signalName.length - 7)];
      if (p != null) {
        p.listen(() => untracked(() => run(const [], const [])));
        return;
      }
    }
    if (target is HandlerSink) {
      (target as HandlerSink)
          .addHandler(signalName, (args) => run(const [], args));
      return;
    }
    if (target is! DynamicObject) {
      engine.warn('Cannot assign to non-existent property "$name"',
          context: context, line: b.line);
    }
  }

  static Object? _literal(Expr? e) {
    if (e is Literal) return e.value;
    if (e is Unary && e.op == '-' && e.argument is Literal) {
      final v = (e.argument as Literal).value;
      if (v is num) return -v;
    }
    return notFound;
  }

  void _applyValue(QmlObject owner, Prop p, BindingValue value, QmlScope scope,
      int line) {
    final context = scope.context;
    switch (value) {
      case ScriptValue():
        final literal = _literal(value.expression);
        if (!identical(literal, notFound)) {
          p.removeBinding();
          p.isSet = true;
          p.assign(literal, from: context);
        } else {
          final binding = Binding(p, () => scope.evaluate(value),
              context: context, line: line);
          p.bind(binding);
          if (p.owner.defersBinding(p.name)) {
            binding.deferred = true;
          } else {
            _bindings.add(binding);
          }
        }
      case ObjectValue(:final object):
        p.removeBinding();
        p.isSet = true;
        if (p.kind == PropKind.component && !_isComponentElement(object)) {
          p.assign(QmlComponent(engine, object, context)..context = context);
        } else {
          final made = _instantiate(object, context);
          if (p.kind == PropKind.list) {
            p.owner.appendToProperty(p.name, made);
          } else {
            p.owner.adopt(made);
            p.assign(made);
          }
        }
      case ListValue(:final objects):
        p.removeBinding();
        p.isSet = true;
        if (p.kind == PropKind.list) {
          for (final def in objects) {
            p.owner.appendToProperty(p.name, _instantiate(def, context));
          }
        } else {
          final made = <Object?>[];
          for (final def in objects) {
            final o = _instantiate(def, context);
            p.owner.adopt(o);
            made.add(o);
          }
          p.assign(made);
        }
    }
  }
}
