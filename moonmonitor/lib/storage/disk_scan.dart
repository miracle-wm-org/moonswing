// One scan of one directory tree: the coordinator that cuts it into jobs,
// hands them to the workers, and folds what comes back into a [ScanTree].
//
// **How the work is shared.** A job is a few directories and a time slice. A
// worker walks them depth first until the slice is spent, then hands back
// the tree it found *and its stack* — the directories it met and did not get
// to — which go on the queue as work for whoever is free. So one deep
// subtree never pins the scan to one core: the worker holding it sheds the
// rest of it. The slice is long, and a busy worker takes many queued
// directories in one job, so the time goes on the disk and not on messages;
// what keeps a long slice from starving the others is one shared integer
// ([ScanJob.hungerAddress]) that the coordinator raises while a worker
// stands idle with nothing queued, and that every walker reads between
// directories.
//
// The coordinator runs on the isolate that owns the tree — the UI's. What it
// does there per chunk is a handful of block copies and one pass over the
// chunk's nodes; everything that touches the disk is the workers'.
// Flutter-free.

import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';

/// A job's slice. It is also the longest a stopped scan keeps a worker (one
/// huge directory aside), and how often a busy worker's finds reach the
/// screen.
const int kSliceMicros = 50000;

/// The most directories handed over in one job.
const int kMaxJobRoots = 128;

class DiskScan {
  DiskScan({
    required String path,
    required ScanWorkers workers,
    required this.onProgress,
    required this.onFinished,
    this.listedFileFloor = kListedFileFloor,
    this.sliceMicros = kSliceMicros,
  }) : tree = ScanTree(path),
       _workers = workers;

  /// What has been found so far. Complete once [isFinished].
  final ScanTree tree;

  /// Called after each chunk is merged — many times a second; the listener
  /// is expected to pace itself.
  final void Function() onProgress;

  /// Called once, when the scan ends: finished, failed, or stopped.
  final void Function() onFinished;

  final int listedFileFloor;

  /// A job's slice. A test passes 0, which makes every job one directory —
  /// the tree cut as finely as it can be.
  final int sliceMicros;
  final ScanWorkers _workers;

  /// The hint every scan on this isolate shares with its workers. Allocated
  /// once and never freed: a worker finishing its last slice may still read
  /// it after its scan has ended.
  static final Pointer<Int32> _hunger = calloc<Int32>();

  final Stopwatch _watch = Stopwatch();
  final ListQueue<int> _queue = ListQueue();
  final List<int> _idle = [];
  final Map<int, _Flight> _flights = {};
  int _nextJob = 0;
  int _mountId = -1;
  int _device = -1;
  bool _started = false;
  bool _finished = false;
  bool _cancelled = false;
  String? _error;
  Uint8List? _lastPath;

  /// Bytes and file counts per [FileCategory], by index.
  final Float64List categoryBytes = Float64List(kCategoryCount);
  final Int32List categoryFiles = Int32List(kCategoryCount);

  int _entries = 0;

  /// Directory entries looked at so far.
  int get entries => _entries;

  bool get isFinished => _finished;

  /// Whether the scan was stopped before it had read everything. The tree is
  /// what was found until then.
  bool get wasCancelled => _cancelled;

  /// Why the scan could not run, or null.
  String? get error => _error;

  /// How long the scan has run — or ran, once [isFinished].
  Duration get elapsed => _watch.elapsed;

  /// The directory a worker last read, for the progress line.
  String? get currentPath {
    final bytes = _lastPath;
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  void start() {
    if (_started) return;
    _started = true;
    _watch.start();
    _queue.add(ScanTree.root);
    _workers.start(onReady: _onReady, onChunk: _onChunk, onError: _onError);
  }

  /// Stops the scan where it is. Idempotent.
  void cancel() {
    if (_finished) return;
    _cancelled = true;
    _finish();
  }

  void _onReady(int worker) {
    if (_finished) return;
    _idle.add(worker);
    _dispatch();
  }

  void _onError(String message) {
    if (_finished) return;
    _error = message;
    _finish();
  }

  void _onChunk(ScanChunk chunk) {
    if (_finished) return;
    final flight = _flights.remove(chunk.jobId);
    if (flight == null) return;

    // Every job after the first carries these out and back unchanged; the
    // first is where they are learned.
    _mountId = chunk.mountId;
    _device = chunk.device;
    _queue.addAll(tree.merge(chunk, flight.roots));
    for (var i = 0; i < kCategoryCount; i++) {
      categoryBytes[i] += chunk.categoryBytes[i];
      categoryFiles[i] += chunk.categoryFiles[i];
    }
    _entries += chunk.entries;
    if (chunk.lastPath != null) _lastPath = chunk.lastPath;

    _idle.add(flight.worker);
    if (_queue.isEmpty && _flights.isEmpty) {
      if (tree.kindOf(ScanTree.root) == ScanNodeKind.denied) {
        _error = 'This folder could not be read.';
      }
      _finish();
      return;
    }
    _dispatch();
    onProgress();
  }

  void _dispatch() {
    while (_idle.isNotEmpty && _queue.isNotEmpty) {
      final worker = _idle.removeLast();
      // The very first job is the root alone, and it is the one that learns
      // which mount the scan is on: nothing else may go out before it is
      // back.
      final probe = _nextJob == 0;
      // An even share of the queue, so the other workers have theirs.
      final share = probe
          ? 1
          : (_queue.length / _workers.count).ceil().clamp(1, kMaxJobRoots);
      final roots = <int>[];
      for (var i = 0; i < share; i++) {
        roots.add(_queue.removeFirst());
      }
      final job = ScanJob(
        id: _nextJob++,
        rootPaths: [for (final node in roots) tree.pathBytesOf(node)],
        sliceMicros: sliceMicros,
        hungerAddress: _workers.count > 1 ? _hunger.address : 0,
        mountId: _mountId,
        device: _device,
        probeRoot: probe,
        listedFileFloor: listedFileFloor,
      );
      _flights[job.id] = _Flight(worker, roots);
      _workers.submit(worker, job);
      if (probe) break;
    }
    // Workers left with nothing to take are waiting on the leftovers of the
    // ones that are walking.
    _hunger.value = _idle.isNotEmpty && _queue.isEmpty && _flights.isNotEmpty
        ? 1
        : 0;
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _watch.stop();
    _hunger.value = 0;
    _workers.stop();
    _flights.clear();
    _queue.clear();
    onFinished();
  }
}

class _Flight {
  const _Flight(this.worker, this.roots);

  final int worker;
  final List<int> roots;
}
