// A bar module written in QML: a layout entry `qml:Name`.
//
// The module draws nothing itself — `QmlSceneView` does, from the document
// `QmlHost`'s engine made — and adds what a module on this bar owes it: the
// document sees the bar it is in (`bar.anchor`, `bar.vertical`,
// `bar.thickness`), is as deep as the bar allows and as long as it asks to
// be, takes no room when it draws nothing, and says why when it cannot be
// read instead of leaving a hole.

import 'package:flutter/widgets.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/bar_button.dart';
import 'package:moonswing/bar_module_drag.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing/qml/qml_host.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/qml_modules.dart';
import 'package:moonswing_core/theme/popup_effect.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/tokens.dart';

/// The module a `qml:` layout entry names; null for any other key. What
/// `main()` hands `Module.addResolver`.
Module? qmlModuleFor(String key) {
  if (!isQmlModuleKey(key)) return null;
  return Module.plain(
    configKey: key,
    builder: (context) => QmlBarModule(moduleKey: key),
  );
}

/// What a module's hover label says when its document cannot be shown.
String qmlModuleProblem(String path, List<String> problems) => [
      'Cannot show ${path.substring(path.lastIndexOf('/') + 1)}',
      if (problems.isEmpty) path else ...problems,
      'Click to reload',
    ].join('\n');

/// `bar`, as a document under a module reads it.
class _BarInfo extends QmlObject {
  _BarInfo(super.engine) {
    anchor = define('anchor', 'top', kind: PropKind.string, readOnly: true);
    vertical = define('vertical', false, kind: PropKind.boolean, readOnly: true);
    thickness = define('thickness', 0.0, kind: PropKind.real, readOnly: true);
    output = define('output', '', kind: PropKind.string, readOnly: true);
  }

  late final Prop anchor, vertical, thickness, output;
}

class QmlBarModule extends StatefulWidget {
  const QmlBarModule({super.key, required this.moduleKey, this.host});

  /// The layout entry: `qml:Name` or `qml:/path/Name.qml`.
  final String moduleKey;

  /// The host whose engine draws it. Defaults to the shell's; a test passes
  /// its own, over files held in memory.
  final QmlHost? host;

  @override
  State<QmlBarModule> createState() => _QmlBarModuleState();
}

class _QmlBarModuleState extends State<QmlBarModule>
    with PopupHost<QmlBarModule>
    implements QmlPresenter {
  @override
  void presentFromModule(
      void Function(PopupHost host, BuildContext context) open) {
    if (mounted) open(this, context);
  }

  /// The pointer is on this module: what a document asks to be opened —
  /// a tray item's menu — opens from here.
  void _claimPresenter() => _host.presenter = this;

  QmlHost get _host => widget.host ?? QmlHost.instance;
  late QmlHost _listening;

  QmlInstance? _instance;
  _BarInfo? _bar;
  String? _path;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _listening = _host..addListener(_reloaded);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The theme first: the document's first frame is then drawn in it.
    final theme = ThemeScope.maybeOf(context);
    if (theme != null) _host.applyTheme(theme);
    if (_instance == null && _path == null) _load();
    _describeBar();
  }

  @override
  void didUpdateWidget(QmlBarModule old) {
    super.didUpdateWidget(old);
    if (!identical(_listening, _host)) {
      _listening.removeListener(_reloaded);
      _listening = _host..addListener(_reloaded);
    }
    if (old.moduleKey != widget.moduleKey || !identical(old.host, widget.host)) {
      _unload();
      _load();
      _describeBar();
    }
  }

  @override
  void dispose() {
    closePopup();
    _listening.removeListener(_reloaded);
    if (identical(_listening.presenter, this)) _listening.presenter = null;
    _unload();
    super.dispose();
  }

  void _reloaded() {
    if (!mounted) return;
    setState(() {
      _unload();
      _load();
      _describeBar();
    });
  }

  void _load() {
    final path = _path = qmlModulePath(widget.moduleKey);
    if (path == null) return;
    final host = _host;
    final component = host.component(path);
    if (component == null) return;
    final bar = _bar = _BarInfo(host.engine);
    _describeBar();
    _instance = QmlInstance(component, inherited: {'bar': bar});
  }

  void _unload() {
    _instance?.dispose();
    _instance = null;
    _bar?.destroy();
    _bar = null;
    _path = null;
  }

  void _describeBar() {
    final bar = _bar;
    if (bar == null) return;
    final anchor = BarScope.maybeOf(context) ?? 'top';
    final output = DisplayScope.of(context)?.name ?? '';
    bar.engine.batch(() {
      bar.anchor.store(anchor);
      bar.vertical.store(anchor == 'left' || anchor == 'right');
      bar.thickness.store(BarScope.thicknessOf(context) ?? 0.0);
      bar.output.store(output);
    });
  }

  void _openProblem(BuildContext context, String path) {
    if (isPopupOpen) return;
    final host = _host;
    openBarPopup(
      context,
      child: ThemeProvider(
        child: TooltipLabel(
            text: qmlModuleProblem(path, host.problemsFor(path))),
      ),
      preferredConstraints: const BoxConstraints(maxWidth: 520, maxHeight: 160),
      policy: TransientPolicy.tooltip,
      attach: false,
      effect: PopupEffect.none,
    );
  }

  @override
  Widget build(BuildContext context) {
    final instance = _instance;
    final vertical = BarScope.isVerticalOf(context);
    if (instance != null && instance.root != null) {
      // Across the bar the document's `parent` is as deep as the bar; along
      // it, as long as the document itself — so a module that draws nothing
      // is no wider than nothing, and `BarModuleRow` gives it no gap.
      return MouseRegion(
        opaque: false,
        onEnter: (_) => _claimPresenter(),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _claimPresenter(),
          child: _view(instance, vertical),
        ),
      );
    }
    return _problem(context);
  }

  Widget _view(QmlInstance instance, bool vertical) => QmlSceneView(
        key: ValueKey(instance),
        scene: instance.scene,
        widthFromParent: vertical,
        heightFromParent: !vertical,
        // A press that travels is the bar reordering the module, and must
        // not also click what is under it (`bar_module_drag.dart`) — unless
        // the document follows the pointer itself, as a slider does, which
        // takes the drag from the bar as the dock's does.
        dragCancelsPress: true,
        onMotionTracked: BarDragClaim.claim,
      );

  /// Unreadable, or it would not parse: the module says so where it would
  /// have been, and a click tries again.
  Widget _problem(BuildContext context) {
    final path = _path ?? widget.moduleKey;
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _hovered) _openProblem(context, path);
        });
      },
      onExit: (_) {
        _hovered = false;
        closePopup();
      },
      child: BarButton(
        onTap: _host.reload,
        child: BarFlex(
          spacing: 4,
          children: [
            const ShellIcon(ShellGlyph.warning, size: 11, color: kWarningColor),
            BarText(
              qmlModuleTitle(widget.moduleKey),
              style: const TextStyle(fontSize: ShellFontSizes.secondary),
            ),
          ],
        ),
      ),
    );
  }
}
