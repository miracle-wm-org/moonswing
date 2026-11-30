// The standalone host: the shell's settings read from its files, and a
// client that is not the todo board drawn through it.

import 'dart:io';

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

  group('the shell\'s settings', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('moonkan_settings'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('the active theme is read from its file, key by key', () {
      File('${dir.path}/config.toml').writeAsStringSync(
        'theme = "mine"\n[calendar]\nweek_start = "monday"\n',
      );
      Directory('${dir.path}/themes').createSync();
      File('${dir.path}/themes/mine.toml').writeAsStringSync(
        'accent = "#112233"\npopup_background = "#FAFAFA"\n'
        'divider = 7\nfont = "Inter"\nfont_size = 15.0\n',
      );
      final settings = readMoonswingSettings(dir.path);
      expect(settings.style.accent, const Color(0xFF112233));
      expect(settings.style.popupBackground, const Color(0xFFFAFAFA));
      // A wrongly typed key costs that key alone.
      expect(settings.style.divider, MoonswingSettings.defaults.style.divider);
      expect(settings.style.fontFamily, 'Inter');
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
  });

  test('every glyph has its own Font Awesome face', () {
    final faces = {
      for (final glyph in MoonswingGlyph.values) fontAwesomeOf(glyph).codePoint,
    };
    expect(faces, hasLength(MoonswingGlyph.values.length));
  });
}
