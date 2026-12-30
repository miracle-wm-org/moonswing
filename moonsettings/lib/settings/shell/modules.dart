import 'package:flutter/widgets.dart';

import 'package:moonswing_core/app_info.dart' show AppIconImage;
import 'package:moonswing_core/capture/capture_config.dart'
    show
        RecorderConfig,
        ScreenshotConfig,
        kDefaultRecordingDirectory,
        kDefaultScreenshotDirectory,
        kRecorderContainers;
import 'package:moonswing_core/capture/capture_sound.dart'
    show kDefaultShutterVolume, kShutterSoundHint;
import 'package:moonswing_core/clipboard/clipboard_config.dart'
    show ClipboardConfig;
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/desktop/app_chooser.dart' show showAppChooser;
import 'package:moonswing_core/docked_panel_config.dart'
    show DockedPanelAnimation, DockedPanelEffect;
import 'package:moonswing_core/icons/shell_glyph.dart';
import 'package:moonswing_core/icons/shell_icon.dart';
import 'package:moonswing_core/launcher/app_index.dart';
import 'package:moonswing_core/modules/battery_config.dart' show BatteryConfig;
import 'package:moonswing_core/modules/clock_config.dart' show ClockConfig, ClockHourFormat;
import 'package:moonswing_core/modules/dock_config.dart' show DockConfig;
import 'package:moonlab/github/github_config.dart' show GithubConfig;
import 'package:moonswing_core/modules/media_player_config.dart' show MediaPlayerConfig;
import 'package:moonswing_core/network/network_status.dart' show NetworkConfig;
import 'package:moonswing_core/modules/notifications_config.dart' show NotificationsConfig;
import 'package:moonswing_core/modules/system_tray_config.dart' show SystemTrayConfig;
import 'package:moonswing_core/weather/weather_config.dart' show WeatherConfig;
import 'package:moonswing_core/modules/workspace_apps.dart' show WorkspacesConfig;
import 'package:moonswing_core/modules/notifications_config.dart'
    show kDefaultNotificationPanelSide, kDefaultNotificationPanelWidth;
import 'package:moonswing_core/notification_voice.dart'
    show kDefaultNotificationSoundVolume, kNotificationSoundHint;
import 'package:moonsettings/settings/controls.dart';
import 'package:moonsettings/settings/settings_catalog.dart';
import 'package:moonsettings/settings/settings_search.dart';
import 'package:moonsettings/settings/shell/weather_location.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/quick_settings.dart';
import 'package:moonswing_core/shared_scopes.dart';
import 'package:moonswing_core/stocks/stock_config.dart' show StockConfig;
import 'package:moonmonitor/system/system_monitor_config.dart'
    show SystemMonitorConfig;
import 'package:moonswing_core/theme/overlay_effect.dart' show OverlayCurve;
import 'package:moonswing_core/timers/timer_sound.dart'
    show kDefaultTimerVolume, kTimerSoundHint;

/// Which control edits a module setting row.
enum _Kind {
  toggle,
  number,
  choice,
  text,
  stringList,
  appList,
  weatherLocation,
}

/// One `[modules.*]` row: its catalogue entry, and which control edits it.
///
/// [defaultValue] is read off the module's own const config object, so the
/// fallback a control shows when `config.toml` has no value is by construction
/// the value the module's `fromMap` would use.
///
/// The same trick ties a row to the settings search: the row's label comes off
/// [field], and its **config path is the field's id split on the dots** — so a
/// key, the row that edits it and the result that finds it are one string in one
/// place. See [SettingsCatalog].
class _ModuleSetting {
  const _ModuleSetting.toggle(
    this.field, {
    required bool this.defaultValue,
    this.quick = false,
  }) : kind = _Kind.toggle,
      isInt = false,
      options = null,
      addHint = null,
      addLabel = null,
      labelOf = null,
      descriptionOf = null;

  const _ModuleSetting.number(
    this.field, {
    required num this.defaultValue,
    required this.isInt,
  }) : kind = _Kind.number,
       quick = false,
       options = null,
       addHint = null,
       addLabel = null,
      labelOf = null,
      descriptionOf = null;

  const _ModuleSetting.choice(
    this.field, {
    required List<String> this.options,
    required String this.defaultValue,
    this.labelOf,
    this.descriptionOf,
    this.quick = false,
  }) : kind = _Kind.choice,
       isInt = false,
       addHint = null,
       addLabel = null;

  /// A free-typed string — a path, in the only two rows that use it.
  ///
  /// Deliberately not a file picker: these name a *directory to create*, and the
  /// picker browses what already exists. The default is shown as the placeholder
  /// rather than written into the field, so clearing it goes back to the default
  /// instead of to nowhere.
  const _ModuleSetting.text(this.field, {this.addHint})
    : kind = _Kind.text,
      quick = false,
      defaultValue = null,
      isInt = false,
      options = null,
      addLabel = null,
      labelOf = null,
      descriptionOf = null;

  const _ModuleSetting.stringList(this.field, {this.addHint, this.addLabel})
    : kind = _Kind.stringList,
      quick = false,
      defaultValue = null,
      isInt = false,
      options = null,
      labelOf = null,
      descriptionOf = null;

  /// A list of installed applications by desktop id — the dock's pins — shown
  /// by name and icon and added from the application chooser, rather than
  /// typed as `firefox_firefox`.
  const _ModuleSetting.appList(this.field)
    : kind = _Kind.appList,
      quick = false,
      defaultValue = null,
      isInt = false,
      options = null,
      addHint = null,
      addLabel = null,
      labelOf = null,
      descriptionOf = null;

  /// The weather location picker.
  ///
  /// The one row whose control is not a value editor: a location is three config
  /// keys written together and only a geocoding lookup produces them, so the
  /// control owns its own path list rather than taking one.
  const _ModuleSetting.weatherLocation(this.field)
    : kind = _Kind.weatherLocation,
      quick = false,
      defaultValue = null,
      isInt = false,
      options = null,
      addHint = null,
      addLabel = null,
      labelOf = null,
      descriptionOf = null;

  /// The catalogue entry: the row's label, and the config path it edits.
  final SettingsField field;

  final _Kind kind;

  /// Whether the control is a [SettingsList], which is laid out under its
  /// label rather than beside it.
  bool get isList => kind == _Kind.stringList || kind == _Kind.appList;

  /// The `[modules.*]` key this row writes, from the entry's id.
  ///
  /// Unused by [_Kind.weatherLocation], which owns its own three paths — see
  /// `weather_location.dart`.
  List<String> get path => field.id.split('.');

  /// The module's compiled-in default. Null for the list kinds, whose
  /// absent-value state is the empty list [ConfigStore.getList] returns.
  final Object? defaultValue;

  /// [SettingsNumberField.isInt] for [_Kind.number] rows.
  final bool isInt;

  /// The choices for a [_Kind.choice] row.
  final List<String>? options;

  /// A [_Kind.choice] row's name and one-line description for an option,
  /// where the config spelling is not something to show — `ease_in_out`.
  /// Null names an option by its capitalised spelling and describes none.
  final String Function(String option)? labelOf;
  final String? Function(String option)? descriptionOf;

  /// Placeholder text: a [_Kind.stringList] row's free-form adder, or the
  /// compiled-in default a [_Kind.text] row falls back to when it is empty.
  final String? addHint;

  /// A [_Kind.stringList] row's add-row label; a bare "Add" when null.
  final String? addLabel;

  /// Whether the module's right-click menu offers this row in place. Only a
  /// toggle or a short choice can be one: a menu takes no keyboard, and a row
  /// worth opening the page for is not a quick setting.
  final bool quick;

  /// This row as a menu's quick setting, or null when it is not one.
  QuickSetting? get quickSetting {
    if (!quick) return null;
    return switch (kind) {
      _Kind.toggle => QuickToggle(
        label: field.label,
        path: path,
        defaultValue: defaultValue! as bool,
      ),
      _Kind.choice => QuickChoice(
        label: field.label,
        path: path,
        options: options!,
        defaultValue: defaultValue! as String,
        labelOf: labelOf,
      ),
      _ => null,
    };
  }
}

/// A docked panel's six `animation*` rows, which the notification panel and
/// the clipboard history carry alike. The defaults are read off the module's
/// own config, as every row's are.
String _clockHourFormatLabel(String slug) => switch (slug) {
  '12' => '12-hour (2:05 PM)',
  _ => '24-hour (14:05)',
};

List<_ModuleSetting> _flyoutRows({
  required SettingsField animation,
  required SettingsField curve,
  required SettingsField duration,
  required SettingsField exitRatio,
  required SettingsField travel,
  required SettingsField fade,
  required DockedPanelAnimation defaults,
}) => [
  _ModuleSetting.choice(
    animation,
    options: [for (final effect in DockedPanelEffect.values) effect.slug],
    defaultValue: defaults.effect.slug,
    labelOf: _flyoutEffectLabel,
    descriptionOf: _flyoutEffectDescription,
  ),
  _ModuleSetting.choice(
    curve,
    options: [for (final curve in OverlayCurve.values) curve.slug],
    defaultValue: defaults.curve.slug,
    labelOf: _flyoutCurveLabel,
    descriptionOf: _flyoutCurveDescription,
  ),
  _ModuleSetting.number(
    duration,
    defaultValue: defaults.durationMs,
    isInt: true,
  ),
  _ModuleSetting.number(
    exitRatio,
    defaultValue: defaults.exitRatio,
    isInt: false,
  ),
  _ModuleSetting.number(travel, defaultValue: defaults.travel, isInt: false),
  _ModuleSetting.toggle(fade, defaultValue: defaults.fade),
];

String _flyoutEffectLabel(String slug) =>
    DockedPanelEffect.fromSlug(slug)?.label ?? slug;
String? _flyoutEffectDescription(String slug) =>
    DockedPanelEffect.fromSlug(slug)?.description;
String _flyoutCurveLabel(String slug) =>
    OverlayCurve.fromSlug(slug)?.label ?? slug;
String? _flyoutCurveDescription(String slug) =>
    OverlayCurve.fromSlug(slug)?.description;

/// One module's page in Shell › Modules: the card on the module list
/// that pushes it, and the rows it renders.
class ModuleSettingsPage {
  const ModuleSettingsPage._(
    this.key,
    this.subtitle,
    this.icon,
    this._settings,
  );

  /// The `[modules.<key>]` config key — what [SettingsRoute.module] names the
  /// page by, and the middle segment of every row id on it.
  final String key;

  /// From [SettingsCatalog.moduleTitles], which is where a search result reads
  /// it too.
  String get title => SettingsCatalog.moduleTitles[key] ?? key;

  /// The card's second line on the module list.
  final String subtitle;

  final ShellGlyph icon;

  final List<_ModuleSetting> _settings;

  /// The catalogue entries of the rows on this page, in order.
  Iterable<SettingsField> get fields => _settings.map((s) => s.field);

  /// The route a jump to this page carries.
  SettingsRoute get route => SettingsRoute.module(key);

  /// The rows the module's right-click menu offers in place, in page order.
  List<QuickSetting> get quickSettings => [
    for (final setting in _settings) ?setting.quickSetting,
  ];
}

/// The page for the `[modules.<key>]` named [key], or null.
ModuleSettingsPage? moduleSettingsPageByKey(String? key) {
  if (key == null) return null;
  for (final page in moduleSettingsPages) {
    if (page.key == key) return page;
  }
  return null;
}

/// Every module page, in the order the module list shows them, and every row on
/// each. Not `const` because reading a field off a const config object is not a
/// constant expression.
final List<ModuleSettingsPage> moduleSettingsPages = [
  ModuleSettingsPage._(
    'workspaces',
    'Numbers, app icons and urgency',
    ShellGlyph.gridLarge,
    [
      _ModuleSetting.toggle(
        SettingsCatalog.workspacesShowLabels,
        defaultValue: const WorkspacesConfig().showLabels,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.workspacesShowAppIcons,
        defaultValue: const WorkspacesConfig().showAppIcons,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.workspacesSelectedAppsOnly,
        defaultValue: const WorkspacesConfig().selectedAppsOnly,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.workspacesIconSize,
        defaultValue: const WorkspacesConfig().iconSize,
        isInt: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.workspacesMaxIcons,
        defaultValue: const WorkspacesConfig().maxIcons,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.workspacesFlashUrgent,
        defaultValue: const WorkspacesConfig().flashUrgent,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.workspacesUrgentFlashSeconds,
        defaultValue: const WorkspacesConfig().urgentFlashSeconds,
        isInt: false,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.workspacesShowPolicyToggle,
        defaultValue: const WorkspacesConfig().showPolicyToggle,
        quick: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'weather',
    'Location, unit and refresh',
    ShellGlyph.cloudSun,
    [
      _ModuleSetting.weatherLocation(SettingsCatalog.weatherLocation),
      _ModuleSetting.choice(
        SettingsCatalog.weatherUnit,
        options: const ['fahrenheit', 'celsius'],
        defaultValue: const WeatherConfig().unit,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.weatherRefreshMinutes,
        defaultValue: const WeatherConfig().refreshMinutes,
        isInt: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'battery',
    'How often the level is read',
    ShellGlyph.batteryHalf,
    [
      _ModuleSetting.number(
        SettingsCatalog.batteryPollSeconds,
        defaultValue: const BatteryConfig().pollSeconds,
        isInt: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'clock',
    'What the bar shows and the timer alarm',
    ShellGlyph.clock,
    [
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowWeekday,
        defaultValue: const ClockConfig().showWeekday,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowDate,
        defaultValue: const ClockConfig().showDate,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowYear,
        defaultValue: const ClockConfig().showYear,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowWeekNumber,
        defaultValue: const ClockConfig().showWeekNumber,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowTime,
        defaultValue: const ClockConfig().showTime,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clockShowSeconds,
        defaultValue: const ClockConfig().showSeconds,
        quick: true,
      ),
      _ModuleSetting.choice(
        SettingsCatalog.clockHourFormat,
        options: [for (final format in ClockHourFormat.values) format.slug],
        defaultValue: const ClockConfig().hourFormat.slug,
        labelOf: _clockHourFormatLabel,
        quick: true,
      ),
      // Free-typed for the reason the chime's and the shutter's rows are: the
      // shipped alarms are four of the answers, and a name out of the machine's
      // sound theme and a path to a file of the user's own are the two a fixed
      // list cannot hold.
      _ModuleSetting.text(
        SettingsCatalog.clockTimerSound,
        addHint: kTimerSoundHint,
      ),
      _ModuleSetting.number(
        SettingsCatalog.clockTimerVolume,
        defaultValue: kDefaultTimerVolume,
        isInt: false,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'media_player',
    'Track title width and scrolling',
    ShellGlyph.music,
    [
      _ModuleSetting.number(
        SettingsCatalog.mediaPlayerMaxTextWidth,
        defaultValue: const MediaPlayerConfig().maxTextWidth,
        isInt: false,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.mediaPlayerScroll,
        defaultValue: const MediaPlayerConfig().scroll,
        quick: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'system_tray',
    'Icon spacing and hidden items',
    ShellGlyph.inbox,
    [
      _ModuleSetting.number(
        SettingsCatalog.systemTrayIconSize,
        defaultValue: const SystemTrayConfig().iconSize,
        isInt: false,
      ),
      _ModuleSetting.number(
        SettingsCatalog.systemTrayCollapsedOverlap,
        defaultValue: const SystemTrayConfig().collapsedOverlap,
        isInt: false,
      ),
      _ModuleSetting.number(
        SettingsCatalog.systemTrayExpandedSpacing,
        defaultValue: const SystemTrayConfig().expandedSpacing,
        isInt: false,
      ),
      _ModuleSetting.stringList(
        SettingsCatalog.systemTrayHiddenItems,
        addHint: 'SNI id or title',
        addLabel: 'Hide an item',
      ),
    ],
  ),
  ModuleSettingsPage._(
    'dock',
    'Pinned apps and icon size',
    ShellGlyph.rocket,
    [
      _ModuleSetting.number(
        SettingsCatalog.dockIconSize,
        defaultValue: const DockConfig().iconSize,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.dockShowAppDirectory,
        defaultValue: const DockConfig().showAppDirectory,
        quick: true,
      ),
      _ModuleSetting.appList(SettingsCatalog.dockApps),
    ],
  ),
  ModuleSettingsPage._(
    'system_monitor',
    'Sampling, units and processes',
    ShellGlyph.gauge,
    [
      _ModuleSetting.number(
        SettingsCatalog.systemMonitorPollSeconds,
        defaultValue: const SystemMonitorConfig().pollSeconds,
        isInt: true,
      ),
      _ModuleSetting.choice(
        SettingsCatalog.systemMonitorTempUnit,
        options: const ['celsius', 'fahrenheit'],
        defaultValue: const SystemMonitorConfig().tempUnit,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.systemMonitorHistorySamples,
        defaultValue: const SystemMonitorConfig().historySamples,
        isInt: true,
      ),
      // "machine" makes the process rows sum to the total CPU gauge; "core" is
      // top-style, where 100% is one saturated core.
      _ModuleSetting.choice(
        SettingsCatalog.systemMonitorCpuPercentMode,
        options: const ['machine', 'core'],
        defaultValue: const SystemMonitorConfig().cpuPercentMode.name,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.systemMonitorShowKernelThreads,
        defaultValue: const SystemMonitorConfig().showKernelThreads,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.systemMonitorConfirmKill,
        defaultValue: const SystemMonitorConfig().confirmKill,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'network',
    'How often the connection is read',
    ShellGlyph.wifi,
    [
      _ModuleSetting.number(
        SettingsCatalog.networkPollSeconds,
        defaultValue: const NetworkConfig().pollSeconds,
        isInt: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'notifications',
    'Panel side, width, animation and sound',
    ShellGlyph.bell,
    [
      // Read when the panel opens, the clipboard history's rule: an edit here
      // moves the next one, not the one already docked.
      _ModuleSetting.choice(
        SettingsCatalog.notificationsSide,
        options: const ['left', 'right'],
        defaultValue: kDefaultNotificationPanelSide.configName,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.notificationsWidth,
        defaultValue: kDefaultNotificationPanelWidth,
        isInt: true,
      ),
      ..._flyoutRows(
        animation: SettingsCatalog.notificationsAnimation,
        curve: SettingsCatalog.notificationsAnimationCurve,
        duration: SettingsCatalog.notificationsAnimationDuration,
        exitRatio: SettingsCatalog.notificationsAnimationExitRatio,
        travel: SettingsCatalog.notificationsAnimationTravel,
        fade: SettingsCatalog.notificationsAnimationFade,
        defaults: const NotificationsConfig().animation,
      ),
      // A free-typed string rather than a dropdown: the shipped sounds
      // are only five of the answers, and the other two — a name out of the
      // machine's sound theme, and a path to a file of the user's own — are
      // exactly the ones a fixed list cannot hold. The hint names the shipped
      // set, so the common answers are still one glance away.
      _ModuleSetting.text(
        SettingsCatalog.notificationsSound,
        addHint: kNotificationSoundHint,
      ),
      _ModuleSetting.number(
        SettingsCatalog.notificationsSoundVolume,
        defaultValue: kDefaultNotificationSoundVolume,
        isInt: false,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'github',
    'What is listed, and how often',
    ShellGlyph.github,
    [
      _ModuleSetting.number(
        SettingsCatalog.githubRefreshSeconds,
        defaultValue: const GithubConfig().refreshSeconds,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.githubShowCount,
        defaultValue: const GithubConfig().showCount,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.githubParticipatingOnly,
        defaultValue: const GithubConfig().participatingOnly,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.githubIncludeRead,
        defaultValue: const GithubConfig().includeRead,
        quick: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.githubMarkReadOnOpen,
        defaultValue: const GithubConfig().markReadOnOpen,
      ),
      // `client_id` and `scopes` are deliberately not here. Neither is a
      // preference: one is an OAuth app the user registered and the other is
      // what that app may do, and both are typed once into `config.toml` by
      // somebody who has read what they mean.
    ],
  ),
  ModuleSettingsPage._(
    'stocks',
    'Watchlist and crawl',
    ShellGlyph.chartLine,
    [
      // The same list the strip's popup edits: an add there is a row here, and
      // a symbol typed here is quoted on the next poll.
      _ModuleSetting.stringList(
        SettingsCatalog.stocksSymbols,
        addHint: 'symbol, e.g. AAPL',
        addLabel: 'Add symbol',
      ),
      _ModuleSetting.number(
        SettingsCatalog.stocksRefreshSeconds,
        defaultValue: const StockConfig().refreshSeconds,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.stocksScroll,
        defaultValue: const StockConfig().scroll,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.stocksScrollSpeed,
        defaultValue: const StockConfig().scrollSpeed,
        isInt: false,
      ),
      _ModuleSetting.number(
        SettingsCatalog.stocksWidth,
        defaultValue: const StockConfig().width,
        isInt: false,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'clipboard',
    'Side, width, animation and what is kept',
    ShellGlyph.clipboard,
    [
      // Read when the panel opens: an edit here moves the next one, not the
      // one already docked.
      _ModuleSetting.choice(
        SettingsCatalog.clipboardSide,
        options: const ['left', 'right'],
        defaultValue: const ClipboardConfig().side.configName,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.clipboardWidth,
        defaultValue: const ClipboardConfig().width,
        isInt: true,
      ),
      ..._flyoutRows(
        animation: SettingsCatalog.clipboardAnimation,
        curve: SettingsCatalog.clipboardAnimationCurve,
        duration: SettingsCatalog.clipboardAnimationDuration,
        exitRatio: SettingsCatalog.clipboardAnimationExitRatio,
        travel: SettingsCatalog.clipboardAnimationTravel,
        fade: SettingsCatalog.clipboardAnimationFade,
        defaults: const ClipboardConfig().animation,
      ),
      _ModuleSetting.number(
        SettingsCatalog.clipboardMaxEntries,
        defaultValue: const ClipboardConfig().maxEntries,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.clipboardPersist,
        defaultValue: const ClipboardConfig().persist,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.clipboardMaxItemMb,
        defaultValue: const ClipboardConfig().maxItemMb,
        isInt: true,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'screenshot',
    'Folder, delay and shutter',
    ShellGlyph.camera,
    [
      _ModuleSetting.text(
        SettingsCatalog.screenshotDirectory,
        addHint: '~/$kDefaultScreenshotDirectory',
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.screenshotCopyToClipboard,
        defaultValue: const ScreenshotConfig().copyToClipboard,
        quick: true,
      ),
      _ModuleSetting.number(
        SettingsCatalog.screenshotDelaySeconds,
        defaultValue: const ScreenshotConfig().delaySeconds,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.screenshotShowCursor,
        defaultValue: const ScreenshotConfig().showCursor,
        quick: true,
      ),
      // Free-typed for the reason the chime's row is: the shipped shutters are
      // four of the answers, and a name out of the machine's sound theme and a
      // path to a file of the user's own are the two a fixed list cannot hold.
      _ModuleSetting.text(
        SettingsCatalog.screenshotShutterSound,
        addHint: kShutterSoundHint,
      ),
      _ModuleSetting.number(
        SettingsCatalog.screenshotShutterVolume,
        defaultValue: kDefaultShutterVolume,
        isInt: false,
      ),
    ],
  ),
  ModuleSettingsPage._(
    'screen_recorder',
    'Folder, format and quality',
    ShellGlyph.video,
    [
      _ModuleSetting.text(
        SettingsCatalog.recorderDirectory,
        addHint: '~/$kDefaultRecordingDirectory',
      ),
      _ModuleSetting.choice(
        SettingsCatalog.recorderContainer,
        options: kRecorderContainers,
        defaultValue: const RecorderConfig().container,
      ),
      _ModuleSetting.number(
        SettingsCatalog.recorderFps,
        defaultValue: const RecorderConfig().fps,
        isInt: true,
      ),
      // Lower is better and larger. Named as the encoder names it, because it is
      // handed to ffmpeg verbatim and a "quality: 8/10" scale invented here
      // would be a second thing to explain.
      _ModuleSetting.number(
        SettingsCatalog.recorderQuality,
        defaultValue: const RecorderConfig().quality,
        isInt: true,
      ),
      _ModuleSetting.toggle(
        SettingsCatalog.recorderShowCursor,
        defaultValue: const RecorderConfig().showCursor,
        quick: true,
      ),
    ],
  ),
];

/// One module's options: every row is declared on its [ModuleSettingsPage] in
/// [moduleSettingsPages] and rendered by one loop.
class ModuleSettingsSection extends StatelessWidget {
  const ModuleSettingsSection({
    super.key,
    required this.store,
    required this.page,
  });

  final ConfigStore store;
  final ModuleSettingsPage page;

  @override
  Widget build(BuildContext context) {
    final settings = page._settings;
    return SliverSettingsSection(
      label: page.title,
      // A list that ends its module's page — the dock's apps, the tray's
      // hidden items — takes the rest of the pane.
      fillLast: settings.isNotEmpty && settings.last.isList,
      children: [
        for (final setting in settings)
          SettingsRow.field(
            setting.field,
            // A list is read across the pane's width, under its label.
            stacked: setting.isList,
            control: _control(setting),
          ),
      ],
    );
  }

  /// The control for one row, subscribed to its own key.
  ///
  /// Every one is inside a [ConfigValue] rather than under a page-level
  /// `ListenableBuilder`: [ConfigStore] notifies on every `set`, so a digit typed
  /// into one number field used to rebuild every module's rows, back when they
  /// were all one page. The controls that
  /// own a `TextEditingController` are wrapped too — the selector's `==` check
  /// means a notify that did not move *this* key does not reach them at all.
  Widget _control(_ModuleSetting setting) {
    final path = setting.path;
    switch (setting.kind) {
      case _Kind.toggle:
        return ConfigValue<bool>(
          store: store,
          path: path,
          fallback: setting.defaultValue as bool,
          builder: (context, value) => SettingsToggle(
            value: value!,
            onChanged: (v) => store.set(path, v),
          ),
        );
      case _Kind.number:
        return ConfigValue<num>(
          store: store,
          path: path,
          fallback: setting.defaultValue as num,
          builder: (context, value) => SettingsNumberField(
            value: value!,
            isInt: setting.isInt,
            onChanged: (v) => store.set(path, v),
          ),
        );
      case _Kind.choice:
        return ConfigValue<String>(
          store: store,
          path: path,
          fallback: setting.defaultValue as String,
          builder: (context, value) => SettingsChoice<String>(
            options: setting.options!,
            labelOf: setting.labelOf,
            descriptionOf: setting.descriptionOf,
            value: value!,
            onChanged: (v) => store.set(path, v),
          ),
        );
      case _Kind.text:
        return ConfigValue<String>(
          store: store,
          path: path,
          fallback: '',
          builder: (context, value) => SettingsCommitField(
            initial: value!,
            hint: setting.addHint,
            width: 220,
            onCommitted: (value) => store.set(path, value),
          ),
        );
      case _Kind.stringList:
        // Selected as the list itself: `getList` mints a fresh `List<String>`
        // per call, and `List` has no value equality, so a bare selector would
        // report a change on every notify. The join is the signature, the way
        // `ConfigStore._restartSignature` and `DesktopStore` both do it.
        return StoreSelector<String>(
          listenable: store,
          selector: () => store.getList<String>(path).join('\u0000'),
          builder: (context, _) => SettingsStringListEditor(
            items: store.getList<String>(path),
            onChanged: (list) => store.set(path, list),
            addHint: setting.addHint,
            addLabel: setting.addLabel,
          ),
        );
      case _Kind.appList:
        return StoreSelector<String>(
          listenable: store,
          selector: () => store.getList<String>(path).join('\u0000'),
          builder: (context, _) => AppListEditor(
            ids: store.getList<String>(path),
            onChanged: (list) => store.set(path, list),
          ),
        );
      case _Kind.weatherLocation:
        // Subscribes itself — it reads three keys and renders one label from
        // them, so the selector is on the label rather than on a key.
        return WeatherLocationField(store: store);
    }
  }
}

/// A list of installed applications, stored by desktop id: each row is the
/// application's own icon and name, and the add row opens the application
/// chooser.
///
/// Names and icons come from [AppIndex], which this listens to, so a list
/// opened before the index has been built fills in when it lands. An id that
/// names nothing installed is kept and shown as itself, marked — it is still
/// in the file, and the dock skips it.
class AppListEditor extends StatelessWidget {
  const AppListEditor({
    super.key,
    required this.ids,
    required this.onChanged,
    this.addLabel = 'Add application',
  });

  final List<String> ids;
  final ValueChanged<List<String>> onChanged;
  final String addLabel;

  /// The rows hold no `GAppInfo` pointer, only strings copied off the entries,
  /// so the index needs no lease for this; the chooser takes one while it is
  /// up, as the desktop page's does.
  Future<String?> _choose(BuildContext context) async {
    final index = AppIndex.instance;
    index.acquire();
    try {
      final app = await showAppChooser(context, apps: index.searchable);
      return app?.id;
    } finally {
      index.release();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppIndex.instance,
      builder: (context, _) {
        final theme = ThemeScope.of(context);
        final apps = AppIndex.instance.apps;
        final byId = {for (final app in apps) app.id: app};
        return SettingsStringListEditor(
          items: ids,
          onChanged: onChanged,
          addLabel: addLabel,
          emptyText: 'No applications pinned yet.',
          choose: _choose,
          labelOf: (id) => byId[id]?.name,
          // The id is what the file holds; the name is what to read.
          detailOf: (id) {
            if (byId.containsKey(id)) return id;
            // With no index yet there is nothing to say an id is missing.
            return apps.isEmpty ? null : 'Not installed';
          },
          iconOf: (id) {
            final app = byId[id];
            if (app == null) {
              return ShellIcon(
                ShellGlyph.help,
                size: 14,
                color: theme.popupForeground.withValues(alpha: 0.4),
              );
            }
            return AppIconImage(
              iconName: app.iconName,
              name: app.name,
              size: 18,
              foreground: theme.popupForeground,
            );
          },
        );
      },
    );
  }
}
