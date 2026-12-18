// What the browser's widget tests share: a folder of the test's own, a
// controller that reads it without an isolate or a watch, and the standalone
// host with the two things that leave the process recorded instead.

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/file_drag.dart';
import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/files/file_jobs.dart';
import 'package:moonfile/files/file_operations.dart';
import 'package:moonfile/files/file_search.dart';
import 'package:moonfile/files/places.dart';
import 'package:moonfile/files/prefs.dart';
import 'package:moonfile/files/trash.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

/// The standalone host, except that opening a file and copying text are
/// written down rather than done.
class RecordingHost extends StandaloneMoonswingHost {
  RecordingHost();

  final List<String> opened = [];
  final List<String> copied = [];

  @override
  bool openUri(String uri) {
    opened.add(uri);
    return true;
  }

  @override
  Future<MoonswingCopyResult> copyText(String text) async {
    copied.add(text);
    return MoonswingCopyResult.copied;
  }
}

/// A clipboard that is only this process's.
class MemoryClipboard implements SystemFileClipboard {
  FileClip? held;

  @override
  Future<FileClip?> read() async => held;

  @override
  Future<bool> write(FileClip clip) async {
    held = clip.isEmpty ? null : clip;
    return true;
  }
}

/// A way out of the window that only writes down what was dragged.
class RecordingDrag extends FileDragSource {
  final List<List<String>> started = [];

  @override
  bool available = true;

  @override
  bool start(List<String> paths) {
    started.add(List.of(paths));
    return true;
  }
}

/// A temporary home with a few things in it, and everything a browser over
/// it needs.
class BrowserFixture {
  BrowserFixture() {
    root = Directory.systemTemp.createTempSync('moonfile-browser');
    Directory(p('home/Documents')).createSync(recursive: true);
    Directory(p('home/Pictures')).createSync();
    File(p('home/notes.txt')).writeAsStringSync('hello');
    File(p('home/report.pdf')).writeAsStringSync('%PDF');
    File(p('home/.hidden')).writeAsStringSync('');
    File(p('home/Documents/plan.md')).writeAsStringSync('# plan');
    final environment = {
      'HOME': p('home'),
      'XDG_DATA_HOME': p('home/.local/share'),
      'XDG_CONFIG_HOME': p('home/.config'),
    };
    trash = TrashCan(
      environment: environment,
      userId: 1000,
      mounts: () => const [],
    );
    places = Places(environment: environment, mounts: () => const []);
    jobs = FileJobs(runner: _run);
    clipboard = FileClipboard(system: system);
  }

  late final Directory root;
  late final TrashCan trash;
  late final Places places;
  late final FileJobs jobs;
  late final FileClipboard clipboard;
  final MemoryClipboard system = MemoryClipboard();
  final MoonfilePrefs prefs = MoonfilePrefs();
  final RecordingHost host = RecordingHost();
  final RecordingDrag drag = RecordingDrag();

  /// Every search of the whole disk the browser asked for, in order. The
  /// disk is the fixture's own folder, walked on this isolate.
  final List<FileSearchRequest> searches = [];

  /// Every operation the browser asked for, in order.
  final List<FileOperation> operations = [];

  String p(String relative) => '${root.path}/$relative';
  String get home => p('home');

  /// The real engine, on this isolate. Its file calls are synchronous, so
  /// it finishes inside a pump.
  Future<OperationResult> _run(
    FileOperation operation, {
    required void Function(OperationProgress progress) onProgress,
    required void Function(void Function() cancel) onCancelReady,
  }) {
    operations.add(operation);
    return runFileOperation(operation, trash: trash);
  }

  FileBrowserController controller({
    String? location,
    FilePickerFilter? filter,
    bool directoriesOnly = false,
    bool allowMultiple = true,
  }) => FileBrowserController(
    initialLocation: location ?? home,
    prefs: prefs,
    jobs: jobs,
    clipboard: clipboard,
    trash: trash,
    places: places,
    loader: (location) async =>
        location == kTrashLocation ? listTrash(trash) : listDirectory(location),
    searcher: (request) {
      searches.add(request);
      final events = <FileSearchEvent>[];
      walkForFiles(request, emit: events.add, mounts: const []);
      return Stream.fromIterable(events);
    },
    searchRoots: [home],
    dragSource: drag,
    filter: filter,
    directoriesOnly: directoriesOnly,
    allowMultiple: allowMultiple,
    watch: false,
  );

  void dispose() => root.deleteSync(recursive: true);
}

/// [child] under [host] and an [Overlay], as a window of the app has, in a
/// box of [size] when one is given.
Future<void> pumpBrowser(
  WidgetTester tester,
  MoonswingHost host,
  Widget child, {
  Size? size,
}) async {
  await tester.pumpWidget(
    MoonswingHostScope(
      host: host,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 14),
          child: Overlay.wrap(
            child: size == null
                ? child
                : Center(
                    child: SizedBox(
                      width: size.width,
                      height: size.height,
                      child: child,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
  await settle(tester);
}

/// Lets a read, an operation and what they rebuild all land.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> doubleClick(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.tap(finder);
  await settle(tester);
}

Future<void> rightClick(WidgetTester tester, Finder finder) async {
  await tester.tap(finder, buttons: kSecondaryButton);
  await settle(tester);
}

Future<void> withControl(
  WidgetTester tester,
  Future<void> Function() act,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await act();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(tester);
}

Future<void> withShift(WidgetTester tester, Future<void> Function() act) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await act();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await settle(tester);
}

/// A press and release of a mouse [button] over the browser.
Future<void> mouseButton(WidgetTester tester, int button) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(FileBrowser).first),
    kind: PointerDeviceKind.mouse,
    buttons: button,
  );
  await gesture.up();
  await settle(tester);
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await settle(tester);
}

/// The icon button whose tooltip is [message].
Finder iconButton(String message) => find.byWidgetPredicate(
  (widget) => widget is MoonswingIconButton && widget.tooltip == message,
);
