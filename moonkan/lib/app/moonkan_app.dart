// The standalone app's window: the board, filling it, on the theme's popup
// surface — the same board the shell's overview shows on its Kanban tab, over
// the same database.

import 'package:flutter/widgets.dart';

import 'package:moonkan/app/moonswing_settings.dart';
import 'package:moonkan/app/standalone_host.dart';
import 'package:moonkan/host/kanban_host.dart';
import 'package:moonkan/todo/todo_board.dart';
import 'package:moonkan/todo/todo_store.dart';

class MoonkanApp extends StatefulWidget {
  const MoonkanApp({super.key, required this.settings, required this.store});

  final ValueNotifier<MoonswingSettings> settings;
  final TodoStore store;

  @override
  State<MoonkanApp> createState() => _MoonkanAppState();
}

class _MoonkanAppState extends State<MoonkanApp> {
  /// The board's "close me", which in the overview closes the overview. A
  /// window is not closed by Escape, so it is put straight back.
  final ValueNotifier<bool> _closing = ValueNotifier(false);

  /// A machine coming back from suspend: Dart's timers stopped with it, so
  /// the store catches up on a day or a meeting it slept through.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: widget.store.resumed,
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
  Widget build(BuildContext context) => MoonswingSettingsScope(
    settings: widget.settings,
    child: KanbanHostScope(
      host: const StandaloneKanbanHost(),
      child: ValueListenableBuilder<MoonswingSettings>(
        valueListenable: widget.settings,
        builder: (context, settings, board) => WidgetsApp(
          title: 'Moonkan',
          color: settings.style.accent,
          debugShowCheckedModeBanner: false,
          builder: (context, _) => MediaQuery(
            // The theme's `font_size` is a scale, as it is in the shell: the
            // whole type scale moves as one, and no box grows with it.
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(settings.fontSize / kBaseFontSize),
            ),
            child: ColoredBox(color: settings.style.opaqueFill, child: board),
          ),
        ),
        child: TodoBoard(closingNotifier: _closing, store: widget.store),
      ),
    ),
  );
}
