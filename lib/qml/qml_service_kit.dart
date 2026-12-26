// What every bridge from a shell store to a Quickshell service is built
// from: a model of objects kept one per key, and a property a document may
// write.

import 'package:flutter/foundation.dart';
import 'package:moonqml/moonqml.dart';

/// Quickshell's `ObjectModel`: a list of objects read as `model.values`,
/// and usable as a `Repeater`'s model as it is.
class QmlObjectModel extends QmlObject {
  QmlObjectModel(super.engine) {
    values = define('values', <Object?>[], kind: PropKind.list, readOnly: true);
    signal('objectInsertedPre', const ['object', 'index']);
    signal('objectInsertedPost', const ['object', 'index']);
    signal('objectRemovedPre', const ['object', 'index']);
    signal('objectRemovedPost', const ['object', 'index']);
    method('indexOf', (args) =>
        (values.peek as List).indexOf(args.isEmpty ? null : args[0]));
  }

  late final Prop values;

  List<Object?> get list => values.peek as List<Object?>;

  /// Replaces the list, telling nobody where nothing moved.
  void setAll(List<Object?> objects) {
    if (listEquals(list, objects)) return;
    values.store(objects);
  }
}

/// One object per key, made when the key appears and destroyed when it goes
/// — so a document's delegate for a row that stayed is not made again.
class KeyedObjects<K, T extends QmlObject> {
  final Map<K, T> _objects = {};

  T? operator [](K key) => _objects[key];
  Iterable<T> get all => _objects.values;

  /// The objects for [keys], in that order.
  List<T> reconcile(Iterable<K> keys, T Function(K key) make) {
    final wanted = keys.toList();
    final out = <T>[for (final key in wanted) _objects[key] ??= make(key)];
    final keep = wanted.toSet();
    for (final gone in _objects.keys.where((k) => !keep.contains(k)).toList()) {
      _objects.remove(gone)!.destroy();
    }
    return out;
  }

  void clear() {
    for (final object in _objects.values) {
      object.destroy();
    }
    _objects.clear();
  }
}

/// An object whose properties follow a store, some of which a document may
/// also write: the host's own update is told from the document's.
mixin HostSynced on QmlObject {
  bool _syncing = false;

  /// Runs the host's update: writes inside it are not a document's.
  void sync(void Function() body) {
    final was = _syncing;
    _syncing = true;
    try {
      engine.batch(body);
    } finally {
      _syncing = was;
    }
  }

  /// A property a document may assign; [written] hears only its writes.
  Prop writable(String name, Object? value,
      {PropKind kind = PropKind.variant,
      required void Function(Object? value) written}) {
    late final Prop p;
    p = define(name, value, kind: kind, onChanged: () {
      if (!_syncing) written(p.peek);
    });
    return p;
  }
}

/// A type the shell does not stand behind, which still loads: it takes any
/// property and handler, and answers the methods a document calls on it
/// with nothing.
InertObject inertWith(QmlEngine engine, List<String> methods) {
  final object = InertObject(engine);
  for (final name in methods) {
    object.method(name, (_) => undefined);
  }
  return object;
}
