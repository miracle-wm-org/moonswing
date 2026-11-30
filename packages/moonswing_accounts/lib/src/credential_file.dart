// Where every Moonswing app keeps the accounts it shares, and how each one
// hears that another app changed them.
//
// One directory for the machine — `$XDG_STATE_HOME/moonswing`, else
// `~/.local/state/moonswing` — so the shell, Moonlab and any other client read
// the same GitHub token and the same GitLab account: signing in from one is
// signing in from all of them. The snap's apps share it too, since a classic
// snap runs with the user's own `HOME`.
//
// Two processes, one file, so a write is atomic (a temporary file narrowed to
// 0600 before the secret goes in, then a rename) and a reader never sees half a
// token; and each account store watches the directory (inotify — nothing wakes
// while nothing changes) to adopt a sign-in, or a sign-out, made elsewhere.
//
// Flutter-free.

import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

/// The shared state directory, resolved per call so a test that sets
/// `XDG_STATE_HOME` cannot be defeated by a value cached at start-up.
String moonswingStateDirectory([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final state = env['XDG_STATE_HOME'];
  if (state != null && state.isNotEmpty) return '$state/moonswing';
  final home = env['HOME'] ?? '.';
  return '$home/.local/state/moonswing';
}

final ffi.DynamicLibrary _process = ffi.DynamicLibrary.process();

// int chmod(const char *pathname, mode_t mode);
final _chmod = _process
    .lookupFunction<
      ffi.Int32 Function(ffi.Pointer<Utf8>, ffi.Uint32),
      int Function(ffi.Pointer<Utf8>, int)
    >('chmod');

/// `chmod(2)`. Answers whether it took.
bool chmodPath(String path, int mode) {
  final pathPtr = path.toNativeUtf8();
  try {
    return _chmod(pathPtr, mode) == 0;
  } catch (_) {
    return false;
  } finally {
    malloc.free(pathPtr);
  }
}

const int _kDirectoryMode = 0x1C0; // 0700
const int _kFileMode = 0x180; // 0600

/// Creates [directory] if it is not there, and narrows it to 0700 either way.
Future<void> ensurePrivateDirectory(String directory) async {
  final dir = Directory(directory);
  if (!await dir.exists()) await dir.create(recursive: true);
  chmodPath(directory, _kDirectoryMode);
}

/// Writes [contents] to [path] atomically and privately: a temporary file
/// beside it, narrowed to 0600 before anything is written into it, renamed
/// over [path]. Another app reading [path] meanwhile sees the old contents or
/// the new, never an empty file it would take for a sign-out.
Future<void> writePrivateFile(String path, String contents) async {
  final directory = File(path).parent.path;
  await ensurePrivateDirectory(directory);
  final temp = File('$path.$pid.tmp');
  await temp.writeAsString('');
  chmodPath(temp.path, _kFileMode);
  await temp.writeAsString(contents, flush: true);
  await temp.rename(path);
}

/// Watches one credential file for changes made by anybody — this process
/// included, so a listener compares what it reads with what it holds.
///
/// Events are settled for a moment before [onChange] runs, so a write's burst
/// (a temporary file, a rename) is one read.
class CredentialWatch {
  CredentialWatch(this.path, this.onChange);

  final String path;
  final void Function() onChange;

  StreamSubscription<FileSystemEvent>? _subscription;
  Timer? _settle;

  String get _name => path.substring(path.lastIndexOf('/') + 1);

  bool get watching => _subscription != null;

  /// Starts watching. The directory is created (privately) if it is not there
  /// yet, so the first sign-in anywhere is heard. A directory that cannot be
  /// watched is logged and left: this app keeps what it read at start-up.
  Future<void> start() async {
    if (_subscription != null) return;
    final directory = File(path).parent.path;
    try {
      await ensurePrivateDirectory(directory);
      _subscription = Directory(directory).watch().listen((event) {
        final names = [
          event.path,
          if (event is FileSystemMoveEvent) ?event.destination,
        ].map((p) => p.substring(p.lastIndexOf('/') + 1));
        if (!names.contains(_name)) return;
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 150), onChange);
      }, onError: (Object e) => stderr.writeln('accounts: watch failed: $e'));
    } catch (e) {
      stderr.writeln('accounts: could not watch $directory: $e');
    }
  }

  Future<void> stop() async {
    _settle?.cancel();
    _settle = null;
    await _subscription?.cancel();
    _subscription = null;
  }
}
