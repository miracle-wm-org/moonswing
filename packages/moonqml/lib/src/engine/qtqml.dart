/// QtQml's own types: `QtObject`, `Timer`, `Connections`, `Binding`,
/// `ListModel`, `Instantiator` — everything a document uses that draws
/// nothing.
library;

import 'dart:async';

import '../js/values.dart';
import 'core.dart';
import 'creator.dart';
import 'engine.dart';

class QmlTimer extends QmlObject {
  QmlTimer(super.engine) {
    interval = define('interval', 1000,
        kind: PropKind.integer, onChanged: _restartIfRunning);
    running =
        define('running', false, kind: PropKind.boolean, onChanged: _sync);
    repeat = define('repeat', false, kind: PropKind.boolean);
    triggeredOnStart =
        define('triggeredOnStart', false, kind: PropKind.boolean);
    triggered = signal('triggered');
    method('start', (_) {
      running.write(true);
      return undefined;
    });
    method('stop', (_) {
      running.write(false);
      return undefined;
    });
    method('restart', (_) {
      _stop();
      if (running.peekFlag) {
        _start();
      } else {
        running.write(true);
      }
      return undefined;
    });
  }

  late final Prop interval, running, repeat, triggeredOnStart;
  late final QmlSignal triggered;
  Timer? _timer;

  @override
  void componentComplete() {
    super.componentComplete();
    _sync();
  }

  void _sync() {
    if (!isComplete || isDestroyed) return;
    if (running.peekFlag) {
      if (_timer == null) _start();
    } else {
      _stop();
    }
  }

  void _restartIfRunning() {
    if (_timer == null) return;
    _stop();
    _arm();
  }

  void _start() {
    if (triggeredOnStart.peekFlag) triggered.emit();
    if (running.peekFlag && !isDestroyed) _arm();
  }

  void _arm() {
    final ms = interval.peek is num ? (interval.peek as num).toInt() : 1000;
    _timer = Timer(Duration(milliseconds: ms < 0 ? 0 : ms), _fire);
  }

  void _fire() {
    _timer = null;
    if (isDestroyed || engine.isDisposed) return;
    engine.batch(() {
      if (!repeat.peekFlag) running.store(false);
      triggered.emit();
      // A handler may have stopped it, or restarted it itself.
      if (repeat.peekFlag && running.peekFlag && _timer == null && !isDestroyed) {
        _arm();
      }
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void onDestroy() => _stop();
}

/// `Connections { target: x; function onClicked() { … } }`.
class QmlConnections extends QmlObject implements HandlerSink {
  QmlConnections(super.engine) {
    target = define('target', undefined, onChanged: _reconnect);
    enabled = define('enabled', true, kind: PropKind.boolean);
    define('ignoreUnknownSignals', false, kind: PropKind.boolean);
  }

  late final Prop target, enabled;
  final Map<String, void Function(List<Object?>)> _handlers = {};
  final List<void Function()> _disconnect = [];

  @override
  void addHandler(String signalName, void Function(List<Object?> args) run) {
    _handlers[signalName] = run;
  }

  @override
  void addFunction(String name, JsFunction fn) {
    super.addFunction(name, fn);
    if (name.length > 2 && name.startsWith('on')) {
      final signalName = name[2].toLowerCase() + name.substring(3);
      _handlers[signalName] = (args) => fn.call(this, args);
    }
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _reconnect();
  }

  void _reconnect() {
    if (!isComplete) return;
    for (final d in _disconnect) {
      d();
    }
    _disconnect.clear();
    var object = target.peek;
    // With no target named, it is the object the Connections sits in.
    if (identical(object, undefined) && !target.isSet) object = parentObject;
    if (object is! QmlObject) return;
    final source = object;
    _handlers.forEach((signalName, run) {
      void guarded(List<Object?> args) {
        if (enabled.peekFlag && !isDestroyed) run(args);
      }

      final signal = source.findSignal(signalName);
      if (signal != null) {
        signal.listen(guarded);
        _disconnect.add(() => signal.disconnect(guarded));
        return;
      }
      if (signalName.endsWith('Changed')) {
        final p = source.props[signalName.substring(0, signalName.length - 7)];
        if (p != null) {
          void changed() => untracked(() => guarded(const []));
          p.listen(changed);
          _disconnect.add(() => p.unlisten(changed));
        }
      }
    });
  }

  @override
  void onDestroy() {
    for (final d in _disconnect) {
      d();
    }
    _disconnect.clear();
  }
}

/// `Binding { target: x; property: "width"; value: 3; when: cond }`.
class QmlBindingElement extends QmlObject {
  QmlBindingElement(super.engine) {
    target = define('target', null, kind: PropKind.object);
    property = define('property', '', kind: PropKind.string);
    value = define('value', undefined);
    when = define('when', true, kind: PropKind.boolean);
    define('restoreMode', 0, kind: PropKind.integer);
    define('delayed', false, kind: PropKind.boolean);
  }

  late final Prop target, property, value, when;
  Reaction? _reaction;

  @override
  void componentComplete() {
    super.componentComplete();
    _reaction = Reaction(engine, () {
      final object = target.value;
      final name = property.text;
      final v = value.value;
      if (!when.flag || object is! QmlObject) return;
      final p = object.props[name];
      if (p == null) return;
      untracked(() => p.assign(v));
    })
      ..start();
  }

  @override
  void onDestroy() => _reaction?.dispose();
}

/// A model's rows as scripts see them: role names to values.
class ListModel extends QmlObject implements JsIndexed {
  ListModel(super.engine) {
    count = define('count', 0, kind: PropKind.integer, readOnly: true);
    revision = Prop(this, 'revision', 0);
    define('dynamicRoles', false, kind: PropKind.boolean);
    method('get', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      return i >= 0 && i < rows.length ? rows[i] : undefined;
    });
    method('append', (args) {
      final v = args.isEmpty ? undefined : args[0];
      if (v is List) {
        for (final row in v) {
          rows.add(_row(row));
        }
      } else {
        rows.add(_row(v));
      }
      _changed();
      return undefined;
    });
    method('insert', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]).clamp(0, rows.length);
      rows.insert(i, _row(args.length > 1 ? args[1] : undefined));
      _changed();
      return undefined;
    });
    method('remove', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      final n = args.length > 1 ? toInt(args[1]) : 1;
      if (i >= 0 && i < rows.length) {
        rows.removeRange(i, (i + n).clamp(i, rows.length));
        _changed();
      }
      return undefined;
    });
    method('clear', (args) {
      rows.clear();
      _changed();
      return undefined;
    });
    method('set', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      final row = _row(args.length > 1 ? args[1] : undefined);
      if (i == rows.length) {
        rows.add(row);
      } else if (i >= 0 && i < rows.length) {
        // A new map, so the delegate at this index is made again.
        rows[i] = {...rows[i], ...row};
      }
      _changed();
      return undefined;
    });
    method('setProperty', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      if (i >= 0 && i < rows.length && args.length > 2) {
        rows[i] = {...rows[i], toStr(args[1]): args[2]};
        _changed();
      }
      return undefined;
    });
    method('move', (args) {
      final from = toInt(args.isEmpty ? 0 : args[0]);
      final to = toInt(args.length > 1 ? args[1] : 0);
      final n = args.length > 2 ? toInt(args[2]) : 1;
      if (from < 0 || to < 0 || from + n > rows.length || to + n > rows.length) {
        return undefined;
      }
      final moved = rows.sublist(from, from + n);
      rows.removeRange(from, from + n);
      rows.insertAll(to, moved);
      _changed();
      return undefined;
    });
  }

  late final Prop count;

  /// Bumped on every change; what a view reads to depend on the rows.
  late final Prop revision;
  final List<Map<String, Object?>> rows = [];

  Map<String, Object?> _row(Object? v) {
    if (v is Map) {
      return {for (final e in v.entries) toStr(e.key): e.value};
    }
    return {'modelData': v};
  }

  void _changed() {
    count.store(rows.length);
    revision.store((revision.peek as int) + 1);
  }

  @override
  void addChild(QmlObject child) {
    adopt(child);
    if (child is DynamicObject) {
      rows.add({for (final p in child.props.values) p.name: p.peek});
      count.store(rows.length);
    }
  }

  @override
  int get length => rows.length;

  @override
  Object? at(int index) => rows[index];
}

/// What a `model:` can be, as rows: a count, an array, a [ListModel], an
/// object with `values`.
class ModelRows {
  ModelRows(this.items, {this.roles = false});

  /// One entry per delegate: its `modelData`.
  final List<Object?> items;

  /// Whether each item is a row of named roles.
  final bool roles;

  /// Reads [model] as rows, recording the read where it is reactive.
  static ModelRows of(Object? model) {
    if (model is num) {
      final n = model.isFinite ? model.toInt().clamp(0, 100000) : 0;
      return ModelRows(List<Object?>.generate(n, (i) => i));
    }
    if (model is List) return ModelRows(List<Object?>.of(model));
    if (model is ListModel) {
      model.revision.value;
      return ModelRows(List<Object?>.of(model.rows), roles: true);
    }
    if (model is QmlObject) {
      // An object model: Quickshell's `ObjectModel.values`.
      final values = model.props['values']?.value;
      if (values is List) return ModelRows(List<Object?>.of(values));
      return ModelRows([model]);
    }
    if (model is JsIndexed) {
      return ModelRows(List<Object?>.generate(model.length, model.at));
    }
    if (model is Map) {
      return ModelRows([model]);
    }
    if (model is String) return ModelRows([model]);
    return ModelRows(const []);
  }

  /// What the delegate at [index] is given.
  Map<String, Object?> valuesAt(int index) {
    final item = items[index];
    return {
      'index': index,
      'modelData': roles && item is Map ? item['modelData'] ?? item : item,
      if (item is Map) ...{
        'model': item,
        for (final e in item.entries)
          if (e.key != 'index' && e.key != 'model') toStr(e.key): e.value,
      } else
        'model': {'index': index, 'modelData': item},
    };
  }
}

/// Keeps one delegate per row of a model, reusing those whose row is still
/// in place.
class DelegateSet {
  DelegateSet(this.engine);

  final QmlEngine engine;
  final List<QmlObject> objects = [];
  final List<QmlContext?> _contexts = [];
  List<Object?> _items = const [];

  /// Brings the delegates in line with [rows]. [added] and [removed] see
  /// each change; [removed] runs before the object is destroyed.
  void update(
    ModelRows rows,
    QmlComponent? delegate, {
    required void Function(int index, QmlObject object) added,
    required void Function(int index, QmlObject object) removed,
    QmlObject? parent,
  }) {
    final newItems = delegate == null ? const <Object?>[] : rows.items;
    // Shrink from the end, then replace rows that changed in place.
    for (var i = objects.length - 1; i >= newItems.length; i--) {
      _removeAt(i, removed);
    }
    for (var i = 0; i < newItems.length; i++) {
      if (i < objects.length) {
        if (strictEquals(_items[i], newItems[i])) continue;
        removed(i, objects[i]);
        objects[i].destroy();
        final made = _make(rows, i, delegate!, parent);
        if (made == null) {
          objects.removeAt(i);
          _contexts.removeAt(i);
          continue;
        }
        objects[i] = made.$1;
        _contexts[i] = made.$2;
        added(i, made.$1);
      } else {
        final made = _make(rows, i, delegate!, parent);
        if (made == null) continue;
        objects.add(made.$1);
        _contexts.add(made.$2);
        added(objects.length - 1, made.$1);
      }
    }
    _items = List<Object?>.of(newItems);
  }

  (QmlObject, QmlContext?)? _make(
      ModelRows rows, int index, QmlComponent delegate, QmlObject? parent) {
    QmlContext? context;
    final object = delegate.create(
        parent: parent,
        values: rows.valuesAt(index),
        onContext: (c) => context = c);
    return object == null ? null : (object, context);
  }

  void _removeAt(int i, void Function(int, QmlObject) removed) {
    final object = objects.removeAt(i);
    _contexts.removeAt(i);
    removed(i, object);
    object.destroy();
  }

  void clear(void Function(int index, QmlObject object) removed) {
    for (var i = objects.length - 1; i >= 0; i--) {
      _removeAt(i, removed);
    }
    _items = const [];
  }
}

/// `Instantiator`: delegates that are not items.
class Instantiator extends QmlObject {
  Instantiator(super.engine) {
    model = define('model', 1);
    delegate = define('delegate', null, kind: PropKind.component);
    active = define('active', true, kind: PropKind.boolean);
    count = define('count', 0, kind: PropKind.integer, readOnly: true);
    object = define('object', null, kind: PropKind.object, readOnly: true);
    objectAdded = signal('objectAdded', const ['index', 'object']);
    objectRemoved = signal('objectRemoved', const ['index', 'object']);
    method('objectAt', (args) {
      final i = toInt(args.isEmpty ? 0 : args[0]);
      return i >= 0 && i < _delegates.objects.length
          ? _delegates.objects[i]
          : null;
    });
  }

  late final Prop model, delegate, active, count, object;
  late final QmlSignal objectAdded, objectRemoved;
  late final DelegateSet _delegates = DelegateSet(engine);
  Reaction? _reaction;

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
      final rows = active.flag ? ModelRows.of(model.value) : ModelRows(const []);
      final component = delegate.value;
      untracked(() {
        _delegates.update(
          rows,
          component is QmlComponent ? component : null,
          parent: this,
          added: (i, o) => objectAdded.emit([i, o]),
          removed: (i, o) => objectRemoved.emit([i, o]),
        );
        count.store(_delegates.objects.length);
        object.store(
            _delegates.objects.isEmpty ? null : _delegates.objects.first);
      });
    })
      ..start();
  }

  @override
  void onDestroy() {
    _reaction?.dispose();
    _delegates.clear((_, _) {});
  }
}

void registerQtQml(QmlEngine engine) {
  final types = [
    componentType,
    QmlTypeInfo('QtObject', create: QmlObject.new),
    QmlTypeInfo('Timer',
        create: QmlTimer.new, isInstance: (v) => v is QmlTimer),
    QmlTypeInfo('Connections',
        create: QmlConnections.new, isInstance: (v) => v is QmlConnections),
    QmlTypeInfo('Binding', create: QmlBindingElement.new, enums: const {
      'RestoreNone': 0,
      'RestoreBinding': 1,
      'RestoreValue': 2,
      'RestoreBindingOrValue': 3,
    }),
    QmlTypeInfo('ListModel',
        create: ListModel.new, isInstance: (v) => v is ListModel),
    QmlTypeInfo('ListElement', create: DynamicObject.new),
    QmlTypeInfo('Instantiator',
        create: Instantiator.new, defaultIsComponent: true),
  ];
  for (final uri in const ['QtQml', 'QtQml.Models', 'QtQuick', 'QtCore']) {
    engine.registerTypes(uri, types);
  }
}
