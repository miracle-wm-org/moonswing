// The host for a client running as an app of its own, outside the shell: the
// palette from the shell's theme file, Font Awesome for the glyphs (the
// shell's default pack), controls of its own, the desktop's ways of opening a
// link and copying, and the session's notification daemon.
//
// Two things the shell's host does are absent here, on purpose: there is no
// Settings › Accounts to send anyone to, and no GitHub account to draw link
// chips with — links are plain links.
//
// `MoonswingStandaloneApp` (`app.dart`) puts it, and the settings it reads,
// above a client; that is all a standalone client needs.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

/// [glyph] as Font Awesome draws it — the shell's default pack, glyph for
/// glyph, so a client looks the same out here as it does in the shell with
/// the default theme.
FaIconData fontAwesomeOf(MoonswingGlyph glyph) => switch (glyph) {
  MoonswingGlyph.add => FontAwesomeIcons.plus,
  MoonswingGlyph.alignLeft => FontAwesomeIcons.alignLeft,
  MoonswingGlyph.arrowDown => FontAwesomeIcons.arrowDown,
  MoonswingGlyph.arrowLeft => FontAwesomeIcons.arrowLeft,
  MoonswingGlyph.arrowRight => FontAwesomeIcons.arrowRight,
  MoonswingGlyph.arrowUp => FontAwesomeIcons.arrowUp,
  MoonswingGlyph.ban => FontAwesomeIcons.ban,
  MoonswingGlyph.bell => FontAwesomeIcons.bell,
  MoonswingGlyph.bluetooth => FontAwesomeIcons.bluetooth,
  MoonswingGlyph.bullhorn => FontAwesomeIcons.bullhorn,
  MoonswingGlyph.calendar => FontAwesomeIcons.calendar,
  MoonswingGlyph.calendarDay => FontAwesomeIcons.calendarDay,
  MoonswingGlyph.caretDown => FontAwesomeIcons.caretDown,
  MoonswingGlyph.caretUp => FontAwesomeIcons.caretUp,
  MoonswingGlyph.check => FontAwesomeIcons.check,
  MoonswingGlyph.checkDouble => FontAwesomeIcons.checkDouble,
  MoonswingGlyph.chevronDown => FontAwesomeIcons.chevronDown,
  MoonswingGlyph.chevronLeft => FontAwesomeIcons.chevronLeft,
  MoonswingGlyph.chevronRight => FontAwesomeIcons.chevronRight,
  MoonswingGlyph.chevronUp => FontAwesomeIcons.chevronUp,
  MoonswingGlyph.circleCheck => FontAwesomeIcons.circleCheck,
  MoonswingGlyph.circleDot => FontAwesomeIcons.circleDot,
  MoonswingGlyph.circlePlay => FontAwesomeIcons.circlePlay,
  MoonswingGlyph.clipboard => FontAwesomeIcons.clipboard,
  MoonswingGlyph.clock => FontAwesomeIcons.clock,
  MoonswingGlyph.close => FontAwesomeIcons.xmark,
  MoonswingGlyph.code => FontAwesomeIcons.code,
  MoonswingGlyph.comments => FontAwesomeIcons.comments,
  MoonswingGlyph.commit => FontAwesomeIcons.codeCommit,
  MoonswingGlyph.copy => FontAwesomeIcons.copy,
  MoonswingGlyph.cut => FontAwesomeIcons.scissors,
  MoonswingGlyph.display => FontAwesomeIcons.display,
  MoonswingGlyph.duplicate => FontAwesomeIcons.solidClone,
  MoonswingGlyph.edit => FontAwesomeIcons.pen,
  MoonswingGlyph.equals => FontAwesomeIcons.equals,
  MoonswingGlyph.function => FontAwesomeIcons.squareRootVariable,
  MoonswingGlyph.externalLink => FontAwesomeIcons.arrowUpRightFromSquare,
  MoonswingGlyph.eye => FontAwesomeIcons.solidEye,
  MoonswingGlyph.eyeSlash => FontAwesomeIcons.solidEyeSlash,
  MoonswingGlyph.file => FontAwesomeIcons.file,
  MoonswingGlyph.fileArchive => FontAwesomeIcons.fileZipper,
  MoonswingGlyph.fileAudio => FontAwesomeIcons.fileAudio,
  MoonswingGlyph.fileCode => FontAwesomeIcons.fileCode,
  MoonswingGlyph.fileImage => FontAwesomeIcons.fileImage,
  MoonswingGlyph.filePdf => FontAwesomeIcons.filePdf,
  MoonswingGlyph.fileText => FontAwesomeIcons.fileLines,
  MoonswingGlyph.fileVideo => FontAwesomeIcons.fileVideo,
  MoonswingGlyph.film => FontAwesomeIcons.film,
  MoonswingGlyph.folder => FontAwesomeIcons.folder,
  MoonswingGlyph.folderFilled => FontAwesomeIcons.solidFolder,
  MoonswingGlyph.folderOpen => FontAwesomeIcons.folderOpen,
  MoonswingGlyph.gauge => FontAwesomeIcons.gaugeHigh,
  MoonswingGlyph.gridLarge => FontAwesomeIcons.tableCellsLarge,
  MoonswingGlyph.home => FontAwesomeIcons.house,
  MoonswingGlyph.hourglass => FontAwesomeIcons.hourglassHalf,
  MoonswingGlyph.image => FontAwesomeIcons.image,
  MoonswingGlyph.inbox => FontAwesomeIcons.inbox,
  MoonswingGlyph.info => FontAwesomeIcons.circleInfo,
  MoonswingGlyph.key => FontAwesomeIcons.key,
  MoonswingGlyph.keyboard => FontAwesomeIcons.keyboard,
  MoonswingGlyph.link => FontAwesomeIcons.link,
  MoonswingGlyph.listCheck => FontAwesomeIcons.listCheck,
  MoonswingGlyph.listUl => FontAwesomeIcons.listUl,
  MoonswingGlyph.logOut => FontAwesomeIcons.arrowRightFromBracket,
  MoonswingGlyph.magic => FontAwesomeIcons.wandMagicSparkles,
  MoonswingGlyph.merge => FontAwesomeIcons.codeMerge,
  MoonswingGlyph.microchip => FontAwesomeIcons.microchip,
  MoonswingGlyph.music => FontAwesomeIcons.music,
  MoonswingGlyph.pin => FontAwesomeIcons.thumbtack,
  MoonswingGlyph.pullRequest => FontAwesomeIcons.codePullRequest,
  MoonswingGlyph.refresh => FontAwesomeIcons.arrowsRotate,
  MoonswingGlyph.remove => FontAwesomeIcons.minus,
  MoonswingGlyph.repeat => FontAwesomeIcons.repeat,
  MoonswingGlyph.save => FontAwesomeIcons.floppyDisk,
  MoonswingGlyph.search => FontAwesomeIcons.magnifyingGlass,
  MoonswingGlyph.server => FontAwesomeIcons.server,
  MoonswingGlyph.settings => FontAwesomeIcons.gear,
  MoonswingGlyph.skull => FontAwesomeIcons.skull,
  MoonswingGlyph.sliders => FontAwesomeIcons.sliders,
  MoonswingGlyph.square => FontAwesomeIcons.square,
  MoonswingGlyph.squareCheck => FontAwesomeIcons.squareCheck,
  MoonswingGlyph.swap => FontAwesomeIcons.rightLeft,
  MoonswingGlyph.tag => FontAwesomeIcons.tag,
  MoonswingGlyph.terminal => FontAwesomeIcons.terminal,
  MoonswingGlyph.trash => FontAwesomeIcons.trash,
  MoonswingGlyph.undo => FontAwesomeIcons.arrowRotateLeft,
  MoonswingGlyph.upload => FontAwesomeIcons.cloudArrowUp,
  MoonswingGlyph.user => FontAwesomeIcons.circleUser,
  MoonswingGlyph.video => FontAwesomeIcons.video,
  MoonswingGlyph.volumeHigh => FontAwesomeIcons.volumeHigh,
  MoonswingGlyph.warning => FontAwesomeIcons.triangleExclamation,
  MoonswingGlyph.wifi => FontAwesomeIcons.wifi,
};

/// Puts the shell's settings above a client, so [StandaloneMoonswingHost.style]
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

class StandaloneMoonswingHost extends MoonswingHost {
  const StandaloneMoonswingHost({this.fallback, this.chips});

  /// The settings used where no [MoonswingSettingsScope] is above — a test.
  final MoonswingSettings? fallback;

  /// The chips for links in a client's text, which an app hands in from a
  /// package this one cannot depend on — Moonkan's GitHub link chips, from
  /// `package:moonswing_accounts`. Null draws every link as a link.
  final MoonswingLinkChips? chips;

  MoonswingSettings _settings(BuildContext context) =>
      MoonswingSettingsScope.maybeOf(context) ??
      fallback ??
      MoonswingSettings.defaults;

  @override
  MoonswingStyle style(BuildContext context) => _settings(context).style;

  @override
  Widget icon(
    BuildContext context,
    MoonswingGlyph glyph, {
    required double size,
    Color? color,
  }) => FaIcon(fontAwesomeOf(glyph), size: size, color: color);

  @override
  Widget actionButton(BuildContext context, MoonswingActionButton spec) =>
      StandaloneActionButton(spec);

  @override
  Widget banner(BuildContext context, MoonswingBanner spec) =>
      StandaloneBanner(spec);

  @override
  Widget dropdown<T>(BuildContext context, MoonswingDropdown<T> spec) =>
      StandaloneDropdown<T>(spec);

  @override
  Widget hint(BuildContext context, MoonswingHint spec) {
    final theme = style(context);
    return Text(
      spec.text,
      style: TextStyle(
        fontSize: MoonswingFontSizes.secondary,
        color: theme.popupForeground.withValues(alpha: 0.55),
      ),
    );
  }

  @override
  Widget iconButton(BuildContext context, MoonswingIconButton spec) =>
      StandaloneIconButton(spec);

  @override
  Widget optionButton(BuildContext context, MoonswingOptionButton spec) =>
      StandaloneOptionButton(spec);

  @override
  Widget tab(BuildContext context, MoonswingTab spec) => StandaloneTab(spec);

  @override
  Widget textField(BuildContext context, MoonswingTextField spec) =>
      StandaloneTextField(spec);

  @override
  Widget toggle(BuildContext context, MoonswingToggle spec) =>
      StandaloneToggle(spec);

  @override
  Widget tooltip(BuildContext context, MoonswingTooltip spec) =>
      StandaloneTooltip(spec);

  @override
  Widget datePickerButton(
    BuildContext context,
    MoonswingDatePickerButton spec,
  ) => StandaloneDatePickerButton(spec, weekStart: weekStart(context));

  @override
  Widget list(BuildContext context, MoonswingList spec) => StandaloneList(spec);

  @override
  Widget listAddField(BuildContext context, MoonswingListAddField spec) =>
      StandaloneListAddField(spec);

  @override
  Widget menuCard(BuildContext context, MoonswingMenuCard spec) =>
      StandaloneMenuCard(spec);

  @override
  Widget popupCard(BuildContext context, MoonswingPopupCard spec) =>
      StandaloneCard(child: spec.child);

  @override
  Widget searchField(BuildContext context, MoonswingSearchField spec) =>
      StandaloneSearchField(spec);

  @override
  Widget loadingIndicator(
    BuildContext context,
    MoonswingLoadingIndicator spec,
  ) => StandaloneSpinner(size: spec.size, color: spec.color);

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

  @override
  MoonswingLinkChips? linkChips(BuildContext context) => chips;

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
      onError: (Object e) =>
          debugPrint('moonswing_host: could not open $uri: $e'),
    );
    return true;
  }

  /// A normal window, so Flutter's own clipboard reaches the compositor —
  /// unlike the shell's layer surfaces, which need `wl-copy`.
  @override
  Future<MoonswingCopyResult> copyText(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return MoonswingCopyResult.copied;
    } catch (_) {
      return MoonswingCopyResult.failed;
    }
  }

  @override
  String get copyToolCommand => 'The clipboard';

  @override
  Future<void> notify({
    required String appName,
    required String summary,
    String body = '',
  }) => postSessionNotification(appName: appName, summary: summary, body: body);
}
