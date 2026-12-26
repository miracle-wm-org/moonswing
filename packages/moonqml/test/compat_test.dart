import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';

import 'harness.dart';
import 'quickshell_test.dart' show Programs;

/// A bar in the shape people write them for Quickshell: a singleton of
/// colours, a singleton service polling a program, widgets in their own
/// files, a layout that spreads them. What it must do above all is load
/// without a word of complaint.
const _files = {
  '/cfg/shell.qml': '''
    import Quickshell
    import QtQuick
    import "bar"

    ShellRoot {
      Variants {
        model: Quickshell.screens
        delegate: Component {
          Bar {
            required property var modelData
            screen: modelData
          }
        }
      }
    }''',
  '/cfg/config/Colors.qml': '''
    pragma Singleton
    import QtQuick

    QtObject {
      readonly property color bg: "#1e1e2e"
      readonly property color fg: "#cdd6f4"
      readonly property color accent: Qt.lighter("#89b4fa", 1.1)
      readonly property var palette: ({ red: "#f38ba8", green: "#a6e3a1" })
      readonly property list<string> order: ["red", "green"]
      readonly property QtObject font: QtObject {
        readonly property string family: "Ahem"
        readonly property int size: 10
      }
      function withAlpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a)
      }
    }''',
  '/cfg/services/Volume.qml': '''
    pragma Singleton
    pragma ComponentBehavior: Bound
    import Quickshell
    import Quickshell.Io
    import QtQuick

    Singleton {
      id: root
      property int percent: 0
      property bool muted: false
      readonly property string icon: muted ? "x" : percent > 50 ? "+" : "-"

      function change(delta: int): void {
        setter.command = ["wpctl", "set-volume", "@DEFAULT_SINK@", `\${Math.abs(delta)}%\${delta > 0 ? "+" : "-"}`]
        setter.running = true
      }

      Process {
        id: getter
        command: ["wpctl", "get-volume", "@DEFAULT_SINK@"]
        running: true
        stdout: SplitParser {
          onRead: data => {
            const match = data.match(/Volume: ([0-9.]+)( \\[MUTED\\])?/)
            if (!match) return
            root.percent = Math.round(parseFloat(match[1]) * 100)
            root.muted = match[2] !== undefined
          }
        }
      }
      Process { id: setter; onExited: getter.running = true }
      Timer { interval: 2000; running: true; repeat: true; onTriggered: getter.running = true }
    }''',
  '/cfg/bar/Bar.qml': '''
    import Quickshell
    import QtQuick
    import QtQuick.Layouts
    import qs.config
    import qs.services
    import "widgets" as Widgets

    PanelWindow {
      id: panel
      anchors { top: true; left: true; right: true }
      implicitHeight: 28
      color: Colors.bg
      exclusiveZone: implicitHeight

      RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        spacing: 8

        Widgets.Workspaces { id: workspaces; Layout.alignment: Qt.AlignVCenter }
        Item { Layout.fillWidth: true }
        Widgets.Pill {
          id: volume
          text: Volume.icon + " " + Volume.percent + "%"
          onScrolled: up => Volume.change(up ? 5 : -5)
        }
        Widgets.Pill {
          id: clock
          text: Qt.formatDateTime(sysClock.date, "hh:mm")
          accent: true
        }
      }
      SystemClock { id: sysClock; precision: SystemClock.Minutes }
    }''',
  '/cfg/bar/widgets/Pill.qml': '''
    import QtQuick
    import qs.config

    Rectangle {
      id: pill
      property alias text: label.text
      property bool accent: false
      signal scrolled(bool up)
      signal clicked()

      implicitWidth: label.implicitWidth + 2 * padding
      implicitHeight: 20
      readonly property int padding: 8
      radius: height / 2
      color: mouse.containsMouse ? Colors.withAlpha(Colors.fg, 0.2) : "transparent"
      border { width: accent ? 1 : 0; color: Colors.accent }

      Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

      Text {
        id: label
        anchors.centerIn: parent
        color: pill.accent ? Colors.accent : Colors.fg
        font { family: Colors.font.family; pixelSize: Colors.font.size; bold: pill.accent }
      }
      MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: pill.clicked()
        onWheel: (wheel) => { pill.scrolled(wheel.angleDelta.y > 0) }
      }
    }''',
  '/cfg/bar/widgets/Workspaces.qml': '''
    import QtQuick
    import qs.config

    Row {
      id: root
      spacing: 4
      property int active: 1
      property var occupied: [1, 2, 4]

      Repeater {
        model: 5
        Rectangle {
          id: dot
          required property int index
          readonly property int number: index + 1
          readonly property bool isActive: root.active === number
          width: isActive ? 18 : 8
          height: 8
          radius: 4
          color: isActive ? Colors.accent : root.occupied.includes(number) ? Colors.fg : Colors.withAlpha(Colors.fg, 0.3)
          Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }
          MouseArea { anchors.fill: parent; onClicked: root.active = dot.number }
          states: State {
            name: "urgent"; when: dot.number === 99
            PropertyChanges { target: dot; color: Colors.palette.red }
          }
          Component.onCompleted: { if (index === 0) root.active = 1 }
        }
      }
      Connections {
        target: root
        function onActiveChanged() { root.objectName = "switched" }
      }
    }''',
};

void main() {
  testWidgets('a whole Quickshell-style bar loads, lays out and responds',
      (tester) async {
    final h = QmlHarness(_files);
    final programs = Programs(h.engine);
    final component = h.engine.loadComponent('/cfg/shell.qml')!;
    QmlObject? root;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          height: 28,
          child: QmlView(component: component, onCreated: (r) => root = r),
        ),
      ),
    ));
    await tester.pump();
    expect(root, isNotNull, reason: h.messages.join('\n'));
    expect(h.messages, isEmpty, reason: h.messages.join('\n'));

    // The service ran its program once, for every user of the singleton.
    expect(programs.commands.single.first, 'wpctl');
    programs.started.single
      ..say('Volume: 0.42\n')
      ..finish();
    await tester.pump();
    await tester.pump();

    final scene = tester.widget<QmlSceneView>(find.byType(QmlSceneView)).scene;
    final panel = scene.contentItem.childItems.single;
    final ids = panel.context!.ids;
    expect(geometry(panel), const Rect.fromLTWH(0, 0, 600, 28));
    expect(ids['volume']!.getMember('text'), '- 42%');
    // Workspaces at the start, the pills pushed to the end by the spacer.
    expect(geometry(ids['row']!), const Rect.fromLTWH(6, 0, 588, 28));
    expect(n(ids['workspaces']!, 'x'), 0);
    final clock = ids['clock']!;
    expect(n(clock, 'x') + n(clock, 'width'), 588);
    expect(n(clock, 'y'), 4);
    expect(n(ids['volume']!, 'width'), 5 * 10 + 16);

    // A click on the third dot makes it the wide one.
    final workspaces = ids['workspaces'] as QuickItem;
    final third = workspaces.childItems[3];
    await tester.tapAt(Offset(6 + n(third, 'x') + 2, 14));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(workspaces.getMember('active'), 3);
    expect(n(third, 'width'), 18);
    expect(workspaces.getMember('objectName'), 'switched');

    // The wheel over the volume pill starts the setter.
    final volume = ids['volume']!;
    await tester.sendEventToBinding(PointerScrollEvent(
        position: Offset(6 + n(volume, 'x') + 5, 14),
        scrollDelta: const Offset(0, -53)));
    await tester.pump();
    expect(programs.commands.last, ['wpctl', 'set-volume', '@DEFAULT_SINK@', '5%+']);

    await tester.pump(const Duration(milliseconds: 300));
    expect(h.messages, isEmpty, reason: h.messages.join('\n'));
    root!.destroy();
    h.engine.dispose();
    await tester.pump(const Duration(seconds: 3));
  });
}
