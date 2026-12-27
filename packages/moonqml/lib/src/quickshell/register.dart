/// The Quickshell modules as the engine knows them, and `Quickshell.Widgets`.
library;

import 'dart:math' as math;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/engine.dart';
import '../js/values.dart';
import '../quick/item.dart';
import '../quick/mouse.dart';
import '../quick/visual.dart';
import 'core.dart';
import 'io.dart';

/// `IconImage`: a square picture, sized by `implicitSize`.
class IconImage extends QuickImage {
  IconImage(super.engine) {
    implicitSize = define('implicitSize', 0.0,
        kind: PropKind.real, onChanged: _implicitChanged);
    define('backer', this, kind: PropKind.object, readOnly: true);
    define('actualSize', 0.0, kind: PropKind.real, readOnly: true);
    fillMode.store(1);
  }

  late final Prop implicitSize;

  void _implicitChanged() {
    final s = implicitSize.peekNumber;
    setImplicitSize(s, s);
  }

  @override
  void setImplicitSize(double w, double h) {
    // The picture's own size never decides an icon's.
    final s = implicitSize.peekNumber;
    super.setImplicitSize(s, s);
  }
}

/// What the `Wrapper…` types add to the item they are: one child, held
/// inside margins, which the wrapper is sized around.
mixin _Wrapper on QuickItem {
  late final Prop margin, child, resizeChild;
  Reaction? _wrap;

  void initWrapper() {
    margin = define('margin', 0.0, kind: PropKind.real);
    define('extraMargin', 0.0, kind: PropKind.real);
    for (final name in const [
      'leftMargin', 'rightMargin', 'topMargin', 'bottomMargin', //
    ]) {
      define(name, 0.0, kind: PropKind.real);
    }
    child = define('child', null, kind: PropKind.object);
    resizeChild = define('resizeChild', true, kind: PropKind.boolean);
    define('implicitHeightOverride', undefined);
    define('implicitWidthOverride', undefined);
    _wrap = Reaction(engine, _arrange)..start();
  }

  double _side(String name) {
    final p = props[name]!;
    return (p.isSet ? p.number : margin.number) + props['extraMargin']!.number;
  }

  void _arrange() {
    if (isDestroyed) return;
    children.value;
    final declared = child.value;
    final wrapped = declared is QuickItem
        ? declared
        : childItems.where((c) => !c.ignoredByLayouts).firstOrNull;
    final l = _side('leftMargin'), r = _side('rightMargin');
    final t = _side('topMargin'), b = _side('bottomMargin');
    if (wrapped == null) {
      implicitWidth.store(l + r);
      implicitHeight.store(t + b);
      return;
    }
    final cw = wrapped.implicitWidth.number > 0
        ? wrapped.implicitWidth.number
        : (wrapped.width.isSet ? wrapped.width.number : 0.0);
    final ch = wrapped.implicitHeight.number > 0
        ? wrapped.implicitHeight.number
        : (wrapped.height.isSet ? wrapped.height.number : 0.0);
    implicitWidth.store(cw + l + r);
    implicitHeight.store(ch + t + b);
    final innerW = math.max(0.0, width.number - l - r);
    final innerH = math.max(0.0, height.number - t - b);
    if (resizeChild.flag) {
      wrapped.layoutManaged = true;
      wrapped.setControlledWidth(innerW);
      wrapped.setControlledHeight(innerH);
      wrapped.x.store(l);
      wrapped.y.store(t);
    } else {
      wrapped.x.store(l + (innerW - wrapped.width.number) / 2);
      wrapped.y.store(t + (innerH - wrapped.height.number) / 2);
    }
  }

  void disposeWrapper() => _wrap?.dispose();
}

class WrapperItem extends QuickItem with _Wrapper {
  WrapperItem(super.engine) {
    initWrapper();
  }

  @override
  void onDestroy() {
    disposeWrapper();
    super.onDestroy();
  }
}

class WrapperRectangle extends QuickRectangle with _Wrapper {
  WrapperRectangle(super.engine, {bool clips = false}) {
    initWrapper();
    define('contentUnderBorder', false, kind: PropKind.boolean);
    define('contentInsideBorder', true, kind: PropKind.boolean);
    if (clips) clip.store(true);
  }

  @override
  void onDestroy() {
    disposeWrapper();
    super.onDestroy();
  }
}

class WrapperMouseArea extends MouseArea with _Wrapper {
  WrapperMouseArea(super.engine) {
    initWrapper();
  }

  @override
  void onDestroy() {
    disposeWrapper();
    super.onDestroy();
  }
}

/// A rectangle that clips what is in it to its rounded outline.
class ClippingRectangle extends QuickRectangle {
  ClippingRectangle(super.engine) {
    define('contentUnderBorder', false, kind: PropKind.boolean);
    define('contentInsideBorder', true, kind: PropKind.boolean);
    clip.store(true);
  }
}

/// Takes whatever it is given and does nothing: a type whose work is the
/// compositor's or another daemon's, which the host has not taken on.
class InertObject extends DynamicObject implements HandlerSink {
  InertObject(super.engine);

  @override
  void addHandler(String signalName, void Function(List<Object?> args) run) {}
}

QmlTypeInfo _type<T extends QmlObject>(String name, T Function(QmlEngine) create,
        {Map<String, int> enums = const {}, bool defaultIsComponent = false}) =>
    QmlTypeInfo(name,
        create: create,
        enums: enums,
        isInstance: (v) => v is T,
        defaultIsComponent: defaultIsComponent);

void registerQuickshell(QmlEngine engine) {
  final panel = _type<ProxyWindow>('PanelWindow', ProxyWindow.new);
  engine.registerTypes('Quickshell', [
    QmlTypeInfo('Quickshell', singleton: QuickshellGlobal.new),
    _type<Scope>('Scope', Scope.new),
    _type<Scope>('ShellRoot', Scope.new),
    _type<Scope>('Singleton', Scope.new),
    _type<Scope>('Reloadable', Scope.new),
    _type<Variants>('Variants', Variants.new, defaultIsComponent: true),
    _type<LazyLoader>('LazyLoader', LazyLoader.new, defaultIsComponent: true),
    panel,
    _type<ProxyWindow>(
        'FloatingWindow', (e) => ProxyWindow(e, shownInline: false)),
    _type<ProxyWindow>(
        'PopupWindow', (e) => ProxyWindow(e, shownInline: false)),
    _type<SystemClock>('SystemClock', SystemClock.new, enums: const {
      'Hours': SystemClock.kHours,
      'Minutes': SystemClock.kMinutes,
      'Seconds': SystemClock.kSeconds,
    }),
    _type<ElapsedTimer>('ElapsedTimer', ElapsedTimer.new),
    _type<DynamicObject>('PersistentProperties', InertObject.new),
    _type<DynamicObject>('ScriptModel', InertObject.new),
    _type<DynamicObject>('ObjectModel', InertObject.new),
    _type<DynamicObject>('Region', InertObject.new,
        enums: const {'Rect': 0, 'Ellipse': 1}),
    _type<DynamicObject>('BoundComponent', InertObject.new),
    _type<DynamicObject>('Retainable', InertObject.new),
    _type<DynamicObject>('ColorQuantizer', InertObject.new),
    QmlTypeInfo('ExclusionMode',
        enums: const {'Normal': 0, 'Ignore': 1, 'Auto': 2}),
    QmlTypeInfo('Edges', enums: const {
      'None': 0, 'Top': 1, 'Left': 2, 'Right': 4, 'Bottom': 8, //
    }),
    QmlTypeInfo('PopupAdjustment', enums: const {
      'None': 0, 'SlideX': 1, 'SlideY': 2, 'Slide': 3, 'FlipX': 4, //
      'FlipY': 8, 'Flip': 12, 'ResizeX': 16, 'ResizeY': 32, 'Resize': 48,
      'All': 63,
    }),
    QmlTypeInfo('Intersection', enums: const {
      'Combine': 0, 'Subtract': 1, 'Intersect': 2, 'Xor': 3, //
    }),
  ]);

  engine.registerTypes('Quickshell.Io', [
    _type<QmlProcess>('Process', QmlProcess.new),
    _type<StdioCollector>('StdioCollector', StdioCollector.new),
    _type<SplitParser>('SplitParser', SplitParser.new),
    _type<FileView>('FileView', FileView.new),
    _type<DynamicObject>('IpcHandler', InertObject.new),
    _type<DynamicObject>('JsonAdapter', InertObject.new),
    _type<DynamicObject>('Socket', InertObject.new),
    _type<DynamicObject>('SocketServer', InertObject.new),
  ]);

  engine.registerTypes('Quickshell.Widgets', [
    _type<IconImage>('IconImage', IconImage.new),
    _type<WrapperItem>('WrapperItem', WrapperItem.new),
    _type<WrapperRectangle>('WrapperRectangle', WrapperRectangle.new),
    _type<WrapperRectangle>('ClippingWrapperRectangle',
        (e) => WrapperRectangle(e, clips: true)),
    _type<WrapperMouseArea>('WrapperMouseArea', WrapperMouseArea.new),
    _type<ClippingRectangle>('ClippingRectangle', ClippingRectangle.new),
    _type<DynamicObject>('MarginWrapperManager', InertObject.new),
    _type<DynamicObject>('WrapperManager', InertObject.new),
  ]);

  // The layer a window asks for is the host's to give; the names resolve.
  engine.registerTypes('Quickshell.Wayland', [
    QmlTypeInfo('WlrLayershell',
        create: ProxyWindow.new,
        isInstance: (v) => v is ProxyWindow,
        attached: (engine, target) => InertObject(engine)),
    QmlTypeInfo('WlrLayer', enums: const {
      'Background': 0, 'Bottom': 1, 'Top': 2, 'Overlay': 3, //
    }),
    QmlTypeInfo('WlrKeyboardFocus',
        enums: const {'None': 0, 'Exclusive': 1, 'OnDemand': 2}),
  ]);
}
