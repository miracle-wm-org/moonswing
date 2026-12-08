// The types a file chooser is asked to show.

import 'package:moonfile/files/mime.dart';
import 'package:moonfile/files/paths.dart';

/// A named set of files a chooser will show. One that names nothing —
/// [all] — matches every file.
///
/// Three ways to name a type, because three callers ask. The shell's own
/// surfaces know [extensions] (`.png`); a program asking through the desktop
/// portal sends [globs] (`*.png`) and [mimeTypes] (`image/*`), and a file
/// matches when any of the three does.
class FilePickerFilter {
  const FilePickerFilter({
    required this.label,
    this.extensions = const {},
    this.globs = const [],
    this.mimeTypes = const [],
  });

  final String label;

  /// With a leading dot, matched case-insensitively.
  final Set<String> extensions;
  final List<String> globs;
  final List<String> mimeTypes;

  bool get matchesEverything =>
      extensions.isEmpty && globs.isEmpty && mimeTypes.isEmpty;

  /// Two filters naming the same files under the same label are one filter:
  /// a request's own equality, and a chooser telling which filter it is on,
  /// both compare them.
  @override
  bool operator ==(Object other) =>
      other is FilePickerFilter &&
      other.label == label &&
      other.extensions.length == extensions.length &&
      other.extensions.containsAll(extensions) &&
      _sameList(other.globs, globs) &&
      _sameList(other.mimeTypes, mimeTypes);

  @override
  int get hashCode => Object.hash(
    label,
    extensions.length,
    Object.hashAll(globs),
    Object.hashAll(mimeTypes),
  );

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Whether [path] passes this filter, judged by its name alone.
  bool matches(String path) {
    if (matchesEverything) return true;
    final name = basenameOf(path);
    if (extensions.isNotEmpty) {
      final lower = name.toLowerCase();
      final dot = lower.lastIndexOf('.');
      if (dot >= 0 && extensions.contains(lower.substring(dot))) return true;
      // `.tar.gz` and its kind, which the last dot alone would miss.
      if (extensions.any((e) => e.indexOf('.', 1) > 0 && lower.endsWith(e))) {
        return true;
      }
    }
    for (final glob in globs) {
      if (glob == '*' || globToRegExp(glob).hasMatch(name)) return true;
    }
    if (mimeTypes.isNotEmpty) {
      final type = MimeDatabase.instance.typeOf(name);
      if (type != null && mimeTypes.any((p) => mimeMatches(type, p))) {
        return true;
      }
    }
    return false;
  }

  /// Pictures: the formats the shell can draw as a wallpaper.
  static const FilePickerFilter images = FilePickerFilter(
    label: 'Images',
    extensions: {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'},
  );

  /// Videos the shell can play behind a surface.
  static const FilePickerFilter videos = FilePickerFilter(
    label: 'Videos',
    extensions: {'.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4v'},
  );

  /// Images *and* videos, for wallpapers that accept either.
  static const FilePickerFilter wallpapers = FilePickerFilter(
    label: 'Images & video',
    extensions: {
      '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', //
      '.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4v',
    },
  );

  /// Desktop entries, for pinning an application to the desktop grid.
  static const FilePickerFilter desktopEntries = FilePickerFilter(
    label: 'Applications',
    extensions: {'.desktop'},
  );

  /// Matches everything, for a chooser that should not constrain by type.
  static const FilePickerFilter all = FilePickerFilter(label: 'All files');

  /// A filter from one command-line argument: `Label:pattern,pattern`, each
  /// pattern a glob (`*.png`), an extension (`.png`) or a MIME type
  /// (`image/*`). A bare `pattern,pattern` is labelled by its patterns.
  /// Null when nothing in [spec] is a pattern.
  static FilePickerFilter? parse(String spec) {
    final colon = spec.indexOf(':');
    // A colon inside a pattern is not a label's: MIME types and globs have
    // none, so the first one is the separator.
    final label = colon < 0 ? '' : spec.substring(0, colon).trim();
    final rest = colon < 0 ? spec : spec.substring(colon + 1);
    final extensions = <String>{};
    final globs = <String>[];
    final mimeTypes = <String>[];
    for (final raw in rest.split(',')) {
      final pattern = raw.trim();
      if (pattern.isEmpty) continue;
      if (pattern.startsWith('.') && !pattern.contains('*')) {
        extensions.add(pattern.toLowerCase());
      } else if (pattern.contains('/')) {
        mimeTypes.add(pattern);
      } else {
        globs.add(pattern);
      }
    }
    if (extensions.isEmpty && globs.isEmpty && mimeTypes.isEmpty) {
      return rest.trim() == '' && label.isEmpty ? null : all.relabelled(label);
    }
    return FilePickerFilter(
      label: label.isEmpty ? rest.trim() : label,
      extensions: extensions,
      globs: globs,
      mimeTypes: mimeTypes,
    );
  }

  /// This filter under another name; its own when [label] is empty.
  FilePickerFilter relabelled(String label) => label.isEmpty
      ? this
      : FilePickerFilter(
          label: label,
          extensions: extensions,
          globs: globs,
          mimeTypes: mimeTypes,
        );
}
