/// How a Flutter surface interfaces with the Moonswing environment: the theme
/// it is drawn in, the icons and controls it is built from, and the
/// environment's ways of opening links, copying text and posting
/// notifications — all asked of a [MoonswingHost].
///
/// A client written against this runs embedded in the Moonswing shell (whose
/// host is the shell's own theme and controls) or as an app of its own (see
/// `standalone.dart`), unchanged.
library;

export 'src/app_layout.dart';
export 'src/controls.dart';
export 'src/glyph.dart';
export 'src/host.dart';
export 'src/hover_region.dart';
export 'src/navigation.dart';
export 'src/search_scopes.dart';
export 'src/style.dart';
