# moonqml

A QML engine in Dart. It reads QML documents, runs their JavaScript bindings,
and draws QtQuick and Quickshell types in a Flutter view — with no Qt, no
JavaScript engine and no native code behind it.

Moonswing uses it for bar modules written in QML. Nothing in it knows about
Moonswing: a host makes an engine, says what is its own to answer, and shows
a component.

```dart
import 'package:moonqml/moonqml.dart';

final engine = createQmlEngine(
  onMessage: (message) => debugPrint('qml: $message'),
);
final component = engine.loadComponent('/home/me/Clock.qml');

// In a widget tree:
QmlView(component: component!)
```

```qml
// Clock.qml
import QtQuick
import Quickshell

Text {
  text: Qt.formatDateTime(clock.date, "hh:mm")
  SystemClock { id: clock; precision: SystemClock.Minutes }
}
```

## What it understands

- **The language**: imports (modules, directories, `.js` files, `qs.`),
  `pragma Singleton`, properties (`default`, `required`, `readonly`, `alias`),
  signals and handlers, functions, enums, inline components, grouped and
  attached properties, `Type on property`, and bindings that re-evaluate when
  what they read changes.
- **JavaScript**: ES2020 expressions and statements — closures, destructuring,
  spread, optional chaining, template literals, regular expressions — and the
  standard library a binding uses (`String`, `Array`, `Math`, `JSON`, `Date`,
  `Map`, `Set`, `RegExp`), plus `Qt.*`. No classes, `async` or generators.
- **QtQuick**: `Item`, `Rectangle`, `Text`, `Image`, `MouseArea` and the
  pointer handlers, anchors, `Row`/`Column`/`Grid`/`Flow`, `Repeater`,
  `Loader`, `ListView`, `Flickable`, animations, `Behavior`, states, `Timer`,
  `Connections`, `ListModel`.
- **QtQuick.Layouts**: `RowLayout`, `ColumnLayout`, `GridLayout`,
  `StackLayout` and the `Layout` attached properties.
- **QtQuick.Controls**: `Label`, `Button`, `Slider`, `Switch`, `CheckBox`,
  `ProgressBar`, each taking a `background` and `contentItem` of the
  document's own.
- **Quickshell**: `Scope`, `Variants`, `PanelWindow` (as an item in the
  host's view), `SystemClock`, the `Quickshell` singleton; `Process`,
  `StdioCollector`, `SplitParser` and `FileView` from `Quickshell.Io`;
  `IconImage` and the wrappers from `Quickshell.Widgets`.

A type it does not have is drawn as an empty item and named once, so one
unknown element costs itself and not the document around it.

## What a host answers

| Seam | For |
|------|-----|
| `QmlEngine.registerTypes(uri, types)` | Types and singletons of the host's own: a theme, a service |
| `ImageStore.of(engine).put(url, image)` | A picture the host made itself: an icon that came as pixels |
| `QuickSettings.of(engine)` | The colour and font of `Text` that names none; where an icon name's file is |
| `ProcessRunner.of(engine)` | How a `Process` starts a program, and in what environment |
| `ShellScreens.of(engine)` | The monitors `Quickshell.screens` lists |
| `QmlView(inherited: …)` | Names in scope for every document under one view |
| `QmlFileSystem` | Where documents are read from — the disk, or a test's memory |

## Layout of `lib/src/`

| Directory | Responsibility |
|-----------|----------------|
| `js/` | The JavaScript lexer, parser, evaluator and standard library. Flutter-free |
| `qml/` | The QML document parser. Flutter-free |
| `engine/` | Reactive properties and bindings, objects, signals, contexts, type resolution, instantiation, QtQml's own types, the `Qt` object |
| `quick/` | QtQuick: items, anchors, layout, text, images, pointer input, animations, and the Flutter view |
| `quickshell/` | The Quickshell modules |

```sh
flutter test
```
