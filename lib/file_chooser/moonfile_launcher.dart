// Finding Moonfile and running it as a chooser.
//
// The shell does not draw the file chooser other applications are given: it
// starts `moonfile --pick` and reads the answer off its stdout. A process of
// its own, because the chooser is an ordinary application window — focusable,
// movable, alive while the shell's own surfaces are layer-shell panels that are
// none of those.
//
// Flutter-free.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'file_chooser_request.dart';

/// How one run of the chooser ended.
sealed class ChooserOutcome {
  const ChooserOutcome();
}

/// The user chose [paths], under the filter at [filter] (-1 with none).
class ChooserChose extends ChooserOutcome {
  const ChooserChose(this.paths, {this.filter = -1});

  final List<String> paths;
  final int filter;
}

/// The user closed the chooser, or the request was withdrawn.
class ChooserCancelled extends ChooserOutcome {
  const ChooserCancelled();
}

/// No chooser was shown, or it died. [missing] is the one failure the user can
/// do something about: Moonfile is not installed.
class ChooserFailed extends ChooserOutcome {
  const ChooserFailed(this.reason, {this.missing = false});

  final String reason;
  final bool missing;
}

/// A chooser on screen.
abstract interface class ChooserRun {
  Future<ChooserOutcome> get outcome;

  /// Takes it down; [outcome] then completes as [ChooserCancelled].
  void cancel();
}

/// Starts a chooser with Moonfile's [arguments].
typedef ChooserLauncher = ChooserRun Function(List<String> arguments);

/// Where Moonfile is, or null.
///
/// Looked for on every request rather than once at start-up, so installing it
/// repairs the chooser without a restart of the shell.
///
/// In order: the snap's launcher, which sets the loader path the bundle needs;
/// the bundle `make install` puts beside the shell's; the one a source tree
/// built, for a shell run from it; and `moonfile` on `PATH`.
String? locateMoonfile({
  Map<String, String>? environment,
  String? shellExecutable,
  bool Function(String path)? isFile,
}) {
  final env = environment ?? Platform.environment;
  final exists = isFile ?? (path) => File(path).existsSync();
  final candidates = <String>[];

  final snap = env['SNAP'];
  if (snap != null && snap.isNotEmpty) candidates.add('$snap/bin/moonfile');

  final shell = shellExecutable ?? Platform.resolvedExecutable;
  final slash = shell.lastIndexOf('/');
  if (slash > 0) {
    final beside = shell.substring(0, slash);
    candidates.add('$beside/../moonfile/moonfile');
    // build/linux/x64/<mode>/bundle/ of the shell, moonfile/ of the same tree.
    for (final mode in const ['release', 'profile', 'debug']) {
      candidates.add(
        '$beside/../../../../../moonfile/build/linux/x64/$mode/bundle/moonfile',
      );
    }
  }

  for (final directory in (env['PATH'] ?? '').split(':')) {
    if (directory.isNotEmpty) candidates.add('$directory/moonfile');
  }

  for (final candidate in candidates) {
    if (exists(candidate)) return candidate;
  }
  return null;
}

/// The real launcher: [locateMoonfile], then a child process.
ChooserRun launchMoonfileChooser(List<String> arguments) =>
    _ProcessRun(arguments);

class _ProcessRun implements ChooserRun {
  _ProcessRun(List<String> arguments) {
    unawaited(_run(arguments));
  }

  final Completer<ChooserOutcome> _done = Completer<ChooserOutcome>();
  Process? _process;
  bool _cancelled = false;

  @override
  Future<ChooserOutcome> get outcome => _done.future;

  @override
  void cancel() {
    _cancelled = true;
    _process?.kill();
  }

  Future<void> _run(List<String> arguments) async {
    final executable = locateMoonfile();
    if (executable == null) {
      _done.complete(
        const ChooserFailed('Moonfile is not installed', missing: true),
      );
      return;
    }
    try {
      // The shell's own environment: under the snap the launcher is the
      // snap's, and elsewhere Moonfile is as much the host's as the shell is.
      final process = await Process.start(executable, arguments);
      _process = process;
      // Withdrawn while it was starting.
      if (_cancelled) process.kill();
      final stdout = process.stdout.transform(utf8.decoder).join();
      final stderr = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final code = await process.exitCode;
      final printed = await stdout;
      final complaint = await stderr;
      _done.complete(_read(code, printed, complaint));
    } catch (e) {
      _done.complete(ChooserFailed('could not start $executable: $e'));
    }
  }

  ChooserOutcome _read(int code, String printed, String complaint) {
    if (_cancelled) return const ChooserCancelled();
    if (code == 0) {
      final answer = parseChooserOutput(printed);
      if (answer == null || answer.paths.isEmpty) {
        return const ChooserFailed('Moonfile exited without an answer');
      }
      return ChooserChose(answer.paths, filter: answer.filter);
    }
    // 1 is Moonfile's "closed without choosing".
    if (code == 1) return const ChooserCancelled();
    final lines = const LineSplitter()
        .convert(complaint)
        .where((line) => line.trim().isNotEmpty)
        .toList();
    return ChooserFailed(
      lines.isEmpty ? 'Moonfile exited with $code' : lines.last.trim(),
    );
  }
}
