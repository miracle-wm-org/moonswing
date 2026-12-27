import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonswing/context_menus.dart';
import 'package:moonswing/desktop/desktop_menu.dart';
import 'package:moonswing/panel_layout_edit.dart';
import 'package:moonswing/qml/qml_fetch.dart';
import 'package:moonswing/qml/qml_import_card.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/qml_modules.dart';
import 'package:moonswing_core/theme/theme_config.dart';

import 'qml_fetch_test.dart' show tarOf;

const _known = {'QtQuick', 'Quickshell', 'Quickshell.Io'};

class _Bench {
  _Bench(this.dir, Map<String, List<int>> pages) {
    final fetcher = QmlFetcher(
      directory: '${dir.path}/qml',
      inline: true,
      client: MockClient((request) async {
        requests.add('${request.url}');
        final body = pages['${request.url}'];
        return body == null
            ? http.Response('', 404)
            : http.Response.bytes(body, 200);
      }),
    );
    controller = QmlImportController(
      fetcher: fetcher,
      knownModules: _known,
      // Inline: an isolate's answer never arrives under a widget test.
      scan: (directory) async =>
          scanQmlModules(directory, knowsModule: _known.contains),
    );
  }

  final Directory dir;
  late final QmlImportController controller;
  final List<String> requests = [];
  final List<QmlCandidate> added = [];
  int closed = 0;

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: ThemeScope(
            theme: const ThemeConfig(),
            child: Overlay.wrap(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: kQmlImportWidth,
                  height: kQmlImportHeight,
                  child: QmlImportCard(
                    controller: controller,
                    where: ' to right',
                    onAdd: added.add,
                    onClose: () => closed++,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('qml_import'));
  tearDown(() => dir.deleteSync(recursive: true));

  final archive = gzip.encode(tarOf({
    'shell-abc/shell.qml': 'import Quickshell\nShellRoot { PanelWindow {} }',
    'shell-abc/modules/bar/Clock.qml': 'import QtQuick\nText {}',
    'shell-abc/modules/bar/Glow.qml':
        'import QtQuick\nimport QtQuick.Effects\nItem {}',
    'shell-abc/services/Time.qml': 'pragma Singleton\nimport Quickshell\nSingleton {}',
  }));
  const url = 'https://codeload.github.com/me/shell/tar.gz/HEAD';

  testWidgets('a repository is fetched, listed, and one click adds a module',
      (tester) async {
    final bench = _Bench(dir, {url: archive});
    await bench.pump(tester);
    expect(find.text('Add a Quickshell module to right'), findsOneWidget);
    expect(find.textContaining('can run commands'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'me/shell');
    await tester.tap(find.text('Fetch'));
    await tester.pump();
    await tester.pump();
    expect(bench.requests, [url]);
    // What a bar can show, the plain widget first; the singleton is not one.
    expect(find.text('Clock'), findsOneWidget);
    expect(find.text('Glow'), findsOneWidget);
    expect(find.text('shell'), findsOneWidget);
    expect(find.text('Time'), findsNothing);
    expect(find.textContaining('needs QtQuick.Effects', findRichText: true),
        findsOneWidget);
    expect(find.text('github.com/me/shell'), findsOneWidget);

    // The field is a filter now.
    await tester.enterText(find.byType(EditableText), 'glo');
    await tester.pump();
    expect(find.text('Clock'), findsNothing);
    await tester.enterText(find.byType(EditableText), '');
    await tester.pump();

    await tester.tap(find.text('Clock'));
    expect(bench.closed, 1);
    final added = bench.added.single;
    expect(added.path, '${dir.path}/qml/me-shell/modules/bar/Clock.qml');
    expect(File(added.path).existsSync(), isTrue);
    expect(qmlModulePath(added.key), added.path);
    bench.controller.dispose();
  });

  testWidgets('a link to one file is added as soon as it has arrived',
      (tester) async {
    final bench = _Bench(dir, {
      'https://codeload.github.com/me/shell/tar.gz/main': archive,
    });
    await bench.pump(tester);
    await tester.enterText(find.byType(EditableText),
        'https://github.com/me/shell/blob/main/modules/bar/Clock.qml');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    expect(bench.added.single.name, 'Clock');
    expect(bench.closed, 1);
    bench.controller.dispose();
  });

  testWidgets('the field deletes, copies and pastes from the keyboard',
      (tester) async {
    // As on the bar: no WidgetsApp, and nothing here standing in for one.
    var clipboard = 'me/pasted';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.getData':
          return {'text': clipboard};
        case 'Clipboard.hasStrings':
          return {'value': true};
        case 'Clipboard.setData':
          clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    Future<void> control(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    final bench = _Bench(dir, {});
    await bench.pump(tester);
    String text() => tester
        .widget<EditableText>(find.byType(EditableText))
        .controller
        .text;

    await tester.enterText(find.byType(EditableText), 'me/shell');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(text(), 'me/shel');

    await control(LogicalKeyboardKey.keyA);
    await control(LogicalKeyboardKey.keyV);
    expect(text(), 'me/pasted');

    await control(LogicalKeyboardKey.keyA);
    await control(LogicalKeyboardKey.keyC);
    expect(clipboard, 'me/pasted');
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(text(), isEmpty);
    bench.controller.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a failure says why and leaves the field to try again',
      (tester) async {
    final bench = _Bench(dir, {url: archive});
    await bench.pump(tester);
    await tester.enterText(find.byType(EditableText), 'me/missing');
    await tester.tap(find.text('Fetch'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No repository at github.com/me/missing'),
        findsOneWidget);
    expect(bench.added, isEmpty);
    await tester.enterText(find.byType(EditableText), 'not a link at all');
    await tester.tap(find.text('Fetch'));
    await tester.pump();
    expect(find.textContaining('is not a repository'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'me/shell');
    await tester.tap(find.text('Fetch'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Clock'), findsOneWidget);
    bench.controller.dispose();
  });

  testWidgets('what was downloaded before is offered without a download',
      (tester) async {
    final first = _Bench(dir, {url: archive});
    await first.controller.fetch('me/shell');
    first.controller.dispose();

    final bench = _Bench(dir, {});
    await bench.pump(tester);
    expect(find.text('Already downloaded'), findsOneWidget);
    await tester.tap(find.text('me-shell'));
    await tester.pump();
    await tester.pump();
    expect(bench.requests, isEmpty);
    expect(find.text('Clock'), findsOneWidget);
    // Back to the field, for another source.
    await tester.tapAt(tester.getTopLeft(find.byType(QmlImportCard)) +
        const Offset(24, 24));
    await tester.pump();
    expect(find.text('Already downloaded'), findsOneWidget);
    bench.controller.dispose();
  });

  group('the bar\'s menus', () {
    List<String> labels(List<DesktopMenuItem> items) => [
          for (final item in items)
            if (item is DesktopMenuEntry) item.label else '—',
        ];

    test('offer it beside Add module, on a module and on blank bar', () {
      final events = <String>[];
      final onBlank = panelMenuItems(
        panelName: 'top',
        close: () => events.add('close'),
        openSettings: (_) {},
        slotLabel: 'Right',
        onAddModule: () {},
        onAddQml: () => events.add('qml'),
      );
      expect(labels(onBlank), [
        'Add module to right…',
        kAddQmlLabel,
        '—',
        'Panel settings…',
        'Settings…',
      ]);
      (onBlank[1] as DesktopMenuEntry).onTap();
      expect(events, ['close', 'qml']);

      final onModule = moduleMenuItems(
        moduleKey: 'qml:Clock',
        panelName: 'top',
        close: () {},
        openSettings: (_) {},
        onAddModule: () {},
        onAddQml: () {},
        onRemove: () {},
      );
      expect(labels(onModule), [
        'Panel settings…',
        '—',
        'Add module…',
        kAddQmlLabel,
        'Remove from panel',
      ]);
    });

    test('and what is picked is written into the section it was asked for',
        () async {
      final path = '${dir.path}/config.toml';
      File(path).writeAsStringSync('''
[panels.top.layout]
left = ["workspaces"]
center = []
right = ["clock", "system"]
''');
      final store = await ConfigStore.loadFrom(path);
      addTearDown(store.dispose);
      insertPanelModule(store,
          panel: 'top',
          slot: 'right',
          key: 'qml:me-shell/modules/bar/Clock',
          index: 1);
      expect(storedPanelLayout(store, 'top').right,
          ['clock', 'qml:me-shell/modules/bar/Clock', 'system']);
    });
  });
}
