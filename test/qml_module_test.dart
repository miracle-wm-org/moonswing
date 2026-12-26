import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonqml/moonqml.dart';
import 'package:moonswing/bar_module_row.dart';
import 'package:moonswing/qml/qml_host.dart';
import 'package:moonswing/qml/qml_module.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing_core/qml_modules.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_host/app_launcher.dart';

import 'glyph_finder.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';

/// A QML module, pumped in a bar of [anchor] that is [thickness] deep, with
/// its files held in memory under the config directory.
class _Bar {
  _Bar(Map<String, String> files) : files = Map.of(files) {
    host = QmlHost(
      fileSystem: MemoryFileSystem(this.files),
      watch: false,
      openApp: opened.add,
      notify: (summary, body) => notified.add('$summary|$body'),
    );
  }

  final Map<String, String> files;
  late final QmlHost host;
  final List<MoonswingApp> opened = [];
  final List<String> notified = [];

  Widget build(String key,
          {String anchor = 'top',
          double thickness = 32,
          ThemeConfig theme = const ThemeConfig()}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeScope(
          theme: theme,
          child: BarScope(
            anchor: anchor,
            thickness: thickness,
            child: Align(
              alignment: Alignment.topLeft,
              child: anchor == 'left' || anchor == 'right'
                  ? SizedBox(
                      width: thickness,
                      height: 400,
                      child: Center(
                          child: QmlBarModule(moduleKey: key, host: host)))
                  : SizedBox(
                      width: 400,
                      height: thickness,
                      child: Center(
                          widthFactor: 1,
                          child: QmlBarModule(moduleKey: key, host: host))),
            ),
          ),
        ),
      );
}

const _env = {'HOME': '/home/u'};
String _file(String name) => '${qmlModulesDirectory(_env)}/$name.qml';

void main() {
  group('a layout entry', () {
    test('names a file under the config directory, or a path', () {
      expect(qmlModulePath('qml:Clock', _env),
          '/home/u/.config/moonswing/qml/Clock.qml');
      expect(qmlModulePath('qml:widgets/Clock.qml', _env),
          '/home/u/.config/moonswing/qml/widgets/Clock.qml');
      expect(qmlModulePath('qml:~/.config/quickshell/bar/Clock.qml', _env),
          '/home/u/.config/quickshell/bar/Clock.qml');
      expect(qmlModulePath('qml:/opt/x/Clock', _env), '/opt/x/Clock.qml');
      expect(
          qmlModulePath('qml:Clock', {..._env, 'XDG_CONFIG_HOME': '/cfg'}),
          '/cfg/moonswing/qml/Clock.qml');
      expect(qmlModulePath('clock', _env), isNull);
      expect(qmlModulePath('qml:', _env), isNull);
      expect(qmlModuleTitle('qml:~/.config/quickshell/bar/Clock.qml'), 'Clock');
      expect(qmlModuleTitle('qml:Clock'), 'Clock');
    });

    test('resolves to one module, and only where it is a qml: key', () {
      Module.addResolver(qmlModuleFor);
      final module = Module.lookup('qml:Clock');
      expect(module, isNotNull);
      expect(module!.configKey, 'qml:Clock');
      expect(identical(Module.lookup('qml:Clock'), module), isTrue);
      expect(Module.lookup('not_a_module'), isNull);
      // A resolved module is not one Settings is offered by name.
      expect(Module.registeredKeys, isNot(contains('qml:Clock')));
    });
  });

  // The module reads `qmlModulePath` against the real environment; a path
  // that is already absolute needs none of it.
  const dir = '/qml';
  String key(String name) => 'qml:$dir/$name';

  testWidgets('a module is as long as it asks and as deep as the bar allows',
      (tester) async {
    final bar = _Bar({
      '$dir/Label.qml': '''
        import QtQuick
        Rectangle { width: 60; height: parent.height; color: "red"
          property real seen: bar.thickness
          property string where: bar.anchor
          property bool side: bar.vertical
        }''',
    });
    await tester.pumpWidget(bar.build(key('Label')));
    expect(tester.getSize(find.byType(QmlSceneView)), const Size(60, 32));
    await tester.pumpWidget(bar.build(key('Label'), anchor: 'left', thickness: 40));
    await tester.pump();
    // A side bar is a top bar turned: the document says how wide it is, and
    // the bar how tall it may be.
    expect(tester.getSize(find.byType(QmlSceneView)).width, 40);
    bar.host.dispose();
  });

  testWidgets('text with no colour is the theme\'s, and follows a switch',
      (tester) async {
    final bar = _Bar({
      '$dir/Themed.qml': '''
        import QtQuick
        import Moonswing
        Text { id: t; text: "hi"
          property color fg: Theme.foreground
          property color accent: Theme.accent
          property string family: Theme.fontFamily
        }''',
    });
    const first = ThemeConfig();
    await tester.pumpWidget(bar.build(key('Themed'), theme: first));
    final settings = QuickSettings.of(bar.host.engine);
    expect(settings.textColor.peek, qmlColor(first.foreground));
    final second =
        ThemeConfig.fromMap({'foreground': '#112233', 'accent': '#445566'});
    await tester.pumpWidget(bar.build(key('Themed'), theme: second));
    await tester.pump();
    expect(toStr(settings.textColor.peek), '#112233');
    bar.host.dispose();
  });

  testWidgets('a module that draws nothing takes no room, gap included',
      (tester) async {
    final bar = _Bar({
      '$dir/Empty.qml': 'import QtQuick\nItem { }',
      '$dir/Box.qml': 'import QtQuick\nRectangle { width: 20; height: 10 }',
    });
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ThemeScope(
        theme: const ThemeConfig(),
        child: BarScope(
          anchor: 'top',
          thickness: 32,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 32,
              child: BarModuleRow(
                axis: Axis.horizontal,
                gap: 8,
                children: [
                  QmlBarModule(moduleKey: key('Box'), host: bar.host),
                  QmlBarModule(moduleKey: key('Empty'), host: bar.host),
                  QmlBarModule(moduleKey: key('Box'), host: bar.host),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.byType(BarModuleRow)).width, 20 + 8 + 20);
    bar.host.dispose();
  });

  testWidgets('a file that cannot be read says so, and a reload shows it',
      (tester) async {
    final bar = _Bar({});
    await tester.pumpWidget(bar.build(key('Later')));
    expect(find.byType(QmlSceneView), findsNothing);
    expect(findGlyph(ShellGlyph.warning), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(bar.host.problemsFor('$dir/Later.qml').join(),
        contains('Cannot read $dir/Later.qml'));
    expect(
        qmlModuleProblem(
            '$dir/Later.qml', bar.host.problemsFor('$dir/Later.qml')),
        allOf(contains('Cannot show Later.qml'), contains('Click to reload')));

    bar.files['$dir/Later.qml'] =
        'import QtQuick\nRectangle { width: 30; height: 10 }';
    bar.host.reload();
    await tester.pump();
    expect(find.byType(QmlSceneView), findsOneWidget);
    expect(findGlyph(ShellGlyph.warning), findsNothing);
    expect(tester.getSize(find.byType(QmlSceneView)), const Size(30, 10));
    bar.host.dispose();
  });

  testWidgets('a syntax error is the module\'s problem, with its line',
      (tester) async {
    final bar = _Bar({'$dir/Broken.qml': 'import QtQuick\nItem {\n  oops oops\n}'});
    await tester.pumpWidget(bar.build(key('Broken')));
    expect(findGlyph(ShellGlyph.warning), findsOneWidget);
    expect(bar.host.problemsFor('$dir/Broken.qml').single,
        startsWith('$dir/Broken.qml:3:'));
    bar.host.dispose();
  });

  testWidgets('a change on disk is one engine reload for every module',
      (tester) async {
    final bar = _Bar({
      '$dir/Shared.qml':
          'pragma Singleton\nimport QtQuick\nQtObject { property int n: 1 }',
      '$dir/A.qml':
          'import QtQuick\nRectangle { width: Shared.n * 10; height: 10 }',
    });
    await tester.pumpWidget(bar.build(key('A')));
    expect(tester.getSize(find.byType(QmlSceneView)).width, 10);
    final before = bar.host.generation;
    bar.files['$dir/Shared.qml'] =
        'pragma Singleton\nimport QtQuick\nQtObject { property int n: 4 }';
    bar.host.reload();
    await tester.pump();
    expect(bar.host.generation, before + 1);
    expect(tester.getSize(find.byType(QmlSceneView)).width, 40);
    bar.host.dispose();
  });

  testWidgets('Shell asks the shell, and names an app it does not know',
      (tester) async {
    final bar = _Bar({
      '$dir/Buttons.qml': '''
        import QtQuick
        import Moonswing
        Item { width: 40; height: 10
          MouseArea { width: 20; height: 10; onClicked: Shell.openApp("mooncal") }
          MouseArea { x: 20; width: 20; height: 10
            onClicked: { Shell.notify("Done", "it is"); Shell.openApp("nope") } }
        }''',
    });
    await tester.pumpWidget(bar.build(key('Buttons')));
    final origin = tester.getTopLeft(find.byType(QmlSceneView));
    await tester.tapAt(origin + const Offset(5, 5));
    expect(bar.opened, [MoonswingApp.mooncal]);
    await tester.tapAt(origin + const Offset(25, 5));
    expect(bar.notified, ['Done|it is']);
    expect(bar.opened, [MoonswingApp.mooncal]);
    expect(bar.host.messages.map((m) => '$m').join(), contains('"nope"'));
    bar.host.dispose();
  });
}
