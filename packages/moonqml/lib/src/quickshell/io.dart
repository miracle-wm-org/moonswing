/// `Quickshell.Io`: running a program and reading what it prints, and
/// reading a file.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import '../engine/core.dart';
import '../engine/engine.dart';
import '../js/values.dart';

/// A started program, as much of one as a `Process` needs.
abstract class RunningProcess {
  int get pid;
  Stream<List<int>> get stdout;
  Stream<List<int>> get stderr;
  Future<int> get exitCode;
  void write(String data);
  void closeStdin();
  bool kill([io.ProcessSignal signal = io.ProcessSignal.sigterm]);
}

class _IoProcess implements RunningProcess {
  _IoProcess(this._process);
  final io.Process _process;

  @override
  int get pid => _process.pid;

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<List<int>> get stderr => _process.stderr;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  void write(String data) {
    try {
      _process.stdin.write(data);
    } on StateError {
      // Its input is already closed.
    }
  }

  @override
  void closeStdin() {
    _process.stdin.close().catchError((Object _) {});
  }

  @override
  bool kill([io.ProcessSignal signal = io.ProcessSignal.sigterm]) =>
      _process.kill(signal);
}

typedef ProcessStarter = Future<RunningProcess> Function(
  List<String> command, {
  Map<String, String>? environment,
  bool clearEnvironment,
  String? workingDirectory,
});

/// How an engine's documents start programs. The host replaces [starter] to
/// decide the environment a program is given — or, in a test, to start
/// nothing at all.
class ProcessRunner {
  ProcessRunner._(this.engine);

  static final Expando<ProcessRunner> _of = Expando();
  static ProcessRunner of(QmlEngine engine) =>
      _of[engine] ??= ProcessRunner._(engine);

  final QmlEngine engine;

  ProcessStarter starter = _start;

  /// The environment a started program is given where the document names
  /// none of its own; null for this process's.
  Map<String, String>? Function()? baseEnvironment;

  static Future<RunningProcess> _start(
    List<String> command, {
    Map<String, String>? environment,
    bool clearEnvironment = false,
    String? workingDirectory,
  }) async {
    return _IoProcess(await io.Process.start(
      command.first,
      command.sublist(1),
      environment: environment,
      includeParentEnvironment: !clearEnvironment,
      workingDirectory: workingDirectory,
    ));
  }

  Map<String, String>? _environment(Map<String, String>? own) {
    final base = baseEnvironment?.call();
    if (base == null) return own;
    return {...base, ...?own};
  }

  Future<RunningProcess> start(List<String> command,
          {Map<String, String>? environment,
          bool clearEnvironment = false,
          String? workingDirectory}) =>
      starter(command,
          environment: clearEnvironment ? environment : _environment(environment),
          clearEnvironment: clearEnvironment || baseEnvironment != null,
          workingDirectory: workingDirectory);

  /// Starts a program nothing will read from or wait for.
  void startDetached(List<String> command,
      {Map<String, String>? environment, String? workingDirectory}) {
    final env = _environment(environment);
    io.Process.start(command.first, command.sublist(1),
            environment: env,
            includeParentEnvironment: baseEnvironment == null,
            workingDirectory: workingDirectory,
            mode: io.ProcessStartMode.detached)
        .then<void>((_) {}, onError: (Object error) {
      engine.warn('Cannot start ${command.first}: $error');
    });
  }
}

/// What reads a stream: a `StdioCollector` or a `SplitParser`.
abstract class DataStreamParser extends QmlObject {
  DataStreamParser(super.engine);

  void begin();
  void add(String chunk);
  void end();
}

/// Everything a stream says, once it has finished.
class StdioCollector extends DataStreamParser {
  StdioCollector(super.engine) {
    text = define('text', '', kind: PropKind.string, readOnly: true);
    data = define('data', '', kind: PropKind.string, readOnly: true);
    waitForEnd = define('waitForEnd', true, kind: PropKind.boolean);
    streamFinished = signal('streamFinished');
  }

  late final Prop text, data, waitForEnd;
  late final QmlSignal streamFinished;
  final StringBuffer _buffer = StringBuffer();

  @override
  void begin() => _buffer.clear();

  @override
  void add(String chunk) {
    _buffer.write(chunk);
    if (!waitForEnd.peekFlag) {
      final all = _buffer.toString();
      text.store(all);
      data.store(all);
    }
  }

  @override
  void end() {
    final all = _buffer.toString();
    text.store(all);
    data.store(all);
    streamFinished.emit();
  }
}

/// A stream cut at a marker, one `read` per piece.
class SplitParser extends DataStreamParser {
  SplitParser(super.engine) {
    splitMarker = define('splitMarker', '\n', kind: PropKind.string);
    read = signal('read', const ['data']);
  }

  late final Prop splitMarker;
  late final QmlSignal read;
  String _pending = '';

  @override
  void begin() => _pending = '';

  @override
  void add(String chunk) {
    final marker = toStr(splitMarker.peek);
    if (marker.isEmpty) {
      read.emit([chunk]);
      return;
    }
    _pending += chunk;
    while (true) {
      final at = _pending.indexOf(marker);
      if (at < 0) break;
      final piece = _pending.substring(0, at);
      _pending = _pending.substring(at + marker.length);
      read.emit([piece]);
    }
  }

  @override
  void end() {
    if (_pending.isNotEmpty) {
      final rest = _pending;
      _pending = '';
      read.emit([rest]);
    }
  }
}

class QmlProcess extends QmlObject {
  QmlProcess(super.engine) {
    command = define('command', <Object?>[], kind: PropKind.list);
    running =
        define('running', false, kind: PropKind.boolean, onChanged: _sync);
    environment = define('environment', <String, Object?>{});
    clearEnvironment = define('clearEnvironment', false, kind: PropKind.boolean);
    workingDirectory = define('workingDirectory', '', kind: PropKind.string);
    stdinEnabled = define('stdinEnabled', false,
        kind: PropKind.boolean, onChanged: _stdinChanged);
    stdout = define('stdout', null, kind: PropKind.object);
    stderr = define('stderr', null, kind: PropKind.object);
    processId = define('processId', null, readOnly: true);
    started = signal('started');
    exited = signal('exited', const ['exitCode', 'exitStatus']);
    method('signal', (args) {
      final n = toInt(args.isEmpty ? 15 : args[0]);
      _process?.kill(n == 9
          ? io.ProcessSignal.sigkill
          : (n == 2 ? io.ProcessSignal.sigint : io.ProcessSignal.sigterm));
      return undefined;
    });
    method('write', (args) {
      _process?.write(toStr(args.isEmpty ? '' : args[0]));
      return undefined;
    });
    method('startDetached', (_) {
      final argv = _argv();
      if (argv.isNotEmpty) ProcessRunner.of(engine).startDetached(argv);
      return undefined;
    });
    method('exec', (args) {
      final spec = args.isEmpty ? undefined : args[0];
      if (spec is List) {
        command.assign(spec);
      } else if (spec is Map) {
        if (spec['command'] is List) command.assign(spec['command']);
        if (spec['environment'] is Map) environment.assign(spec['environment']);
        if (spec['workingDirectory'] is String) {
          workingDirectory.assign(spec['workingDirectory']);
        }
      }
      _stop();
      running.store(false);
      running.write(true);
      return undefined;
    });
  }

  late final Prop command, running, environment, clearEnvironment;
  late final Prop workingDirectory, stdinEnabled, stdout, stderr, processId;
  late final QmlSignal started, exited;

  RunningProcess? _process;
  int _generation = 0;

  List<String> _argv() {
    final c = command.peek;
    return c is List ? [for (final a in c) toStr(a)] : const [];
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _sync();
  }

  void _sync() {
    if (!isComplete || isDestroyed) return;
    if (running.peekFlag) {
      if (_process == null && _starting == null) _start();
    } else {
      _stop();
    }
  }

  void _stdinChanged() {
    if (!stdinEnabled.peekFlag) _process?.closeStdin();
  }

  Future<void>? _starting;

  void _start() {
    final argv = _argv();
    if (argv.isEmpty) {
      engine.warn('Process has no command', context: context);
      running.store(false);
      return;
    }
    final generation = ++_generation;
    final env = environment.peek;
    final dir = toStr(workingDirectory.peek);
    final out = stdout.peek, err = stderr.peek;
    final starting = ProcessRunner.of(engine).start(
      argv,
      environment: env is Map && env.isNotEmpty
          ? {
              for (final e in env.entries)
                if (!isNullish(e.value)) toStr(e.key): toStr(e.value),
            }
          : null,
      clearEnvironment: clearEnvironment.peekFlag,
      workingDirectory: dir.isEmpty ? null : dir,
    );
    _starting = starting.then((process) {
      _starting = null;
      if (generation != _generation || isDestroyed || engine.isDisposed) {
        process.kill();
        return;
      }
      _process = process;
      if (!stdinEnabled.peekFlag) process.closeStdin();
      engine.batch(() {
        processId.store(process.pid);
        started.emit();
      });
      final outDone = _pipe(process.stdout, out, generation);
      final errDone = _pipe(process.stderr, err, generation);
      process.exitCode.then((code) async {
        // What it printed is delivered before it is said to have exited.
        await outDone;
        await errDone;
        if (generation != _generation || isDestroyed || engine.isDisposed) {
          return;
        }
        _process = null;
        engine.batch(() {
          processId.store(null);
          running.store(false);
          exited.emit([code, code < 0 ? 1 : 0]);
        });
      });
    }, onError: (Object error) {
      _starting = null;
      if (generation != _generation || isDestroyed || engine.isDisposed) return;
      engine.batch(() {
        engine.warn('Cannot start ${argv.first}: $error', context: context);
        running.store(false);
        exited.emit([-1, 1]);
      });
    });
  }

  Future<void> _pipe(Stream<List<int>> stream, Object? parser, int generation) {
    final done = Completer<void>();
    final sink = parser is DataStreamParser ? parser : null;
    sink?.begin();
    stream.transform(const Utf8Decoder(allowMalformed: true)).listen(
      (chunk) {
        if (sink == null || isDestroyed || engine.isDisposed) return;
        engine.batch(() => sink.add(chunk));
      },
      onDone: () {
        if (sink != null && !isDestroyed && !engine.isDisposed) {
          engine.batch(sink.end);
        }
        done.complete();
      },
      onError: (Object _) {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    return done.future;
  }

  void _stop() {
    _generation++;
    _starting = null;
    final process = _process;
    _process = null;
    if (process != null) {
      process.kill();
      processId.store(null);
    }
  }

  @override
  void onDestroy() => _stop();
}

/// A file's text, read when asked for and again when the file changes.
class FileView extends QmlObject {
  FileView(super.engine) {
    path = define('path', '', kind: PropKind.url, onChanged: _pathChanged);
    define('preload', true, kind: PropKind.boolean);
    define('blockLoading', false, kind: PropKind.boolean);
    define('blockAllReads', false, kind: PropKind.boolean);
    define('blockWrites', false, kind: PropKind.boolean);
    define('atomicWrites', true, kind: PropKind.boolean);
    define('printErrors', true, kind: PropKind.boolean);
    watchChanges = define('watchChanges', false,
        kind: PropKind.boolean, onChanged: _watch);
    loaded = define('loaded', false, kind: PropKind.boolean, readOnly: true);
    define('adapter', null, kind: PropKind.object);
    _revision = Prop(this, 'revision', 0);
    signal('loaded');
    loadFailed = signal('loadFailed', const ['error']);
    saved = signal('saved');
    signal('saveFailed', const ['error']);
    fileChanged = signal('fileChanged');
    signal('adapterUpdated');
    method('text', (_) {
      _revision.value;
      return _read() ?? '';
    });
    method('data', (_) {
      _revision.value;
      return _read() ?? '';
    });
    method('reload', (_) {
      _cache = null;
      _revision.store((_revision.peek as int) + 1);
      return undefined;
    });
    method('waitForJob', (_) => true);
    method('setText', (args) {
      final file = toStr(path.peek);
      if (file.isEmpty) return undefined;
      try {
        io.File(file).writeAsStringSync(toStr(args.isEmpty ? '' : args[0]));
        _cache = null;
        _revision.store((_revision.peek as int) + 1);
        saved.emit();
      } on io.FileSystemException catch (e) {
        findSignal('saveFailed')!.emit([e.message]);
      }
      return undefined;
    });
  }

  late final Prop path, watchChanges, loaded, _revision;
  late final QmlSignal loadFailed, saved, fileChanged;
  String? _cache;
  StreamSubscription<io.FileSystemEvent>? _subscription;
  Timer? _settle;

  String? _read() {
    final cached = _cache;
    if (cached != null) return cached;
    final file = toStr(path.peek);
    if (file.isEmpty) return null;
    final text = engine.fileSystem.read(file);
    untracked(() {
      if (text == null) {
        loaded.store(false);
        loadFailed.emit(['Cannot read $file']);
      } else {
        _cache = text;
        if (loaded.store(true)) findSignal('loaded')!.emit();
      }
    });
    return text;
  }

  void _pathChanged() {
    _cache = null;
    loaded.store(false);
    _revision.store((_revision.peek as int) + 1);
    _watch();
  }

  @override
  void componentComplete() {
    super.componentComplete();
    _watch();
  }

  void _watch() {
    if (!isComplete) return;
    _subscription?.cancel();
    _subscription = null;
    final file = toStr(path.peek);
    if (!watchChanges.peekFlag || file.isEmpty || isDestroyed) return;
    final slash = file.lastIndexOf('/');
    final directory = io.Directory(slash <= 0 ? '/' : file.substring(0, slash));
    try {
      if (!directory.existsSync()) return;
      // The directory, not the file: an editor replaces the file, and a
      // watch on the old one would hear nothing after that.
      _subscription = directory.watch().listen((event) {
        if (event.path != file) return;
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 50), () {
          if (isDestroyed || engine.isDisposed) return;
          engine.batch(fileChanged.emit);
        });
      }, onError: (Object _) {});
    } on io.FileSystemException {
      // A directory that cannot be watched is one whose changes go unseen.
    }
  }

  @override
  void onDestroy() {
    _settle?.cancel();
    _subscription?.cancel();
    _subscription = null;
  }
}
