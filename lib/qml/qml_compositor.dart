// `Quickshell.I3`, `Quickshell.Hyprland` and `Quickshell.Wayland`'s
// `ToplevelManager`, answered from Miracle WM.
//
// Miracle speaks i3's IPC, so `Quickshell.I3` is the same conversation. A
// widget written for Hyprland asks the same questions under other names —
// which workspaces there are, which is focused, switch to this one — so
// `Quickshell.Hyprland` is answered from the same list, and the dispatchers
// a bar sends are translated to the i3 command that does the same
// ([hyprlandToI3]). One list for the machine, however many documents ask.
//
// On a compositor that is not Miracle the lists are empty and the reason is
// said once: nothing will ever answer.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:miracle/miracle.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing/qml/qml_service_kit.dart';
import 'package:moonswing/switcher/open_window.dart';
import 'package:moonswing/switcher/open_window_store.dart';
import 'package:moonswing/switcher/window_activation.dart';

/// One workspace, as much of it as a bar draws.
@immutable
class QmlWorkspaceInfo {
  const QmlWorkspaceInfo({
    required this.name,
    required this.num,
    required this.output,
    this.visible = false,
    this.focused = false,
    this.urgent = false,
  });

  final String name;

  /// -1 where the workspace has a name and no number.
  final int num;
  final String output;
  final bool visible, focused, urgent;

  String get signature => '$name|$num|$output|$visible|$focused|$urgent';
}

/// The window manager, as the bridges ask it. Notifies when it comes or
/// goes.
abstract class QmlCompositor implements Listenable {
  /// Whether there is anything to ask: Miracle, and connected.
  bool get available;

  /// Why not, where it never will be; null while it may yet connect.
  String? get unsupportedReason;

  Future<List<QmlWorkspaceInfo>> workspaces();

  /// Fires when workspaces, outputs or windows change.
  Stream<void> get changes;

  /// Runs an i3 command.
  Future<void> command(String command);
}

class MiracleCompositor extends ChangeNotifier implements QmlCompositor {
  MiracleCompositor(this.manager) {
    manager.addListener(_sync);
    _sync();
  }

  final MiracleManager manager;
  MiracleConnection? _connection;
  StreamSubscription<Event>? _events;
  final StreamController<void> _changes = StreamController.broadcast();

  void _sync() {
    final connection = manager.connection;
    if (!identical(connection, _connection)) {
      _events?.cancel();
      _connection = connection;
      // The manager has already subscribed; an event that will not decode
      // is one fewer refresh, not a failure.
      _events = connection?.listen((event) {
        if (event is WorkspaceEvent ||
            event is OutputEvent ||
            event is WindowEvent) {
          _changes.add(null);
        }
      }, onError: (Object _) {});
    }
    notifyListeners();
  }

  @override
  bool get available => !manager.unsupported && manager.connection != null;

  @override
  String? get unsupportedReason => manager.unsupported
      ? 'the window manager is not Miracle WM, so there are no workspaces '
          'to list'
      : null;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<List<QmlWorkspaceInfo>> workspaces() async {
    final connection = manager.connection;
    if (connection == null) return const [];
    final list = await connection.getWorkspaces();
    return [
      for (final w in list)
        QmlWorkspaceInfo(
          name: w.name ?? '${w.num ?? ''}',
          num: w.num ?? -1,
          output: w.output,
          visible: w.visible,
          focused: w.focused,
          urgent: w.urgent,
        ),
    ];
  }

  @override
  Future<void> command(String command) async {
    await manager.connection?.command(command);
  }

  @override
  void dispose() {
    manager.removeListener(_sync);
    _events?.cancel();
    _changes.close();
    super.dispose();
  }
}

/// The workspaces, read once per change for every document that shows them.
class QmlWorkspaceFeed extends ChangeNotifier {
  QmlWorkspaceFeed(this.compositor);

  final QmlCompositor compositor;
  List<QmlWorkspaceInfo> workspaces = const [];
  int _leases = 0;
  StreamSubscription<void>? _changes;
  bool _reading = false, _again = false;

  void acquire() {
    if (++_leases > 1) return;
    compositor.addListener(refresh);
    _changes = compositor.changes.listen((_) => refresh());
    refresh();
  }

  void release() {
    if (_leases == 0 || --_leases > 0) return;
    compositor.removeListener(refresh);
    _changes?.cancel();
    _changes = null;
  }

  /// One read at a time; a change during one is one more after it.
  Future<void> refresh() async {
    if (_leases == 0) return;
    if (_reading) {
      _again = true;
      return;
    }
    _reading = true;
    try {
      do {
        _again = false;
        List<QmlWorkspaceInfo> list;
        try {
          list = compositor.available
              ? await compositor.workspaces()
              : const <QmlWorkspaceInfo>[];
        } catch (_) {
          // The last list stays; the next event reads again.
          continue;
        }
        final before = workspaces.map((w) => w.signature).join('\n');
        final after = list.map((w) => w.signature).join('\n');
        if (before != after) {
          workspaces = list;
          notifyListeners();
        }
      } while (_again);
    } finally {
      _reading = false;
    }
  }
}

/// A Hyprland dispatcher as the i3 command that does the same, or null
/// where Miracle has none.
String? hyprlandToI3(String request) {
  final text = request.trim();
  final space = text.indexOf(' ');
  final name = space < 0 ? text : text.substring(0, space);
  final argument = space < 0 ? '' : text.substring(space + 1).trim();
  String? target(String a) {
    if (a.isEmpty) return null;
    if (RegExp(r'^(e|m|r)?\+\d+$').hasMatch(a)) return 'next';
    if (RegExp(r'^(e|m|r)?-\d+$').hasMatch(a)) return 'prev';
    if (a == 'previous') return 'back_and_forth';
    if (RegExp(r'^\d+$').hasMatch(a)) return 'number $a';
    if (a.startsWith('name:')) return '"${a.substring(5)}"';
    return '"$a"';
  }

  switch (name) {
    case 'workspace':
      final t = target(argument);
      return t == null ? null : 'workspace $t';
    case 'movetoworkspace':
    case 'movetoworkspacesilent':
      final t = target(argument.split(',').first.trim());
      return t == null ? null : 'move container to workspace $t';
    case 'exec':
      return argument.isEmpty ? null : 'exec $argument';
    case 'killactive':
      return 'kill';
    case 'togglefloating':
      return 'floating toggle';
    case 'fullscreen':
      return 'fullscreen toggle';
    case 'movefocus':
      final direction = switch (argument) {
        'l' => 'left',
        'r' => 'right',
        'u' => 'up',
        'd' => 'down',
        _ => null,
      };
      return direction == null ? null : 'focus $direction';
    case 'focusmonitor':
      return argument.isEmpty ? null : 'focus output $argument';
  }
  return null;
}

class _Workspace extends QmlObject {
  _Workspace(super.engine, this._service, this.key) {
    define('id', 0, kind: PropKind.integer, readOnly: true);
    define('name', '', kind: PropKind.string, readOnly: true);
    final num = define('num', -1, kind: PropKind.integer, readOnly: true);
    props['number'] = num;
    for (final name in const ['active', 'focused', 'urgent', 'hasFullscreen']) {
      define(name, false, kind: PropKind.boolean, readOnly: true);
    }
    define('monitor', null, kind: PropKind.object, readOnly: true);
    define('toplevels', QmlObjectModel(engine),
        kind: PropKind.object, readOnly: true);
    define('lastIpcObject', <String, Object?>{}, readOnly: true);
    method('activate', (_) {
      final info = _info;
      if (info != null) {
        _service._run(info.num >= 0
            ? 'workspace number ${info.num}'
            : 'workspace "${info.name}"');
      }
      return undefined;
    });
  }

  final _Workspaces _service;
  final String key;
  QmlWorkspaceInfo? _info;

  void read(QmlWorkspaceInfo info, int index, QmlObject? monitor) {
    _info = info;
    void set(String name, Object? value) => props[name]!.store(value);
    set('id', info.num >= 0 ? info.num : index + 1);
    set('name', info.name);
    set('num', info.num);
    set('active', info.visible);
    set('focused', info.focused);
    set('urgent', info.urgent);
    set('monitor', monitor);
    set('lastIpcObject', <String, Object?>{
      'id': info.num >= 0 ? info.num : index + 1,
      'name': info.name,
      'monitor': info.output,
      'windows': 0,
    });
  }
}

class _Monitor extends QmlObject {
  _Monitor(super.engine, String name) {
    define('id', 0, kind: PropKind.integer, readOnly: true);
    define('name', name, kind: PropKind.string, readOnly: true);
    define('description', name, kind: PropKind.string, readOnly: true);
    define('focused', false, kind: PropKind.boolean, readOnly: true);
    final active =
        define('activeWorkspace', null, kind: PropKind.object, readOnly: true);
    props['focusedWorkspace'] = active;
    for (final key in const ['x', 'y', 'width', 'height']) {
      define(key, 0, kind: PropKind.integer, readOnly: true);
    }
    define('scale', 1.0, kind: PropKind.real, readOnly: true);
    define('lastIpcObject', <String, Object?>{'name': name}, readOnly: true);
  }
}

/// What `I3` and `Hyprland` share: the workspaces and the monitors they are
/// on, as objects, kept in step with the feed.
class _Workspaces extends QmlObject {
  _Workspaces(super.engine, this.feed,
      {required this.hyprland, this.toplevels}) {
    workspaces = QmlObjectModel(engine);
    monitors = QmlObjectModel(engine);
    adopt(workspaces);
    adopt(monitors);
    define('workspaces', workspaces, kind: PropKind.object, readOnly: true);
    define('monitors', monitors, kind: PropKind.object, readOnly: true);
    focusedWorkspace =
        define('focusedWorkspace', null, kind: PropKind.object, readOnly: true);
    focusedMonitor =
        define('focusedMonitor', null, kind: PropKind.object, readOnly: true);
    define('socketPath', '', kind: PropKind.string, readOnly: true);
    rawEvent = signal('rawEvent', const ['event']);
    signal('connected');
    method('dispatch', (args) {
      final request = toStr(args.isEmpty ? '' : args[0]);
      if (!hyprland) {
        _run(request);
        return undefined;
      }
      final command = hyprlandToI3(request);
      if (command == null) {
        engine.warnOnce('Hyprland.dispatch("$request") has no equivalent in '
            'Miracle WM');
      } else {
        _run(command);
      }
      return undefined;
    });
    for (final name in const [
      'refreshWorkspaces', 'refreshMonitors', 'refreshToplevels', //
    ]) {
      method(name, (_) {
        feed.refresh();
        return undefined;
      });
    }
    method('monitorFor', (args) {
      final screen = args.isEmpty ? null : args[0];
      final name = screen is QmlObject ? toStr(screen.getMember('name')) : '';
      // Read as a binding reads them, so one that asked before the first
      // answer arrived asks again when it does.
      monitors.values.value;
      focusedMonitor.value;
      final all = _monitors.all.toList();
      for (final m in all) {
        if (m.getMember('name') == name) return m;
      }
      // A screen the compositor does not know by that name: the only
      // monitor, or the one with focus.
      return all.length == 1 ? all.first : focusedMonitor.peek;
    });
    method('findWorkspaceByName', (args) {
      final name = toStr(args.isEmpty ? '' : args[0]);
      for (final w in _workspaces.all) {
        if (w.getMember('name') == name) return w;
      }
      return null;
    });
    feed
      ..acquire()
      ..addListener(_read);
    final reason = feed.compositor.unsupportedReason;
    if (reason != null) {
      engine.warnOnce('${hyprland ? 'Quickshell.Hyprland' : 'Quickshell.I3'}: '
          '$reason');
    }
    _read();
  }

  final QmlWorkspaceFeed feed;
  final bool hyprland;

  /// The open windows, for `Hyprland.activeToplevel` and `.toplevels` —
  /// asked for when a document first reads one, since listing windows opens
  /// a connection a bar of workspaces has no use for.
  final QmlToplevelManager Function()? toplevels;

  @override
  Object? lookupMember(String name) {
    final make = toplevels;
    if (make != null &&
        (name == 'activeToplevel' || name == 'toplevels') &&
        !props.containsKey(name)) {
      final manager = make();
      props['activeToplevel'] = manager.active;
      props['toplevels'] = manager.props['toplevels']!;
    }
    return super.lookupMember(name);
  }

  late final QmlObjectModel workspaces, monitors;
  late final Prop focusedWorkspace, focusedMonitor;
  late final QmlSignal rawEvent;
  final KeyedObjects<String, _Workspace> _workspaces = KeyedObjects();
  final KeyedObjects<String, _Monitor> _monitors = KeyedObjects();

  void _run(String command) {
    if (command.trim().isEmpty) return;
    feed.compositor.command(command).catchError((Object error) {
      engine.warn('The window manager refused "$command": $error');
    });
  }

  void _read() {
    if (isDestroyed) return;
    engine.batch(() {
      final list = feed.workspaces;
      final outputs = <String>[];
      for (final w in list) {
        if (!outputs.contains(w.output)) outputs.add(w.output);
      }
      final monitorObjects =
          _monitors.reconcile(outputs, (name) => _Monitor(engine, name));
      final objects = _workspaces.reconcile(
          list.map((w) => '${w.output}/${w.name}'),
          (key) => _Workspace(engine, this, key));
      QmlObject? focused;
      for (var i = 0; i < list.length; i++) {
        final monitor = monitorObjects[outputs.indexOf(list[i].output)];
        objects[i].read(list[i], i, monitor);
        if (list[i].focused) focused = objects[i];
      }
      QmlObject? focusedOn;
      for (var m = 0; m < outputs.length; m++) {
        final monitor = monitorObjects[m];
        QmlObject? visible;
        var hasFocus = false;
        for (var i = 0; i < list.length; i++) {
          if (list[i].output != outputs[m]) continue;
          if (list[i].visible) visible = objects[i];
          if (list[i].focused) hasFocus = true;
        }
        monitor.props['id']!.store(m);
        monitor.props['activeWorkspace']!.store(visible);
        monitor.props['focused']!.store(hasFocus);
        if (hasFocus) focusedOn = monitor;
      }
      workspaces.setAll(List<Object?>.of(objects));
      monitors.setAll(List<Object?>.of(monitorObjects));
      focusedWorkspace.store(focused);
      focusedMonitor.store(focusedOn);
      if (rawEvent.hasListeners) {
        final name = focused == null ? '' : toStr(focused.getMember('name'));
        rawEvent.emit([
          <String, Object?>{
            'name': 'workspace',
            'type': 'workspace',
            'data': name,
            'parse': NativeFunction('parse', (_, _) => <Object?>[name]),
          },
        ]);
      }
    });
  }

  @override
  void onDestroy() {
    feed
      ..removeListener(_read)
      ..release();
    _workspaces.clear();
    _monitors.clear();
  }
}

// ---------------------------------------------------------------------------
// Open windows
// ---------------------------------------------------------------------------

/// The open windows, most recently focused first.
abstract class QmlWindows {
  void start();
  List<OpenWindow> get windows;
  Future<void> activate(OpenWindow window);
}

class ShellWindows implements QmlWindows {
  ShellWindows(this.manager, [OpenWindowStore? store])
      : store = store ?? OpenWindowStore.instance;

  final MiracleManager? manager;
  final OpenWindowStore store;

  void _attach() => store.attach(manager?.connection);

  @override
  void start() {
    store.start();
    manager?.removeListener(_attach);
    manager?.addListener(_attach);
    _attach();
  }

  @override
  List<OpenWindow> get windows => store.read();

  @override
  Future<void> activate(OpenWindow window) =>
      activateWindow(store.connection, window, store.windows);
}

class _Toplevel extends QmlObject {
  _Toplevel(super.engine, this._manager, this.identifier) {
    define('appId', '', kind: PropKind.string, readOnly: true);
    define('title', '', kind: PropKind.string, readOnly: true);
    for (final name in const [
      'activated', 'maximized', 'minimized', 'fullscreen', //
    ]) {
      define(name, false, kind: PropKind.boolean, readOnly: true);
    }
    define('parent', null, kind: PropKind.object, readOnly: true);
    define('screens', <Object?>[], kind: PropKind.list, readOnly: true);
    // Hyprland's wrapper of a toplevel reads the same things from it.
    define('wayland', this, kind: PropKind.object, readOnly: true);
    define('address', identifier, kind: PropKind.string, readOnly: true);
    define('lastIpcObject', <String, Object?>{}, readOnly: true);
    method('activate', (_) {
      final window = _window;
      if (window != null) unawaited(_manager.windows.activate(window));
      return undefined;
    });
    method('close', (_) {
      engine.warnOnce('Toplevel.close: closing a window from the bar is not '
          'something Moonswing does');
      return undefined;
    });
    method('setRectangle', (_) => undefined);
    method('unsetRectangle', (_) => undefined);
  }

  final QmlToplevelManager _manager;
  final String identifier;
  OpenWindow? _window;

  void read(OpenWindow window, {required bool active}) {
    _window = window;
    props['appId']!.store(window.appId);
    props['title']!.store(window.title);
    props['activated']!.store(active);
    props['lastIpcObject']!.store(<String, Object?>{
      'class': window.appId,
      'title': window.title,
    });
  }
}

class QmlToplevelManager extends QmlObject {
  QmlToplevelManager(super.engine, this.windows, this.compositor) {
    toplevels = QmlObjectModel(engine);
    adopt(toplevels);
    define('toplevels', toplevels, kind: PropKind.object, readOnly: true);
    active = define('activeToplevel', null, kind: PropKind.object, readOnly: true);
    windows.start();
    final store = windows;
    if (store is ShellWindows) store.store.addListener(_read);
    _changes = compositor?.changes.listen((_) => _read());
    _read();
  }

  final QmlWindows windows;
  final QmlCompositor? compositor;
  late final QmlObjectModel toplevels;
  late final Prop active;
  StreamSubscription<void>? _changes;
  final KeyedObjects<String, _Toplevel> _objects = KeyedObjects();

  void _read() {
    if (isDestroyed) return;
    engine.batch(() {
      final list = windows.windows;
      // The list is in order of focus, so the first is the one with it —
      // where the compositor says which that is at all.
      final focusKnown = compositor?.available ?? false;
      final sorted = [...list]
        ..sort((a, b) => a.identifier.compareTo(b.identifier));
      final objects = _objects.reconcile(sorted.map((w) => w.identifier),
          (identifier) => _Toplevel(engine, this, identifier));
      final first = list.isEmpty ? null : list.first.identifier;
      for (var i = 0; i < sorted.length; i++) {
        objects[i].read(sorted[i],
            active: focusKnown && sorted[i].identifier == first);
      }
      toplevels.setAll(List<Object?>.of(objects));
      active.store(focusKnown && first != null ? _objects[first] : null);
    });
  }

  @override
  void onDestroy() {
    final store = windows;
    if (store is ShellWindows) store.store.removeListener(_read);
    _changes?.cancel();
    _objects.clear();
  }
}

void registerCompositor(
  QmlEngine engine, {
  required QmlCompositor Function() compositor,
  required QmlWindows Function() windows,
}) {
  QmlWorkspaceFeed? shared;
  QmlWorkspaceFeed feed() => shared ??= QmlWorkspaceFeed(compositor());
  QmlToplevelManager? toplevels;
  QmlToplevelManager manager(QmlEngine e) =>
      toplevels ??= QmlToplevelManager(e, windows(), compositor());

  engine.registerTypes('Quickshell.I3', [
    QmlTypeInfo('I3', singleton: (e) => _Workspaces(e, feed(), hyprland: false)),
    QmlTypeInfo('I3Workspace'),
    QmlTypeInfo('I3Monitor'),
  ]);
  engine.registerTypes('Quickshell.Hyprland', [
    // `Hyprland.activeToplevel` and `.toplevels` are the same windows
    // `ToplevelManager` lists.
    QmlTypeInfo('Hyprland',
        singleton: (e) => _Workspaces(e, feed(),
            hyprland: true, toplevels: () => manager(e))),
    QmlTypeInfo('HyprlandWorkspace'),
    QmlTypeInfo('HyprlandMonitor'),
    QmlTypeInfo('HyprlandToplevel'),
    // Grabs and global shortcuts are the compositor's to give, and this one
    // gives its shortcuts to the shell (`[shortcuts]`).
    QmlTypeInfo('HyprlandFocusGrab', create: InertObject.new),
    QmlTypeInfo('GlobalShortcut', create: InertObject.new),
    QmlTypeInfo('HyprlandWindow',
        create: InertObject.new,
        attached: (engine, target) => InertObject(engine)),
  ]);
  engine.registerTypes('Quickshell.Wayland', [
    QmlTypeInfo('ToplevelManager', singleton: manager),
    QmlTypeInfo('Toplevel'),
  ]);
}
