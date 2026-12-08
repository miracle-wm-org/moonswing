// What an entry is drawn as and called: its glyph, the word for its kind, and
// how its size and dates are spelled.

import 'package:moonswing_host/format.dart';
import 'package:moonswing_host/moonswing_host.dart';

import 'package:moonfile/files/file_entry.dart';
import 'package:moonfile/files/paths.dart';

/// The family a file belongs to, told by its extension.
enum FileFamily {
  image('Image', MoonswingGlyph.fileImage),
  video('Video', MoonswingGlyph.fileVideo),
  audio('Audio', MoonswingGlyph.fileAudio),
  pdf('PDF document', MoonswingGlyph.filePdf),
  archive('Archive', MoonswingGlyph.fileArchive),
  text('Text', MoonswingGlyph.fileText),
  code('Source code', MoonswingGlyph.fileCode),
  other('File', MoonswingGlyph.file);

  const FileFamily(this.label, this.glyph);

  final String label;
  final MoonswingGlyph glyph;
}

const Map<String, FileFamily> _kFamilies = {
  '.jpg': FileFamily.image,
  '.jpeg': FileFamily.image,
  '.png': FileFamily.image,
  '.webp': FileFamily.image,
  '.gif': FileFamily.image,
  '.bmp': FileFamily.image,
  '.svg': FileFamily.image,
  '.tiff': FileFamily.image,
  '.tif': FileFamily.image,
  '.ico': FileFamily.image,
  '.heic': FileFamily.image,
  '.avif': FileFamily.image,
  '.mp4': FileFamily.video,
  '.mkv': FileFamily.video,
  '.webm': FileFamily.video,
  '.mov': FileFamily.video,
  '.avi': FileFamily.video,
  '.m4v': FileFamily.video,
  '.mp3': FileFamily.audio,
  '.flac': FileFamily.audio,
  '.wav': FileFamily.audio,
  '.ogg': FileFamily.audio,
  '.m4a': FileFamily.audio,
  '.opus': FileFamily.audio,
  '.pdf': FileFamily.pdf,
  '.zip': FileFamily.archive,
  '.tar': FileFamily.archive,
  '.gz': FileFamily.archive,
  '.xz': FileFamily.archive,
  '.7z': FileFamily.archive,
  '.rar': FileFamily.archive,
  '.bz2': FileFamily.archive,
  '.zst': FileFamily.archive,
  '.deb': FileFamily.archive,
  '.rpm': FileFamily.archive,
  '.snap': FileFamily.archive,
  '.iso': FileFamily.archive,
  '.txt': FileFamily.text,
  '.md': FileFamily.text,
  '.rst': FileFamily.text,
  '.log': FileFamily.text,
  '.odt': FileFamily.text,
  '.doc': FileFamily.text,
  '.docx': FileFamily.text,
  '.rtf': FileFamily.text,
  '.csv': FileFamily.text,
  '.ics': FileFamily.text,
  '.dart': FileFamily.code,
  '.js': FileFamily.code,
  '.ts': FileFamily.code,
  '.py': FileFamily.code,
  '.c': FileFamily.code,
  '.cc': FileFamily.code,
  '.cpp': FileFamily.code,
  '.h': FileFamily.code,
  '.hpp': FileFamily.code,
  '.rs': FileFamily.code,
  '.go': FileFamily.code,
  '.java': FileFamily.code,
  '.kt': FileFamily.code,
  '.rb': FileFamily.code,
  '.sh': FileFamily.code,
  '.html': FileFamily.code,
  '.css': FileFamily.code,
  '.json': FileFamily.code,
  '.yaml': FileFamily.code,
  '.yml': FileFamily.code,
  '.toml': FileFamily.code,
  '.xml': FileFamily.code,
  '.conf': FileFamily.code,
  '.ini': FileFamily.code,
  '.desktop': FileFamily.code,
};

/// The family of the file at [path].
FileFamily familyOf(String path) =>
    _kFamilies[extensionOf(path)] ?? FileFamily.other;

/// The glyph for a file, keyed on its extension.
MoonswingGlyph iconForFile(String path) => familyOf(path).glyph;

/// The glyph for [entry]: a folder's, or its file family's.
MoonswingGlyph iconForEntry(FileEntry entry) =>
    entry.isDirectory ? MoonswingGlyph.folderFilled : iconForFile(entry.name);

/// The formats the engine decodes, which is what a thumbnail can be made of.
const Set<String> _kThumbnailExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
  '.gif',
  '.bmp',
};

/// Whether [entry] is drawn as its own picture rather than a glyph.
bool hasThumbnail(FileEntry entry) =>
    !entry.isDirectory &&
    !entry.isBroken &&
    _kThumbnailExtensions.contains(entry.extension);

/// What [entry] is, in a word or two, for the kind column and Properties.
String kindLabel(FileEntry entry) {
  if (entry.isBroken) return 'Broken link';
  final kind = entry.isDirectory ? 'Folder' : familyOf(entry.name).label;
  return entry.isSymlink ? 'Link to ${kind.toLowerCase()}' : kind;
}

/// The size column: a folder says so, an unreadable entry says nothing, and
/// a file gets `formatBytes` — every Moonswing app's one byte formatter.
String formatEntrySize(FileEntry entry) {
  if (entry.isDirectory) return 'Folder';
  if (entry.size < 0) return '';
  return formatBytes(entry.size);
}

/// The modified column: `14:32` for something changed today, `2026-08-26`
/// otherwise.
///
/// ISO rather than `26 Aug` because this is a column of dates read against
/// each other, where sortable order and a fixed width are worth more.
String formatEntryModified(DateTime when, {required DateTime now}) {
  String two(int n) => n.toString().padLeft(2, '0');
  if (when.year == now.year && when.month == now.month && when.day == now.day) {
    return '${two(when.hour)}:${two(when.minute)}';
  }
  return '${when.year}-${two(when.month)}-${two(when.day)}';
}

/// A date and time in full, for Properties.
String formatFullDate(DateTime when) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${when.year}-${two(when.month)}-${two(when.day)} '
      '${two(when.hour)}:${two(when.minute)}';
}

/// Permission bits as `ls -l` spells them: `rwxr-xr-x`.
String formatMode(int mode) {
  const letters = 'rwxrwxrwx';
  final out = StringBuffer();
  for (var i = 0; i < 9; i++) {
    out.write(mode & (1 << (8 - i)) != 0 ? letters[i] : '-');
  }
  return out.toString();
}
