// The chooser, for a surface in this process: a settings page asking for a
// wallpaper, the shell's root asking on the desktop's behalf.
//
// It is the file browser in a card — `FileBrowser` with a request — so what
// a page gets is everything Moonfile's own window has. A program outside
// this process asks `moonfile --pick`, or the desktop portal, which asks
// that.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/browser/file_browser.dart';
import 'package:moonfile/files/file_filter.dart';
import 'package:moonfile/picker/file_picker_request.dart';

/// The most room a chooser's card takes of the window it is floated in.
const Size kFilePickerCardSize = Size(1040, 700);

/// Opens the chooser over the window [context] is in and resolves to the
/// chosen absolute paths, or null when it was cancelled (Escape, the scrim,
/// or Cancel).
///
/// It floats in the root [Overlay], so a nested navigator's clipped one
/// cannot cut it off.
Future<List<String>?> showFilePicker(
  BuildContext context, {
  List<FilePickerFilter> filters = const [],
  bool allowMultiple = true,
  bool allowDirectories = false,
  bool directoriesOnly = false,
  bool save = false,
  String? suggestedName,
  String? initialDirectory,
  String? title,
  String? acceptLabel,
}) => showFilePickerFor(
  context,
  FilePickerRequest(
    filters: filters,
    allowMultiple: allowMultiple,
    allowDirectories: allowDirectories,
    directoriesOnly: directoriesOnly,
    save: save,
    suggestedName: suggestedName,
    initialDirectory: initialDirectory,
    title: title,
    acceptLabel: acceptLabel,
  ),
);

/// [showFilePicker] for a request already made.
Future<List<String>?> showFilePickerFor(
  BuildContext context,
  FilePickerRequest request,
) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final completer = Completer<List<String>?>();
  late final OverlayEntry entry;

  void close(List<String>? paths) {
    if (completer.isCompleted) return;
    entry.remove();
    entry.dispose();
    completer.complete(paths);
  }

  entry = OverlayEntry(
    builder: (context) => FilePickerCard(request: request, onResult: close),
  );
  overlay.insert(entry);
  return completer.future;
}

/// The chooser as a card over a scrim, filling whatever it is given. A
/// click on the scrim cancels.
class FilePickerCard extends StatelessWidget {
  const FilePickerCard({
    super.key,
    required this.request,
    required this.onResult,
  });

  final FilePickerRequest request;
  final ValueChanged<List<String>?> onResult;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onResult(null),
            child: ColoredBox(color: style.scrim),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints.loose(kFilePickerCardSize),
                child: SizedBox.expand(
                  child: MoonswingPopupCard(
                    child: FileBrowser(request: request, onResult: onResult),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The chooser for a window of its own — the one the shell's root makes on
/// the overlay layer for a surface that cannot float anything itself (the
/// desktop, which is under every application's window).
///
/// It brings the [Overlay] the host's own floats need, since such a window
/// has no app above it to supply one.
class FilePickerWindow extends StatelessWidget {
  const FilePickerWindow({
    super.key,
    required this.request,
    required this.onResult,
  });

  final FilePickerRequest request;
  final ValueChanged<List<String>?> onResult;

  @override
  Widget build(BuildContext context) {
    final style = MoonswingStyle.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: style.fontFamily,
          fontSize: MoonswingFontSizes.label,
          color: style.popupForeground,
        ),
        child: Overlay.wrap(
          child: FilePickerCard(request: request, onResult: onResult),
        ),
      ),
    );
  }
}
