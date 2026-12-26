import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';

import 'harness.dart';

void main() {
  testWidgets('an item is as large as it says, and the view as large as it',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { width: 120; height: 40; color: "red"
        Rectangle { id: inner; x: 10; y: 5; width: parent.width - 20; height: 10 }
      }''');
    expect(geometry(root), const Rect.fromLTWH(0, 0, 120, 40));
    expect(geometry(h.id('inner')), const Rect.fromLTWH(10, 5, 100, 10));
    expect(tester.getSize(find.byType(QmlView)), const Size(120, 40));
    root.setMember('width', 200);
    await tester.pump();
    expect(n(h.id('inner'), 'width'), 180);
    expect(tester.getSize(find.byType(QmlView)), const Size(200, 40));
    expect(h.messages, isEmpty);
  });

  testWidgets('anchors place and size an item against its parent and siblings',
      (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      Item { width: 200; height: 100
        Rectangle { id: fill; anchors.fill: parent; anchors.margins: 10; anchors.leftMargin: 20 }
        Rectangle { id: centred; width: 40; height: 20; anchors.centerIn: parent }
        Rectangle { id: right; width: 30; height: 30
          anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 5 } }
        Rectangle { id: between; height: 10
          anchors.left: centred.right; anchors.right: right.left; anchors.top: centred.bottom }
      }''');
    expect(geometry(h.id('fill')), const Rect.fromLTWH(20, 10, 170, 80));
    expect(geometry(h.id('centred')), const Rect.fromLTWH(80, 40, 40, 20));
    expect(geometry(h.id('right')), const Rect.fromLTWH(165, 35, 30, 30));
    expect(geometry(h.id('between')), const Rect.fromLTWH(120, 60, 45, 10));
    h.root!.setMember('width', 300);
    await tester.pump();
    expect(geometry(h.id('fill')), const Rect.fromLTWH(20, 10, 270, 80));
    expect(geometry(h.id('right')), const Rect.fromLTWH(265, 35, 30, 30));
    expect(h.messages, isEmpty);
  });

  testWidgets('the root sees how much room the host gave it', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { width: 50; height: parent.height }''',
        size: const Size(400, 32), widthFromParent: false);
    expect(geometry(root), const Rect.fromLTWH(0, 0, 50, 32));
    expect(tester.getSize(find.byType(QmlView)), const Size(50, 32));
  });

  testWidgets('text measures itself and follows its string', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Text { text: "abcd"; font.pixelSize: 10 }''');
    // Ahem draws every glyph as a square of the font's size.
    expect(n(root, 'implicitWidth'), 40);
    expect(n(root, 'implicitHeight'), 10);
    expect(n(root, 'width'), 40);
    root.setMember('text', 'ab');
    await tester.pump();
    expect(n(root, 'width'), 20);
    expect(tester.getSize(find.byType(QmlView)), const Size(20, 10));
    root.setMember('width', 100);
    root.setMember('text', 'abcdef');
    await tester.pump();
    expect(n(root, 'width'), 100);
    expect(n(root, 'contentWidth'), closeTo(60, 0.01));
  });

  testWidgets('text wraps and elides inside an explicit width', (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      Item { width: 200; height: 200
        Text { id: wrapped; width: 50; text: "aaaa bbbb cccc"; font.pixelSize: 10; wrapMode: Text.WordWrap }
        Text { id: elided; width: 50; text: "aaaaaaaaaaaa"; font.pixelSize: 10; elide: Text.ElideRight }
      }''');
    expect(n(h.id('wrapped'), 'lineCount'), 3);
    expect(n(h.id('wrapped'), 'implicitHeight'), 30);
    expect(h.id('elided').getMember('truncated'), true);
    expect(n(h.id('elided'), 'contentWidth'), lessThanOrEqualTo(50));
  });

  testWidgets('Row and Column place what is shown, and are sized by it',
      (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      Item { width: 300; height: 300
        Row { id: row; spacing: 4
          Rectangle { width: 10; height: 20 }
          Rectangle { id: hidden; width: 10; height: 50; visible: false }
          Rectangle { id: last; width: 30; height: 10 }
        }
        Column { id: column; y: 100; spacing: 2; padding: 3
          Rectangle { width: 10; height: 20 }
          Rectangle { id: second; width: 40; height: 5 }
        }
      }''');
    expect(n(h.id('row'), 'width'), 44);
    expect(n(h.id('row'), 'height'), 20);
    expect(n(h.id('last'), 'x'), 14);
    h.id('hidden').setMember('visible', true);
    await tester.pump();
    expect(n(h.id('row'), 'width'), 58);
    expect(n(h.id('row'), 'height'), 50);
    expect(n(h.id('last'), 'x'), 28);
    expect(n(h.id('column'), 'width'), 46);
    expect(n(h.id('column'), 'height'), 33);
    expect(n(h.id('second'), 'y'), 25);
    expect(n(h.id('second'), 'x'), 3);
  });

  testWidgets('RowLayout gives the slack to what fills, and centres the rest',
      (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      import QtQuick.Layouts
      Item { width: 300; height: 50
        RowLayout { id: layout; anchors.fill: parent; spacing: 10
          Rectangle { id: fixed; width: 40; height: 20 }
          Text { id: label; text: "abc"; font.pixelSize: 10 }
          Item { id: spacer; Layout.fillWidth: true; Layout.fillHeight: true }
          Rectangle { id: end; Layout.preferredWidth: 30; Layout.preferredHeight: 30
            Layout.alignment: Qt.AlignBottom }
        }
      }''');
    expect(n(h.id('layout'), 'implicitWidth'), 40 + 30 + 0 + 30 + 30);
    expect(geometry(h.id('fixed')), const Rect.fromLTWH(0, 15, 40, 20));
    expect(geometry(h.id('label')), const Rect.fromLTWH(50, 20, 30, 10));
    expect(geometry(h.id('spacer')), const Rect.fromLTWH(90, 0, 170, 50));
    expect(geometry(h.id('end')), const Rect.fromLTWH(270, 20, 30, 30));
    h.id('fixed').setMember('visible', false);
    await tester.pump();
    expect(geometry(h.id('label')), const Rect.fromLTWH(0, 20, 30, 10));
    expect(geometry(h.id('spacer')), const Rect.fromLTWH(40, 0, 220, 50));
    expect(h.messages, isEmpty);
  });

  testWidgets('a layout with no size of its own is as large as its content',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      import QtQuick.Layouts
      ColumnLayout { spacing: 0
        Rectangle { implicitWidth: 60; implicitHeight: 10 }
        Rectangle { id: wide; Layout.fillWidth: true; implicitWidth: 20; implicitHeight: 10 }
      }''', widthFromParent: false, heightFromParent: false);
    expect(geometry(root), const Rect.fromLTWH(0, 0, 60, 20));
    expect(geometry(h.id('wide')), const Rect.fromLTWH(0, 10, 60, 10));
  });

  testWidgets('Repeater makes one delegate per row, in the repeater\'s place',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Row { id: row
        property var names: ["a", "bb"]
        Rectangle { width: 5; height: 5 }
        Repeater { id: rep; model: row.names
          Text { required property string modelData; required property int index
            text: modelData; font.pixelSize: 10 }
        }
        Rectangle { id: tail; width: 5; height: 5 }
      }''');
    expect(n(h.id('rep'), 'count'), 2);
    expect(n(root, 'width'), 5 + 10 + 20 + 5);
    expect(n(h.id('tail'), 'x'), 35);
    root.setMember('names', ['a', 'bb', 'ccc']);
    await tester.pump();
    expect(n(root, 'width'), 5 + 10 + 20 + 30 + 5);
    expect(n(h.id('tail'), 'x'), 65);
    final first = h.id('rep').callMember('itemAt', [0]) as QmlObject;
    root.setMember('names', ['a']);
    await tester.pump();
    // The row that stayed kept its delegate.
    expect(identical(h.id('rep').callMember('itemAt', [0]), first), isTrue);
    expect(n(root, 'width'), 20);
    expect(h.messages, isEmpty);
  });

  testWidgets('MouseArea hears hover, press, click and the wheel',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { id: root; width: 100; height: 40
        property string log: ""
        color: area.containsMouse ? "red" : "blue"
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onEntered: root.log += "in;"
          onExited: root.log += "out;"
          onPressed: (mouse) => root.log += "down" + mouse.button + ";"
          onClicked: mouse => { root.log += "click@" + mouse.x + ";" }
          onWheel: wheel => root.log += (wheel.angleDelta.y > 0 ? "up;" : "down;")
        }
      }''');
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(300, 200));
    await gesture.moveTo(const Offset(20, 10));
    await tester.pump();
    expect(root.getMember('log'), 'in;');
    expect(toStr(root.getMember('color')), '#ff0000');
    await gesture.down(const Offset(20, 10));
    await gesture.up();
    await tester.pump();
    expect(root.getMember('log'), 'in;down1;click@20;');
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(20, 10), scrollDelta: Offset(0, 53)));
    expect(root.getMember('log'), 'in;down1;click@20;down;');
    await gesture.moveTo(const Offset(300, 200));
    await tester.pump();
    expect(root.getMember('log'), endsWith('out;'));
    expect(toStr(root.getMember('color')), '#0000ff');
    expect(h.messages, isEmpty);
  });

  testWidgets('a press the scene takes is not also a tap around the view',
      (tester) async {
    final h = QmlHarness();
    final c = h.component('''
      import QtQuick
      Item { width: 100; height: 40
        property int clicks: 0
        MouseArea { x: 0; width: 50; height: 40; onClicked: parent.clicks++ }
      }''');
    var taps = 0;
    QmlObject? root;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: QmlView(component: c, onCreated: (r) => root = r),
        ),
      ),
    ));
    await tester.tapAt(const Offset(10, 10));
    expect(root!.getMember('clicks'), 1);
    expect(taps, 0);
    // Where no MouseArea is, the press is whoever's is around the view.
    await tester.tapAt(const Offset(80, 10));
    expect(root!.getMember('clicks'), 1);
    expect(taps, 1);
  });

  testWidgets('a press that travels is given up where the host drags the view',
      (tester) async {
    final h = QmlHarness();
    final c = h.component('''
      import QtQuick
      Item { id: root; width: 100; height: 40
        property string log: ""
        MouseArea { width: 50; height: 40
          onClicked: root.log += "click;"; onCanceled: root.log += "cancel;" }
        MouseArea { x: 50; width: 50; height: 40
          onPositionChanged: mouse => root.log = "at" + Math.round(mouse.x)
          onClicked: root.log += ";slid" }
      }''');
    final instance = QmlInstance(c);
    addTearDown(instance.dispose);
    var tracked = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: QmlSceneView(
          scene: instance.scene,
          dragCancelsPress: true,
          onMotionTracked: () => tracked++,
        ),
      ),
    ));
    final root = instance.root!;
    await tester.dragFrom(const Offset(10, 10), const Offset(30, 0));
    expect(root.getMember('log'), 'cancel;');
    expect(tracked, 0);
    // A short press is still a click.
    await tester.tapAt(const Offset(10, 10));
    expect(root.getMember('log'), 'cancel;click;');
    // An area that follows the pointer keeps the press, and says so once.
    root.setMember('log', '');
    await tester.dragFrom(const Offset(60, 10), const Offset(30, 0));
    expect(root.getMember('log'), 'at40;slid');
    expect(tracked, 1);
  });

  testWidgets('a Behavior animates a change, and stops when it arrives',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { width: 100; height: 10; color: "black"
        Behavior on width { NumberAnimation { duration: 200 } }
      }''');
    root.setMember('width', 200);
    expect(n(root, 'width'), 100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(n(root, 'width'), closeTo(150, 1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(n(root, 'width'), 200);
    await tester.pump(const Duration(milliseconds: 50));
    // Nothing is left ticking.
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.getSize(find.byType(QmlView)), const Size(200, 10));
  });

  testWidgets('a running animation loops until stopped', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { id: r; width: 10; height: 10
        SequentialAnimation { id: anim; running: true; loops: Animation.Infinite
          NumberAnimation { target: r; property: "opacity"; from: 1; to: 0; duration: 100 }
          ScriptAction { script: r.objectName = r.objectName + "x" }
          PauseAnimation { duration: 100 }
        }
      }''');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(n(root, 'opacity'), closeTo(0.5, 0.05));
    await tester.pump(const Duration(milliseconds: 100));
    expect(n(root, 'opacity'), 0);
    expect(root.getMember('objectName'), 'x');
    // The second pass: back to the start, and half way down again.
    await tester.pump(const Duration(milliseconds: 100));
    expect(n(root, 'opacity'), closeTo(0.5, 0.05));
    expect(root.getMember('objectName'), 'x');
    await tester.pump(const Duration(milliseconds: 60));
    expect(root.getMember('objectName'), 'xx');
    h.id('anim').callMember('stop', []);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.transientCallbackCount, 0);
    expect(h.messages, isEmpty);
  });

  testWidgets('states set properties and put them back', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Rectangle { id: box; width: 10; height: 10; color: "blue"
        property bool on: false
        states: State { name: "on"; when: box.on
          PropertyChanges { target: box; color: "red"; width: 50 } }
      }''');
    root.setMember('on', true);
    await tester.pump();
    expect(root.getMember('state'), 'on');
    expect(toStr(root.getMember('color')), '#ff0000');
    expect(n(root, 'width'), 50);
    root.setMember('on', false);
    await tester.pump();
    expect(toStr(root.getMember('color')), '#0000ff');
    expect(n(root, 'width'), 10);
  });

  testWidgets('Loader makes its component while active, and takes its size',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      Loader { id: loader; active: false
        sourceComponent: Rectangle { width: 70; height: 20 }
      }''');
    expect(root.getMember('item'), isNull);
    expect(tester.getSize(find.byType(QmlView)), Size.zero);
    root.setMember('active', true);
    await tester.pump();
    expect(root.getMember('item'), isNotNull);
    expect(tester.getSize(find.byType(QmlView)), const Size(70, 20));
    root.setMember('active', false);
    await tester.pump();
    expect(tester.getSize(find.byType(QmlView)), Size.zero);
  });

  testWidgets('an unknown type costs itself, not the document', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      import Some.Module
      Item { width: 30; height: 30
        Sparkle { amount: 3; Rectangle { id: kept; width: 5; height: 5 } }
      }''');
    expect(n(root, 'width'), 30);
    expect(h.id('kept'), isNotNull);
    expect(h.messages.join('\n'), contains('Some.Module'));
    expect(h.messages.join('\n'), contains('Sparkle is not a type'));
  });

  testWidgets('paints without error', (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      Rectangle { width: 100; height: 50; radius: 8; color: "#202020"; clip: true
        border.width: 2; border.color: "white"
        gradient: Gradient { GradientStop { position: 0; color: "red" }
          GradientStop { position: 1; color: "blue" } }
        Text { anchors.centerIn: parent; text: "<b>hi</b> there"; color: "white"
          opacity: 0.5; rotation: 10; textFormat: Text.StyledText }
        Rectangle { width: 10; height: 10; z: 2; scale: 1.5; opacity: 0.3 }
      }''');
    expect(tester.takeException(), isNull);
    expect(h.messages, isEmpty);
  });
}
