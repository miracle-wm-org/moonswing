import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;

// ignore_for_file: invalid_use_of_internal_member
// ignore_for_file: implementation_imports
import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/widgets.dart';
// The controller supertype every window in the registry is keyed on.
// `layer_shell` re-exports WindowManager / WindowRegistry / WindowEntry but not
// this, and there is nowhere else to reach it from.
import 'package:flutter/src/widgets/_window.dart' show BaseWindowController;
import 'package:moonswing_core/accounts/accounts_scope.dart';
import 'package:moonswing_core/app_info.dart';
import 'package:moonswing_core/app_scope.dart';
import 'package:moonswing/bar_module_drag.dart';
import 'package:moonswing/caldav/caldav_service.dart';
import 'package:moonswing/clipboard/clipboard_panel.dart';
import 'package:moonswing/clipboard/clipboard_panel_controller.dart';
import 'package:moonswing/clipboard/clipboard_store.dart';
import 'package:moonswing/capture/capture_store.dart';
import 'package:moonswing/capture/selection_controller.dart';
import 'package:moonswing/capture/selector_overlay.dart';
import 'package:moonswing/capture/window_targets.dart';
import 'package:moonswing/desktop/desktop_surface.dart';
import 'package:moonswing/desktop_cursor.dart';
import 'package:moonswing/display_provider.dart';
import 'package:moonswing/docked_panel.dart';
import 'package:moonsettings/file_picker/file_picker.dart';
import 'package:moonsettings/file_picker/file_picker_controller.dart';
import 'package:moonsettings/settings/settings_route.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing/control/live_shell_control.dart';
import 'package:moonswing/miracle_manager.dart';
import 'package:moonswing_core/module.dart';
import 'package:moonswing/monitor_watcher.dart';
import 'package:moonswing/modules/battery.dart';
import 'package:moonswing/modules/clipboard.dart';
import 'package:moonswing/modules/dock.dart';
import 'package:moonswing/modules/github.dart';
import 'package:moonswing/modules/keybinds.dart';
import 'package:moonswing/modules/todo.dart';
import 'package:moonswing/modules/keyboard_layout.dart';
import 'package:moonswing/modules/launcher.dart';
import 'package:moonswing/modules/sound_control.dart';
import 'package:moonswing/modules/stocks.dart';
import 'package:moonswing/modules/brightness.dart';
import 'package:moonswing/modules/clock.dart';
import 'package:moonswing/modules/media_player.dart';
import 'package:moonswing/modules/network.dart';
import 'package:moonswing/modules/quick_settings.dart';
import 'package:moonswing/modules/notifications.dart';
import 'package:moonswing/modules/screen_recorder.dart';
import 'package:moonswing/modules/screenshot.dart';
import 'package:moonswing/modules/scratchpad.dart';
import 'package:moonswing/modules/system.dart';
import 'package:moonswing/modules/system_monitor.dart';
import 'package:moonswing/modules/system_tray.dart';
import 'package:moonswing/modules/weather.dart';
import 'package:moonswing/modules/workspaces.dart';
import 'package:moonswing_core/emoji/emoji_clipboard.dart';
import 'package:moonswing/emoji/emoji_controller.dart';
import 'package:moonswing/emoji/emoji_picker_overlay.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing/code/code_service.dart';
import 'package:moonswing/google/google_service.dart';
import 'package:moonswing/news/news_service.dart';
import 'package:moonswing/news/news_store.dart';
import 'package:moonswing/google/google_todo_sync.dart';
import 'package:moonswing/input_trigger/input_trigger_service.dart';
import 'package:moonswing/input_trigger/input_trigger_store.dart';
import 'package:moonswing/keybinds/keybind_store.dart';
import 'package:moonswing/keybinds/shell_keybind_store.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonkan/todo/todo_store.dart';
import 'package:moonswing/kanban/kanban_services.dart';
import 'package:moonswing/shell_host.dart';
import 'package:moonswing/scratchpad/scratchpad_store.dart';
import 'package:moonswing_core/launcher/app_index.dart';
import 'package:moonswing_core/launcher/app_search.dart';
import 'package:moonswing/launcher/launcher_controller.dart';
import 'package:moonswing/launcher/launcher_overlay.dart';
import 'package:moonswing/lock/lock_controller.dart';
import 'package:moonswing/lock/lock_screen.dart';
import 'package:moonswing_core/live_config_provider.dart';
import 'package:moonswing/lock/session_lock_host.dart';
import 'package:moonswing/notification_badge.dart';
import 'package:moonswing/notification_panel_controller.dart';
import 'package:moonswing/notification_service.dart';
import 'package:moonswing/osd/osd.dart';
import 'package:moonswing/osd/osd_service.dart';
import 'package:moonswing/osd/osd_store.dart';
import 'package:moonswing_core/osd/volume_sound.dart';
import 'package:moonswing_core/decor/material_textures.dart';
import 'package:moonswing/decor/panel_decor.dart';
import 'package:moonswing/native/input_region.dart';
import 'package:moonswing/native/monitor_geometry.dart';
import 'package:moonswing_core/panel_background.dart';
import 'package:moonswing_core/panel_join.dart';
import 'package:moonswing/panel_layout_edit.dart' show reorderPanelSlot;
import 'package:moonswing/panel_reach.dart';
import 'package:moonswing/panel_rim.dart';
import 'package:moonswing/panel_section.dart';
import 'package:moonswing/native/glib_source.dart';
import 'package:moonswing/popup.dart';
import 'package:moonswing/popup_coordinator.dart';
import 'package:moonswing/input_capture/consent_controller.dart';
import 'package:moonswing/input_capture/consent_dialog.dart';
import 'package:moonswing/input_capture/input_capture_log.dart';
import 'package:moonswing/input_capture/input_capture_service.dart';
import 'package:moonswing/polkit/auth_controller.dart';
import 'package:moonswing/polkit/auth_dialog.dart';
import 'package:moonswing/polkit/auth_session.dart';
import 'package:moonswing/polkit/polkit_agent.dart';
import 'package:moonswing/polkit/polkit_types.dart';
import 'package:moonswing_core/popup_surface.dart';
import 'package:moonswing/power/power_actions.dart';
import 'package:moonswing/power/power_controller.dart';
import 'package:moonswing/power/power_menu_controller.dart';
import 'package:moonswing/power/power_menu_overlay.dart';
import 'package:moonswing/power/power_service.dart';
import 'package:moonswing/power/sleep_watch.dart';
import 'package:moonswing/screencast/picker_controller.dart';
import 'package:moonswing/screencast/picker_overlay.dart';
import 'package:moonswing/screencast/picker_sources.dart';
import 'package:moonswing/screencast/screencast_log.dart';
import 'package:moonswing/screencast/screencast_service.dart';
import 'package:moonswing/shell_services.dart';
import 'package:moonswing_core/shell_text_root.dart';
import 'package:moonswing/status_notifier_service.dart';
import 'package:moonswing/switcher/open_window.dart';
import 'package:moonswing/switcher/open_window_store.dart';
import 'package:moonswing/switcher/switcher_controller.dart';
import 'package:moonswing/switcher/switcher_overlay.dart';
import 'package:moonswing/scopes.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing/context_menus.dart';
import 'package:moonswing_core/desktop/app_chooser.dart';
import 'package:moonswing_core/desktop/desktop_actions.dart';
import 'package:moonswing_core/desktop/desktop_layout.dart';
import 'package:moonswing_core/desktop/desktop_store.dart';
import 'package:moonswing/desktop/widgets/analog_clock_widget.dart';
import 'package:moonswing/desktop/widgets/desktop_widget.dart';
import 'package:moonswing/desktop/widgets/media_player_widget.dart';
import 'package:moonswing/desktop/widgets/fortune_widget.dart';
import 'package:moonswing/desktop/widgets/moon_widget.dart';
import 'package:moonswing/desktop/widgets/news_widget.dart';
import 'package:moonswing/desktop/widgets/stocks_widget.dart';
import 'package:moonswing/desktop/widgets/tux_widget.dart';
import 'package:moonswing/desktop/widgets/weather_widget.dart';
import 'package:moonswing/overlay/overlay.dart';
import 'package:moonswing/system/system_stats_store.dart';
import 'package:moonswing_core/theme/theme_provider.dart';
import 'package:moonswing_core/theme/theme_store.dart';
import 'package:moonswing_core/theme/theme_transition.dart';
import 'package:ext_session_lock/ext_session_lock.dart';
import 'package:layer_shell/layer_shell.dart';
import 'package:media_kit/media_kit.dart';
import 'package:wayland/wayland.dart';

/// Whether every root-owned window drops out of the semantics tree.
///
/// **This switches accessibility off, and it is a stopgap.** The semantics pass
/// measured as 37% of the shell's UI thread: it is charged per view per frame,
/// the shell has around seven views, and the Linux embedder offers no way to
/// refuse it — so the only lever is an empty tree. Set
/// `MOONSWING_SEMANTICS=1` to put it back; the real fix is a cheap tree.
final bool kExcludeSemantics = () {
  final on = Platform.environment['MOONSWING_SEMANTICS'];
  return on == null || on.isEmpty || on == '0';
}();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // The todo board is the `moonkan` package's, drawn through this host
  // wherever it is pumped without a scope of its own.
  MoonswingHost.instance = const ShellMoonswingHost();

  Module.register(workspacesModule);
  Module.register(mediaPlayerModule);
  Module.register(soundControlModule);
  Module.register(brightnessModule);
  Module.register(batteryModule);
  Module.register(weatherModule);
  Module.register(clockModule);
  Module.register(dockModule);
  Module.register(systemMonitorModule);
  Module.register(notificationsModule);
  Module.register(networkModule);
  Module.register(systemModule);
  Module.register(systemTrayModule);
  Module.register(launcherModule);
  Module.register(screenshotModule);
  Module.register(screenRecorderModule);
  Module.register(keyboardLayoutModule);
  Module.register(keybindsModule);
  Module.register(githubModule);
  Module.register(scratchpadModule);
  Module.register(todoModule);
  Module.register(stocksModule);
  Module.register(clipboardModule);
  Module.register(quickSettingsModule);

  // The desktop grid's own registry, populated the same way: `[[desktop.widgets]]`
  // names a type, and lookup happens at render time. See
  // `lib/desktop/widgets/desktop_widget.dart`.
  DesktopWidgetRegistry.register(mediaPlayerDesktopWidget);
  DesktopWidgetRegistry.register(weatherDesktopWidget);
  DesktopWidgetRegistry.register(moonDesktopWidget);
  DesktopWidgetRegistry.register(fortuneDesktopWidget);
  DesktopWidgetRegistry.register(tuxDesktopWidget);
  DesktopWidgetRegistry.register(analogClockDesktopWidget);
  DesktopWidgetRegistry.register(stocksDesktopWidget);
  DesktopWidgetRegistry.register(newsDesktopWidget);

  // The only awaits before the first frame, and they have to be: every native
  // window's geometry comes out of them. Everything else starts in
  // [_startShellServices], after the shell has painted.
  final appConfig = await AppConfig.load();
  final store = await ConfigStore.initShared();

  // Seeds the shipped themes into ~/.config/moonswing/themes on first run
  // and resolves the one config.toml names, before anything paints.
  startThemeService(store);
  // A theme's pictures (`panel_image`, `popup_image`) resolve beside it.
  MaterialTextures.instance.baseDirectory = ThemeStore.instance.directory;
  // Moonsettings — the settings as an app of their own — writes config.toml
  // and the theme files too, so both are followed: an edit there is live here.
  unawaited(store.watch());
  unawaited(ThemeStore.instance.watch());
  // And Moonsettings' "restart to apply" banner is about this run, so this
  // run says what it started from.
  unawaited(store.publishRestartBaseline());

  // Reads the pinned desktop icons, so the grid paints with the background
  // surface's first frame. Like the theme store it watches ConfigStore for its
  // own subtree only.
  startDesktopService(store);

  // Configures the system stats store, but does not start it polling — the
  // first lease (the bar module, or the monitor tab being opened) does that.
  startSystemStatsService();

  screencastLog = (message) => debugPrint('screencast: $message');
  polkitLog = (message) => debugPrint('polkit: $message');
  inputCaptureLog = (message) => debugPrint('input-capture: $message');
  appScopeLog = (message) => debugPrint('app-scope: $message');

  // Miracle may not be running yet (or at all). The manager keeps the shell
  // usable either way — the workspaces module offers a retry when it is absent.
  final miracle = MiracleManager();

  // Points the keybind cheat sheet's store at that connection. Not a
  // `ShellService`: there is nothing to start — the sheet's first lease is what
  // reads — and a machine with no compositor must not settle a start-up task
  // `failed` over a cheat sheet nobody has opened.
  startKeybindService(miracle);

  // The sheet's other half: the shell's own `[shortcuts]`, which — unlike
  // miracle's bindings — it can also edit. Handed the snapshot the shortcuts
  // below are registered from, so an edit can be told apart from what the
  // keyboard actually does until the shell is restarted.
  startShellKeybindService(
    store,
    registered: appConfig.shortcuts,
    miracle: miracle,
  );

  // And again for the scratchpad, whose two shortcuts are global and so have
  // no `MiracleScope` over them either — the bar button goes through the same
  // store, so a toggle from either is one toggle.
  startScratchpadService(miracle);

  // The same connection again, for the one capture that has nobody to ask: the
  // recording shortcut records the screen holding miracle's focused workspace,
  // and its callback is a global shortcut's, with no widget tree over it to
  // read `MiracleScope` from. A shell that never connected answers null and the
  // shortcut puts the picker up instead.
  CaptureStore.instance.readTree = () => miracle.connection?.getTree();

  // Live registry of outputs, kept current as monitors come and go. Empty until
  // [_connectDisplays] has enumerated them, which is why panels render before
  // they know which display they are on.
  final outputs = OutputTracker();

  final waylandClient = WaylandClient();
  final services = ShellServices();

  // Installs a windowing owner that handles layer-shell *and* session-lock
  // windows; it subclasses the layer-shell one, so panels/popups are unaffected.
  initSessionLock();

  // Layer-shell controllers are created from within the widget tree (see
  // [_MoonswingRootState.initState]), not here, so GTK's windowing system is
  // fully initialized before the first surface.
  runWidget(
    MoonswingRoot(
      appConfig: appConfig,
      store: store,
      miracle: miracle,
      outputs: outputs,
      services: services,
    ),
  );

  // Start-up I/O runs after the shell is on screen. The application index in
  // particular is a synchronous walk of every installed `.desktop` file, and
  // starting it earlier would hold the isolate through the frame it follows.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _startShellServices(
      services: services,
      appConfig: appConfig,
      miracle: miracle,
      outputs: outputs,
      waylandClient: waylandClient,
    );
  });
}

/// Hands every global start-up task to [services], which runs them off the first
/// frame and publishes how far along each is.
///
/// Order is the order tasks get their first event-loop turn: I/O-bound ones
/// first so their round-trips are in flight, the application index last because
/// it works synchronously.
void _startShellServices({
  required ShellServices services,
  required AppConfig appConfig,
  required MiracleManager miracle,
  required OutputTracker outputs,
  required WaylandClient waylandClient,
}) {
  services.run(
    ShellService.displays,
    () => _connectDisplays(
      waylandClient,
      outputs,
      appConfig,
      // What the environment already says, which is all there is to go on this
      // early: a session it cannot place is asked over the socket, and keeps
      // the Miracle-only keys until that answer comes back.
      miracle: !miracle.unsupported,
    ),
  );

  // `connect()` never throws: a failure leaves the manager disconnected with a
  // reason the workspaces module renders a retry button from.
  services.run(ShellService.miracle, miracle.connect);

  services.run(ShellService.notifications, startNotificationService);

  // Reads the todo board, makes today's copies of anything recurring and posts
  // what is due today — the reminder a login is meant to bring. After the
  // notification service so the reminder lands in a list the daemon owns. Not
  // a `ShellService`, [startKeybindService]'s reason: no panel waits on it,
  // and a board file that will not read is the board's to say. The task-list
  // sync comes after it: it sends the board it reads, and arms no timer at all
  // while no list is linked.
  startTodoService();
  startTodoCalDavSync();
  // The Google account under Settings › Accounts: reads the saved grant and
  // starts the todo board's calendar sync if `[google] todo_sync` asks for it.
  // After the board, whose cards it keeps.
  startGoogleService();
  // The CalDAV calendars the Calendar tab can show: reads `[caldav]`, and
  // fetches nothing until the tab is open with a calendar chosen.
  startCalDavCalendarService();
  // The news card's feeds: reads `[news]`, and fetches nothing until a news
  // card is on the desktop.
  startNewsService();
  // Timers do not count a suspend, so a meeting that started or ended while the
  // lid was shut is caught up on waking rather than an hour late.
  watchResume(() {
    TodoStore.instance.resumed();
    GoogleTodoSync.instance.resumed();
    NewsStore.instance.resumed();
  });
  // The GitHub account, likewise: a file read and no network until a consumer
  // takes a lease, so Settings › Accounts opens knowing whether it is linked.
  // The file is every Moonswing app's (`package:moonswing_accounts`), and is
  // watched, so a sign-in or sign-out in Moonlab is one here too.
  unawaited(GithubAccountStore.instance.load());
  unawaited(GithubAccountStore.instance.watch());
  // And GitLab's: the instance and token off disk, nothing on the network.
  unawaited(GitlabAccountStore.instance.load());
  unawaited(GitlabAccountStore.instance.watch());
  // The overview's Code tab: reads `[code]`, and reads neither forge until
  // the tab is showing.
  startCodeService();
  services.run(ShellService.tray, startStatusNotifierService);

  // Watches the default sink/source and the backlight so the on-screen
  // indicator can react to volume, mic, and brightness changes made anywhere.
  services.run(ShellService.audio, () => startOsdService(appConfig.osd));

  // Claims the xdg-desktop-portal ScreenCast backend name, so apps asking to
  // share get the shell's own picker. A compositor without ext-image-copy-capture
  // or a machine with no PipeWire throws, which `run` records as `failed`.
  if (appConfig.screenshare.enabled) {
    services.run(
      ShellService.screencast,
      () => startScreencastService(
        picker: ScreencastPickerController.instance,
        maxFrameRate: appConfig.screenshare.maxFps,
        // Read off the live store at each share, not snapshotted here: the
        // section alone, since `appConfig` would re-run every module's loader.
        cursorPolicy: () => ScreenshareConfig.fromMap(
          ConfigStore.instance.get<Map<String, dynamic>>(['screenshare']),
        ).cursor,
      ),
    );
  } else {
    services.skip(ShellService.screencast);
  }

  // Serves the InputCapture portal on the same backend name, so a keyboard and
  // mouse sharing app (DeskFlow) can take this machine's input past a screen
  // edge once the user allows it. No libeis, or a compositor without layer
  // shell, relative pointer and pointer constraints, throws: recorded `failed`.
  if (appConfig.inputCapture.enabled) {
    services.run(
      ShellService.inputCapture,
      () => startInputCaptureService(
        consent: InputCaptureConsentController.instance,
      ),
    );
  } else {
    services.skip(ShellService.inputCapture);
  }

  // Registers the shell as this session's polkit authentication agent, so a
  // privileged operation gets a prompt instead of a flat `AccessDenied`. A
  // session that already has an agent is yielded to (recorded as ready);
  // anything else throws and is recorded as failed.
  if (appConfig.polkit.enabled) {
    services.run(
      ShellService.polkit,
      () => startPolkitAgentService(
        presenter: PolkitAuthController.instance.present,
        maxAttempts: appConfig.polkit.maxAttempts,
      ),
    );
  } else {
    services.skip(ShellService.polkit);
  }

  // Takes logind's `handle-power-key` inhibitor so the power button reaches the
  // shell rather than powering the machine off behind it. Nothing is claimed
  // until the compositor confirms the shell owns the key (see [PowerKeyService]),
  // and `key_action = "none"` claims nothing at all.
  services.run(ShellService.power, () => startPowerService(appConfig.power));

  // Owns `org.moonswing.Shell`, the bus interface `moonswing-mcp` drives the
  // shell through. Every method lands on the store or controller a click or a
  // shortcut already reaches, so it costs nothing until something calls it.
  if (appConfig.control.enabled) {
    services.run(
      ShellService.control,
      () => startShellControlService(LiveShellControl(miracle: miracle)),
    );
  } else {
    services.skip(ShellService.control);
  }

  // The window switcher's list of open windows, and the recency order it
  // offers them in. Late in this function and below `runWidget` for the same
  // reason the application index is: opening the capture connection is a
  // dlopen and two synchronous Wayland round trips.
  //
  // Not a `ShellService`, [startKeybindService]'s reason: there is nothing to
  // await, and a machine that cannot reach a compositor must not settle a
  // start-up task `failed` over a switcher nobody has pressed Alt+Tab on — the
  // overlay says so itself, on the one surface where it can be read.
  //
  // Skipped outright when both directions are disabled, which is the one case
  // where nothing can ever ask for the list: a connection opened for a feature
  // that cannot be reached is a connection the shell should not be holding.
  // The start-up snapshot, like the registration it mirrors — an edit needs a
  // restart either way.
  //
  // And skipped on a compositor that is not Miracle WM, whose switch shortcuts
  // are never registered — see [inputShortcutsFor].
  if (!miracle.unsupported &&
      (appConfig.shortcuts.switchWindows != null ||
          appConfig.shortcuts.switchWindowsBack != null)) {
    startWindowSwitcherService(miracle);
  }

  // Enumerates installed applications while the shell is already on screen, so
  // the launcher can paint the instant its shortcut fires. Until it lands the
  // launcher and app choosers show a loader rather than "No applications".
  services.run(ShellService.applications, startAppIndexService);
}

/// Opens the Wayland connection, registers the shell's global shortcuts, and
/// enumerates the compositor's outputs into [outputs].
///
/// Completes once every start-up output has reported its properties. The
/// registry callbacks stay connected, so later `wl_output` globals are tracked.
Future<void> _connectDisplays(
  WaylandClient waylandClient,
  OutputTracker outputs,
  AppConfig appConfig, {
  required bool miracle,
}) async {
  await waylandClient.connect();

  // Registers the shell's global shortcuts with the compositor via the
  // ext-input-trigger protocols. On a compositor lacking them nothing is bound
  // and the shell is unaffected.
  final inputTriggers = startInputTriggerService(
    waylandClient,
    shortcuts: appConfig.shortcuts,
    miracle: miracle,
  );

  final outputCompleters = <Completer<void>>[];
  WaylandRegistry? waylandRegistry;
  waylandRegistry = waylandClient.getRegistry(
    onGlobal: (globalName, interface, version) {
      if (interface == 'wl_output') {
        final completer = Completer<void>();
        outputCompleters.add(completer);
        outputs.add(
          globalName,
          WaylandOutput(
            waylandClient,
            waylandRegistry!.bind(globalName, interface, version),
            onDone: () {
              // `done` fires once after the initial property burst and again
              // whenever the output changes; only the first completes startup.
              if (!completer.isCompleted) completer.complete();
              outputs.markChanged();
            },
          ),
        );
      }
      // Also offer every global to the input-trigger manager, which binds the
      // registration/action managers it needs and ignores the rest.
      inputTriggers.handleGlobal(
        waylandRegistry!,
        globalName,
        interface,
        version,
      );
    },
    onGlobalRemove: (globalName) => outputs.remove(globalName),
  );
  final syncCompleter = Completer<void>();
  waylandClient.sync((_) => syncCompleter.complete());
  await syncCompleter.future;
  await Future.wait(outputCompleters.map((c) => c.future));

  // The initial global burst is done. If the input-trigger managers weren't
  // among them the compositor doesn't implement these protocols — the shortcuts
  // won't work, so say so once here and for good on the cheat sheet.
  ShellKeybindStore.instance.reportGlobalShortcuts(
    available: inputTriggers.isRegistered,
  );
  if (!inputTriggers.isRegistered) {
    debugPrint(
      'input-trigger: compositor did not advertise the '
      'ext-input-trigger globals; global shortcuts are unavailable',
    );
    // Including the power button, the one shortcut whose absence has a
    // consequence beyond itself: the shell must not go on holding logind's
    // inhibitor for a key that will never arrive.
    inputTriggers.reportUnregistered();
  }
}

/// Root of the widget tree. Owns the lifecycle of every layer-shell window
/// (backgrounds + panels) on every monitor: creating them for the monitors
/// present at startup, adding and destroying them on hotplug and as `[panels]`
/// is edited, and tearing them all down in [dispose].
class MoonswingRoot extends StatefulWidget {
  const MoonswingRoot({
    super.key,
    required this.appConfig,
    required this.store,
    required this.miracle,
    required this.outputs,
    required this.services,
  });

  /// The config captured at startup. The background surface is created from
  /// this snapshot and cannot change without a restart; panels start from it and
  /// then follow [store], as every other live value does.
  final AppConfig appConfig;
  final ConfigStore store;
  final MiracleManager miracle;
  final OutputTracker outputs;

  /// How far along the global start-up tasks are. Provided to every window's
  /// subtree so the widgets that need one can show a loader until it lands.
  final ShellServices services;

  @override
  State<MoonswingRoot> createState() => _MoonswingRootState();
}

/// The layer-shell surfaces (optional background window plus the configured
/// panels) that belong to a single monitor.
class _MonitorSurfaces {
  _MonitorSurfaces(this.monitor, this.background, this.panels);

  /// The GDK description of this monitor, as of the last enumeration.
  ///
  /// Mutable, and refreshed by [_MoonswingRootState._syncMonitors] on a
  /// reconfigure: a panel carrying a stale position could no longer be matched
  /// to its `wl_output`.
  MonitorInfo monitor;
  final LayershellWindowController? background;
  final Map<String, LayershellWindowController> panels;

  /// Every native controller owned by this monitor, for teardown.
  Iterable<LayershellWindowController> get controllers => [
    ?background,
    ...panels.values,
  ];
}

/// Where a docked panel was asked to dock, for `_placeDocks`.
typedef _Dock = ({
  ffi.Pointer<ffi.NativeType>? monitor,
  DockSide side,
  int width,
});

/// One native window the root owns, and the content that goes in it.
///
/// A record rather than the [WindowEntry] itself: an entry lives as long as its
/// window, while this is recomputed on every reconciliation.
typedef _RootWindow = ({
  BaseWindowController controller,
  WidgetBuilder builder,
});

class _MoonswingRootState extends State<MoonswingRoot> {
  /// The [WindowRegistry] the root's [WindowManager] publishes, once a window
  /// below has handed it back (see [_RegistryBinder]).
  ///
  /// Null only while the registry is empty, so [_syncWindows] answers that by
  /// bumping [_managerGeneration] to remount the manager — losing nothing.
  WindowRegistry? _registry;

  /// Keys the root [WindowManager], so a bump gives it a fresh state that reads
  /// `initialWindows` again. Only [_syncWindows] bumps it, and only while
  /// [_registry] is still null.
  int _managerGeneration = 0;

  /// The root's own registry entries, keyed on the controller.
  ///
  /// Not the whole registry: modules register their popups into the same one.
  /// [_syncWindows] therefore diffs this map and registers/unregisters the
  /// difference alone.
  final Map<BaseWindowController, WindowEntry> _rootEntries = {};

  /// Surfaces keyed by a stable monitor identity ([monitorKey]), added and
  /// removed on hotplug — the live source of truth for what the shell renders.
  final Map<String, _MonitorSurfaces> _surfaces = {};

  /// Whether a background surface should exist on each monitor. Fixed at startup
  /// (like the native window geometry) so newly-plugged monitors get one too.
  ///
  /// A wallpaper to paint or the desktop icon grid to host; either alone is
  /// enough. [ConfigStore.needsRestart] signs the same decision.
  late final bool _hasBackgroundSurface;

  /// The on-screen indicator's windows, keyed like [_surfaces]. Unlike panels
  /// these exist only while [OsdStore] holds a request: with no input-region
  /// support a permanently-mapped overlay surface would eat clicks.
  final Map<String, LayershellWindowController> _osd = {};

  /// The floating notification badges, keyed like [_osd] and living as long:
  /// only while there is something to report, or the surface would swallow
  /// clicks. One per monitor; tapping any opens the one panel, on that monitor.
  final Map<String, LayershellWindowController> _badges = {};

  /// Nine of the eleven root-owned overlays — the full-screen ones; the
  /// notification panel and the clipboard history, the two docked panels, are
  /// the exceptions. Each [_OverlayWindow] carries the controller, its
  /// [PopupCoordinator] registration and the closing notifier.
  ///
  /// The two pickers are modal: dismissing a consent prompt is a denial, and
  /// only its controller may resolve it.
  ///
  /// [_settings] is the overview: the clock's panel, and since the todo board
  /// and the keybind cheat sheet became two of its tabs, the window their bar
  /// buttons open too — one window for all three, which is what lets a press
  /// of one switch a panel another opened rather than stack a second over it.
  final _OverlayWindow _settings = _OverlayWindow();
  final _OverlayWindow _launcher = _OverlayWindow(acquiresAppIndex: true);
  final _OverlayWindow _appChooser = _OverlayWindow(acquiresAppIndex: true);

  /// The emoji picker (Ctrl+Shift+E). A menu policy rather than a modal one: it
  /// copies a character and nothing is owed an answer, so anything wanting the
  /// screen may displace it.
  final _OverlayWindow _emojiPicker = _OverlayWindow();

  /// The clipboard history, opened by the bar's clipboard icon and docked
  /// against one edge of the output that icon is on. Not an overlay in the
  /// full-screen sense: a column that floats over the windows, takes no
  /// keyboard, and stays until its own close button or the icon takes it down —
  /// so it refuses the coordinator's dismissals. Its policy is
  /// [TransientPolicy.modal]'s two booleans for a different reason: nothing is
  /// owed an answer, the user simply asked for it to stay.
  late final _OverlayWindow _clipboard = _OverlayWindow(
    policy: TransientPolicy.modal,
    create: _createClipboardWindow,
  );

  /// The edge the open clipboard panel was docked against, captured at window
  /// creation: the content slides in from the edge the window is on, and a
  /// settings edit while it is open must not tell it otherwise.
  DockSide _clipboardSide = DockSide.left;

  /// Its flyout, captured alongside [_clipboardSide] and for its reason.
  DockedPanelAnimation _clipboardAnimation = const DockedPanelAnimation();

  /// How much wider than the panel its window was made, for the shadow —
  /// [_createDockedWindow]'s answer, captured with [_clipboardSide].
  int _clipboardShadowReach = 0;
  final _OverlayWindow _screencastPicker = _OverlayWindow(
    policy: TransientPolicy.modal,
  );
  final _OverlayWindow _filePicker = _OverlayWindow(
    policy: TransientPolicy.modal,
  );

  /// The input-capture consent prompt. Modal, for the screencast picker's
  /// reason: dismissing it is the refusal, and only its controller may answer.
  final _OverlayWindow _inputCaptureConsent = _OverlayWindow(
    policy: TransientPolicy.modal,
  );

  /// The request the open consent prompt is answering, captured at window
  /// creation for [_screencastRequest]'s reason.
  InputCaptureConsentRequest? _inputCaptureRequest;

  /// The power menu: the physical power button's default (`[power] key_action =
  /// "menu"`) and what the bar's power icon opens outright. Modal like the two
  /// pickers: it holds a shutdown, so the only ways out are its own Cancel path.
  final _OverlayWindow _powerMenu = _OverlayWindow(
    policy: TransientPolicy.modal,
  );

  /// The polkit prompt. Modal, for a stronger version of the consent pickers'
  /// reason: it grants administrator rights, so nothing else may dismiss it and
  /// dismissing it *is* the refusal.
  final _OverlayWindow _polkitPrompt = _OverlayWindow(
    policy: TransientPolicy.modal,
  );

  /// The authentication the open prompt is answering, captured at window
  /// creation: the controller's `pending` moves as soon as the user answers,
  /// while the dialog stays mounted through its fade-out, so a superseding
  /// request would otherwise render into the window the old one is leaving.
  PolkitAuthSession? _polkitSession;

  /// The notification panel — one of the root-owned overlays, and one of the
  /// two that are not full-screen (the clipboard history is the other). The
  /// bell and the badge share no widget ancestry, so both ask the root instead.
  /// `late final` because it brings its own window, a column docked against
  /// one output edge — the clipboard history's shape, and its non-dismissable
  /// policy for the same reason: it is read beside the window the user is
  /// working in, and a click into that window must not take it down.
  late final _OverlayWindow _notifications = _OverlayWindow(
    policy: TransientPolicy.modal,
    create: _createNotificationWindow,
  );

  /// The edge the open notification panel was docked against, captured at
  /// window creation for [_clipboardSide]'s reason.
  DockSide _notificationSide = kDefaultNotificationPanelSide;

  /// Its flyout, captured alongside [_notificationSide].
  DockedPanelAnimation _notificationAnimation = const DockedPanelAnimation();

  /// Its shadow's strip, captured alongside [_notificationSide].
  int _notificationShadowReach = 0;

  /// The docked panels open now, in the order they opened, and where each was
  /// asked to dock — what [_placeDocks] puts two against one edge side by
  /// side from.
  final Map<LayershellWindowController, _Dock> _docks = {};

  /// The page the open (or about-to-open) settings overlay was asked for. Null
  /// is the default landing page.
  SettingsRoute? _settingsRoute;

  /// A route that arrived while an overlay was already up. The overlay seeds its
  /// tab in `initState`, so retargeting means closing and reopening; this holds
  /// the destination across those two frames.
  SettingsRoute? _pendingSettingsRoute;

  /// The output [_pendingSettingsRoute] is to open on, when a bar button asked
  /// for it; null is the default placement.
  String? _pendingSettingsOutput;

  /// The open overview's tab, written by the overview as the user moves
  /// between tabs and by [_onSettingsToggled] to switch it in place.
  final ValueNotifier<String> _settingsTab = ValueNotifier(
    OverviewTab.calendar,
  );

  /// Monitor keys whose background surface currently takes keyboard focus for
  /// an in-place desktop rename. Empty is the normal state.
  final Set<String> _desktopKeyboard = {};

  /// The cell the app chooser's pick should land in; non-null exactly while
  /// the chooser is on screen.
  GridCell? _appChooserCell;

  /// The request the open screencast picker is answering, captured at window
  /// creation: the controller clears `pending` as soon as the user answers, but
  /// the overlay stays mounted through its fade-out.
  PickRequest? _screencastRequest;

  /// The screenshot / recording selection surfaces, keyed like [_surfaces].
  ///
  /// One per monitor rather than one window: a layer-shell surface covers one
  /// output. Like the OSD's they exist only while something is being selected.
  final Map<String, LayershellWindowController> _selector = {};

  /// What the open selection surfaces are asking, the environment they are
  /// drawing, and what came back. All three are null/empty exactly when
  /// [_selector] is empty.
  SelectionRequest? _selectionRequest;
  CaptureScene _selectionScene = CaptureScene.empty;
  CaptureTarget? _selectionAnswer;

  /// Flips to start the surfaces coming down; every one of them answers with
  /// [_onSelectionClosed], which is idempotent.
  final ValueNotifier<bool> _selectionClosing = ValueNotifier(false);

  /// The window switcher's surfaces, keyed like [_surfaces].
  ///
  /// One per monitor, like the selection surfaces and for the same reason a
  /// layer-shell surface covers one output — except that here it is also the
  /// point: Alt+Tab must put the list where the user is looking, and the shell
  /// cannot know which display that is without a round trip it does not have
  /// time for.
  final Map<String, LayershellWindowController> _switcher = {};

  /// The monitor key of the one switcher surface that takes the keyboard.
  ///
  /// Exactly one, because two mapped layer surfaces both asking for exclusive
  /// keyboard focus is not something the protocol defines an answer for — and
  /// one is enough: what the focus is *for* is reading Alt coming back up, and
  /// the key goes to whoever has it wherever the pointer is.
  String? _switcherKeyboardKey;

  /// The windows the open switcher is drawing.
  ///
  /// Held here rather than read off the controller for the reason the capture
  /// selection's request is: the controller ends its session the moment the
  /// user lets go, while the surfaces stay mounted through their exit
  /// animation, and a grid that emptied itself on the way out would be the
  /// last thing the user saw of it.
  List<OpenWindow> _switcherWindows = const [];

  /// Whether the shell could read the window list at all when the switcher
  /// opened. Snapshotted with [_switcherWindows], and for the same reason.
  bool _switcherAvailable = true;

  /// Flips to start the switcher surfaces coming down; the first to finish
  /// answers with [_onSwitcherClosed], which is idempotent.
  final ValueNotifier<bool> _switcherClosing = ValueNotifier(false);

  /// The coordinator registration all of the switcher's surfaces share — they
  /// are one transient, drawn once per output.
  final Object _switcherOwner = Object();
  TransientHandle? _switcherHandle;

  /// A switcher session that started while the previous one's surfaces were
  /// still fading out, and is waiting for its own set. See [_onSwitcherChanged].
  bool _switcherReopen = false;

  /// The coordinator registration all of the selection surfaces share — they
  /// are one modal, drawn once per output.
  final Object _selectionOwner = Object();
  TransientHandle? _selectionHandle;

  /// True between a selection being asked for and its surfaces existing: the
  /// environment is read over the IPC socket in between, and a second notify in
  /// that gap would open a second set.
  bool _selectionOpening = false;

  /// The `ext-session-lock-v1` lifecycle. The root's rather than the module
  /// offering the Lock button, because the lock spans every monitor and outlives
  /// any one panel; everything else lives in [SessionLockHost].
  late final SessionLockHost _lockHost;

  late final MonitorWatcher _monitorWatcher;
  bool _syncScheduled = false;

  /// Every external listenable the root watches, with its handler. Wired in
  /// [initState] and drained in [dispose] from this one list, so the add and
  /// remove sides cannot drift apart.
  late final List<(Listenable, VoidCallback)> _subscriptions;

  /// The config the widget tree renders from, kept in sync by [_onConfigChanged].
  /// Panel windows are built from [_panelGeometry], which follows it; whether
  /// the background surface exists still comes from [widget.appConfig].
  ///
  /// A notifier published through [LiveConfigProvider] rather than a plain field:
  /// `ConfigStore` notifies on every keystroke in the settings UI, and answering
  /// each with `setState` rebuilt every view the root owns.
  late final ValueNotifier<AppConfig> _liveConfig;

  /// The margins currently committed to each panel's native surface, as the
  /// screen reads them ([panelScreenMargins]).
  ///
  /// Cached so [_applyPanelMargins] can tell whether one actually moved: the
  /// store notifies on every frame of a colour-picker drag, and re-committing
  /// every layer surface that often makes the bars flicker. Per surface rather
  /// than one value, because under `panel_join` a bar's margins depend on the
  /// bars it meets as well as on the theme.
  final Map<LayershellWindowController, PanelMargins> _panelMargins = {};

  /// How far past the bar the panel surfaces reach, and the theme the panels
  /// render — which lags the store across a switch that moves the reach, so a
  /// bar is never resized and restyled in one frame. See [PanelReachSequencer].
  late final PanelReachSequencer _panelTheme;

  /// What the panels draw: [_panelTheme]'s theme, blended into on a switch
  /// the way every other window's is by [ThemeTransition.instance].
  late final ThemeTransition _panelTransition;

  /// The depth each panel surface was last given, bar plus the reach actually
  /// applied: what [_panelsReached] waits for the views to lay out at.
  final Map<LayershellWindowController, int> _panelDepths = {};

  /// The panels the native surfaces on every monitor were last built from:
  /// what [_syncPanels] diffs the live `[panels]` against, and the geometry the
  /// margin, the reach and [_panelsReached] read. Starts as the startup
  /// snapshot and is replaced, never mutated, whenever the set or a panel's
  /// window geometry moves.
  late Map<String, PanelConfig> _panelGeometry;

  /// The screen corners two bars in [_panelGeometry] meet in, which — where
  /// the theme leaves that corner flush — is what grows every bar's surface for
  /// a `panel_join_radius` fillet; see `panel_join.dart`.
  Set<PanelCorner> _panelsJoined = const {};

  @override
  void initState() {
    super.initState();
    final appConfig = widget.appConfig;
    _liveConfig = ValueNotifier(appConfig);
    _panelGeometry = appConfig.panels;
    _lockHost = SessionLockHost(onChanged: _refreshWindows);
    _hasBackgroundSurface =
        (appConfig.background?.entries.isNotEmpty ?? false) ||
        appConfig.desktop.enabled;
    _subscriptions = [
      (widget.store, _onConfigChanged),
      (OsdStore.instance, _onOsdChanged),
      (InputTriggerStore.instance, _onSettingsTriggered),
      (LauncherController.instance, _onLauncherTriggered),
      (EmojiPickerController.instance, _onEmojiPickerTriggered),
      (ClipboardPanelController.instance, _onClipboardTriggered),
      (PowerController.instance, _onPowerKeyPressed),
      (PowerMenuController.instance, _onPowerMenuToggled),
      (ScreencastPickerController.instance, _onScreencastPickChanged),
      (InputCaptureConsentController.instance, _onInputCaptureConsentChanged),
      (PolkitAuthController.instance, _onPolkitAuthChanged),
      (CaptureSelectionController.instance, _onCaptureSelectionChanged),
      (WindowSwitcherController.instance, _onSwitcherChanged),
      (LockController.instance, _onLockRequested),
      (NotificationPanelController.instance, _onNotificationPanelToggled),
      // The badges are created and destroyed off the store's own emptiness,
      // which makes them appear the moment something arrives without anything
      // having to notice that it did.
      (NotificationStore.instance, _syncNotificationBadges),
      (SettingsController.instance, _onSettingsRouteRequested),
      (FilePickerController.instance, _onFilePickRequested),
      (ThemeStore.instance, _onThemeChanged),
      // The only signal a *reconfigured* monitor produces: GDK emits neither
      // `monitor-added` nor `monitor-removed` for a reposition, but every output
      // reports its new geometry over `wl_output`.
      (widget.outputs, _scheduleMonitorSync),
    ];
    for (final (listenable, handler) in _subscriptions) {
      listenable.addListener(handler);
    }
    // startThemeService() resolved the palette in main(), so the margin is known
    // before the first surface is built and no bar is created flush and then
    // nudged ([_createPanel] reads the store).
    _panelsJoined = panelJoinCorners(_panelGeometry.values);
    _panelTheme = PanelReachSequencer(
      initial: ThemeStore.instance.theme,
      target: () => ThemeStore.instance.theme,
      commit: _commitPanelReach,
      reached: _panelsReached,
      // The foliage's overhang, or room for the fillet where two bars meet —
      // read through the field, so a panel added beside another grows them
      // both on the next [PanelReachSequencer.update].
      reachOf: (theme) => panelSurfaceReach(theme, joined: _panelsJoined),
    );
    _panelTransition = ThemeTransition(
      source: _panelTheme.shown,
      read: () => _panelTheme.shown.value,
      // The store's name rather than anything the sequencer holds: by the time
      // a grown surface lets it restyle, the name has long since moved, and
      // that is what makes the late restyle a switch rather than an edit.
      identity: () => ThemeStore.instance.activeName,
    );

    // Mirrors folded into one, or a cloned display shows every surface twice.
    for (final monitor in distinctMonitors(listMonitors())) {
      _surfaces[monitorKey(monitor)] = _createSurfaces(monitor);
    }

    // React to monitors being plugged in / unplugged at runtime.
    _monitorWatcher = MonitorWatcher(_scheduleMonitorSync);

    // Fills [_rootEntries] before the first build, so the surfaces just created
    // are what the root [WindowManager] gets as `initialWindows`. Not
    // [_refreshWindows]: nothing is built yet, and `setState` from `initState`
    // is an error.
    _syncWindows();
  }

  /// Builds the layer-shell controllers (background + panels) for [monitor],
  /// realizing the native GTK windows immediately; the widgets rendering into
  /// them are attached on the next [build].
  _MonitorSurfaces _createSurfaces(MonitorInfo monitor) {
    LayershellWindowController? background;
    if (_hasBackgroundSurface) {
      background = LayershellWindowController(
        layer: LayerShellLayer.background,
        anchorEdges: const [
          LayerShellEdge.top,
          LayerShellEdge.bottom,
          LayerShellEdge.left,
          LayerShellEdge.right,
        ],
        keyboardMode: LayerShellKeyboardMode.none,
        monitor: monitor.gdkMonitor,
      );
      // The wallpaper has to reach under the panels, or a translucent panel
      // has nothing behind it to show.
      spanFullOutput(background);
    }

    // The top and bottom bars first: see [_panelCreationOrder].
    final panels = <String, LayershellWindowController>{
      for (final key in _panelCreationOrder(_panelGeometry.keys))
        key: _createPanel(monitor, _panelGeometry[key]!),
    };

    return _MonitorSurfaces(monitor, background, panels);
  }

  /// Builds one panel's layer-shell window on [monitor] — at startup, on a
  /// hotplug, and when [_syncPanels] finds a panel added or its geometry moved.
  LayershellWindowController _createPanel(
    MonitorInfo monitor,
    PanelConfig panelConfig,
  ) {
    final anchorEdges = anchorEdgesForPosition(panelConfig.anchor);
    final layer = layerFromString(panelConfig.layer);

    int? width;
    int? height;
    if (panelConfig.anchor == 'left' || panelConfig.anchor == 'right') {
      width = panelConfig.height;
    } else {
      height = panelConfig.height;
    }

    // No `keyboardMode`, deliberately: layer_shell defaults it to
    // [LayerShellKeyboardMode.none], which is what a bar wants — a panel that
    // takes focus takes it on every click and pulls it off whatever the user
    // was typing in. The cost is that a popup inherits `none`, so each one
    // borrows the keyboard for as long as it is open; see
    // [borrowSurfaceKeyboard].
    final controller = LayershellWindowController(
      width: width,
      height: height,
      layer: layer,
      anchorEdges: anchorEdges,
      exclusiveZone: panelConfig.height,
      monitor: monitor.gdkMonitor,
    );
    // Read when the window is made, so a monitor hot-plugged after a theme
    // change gets the current margin with no second call site.
    _commitPanelMargin(controller, panelConfig);
    // Grown past the bar only where the theme hangs something off it, and
    // only once the overhang has been handed back to the windows beneath.
    // A theme with nothing to hang leaves the surface exactly as created.
    // The committed reach rather than the store's: mid-switch, it is the one
    // the panels' theme was laid out for.
    _panelDepths[controller] = panelConfig.height;
    if (_panelTheme.committed > 0) {
      _applyPanelReach(controller, panelConfig, _panelTheme.committed);
    }
    return controller;
  }

  /// Builds the indicator window for [monitor]: a small card above the bottom
  /// edge. Anchoring to that edge alone lets layer-shell centre the window, and
  /// keeps the surface — and the region that swallows clicks — card-sized.
  LayershellWindowController _createOsd(MonitorInfo monitor) {
    // The surface is the card plus the theme's shadow: the card's Row has an
    // Expanded, so a shadow would be clipped. Deliberately the no-`attachEdge`
    // call — the OSD is bottom-centred with nothing to be flush against — and
    // `osd.dart` hands the same margin back with the same call, with nothing
    // linking the two at compile time.
    final shadow = popupShadowInsets(ThemeStore.instance.theme);
    final controller = LayershellWindowController(
      layer: LayerShellLayer.overlay,
      anchorEdges: const [LayerShellEdge.bottom],
      keyboardMode: LayerShellKeyboardMode.none,
      width: (kOsdWindowSize.width + shadow.horizontal).round(),
      height: (kOsdWindowSize.height + shadow.vertical).round(),
      monitor: monitor.gdkMonitor,
    );
    // A direct read: this commits to a native layer surface rather than
    // rendering, so it cannot go through [LiveConfigScope]. The bottom margin
    // gives back what the surface grew by, floored at 0 so a deep shadow cannot
    // push the card off-screen.
    final margin = (_liveConfig.value.osd.margin - shadow.bottom).round();
    controller.setMargin(LayerShellEdge.bottom, margin < 0 ? 0 : margin);
    return controller;
  }

  /// Creates the indicator windows when [OsdStore] gets a request and destroys
  /// them once it clears. While a request is live this does nothing — the card
  /// listens to the store itself, so a burst of volume-key presses maps to one
  /// window rather than one per press.
  void _onOsdChanged() {
    if (!mounted) return;
    final wanted = OsdStore.instance.current != null;
    if (wanted == _osd.isNotEmpty) return;

    if (wanted) {
      for (final entry in _surfaces.entries) {
        _osd[entry.key] = _createOsd(entry.value.monitor);
      }
      _refreshWindows();
      return;
    }

    final removed = _osd.values.toList();
    _osd.clear();
    _refreshWindows();
    _destroyAfterFrame(removed);
  }

  /// Builds the floating badge's window for [monitor]: a card pinned to the
  /// output's top-right corner.
  ///
  /// Deliberately **no** [spanFullOutput]. At the default exclusive zone of 0 the
  /// compositor has already placed the surface clear of the bars, margins
  /// included; [panelInsetsFor] would count every bar twice.
  LayershellWindowController _createBadge(MonitorInfo monitor) {
    final controller = LayershellWindowController(
      layer: LayerShellLayer.overlay,
      anchorEdges: const [LayerShellEdge.top, LayerShellEdge.right],
      // Nothing on the badge is typed into, and taking the keyboard off whatever
      // the user is working in to show them a bell would be worse than the
      // notification.
      keyboardMode: LayerShellKeyboardMode.none,
      width: kNotificationBadgeWindowSize.width.round(),
      height: kNotificationBadgeWindowSize.height.round(),
      monitor: monitor.gdkMonitor,
    );
    controller.setMargin(LayerShellEdge.top, kNotificationBadgeGap.round());
    controller.setMargin(LayerShellEdge.right, kNotificationBadgeGap.round());
    return controller;
  }

  /// Creates the badge windows when there is something to report and destroys
  /// them when there is not — [_onOsdChanged]'s shape and early return. The panel
  /// counts as "reported": the badge exists to open it, and on its default
  /// side it is a column down the badge's own edge.
  ///
  /// Silencing takes the badge away entirely, and it is the loudest thing
  /// silencing has to take: a card that plants itself in the corner of every
  /// output is the shell's most insistent way of asking for attention, so a
  /// user who has said "not now" and still gets it has not silenced anything.
  /// The store notifies on the flag, so flipping it here is a window teardown
  /// on the same listener a notification arriving is.
  ///
  /// So does the panel's check-all button, and that is the point of it: the
  /// badge asks for attention, and a notification the user has marked read is
  /// one they have said they are done being asked about. The list keeps it —
  /// [NotificationStore.markAllRead] removes nothing — so closing the panel
  /// afterwards leaves the messages there and the corner of the screen empty.
  ///
  /// Waving the pointer across the card takes it down too, and so does opening
  /// the panel, neither marking anything read — see
  /// [NotificationStore.badgeHidden] — until the next notification arrives.
  void _syncNotificationBadges() {
    if (!mounted) return;
    final store = NotificationStore.instance;
    final wanted =
        store.hasUnread &&
        !store.silenced &&
        !store.badgeHidden &&
        !_notifications.isOpen;
    if (wanted == _badges.isNotEmpty) return;

    if (wanted) {
      for (final entry in _surfaces.entries) {
        _badges[entry.key] = _createBadge(entry.value.monitor);
      }
      _refreshWindows();
      return;
    }

    final removed = _badges.values.toList();
    _badges.clear();
    _refreshWindows();
    _destroyAfterFrame(removed);
  }

  /// The notification panel's window, `[modules.notifications]`'s side and
  /// width — the clipboard history's shape (see [_createDockedWindow]).
  LayershellWindowController _createNotificationWindow(
    ffi.Pointer<ffi.NativeType>? monitor,
  ) {
    final controller = NotificationPanelController.instance;
    _notificationSide = controller.side;
    _notificationAnimation = controller.animation;
    final docked = _createDockedWindow(
      monitor,
      side: controller.side,
      width: controller.width,
    );
    _notificationShadowReach = docked.shadowReach;
    return docked.controller;
  }

  /// The bell module or the shortcut asked for the panel. The bell names the
  /// output it is on, so the panel docks against the screen whose bar was
  /// clicked; the shortcut names none, and the compositor puts it on the
  /// focused output.
  void _onNotificationPanelToggled() {
    if (!mounted) return;
    _toggleNotificationPanel(
      monitor: _monitorForConnector(
        NotificationPanelController.instance.output,
      ),
    );
  }

  /// Toggles the panel, opening it on [monitor] when one is named. The badge
  /// names its own, so the panel arrives on the display just clicked rather than
  /// wherever the pointer last crossed a boundary.
  void _toggleNotificationPanel({ffi.Pointer<ffi.NativeType>? monitor}) {
    if (_notifications.isOpen) {
      // NotificationPanel plays its exit animation, then calls back into
      // [_onNotificationPanelClosed].
      _notifications.closing.value = true;
      return;
    }
    _notifications.open(monitor: monitor);
    NotificationPanelController.instance.setOpen(true);
    // The panel is what the badge was asking the user to open, so once it has
    // been the badge has done its job: it stays down after the panel closes,
    // messages still unread, until something new arrives. `hideBadge`'s
    // notification lands on the listener below and takes the badges down —
    // they would sit under the panel's own edge anyway.
    NotificationStore.instance.hideBadge();
    _syncNotificationBadges();
    _refreshWindows();
  }

  /// Called by [NotificationPanel] once its exit animation has finished — from
  /// the bell, the badge, the shortcut, its own close button, or a
  /// notification opening what it is about.
  void _onNotificationPanelClosed() {
    if (!mounted) return;
    final removed = _notifications.take();
    if (removed == null) return;
    NotificationPanelController.instance.setOpen(false);
    _undock(removed);
    _refreshWindows();
    _destroyAfterFrame([removed]);
    // Deliberately no badge back for what is still unread: the user has seen
    // the list, and the bell keeps the count. Only a new arrival — which clears
    // [NotificationStore.badgeHidden] — brings the card back.
    _syncNotificationBadges();
  }

  /// The global "open settings" shortcut fired. It toggles: close the overlay
  /// if it is up, open it otherwise.
  void _onSettingsTriggered() {
    if (!mounted) return;
    if (_settings.isOpen) {
      // SettingsOverlay plays its fade-out then calls _onSettingsClosed.
      _settings.closing.value = true;
    } else {
      // Whatever is up steps aside — two stacked focus-taking overlay surfaces
      // have no defined focus order. Registering with the coordinator in
      // [_openSettings] is what does it.
      _openSettings();
    }
  }

  /// The launcher was asked for, by its shortcut or by the bar module. Toggles
  /// the same way the settings overlay does.
  void _onLauncherTriggered() {
    if (!mounted) return;
    if (_launcher.isOpen) {
      _launcher.closing.value = true;
    } else {
      _openLauncher();
    }
  }

  /// Opens the launcher as a full-screen overlay-layer window.
  ///
  /// Unlike [_openSettings] this passes no monitor: miracle places shell surfaces
  /// on its focused output, so the launcher appears where the user is looking.
  /// `onDemand` keyboard makes the field typeable at once.
  void _openLauncher() {
    _launcher.open();
    _refreshWindows();
  }

  /// The machine's physical power button was pressed.
  ///
  /// What that means is `[power] key_action`, read from the *live* config: the
  /// binding latches at registration, but the action is a Settings dropdown and
  /// has to take effect on the next press. A configured verb runs unconfirmed,
  /// because choosing one *is* the confirmation; the default menu toggles.
  void _onPowerKeyPressed() {
    if (!mounted) return;
    final action = _liveConfig.value.power.keyAction;
    if (action == PowerKeyAction.none) return;
    if (action == PowerKeyAction.menu) {
      _togglePowerMenu();
      return;
    }
    final verb = powerActionFor(action);
    if (verb != null) unawaited(PowerActions.run(verb));
  }

  /// The bar's power button was pressed.
  ///
  /// Straight to the menu, with no `[power] key_action` in the way: that key
  /// says what the *physical* button does, and a bar icon that inherited it
  /// would be one small target in a row of them that shuts the machine down on
  /// a mis-click — or, on `none`, does nothing at all.
  void _onPowerMenuToggled() {
    if (!mounted) return;
    _togglePowerMenu();
  }

  /// Puts the power menu up, or starts its fade-out if it is already up.
  void _togglePowerMenu() {
    if (_powerMenu.isOpen) {
      _powerMenu.closing.value = true;
    } else {
      _openPowerMenu();
    }
  }

  /// Opens the power menu as a full-screen overlay-layer window.
  ///
  /// Like the launcher and unlike the settings overlay, no monitor: the
  /// compositor puts it on its focused output, which is where the user is.
  void _openPowerMenu() {
    _powerMenu.open();
    _refreshWindows();
  }

  /// Called by [PowerMenuOverlay] once its fade-out has finished.
  void _onPowerMenuClosed() {
    if (!mounted) return;
    final removed = _powerMenu.take();
    if (removed == null) return;
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// An application asked to share the screen (or the pick was answered).
  ///
  /// The portal backend is blocked inside `Start` awaiting
  /// [ScreencastPickerController]. Includes the case where the *portal*
  /// cancelled (`Request.Close`) rather than the user.
  void _onScreencastPickChanged() {
    if (!mounted) return;
    final request = ScreencastPickerController.instance.pending;
    if (request != null) {
      if (_screencastPicker.isOpen) return;
      // Like the launcher (and unlike settings) no monitor is passed, so the
      // compositor puts the picker on the focused output — where the user is.
      _screencastRequest = request;
      _screencastPicker.open();
      _refreshWindows();
    } else if (_screencastPicker.isOpen) {
      _screencastPicker.closing.value = true;
    }
  }

  /// An application asked to capture the keyboard and mouse (or the question
  /// was answered, or withdrawn by the portal).
  void _onInputCaptureConsentChanged() {
    if (!mounted) return;
    final request = InputCaptureConsentController.instance.pending;
    if (request != null) {
      if (_inputCaptureConsent.isOpen) return;
      // No monitor: the compositor puts it on the focused output.
      _inputCaptureRequest = request;
      _inputCaptureConsent.open();
      _refreshWindows();
    } else if (_inputCaptureConsent.isOpen) {
      _inputCaptureConsent.closing.value = true;
    }
  }

  /// Called by [InputCaptureConsentDialog] once its fade-out has finished.
  void _onInputCaptureConsentClosed() {
    if (!mounted) return;
    final removed = _inputCaptureConsent.take();
    if (removed == null) return;
    _inputCaptureRequest = null;
    // A prompt torn down unanswered still owes the portal a reply — a no.
    InputCaptureConsentController.instance.cancel();
    _refreshWindows();
    _destroyAfterFrame([removed]);
    // A request that arrived while this one was animating out.
    _onInputCaptureConsentChanged();
  }

  /// A capture module asked the user to choose what to capture.
  ///
  /// Unlike every other root-owned surface this cannot be raised inside the
  /// notification that asked for it, because its rectangles come from a
  /// `GET_TREE` round trip. [_selectionOpening] covers that gap.
  void _onCaptureSelectionChanged() {
    if (!mounted) return;
    final request = CaptureSelectionController.instance.pending;
    if (request == null) {
      if (_selector.isNotEmpty) _selectionClosing.value = true;
      return;
    }
    if (_selector.isNotEmpty || _selectionOpening) return;
    unawaited(_openSelection(request));
  }

  Future<void> _openSelection(SelectionRequest request) async {
    _selectionOpening = true;
    try {
      final scene = await _readCaptureScene();
      if (!mounted) return;
      // Whatever is pending *now*, which need not be the request that got us
      // here: the controller supersedes, so a second click while the socket was
      // answering has already cancelled ours. The scene is equally the answer
      // for either, so the one thing that must not happen is bailing out — that
      // would strand the newer request with no surfaces.
      final pending = CaptureSelectionController.instance.pending;
      if (pending == null) return;

      _selectionRequest = pending;
      _selectionScene = scene;
      _selectionAnswer = null;
      _selectionClosing.value = false;
      for (final entry in _surfaces.entries) {
        _selector[entry.key] = _createSelector(entry.value.monitor);
      }
      // Modal, like the two consent pickers: a full-screen surface that has taken
      // the pointer must not be dismissed by something else wanting the screen,
      // and only the user's own Escape, right-click or pick may answer it.
      _selectionHandle = PopupCoordinator.instance.open(
        owner: _selectionOwner,
        policy: TransientPolicy.modal,
        onDismiss: () => _selectionClosing.value = true,
      );
      _refreshWindows();
    } finally {
      _selectionOpening = false;
    }
  }

  /// The windowing environment, or an empty one.
  ///
  /// One read for the machine — see [CaptureScene]. A tree that will not arrive
  /// or parse costs the *window* mode its rectangles and nothing else.
  Future<CaptureScene> _readCaptureScene() async {
    final connection = widget.miracle.connection;
    if (connection == null) return CaptureScene.empty;
    try {
      return CaptureScene.fromTree(await connection.getTree());
    } catch (error) {
      debugPrint('capture selection: could not read the window tree: $error');
      return CaptureScene.empty;
    }
  }

  /// Builds one selection surface: the whole of one output, on the overlay
  /// layer, taking the keyboard so Escape reaches it.
  LayershellWindowController _createSelector(MonitorInfo monitor) {
    final controller = LayershellWindowController(
      layer: LayerShellLayer.overlay,
      anchorEdges: const [
        LayerShellEdge.top,
        LayerShellEdge.bottom,
        LayerShellEdge.left,
        LayerShellEdge.right,
      ],
      keyboardMode: LayerShellKeyboardMode.onDemand,
      monitor: monitor.gdkMonitor,
    );
    // Or the compositor shrinks it into the gap between the panels, and the
    // area under the bars could neither be selected nor dimmed.
    spanFullOutput(controller);
    return controller;
  }

  void _onSelectionPicked(CaptureTarget target) {
    if (!mounted) return;
    _selectionAnswer = target;
    _selectionClosing.value = true;
  }

  void _onSelectionCancelled() {
    if (!mounted) return;
    _selectionAnswer = null;
    _selectionClosing.value = true;
  }

  /// Called by every selection surface once it has stopped painting; the first
  /// takes them all down.
  ///
  /// The controller is answered here rather than at the click, so
  /// `runCaptureFlow` starts its settle from the teardown rather than the click.
  void _onSelectionClosed() {
    if (!mounted || _selector.isEmpty) return;
    final removed = _selector.values.toList();
    _selector.clear();
    _selectionRequest = null;
    _selectionScene = CaptureScene.empty;
    PopupCoordinator.instance.close(_selectionHandle);
    _selectionHandle = null;
    final answer = _selectionAnswer;
    _selectionAnswer = null;
    _refreshWindows();
    _destroyAfterFrame(removed);
    CaptureSelectionController.instance.complete(answer);
  }

  /// The window switcher opened, or ended.
  ///
  /// Only the *session* is signalled here; the cycling itself never reaches the
  /// root, because the selection is a [ValueNotifier] the cells listen to
  /// directly. A surface per output is a native window per output, and Alt+Tab
  /// is pressed often enough that rebuilding them on every press of Tab would
  /// be the most expensive thing in the shell.
  void _onSwitcherChanged() {
    if (!mounted) return;
    final controller = WindowSwitcherController.instance;
    if (!controller.isOpen) {
      if (_switcher.isNotEmpty) _switcherClosing.value = true;
      return;
    }
    if (_switcher.isNotEmpty) {
      // A second Alt+Tab inside the first one's fade. Surfaces exist here only
      // while an exit is playing — cycling notifies nobody, so the only
      // notification that finds them is this one — and they cannot be reused:
      // [FadeOverlayScaffold] latches its exit, so clearing the notifier would
      // leave the new session drawn on windows already on their way to being
      // destroyed. The new one waits and gets a fresh set.
      _switcherReopen = true;
      // The fading surface gave its grab back when the last session committed,
      // so until the new set is mapped nothing in the shell is reading the
      // keyboard — and this session's own release would go unheard. The old
      // surface is still up and its overlay is still mounted, so take the grab
      // back on it for the gap. It may cost the previous session's switch, if
      // that one's commands have not reached miracle yet; a user who has
      // started choosing again is telling us which window they want, and it is
      // the last choice that should win.
      _grantSwitcherKeyboard();
      return;
    }
    _openSwitcher(controller);
  }

  void _openSwitcher(WindowSwitcherController controller) {
    // Switching is miracle's IPC, so on another compositor there is nothing a
    // pick could do. Its keys are not registered there either, unless the
    // environment could not say which compositor this is and the socket had
    // not yet answered when they were.
    if (widget.miracle.unsupported) {
      controller.cancel();
      return;
    }
    if (_surfaces.isEmpty) {
      // No monitor, so no surface, so nothing will ever call
      // [_onSwitcherClosed] — a session opened here would stay open with no
      // way of ending it and would swallow every later Alt+Tab.
      controller.cancel();
      return;
    }
    _switcherWindows = controller.windows;
    _switcherAvailable = OpenWindowStore.instance.available;
    _switcherClosing.value = false;
    // The first monitor enumerated is the one that takes the keyboard. Which
    // one is arbitrary and invisible — the surfaces are identical and nothing
    // is typed into them — but it must be *one*, and it must be a monitor that
    // gets a surface, which the guard above is what guarantees.
    _switcherKeyboardKey = _surfaces.keys.first;
    for (final entry in _surfaces.entries) {
      _switcher[entry.key] = _createSwitcher(
        entry.value.monitor,
        keyboard: entry.key == _switcherKeyboardKey,
      );
    }
    // The root owns the surfaces, so the root is what can hand the grab back.
    controller.onReleaseKeyboard = _releaseSwitcherKeyboard;
    // A menu policy, not a modal one: the switcher owes nobody an answer, and
    // anything else that wants the screen — the lock, a polkit prompt — should
    // be free to take it out from under a gesture the user has walked away
    // from. Its dismiss is the cancel, so nothing is switched to.
    _switcherHandle = PopupCoordinator.instance.open(
      owner: _switcherOwner,
      policy: TransientPolicy.menu,
      onDismiss: controller.cancel,
    );
    _refreshWindows();
  }

  /// One switcher surface: the whole of one output, on the overlay layer.
  ///
  /// [LayerShellKeyboardMode.exclusive] on the one that reads the keyboard,
  /// not `onDemand`: nothing here is clicked to focus it, and the surface has
  /// to be holding the keyboard *before* the user lets go of a key they are
  /// already holding down.
  LayershellWindowController _createSwitcher(
    MonitorInfo monitor, {
    required bool keyboard,
  }) {
    final controller = LayershellWindowController(
      layer: LayerShellLayer.overlay,
      anchorEdges: const [
        LayerShellEdge.top,
        LayerShellEdge.bottom,
        LayerShellEdge.left,
        LayerShellEdge.right,
      ],
      keyboardMode: keyboard
          ? LayerShellKeyboardMode.exclusive
          : LayerShellKeyboardMode.none,
      monitor: monitor.gdkMonitor,
    );
    // Or the compositor shrinks it into the gap between the panels and the
    // card is centred on the space left over rather than on the screen.
    spanFullOutput(controller);
    return controller;
  }

  /// Hands the compositor's keyboard grab back, before
  /// [WindowSwitcherController] asks miracle to focus the window the user chose.
  ///
  /// Not an optimization and not tidiness: an exclusive layer surface is
  /// `mir_focus_mode_grabbing` to Mir, and miral refuses every focus change
  /// while a grabbing window is the active one — so the switch would be
  /// swallowed, reported successful, and undone by the compositor refocusing
  /// the window the user came from as these surfaces go away. See
  /// [WindowSwitcherController.commit] for the ordering that makes the release
  /// land first.
  ///
  /// [_switcherKeyboardKey] is deliberately *not* cleared: the surface is still
  /// the one that would read the keyboard, and a session that reopens mid-fade
  /// takes the grab back on it. [_onSwitcherClosed] is what forgets it.
  void _releaseSwitcherKeyboard() =>
      _setSwitcherKeyboard(LayerShellKeyboardMode.none);

  /// Takes the grab back on the surface that last held it. See
  /// [_onSwitcherChanged]'s reopen branch, the only thing that needs it.
  void _grantSwitcherKeyboard() =>
      _setSwitcherKeyboard(LayerShellKeyboardMode.exclusive);

  /// Puts the one keyboard-taking switcher surface into [mode].
  ///
  /// Guarded on [LayershellWindowController.isDestroyed] rather than assumed
  /// live — every getter on a destroyed controller throws, and a monitor
  /// unplugged mid-gesture destroys the surface before the session ends — and
  /// on the mode already being the one asked for, so nothing is sent twice.
  /// The commit is forced for [setPanelMargin]'s reason: a keyboard-mode change
  /// on a mapped surface only queues a resize, and an idle shell produces no
  /// frame to carry it.
  void _setSwitcherKeyboard(LayerShellKeyboardMode mode) {
    final key = _switcherKeyboardKey;
    if (key == null) return;
    final controller = _switcher[key];
    if (controller == null || controller.isDestroyed) return;
    if (controller.keyboardMode == mode) return;
    controller.setKeyboardMode(mode);
    controller.tryForceCommit();
  }

  /// Called by the switcher surfaces once they have stopped painting; the first
  /// takes them all down.
  void _onSwitcherClosed() {
    if (!mounted || _switcher.isEmpty) return;
    final removed = _switcher.values.toList();
    _switcher.clear();
    _switcherKeyboardKey = null;
    WindowSwitcherController.instance.onReleaseKeyboard = null;
    _switcherWindows = const [];
    PopupCoordinator.instance.close(_switcherHandle);
    _switcherHandle = null;
    _refreshWindows();
    _destroyAfterFrame(removed);
    if (!_switcherReopen) return;
    _switcherReopen = false;
    // The session that arrived mid-exit. Still open unless the user has let go
    // again since, in which case it has already answered itself.
    final controller = WindowSwitcherController.instance;
    if (controller.isOpen) _openSwitcher(controller);
  }

  /// polkitd asked the user to prove who they are (or the prompt was answered).
  ///
  /// The agent is blocked inside `BeginAuthentication` awaiting
  /// [PolkitAuthController] — including when *polkitd* withdrew the request. A
  /// superseding request has already been declined by the controller, so all that
  /// is left here is bringing its window down.
  void _onPolkitAuthChanged() {
    if (!mounted) return;
    final session = PolkitAuthController.instance.pending;
    if (session == null) {
      if (_polkitPrompt.isOpen) _polkitPrompt.closing.value = true;
      return;
    }
    if (_polkitPrompt.isOpen) {
      if (identical(_polkitSession, session)) return;
      _polkitPrompt.closing.value = true;
      return;
    }
    _polkitSession = session;
    // No `monitor:`, like the launcher: the compositor puts the surface on its
    // focused output, which is the display the user was working on when whatever
    // asked for privileges asked for them.
    _polkitPrompt.open();
    _refreshWindows();
  }

  /// Called by [PolkitAuthDialog] once its fade-out has finished.
  void _onPolkitPromptClosed() {
    if (!mounted) return;
    final session = _polkitSession;
    final removed = _polkitPrompt.take();
    if (removed == null) return;
    _polkitSession = null;
    if (session != null) {
      // A window taken down without the user answering — the session lock, a
      // superseding request, the shell shutting down — is a refusal, and the
      // helper sitting on a PAM prompt has to be told rather than left running.
      if (!session.isFinished) session.cancel();
      // Guarded on identity rather than a bare `complete`: a superseding request
      // may be pending by now, and answering *that* with the outcome of the
      // dialog the user was looking at would resolve a prompt nobody has seen.
      PolkitAuthController.instance.finish(
        session,
        session.outcome ?? PolkitAuthOutcome.cancelled,
      );
    }
    _refreshWindows();
    _destroyAfterFrame([removed]);
    // A request that arrived while this one was animating out.
    _onPolkitAuthChanged();
  }

  /// Called by [ScreencastPickerOverlay] once its fade-out has finished.
  void _onScreencastPickerClosed() {
    if (!mounted) return;
    final removed = _screencastPicker.take();
    if (removed == null) return;
    _screencastRequest = null;
    // A window torn down without the user answering (the shell is shutting
    // down, or the frontend withdrew) still owes the portal a reply.
    ScreencastPickerController.instance.cancel();
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// Called by [LauncherOverlay] once it is finished with its window — after
  /// the fade-out, or immediately when an application was launched.
  void _onLauncherClosed() {
    if (!mounted) return;
    final removed = _launcher.take();
    if (removed == null) return;
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// The emoji picker's shortcut fired. Toggles the way the launcher's does.
  void _onEmojiPickerTriggered() {
    if (!mounted) return;
    if (_emojiPicker.isOpen) {
      _emojiPicker.closing.value = true;
    } else {
      _openEmojiPicker();
    }
  }

  /// Opens the emoji picker as a full-screen overlay-layer window.
  ///
  /// No monitor, for [_openLauncher]'s reason: miracle places it on the focused
  /// output, which is where the user is — and this window exists to hand a
  /// character back to whatever they were typing into.
  void _openEmojiPicker() {
    _emojiPicker.open();
    _refreshWindows();
  }

  /// Called by [EmojiPickerOverlay] once it is finished with its window —
  /// after the fade-out, or immediately when something was copied.
  void _onEmojiPickerClosed() {
    if (!mounted) return;
    final removed = _emojiPicker.take();
    if (removed == null) return;
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// Puts a picked emoji on the clipboard, and says so when it could not.
  ///
  /// Fired and not awaited, because the picker closes on the same keystroke. Only
  /// a failure is reported, through the notification store rather than a card
  /// that is already gone.
  void _onEmojiCopied(String char) {
    unawaited(
      copyTextToClipboard(char).then((result) {
        if (result == ClipboardResult.copied) return;
        final store = NotificationStore.instance;
        store.addOrReplace(
          NotificationItem(
            id: store.allocateId(),
            appName: 'Moonswing',
            summary: 'Could not copy $char',
            body: result == ClipboardResult.unavailable
                ? 'The emoji picker copies through $kClipboardCommand, which '
                      'is not installed. Install $kClipboardPackage to use it.'
                : '$kClipboardCommand could not take the clipboard.',
            actions: const [],
            // Stays until dismissed: it is the only place the reason is written
            // down, and the user is by now looking at a field that did not
            // receive a paste.
            expireTimeout: 0,
            arrivedAt: DateTime.now(),
          ),
        );
      }),
    );
  }

  /// The monitor a bar button's click came from, by connector — which is also
  /// how [_surfaces] is keyed. Not found (outputs still being enumerated, a GDK
  /// that reports no connector) is null, and the compositor then puts the
  /// window on the focused output: where the click was.
  ffi.Pointer<ffi.NativeType>? _monitorForConnector(String? output) {
    if (output == null || output.isEmpty) return null;
    return (_surfaces[output]?.monitor ??
            _surfaces.values
                .where((s) => s.monitor.connector == output)
                .firstOrNull
                ?.monitor)
        ?.gdkMonitor;
  }

  /// The window for a docked panel — the clipboard history or the
  /// notification panel: full-height against [side] of the output, [width]
  /// wide plus the strip its shadow falls in, which is answered alongside.
  ///
  /// Four choices make it what it is:
  ///
  /// - **Keyboard `none`.** Both panels are used beside the window the user is
  ///   working in; a surface that took focus on every click would take it off
  ///   that window.
  /// - **An exclusive zone of 0**: it reserves nothing, so opening a panel
  ///   moves no window — it lies over them, a flyout rather than a dock. Zero
  ///   rather than -1 (no [spanFullOutput]) because 0 still asks to be kept
  ///   clear of the zones others reserved, so it runs between the bars, never
  ///   under them.
  /// - **A shadow strip handed back to the windows.** The theme's shadow falls
  ///   across the inner edge onto whatever is beneath, so the surface is grown
  ///   by its reach — but only once that strip is out of the input region,
  ///   [setPanelReach]'s rule, or a click on the shadow would be swallowed.
  /// - **The top layer**, a dock's: above windows, below the overlays.
  ///
  /// With no zone of its own, nothing in the compositor stops a second panel
  /// docked against the same edge landing on the first; [_placeDocks] does.
  ({LayershellWindowController controller, int shadowReach})
  _createDockedWindow(
    ffi.Pointer<ffi.NativeType>? monitor, {
    required DockSide side,
    required int width,
  }) {
    final controller = LayershellWindowController(
      layer: LayerShellLayer.top,
      anchorEdges: [
        side == DockSide.left ? LayerShellEdge.left : LayerShellEdge.right,
        LayerShellEdge.top,
        LayerShellEdge.bottom,
      ],
      width: width,
      // height omitted: top+bottom anchoring makes this full-height.
      exclusiveZone: 0,
      keyboardMode: LayerShellKeyboardMode.none,
      monitor: monitor,
    );
    // A docked column is a vertical bar as far as the arithmetic goes: depth
    // against its edge, overhang into the screen. The theme as it is now; a
    // switch while the panel is up restyles it inside the strip it was given.
    final reach = dockedPanelShadowReach(ThemeStore.instance.theme);
    final shadowReach = reach > 0
        ? setPanelReach(
            controller,
            anchor: side.configName,
            thickness: width,
            reach: reach,
          )
        : 0;
    _docks[controller] = (monitor: monitor, side: side, width: width);
    _placeDocks();
    return (controller: controller, shadowReach: shadowReach);
  }

  /// Puts each open docked panel beside the ones that opened before it against
  /// the same edge of the same output, by a margin on that edge: what a
  /// reserved zone used to do for them. Beside the earlier panel itself, not
  /// its shadow, which the later one covers.
  ///
  /// An output nobody named (the shortcut's — the compositor's choice) is
  /// taken to be the same as any: two panels side by side on different screens
  /// leave a gap, while two on one screen taken for different ones would hide
  /// one under the other.
  void _placeDocks() {
    final placed = <_Dock>[];
    for (final MapEntry(key: controller, value: dock) in _docks.entries) {
      var margin = 0;
      for (final earlier in placed) {
        if (earlier.side != dock.side) continue;
        final a = earlier.monitor, b = dock.monitor;
        if (a != null && b != null && a != b) continue;
        margin += earlier.width;
      }
      placed.add(dock);
      if (controller.isDestroyed) continue;
      controller.setMargin(
        dock.side == DockSide.left ? LayerShellEdge.left : LayerShellEdge.right,
        margin,
      );
      // A margin change on a mapped surface only queues a resize; see
      // [setPanelMargin].
      controller.tryForceCommit();
    }
  }

  /// A docked panel's window is going: the ones still open close up against
  /// the edge again.
  void _undock(LayershellWindowController controller) {
    if (_docks.remove(controller) == null) return;
    _placeDocks();
  }

  /// The clipboard history's window, `[modules.clipboard]`'s side and width.
  LayershellWindowController _createClipboardWindow(
    ffi.Pointer<ffi.NativeType>? monitor,
  ) {
    final config = ClipboardHistoryStore.instance.config;
    _clipboardSide = config.side;
    _clipboardAnimation = config.animation;
    final docked = _createDockedWindow(
      monitor,
      side: config.side,
      width: config.width,
    );
    _clipboardShadowReach = docked.shadowReach;
    return docked.controller;
  }

  /// The bar's clipboard button was pressed. Toggles: a press while the panel
  /// is up closes it, wherever it is docked.
  void _onClipboardTriggered() {
    if (!mounted) return;
    if (_clipboard.isOpen) {
      _clipboard.closing.value = true;
      return;
    }
    _clipboard.open(
      monitor: _monitorForConnector(ClipboardPanelController.instance.output),
    );
    ClipboardPanelController.instance.setOpen(true);
    _refreshWindows();
  }

  /// Called by [ClipboardPanel] once its exit has finished.
  void _onClipboardClosed() {
    if (!mounted) return;
    final removed = _clipboard.take();
    if (removed == null) return;
    ClipboardPanelController.instance.setOpen(false);
    _undock(removed);
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// Opens the settings overlay as a single full-monitor layer-shell window on
  /// the overlay layer with `onDemand` keyboard focus so its text fields and
  /// Escape-to-close work.
  ///
  /// On [output] when a bar button named the one it was clicked on — and,
  /// should that not be found, wherever the compositor puts it, the focused
  /// output being where the click just was. Otherwise the first connected
  /// monitor.
  void _openSettings([SettingsRoute? route, String? output]) {
    if (_surfaces.isEmpty) return;
    _settingsRoute = route;
    _settingsTab.value = route?.tab ?? OverviewTab.calendar;
    _settings.open(
      monitor: output != null
          ? _monitorForConnector(output)
          : _surfaces.values.first.monitor.gdkMonitor,
    );
    _refreshWindows();
  }

  /// Called by [SettingsOverlay] once its fade-out has finished (from the toggle
  /// shortcut or its own Escape handler), so the native window can be torn down.
  void _onSettingsClosed() {
    if (!mounted) return;
    final removed = _settings.take();
    _settingsRoute = null;
    _refreshWindows();
    if (removed != null) _destroyAfterFrame([removed]);

    // A route that arrived while the overlay was up: the old window has now
    // finished its fade-out, so reopen at the requested page.
    final pending = _pendingSettingsRoute;
    if (pending != null) {
      final output = _pendingSettingsOutput;
      _pendingSettingsRoute = null;
      _pendingSettingsOutput = null;
      _openSettings(pending, output);
    }
  }

  /// Something asked for the settings overlay at a particular page.
  ///
  /// Unlike [_onSettingsTriggered] this never toggles. An overlay already on
  /// screen is closed and reopened, because it seeds its tab in `initState`.
  void _onSettingsRouteRequested() {
    if (!mounted) return;
    final controller = SettingsController.instance;
    final toggled = controller.pendingToggle;
    if (toggled != null) {
      final output = controller.output;
      controller.consume();
      _onSettingsToggled(toggled, output);
      return;
    }
    final route = controller.pending;
    if (route == null) return;
    final output = controller.output;
    controller.consume();

    if (!_settings.isOpen) {
      _openSettings(route, output);
      return;
    }
    if (_settingsRoute == route) return;
    _pendingSettingsRoute = route;
    _pendingSettingsOutput = output;
    _settings.closing.value = true;
  }

  /// A bar button — the clock, the todo button, the keyboard icon — asked for
  /// [tab] of the overview, from the bar on [output].
  ///
  /// Not up: it opens there, on that tab. Up on another tab: it switches in
  /// place, through [_settingsTab], keeping where the user moved it and
  /// whatever the other tabs hold. Up on this tab: it closes, which is the
  /// toggle the three buttons have always been.
  ///
  /// On its way out — most often because the press that asked is the one
  /// that dismissed it, on another monitor's bar — it comes back on that tab
  /// and that output once the fade has finished, rather than the press being
  /// lost.
  void _onSettingsToggled(String tab, String? output) {
    if (!_settings.isOpen) {
      _openSettings(SettingsRoute.tab(tab), output);
      return;
    }
    if (_settings.closing.value) {
      _pendingSettingsRoute = SettingsRoute.tab(tab);
      _pendingSettingsOutput = output;
      return;
    }
    if (_settingsTab.value == tab) {
      _settings.closing.value = true;
      return;
    }
    _settingsTab.value = tab;
  }

  /// "Add application…" / "Add file or folder…" from the desktop's empty-space
  /// menu. The picker is asked for through [FilePickerController] because the
  /// desktop cannot host one; the chosen paths are pinned at [cell].
  Future<void> _onDesktopAddRequested({
    required bool applications,
    required GridCell cell,
  }) async {
    // Applications get a searchable list of what is installed, with icons —
    // nobody should have to know their launcher lives in
    // /usr/share/applications/firefox.desktop.
    if (applications) {
      _openAppChooser(cell);
      return;
    }

    final paths = await FilePickerController.instance.pick(
      const FilePickerRequest(
        filters: [FilePickerFilter.all],
        allowDirectories: true,
      ),
    );
    if (paths == null || paths.isEmpty || !mounted) return;
    for (final path in paths) {
      _pinToDesktop(desktopItemForPath(path), cell);
    }
  }

  /// Pins [item] at [cell], or as near to it as the grid allows.
  void _pinToDesktop(DesktopItem item, GridCell cell) {
    final store = DesktopStore.instance;
    // Nominal geometry: the surface that raised the menu knows the real one, but
    // placement only needs a free cell and the desktop reflows anything out of
    // range at render time.
    final geometry = computeGridGeometry(const Size(1920, 1080), store.config);
    store.addItem(item.copyWith(column: cell.column, row: cell.row), geometry);
  }

  /// Opens the application chooser as a full-screen overlay-layer window.
  ///
  /// Like the launcher, no monitor: the compositor puts it on the focused
  /// output. The rows hold `GAppInfo` pointers from the index, so the index is
  /// pinned for the window's lifetime exactly as `_openLauncher` does.
  void _openAppChooser(GridCell cell) {
    if (_appChooser.isOpen) return;
    _appChooserCell = cell;
    // A direct close on dismiss: the chooser has no exit animation to play.
    _appChooser.open(onDismiss: _closeAppChooser);
    _refreshWindows();
  }

  void _closeAppChooser() {
    final removed = _appChooser.take();
    if (removed == null) return;
    _appChooserCell = null;
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// Flips one background surface between `none` and `onDemand` keyboard
  /// interactivity, for the duration of an in-place rename.
  ///
  /// Not left `onDemand`: a full-output surface that can take focus would let a
  /// stray desktop click steal it from the focused application. Cached in a set
  /// on the [_panelMargins] precedent.
  ///
  /// A loan from the same count the desktop's own menus draw on
  /// ([borrowSurfaceKeyboard]), not a flip of the surface: a rename starts from
  /// a menu that is still closing, and that menu handing the keyboard back must
  /// not take it from the field that has just appeared.
  void _setDesktopKeyboard(String monitorKey, bool wanted) {
    if (_desktopKeyboard.contains(monitorKey) == wanted) return;
    final controller = _surfaces[monitorKey]?.background;
    if (controller == null) return;
    if (wanted) {
      borrowSurfaceKeyboard(controller);
      _desktopKeyboard.add(monitorKey);
    } else {
      returnSurfaceKeyboard(controller);
      _desktopKeyboard.remove(monitorKey);
    }
  }

  /// A surface that cannot host a modal asked for a file picker.
  ///
  /// The desktop grid is the caller: on the background layer a picker would be
  /// drawn under every application window. This puts one on the overlay layer
  /// instead, with keyboard focus so Escape works.
  void _onFilePickRequested() {
    if (!mounted) return;
    final request = FilePickerController.instance.pending;
    if (request == null) {
      if (_filePicker.isOpen) _closeFilePicker();
      return;
    }
    if (_filePicker.isOpen) return;

    // Like the launcher, no monitor: the compositor puts it on the focused
    // output, where the user just right-clicked. A dismissal closes directly —
    // cancelling a modal picker has no exit animation — and only
    // [FilePickerController] may resolve the awaited pick.
    _filePicker.open(onDismiss: _closeFilePicker);
    _refreshWindows();
  }

  void _closeFilePicker() {
    final removed = _filePicker.take();
    if (removed == null) return;
    _refreshWindows();
    _destroyAfterFrame([removed]);
  }

  /// Reconciles the registry with the windows the root wants open, and rebuilds
  /// so their content follows whatever state changed.
  ///
  /// The halves stay in this order and in one call: a caller following it with
  /// [_destroyAfterFrame] relies on the dropped view having been detached first,
  /// since destroying a window Flutter still renders into aborts the process.
  void _refreshWindows() {
    if (!mounted) return;
    _syncWindows();
    setState(() {});
  }

  /// Brings the root's own entries in the [WindowRegistry] in line with
  /// [_desiredWindows], touching nothing else in it.
  ///
  /// Windows are matched on their controller, so a surface still wanted keeps its
  /// entry and builder — which is why those builders read the root's fields
  /// rather than capturing them.
  void _syncWindows() {
    final desired = _desiredWindows();
    final wanted = <BaseWindowController>{
      for (final window in desired) window.controller,
    };
    for (final controller in _rootEntries.keys.toList(growable: false)) {
      if (wanted.contains(controller)) continue;
      final gone = _rootEntries.remove(controller)!;
      _registry?.unregister(gone);
    }
    for (final window in desired) {
      if (_rootEntries.containsKey(window.controller)) continue;
      final entry = WindowEntry(
        controller: window.controller,
        builder: window.builder,
      );
      _rootEntries[window.controller] = entry;
      if (_registry case final registry?) {
        registry.register(entry);
      } else {
        // Nothing below has built yet, so the manager holds nothing a fresh
        // state would lose — see [_registry]. `initialWindows` reads
        // [_rootEntries], which now carries this one too.
        _managerGeneration++;
      }
    }
  }

  /// Takes the registry the root's [WindowManager] published.
  ///
  /// Assigning a field is all this does: it is called from a descendant's
  /// `didChangeDependencies`, inside the build phase where marking anything dirty
  /// would be an error.
  void _bindRegistry(WindowRegistry registry) {
    if (identical(_registry, registry)) return;
    _registry = registry;
    // Everything the root already owns was handed to the manager as
    // `initialWindows`, so the registry is already holding it.
  }

  /// Destroys native windows only once Flutter has let go of their views —
  /// destroying while it still renders into one aborts the process (see
  /// [WindowTeardown]). The overlays have played their fade-out by now, so the
  /// up-front unmap costs nothing visually.
  void _destroyAfterFrame(List<LayershellWindowController> controllers) {
    for (final controller in controllers) {
      destroyWindowWhenDetached(controller);
    }
  }

  /// The Lock button (or anything else calling [LockController.lock]) asked for
  /// the session to be locked.
  void _onLockRequested() {
    if (!mounted) return;
    if (LockController.instance.isRequested && !_lockHost.isLocked) {
      // The compositor hides every other surface behind the lock, so anything
      // still registered would be a popup the user cannot see or reach — and
      // would still be there on unlock.
      PopupCoordinator.instance.dismissAll();
      _lockHost.lock({
        for (final entry in _surfaces.entries)
          entry.key: entry.value.monitor.gdkMonitor,
      });
    }
  }

  /// Coalesces bursts of `monitor-added` / `monitor-removed` (one reconfigure
  /// can emit several) into a single reconciliation, and hops off the GTK
  /// signal-emission stack before creating or destroying windows.
  void _scheduleMonitorSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    scheduleMicrotask(() {
      _syncScheduled = false;
      if (mounted) _syncMonitors();
    });
  }

  /// Reconciles [_surfaces] with the current monitor list: destroying surfaces
  /// for unplugged monitors and creating them for plugged-in ones. A display
  /// mirrored onto another counts as unplugged and one mirrored no longer as
  /// plugged in — see [distinctMonitors].
  void _syncMonitors() {
    final incoming = <String, MonitorInfo>{
      for (final monitor in distinctMonitors(
        listMonitors(),
        held: _surfaces.keys.toSet(),
      ))
        monitorKey(monitor): monitor,
    };

    final removed = <LayershellWindowController>[];
    final removedLocks = <SessionLockWindowController>[];
    var changed = false;

    for (final key in _surfaces.keys.toList()) {
      if (!incoming.containsKey(key)) {
        final gone = _surfaces.remove(key)!;
        gone.panels.values.forEach(_panelDepths.remove);
        gone.panels.values.forEach(_panelMargins.remove);
        removed.addAll(gone.controllers);
        final osd = _osd.remove(key);
        if (osd != null) removed.add(osd);
        final badge = _badges.remove(key);
        if (badge != null) removed.add(badge);
        final selector = _selector.remove(key);
        if (selector != null) removed.add(selector);
        final switcher = _switcher.remove(key);
        if (switcher != null) {
          removed.add(switcher);
          // The unplugged display may have been the one reading the keyboard,
          // and a switcher nothing can read the release off is one the user
          // cannot finish. So the whole session goes with it, bookkeeping
          // included — and at once rather than through [_switcherClosing],
          // because there is no fade to play for a gesture whose screen has
          // just been pulled out from under it.
          if (_switcherKeyboardKey == key) {
            removed.addAll(_switcher.values);
            _switcher.clear();
            _switcherKeyboardKey = null;
            _switcherWindows = const [];
            _switcherReopen = false;
            PopupCoordinator.instance.close(_switcherHandle);
            _switcherHandle = null;
            WindowSwitcherController.instance.cancel();
          }
        }
        final lock = _lockHost.removeMonitor(key);
        if (lock != null) removedLocks.add(lock);
        changed = true;
      }
    }

    for (final entry in incoming.entries) {
      final existing = _surfaces[entry.key];
      if (existing != null) {
        // The same monitor described differently — a reposition, mode or scale
        // change. Nothing native is recreated; the snapshot is replaced so
        // `DisplayProvider` stops matching its `wl_output` against a position the
        // monitor has left behind.
        if (!_sameMonitor(existing.monitor, entry.value)) {
          existing.monitor = entry.value;
          changed = true;
        }
        continue;
      }

      _surfaces[entry.key] = _createSurfaces(entry.value);
      // A monitor plugged in mid-indicator gets one too, so the card is not
      // missing from the display the user may well be looking at.
      if (_osd.isNotEmpty) _osd[entry.key] = _createOsd(entry.value);
      // Same for a monitor plugged in while something is on the list: the
      // badge is per-output precisely so the user sees it wherever they are.
      if (_badges.isNotEmpty) _badges[entry.key] = _createBadge(entry.value);
      // A monitor plugged in mid-gesture gets one too, for the reason the
      // switcher is per-output at all: it must be on the screen the user is
      // looking at. Never the keyboard one — that surface already exists and
      // already has the focus this gesture is being read through.
      if (_switcher.isNotEmpty) {
        _switcher[entry.key] = _createSwitcher(entry.value, keyboard: false);
      }
      // Likewise a monitor plugged in while locked: without a lock surface
      // the compositor would just blank it.
      _lockHost.addMonitor(entry.key, entry.value.gdkMonitor);
      changed = true;
    }

    if (!changed) return;

    // Detach the removed views from the tree first, then destroy their native
    // windows after that frame has been rendered.
    _refreshWindows();
    _destroyAfterFrame(removed);
    if (removedLocks.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // From the main loop, never from inside a GTK draw — see
        // [runOnGlibIdle].
        runOnGlibIdle(() {
          for (final controller in removedLocks) {
            controller.destroy();
          }
        });
      });
    }
  }

  /// Whether two enumerations describe the same monitor the same way.
  ///
  /// [MonitorInfo] carries no `==`; the fields that matter are the ones
  /// [resolveOutput] and the lock host read.
  bool _sameMonitor(MonitorInfo a, MonitorInfo b) =>
      a.connector == b.connector &&
      a.manufacturer == b.manufacturer &&
      a.model == b.model &&
      a.position == b.position &&
      a.gdkMonitor.address == b.gdkMonitor.address;

  /// Rebuilds a fresh typed config from the store (which also re-applies module
  /// options via [Module.loadAll]) and rebuilds the tree. Runs in a listener,
  /// never during build, because deriving the config has side effects.
  void _onConfigChanged() {
    if (!mounted) return;
    final AppConfig next;
    try {
      next = widget.store.appConfig;
    } catch (_) {
      // A mid-edit or malformed map failed to parse — keep the last good
      // config rather than tearing down the running shell.
      return;
    }
    // No [setState]: the value is published through [LiveConfigProvider], so only
    // the widgets that read it rebuild. The root's own build reads nothing.
    _liveConfig.value = next;
    // The power key is the one setting outside the widget tree that follows live
    // config: switching it off has to give logind's inhibitor back rather than
    // wait for a restart. The service compares before acting, so this costs
    // nothing on keystrokes that changed something else.
    PowerKeyService.instance.setConfig(next.power);
    // So does the volume sound: it plays from a PulseAudio handler, not a
    // widget, and a changed sound is heard on the next key press. `configure`
    // compares first, as `setConfig` does.
    VolumeSoundStore.instance.configure(next.osd.volumeSoundConfig);
    _syncPanels(next.panels);
  }

  /// Brings the panel windows on every monitor in line with [live]: a panel
  /// removed has its windows destroyed, one added gets them, and one whose
  /// window geometry (`anchor`, `height`, `layer`) moved is recreated, since a
  /// layer surface cannot be re-anchored or moved between layers once mapped.
  /// Everything else about a panel is drawn from [LiveConfigScope] and follows
  /// without a new window.
  ///
  /// Called on every config notify — every settings keystroke — so the common
  /// case is a comparison that finds nothing and returns.
  void _syncPanels(Map<String, PanelConfig> live) {
    final current = _panelGeometry;
    bool sameWindow(PanelConfig a, PanelConfig b) =>
        a.anchor == b.anchor && a.height == b.height && a.layer == b.layer;
    final stale = <String>{
      for (final MapEntry(:key, :value) in current.entries)
        if (live[key] == null || !sameWindow(value, live[key]!)) key,
    };
    final fresh = <String>{
      for (final key in live.keys)
        if (stale.contains(key) || !current.containsKey(key)) key,
    };
    if (stale.isEmpty && fresh.isEmpty) return;
    // A top or bottom bar made now would be made after the side bars, and sway
    // places surfaces in the order they were made — so the side bars are made
    // again after it, and the top and bottom bars still run across the
    // corners ([panelCrossesCorners]).
    if (fresh.any((key) => panelCrossesCorners(live[key]!.anchor))) {
      for (final MapEntry(:key, :value) in live.entries) {
        if (panelCrossesCorners(value.anchor) || !current.containsKey(key)) {
          continue;
        }
        stale.add(key);
        fresh.add(key);
      }
    }

    _panelGeometry = live;
    final removed = <LayershellWindowController>[];
    final joined = panelJoinCorners(live.values);
    for (final surfaces in _surfaces.values) {
      for (final key in stale) {
        final controller = surfaces.panels.remove(key);
        if (controller == null) continue;
        _panelDepths.remove(controller);
        _panelMargins.remove(controller);
        removed.add(controller);
      }
      for (final key in _panelCreationOrder(fresh)) {
        surfaces.panels[key] = _createPanel(surfaces.monitor, live[key]!);
      }
    }
    // Detach the dropped views first — the hotplug order in [_syncMonitors].
    _refreshWindows();
    _destroyAfterFrame(removed);
    // The bars that stayed may meet a different set now, which under
    // `panel_join` moves their margins.
    _applyPanelMargins();
    // A bar arriving beside another, or the last one it met leaving, moves the
    // reach every bar's surface needs for a fillet. After the new windows
    // exist, so they are grown with the rest.
    if (!setEquals(joined, _panelsJoined)) {
      _panelsJoined = joined;
      _panelTheme.update();
    }
  }

  /// Re-floats the bars when the active theme's margin changes, and hands the
  /// theme to the panels — through [_panelTheme], which orders it against any
  /// change of reach.
  ///
  /// The margin is the one piece of panel geometry moved on a live surface
  /// rather than by recreating it: a bar that rounded its corners without
  /// lifting off the screen edge would look broken, and a new window per
  /// colour-picker frame would flicker. No [setState] — nothing in the tree
  /// reads [_panelMargins].
  void _onThemeChanged() {
    if (!mounted) return;
    _panelTheme.update();
    _applyPanelMargins();
  }

  /// The order panel windows are made in: the top and bottom bars before the
  /// side ones, each group in [keys]' own order.
  ///
  /// `panel_join` builds its margins on the top and bottom bars running across
  /// the corners ([panelCrossesCorners]). Mir places them that way whatever the
  /// order; sway places each layer's surfaces in the order they were made, so
  /// this is what makes it agree.
  List<String> _panelCreationOrder(Iterable<String> keys) {
    bool crosses(String key) =>
        panelCrossesCorners(_panelGeometry[key]?.anchor ?? 'top');
    return [
      for (final key in keys)
        if (crosses(key)) key,
      for (final key in keys)
        if (!crosses(key)) key,
    ];
  }

  /// Commits [panelConfig]'s margins under the store's theme to [controller],
  /// unless they are already what it has.
  void _commitPanelMargin(
    LayershellWindowController controller,
    PanelConfig panelConfig,
  ) {
    final margin = panelScreenMargins(
      ThemeStore.instance.theme,
      panelConfig.anchor,
      // The built geometry, as the panels' own `joins` are.
      joins: panelJoinsFor(panelConfig, _panelGeometry.values),
    );
    if (_panelMargins[controller] == margin) return;
    _panelMargins[controller] = margin;
    setPanelMargin(controller, anchor: panelConfig.anchor, margin: margin);
  }

  /// Brings every panel surface's margins in line with the theme and the bars
  /// each one meets, committing only the ones that moved.
  void _applyPanelMargins() {
    for (final surfaces in _surfaces.values) {
      surfaces.panels.forEach((key, controller) {
        // The geometry the surface was built with, like [effectivePanel]: the
        // anchor cannot change without recreating it, which [_syncPanels] does.
        final panelConfig = _panelGeometry[key];
        if (panelConfig == null) return;
        _commitPanelMargin(controller, panelConfig);
      });
    }
  }

  /// Gives every panel surface [reach] past its bar; [_panelTheme]'s commit.
  void _commitPanelReach(int reach) {
    if (!mounted) return;
    for (final surfaces in _surfaces.values) {
      surfaces.panels.forEach((key, controller) {
        // Built geometry, as in [_onThemeChanged].
        final panelConfig = _panelGeometry[key];
        if (panelConfig == null) return;
        _applyPanelReach(controller, panelConfig, reach);
      });
    }
  }

  void _applyPanelReach(
    LayershellWindowController controller,
    PanelConfig panelConfig,
    int reach,
  ) {
    final applied = setPanelReach(
      controller,
      anchor: panelConfig.anchor,
      thickness: panelConfig.height,
      reach: reach,
    );
    _panelDepths[controller] = panelConfig.height + applied;
  }

  /// Whether every live panel's view has laid out at the depth its surface was
  /// last given — [_panelTheme]'s signal that the restyle may follow.
  bool _panelsReached() {
    for (final surfaces in _surfaces.values) {
      for (final MapEntry(key: key, value: controller)
          in surfaces.panels.entries) {
        if (controller.isDestroyed) continue;
        final depth = _panelDepths[controller];
        final panelConfig = _panelGeometry[key];
        if (depth == null || panelConfig == null) continue;
        final view = controller.rootView;
        final size = view.physicalSize / view.devicePixelRatio;
        final laidOut = switch (panelConfig.anchor) {
          'left' || 'right' => size.width,
          _ => size.height,
        };
        if ((laidOut - depth).abs() >= 1) return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    for (final (listenable, handler) in _subscriptions) {
      listenable.removeListener(handler);
    }
    _monitorWatcher.dispose();
    // Answer the pending picks before tearing their windows down: the UI that
    // would answer them is going away, and an unanswered pick strands its
    // caller — for the screencast picker, a D-Bus `Start` call — forever. Our
    // listeners are already removed, so neither notify reaches this dying State.
    FilePickerController.instance.complete(null);
    ScreencastPickerController.instance.cancel();
    // `CreateSession`/`Start` blocked on the consent prompt, likewise: no.
    InputCaptureConsentController.instance.cancel();
    // The most expensive debt to default on: an unanswered `BeginAuthentication`
    // blocks whatever asked for privileges until its own timeout. Cancelled is
    // the answer, because a shell going away has not authenticated anybody.
    PolkitAuthController.instance.complete(PolkitAuthOutcome.cancelled);
    // Same debt, with `runCaptureFlow` as the caller rather than a D-Bus method
    // — but a future nobody will ever complete is a future nobody will ever
    // complete.
    CaptureSelectionController.instance.cancel();
    // Hands the power key back. The fd closing would do it anyway — logind drops
    // an inhibitor when the peer disconnects, which is what keeps a crashed
    // shell from leaving a machine that will not power off — but a shell going
    // away deliberately says so.
    unawaited(PowerKeyService.instance.shutdown());
    // Abandons rather than unlocks: a shell dying while the session is locked
    // must leave it locked. See [SessionLockHost.dispose].
    _lockHost.dispose();
    for (final surfaces in _surfaces.values) {
      for (final ctrl in surfaces.controllers) {
        ctrl.destroy();
      }
    }
    _surfaces.clear();
    for (final ctrl in _osd.values) {
      ctrl.destroy();
    }
    _osd.clear();
    for (final ctrl in _badges.values) {
      ctrl.destroy();
    }
    _badges.clear();
    for (final ctrl in _selector.values) {
      ctrl.destroy();
    }
    _selector.clear();
    PopupCoordinator.instance.close(_selectionHandle);
    _selectionHandle = null;
    for (final ctrl in _switcher.values) {
      ctrl.destroy();
    }
    _switcher.clear();
    _switcherKeyboardKey = null;
    // The controller is a singleton and outlives this State; a hook left on it
    // would reach into destroyed surfaces on the next Alt+Tab.
    WindowSwitcherController.instance.onReleaseKeyboard = null;
    PopupCoordinator.instance.close(_switcherHandle);
    _switcherHandle = null;
    // Every root-owned overlay, symmetrically: each dispose covers the window,
    // the coordinator registration, the AppIndex bracket and the closing
    // notifier.
    for (final overlay in [
      _settings,
      _launcher,
      _appChooser,
      _emojiPicker,
      _clipboard,
      _screencastPicker,
      _inputCaptureConsent,
      _filePicker,
      _powerMenu,
      _polkitPrompt,
      _notifications,
    ]) {
      overlay.dispose();
    }
    _liveConfig.dispose();
    // Before the sequencer, whose notifier it is listening to.
    _panelTransition.dispose();
    _panelTheme.dispose();
    _settingsTab.dispose();
    _selectionClosing.dispose();
    _switcherClosing.dispose();
    super.dispose();
  }

  /// The ambient providers every window in the shell gets.
  ///
  /// An `InheritedWidget` cannot span FlutterViews and the shell renders into one
  /// per panel per monitor plus one per popup, overlay, OSD card and lock
  /// surface. [ThemeProvider] stays the only thing constructing a [ThemeScope].
  ///
  /// [theme] is for the panels alone, which follow [_panelTransition] rather
  /// than the store's.
  Widget _windowChrome(
    Widget child, {
    ValueListenable<ThemeConfig>? theme,
  }) => _RegistryBinder(
    // Every root-owned window's content goes through here, which makes this the
    // first place under the [WindowManager] that builds — and so the one place
    // the root can be handed the registry it registers the rest of its windows
    // into. See [_registry].
    onRegistry: _bindRegistry,
    child: ShellServicesScope(
      services: widget.services,
      child: LiveConfigProvider(
        config: _liveConfig,
        // The linked accounts, so any module or desktop widget reads the one
        // sign-in Settings › Accounts made. Fixed stores: it never rebuilds
        // a consumer.
        child: AccountsScope.shell(
          // ShellTextRoot inside ThemeProvider: it reads ThemeScope for the
          // font family every window's text should inherit.
          child: ThemeProvider(
            theme: theme,
            child: ShellTextRoot(child: _maybeExcludeSemantics(child)),
          ),
        ),
      ),
    ),
  );

  /// [child], with the semantics tree switched off — see [kExcludeSemantics].
  ///
  /// Here rather than at each call site because this is the one place every
  /// root-owned window's content goes through.
  Widget _maybeExcludeSemantics(Widget child) =>
      kExcludeSemantics ? ExcludeSemantics(child: child) : child;

  @override
  Widget build(BuildContext context) {
    // Flutter's own [WindowManager] renders the shell from the single
    // [WindowRegistry] it publishes.
    //
    // Two things put windows in that registry: the root, through [_syncWindows],
    // and every module that opens a popup from inside the tree. That is why the
    // root's set is *reconciled* rather than rebuilt — a declarative list of
    // views returned from `build` would take every module's window down with it.
    // [initialWindows] is what a remount re-registers; see [_registry].
    //
    // The manager renders its registry as *unkeyed* `Window`s, so dropping one
    // from the middle shifts every later one down a slot — reparenting rather
    // than rebuilding, since each `RawView` is globally keyed on its own
    // `FlutterView`, but still cascading. Hence the registration order below:
    // per-monitor surfaces first, the overlays that open and close all day after
    // them, and the modules' own popups last.
    return WindowManager(
      key: ValueKey(_managerGeneration),
      initialWindows: _rootEntries.values.toList(growable: false),
    );
  }

  /// Every native window the root itself owns, paired with its content.
  ///
  /// The controller is a window's identity, so a window that survives a
  /// reconciliation keeps the [WindowEntry] and builder it was created with.
  /// Capture only what is fixed for that window's life, and read anything that
  /// can still move out of the root's fields *inside* the builder.
  List<_RootWindow> _desiredWindows() {
    return <_RootWindow>[
      // One group of surfaces per currently-connected monitor. Monitors are
      // added to / removed from [_surfaces] as they are plugged and unplugged.
      for (final surfaces in _surfaces.values) ...[
        if (surfaces.background case final background?)
          (
            controller: background,
            // The window chrome is what lets the desktop grid open popups: the
            // SDK's `Window` supplies the View and WindowScope, but popup content
            // is built outside the parent's ThemeScope. Deliberately no
            // DisplayScope: the grid takes its geometry from a LayoutBuilder.
            builder: (_) => _windowChrome(
              // A click on the desktop dismisses whatever a *panel* has open:
              // the two surfaces share a registry but still no widget tree, so
              // the coordinator remains the only thing that can carry the signal
              // across.
              PopupDismissArea(
                child: Builder(
                  builder: (context) {
                    final live = LiveConfigScope.of(context);
                    // Background surface existence is startup-only; while it
                    // exists, follow live edits but keep the startup wallpaper if
                    // the user clears every entry.
                    //
                    // Null means "surface, but nothing to paint" — the grid-only
                    // case, which must render as *nothing* rather than as
                    // BackgroundWindow's opaque empty fill.
                    final liveBg = live.background;
                    final startupBg = widget.appConfig.background;
                    final BackgroundConfig? bgConfig = !_hasBackgroundSurface
                        ? null
                        : (liveBg != null && liveBg.entries.isNotEmpty
                              ? liveBg
                              : startupBg);
                    return DesktopSurface(
                      background: bgConfig,
                      desktop: live.desktop,
                      store: DesktopStore.instance,
                      // The geometry the bars were built with, which
                      // [_syncPanels] has brought in line with this config
                      // before this rebuild runs.
                      panels: _panelGeometry,
                      // On this output: the right-click that asked was on
                      // this screen's desktop.
                      onOpenSettings: (route) =>
                          SettingsController.instance.open(
                            route,
                            surfaces.monitor.connector.isEmpty
                                ? null
                                : surfaces.monitor.connector,
                          ),
                      onAddRequested: _onDesktopAddRequested,
                      onKeyboardRequested: (wanted) => _setDesktopKeyboard(
                        monitorKey(surfaces.monitor),
                        wanted,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        // Not gated on the output being known. Enumeration is no longer awaited
        // before the first frame, so a bar that waited would be one the user
        // watches appear a beat after login; it paints now and [DisplayScope]
        // fills in a moment later.
        // [_panelGeometry] rather than the live config: it is what owns the
        // layer-shell controllers, and each bar renders the live config merged
        // onto the geometry its window was built with.
        for (final entry in _panelGeometry.entries)
          if (surfaces.panels[entry.key] case final controller?)
            (
              controller: controller,
              builder: (_) => _windowChrome(
                MiracleScope(
                  manager: widget.miracle,
                  child: DisplayProvider(
                    // Read here rather than captured: [_syncMonitors] replaces
                    // this snapshot in place on a reposition, and a panel matched
                    // against the position its display has left behind shows
                    // another one's workspaces.
                    monitor: surfaces.monitor,
                    outputs: widget.outputs,
                    child: Builder(
                      builder: (context) {
                        final panel = effectivePanel(
                          entry.value,
                          LiveConfigScope.of(context).panels[entry.key],
                        );
                        // A click anywhere on the bar — an icon whose popup is
                        // not open, or bare padding — dismisses whatever else the
                        // shell has up. Under the one arrow a desktop's panels
                        // keep, whatever a module asks for.
                        return DesktopCursor(
                          child: PopupDismissArea(
                            child: PanelMain(
                              panelConfig: panel,
                              anchor: panel.anchor,
                              // The built geometry, which is what the windows
                              // the bars meet in were made from.
                              joins: panelJoinsFor(
                                entry.value,
                                _panelGeometry.values,
                              ),
                              // Read per layout and through the field:
                              // [_syncMonitors] replaces the snapshot in place.
                              screenSize: () => monitorLogicalSize(
                                surfaces.monitor.gdkMonitor,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                theme: _panelTransition,
              ),
            ),
        // The indicator is not tied to any panel, so it lives here beside the
        // background rather than being opened from inside a module.
        if (_osd[monitorKey(surfaces.monitor)] case final osd?)
          (
            controller: osd,
            builder: (_) => _windowChrome(OsdWindow(store: OsdStore.instance)),
          ),
        // The floating notification badge, tied to the output rather than to any
        // panel — it is there whether or not this monitor's bars carry the bell
        // module.
        if (_badges[monitorKey(surfaces.monitor)] case final badge?)
          (
            controller: badge,
            builder: (_) => _windowChrome(
              DesktopCursor(
                child: NotificationBadge(
                  // This monitor, not the focused one: the user has just
                  // pointed at this display.
                  onTap: () => _toggleNotificationPanel(
                    monitor: surfaces.monitor.gdkMonitor,
                  ),
                ),
              ),
            ),
          ),
        // The screenshot / recording selection surface, likewise not tied to
        // any panel — it covers the whole of this output, bars included.
        if (_selectionRequest != null)
          if (_selector[monitorKey(surfaces.monitor)] case final selector?)
            (
              controller: selector,
              builder: (_) {
                // Re-read rather than captured, the rule this list states: one
                // pick answered and another asked for keeps these surfaces up.
                final selection = _selectionRequest;
                if (selection == null) return const SizedBox.shrink();
                return _windowChrome(
                  CaptureSelectorOverlay(
                    request: selection,
                    // The connector, not the wl_output: this is what the capture
                    // stack and miracle's tree key an output on, and
                    // `DisplayScope` would answer null for exactly the first
                    // frames a selection surface is drawn for. The corner goes
                    // with it, because GDK reports no connector at all without an
                    // `xdg-output` manager.
                    connector: surfaces.monitor.connector,
                    origin: CapturePoint(
                      surfaces.monitor.position.dx.round(),
                      surfaces.monitor.position.dy.round(),
                    ),
                    scene: _selectionScene,
                    closingNotifier: _selectionClosing,
                    onClosed: _onSelectionClosed,
                    onPicked: _onSelectionPicked,
                    onCancel: _onSelectionCancelled,
                  ),
                );
              },
            ),
        // The window switcher, one surface per output for the same reason the
        // selection surfaces are: a layer-shell surface covers one screen, and
        // this one has to be on the screen the user is looking at.
        if (_switcher[monitorKey(surfaces.monitor)] case final switcher?)
          (
            controller: switcher,
            builder: (_) => _windowChrome(
              WindowSwitcherOverlay(
                // The root's snapshot, not the controller's: the session ends
                // the instant Alt comes up, and these surfaces outlive it by
                // a fade.
                windows: _switcherWindows,
                available: _switcherAvailable,
                selection: WindowSwitcherController.instance.selection,
                takesKeyboard:
                    monitorKey(surfaces.monitor) == _switcherKeyboardKey,
                closingNotifier: _switcherClosing,
                onClosed: _onSwitcherClosed,
                onSelect: WindowSwitcherController.instance.select,
                onCommit: WindowSwitcherController.instance.commit,
                onCancel: WindowSwitcherController.instance.cancel,
              ),
            ),
          ),
      ],
      // The notification panel. A single window like the overlays below it — one
      // panel for the machine, however many bells and badges ask for it — so it
      // lives outside the per-monitor loop too.
      if (_notifications.controller case final notifications?)
        (
          controller: notifications,
          builder: (_) => _windowChrome(
            DesktopCursor(
              child: NotificationPanel(
                side: _notificationSide,
                animation: _notificationAnimation,
                shadowReach: _notificationShadowReach,
                closingNotifier: _notifications.closing,
                onClosed: _onNotificationPanelClosed,
              ),
            ),
          ),
        ),
      // The settings overlay opened by the global shortcut. A single window
      // (not per-monitor), so it lives outside the per-monitor loop above.
      if (_settings.controller case final settings?)
        (
          controller: settings,
          builder: (_) {
            // For the Window Manager pane, which edits miracle-wm's own file
            // and so is greyed out on any other compositor.
            final content = MiracleScope(
              manager: widget.miracle,
              child: SettingsOverlay(
                closingNotifier: _settings.closing,
                onClosed: _onSettingsClosed,
                route: _settingsRoute,
                tab: _settingsTab,
              ),
            );
            // Read here, not captured: the scope is what makes a popup opened
            // from inside — the todo board's date pickers — a popup *of the
            // overview*, so opening one does not dismiss it as it would any
            // other surface outside its chain.
            final handle = _settings.handle;
            return _windowChrome(
              handle == null
                  ? content
                  : TransientScope(handle: handle, child: content),
            );
          },
        ),
      // The application chooser opened by the desktop's "Add application…".
      // A single window, like the launcher, so it lives outside the loop.
      if (_appChooser.controller case final chooser?)
        (
          controller: chooser,
          builder: (_) => _windowChrome(
            // The index is built after the first frame now, so a chooser
            // opened during start-up gets an empty list and a loader.
            _AppIndexBuilder(
              builder: (context, apps, loading) => AppChooserOverlay(
                apps: apps,
                loading: loading,
                onSelected: (app) {
                  final cell = _appChooserCell;
                  _closeAppChooser();
                  if (cell != null && app.filename.isNotEmpty) {
                    _pinToDesktop(
                      DesktopItem(
                        kind: DesktopItemKind.app,
                        target: app.filename,
                      ),
                      cell,
                    );
                  }
                },
                onCancel: _closeAppChooser,
              ),
            ),
          ),
        ),
      // The file picker asked for by a surface that cannot host a modal —
      // today the desktop grid, which is on the background layer.
      if (_filePicker.controller case final picker?)
        if (FilePickerController.instance.pending != null)
          (
            controller: picker,
            builder: (_) {
              // Re-read for [_desiredWindows]'s reason: one request completed
              // and the next opened keeps this window and its entry.
              final request = FilePickerController.instance.pending;
              if (request == null) return const SizedBox.shrink();
              return _windowChrome(
                FilePickerWindow(
                  request: request,
                  onResult: (paths) {
                    FilePickerController.instance.complete(paths);
                    _closeFilePicker();
                  },
                ),
              );
            },
          ),
      // The application launcher. Like the settings overlay it is a single
      // window rather than one per monitor, so it lives outside the loop.
      if (_launcher.controller case final launcher?)
        (
          controller: launcher,
          builder: (_) => _windowChrome(
            // Ctrl+Space can beat the index to the finish line. A loader says
            // so; "No applications" would be a lie the user acts on.
            _AppIndexBuilder(
              builder: (context, apps, loading) => LauncherOverlay(
                closingNotifier: _launcher.closing,
                onClosed: _onLauncherClosed,
                apps: apps,
                loading: loading,
                onLaunch: (app) => launchApp(app.appInfo),
                onLaunchAction: (app, action) =>
                    launchAppAction(app.appInfo, action.id),
              ),
            ),
          ),
        ),
      // The emoji picker. A single window like the launcher, and registered
      // after it: the overlays that open and close all day go late in this list,
      // because dropping an unkeyed Window from the middle reparents every later
      // one (see the reconciliation note on [WindowManager]).
      if (_emojiPicker.controller case final picker?)
        (
          controller: picker,
          builder: (_) => _windowChrome(
            EmojiPickerOverlay(
              closingNotifier: _emojiPicker.closing,
              onClosed: _onEmojiPickerClosed,
              onCopy: _onEmojiCopied,
            ),
          ),
        ),
      // The clipboard history, beside the emoji picker and for the same reason.
      if (_clipboard.controller case final clipboard?)
        (
          controller: clipboard,
          builder: (_) => _windowChrome(
            DesktopCursor(
              child: ClipboardPanel(
                side: _clipboardSide,
                animation: _clipboardAnimation,
                shadowReach: _clipboardShadowReach,
                closingNotifier: _clipboard.closing,
                onClosed: _onClipboardClosed,
              ),
            ),
          ),
        ),
      // The screen-share consent picker, open only while an application's portal
      // request is waiting on an answer. Single window like the launcher, so it
      // lives outside the per-monitor loop.
      if (_screencastPicker.controller case final picker?)
        if (_screencastRequest != null)
          (
            controller: picker,
            builder: (_) {
              // Re-read, as everything mutable in this list is.
              final request = _screencastRequest;
              if (request == null) return const SizedBox.shrink();
              return _windowChrome(
                Builder(
                  builder: (context) {
                    final connection = screencastService?.connection;
                    final sources = connection == null
                        ? (
                            monitors: <PickerSource>[],
                            windows: <PickerSource>[],
                          )
                        : buildPickerSources(
                            connection,
                            request,
                            previewFps: LiveConfigScope.of(
                              context,
                            ).screenshare.previewFps,
                          );
                    return ScreencastPickerOverlay(
                      request: request,
                      monitors: sources.monitors,
                      windows: sources.windows,
                      closingNotifier: _screencastPicker.closing,
                      onClosed: _onScreencastPickerClosed,
                      onConfirm: (picked) => ScreencastPickerController.instance
                          .complete(PickResult(picked)),
                      onCancel: ScreencastPickerController.instance.cancel,
                    );
                  },
                ),
              );
            },
          ),
      // The input-capture consent prompt, open only while an application's
      // portal request is waiting on an answer. Single window like the
      // launcher, so it lives outside the per-monitor loop.
      if (_inputCaptureConsent.controller case final prompt?)
        if (_inputCaptureRequest != null)
          (
            controller: prompt,
            builder: (_) {
              // Re-read, as everything mutable in this list is.
              final request = _inputCaptureRequest;
              if (request == null) return const SizedBox.shrink();
              return _windowChrome(
                InputCaptureConsentDialog(
                  request: request,
                  closingNotifier: _inputCaptureConsent.closing,
                  onClosed: _onInputCaptureConsentClosed,
                  onAllow: () =>
                      InputCaptureConsentController.instance.complete(true),
                  onDeny: InputCaptureConsentController.instance.cancel,
                ),
              );
            },
          ),
      // The polkit prompt, open only while a request for administrator rights is
      // waiting on the user. Single window like the launcher, so it lives outside
      // the per-monitor loop.
      if (_polkitPrompt.controller case final prompt?)
        if (_polkitSession != null)
          (
            controller: prompt,
            builder: (_) {
              // Re-read, as everything mutable in this list is: a surviving
              // window keeps the [WindowEntry], and so the builder, it was
              // created with.
              final session = _polkitSession;
              if (session == null) return const SizedBox.shrink();
              return _windowChrome(
                PolkitAuthDialog(
                  session: session,
                  closingNotifier: _polkitPrompt.closing,
                  onClosed: _onPolkitPromptClosed,
                ),
              );
            },
          ),
      // The power menu, open only while the power button's press is being
      // answered. Single window like the launcher, so it lives outside the
      // per-monitor loop.
      if (_powerMenu.controller case final menu?)
        (
          controller: menu,
          builder: (_) => _windowChrome(
            PowerMenuOverlay(
              closingNotifier: _powerMenu.closing,
              onClosed: _onPowerMenuClosed,
              // The overlay dismisses itself and then this tears the window
              // down, so the verb runs while its own surface is still fading —
              // which is what "Lock" needs, since the lock surface is mapped over
              // the top of it.
              onAction: (action) => unawaited(PowerActions.run(action)),
            ),
          ),
        ),
      // The lock screen. These surfaces exist only while the session is locked;
      // the compositor hides every other surface — the panels above included —
      // for as long as they do.
      for (final controller in _lockHost.windows)
        (
          controller: controller,
          builder: (_) => _windowChrome(
            Builder(
              builder: (context) {
                return LockScreen(
                  config: LiveConfigScope.of(context).lock,
                  onUnlocked: _lockHost.unlock,
                );
              },
            ),
          ),
        ),
    ];
  }
}

/// Merges live-updatable panel fields (module layout, horizontal padding) onto
/// the window geometry (anchor/height/layer) the panel's native window was built
/// with, which cannot change without recreating it. Falls back to [built] for a
/// panel whose window is on its way out.
PanelConfig effectivePanel(PanelConfig built, PanelConfig? live) {
  if (live == null) return built;
  return PanelConfig(
    name: built.name,
    height: built.height,
    anchor: built.anchor,
    layer: built.layer,
    paddingHorizontal: live.paddingHorizontal,
    layout: live.layout,
  );
}

class PanelMain extends StatefulWidget {
  const PanelMain({
    super.key,
    required this.panelConfig,
    required this.anchor,
    this.joins = PanelJoins.none,
    this.screenSize,
  });

  final PanelConfig panelConfig;
  final String anchor;

  /// The bars this one meets at its ends, for `panel_join_radius`.
  final PanelJoins joins;

  /// The size of the screen the bar is on, or null when it cannot be asked:
  /// how the bar tells whether it stops short of a corner, and so whether the
  /// fillet there is its to paint ([panelJoinOwnership]).
  final Size? Function()? screenSize;

  @override
  State<PanelMain> createState() => _PanelMainState();
}

class _PanelMainState extends State<PanelMain> {
  /// Ticks when the pointer arrives on the bar, for [PanelFoliage].
  final ValueNotifier<int> _rustle = ValueNotifier(0);

  @override
  void dispose() {
    _rustle.dispose();
    super.dispose();
  }

  Widget _buildModule(String name, {required String slot, required int index}) {
    final module = Module.lookup(name);
    if (module == null) return const SizedBox.shrink();
    // Module options are pushed imperatively and read out of `builder` at build
    // time, so nothing about this widget's inputs says they moved —
    // [Module.configChanges] is what does. Listening per module keeps a
    // `[modules.clock]` edit off every other module in the bar.
    //
    // Inside the module's right-click menu, which every module has: its quick
    // settings and the way to the page that configures it (`context_menus.dart`).
    return ModuleMenuRegion(
      moduleKey: name,
      panelName: widget.panelConfig.name,
      // Its place in the layout, for the menu's "Remove from panel" and "Add
      // module…": the index into the config's list, not into what was built,
      // which may have dropped a Miracle-only module.
      slot: slot,
      index: index,
      child: ListenableBuilder(
        listenable: Module.configChanges,
        builder: (context, _) => module.builder(context),
      ),
    );
  }

  Widget _buildSection(String slot, List<String> modules) {
    if (modules.isEmpty) return const SizedBox.shrink();
    final all = [for (var i = 0; i < modules.length; i++) i];

    // A Miracle-only module is dropped outright on another compositor, so it
    // costs neither a control that cannot work nor the gap beside it. The
    // manager settles that once — from the environment, or from the first
    // connect when only an i3-compatible socket was on offer — so a section
    // holding one listens for it; one that holds none listens to nothing.
    final miracle = MiracleScope.maybeOf(context);
    if (miracle != null &&
        modules.any((m) => Module.lookup(m)?.requiresMiracle ?? false)) {
      return ListenableBuilder(
        listenable: miracle,
        builder: (context, _) => _buildModules(
          slot,
          modules,
          miracle.unsupported
              ? [
                  for (final i in all)
                    if (!(Module.lookup(modules[i])?.requiresMiracle ?? false))
                      i,
                ]
              : all,
        ),
      );
    }
    return _buildModules(slot, modules, all);
  }

  /// [slot]'s [modules] as built: those at [shown], ascending indices into
  /// [modules].
  Widget _buildModules(String slot, List<String> modules, List<int> shown) {
    if (shown.isEmpty) return const SizedBox.shrink();

    final bool vertical = widget.anchor == 'left' || widget.anchor == 'right';
    // A module named twice in one section is two modules; the count keeps
    // their keys apart.
    final seen = <String, int>{};
    final ids = [
      for (final i in shown)
        '${modules[i]}#${seen.update(modules[i], (n) => n + 1, ifAbsent: () => 0)}',
    ];
    final store = _layoutStore();
    // Not a Row with a spacer between each pair: a module with nothing to show
    // on this machine (no battery, no backlight, an empty tray) builds an empty
    // box, and must cost the bar no gap either. [BarModuleRow], under the
    // section, decides the gaps from what each module measured. A module
    // dragged along the section is dropped into a new place in it, written
    // once, on the drop (`bar_module_drag.dart`).
    return ReorderableBarSection(
      axis: vertical ? Axis.vertical : Axis.horizontal,
      gap: 8,
      ids: ids,
      onReorder: store == null
          ? null
          : (order) => reorderPanelSlot(
              store,
              panel: widget.panelConfig.name,
              slot: slot,
              built: modules,
              shown: shown,
              order: order,
            ),
      children: [
        for (final i in shown) _buildModule(modules[i], slot: slot, index: i),
      ],
    );
  }

  /// The store a drop is written to, or null where there is none — a widget
  /// test that pumps a bar — and the section then does not drag.
  static ConfigStore? _layoutStore() {
    try {
      return ConfigStore.instance;
    } on StateError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.panelConfig.layout;

    final bool vertical =
        widget.panelConfig.anchor == 'left' ||
        widget.panelConfig.anchor == 'right';

    final theme = ThemeScope.of(context);
    // Each section on an island of its own under `panel_sections`, drawn
    // tightly round what it holds, and nothing at all when it holds nothing.
    // Always wrapped, whatever the theme, so turning islands on or off moves
    // no module to a new depth.
    final islands = PanelSection.themeFor(theme);
    Widget section(String slot, List<String> modules) => PanelSection(
      axis: vertical ? Axis.vertical : Axis.horizontal,
      theme: islands,
      anchor: widget.panelConfig.anchor,
      child: _buildSection(slot, modules),
    );

    final stackChildren = <Widget>[
      if (layout.left.isNotEmpty)
        Align(
          alignment: vertical ? Alignment.topCenter : Alignment.centerLeft,
          child: section('left', layout.left),
        ),
      if (layout.center.isNotEmpty)
        Align(
          alignment: Alignment.center,
          child: section('center', layout.center),
        ),
      if (layout.right.isNotEmpty)
        Align(
          alignment: vertical ? Alignment.bottomCenter : Alignment.centerRight,
          child: section('right', layout.right),
        ),
    ];
    final double pad = widget.panelConfig.paddingHorizontal.toDouble();

    // Across the bar's depth the sections stop short of the rim, and a little
    // past it, so a fill that takes the whole depth (`BarFill`) does not run
    // over the line around the bar — see [panelContentInset]. An island's own
    // rim and gap are the section's to keep ([panelModuleInset]).
    final double inset = panelContentInset(theme);
    // A right-click on the bar where no module is opens the bar's own menu;
    // each module's region is deeper and wins on its own box.
    final Widget content = PanelMenuRegion(
      panelName: widget.panelConfig.name,
      child: Padding(
        padding: vertical
            ? EdgeInsets.fromLTRB(inset, pad, inset, pad)
            : EdgeInsets.fromLTRB(pad, inset, pad, inset),
        child: Stack(children: stackChildren),
      ),
    );
    // A rimmed bar that attaches its popups paints its own rim, because that
    // rim has to be left out across the mouth of an open menu and a `Border`
    // cannot have a gap in it. The popup is placed *below* the panel and can
    // never cover the line itself; see `panel_rim.dart`. The panel is named by
    // its own FlutterView, which is what both ends resolve to the same object:
    // the panel's tree is in it, and `PopupHost.openPopup` runs from a module's
    // context inside that same tree. `panelWithRim` paints it as a *foreground*
    // painter over the bar's own content, which is what keeps the modules
    // clickable — a `CustomPaint` laid over them as a background painter is
    // opaque to hits.
    final anchor = widget.panelConfig.anchor;
    final thickness = widget.panelConfig.height.toDouble();
    final joins = widget.joins;
    final paintsOwnRim = panelPaintsOwnRim(theme, anchor: anchor, joins: joins);
    final radius = panelCornerRadius(
      anchor: anchor,
      theme: theme,
      joins: joins,
    );
    final view = View.maybeOf(context);

    return BarScope(
      anchor: anchor,
      // The bar's own depth, which is less than the surface's when the theme
      // hangs foliage past it — what a popup is anchored to.
      thickness: thickness,
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 12,
          color: theme.foreground,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          // Always a Stack, whatever the theme: the bar is one child and the
          // foliage over it another, and a structure that came and went with
          // the theme would move the modules to a new depth.
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Laid out to the depth the theme reaches, not the surface's:
              // across a switch that grows the reach, the surface grows a few
              // frames before the theme arrives (see `PanelReachSequencer`),
              // and a bar laid out by the surface would regrow its foliage in
              // the very frame the engine is waiting on.
              final reach = panelBarRect(
                surface: constraints.biggest,
                anchor: anchor,
                thickness: thickness + theme.panelReach,
              );
              final bar = panelBarRect(
                surface: reach.size,
                anchor: anchor,
                thickness: thickness,
              ).shift(reach.topLeft);
              // The quarter round where this bar meets another, in the strip
              // past it; nothing on a theme without one, or a lone bar.
              final join = panelJoinLayer(
                theme: theme,
                anchor: anchor,
                thickness: thickness,
                joins: joins,
                surface: constraints.biggest,
                screenSize: widget.screenSize,
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  ?join,
                  Positioned.fromRect(
                    rect: bar,
                    // The pointer arriving on the bar stirs its leaves; a
                    // listener only, never a target.
                    child: MouseRegion(
                      opaque: false,
                      onEnter: (_) => _rustle.value++,
                      // DecoratedBox, not Container: Container applies the
                      // decoration's padding — the border's thickness — to its
                      // child, silently insetting every module and changing
                      // what padding_horizontal means.
                      child: DecoratedBox(
                        decoration: panelBackgroundDecoration(
                          anchor: anchor,
                          theme: theme,
                          includeRim: !paintsOwnRim,
                          joins: joins,
                        ),
                        // The material, caps, carve and roots, under the
                        // modules; nothing at all on a plain theme.
                        child: PanelSurfaceDecor(
                          theme: theme,
                          anchor: anchor,
                          radius: radius,
                          panel: view,
                          // Clip and rim come and go with the theme; the
                          // frame keeps the modules mounted across that, or a
                          // switch disposes every one — and the clock's
                          // settings overlay with it.
                          child: PanelContentFrame(
                            theme: theme,
                            anchor: anchor,
                            panel: view,
                            content: content,
                            joins: joins,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // What grows off the bar, over it and over the overhang.
                  Positioned.fromRect(
                    rect: reach,
                    child: PanelFoliage(
                      theme: theme,
                      anchor: anchor,
                      thickness: thickness,
                      panel: view,
                      rustle: _rustle,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One root-owned full-screen overlay window.
///
/// Owns the four things every such overlay needs: the controller, the
/// [PopupCoordinator] registration (keyed by a sentinel [owner], since one State
/// owns them all), the [closing] notifier driving the fade-out, and the AppIndex
/// bracket. The deltas are constructor arguments rather than subclasses.
class _OverlayWindow {
  _OverlayWindow({
    this.policy = TransientPolicy.menu,
    this.acquiresAppIndex = false,
    this.create,
  });

  final TransientPolicy policy;

  /// Builds the native window for the monitor [open] was asked for.
  ///
  /// Null is the full-screen backdrop all but two of these want; the docked
  /// panels supply their own. What [_OverlayWindow] owns is the bookkeeping, which
  /// does not care what shape the surface is.
  final LayershellWindowController Function(
    ffi.Pointer<ffi.NativeType>? monitor,
  )?
  create;

  /// Whether the window's content holds `GAppInfo` pointers from [AppIndex] —
  /// the index defers refreshes while it is open (`_openLauncher`'s rule).
  final bool acquiresAppIndex;

  final Object owner = Object();

  /// Drives the content's fade-out. The coordinator's dismiss flips it; the
  /// content plays its exit animation and calls back into the root, which calls
  /// [take].
  final ValueNotifier<bool> closing = ValueNotifier(false);

  LayershellWindowController? controller;
  TransientHandle? _handle;

  bool get isOpen => controller != null;

  /// The window's registration while it is open, for a [TransientScope] over
  /// content that opens popups of its own.
  TransientHandle? get handle => _handle;

  /// Creates the native window and registers with the coordinator.
  ///
  /// Without a [create] the window is overlay-layer, all-edges, keyboard
  /// `onDemand` and [spanFullOutput]ed, or the backdrop stops short of the bars.
  /// [onDismiss] asks for a graceful close; the default flips [closing] and lets
  /// the content animate out.
  void open({ffi.Pointer<ffi.NativeType>? monitor, VoidCallback? onDismiss}) {
    if (isOpen) return;
    closing.value = false;
    if (acquiresAppIndex) AppIndex.instance.acquire();
    final created = create?.call(monitor) ?? _fullScreenOverlay(monitor);
    controller = created;
    // The coordinator asks for the fade-out, never the teardown: the content
    // destroys the window once its animation is done.
    _handle = PopupCoordinator.instance.open(
      owner: owner,
      policy: policy,
      onDismiss: onDismiss ?? () => closing.value = true,
    );
  }

  /// Unregisters and hands back the controller for `_destroyAfterFrame`, or null
  /// when already closed. The caller detaches the view (setState) before the
  /// native window dies.
  LayershellWindowController? take() {
    final removed = controller;
    if (removed == null) return null;
    controller = null;
    PopupCoordinator.instance.close(_handle);
    _handle = null;
    if (acquiresAppIndex) AppIndex.instance.release();
    return removed;
  }

  /// Root teardown: window, registration, index bracket, notifier — all of
  /// it, so `dispose` cannot be asymmetric with what an open overlay holds.
  void dispose() {
    take()?.destroy();
    closing.dispose();
  }
}

/// Hands [onRegistry] the [WindowRegistry] the root's [WindowManager] publishes.
///
/// The manager has no `child` slot, so the only context below it belongs to a
/// window's own content — this rides along on every one through `_windowChrome`.
/// Depending on the scope rather than reading it once is what makes a remounted
/// manager report its new registry.
class _RegistryBinder extends StatefulWidget {
  const _RegistryBinder({required this.onRegistry, required this.child});

  final ValueChanged<WindowRegistry> onRegistry;
  final Widget child;

  @override
  State<_RegistryBinder> createState() => _RegistryBinderState();
}

class _RegistryBinderState extends State<_RegistryBinder> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.onRegistry(WindowRegistry.of(context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The default shape: a backdrop over the whole of one output.
LayershellWindowController _fullScreenOverlay(
  ffi.Pointer<ffi.NativeType>? monitor,
) {
  final controller = LayershellWindowController(
    layer: LayerShellLayer.overlay,
    anchorEdges: const [
      LayerShellEdge.top,
      LayerShellEdge.bottom,
      LayerShellEdge.left,
      LayerShellEdge.right,
    ],
    keyboardMode: LayerShellKeyboardMode.onDemand,
    monitor: monitor,
  );
  spanFullOutput(controller);
  return controller;
}

/// Feeds a root-owned overlay the application index live, so the root need not
/// rebuild every view when it lands.
///
/// Two sources: [AppIndex] notifies whenever a list lands — the first, and
/// every install or removal after it — and the [ShellServicesScope] answers "is
/// it built yet", so an index that is still walking shows a loader rather than
/// "No applications". Both reads happen on this one element.
class _AppIndexBuilder extends StatelessWidget {
  const _AppIndexBuilder({required this.builder});

  final Widget Function(
    BuildContext context,
    List<SearchableApp> apps,
    bool loading,
  )
  builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppIndex.instance,
    builder: (context, _) => builder(
      context,
      AppIndex.instance.searchable,
      ShellServicesScope.isLoading(context, ShellService.applications),
    ),
  );
}
