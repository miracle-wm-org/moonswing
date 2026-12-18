import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonsettings/app/moonsettings_app.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonsettings/settings/settings_search_bar.dart';
import 'package:moonsettings/settings/settings_view.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// The window's content, opened on a page id no page answers to — so no page reaches a
/// system service from a test — with its sidebar, header and search.
Future<void> _pump(WidgetTester tester, {bool notMiracle = false}) async {
  tester.view.physicalSize = const Size(1180, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      // The app's own window, at half the type: the test font draws every
      // glyph a full em wide, which "Window Manager" does not fit the
      // sidebar in at the shell's size.
      builder: (context, _) => ThemeProvider(
        theme: ValueNotifier(const ThemeConfig(fontSize: 6.5)),
        child: MoonsettingsHome(
          notMiracle: ValueNotifier(notMiracle),
          route: const SettingsRoute(category: 'none'),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('the header, the search and every sidebar page', (tester) async {
    await _pump(tester);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byType(SettingsSearchBar), findsOneWidget);
    expect(find.byType(SettingsSidebar), findsOneWidget);
    for (final label in [
      'Network',
      'Bluetooth',
      'Display',
      'Audio',
      'Keyboard',
      'Power',
      'Default Apps',
      'Accounts',
      'Shell',
      'Window Manager',
      'My Computer',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('the window is the layout every Moonswing app shares', (
    tester,
  ) async {
    await _pump(tester);
    // The header carries the title and the search; the sidebar is the
    // shared one and folds to its icons.
    final header = find.byType(MoonswingAppHeader);
    expect(header, findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.byType(SettingsSearchBar)),
      findsOneWidget,
    );
    expect(find.byType(MoonswingSidebar<String>), findsOneWidget);
    await tester.tap(find.text('Collapse'));
    await tester.pump();
    expect(find.text('Network'), findsNothing);
    expect(
      tester.getSize(find.byType(MoonswingSidebar<String>)).width,
      kMoonswingSidebarCollapsedWidth,
    );
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is MoonswingTooltip && w.message == 'Expand',
      ),
    );
    await tester.pump();
    expect(find.text('Network'), findsOneWidget);
  });

  testWidgets('Ctrl+F takes the keyboard to the search', (tester) async {
    await _pump(tester);
    final field = find.descendant(
      of: find.byType(SettingsSearchBar),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
  });

  testWidgets('on another compositor the Window Manager page is not offered', (
    tester,
  ) async {
    await _pump(tester, notMiracle: true);
    String? picked;
    // The sidebar reports a click to the window; a greyed row reports none.
    final sidebar = tester.widget<SettingsSidebar>(
      find.byType(SettingsSidebar),
    );
    expect(sidebar.selectedCategory, 'none');
    await tester.tap(find.text('Window Manager'), warnIfMissed: false);
    await tester.pump();
    picked = tester
        .widget<SettingsSidebar>(find.byType(SettingsSidebar))
        .selectedCategory;
    expect(picked, 'none');
  });

  testWidgets('the mouse\'s back and forward buttons step through the pages '
      'shown', (tester) async {
    await _pump(tester);
    // Pages no page answers to, so none reaches a system service.
    String shown() => tester
        .widget<SettingsSidebar>(find.byType(SettingsSidebar))
        .selectedCategory;
    Future<void> pick(String category) async {
      tester
          .widget<SettingsSidebar>(find.byType(SettingsSidebar))
          .onCategorySelected(category);
      await tester.pump();
    }

    Future<void> button(int button) async {
      final gesture = await tester.startGesture(
        const Offset(700, 400),
        kind: PointerDeviceKind.mouse,
        buttons: button,
      );
      await gesture.up();
      await tester.pump();
    }

    await pick('first');
    await pick('second');
    await button(kBackMouseButton);
    expect(shown(), 'first');
    await button(kBackMouseButton);
    expect(shown(), 'none');
    await button(kForwardMouseButton);
    expect(shown(), 'first');
    await pick('third');
    await button(kForwardMouseButton);
    expect(shown(), 'third');
  });

  test('a route into the Window Manager lands on Network off Miracle', () {
    const route = SettingsRoute(category: 'miracle');
    expect(initialSettingsCategory(route), 'miracle');
    expect(initialSettingsCategory(route, notMiracle: true), 'network');
    expect(initialSettingsCategory(null), 'network');
  });
}
