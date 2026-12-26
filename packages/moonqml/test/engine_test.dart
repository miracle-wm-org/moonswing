import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/src/engine/core.dart';
import 'package:moonqml/src/engine/engine.dart';
import 'package:moonqml/src/engine/value_types.dart';
import 'package:moonqml/src/js/values.dart';

class Harness {
  Harness([Map<String, String> files = const {}])
      : engine = QmlEngine(fileSystem: MemoryFileSystem(Map.of(files))) {
    engine.onMessage = (m) => messages.add(m.toString());
  }

  final QmlEngine engine;
  final List<String> messages = [];

  QmlObject create(String source, {String path = '/app/main.qml'}) {
    final object = engine.componentFromSource(source, path: path).create();
    expect(object, isNotNull, reason: messages.join('\n'));
    return object!;
  }

  QmlObject load(String path) => engine.loadComponent(path)!.create()!;
}

Object? get(QmlObject o, String name) => o.getMember(name);

void main() {
  test('properties, bindings and dependency tracking', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      QtObject {
        id: root
        property int a: 2
        property int b: a * 10
        property string label: "n=" + (b + 1)
        property var list: [a, b]
        property bool big: b > 50
        readonly property real half: b / 2
      }''');
    expect(get(o, 'b'), 20);
    expect(get(o, 'label'), 'n=21');
    expect(get(o, 'big'), false);
    o.setMember('a', 7);
    expect(get(o, 'b'), 70);
    expect(get(o, 'label'), 'n=71');
    expect(get(o, 'list'), [7, 70]);
    expect(get(o, 'big'), true);
    expect(get(o, 'half'), 35.0);
    // An assignment replaces the binding.
    o.setMember('b', 5);
    o.setMember('a', 1);
    expect(get(o, 'b'), 5);
    expect(() => o.prop('half')!.write(1), throwsA(isA<JsError>()));
    expect(h.messages, isEmpty);
  });

  test('functions, signals and handlers', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      QtObject {
        id: root
        property int count: 0
        property string log: ""
        property int doubled: twice(count)
        signal poked(int amount, string who)
        function twice(n) { return n * 2 }
        function poke() { poked(3, "me") }
        onPoked: (amount, who) => { count += amount; log += who }
        onCountChanged: log += "c" + count
        Component.onCompleted: log += "done;"
      }''');
    expect(get(o, 'log'), 'done;');
    o.callMember('poke', []);
    expect(get(o, 'count'), 3);
    expect(get(o, 'doubled'), 6);
    expect(get(o, 'log'), 'done;c3me');
    (get(o, 'poked') as JsFunction).call(null, [1, 'x']);
    expect(get(o, 'count'), 4);
    expect(h.messages, isEmpty);
  });

  test('handler parameters are in scope by name', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      QtObject {
        property var seen
        signal sent(var payload)
        onSent: seen = payload.x
      }''');
    (get(o, 'sent') as JsFunction).call(null, [{'x': 9}]);
    expect(get(o, 'seen'), 9);
  });

  test('ids, children, grouped scope and Connections', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      QtObject {
        id: root
        property int hits: 0
        property QtObject inner: QtObject {
          id: child
          property int value: root.hits + 1
          signal ping()
        }
        property var conn: Connections {
          target: child
          function onPing() { root.hits += 10 }
          function onValueChanged() { root.hits += 0 }
        }
      }''');
    final child = get(o, 'inner') as QmlObject;
    expect(get(child, 'value'), 1);
    (get(child, 'ping') as JsFunction).call(null, []);
    expect(get(o, 'hits'), 10);
    expect(get(child, 'value'), 11);
    expect(h.messages, isEmpty);
  });

  test('components from files, aliases, required and default properties', () {
    final h = Harness({
      '/app/Counter.qml': '''
        import QtQml
        QtObject {
          id: self
          required property string name
          property int start: 1
          property alias total: store.sum
          default property list<QtObject> items
          property QtObject store: QtObject { id: store; property int sum: self.start + self.items.length }
          function describe() { return name + ":" + total }
        }''',
      '/app/main.qml': '''
        import QtQml
        QtObject {
          property Counter counter: Counter {
            name: "c"
            start: 40
            QtObject {}
            QtObject {}
          }
          property string text: counter.describe()
          property int viaAlias: counter.total
        }''',
    });
    final o = h.load('/app/main.qml');
    expect(get(o, 'text'), 'c:42');
    expect(get(o, 'viaAlias'), 42);
    final counter = get(o, 'counter') as QmlObject;
    counter.setMember('total', 5);
    expect(get(o, 'viaAlias'), 5);
    expect(counter.typeName, 'Counter');
    expect(h.messages, isEmpty);
  });

  test('singletons, directory imports and JavaScript imports', () {
    final h = Harness({
      '/app/Theme.qml': '''
        pragma Singleton
        import QtQml
        QtObject {
          property color accent: "#ff0000"
          property int size: 12
          function scaled(n) { return n * size }
        }''',
      '/app/lib/util.js': '''
        .pragma library
        var base = 10
        function add(a, b) { return a + b + base }
      ''',
      '/app/widgets/Badge.qml': '''
        import QtQml
        import ".."
        QtObject { property int w: Theme.scaled(2) }''',
      '/app/main.qml': '''
        import QtQml
        import "widgets"
        import "lib/util.js" as Util
        import "widgets" as W
        QtObject {
          property color c: Theme.accent
          property int n: Util.add(1, 2)
          property Badge badge: Badge {}
          property var other: W.Badge {}
        }''',
    });
    final o = h.load('/app/main.qml');
    expect(get(o, 'c'), const QColor(1, 0, 0));
    expect(toStr(get(o, 'c')), '#ff0000');
    expect(get(o, 'n'), 13);
    expect(get(get(o, 'badge') as QmlObject, 'w'), 24);
    expect(get(get(o, 'other') as QmlObject, 'w'), 24);
    // One instance, so a change reaches every user.
    final theme = h.engine.singletonFor(h.engine.document('/app/Theme.qml')!)!;
    theme.setMember('size', 1);
    expect(get(get(o, 'badge') as QmlObject, 'w'), 2);
    expect(h.messages, isEmpty);
  });

  test('qs imports start at the directory holding shell.qml', () {
    final h = Harness({
      '/cfg/shell.qml': 'import QtQml\nQtObject {}',
      '/cfg/services/Clock.qml':
          'pragma Singleton\nimport QtQml\nQtObject { property int t: 5 }',
      '/cfg/modules/bar/Label.qml': '''
        import QtQml
        import qs.services
        QtObject { property int v: Clock.t }''',
    });
    expect(get(h.load('/cfg/modules/bar/Label.qml'), 'v'), 5);
  });

  test('inline components, enums and Component elements', () {
    final h = Harness({
      '/app/Main.qml': '''
      import QtQml
      QtObject {
        id: root
        enum Mode { Off, On = 5, Auto }
        component Pair: QtObject { property int a: 1; property int b: a + 1 }
        property Pair pair: Pair { a: 10 }
        property int mode: Main.Auto
        property int viaName: Main.Mode.On
        property Component maker: Component {
          QtObject { property int made: root.pair.b * 2 }
        }
        property var dynamic: maker.createObject(root, { })
        property var given: maker.createObject(root, { made: 1 })
      }''',
    });
    final o = h.load('/app/Main.qml');
    expect(get(o, 'mode'), 6);
    expect(get(o, 'viaName'), 5);
    expect(get(get(o, 'pair') as QmlObject, 'b'), 11);
    expect(get(get(o, 'dynamic') as QmlObject, 'made'), 22);
    expect(get(get(o, 'given') as QmlObject, 'made'), 1);
    expect(h.messages, isEmpty);
  });

  test('Timer fires, repeats and stops', () {
    fakeAsync((async) {
      final h = Harness();
      final o = h.create('''
        import QtQml
        QtObject {
          id: root
          property int ticks: 0
          property Timer timer: Timer {
            interval: 100; running: true; repeat: true
            onTriggered: { root.ticks++; if (root.ticks == 3) stop() }
          }
          property Timer once: Timer {
            interval: 50; triggeredOnStart: true
            onTriggered: root.ticks += 100
          }
        }''');
      expect(get(o, 'ticks'), 0);
      async.elapse(const Duration(milliseconds: 250));
      expect(get(o, 'ticks'), 2);
      async.elapse(const Duration(seconds: 1));
      expect(get(o, 'ticks'), 3);
      (get(o, 'once') as QmlObject).callMember('start', []);
      expect(get(o, 'ticks'), 103);
      async.elapse(const Duration(seconds: 1));
      expect(get(o, 'ticks'), 203);
      expect(get(get(o, 'once') as QmlObject, 'running'), false);
      o.destroy();
      h.engine.dispose();
    });
  });

  test('ListModel and Instantiator keep one object per row', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      import QtQml.Models
      QtObject {
        id: root
        property string names: ""
        property ListModel rows: ListModel {
          id: rows
          ListElement { name: "a"; cost: 1 }
          ListElement { name: "b"; cost: 2 }
        }
        property Instantiator maker: Instantiator {
          model: rows
          QtObject {
            required property string name
            required property int index
            property string tag: index + name
          }
          onObjectAdded: (index, object) => root.names += object.tag
        }
      }''');
    final maker = get(o, 'maker') as QmlObject;
    expect(get(maker, 'count'), 2);
    expect(get(o, 'names'), '0a1b');
    (get(o, 'rows') as QmlObject).callMember('append', [
      {'name': 'c', 'cost': 3},
    ]);
    expect(get(maker, 'count'), 3);
    expect(get(o, 'names'), '0a1b2c');
    expect(get(get(o, 'rows') as QmlObject, 'count'), 3);
    (get(o, 'rows') as QmlObject).callMember('remove', [0]);
    expect(get(maker, 'count'), 2);
    expect(get(maker.callMember('objectAt', [0]) as QmlObject, 'tag'), '0b');
    expect(h.messages, isEmpty);
  });

  test('errors are reported with their file and line, and cost one binding',
      () {
    final h = Harness();
    final o = h.create('''import QtQml
QtObject {
  property int ok: 4
  property int bad: nothing.here
  property int alsoOk: ok + 1
  nope: 3
  property Missing thing: Missing { whatever: 1 }
}''');
    expect(get(o, 'alsoOk'), 5);
    expect(h.messages.join('\n'), contains('/app/main.qml:4: ReferenceError'));
    expect(h.messages.join('\n'), contains('non-existent property "nope"'));
    expect(h.messages.join('\n'), contains('Missing is not a type'));
  });

  test('a binding loop is named, not followed', () {
    final h = Harness();
    h.create('''
      import QtQml
      QtObject {
        property int a: b + 1
        property int b: a + 1
      }''');
    expect(h.messages.join('\n'), contains('Binding loop'));
  });

  test('a syntax error names the line', () {
    final h = Harness();
    expect(
        () => h.engine.componentFromSource('import QtQml\nQtObject {\n  a b c\n}'),
        throwsA(predicate((e) => '$e'.contains(':3:'))));
  });

  test('Qt helpers', () {
    final h = Harness();
    final o = h.create('''
      import QtQml
      QtObject {
        property color c: Qt.rgba(1, 0.5, 0, 0.5)
        property color d: Qt.darker("#808080", 2)
        property string t: Qt.formatDateTime(new Date(2026, 11, 25, 9, 5), "hh:mm ap")
        property int align: Qt.AlignHCenter | Qt.AlignVCenter
        property var bound
        property int n: 1
        Component.onCompleted: bound = Qt.binding(function() { return n * 3 })
      }''');
    expect(toStr(get(o, 'c')), '#80ff8000');
    expect(toStr(get(o, 'd')), '#404040');
    expect(get(o, 't'), '09:05 am');
    expect(get(o, 'align'), 0x84);
    o.setMember('n', 4);
    expect(get(o, 'bound'), 12);
    expect(h.messages, isEmpty);
  });
}
