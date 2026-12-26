/// The QtQuick modules as the engine knows them: which type name makes
/// which object, and each type's enumerators.
library;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show FontLoader;

import '../engine/core.dart';
import '../engine/creator.dart';
import '../engine/engine.dart';
import '../engine/value_types.dart';
import 'animation.dart';
import 'controls.dart';
import 'item.dart';
import 'layout.dart';
import 'mouse.dart';
import 'views.dart';
import 'visual.dart';

const Map<String, int> _alignment = {
  'AlignLeft': 0x1, 'AlignRight': 0x2, 'AlignHCenter': 0x4, //
  'AlignJustify': 0x8, 'AlignTop': 0x20, 'AlignBottom': 0x40,
  'AlignVCenter': 0x80,
};

const Map<String, int> _status = {
  'Null': 0, 'Ready': 1, 'Loading': 2, 'Error': 3, //
};

const Map<String, int> _textEnums = {
  ..._alignment,
  'ElideLeft': 0, 'ElideRight': 1, 'ElideMiddle': 2, 'ElideNone': 3, //
  'NoWrap': 0, 'WordWrap': 1, 'WrapAnywhere': 3, 'Wrap': 4,
  'WrapAtWordBoundaryOrAnywhere': 4, 'ManualWrap': 2,
  'PlainText': 0, 'RichText': 1, 'AutoText': 2, 'MarkdownText': 3,
  'StyledText': 4,
  'Normal': 0, 'Outline': 1, 'Raised': 2, 'Sunken': 3,
  'QtRendering': 0, 'NativeRendering': 1, 'CurveRendering': 2,
  'ProportionalHeight': 0, 'FixedHeight': 1,
  'FixedSize': 0, 'HorizontalFit': 1, 'VerticalFit': 2, 'Fit': 3,
};

const Map<String, int> _fontEnums = {
  'Thin': 100, 'ExtraLight': 200, 'Light': 300, 'Normal': 400, //
  'Medium': 500, 'DemiBold': 600, 'Bold': 700, 'ExtraBold': 800, 'Black': 900,
  'MixedCase': 0, 'AllUppercase': 1, 'AllLowercase': 2, 'SmallCaps': 3,
  'Capitalize': 4,
  'PreferDefaultHinting': 0, 'PreferNoHinting': 1,
  'PreferVerticalHinting': 2, 'PreferFullHinting': 3,
};

const Map<String, int> _itemEnums = {
  'TopLeft': 0, 'Top': 1, 'TopRight': 2, 'Left': 3, 'Center': 4, //
  'Right': 5, 'BottomLeft': 6, 'Bottom': 7, 'BottomRight': 8,
};

const Map<String, int> _flickEnums = {
  'StopAtBounds': 0, 'DragOverBounds': 1, 'OvershootBounds': 2, //
  'DragAndOvershootBounds': 3, 'AutoFlickDirection': 0,
  'HorizontalFlick': 1, 'VerticalFlick': 2, 'HorizontalAndVerticalFlick': 3,
  'AutoFlickIfNeeded': 12, 'FollowBoundsBehavior': 1,
  'Horizontal': 1, 'Vertical': 2, 'NoSnap': 0, 'SnapToItem': 1,
  'SnapOneItem': 2, 'NoHighlightRange': 0, 'ApplyRange': 1,
  'StrictlyEnforceRange': 2, 'Beginning': 0, 'Center': 1, 'End': 2,
  'Visible': 3, 'Contain': 4, 'SnapPosition': 5, 'TopToBottom': 0,
  'BottomToTop': 1, 'LeftToRight': 0, 'RightToLeft': 1,
};

/// Takes any handler and any property it is given and does nothing with
/// them: `Keys.onPressed`, `Accessible.name`. A document that names one still
/// loads; the bar takes no keyboard to send it.
class _Ignored extends DynamicObject implements HandlerSink {
  _Ignored(super.engine);

  @override
  void addHandler(String signalName, void Function(List<Object?> args) run) {}

  @override
  bool setMember(String name, Object? value) => true;
}

/// `TextMetrics` and `FontMetrics`: how large a string would be drawn.
class _TextMetrics extends QmlObject {
  _TextMetrics(super.engine) {
    text = define('text', '', kind: PropKind.string);
    font = QuickFont(engine);
    define('font', font, kind: PropKind.object, readOnly: true);
    define('elide', 3, kind: PropKind.integer);
    define('elideWidth', 0.0, kind: PropKind.real);
    for (final name in const [
      'width', 'height', 'advanceWidth', 'ascent', 'descent', 'lineSpacing', //
      'averageCharacterWidth',
    ]) {
      define(name, 0.0, kind: PropKind.real, readOnly: true);
    }
    define('elidedText', '', kind: PropKind.string, readOnly: true);
    define('boundingRect', QValue.rect(0, 0, 0, 0), readOnly: true);
    define('tightBoundingRect', QValue.rect(0, 0, 0, 0), readOnly: true);
    _reaction = Reaction(engine, () {
      if (isDestroyed) return;
      final style = font.style(QuickSettings.of(engine), const Color(0xff000000));
      final content = text.text;
      final painter = TextPainter(
          text: TextSpan(text: content.isEmpty ? 'x' : content, style: style),
          textDirection: TextDirection.ltr)
        ..layout();
      final w = content.isEmpty ? 0.0 : painter.width;
      final ascent =
          painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      props['width']!.store(w);
      props['advanceWidth']!.store(w);
      props['height']!.store(painter.height);
      props['lineSpacing']!.store(painter.height);
      props['ascent']!.store(ascent);
      props['descent']!.store(painter.height - ascent);
      props['averageCharacterWidth']!
          .store(content.isEmpty ? painter.width : w / content.length);
      props['elidedText']!.store(content);
      props['boundingRect']!.store(QValue.rect(0, 0, w, painter.height));
      props['tightBoundingRect']!.store(QValue.rect(0, 0, w, painter.height));
      painter.dispose();
    })
      ..start();
  }

  late final Prop text;
  late final QuickFont font;
  late final Reaction _reaction;

  @override
  void onDestroy() {
    _reaction.dispose();
    font.destroy();
  }
}

/// `FontLoader`: a font file's family, for `font.family: loader.name`. The
/// file is loaded into Flutter's font collection under its own name.
class _FontLoader extends QmlObject {
  _FontLoader(super.engine) {
    source = define('source', '', kind: PropKind.url, onChanged: _load);
    name = define('name', '', kind: PropKind.string);
    status = define('status', 0, kind: PropKind.integer, readOnly: true);
    font = define('font', <String, Object?>{'family': ''}, readOnly: true);
  }

  late final Prop source, name, status, font;

  @override
  void componentComplete() {
    super.componentComplete();
    _load();
  }

  void _load() {
    if (!isComplete) return;
    final url = source.peek as String;
    if (url.isEmpty) return;
    final file = url.substring(url.lastIndexOf('/') + 1);
    final family = 'moonqml:${file.replaceAll(RegExp(r'\.[^.]*$'), '')}';
    status.store(2);
    ImageStore.of(engine).readBytes(url).then((bytes) async {
      if (isDestroyed || engine.isDisposed) return;
      if (bytes == null) {
        engine.batch(() => status.store(3));
        return;
      }
      final loader = FontLoader(family)
        ..addFont(Future.value(bytes.buffer.asByteData()));
      await loader.load();
      if (isDestroyed || engine.isDisposed) return;
      engine.batch(() {
        name.store(family);
        font.store(<String, Object?>{'family': family});
        status.store(1);
      });
    });
  }
}

/// `SystemPalette`: the colours around the view, as far as it knows them.
class _SystemPalette extends QmlObject {
  _SystemPalette(super.engine) {
    define('colorGroup', 0, kind: PropKind.integer);
    final settings = QuickSettings.of(engine);
    void colour(String name, Object? Function() compute) {
      final p = define(name, QColor.black, kind: PropKind.color, readOnly: true);
      p.bind(Binding(p, compute));
    }

    QColor text() => settings.textColor.value as QColor;
    QColor base() =>
        text().hsv.$3 > 0.5 ? const QColor(0.12, 0.12, 0.12) : QColor.white;
    for (final name in const [
      'windowText', 'text', 'buttonText', 'brightText', 'highlightedText', //
      'placeholderText',
    ]) {
      colour(name, text);
    }
    for (final name in const [
      'window', 'base', 'button', 'alternateBase', 'toolTipBase', 'light', //
      'midlight', 'mid', 'dark', 'shadow',
    ]) {
      colour(name, base);
    }
    colour('highlight', () => const QColor(0.2, 0.45, 0.85));
    colour('accent', () => const QColor(0.2, 0.45, 0.85));
  }
}

QmlTypeInfo _type<T extends QmlObject>(String name, T Function(QmlEngine) create,
        {Map<String, int> enums = const {},
        bool defaultIsComponent = false,
        QmlObject Function(QmlEngine, QmlObject)? attached}) =>
    QmlTypeInfo(name,
        create: create,
        enums: enums,
        isInstance: (v) => v is T,
        defaultIsComponent: defaultIsComponent,
        attached: attached);

QmlTypeInfo _ignoredAttached(String name, [Map<String, int> enums = const {}]) =>
    QmlTypeInfo(name,
        enums: enums,
        create: _Ignored.new,
        attached: (engine, target) => _Ignored(engine));

void registerQtQuick(QmlEngine engine) {
  engine.placeholderFactory = QuickItem.new;

  final quick = <QmlTypeInfo>[
    _type<QuickItem>('Item', QuickItem.new, enums: _itemEnums),
    _type<QuickItem>('FocusScope', QuickItem.new, enums: _itemEnums),
    _type<QuickRectangle>('Rectangle', QuickRectangle.new),
    _type<QuickGradient>('Gradient', QuickGradient.new,
        enums: const {'Vertical': 2, 'Horizontal': 1}),
    _type<GradientStop>('GradientStop', GradientStop.new),
    _type<QuickText>('Text', QuickText.new, enums: _textEnums),
    _type<QuickImage>('Image', QuickImage.new, enums: {
      ..._status,
      ..._alignment,
      'Stretch': 0, 'PreserveAspectFit': 1, 'PreserveAspectCrop': 2, //
      'Tile': 3, 'TileVertically': 4, 'TileHorizontally': 5, 'Pad': 6,
    }),
    _type<QuickImage>('AnimatedImage', QuickImage.new, enums: _status),
    _type<QuickImage>('BorderImage', QuickImage.new, enums: _status),
    _type<MouseArea>('MouseArea', MouseArea.new),
    _type<HoverHandler>('HoverHandler', HoverHandler.new),
    _type<TapHandler>('TapHandler', TapHandler.new, enums: const {
      'DragThreshold': 0, 'WithinBounds': 1, 'ReleaseWithinBounds': 2, //
      'DragWithinBounds': 3, 'NotExclusive': 0, 'SingleTap': 1, 'DoubleTap': 2,
    }),
    _type<WheelHandler>('WheelHandler', WheelHandler.new),
    _type<QuickRow>('Row', QuickRow.new),
    _type<QuickColumn>('Column', QuickColumn.new),
    _type<QuickGrid>('Grid', QuickGrid.new, enums: {
      ..._alignment,
      'LeftToRight': 0, 'TopToBottom': 1, //
    }),
    _type<QuickFlow>('Flow', QuickFlow.new,
        enums: const {'LeftToRight': 0, 'TopToBottom': 1}),
    _type<Repeater>('Repeater', Repeater.new, defaultIsComponent: true),
    _type<Loader>('Loader', Loader.new, enums: _status),
    _type<Flickable>('Flickable', Flickable.new, enums: _flickEnums),
    _type<ListView>('ListView', ListView.new, enums: _flickEnums),
    // Animations
    QmlTypeInfo('Animation', enums: const {'Infinite': -1}),
    QmlTypeInfo('Easing', enums: kEasingEnums),
    QmlTypeInfo('Font', enums: _fontEnums),
    _type<PropertyAnimation>('PropertyAnimation', PropertyAnimation.new),
    _type<PropertyAnimation>('NumberAnimation', PropertyAnimation.new),
    _type<PropertyAnimation>('SmoothedAnimation', PropertyAnimation.new,
        enums: const {'Eased': 0, 'Immediate': 1, 'Sync': 2}),
    _type<PropertyAnimation>('SpringAnimation', PropertyAnimation.new),
    _type<PropertyAnimation>('RotationAnimation',
        (e) => PropertyAnimation(e, defaultProperties: 'rotation'),
        enums: const {
          'Numerical': 0, 'Shortest': 1, 'Clockwise': 2, 'Counterclockwise': 3, //
        }),
    _type<PropertyAnimation>(
        'ColorAnimation', (e) => PropertyAnimation(e, defaultProperties: 'color')),
    _type<PropertyAnimation>('OpacityAnimator',
        (e) => PropertyAnimation(e, defaultProperties: 'opacity')),
    _type<PropertyAnimation>(
        'ScaleAnimator', (e) => PropertyAnimation(e, defaultProperties: 'scale')),
    _type<PropertyAnimation>('RotationAnimator',
        (e) => PropertyAnimation(e, defaultProperties: 'rotation')),
    _type<PropertyAnimation>(
        'XAnimator', (e) => PropertyAnimation(e, defaultProperties: 'x')),
    _type<PropertyAnimation>(
        'YAnimator', (e) => PropertyAnimation(e, defaultProperties: 'y')),
    _type<AnimationGroup>('SequentialAnimation',
        (e) => AnimationGroup(e, sequential: true)),
    _type<AnimationGroup>(
        'ParallelAnimation', (e) => AnimationGroup(e, sequential: false)),
    _type<PauseAnimation>('PauseAnimation', PauseAnimation.new),
    _type<ScriptAction>('ScriptAction', ScriptAction.new),
    _type<PropertyAction>('PropertyAction', PropertyAction.new),
    _type<Behavior>('Behavior', Behavior.new),
    _type<QuickState>('State', QuickState.new),
    _type<PropertyChanges>('PropertyChanges', PropertyChanges.new),
    _type<Transition>('Transition', Transition.new),
    // Odds and ends
    _type<_TextMetrics>('TextMetrics', _TextMetrics.new),
    _type<_TextMetrics>('FontMetrics', _TextMetrics.new),
    _type<_FontLoader>('FontLoader', _FontLoader.new, enums: _status),
    _type<_SystemPalette>('SystemPalette', _SystemPalette.new,
        enums: const {'Active': 0, 'Disabled': 1, 'Inactive': 2}),
    _ignoredAttached('Keys', const {'BeforeItem': 0, 'AfterItem': 1}),
    _ignoredAttached('KeyNavigation'),
    _ignoredAttached('Accessible'),
    _ignoredAttached('LayoutMirroring'),
    _ignoredAttached('Drag'),
    _ignoredAttached('Shortcut'),
    _ignoredAttached('DropArea'),
    _ignoredAttached('ToolTip'),
    _ignoredAttached('ScrollBar', const {'AsNeeded': 0, 'AlwaysOff': 1, 'AlwaysOn': 2}),
  ];
  engine.registerTypes('QtQuick', quick);

  engine.registerTypes('QtQuick.Layouts', [
    layoutType,
    QmlTypeInfo('RowLayout',
        create: (e) => LinearLayout(e, horizontal: true),
        isInstance: (v) => v is LinearLayout && v.horizontal),
    QmlTypeInfo('ColumnLayout',
        create: (e) => LinearLayout(e, horizontal: false),
        isInstance: (v) => v is LinearLayout && !v.horizontal),
    _type<GridLayout>('GridLayout', GridLayout.new,
        enums: const {'LeftToRight': 0, 'TopToBottom': 1}),
    _type<StackLayout>('StackLayout', StackLayout.new),
  ]);

  // The few controls that are an item with a default: a label is text, a
  // scroll view a flickable.
  engine.registerTypes('QtQuick.Controls', [
    _type<QuickText>('Label', QuickText.new, enums: _textEnums),
    _type<Flickable>('ScrollView', Flickable.new, enums: _flickEnums),
    _type<QuickButton>('Button', QuickButton.new),
    _type<QuickButton>('ToolButton', (e) => QuickButton(e)..flat.store(true)),
    _type<QuickButton>('RoundButton', QuickButton.new),
    _type<QuickToggle>('Switch', (e) => QuickToggle(e, isSwitch: true)),
    _type<QuickToggle>('CheckBox', (e) => QuickToggle(e, isSwitch: false)),
    _type<QuickSlider>('Slider', QuickSlider.new, enums: const {
      'NoSnap': 0, 'SnapAlways': 1, 'SnapOnRelease': 2, //
    }),
    _type<QuickProgressBar>('ProgressBar', QuickProgressBar.new),
    _type<QuickItem>('Control', QuickItem.new),
    _type<QuickItem>('Pane', QuickItem.new),
    _ignoredAttached('ToolTip'),
    _ignoredAttached('ScrollBar',
        const {'AsNeeded': 0, 'AlwaysOff': 1, 'AlwaysOn': 2}),
  ]);

  engine.registerTypes('QtQuick.Window', [
    QmlTypeInfo('Screen',
        attached: (engine, target) => _screenInfo(engine),
        singleton: _screenInfo),
  ]);
  for (final name in const ['QtQuick.Controls.Basic', 'QtQuick.Templates']) {
    engine.registerTypes(name, const []);
  }
}

/// `Screen.width` for a document that asks, where nothing has told the
/// engine which screen it is on: a common size, not a guess at this one.
QmlObject _screenInfo(QmlEngine engine) => QmlObject(engine)
  ..define('width', 1920, kind: PropKind.integer)
  ..define('height', 1080, kind: PropKind.integer)
  ..define('desktopAvailableWidth', 1920, kind: PropKind.integer)
  ..define('desktopAvailableHeight', 1080, kind: PropKind.integer)
  ..define('devicePixelRatio', 1.0, kind: PropKind.real)
  ..define('pixelDensity', 3.78, kind: PropKind.real)
  ..define('name', '', kind: PropKind.string)
  ..define('orientation', 2, kind: PropKind.integer)
  ..define('primaryOrientation', 2, kind: PropKind.integer);
