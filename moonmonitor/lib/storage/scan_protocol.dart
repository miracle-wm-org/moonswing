// What crosses between the scan's coordinator and its workers: a job (some
// directories to walk, and for how long) one way, a chunk (the piece of the
// tree that walk found) the other.
//
// Everything in a chunk is a typed array, one slot per node, never an object
// per file: a chunk is copied between isolates as a few `memcpy`s, and merged
// into the tree as a few more. Flutter-free.

import 'dart:typed_data';

import 'package:moonmonitor/storage/file_category.dart';

/// What a node of the scanned tree is.
abstract final class ScanNodeKind {
  /// A directory found and not yet read. Every one of these in a chunk is
  /// also in its [ScanChunk.leftover].
  static const int pending = 0;

  /// A directory that was read.
  static const int directory = 1;

  /// A directory that could not be opened — not ours to read, or gone.
  static const int denied = 2;

  /// A directory another filesystem is mounted on. A scan stays on the mount
  /// it started on, so nothing under it is counted.
  static const int mount = 3;

  /// A file big enough to be listed on its own ([ScanJob.listedFileFloor]).
  /// Smaller ones are a count and a sum on their directory.
  static const int file = 4;
}

/// A file is a node of its own from this many bytes on disk. Below it, a
/// file is still counted — into its directory's "smaller files" — but has no
/// name in the tree: what makes a million-file scan fit in memory is that
/// nearly all of them are below it.
const int kListedFileFloor = 64 * 1024;

/// Some directories for a worker to walk, depth first, for at most
/// [sliceMicros].
class ScanJob {
  const ScanJob({
    required this.id,
    required this.rootPaths,
    required this.sliceMicros,
    required this.mountId,
    required this.device,
    this.probeRoot = false,
    this.listedFileFloor = kListedFileFloor,
    this.hungerAddress = 0,
  });

  final int id;

  /// The directories' absolute paths, as the bytes the kernel takes — a name
  /// need not be valid UTF-8.
  final List<Uint8List> rootPaths;

  /// How long to walk before handing back what is left: long, so the time
  /// goes on the disk rather than on messages. See [hungerAddress] for what
  /// cuts it short.
  final int sliceMicros;

  /// The address of an `int32` the coordinator keeps non-zero while a worker
  /// stands idle with nothing queued, or 0 for none. A walker reads it after
  /// each directory and, if it has directories to spare, hands them back at
  /// once rather than at the end of its slice — which is what spreads one
  /// deep tree over every core within a directory or two. Only ever a hint:
  /// read without synchronisation, and a stale answer costs a little time,
  /// never a result.
  final int hungerAddress;

  /// The mount the scan is on, or -1 where it is not known (the first job;
  /// a kernel without `STATX_MNT_ID`).
  final int mountId;

  /// The scan's `st_dev`, major in the high half: the boundary where
  /// [mountId] is not known. -1 for the first job.
  final int device;

  /// The first job of a scan: stat the root itself, and say which mount it
  /// is on.
  final bool probeRoot;

  final int listedFileFloor;
}

/// What one job found. Node `i`'s fields are slot `i` of each array; the
/// first [rootCount] nodes are the job's own roots, which the coordinator
/// already has, and every other node's [parent] is a smaller index in this
/// same chunk.
class ScanChunk {
  const ScanChunk({
    required this.jobId,
    required this.rootCount,
    required this.parent,
    required this.kind,
    required this.own,
    required this.smallBytes,
    required this.smallFiles,
    required this.mtime,
    required this.nameEnd,
    required this.names,
    required this.leftover,
    required this.categoryBytes,
    required this.categoryFiles,
    required this.mountId,
    required this.device,
    required this.entries,
    required this.lastPath,
  });

  final int jobId;
  final int rootCount;

  int get nodeCount => kind.length;

  final Int32List parent;

  /// A [ScanNodeKind] per node. For a root: what became of it.
  final Uint8List kind;

  /// A file's bytes on disk; a new directory's own blocks. For a root, an
  /// amount to add (only the scan's first root has one).
  final Float64List own;

  /// The files in this directory too small to list: their bytes…
  final Float64List smallBytes;

  /// …and how many.
  final Int32List smallFiles;

  /// Seconds since the epoch: a file's own modification, or the newest of a
  /// directory and its small files.
  final Uint32List mtime;

  /// Where each node's name ends in [names]; it starts where the one before
  /// ended. A root's is empty.
  final Int32List nameEnd;
  final Uint8List names;

  /// The directories found and not read, as indices into this chunk.
  final Int32List leftover;

  /// Bytes and files per [FileCategory], by index.
  final Float64List categoryBytes;
  final Int32List categoryFiles;

  /// See [ScanJob.mountId] and [ScanJob.device]: what the walk learned of
  /// them, for the jobs after it.
  final int mountId;
  final int device;

  /// Directory entries looked at, for the progress line.
  final int entries;

  /// The last directory read, or null where none was.
  final Uint8List? lastPath;
}

/// How many categories a chunk carries.
final int kCategoryCount = FileCategory.values.length;
