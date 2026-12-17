// The handful of libc calls the disk scan is made of, bound directly.
//
// `dart:io` walks a directory through a `FileSystemEntity` per entry and a
// `stat` by absolute path per file: a string built, encoded and resolved from
// the root for every one of a million files. Here a directory is read with
// `getdents64` into one buffer, and each entry is `statx`ed by its name
// *relative to the open directory*, the name's bytes never leaving the
// kernel's own buffer. Nothing is allocated per entry.
//
// **Why these structs are safe to read by offset.** `struct statx` and
// `struct linux_dirent64` are kernel ABI with one layout on every
// architecture — that is what `statx` was introduced for — unlike
// `struct stat`, whose layout moves with the architecture and the libc.
// `struct statvfs` is read only on an LP64 ABI, where every field is eight
// bytes on glibc and musl alike; elsewhere the volume's sizes are simply not
// known.
//
// **Why none of these are leaf calls.** A leaf call keeps the thread out of
// the VM's safepoint protocol, so a garbage collection anywhere in the
// isolate group — the UI isolate's included — waits for it to return. These
// read a disk: one cold `getdents64` is milliseconds, one against a hung
// network mount is forever. An ordinary call costs a few dozen nanoseconds
// more on a syscall that costs a microsecond.
//
// Flutter-free: the scan runs on worker isolates, and under plain `dart`.

import 'dart:ffi';

import 'package:ffi/ffi.dart';

// --- open(2) / openat(2) flags, the generic values every 64-bit Linux
// architecture Flutter targets (x86-64, arm64, riscv64) shares.

const int kAtFdCwd = -100;
const int kORdOnly = 0;
const int kONonBlock = 0x800;
const int kOCloExec = 0x80000;

/// `O_DIRECTORY` and `O_NOFOLLOW`: the two open flags that are *not* the same
/// number everywhere — arm64 swaps them with `O_DIRECT`/`O_LARGEFILE`.
final int kODirectory = _isArm ? 0x4000 : 0x10000;
final int kONoFollow = _isArm ? 0x8000 : 0x20000;

final bool _isArm = switch (Abi.current()) {
  Abi.linuxArm64 || Abi.linuxArm => true,
  _ => false,
};

// --- statx(2)

const int kAtSymlinkNoFollow = 0x100;
const int kAtNoAutomount = 0x800;
const int kAtEmptyPath = 0x1000;

/// Take what the filesystem has cached rather than asking a server for it.
const int kAtStatxDontSync = 0x4000;

const int kStatxType = 0x1;
const int kStatxMode = 0x2;
const int kStatxNlink = 0x4;
const int kStatxMtime = 0x40;
const int kStatxSize = 0x200;
const int kStatxBlocks = 0x400;

/// The mount an inode is reached through (Linux 5.8). Unlike `st_dev` it does
/// not change at a btrfs subvolume, only at a real mount point — which is the
/// boundary a scan stops at.
const int kStatxMntId = 0x1000;

/// What the walk asks of every entry.
const int kScanStatxMask =
    kStatxType |
    kStatxNlink |
    kStatxMtime |
    kStatxSize |
    kStatxBlocks |
    kStatxMntId;

/// `sizeof(struct statx)`.
const int kStatxSizeOf = 256;

// Field offsets in `struct statx`.
const int kStxMask = 0;
const int kStxNlink = 16;
const int kStxMode = 28;
const int kStxSize = 40;
const int kStxBlocks = 48;
const int kStxMtimeSec = 112;
const int kStxDevMajor = 136;
const int kStxDevMinor = 140;
const int kStxMntId = 144;

// `st_mode` file types.
const int kSIfMt = 0xF000;
const int kSIfDir = 0x4000;
const int kSIfReg = 0x8000;

// --- struct linux_dirent64: u64 d_ino, s64 d_off, u16 d_reclen, u8 d_type,
// then the NUL-terminated name.

const int kDirentReclen = 16;
const int kDirentType = 18;
const int kDirentName = 19;

const int kDtDir = 4;

// Paths and buffers are passed as addresses, declared `IntPtr`: the same
// register as a pointer in every ABI here, with no `Pointer` object made per
// call — the name `statx` is given lies inside the directory buffer, at a
// different offset for each of a million files.
typedef _OpenAtC =
    Int32 Function(Int32 dirfd, IntPtr path, Int32 flags, VarArgs<(Int32,)>);
typedef OpenAtDart = int Function(int dirfd, int path, int flags, int mode);
typedef _CloseC = Int32 Function(Int32 fd);
typedef CloseDart = int Function(int fd);
typedef _GetdentsC = IntPtr Function(Int32 fd, IntPtr buffer, Size length);
typedef GetdentsDart = int Function(int fd, int buffer, int length);
typedef _SyscallGetdentsC =
    Long Function(Long number, VarArgs<(Int32, IntPtr, Size)>);
typedef _SyscallGetdentsDart =
    int Function(int number, int fd, int buffer, int length);
typedef _StatxC =
    Int32 Function(
      Int32 dirfd,
      IntPtr path,
      Int32 flags,
      Uint32 mask,
      IntPtr buffer,
    );
typedef StatxDart =
    int Function(int dirfd, int path, int flags, int mask, int buffer);
typedef _StatvfsC = Int32 Function(Pointer<Utf8> path, Pointer<Uint8> buffer);
typedef _StatvfsDart = int Function(Pointer<Utf8> path, Pointer<Uint8> buffer);

/// The libc calls a scan makes. Throws [ArgumentError] from the constructor
/// where the C library has no `statx` (glibc before 2.28) — the caller
/// reports that as a scan that cannot run, never a crash.
class ScanLibc {
  ScanLibc() : this._(DynamicLibrary.process());

  ScanLibc._(DynamicLibrary libc)
    : openat = libc.lookupFunction<_OpenAtC, OpenAtDart>('openat'),
      close = libc.lookupFunction<_CloseC, CloseDart>('close'),
      statx = libc.lookupFunction<_StatxC, StatxDart>('statx'),
      getdents = _bindGetdents(libc);

  final OpenAtDart openat;
  final CloseDart close;
  final StatxDart statx;

  /// `getdents64(fd, buffer, length)`: the bytes read, 0 at the end of the
  /// directory, negative on failure.
  final GetdentsDart getdents;

  /// glibc has had a `getdents64` wrapper only since 2.30; before it the call
  /// is made by number.
  static GetdentsDart _bindGetdents(DynamicLibrary libc) {
    if (libc.providesSymbol('getdents64')) {
      return libc.lookupFunction<_GetdentsC, GetdentsDart>('getdents64');
    }
    final number = switch (Abi.current()) {
      Abi.linuxX64 => 217,
      Abi.linuxArm64 || Abi.linuxRiscv64 => 61,
      _ => throw ArgumentError('no getdents64 on this C library'),
    };
    final syscall = libc
        .lookupFunction<_SyscallGetdentsC, _SyscallGetdentsDart>('syscall');
    return (fd, buffer, length) => syscall(number, fd, buffer, length);
  }
}

/// A filesystem's size, as `statvfs` reports it.
class FilesystemSpace {
  const FilesystemSpace({
    required this.totalBytes,
    required this.freeBytes,
    required this.availableBytes,
  });

  final int totalBytes;

  /// Free blocks, including the ones reserved for root.
  final int freeBytes;

  /// What an ordinary user can still write.
  final int availableBytes;
}

_StatvfsDart? _statvfs;
bool _statvfsLooked = false;

/// The size of the filesystem [path] is on, or null where it cannot be read:
/// the path is gone, or this is not an LP64 ABI (see the note at the top).
FilesystemSpace? readFilesystemSpace(String path) {
  if (sizeOf<IntPtr>() != 8) return null;
  if (!_statvfsLooked) {
    _statvfsLooked = true;
    try {
      _statvfs = DynamicLibrary.process()
          .lookupFunction<_StatvfsC, _StatvfsDart>('statvfs');
    } on ArgumentError {
      _statvfs = null;
    }
  }
  final statvfs = _statvfs;
  if (statvfs == null) return null;

  // 112 bytes on LP64; the slack is for a libc that grows it.
  final buffer = calloc<Uint8>(256);
  final native = path.toNativeUtf8();
  try {
    if (statvfs(native, buffer) != 0) return null;
    final fields = buffer.cast<Uint64>();
    // unsigned long f_bsize, f_frsize; then f_blocks, f_bfree, f_bavail.
    final fragment = fields[1] != 0 ? fields[1] : fields[0];
    final total = fields[2] * fragment;
    if (total <= 0) return null;
    return FilesystemSpace(
      totalBytes: total,
      freeBytes: fields[3] * fragment,
      availableBytes: fields[4] * fragment,
    );
  } finally {
    calloc.free(native);
    calloc.free(buffer);
  }
}
