// Moonfile's window: the file browser filling a `MoonswingStandaloneApp`,
// drawn through the standalone host in the shell's theme — as the file
// manager, or, started with `--pick`, as a chooser that answers and goes.

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/standalone.dart';

import 'package:moonfile/app/arguments.dart';
import 'package:moonfile/browser/browser_controller.dart';
import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_clipboard.dart';
import 'package:moonfile/files/prefs.dart';

/// What a chooser came to: the paths, or null when it was cancelled, and
/// which of the request's filters it was showing.
typedef PickAnswered = void Function(List<String>? paths, int filterIndex);

class MoonfileApp extends StatelessWidget {
  const MoonfileApp({
    super.key,
    required this.settings,
    required this.arguments,
    this.onPicked,
    this.controller,
    this.host = const StandaloneMoonswingHost(),
  });

  final ValueNotifier<MoonswingSettings> settings;

  /// [BrowseArguments] or [PickArguments]; usage never gets a window.
  final MoonfileArguments arguments;

  /// A chooser's answer. Called once.
  final PickAnswered? onPicked;

  /// Injected by tests. Null makes the window's own.
  final FileBrowserController? controller;
  final StandaloneMoonswingHost host;

  @override
  Widget build(BuildContext context) => MoonswingStandaloneApp(
    title: 'Moonfile',
    settings: settings,
    host: host,
    // Tooltips and the delete confirmation float, so the window has an
    // overlay.
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => MoonfileHome(
            arguments: arguments,
            onPicked: onPicked,
            controller: controller,
          ),
        ),
      ],
    ),
  );
}

class MoonfileHome extends StatefulWidget {
  const MoonfileHome({
    super.key,
    required this.arguments,
    this.onPicked,
    this.controller,
  });

  final MoonfileArguments arguments;
  final PickAnswered? onPicked;
  final FileBrowserController? controller;

  @override
  State<MoonfileHome> createState() => _MoonfileHomeState();
}

class _MoonfileHomeState extends State<MoonfileHome> {
  final GlobalKey<FileBrowserState> _browser = GlobalKey();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // How the folder is shown is saved a moment after it changes; a window
    // closed inside that moment still keeps it. And what was copied here is
    // served from this process, so it is handed on before the process goes.
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        MoonfilePrefs.instance.flush();
        await FileClipboard.instance.handOver();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _answer(List<String>? paths) {
    final arguments = widget.arguments;
    if (arguments is! PickArguments) return;
    final filter = _browser.currentState?.controller.filter;
    widget.onPicked?.call(
      paths,
      filter == null ? -1 : arguments.request.filters.indexOf(filter),
    );
  }

  @override
  Widget build(BuildContext context) => switch (widget.arguments) {
    PickArguments(:final request) => FileBrowser(
      key: _browser,
      controller: widget.controller,
      request: request,
      onResult: _answer,
    ),
    BrowseArguments(:final location) => FileBrowser(
      key: _browser,
      controller: widget.controller,
      initialLocation: location,
    ),
    UsageArguments() => const SizedBox.shrink(),
  };
}
