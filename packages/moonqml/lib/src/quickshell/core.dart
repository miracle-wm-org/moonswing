/// The `Quickshell` module: `Scope`, `Variants`, `PanelWindow`,
/// `SystemClock` and the `Quickshell` singleton — what a Quickshell
/// configuration is written around.
///
/// A window here is not a surface of its own. It is an item in whatever
/// view its document is shown in: the host owns the surface, and a
/// `PanelWindow`'s content is drawn where the host put the view.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/engine.dart';
import '../engine/qtqml.dart';
import '../engine/value_types.dart';
import '../js/builtins.dart';
import '../js/values.dart';
import '../quick/item.dart';
import '../quick/view.dart';
import '../quick/visual.dart';
import 'io.dart';

// ---------------------------------------------------------------------------
// Screens
// ---------------------------------------------------------------------------

/// One monitor, as `Quickshell.screens` lists it.
class ShellScreen extends QmlObject {
  ShellScreen(super.engine,
      {required String name,
      String model = '',
      int x = 0,
      int y = 0,
      int width = 1920,
      int height = 1080,
      double devicePixelRatio = 1}) {
    define('name', name, kind: PropKind.string, readOnly: true);
    define('model', model, kind: PropKind.string, readOnly: true);
    define('serialNumber', '', kind: PropKind.string, readOnly: true);
    define('x', x, kind: PropKind.integer, readOnly: true);
    define('y', y, kind: PropKind.integer, readOnly: true);
    define('width', width, kind: PropKind.integer, readOnly: true);
    define('height', height, kind: PropKind.integer, readOnly: true);
    define('devicePixelRatio', devicePixelRatio,
        kind: PropKind.real, readOnly: true);
    define('physicalPixelDensity', 3.78, kind: PropKind.real, readOnly: true);
    define('logicalPixelDensity', 3.78, kind: PropKind.real, readOnly: true);
    define('orientation', 2, kind: PropKind.integer, readOnly: true);
    define('primaryOrientation', 2, kind: PropKind.integer, readOnly: true);
  }

  String get name => toStr(props['name']!.peek);

  @override
  String toString() => 'ShellScreen($name)';
}

/// The monitors an engine's documents see. The host says what they are;
/// until it does there is one, of a common size.
class ShellScreens {
  ShellScreens._(this.engine) {
    final owner = QmlObject(engine);
    list = Prop(owner, 'screens',
        <Object?>[ShellScreen(engine, name: 'default')],
        kind: PropKind.list);
  }

  static final Expando<ShellScreens> _of = Expando();
  static ShellScreens of(QmlEngine engine) =>
      _of[engine] ??= ShellScreens._(engine);

  final QmlEngine engine;
  late final Prop list;

  List<ShellScreen> get screens =>
      (list.peek as List).whereType<ShellScreen>().toList();

  /// Replaces the list. A screen whose name is still there keeps its
  /// object, so what was made for it is not made again.
  void set(List<ShellScreen> screens) {
    final old = {for (final s in this.screens) s.name: s};
    list.store(<Object?>[
      for (final s in screens)
        _same(old[s.name], s) ? old[s.name] : s,
    ]);
  }

  static bool _same(ShellScreen? a, ShellScreen b) =>
      a != null &&
      const ['x', 'y', 'width', 'height', 'devicePixelRatio', 'model']
          .every((k) => a.props[k]!.peek == b.props[k]!.peek);
}

// ---------------------------------------------------------------------------
// Scope, Variants, LazyLoader
// ---------------------------------------------------------------------------

/// `Scope`, `ShellRoot`, `Singleton`: an object that only holds others.
class Scope extends QmlObject {
  Scope(super.engine) {
    define('settings', DynamicObject(engine), kind: PropKind.object, readOnly: true);
    define('reloadableId', '', kind: PropKind.string);
    children = define('children', <Object?>[], kind: PropKind.list);
  }

  late final Prop children;

  @override
  void addChild(QmlObject child) {
    adopt(child);
    children.store(<Object?>[...(children.peek as List), child]);
  }
}

/// `Variants`: one instance of the delegate per entry of the model, each
/// given the entry as `modelData`.
class Variants extends QmlObject {
  Variants(super.engine) {
    model = define('model', <Object?>[]);
    delegate = define('delegate', null, kind: PropKind.component);
    instances = define('instances', <Object?>[], kind: PropKind.list, readOnly: true);
    define('reloadableId', '', kind: PropKind.string);
  }

  late final Prop model, delegate, instances;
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
      if (isDestroyed) return;
      final rows = ModelRows.of(model.value);
      final component = delegate.value;
      untracked(() {
        _delegates.update(
          rows,
          component is QmlComponent ? component : null,
          parent: this,
          added: (_, _) {},
          removed: (_, _) {},
        );
        instances.store(List<Object?>.of(_delegates.objects));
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

/// `LazyLoader`: a component made when it is first wanted.
class LazyLoader extends QmlObject {
  LazyLoader(super.engine) {
    loading = define('loading', false, kind: PropKind.boolean);
    active = define('active', false, kind: PropKind.boolean);
    activeAsync = define('activeAsync', false, kind: PropKind.boolean);
    component = define('component', null, kind: PropKind.component);
    source = define('source', '', kind: PropKind.url);
    item = define('item', null, kind: PropKind.object, readOnly: true);
  }

  late final Prop loading, active, activeAsync, component, source, item;
  Reaction? _reaction;

  @override
  void addChild(QmlObject child) {
    if (child is QmlComponent) {
      component.assign(child);
    } else {
      super.addChild(child);
    }
  }

  @override
  Object? lookupMember(String name) {
    // Reading the item is asking for it.
    if (name == 'item' && isComplete && item.peek == null) {
      untracked(() => active.store(true));
    }
    return super.lookupMember(name);
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _reaction = Reaction(engine, () {
      if (isDestroyed) return;
      final wanted = active.flag || activeAsync.flag || loading.flag;
      final declared = component.value;
      final url = source.text;
      untracked(() {
        final current = item.peek;
        if (!wanted) {
          if (current is QmlObject && !active.peekFlag) {
            item.store(null);
            current.destroy();
          }
          return;
        }
        if (current != null) return;
        final toMake = declared is QmlComponent
            ? declared
            : (url.isEmpty ? null : engine.loadComponent(url));
        final made = toMake?.create(parent: this);
        item.store(made);
        loading.store(false);
      });
    })
      ..start();
  }

  @override
  void onDestroy() => _reaction?.dispose();
}

// ---------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------

class EdgeGroup extends QmlObject {
  EdgeGroup(super.engine, {required bool flags}) {
    for (final name in const ['left', 'right', 'top', 'bottom']) {
      if (flags) {
        define(name, false, kind: PropKind.boolean);
      } else {
        define(name, 0, kind: PropKind.integer);
      }
    }
  }
}

/// `PanelWindow` and its relatives, as an item in the host's view.
///
/// The surface is the host's, so what a document says about one — the edges
/// it is anchored to, its exclusive zone, its layer — is kept for the host
/// to read and decides nothing here. What is honoured is its size along the
/// screen edge and its colour.
class ProxyWindow extends QuickItem {
  ProxyWindow(super.engine, {this.shownInline = true}) {
    edges = EdgeGroup(engine, flags: true);
    // A panel's `anchors` are the screen edges it holds, not an item's.
    props['anchors'] =
        Prop(this, 'anchors', edges, kind: PropKind.object, readOnly: true);
    margins = EdgeGroup(engine, flags: false);
    define('margins', margins, kind: PropKind.object, readOnly: true);
    color = define('color', QColor.transparent,
        kind: PropKind.color, onChanged: update);
    // Unset, a window is on whichever screen the compositor gives it, and a
    // document still reads `screen.height`: the first one the host named.
    screen = define('screen', ShellScreens.of(engine).screens.firstOrNull,
        kind: PropKind.object);
    exclusiveZone = define('exclusiveZone', 0, kind: PropKind.integer);
    define('exclusionMode', 2, kind: PropKind.integer);
    define('aboveWindows', true, kind: PropKind.boolean);
    define('focusable', false, kind: PropKind.boolean);
    define('mask', null, kind: PropKind.object);
    define('surfaceFormat', DynamicObject(engine), kind: PropKind.object);
    define('backingWindowVisible', true, kind: PropKind.boolean, readOnly: true);
    define('devicePixelRatio', 1.0, kind: PropKind.real, readOnly: true);
    define('windowTransform', undefined, readOnly: true);
    define('contentItem', this, kind: PropKind.object, readOnly: true);
    define('title', '', kind: PropKind.string);
    define('minimumSize', undefined);
    define('maximumSize', undefined);
    // PopupWindow
    define('anchor', DynamicObject(engine), kind: PropKind.object, readOnly: true);
    define('grabFocus', false, kind: PropKind.boolean);
    define('relativeX', 0, kind: PropKind.integer);
    define('relativeY', 0, kind: PropKind.integer);
    define('parentWindow', null, kind: PropKind.object);
    signal('closed');
    signal('windowConnected');
    signal('resourcesLost');
    if (!shownInline) visible.store(false);
    _sizing = Reaction(engine, _size)..start();
  }

  /// Whether the host's view can show this kind of window at all. A popup
  /// or a floating window needs a surface of its own.
  final bool shownInline;

  late final EdgeGroup edges, margins;
  late final Prop color, screen, exclusiveZone;
  late final Reaction _sizing;

  @override
  void componentComplete() {
    super.componentComplete();
    if (!shownInline) {
      visible.removeBinding();
      visible.store(false);
      engine.warnOnce('$typeName needs a window of its own, which this host '
          'does not give it; it is not shown');
      return;
    }
    if (parentItem == null) {
      final scene = sceneFor(this);
      if (scene != null) setParentItem(scene.contentItem);
    }
  }

  /// A window fills the edge it is anchored across where the host gave the
  /// view that much room; otherwise it is as large as it says, and failing
  /// that as its content needs.
  void _size() {
    if (isDestroyed) return;
    children.value;
    parent.value;
    var contentW = 0.0, contentH = 0.0;
    for (final c in childItems) {
      if (!c.visible.flag) continue;
      contentW = math.max(contentW, c.implicitWidth.number);
      contentH = math.max(contentH, c.implicitHeight.number);
    }
    final host = parentItem;
    final s = scene;
    final givenW = host != null && s != null && s.givesWidth.flag;
    final givenH = host != null && s != null && s.givesHeight.flag;
    final spansH = edges.props['left']!.flag && edges.props['right']!.flag;
    final spansV = edges.props['top']!.flag && edges.props['bottom']!.flag;
    final iw = implicitWidth.number, ih = implicitHeight.number;
    if (!width.isSet) {
      setControlledWidth(spansH && givenW
          ? host.width.number
          : (iw > 0 ? iw : (givenW ? host.width.number : contentW)));
    }
    if (!height.isSet) {
      setControlledHeight(spansV && givenH
          ? host.height.number
          : (ih > 0 ? ih : (givenH ? host.height.number : contentH)));
    }
  }

  @override
  void paint(ui.Canvas canvas, double alpha) {
    final fill = color.peek as QColor;
    if (!color.isSet || fill.a <= 0) return;
    canvas.drawRect(localRect, ui.Paint()..color = toUiColor(fill, alpha));
  }

  @override
  void onDestroy() {
    _sizing.dispose();
    super.onDestroy();
  }
}

// ---------------------------------------------------------------------------
// SystemClock
// ---------------------------------------------------------------------------

/// The wall clock, changing as often as its precision says: read from the
/// system each time, with a timer to the next boundary and none between.
class SystemClock extends QmlObject {
  SystemClock(super.engine) {
    enabled = define('enabled', true, kind: PropKind.boolean, onChanged: _sync);
    precision =
        define('precision', kSeconds, kind: PropKind.integer, onChanged: _sync);
    date = define('date', JsDate.now(), readOnly: true);
    hours = define('hours', 0, kind: PropKind.integer, readOnly: true);
    minutes = define('minutes', 0, kind: PropKind.integer, readOnly: true);
    seconds = define('seconds', 0, kind: PropKind.integer, readOnly: true);
    _read();
  }

  static const int kHours = 1, kMinutes = 2, kSeconds = 3;

  late final Prop enabled, precision, date, hours, minutes, seconds;
  Timer? _timer;

  /// The time, for a test to hold still.
  static DateTime Function() now = DateTime.now;

  @override
  void componentComplete() {
    super.componentComplete();
    _sync();
  }

  void _read() {
    final t = now();
    final p = precision.peekNumber.toInt();
    final shown = DateTime(t.year, t.month, t.day, t.hour,
        p >= kMinutes ? t.minute : 0, p >= kSeconds ? t.second : 0);
    date.store(JsDate(shown));
    hours.store(shown.hour);
    minutes.store(shown.minute);
    seconds.store(shown.second);
  }

  void _sync() {
    if (!isComplete) return;
    _timer?.cancel();
    _timer = null;
    if (!enabled.peekFlag || isDestroyed) return;
    _read();
    _arm();
  }

  void _arm() {
    final t = now();
    final p = precision.peekNumber.toInt();
    final next = switch (p) {
      kHours => DateTime(t.year, t.month, t.day, t.hour + 1),
      kMinutes => DateTime(t.year, t.month, t.day, t.hour, t.minute + 1),
      _ => DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second + 1),
    };
    final wait = next.difference(t) + const Duration(milliseconds: 5);
    _timer = Timer(wait, () {
      _timer = null;
      if (isDestroyed || engine.isDisposed) return;
      engine.batch(_read);
      if (enabled.peekFlag) _arm();
    });
  }

  @override
  void onDestroy() {
    _timer?.cancel();
    _timer = null;
  }
}

/// `ElapsedTimer`: how long since it was last restarted.
class ElapsedTimer extends QmlObject {
  ElapsedTimer(super.engine) {
    method('elapsed', (_) => _watch.elapsedMicroseconds / 1e6);
    method('elapsedMs', (_) => _watch.elapsedMilliseconds);
    method('elapsedNs', (_) => _watch.elapsedMicroseconds * 1000);
    method('restart', (_) {
      final elapsed = _watch.elapsedMicroseconds / 1e6;
      _watch
        ..reset()
        ..start();
      return elapsed;
    });
    method('restartMs', (_) {
      final elapsed = _watch.elapsedMilliseconds;
      _watch
        ..reset()
        ..start();
      return elapsed;
    });
  }

  final Stopwatch _watch = Stopwatch()..start();
}

// ---------------------------------------------------------------------------
// The Quickshell singleton
// ---------------------------------------------------------------------------

String _home(QmlEngine engine) => engine.environment['HOME'] ?? '/';

String _xdg(QmlEngine engine, String variable, String fallback) {
  final value = engine.environment[variable];
  return value != null && value.startsWith('/')
      ? value
      : '${_home(engine)}/$fallback';
}

class QuickshellGlobal extends QmlObject {
  QuickshellGlobal(super.engine) {
    final screens = ShellScreens.of(engine).list;
    final p = define('screens', const <Object?>[], kind: PropKind.list, readOnly: true);
    p.bind(Binding(p, () => screens.value));
    define('processId', pid, kind: PropKind.integer, readOnly: true);
    define('workingDirectory', Directory.current.path, kind: PropKind.string);
    define('watchFiles', true, kind: PropKind.boolean);
    define('clipboardText', '', kind: PropKind.string);
    define('cacheDir', '${_xdg(engine, 'XDG_CACHE_HOME', '.cache')}/moonswing/qml',
        kind: PropKind.string, readOnly: true);
    define('dataDir',
        '${_xdg(engine, 'XDG_DATA_HOME', '.local/share')}/moonswing/qml',
        kind: PropKind.string, readOnly: true);
    define('stateDir',
        '${_xdg(engine, 'XDG_STATE_HOME', '.local/state')}/moonswing/qml',
        kind: PropKind.string, readOnly: true);
    signal('reloadCompleted');
    signal('reloadFailed', const ['errorString']);
    signal('lastWindowClosed');
    method('env', (args) {
      final value = engine.environment[toStr(args.isEmpty ? '' : args[0])];
      return value;
    });
    method('iconPath', (args) {
      final name = toStr(args.isEmpty ? '' : args[0]);
      if (name.isEmpty) return '';
      final second = args.length > 1 ? args[1] : undefined;
      // (name, true) asks whether there is one; (name, fallback) names
      // another to use.
      if (second == true || second is String) {
        final found = name.startsWith('/')
            ? name
            : QuickSettings.of(engine).iconResolver?.call(name);
        if (found == null) {
          return second is String && second.isNotEmpty
              ? 'image://icon/$second'
              : '';
        }
      }
      return 'image://icon/$name';
    });
    method('execDetached', (args) {
      final spec = args.isEmpty ? undefined : args[0];
      List<String> command = const [];
      Map<String, String>? environment;
      String? directory;
      if (spec is List) {
        command = [for (final a in spec) toStr(a)];
      } else if (spec is Map) {
        final c = spec['command'];
        if (c is List) command = [for (final a in c) toStr(a)];
        final e = spec['environment'];
        if (e is Map) {
          environment = {
            for (final entry in e.entries) toStr(entry.key): toStr(entry.value),
          };
        }
        final d = spec['workingDirectory'];
        if (d is String && d.isNotEmpty) directory = d;
      }
      if (command.isNotEmpty) {
        ProcessRunner.of(engine)
            .startDetached(command, environment: environment, workingDirectory: directory);
      }
      return undefined;
    });
    method('reload', (_) {
      engine.onQuit?.call();
      return undefined;
    });
    method('inhibitReloadPopup', (_) => undefined);
    for (final name in const ['shellPath', 'configPath']) {
      method(name, (args) => _under(_shellDir(), args));
    }
    method('cachePath', (args) => _under(toStr(props['cacheDir']!.peek), args));
    method('dataPath', (args) => _under(toStr(props['dataDir']!.peek), args));
    method('statePath', (args) => _under(toStr(props['stateDir']!.peek), args));
  }

  /// Set by whoever loads the root document: where `shellDir` points.
  String? shellDirectory;

  String _shellDir() => shellDirectory ?? Directory.current.path;

  static String _under(String base, List<Object?> args) =>
      normalizePath('$base/${toStr(args.isEmpty ? '' : args[0])}');

  @override
  Object? lookupMember(String name) {
    if (name == 'shellDir' || name == 'shellRoot' || name == 'configDir') {
      return _shellDir();
    }
    return super.lookupMember(name);
  }
}
