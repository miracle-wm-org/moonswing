// The Storage page's state: the volumes, and the one scan there is at a
// time.
//
// Nothing here polls. The volumes are read when the page opens and after a
// scan; a scan runs because the user asked for one (opening the page asks
// for the home folder's) and stops on its own. While one runs, listeners are
// told at most a few times a second however fast chunks arrive — every
// notification is a relayout of the chart.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'package:moonmonitor/storage/disk_scan.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';
import 'package:moonmonitor/storage/volumes.dart';

/// Where a scan stands.
enum StoragePhase {
  /// Nothing has been scanned.
  idle,
  scanning,

  /// Read to the end.
  done,

  /// Stopped by the user: the tree is what was found until then.
  stopped,

  /// Could not run; [StorageStore.error] says why.
  failed,
}

class StorageStore extends ChangeNotifier {
  StorageStore({
    String? home,
    Future<StorageVolumes> Function()? readVolumes,
    ScanWorkers Function(int count)? workers,
    this.progressInterval = const Duration(milliseconds: 150),
  }) : home = home ?? Platform.environment['HOME'] ?? '/',
       _readVolumes = readVolumes ?? _readVolumesOffIsolate,
       _makeWorkers = workers ?? ((count) => IsolateScanWorkers(count: count));

  /// The process-wide store: Moonmonitor's.
  static final StorageStore instance = StorageStore();

  /// The user's home folder — the scan the page opens on.
  final String home;

  /// The least time between two notifications while a scan runs.
  final Duration progressInterval;

  final Future<StorageVolumes> Function() _readVolumes;
  final ScanWorkers Function(int count) _makeWorkers;

  StorageVolumes _volumes = StorageVolumes.empty;
  bool _volumesLoaded = false;
  bool _readingVolumes = false;
  DiskScan? _scan;
  Timer? _progressTimer;
  int _revision = 0;
  bool _opened = false;
  bool _disposed = false;

  /// The mounted filesystems. Empty until first read ([volumesLoaded]).
  StorageVolumes get volumes => _volumes;
  bool get volumesLoaded => _volumesLoaded;

  /// The scan in hand — running, or the last one's result — or null.
  DiskScan? get scan => _scan;

  /// What [scan] has found, or null.
  ScanTree? get tree => _scan?.tree;

  /// The directory [scan] is of, or null.
  String? get scannedPath => _scan?.tree.rootPath;

  /// Changes whenever [tree] has, as far as listeners have been told: what a
  /// view keys anything it computed from the tree on.
  int get revision => _revision;

  StoragePhase get phase {
    final scan = _scan;
    if (scan == null) return StoragePhase.idle;
    if (!scan.isFinished) return StoragePhase.scanning;
    if (scan.error != null) return StoragePhase.failed;
    return scan.wasCancelled ? StoragePhase.stopped : StoragePhase.done;
  }

  String? get error => _scan?.error;

  /// The volume the scanned directory is stored on, or null.
  StorageVolume? get scannedVolume {
    final path = scannedPath;
    return path == null ? null : _volumes.containing(path);
  }

  /// The page is on screen for the first time: read the volumes, and scan
  /// the home folder unless something was scanned already. Safe to call from
  /// `initState` — nothing is notified before the caller returns.
  void open() {
    if (_opened) return;
    _opened = true;
    unawaited(refreshVolumes());
    scheduleMicrotask(() {
      if (!_disposed && _scan == null) scanPath(home);
    });
  }

  /// Reads the volumes again. One read at a time; a failure keeps the last
  /// answer.
  Future<void> refreshVolumes() async {
    if (_readingVolumes) return;
    _readingVolumes = true;
    try {
      final volumes = await _readVolumes();
      if (_disposed) return;
      final changed =
          !_volumesLoaded || !listEquals(volumes.volumes, _volumes.volumes);
      _volumes = volumes;
      _volumesLoaded = true;
      if (changed) notifyListeners();
    } catch (_) {
      if (_disposed) return;
      if (!_volumesLoaded) {
        _volumesLoaded = true;
        notifyListeners();
      }
    } finally {
      _readingVolumes = false;
    }
  }

  /// Scans [path], in place of whatever was scanned or scanning.
  void scanPath(String path) {
    _scan?.cancel();
    _progressTimer?.cancel();
    _progressTimer = null;

    // A spinning disk reads fastest in order: seeking between four walks is
    // slower than one.
    final rotational = _volumes.containing(path)?.rotational ?? false;
    late final DiskScan scan;
    scan = DiskScan(
      path: path,
      workers: _makeWorkers(rotational ? 1 : defaultScanWorkerCount()),
      onProgress: _onProgress,
      onFinished: () => _onFinished(scan),
    );
    _scan = scan;
    _revision++;
    notifyListeners();
    scan.start();
  }

  /// Scans what was scanned last, again.
  void rescan() {
    final path = scannedPath;
    if (path != null) scanPath(path);
  }

  /// Stops the running scan, keeping what it found.
  void stop() => _scan?.cancel();

  void _onProgress() {
    _progressTimer ??= Timer(progressInterval, () {
      _progressTimer = null;
      if (_disposed) return;
      _revision++;
      notifyListeners();
    });
  }

  void _onFinished(DiskScan scan) {
    // A scan replaced by another reports its end too.
    if (_disposed || !identical(scan, _scan)) return;
    _progressTimer?.cancel();
    _progressTimer = null;
    _revision++;
    notifyListeners();
    // What is free has moved since the cards were drawn, if the scan took
    // long — and a scan is the moment somebody is looking.
    unawaited(refreshVolumes());
  }

  @override
  void dispose() {
    _disposed = true;
    _progressTimer?.cancel();
    _scan?.cancel();
    super.dispose();
  }
}

Future<StorageVolumes> _readVolumesOffIsolate() =>
    Isolate.run(readStorageVolumes);
