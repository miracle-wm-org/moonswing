/// The engine: where documents are read and cached, type names resolved
/// through a document's imports, singletons kept, and every change batched.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io';

import '../js/ast.dart';
import '../js/builtins.dart';
import '../js/lexer.dart';
import '../js/parser.dart';
import '../js/values.dart';
import '../qml/document.dart';
import 'core.dart';
import 'creator.dart';
import 'qt_global.dart';
import 'qtqml.dart';

/// Something the engine has to say: a warning from a document, an error in a
/// binding, a line from `console.log`.
class QmlMessage {
  QmlMessage(this.level, this.text, {this.file, this.line});

  /// `warning`, `error`, or `console.log`'s own level.
  final String level;
  final String text;
  final String? file;
  final int? line;

  @override
  String toString() {
    final where = file == null ? '' : '$file${line == null ? '' : ':$line'}: ';
    return '$where$text';
  }
}

/// Where documents are read from. The default is the disk; a test hands the
/// engine files held in memory.
abstract class QmlFileSystem {
  String? read(String path);
  bool exists(String path);
}

class IoFileSystem implements QmlFileSystem {
  const IoFileSystem();

  @override
  String? read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  @override
  bool exists(String path) => File(path).existsSync();
}

class MemoryFileSystem implements QmlFileSystem {
  MemoryFileSystem(this.files);
  final Map<String, String> files;

  @override
  String? read(String path) => files[path];

  @override
  bool exists(String path) => files.containsKey(path);
}

sealed class ResolvedType {}

class NativeType extends ResolvedType {
  NativeType(this.info);
  final QmlTypeInfo info;
}

class DocumentType extends ResolvedType {
  DocumentType(this.document, this.def);
  final QmlDocument document;

  /// The document's root, or one of its inline components.
  final ObjectDef def;
}

/// An import's qualifier in an expression: `Io.Process`, `Util.clamp(…)`.
class _Namespace extends JsHost {
  _Namespace(this.engine, this.document, this.qualifier, this.scopeObject);
  final QmlEngine engine;
  final QmlDocument document;
  final String qualifier;
  final QmlObject? scopeObject;

  @override
  Object? getMember(String name) {
    final resolved = engine.resolveType('$qualifier.$name', document);
    if (resolved == null) return undefined;
    return engine.typeValue(resolved, scopeObject);
  }
}

String normalizePath(String path) {
  final absolute = path.startsWith('/');
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty && out.last != '..') {
        out.removeLast();
      } else if (!absolute) {
        out.add(part);
      }
    } else {
      out.add(part);
    }
  }
  return (absolute ? '/' : '') + out.join('/');
}

final _schemePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');

class QmlEngine {
  QmlEngine({QmlFileSystem? fileSystem, this.onMessage})
      : fileSystem = fileSystem ?? const IoFileSystem() {
    globalEnv = Env(null)
      ..vars = createGlobals(
          console: (level, message) => _message(QmlMessage(level, message)));
    installQtGlobal(this);
    registerQtQml(this);
  }

  final QmlFileSystem fileSystem;

  /// Where warnings, errors and `console.log` go. Unset, they are printed.
  void Function(QmlMessage message)? onMessage;

  late final Env globalEnv;
  final Map<String, QmlModule> modules = {};

  /// Owns the properties a context hands a delegate; never shown.
  late final QmlObject contextOwner = QmlObject(this);

  /// Makes the stand-in for a type no module has: an empty item, so one
  /// unknown element costs itself and not the document around it.
  QmlObject Function(QmlEngine engine)? placeholderFactory;

  /// Opens a url outside the engine — `Qt.openUrlExternally`.
  void Function(String url)? openUrl;

  /// `Qt.quit()` and `Quickshell.reload()`, where the host has an answer.
  void Function()? onQuit;

  /// Environment variables as scripts read them; a test's own map.
  Map<String, String> environment = Platform.environment;

  final Map<String, QmlDocument?> _documents = {};
  final Map<QmlDocument, Map<String, ResolvedType?>> _typeCache = {};
  final Map<String, QmlObject> _singletons = {};
  final Map<QmlTypeInfo, QmlObject> _nativeSingletons = {};
  final Map<String, Map<String, Object?>?> _scripts = {};
  final Map<String, String> _shellRoots = {};
  final Set<String> _warned = {};
  final Set<Timer> _timers = {};
  bool _disposed = false;

  bool get isDisposed => _disposed;

  // -- Modules --------------------------------------------------------------

  /// Adds a module's types; a module registered twice is merged.
  void registerModule(QmlModule module) {
    final existing = modules[module.uri];
    if (existing != null) {
      existing.types.addAll(module.types);
    } else {
      modules[module.uri] = module;
    }
  }

  void registerTypes(String uri, Iterable<QmlTypeInfo> types) =>
      registerModule(QmlModule(uri, types));

  // -- Batching -------------------------------------------------------------

  int _depth = 0;
  final Queue<Reaction> _queue = Queue();
  final List<void Function()> _settled = [];

  void enter() => _depth++;

  /// Set by a property that changed: there is something to settle.
  bool changed = false;

  void leave() {
    if (--_depth != 0) return;
    if (_queue.isNotEmpty) {
      _flush();
    } else if (changed) {
      _notifySettled();
    }
  }

  /// Runs [body] as one change: queued layout runs once, when it returns.
  T batch<T>(T Function() body) {
    enter();
    try {
      return body();
    } finally {
      leave();
    }
  }

  void enqueue(Reaction reaction) {
    _queue.add(reaction);
    if (_depth == 0) _flush();
  }

  void _flush() {
    _depth++;
    try {
      var runs = 0;
      while (_queue.isNotEmpty) {
        final reaction = _queue.removeFirst();
        try {
          reaction.run();
        } catch (error) {
          reportError(error);
        }
        if (++runs > 50000) {
          warn('Layout did not settle; something keeps changing what it '
              'was laid out from');
          _queue.clear();
          break;
        }
      }
    } finally {
      _depth--;
    }
    _notifySettled();
  }

  void _notifySettled() {
    changed = false;
    for (final listener in _settled.toList(growable: false)) {
      listener();
    }
  }

  /// Called each time queued work has run: a view asks whether it has to
  /// repaint.
  void addSettledListener(void Function() listener) => _settled.add(listener);
  void removeSettledListener(void Function() listener) =>
      _settled.remove(listener);

  /// Runs [body] after [milliseconds], inside a batch, unless the engine is
  /// gone by then.
  Timer later(void Function() body, [int milliseconds = 0]) {
    late final Timer timer;
    timer = Timer(Duration(milliseconds: milliseconds), () {
      _timers.remove(timer);
      if (_disposed) return;
      batch(() {
        try {
          body();
        } catch (error) {
          reportError(error);
        }
      });
    });
    _timers.add(timer);
    return timer;
  }

  // -- Messages -------------------------------------------------------------

  void _message(QmlMessage message) {
    final sink = onMessage;
    if (sink != null) {
      sink(message);
    } else {
      // ignore: avoid_print
      print('qml: $message');
    }
  }

  QmlDocument? _documentOf(QmlContext? context) {
    for (var c = context; c != null; c = c.parent) {
      if (c.document != null) return c.document;
    }
    return null;
  }

  void warn(String text, {QmlContext? context, int? line, String? file}) =>
      _message(QmlMessage('warning', text,
          file: file ?? _documentOf(context)?.path, line: line));

  /// The same warning is said once.
  void warnOnce(String text) {
    if (_warned.add(text)) warn(text);
  }

  void reportError(Object error, {QmlContext? context, int? line}) {
    final file = _documentOf(context)?.path;
    if (error is JsError) {
      _message(QmlMessage('error', error.toString(),
          file: file, line: error.line ?? line));
    } else if (error is QmlSyntaxError) {
      _message(QmlMessage('error', error.message,
          file: error.path, line: error.line));
    } else {
      _message(QmlMessage('error', error.toString(), file: file, line: line));
    }
  }

  // -- Documents ------------------------------------------------------------

  /// The parsed document at [path], or null where it is missing or does not
  /// parse — said once, then remembered.
  QmlDocument? document(String path) {
    path = normalizePath(path);
    if (_documents.containsKey(path)) return _documents[path];
    QmlDocument? doc;
    final source = fileSystem.read(path);
    if (source == null) {
      warn('Cannot read $path');
    } else {
      try {
        doc = QmlParser.parse(source, path);
        _checkImports(doc);
      } catch (error) {
        reportError(error);
      }
    }
    return _documents[path] = doc;
  }

  void _checkImports(QmlDocument doc) {
    for (final import in doc.imports) {
      final module = import.module;
      if (module == null || modules.containsKey(module)) continue;
      if (module == 'qs' || module.startsWith('qs.')) continue;
      warnOnce('module "$module" is not available; its types will be '
          'shown as empty items');
    }
  }

  /// Every file read so far, documents and scripts: what a host watches to
  /// know when to load again.
  Iterable<String> get loadedPaths => [..._documents.keys, ..._scripts.keys];

  /// The component a file defines, or null where it cannot be read.
  QmlComponent? loadComponent(String path) {
    final doc = document(path);
    return doc == null ? null : QmlComponent(this, doc.root, null);
  }

  /// A component from source held in memory; [path] is where relative
  /// imports and urls are resolved from. Throws a [QmlSyntaxError].
  QmlComponent componentFromSource(String source, {String path = '/inline.qml'}) {
    final doc = QmlParser.parse(source, normalizePath(path));
    _checkImports(doc);
    return QmlComponent(this, doc.root, null);
  }

  /// Forgets every document read and destroys every singleton made from
  /// one, so the next load reads the disk again.
  void clearCache() {
    for (final singleton in _singletons.values.toList()) {
      singleton.destroy();
    }
    _singletons.clear();
    _documents.clear();
    _typeCache.clear();
    _scripts.clear();
    _shellRoots.clear();
    _warned.clear();
  }

  /// The directory `qs.` imports and `root:` urls start from: the nearest
  /// one at or above the document that holds a `shell.qml`, else its own.
  String shellRoot(QmlDocument doc) {
    return _shellRoots[doc.directory] ??= () {
      var dir = doc.directory;
      while (true) {
        if (fileSystem.exists('$dir/shell.qml')) return dir;
        final slash = dir.lastIndexOf('/');
        if (slash <= 0) return doc.directory;
        dir = dir.substring(0, slash);
      }
    }();
  }

  String _importDirectory(QmlDocument doc, String path) {
    if (path.startsWith('root:')) {
      return normalizePath('${shellRoot(doc)}/${path.substring(5)}');
    }
    if (path.startsWith('file://')) return normalizePath(path.substring(7));
    if (path.startsWith('/')) return normalizePath(path);
    return normalizePath('${doc.directory}/$path');
  }

  // -- Types ----------------------------------------------------------------

  ResolvedType? _inDirectory(String directory, String name) {
    final path = '$directory/$name.qml';
    if (!fileSystem.exists(path)) return null;
    final doc = document(path);
    return doc == null ? null : DocumentType(doc, doc.root);
  }

  ResolvedType? _inImport(QmlDocument doc, QmlImport import, String name) {
    final module = import.module;
    if (module != null) {
      final info = modules[module]?.types[name];
      if (info != null) return NativeType(info);
      if (module == 'qs' || module.startsWith('qs.')) {
        final sub = module == 'qs' ? '' : module.substring(3).replaceAll('.', '/');
        return _inDirectory(normalizePath('${shellRoot(doc)}/$sub'), name);
      }
      return null;
    }
    final path = import.path!;
    if (path.endsWith('.js') || path.endsWith('.mjs')) return null;
    return _inDirectory(_importDirectory(doc, path), name);
  }

  /// What a type name means in [doc]: a registered type, another document,
  /// or nothing.
  ResolvedType? resolveType(String name, QmlDocument doc) {
    final cache = _typeCache[doc] ??= {};
    if (cache.containsKey(name)) return cache[name];
    return cache[name] = _resolveType(name, doc);
  }

  ResolvedType? _resolveType(String name, QmlDocument doc) {
    final dot = name.indexOf('.');
    if (dot > 0) {
      final qualifier = name.substring(0, dot);
      final rest = name.substring(dot + 1);
      for (final import in doc.imports.reversed) {
        if (import.qualifier != qualifier) continue;
        final found = _inImport(doc, import, rest);
        if (found != null) return found;
      }
      // `Outer.Inner`: another document's inline component.
      final outer = resolveType(qualifier, doc);
      if (outer is DocumentType) {
        final inline = outer.document.inlineComponents[rest];
        if (inline != null) return DocumentType(outer.document, inline);
      }
      return null;
    }
    final inline = doc.inlineComponents[name];
    if (inline != null) return DocumentType(doc, inline);
    for (final import in doc.imports.reversed) {
      if (import.qualifier != null) continue;
      final found = _inImport(doc, import, name);
      if (found != null) return found;
    }
    return _inDirectory(doc.directory, name);
  }

  /// A resolved type as an expression holds it: a singleton's instance, or
  /// a reference that answers enums and attached properties.
  Object? typeValue(ResolvedType resolved, QmlObject? scopeObject) {
    switch (resolved) {
      case NativeType(:final info):
        if (info.singleton != null) return nativeSingleton(info);
        return QmlTypeRef(info, scopeObject);
      case DocumentType(:final document, :final def):
        if (document.isSingleton && identical(def, document.root)) {
          return singletonFor(document) ?? undefined;
        }
        return QmlTypeRef(null, scopeObject, documentEnums: document);
    }
  }

  QmlObject nativeSingleton(QmlTypeInfo info) =>
      _nativeSingletons[info] ??= info.singleton!(this)..typeInfo = info;

  /// The one instance of a `pragma Singleton` document.
  QmlObject? singletonFor(QmlDocument doc) {
    final existing = _singletons[doc.path];
    if (existing != null) return existing;
    return QmlComponent(this, doc.root, null)
        .create(onRoot: (root) => _singletons[doc.path] = root);
  }

  /// A name in an expression that no object in scope answers: a type, a
  /// singleton, or an import's qualifier. [notFound] where it is none.
  Object? resolveName(String name, QmlContext context, QmlObject? scopeObject) {
    final doc = _documentOf(context);
    if (doc == null) return notFound;
    for (final import in doc.imports) {
      if (import.qualifier != name) continue;
      final path = import.path;
      if (path != null && (path.endsWith('.js') || path.endsWith('.mjs'))) {
        return _script(_importDirectory(doc, path)) ?? undefined;
      }
      return _Namespace(this, doc, name, scopeObject);
    }
    final resolved = resolveType(name, doc);
    if (resolved == null) return notFound;
    return typeValue(resolved, scopeObject);
  }

  /// A `.js` file's top-level names, run once.
  Map<String, Object?>? _script(String path) {
    if (_scripts.containsKey(path)) return _scripts[path];
    Map<String, Object?>? exports;
    final source = fileSystem.read(path);
    if (source == null) {
      warn('Cannot read $path');
    } else {
      final env = Env(globalEnv)
        ..isFunction = true
        ..vars = <String, Object?>{};
      // `.pragma library` and `.import` are directives, not JavaScript.
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (!line.startsWith('.')) continue;
        final m = RegExp(r'''^\.import\s+"([^"]+)"\s+as\s+(\w+)''')
            .firstMatch(line);
        if (m != null) {
          final dir = path.substring(0, path.lastIndexOf('/'));
          env.declare(m[2]!, _script(normalizePath('$dir/${m[1]}')) ?? undefined);
        }
        if (line.startsWith('.pragma') || line.startsWith('.import')) {
          lines[i] = '';
        }
      }
      try {
        parseJs(lines.join('\n')).run(env);
        exports = env.vars;
      } on JsSyntaxError catch (e) {
        _message(QmlMessage('error', e.message, file: path, line: e.line));
      } on JsError catch (e) {
        _message(QmlMessage('error', e.toString(), file: path, line: e.line));
      }
    }
    return _scripts[path] = exports;
  }

  /// A url as written in a document, made absolute: a relative one is the
  /// document's own directory's.
  String resolveUrl(String url, QmlContext? context) {
    if (url.isEmpty) return url;
    if (url.startsWith('file://')) return normalizePath(url.substring(7));
    final doc = _documentOf(context);
    if (url.startsWith('root:')) {
      if (doc == null) return url;
      return normalizePath('${shellRoot(doc)}/${url.substring(5)}');
    }
    if (_schemePattern.hasMatch(url)) return url;
    if (url.startsWith('/')) return normalizePath(url);
    if (doc == null) return url;
    return normalizePath('${doc.directory}/$url');
  }

  void dispose() {
    if (_disposed) return;
    for (final singleton in [
      ..._singletons.values,
      ..._nativeSingletons.values,
    ]) {
      singleton.destroy();
    }
    _singletons.clear();
    _nativeSingletons.clear();
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    _queue.clear();
    _settled.clear();
    _disposed = true;
  }
}
