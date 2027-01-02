// The standalone host: the shell's settings read from its files, and a
// client that is not the todo board drawn through it.

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

/// A small client, standing in for any app that is not the board: a field, a
/// toggle, a dropdown and a confirm, all asked of the host.
class _Client extends StatefulWidget {
  const _Client({required this.confirmed});

  final ValueChanged<bool> confirmed;

  @override
  State<_Client> createState() => _ClientState();
}

class _ClientState extends State<_Client> {
  final TextEditingController _name = TextEditingController();
  bool _on = false;
  String _size = 'Small';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = MoonswingHost.of(context);
    return host.wrapSurface(
      context,
      Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Focus(
              onKeyEvent: (node, event) =>
                  event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.escape &&
                      MoonswingHost.of(context).dismissFloats(context)
                  ? KeyEventResult.handled
                  : KeyEventResult.ignored,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MoonswingIcon(MoonswingGlyph.search, size: 14),
                  SizedBox(
                    width: 200,
                    child: MoonswingTextField(
                      controller: _name,
                      hint: 'Name',
                      onChanged: (_) {},
                    ),
                  ),
                  MoonswingToggle(
                    value: _on,
                    onChanged: (v) => setState(() => _on = v),
                  ),
                  SizedBox(
                    width: 160,
                    child: MoonswingDropdown<String>(
                      items: const [
                        MoonswingDropdownItem(value: 'Small', label: 'Small'),
                        MoonswingDropdownItem(value: 'Large', label: 'Large'),
                      ],
                      selected: _size,
                      onSelected: (v) => setState(() => _size = v),
                    ),
                  ),
                  Text('on: $_on, size: $_size'),
                  SizedBox(
                    width: 100,
                    child: MoonswingActionButton(
                      label: 'Ask',
                      onTap: () async => widget.confirmed(
                        await showMoonswingConfirm(
                          context,
                          title: 'Sure?',
                          message: 'Really.',
                          confirmLabel: 'Yes',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('a client is drawn through the standalone host, in the theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    final answers = <bool>[];
    await tester.pumpWidget(
      MoonswingStandaloneApp(
        title: 'Test',
        settings: settings,
        child: _Client(confirmed: answers.add),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(EditableText), 'Ada');
    await tester.tap(find.byType(StandaloneToggle));
    await tester.pump();
    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();
    // The list floats; Escape closes it through the host before anything else.
    expect(find.text('Large'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Large'), findsNothing);
    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();
    expect(find.text('on: true, size: Large'), findsOneWidget);

    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(answers, [true]);

    // A theme switch in the shell restyles the client in place.
    settings.value = MoonswingSettings(
      style: styleFromTheme(const {'accent': '#112233'}),
    );
    await tester.pump();
    final style = MoonswingStyle.of(tester.element(find.byType(_Client)));
    expect(style.accent, const Color(0xFF112233));
    // The toggle eases to the new accent, then nothing animates at rest.
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a tab is lit while selected and answers a tap', (tester) async {
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    final tapped = <String>[];
    await tester.pumpWidget(
      MoonswingStandaloneApp(
        title: 'Test',
        settings: settings,
        child: Row(
          children: [
            for (final label in ['One', 'Two'])
              MoonswingTab(
                label: label,
                icon: MoonswingGlyph.gauge,
                selected: label == 'One',
                onTap: () => tapped.add(label),
              ),
          ],
        ),
      ),
    );
    final style = MoonswingSettings.defaults.style;
    Color colourOf(String label) =>
        tester.widget<Text>(find.text(label)).style!.color!;
    expect(colourOf('One'), style.accentText);
    expect(colourOf('Two'), isNot(style.accentText));

    await tester.tap(find.text('Two'));
    expect(tapped, ['Two']);
  });

  testWidgets('a tooltip shows under its target, centred on it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MoonswingStandaloneApp(
        title: 'Test',
        settings: settings,
        child: Overlay.wrap(
          child: Align(
            alignment: const Alignment(0.9, -0.5),
            child: MoonswingIconButton(
              icon: MoonswingGlyph.close,
              tooltip: 'Quit',
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    final button = find.byType(MoonswingIconButton);
    await gesture.moveTo(tester.getCenter(button));
    await tester.pump(
      kMoonswingTooltipDelay + const Duration(milliseconds: 50),
    );

    final tip = tester.getRect(find.text('Quit'));
    final target = tester.getRect(button);
    expect(tip.center.dx, moreOrLessEquals(target.center.dx, epsilon: 1));
    expect(tip.top, greaterThan(target.bottom));
    expect(tip.top, lessThan(target.bottom + 20));
  });

  group('the shell\'s settings', () {
    late Directory dir;
    // The shell's directory, whose siblings are the apps'.
    setUp(
      () => dir = Directory(
        '${Directory.systemTemp.createTempSync('moonkan_settings').path}'
        '/moonswing',
      )..createSync(),
    );
    tearDown(() => dir.parent.deleteSync(recursive: true));

    test('an app\'s tables come from its own file, before the shell\'s', () {
      File('${dir.path}/config.toml').writeAsStringSync(
        '[calendar]\nweek_start = "sunday"\n[code]\nstale_days = 3\n',
      );
      File('${dir.parent.path}/mooncal/config.toml')
        ..createSync(recursive: true)
        ..writeAsStringSync('[calendar]\nweek_start = "monday"\n');
      expect(readMoonswingSettings(dir.path).weekStart, DateTime.monday);
      // One the app has no file for is still read where it used to be.
      expect(readMoonswingConfig(dir.path)['code'], {'stale_days': 3});
    });

    test('an app\'s own file is followed from before there is one', () async {
      final heard = Completer<void>();
      final watch = watchAppConfig(
        dir.path,
        'moonlab',
        heard.complete,
        create: true,
      );
      addTearDown(() => watch?.cancel());
      File(
        '${dir.parent.path}/moonlab/config.toml',
      ).writeAsStringSync('[code]\n');
      await heard.future.timeout(const Duration(seconds: 5));
      // Another's folder is not made.
      expect(watchAppConfig(dir.path, 'mooncal', () {}), isNull);
      expect(Directory('${dir.parent.path}/mooncal').existsSync(), isFalse);
    });

    test('the active theme is read from its file, key by key', () {
      File('${dir.path}/config.toml').writeAsStringSync(
        'theme = "mine"\n[calendar]\nweek_start = "monday"\n',
      );
      Directory('${dir.path}/themes').createSync();
      File('${dir.path}/themes/mine.toml').writeAsStringSync(
        'accent = "#112233"\npopup_background = "#FAFAFA"\n'
        'divider = 7\nfont = "Inter"\nfont_size = 15.0\n'
        'slider_track = "#445566"\n',
      );
      final settings = readMoonswingSettings(dir.path);
      expect(settings.style.accent, const Color(0xFF112233));
      expect(settings.style.popupBackground, const Color(0xFFFAFAFA));
      // A wrongly typed key costs that key alone.
      expect(settings.style.divider, MoonswingSettings.defaults.style.divider);
      expect(settings.style.fontFamily, 'Inter');
      expect(settings.style.sliderTrack, const Color(0xFF445566));
      expect(settings.fontSize, 15);
      expect(settings.weekStart, DateTime.monday);
    });

    test('with no shell ever run, it is the shell\'s default', () {
      expect(readMoonswingSettings(dir.path), MoonswingSettings.defaults);
    });

    test('an accent too faint to read as text is moved until it reads', () {
      const pale = Color(0xFFEEEEEE);
      final text = readableOn(pale, const Color(0xFFFFFFFF));
      expect(text, isNot(pale));
      expect(text.computeLuminance(), lessThan(pale.computeLuminance()));
    });

    // What the shell and Moonsettings do on every write: a temporary file
    // renamed over the real one.
    void writeAtomically(String path, String text) {
      final tmp = File('$path.4242.tmp')..writeAsStringSync(text, flush: true);
      tmp.renameSync(path);
    }

    Future<MoonswingSettings> nextValue(MoonswingSettingsStore store) {
      final changed = Completer<MoonswingSettings>();
      void listener() {
        if (!changed.isCompleted) changed.complete(store.value);
      }

      store.addListener(listener);
      return changed.future
          .timeout(const Duration(seconds: 5))
          .whenComplete(() => store.removeListener(listener));
    }

    test('a theme switched by an atomic write restyles an open app', () async {
      File('${dir.path}/config.toml').writeAsStringSync('theme = "one"\n');
      Directory('${dir.path}/themes').createSync();
      File(
        '${dir.path}/themes/one.toml',
      ).writeAsStringSync('accent = "#111111"\n');
      File(
        '${dir.path}/themes/two.toml',
      ).writeAsStringSync('accent = "#222222"\n');
      final store = MoonswingSettingsStore(dir.path)..watch();
      addTearDown(store.dispose);
      expect(store.value.style.accent, const Color(0xFF111111));

      final next = nextValue(store);
      writeAtomically('${dir.path}/config.toml', 'theme = "two"\n');
      expect((await next).style.accent, const Color(0xFF222222));
    });

    test(
      'the active theme edited by an atomic write restyles an open app',
      () async {
        File('${dir.path}/config.toml').writeAsStringSync('theme = "one"\n');
        Directory('${dir.path}/themes').createSync();
        File(
          '${dir.path}/themes/one.toml',
        ).writeAsStringSync('accent = "#111111"\n');
        final store = MoonswingSettingsStore(dir.path)..watch();
        addTearDown(store.dispose);

        final next = nextValue(store);
        writeAtomically('${dir.path}/themes/one.toml', 'accent = "#333333"\n');
        expect((await next).style.accent, const Color(0xFF333333));
      },
    );

    test('a themes directory made after the app started is watched', () async {
      File('${dir.path}/config.toml').writeAsStringSync('theme = "one"\n');
      final store = MoonswingSettingsStore(dir.path)..watch();
      addTearDown(store.dispose);
      expect(store.value, MoonswingSettings.defaults);

      var next = nextValue(store);
      Directory('${dir.path}/themes').createSync();
      writeAtomically('${dir.path}/themes/one.toml', 'accent = "#111111"\n');
      expect((await next).style.accent, const Color(0xFF111111));

      next = nextValue(store);
      writeAtomically('${dir.path}/themes/one.toml', 'accent = "#444444"\n');
      expect((await next).style.accent, const Color(0xFF444444));
    });
  });

  test('every glyph has its own Font Awesome face', () {
    // A face is a code point *in a font*: Font Awesome's regular and solid
    // weights share code points, so `folder` and `folderFilled` are one code
    // point in two families.
    final faces = {
      for (final glyph in MoonswingGlyph.values)
        (fontAwesomeOf(glyph).codePoint, fontAwesomeOf(glyph).fontFamily),
    };
    expect(faces, hasLength(MoonswingGlyph.values.length));
  });

  testWidgets('a long dropdown is filtered, and opens where there is room', (
    tester,
  ) async {
    final settings = ValueNotifier(MoonswingSettings.defaults);
    addTearDown(settings.dispose);
    String? chosen;
    Widget app(Alignment place, int count) => MoonswingStandaloneApp(
      title: '',
      settings: settings,
      host: const StandaloneMoonswingHost(),
      child: Overlay.wrap(
        child: Align(
          alignment: place,
          child: SizedBox(
            width: 200,
            child: MoonswingDropdown<String>(
              items: [
                for (var i = 0; i < count; i++)
                  MoonswingDropdownItem(value: '$i', label: 'Choice $i'),
              ],
              selected: null,
              onSelected: (value) => chosen = value,
            ),
          ),
        ),
      ),
    );
    final trigger = find.byWidgetPredicate((w) => w is MoonswingDropdown);

    // Short: no field.
    await tester.pumpWidget(app(Alignment.topLeft, 3));
    await tester.tap(trigger);
    await tester.pump();
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('Choice 2'));
    await tester.pump();
    expect(chosen, '2');

    // At the foot of the window: over its trigger, only what shows built.
    await tester.pumpWidget(app(Alignment.bottomLeft, 400));
    await tester.tap(trigger);
    await tester.pump();
    await tester.pump();
    expect(find.text('Choice 399'), findsNothing);
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(
      tester.getRect(find.text('Choice 0')).bottom,
      lessThan(tester.getRect(trigger).top),
    );
    await tester.enterText(field, 'CHOICE 399');
    await tester.pump();
    await tester.tap(find.text('Choice 399'));
    await tester.pump();
    expect(chosen, '399');
    expect(field, findsNothing);

    // Nothing matching says so, and Escape closes it.
    await tester.tap(trigger);
    await tester.pump();
    await tester.pump();
    await tester.enterText(field, 'nope');
    await tester.pump();
    expect(find.text('No matches.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(field, findsNothing);
  });
}
