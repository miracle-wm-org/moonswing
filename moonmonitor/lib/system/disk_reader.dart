import 'dart:io';

import 'package:moonswing_host/standalone.dart' show hostEnvironment;

import 'package:moonmonitor/system/models.dart';

/// Filesystem usage, via `df`.
///
/// Shelling out costs a fork, which is why this runs on its own slow cadence —
/// disk usage moves on the scale of minutes. The Storage page does call
/// `statvfs` through `dart:ffi` instead (`lib/storage/volumes.dart`): it wants
/// its cards the moment it opens, reads them once rather than on a poll, and
/// guards the struct layout by ABI. This one stays `df` because the store
/// that polls it is the shell's too, and its tests feed it `df`'s output.
class DiskReader {
  DiskReader({
    Future<ProcessResult> Function(String, List<String>)? runner,
  }) : _run = runner ?? _runOnHost;

  final Future<ProcessResult> Function(String, List<String>) _run;

  /// Real filesystems only. Every desktop has a dozen pseudo-filesystems
  /// (tmpfs, /snap loops, overlay mounts) that are noise in a usage list.
  static const _excludedTypes = [
    'tmpfs',
    'devtmpfs',
    'squashfs',
    'overlay',
    'efivarfs',
  ];

  Future<List<DiskUsage>> read() async {
    try {
      final result = await _run('df', [
        '-B1', // bytes, so we don't have to guess at df's block size
        '-P', // POSIX output: one line per filesystem, never wrapped
        for (final type in _excludedTypes) ...['-x', type],
      ]);
      if (result.exitCode != 0) return const [];
      return parseDfOutput(result.stdout.toString());
    } catch (_) {
      // No df (a minimal container, say). Disks simply aren't shown.
      return const [];
    }
  }
}

/// `df` is the host's, so it is run with the host's environment rather than
/// the snap's — see `hostEnvironment` (and the shell's `host_process.dart`).
Future<ProcessResult> _runOnHost(String executable, List<String> arguments) =>
    Process.run(
      executable,
      arguments,
      environment: hostEnvironment(Platform.environment),
      includeParentEnvironment: false,
    );

/// Parses POSIX `df -B1 -P` output.
///
/// Columns: filesystem, 1-blocks, used, available, capacity, mount point. The
/// mount point is last and may contain spaces, so it is taken as the remainder of
/// the line rather than as a field.
List<DiskUsage> parseDfOutput(String stdout) {
  final lines = stdout.split('\n');
  final disks = <DiskUsage>[];

  for (final line in lines.skip(1)) {
    if (line.trim().isEmpty) continue;
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 6) continue;

    final total = int.tryParse(parts[1]);
    final used = int.tryParse(parts[2]);
    if (total == null || used == null || total <= 0) continue;

    final mount = parts.sublist(5).join(' ');
    disks.add(DiskUsage(
      mountPoint: mount,
      totalBytes: total,
      usedBytes: used,
    ));
  }

  disks.sort((a, b) => a.mountPoint.compareTo(b.mountPoint));
  return disks;
}
