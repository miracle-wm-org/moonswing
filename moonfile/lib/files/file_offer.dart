// The forms files are handed to another program in — by the clipboard, and
// by a drag out of the window. Plain strings; the GTK half is elsewhere.
//
// One form is not enough, because no two kinds of program read the same
// one. GTK's file managers copy files as `x-special/gnome-copied-files`,
// which alone says whether they were cut; everything else that takes files —
// VS Code and every other Chromium or Electron application, Zed, Qt, GTK 4 —
// reads `text/uri-list`; KDE says a uri-list was cut with a type of its own;
// and a terminal or an editor's text takes the paths as text.

/// A form files are offered in.
enum FileOfferKind {
  /// `x-special/gnome-copied-files`: `copy` or `cut`, then an address a line.
  copiedFiles,

  /// `text/uri-list`: one `file://` address a line.
  uriList,

  /// The paths, one a line, as text.
  text,

  /// `application/x-kde-cutselection`: `1` when the uri-list was cut.
  kdeCut,
}

/// The MIME type GTK's file managers copy files as.
const String kCopiedFilesType = 'x-special/gnome-copied-files';

const String kUriListType = 'text/uri-list';

/// The type KDE's file managers mark a cut with.
const String kKdeCutType = 'application/x-kde-cutselection';

/// The types text is asked for by, Wayland's and X11's.
const List<String> _kTextTypes = [
  'text/plain;charset=utf-8',
  'UTF8_STRING',
  'text/plain',
  'STRING',
  'TEXT',
];

/// Every type the clipboard offers files as, each with the form it is
/// answered in. [cut] adds KDE's mark.
List<(String, FileOfferKind)> clipboardOfferTargets({required bool cut}) => [
  (kCopiedFilesType, FileOfferKind.copiedFiles),
  (kUriListType, FileOfferKind.uriList),
  if (cut) (kKdeCutType, FileOfferKind.kdeCut),
  for (final type in _kTextTypes) (type, FileOfferKind.text),
];

/// Every type a drag offers files as. Not GTK's own: that is a clipboard's
/// form, and a drop is told what to do with the files by the drag itself.
List<(String, FileOfferKind)> dragOfferTargets() => [
  (kUriListType, FileOfferKind.uriList),
  for (final type in _kTextTypes) (type, FileOfferKind.text),
];

/// [paths] as `text/uri-list` carries them: one `file://` address a line,
/// each line ended the way RFC 2483 ends it.
String encodeUriList(List<String> paths) =>
    [for (final path in paths) '${Uri.file(path)}\r\n'].join();

/// [paths] as `x-special/gnome-copied-files` carries them.
String encodeCopiedFiles(List<String> paths, {required bool cut}) => [
  cut ? 'cut' : 'copy',
  for (final path in paths) Uri.file(path).toString(),
].join('\n');

/// [paths] in the form [kind] names.
String encodeFileOffer(
  FileOfferKind kind,
  List<String> paths, {
  bool cut = false,
}) => switch (kind) {
  FileOfferKind.copiedFiles => encodeCopiedFiles(paths, cut: cut),
  FileOfferKind.uriList => encodeUriList(paths),
  FileOfferKind.text => paths.join('\n'),
  FileOfferKind.kdeCut => cut ? '1' : '0',
};
