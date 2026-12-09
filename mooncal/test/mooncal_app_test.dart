import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mooncal/app/mooncal_app.dart';
import 'package:moonswing_core/theme/theme_config.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_host/moonswing_host.dart';

/// The window's content around a stand-in calendar — the real one reads the
/// shell's config, which no widget test initialises — with [open] answering
/// the header's button.
Future<void> _pump(
  WidgetTester tester, {
  required Future<String?> Function() open,
}) async {
  tester.view.physicalSize = const Size(1180, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      builder: (context, _) => ThemeProvider(
        theme: ValueNotifier(const ThemeConfig(fontSize: 6.5)),
        child: MooncalHome(
          openSettings: open,
          calendar: const Center(child: Text('the calendar')),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('the header, its settings button and the calendar', (
    tester,
  ) async {
    await _pump(tester, open: () async => null);
    final header = find.byType(MoonswingAppHeader);
    expect(header, findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.text('Mooncal')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('Calendar settings')),
      findsOneWidget,
    );
    expect(find.text('the calendar'), findsOneWidget);
  });

  testWidgets('the button opens Moonsettings, and says nothing when it did', (
    tester,
  ) async {
    var opened = 0;
    await _pump(
      tester,
      open: () async {
        opened++;
        return null;
      },
    );
    await tester.tap(find.text('Calendar settings'));
    await tester.pump();
    expect(opened, 1);
    expect(find.byType(MoonswingBanner), findsNothing);
  });

  testWidgets('a Moonsettings that cannot be opened is a banner saying where '
      'the settings are', (tester) async {
    String? problem = 'Moonsettings is not installed.';
    await _pump(tester, open: () async => problem);
    await tester.tap(find.text('Calendar settings'));
    await tester.pump();
    final banner = find.byType(MoonswingBanner);
    expect(banner, findsOneWidget);
    final message = tester.widget<MoonswingBanner>(banner).message;
    expect(message, startsWith('Moonsettings is not installed.'));
    expect(message, contains('Settings › Shell › Calendar'));

    // Dismissed, it goes; and a later press that works clears it too.
    await tester.tap(find.text('Dismiss'));
    await tester.pump();
    expect(banner, findsNothing);

    await tester.tap(find.text('Calendar settings'));
    await tester.pump();
    expect(banner, findsOneWidget);
    problem = null;
    await tester.tap(find.text('Calendar settings'));
    await tester.pump();
    expect(banner, findsNothing);
  });
}
