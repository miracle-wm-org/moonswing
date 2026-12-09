// Mooncal: the calendar, as an app of its own.
//
// The calendar is the shell's — the same code the overview's Calendar tab runs
// (`lib/calendar/`) — over the same files and accounts: `config.toml`'s
// `[calendar]`, `[google]`, `[caldav]` and `[[calendar.files]]`, which this
// app, Moonsettings and a running shell each follow as the others write them,
// and the Google and CalDAV accounts all of them sign in and out of. What it
// shows is chosen in Moonsettings, which the header opens on Shell › Calendar.
// The shell need not be running.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_core/config.dart';
import 'package:moonswing_core/config_store.dart';
import 'package:moonswing_core/decor/material_textures.dart';
import 'package:moonswing_core/theme/theme_store.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonsettings/app/moonsettings_host.dart';

import 'package:mooncal/app/mooncal_app.dart';
import 'package:mooncal/calendar/calendar_services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Links open and posts go through the host; standalone, that is `xdg-open`
  // and the session's notification daemon — drawn in the shell's theme and
  // icon pack, as the window is.
  MoonswingHost.instance = const MoonsettingsHost();

  // The shell's own start-up order: the default config is written if there is
  // none, so a first run here leaves the file the shell would have.
  await AppConfig.load();
  final store = await ConfigStore.initShared();
  // The world clocks are written here, and everything else read: both follow
  // the shell's and Moonsettings' writes to the same file.
  unawaited(store.watch());
  startThemeService(store);
  unawaited(ThemeStore.instance.watch());
  MaterialTextures.instance.baseDirectory = ThemeStore.instance.directory;

  // Every calendar the view can draw — the accounts read and followed, so a
  // sign-in in Moonsettings is one here — each fetching only for the view's
  // lease.
  startGoogleCalendarService();
  startCalDavCalendarService();
  startCalendarFileService();

  runApp(const MooncalApp());
}
