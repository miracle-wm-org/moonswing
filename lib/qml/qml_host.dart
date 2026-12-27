// The shell's one QML engine, and what the shell answers for it.
//
// Reading and drawing QML is `package:moonqml`'s; the shell only *hosts*: it
// says what colour text is, where an icon's file is, what environment a
// program a document starts is given, and when a file on disk has changed.
// One engine for the process, like every other store here — a bar per
// monitor would otherwise mean a document's `Process` and `Timer` run once
// per bar, and a `pragma Singleton` would be one per bar rather than one.

import 'dart:async';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing/popup.dart' show PopupHost;
import 'package:moonswing/qml/qml_compositor.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/moonswing_apps.dart';
import 'package:moonswing/qml/icon_files.dart';
import 'package:moonswing/qml/quickshell_services.dart';
import 'package:moonswing_core/host_process.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/tokens.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// A module that can open a popup for a document under it.
abstract class QmlPresenter {
  void presentFromModule(
      void Function(PopupHost host, BuildContext context) open);
}

/// A [Color] as QML holds one.
QColor qmlColor(Color c) => QColor(c.r, c.g, c.b, c.a);

/// `Theme`, as `import Moonswing` gives it: the shell's palette and font, so
/// a module can be drawn in the theme it sits in and follow a switch.
class QmlTheme extends QmlObject {
  QmlTheme(super.engine) {
    for (final name in _colors) {
      define(name, QColor.black, kind: PropKind.color, readOnly: true);
    }
    define('fontFamily', '', kind: PropKind.string, readOnly: true);
    define('fontSize', 12.0, kind: PropKind.real, readOnly: true);
    define('name', '', kind: PropKind.string, readOnly: true);
  }

  static const _colors = [
    'foreground', 'accent', 'background', 'surfaceHover', 'surfacePressed', //
    'popupBackground', 'popupForeground', 'muted', 'divider', 'border',
    'controlSurface', 'error', 'warning',
  ];

  void apply(ThemeConfig theme, {String name = ''}) {
    void set(String key, Object? value) => props[key]!.store(value);
    engine.batch(() {
      set('foreground', qmlColor(theme.foreground));
      set('accent', qmlColor(theme.accent));
      set('background', qmlColor(theme.panelBackground));
      set('surfaceHover', qmlColor(theme.surfaceHover));
      set('surfacePressed', qmlColor(theme.surfacePressed));
      set('popupBackground', qmlColor(theme.popupBackground));
      set('popupForeground', qmlColor(theme.popupForeground));
      set('muted', qmlColor(theme.muted));
      set('divider', qmlColor(theme.divider));
      set('border', qmlColor(theme.panelBorder));
      set('controlSurface', qmlColor(theme.controlSurface));
      set('error', qmlColor(kErrorColor));
      set('warning', qmlColor(kWarningColor));
      set('fontFamily', theme.fontFamily);
      set('fontSize', kQmlBarFontSize * theme.fontSize / 13.0);
      set('name', name);
    });
  }
}

/// The size a bar's text is set in before the theme's `font_size` scales it
/// — `PanelMain`'s own.
const double kQmlBarFontSize = 12.0;

/// What a module may ask the shell to do, as `Shell` under `import
/// Moonswing`. Small on purpose: each is something a click on the bar
/// already can.
class QmlShell extends QmlObject {
  QmlShell(super.engine, QmlHost host) {
    method('openApp', (args) {
      final name = toStr(args.isEmpty ? '' : args[0]);
      final app = MoonswingApp.fromCommand(name.toLowerCase());
      if (app == null) {
        engine.warn('Shell.openApp: no app called "$name"');
        return false;
      }
      host.openApp(app);
      return true;
    });
    method('openSettings', (_) {
      host.openApp(MoonswingApp.moonsettings);
      return true;
    });
    method('notify', (args) {
      host.notify(toStr(args.isEmpty ? '' : args[0]),
          args.length > 1 ? toStr(args[1]) : '');
      return undefined;
    });
    method('reloadQml', (_) {
      scheduleMicrotask(host.reload);
      return undefined;
    });
  }
}

class QmlHost extends ChangeNotifier {
  QmlHost({
    QmlFileSystem? fileSystem,
    void Function(MoonswingApp app)? openApp,
    void Function(String summary, String body)? notify,
    this.registerServices,
    bool watch = true,
  })  : _fileSystem = fileSystem,
        _watch = watch,
        openApp = openApp ??
            ((app) => unawaited(MoonswingApps.instance.open(app))),
        notify = notify ??
            ((summary, body) => unawaited(MoonswingHost.instance
                ?.notify(appName: 'QML', summary: summary, body: body)));

  /// The shell's. Made on first use: a session with no QML module in any
  /// layout never builds an engine.
  static QmlHost instance = QmlHost();

  final QmlFileSystem? _fileSystem;
  final bool _watch;
  final void Function(MoonswingApp app) openApp;
  final void Function(String summary, String body) notify;

  /// Registers the Quickshell service modules the shell answers; a test's
  /// own, over stores that reach for no bus.
  final void Function(QmlEngine engine)? registerServices;

  /// The window manager, handed over by `main()` before any document is
  /// read: what `Quickshell.I3` and `Quickshell.Hyprland` are answered from.
  MiracleManager? miracle;

  /// The module the pointer was last on, which is where a document that
  /// asks for a menu has it opened: a document has no place on screen of
  /// its own.
  QmlPresenter? presenter;

  /// Opens something from [presenter]; nothing, with no module under the
  /// pointer yet.
  void present(void Function(PopupHost host, BuildContext context) open) =>
      presenter?.presentFromModule(open);

  QmlEngine? _engine;
  QmlTheme? _theme;
  ThemeConfig? _applied;

  /// Bumped each time the files are read again; a module shows the
  /// generation it loaded.
  int generation = 0;

  /// What the engine has had to say since the last load, newest last.
  final List<QmlMessage> messages = [];

  final Map<String, StreamSubscription<FileSystemEvent>> _watches = {};
  Timer? _settle;

  QmlEngine get engine => _engine ??= _create();

  QmlEngine _create() {
    final engine = createQmlEngine(fileSystem: _fileSystem, onMessage: _said);
    // A program a document starts is a host program: it must not load the
    // snap's libraries (`host_process.dart`).
    ProcessRunner.of(engine).baseEnvironment = hostToolEnvironment;
    QuickSettings.of(engine).iconResolver = findIconFile;
    engine.openUrl = (url) => MoonswingHost.instance?.openUri(url);
    engine.onQuit = () => scheduleMicrotask(reload);
    final theme = _theme = QmlTheme(engine);
    engine.registerTypes('Moonswing', [
      QmlTypeInfo('Theme', singleton: (_) => theme),
      QmlTypeInfo('Shell', singleton: (e) => QmlShell(e, this)),
    ]);
    final register = registerServices;
    if (register != null) {
      register(engine);
    } else {
      final manager = miracle;
      registerQuickshellServices(
        engine,
        QmlServiceStores(
          compositor: manager == null ? null : MiracleCompositor(manager),
          windows: ShellWindows(manager),
          present: present,
        ),
      );
    }
    final applied = _applied;
    if (applied != null) _apply(engine, theme, applied);
    return engine;
  }

  void _said(QmlMessage message) {
    messages.add(message);
    if (messages.length > 200) messages.removeRange(0, messages.length - 200);
    debugPrint('qml: $message');
  }

  /// What was said about [path] or any file beside it, for a module's error
  /// label; with nothing about them, the last few things said at all.
  List<String> problemsFor(String path) {
    final directory = path.substring(0, path.lastIndexOf('/') + 1);
    bool serious(QmlMessage m) => m.level == 'error' || m.level == 'warning';
    final own = [
      for (final m in messages)
        if (serious(m) && (m.file?.startsWith(directory) ?? false)) '$m',
    ];
    if (own.isNotEmpty) return own.length > 4 ? own.sublist(own.length - 4) : own;
    final any = [
      for (final m in messages)
        if (serious(m)) '$m',
    ];
    return any.length > 2 ? any.sublist(any.length - 2) : any;
  }

  /// The theme text and `Theme` are drawn in. Every bar says the same thing,
  /// so this compares first and touches the engine only when it moved.
  void applyTheme(ThemeConfig theme) {
    if (identical(theme, _applied) || theme == _applied) return;
    _applied = theme;
    final engine = _engine;
    final object = _theme;
    if (engine != null && object != null) _apply(engine, object, theme);
  }

  void _apply(QmlEngine engine, QmlTheme object, ThemeConfig theme) {
    engine.batch(() {
      final settings = QuickSettings.of(engine);
      // Text that names no colour is the bar's own, not Qt's black.
      settings.textColor.store(qmlColor(theme.foreground));
      // And a control that is on, or a slider's travelled track, the
      // theme's accent.
      settings.accentColor.store(qmlColor(theme.accent));
      settings.fontFamily.store(theme.fontFamily);
      settings.fontPixelSize.store(kQmlBarFontSize * theme.fontSize / 13.0);
      object.apply(theme);
    });
  }

  /// The component at [path], or null where it cannot be read or parsed —
  /// [problemsFor] then says why.
  QmlComponent? component(String path) {
    final component = engine.loadComponent(path);
    _watchLoaded(path);
    return component;
  }

  /// Watches the directory of every file read so far, and of [path] even
  /// where it could not be read: a file that does not exist yet is one the
  /// user is about to write.
  void _watchLoaded(String path) {
    if (!_watch) return;
    final directories = {
      for (final p in [path, ...engine.loadedPaths])
        if (p.contains('/')) p.substring(0, p.lastIndexOf('/')),
    };
    for (final directory in directories) {
      if (_watches.containsKey(directory)) continue;
      try {
        final dir = Directory(directory);
        if (!dir.existsSync()) continue;
        _watches[directory] = dir.watch().listen((event) {
          final changed = event.path;
          if (!changed.endsWith('.qml') && !changed.endsWith('.js')) return;
          // An editor's save is several events; one reload answers them all.
          _settle?.cancel();
          _settle = Timer(const Duration(milliseconds: 150), reload);
        }, onError: (Object _) {});
      } on FileSystemException {
        // A directory that cannot be watched is reloaded by hand.
      }
    }
  }

  /// Reads every file again: each module makes its document anew.
  void reload() {
    final engine = _engine;
    if (engine == null) return;
    engine.clearCache();
    messages.clear();
    generation++;
    notifyListeners();
  }

  @override
  void dispose() {
    _settle?.cancel();
    for (final watch in _watches.values) {
      watch.cancel();
    }
    _watches.clear();
    _engine?.dispose();
    _engine = null;
    super.dispose();
  }
}
