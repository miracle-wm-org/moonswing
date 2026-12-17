// Who runs the walks: a pool of worker isolates, or — for a test, which
// cannot wait on a real isolate inside fake time — the calling isolate
// itself.
//
// The coordinator only ever sees this interface: workers that say when they
// are ready, take a job, and answer with a chunk. Flutter-free.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_walker.dart';

/// The workers of one scan.
abstract class ScanWorkers {
  /// How many there are. A job is only ever sent to a worker that has been
  /// reported ready and is not holding another.
  int get count;

  /// Starts them. [onReady] is called once per worker; [onChunk] with every
  /// job's result; [onError] where a worker cannot work at all — every call
  /// lands on the isolate that called [start].
  void start({
    required void Function(int worker) onReady,
    required void Function(ScanChunk chunk) onChunk,
    required void Function(String message) onError,
  });

  void submit(int worker, ScanJob job);

  /// Lets the workers go. Nothing is reported after this returns; a worker
  /// in the middle of a job finishes its slice and exits.
  void stop();
}

/// As many workers as a scan is worth on this machine: one per core, to a
/// ceiling past which they only queue behind each other in the kernel — and
/// never fewer than two, since a cold scan is mostly waiting on the disk.
int defaultScanWorkerCount() => Platform.numberOfProcessors.clamp(2, 8);

/// Walks on worker isolates, one walker each, alive for one scan.
class IsolateScanWorkers implements ScanWorkers {
  IsolateScanWorkers({int? count}) : count = count ?? defaultScanWorkerCount();

  @override
  final int count;

  ReceivePort? _port;
  final List<SendPort?> _workers = [];
  bool _stopped = false;
  int _announced = 0;

  @override
  void start({
    required void Function(int worker) onReady,
    required void Function(ScanChunk chunk) onChunk,
    required void Function(String message) onError,
  }) {
    final port = ReceivePort('disk scan');
    _port = port;
    _workers.addAll(List.filled(count, null));
    port.listen((message) {
      if (message is _Ready) {
        _workers[message.worker] = message.port;
        _announced++;
        if (_stopped) {
          // Stopped before this one had started: it is told now, or it
          // would wait on its port for a job for ever.
          message.port.send(null);
          _closeWhenAllAnnounced();
        } else {
          onReady(message.worker);
        }
        return;
      }
      if (message is String) {
        // A worker that could not start at all.
        _announced++;
        if (_stopped) {
          _closeWhenAllAnnounced();
        } else {
          onError(message);
        }
        return;
      }
      if (_stopped) return;
      if (message is ScanChunk) {
        onChunk(message);
      } else if (message is List) {
        // An uncaught error in a worker: [error, stack].
        onError('${message.first}');
      }
    });
    for (var i = 0; i < count; i++) {
      unawaited(
        Isolate.spawn(
          _workerMain,
          _Start(i, port.sendPort),
          onError: port.sendPort,
          debugName: 'disk scan $i',
        ).then<void>(
          (_) {},
          onError: (Object e) {
            _announced++;
            if (_stopped) {
              _closeWhenAllAnnounced();
            } else {
              onError('$e');
            }
          },
        ),
      );
    }
  }

  @override
  void submit(int worker, ScanJob job) => _workers[worker]?.send(job);

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final worker in _workers) {
      worker?.send(null);
    }
    _closeWhenAllAnnounced();
  }

  /// The port outlives [stop] until every worker has said it started (or
  /// that it could not): one still starting has to be reachable to be told
  /// to go.
  void _closeWhenAllAnnounced() {
    if (_announced >= count) _port?.close();
  }
}

class _Start {
  const _Start(this.worker, this.coordinator);

  final int worker;
  final SendPort coordinator;
}

class _Ready {
  const _Ready(this.worker, this.port);

  final int worker;
  final SendPort port;
}

void _workerMain(_Start start) {
  final ScanWalker walker;
  try {
    walker = ScanWalker();
  } on ArgumentError catch (e) {
    start.coordinator.send(
      'This system\'s C library is too old to scan with: ${e.message}',
    );
    return;
  }
  final jobs = ReceivePort('disk scan jobs');
  jobs.listen((message) {
    if (message is ScanJob) {
      start.coordinator.send(walker.run(message));
    } else {
      // Told to stop: free the buffers and let the isolate end.
      walker.dispose();
      jobs.close();
    }
  });
  start.coordinator.send(_Ready(start.worker, jobs.sendPort));
}

/// Walks on the calling isolate, one job per microtask: a test's workers,
/// since an isolate never answers inside a widget test's fake time.
class InlineScanWorkers implements ScanWorkers {
  @override
  int get count => 1;

  ScanWalker? _walker;
  bool _stopped = false;
  void Function(ScanChunk chunk)? _onChunk;

  @override
  void start({
    required void Function(int worker) onReady,
    required void Function(ScanChunk chunk) onChunk,
    required void Function(String message) onError,
  }) {
    _onChunk = onChunk;
    scheduleMicrotask(() {
      if (_stopped) return;
      try {
        _walker = ScanWalker();
      } on ArgumentError catch (e) {
        onError('${e.message}');
        return;
      }
      onReady(0);
    });
  }

  @override
  void submit(int worker, ScanJob job) {
    scheduleMicrotask(() {
      final walker = _walker;
      if (_stopped || walker == null) return;
      _onChunk?.call(walker.run(job));
    });
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _walker?.dispose();
    _walker = null;
  }
}
