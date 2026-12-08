// The chooser: the same browser, asked a question.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/picker.dart';

import 'browser_harness.dart';

void main() {
  late BrowserFixture fixture;
  FileBrowserController? controller;

  /// The chooser's answer: unset until it gives one, then the paths or null.
  Object? answer = _unanswered;

  setUp(() {
    fixture = BrowserFixture();
    answer = _unanswered;
    File(fixture.p('home/photo.png')).writeAsBytesSync(const [1, 2, 3]);
    File(fixture.p('home/clip.mp4')).writeAsBytesSync(const [1, 2, 3]);
  });
  tearDown(() {
    controller?.dispose();
    controller = null;
    FileBrowserController.debugReadInline = false;
    fixture.dispose();
  });

  Future<void> open(
    WidgetTester tester,
    FilePickerRequest request, {
    Size? size,
  }) async {
    controller = fixture.controller(
      filter: request.filters.isEmpty ? null : request.filters.first,
      directoriesOnly: request.directoriesOnly,
      allowMultiple: request.multiple,
    );
    await pumpBrowser(
      tester,
      fixture.host,
      FileBrowser(
        controller: controller,
        request: request,
        onResult: (paths) => answer = paths,
      ),
      size: size,
    );
  }

  Finder tile(String name) =>
      find.byKey(ValueKey('${controller!.location}/$name'));
  List<String> shown() => [for (final e in controller!.visible) e.name];

  testWidgets('shows the files the filter passes, and every folder', (
    tester,
  ) async {
    await open(
      tester,
      const FilePickerRequest(
        filters: [FilePickerFilter.images, FilePickerFilter.all],
        allowMultiple: false,
      ),
    );
    expect(find.text('Select a file'), findsOneWidget);
    expect(shown(), ['Documents', 'Pictures', 'photo.png']);
    // Nothing is chosen out of the trash.
    expect(find.text('Trash'), findsNothing);

    await tester.tap(find.text('Images'));
    await settle(tester);
    await tester.tap(find.text('All files'));
    await settle(tester);
    expect(shown(), contains('notes.txt'));
    expect(find.text('All files'), findsOneWidget);
  });

  testWidgets('answers with what is selected', (tester) async {
    await open(tester, const FilePickerRequest());
    // Nothing selected: nothing to answer with.
    await tester.tap(find.text('Select'));
    await settle(tester);
    expect(answer, _unanswered);

    await tester.tap(tile('notes.txt'));
    await settle(tester);
    await withControl(tester, () => tester.tap(tile('photo.png')));
    await tester.tap(find.text('Select'));
    await settle(tester);
    expect(answer, [fixture.p('home/notes.txt'), fixture.p('home/photo.png')]);
  });

  testWidgets(
    'a double click on a file answers with it; on a folder, opens it',
    (tester) async {
      await open(tester, const FilePickerRequest(allowMultiple: false));
      await doubleClick(tester, tile('Documents'));
      expect(answer, _unanswered);
      expect(controller!.location, fixture.p('home/Documents'));
      await doubleClick(tester, tile('plan.md'));
      expect(answer, [fixture.p('home/Documents/plan.md')]);
    },
  );

  testWidgets(
    'a selected folder is opened, not chosen, when files are asked for',
    (tester) async {
      await open(tester, const FilePickerRequest());
      await tester.tap(tile('Documents'));
      await settle(tester);
      await tester.tap(find.text('Open'));
      await settle(tester);
      expect(answer, _unanswered);
      expect(controller!.location, fixture.p('home/Documents'));
    },
  );

  testWidgets('Cancel answers with nothing', (tester) async {
    await open(tester, const FilePickerRequest());
    await tester.tap(find.text('Cancel'));
    expect(answer, isNull);
  });

  testWidgets('Escape cancels, under the title it was given', (tester) async {
    await open(tester, const FilePickerRequest(title: 'Pick a wallpaper'));
    expect(find.text('Pick a wallpaper'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(answer, isNull);
  });

  testWidgets('with folders allowed, the folder being shown is an answer', (
    tester,
  ) async {
    await open(tester, const FilePickerRequest(allowDirectories: true));
    await tester.tap(find.text('Use this folder'));
    await settle(tester);
    expect(answer, [fixture.home]);
  });

  testWidgets('with folders allowed, a selected folder is chosen', (
    tester,
  ) async {
    await open(tester, const FilePickerRequest(allowDirectories: true));
    await tester.tap(tile('Pictures'));
    await settle(tester);
    await tester.tap(find.text('Select'));
    expect(answer, [fixture.p('home/Pictures')]);
  });

  testWidgets('a chooser for folders shows no files', (tester) async {
    await open(
      tester,
      const FilePickerRequest(directoriesOnly: true, allowMultiple: false),
    );
    expect(find.text('Select a folder'), findsOneWidget);
    expect(shown(), ['Documents', 'Pictures']);
    await doubleClick(tester, tile('Documents'));
    expect(find.text('There are no folders in here.'), findsOneWidget);
    await tester.tap(find.text('Use this folder'));
    expect(answer, [fixture.p('home/Documents')]);
  });

  testWidgets('a save answers with the name typed, in the folder shown', (
    tester,
  ) async {
    await open(
      tester,
      const FilePickerRequest(save: true, suggestedName: 'draft.txt'),
    );
    expect(find.text('Save as'), findsOneWidget);
    final field = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(field).controller.text, 'draft.txt');
    await doubleClick(tester, tile('Documents'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(answer, [fixture.p('home/Documents/draft.txt')]);
  });

  testWidgets('a save over a file asks first', (tester) async {
    await open(tester, const FilePickerRequest(save: true));
    // Clicking a file takes its name.
    await tester.tap(tile('notes.txt'));
    await settle(tester);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text,
      'notes.txt',
    );
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Replace “notes.txt”?'), findsOneWidget);
    expect(answer, _unanswered);
    await tester.tap(find.text('Cancel').last);
    await settle(tester);
    expect(answer, _unanswered);

    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.tap(find.text('Replace'));
    await settle(tester);
    expect(answer, [fixture.p('home/notes.txt')]);
  });

  testWidgets('a save refuses a name that is not one', (tester) async {
    await open(tester, const FilePickerRequest(save: true));
    await tester.enterText(find.byType(EditableText).last, 'a/b');
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(answer, _unanswered);
    expect(find.text('A name cannot contain “/”.'), findsOneWidget);
  });

  testWidgets('fits the smallest card it is given', (tester) async {
    await open(
      tester,
      const FilePickerRequest(
        filters: [FilePickerFilter.wallpapers, FilePickerFilter.all],
        save: true,
      ),
      size: const Size(520, 320),
    );
    expect(tester.takeException(), isNull);
  });

  group('showFilePicker', () {
    Future<Future<List<String>?>> show(
      WidgetTester tester, {
      List<FilePickerFilter> filters = const [],
      bool allowMultiple = true,
    }) async {
      FileBrowserController.debugReadInline = true;
      late BuildContext context;
      await pumpBrowser(
        tester,
        fixture.host,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      );
      final result = showFilePicker(
        context,
        filters: filters,
        allowMultiple: allowMultiple,
        initialDirectory: fixture.home,
      );
      await settle(tester);
      return result;
    }

    testWidgets('floats the chooser and resolves to the choice', (
      tester,
    ) async {
      final result = await show(
        tester,
        filters: const [FilePickerFilter.images],
        allowMultiple: false,
      );
      expect(find.byType(FilePickerCard), findsOneWidget);
      expect(find.text('photo.png'), findsOneWidget);
      expect(find.text('notes.txt'), findsNothing);
      await doubleClick(tester, find.text('photo.png'));
      expect(await result, [fixture.p('home/photo.png')]);
      expect(find.byType(FilePickerCard), findsNothing);
    });

    testWidgets('a click on the scrim cancels', (tester) async {
      final result = await show(tester);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      expect(await result, isNull);
      expect(find.byType(FilePickerCard), findsNothing);
    });

    testWidgets(
      'a start that is gone falls back to home rather than an error',
      (tester) async {
        FileBrowserController.debugReadInline = true;
        await pumpBrowser(
          tester,
          fixture.host,
          FilePickerCard(
            request: FilePickerRequest(
              initialDirectory: fixture.p('home/nowhere'),
            ),
            onResult: (_) {},
          ),
        );
        expect(find.text('This folder could not be opened'), findsNothing);
      },
    );
  });

  test('a request words its own title', () {
    expect(const FilePickerRequest().effectiveTitle, 'Select files');
    expect(
      const FilePickerRequest(allowMultiple: false).effectiveTitle,
      'Select a file',
    );
    expect(
      const FilePickerRequest(directoriesOnly: true).effectiveTitle,
      'Select folders',
    );
    expect(const FilePickerRequest(save: true).effectiveTitle, 'Save as');
    expect(const FilePickerRequest(save: true).multiple, isFalse);
    expect(
      const FilePickerRequest(filters: [FilePickerFilter.all]),
      const FilePickerRequest(filters: [FilePickerFilter.all]),
    );
  });
}

const Object _unanswered = Object();
