// Settings › My Computer: what the machine is, each value copied on its own.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/loading_indicator.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/my_computer.dart';
import 'package:moonsettings/settings/my_computer/input_devices.dart';
import 'package:moonsettings/settings/my_computer/system_info.dart';
import 'package:moonswing/scopes.dart';

import 'glyph_finder.dart';

void main() {
  const info = SystemInfo(
    cpuModel: 'AMD Ryzen 7 7840U',
    cpuCores: '16',
    totalMemory: '32.0 GB',
    kernel: '6.8.0-generic',
    hostname: 'gracebox',
    inputDevices: [
      InputDevice(kind: InputDeviceKind.keyboard, name: 'AT Keyboard'),
    ],
  );

  Future<List<String>> pump(
    WidgetTester tester, {
    Future<SystemInfo> Function()? read,
    ClipboardResult result = ClipboardResult.copied,
  }) async {
    final copied = <String>[];
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeScope(
          theme: const ThemeConfig(),
          // Tooltips float in the root overlay, as they do in the window.
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => MyComputerSettingsPage(
                  read: read ?? () async => info,
                  copy: (text) async {
                    copied.add(text);
                    return result;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return copied;
  }

  testWidgets('lays out every section and row of the machine', (tester) async {
    await pump(tester);
    expect(find.text('My Computer'), findsOneWidget);
    for (final section in systemInfoSections(info)) {
      expect(find.text(section.title), findsOneWidget, reason: section.title);
      for (final row in section.rows) {
        expect(find.text(row.label), findsWidgets, reason: row.label);
      }
    }
    // The reported values are copyable; the rest are an em dash, which is
    // not.
    final reported = <String>[
      for (final section in systemInfoSections(info))
        for (final row in section.rows)
          ?row.value,
    ];
    expect(find.byType(SettingsCopyableText), findsNWidgets(reported.length));
    for (final value in reported) {
      expect(
        find.widgetWithText(SettingsCopyableText, value),
        findsOneWidget,
        reason: value,
      );
    }
    expect(find.text('—'), findsWidgets);
    expect(find.text('Copy all'), findsNothing);
  });

  testWidgets('a click copies that value alone, and says so', (tester) async {
    final copied = await pump(tester);

    await tester.tap(find.text('6.8.0-generic'));
    await tester.pump();

    expect(copied, ['6.8.0-generic']);
    expect(findGlyph(ShellGlyph.check), findsOneWidget);

    // The tick has its moment, then the copy icon is back — and no timer is
    // left behind.
    await tester.pump(kSettingsCopiedFlash);
    expect(findGlyph(ShellGlyph.check), findsNothing);

    await tester.tap(find.text('AT Keyboard'));
    await tester.pump();
    expect(copied, ['6.8.0-generic', 'AT Keyboard']);
    await tester.pump(kSettingsCopiedFlash);
  });

  testWidgets('a copy that did not land stays a warning', (tester) async {
    await pump(tester, result: ClipboardResult.unavailable);

    await tester.tap(find.text('gracebox'));
    await tester.pump();
    await tester.pump(kSettingsCopiedFlash);

    expect(findGlyph(ShellGlyph.warning), findsOneWidget);
    final tooltip = tester.widget<SettingsTooltip>(
      find.ancestor(
        of: find.text('gracebox'),
        matching: find.byType(SettingsTooltip),
      ),
    );
    expect(tooltip.message, 'Install $kClipboardPackage to copy it');
  });

  testWidgets('shows a loader until the machine has been read', (tester) async {
    await pump(tester, read: () => Completer<SystemInfo>().future);
    expect(find.byType(LoadingIndicator), findsOneWidget);
    expect(find.byType(SettingsCopyableText), findsNothing);
  });
}
