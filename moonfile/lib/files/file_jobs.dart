// The file operations in flight, for whatever shows them: each on an isolate
// of its own, reporting how far it has got, and stoppable.
//
// One store for the process, as the shell's stores are: a copy started in one
// window is the same copy in every surface that shows a progress bar, and it
// outlives the browser that started it.

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:moonfile/files/file_operations.dart';

/// An operation that is running.
class FileJob {
  FileJob._(this.id, this.operation);

  final int id;
  final FileOperation operation;

  /// 0 to 1, or null while there is nothing to measure against.
  double? fraction;

  /// The name being worked on.
  String current = '';

  /// Asked to stop, and not yet stopped.
  bool cancelling = false;

  void Function()? _cancel;
}

/// What the last operation to finish could not do, kept until dismissed.
class FileJobReport {
  const FileJobReport(this.operation, this.failures);

  final FileOperation operation;
  final List<OperationFailure> failures;

  /// One line for the status bar.
  String get summary {
    final first = failures.first;
    final name = first.path.substring(first.path.lastIndexOf('/') + 1);
    final more = failures.length - 1;
    return '“$name”: ${first.message}'
        '${more > 0 ? ', and $more more' : ''}';
  }
}

/// Runs [operation] somewhere, reporting through [onProgress], and stopping
/// soon after [onCancelReady]'s callback is called.
typedef FileOperationRunner =
    Future<OperationResult> Function(
      FileOperation operation, {
      required void Function(OperationProgress progress) onProgress,
      required void Function(void Function() cancel) onCancelReady,
    });

class FileJobs extends ChangeNotifier {
  FileJobs({FileOperationRunner? runner})
    : _runner = runner ?? runFileOperationInIsolate;

  static final FileJobs instance = FileJobs();

  final FileOperationRunner _runner;
  final List<FileJob> _running = [];
  int _nextId = 1;

  List<FileJob> get running => List.unmodifiable(_running);

  /// What the last finished operation could not do; null when it could do
  /// everything, or once [dismissReport] is called.
  FileJobReport? get report => _report;
  FileJobReport? _report;

  /// Counts the operations that have finished, for a view that shows
  /// something no directory watch covers — the trash — to read again.
  int get finished => _finished;
  int _finished = 0;

  /// Starts [operation] and answers what it came to.
  Future<OperationResult> run(FileOperation operation) async {
    final job = FileJob._(_nextId++, operation);
    _running.add(job);
    notifyListeners();
    OperationResult result;
    try {
      result = await _runner(
        operation,
        onProgress: (progress) {
          job.fraction = progress.fraction;
          job.current = progress.current;
          notifyListeners();
        },
        onCancelReady: (cancel) {
          job._cancel = cancel;
          // Asked to stop before the isolate was there to be told.
          if (job.cancelling) cancel();
        },
      );
    } catch (e) {
      result = OperationResult(
        failures: [
          OperationFailure(
            operation.sources.isEmpty ? '' : operation.sources.first,
            '$e',
          ),
        ],
      );
    }
    _running.remove(job);
    _finished++;
    if (result.failures.isNotEmpty) {
      _report = FileJobReport(operation, result.failures);
    }
    notifyListeners();
    return result;
  }

  /// Asks [job] to stop. It stops at the next file, or the next chunk of a
  /// large one; what it has already done stays done.
  void cancel(FileJob job) {
    if (job.cancelling) return;
    job.cancelling = true;
    job._cancel?.call();
    notifyListeners();
  }

  void dismissReport() {
    if (_report == null) return;
    _report = null;
    notifyListeners();
  }
}

/// [runFileOperation] on an isolate of its own.
Future<OperationResult> runFileOperationInIsolate(
  FileOperation operation, {
  required void Function(OperationProgress progress) onProgress,
  required void Function(void Function() cancel) onCancelReady,
}) async {
  final port = ReceivePort();
  OperationResult? result;
  Object? error;
  try {
    await Isolate.spawn(
      _worker,
      (port.sendPort, operation),
      onError: port.sendPort,
      onExit: port.sendPort,
      debugName: 'moonfile-operation',
    );
    await for (final message in port) {
      if (message is SendPort) {
        onCancelReady(() => message.send(null));
      } else if (message is OperationProgress) {
        onProgress(message);
      } else if (message is OperationResult) {
        result = message;
      } else if (message == null) {
        // The isolate has exited.
        break;
      } else {
        // An uncaught error, as `[description, stack]`.
        error = message is List && message.isNotEmpty ? message.first : message;
      }
    }
  } finally {
    port.close();
  }
  return result ??
      OperationResult(
        failures: [
          OperationFailure(
            operation.sources.isEmpty ? '' : operation.sources.first,
            error == null ? 'The operation stopped unexpectedly' : '$error',
          ),
        ],
      );
}

Future<void> _worker((SendPort, FileOperation) start) async {
  final (out, operation) = start;
  final control = ReceivePort();
  var cancelled = false;
  control.listen((_) => cancelled = true);
  out.send(control.sendPort);
  final result = await runFileOperation(
    operation,
    onProgress: out.send,
    isCancelled: () => cancelled,
  );
  control.close();
  out.send(result);
}
