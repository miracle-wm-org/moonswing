// The files that were copied or cut, waiting for a paste.
//
// Kept on the session's clipboard where there is one to reach, in the form
// every GTK file manager reads and writes (`x-special/gnome-copied-files`:
// `copy` or `cut`, then one `file://` address a line) — so a copy in one
// Moonfile window pastes in another, which are separate processes, and in
// Nautilus, and theirs here. Flutter's own clipboard carries text and
// nothing else, so it is reached one of two ways:
//
// - `wl-clipboard`, the default, which works from a surface that never has
//   the keyboard (the shell's). `wl-copy` offers one type, so a copy made
//   this way pastes into a file manager and into nothing else.
// - GTK's own clipboard (`gtk_file_clipboard.dart`), which Moonfile's own
//   window asks for: the same files in every form a program might read
//   them in (`file_offer.dart`), so they paste into an editor's file tree
//   too.
//
// Without either the clipboard is this process's alone, which still covers
// copy and paste within a window.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moonswing_host/standalone.dart' show hostEnvironment;

import 'package:moonfile/files/file_offer.dart';

export 'package:moonfile/files/file_offer.dart' show kCopiedFilesType;

/// Files on the clipboard, and whether a paste moves them.
@immutable
class FileClip {
  const FileClip(this.paths, {this.cut = false});

  final List<String> paths;

  /// Cut rather than copied: a paste moves them, once.
  final bool cut;

  bool get isEmpty => paths.isEmpty;

  /// As `x-special/gnome-copied-files` carries it.
  String encode() => encodeCopiedFiles(paths, cut: cut);

  /// Reads `x-special/gnome-copied-files`, or a bare `text/uri-list` (which
  /// is always a copy). Null when [text] names no local file.
  static FileClip? decode(String text) {
    final lines = const LineSplitter()
        .convert(text)
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .toList();
    if (lines.isEmpty) return null;
    var cut = false;
    if (lines.first == 'cut' || lines.first == 'copy') {
      cut = lines.first == 'cut';
      lines.removeAt(0);
    }
    final paths = <String>[];
    for (final line in lines) {
      if (!line.startsWith('file://')) continue;
      try {
        paths.add(Uri.parse(line).toFilePath());
      } catch (_) {
        // An address that is not a path costs that address.
      }
    }
    return paths.isEmpty ? null : FileClip(paths, cut: cut);
  }
}

/// How the session's clipboard is reached; faked in tests.
abstract interface class SystemFileClipboard {
  /// Puts [clip] on the clipboard, and answers whether it got there.
  Future<bool> write(FileClip clip);

  /// The files on the clipboard, or null when it holds none — or cannot be
  /// read.
  Future<FileClip?> read();
}

/// A clipboard that knows when what it wrote has been replaced by somebody
/// else's copy, which `wl-copy` — a process of its own, long gone from here
/// — cannot say.
abstract interface class OwnedFileClipboard implements SystemFileClipboard {
  /// Called when another program takes the clipboard from what was last
  /// written here.
  set onLost(void Function()? callback);

  /// Whether what was last written here is still what the clipboard holds.
  bool get owns;
}

/// `wl-copy` and `wl-paste`.
class WlClipboard implements SystemFileClipboard {
  const WlClipboard();

  Map<String, String> get _environment => hostEnvironment(Platform.environment);

  @override
  Future<bool> write(FileClip clip) => writeAs(clip, FileOfferKind.copiedFiles);

  /// Puts [clip] on the clipboard in one form — the only number of forms
  /// `wl-copy` offers.
  Future<bool> writeAs(FileClip clip, FileOfferKind kind) async {
    try {
      // `wl-copy` stays behind to serve the selection, so it is started and
      // left, not awaited.
      final process = await Process.start(
        'wl-copy',
        [
          '--type',
          kind == FileOfferKind.uriList ? kUriListType : kCopiedFilesType,
        ],
        environment: _environment,
        includeParentEnvironment: false,
      );
      process.stdin.write(
        kind == FileOfferKind.uriList
            ? encodeUriList(clip.paths)
            : clip.encode(),
      );
      await process.stdin.close();
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      return true;
    } on ProcessException {
      return false;
    } on IOException {
      return false;
    }
  }

  @override
  Future<FileClip?> read() async {
    try {
      final types = await _run(['--list-types']);
      if (types == null) return null;
      final offered = const LineSplitter().convert(types);
      for (final type in const [kCopiedFilesType, kUriListType]) {
        if (!offered.contains(type)) continue;
        final text = await _run(['--no-newline', '--type', type]);
        final clip = text == null ? null : FileClip.decode(text);
        if (clip != null) return clip;
      }
      return null;
    } on ProcessException {
      return null;
    } on IOException {
      return null;
    }
  }

  Future<String?> _run(List<String> arguments) async {
    final result = await Process.run(
      'wl-paste',
      arguments,
      environment: _environment,
      includeParentEnvironment: false,
    ).timeout(const Duration(seconds: 2));
    return result.exitCode == 0 ? result.stdout as String : null;
  }
}

/// The copied or cut files, for every browser in the process.
class FileClipboard extends ChangeNotifier {
  FileClipboard({SystemFileClipboard? system})
    : _system = system ?? const WlClipboard() {
    final system = _system;
    if (system is OwnedFileClipboard) system.onLost = _lost;
  }

  /// The one every browser in the process shares. Set before the first
  /// browser is made by a process that reaches the clipboard another way —
  /// Moonfile's own window, through GTK.
  static FileClipboard instance = FileClipboard();

  final SystemFileClipboard _system;

  /// What this process last copied or cut. Null once a cut has been pasted.
  FileClip? get clip => _clip;
  FileClip? _clip;

  /// The paths that are cut and not yet pasted, which a view draws faded.
  Set<String> get cutPaths =>
      _clip != null && _clip!.cut ? _clip!.paths.toSet() : const {};

  void copy(List<String> paths) => _set(FileClip(List.of(paths)));

  void cut(List<String> paths) => _set(FileClip(List.of(paths), cut: true));

  void _set(FileClip clip) {
    if (clip.isEmpty) return;
    _clip = clip;
    notifyListeners();
    unawaited(_system.write(clip));
  }

  /// What a paste would put down: the session's clipboard if it holds
  /// files, else what this process last copied.
  Future<FileClip?> read() async {
    FileClip? system;
    try {
      system = await _system.read();
    } on TimeoutException {
      system = null;
    }
    return system ?? _clip;
  }

  /// Something else was copied somewhere else, so these files are no longer
  /// what a paste would put down — or, if they were cut, waiting to move.
  void _lost() {
    if (_clip == null) return;
    _clip = null;
    notifyListeners();
  }

  /// Leaves what was copied here on the clipboard after this process has
  /// gone. A clipboard served by this process ends with it; `wl-copy` stays
  /// behind, so a window closed between the copy and the paste still
  /// pastes. It can offer one form: for a copy the one the most programs
  /// read, which this reads back too; for a cut the file managers' own, the
  /// only one that says the files are to be moved.
  Future<void> handOver() async {
    final system = _system;
    final clip = _clip;
    if (clip == null || system is! OwnedFileClipboard || !system.owns) return;
    await const WlClipboard().writeAs(
      clip,
      clip.cut ? FileOfferKind.copiedFiles : FileOfferKind.uriList,
    );
  }

  /// A cut has been pasted, so the files are no longer waiting anywhere.
  void consumed(FileClip clip) {
    if (!clip.cut) return;
    if (_clip != null && listEquals(_clip!.paths, clip.paths)) {
      _clip = null;
      notifyListeners();
    }
    // Emptied for the other windows too: a second paste of a cut would be
    // asking to move files that are no longer there.
    unawaited(_system.write(const FileClip([])));
  }
}
