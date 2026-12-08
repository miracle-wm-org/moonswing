// Moonfile: the file manager, and the chooser every other program asks for
// a file with.
//
// The browser is `lib/browser/` over the model in `lib/files/`, drawn
// through the standalone host in the shell's theme; the shell need not be
// running. Started with `--pick` it is a chooser instead: it prints what was
// chosen and exits (see `app/arguments.dart`), which is how the shell's
// FileChooser portal — and so any application on the desktop — gets a file
// from it. A surface in a Moonswing process floats the same browser itself,
// with `package:moonfile/picker.dart`.

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonfile/app/arguments.dart';
import 'package:moonfile/app/moonfile_app.dart';
import 'package:moonfile/files/prefs.dart';

Future<void> main(List<String> args) async {
  final arguments = parseMoonfileArguments(
    args,
    workingDirectory: Directory.current.path,
  );
  if (arguments case UsageArguments(:final message, :final exitCode)) {
    (exitCode == 0 ? stdout : stderr).write(message);
    await stdout.flush();
    await stderr.flush();
    exit(exitCode);
  }
  WidgetsFlutterBinding.ensureInitialized();
  MoonswingHost.instance = const StandaloneMoonswingHost();
  final settings = MoonswingSettingsStore(moonswingConfigDirectory())..watch();
  runApp(
    MoonfileApp(
      settings: settings,
      arguments: arguments,
      onPicked: (paths, filterIndex) async {
        MoonfilePrefs.instance.flush();
        if (paths != null && arguments is PickArguments) {
          stdout.write(
            formatPickResult(
              paths,
              json: arguments.json,
              filterIndex: filterIndex,
            ),
          );
          await stdout.flush();
        }
        // 1 for a chooser that was cancelled, as the runner answers for one
        // whose window was closed.
        exit(paths == null ? 1 : 0);
      },
    ),
  );
}
