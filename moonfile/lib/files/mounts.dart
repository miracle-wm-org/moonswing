// What is mounted, from `/proc/self/mountinfo`. Flutter-free.

import 'dart:io';

import 'package:moonfile/files/paths.dart';

/// One mounted filesystem.
class Mount {
  const Mount({required this.point, required this.type, required this.source});

  /// Where it is mounted.
  final String point;

  /// Its filesystem type: `ext4`, `vfat`, `tmpfs`.
  final String type;

  /// What is mounted: a device node, or the filesystem's own name.
  final String source;
}

/// Parses mountinfo's [lines]. A line that will not parse costs that line.
List<Mount> parseMountInfo(Iterable<String> lines) {
  final mounts = <Mount>[];
  for (final line in lines) {
    // `36 35 98:0 /mnt1 /mnt2 rw,noatime master:1 - ext3 /dev/root rw`: the
    // optional fields end at a lone hyphen, and what follows is the type and
    // the source.
    final separator = line.indexOf(' - ');
    if (separator < 0) continue;
    final before = line.substring(0, separator).split(' ');
    final after = line.substring(separator + 3).split(' ');
    if (before.length < 5 || after.length < 2) continue;
    mounts.add(
      Mount(
        point: _unescape(before[4]),
        type: after[0],
        source: _unescape(after[1]),
      ),
    );
  }
  return mounts;
}

/// The kernel writes a space, tab, newline or backslash in a path as a
/// backslash and three octal digits.
String _unescape(String field) => field.replaceAllMapped(
  RegExp(r'\\([0-7]{3})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
);

/// What is mounted now; nothing where `/proc` cannot be read.
List<Mount> readMounts({String path = '/proc/self/mountinfo'}) {
  try {
    return parseMountInfo(File(path).readAsLinesSync());
  } on FileSystemException {
    return const [];
  } on FormatException {
    return const [];
  }
}

/// The mount [path] is on: the longest mount point it is within.
String mountPointOf(String path, List<Mount> mounts) {
  var best = '/';
  for (final mount in mounts) {
    if (mount.point.length > best.length && isWithin(path, mount.point)) {
      best = mount.point;
    }
  }
  return best;
}

/// The mounts a person put there — a USB stick, a second disk, a network
/// share — as opposed to the system's own: anything under `/media`,
/// `/run/media` or `/mnt`.
List<Mount> userVolumes(List<Mount> mounts) {
  final seen = <String>{};
  return [
    for (final mount in mounts)
      if ((mount.point.startsWith('/media/') ||
              mount.point.startsWith('/run/media/') ||
              mount.point.startsWith('/mnt/') ||
              mount.point == '/mnt') &&
          seen.add(mount.point))
        mount,
  ];
}
