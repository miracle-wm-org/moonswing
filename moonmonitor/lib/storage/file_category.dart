// What kind of thing a file is, told from its name — the "what is taking up
// the space" half of the breakdown, beside the "where".
//
// By extension, never content: the answer is wanted for every file a scan
// passes, and the scan's whole budget per file is one `statx`. The extension
// is never made into a string either — its bytes are lower-cased and packed
// into one integer where they lie in the directory buffer, and looked up in a
// table keyed by integer. Flutter-free.

import 'dart:typed_data';

/// The kinds a scan sorts files into, in the order they are drawn and
/// coloured. The order is fixed: a category keeps its colour whichever others
/// a scan found.
enum FileCategory {
  videos('Videos'),
  images('Images'),
  audio('Audio'),
  documents('Documents'),
  archives('Archives & disk images'),
  code('Code & data'),
  apps('Apps & libraries'),

  /// Everything the table does not name, and what is not a regular file at
  /// all: folders' own blocks, links, sockets.
  other('Other');

  const FileCategory(this.label);

  final String label;
}

const Map<FileCategory, List<String>> _extensions = {
  FileCategory.videos: [
    'mp4',
    'mkv',
    'mov',
    'avi',
    'webm',
    'm4v',
    'wmv',
    'flv',
    'mpg',
    'mpeg',
    'ts',
    'm2ts',
    'vob',
    'ogv',
    '3gp',
    'mts',
  ],
  FileCategory.images: [
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'heic',
    'heif',
    'avif',
    'bmp',
    'tif',
    'tiff',
    'svg',
    'ico',
    'raw',
    'cr2',
    'cr3',
    'nef',
    'arw',
    'dng',
    'orf',
    'rw2',
    'psd',
    'xcf',
    'kra',
    'jxl',
    'exr',
    'hdr',
  ],
  FileCategory.audio: [
    'mp3',
    'flac',
    'wav',
    'ogg',
    'opus',
    'm4a',
    'aac',
    'wma',
    'aiff',
    'aif',
    'ape',
    'mid',
    'midi',
    'm4b',
  ],
  FileCategory.documents: [
    'pdf',
    'doc',
    'docx',
    'odt',
    'rtf',
    'txt',
    'md',
    'tex',
    'epub',
    'mobi',
    'azw3',
    'djvu',
    'xls',
    'xlsx',
    'ods',
    'csv',
    'ppt',
    'pptx',
    'odp',
    'pages',
    'numbers',
    'key',
    'eml',
    'mbox',
    'log',
  ],
  FileCategory.archives: [
    'zip',
    'tar',
    'gz',
    'tgz',
    'bz2',
    'xz',
    'zst',
    '7z',
    'rar',
    'lz4',
    'lzma',
    'cab',
    'cpio',
    'iso',
    'img',
    'qcow2',
    'qcow',
    'vdi',
    'vmdk',
    'vhd',
    'vhdx',
    'dmg',
    'squashfs',
    'bak',
    'pack',
  ],
  FileCategory.code: [
    'c',
    'h',
    'cc',
    'cpp',
    'hpp',
    'rs',
    'go',
    'py',
    'js',
    'mjs',
    'ts',
    'tsx',
    'jsx',
    'dart',
    'java',
    'kt',
    'swift',
    'rb',
    'php',
    'cs',
    'lua',
    'sh',
    'pl',
    'html',
    'htm',
    'css',
    'scss',
    'json',
    'yaml',
    'yml',
    'toml',
    'xml',
    'sql',
    'db',
    'sqlite',
    'sqlite3',
    'map',
    'ipynb',
    'parquet',
    'proto',
    'wasm',
    'pyc',
    'class',
    'o',
    'a',
    'rlib',
    'rmeta',
    'lock',
    'bin',
    'dat',
    'gguf',
    'onnx',
    'pt',
    'ckpt',
    'npy',
    'npz',
    'h5',
  ],
  FileCategory.apps: [
    'so',
    'deb',
    'rpm',
    'appimage',
    'flatpak',
    'snap',
    'exe',
    'dll',
    'msi',
    'jar',
    'apk',
    'ko',
    'dylib',
    'whl',
    'gem',
    'node',
    'efi',
    'pak',
  ],
};

/// The longest extension the table can hold: eight bytes fill one integer.
const int kMaxPackedExtension = 8;

/// An extension's lower-cased ASCII bytes, first byte lowest. `ts` is in two
/// lists (a video stream, TypeScript); the later one — code — wins, which is
/// the right call wherever there are thousands of them.
final Map<int, int> _byPackedExtension = () {
  final table = <int, int>{};
  for (final entry in _extensions.entries) {
    for (final extension in entry.value) {
      assert(extension.length <= kMaxPackedExtension);
      var packed = 0;
      for (var i = 0; i < extension.length; i++) {
        packed |= extension.codeUnitAt(i) << (8 * i);
      }
      table[packed] = entry.key.index;
    }
  }
  return table;
}();

final int _otherIndex = FileCategory.other.index;

/// The [FileCategory] index of the file whose name is the [length] bytes at
/// [start] in [bytes]. No allocation: this runs once per file scanned.
int categoryIndexOfName(Uint8List bytes, int start, int length) {
  final end = start + length;
  // The last dot, but not a leading one: `.bashrc` has no extension.
  var dot = -1;
  final floor = end - kMaxPackedExtension - 1;
  for (var i = end - 1; i > start && i >= floor; i--) {
    if (bytes[i] == 0x2E) {
      dot = i;
      break;
    }
  }
  if (dot < 0 || dot == end - 1) return _otherIndex;
  var packed = 0;
  var shift = 0;
  for (var i = dot + 1; i < end; i++) {
    var byte = bytes[i];
    if (byte >= 0x41 && byte <= 0x5A) byte |= 0x20;
    packed |= byte << shift;
    shift += 8;
  }
  return _byPackedExtension[packed] ?? _otherIndex;
}

/// [categoryIndexOfName] for a name already a string — the largest-files
/// list's icons, and tests.
FileCategory categoryOfName(String name) {
  final bytes = Uint8List.fromList(name.codeUnits);
  return FileCategory.values[categoryIndexOfName(bytes, 0, bytes.length)];
}
