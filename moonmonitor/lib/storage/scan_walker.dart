// The walk a worker runs: directories read with `getdents64`, every entry
// `statx`ed relative to its open directory, the result written straight into
// the typed arrays a chunk is made of.
//
// Per file that is one syscall and no allocation — no path string, no
// `FileSystemEntity`, no `FileStat`. Per directory it is an open, a close,
// and as many `getdents64` calls as fill a 128 KiB buffer.
//
// Flutter-free, and synchronous: one walker belongs to one isolate.

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:moonmonitor/storage/file_category.dart';
import 'package:moonmonitor/storage/native.dart';
import 'package:moonmonitor/storage/scan_protocol.dart';

/// Walks the directories a [ScanJob] names. Owns native buffers: [dispose]
/// frees them.
class ScanWalker {
  /// Throws [ArgumentError] where the C library lacks a call the walk needs.
  ScanWalker() : _libc = ScanLibc() {
    _dirents = calloc<Uint8>(_direntCapacity);
    _statx = calloc<Uint8>(kStatxSizeOf);
    _path = calloc<Uint8>(_pathCapacity);
    _direntBytes = _dirents.asTypedList(_direntCapacity);
    _direntData = ByteData.sublistView(_direntBytes);
    _statxData = ByteData.sublistView(_statx.asTypedList(kStatxSizeOf));
    _pathBytes = _path.asTypedList(_pathCapacity);
    _direntAddress = _dirents.address;
    _statxAddress = _statx.address;
    _pathAddress = _path.address;
  }

  static const int _direntCapacity = 128 * 1024;

  /// `PATH_MAX`: the longest path the kernel resolves in one call.
  static const int _pathCapacity = 4096;

  static final int _openFlags = kORdOnly | kODirectory | kOCloExec | kONonBlock;
  static const int _statFlags =
      kAtSymlinkNoFollow | kAtNoAutomount | kAtStatxDontSync;

  final ScanLibc _libc;

  late final Pointer<Uint8> _dirents;
  late final Pointer<Uint8> _statx;
  late final Pointer<Uint8> _path;
  late final Uint8List _direntBytes;
  late final ByteData _direntData;
  late final ByteData _statxData;
  late final Uint8List _pathBytes;
  late final int _direntAddress;
  late final int _statxAddress;
  late final int _pathAddress;
  bool _disposed = false;

  // The chunk under construction: one slot per node, grown by doubling and
  // kept from job to job.
  int _capacity = 4096;
  int _count = 0;
  Int32List _parent = Int32List(4096);
  Uint8List _kind = Uint8List(4096);
  Float64List _own = Float64List(4096);
  Float64List _smallBytes = Float64List(4096);
  Int32List _smallFiles = Int32List(4096);
  Uint32List _mtime = Uint32List(4096);
  Int32List _nameEnd = Int32List(4096);
  Uint8List _names = Uint8List(64 * 1024);
  int _namesLength = 0;

  final Float64List _categoryBytes = Float64List(kCategoryCount);
  final Int32List _categoryFiles = Int32List(kCategoryCount);
  final int _otherCategory = FileCategory.other.index;

  final List<int> _stack = [];

  // The job in hand.
  late List<Uint8List> _roots;
  int _mountId = -1;
  int _device = -1;
  int _floor = kListedFileFloor;
  int _entries = 0;
  int _lastVisited = -1;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    calloc.free(_dirents);
    calloc.free(_statx);
    calloc.free(_path);
  }

  /// Walks [job]'s directories, depth first, until they are done or its slice
  /// is spent — but always at least one, so a job is never handed back
  /// untouched.
  ScanChunk run(ScanJob job) {
    final watch = Stopwatch()..start();
    _count = 0;
    _namesLength = 0;
    _entries = 0;
    _lastVisited = -1;
    _categoryBytes.fillRange(0, kCategoryCount, 0);
    _categoryFiles.fillRange(0, kCategoryCount, 0);
    _stack.clear();
    _roots = job.rootPaths;
    _mountId = job.mountId;
    _device = job.device;
    _floor = job.listedFileFloor;

    final rootCount = _roots.length;
    for (var i = 0; i < rootCount; i++) {
      _addNode(-1, ScanNodeKind.pending, 0, 0);
    }
    // The first root is walked first.
    for (var i = rootCount - 1; i >= 0; i--) {
      _stack.add(i);
    }

    if (job.probeRoot && !_probeRoot()) {
      _stack.clear();
    }

    final hunger = job.hungerAddress == 0
        ? null
        : Pointer<Int32>.fromAddress(job.hungerAddress);
    var visited = 0;
    while (_stack.isNotEmpty) {
      if (visited > 0) {
        if (watch.elapsedMicroseconds >= job.sliceMicros) break;
        // Somebody is idle: share, if there is more here than the one
        // directory this walker would go on with anyway.
        if (hunger != null && _stack.length > 1 && hunger.value != 0) break;
      }
      _visit(_stack.removeLast());
      visited++;
    }

    Uint8List? lastPath;
    if (_lastVisited >= 0) {
      final start = _writePath(_lastVisited);
      if (start >= 0) {
        lastPath = Uint8List.fromList(
          Uint8List.sublistView(_pathBytes, start, _pathCapacity - 1),
        );
      }
    }

    final n = _count;
    return ScanChunk(
      jobId: job.id,
      rootCount: rootCount,
      parent: _parent.sublist(0, n),
      kind: _kind.sublist(0, n),
      own: _own.sublist(0, n),
      smallBytes: _smallBytes.sublist(0, n),
      smallFiles: _smallFiles.sublist(0, n),
      mtime: _mtime.sublist(0, n),
      nameEnd: _nameEnd.sublist(0, n),
      names: _names.sublist(0, _namesLength),
      leftover: Int32List.fromList(_stack),
      categoryBytes: Float64List.fromList(_categoryBytes),
      categoryFiles: Int32List.fromList(_categoryFiles),
      mountId: _mountId,
      device: _device,
      entries: _entries,
      lastPath: lastPath,
    );
  }

  /// Stats the scan's root: its own blocks, and the mount and device every
  /// directory under it is held to. False where it cannot be read at all.
  bool _probeRoot() {
    final start = _writePath(0);
    if (start < 0 ||
        _libc.statx(
              kAtFdCwd,
              _pathAddress + start,
              kAtNoAutomount | kAtStatxDontSync,
              kScanStatxMask,
              _statxAddress,
            ) !=
            0) {
      _kind[0] = ScanNodeKind.denied;
      return false;
    }
    final data = _statxData;
    final bytes = data.getUint64(kStxBlocks, Endian.host) * 512.0;
    _own[0] = bytes;
    _categoryBytes[_otherCategory] += bytes;
    _mtime[0] = _clampTime(data.getInt64(kStxMtimeSec, Endian.host));
    _mountId = data.getUint32(kStxMask, Endian.host) & kStatxMntId != 0
        ? data.getUint64(kStxMntId, Endian.host)
        : -1;
    _device =
        (data.getUint32(kStxDevMajor, Endian.host) << 32) |
        data.getUint32(kStxDevMinor, Endian.host);
    return true;
  }

  /// Reads the directory that is node [node]: its files counted, its
  /// subdirectories added as nodes and pushed to be walked.
  void _visit(int node) {
    final libc = _libc;
    final start = _writePath(node);
    final fd = start < 0
        ? -1
        : libc.openat(
            kAtFdCwd,
            _pathAddress + start,
            // A job's root is followed if it is a link — the scan's own root
            // may be one — and nothing found under it ever is.
            node < _roots.length ? _openFlags : _openFlags | kONoFollow,
            0,
          );
    if (fd < 0) {
      _kind[node] = ScanNodeKind.denied;
      return;
    }
    _kind[node] = ScanNodeKind.directory;
    _lastVisited = node;

    final bytes = _direntBytes;
    final data = _direntData;
    final stat = _statxData;
    final statAddress = _statxAddress;
    final direntAddress = _direntAddress;
    final statx = libc.statx;
    final floor = _floor;
    final mountId = _mountId;
    final device = _device;

    var smallBytes = 0.0;
    var smallFiles = 0;
    var newest = _mtime[node];

    while (true) {
      final read = libc.getdents(fd, direntAddress, _direntCapacity);
      if (read <= 0) break;
      var at = 0;
      while (at < read) {
        final length = data.getUint16(at + kDirentReclen, Endian.host);
        if (length == 0) break;
        final nameStart = at + kDirentName;
        final entryEnd = at + length;
        at = entryEnd;

        final first = bytes[nameStart];
        if (first == 0x2E) {
          final second = bytes[nameStart + 1];
          if (second == 0 || (second == 0x2E && bytes[nameStart + 2] == 0)) {
            continue;
          }
        }
        var nameEnd = nameStart;
        while (nameEnd < entryEnd && bytes[nameEnd] != 0) {
          nameEnd++;
        }
        final nameLength = nameEnd - nameStart;
        _entries++;

        if (statx(
              fd,
              direntAddress + nameStart,
              _statFlags,
              kScanStatxMask,
              statAddress,
            ) !=
            0) {
          // Readable but not searchable, or gone since it was listed. A
          // directory is still worth showing as one that could not be read.
          if (bytes[nameStart - 1] == kDtDir) {
            final child = _addNode(node, ScanNodeKind.denied, 0, 0);
            _setName(child, bytes, nameStart, nameLength);
          } else {
            smallFiles++;
          }
          continue;
        }

        final type = stat.getUint16(kStxMode, Endian.host) & kSIfMt;
        var size = stat.getUint64(kStxBlocks, Endian.host) * 512.0;
        final modified = _clampTime(stat.getInt64(kStxMtimeSec, Endian.host));

        if (type == kSIfDir) {
          final sameMount =
              mountId >= 0 &&
                  stat.getUint32(kStxMask, Endian.host) & kStatxMntId != 0
              ? stat.getUint64(kStxMntId, Endian.host) == mountId
              : ((stat.getUint32(kStxDevMajor, Endian.host) << 32) |
                        stat.getUint32(kStxDevMinor, Endian.host)) ==
                    device;
          if (!sameMount) {
            final child = _addNode(node, ScanNodeKind.mount, 0, 0);
            _setName(child, bytes, nameStart, nameLength);
            continue;
          }
          final child = _addNode(node, ScanNodeKind.pending, size, modified);
          _setName(child, bytes, nameStart, nameLength);
          _categoryBytes[_otherCategory] += size;
          _stack.add(child);
          continue;
        }

        int category;
        if (type == kSIfReg) {
          // A file with several names is shared between them: each link
          // carries its share, so the total is right however the tree is cut
          // between workers, with no set of inodes to keep.
          final links = stat.getUint32(kStxNlink, Endian.host);
          if (links > 1) size /= links;
          category = categoryIndexOfName(bytes, nameStart, nameLength);
        } else {
          category = _otherCategory;
        }
        _categoryBytes[category] += size;
        _categoryFiles[category]++;

        if (size >= floor) {
          final child = _addNode(node, ScanNodeKind.file, size, modified);
          _setName(child, bytes, nameStart, nameLength);
        } else {
          smallBytes += size;
          smallFiles++;
          if (modified > newest) newest = modified;
        }
      }
    }
    libc.close(fd);

    _smallBytes[node] = smallBytes;
    _smallFiles[node] = smallFiles;
    _mtime[node] = newest;
  }

  static int _clampTime(int seconds) =>
      seconds <= 0 ? 0 : (seconds > 0xFFFFFFFF ? 0xFFFFFFFF : seconds);

  int _addNode(int parent, int kind, double own, int mtime) {
    final i = _count;
    if (i == _capacity) _grow();
    _parent[i] = parent;
    _kind[i] = kind;
    _own[i] = own;
    _smallBytes[i] = 0;
    _smallFiles[i] = 0;
    _mtime[i] = mtime;
    _nameEnd[i] = _namesLength;
    _count = i + 1;
    return i;
  }

  /// Names the node just added — always the last one, so its name is the
  /// tail of [_names].
  void _setName(int node, Uint8List source, int start, int length) {
    final end = _namesLength + length;
    if (end > _names.length) {
      var capacity = _names.length * 2;
      while (capacity < end) {
        capacity *= 2;
      }
      _names = Uint8List(capacity)..setRange(0, _namesLength, _names);
    }
    _names.setRange(_namesLength, end, source, start);
    _namesLength = end;
    _nameEnd[node] = end;
  }

  void _grow() {
    final capacity = _capacity * 2;
    _parent = Int32List(capacity)..setRange(0, _count, _parent);
    _kind = Uint8List(capacity)..setRange(0, _count, _kind);
    _own = Float64List(capacity)..setRange(0, _count, _own);
    _smallBytes = Float64List(capacity)..setRange(0, _count, _smallBytes);
    _smallFiles = Int32List(capacity)..setRange(0, _count, _smallFiles);
    _mtime = Uint32List(capacity)..setRange(0, _count, _mtime);
    _nameEnd = Int32List(capacity)..setRange(0, _count, _nameEnd);
    _capacity = capacity;
  }

  /// Writes [node]'s absolute path, NUL-terminated, against the end of the
  /// path buffer — built backwards from its own name up through its parents
  /// to the job's root — and answers where it starts, or -1 where it is
  /// longer than the kernel will resolve.
  int _writePath(int node) {
    final path = _pathBytes;
    final names = _names;
    final rootCount = _roots.length;
    var at = _pathCapacity - 1;
    path[at] = 0;
    var n = node;
    while (n >= rootCount) {
      final end = _nameEnd[n];
      final start = _nameEnd[n - 1];
      final length = end - start;
      at -= length + 1;
      if (at < 0) return -1;
      path[at] = 0x2F;
      path.setRange(at + 1, at + 1 + length, names, start);
      n = _parent[n];
    }
    final root = _roots[n];
    at -= root.length;
    if (at < 0) return -1;
    path.setRange(at, at + root.length, root);
    return at;
  }
}
