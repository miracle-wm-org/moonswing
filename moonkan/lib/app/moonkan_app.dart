// Moonkan's window: the board, filling a `MoonswingStandaloneApp`, over the
// database the shell reads today's cards from, drawn through the standalone
// host in the shell's theme.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonkan/app/shell_task_list_sync.dart';
import 'package:moonkan/todo/todo_board.dart';
import 'package:moonkan/todo/todo_store.dart';

class MoonkanApp extends StatefulWidget {
  const MoonkanApp({
    super.key,
    required this.settings,
    required this.store,
    this.host = const StandaloneMoonswingHost(),
    this.sync,
    this.onOpenAccounts,
  });

  final ValueNotifier<MoonswingSettings> settings;
  final TodoStore store;

  /// The standalone host, with the GitHub link chips `main()` hands it.
  final StandaloneMoonswingHost host;

  /// The shell's task-list sync, as the backups page asks about it. Null in a
  /// test with no bus.
  final ShellTaskListSync? sync;

  /// Opens Settings › Accounts, or null where nothing can.
  final VoidCallback? onOpenAccounts;

  @override
  State<MoonkanApp> createState() => _MoonkanAppState();
}

class _MoonkanAppState extends State<MoonkanApp> {
  /// The board's "close me": what Escape asks for once nothing on the board
  /// is left to back out of. A window is not closed by Escape, so it is put
  /// straight back.
  final ValueNotifier<bool> _closing = ValueNotifier(false);

  /// A machine coming back from suspend: Dart's timers stopped with it, so
  /// the store catches up on a day or a meeting it slept through.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      widget.store.resumed();
      // And the shell may have synced, started or gone meanwhile.
      unawaited(widget.sync?.refresh());
    },
  );

  @override
  void initState() {
    super.initState();
    _closing.addListener(_keepOpen);
    _lifecycle; // Created now, so the first resume is heard.
  }

  void _keepOpen() {
    if (_closing.value) _closing.value = false;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _closing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Moonkan',
    settings: widget.settings,
    host: widget.host,
    // Titled, as every app's window is: the board's search moves up beside
    // the title, where Settings has its own.
    child: TodoBoard(
      closingNotifier: _closing,
      store: widget.store,
      sync: widget.sync,
      onOpenAccounts: widget.onOpenAccounts,
      title: 'Moonkan',
    ),
  );
}
