/// A QML engine in Dart.
///
/// Reads QML documents, runs their JavaScript bindings, and draws QtQuick
/// items in a Flutter view. A host makes one [QmlEngine] with
/// [createQmlEngine], registers what is its own to answer (see
/// `QmlEngine.registerTypes`), loads a component and shows it in a
/// [QmlView].
library;

import 'src/engine/engine.dart';
import 'src/quick/register.dart';
import 'src/quickshell/register.dart';

export 'src/engine/core.dart'
    show
        Binding,
        Prop,
        PropKind,
        QmlContext,
        QmlModule,
        QmlObject,
        QmlSignal,
        QmlTypeInfo,
        Reaction,
        untracked;
export 'src/engine/creator.dart' show DynamicObject, QmlComponent;
export 'src/engine/engine.dart'
    show IoFileSystem, MemoryFileSystem, QmlEngine, QmlFileSystem, QmlMessage;
export 'src/engine/qtqml.dart' show ListModel, ModelRows;
export 'src/engine/value_types.dart' show QColor, QValue;
export 'src/js/values.dart'
    show JsError, JsFunction, JsHost, NativeFunction, toBool, toDouble, toInt, toStr, undefined;
export 'src/qml/document.dart' show QmlSyntaxError;
export 'src/quick/item.dart' show QuickItem, QuickScene, QuickSettings;
export 'src/quick/view.dart' show QmlInstance, QmlSceneView, QmlView, sceneFor;
export 'src/quick/visual.dart' show ImageStore, LoadedImage;
export 'src/quickshell/core.dart' show ShellScreen, ShellScreens, ProxyWindow;
export 'src/quickshell/io.dart' show ProcessRunner, ProcessStarter;
export 'src/quickshell/register.dart' show InertObject;

/// An engine with QtQuick, QtQuick.Layouts and the Quickshell modules
/// registered.
QmlEngine createQmlEngine({
  QmlFileSystem? fileSystem,
  void Function(QmlMessage message)? onMessage,
}) {
  final engine = QmlEngine(fileSystem: fileSystem, onMessage: onMessage);
  registerQtQuick(engine);
  registerQuickshell(engine);
  return engine;
}
