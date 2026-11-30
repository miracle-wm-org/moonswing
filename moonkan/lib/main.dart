// Moonkan: the Moonswing todo board as an app of its own.
//
// The board is the shell's — the same code the overview's Kanban tab runs
// (`lib/todo/`), over the same database in `$XDG_DATA_HOME/moonswing/`, so a
// card moved here is moved there. The shell need not be running; when it is,
// each sees the other's edits as they land (see `TodoStore`).

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:moonkan/app/moonkan_app.dart';
import 'package:moonkan/app/moonswing_settings.dart';
import 'package:moonkan/app/reminder.dart';
import 'package:moonkan/app/standalone_host.dart';
import 'package:moonkan/host/kanban_host.dart';
import 'package:moonkan/todo/todo_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  KanbanHost.instance = const StandaloneKanbanHost();
  final settings = MoonswingSettingsStore(moonswingConfigDirectory())..watch();
  final store = TodoStore.instance
    ..onReminder = (summary, body) =>
        unawaited(postReminderOverDbus(summary, body));
  // Reads the board, and — if no shell holds the day's duties — makes
  // today's recurring copies and posts what is due.
  unawaited(store.start());
  runApp(MoonkanApp(settings: settings, store: store));
}
