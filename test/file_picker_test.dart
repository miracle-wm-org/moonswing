// Moonfile's chooser as the shell draws it: under the shell's host, in the
// window the root makes for a surface that cannot float one itself, and with
// the same idea of "an image" the wallpaper code has.
//
// What the browser does to a folder is Moonfile's own suite
// (`moonfile/test/`), run under the standalone host; this is the half only
// the shell can test.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_kind.dart';
import 'package:moonfile/picker.dart';
import 'package:moonswing/shell_host.dart';
import 'package:moonswing_core/media_paths.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_host/moonswing_host.dart';

void main() {
  group('the shared filters', () {
    // The chooser cannot import the shell's lists, so it carries copies; a
    // wallpaper the picker offers and the shell then refuses is the bug
    // these stop.
    test('images are what the shell calls an image', () {
      expect(FilePickerFilter.images.extensions, imageExtensions);
    });

    test('videos are what the shell plays', () {
      expect(FilePickerFilter.videos.extensions, videoExtensions);
    });

    test('wallpapers are both', () {
      expect(FilePickerFilter.wallpapers.extensions, {
        ...imageExtensions,
        ...videoExtensions,
      });
    });

    test('desktop entries, whatever the case', () {
      expect(FilePickerFilter.desktopEntries.matches('/a/firefox.desktop'), isTrue);
      expect(FilePickerFilter.desktopEntries.matches('/a/Foo.DESKTOP'), isTrue);
      expect(FilePickerFilter.desktopEntries.matches('/a/notes.txt'), isFalse);
    });
  });

  test('every icon a file can be drawn with is one the shell has', () {
    for (final family in FileFamily.values) {
      expect(kShellGlyphOf[family.glyph], isNotNull, reason: family.name);
    }
  });

  group('FilePickerWindow under the shell host', () {
    late Directory root;

    setUp(() {
      FileBrowserController.debugReadInline = true;
      root = Directory.systemTemp.createTempSync('shell-file-picker');
      Directory('${root.path}/Wallpapers').createSync();
      File('${root.path}/moon.png').writeAsBytesSync(const [1]);
      File('${root.path}/notes.txt').writeAsStringSync('x');
    });

    tearDown(() {
      FileBrowserController.debugReadInline = false;
      root.deleteSync(recursive: true);
    });

    Future<void> pump(
      WidgetTester tester,
      FilePickerRequest request,
      ValueChanged<List<String>?> onResult,
    ) async {
      await tester.pumpWidget(
        MoonswingHostScope(
          host: const ShellMoonswingHost(),
          child: ThemeScope(
            theme: const ThemeConfig(),
            child: MediaQuery(
              data: const MediaQueryData(size: Size(800, 600)),
              child: FilePickerWindow(request: request, onResult: onResult),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('shows the folder, filtered, and answers with a double click', (
      tester,
    ) async {
      List<String>? picked;
      await pump(
        tester,
        FilePickerRequest(
          filters: const [FilePickerFilter.images, FilePickerFilter.all],
          allowMultiple: false,
          initialDirectory: root.path,
        ),
        (paths) => picked = paths,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(FileBrowser), findsOneWidget);
      expect(find.text('Select a file'), findsOneWidget);
      expect(find.text('moon.png'), findsOneWidget);
      expect(find.text('Wallpapers'), findsWidgets);
      expect(find.text('notes.txt'), findsNothing);

      await tester.tap(find.text('moon.png'));
      await tester.tap(find.text('moon.png'));
      await tester.pump();
      expect(picked, ['${root.path}/moon.png']);
    });

    testWidgets('Escape cancels, so the overlay window can come down', (
      tester,
    ) async {
      var answered = false;
      List<String>? picked = const ['unset'];
      await pump(
        tester,
        FilePickerRequest(initialDirectory: root.path, allowDirectories: true),
        (paths) {
          answered = true;
          picked = paths;
        },
      );
      expect(find.text('Use this folder'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(answered, isTrue);
      expect(picked, isNull);
    });
  });
}
