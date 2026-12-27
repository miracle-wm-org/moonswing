import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';

/// An engine over files held in memory, and the messages it has had to say.
class QmlHarness {
  QmlHarness([Map<String, String> files = const {}])
      : files = Map.of(files) {
    engine = createQmlEngine(
        fileSystem: MemoryFileSystem(this.files),
        onMessage: (m) => messages.add(m.toString()));
    QuickSettings.of(engine).fontFamily.store('Ahem');
  }

  final Map<String, String> files;
  late final QmlEngine engine;
  final List<String> messages = [];
  QmlObject? root;

  QmlComponent component(String source, {String path = '/app/Main.qml'}) {
    files[path] = source;
    return engine.loadComponent(path)!;
  }

  /// Pumps [source] in a box of [size], top-left aligned.
  Future<QmlObject> pump(WidgetTester tester, String source,
      {Size size = const Size(400, 300),
      bool widthFromParent = true,
      bool heightFromParent = true}) async {
    final c = component(source);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Align(
            alignment: Alignment.topLeft,
            child: QmlView(
              key: ValueKey(c),
              component: c,
              widthFromParent: widthFromParent,
              heightFromParent: heightFromParent,
              onCreated: (r) => root = r,
            ),
          ),
        ),
      ),
    ));
    expect(root, isNotNull, reason: messages.join('\n'));
    return root!;
  }

  /// The object with this id in the root's document.
  QmlObject id(String name) => root!.context!.ids[name]!;
}

double n(QmlObject o, String name) => toDouble(o.getMember(name));

Rect geometry(QmlObject o) =>
    Rect.fromLTWH(n(o, 'x'), n(o, 'y'), n(o, 'width'), n(o, 'height'));
