// Which mounts are worth a card, which one a path is on, and how the page
// spells its figures — the pure half of the Storage page's model.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonmonitor/storage/native.dart';
import 'package:moonmonitor/storage/storage_format.dart';
import 'package:moonmonitor/storage/volumes.dart';

const String _mountInfo = r'''
22 28 0:21 / /proc rw,relatime - proc proc rw
24 28 0:6 / /dev rw,relatime - devtmpfs devtmpfs rw,size=8224964k
28 1 259:2 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p2 rw
30 28 259:1 / /boot/efi rw,relatime - vfat /dev/nvme0n1p1 rw
31 28 0:40 /@home /home rw,relatime shared:2 - btrfs /dev/sda1 rw,subvolid=257
32 28 0:40 /@data /srv/data rw,relatime - btrfs /dev/sda1 rw,subvolid=258
33 28 7:3 / /snap/core22/1122 ro,nodev - squashfs /dev/loop3 ro
34 28 0:55 / /run/user/1000 rw,nosuid - tmpfs tmpfs rw
35 28 8:17 / /run/media/ada/My\040Disk rw,nosuid - exfat /dev/sdb1 rw
36 28 0:60 / /home/ada/.cache/doc rw,nosuid - fuse.portal portal rw
37 28 259:2 /var/lib/thing /mnt/bound rw,relatime - ext4 /dev/nvme0n1p2 rw
this line is not a mount
''';

void main() {
  group('mountinfo', () {
    final mounts = parseMountInfo(_mountInfo);

    test('is parsed a line at a time, a bad line costing that line', () {
      expect(mounts, hasLength(11));
      final root = mounts.firstWhere((m) => m.mountPoint == '/');
      expect(root.device, '259:2');
      expect(root.fsType, 'ext4');
      expect(root.source, '/dev/nvme0n1p2');
      expect(root.root, '/');
    });

    test('a path with a space in it is read back', () {
      expect(
        mounts.map((m) => m.mountPoint),
        contains('/run/media/ada/My Disk'),
      );
    });

    test('keeps real filesystems, each once', () {
      final chosen = storageMounts(mounts).map((m) => m.mountPoint).toList();
      // Not /proc, /dev, the ESP, a snap, a tmpfs, the portal's FUSE — nor
      // the second subvolume of the btrfs disk or the bind mount of the
      // root filesystem, which are disks already on the list.
      expect(chosen, ['/', '/home', '/run/media/ada/My Disk']);
    });

    test('keeps / even where it is made of something else', () {
      final chosen = storageMounts(
        parseMountInfo('1 0 0:30 / / rw - overlay overlay rw\n'),
      );
      expect(chosen.single.mountPoint, '/');
    });

    test('a path is on the mount with the longest point above it', () {
      expect(mountContaining(mounts, '/home/ada/Videos')!.mountPoint, '/home');
      expect(mountContaining(mounts, '/home')!.mountPoint, '/home');
      // Not `/home` for a name that merely begins with it.
      expect(mountContaining(mounts, '/homework')!.mountPoint, '/');
      expect(mountContaining(mounts, '/usr/lib')!.mountPoint, '/');
      expect(
        mountContaining(mounts, '/home/ada/.cache/doc/x')!.fsType,
        'fuse.portal',
      );
    });
  });

  group('volumes', () {
    StorageVolume volume(String point, String device) => StorageVolume(
      mountPoint: point,
      device: device,
      source: '/dev/mapper/cryptroot',
      fsType: 'ext4',
      totalBytes: 1000,
      freeBytes: 250,
      availableBytes: 200,
    );

    test('say what they are called and how full they are', () {
      final root = volume('/', '259:2');
      expect(root.label, 'System');
      expect(root.usedBytes, 750);
      expect(root.usedFraction, 0.75);
      expect(root.sourceName, 'cryptroot');
      expect(volume('/run/media/ada/My Disk', '8:17').label, 'My Disk');
    });

    test('a path finds its volume through the mount it is on', () {
      final volumes = StorageVolumes(
        volumes: [volume('/', '259:2'), volume('/home', '0:40')],
        mounts: parseMountInfo(_mountInfo),
      );
      expect(volumes.containing('/home/ada')!.mountPoint, '/home');
      expect(volumes.containing('/etc')!.mountPoint, '/');
      // On the btrfs disk through its other subvolume: the same volume.
      expect(volumes.containing('/srv/data/x')!.mountPoint, '/home');
      // On a mount that is no volume of ours.
      expect(volumes.containing('/home/ada/.cache/doc/x'), isNull);
    });

    test('are read from this machine without a fork', () {
      final volumes = readStorageVolumes();
      // Whatever this machine is, `/` is on something with a size.
      expect(volumes.mounts, isNotEmpty);
      for (final volume in volumes.volumes) {
        expect(volume.totalBytes, greaterThan(0));
        expect(volume.freeBytes, lessThanOrEqualTo(volume.totalBytes));
        expect(volume.availableBytes, lessThanOrEqualTo(volume.freeBytes));
      }
      expect(readFilesystemSpace('/')!.totalBytes, greaterThan(0));
      expect(readFilesystemSpace('/no/such/place'), isNull);
    });

    test('a missing mountinfo is no volumes, not a throw', () {
      final volumes = readStorageVolumes(mountInfoPath: '/no/such/file');
      expect(volumes.volumes, isEmpty);
    });

    test('a spinning disk is told from its queue, a partition by its '
        'disk\'s', () {
      final sys = Directory.systemTemp.createTempSync('storage-sys');
      addTearDown(() => sys.deleteSync(recursive: true));
      void queue(String path, String value) => File('${sys.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync('$value\n');
      queue('dev/block/8:0/queue/rotational', '1');
      queue('dev/block/259:0/queue/rotational', '0');
      // A partition: a directory under its disk's, with no queue of its own.
      Directory('${sys.path}/devices/sda/sda1').createSync(recursive: true);
      queue('devices/sda/queue/rotational', '1');
      Link(
        '${sys.path}/dev/block/8:1',
      ).createSync('${sys.path}/devices/sda/sda1');

      expect(isRotationalDevice('8:0', sysRoot: sys.path), isTrue);
      expect(isRotationalDevice('259:0', sysRoot: sys.path), isFalse);
      expect(isRotationalDevice('8:1', sysRoot: sys.path), isTrue);
      // btrfs's anonymous device: nothing to read, taken as not.
      expect(isRotationalDevice('0:40', sysRoot: sys.path), isFalse);
    });
  });

  group('figures', () {
    test('counts', () {
      expect(formatCount(0), '0');
      expect(formatCount(999), '999');
      expect(formatCount(1000), '1,000');
      expect(formatCount(1204331), '1,204,331');
      expect(formatCounted(1, 'file'), '1 file');
      expect(formatCounted(2300, 'file'), '2,300 files');
      expect(formatCounted(2, 'match', 'matches'), '2 matches');
    });

    test('shares', () {
      expect(formatShare(0), '0%');
      expect(formatShare(0.004), '<1%');
      expect(formatShare(0.0625), '6.3%');
      expect(formatShare(0.05), '5%');
      expect(formatShare(0.34), '34%');
      expect(formatShare(1), '100%');
      expect(formatShare(double.nan), '0%');
    });

    test('ages', () {
      final now = DateTime(2026, 12, 16, 12);
      expect(formatAge(null, now), '—');
      expect(formatAge(now.subtract(const Duration(hours: 3)), now), 'today');
      expect(formatAge(now.subtract(const Duration(days: 9)), now), '9d');
      expect(formatAge(now.subtract(const Duration(days: 95)), now), '3mo');
      expect(formatAge(now.subtract(const Duration(days: 800)), now), '2y');
    });

    test('scan times and home', () {
      expect(formatScanTime(const Duration(milliseconds: 420)), '0.4 s');
      expect(formatScanTime(const Duration(seconds: 12)), '12 s');
      expect(formatScanTime(const Duration(seconds: 125)), '2 min 5 s');
      expect(abbreviateHome('/home/ada', '/home/ada'), '~');
      expect(abbreviateHome('/home/ada/x', '/home/ada'), '~/x');
      expect(abbreviateHome('/home/adam', '/home/ada'), '/home/adam');
    });
  });
}
