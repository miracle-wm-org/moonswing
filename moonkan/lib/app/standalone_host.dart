// The standalone app's side of the board's seam: the palette from the shell's
// theme file, Font Awesome for the glyphs (the shell's default pack), the
// app's own controls, and the desktop's ways of opening a link and copying.
//
// Two things the shell's host does are absent here, on purpose: there is no
// Settings › Accounts to send anyone to, and no GitHub account to draw link
// chips with — links on cards are plain links.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:moonkan/app/host_environment.dart';
import 'package:moonkan/app/moonswing_settings.dart';
import 'package:moonkan/app/standalone_controls.dart';
import 'package:moonkan/host/kanban_controls.dart';
import 'package:moonkan/host/kanban_glyph.dart';
import 'package:moonkan/host/kanban_host.dart';
import 'package:moonkan/host/kanban_style.dart';

/// [glyph] as Font Awesome draws it — the shell's default pack, glyph for
/// glyph, so the board looks the same out here as it does in the overview
/// with the default theme.
FaIconData fontAwesomeOf(KanbanGlyph glyph) => switch (glyph) {
  KanbanGlyph.add => FontAwesomeIcons.plus,
  KanbanGlyph.alignLeft => FontAwesomeIcons.alignLeft,
  KanbanGlyph.bullhorn => FontAwesomeIcons.bullhorn,
  KanbanGlyph.calendar => FontAwesomeIcons.calendar,
  KanbanGlyph.calendarDay => FontAwesomeIcons.calendarDay,
  KanbanGlyph.chevronDown => FontAwesomeIcons.chevronDown,
  KanbanGlyph.chevronLeft => FontAwesomeIcons.chevronLeft,
  KanbanGlyph.chevronRight => FontAwesomeIcons.chevronRight,
  KanbanGlyph.clock => FontAwesomeIcons.clock,
  KanbanGlyph.close => FontAwesomeIcons.xmark,
  KanbanGlyph.copy => FontAwesomeIcons.copy,
  KanbanGlyph.listCheck => FontAwesomeIcons.listCheck,
  KanbanGlyph.remove => FontAwesomeIcons.minus,
  KanbanGlyph.repeat => FontAwesomeIcons.repeat,
  KanbanGlyph.save => FontAwesomeIcons.floppyDisk,
  KanbanGlyph.search => FontAwesomeIcons.magnifyingGlass,
  KanbanGlyph.square => FontAwesomeIcons.square,
  KanbanGlyph.squareCheck => FontAwesomeIcons.squareCheck,
  KanbanGlyph.upload => FontAwesomeIcons.cloudArrowUp,
  KanbanGlyph.video => FontAwesomeIcons.video,
  KanbanGlyph.warning => FontAwesomeIcons.triangleExclamation,
};

/// Puts the app's settings above the board, so [StandaloneKanbanHost.style]
/// rebuilds whatever asked when the shell's theme changes.
class MoonswingSettingsScope
    extends InheritedNotifier<ValueNotifier<MoonswingSettings>> {
  const MoonswingSettingsScope({
    super.key,
    required ValueNotifier<MoonswingSettings> settings,
    required super.child,
  }) : super(notifier: settings);

  static MoonswingSettings? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MoonswingSettingsScope>()
      ?.notifier
      ?.value;
}

class StandaloneKanbanHost extends KanbanHost {
  const StandaloneKanbanHost({this.fallback});

  /// The settings used where no [MoonswingSettingsScope] is above — a test.
  final MoonswingSettings? fallback;

  MoonswingSettings _settings(BuildContext context) =>
      MoonswingSettingsScope.maybeOf(context) ??
      fallback ??
      MoonswingSettings.defaults;

  @override
  KanbanStyle style(BuildContext context) => _settings(context).style;

  @override
  Widget icon(
    BuildContext context,
    KanbanGlyph glyph, {
    required double size,
    Color? color,
  }) => FaIcon(fontAwesomeOf(glyph), size: size, color: color);

  @override
  Widget actionButton(BuildContext context, KanbanActionButton spec) =>
      StandaloneActionButton(spec);

  @override
  Widget banner(BuildContext context, KanbanBanner spec) =>
      StandaloneBanner(spec);

  @override
  Widget dropdown<T>(BuildContext context, KanbanDropdown<T> spec) =>
      StandaloneDropdown<T>(spec);

  @override
  Widget hint(BuildContext context, KanbanHint spec) {
    final theme = style(context);
    return Text(
      spec.text,
      style: TextStyle(
        fontSize: KanbanFontSizes.secondary,
        color: theme.popupForeground.withValues(alpha: 0.55),
      ),
    );
  }

  @override
  Widget iconButton(BuildContext context, KanbanIconButton spec) =>
      StandaloneIconButton(spec);

  @override
  Widget optionButton(BuildContext context, KanbanOptionButton spec) =>
      StandaloneOptionButton(spec);

  @override
  Widget textField(BuildContext context, KanbanTextField spec) =>
      StandaloneTextField(spec);

  @override
  Widget toggle(BuildContext context, KanbanToggle spec) =>
      StandaloneToggle(spec);

  @override
  Widget tooltip(BuildContext context, KanbanTooltip spec) =>
      StandaloneTooltip(spec);

  @override
  Widget datePickerButton(BuildContext context, KanbanDatePickerButton spec) =>
      StandaloneDatePickerButton(spec, weekStart: weekStart(context));

  @override
  Widget list(BuildContext context, KanbanList spec) => StandaloneList(spec);

  @override
  Widget listAddField(BuildContext context, KanbanListAddField spec) =>
      StandaloneListAddField(spec);

  @override
  Widget menuCard(BuildContext context, KanbanMenuCard spec) =>
      StandaloneMenuCard(spec);

  @override
  Widget popupCard(BuildContext context, KanbanPopupCard spec) =>
      StandaloneCard(child: spec.child);

  @override
  Widget searchField(BuildContext context, KanbanSearchField spec) =>
      StandaloneSearchField(spec);

  @override
  Widget loadingIndicator(BuildContext context, KanbanLoadingIndicator spec) =>
      StandaloneSpinner(size: spec.size);

  @override
  Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    String? warning,
  }) => showStandaloneConfirm(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    warning: warning,
  );

  @override
  int weekStart(BuildContext context) => _settings(context).weekStart;

  @override
  bool dismissFloats(BuildContext context) => StandaloneFloats.dismissTop();

  /// `xdg-open`, detached, so the app it starts outlives this one — and with
  /// the host's environment, not the snap's (see `host_environment.dart`).
  @override
  bool openUri(String uri) {
    Process.start(
      'xdg-open',
      [uri],
      mode: ProcessStartMode.detached,
      environment: hostEnvironment(Platform.environment),
      includeParentEnvironment: false,
    ).then(
      (_) {},
      onError: (Object e) => debugPrint('moonkan: could not open $uri: $e'),
    );
    return true;
  }

  /// A normal window, so Flutter's own clipboard reaches the compositor —
  /// unlike the shell's layer surfaces, which need `wl-copy`.
  @override
  Future<KanbanCopyResult> copyText(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return KanbanCopyResult.copied;
    } catch (_) {
      return KanbanCopyResult.failed;
    }
  }

  @override
  String get copyToolCommand => 'The clipboard';
}
