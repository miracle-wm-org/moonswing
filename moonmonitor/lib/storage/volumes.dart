// The filesystems worth showing: what is mounted, from `mountinfo`, and how
// full each is, from `statvfs`.
//
// No `df`: nothing is forked, so the cards are on screen in the time it
// takes to read one file and make one call per filesystem. The parsing and
// the choosing are pure; only [readStorageVolumes] touches the machine.
// Flutter-free.

import 'dart:io';

import 'package:moonmonitor/storage/native.dart';

/// One line of `/proc/self/mountinfo`.
class MountEntry {
  const MountEntry({
    required this.mountPoint,
    required this.root,
    required this.device,
    required this.fsType,
    required this.source,
  });

  final String mountPoint;

  /// The directory of the filesystem that is mounted here: `/` for a whole
  /// one, a subvolume or a bound directory otherwise.
  final String root;

  /// `major:minor`.
  final String device;
  final String fsType;
  final String source;
}

/// Parses `mountinfo`. A line that does not parse costs that line.
List<MountEntry> parseMountInfo(String text) {
  final mounts = <MountEntry>[];
  for (final line in text.split('\n')) {
    // id parent major:minor root mountpoint options [optional…] - type
    // source superoptions
    final separator = line.indexOf(' - ');
    if (separator < 0) continue;
    final before = line.substring(0, separator).split(' ');
    final after = line.substring(separator + 3).split(' ');
    if (before.length < 5 || after.length < 2) continue;
    mounts.add(
      MountEntry(
        device: before[2],
        root: _unescape(before[3]),
        mountPoint: _unescape(before[4]),
        fsType: after[0],
        source: _unescape(after[1]),
      ),
    );
  }
  return mounts;
}

/// `mountinfo` writes a space, tab, newline or backslash in a path as a
/// backslash and three octal digits.
String _unescape(String field) {
  if (!field.contains(r'\')) return field;
  return field.replaceAllMapped(
    RegExp(r'\\([0-7]{3})'),
    (match) => String.fromCharCode(int.parse(match[1]!, radix: 8)),
  );
}

/// Filesystems that hold no files of the user's: the kernel's own, images
/// mounted read-only by a package manager, and the desktop's FUSE plumbing.
const Set<String> _pseudoFilesystems = {
  'autofs',
  'binfmt_misc',
  'bpf',
  'cgroup',
  'cgroup2',
  'configfs',
  'debugfs',
  'devpts',
  'devtmpfs',
  'efivarfs',
  'fuse.dbus',
  'fuse.gvfsd-fuse',
  'fuse.lxcfs',
  'fuse.portal',
  'fuse.snapfuse',
  'fusectl',
  'hugetlbfs',
  'mqueue',
  'nfsd',
  'nsfs',
  'overlay',
  'proc',
  'pstore',
  'ramfs',
  'rpc_pipefs',
  'securityfs',
  'selinuxfs',
  'squashfs',
  'sysfs',
  'tmpfs',
  'tracefs',
};

/// Mount points that are machinery rather than storage: boot partitions, and
/// the trees where container and package runtimes mount their images.
bool _isPlumbing(String mountPoint) =>
    mountPoint == '/boot' ||
    mountPoint == '/efi' ||
    mountPoint.startsWith('/boot/') ||
    mountPoint.startsWith('/snap/') ||
    mountPoint.startsWith('/var/lib/docker/') ||
    mountPoint.startsWith('/var/lib/containers/') ||
    mountPoint.startsWith('/var/snap/') ||
    mountPoint.startsWith('/sys/') ||
    mountPoint.startsWith('/proc/') ||
    mountPoint.startsWith('/dev/') ||
    (mountPoint.startsWith('/run/') &&
        !mountPoint.startsWith('/run/media/') &&
        !mountPoint.startsWith('/run/mount/'));

/// The mounts worth a card, shortest mount point first: real filesystems,
/// each once however many places it is mounted (a btrfs filesystem's
/// subvolumes, a bind mount) — and `/` whatever it is made of, since a
/// machine whose root is an overlay still has a disk filling up.
List<MountEntry> storageMounts(List<MountEntry> mounts) {
  final sorted = [...mounts]
    ..sort((a, b) {
      final order = a.mountPoint.length.compareTo(b.mountPoint.length);
      return order != 0 ? order : a.mountPoint.compareTo(b.mountPoint);
    });
  final seenDevices = <String>{};
  final seenSources = <String>{};
  final chosen = <MountEntry>[];
  for (final mount in sorted) {
    final isRoot = mount.mountPoint == '/';
    if (!isRoot) {
      if (_pseudoFilesystems.contains(mount.fsType)) continue;
      if (_isPlumbing(mount.mountPoint)) continue;
    }
    if (!seenDevices.add(mount.device)) continue;
    if (mount.source.startsWith('/') && !seenSources.add(mount.source)) {
      continue;
    }
    chosen.add(mount);
  }
  return chosen;
}

/// The mount [path] is on: the one with the longest mount point above it.
MountEntry? mountContaining(List<MountEntry> mounts, String path) {
  MountEntry? best;
  for (final mount in mounts) {
    final point = mount.mountPoint;
    final above =
        point == '/' ||
        path == point ||
        (path.startsWith(point) && path.codeUnitAt(point.length) == 0x2F);
    if (!above) continue;
    // Later lines win a tie: a mount over a mount is the one that is seen.
    if (best == null || point.length >= best.mountPoint.length) best = mount;
  }
  return best;
}

/// A mounted filesystem and how full it is.
class StorageVolume {
  const StorageVolume({
    required this.mountPoint,
    required this.device,
    required this.source,
    required this.fsType,
    required this.totalBytes,
    required this.freeBytes,
    required this.availableBytes,
    this.rotational = false,
  });

  final String mountPoint;

  /// `major:minor`, which is what says two mounts are one filesystem.
  final String device;
  final String source;
  final String fsType;
  final int totalBytes;

  /// Unused, including what is reserved for root.
  final int freeBytes;

  /// What an ordinary user can still write.
  final int availableBytes;

  /// Whether this is a spinning disk — where reading in parallel is slower
  /// than reading in order, so a scan of it uses one worker.
  final bool rotational;

  int get usedBytes => totalBytes - freeBytes;

  double get usedFraction => totalBytes > 0 ? usedBytes / totalBytes : 0;

  /// What a card calls it: the last part of where it is mounted.
  String get label {
    if (mountPoint == '/') return 'System';
    final slash = mountPoint.lastIndexOf('/');
    return slash < 0 ? mountPoint : mountPoint.substring(slash + 1);
  }

  /// The device's short name: `nvme0n1p2` for `/dev/nvme0n1p2`.
  String get sourceName {
    if (!source.startsWith('/dev/')) return source;
    final name = source.substring(5);
    return name.startsWith('mapper/') ? name.substring(7) : name;
  }

  @override
  bool operator ==(Object other) =>
      other is StorageVolume &&
      other.mountPoint == mountPoint &&
      other.device == device &&
      other.source == source &&
      other.fsType == fsType &&
      other.totalBytes == totalBytes &&
      other.freeBytes == freeBytes &&
      other.availableBytes == availableBytes &&
      other.rotational == rotational;

  @override
  int get hashCode => Object.hash(
    mountPoint,
    device,
    source,
    fsType,
    totalBytes,
    freeBytes,
    availableBytes,
    rotational,
  );
}

/// The machine's volumes, and which of them a path is on.
class StorageVolumes {
  const StorageVolumes({required this.volumes, required this.mounts});

  static const StorageVolumes empty = StorageVolumes(volumes: [], mounts: []);

  /// The filesystems worth a card.
  final List<StorageVolume> volumes;

  /// Every mount, for [containing].
  final List<MountEntry> mounts;

  /// The volume [path] is stored on, or null where that is none of
  /// [volumes].
  StorageVolume? containing(String path) {
    final mount = mountContaining(mounts, path);
    if (mount == null) return null;
    for (final volume in volumes) {
      if (volume.device == mount.device) return volume;
    }
    return null;
  }
}

/// Reads the volumes. Synchronous and quick on local disks, but `statvfs`
/// against a network mount that has gone away blocks — call it off the UI
/// isolate.
StorageVolumes readStorageVolumes({
  String mountInfoPath = '/proc/self/mountinfo',
  String sysRoot = '/sys',
}) {
  final List<MountEntry> mounts;
  try {
    mounts = parseMountInfo(File(mountInfoPath).readAsStringSync());
  } on FileSystemException {
    return StorageVolumes.empty;
  }
  final volumes = <StorageVolume>[];
  for (final mount in storageMounts(mounts)) {
    final space = readFilesystemSpace(mount.mountPoint);
    if (space == null) continue;
    volumes.add(
      StorageVolume(
        mountPoint: mount.mountPoint,
        device: mount.device,
        source: mount.source,
        fsType: mount.fsType,
        totalBytes: space.totalBytes,
        freeBytes: space.freeBytes,
        availableBytes: space.availableBytes,
        rotational:
            !_isVirtualDisk(mount.source) &&
            isRotationalDevice(mount.device, sysRoot: sysRoot),
      ),
    );
  }
  return StorageVolumes(volumes: volumes, mounts: mounts);
}

/// A virtual machine's disk says it spins whatever is behind it, so its word
/// is not taken.
bool _isVirtualDisk(String source) =>
    source.startsWith('/dev/vd') || source.startsWith('/dev/xvd');

/// Whether block device [device] (`major:minor`) is a spinning disk. A
/// partition has no queue of its own, so its disk's is read; a filesystem
/// with no block device behind it (btrfs's anonymous device, a network
/// mount) is taken as not.
bool isRotationalDevice(String device, {String sysRoot = '/sys'}) {
  for (final path in [
    '$sysRoot/dev/block/$device/queue/rotational',
    '$sysRoot/dev/block/$device/../queue/rotational',
  ]) {
    try {
      return File(path).readAsStringSync().trim() == '1';
    } on FileSystemException {
      continue;
    }
  }
  return false;
}
