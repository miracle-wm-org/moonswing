import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';

import 'harness.dart';

void main() {
  testWidgets('a Button is sized by its label, and clicks', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      import QtQuick.Controls
      Item { id: root; width: 300; height: 60
        property int clicks: 0
        property bool on: toggle.checked
        Button { id: plain; text: "mute"; font.pixelSize: 10
          onClicked: root.clicks++ }
        Button { id: toggle; x: 100; text: "x"; checkable: true; font.pixelSize: 10 }
      }''');
    final plain = h.id('plain');
    // Four squares of Ahem at 10px, and the padding either side.
    expect(n(plain, 'width'), 40 + 12);
    expect(n(plain, 'height'), 10 + 12);
    await tester.tapAt(const Offset(10, 10));
    expect(root.getMember('clicks'), 1);
    expect(plain.getMember('hovered'), false);
    await tester.tapAt(const Offset(105, 10));
    expect(root.getMember('on'), true);
    await tester.tapAt(const Offset(105, 10));
    expect(root.getMember('on'), false);
    expect(h.messages, isEmpty);
  });

  testWidgets('a document\'s background and contentItem replace the control\'s',
      (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import QtQuick
      import QtQuick.Controls
      Item { width: 300; height: 60
        Button { id: styled; padding: 4
          background: Rectangle { id: plate; color: styled.down ? "red" : "blue"; radius: 9 }
          contentItem: Text { id: label; text: "styled"; font.pixelSize: 10 }
        }
      }''');
    final styled = h.id('styled') as QuickItem;
    expect(n(styled, 'width'), 60 + 8);
    expect(geometry(h.id('plate')), Rect.fromLTWH(0, 0, 68, 18));
    expect(geometry(h.id('label')), const Rect.fromLTWH(4, 4, 60, 10));
    // Only the document's two parts are shown in it.
    expect(styled.childItems.length, 2);
    final gesture = await tester.startGesture(const Offset(10, 8));
    await tester.pump();
    expect(toStr(h.id('plate').getMember('color')), '#ff0000');
    await gesture.up();
    await tester.pump();
    expect(toStr(h.id('plate').getMember('color')), '#0000ff');
    expect(h.messages, isEmpty);
  });

  testWidgets('a Slider follows the hand and keeps the binding it was given',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      import QtQuick.Controls
      Item { id: root; width: 212; height: 40
        // As Quickshell's mixer example writes it: the slider shows the
        // volume, and moving it sets the volume.
        property real volume: 0.25
        property int moves: 0
        Slider { id: slider; width: 212
          value: root.volume
          onValueChanged: root.volume = value
          onMoved: root.moves++ }
      }''');
    final slider = h.id('slider');
    expect(n(slider, 'value'), 0.25);
    expect(n(slider, 'height'), 20);
    // The knob is 12 wide, so the track runs from 6 to 206.
    await tester.tapAt(const Offset(106, 10));
    expect(n(slider, 'value'), closeTo(0.5, 0.001));
    expect(n(root, 'volume'), closeTo(0.5, 0.001));
    final gesture = await tester.startGesture(const Offset(106, 10));
    await gesture.moveTo(const Offset(156, 10));
    await gesture.moveTo(const Offset(400, 10));
    expect(n(slider, 'value'), 1);
    await gesture.up();
    expect(root.getMember('moves'), 3);
    // Something else changes the volume: the slider still follows it.
    root.setMember('volume', 0.1);
    await tester.pump();
    expect(n(slider, 'value'), closeTo(0.1, 0.001));
    expect(n(slider, 'position'), closeTo(0.1, 0.001));
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(50, 10), scrollDelta: Offset(0, -53)));
    expect(n(slider, 'value'), closeTo(0.2, 0.001));
    expect(h.messages, isEmpty);
  });

  testWidgets('a stepped slider with its own range, a Switch and a ProgressBar',
      (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import QtQuick
      import QtQuick.Controls
      Column { id: root
        property bool wifi: sw.checked
        Slider { id: stepped; width: 112; from: 0; to: 100; stepSize: 10; value: 30 }
        Switch { id: sw; text: "wifi"; font.pixelSize: 10; onToggled: bar.value = 0.5 }
        CheckBox { id: box; checked: true }
        ProgressBar { id: bar; width: 100; value: 0.2 }
      }''');
    await tester.tapAt(const Offset(60, 10));
    expect(n(h.id('stepped'), 'value'), 50);
    final sw = h.id('sw');
    // The mark, a gap, and four squares of label.
    expect(n(sw, 'width'), 30 + 6 + 40);
    await tester.tapAt(Offset(5, n(sw, 'y') + 5));
    expect(root.getMember('wifi'), true);
    expect(n(h.id('bar'), 'position'), 0.5);
    expect(h.id('box').getMember('checked'), true);
    expect(tester.takeException(), isNull);
    expect(h.messages, isEmpty);
  });
}
