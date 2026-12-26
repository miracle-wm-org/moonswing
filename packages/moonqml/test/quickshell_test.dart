import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonqml/src/quickshell/core.dart';
import 'package:moonqml/src/quickshell/io.dart';

import 'harness.dart';

/// A program that prints what it is told to and exits when told to.
class FakeProcess implements RunningProcess {
  final StreamController<List<int>> out = StreamController();
  final StreamController<List<int>> err = StreamController();
  final Completer<int> exit = Completer();
  final List<String> written = [];
  bool killed = false;

  @override
  int get pid => 4242;

  @override
  Stream<List<int>> get stdout => out.stream;

  @override
  Stream<List<int>> get stderr => err.stream;

  @override
  Future<int> get exitCode => exit.future;

  @override
  void write(String data) => written.add(data);

  @override
  void closeStdin() {}

  @override
  bool kill([io.ProcessSignal signal = io.ProcessSignal.sigterm]) {
    killed = true;
    finish(-15);
    return true;
  }

  void say(String text) => out.add(utf8.encode(text));

  void finish([int code = 0]) {
    if (exit.isCompleted) return;
    out.close();
    err.close();
    exit.complete(code);
  }
}

class Programs {
  Programs(QmlEngine engine) {
    ProcessRunner.of(engine).starter = (command,
        {environment, clearEnvironment = false, workingDirectory}) async {
      commands.add(command);
      final p = FakeProcess();
      started.add(p);
      return p;
    };
  }

  final List<List<String>> commands = [];
  final List<FakeProcess> started = [];
}

void main() {
  testWidgets('the Quickshell introduction\'s bar: a process, a timer, a clock',
      (tester) async {
    final h = QmlHarness();
    final programs = Programs(h.engine);
    final root = await h.pump(tester, '''
      import Quickshell
      import Quickshell.Io
      import QtQuick

      Scope {
        id: root
        property string time

        Variants {
          model: Quickshell.screens

          PanelWindow {
            required property var modelData
            screen: modelData

            anchors {
              top: true
              left: true
              right: true
            }

            implicitHeight: 30

            Text {
              id: label
              anchors.centerIn: parent
              font.pixelSize: 10
              text: root.time
            }
          }
        }

        Process {
          id: dateProc
          command: ["date"]
          running: true

          stdout: StdioCollector {
            onStreamFinished: root.time = this.text
          }
        }

        Timer {
          interval: 1000
          running: true
          repeat: true
          onTriggered: dateProc.running = true
        }
      }''', size: const Size(400, 40), widthFromParent: false);
    await tester.pump();
    expect(programs.commands, [
      ['date'],
    ]);
    programs.started.single
      ..say('Fri Dec ')
      ..say('25')
      ..finish();
    await tester.pump();
    await tester.pump();
    expect(root.getMember('time'), 'Fri Dec 25');
    // The window is as deep as it says and as long as its content.
    expect(tester.getSize(find.byType(QmlView)), const Size(100, 30));
    // The timer runs the program again, once it has exited.
    await tester.pump(const Duration(milliseconds: 1001));
    expect(programs.commands.length, 2);
    programs.started.last
      ..say('later')
      ..finish();
    await tester.pump();
    await tester.pump();
    expect(root.getMember('time'), 'later');
    expect(h.messages, isEmpty);
    h.root!.destroy();
  });

  testWidgets('a singleton clock shared by two widgets', (tester) async {
    SystemClock.now = () => DateTime(2026, 12, 25, 9, 5, 7);
    addTearDown(() => SystemClock.now = DateTime.now);
    final h = QmlHarness({
      '/app/Time.qml': '''
        pragma Singleton
        import Quickshell
        import QtQuick

        Singleton {
          id: root
          readonly property string time: {
            Qt.formatDateTime(clock.date, "hh:mm")
          }
          SystemClock { id: clock; precision: SystemClock.Minutes }
        }''',
      '/app/ClockWidget.qml': '''
        import QtQuick
        Text { text: Time.time; font.pixelSize: 10 }''',
    });
    final root = await h.pump(tester, '''
      import QtQuick
      Row { ClockWidget { id: a } ClockWidget { id: b } }''');
    expect(h.id('a').getMember('text'), '09:05');
    expect(h.id('b').getMember('text'), '09:05');
    expect(n(root, 'width'), 100);
    SystemClock.now = () => DateTime(2026, 12, 25, 9, 6, 0, 10);
    await tester.pump(const Duration(seconds: 54));
    expect(h.id('a').getMember('text'), '09:06');
    expect(h.messages, isEmpty);
    h.engine.dispose();
  });

  testWidgets('SplitParser hands over a stream line by line', (tester) async {
    final h = QmlHarness();
    final programs = Programs(h.engine);
    final root = await h.pump(tester, '''
      import Quickshell.Io
      import QtQuick
      Item {
        id: root
        property var lines: []
        property int code: -1
        Process {
          id: proc
          command: ["sh", "-c", "tail -f log"]
          running: true
          stdout: SplitParser { onRead: data => { root.lines.push(data); root.lines = root.lines } }
          onExited: (exitCode) => root.code = exitCode
        }
      }''');
    await tester.pump();
    final p = programs.started.single;
    p.say('one\ntw');
    await tester.pump();
    expect(root.getMember('lines'), ['one']);
    p.say('o\nthree');
    await tester.pump();
    expect(root.getMember('lines'), ['one', 'two']);
    expect(h.id('proc').getMember('running'), true);
    p.finish(3);
    await tester.pump();
    await tester.pump();
    expect(root.getMember('lines'), ['one', 'two', 'three']);
    expect(root.getMember('code'), 3);
    expect(h.id('proc').getMember('running'), false);
  });

  testWidgets('a process is killed with the object that ran it', (tester) async {
    final h = QmlHarness();
    final programs = Programs(h.engine);
    final root = await h.pump(tester, '''
      import Quickshell.Io
      import QtQuick
      Item { Process { command: ["sleep", "100"]; running: true } }''');
    await tester.pump();
    expect(programs.started.single.killed, isFalse);
    root.destroy();
    expect(programs.started.single.killed, isTrue);
  });

  testWidgets('Variants follows the screens the host names', (tester) async {
    final h = QmlHarness();
    ShellScreens.of(h.engine).set([
      ShellScreen(h.engine, name: 'DP-1', width: 2560, height: 1440),
      ShellScreen(h.engine, name: 'HDMI-1'),
    ]);
    final root = await h.pump(tester, '''
      import Quickshell
      import QtQuick
      Scope {
        id: root
        property string names: variants.instances.map(i => i.modelData.name).join()
        Variants { id: variants; model: Quickshell.screens
          QtObject { required property var modelData } }
      }''');
    expect(root.getMember('names'), 'DP-1,HDMI-1');
    ShellScreens.of(h.engine).set([ShellScreen(h.engine, name: 'HDMI-1')]);
    await tester.pump();
    expect(root.getMember('names'), 'HDMI-1');
  });

  testWidgets('wrappers are sized around their child', (tester) async {
    final h = QmlHarness();
    final root = await h.pump(tester, '''
      import Quickshell.Widgets
      import QtQuick
      WrapperRectangle { margin: 4; color: "red"
        Text { id: t; text: "abc"; font.pixelSize: 10 }
      }''', widthFromParent: false, heightFromParent: false);
    expect(geometry(root), const Rect.fromLTWH(0, 0, 38, 18));
    expect(geometry(h.id('t')), const Rect.fromLTWH(4, 4, 30, 10));
  });

  testWidgets('a window with no screen named still has one to read',
      (tester) async {
    final h = QmlHarness();
    ShellScreens.of(h.engine)
        .set([ShellScreen(h.engine, name: 'DP-1', width: 2560, height: 1440)]);
    final root = await h.pump(tester, '''
      import Quickshell
      import QtQuick
      PanelWindow {
        anchors.bottom: true
        margins.bottom: screen.height / 5
        implicitWidth: 40; implicitHeight: 10
        property string on: screen.name
      }''');
    expect(root.getMember('on'), 'DP-1');
    expect(h.messages, isEmpty);
  });

  testWidgets('a popup window is said to be unsupported, once', (tester) async {
    final h = QmlHarness();
    await h.pump(tester, '''
      import Quickshell
      import QtQuick
      Item { width: 10; height: 10
        PopupWindow { visible: true; Text { text: "x" } }
        PopupWindow { visible: true }
      }''');
    expect(h.messages.where((m) => m.contains('PopupWindow')).length, 1);
    expect(tester.getSize(find.byType(QmlView)), const Size(10, 10));
  });
}
