// Scans a directory with the Storage page's scanner and prints what it
// found — the way to time the scan, and to hold it against `du`, without a
// window:
//
//   dart run tool/storage_scan.dart ~            # every core
//   dart run tool/storage_scan.dart / --workers=1
//   du -sx --block-size=1 ~                      # the figure to compare

import 'dart:async';
import 'dart:io';

import 'package:moonmonitor/storage/disk_scan.dart';
import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/scan_tree.dart';
import 'package:moonmonitor/storage/scan_workers.dart';
import 'package:moonmonitor/storage/volumes.dart';
import 'package:moonmonitor/system/format.dart';

Future<void> main(List<String> arguments) async {
  var path = Platform.environment['HOME'] ?? '/';
  int? workers;
  for (final argument in arguments) {
    if (argument.startsWith('--workers=')) {
      workers = int.tryParse(argument.substring(10));
    } else {
      path = argument;
    }
  }

  for (final volume in readStorageVolumes().volumes) {
    stdout.writeln(
      '${volume.mountPoint}  ${volume.fsType}  ${volume.sourceName}  '
      '${formatBytes(volume.usedBytes)} of ${formatBytes(volume.totalBytes)}'
      '${volume.rotational ? '  (spinning)' : ''}',
    );
  }

  final done = Completer<void>();
  final scan = DiskScan(
    path: path,
    workers: IsolateScanWorkers(count: workers),
    onProgress: () {},
    onFinished: done.complete,
  );
  scan.start();
  await done.future;

  final tree = scan.tree;
  if (scan.error != null) {
    stderr.writeln(scan.error);
    exitCode = 1;
    return;
  }
  stdout
    ..writeln()
    ..writeln(
      '$path: ${tree.bytesOf(ScanTree.root).round()} bytes '
      '(${formatBytes(tree.bytesOf(ScanTree.root).round())}) in '
      '${tree.filesOf(ScanTree.root)} files, ${tree.directoryCount} folders',
    )
    ..writeln(
      '${scan.entries} entries in ${scan.elapsed.inMilliseconds} ms '
      '(${(scan.entries / (scan.elapsed.inMicroseconds / 1e6)).round()}/s), '
      '${tree.nodeCount} nodes kept, ${tree.deniedCount} unreadable, '
      '${tree.mountCount} other filesystems',
    )
    ..writeln();
  for (final child in tree.childrenOf(ScanTree.root).take(12)) {
    stdout.writeln(
      '${formatBytes(tree.bytesOf(child).round()).padLeft(8)}  '
      '${tree.nameOf(child)}',
    );
  }
  stdout.writeln();
  for (final category in FileCategory.values) {
    stdout.writeln(
      '${formatBytes(scan.categoryBytes[category.index].round()).padLeft(8)}  '
      '${category.label} (${scan.categoryFiles[category.index]})',
    );
  }
}
