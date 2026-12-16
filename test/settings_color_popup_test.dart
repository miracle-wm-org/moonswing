// The colour picker as a popup window of its own, under flutter_test's
// windowing owner: a field drawn in a window the windowing API made opens its
// picker as a `PopupWindowController` hung off the swatch, not as an entry in
// that window's overlay. `settings_color_field_test.dart` is the same field
// with no such window, where the picker still floats in the overlay.

// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:ui' show FlutterView;

import 'package:flutter/src/foundation/_features.dart' show isWindowingEnabled;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/config.dart';

/// The field in a window of its own, the way Moonsettings' `main()` draws it.
Future<WindowController> pumpInWindow(
  WidgetTester tester, {
  ValueChanged<String>? onChanged,
}) async {
  final window = WidgetsBinding.instance.windowingOwner.createWindowController(
    delegate: WindowControllerDelegate(),
    resizable: true,
    size: const Size(800, 600),
  );
  addTearDown(() {
    if (!window.isDestroyed) window.destroy();
  });
  await tester.pumpWidget(
    wrapWithView: false,
    Window(
      controller: window,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 14),
          child: ThemeScope(
            theme: const ThemeConfig(),
            child: Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) => Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(40),
                      child: SettingsColorField(
                        initial: '#FF5733',
                        onChanged: (hex) => onChanged?.call(hex),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return window;
}

/// The swatch is the first [CompositedTransformTarget] in the field —
/// EditableText plants one of its own for the selection toolbar.
Finder get _swatch => find.byType(CompositedTransformTarget).first;

Finder get _picker => find.byType(SettingsColorPicker);

/// The window the picker is drawn in.
FlutterView _pickerView(WidgetTester tester) => tester.viewOf(_picker);

bool _hasView(WidgetTester tester, int viewId) =>
    tester.platformDispatcher.views.any((v) => v.viewId == viewId);

/// Lets the closed popup's window go: its view is dropped by the next frame's
/// rebuild, and with no GLib main loop under the test the destroy is at once.
Future<void> _settleTeardown(WidgetTester tester) async {
  await tester.pump();
}

void main() {
  late bool windowing;
  setUp(() {
    windowing = isWindowingEnabled;
    isWindowingEnabled = true;
  });
  tearDown(() => isWindowingEnabled = windowing);

  testWidgets('the picker opens in a popup window of its own', (tester) async {
    final window = await pumpInWindow(tester);
    expect(_picker, findsNothing);

    await tester.tap(_swatch);
    await tester.pump();
    await tester.pump();

    expect(_picker, findsOneWidget);
    final view = _pickerView(tester);
    expect(view.viewId, isNot(window.rootView.viewId),
        reason: 'the picker must not be drawn inside the settings window');
    // Hung off the swatch's window, so the compositor places it against it.
    final popup = tester
        .widget<WindowScope>(
          find.ancestor(of: _picker, matching: find.byType(WindowScope)).first,
        )
        .controller;
    expect(popup, isA<PopupWindowController>());
    expect((popup as PopupWindowController).parent, same(window));
  });

  testWidgets('a press elsewhere in the window closes it and destroys the '
      'popup window', (tester) async {
    final window = await pumpInWindow(tester);
    await tester.tap(_swatch);
    await tester.pump();
    await tester.pump();
    final popupId = _pickerView(tester).viewId;
    expect(_hasView(tester, popupId), isTrue);

    await tester.tapAt(const Offset(700, 500), view: window.rootView);
    await tester.pump();
    expect(_picker, findsNothing);

    await _settleTeardown(tester);
    expect(_hasView(tester, popupId), isFalse,
        reason: 'the popup window outlived its picker');
  });

  testWidgets('the swatch toggles it shut rather than reopening it',
      (tester) async {
    await pumpInWindow(tester);
    await tester.tap(_swatch);
    await tester.pump();
    await tester.pump();
    expect(_picker, findsOneWidget);

    await tester.tap(_swatch);
    await tester.pump();
    await _settleTeardown(tester);
    expect(_picker, findsNothing);
  });

  testWidgets('a drag inside the popup reports colours and keeps it open',
      (tester) async {
    final picked = <String>[];
    await pumpInWindow(tester, onChanged: picked.add);
    await tester.tap(_swatch);
    await tester.pump();
    await tester.pump();

    final view = _pickerView(tester);
    final square = tester.getTopLeft(_picker) + const Offset(60, 60);
    final gesture = await tester.startGesture(square, view: view);
    await tester.pump();
    await gesture.moveBy(const Offset(30, 20), view: view);
    await tester.pump();
    await gesture.up(view: view);
    await tester.pump();

    expect(picked, isNotEmpty);
    expect(_picker, findsOneWidget,
        reason: 'a press inside the popup must not dismiss it');
  });
}
