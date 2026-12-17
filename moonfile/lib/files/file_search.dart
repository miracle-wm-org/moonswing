// Looking for a file by name everywhere, not just in the folder being shown.
//
// A walk of the filesystem from the home folder and then from `/`, on an
// isolate of its own, answering in batches as it goes: a disk is a million
// names, and the one somebody wants is usually found in the first second.
// Flutter-free and made of plain values, as the folder read is.
//
// What it leaves out is what is not a disk: the kernel's own filesystems
// (`/proc`, `/sys`, `/dev`), package images mounted read-only (a snap's
// squashfs is the same thousand files as every other revision's), and
// network shares, where a walk can hang on a server that has gone. Hidden
// names are searched only when the browser is showing them, so the answer
// holds nothing the folder it is in would not show.

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/mounts.dart';
import 'package:moonfile/files/paths.dart';

/// Where the browser is while it shows what a search found: this, then the
/// words searched for, percent-encoded. A location like the trash's, so Back
/// out of a folder that was found goes back to what was found.
const String kSearchLocationPrefix = 'search:///';

/// The most a search answers with. A name that half the disk matches is not
/// narrowed by listing half the disk.
const int kSearchResultLimit = 5000;

String searchLocation(String query) =>
    '$kSearchLocationPrefix${Uri.encodeComponent(query)}';

bool isSearchLocation(String location) =>
    location.startsWith(kSearchLocationPrefix);

/// The words a search location is looking for; empty for one that has not
/// been given any, or for anything that is not a search location.
String searchQueryOf(String location) {
  if (!isSearchLocation(location)) return '';
  final encoded = location.substring(kSearchLocationPrefix.length);
  try {
    return Uri.decodeComponent(encoded);
  } on ArgumentError {
    return encoded;
  } on FormatException {
    return encoded;
  }
}

/// What to look for, and where.
class FileSearchRequest {
  const FileSearchRequest({
    required this.query,
    required this.roots,
    this.showHidden = false,
    this.limit = kSearchResultLimit,
  });

  /// Matched against each name as the folder's own search matches it: every
  /// word somewhere in the name, in any order and any case.
  final String query;

  /// Where the walk starts, in order. A folder reached again from a later
  /// root is not walked twice, which is how the home folder goes first and
  /// `/` covers the rest.
  final List<String> roots;

  /// Whether names that begin with a dot are found, and folders that do are
  /// looked into.
  final bool showHidden;

  final int limit;
}

sealed class FileSearchEvent {
  const FileSearchEvent(this.scanned);

  /// How many folders have been read so far.
  final int scanned;
}

/// More of what matches.
class FileSearchFound extends FileSearchEvent {
  const FileSearchFound(this.entries, super.scanned);

  final List<FileEntry> entries;
}

/// The walk is over.
class FileSearchDone extends FileSearchEvent {
  const FileSearchDone(super.scanned, {this.truncated = false});

  /// It stopped at the request's limit, with more left unread.
  final bool truncated;
}

/// Runs a search somewhere and answers as it goes. Cancelling the
/// subscription stops it.
typedef FileSearcher =
    Stream<FileSearchEvent> Function(FileSearchRequest request);

/// The filesystem types a search does not walk into.
const Set<String> _kUnsearchedTypes = {
  // The kernel's own.
  'proc', 'sysfs', 'devtmpfs', 'devpts', 'cgroup', 'cgroup2', 'securityfs',
  'debugfs', 'tracefs', 'pstore', 'bpf', 'configfs', 'fusectl', 'mqueue',
  'hugetlbfs', 'binfmt_misc', 'autofs', 'efivarfs', 'nsfs', 'rpc_pipefs',
  'selinuxfs', 'ramfs',
  // Package images, and the views a portal or GVfs makes of other things.
  'squashfs', 'fuse.snapfuse', 'fuse.portal', 'fuse.gvfsd-fuse',
  // Somebody else's disk.
  'nfs', 'nfs4', 'cifs', 'smb3', 'smbfs', 'fuse.sshfs', '9p', 'ceph', 'afs',
  'ncpfs', 'davfs', 'fuse.rclone', 'fuse.s3fs', 'glusterfs', 'lustre',
};

/// Whether a search looks into what is mounted at [mount]'s point. A tmpfs
/// is memory — the runtime directory, the shared-memory files — except at
/// `/tmp`, where it is where people put things.
bool isSearchedMount(Mount mount) {
  if (mount.type == 'tmpfs') return mount.point == '/tmp';
  return !_kUnsearchedTypes.contains(mount.type);
}

/// The lower-cased words of [query].
List<String> searchTokens(String query) => [
  for (final token in query.toLowerCase().split(RegExp(r'\s+')))
    if (token.isNotEmpty) token,
];

/// How well [name] answers a search, lower being better: the name itself
/// (with or without its extension), then a name that starts with what was
/// typed, then one that holds it whole, then one that only holds its words.
int searchRank(String name, String phrase, List<String> tokens) {
  final lower = name.toLowerCase();
  if (lower == phrase) return 0;
  final stem = lower.substring(0, extensionStart(lower));
  if (stem == phrase) return 0;
  if (lower.startsWith(phrase)) return 1;
  if (lower.contains(phrase)) return 2;
  return 3;
}

/// [entries] with the likeliest answer to [query] first: the best match by
/// name, then what is in the [home] folder ahead of what is the system's,
/// then what is fewest folders down, then by name. Not folders first — a
/// search is for a name, whatever bears it. A new list.
List<FileEntry> rankFound(
  List<FileEntry> entries,
  String query, {
  required String home,
}) {
  final tokens = searchTokens(query);
  final phrase = tokens.join(' ');
  final keyed = [
    for (final entry in entries)
      (
        rank: searchRank(entry.name, phrase, tokens),
        away: home != '/' && isWithin(entry.path, home) ? 0 : 1,
        depth: '/'.allMatches(entry.path).length,
        entry: entry,
      ),
  ];
  keyed.sort((a, b) {
    if (a.rank != b.rank) return a.rank.compareTo(b.rank);
    if (a.away != b.away) return a.away.compareTo(b.away);
    if (a.depth != b.depth) return a.depth.compareTo(b.depth);
    final names = compareNames(a.entry.name, b.entry.name);
    return names != 0 ? names : a.entry.path.compareTo(b.entry.path);
  });
  return [for (final key in keyed) key.entry];
}

/// Walks [request]'s roots on the calling thread, handing what it finds to
/// [emit] — a [FileSearchDone] last. [stop] is asked between folders.
/// [mounts] is what is mounted, for a test to say; null reads it.
void walkForFiles(
  FileSearchRequest request, {
  required void Function(FileSearchEvent event) emit,
  bool Function()? stop,
  List<Mount>? mounts,
}) {
  final tokens = searchTokens(request.query);
  if (tokens.isEmpty) {
    emit(const FileSearchDone(0));
    return;
  }
  // The last mount at a point is the one that shows.
  final mounted = <String, Mount>{
    for (final mount in mounts ?? readMounts()) mount.point: mount,
  };
  final skipped = {
    for (final mount in mounted.values)
      if (mount.point != '/' && !isSearchedMount(mount)) mount.point,
  };
  // Breadth first, so what is nearest a root — what somebody most likely
  // means — is found before what is ten folders down.
  final queue = Queue<String>();
  final seen = <String>{};
  for (final root in request.roots) {
    final path = normalizePath(root);
    if (seen.add(path)) queue.add(path);
  }
  var scanned = 0;
  var found = 0;
  var batch = <FileEntry>[];
  final sinceEmit = Stopwatch()..start();
  while (queue.isNotEmpty) {
    if (stop?.call() ?? false) break;
    final directory = queue.removeFirst();
    final List<FileSystemEntity> listed;
    try {
      listed = Directory(directory).listSync(followLinks: false);
    } on FileSystemException {
      // A folder that cannot be read holds nothing that can be found.
      continue;
    }
    scanned++;
    for (final entity in listed) {
      final path = entity.path;
      final name = basenameOf(path);
      if (!request.showHidden && name.startsWith('.')) continue;
      final lower = name.toLowerCase();
      if (tokens.every(lower.contains)) {
        batch.add(statEntry(path, name: name));
        if (++found >= request.limit) {
          emit(FileSearchFound(batch, scanned));
          emit(FileSearchDone(scanned, truncated: true));
          return;
        }
      }
      // A link to a folder is found, never followed: that way lies a loop.
      if (entity is Directory && !skipped.contains(path) && seen.add(path)) {
        queue.add(path);
      }
    }
    // A batch at a time, so the first match is on screen while the walk is
    // still a long way from its last.
    if (batch.length >= 200 ||
        (batch.isNotEmpty && sinceEmit.elapsedMilliseconds >= 80)) {
      emit(FileSearchFound(batch, scanned));
      batch = <FileEntry>[];
      sinceEmit.reset();
    }
  }
  if (batch.isNotEmpty) emit(FileSearchFound(batch, scanned));
  emit(FileSearchDone(scanned));
}

/// [walkForFiles] on an isolate of its own. Cancelling the subscription
/// kills the isolate: a walk has nothing to tidy up.
Stream<FileSearchEvent> searchInIsolate(FileSearchRequest request) {
  final port = ReceivePort();
  Isolate? isolate;
  var cancelled = false;
  late final StreamController<FileSearchEvent> controller;

  void finish() {
    port.close();
    if (!controller.isClosed) unawaited(controller.close());
  }

  controller = StreamController<FileSearchEvent>(
    onListen: () async {
      port.listen((message) {
        if (message is FileSearchEvent) {
          controller.add(message);
          if (message is FileSearchDone) finish();
        } else {
          // The isolate has gone — by an error, or by exiting — without
          // saying it was done.
          if (!controller.isClosed) {
            controller.add(const FileSearchDone(0));
          }
          finish();
        }
      });
      try {
        final spawned = await Isolate.spawn(
          _searchWorker,
          (port.sendPort, request),
          onError: port.sendPort,
          onExit: port.sendPort,
          debugName: 'moonfile-search',
        );
        if (cancelled) {
          spawned.kill(priority: Isolate.immediate);
        } else {
          isolate = spawned;
        }
      } catch (_) {
        if (!controller.isClosed) controller.add(const FileSearchDone(0));
        finish();
      }
    },
    onCancel: () {
      cancelled = true;
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    },
  );
  return controller.stream;
}

void _searchWorker((SendPort, FileSearchRequest) start) {
  final (out, request) = start;
  walkForFiles(request, emit: out.send);
}

/// [walkForFiles] on the calling isolate, all at once: for a test, whose
/// fake clock an isolate's answer never arrives under.
Stream<FileSearchEvent> searchInline(FileSearchRequest request) {
  final events = <FileSearchEvent>[];
  walkForFiles(request, emit: events.add);
  return Stream.fromIterable(events);
}
