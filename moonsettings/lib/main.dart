// Moonsettings: every Moonswing setting, as an app of its own.
//
// The pages are over the files and services the shell reads: `config.toml` and the
// theme files, which this app and a running shell each follow as the other
// writes them, the accounts both sign in and out of, and the system services
// (NetworkManager, BlueZ, PulseAudio, …) the pages talk to directly. The shell
// need not be running.

// The window is the windowing API's, which is still `@internal`.
// ignore_for_file: implementation_imports
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:flutter/src/foundation/_features.dart' show isWindowingEnabled;
import 'package:flutter/src/widgets/_window.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:moonswing_accounts/github_account_store.dart';
import 'package:moonswing_accounts/gitlab_account_store.dart';
import 'package:moonswing_core/app_icon_theme/app_icon_theme_store.dart';
import 'package:moonswing_core/caldav/caldav_account_store.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/decor/material_textures.dart';
import 'package:moonswing_core/desktop/desktop_store.dart';
import 'package:moonswing_core/google/google_account_store.dart';
import 'package:moonswing_core/launcher/app_index.dart';
import 'package:moonswing_core/osd/volume_sound.dart';
import 'package:moonswing_core/theme/theme_store.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonsettings/app/arguments.dart';
import 'package:moonsettings/app/compositor.dart';
import 'package:moonsettings/app/moonsettings_app.dart';
import 'package:moonsettings/app/moonsettings_host.dart';
import 'package:moonsettings/settings/shortcuts/keybind_store.dart';
import 'package:moonsettings/settings/shortcuts/shell_keybind_store.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  // The sound rows' previews play through mpv, as the shell's sounds do.
  MediaKit.ensureInitialized();
  // Pages open links and post through the host; standalone, that is
  // `xdg-open` and the session's notification daemon — drawn in the shell's
  // theme and icon pack, as the window is.
  MoonswingHost.instance = const MoonsettingsHost();

  // The shell's own start-up order: the default config is written if there is
  // none, so a first run here leaves the file the shell would have.
  await AppConfig.load();
  final store = await ConfigStore.initShared();
  unawaited(store.watch());
  // "Restart Moonswing to apply" is about the running shell, not this app.
  unawaited(store.followRestartBaseline());
  startThemeService(store);
  unawaited(ThemeStore.instance.watch());
  MaterialTextures.instance.baseDirectory = ThemeStore.instance.directory;
  // `icon_theme`, which the Theme page picks: applied here as well, since
  // GTK's icon theme is per process and Default Apps and the dock's pins draw
  // application icons in this one.
  startAppIconThemeService(store);
  // The Desktop Grid page edits the pinned icons.
  startDesktopService(store);
  // The volume sound's preview plays what a key press would, so the store it
  // plays through follows `[osd]` as the shell's does. `configure` compares
  // first, so other keystrokes cost nothing.
  void configureVolumeSound() => VolumeSoundStore.instance.configure(
    OsdConfig.fromMap(
      store.get<Map<String, dynamic>>(['osd']),
    ).volumeSoundConfig,
  );
  configureVolumeSound();
  store.addListener(configureVolumeSound);

  // The accounts Settings › Accounts signs in and out of — every one followed,
  // so a sign-in here is one in the shell and the other way round.
  for (final account in [
    GoogleAccountStore.instance.load,
    GoogleAccountStore.instance.watch,
    CalDavAccountStore.instance.load,
    CalDavAccountStore.instance.watch,
    GithubAccountStore.instance.load,
    GithubAccountStore.instance.watch,
    GitlabAccountStore.instance.load,
    GitlabAccountStore.instance.watch,
  ]) {
    unawaited(account());
  }

  // The Shortcuts page: the compositor's bindings over a connection of this
  // app's own, opened per read, and the shell's as the running shell
  // registered them — which it publishes beside its restart baseline.
  final notMiracle = watchNotMiracle();
  KeybindStore.instance.bind(SocketKeybindSource(notMiracle: notMiracle));
  ShellKeybindStore.instance
    ..bind(store)
    ..watchNotMiracle(notMiracle);

  final app = MoonsettingsApp(
    notMiracle: notMiracle,
    route: routeFromArguments(arguments),
  );
  if (isWindowingEnabled) {
    // A window of the windowing API's rather than the runner's, because only
    // such a window can have popups of its own: the colour picker hangs off
    // its swatch as a popup window (`WindowPopup`), which may reach past this
    // window's edge. The runner's window is never drawn into, so never shown.
    runWidget(
      Window(
        controller: WindowController(
          size: const Size(1180, 780),
          title: 'Moonsettings',
          delegate: _MainWindowDelegate(),
        ),
        child: app,
      ),
    );
  } else {
    // A build without `--enable-windowing`: the runner's window, and the
    // picker floats inside it.
    runApp(app);
  }

  // The installed applications, for Default Apps and the dock's pins: a walk
  // of every desktop entry, so after the first frame, as the shell does it.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => unawaited(AppIndex.instance.start()),
  );
}

/// Closing the window is quitting the app. The runner's own window keeps the
/// GTK application alive, so it would not end on its own.
class _MainWindowDelegate with WindowControllerDelegate {
  @override
  void onWindowDestroyed() {
    super.onWindowDestroyed();
    unawaited(ServicesBinding.instance.exitApplication(AppExitType.required));
  }
}
