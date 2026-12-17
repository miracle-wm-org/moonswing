// The scanned tree: every directory, and every file big enough to matter, as
// one slot each in a set of parallel typed arrays.
//
// An arena rather than an object per node because a home directory is a few
// hundred thousand directories: as objects that is a name string, a child
// list and a node apiece, hundreds of megabytes the collector then has to
// walk. Here a node is about fifty bytes, a chunk from a worker is merged in
// with block copies, and nothing the collector traces grows with the disk.
//
// Totals are kept *as chunks arrive*, so the tree can be drawn while it is
// still being scanned: every node knows its subtree's bytes, files, newest
// change, and how many directories under it are still unread. Flutter-free.

import 'dart:convert';
import 'dart:typed_data';

import 'package:moonmonitor/storage/scan_protocol.dart';

/// How many of the largest files a tree remembers.
const int kLargestFileCount = 200;

class ScanTree {
  /// A tree holding only its root, [rootPath], not yet read.
  ScanTree(String path)
    : this._(
        path.length > 1 && path.endsWith('/')
            ? path.replaceFirst(RegExp(r'/+$'), '')
            : path,
      );

  ScanTree._(this.rootPath)
    : rootPathBytes = utf8.encode(rootPath),
      // What a child's path begins with: nothing under `/`, whose children
      // are `/name`, not `//name`.
      _prefix = utf8.encode(rootPath == '/' ? '' : rootPath) {
    _kind[0] = ScanNodeKind.pending;
    _parent[0] = -1;
    _firstChild[0] = -1;
    _nextSibling[0] = -1;
    _pending[0] = 1;
    _count = 1;
  }

  /// The scanned directory's absolute path.
  final String rootPath;
  final Uint8List rootPathBytes;
  final Uint8List _prefix;

  /// The root's node. Every other node is a positive index.
  static const int root = 0;

  int _capacity = 1024;
  int _count = 0;
  Int32List _parent = Int32List(1024);
  Int32List _firstChild = Int32List(1024);
  Int32List _nextSibling = Int32List(1024);
  Uint8List _kind = Uint8List(1024);
  Float64List _total = Float64List(1024);
  Float64List _smallBytes = Float64List(1024);
  Int32List _smallFiles = Int32List(1024);
  Int32List _files = Int32List(1024);
  Int32List _pending = Int32List(1024);
  Uint32List _mtime = Uint32List(1024);
  Int32List _nameEnd = Int32List(1024);
  Uint8List _names = Uint8List(32 * 1024);
  int _namesLength = 0;

  int _directories = 1;
  int _denied = 0;
  int _mounts = 0;

  /// A min-heap of the largest files' nodes, smallest at the top.
  final List<int> _largest = [];

  /// Every node: directories and listed files.
  int get nodeCount => _count;

  /// Directories found, the root included.
  int get directoryCount => _directories;

  /// Directories that could not be opened.
  int get deniedCount => _denied;

  /// Directories not entered because another filesystem is mounted there.
  int get mountCount => _mounts;

  /// Directories found and not yet read. Zero is a finished scan.
  int get pendingCount => _pending[root];

  int parentOf(int node) => _parent[node];

  /// A [ScanNodeKind].
  int kindOf(int node) => _kind[node];

  bool isFile(int node) => _kind[node] == ScanNodeKind.file;

  /// Bytes on disk under [node], itself included — so far, while
  /// [isScanning].
  double bytesOf(int node) => _total[node];

  /// Files under [node]; 1 for a file.
  int filesOf(int node) => _files[node];

  /// Whether anything under [node] is still to be read.
  bool isScanning(int node) => _pending[node] > 0;

  /// The newest modification under [node], or null where nothing believable
  /// is known: package stores, archives and reproducible builds stamp their
  /// files with the first second of 1970 or some day in 1980, neither of
  /// which is when anything changed.
  DateTime? modifiedOf(int node) {
    final seconds = _mtime[node];
    return seconds < _earliestBelievableTime
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }

  /// The start of 1985: past every placeholder date in use.
  static const int _earliestBelievableTime = 473385600;

  /// The files directly in [node] that are too small to be nodes: their
  /// bytes, and how many.
  double smallBytesOf(int node) => _smallBytes[node];
  int smallFilesOf(int node) => _smallFiles[node];

  bool hasChildren(int node) => _firstChild[node] >= 0;

  /// [node]'s name; the root's is its whole path. A name that is not UTF-8
  /// is shown with replacement characters, never refused.
  String nameOf(int node) {
    if (node == root) return rootPath;
    return utf8.decode(
      Uint8List.sublistView(_names, _nameEnd[node - 1], _nameEnd[node]),
      allowMalformed: true,
    );
  }

  /// [node]'s absolute path, for display and for opening.
  String pathOf(int node) =>
      utf8.decode(pathBytesOf(node), allowMalformed: true);

  /// [node]'s absolute path as the kernel is given it.
  Uint8List pathBytesOf(int node) {
    if (node == root) return Uint8List.fromList(rootPathBytes);
    var length = _prefix.length;
    for (var n = node; n > root; n = _parent[n]) {
      length += 1 + _nameEnd[n] - _nameEnd[n - 1];
    }
    final path = Uint8List(length);
    var at = length;
    for (var n = node; n > root; n = _parent[n]) {
      final start = _nameEnd[n - 1];
      final end = _nameEnd[n];
      at -= end - start;
      path.setRange(at, at + end - start, _names, start);
      path[--at] = 0x2F;
    }
    path.setRange(0, _prefix.length, _prefix);
    return path;
  }

  /// [node] and its ancestors, root first.
  List<int> ancestryOf(int node) {
    final chain = <int>[];
    for (var n = node; n >= 0; n = _parent[n]) {
      chain.add(n);
    }
    return chain.reversed.toList();
  }

  /// [node]'s children, largest first.
  List<int> childrenOf(int node) {
    final children = <int>[];
    for (var c = _firstChild[node]; c >= 0; c = _nextSibling[c]) {
      children.add(c);
    }
    final total = _total;
    children.sort((a, b) {
      final order = total[b].compareTo(total[a]);
      return order != 0 ? order : a.compareTo(b);
    });
    return children;
  }

  /// The largest files found, largest first.
  List<int> largestFiles() {
    final files = [..._largest];
    final total = _total;
    files.sort((a, b) {
      final order = total[b].compareTo(total[a]);
      return order != 0 ? order : a.compareTo(b);
    });
    return files;
  }

  /// Takes in what a job found. [roots] are the nodes the job was sent —
  /// the chunk's first [ScanChunk.rootCount]. Answers the nodes still to be
  /// read: the chunk's leftover.
  List<int> merge(ScanChunk chunk, List<int> roots) {
    final n = chunk.nodeCount;
    final rootCount = chunk.rootCount;
    assert(roots.length == rootCount);
    final added = n - rootCount;
    final base = _count - rootCount;
    _reserve(_count + added);

    // Each chunk node's subtree, within the chunk. A node's parent is a
    // smaller index, so one pass backwards folds every child into its parent.
    final total = Float64List(n);
    final files = Int32List(n);
    final pending = Int32List(n);
    final newest = Uint32List(n);
    final kinds = chunk.kind;
    for (var i = 0; i < n; i++) {
      final kind = kinds[i];
      total[i] = chunk.own[i] + chunk.smallBytes[i];
      files[i] = kind == ScanNodeKind.file ? 1 : chunk.smallFiles[i];
      pending[i] = kind == ScanNodeKind.pending ? 1 : 0;
      newest[i] = chunk.mtime[i];
    }
    final parents = chunk.parent;
    for (var i = n - 1; i >= rootCount; i--) {
      final p = parents[i];
      total[p] += total[i];
      files[p] += files[i];
      pending[p] += pending[i];
      if (newest[i] > newest[p]) newest[p] = newest[i];
    }

    // The new nodes, appended in the chunk's order — which keeps the names
    // contiguous, so a name is still the bytes between two ends.
    final nameBase = _namesLength;
    _appendNames(chunk.names);
    final nameEnd = chunk.nameEnd;
    for (var i = rootCount; i < n; i++) {
      final node = base + i;
      final p = parents[i];
      final parent = p < rootCount ? roots[p] : base + p;
      final kind = kinds[i];
      _parent[node] = parent;
      _kind[node] = kind;
      _total[node] = total[i];
      _smallBytes[node] = chunk.smallBytes[i];
      _smallFiles[node] = chunk.smallFiles[i];
      _files[node] = files[i];
      _pending[node] = pending[i];
      _mtime[node] = newest[i];
      _nameEnd[node] = nameBase + nameEnd[i];
      _firstChild[node] = -1;
      _nextSibling[node] = _firstChild[parent];
      _firstChild[parent] = node;
      if (kind == ScanNodeKind.file) {
        _offerLargest(node);
      } else {
        _directories++;
        if (kind == ScanNodeKind.denied) _denied++;
        if (kind == ScanNodeKind.mount) _mounts++;
      }
    }
    _count += added;

    // The roots: what the job added under each goes up through every
    // ancestor, and each root stops being pending if it was read.
    for (var i = 0; i < rootCount; i++) {
      final node = roots[i];
      final kind = kinds[i];
      if (kind != ScanNodeKind.pending) {
        _kind[node] = kind;
        if (kind == ScanNodeKind.denied) _denied++;
      }
      _smallBytes[node] += chunk.smallBytes[i];
      _smallFiles[node] += chunk.smallFiles[i];
      final addBytes = total[i];
      final addFiles = files[i];
      // The root counted itself as pending until now.
      final addPending = pending[i] - 1;
      final time = newest[i];
      for (var a = node; a >= 0; a = _parent[a]) {
        _total[a] += addBytes;
        _files[a] += addFiles;
        _pending[a] += addPending;
        if (time > _mtime[a]) _mtime[a] = time;
      }
    }

    final leftover = chunk.leftover;
    return [for (final l in leftover) l < rootCount ? roots[l] : base + l];
  }

  void _offerLargest(int node) {
    final heap = _largest;
    final total = _total;
    if (heap.length < kLargestFileCount) {
      heap.add(node);
      var i = heap.length - 1;
      while (i > 0) {
        final up = (i - 1) >> 1;
        if (total[heap[up]] <= total[heap[i]]) break;
        final swap = heap[up];
        heap[up] = heap[i];
        heap[i] = swap;
        i = up;
      }
      return;
    }
    if (total[node] <= total[heap[0]]) return;
    heap[0] = node;
    var i = 0;
    final length = heap.length;
    while (true) {
      final left = 2 * i + 1;
      if (left >= length) break;
      final right = left + 1;
      final least = right < length && total[heap[right]] < total[heap[left]]
          ? right
          : left;
      if (total[heap[i]] <= total[heap[least]]) break;
      final swap = heap[i];
      heap[i] = heap[least];
      heap[least] = swap;
      i = least;
    }
  }

  void _appendNames(Uint8List names) {
    final end = _namesLength + names.length;
    if (end > _names.length) {
      var capacity = _names.length * 2;
      while (capacity < end) {
        capacity *= 2;
      }
      _names = Uint8List(capacity)..setRange(0, _namesLength, _names);
    }
    _names.setRange(_namesLength, end, names);
    _namesLength = end;
  }

  void _reserve(int count) {
    if (count <= _capacity) return;
    var capacity = _capacity * 2;
    while (capacity < count) {
      capacity *= 2;
    }
    final n = _count;
    _parent = Int32List(capacity)..setRange(0, n, _parent);
    _firstChild = Int32List(capacity)..setRange(0, n, _firstChild);
    _nextSibling = Int32List(capacity)..setRange(0, n, _nextSibling);
    _kind = Uint8List(capacity)..setRange(0, n, _kind);
    _total = Float64List(capacity)..setRange(0, n, _total);
    _smallBytes = Float64List(capacity)..setRange(0, n, _smallBytes);
    _smallFiles = Int32List(capacity)..setRange(0, n, _smallFiles);
    _files = Int32List(capacity)..setRange(0, n, _files);
    _pending = Int32List(capacity)..setRange(0, n, _pending);
    _mtime = Uint32List(capacity)..setRange(0, n, _mtime);
    _nameEnd = Int32List(capacity)..setRange(0, n, _nameEnd);
    _capacity = capacity;
  }
}
