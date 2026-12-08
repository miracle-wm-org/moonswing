// What a chooser is asked for — by a settings page, by the shell's root, by
// `moonfile --pick` and, through that, by any application that asks the
// desktop portal for a file.

import 'package:flutter/foundation.dart';

import 'package:moonfile/files/file_filter.dart';

@immutable
class FilePickerRequest {
  const FilePickerRequest({
    this.filters = const [],
    this.allowMultiple = true,
    this.allowDirectories = false,
    this.directoriesOnly = false,
    this.save = false,
    this.suggestedName,
    this.initialDirectory,
    this.title,
    this.acceptLabel,
  });

  /// The kinds of file offered, the first one applied to begin with. Empty
  /// offers every file.
  final List<FilePickerFilter> filters;

  /// Whether more than one thing can be chosen. Never while [save].
  final bool allowMultiple;

  /// Whether a folder is an answer as well as a file: a selected folder is
  /// chosen rather than opened, and with nothing selected the folder being
  /// shown is.
  final bool allowDirectories;

  /// A chooser for folders alone: files are not shown.
  final bool directoriesOnly;

  /// A chooser for where to write: the answer is one path, which need not
  /// exist yet, and an existing one is asked about first.
  final bool save;

  /// The name a [save] starts with.
  final String? suggestedName;

  /// Where the chooser opens. A file's path opens its folder with the file
  /// selected. Null is the home folder.
  final String? initialDirectory;

  /// What the chooser is headed with; null for one worded from the flags.
  final String? title;

  /// What the button that answers says; null for one worded from the flags.
  final String? acceptLabel;

  bool get choosesFolders => allowDirectories || directoriesOnly;
  bool get multiple => allowMultiple && !save;

  String get effectiveTitle =>
      title ??
      (save
          ? 'Save as'
          : directoriesOnly
          ? (multiple ? 'Select folders' : 'Select a folder')
          : (multiple ? 'Select files' : 'Select a file'));

  @override
  bool operator ==(Object other) =>
      other is FilePickerRequest &&
      listEquals(other.filters, filters) &&
      other.allowMultiple == allowMultiple &&
      other.allowDirectories == allowDirectories &&
      other.directoriesOnly == directoriesOnly &&
      other.save == save &&
      other.suggestedName == suggestedName &&
      other.initialDirectory == initialDirectory &&
      other.title == title &&
      other.acceptLabel == acceptLabel;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(filters),
    allowMultiple,
    allowDirectories,
    directoriesOnly,
    save,
    suggestedName,
    initialDirectory,
    title,
    acceptLabel,
  );
}
