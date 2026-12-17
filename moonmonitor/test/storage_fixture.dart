import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:moonmonitor/storage/disk_scan.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';

/// A directory tree on disk for the scanner's tests, made under a temporary
/// directory and removed with it.
///
/// ```
/// root/
///   media/        film.mkv (600K)  photo.JPG (200K)  notes.txt (small)
///   projects/
///     app/        main.dart (small)  build.zip (300K)
///     empty/
///   links/        one.bin + two.bin (two names, one 256K file)
///                 solo.bin (256K, one name)   elsewhere -> ../media
///   .hidden (small)
/// ```
class StorageFixture {
  StorageFixture()
    : root = Directory.systemTemp.createTempSync('storage-scan') {
    _write('media/film.mkv', 600 * 1024);
    _write('media/photo.JPG', 200 * 1024);
    _write('media/notes.txt', 12);
    _write('projects/app/main.dart', 40);
    _write('projects/app/build.zip', 300 * 1024);
    Directory('$path/projects/empty').createSync(recursive: true);
    _write('links/one.bin', 256 * 1024);
    Link('$path/links/two.bin');
    final linked = Process.runSync('ln', [
      '$path/links/one.bin',
      '$path/links/two.bin',
    ]);
    hasHardLink = linked.exitCode == 0;
    _write('links/solo.bin', 256 * 1024);
    Link('$path/links/elsewhere').createSync('../media');
    _write('.hidden', 5);
  }

  final Directory root;
  late final bool hasHardLink;

  String get path => root.path;

  void _write(String relative, int bytes) {
    final file = File('$path/$relative')..createSync(recursive: true);
    // Not zeros all through: a filesystem that stores holes would give the
    // file no blocks.
    final data = Uint8List(bytes);
    for (var i = 0; i < bytes; i += 512) {
      data[i] = (i >> 9) & 0xFF | 1;
    }
    file.writeAsBytesSync(data, flush: true);
  }

  void dispose() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}

/// Scans [path] to its end and answers the scan.
Future<DiskScan> scanToEnd(
  String path, {
  ScanWorkers? workers,
  int sliceMicros = kSliceMicros,
}) {
  final done = Completer<DiskScan>();
  late final DiskScan scan;
  scan = DiskScan(
    path: path,
    workers: workers ?? InlineScanWorkers(),
    sliceMicros: sliceMicros,
    onProgress: () {},
    onFinished: () => done.complete(scan),
  );
  scan.start();
  return done.future;
}

/// The node at [relative] under the scan's root, or -1.
int nodeAt(ScanTree tree, String relative) {
  var node = ScanTree.root;
  for (final part in relative.split('/')) {
    final next = tree
        .childrenOf(node)
        .where((child) => tree.nameOf(child) == part);
    if (next.isEmpty) return -1;
    node = next.first;
  }
  return node;
}

/// Every node's path and bytes: what two scans of one tree must agree on,
/// however the work was cut up.
Map<String, double> sizesByPath(ScanTree tree) => {
  for (var node = 0; node < tree.nodeCount; node++)
    tree.pathOf(node): tree.bytesOf(node),
};
