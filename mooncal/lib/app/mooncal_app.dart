// Mooncal's window: the shell's calendar — the same `CalendarTab` the
// overview shows on its Calendar tab — under the header every Moonswing app
// has, in the shell's own theme. Its events come through the same stores and
// accounts the shell's do, and what it shows is chosen in Moonsettings, which
// the header's "Calendar settings" opens on Shell › Calendar — the button the
// overview draws as the calendar's own ⚙, named here where there is room.

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:moonsettings/app/moonsettings_host.dart';
import 'package:moonsettings/settings/controls.dart';
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/tab_focus_traversal.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:mooncal/app/moonsettings_launcher.dart';
import 'package:mooncal/calendar/calendar_tab.dart';

class MooncalApp extends StatelessWidget {
  const MooncalApp({super.key, this.openSettings = openCalendarSettings});

  /// Opens Moonsettings on Shell › Calendar; injected by tests.
  final CalendarSettingsOpener openSettings;

  @override
  Widget build(BuildContext context) => WidgetsApp(
    title: 'Mooncal',
    color: const Color(0xFF000000),
    debugShowCheckedModeBanner: false,
    // Inside the app, whose MediaQuery the theme's text scale is applied to.
    builder: (context, _) =>
        ThemeProvider(child: MooncalHome(openSettings: openSettings)),
  );
}

/// The header and the calendar, in one window.
class MooncalHome extends StatefulWidget {
  const MooncalHome({
    super.key,
    this.openSettings = openCalendarSettings,
    this.calendar,
  });

  final CalendarSettingsOpener openSettings;

  /// The calendar to show, or null for the real one: [CalendarTab] over the
  /// shell's config and stores. Injected by tests.
  final Widget? calendar;

  @override
  State<MooncalHome> createState() => _MooncalHomeState();
}

class _MooncalHomeState extends State<MooncalHome> {
  /// Why Moonsettings could not be opened, until dismissed or a later press
  /// opens it.
  String? _problem;

  // The calendar lives in an Overlay so its floats — an event's details, the
  // time zone search — have a root overlay to go into, as they do over the
  // overview's panel. Overlay does not rebuild its initial entries on
  // setState, so the entry is marked when the banner comes or goes.
  late final OverlayEntry _entry = OverlayEntry(builder: _buildPage);

  Future<void> _openSettings() async {
    final problem = await widget.openSettings();
    if (!mounted || problem == _problem) return;
    _problem = problem;
    _entry.markNeedsBuild();
  }

  void _dismiss() {
    _problem = null;
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    return TabFocusTraversal(
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 14,
          color: theme.popupForeground,
        ),
        // The shell's theme and icon pack, for everything drawn through the
        // host — the header this window shares with every app first.
        // Moonsettings' host, since it is that: the standalone one, in the
        // shell's style.
        child: MoonswingHostScope(
          host: const MoonsettingsHost(),
          // Everything floating over the calendar paints opaque, as it does
          // over the overview's panel.
          child: OpaquePopupScope(
            child: ColoredBox(
              color: opaquePopupFill(theme),
              child: Overlay(initialEntries: [_entry]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final problem = _problem;
    final calendar = widget.calendar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoonswingAppHeader(
          title: 'Mooncal',
          trailing: SettingsActionButton(
            key: const ValueKey('open calendar settings'),
            label: 'Calendar settings',
            icon: ShellGlyph.settings,
            compact: true,
            onTap: () => unawaited(_openSettings()),
          ),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: MoonswingBanner(
              title: 'Could not open the calendar settings',
              message:
                  '$problem They are Settings › Shell › Calendar in Moonswing '
                  '— or [calendar], [google] and [caldav] in '
                  '~/.config/moonswing/config.toml, which Mooncal follows as '
                  'it changes.',
              action: MoonswingActionButton(
                label: 'Dismiss',
                compact: true,
                onTap: _dismiss,
              ),
            ),
          ),
        Expanded(
          child:
              calendar ??
              // A window of its own: showing whenever it is open. No ⚙ of its
              // own, since the header has the button.
              const CalendarTab(active: true),
        ),
      ],
    );
  }
}
