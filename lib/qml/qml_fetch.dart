// Bringing a QML module in from somewhere else: what a pasted link means,
// downloading what it names into `~/.config/moonswing/qml/`, and saying
// which of the files that arrived are something a bar could show.
//
// Flutter-free, and with no engine in it: the engine reads the files once
// they are on disk (`qml_host.dart`), exactly as it reads one the user wrote
// by hand. A download is a GitHub archive unpacked by this file — no `git`
// and no `tar` to be missing — or, for any other host, a shallow
// `git clone`.
//
// What comes down is somebody else's program, and a QML document can start
// processes. So nothing here *runs* anything: a file is drawn only once the
// user has picked it out of the list and it is in their layout.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:moonswing_core/qml_modules.dart';

// ---------------------------------------------------------------------------
// What was pasted
// ---------------------------------------------------------------------------

sealed class QmlSource {
  const QmlSource();

  /// What the source is called on a row, and its directory under `qml/`.
  String get name;
}

/// A repository on GitHub, and perhaps a branch and a file or folder in it.
class GithubSource extends QmlSource {
  const GithubSource(this.owner, this.repo, {this.ref, this.path});
  final String owner;
  final String repo;

  /// A branch, tag or commit; null for the default branch.
  final String? ref;

  /// The file or folder the link pointed at, relative to the repository.
  final String? path;

  @override
  String get name => '$owner-$repo';

  Uri get archive => Uri.https(
      'codeload.github.com', '/$owner/$repo/tar.gz/${ref ?? 'HEAD'}');

  @override
  String toString() => 'github.com/$owner/$repo';
}

/// One `.qml` file at a url, with nothing beside it.
class FileUrlSource extends QmlSource {
  const FileUrlSource(this.url);
  final Uri url;

  @override
  String get name => _fileName(url.pathSegments.lastWhere((s) => s.isNotEmpty));

  @override
  String toString() => '$url';
}

/// A repository anywhere else, fetched with `git`.
class GitSource extends QmlSource {
  const GitSource(this.url);
  final String url;

  @override
  String get name {
    final parts = url
        .replaceFirst(RegExp(r'\.git$'), '')
        .split(RegExp(r'[/:]'))
        .where((s) => s.isNotEmpty)
        .toList();
    final tail = parts.length >= 2
        ? '${parts[parts.length - 2]}-${parts.last}'
        : (parts.isEmpty ? 'module' : parts.last);
    return _safeName(tail);
  }

  @override
  String toString() => url;
}

/// A folder or file already on this machine: nothing to download.
class LocalSource extends QmlSource {
  const LocalSource(this.path);
  final String path;

  @override
  String get name => path.substring(path.lastIndexOf('/') + 1);

  @override
  String toString() => path;
}

String _safeName(String s) {
  final cleaned = s.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
  final trimmed = cleaned.replaceAll(RegExp(r'^[-.]+|[-.]+$'), '');
  return trimmed.isEmpty ? 'module' : trimmed;
}

String _fileName(String s) {
  final name = _safeName(Uri.decodeComponent(s));
  return name.endsWith('.qml') ? name : '$name.qml';
}

final _slug = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

/// What a pasted line names, or null where it names nothing this can fetch.
QmlSource? parseQmlSource(String input, {Map<String, String>? environment}) {
  var text = input.trim();
  if (text.isEmpty) return null;
  final home = (environment ?? Platform.environment)['HOME'] ?? '/';
  if (text == '~' || text.startsWith('~/')) text = '$home${text.substring(1)}';
  if (text.startsWith('/')) return LocalSource(text);
  if (text.startsWith('file://')) {
    return LocalSource(Uri.parse(text).toFilePath());
  }
  // `owner/repo`, as GitHub is usually named in passing.
  final short = text.split('/');
  if (short.length == 2 && short.every(_slug.hasMatch)) {
    return GithubSource(short[0], _stripGit(short[1]));
  }
  if (text.startsWith('git@') || text.startsWith('ssh://')) {
    return GitSource(text);
  }
  if (!text.contains('://')) text = 'https://$text';
  final Uri uri;
  try {
    uri = Uri.parse(text);
  } on FormatException {
    return null;
  }
  if (uri.host.isEmpty || !(uri.scheme == 'https' || uri.scheme == 'http')) {
    return uri.scheme == 'git' ? GitSource(text) : null;
  }
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  if (host == 'github.com' && segments.length >= 2) {
    final owner = segments[0], repo = _stripGit(segments[1]);
    if (!_slug.hasMatch(owner) || !_slug.hasMatch(repo)) return null;
    // …/tree/<ref>/<folder> and …/blob/<ref>/<file>.
    if (segments.length >= 4 &&
        (segments[2] == 'tree' || segments[2] == 'blob')) {
      final rest = segments.sublist(4).join('/');
      return GithubSource(owner, repo,
          ref: segments[3], path: rest.isEmpty ? null : rest);
    }
    return GithubSource(owner, repo);
  }
  if (host == 'raw.githubusercontent.com' && segments.length >= 4) {
    // The whole repository rather than the one file: a widget is rarely
    // without the files beside it.
    var rest = segments.sublist(2);
    if (rest.length > 2 && rest[0] == 'refs' && rest[1] == 'heads') {
      rest = rest.sublist(2);
    }
    if (rest.length < 2) return null;
    return GithubSource(segments[0], segments[1],
        ref: rest.first, path: rest.sublist(1).join('/'));
  }
  if (segments.isNotEmpty && segments.last.toLowerCase().endsWith('.qml')) {
    return FileUrlSource(uri);
  }
  if (segments.length >= 2) return GitSource(text);
  return null;
}

String _stripGit(String repo) => repo.replaceFirst(RegExp(r'\.git$'), '');

// ---------------------------------------------------------------------------
// Unpacking
// ---------------------------------------------------------------------------

class QmlFetchException implements Exception {
  QmlFetchException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// How much one download may be, compressed, and how much it may unpack to:
/// a shell configuration is a few hundred kilobytes, and this is not the
/// place to find out that a link was to something else.
const int kQmlArchiveLimit = 64 * 1024 * 1024;
const int kQmlUnpackedLimit = 256 * 1024 * 1024;
const int kQmlFileCountLimit = 20000;

String _field(Uint8List block, int start, int length) {
  var end = start;
  while (end < start + length && block[end] != 0) {
    end++;
  }
  return utf8.decode(block.sublist(start, end), allowMalformed: true);
}

int _octal(Uint8List block, int start, int length) {
  final text = _field(block, start, length).trim();
  return text.isEmpty ? 0 : (int.tryParse(text, radix: 8) ?? 0);
}

/// A path out of an archive, made safe to write under a directory: no
/// leading slash, no `..`, and the archive's own top folder taken off.
/// Null where nothing safe is left.
String? safeArchivePath(String name, {bool stripFirst = true}) {
  final parts =
      name.split('/').where((s) => s.isNotEmpty && s != '.').toList();
  if (parts.any((s) => s == '..')) return null;
  if (stripFirst) {
    if (parts.length < 2) return null;
    parts.removeAt(0);
  }
  if (parts.isEmpty || parts.first == '.git') return null;
  return parts.join('/');
}

/// Unpacks a tar archive's regular files under [into], which must exist.
/// Links are left out — a link is the one entry that can point outside the
/// folder it is unpacked in. Returns how many files were written.
int extractTar(Uint8List tar, String into, {bool stripFirst = true}) {
  var offset = 0;
  var written = 0;
  var total = 0;
  String? longName;
  while (offset + 512 <= tar.length) {
    final header = Uint8List.sublistView(tar, offset, offset + 512);
    offset += 512;
    if (header.every((b) => b == 0)) break;
    final size = _octal(header, 124, 12);
    final type = header[156];
    final dataStart = offset;
    offset += (size + 511) ~/ 512 * 512;
    if (dataStart + size > tar.length) {
      throw QmlFetchException('The archive is cut short');
    }
    Uint8List data() => Uint8List.sublistView(tar, dataStart, dataStart + size);
    // 'L': the next entry's name, where it is too long for a header.
    if (type == 0x4c) {
      longName = utf8.decode(data(), allowMalformed: true).split('\x00').first;
      continue;
    }
    // 'x': the next entry's attributes, as `<length> key=value\n` records.
    if (type == 0x78) {
      final records = utf8.decode(data(), allowMalformed: true);
      final match = RegExp(r'(?:^|\n)\d+ path=([^\n]*)').firstMatch(records);
      if (match != null) longName = match[1];
      continue;
    }
    if (type == 0x67) continue; // 'g': attributes of the archive itself.
    var name = longName;
    longName = null;
    if (name == null) {
      final prefix = _field(header, 345, 155);
      final short = _field(header, 0, 100);
      name = prefix.isEmpty ? short : '$prefix/$short';
    }
    // A regular file is '0' or, in old archives, NUL.
    if (type != 0x30 && type != 0) continue;
    final path = safeArchivePath(name, stripFirst: stripFirst);
    if (path == null) continue;
    total += size;
    if (++written > kQmlFileCountLimit || total > kQmlUnpackedLimit) {
      throw QmlFetchException('The archive is too large to be a shell '
          'configuration');
    }
    final file = File('$into/$path');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data());
  }
  return written;
}

/// Inflates [compressed], giving up past [limit]: a few
/// kilobytes can be written to inflate to more than there is memory for,
/// and the limit has to be met before the bytes exist, not after.
Uint8List gunzipBounded(Uint8List compressed, {int limit = kQmlUnpackedLimit}) {
  final out = BytesBuilder(copy: false);
  var total = 0;
  final input = gzip.decoder.startChunkedConversion(_CountingSink((chunk) {
    total += chunk.length;
    if (total > limit) {
      throw QmlFetchException('The archive is too large to be a shell '
          'configuration');
    }
    out.add(chunk);
  }));
  try {
    // In pieces, so the limit is checked as it inflates.
    const step = 64 * 1024;
    for (var at = 0; at < compressed.length; at += step) {
      final end = at + step < compressed.length ? at + step : compressed.length;
      input.add(Uint8List.sublistView(compressed, at, end));
    }
    input.close();
  } on FormatException {
    throw QmlFetchException('The download is not an archive');
  }
  return out.takeBytes();
}

class _CountingSink implements Sink<List<int>> {
  _CountingSink(this._add);
  final void Function(List<int> chunk) _add;

  @override
  void add(List<int> data) => _add(data);

  @override
  void close() {}
}

int _extractTarGz((Uint8List, String) job) =>
    extractTar(gunzipBounded(job.$1), job.$2);

// ---------------------------------------------------------------------------
// Fetching
// ---------------------------------------------------------------------------

/// What a fetch left on disk.
class QmlDownload {
  QmlDownload(this.directory, this.source, {this.selected});

  /// The folder to look for modules in.
  final String directory;
  final QmlSource source;

  /// The file or folder the link pointed at, absolute, where it named one.
  final String? selected;
}

/// The name of the note a download leaves in its folder: where it came from.
const String kQmlSourceNote = '.moonswing-source.json';

typedef GitRunner = Future<ProcessResult> Function(List<String> arguments);

class QmlFetcher {
  QmlFetcher({
    http.Client? client,
    String? directory,
    GitRunner? git,
    bool inline = false,
  })  : _client = client,
        directory = directory ?? qmlModulesDirectory(),
        _git = git ?? ((arguments) => Process.run('git', arguments)),
        _inline = inline;

  final http.Client? _client;

  /// Where downloads go: `qml/` in the config directory.
  final String directory;
  final GitRunner _git;

  /// Unpack on the calling isolate — for a test under fake async, where an
  /// isolate's answer never arrives.
  final bool _inline;

  Future<QmlDownload> fetch(QmlSource source) async {
    switch (source) {
      case LocalSource(:final path):
        final type = FileSystemEntity.typeSync(path);
        if (type == FileSystemEntityType.directory) {
          return QmlDownload(path, source);
        }
        if (type == FileSystemEntityType.file) {
          return QmlDownload(File(path).parent.path, source, selected: path);
        }
        throw QmlFetchException('Nothing at $path');
      case FileUrlSource(:final url):
        final bytes = await _get(url);
        Directory(directory).createSync(recursive: true);
        final target = File('$directory/${source.name}');
        // A file of that name that is not this one is the user's own.
        if (target.existsSync() &&
            !_sameBytes(target.readAsBytesSync(), bytes)) {
          throw QmlFetchException('${target.path} is already there and is '
              'different; move it aside to download this one');
        }
        target.writeAsBytesSync(bytes);
        return QmlDownload(directory, source, selected: target.path);
      case GithubSource():
        final bytes = await _get(source.archive,
            missing: 'No repository at $source, or it is private');
        final target = await _replace(source, (into) async {
          final job = (bytes, into);
          final count = _inline
              ? _extractTarGz(job)
              : await Isolate.run(() => _extractTarGz(job));
          if (count == 0) {
            throw QmlFetchException('$source has no files in it');
          }
        });
        final path = source.path;
        final selected = path == null ? null : '$target/$path';
        if (selected != null &&
            FileSystemEntity.typeSync(selected) ==
                FileSystemEntityType.notFound) {
          throw QmlFetchException('$source has no $path');
        }
        return QmlDownload(target, source, selected: selected);
      case GitSource(:final url):
        final target = await _replace(source, (into) async {
          final ProcessResult result;
          try {
            result = await _git(['clone', '--depth', '1', '--', url, into]);
          } on ProcessException {
            throw QmlFetchException('Fetching $url needs git, which is not '
                'installed (package: git)');
          }
          if (result.exitCode != 0) {
            final said = '${result.stderr}'.trim().split('\n').last;
            throw QmlFetchException(
                'git could not fetch $url${said.isEmpty ? '' : ': $said'}');
          }
          final dotGit = Directory('$into/.git');
          if (dotGit.existsSync()) dotGit.deleteSync(recursive: true);
        });
        return QmlDownload(target, source);
    }
  }

  /// Fills a fresh folder beside where [source] goes and swaps it in, so a
  /// download that fails half way leaves what was there before.
  Future<String> _replace(
      QmlSource source, Future<void> Function(String into) fill) async {
    final target = '$directory/${_safeName(source.name)}';
    // Only a folder this made is ever replaced: one without the note is
    // something the user put there.
    if (Directory(target).existsSync() &&
        !File('$target/$kQmlSourceNote').existsSync()) {
      throw QmlFetchException('$target is already there and was not '
          'downloaded by Moonswing; move it aside to download $source');
    }
    final staging = Directory('$directory/.${_safeName(source.name)}.$pid.tmp');
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);
    try {
      await fill(staging.path);
      File('${staging.path}/$kQmlSourceNote').writeAsStringSync(jsonEncode({
        'source': '$source',
        if (source is GithubSource && source.ref != null) 'ref': source.ref,
        'fetched': DateTime.now().toUtc().toIso8601String(),
      }));
      final old = Directory(target);
      if (old.existsSync()) old.deleteSync(recursive: true);
      staging.renameSync(target);
    } catch (_) {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      rethrow;
    }
    return target;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<Uint8List> _get(Uri url, {String? missing}) async {
    final client = _client ?? http.Client();
    try {
      final response = await client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 404) {
        throw QmlFetchException(missing ?? 'Nothing at $url');
      }
      if (response.statusCode != 200) {
        throw QmlFetchException(
            '${url.host} answered ${response.statusCode}');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        builder.add(chunk);
        if (builder.length > kQmlArchiveLimit) {
          throw QmlFetchException('The download is too large to be a shell '
              'configuration');
        }
      }
      return builder.takeBytes();
    } on SocketException catch (e) {
      throw QmlFetchException('Cannot reach ${url.host}: ${e.message}');
    } on http.ClientException catch (e) {
      throw QmlFetchException('Cannot reach ${url.host}: ${e.message}');
    } on TimeoutException {
      throw QmlFetchException('${url.host} did not answer');
    } finally {
      if (_client == null) client.close();
    }
  }
}

// ---------------------------------------------------------------------------
// Which files are modules
// ---------------------------------------------------------------------------

enum QmlFileKind {
  /// An item: a clock, a battery, a row of them.
  widget,

  /// A whole bar — a window, or a scope that makes one.
  bar,
}

class QmlCandidate {
  QmlCandidate({
    required this.path,
    required this.relative,
    required this.rootType,
    required this.kind,
    required this.missing,
    required this.score,
  });

  final String path;

  /// The path under the folder that was scanned.
  final String relative;
  final String rootType;
  final QmlFileKind kind;

  /// The modules it imports that the engine does not have.
  final List<String> missing;
  final int score;

  /// The file's name, without `.qml`.
  String get name {
    final file = relative.substring(relative.lastIndexOf('/') + 1);
    return file.endsWith('.qml') ? file.substring(0, file.length - 4) : file;
  }

  /// The folder it is in, for a row's second line.
  String get folder {
    final slash = relative.lastIndexOf('/');
    return slash < 0 ? '' : relative.substring(0, slash);
  }

  /// The layout entry that names this file.
  String get key => qmlModuleKey(path);
}

final _comments = RegExp(r'//[^\n]*|/\*[\s\S]*?\*/');
final _import = RegExp(r'^\s*import\s+([A-Za-z_][\w.]*)', multiLine: true);
final _root = RegExp(r'^\s*([A-Z][\w.]*)\s*\{', multiLine: true);
final _likelyPath = RegExp(r'(^|/)(bar|widgets?|modules?|components?)(/|$)',
    caseSensitive: false);

/// Roots that hold other things and draw nothing themselves.
const _holders = {
  'Scope', 'ShellRoot', 'Variants', 'QtObject', 'Singleton', 'Reloadable', //
  'LazyLoader',
};
const _windows = {'PanelWindow', 'WlrLayershell'};

/// Roots a bar cannot show: a window of its own, or nothing visual at all.
const _unshowable = {
  'FloatingWindow', 'PopupWindow', 'Window', 'ApplicationWindow', //
  'WlSessionLock', 'Timer', 'Process', 'Connections', 'ListModel',
};

/// What kind of module one document is, or null where it is not one: a
/// singleton, a script, a window of its own.
QmlCandidate? classifyQmlFile(String path, String relative, String source,
    {required bool Function(String module) knowsModule}) {
  final text = source.replaceAll(_comments, '');
  if (RegExp(r'^\s*pragma\s+Singleton\b', multiLine: true).hasMatch(text)) {
    return null;
  }
  final rootMatch = _root.firstMatch(text);
  if (rootMatch == null) return null;
  final root = rootMatch[1]!.split('.').last;
  if (_unshowable.contains(root)) return null;
  final QmlFileKind kind;
  if (_windows.contains(root)) {
    kind = QmlFileKind.bar;
  } else if (_holders.contains(root)) {
    if (!RegExp(r'\b(PanelWindow|WlrLayershell)\b').hasMatch(text)) return null;
    kind = QmlFileKind.bar;
  } else {
    kind = QmlFileKind.widget;
  }
  final missing = <String>{
    for (final m in _import.allMatches(text))
      if (m[1] != 'qs' && !m[1]!.startsWith('qs.') && !knowsModule(m[1]!))
        m[1]!,
  }.toList()
    ..sort();
  final depth = '/'.allMatches(relative).length;
  final score = (kind == QmlFileKind.widget ? 4 : 2) +
      (_likelyPath.hasMatch(relative) ? 3 : 0) -
      (missing.isEmpty ? 0 : 3) -
      (depth > 4 ? 1 : 0);
  return QmlCandidate(
    path: path,
    relative: relative,
    rootType: root,
    kind: kind,
    missing: missing,
    score: score,
  );
}

/// The modules under [directory], likeliest first.
///
/// Read from each file's first lines only — its imports and what its root
/// is — so a folder of a thousand files is a thousand short reads, and no
/// document is run to be listed.
List<QmlCandidate> scanQmlModules(String directory,
    {required bool Function(String module) knowsModule, int limit = 5000}) {
  final root = Directory(directory);
  final found = <QmlCandidate>[];
  var seen = 0;
  void walk(Directory dir, String prefix) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final entity in entries) {
      if (seen >= limit) return;
      final name = entity.path.substring(entity.path.lastIndexOf('/') + 1);
      if (name.startsWith('.') || name == 'node_modules') continue;
      if (entity is Directory) {
        walk(entity, '$prefix$name/');
      } else if (entity is File && name.endsWith('.qml')) {
        seen++;
        final String head;
        try {
          final file = entity.openSync();
          try {
            head = utf8.decode(file.readSync(16 * 1024), allowMalformed: true);
          } finally {
            file.closeSync();
          }
        } on FileSystemException {
          continue;
        }
        final candidate = classifyQmlFile(entity.path, '$prefix$name', head,
            knowsModule: knowsModule);
        if (candidate != null) found.add(candidate);
      }
    }
  }

  walk(root, '');
  found.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.relative.compareTo(b.relative);
  });
  return found;
}

/// The downloads already in [directory]: each folder that carries a note of
/// where it came from, by name.
List<String> listQmlDownloads(String directory) {
  try {
    return [
      for (final entity in Directory(directory).listSync(followLinks: false))
        if (entity is Directory &&
            File('${entity.path}/$kQmlSourceNote').existsSync())
          entity.path,
    ]..sort();
  } on FileSystemException {
    return const [];
  }
}
